import XCTest
@testable import KestrelCore

final class ProviderTests: XCTestCase {
    func testPresetsMakeUsableProfiles() throws {
        for preset in Presets.all where preset.format != .codex {
            let profile = Presets.profile(from: preset, model: "some-model")
            XCTAssertNoThrow(try RequestBuilder.endpoint(for: profile), preset.id)
            XCTAssertEqual(profile.model, "some-model")
        }
        XCTAssertEqual(Set(Presets.all.map(\.id)).count, Presets.all.count)
    }

    func testModelHabits() {
        XCTAssertEqual(Presets.habits(ofModel: "Qwen4-35B-A3B").coords, .norm1000)
        XCTAssertEqual(Presets.habits(ofModel: "Qwen4-35B-A3B").dialect, .tools)
        XCTAssertEqual(Presets.habits(ofModel: "claude-opus-5-5").coords, .pixels)
        XCTAssertEqual(Presets.habits(ofModel: "claude-opus-5-5").dialect, .lines)
        let qwen = Presets.profile(from: Presets.find("vllm")!, model: "qwen4-35b-a3b")
        XCTAssertTrue(qwen.usesTools)
        XCTAssertEqual(qwen.keyOptional, true)
    }

    func testStandardConfigHasNothingPrivate() {
        let config = KestrelConfig.standard
        XCTAssertEqual(config.selectedProfile, KestrelConfig.demoProfileID)
        for profile in config.profiles {
            let host = URL(string: profile.baseURL)?.host ?? ""
            XCTAssertFalse(host.hasPrefix("10.") || host.hasPrefix("192.168."), profile.id)
        }
    }

    func testOpenAIPresetSendsMaxCompletionTokens() {
        let profile = Presets.profile(from: Presets.find("openai")!, model: "m")
        let body = RequestBuilder.body(profile: profile, request: ModelRequest(system: "s", turns: [ChatTurn(role: .user, text: "hi")]))
        XCTAssertNil(body["max_tokens"])
        XCTAssertEqual(body["max_completion_tokens"] as? Int, 2048)
    }

    func testLocalServerNeedsNoKeyHeader() throws {
        let profile = Presets.profile(from: Presets.find("ollama")!, model: "m")
        let request = try RequestBuilder.urlRequest(profile: profile, apiKey: "", request: ModelRequest(system: "s", turns: [ChatTurn(role: .user, text: "hi")]))
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func testCodexEventLines() {
        let message = CodexCLIClient.decode(line: #"{"type":"item.completed","item":{"id":"item_0","type":"agent_message","text":"click 1132 717"}}"#)
        XCTAssertEqual(message, [.text("click 1132 717\n")])
        let done = CodexCLIClient.decode(line: #"{"type":"turn.completed","usage":{"input_tokens":13850,"cached_input_tokens":9472,"output_tokens":10}}"#)
        XCTAssertEqual(done, [.usage(input: 13850, output: 10), .stop(reason: "stop")])
        XCTAssertEqual(CodexCLIClient.decode(line: #"{"type":"error","message":"not signed in"}"#), [.error("not signed in")])
        XCTAssertEqual(CodexCLIClient.decode(line: #"{"type":"item.completed","item":{"type":"reasoning","text":"thinking"}}"#), [])
        XCTAssertEqual(CodexCLIClient.decode(line: "not json"), [])
    }

    func testCodexRunsReadOnlyWithoutUserConfig() {
        let arguments = CodexCLIClient.arguments(model: "", image: "/tmp/s.jpg")
        for needed in ["exec", "--ignore-user-config", "--ignore-rules", "--ephemeral", "read-only", "--json"] {
            XCTAssertTrue(arguments.contains(needed), needed)
        }
        XCTAssertFalse(arguments.contains("--model"))
        XCTAssertEqual(arguments.last, "-")
        let prompt = CodexCLIClient.prompt(for: ModelRequest(system: "RULES", turns: [
            ChatTurn(role: .user, text: "open mail"), ChatTurn(role: .assistant, text: "click 1 2"), ChatTurn(role: .user, text: "screen now"),
        ]))
        XCTAssertTrue(prompt.contains("RULES") && prompt.contains("open mail") && prompt.contains("click 1 2") && prompt.hasSuffix("Write your commands now."))
    }
}
