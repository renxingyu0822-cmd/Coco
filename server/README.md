# server

**Quick chat:** type `coco` in any terminal. It starts the server if needed (log in `server.log`)
and opens a terminal chat (`chat_cli.py`). Alias lives in `~/.zshrc` → `server/coco.sh`.

Python back end for Coco. Talks to the OpenAI API, holds the API key (in `.env`, never committed).

## Files
Server code is in `app/`:
- `app/main.py` — the "menu": creates the server, plugs in the parts, `/health`
- `app/settings.py` — reads `.env`, model names, shared OpenAI connection
- `app/chat.py` — `/chat` (+ who's talking, what Coco calls the user)
- `app/voice.py` — `/speak` + `/transcribe`
- `app/prompt.py` — Coco's personality + how her voice should sound

Outside `app/` (not part of the server):
- `chat_cli.py`, `coco.sh` — terminal chat for testing
- `requirements.txt`, `.env.example`, `.env` (your key, git-ignored)
- `requirements-voiceprint-mac.txt` — only for `tools/export_voiceprint_coreml.py` (converts the voice model for the iPhone)
- `deploy/` — setup files for the online server (systemd service, Caddy for HTTPS)
- `tools/export_voiceprint_coreml.py` — voice model -> `ios/Coco/VoiceprintModel.mlpackage` (voice recognition runs on the phone)

## Setup (once)
```
cd server
python3.12 -m venv .venv
.venv/bin/pip install -r requirements.txt
cp .env.example .env      # then put your OpenAI key in .env
```
Voice recognition is not on the server any more: it runs on the iPhone (see `ios/Coco/Voiceprint.swift`).

## Run the server by hand
```
cd server
.venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```
`--host 0.0.0.0` makes it reachable from the iPhone on the same Wi-Fi. Test page: http://localhost:8000/docs

## Endpoints
- `GET /health` → `{"ok": true, "model": "..."}`
- `POST /speak` with `{"text": "Hello"}` → mp3 audio
- `POST /transcribe` with an audio file upload (field `audio`, wav) → `{"text": "..."}` (speech-to-text by OpenAI only)
- `POST /chat` with `{"messages": [{"role": "user", "content": "Hi", "speaker": "user"}], "user_name": "Margaret", "user_pronouns": "she/her"}`
  → `{"reply": "..."}`. `speaker`, `user_name`, `user_pronouns` are optional.
  `speaker` comes from the voice check on the phone. "other" messages get a hidden note so Coco treats them as a visitor (rules in `prompt.py`).

On the online server every endpoint except `/health` needs the app password (header `X-Coco-Key`, see `app/auth.py`).
