//
//  VoiceprintView.swift
//  Coco
//
//  Settings → Voice fingerprint.
//    0. Consent ("I agree"), since a voiceprint is biometric data
//    1. Set up: you read 3 sentences, the PHONE makes your fingerprint (Voiceprint.swift)
//    2. "Is it me?": say anything, see if Coco recognises you + the score (for tuning)
//    3. Delete it
//  Nothing goes to the server: the fingerprint stays in this phone's Keychain,
//  the setup recordings are deleted right after.
//
//  Records WAV (not m4a), stops by itself when you pause, like voice chat.
//

import SwiftUI

struct VoiceprintView: View {
    // what you read out loud when setting up (different sounds = better fingerprint)
    // (in Chinese mode: Chinese sentences, so the fingerprint learns how you sound speaking Chinese)
    private var sentences: [String] { Lang.isChinese ? [
        "早上好，Coco。我昨晚睡得很好，现在想喝一杯热茶。",
        "请提醒我今天晚饭以后给女儿打个电话。",
        "今天天气真好，我想去公园里走一走，晒晒太阳。",
    ] : [
        "Good morning, Coco. I slept well and I'm looking forward to a cup of tea.",
        "Please remind me to call my daughter this evening after dinner.",
        "The weather is lovely today, so I might go for a walk in the park.",
    ] }

    enum Step: Equatable {
        case idle
        case recording(Int)        // reading sentence number n (0, 1, 2)
        case saving
        case testing               // listening for "Is it me?"
        case checking              // waiting for the score
    }

    @State private var step = Step.idle
    @State private var enrolled = false
    @State private var setupClips: [URL] = []
    @State private var result: Voiceprint.Check?
    // the user said yes to keeping a voice fingerprint (biometric data needs explicit consent)
    @AppStorage("voiceprintConsent") private var consent = false
    @AppStorage(ChatService.languageKey) private var language = "en"   // English / 中文 (Lang.swift)
    @State private var message: String?            // errors / hints, shown in red
    @State private var confirmDelete = false
    @State private var recorder = VoiceRecorder(wav: true)

    private var busy: Bool { step != .idle }

