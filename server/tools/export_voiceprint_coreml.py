# ─────────────────────────────────────────────────────────────
# export_voiceprint_coreml.py — turn the voiceprint model into an iPhone model (Core ML)
#
# Same model as the server used (SpeechBrain ECAPA, spkrec-ecapa-voxceleb), but the
# whole chain in one piece:  16 kHz mono audio -> 192 numbers (the fingerprint)
# So the iPhone can do the voice check itself and the fingerprint never leaves the phone.
#
# Run on the Mac (needs requirements-voiceprint-mac.txt + coremltools):
#   cd server && .venv/bin/python tools/export_voiceprint_coreml.py
# -> ios/Coco/VoiceprintModel.mlpackage (Xcode picks it up by itself)
# Then it checks that the iPhone model gives the same numbers as the original.
# ─────────────────────────────────────────────────────────────

import os
import sys

import coremltools as ct
import numpy as np
import torch
from speechbrain.inference.speaker import SpeakerRecognition

HERE = os.path.dirname(os.path.abspath(__file__))
SERVER = os.path.dirname(HERE)
OUT = os.path.join(SERVER, "..", "ios", "Coco", "VoiceprintModel.mlpackage")
# any clip length from 1 s to 30 s (the app sends the clip as recorded, no padding).
# (first try: fixed 8 s + a "real length" input -> the length handling broke in the conversion, ~0.80 match)
MIN_N, MAX_N = 16000 * 1, 16000 * 30

sb = SpeakerRecognition.from_hparams(source="speechbrain/spkrec-ecapa-voxceleb",
                                     savedir=os.path.join(SERVER, "voiceprint_model"))
sb.eval()


