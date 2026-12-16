import Foundation
import KestrelCore
import Speech

enum SelfTest {
    static func run() async {
        let config = KestrelConfig.load()
        guard let profile = config.current else {
            print("profile: none selected")
            return
        }
        print("profile: \(profile.id)  (\(profile.usesTools ? "function calls" : "text commands"))")

        let began = Date()
        print("key: \(ModelClients.keyStatus(for: profile)) (\(Int(Date().timeIntervalSince(began) * 1000)) ms)")

        if profile.id != KestrelConfig.demoProfileID {
            var plain = profile
            plain.dialect = .lines
            let sent = Date()
            var text = ""
            do {
                let client = try ModelClients.make(for: plain)
                let request = ModelRequest(system: "Answer in five words or fewer.", turns: [ChatTurn(role: .user, text: "Say hello.")])
                for try await event in client.stream(request) {
                    if case .text(let delta) = event { text += delta }
                    if case .error(let message) = event { throw ModelError.api(message) }
                }
                print("model: answered in \(Int(Date().timeIntervalSince(sent) * 1000)) ms: \(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))")
            } catch {
                print("model: FAILED: \(error.localizedDescription.prefix(300))")
            }
        }

        if let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: config.speechLocale)) {
            let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
            let status = await AssetInventory.status(forModules: [transcriber])
            print("speech: \(config.speechLocale) is supported as \(locale.identifier); recognition model: \(status)")
        } else {
            print("speech: \(config.speechLocale) is NOT supported on this Mac")
        }
    }
}
