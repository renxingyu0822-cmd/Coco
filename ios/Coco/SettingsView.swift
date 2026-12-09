//
//  SettingsView.swift
//  Coco
//
//  The ⚙️ screen (top right on the chat screen).
//  Language (English / 中文), about you (name, she/he/they, town), which server Coco talks to (online / my Mac),
//  and the voice fingerprint (VoiceprintView). All saved on the phone.
//

import SwiftUI

struct SettingsView: View {
    // saved on the phone, same key ChatService reads
    @AppStorage(ChatService.serverKey) private var server = ChatService.defaultServer
    @AppStorage(ChatService.userNameKey) private var userName = ""
    @AppStorage(ChatService.userPronounsKey) private var userPronouns = ""
    @AppStorage(ChatService.userTownKey) private var userTown = ""
    @AppStorage(ChatService.languageKey) private var language = "en"
    @Environment(\.dismiss) private var dismiss

    enum Status { case checking, ok, unreachable }
    @State private var status = Status.checking

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(tr("Language", "语言"), selection: $language) {
                        Text("English").tag("en")
                        Text("中文").tag("zh")
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(tr("Language", "语言"))
                } footer: {
                    Text(tr("The whole app, and what Coco listens for and speaks. 中文 = Mandarin.",
                            "整个App的语言，也是Coco听和说的语言。中文 = 普通话。"))
                }

                Section {
                    LabeledContent(tr("Your name", "您的称呼")) {
                        TextField(tr("e.g. Margaret, Oma", "例如：王奶奶、老李"), text: $userName)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                    }
                    Picker(tr("When Coco talks about you", "Coco提到您时用"), selection: $userPronouns) {
                        Text(tr("Just my name", "只用称呼")).tag("")
                        Text(tr("she / her", "她")).tag("she/her")
                        Text(tr("he / him", "他")).tag("he/him")
                        Text(tr("they / them", "TA")).tag("they/them")
                    }
                    LabeledContent(tr("Your town", "您住的城市")) {
                        TextField(tr("e.g. Hannover, Beijing", "例如：北京、上海"), text: $userTown)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                    }
                } header: {
                    Text(tr("About you", "关于您"))
                } footer: {
                    Text(tr("Coco uses your name now and then. \"When Coco talks about you\" is how she refers to you to other people, like a visitor. Your town is for the weather when you don't say where.",
                            "Coco聊天时会用您的称呼。「Coco提到您时用」是她跟别人（比如客人）说起您时的叫法。城市用来查天气（您没说哪里的时候）。"))
                }

                Section {
                    Picker(tr("Server", "服务器"), selection: $server) {
                        Text(tr("Online", "在线")).tag("online")
                        Text(tr("My Mac", "我的Mac")).tag("mac")
                    }
                    .pickerStyle(.segmented)

                    statusLine
                } header: {
                    Text(tr("Server", "服务器"))
                } footer: {
                    Text(server == "online"
                         ? tr("Works anywhere, Wi-Fi or mobile data.", "在哪儿都能用，Wi-Fi或手机流量都可以。")
                         : tr("Mac must be on the same Wi-Fi and the server running (type coco in the Mac's terminal).",
                              "Mac要在同一个Wi-Fi上，并且服务器在运行（在Mac终端输入 coco）。"))
                }

                Section(tr("Voice", "声音")) {
                    NavigationLink {
                        VoiceprintView()
                    } label: {
                        Label(tr("Voice fingerprint", "声纹"), systemImage: "waveform.badge.person.crop")
                    }
                }
            }
            .navigationTitle(tr("Settings", "设置"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "完成")) { dismiss() }
                }
            }
            // check the server when the screen opens and after every switch
            .task(id: server) {
                status = .checking
                let ok = await ChatService.isReachable(ChatService.baseURL)
                status = ok ? .ok : .unreachable
            }
        }
    }

    @ViewBuilder private var statusLine: some View {
        switch status {
        case .checking:
            Label(tr("Checking…", "检查中…"), systemImage: "hourglass").foregroundStyle(.secondary)
        case .ok:
            Label(tr("Connected", "已连接"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .unreachable:
            Label(tr("Can't reach it", "连不上"), systemImage: "xmark.circle.fill").foregroundStyle(.red)
        }
    }
}

#Preview {
    SettingsView()
}
