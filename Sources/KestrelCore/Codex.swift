import Foundation

/// Uses a ChatGPT plan instead of an API key: every step runs the Codex command-line tool
/// (`codex exec`) once, with the newest screenshot attached, and reads its answer.
///
/// The tool is kept on a short leash: a read-only sandbox, an empty working folder, the
/// user's Codex config and rules not loaded (so no MCP servers), nothing saved. Codex is a
/// coding agent with its own long instructions, so a step takes seconds, not a fraction of one.
public final class CodexCLIClient: ModelClient, @unchecked Sendable {
    private let profile: ProviderProfile
    private let executable: URL

    public static func locate(_ hint: String = "") -> URL? {
        var candidates: [String] = []
        if !hint.isEmpty { candidates.append((hint as NSString).expandingTildeInPath) }
        candidates += [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex-cli/bin/codex",
            "/opt/homebrew/bin/codex", "/usr/local/bin/codex",
            (("~/.local/bin/codex") as NSString).expandingTildeInPath,
        ]
        for folder in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") { candidates.append("\(folder)/codex") }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    /// `profile.baseURL` may hold the path of the `codex` program; empty means find it.
    public init(profile: ProviderProfile) throws {
        guard let found = Self.locate(profile.baseURL) else {
            throw ModelError.unavailable("The Codex command-line tool was not found. Install ChatGPT for Mac or `npm i -g @openai/codex`, then run `codex login`.")
        }
        self.profile = profile
        self.executable = found
    }

    /// The whole conversation as one prompt: Codex takes text and pictures, not chat turns.
    static func prompt(for request: ModelRequest) -> String {
        var parts = [
            "You are being used as the planner of a screen agent. Do not run shell commands, do not read or write files, do not search the web. Answer with text only, exactly as the instructions below say.",
            "=== INSTRUCTIONS ===\n" + request.system,
        ]
        let turns = request.turns
        if turns.count > 1 {
            let earlier = turns.dropLast().map { turn in (turn.role == .user ? "PERSON / SCREEN:\n" : "YOU ANSWERED:\n") + turn.text }
            parts.append("=== EARLIER IN THIS CONVERSATION ===\n" + earlier.joined(separator: "\n\n"))
        }
        if let last = turns.last {
            parts.append("=== NOW ===\n" + last.text + "\n\nThe attached picture is the current screenshot. Write your commands now.")
        }
        return parts.joined(separator: "\n\n")
    }

    static func arguments(model: String, image: String?) -> [String] {
        var arguments = ["exec", "--skip-git-repo-check", "--ignore-user-config", "--ignore-rules", "--sandbox", "read-only", "--ephemeral", "--json", "--color", "never"]
        if !model.isEmpty { arguments += ["--model", model] }
        if let image { arguments += ["--image", image] }
        arguments.append("-")   // the prompt comes on standard input
        return arguments
    }

    /// One line of `codex exec --json` output as stream events.
    static func decode(line: String) -> [StreamEvent] {
        guard let data = line.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String else { return [] }
        switch type {
        case "item.completed":
            guard let item = object["item"] as? [String: Any], item["type"] as? String == "agent_message",
                  let text = item["text"] as? String, !text.isEmpty else { return [] }
            return [.text(text.hasSuffix("\n") ? text : text + "\n")]
        case "turn.completed":
            let usage = object["usage"] as? [String: Any]
            return [.usage(input: usage?["input_tokens"] as? Int ?? 0, output: usage?["output_tokens"] as? Int ?? 0), .stop(reason: "stop")]
        case "turn.failed", "error":
            let message = ((object["error"] as? [String: Any])?["message"] as? String) ?? (object["message"] as? String) ?? "Codex failed"
            return [.error(message)]
        default:
            return []
        }
    }

    public func stream(_ request: ModelRequest) -> AsyncThrowingStream<StreamEvent, Error> {
        let executable = self.executable, model = profile.model
        return AsyncThrowingStream { continuation in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kestrel-codex-\(UUID().uuidString)", isDirectory: true)
            let process = Process()
            let task = Task.detached {
                defer { try? FileManager.default.removeItem(at: folder) }
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    var imagePath: String?
                    if let jpeg = request.turns.last(where: { $0.imageJPEG != nil })?.imageJPEG {
                        let file = folder.appendingPathComponent("screen.jpg")
                        try jpeg.write(to: file)
                        imagePath = file.path
                    }
                    process.executableURL = executable
                    process.arguments = Self.arguments(model: model, image: imagePath)
                    process.currentDirectoryURL = folder
                    let input = Pipe(), output = Pipe()
                    process.standardInput = input
                    process.standardOutput = output
                    process.standardError = FileHandle.nullDevice
                    try process.run()
                    input.fileHandleForWriting.write(Data(Self.prompt(for: request).utf8))
                    try? input.fileHandleForWriting.close()
                    var failed: String?
                    for try await line in output.fileHandleForReading.bytes.lines {
                        for event in Self.decode(line: line) {
                            if case .error(let message) = event { failed = message } else { continuation.yield(event) }
                        }
                    }
                    process.waitUntilExit()
                    if let failed {
                        continuation.finish(throwing: ModelError.api(failed))
                    } else if process.terminationStatus != 0, !Task.isCancelled {
                        continuation.finish(throwing: ModelError.api("codex exited with status \(process.terminationStatus). Is it signed in? Try `codex login`."))
                    } else {
                        continuation.finish()
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                if process.isRunning { process.terminate() }
                task.cancel()
            }
        }
    }
}
