import Foundation

public enum CoordConvention: String, Codable, Sendable, CaseIterable {
    /// Pixels of the screenshot that was sent (Claude).
    case pixels
    /// 0...1000 across the width and the height (Qwen-VL, Gemini).
    case norm1000
    /// 0...1 across the width and the height.
    case norm1
}

/// How the model is asked to express actions.
public enum Dialect: String, Codable, Sendable, CaseIterable {
    /// Plain text, one command per line; each line runs as soon as it is written. Works with any model.
    case lines
    /// Function calling with one `computer_use` tool, the format GUI models such as Qwen are trained on.
    case tools
}

/// One way of reaching one model: where, in which format, and how it names points.
public struct ProviderProfile: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var format: WireFormat
    /// Anthropic format: the address before "/v1/messages". OpenAI format: the address before "/chat/completions".
    public var baseURL: String
    public var model: String
    public var coords: CoordConvention
    /// Nil means `.lines`.
    public var dialect: Dialect?
    /// Longest side of the screenshots sent, in pixels.
    public var maxImageEdge: Int
    public var maxTokens: Int
    /// Anthropic only: output_config.effort (low, medium, high ...). Lower answers sooner.
    public var effort: String?
    /// Anthropic only: thinking.type, for models that accept a value other than the default.
    public var thinking: String?
    /// Anthropic only: the anthropic-version header.
    public var apiVersion: String?
    public var extraHeaders: [String: String]?
    /// A JSON object merged into the request body last (for example {"enable_thinking": false}).
    public var extraBodyJSON: String?
    /// Environment variables looked at when no key is stored for this profile, e.g. OPENAI_API_KEY.
    public var keyEnv: [String]?
    /// True for servers that take no key (a model on your own machine).
    public var keyOptional: Bool?

    public init(id: String, format: WireFormat, baseURL: String, model: String,
                coords: CoordConvention = .pixels, dialect: Dialect? = nil, maxImageEdge: Int = 1280, maxTokens: Int = 4096,
                effort: String? = nil, thinking: String? = nil, apiVersion: String? = nil,
                extraHeaders: [String: String]? = nil, extraBodyJSON: String? = nil, keyEnv: [String]? = nil, keyOptional: Bool? = nil) {
        self.id = id
        self.format = format
        self.baseURL = baseURL
        self.model = model
        self.coords = coords
        self.dialect = dialect
        self.maxImageEdge = maxImageEdge
        self.maxTokens = maxTokens
        self.effort = effort
        self.thinking = thinking
        self.apiVersion = apiVersion
        self.extraHeaders = extraHeaders
        self.extraBodyJSON = extraBodyJSON
        self.keyEnv = keyEnv
        self.keyOptional = keyOptional
    }

    /// Function calling is implemented for the OpenAI format; everything else uses lines.
    public var usesTools: Bool { dialect == .tools && format == .openai }
}

public struct ToolCall: Equatable, Sendable {
    public var id: String
    public var name: String
    /// The arguments as the model wrote them (a JSON object).
    public var arguments: String
    public init(id: String, name: String, arguments: String) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }
}

public struct ToolResult: Equatable, Sendable {
    public var id: String
    public var text: String
    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

public struct ChatTurn: Equatable, Sendable {
    public enum Role: String, Sendable { case user, assistant }
    public var role: Role
    public var text: String
    /// A JPEG screenshot shown before the text (user turns only).
    public var imageJPEG: Data?
    /// Assistant turns: the tool calls that were run.
    public var toolCalls: [ToolCall]
    /// User turns: what came of the calls in the assistant turn before.
    public var toolResults: [ToolResult]

