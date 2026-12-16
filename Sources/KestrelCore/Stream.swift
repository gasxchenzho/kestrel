import Foundation

/// Turns streamed text pieces into complete lines, so a command can run the moment
/// the model finishes writing it.
public struct LineAssembler: Sendable {
    private var buffer = ""
    public init() {}

    public mutating func feed(_ delta: String) -> [String] {
        buffer += delta
        var lines: [String] = []
        while let newline = buffer.firstIndex(where: { $0.isNewline }) {
            lines.append(String(buffer[..<newline]))
            buffer = String(buffer[buffer.index(after: newline)...])
        }
        return lines
    }

    /// The unfinished last line, once the stream has ended.
    public mutating func flush() -> String? {
        defer { buffer = "" }
        return buffer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : buffer
    }
}

public enum WireFormat: String, Codable, Sendable, CaseIterable {
    /// POST {base}/chat/completions, the OpenAI chat format (Qwen, OpenRouter, most gateways).
    case openai
    /// POST {base}/v1/messages, the Anthropic Messages format (Claude).
    case anthropic
    /// No HTTP: each step runs the Codex command-line tool, signed in with a ChatGPT plan.
    case codex
}

public enum StreamEvent: Equatable, Sendable {
    case text(String)
    /// A piece of a function call. Pieces with the same index belong together; the
    /// arguments arrive as fragments of one JSON object.
    case toolCall(index: Int, id: String?, name: String?, arguments: String)
    case stop(reason: String?)
    case usage(input: Int, output: Int)
    case error(String)
}

public enum SSE {
    /// The JSON after "data:" on a server-sent-event line, nil for every other line.
    public static func payload(fromLine line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let value = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    public static func decode(_ payload: String, format: WireFormat) -> [StreamEvent] {
        if payload == "[DONE]" { return [] }
        guard let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        if let error = object["error"] {
            if let dict = error as? [String: Any], let message = dict["message"] as? String {
                return [.error(message)]
            }
            return [.error(String(describing: error))]
        }
        switch format {
        case .openai:
            var events: [StreamEvent] = []
            if let choices = object["choices"] as? [[String: Any]], let choice = choices.first {
                if let delta = choice["delta"] as? [String: Any] {
                    if let content = delta["content"] as? String, !content.isEmpty {
                        events.append(.text(content))
                    }
                    for call in delta["tool_calls"] as? [[String: Any]] ?? [] {
                        let function = call["function"] as? [String: Any]
                        events.append(.toolCall(index: call["index"] as? Int ?? 0, id: call["id"] as? String,
                                                name: function?["name"] as? String,
                                                arguments: function?["arguments"] as? String ?? ""))
                    }
                }
                if let reason = choice["finish_reason"] as? String {
                    events.append(.stop(reason: reason))
                }
            }
            if let usage = object["usage"] as? [String: Any] {
                events.append(.usage(input: usage["prompt_tokens"] as? Int ?? 0, output: usage["completion_tokens"] as? Int ?? 0))
            }
            return events
        case .codex:
            return []
        case .anthropic:
            switch object["type"] as? String {
            case "content_block_delta":
                if let delta = object["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                   let text = delta["text"] as? String, !text.isEmpty {
                    return [.text(text)]
                }
                return []
            case "message_start":
                if let message = object["message"] as? [String: Any], let usage = message["usage"] as? [String: Any] {
                    let input = (usage["input_tokens"] as? Int ?? 0)
                        + (usage["cache_read_input_tokens"] as? Int ?? 0)
                        + (usage["cache_creation_input_tokens"] as? Int ?? 0)
                    return [.usage(input: input, output: 0)]
                }
                return []
            case "message_delta":
                var events: [StreamEvent] = []
                if let usage = object["usage"] as? [String: Any], let output = usage["output_tokens"] as? Int {
                    events.append(.usage(input: 0, output: output))
                }
                if let delta = object["delta"] as? [String: Any], let reason = delta["stop_reason"] as? String {
                    events.append(.stop(reason: reason))
                }
                return events
            default:
                return []
            }
        }
    }
}
