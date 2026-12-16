import XCTest
@testable import KestrelCore

private final class StillScreen: ScreenProvider, @unchecked Sendable {
    func frame(settle: Bool) async throws -> Frame {
        Frame(jpeg: Data([7]), info: FrameInfo(imageWidth: 1000, imageHeight: 500, displayWidth: 2000, displayHeight: 1000))
    }
}

private final class Recorder: ActionPerformer, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [Action] = []
    var failOn: Action?
    var performed: [Action] { lock.withLock { log } }
    func perform(_ action: Action, frame: FrameInfo, convention: CoordConvention) async throws {
        if action == failOn { throw PerformError.blocked("a password field has focus") }
        lock.withLock { log.append(action) }
    }
}

private final class Says: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [AgentEvent] = []
    func add(_ event: AgentEvent) { lock.withLock { list.append(event) } }
    var says: [String] { lock.withLock { list.compactMap { if case .say(let t) = $0 { return t } else { return nil } } } }
    var dones: [String] { lock.withLock { list.compactMap { if case .done(let t) = $0 { return t } else { return nil } } } }
    var errors: [String] { lock.withLock { list.compactMap { if case .error(let t) = $0 { return t } else { return nil } } } }
}

final class ToolTests: XCTestCase {
    private func translate(_ json: String, last: Point2? = nil) -> ComputerTool.Translation {
        ComputerTool.translate(name: "computer_use", arguments: json, lastPoint: last)
    }

