//
//  ContentView.swift
//  Coco
//
//  Chat screen, layout from the hand-drawn sketches:
//
//  Text mode                         Voice mode
//  ┌──────────────────────┐          ┌──────────────────────┐
//  │ Coco          🔊 ⚙️  │         │ (✕) Stop voice chat  │
//  │ [C][panda] Tap Coco  │          │  bubbles …           │
//  │  bubbles …           │          │     [ panda ]        │
//  │ [Type a message…] ↑  │          │  Listening… just talk│
//  └──────────────────────┘          └──────────────────────┘
//
//  Voice mode = hands-free: you talk, Coco notices when you stop, answers out
//  loud, then listens again by herself. Until you tap "Stop voice chat".
//
//  Panda pictures live in Assets: panda-idle ("Call Coco"), panda-listening, panda-thinking,
//  panda-talking (hand-drawn, transparent background; words removed except on "Talking…").
//  Colour: "AccentColor" in Assets = black (light mode) / white (dark mode).
//  Things drawn ON the accent colour use Color(.systemBackground), the opposite,
//  so they stay readable in both modes.
//

import SwiftUI

// one chat bubble
struct ChatMessage: Identifiable {
    let id = UUID()
    let fromUser: Bool
    let text: String
    var isError = false  // error notes are shown, but never sent to the server
    var speaker: String? = nil   // voice messages only: "user" / "other" / "unknown" (voiceprint)
    var score: Double? = nil
    var weather: [WeatherInfo] = []   // Coco's replies: weather cards to show under the text
}

// what the voice chat is doing right now
enum Phase { case idle, listening, thinking, speaking }

struct ContentView: View {
    @State private var messages: [ChatMessage] = [
        ChatMessage(fromUser: false, text: Lang.greeting)
    ]
    @AppStorage(ChatService.languageKey) private var language = "en"   // English / 中文 (Lang.swift)
    @State private var input = ""
    @FocusState private var typing: Bool         // keyboard on the text box? (false = put keyboard away)
    @State private var waiting = false  // true while Coco is "thinking" (shows the grey bubble)
    @State private var voiceOn = true   // read Coco's replies aloud?
    @State private var voice = VoicePlayer()
    @State private var recorder = VoiceRecorder(wav: true)   // wav: the server's voiceprint needs it
    @State private var inConversation = false  // voice mode on?
    @State private var phase = Phase.idle
    @State private var showSettings = false    // ⚙️ screen open?

    var body: some View {
        VStack(spacing: 0) {
            if inConversation {
                stopBar             // (✕) Stop voice chat
            } else {
                header              // Coco + speaker button
                Divider()
                startVoiceCard      // big panda button
            }

            chatList                // the bubbles (both modes)

            if inConversation {
                pandaPanel          // big panda + "Listening…"
            } else {
                Divider()           // thin line above the text field (text mode only)
                inputRow            // text field + send
            }
        }
        .animation(.easeInOut(duration: 0.3), value: inConversation)  // smooth switch between modes
        .sheet(isPresented: $showSettings) { SettingsView() }
        // switched language before saying anything -> greet again in the new language
        .onChange(of: language) {
            if messages.count == 1, !messages[0].fromUser {
                messages = [ChatMessage(fromUser: false, text: Lang.greeting)]
            }
        }
    }

