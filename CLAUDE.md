# Coco — project context for Claude Code

Read this first in every session. Update it when decisions change.

**Working diary:** `DIARY.md` (development plan table at the top, then entries newest first;
keep the plan table's Status column up to date). At session start read the plan + the latest ~3 entries;
grep it for older details. Add a short entry after each finished step or at session end
(Did / Found / Decided / Corrections). Only add a "Next" line when I say what's next, never decide it yourself.

## What Coco is
Coco is a digital everyday-assistance service for older adults, staffed by AI agents.
It's my semester project for the course **Frontier Systems** (L3S, Leibniz Universität Hannover, winter 2026/27).
Course theme: "AI for Good" — build an AI-driven startup with coding agents.

- **Users:** older adults living on their own.
- **Paying customers:** their adult children (family plan).
- **Core idea (decided 9 Dec, from watching my grandparents):** *the family teaches Coco once, Coco helps the
  parent every day.* Each family has different devices, medicines and food rules, and older parents forget what
  they were taught and don't want to bother their children (不想麻烦子女). Coco never gets tired of being asked.
- **One app, two modes (decided 9 Dec):** **parent mode** (the older person) and **family mode** (the children),
  one **family account with two roles**. Shared: how-tos, reminders, messages Coco passes on with the parent's OK.
  Private to the parent: their chats with Coco + voiceprint (on their phone). The server enforces this.
  Demo: one fixed family; later a pairing code. Maybe two separate apps / a web page for the children later.
- **Front-office agents**, in priority order (changed 9 Dec):
  1. **Family-taught how-tos:** in family mode Coco interviews the child (devices, steps, medicines, food rules);
     in parent mode "I want to watch TV" -> Coco walks them through it step by step by voice (Coco can't press
     buttons itself). Food/medicine: Coco only repeats what the family/doctor said, never its own advice.
  2. **Reminders** (medication, appointments, "pot on the stove"), the children can set them too.
  3. **Family link** (was "Family liaison", moved forward from January): Coco nudges the parent towards their family
     and passes messages ("Shall I tell your son you'd like a call?"), never secretly; emergencies -> family / 112.
  Kept: companion chat with long-term memory, voice (done), weather + clock (done).
  Lower now: Apple Music, web search, calendar. January: scam guard (incl. tricky ads / unwanted apps), Mail helper,
  country-specific pairs: messaging (WeChat / WhatsApp), video (Bilibili / YouTube), maps (Baidu Maps / Google Maps).
  (History: 8 Nov scam guard moved to January; 9 Nov web search basic, Family liaison to January;
  9 Dec new order above.)
- **Tool rule (decided 8 Nov):** tools built this year must work the same in **China and Germany**
  (calendar, reminders, Apple Music are built into the iPhone; weather and web search via services that cover both).
  Country-specific tools come in January, as pairs (China / Germany).
- **Back-office agents** (run the company): engineer, code-review, QA, scam analyst, later research/marketing and support.
- **Boundaries:** users always know they talk to an AI; emergencies ("I fell") go to family / 112;
  the agent never enters passwords or makes payments; health info is only used for reminders, never for advice.

The full proposal (two-pager) and the instructors' feedback are in `docs/` (in git since 9 Nov, my decision, public repo).
Where the proposal and this file disagree, **this file wins** (it's newer).

## Current goal (first presentation: Fri 13 Nov 2026)
The demo is **done**: chat with Coco on my iPhone, by text and hands-free voice (see Status).
Since 10 Nov the app talks to the **online server** (works on mobile data, Mac can be off).
Still open before Friday: reinstall the app shortly before (7-day limit). Backup if the online server fails:
in the app ⚙️ Settings → Server → **My Mac** (since 19 Nov, no reinstall needed; then hotspot needed,
university Wi-Fi may block it; still untested). The Simulator doesn't work on this Mac.
**Voice brought forward (decided 7 Nov):** OpenAI speech via the server (`/transcribe` + `/speak`),
not Apple's on-device speech.

## Development plan (decided 8 Nov; marketing/business plan is separate, see "Open points")
| When | What |
|---|---|
| by 15 Nov | Basic question-answering agent (text + voice chat — done) |
| rest of Nov + Dec | Weather + clock (done), voiceprint (done). **From 9 Dec:** parent/family modes, family-taught how-tos, reminders, family link (+ the memory they need). Apple Music / web search later. |
| mid Dec + Christmas break | Design + run tasks: **base** (do the tools work?), **long-term memory** (does memory work?), **hallucination** (as "broken twins" of base tasks, e.g. weather tool down; plus no-tool ones like medical advice). Improve the score by reading the conversation logs. |
| January (if memory works) | Advanced features that need skills: scam detection, email, and the China/Germany pairs (WeChat/WhatsApp, Bilibili/YouTube, Baidu/Google Maps). Then their tasks, improve the score again. |

## Decisions so far
- **Language / market:** English first, Germany as first market. (Instructors flagged that few older adults in Germany
  will use an English app — keep a German output mode in mind for later.)
- **LLM:** OpenAI / OpenAI-compatible API, model chosen after early tests.
- **Architecture:** thin iPhone app + Python back end. The API key lives ONLY in the back end, never in the app.
- **Back end online since 10 Nov** (EU, GDPR): Hetzner Cloud, server `coco` (CX23, Ubuntu 26.04, Helsinki),
  `https://65-108-248-13.sslip.io`. Login `ssh coco` (SSH key only). Setup files in `server/deploy/`
  (systemd service + Caddy for HTTPS). App ↔ server password: header `X-Coco-Key` (`server/app/auth.py`,
  app side in git-ignored `ios/Coco/Secrets.swift`). The Mac stays the playground and the backup.
  **Update the server:** push to GitHub (only when I say so), then on the server
  `cd /opt/coco/Coco && sudo -u coco git pull && systemctl restart coco`.
- **Voiceprint (decided 16 Nov; ON THE PHONE since 8 Dec):** speaker recognition with SpeechBrain ECAPA, converted to
  Core ML (`ios/Coco/VoiceprintModel.mlpackage`, made by `server/tools/export_voiceprint_coreml.py`), runs on the iPhone
  (`ios/Coco/Voiceprint.swift`). Fingerprint (192 numbers) only in the phone's Keychain (this device only); the server
  only gets "user"/"other" and does no voice recognition. Consent switch before setup. App: ⚙️ → Voice fingerprint.
  Purpose: later the long-term memory only saves what the real user said; Coco still answers everyone.
  Cut-off 0.35. Voice chat tags each message user / other / unknown
  (23 Nov); grey label in the chat for testing (`Bubble.showSpeakerLabel`, hide later).
  Coco gets the tag ("[voice: someone else …]" note) and treats visitors/TV differently (rules in `prompt.py`,
  key rules repeated in the note in `chat.py`). Model loads offline once downloaded.
- **Data flow:** voice + chat text go to **OpenAI** (through our server, not kept); the voice fingerprint stays **only on the phone**.
- **About you** (name, she/he/they, town): Settings → About you, saved on the phone, sent with each `/chat`.
  Town = default place for the weather. Moves to the server-side profile when long-term memory exists.
- **Memory (changed 9 Dec): our own memory, ON THE PHONE, no GBrain** (GBrain fit a general companion; the new
  direction needs simple, structured memory). Design (9 Dec, ideas reused from engineers building an in-car assistant):
  - **Layers:** 1. *current task* (the chat so far: "that one", which step of a how-to we're on);
    2. *temporary* ("grandson visits Sunday", doctor Tuesday): **expires by itself** after the date;
    3. *long-term personal* (family members, food likes, routines): only on the parent's phone, private;
    4. *family knowledge* (how-tos, pills, food rules, reminders): written by the child in family mode, needed on
       the parent's phone. How it travels (suggested, not final): demo = both modes on one phone; later our server
       as a "mailbox" that deletes it after delivery (or Apple iCloud sharing).
  - **Extraction:** after a chat Coco pulls out the facts worth keeping, one record each:
    content, category, confidence, source (parent said / family taught), created, expires.
    Only what the real user said is saved (voiceprint).
  - **Short-term:** send only the last ~10 messages + the relevant memories (not the whole chat).
  - **Privacy controls:** view / change / delete by voice ("What do you remember about me?", "Forget that") and in
    Settings; temporary memories expire; ask before saving only for sensitive things (health); all on the device.
  - **Open:** memory on/off switch. Before: "always on, no switch" (Nov). Options: keep, switch for personal memory
    only (family knowledge stays), or a full switch.
  - Tech: local database (SwiftData), look-up by topic (no vector search for now).
  - Limits: to use a memory it goes along with the message to OpenAI (not stored by us); lost phone = lost memory
    unless in the iPhone backup; no second device. Health info stays separate + protected, only for reminders.
- **Evaluation (Dec):** adapted from CAR-bench (the student version is at
  github.com/renxingyu0822-cmd/Car_Bench_Jet2Holiday): simulated older user + Coco + evaluator, rule-based + LLM-judge
  checks, each task run k=3 times (Pass^3 / Pass@3). Task types: base, long-term memory, hallucination.
  **No no-memory baseline:** the first run of the tasks is the baseline; improve from there using the conversation logs.
  Metrics include task success, memory recall, hallucination rate, cost per task.

## Repo structure
```
Coco/
├── CLAUDE.md
├── DIARY.md     # working diary, newest on top
├── docs/        # proposal, feedback, app-pictures/ (app screenshots for README + slides), slides/ (LaTeX Beamer)
├── ios/         # Xcode project (SwiftUI app "Coco"), open ios/Coco.xcodeproj
└── server/      # Python back end, code in server/app/ (later tools, memory, eval)
```

## Dev environment
- Intel MacBook. VS Code + Claude Code extension for everything.
- Xcode only to build/run the iOS app. The real Xcode (26.x) is `~/Downloads/Xcode.app`; `/Applications/Xcode.app` is
  an old 13.4 that can't open the project. Terminal builds: `DEVELOPER_DIR=~/Downloads/Xcode.app/Contents/Developer xcodebuild …`.
  (Xcode's own Claude Agent doesn't work on Intel Macs — don't rely on it.)
- Test device: my iPhone. iOS app target: iPhone first, Apple Watch later for reminders.

## How I want to work
- **Step by step, under my supervision.** Explain the plan for each step briefly before writing code,
  and wait for my OK before big changes or new dependencies.
- Keep things small and runnable — one step at a time, test it, then move on.
- Code comments: short, informal English, casual is fine. No long formal docstrings.
- Explanations: concise, plain English.
- Never commit secrets. `.env` goes in `.gitignore`.
- Commit locally after each finished step (small commits, clear messages).
  **Only push to GitHub when I ask for it.**

## Open points from the instructors' feedback (marketing/business plan — separate, still thinking, no dates yet)
1. Choose a first market and meet real older users: 5 conversations each with older adults and their children.
2. Resolve the trust conflict: define exactly what the paying children see (conversations are private),
   and what happens when the service fails (missed "I fell", missed medication reminder).
3. Price: derive a lower limit from cost per task in the evaluation.
4. How to avoid a lonely person depending too much on the Companion.

## Status
- [x] Xcode project `Coco` created (SwiftUI)
- [x] Repo frame + GitHub (public: https://github.com/renxingyu0822-cmd/Coco)
- [x] Back end: basic chat endpoint (`server/`, FastAPI + gpt-4o-mini, run cmd in `server/README.md`)
- [x] iOS chat screen, connected to the server (tested in Xcode Preview; Simulator renders blank on this Mac)
- [x] Running on iPhone over home Wi-Fi (server address: `http://dafeideMacBook-Pro.local:8000`,
      bundle ID `com.renxingyu0822.Coco`, free Apple ID → reinstall from Xcode every 7 days)
- [x] Voice: hands-free voice chat (OpenAI speech), panda design, English only
- [x] Online server (Hetzner, HTTPS, app password); app uses it, tested on mobile data (10 Nov)
- [x] Settings ⚙️: server switch Online / My Mac (19 Nov)
- [x] Voiceprint: set up + "Is it me?" in the app, on the Mac and the online server (23 Nov)
- [x] Voiceprint in voice chat: Coco knows user vs. visitor/TV; name + pronouns in Settings (23 Nov)
- [x] Voiceprint moved onto the iPhone (Core ML + Keychain, consent step); servers do no voice recognition (8 Dec)
- [x] First tool: weather (Open-Meteo, server tool) + weather card in the app, Mac + online (23 Nov)
- [x] Clock: Coco knows date/time (phone's time zone) + `get_time` for other places (24 Nov)
