//
//  Voiceprint.swift
//  Coco
//
//  The voice check, ON THE PHONE. Is this voice the user's?
//
//    voice clip (16 kHz wav) -> VoiceprintModel -> 192 numbers (the "fingerprint")
//    compare with the user's saved fingerprint -> score 0...1 -> >= 0.35 = the user
//
//  The model is the same SpeechBrain ECAPA the server used before (converted with
//  server/tools/export_voiceprint_coreml.py, same numbers). The user's fingerprint is kept
//  in the iPhone's Keychain, "this device only": it never leaves the phone (not even
//  to iCloud). The server only ever gets the result ("user" / "other").
//  Why: voice = biometric data (GDPR Art. 9, PIPL), see DIARY 8 Dec.
//

import AVFoundation
import CoreML
import Foundation
import Security

enum Voiceprint {
    // same cut-off as on the server (tested 23 Nov: others <= 0.31, me >= 0.37)
    static let threshold: Float = 0.35
    static let minSeconds = 1.0        // shorter = too unreliable -> "unknown"
    static let maxSeconds = 30.0       // the model takes 1-30 s

    struct Check { let speaker: String; let score: Double? }   // speaker: "user" / "other" / "unknown"

    // ── the model (loaded once, on first use) ──
    private static let model: MLModel? = {
        guard let url = Bundle.main.url(forResource: "VoiceprintModel", withExtension: "mlmodelc") else { return nil }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly   // the CPU gives exactly the server's numbers (GPU paths differed on the Mac)
        return try? MLModel(contentsOf: url, configuration: config)
    }()

    static var isSetUp: Bool { Keychain.load() != nil }

    // clip -> fingerprint (length 1). Slow-ish (~0.3 s), so call it off the main thread
    static func fingerprint(of clip: URL) throws -> [Float] {
        var samples = try loadSamples(clip)
        guard Double(samples.count) >= minSeconds * 16_000 else { throw VPError.tooShort }
        samples = Array(samples.prefix(Int(maxSeconds * 16_000)))
        guard let model else { throw VPError.noModel }

        let input = try MLMultiArray(shape: [1, NSNumber(value: samples.count)], dataType: .float32)
        let ptr = input.dataPointer.bindMemory(to: Float.self, capacity: samples.count)
        for i in 0..<samples.count { ptr[i] = samples[i] }

        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio": input]))
        guard let arr = out.featureValue(for: "fingerprint")?.multiArrayValue else { throw VPError.noModel }
        return normalized((0..<arr.count).map { arr[$0].floatValue })
    }

    // set up: a few clips of the user -> average fingerprint -> Keychain
    static func setUp(with clips: [URL]) throws {
        let prints = try clips.map { try fingerprint(of: $0) }
        var mean = [Float](repeating: 0, count: prints[0].count)
        for p in prints { for i in mean.indices { mean[i] += p[i] } }
        guard Keychain.save(normalized(mean)) else { throw VPError.keychain }
    }

    // one clip -> user or someone else. Never throws: problems -> "unknown" (counts as the user, so nothing breaks)
    static func check(_ clip: URL) -> Check {
        guard let saved = Keychain.load() else { return Check(speaker: "unknown", score: nil) }
        guard let fp = try? fingerprint(of: clip) else { return Check(speaker: "unknown", score: nil) }
        let score = zip(fp, saved).reduce(0) { $0 + $1.0 * $1.1 }   // cosine (both have length 1)
        return Check(speaker: score >= threshold ? "user" : "other", score: (Double(score) * 1000).rounded() / 1000)
    }

    static func forget() { Keychain.delete() }

    // ── helpers ──

    enum VPError: LocalizedError {
        case tooShort, noModel, keychain
        var errorDescription: String? {
            switch self {
            case .tooShort: return tr("Recording too short, please say a full sentence.", "录音太短，请说一整句话。")
            case .noModel:  return tr("The voice check couldn't start on this phone.", "这部手机上无法启动声纹识别。")
            case .keychain: return tr("Couldn't save the fingerprint on this phone.", "无法在这部手机上保存声纹。")
            }
        }
    }

    private static func normalized(_ v: [Float]) -> [Float] {
        let n = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return n > 0 ? v.map { $0 / n } : v
    }

    // wav file -> samples, 16 kHz mono, -1...1 (our recordings already are; others get converted)
    private static func loadSamples(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let inFormat = file.processingFormat
        guard let inBuf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return [] }
        try file.read(into: inBuf)
        if inFormat.sampleRate == 16_000, inFormat.channelCount == 1, let ch = inBuf.floatChannelData {
            return Array(UnsafeBufferPointer(start: ch[0], count: Int(inBuf.frameLength)))
        }
        let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        guard let conv = AVAudioConverter(from: inFormat, to: outFormat),
              let outBuf = AVAudioPCMBuffer(pcmFormat: outFormat,
                  frameCapacity: AVAudioFrameCount(Double(inBuf.frameLength) * 16_000 / inFormat.sampleRate) + 1024)
        else { return [] }
        var given = false
        var err: NSError?
        conv.convert(to: outBuf, error: &err) { _, status in
            if given { status.pointee = .endOfStream; return nil }
            given = true; status.pointee = .haveData; return inBuf
        }
        if let err { throw err }
        return Array(UnsafeBufferPointer(start: outBuf.floatChannelData![0], count: Int(outBuf.frameLength)))
    }

    // the fingerprint in the Keychain: this device only, only while unlocked, no iCloud
    private enum Keychain {
        static let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                          kSecAttrService as String: "coco.voiceprint",
                                          kSecAttrAccount as String: "user"]
        static func save(_ v: [Float]) -> Bool {
            delete()
            var q = base
            q[kSecValueData as String] = v.withUnsafeBufferPointer { Data(buffer: $0) }
            q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
        }
        static func load() -> [Float]? {
            var q = base
            q[kSecReturnData as String] = true
            var out: AnyObject?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
            return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        static func delete() { SecItemDelete(base as CFDictionary) }
    }
}