    public init(role: Role, text: String, imageJPEG: Data? = nil, toolCalls: [ToolCall] = [], toolResults: [ToolResult] = []) {
        self.role = role
        self.text = text
        self.imageJPEG = imageJPEG
        self.toolCalls = toolCalls
        self.toolResults = toolResults
    }
}

public struct ModelRequest: Sendable {
    public var system: String
    public var turns: [ChatTurn]
    public init(system: String, turns: [ChatTurn]) {
        self.system = system
        self.turns = turns
    }
}

public enum ModelError: Error, LocalizedError, Equatable {
    case badURL(String)
    case http(status: Int, body: String)
    case api(String)
    case missingKey(String)
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .badURL(let url): return "Not a valid address: \(url)"
        case .http(let status, let body): return "The model service answered \(status): \(body)"
        case .api(let message): return "The model service reported: \(message)"
        case .missingKey(let profile): return "No API key is stored for \(profile). Add one in Settings."
        case .unavailable(let why): return why
        }
    }
}

public protocol ModelClient: Sendable {
    func stream(_ request: ModelRequest) -> AsyncThrowingStream<StreamEvent, Error>
}

public enum RequestBuilder {
    public static func endpoint(for profile: ProviderProfile) throws -> URL {
        var base = profile.baseURL.trimmingCharacters(in: .whitespaces)
        while base.hasSuffix("/") { base.removeLast() }
        let path: String
        switch profile.format {
        case .openai: path = base.hasSuffix("/chat/completions") ? "" : "/chat/completions"
        case .anthropic:
            if base.hasSuffix("/messages") { path = "" } else if base.hasSuffix("/v1") { path = "/messages" } else { path = "/v1/messages" }
        case .codex:
            throw ModelError.badURL("the Codex route has no address")
        }
        guard let url = URL(string: base + path), url.scheme == "https" || url.scheme == "http" else {
            throw ModelError.badURL(profile.baseURL)
        }
        return url
    }

    public static func body(profile: ProviderProfile, request: ModelRequest) -> [String: Any] {
        var body: [String: Any] = ["model": profile.model, "stream": true, "max_tokens": profile.maxTokens]
        switch profile.format {
        case .openai:
            var messages: [[String: Any]] = [["role": "system", "content": request.system]]
            for turn in request.turns {
                for result in turn.toolResults {
                    messages.append(["role": "tool", "tool_call_id": result.id, "content": result.text])
                }
                if !turn.toolCalls.isEmpty {
                    messages.append([
                        "role": "assistant",
                        "content": turn.text.isEmpty ? NSNull() : turn.text as Any,
                        "tool_calls": turn.toolCalls.map { call -> [String: Any] in
                            ["id": call.id, "type": "function", "function": ["name": call.name, "arguments": call.arguments]]
                        },
                    ])
                    continue
                }
                if let image = turn.imageJPEG {
                    messages.append(["role": turn.role.rawValue, "content": [
                        ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + image.base64EncodedString()]],
                        ["type": "text", "text": turn.text],
                    ] as [[String: Any]]])
                } else {
                    messages.append(["role": turn.role.rawValue, "content": turn.text])
                }
            }
            body["messages"] = messages
            // Token counts arrive in the last stream event.
            body["stream_options"] = ["include_usage": true]
            if profile.usesTools {
                body["tools"] = [ComputerTool.schema(convention: profile.coords)]
                // Every answer must be an action; saying something is an action too.
                body["tool_choice"] = "required"
            }
        case .codex:
            break
        case .anthropic:
            // The instructions never change during a session: mark them cacheable.
            body["system"] = [["type": "text", "text": request.system, "cache_control": ["type": "ephemeral"]] as [String: Any]]
            var messages: [[String: Any]] = []
            for turn in request.turns {
                var content: [[String: Any]] = []
                if let image = turn.imageJPEG {
                    content.append(["type": "image", "source": [
                        "type": "base64", "media_type": "image/jpeg", "data": image.base64EncodedString(),
                    ]])
                }
                content.append(["type": "text", "text": turn.text])
                messages.append(["role": turn.role.rawValue, "content": content])
            }
            body["messages"] = messages
            if let effort = profile.effort, !effort.isEmpty { body["output_config"] = ["effort": effort] }
            if let thinking = profile.thinking, !thinking.isEmpty { body["thinking"] = ["type": thinking] }
        }
        if let extra = profile.extraBodyJSON, let data = extra.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            // A null value removes a field, for services that reject one we send by default.
            for (key, value) in object {
                if value is NSNull { body.removeValue(forKey: key) } else { body[key] = value }
            }
        }
        return body
    }

    public static func urlRequest(profile: ProviderProfile, apiKey: String, request: ModelRequest) throws -> URLRequest {
        var urlRequest = URLRequest(url: try endpoint(for: profile))
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 120
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        switch profile.format {
        case .openai, .codex:
            // A local server may take no key at all.
            if !apiKey.isEmpty { urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        case .anthropic:
            urlRequest.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            urlRequest.setValue(profile.apiVersion ?? "2023-06-01", forHTTPHeaderField: "anthropic-version")
        }
        for (name, value) in profile.extraHeaders ?? [:] { urlRequest.setValue(value, forHTTPHeaderField: name) }
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body(profile: profile, request: request))
        return urlRequest
    }
}