    var body: some View {
        Form {
            Section {
                statusRow
            } footer: {
                Text(tr("Coco keeps a fingerprint of your voice (a list of numbers) so she can tell you apart "
                        + "from visitors or the TV, and only remembers what you said. It stays on this phone and "
                        + "never leaves it. The recordings are deleted right away. You can delete it any time.",
                        "Coco会保存您声音的「指纹」（一串数字），这样她能分清是您、客人还是电视在说话，"
                        + "也只记住您说的话。声纹只保存在这部手机上，不会传出去。录音会马上删除。您随时可以删除声纹。"))
            }

            if case .recording(let n) = step {
                recordingSection(n)
            } else {
                Section {
                    Toggle(tr("I agree that Coco keeps a fingerprint of my voice on this phone",
                              "我同意Coco在这部手机上保存我的声纹"), isOn: $consent)
                        .disabled(busy || enrolled)
                    Button(enrolled ? tr("Record my voice again", "重新录我的声音") : tr("Set up my voice", "设置我的声音")) { startSetup() }
                        .disabled(busy || !consent)
                } footer: {
                    if !consent { Text(tr("Your voice is personal (biometric) data, so Coco asks first.",
                                          "您的声音属于个人敏感（生物识别）信息，所以Coco要先问您。")) }
                }
            }

            if enrolled {
                testSection
                Section {
                    Button(tr("Delete my voice fingerprint", "删除我的声纹"), role: .destructive) { confirmDelete = true }
                        .disabled(busy)
                }
            }

            if let message {
                Section { Text(message).foregroundStyle(.red) }
            }
        }
        .navigationTitle(tr("Voice fingerprint", "声纹"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(tr("Delete your voice fingerprint?", "删除您的声纹吗？"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(tr("Delete", "删除"), role: .destructive) { delete() }
        }
        .onAppear { loadStatus() }
        .onDisappear { recorder.cancel() }   // leaving the screen = stop the mic
    }

    // ── pieces of the screen ──

    @ViewBuilder private var statusRow: some View {
        switch step {
        case .saving:
            Label(tr("Saving your fingerprint…", "正在保存声纹…"), systemImage: "hourglass")
                .foregroundStyle(.secondary)
        default:
            if enrolled {
                Label(tr("Your voice is set up", "声纹已设置好"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Label(tr("Not set up yet", "还没有设置"), systemImage: "waveform").foregroundStyle(.secondary)
            }
        }
    }

    private func recordingSection(_ n: Int) -> some View {
        Section {
            Text("“\(sentences[n])”")
                .font(.title3)
                .padding(.vertical, 6)
            Label(tr("Listening… read it out loud, then pause", "我在听…请大声读出来，读完停一下"), systemImage: "mic.fill")
                .foregroundStyle(.red)
            Button(tr("Cancel", "取消"), role: .cancel) { recorder.cancel() }
        } header: {
            Text(tr("Sentence \(n + 1) of \(sentences.count)", "第\(n + 1)句，共\(sentences.count)句"))
        }
    }

    private var testSection: some View {
        Section {
            Button(step == .testing ? tr("Listening… say something", "我在听…请说句话") : tr("Is it me?", "是我吗？")) { test() }
                .disabled(busy)

            if step == .checking {
                Label(tr("Checking…", "检查中…"), systemImage: "hourglass").foregroundStyle(.secondary)
            } else if let r = result, let score = r.score {
                let isYou = r.speaker == "user"
                Label(isYou ? tr("That's you", "是您") : tr("Not you", "不是您"),
                      systemImage: isYou ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(isYou ? .green : .red)
                    .font(.title3.bold())
                Text(tr("Score \(String(format: "%.2f", score))  (needs \(String(format: "%.2f", Voiceprint.threshold)) or more)",
                        "分数 \(String(format: "%.2f", score))（需要 \(String(format: "%.2f", Voiceprint.threshold)) 以上）"))
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(tr("Test", "测试"))
        } footer: {
            Text(tr("Try it yourself, then let someone else (or the TV) try.", "先自己试，再让别人（或电视）试试。"))
        }
    }

    // ── what the buttons do ──

    // everything is on the phone now, no server needed
    private func loadStatus() {
        enrolled = Voiceprint.isSetUp
        if enrolled { consent = true }
    }

    // record one clip; nil if cancelled or nobody spoke
    private func record() async -> URL? {
        guard await recorder.askPermission() else {
            message = tr("Coco needs the microphone. Allow it in Settings → Apps → Coco.", "Coco需要麦克风。请在手机「设置 → App → Coco」里打开。")
            return nil
        }
        do {
            switch try await recorder.listen() {
            case .spoke: return recorder.fileURL
            case .silent: message = tr("I didn't hear anything. Try again a bit louder.", "我什么也没听到。请大声一点再试。")
            case .cancelled: break
            }
        } catch {
            message = tr("Recording failed: ", "录音失败：") + error.localizedDescription
        }
        return nil
    }

    private func startSetup() {
        message = nil
        result = nil
        setupClips = []
        Task {
            for n in sentences.indices {
                step = .recording(n)
                guard let clip = await record() else { step = .idle; return }
                // the recorder reuses one file, so keep a copy of each sentence
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent("voiceprint-\(n).wav")
                try? FileManager.default.removeItem(at: copy)
                try? FileManager.default.copyItem(at: clip, to: copy)
                setupClips.append(copy)
            }
            step = .saving
            let clips = setupClips
            do {
                try await Task.detached { try Voiceprint.setUp(with: clips) }.value   // model work off the main thread
                enrolled = true
            } catch {
                message = error.localizedDescription
            }
            for c in clips { try? FileManager.default.removeItem(at: c) }   // don't keep the recordings
            step = .idle
        }
    }

    private func test() {
        message = nil
        result = nil
        Task {
            step = .testing
            guard let clip = await record() else { step = .idle; return }
            step = .checking
            let r = await Task.detached { Voiceprint.check(clip) }.value
            if r.score == nil { message = tr("Couldn't check that one. Please say a full sentence.", "这次没法识别。请说一整句话。") } else { result = r }
            step = .idle
        }
    }

    private func delete() {
        Voiceprint.forget()
        enrolled = false
        consent = false     // setting it up again asks again
        result = nil
    }
}

#Preview {
    NavigationStack { VoiceprintView() }
}