class ConvSTFT(torch.nn.Module):
    """Same result as SpeechBrain's STFT (torch.stft: n_fft 400, hop 160, Hamming, center, zero padding),
    but built from a plain convolution. Core ML breaks torch.stft when the audio length is flexible
    (~0.80 match instead of 1.0, tested 8 Dec); a convolution converts fine."""
    def __init__(self, stft):
        super().__init__()
        n_fft, self.hop = stft.n_fft, stft.hop_length
        self.pad = n_fft // 2                               # center=True, pad_mode="constant"
        n = torch.arange(n_fft, dtype=torch.float64)
        k = torch.arange(n_fft // 2 + 1, dtype=torch.float64)
        ang = 2 * torch.pi * k[:, None] * n[None, :] / n_fft
        win = stft.window.to(torch.float64)
        real = (torch.cos(ang) * win).float().unsqueeze(1)  # [201, 1, 400]
        imag = (-torch.sin(ang) * win).float().unsqueeze(1)
        self.register_buffer("kernel", torch.cat([real, imag], 0))   # [402, 1, 400]
        self.bins = n_fft // 2 + 1

    def forward(self, x):                                   # x [B, N] -> [B, frames, 201, 2] like SpeechBrain
        x = torch.nn.functional.pad(x.unsqueeze(1), (self.pad, self.pad))
        y = torch.nn.functional.conv1d(x, self.kernel, stride=self.hop)   # [B, 402, frames]
        re, im = y[:, : self.bins], y[:, self.bins :]
        return torch.stack([re, im], -1).transpose(1, 2)


with torch.no_grad():   # check the swap before using it
    _x = torch.randn(1, 16000 * 3) * 0.1
    _a = sb.mods.compute_features(_x)
    sb.mods.compute_features.compute_STFT = ConvSTFT(sb.mods.compute_features.compute_STFT)
    _b = sb.mods.compute_features(_x)
    print("ConvSTFT vs torch.stft features, max diff:", float((_a - _b).abs().max()))


def asp_no_length(self, x, lengths=None):
    """SpeechBrain's AttentiveStatisticsPooling for clips WITHOUT padding (every frame is real audio).
    Two problems with the original in Core ML (found 8 Dec):
      - it builds a mask from L = x.shape[-1]; tracing freezes L as a constant, so the converted model
        only worked for the clip length it was traced with (~0.80 match otherwise)
      - stretching mean/std over time (repeat/expand) crashes Core ML on this Intel Mac
    Same math without either: the first layer is a 1x1 convolution on [x, mean, std], which equals
    W_x*x + W_m*mean + W_s*std + bias, so mean/std are just added (broadcast) instead of stretched."""
    F_ = torch.nn.functional
    C = x.shape[1]
    mean = x.mean(dim=2, keepdim=True)
    std = torch.sqrt((x - mean).pow(2).mean(dim=2, keepdim=True).clamp(self.eps))
    conv = self.tdnn.conv.conv
    w, b = conv.weight, conv.bias
    h = F_.conv1d(x, w[:, :C]) + F_.conv1d(mean, w[:, C:2 * C]) + F_.conv1d(std, w[:, 2 * C:]) + b[None, :, None]
    h = self.tdnn.norm(self.tdnn.activation(h))
    attn = torch.softmax(self.conv(self.tanh(h)), dim=2)
    m = (attn * x).sum(dim=2)
    s = torch.sqrt((attn * (x - m.unsqueeze(2)).pow(2)).sum(dim=2).clamp(self.eps))
    return torch.cat((m, s), dim=1).unsqueeze(2)


import types
sb.mods.embedding_model.asp.forward = types.MethodType(asp_no_length, sb.mods.embedding_model.asp)


class Voiceprint(torch.nn.Module):
    """audio [1, n] (16 kHz mono) -> fingerprint [1, 192], length 1"""
    def __init__(self, m):
        super().__init__()
        self.feats = m.mods.compute_features      # audio -> 80 mel filterbanks
        # per-clip mean normalisation: SpeechBrain's mean_var_norm ("sentence", no std) also freezes the
        # length when traced, so it's written out directly here (same result)
        self.ecapa = m.mods.embedding_model       # the actual voice model

    def forward(self, wav):
        f = self.feats(wav)
        f = f - f.mean(dim=1, keepdim=True)
        e = self.ecapa(f).squeeze(1)
        return e / e.norm(dim=1, keepdim=True)


model = Voiceprint(sb).eval()
wav = torch.randn(1, 16000 * 4) * 0.1
with torch.no_grad():
    traced = torch.jit.trace(model, wav)

# size of the stored numbers: fp32 (80 MB), fp16 (40 MB), int8 (20 MB). Override: VP_WEIGHTS=fp32 ...
WEIGHTS = os.getenv("VP_WEIGHTS", "fp16")
ml = ct.convert(traced,
                inputs=[ct.TensorType(name="audio", shape=(1, ct.RangeDim(MIN_N, MAX_N, default=16000 * 4)))],
                outputs=[ct.TensorType(name="fingerprint")],
                minimum_deployment_target=ct.target.iOS17,
                compute_precision=ct.precision.FLOAT16 if WEIGHTS == "fp16" else ct.precision.FLOAT32,
                skip_model_load=True)   # loading it here crashes on Intel Macs; checked below on the CPU instead
if WEIGHTS == "int8":
    import coremltools.optimize.coreml as cto
    ml = cto.linear_quantize_weights(ml, cto.OptimizationConfig(global_config=cto.OpLinearQuantizerConfig(mode="linear_symmetric")))
ml.short_description = "Voice fingerprint: 16 kHz mono audio (1-30 s) -> 192 numbers (SpeechBrain ECAPA, Apache 2.0)"
ml.save(OUT)
print("saved", os.path.abspath(OUT), "weights:", WEIGHTS)

# ── check: iPhone model == original? (same clip, cosine similarity should be ~1.0)
import soundfile as sf
clips = sys.argv[1:]
# compare against an untouched copy of the original, on the CPU (Intel Macs compute some Core ML ops wrong on the GPU)
orig = SpeakerRecognition.from_hparams(source="speechbrain/spkrec-ecapa-voxceleb",
                                       savedir=os.path.join(SERVER, "voiceprint_model"))
orig.eval()
ml_cpu = ct.models.MLModel(OUT, compute_units=ct.ComputeUnit.CPU_ONLY)
for path in clips:
    a, sr = sf.read(path, dtype="float32")
    a = a[:MAX_N]
    with torch.no_grad():
        ref = orig.encode_batch(torch.from_numpy(a).unsqueeze(0)).squeeze()
        ref = (ref / ref.norm()).numpy()
    got = ml_cpu.predict({"audio": a[None, :]})["fingerprint"].squeeze()
    print(f"{os.path.basename(path)}: same-as-original {float(np.dot(ref, got)):.4f}")