    // ── text mode: header ──
    private var header: some View {
        HStack {
            Text("Coco")
                .font(.largeTitle.bold())
            Spacer()
            Button {
                voiceOn.toggle()
                if !voiceOn { voice.stop() }  // turning off also stops her mid-sentence
            } label: {
                Image(systemName: voiceOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(voiceOn ? Color.accentColor : .secondary)
                    .frame(width: 48, height: 48)  // big enough to hit
                    .background(Circle().fill(Color(.secondarySystemBackground)))
            }
            .accessibilityLabel(voiceOn ? tr("Voice on", "声音开") : tr("Voice off", "声音关"))

            // 中 / EN: switch the whole app between English and Chinese
            Button {
                language = language == "zh" ? "en" : "zh"
            } label: {
                Text(language == "zh" ? "EN" : "中")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color(.secondarySystemBackground)))
            }
            .accessibilityLabel(language == "zh" ? "Switch to English" : "切换到中文")

            // ⚙️ settings (server switch, later voice fingerprint)
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color(.secondarySystemBackground)))
            }
            .accessibilityLabel(tr("Settings", "设置"))
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    // ── text mode: the giant "start voice chat" button (easy to find) ──
    private var startVoiceCard: some View {
        Button(action: startConversation) {
            VStack(spacing: 6) {
                // panda big and in the middle, green "call" button on the left
                ZStack {
                    Image("panda-idle")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 130)

                    HStack {
                        Image(systemName: "phone.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 64, height: 64)
                            .background(Circle().fill(Color.green))
                        Spacer()
                    }
                }

                Text(tr("Tap Coco to start voice chat", "点熊猫，开始语音聊天"))
                    .font(.headline)
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 24).fill(Color.accentColor.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .disabled(waiting)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .accessibilityLabel(tr("Tap Coco to start voice chat", "点熊猫，开始语音聊天"))
    }

    // ── voice mode: big stop button at the top ──
    private var stopBar: some View {
        Button(action: endConversation) {
            HStack(spacing: 14) {
                Image(systemName: "xmark")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(Color.red))
                Text(tr("Stop voice chat", "结束语音聊天"))
                    .font(.title2.bold())
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Stop voice chat", "结束语音聊天"))
    }

    // ── the bubbles, jumps to the newest message ──
    private var chatList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(messages) { msg in
                        Bubble(message: msg).id(msg.id)
                    }
                    if waiting {
                        Bubble(message: ChatMessage(fromUser: false, text: tr("Coco is thinking…", "Coco在想…")))
                            .opacity(0.6)
                            .id("thinking")
                    }
                }
                .padding()
            }
            // like WhatsApp: drag the chat down, or tap it, and the keyboard goes away
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture { typing = false }
            // keyboard comes up -> keep the newest message in view (wait a moment for the keyboard to slide in)
            .onChange(of: typing) {
                guard typing, let last = messages.last else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation {
                        if waiting { proxy.scrollTo("thinking", anchor: .bottom) }
                        else { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            .onChange(of: messages.count) {
                if let last = messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            .onChange(of: waiting) {
                if waiting { withAnimation { proxy.scrollTo("thinking", anchor: .bottom) } }
            }
        }
    }

    // ── voice mode: the big panda + what's happening ──
    private var pandaPanel: some View {
        VStack(spacing: 10) {
            PandaStage(phase: phase)
                .frame(height: 200)

            Text(phaseText)
                .font(.title2.bold())
                .foregroundStyle(phase == .listening ? .green : .primary)
                .contentTransition(.opacity)
                .animation(.easeInOut, value: phase)
        }
        .padding()
    }

    private var phaseText: String {
        switch phase {
        case .listening: tr("Listening… just talk", "我在听…请说吧")
        case .thinking: tr("Coco is thinking…", "Coco在想…")
        case .speaking: tr("Coco is speaking…", "Coco在说话…")
        case .idle: " "
        }
    }

    // ── text mode: text field + round send button ──
    private var inputRow: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(tr("Type a message…", "输入消息…"), text: $input, axis: .vertical)
                .font(.title3)
                .lineLimit(1...4)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Capsule().fill(Color(.secondarySystemBackground)))
                .focused($typing)

            RoundButton(systemName: "arrow.up", enabled: !trimmed.isEmpty && !waiting, action: sendTyped)
                .accessibilityLabel(tr("Send", "发送"))
        }
        .padding()
    }

    private var trimmed: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }

    // ── typed message ──
    private func sendTyped() {
        let text = trimmed
        // iOS quirk: right after we clear the box, the keyboard can write the whole text back in
        // (it "finishes" the word it was busy with). so clear now, and once more a moment later
        input = ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { input = "" }
        Task {
            if let reply = await ask(text), voiceOn {
                if let mp3 = try? await ChatService.speak(reply) { await voice.play(mp3) }
            }
        }
    }

    // ask Coco: adds your bubble, waits for her reply, adds her bubble. nil = something failed.
    // voice: the transcript, so the bubble knows who spoke. Typed: nil (always the user)
    private func ask(_ text: String, voice transcript: ChatService.Transcript? = nil) async -> String? {
        guard !text.isEmpty, !waiting else { return nil }
        messages.append(ChatMessage(fromUser: true, text: text,
                                    speaker: transcript?.speaker, score: transcript?.score))
        waiting = true
        defer { waiting = false }

        // the greeting is only on screen, the server doesn't need it, so send from the first user message on
        let history = messages.drop(while: { !$0.fromUser }).filter { !$0.isError }
        do {
            let answer = try await ChatService.send(history)
            messages.append(ChatMessage(fromUser: false, text: answer.reply, weather: answer.weather))
            return answer.reply
        } catch {
            print("Chat error:", error)  // details for us in Xcode's console
            messages.append(ChatMessage(fromUser: false,
                text: tr("Sorry, I can't reach my brain right now. Please try again in a moment.",
                         "抱歉，我现在连不上网络。请稍后再试一次。"),
                isError: true))
            return nil
        }
    }

    // ── voice chat: listen -> think -> speak -> listen again ... ──
    private func startConversation() {
        Task {
            guard await recorder.askPermission() else {
                messages.append(ChatMessage(fromUser: false,
                    text: tr("I need the microphone to hear you. You can allow it in Settings → Coco.",
                             "我需要麦克风才能听到您。请在手机的「设置 → Coco」里打开麦克风。"),
                    isError: true))
                return
            }
            inConversation = true

            while inConversation {
                // 1. listen until you stop talking
                phase = .listening
                let heard: VoiceRecorder.Result
                do { heard = try await recorder.listen() } catch {
                    print("Record error:", error); break
                }
                if heard == .cancelled || !inConversation { break }
                if heard == .silent {
                    // nobody talked for a while: stop, so the mic isn't on forever
                    messages.append(ChatMessage(fromUser: false,
                        text: tr("I'll be right here. Tap me whenever you want to talk.",
                                 "我一直都在。想聊天的时候，点一下熊猫就好。"),
                        isError: true))
                    break
                }

                // 2. your voice -> text
                phase = .thinking
                // speech -> text on the server, and at the same time: who's talking, on the phone
                var heardText: ChatService.Transcript
                let clip = recorder.fileURL
                async let who = Task.detached { Voiceprint.check(clip) }.value
                do { heardText = try await ChatService.transcribe(clip) } catch {
                    print("Transcribe error:", error)
                    messages.append(ChatMessage(fromUser: false,
                        text: tr("Sorry, I couldn't hear that properly. Please try again.",
                                 "抱歉，我没听清楚。请再说一遍。"), isError: true))
                    break
                }
                let speaker = await who
                heardText.speaker = speaker.speaker   // the phone's answer, not the server's
                heardText.score = speaker.score
                if heardText.text.isEmpty { continue }  // nothing understood: just listen again

                // 3. ask Coco (she answers everyone; who spoke is only noted, for the memory later)
                guard let reply = await ask(heardText.text, voice: heardText), inConversation else { break }

                // 4. Coco speaks; the mic stays off until she's done (so she doesn't hear herself)
                if voiceOn {
                    phase = .speaking
                    if let mp3 = try? await ChatService.speak(reply), inConversation {
                        await voice.play(mp3)
                    }
                }
            }

            // voice chat over
            inConversation = false
            phase = .idle
        }
    }

    private func endConversation() {
        inConversation = false
        recorder.cancel()   // stop listening
        voice.stop()        // stop her mid-sentence
        phase = .idle
    }
}

