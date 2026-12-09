//
//  ChatService.swift
//  Coco
//
//  Talks to our Python server: sends the conversation, gets Coco's reply.
//  Same thing server/chat_cli.py does, just in Swift.
//
//  Every request carries the app password (header X-Coco-Key), so the online
//  server knows it's our app (see server/app/auth.py). The password lives in
//  Secrets.swift, which is git-ignored (public repo!). New checkout? Create
//  ios/Coco/Secrets.swift with:
//      enum Secrets { static let appPassword = "<same as COCO_APP_PASSWORD on the server>" }
//

import Foundation

enum ChatService {
    // ── which server the app talks to: picked in Settings (⚙️), the phone remembers it ──
    //   "online" = online server (Hetzner, Helsinki). Works anywhere, Wi-Fi or mobile data, Mac can be off.
    //   "mac"    = the Mac (playground/backup). Only on the same Wi-Fi/hotspot, and the Mac's server must run (`coco`).
    static let serverKey = "server"        // name of the saved setting (SettingsView uses the same)
    static let defaultServer = "mac"       // first launch: the Mac, for the voiceprint tests (Nov 19)

    static let onlineURL = URL(string: "https://65-108-248-13.sslip.io")!
    // the Mac's network name (doesn't change like an IP does). Check it with: scutil --get LocalHostName
    static let macURL = URL(string: "http://dafeideMacBook-Pro.local:8000")!

    // read fresh every time, so a switch in Settings counts right away
    static var baseURL: URL {
        let choice = UserDefaults.standard.string(forKey: serverKey) ?? defaultServer
        return choice == "online" ? onlineURL : macURL
    }

    // "are you there?" -> true if the server answers /health within a few seconds
    static func isReachable(_ url: URL) async -> Bool {
        var req = URLRequest(url: url.appendingPathComponent("health"))
        req.timeoutInterval = 5
        guard let (_, resp) = try? await URLSession.shared.data(for: req) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }

    // a POST request to one of the server's addresses, with the app password attached
    private static func post(_ path: String) -> URLRequest {
        var req = URLRequest(url: baseURL.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue(Secrets.appPassword, forHTTPHeaderField: "X-Coco-Key")
        req.timeoutInterval = 30
        return req
    }

    // what the server expects / sends back (same shapes as in main.py)
    // speaker: who said it (voiceprint), voice messages only; nil = typed (left out of the JSON)
    private struct Message: Codable { let role: String; let content: String; let speaker: String? }
    // user_name / user_pronouns: from Settings → About you (nil = not set, left out)
    private struct Request: Codable {
        let messages: [Message]
        let user_name: String?
        let user_pronouns: String?
        let user_town: String?
        let user_timezone: String     // the phone's time zone ("Europe/Berlin"): Coco has no clock
        let language: String          // "en" / "zh": what Coco hears and speaks (Settings)
    }

    // names of the saved settings (SettingsView uses the same)
    static let userNameKey = "userName"
    static let userPronounsKey = "userPronouns"   // "" = just my name, or "she/her", "he/him", "they/them"
    static let userTownKey = "userTown"           // where the user lives (weather without a place)
    static let languageKey = "language"           // "en" = English, "zh" = Mandarin Chinese
    static var language: String { UserDefaults.standard.string(forKey: languageKey) ?? "en" }
    // reply = Coco's words; cards = pictures from tools (e.g. weather). Unknown card types are skipped
    struct Reply: Decodable {
        let reply: String
        let weather: [WeatherInfo]

        private enum Keys: String, CodingKey { case reply, cards }
        private struct Card: Decodable {
            let weather: WeatherInfo?
            private enum Keys: String, CodingKey { case type }
            init(from decoder: Decoder) throws {
                let type = try decoder.container(keyedBy: Keys.self).decode(String.self, forKey: .type)
                weather = type == "weather" ? try? WeatherInfo(from: decoder) : nil
            }
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            reply = try c.decode(String.self, forKey: .reply)
            let cards = (try? c.decode([Card].self, forKey: .cards)) ?? []   // older server: no cards
            weather = cards.compactMap(\.weather)
        }
    }

    static func send(_ history: [ChatMessage]) async throws -> Reply {
        var req = post("chat")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let saved = UserDefaults.standard
        let name = saved.string(forKey: userNameKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pronouns = saved.string(forKey: userPronounsKey) ?? ""
        let town = saved.string(forKey: userTownKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let body = Request(
            messages: history.map {
                Message(role: $0.fromUser ? "user" : "assistant", content: $0.text, speaker: $0.speaker)
            },
            user_name: name.isEmpty ? nil : name,
            user_pronouns: pronouns.isEmpty ? nil : pronouns,
            user_town: town.isEmpty ? nil : town,
            user_timezone: TimeZone.current.identifier,
            language: language
        )
        req.httpBody = try JSONEncoder().encode(body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Reply.self, from: data)
    }

    // text in -> Coco's voice out (mp3 data), via the server's /speak
    private struct SpeakRequest: Codable { let text: String }

    static func speak(_ text: String) async throws -> Data {
        var req = post("speak")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(SpeakRequest(text: text))

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    // upload files as a "form with files" (multipart), like a file upload on a website.
    // the boundary is just a unique separator line between the parts.
    private static func attach(_ files: [URL], field: String, type: String,
                               fields: [String: String] = [:], to req: inout URLRequest) throws {
        let boundary = "coco-\(UUID().uuidString)"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        for (name, value) in fields {   // plain text parts, e.g. language=zh
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        for file in files {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(field)\"; filename=\"\(file.lastPathComponent)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: \(type)\r\n\r\n".data(using: .utf8)!)
            body.append(try Data(contentsOf: file))
            body.append("\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body
    }

    // your recording (wav) in -> text + who said it, via the server's /transcribe
    //   speaker: "user" | "other" | "unknown" (no fingerprint yet, too short, ...); score: 0.82 or nil
    struct Transcript: Codable {
        let text: String
        var speaker: String?
        var score: Double?
    }

    static func transcribe(_ fileURL: URL) async throws -> Transcript {
        var req = post("transcribe")
        try attach([fileURL], field: "audio", type: "audio/wav", fields: ["language": language], to: &req)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Transcript.self, from: data)
    }

}
