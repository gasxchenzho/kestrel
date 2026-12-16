import XCTest
@testable import KestrelCore

final class WireTests: XCTestCase {
    func testSSEPayload() {
        XCTAssertEqual(SSE.payload(fromLine: "data: {\"a\":1}"), "{\"a\":1}")
        XCTAssertEqual(SSE.payload(fromLine: "data:{\"a\":1}"), "{\"a\":1}")
        XCTAssertNil(SSE.payload(fromLine: "event: message_start"))
        XCTAssertNil(SSE.payload(fromLine: ": keep-alive"))
    }

    func testOpenAIDecode() {
        XCTAssertEqual(SSE.decode(#"{"choices":[{"delta":{"content":"click 1"},"finish_reason":null}]}"#, format: .openai), [.text("click 1")])
        XCTAssertEqual(SSE.decode(#"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#, format: .openai), [.stop(reason: "stop")])
        XCTAssertEqual(SSE.decode(#"{"choices":[{"delta":{"reasoning_content":"hmm","content":null}}]}"#, format: .openai), [])
        XCTAssertEqual(SSE.decode("[DONE]", format: .openai), [])
        XCTAssertEqual(SSE.decode(#"{"error":{"message":"bad key","type":"auth"}}"#, format: .openai), [.error("bad key")])
        XCTAssertEqual(SSE.decode(#"{"choices":[],"usage":{"prompt_tokens":900,"completion_tokens":12}}"#, format: .openai), [.usage(input: 900, output: 12)])
    }

    func testAnthropicDecode() {
        XCTAssertEqual(SSE.decode(#"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hello"}}"#, format: .anthropic), [.text("Hello")])
        XCTAssertEqual(SSE.decode(#"{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"x"}}"#, format: .anthropic), [])
        XCTAssertEqual(SSE.decode(#"{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":12}}"#, format: .anthropic),
                       [.usage(input: 0, output: 12), .stop(reason: "end_turn")])
        XCTAssertEqual(SSE.decode(#"{"type":"message_start","message":{"usage":{"input_tokens":10,"cache_read_input_tokens":90}}}"#, format: .anthropic), [.usage(input: 100, output: 0)])
        XCTAssertEqual(SSE.decode(#"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#, format: .anthropic), [.error("Overloaded")])
        XCTAssertEqual(SSE.decode(#"{"type":"ping"}"#, format: .anthropic), [])
    }

    func testEndpoints() throws {
        func url(_ format: WireFormat, _ base: String) throws -> String {
            try RequestBuilder.endpoint(for: ProviderProfile(id: "p", format: format, baseURL: base, model: "m")).absoluteString
        }
        XCTAssertEqual(try url(.openai, "http://192.0.2.10:8000/v1"), "http://192.0.2.10:8000/v1/chat/completions")
        XCTAssertEqual(try url(.openai, "https://gateway.example.com/model/v1/"), "https://gateway.example.com/model/v1/chat/completions")
        XCTAssertEqual(try url(.anthropic, "https://gateway.example.com/model"), "https://gateway.example.com/model/v1/messages")
        XCTAssertEqual(try url(.anthropic, "https://api.anthropic.com/v1"), "https://api.anthropic.com/v1/messages")
        XCTAssertThrowsError(try url(.openai, "not a url"))
    }

    func testOpenAIBody() throws {
        let profile = ProviderProfile(id: "q", format: .openai, baseURL: "http://h/v1", model: "qwen4-35b-a3b",
                                      maxTokens: 800, extraBodyJSON: #"{"reasoning_effort":"none"}"#)
        let request = ModelRequest(system: "sys", turns: [
            ChatTurn(role: .user, text: "hi", imageJPEG: Data([1, 2, 3])),
            ChatTurn(role: .assistant, text: "click 1 2"),
        ])
        let urlRequest = try RequestBuilder.urlRequest(profile: profile, apiKey: "k", request: request)
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "Authorization"), "Bearer k")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(urlRequest.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "qwen4-35b-a3b")
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual(body["reasoning_effort"] as? String, "none")
        XCTAssertNil(body["temperature"])
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 3)
        XCTAssertEqual(messages[0]["role"] as? String, "system")
        let parts = try XCTUnwrap(messages[1]["content"] as? [[String: Any]])
        XCTAssertEqual(parts[0]["type"] as? String, "image_url")
        XCTAssertEqual((parts[0]["image_url"] as? [String: Any])?["url"] as? String, "data:image/jpeg;base64,AQID")
        XCTAssertEqual(parts[1]["text"] as? String, "hi")
        XCTAssertEqual(messages[2]["content"] as? String, "click 1 2")
    }

    func testAnthropicBody() throws {
        let profile = ProviderProfile(id: "c", format: .anthropic, baseURL: "https://api.anthropic.com", model: "claude-opus-5-5",
                                      effort: "low", apiVersion: "2026-10-21",
                                      extraHeaders: ["anthropic-beta": "server-side-fallback-2026-07-01"],
                                      extraBodyJSON: #"{"fallbacks":"default"}"#)
        let request = ModelRequest(system: "sys", turns: [ChatTurn(role: .user, text: "hi", imageJPEG: Data([1, 2, 3]))])
        let urlRequest = try RequestBuilder.urlRequest(profile: profile, apiKey: "k", request: request)
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "x-api-key"), "k")
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(urlRequest.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
        XCTAssertNil(urlRequest.value(forHTTPHeaderField: "Authorization"))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(urlRequest.httpBody)) as? [String: Any])
        XCTAssertEqual((body["output_config"] as? [String: Any])?["effort"] as? String, "low")
        XCTAssertEqual(body["fallbacks"] as? String, "default")
        XCTAssertNil(body["thinking"])
        XCTAssertNil(body["temperature"])
        let system = try XCTUnwrap(body["system"] as? [[String: Any]])
        XCTAssertEqual(system[0]["text"] as? String, "sys")
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        let content = try XCTUnwrap(messages[0]["content"] as? [[String: Any]])
        XCTAssertEqual(content[0]["type"] as? String, "image")
        XCTAssertEqual((content[0]["source"] as? [String: Any])?["data"] as? String, "AQID")
        XCTAssertEqual(content[1]["text"] as? String, "hi")
    }
}
