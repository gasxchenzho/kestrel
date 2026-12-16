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
    var performed: [Action] { lock.withLock { log } }
    func perform(_ action: Action, frame: FrameInfo, convention: CoordConvention) async throws {
        lock.withLock { log.append(action) }
    }
}

/// Clicks in the left half of the picture land on "Send", the others on "Subject".
private struct HalfScreen: TargetInspector {
    func targetLabel(of action: Action, frame: FrameInfo, convention: CoordConvention) async -> String? {
        if case .click(let point, _, _) = action { return point.x < 500 ? "Send" : "Subject" }
        if case .key = action { return "Delete account" }
        return nil
    }
}

private final class Questions: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    func add(_ event: AgentEvent) { if case .confirm(let text) = event { lock.withLock { list.append(text) } } }
    var asked: [String] { lock.withLock { list } }
}

final class GuardTests: XCTestCase {
    func testRiskyNames() {
        for name in ["Send", "Delete account", "Pay $499.00", "Place Order", "发送", "确认支付", "删除账号", "Don\u{2019}t Save", "Empty Trash", "Submit application", "Remove"] {
            XCTAssertNotNil(RiskGuard.riskyWord(in: name), name)
        }
        for name in ["Sent", "Sender", "Subject", "Search", "Save draft", "Open", "Next", "设置", "打开", "搜索", "Edit cart", "Reply", "Postpone", "Orders"] {
            XCTAssertNil(RiskGuard.riskyWord(in: name), name)
        }
    }

    func testAgreement() {
        for reply in ["Yes, go ahead.", "yes", "OK", "go ahead", "好", "好的，发吧", "可以", "确认", "嗯", "Sure"] {
            XCTAssertTrue(RiskGuard.isAgreement(reply), reply)
        }
        for reply in ["No, do not do that.", "no", "wait", "不要", "别发", "先等等", "yes but not to everyone", "change the subject first, then send it to the whole list please, thanks"] {
            XCTAssertFalse(RiskGuard.isAgreement(reply), reply)
        }
    }

    func testKeyboardRisk() {
        for action in [Action.key("cmd+return"), .key("shift+cmd+delete"), .key("cmd+delete"), .type("see you at 5\n"), .type("line one\nline two")] {
            XCTAssertNotNil(RiskGuard.keyboardRisk(action), action.line)
        }
        for action in [Action.key("return"), .key("cmd+t"), .key("delete"), .key("cmd+a"), .type("hello world"), .click(Point2(1, 1), button: .left, count: 1)] {
            XCTAssertNil(RiskGuard.keyboardRisk(action), action.line)
        }
    }

    func testSendShortcutIsHeldEvenWithoutAnInspector() async {
        let model = ScriptedModelClient(answers: ["type thanks, see you then\nkey cmd+return\n", "key cmd+return\ndone sent\n"])
        let performer = Recorder()
        let questions = Questions()
        let session = AgentSession(model: model, screen: StillScreen(), performer: performer,
                                   config: AgentConfig(convention: .norm1000)) { questions.add($0) }
        await session.submit("reply and send")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [.type("thanks, see you then")])
        XCTAssertEqual(questions.asked, ["About to press cmd+return, which can send or delete. Go ahead?"])
        await session.submit("yes")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [.type("thanks, see you then"), .key("cmd+return")])
    }

    func testRiskyClickIsHeldUntilThePersonAgrees() async {
        let click = [StreamEvent.toolCall(index: 0, id: nil, name: "computer_use", arguments: #"{"action":"left_click","coordinate":[100,100]}"#), .stop(reason: "tool_calls")]
        let finish = [StreamEvent.toolCall(index: 0, id: nil, name: "computer_use", arguments: #"{"action":"terminate","status":"success"}"#), .stop(reason: "tool_calls")]
        let model = ScriptedModelClient(events: [click, click, finish])
        let performer = Recorder()
        let questions = Questions()
        let session = AgentSession(model: model, screen: StillScreen(), performer: performer, inspector: HalfScreen(),
                                   config: AgentConfig(convention: .norm1000, dialect: .tools)) { questions.add($0) }
        await session.submit("send it")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [], "the click on Send must not run before the person agrees")
        XCTAssertEqual(questions.asked, ["About to click \u{201C}Send\u{201D}. Go ahead?"])
        let state = await session.state
        XCTAssertEqual(state, .waiting("About to click \u{201C}Send\u{201D}. Go ahead?"))

        await session.submit("Yes, go ahead.")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [.click(Point2(100, 100), button: .left, count: 1)])
        XCTAssertEqual(questions.asked.count, 1, "asked once only")
        // The model was told why the click did not run.
        XCTAssertTrue(model.requests[1].turns.last?.toolResults.first?.text.hasPrefix("not run, the person has to agree first") ?? false)
    }

    func testRefusalKeepsHolding() async {
        let click = [StreamEvent.toolCall(index: 0, id: nil, name: "computer_use", arguments: #"{"action":"left_click","coordinate":[100,100]}"#), .stop(reason: "tool_calls")]
        let model = ScriptedModelClient(events: [click, click])
        let performer = Recorder()
        let questions = Questions()
        let session = AgentSession(model: model, screen: StillScreen(), performer: performer, inspector: HalfScreen(),
                                   config: AgentConfig(convention: .norm1000, dialect: .tools)) { questions.add($0) }
        await session.submit("send it")
        await session.waitUntilSettled()
        await session.submit("No, do not do that.")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [], "a model that clicks again after a no is held again")
        XCTAssertEqual(questions.asked.count, 2)
    }

    func testOnePassCoversOneRiskyStepAndHarmlessClicksAreNeverHeld() async {
        let model = ScriptedModelClient(answers: [
            "click 900 100\nclick 100 100\n",        // Subject (fine), then Send (held)
            "click 100 100\nkey return\n",          // agreed: Send runs; Return on "Delete account" is held
        ])
        let performer = Recorder()
        let questions = Questions()
        let session = AgentSession(model: model, screen: StillScreen(), performer: performer, inspector: HalfScreen(),
                                   config: AgentConfig(convention: .norm1000)) { questions.add($0) }
        await session.submit("fill it in and send")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [.click(Point2(900, 100), button: .left, count: 1)])
        await session.submit("好")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [.click(Point2(900, 100), button: .left, count: 1), .click(Point2(100, 100), button: .left, count: 1)])
        XCTAssertEqual(questions.asked, ["About to click \u{201C}Send\u{201D}. Go ahead?", "About to press Return on \u{201C}Delete account\u{201D}. Go ahead?"])
    }
}