    func testTranslation() {
        XCTAssertEqual(translate(#"{"action": "left_click", "coordinate": [884, 893]}"#), .actions([.click(Point2(884, 893), button: .left, count: 1)]))
        XCTAssertEqual(translate(#"{"action":"double_click","coordinate":[1.5,2]}"#), .actions([.click(Point2(1.5, 2), button: .left, count: 2)]))
        XCTAssertEqual(translate(#"{"action":"right_click","coordinate":"(10, 20)"}"#), .actions([.click(Point2(10, 20), button: .right, count: 1)]))
        XCTAssertEqual(translate(#"{"action":"type","text":"你好\nworld"}"#), .actions([.type("你好\nworld")]))
        XCTAssertEqual(translate(#"{"action":"key","keys":["cmd","t"]}"#), .actions([.key("cmd+t")]))
        XCTAssertEqual(translate(#"{"action":"key","keys":["Command","Shift","Z"]}"#), .actions([.key("cmd+shift+z")]))
        XCTAssertEqual(translate(#"{"action":"key","keys":["enter"]}"#), .actions([.key("return")]))
        XCTAssertEqual(translate(#"{"action":"key","keys":["down","down","return"]}"#), .actions([.key("down"), .key("down"), .key("return")]))
        XCTAssertEqual(translate(#"{"action":"key","keys":"ctrl+c"}"#), .actions([.key("ctrl+c")]))
        XCTAssertEqual(translate(#"{"action":"scroll","coordinate":[500,500],"pixels":-5}"#), .actions([.scroll(at: Point2(500, 500), direction: .down, amount: 5)]))
        XCTAssertEqual(translate(#"{"action":"scroll","pixels":300}"#), .actions([.scroll(at: nil, direction: .up, amount: 3)]))
        XCTAssertEqual(translate(#"{"action":"wait","time":2}"#), .actions([.wait(2)]))
        XCTAssertEqual(translate(#"{"action":"open_app","text":"Safari"}"#), .actions([.open("Safari")]))
        XCTAssertEqual(translate(#"{"action":"annotate","coordinate":[3,4],"text":"here"}"#), .actions([.circle(Point2(3, 4), label: "here")]))
        XCTAssertEqual(translate(#"{"action":"answer","text":"有六个按钮。"}"#), .actions([.say("有六个按钮。")]))
        XCTAssertEqual(translate(#"{"action":"ask_user","text":"Send it?"}"#), .actions([.ask("Send it?")]))
        XCTAssertEqual(translate(#"{"action":"terminate","status":"success"}"#), .actions([.done("")]))
        XCTAssertEqual(translate(#"{"action":"left_click_drag","coordinate":[9,9]}"#, last: Point2(1, 1)), .actions([.drag(from: Point2(1, 1), to: Point2(9, 9))]))
        XCTAssertEqual(translate(#"{"action":"left_click_drag","start_coordinate":[2,2],"coordinate":[9,9]}"#), .actions([.drag(from: Point2(2, 2), to: Point2(9, 9))]))
    }

    func testInvalidCallsAreReported() {
        for bad in [#"{"action":"left_click"}"#, #"{"action":"fly"}"#, #"{"coordinate":[1,2]}"#, "not json", #"{"action":"key","keys":["bogus"]}"#, #"{"action":"type"}"#] {
            if case .invalid(let why) = translate(bad) {
                XCTAssertTrue(why.hasPrefix("error:"), why)
            } else {
                XCTFail("should be invalid: \(bad)")
            }
        }
    }

    func testToolCallStreamDecode() {
        let first = #"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_a","type":"function","function":{"name":"computer_use","arguments":""}}]}}]}"#
        XCTAssertEqual(SSE.decode(first, format: .openai), [.toolCall(index: 0, id: "call_a", name: "computer_use", arguments: "")])
        let piece = #"{"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\"action\": \"left"}}]}}]}"#
        XCTAssertEqual(SSE.decode(piece, format: .openai), [.toolCall(index: 0, id: nil, name: nil, arguments: "{\"action\": \"left")])
        XCTAssertEqual(SSE.decode(#"{"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#, format: .openai), [.stop(reason: "tool_calls")])
    }

    func testToolRequestBody() throws {
        let profile = ProviderProfile(id: "q", format: .openai, baseURL: "http://h/v1", model: "qwen4", coords: .norm1000, dialect: .tools)
        let request = ModelRequest(system: "sys", turns: [
            ChatTurn(role: .user, text: "open it", imageJPEG: Data([1])),
            ChatTurn(role: .assistant, text: "", toolCalls: [ToolCall(id: "c1", name: "computer_use", arguments: #"{"action":"left_click","coordinate":[1,2]}"#)]),
            ChatTurn(role: .user, text: "Screenshot", imageJPEG: Data([2]), toolResults: [ToolResult(id: "c1", text: "ok: click 1 2")]),
        ])
        let body = RequestBuilder.body(profile: profile, request: request)
        XCTAssertEqual(body["tool_choice"] as? String, "required")
        let tools = try XCTUnwrap(body["tools"] as? [[String: Any]])
        XCTAssertEqual((tools[0]["function"] as? [String: Any])?["name"] as? String, "computer_use")
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.map { $0["role"] as? String }, ["system", "user", "assistant", "tool", "user"])
        XCTAssertTrue(messages[2]["content"] is NSNull)
        let calls = try XCTUnwrap(messages[2]["tool_calls"] as? [[String: Any]])
        XCTAssertEqual(calls[0]["id"] as? String, "c1")
        XCTAssertEqual(messages[3]["tool_call_id"] as? String, "c1")
        XCTAssertEqual(messages[3]["content"] as? String, "ok: click 1 2")
        // The whole body must be valid JSON.
        XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: body))

        // The lines dialect sends no tools.
        var lines = profile
        lines.dialect = .lines
        XCTAssertNil(RequestBuilder.body(profile: lines, request: request)["tools"])
        // Function calling is not wired for the Anthropic format: it falls back to lines.
        let claude = ProviderProfile(id: "c", format: .anthropic, baseURL: "https://h", model: "m", dialect: .tools)
        XCTAssertFalse(claude.usesTools)
    }

    func testAgentRunsToolCallsAndKeepsTheConversationWellFormed() async throws {
        let model = ScriptedModelClient(events: [
            [   // two calls in one answer, the arguments split into pieces
                .toolCall(index: 0, id: "call_a", name: "computer_use", arguments: ""),
                .toolCall(index: 0, id: nil, name: nil, arguments: #"{"action": "left_cl"#),
                .toolCall(index: 0, id: nil, name: nil, arguments: #"ick", "coordinate": [500, 40]}"#),
                .toolCall(index: 1, id: "call_b", name: "computer_use", arguments: #"{"action":"type","text":"example.com"}"#),
                .stop(reason: "tool_calls"),
            ],
            [.text("Pressing return."), .toolCall(index: 0, id: "call_c", name: "computer_use", arguments: #"{"action":"key","keys":["return"]}"#), .stop(reason: "tool_calls")],
            [.toolCall(index: 0, id: "call_d", name: "computer_use", arguments: #"{"action":"answer","text":"Opened example.com."}"#),
             .toolCall(index: 1, id: "call_e", name: "computer_use", arguments: #"{"action":"terminate","status":"success"}"#), .stop(reason: "tool_calls")],
        ])
        let performer = Recorder()
        let log = Says()
        let session = AgentSession(model: model, screen: StillScreen(), performer: performer,
                                   config: AgentConfig(convention: .norm1000, dialect: .tools)) { log.add($0) }
        await session.submit("open example.com")
        await session.waitUntilSettled()

        XCTAssertEqual(performer.performed, [.click(Point2(500, 40), button: .left, count: 1), .type("example.com"), .key("return")])
        XCTAssertEqual(log.says, ["Opened example.com."])
        XCTAssertEqual(log.dones, [""])
        XCTAssertEqual(log.errors, [])
        XCTAssertEqual(model.requestCount, 3)

        let second = model.requests[1].turns
        XCTAssertEqual(second.map(\.role), [.user, .assistant, .user])
        XCTAssertEqual(second[1].toolCalls.map(\.id), ["call_a", "call_b"])
        XCTAssertEqual(second[2].toolResults, [ToolResult(id: "call_a", text: "ok: click 500 40"), ToolResult(id: "call_b", text: "ok: type example.com")])
        // Narration next to a call is not replayed.
        XCTAssertEqual(model.requests[2].turns[3].text, "")
        XCTAssertEqual(model.requests[2].turns[3].toolCalls.map(\.id), ["call_c"])

        // Every request must serialise, and every tool message must answer a call just before it.
        let profile = ProviderProfile(id: "q", format: .openai, baseURL: "http://h/v1", model: "m", coords: .norm1000, dialect: .tools)
        for request in model.requests {
            let body = RequestBuilder.body(profile: profile, request: request)
            let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
            var open: Set<String> = []
            for message in messages {
                if let calls = message["tool_calls"] as? [[String: Any]] { open = Set(calls.compactMap { $0["id"] as? String }) }
                if message["role"] as? String == "tool" {
                    let id = try XCTUnwrap(message["tool_call_id"] as? String)
                    XCTAssertTrue(open.remove(id) != nil, "tool result \(id) has no call before it")
                }
            }
        }

        // A later message from the person carries the results of the last answer.
        let transcript = await session.transcript()
        XCTAssertEqual(transcript.last?.toolCalls.map(\.id), ["call_d", "call_e"])
    }

    func testRefusedAndInvalidCallsAreAnsweredWithTheReason() async {
        let model = ScriptedModelClient(events: [
            [.toolCall(index: 0, id: "c1", name: "computer_use", arguments: #"{"action":"type","text":"hunter2"}"#),
             .toolCall(index: 1, id: "c2", name: "computer_use", arguments: #"{"action":"key","keys":["return"]}"#), .stop(reason: "tool_calls")],
            [.toolCall(index: 0, id: "c3", name: "computer_use", arguments: #"{"action":"fly"}"#), .stop(reason: "tool_calls")],
            [.toolCall(index: 0, id: "c4", name: "computer_use", arguments: #"{"action":"ask_user","text":"Please type the password yourself."}"#), .stop(reason: "tool_calls")],
        ])
        let performer = Recorder()
        performer.failOn = .type("hunter2")
        let session = AgentSession(model: model, screen: StillScreen(), performer: performer,
                                   config: AgentConfig(convention: .norm1000, dialect: .tools)) { _ in }
        await session.submit("log in")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [], "nothing after the refused call may run")
        XCTAssertEqual(model.requests[1].turns[1].toolCalls.map(\.id), ["c1"])
        XCTAssertEqual(model.requests[1].turns[2].toolResults, [ToolResult(id: "c1", text: "blocked: a password field has focus: type hunter2")])
        XCTAssertEqual(model.requests[2].turns[4].toolResults, [ToolResult(id: "c3", text: "error: unknown action fly")])
        let state = await session.state
        XCTAssertEqual(state, .waiting("Please type the password yourself."))
    }
}
