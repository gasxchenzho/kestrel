import Foundation

/// Settings shared by the app and the command-line tool.
public struct KestrelConfig: Codable, Equatable, Sendable {
    public var profiles: [ProviderProfile]
    public var selectedProfile: String
    public var mode: AgentMode
    /// When on, commands are shown but nothing is clicked or typed.
    public var dryRun: Bool
    /// BCP 47 language for voice input, for example "zh-CN" or "en-US".
    public var speechLocale: String
    public var speakReplies: Bool
    /// Pointer speed in screen points per second.
    public var mouseSpeed: Double
    /// Set once the first-run setup has been finished or skipped.
    public var onboarded: Bool?
    /// Kestrel has an icon in the Dock (on unless switched off); off, it lives only in the menu bar.
    public var showInDock: Bool?

    public static let demoProfileID = "Demo (no model)"

    /// What a fresh install starts with: the demo selected, and one profile for each route
    /// people are most likely to have. More with `kestrel-cli add <preset>` or in Settings.
    public static var standard: KestrelConfig {
        let starters = ["codex", "anthropic", "openai", "openrouter", "vllm", "ollama"].compactMap { Presets.find($0) }.map { Presets.profile(from: $0) }
        return KestrelConfig(
            profiles: [ProviderProfile(id: demoProfileID, format: .openai, baseURL: "http://localhost", model: "demo")] + starters,
            selectedProfile: demoProfileID,
            mode: .drive,
            dryRun: false,
            speechLocale: Locale.preferredLanguages.first ?? "en-US",
            speakReplies: false,
            mouseSpeed: 2400
        )
    }

    public var current: ProviderProfile? {
        profiles.first { $0.id == selectedProfile } ?? profiles.first
    }

    public static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Kestrel", isDirectory: true)
    }

    public static var fileURL: URL { directory.appendingPathComponent("config.json") }

    public static func load() -> KestrelConfig {
        guard let data = try? Data(contentsOf: fileURL),
              let config = try? JSONDecoder().decode(KestrelConfig.self, from: data) else { return .standard }
        return config
    }

    public func save() throws {
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: Self.fileURL, options: .atomic)
    }
}

/// Model keys live in one file only the user can read (mode 0600), next to the config.
///
/// Not the login keychain: macOS ties a keychain item to the program that stored it, so the
/// app asking for a key stored by kestrel-cli (or by its own previous build, when the app is
/// signed ad hoc) brings up a password dialog every time.
public enum KeyStore {
    public static var fileURL: URL {
        KestrelConfig.fileURL.deletingLastPathComponent().appendingPathComponent("keys.json")
    }

    private static func load() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let keys = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return keys
    }

    public static func read(profile: String) -> String? {
        if let env = ProcessInfo.processInfo.environment["KESTREL_API_KEY"], !env.isEmpty { return env }
        return load()[profile]
    }

    @discardableResult
    public static func write(profile: String, key: String) -> Bool {
        var keys = load()
        if key.isEmpty { keys.removeValue(forKey: profile) } else { keys[profile] = key }
        let manager = FileManager.default
        let folder = fileURL.deletingLastPathComponent()
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(keys)
            // Created with its final permissions, so the key is never readable by others.
            let temporary = folder.appendingPathComponent(".keys-\(UUID().uuidString)")
            guard manager.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return false }
            _ = try manager.replaceItemAt(fileURL, withItemAt: temporary)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return true
        } catch {
            return false
        }
    }

    public static func has(profile: String) -> Bool { load()[profile] != nil }
}

/// Appends one JSON object per line to a file under the config directory.
public final class RunLog: @unchecked Sendable {
    private let handle: FileHandle?
    private let lock = NSLock()
    public let url: URL

    public init(name: String = "runs") {
        let dir = KestrelConfig.directory.appendingPathComponent("logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        url = dir.appendingPathComponent("\(name)-\(formatter.string(from: Date())).jsonl")
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
    }

    public func write(_ fields: [String: Any]) {
        var record = fields
        record["t"] = ISO8601DateFormatter().string(from: Date())
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
        lock.withLock {
            handle?.write(data)
            handle?.write(Data("\n".utf8))
        }
    }
}