/// Talks to a real model service over HTTPS with server-sent events.
public final class HTTPModelClient: ModelClient {
    private let profile: ProviderProfile
    private let apiKey: String
    private let session: URLSession

    public init(profile: ProviderProfile, apiKey: String, session: URLSession? = nil) {
        self.profile = profile
        self.apiKey = apiKey
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 120
            config.httpMaximumConnectionsPerHost = 4
            self.session = URLSession(configuration: config)
        }
    }

    public func stream(_ request: ModelRequest) -> AsyncThrowingStream<StreamEvent, Error> {
        let profile = self.profile, apiKey = self.apiKey, session = self.session
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try RequestBuilder.urlRequest(profile: profile, apiKey: apiKey, request: request)
                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard status == 200 else {
                        var collected = Data()
                        for try await byte in bytes {
                            collected.append(byte)
                            if collected.count >= 2000 { break }
                        }
                        throw ModelError.http(status: status, body: String(decoding: collected, as: UTF8.self))
                    }
                    for try await line in bytes.lines {
                        guard let payload = SSE.payload(fromLine: line) else { continue }
                        for event in SSE.decode(payload, format: profile.format) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Plays back fixed answers, piece by piece. Used by the demo mode and the tests.
public final class ScriptedModelClient: ModelClient, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String]
    private let chunkSize: Int
    private let chunkDelay: Duration
    public private(set) var requests: [ModelRequest] = []

    private var eventScripts: [[StreamEvent]] = []

    public init(answers: [String], chunkSize: Int = 7, chunkDelay: Duration = .milliseconds(5)) {
        self.answers = answers
        self.chunkSize = chunkSize
        self.chunkDelay = chunkDelay
    }

    /// Plays back raw stream events, one list per request (for tool-call answers).
    public init(events: [[StreamEvent]], chunkDelay: Duration = .milliseconds(2)) {
        self.answers = []
        self.eventScripts = events
        self.chunkSize = 7
        self.chunkDelay = chunkDelay
    }

    public func stream(_ request: ModelRequest) -> AsyncThrowingStream<StreamEvent, Error> {
        lock.lock()
        requests.append(request)
        let scripted: [StreamEvent]? = eventScripts.isEmpty ? nil : eventScripts.removeFirst()
        let answer = answers.isEmpty ? "done" : answers.removeFirst()
        lock.unlock()
        let chunkSize = self.chunkSize, chunkDelay = self.chunkDelay
        return AsyncThrowingStream { continuation in
            let task = Task {
                if let scripted {
                    for event in scripted where !Task.isCancelled {
                        continuation.yield(event)
                        try? await Task.sleep(for: chunkDelay)
                    }
                    continuation.finish()
                    return
                }
                var rest = Substring(answer)
                while !rest.isEmpty, !Task.isCancelled {
                    let piece = rest.prefix(chunkSize)
                    rest = rest.dropFirst(piece.count)
                    continuation.yield(.text(String(piece)))
                    try? await Task.sleep(for: chunkDelay)
                }
                continuation.yield(.stop(reason: "end_turn"))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requests.count
    }
}
