//
//  Lang.swift
//  Coco
//
//  English / 中文 for the whole app. Every text on screen is written as tr("English", "中文"),
//  so both are right next to each other in the code. The switch: 中/EN button on the chat
//  screen, or Settings → Language. Saved on the phone (ChatService.languageKey).
//
//  Views that show text need `@AppStorage(ChatService.languageKey) var language` so they
//  redraw right away when it's switched.
//

import Foundation

func tr(_ en: String, _ zh: String) -> String {
    ChatService.language == "zh" ? zh : en
}

enum Lang {
    static var isChinese: Bool { ChatService.language == "zh" }

    // the greeting at the top of a new chat
    static var greeting: String { tr("Hello! I'm Coco. How are you today?", "您好！我是Coco。您今天过得怎么样？") }
}