// ── the big panda in voice mode (no frame, just the panda) ──
//   listening:          "panda-listening", gently pulsing (= I'm all ears)
//   thinking:           "panda-thinking", sways slowly
//   speaking:           "panda-talking", bobs a little
struct PandaStage: View {
    let phase: Phase

    var body: some View {
        // TimelineView redraws ~60x per second; we use the time `t` for the small movements
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let picture = switch phase {
                case .listening: "panda-listening"
                case .speaking: "panda-talking"
                default: "panda-thinking"
            }

            let scale = phase == .listening ? 1 + 0.03 * sin(t * 4) : 1       // pulse
            let bob = phase == .speaking ? -4 * abs(sin(t * 6)) : 0            // little hops while talking
            let sway = phase == .thinking ? 3 * sin(t * 1.5) : 0               // slow tilt while thinking

            ZStack {
                Image(picture)
                    .resizable()
                    .scaledToFit()
                    .padding(8)
                    .scaleEffect(scale)
                    .rotationEffect(.degrees(sway))
                    .offset(y: bob)
            }
            .aspectRatio(1.1, contentMode: .fit)
            .frame(maxWidth: .infinity)
        }
    }
}

// ── a solid round button with a white symbol (send) ──
// accent (black/white) when it can be pressed, light grey when not
struct RoundButton: View {
    let systemName: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Color(.systemBackground))
                .frame(width: 50, height: 50)
                .background(Circle().fill(enabled ? Color.accentColor : Color(.systemGray4)))
        }
        .disabled(!enabled)
        .animation(.easeInOut(duration: 0.2), value: enabled)
    }
}

// a single speech bubble: user on the right, Coco on the left
struct Bubble: View {
    let message: ChatMessage
    @AppStorage(ChatService.languageKey) private var language = "en"   // redraw the label on a switch

    // small grey "🎙 you · 0.82" under voice messages. For testing the voiceprint; false = hidden
    static let showSpeakerLabel = true

    var body: some View {
        HStack {
            if message.fromUser { Spacer(minLength: 40) }

            VStack(alignment: message.fromUser ? .trailing : .leading, spacing: 4) {
                Text(message.text)
                    .font(.title3)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .foregroundStyle(message.fromUser ? Color(.systemBackground) : .primary)
                    .background(message.fromUser ? Color.accentColor : Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                ForEach(Array(message.weather.enumerated()), id: \.offset) { _, info in
                    WeatherCard(info: info)
                }

                if Self.showSpeakerLabel, let label = speakerLabel {
                    Text(label)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                }
            }

            if !message.fromUser { Spacer(minLength: 40) }
        }
    }

    private var speakerLabel: String? {
        guard let speaker = message.speaker else { return nil }   // typed / Coco: no label
        let score = message.score.map { String(format: " · %.2f", $0) } ?? ""
        switch speaker {
        case "user":  return tr("🎙 you", "🎙 您") + score
        case "other": return tr("🎙 someone else", "🎙 别人") + score
        default:      return tr("🎙 not checked", "🎙 未识别")    // no fingerprint yet, too short, ...
        }
    }
}

#Preview("Chat") {
    ContentView()
}

// the panda in each voice-mode state, to see the movements in Xcode without talking
#Preview("Panda") {
    VStack(spacing: 20) {
        PandaStage(phase: .listening).frame(height: 180)
        PandaStage(phase: .thinking).frame(height: 180)
        PandaStage(phase: .speaking).frame(height: 180)
    }
    .padding()
}
