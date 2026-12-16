import XCTest
@testable import KestrelCore

private final class FakeScreen: ScreenProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var frames: Int { lock.lock(); defer { lock.unlock() }; return count }

    func frame(settle: Bool) async throws -> Frame {
        let n = lock.withLock { () -> Int in count += 1; return count }
        return Frame(jpeg: Data([UInt8(n & 0xff)]), info: FrameInfo(imageWidth: 1000, imageHeight: 500, displayWidth: 2000, displayHeight: 1000))
    }
}

private final class FakePerformer: ActionPerformer, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [Action] = []
    var failOn: Action?
    var delay: Duration = .zero
    var performed: [Action] { lock.lock(); defer { lock.unlock() }; return log }

    func perform(_ action: Action, frame: FrameInfo, convention: CoordConvention) async throws {
        if delay > .zero { try await Task.sleep(for: delay) }
        if action == failOn { throw PerformError.blocked("a password field has focus") }
        lock.withLock { log.append(action) }
    }
}

private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [AgentEvent] = []
    func add(_ event: AgentEvent) { lock.lock(); events.append(event); lock.unlock() }
    var all: [AgentEvent] { lock.lock(); defer { lock.unlock() }; return events }
    var says: [String] { all.compactMap { if case .say(let t) = $0 { return t } else { return nil } } }
    var dones: [String] { all.compactMap { if case .done(let t) = $0 { return t } else { return nil } } }
    var errors: [String] { all.compactMap { if case .error(let t) = $0 { return t } else { return nil } } }
    var states: [AgentState] { all.compactMap { if case .state(let s) = $0 { return s } else { return nil } } }
}

final class AgentTests: XCTestCase {
    private func makeSession(answers: [String], performer: FakePerformer = FakePerformer(), screen: FakeScreen = FakeScreen(),
                             config: AgentConfig = AgentConfig(), chunkDelay: Duration = .milliseconds(1))
        -> (AgentSession, ScriptedModelClient, FakePerformer, FakeScreen, EventLog) {
        let model = ScriptedModelClient(answers: answers, chunkSize: 5, chunkDelay: chunkDelay)
        let log = EventLog()
        let session = AgentSession(model: model, screen: screen, performer: performer, config: config) { log.add($0) }
        return (session, model, performer, screen, log)
    }

    func testRunsCommandsAndLooksAgain() async {
        let (session, model, performer, screen, log) = makeSession(answers: [
            "open Safari\n",
            "click 500 40\ntype example.com\nkey return\n",
            "done Opened example.com.\n",
        ])
        await session.submit("open example.com")
        await session.waitUntilSettled()

        XCTAssertEqual(performer.performed, [
            .open("Safari"), .click(Point2(500, 40), button: .left, count: 1), .type("example.com"), .key("return"),
        ])
        XCTAssertEqual(model.requestCount, 3)
        XCTAssertEqual(screen.frames, 3)
        XCTAssertEqual(log.dones, ["Opened example.com."])
        XCTAssertEqual(log.states, [.running, .idle])
        let state = await session.state
        XCTAssertEqual(state, .idle)

        // The second request carries the result of the first answer and the newest screenshot.
        let second = model.requests[1]
        XCTAssertEqual(second.turns.map(\.role), [.user, .assistant, .user])
        XCTAssertTrue(second.turns[0].text.contains("The person says: open example.com"))
        XCTAssertEqual(second.turns[1].text, "open Safari")
        XCTAssertTrue(second.turns[2].text.contains("ok: open Safari"))
        XCTAssertNotNil(second.turns[2].imageJPEG)
    }

    func testOlderScreenshotsAreDropped() async {
        let (session, model, _, _, _) = makeSession(answers: ["key down\n", "key down\n", "key down\n", "done\n"],
                                                    config: AgentConfig(keepImages: 2))
        await session.submit("go down")
        await session.waitUntilSettled()
        let last = model.requests[3]
        let images = last.turns.filter { $0.imageJPEG != nil }
        XCTAssertEqual(images.count, 2)
        XCTAssertTrue(last.turns[0].text.contains("older screenshot was removed"))
        XCTAssertNil(last.turns[0].imageJPEG)
    }

    func testProseAnswerIsSpokenAndEndsTheTurn() async {
        let (session, model, performer, _, log) = makeSession(answers: ["That window is the Finder. It shows your files."])
        await session.submit("what is this window?")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [])
        XCTAssertEqual(model.requestCount, 1)
        XCTAssertEqual(log.says, ["That window is the Finder. It shows your files."])
        XCTAssertEqual(log.states.last, .idle)
    }

    func testConfirmStopsTheAnswerAndWaits() async {
        let (session, model, performer, _, log) = makeSession(answers: [
            "click 10 10\nconfirm Send the email to Pat\nclick 900 400\n",
            "click 900 400\ndone Sent.\n",
        ])
        await session.submit("send it")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [.click(Point2(10, 10), button: .left, count: 1)])
        var state = await session.state
        XCTAssertEqual(state, .waiting("Send the email to Pat"))
        XCTAssertEqual(model.requestCount, 1)

        await session.submit("yes, go ahead")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed.count, 2)
        XCTAssertEqual(log.dones, ["Sent."])
        state = await session.state
        XCTAssertEqual(state, .idle)
        // The unexecuted line after confirm never reached the conversation.
        XCTAssertEqual(model.requests[1].turns[1].text, "click 10 10\nconfirm Send the email to Pat")
        XCTAssertTrue(model.requests[1].turns[2].text.contains("The person says: yes, go ahead"))
    }

    func testBlockedCommandStopsTheRestAndIsReported() async {
        let performer = FakePerformer()
        performer.failOn = .type("hunter2")
        let (session, model, _, _, _) = makeSession(answers: [
            "click 10 10\ntype hunter2\nkey return\n",
            "ask Please type the password yourself.\n",
        ], performer: performer)
        await session.submit("log in")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [.click(Point2(10, 10), button: .left, count: 1)])
        XCTAssertTrue(model.requests[1].turns[2].text.contains("blocked: a password field has focus: type hunter2"))
        let state = await session.state
        XCTAssertEqual(state, .waiting("Please type the password yourself."))
    }

    func testNewMessageInterruptsRunningWork() async {
        let performer = FakePerformer()
        performer.delay = .milliseconds(40)
        let (session, model, _, _, log) = makeSession(answers: [
            "click 1 1\nclick 2 2\nclick 3 3\nclick 4 4\nclick 5 5\nclick 6 6\n",
            "done Stopped and did the new thing.\n",
        ], performer: performer)
        await session.submit("click through all six")
        try? await Task.sleep(for: .milliseconds(120))
        await session.submit("stop, do something else")
        await session.waitUntilSettled()

        XCTAssertLessThan(performer.performed.count, 6, "the first answer must not run to its end")
        XCTAssertGreaterThan(performer.performed.count, 0)
        XCTAssertEqual(model.requestCount, 2)
        XCTAssertEqual(log.dones, ["Stopped and did the new thing."])
        let turns = model.requests[1].turns
        XCTAssertEqual(turns.map(\.role), [.user, .assistant, .user])
        XCTAssertTrue(turns[2].text.contains("The person says: stop, do something else"))
        XCTAssertEqual(log.errors, [])
    }

    func testPauseAndResume() async {
        let performer = FakePerformer()
        performer.delay = .milliseconds(40)
        let (session, model, _, _, log) = makeSession(answers: [
            "click 1 1\nclick 2 2\nclick 3 3\nclick 4 4\nclick 5 5\n",
            "done Finished after the pause.\n",
        ], performer: performer)
        await session.submit("go")
        try? await Task.sleep(for: .milliseconds(100))
        await session.pause()
        await session.waitUntilSettled()
        var state = await session.state
        XCTAssertEqual(state, .paused)
        let countAtPause = performer.performed.count
        XCTAssertLessThan(countAtPause, 5)
        try? await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(performer.performed.count, countAtPause, "nothing may run while paused")

        await session.resume()
        await session.waitUntilSettled()
        state = await session.state
        XCTAssertEqual(state, .idle)
        XCTAssertEqual(log.dones, ["Finished after the pause."])
        XCTAssertTrue(model.requests[1].turns.last!.text.contains("used the mouse or keyboard themselves"))
    }

    func testStopEndsEverything() async {
        let performer = FakePerformer()
        performer.delay = .milliseconds(40)
        let (session, model, _, _, _) = makeSession(answers: ["click 1 1\nclick 2 2\nclick 3 3\nclick 4 4\n", "done\n"], performer: performer)
        await session.submit("go")
        try? await Task.sleep(for: .milliseconds(60))
        await session.stop()
        await session.waitUntilSettled()
        let count = performer.performed.count
        try? await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(performer.performed.count, count)
        XCTAssertEqual(model.requestCount, 1)
        let state = await session.state
        XCTAssertEqual(state, .idle)
    }

    func testGuideModeNeverTouchesTheComputer() async {
        let (session, _, performer, _, log) = makeSession(answers: [
            "circle 100 100 Click here\nclick 100 100\nsay Click the circled button.\n",
        ], config: AgentConfig(mode: .guide))
        await session.submit("show me how")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed, [.circle(Point2(100, 100), label: "Click here")])
        XCTAssertEqual(log.says, ["Click the circled button."])
    }

    func testStepLimit() async {
        let (session, model, _, _, log) = makeSession(answers: Array(repeating: "key down\n", count: 10), config: AgentConfig(maxSteps: 3))
        await session.submit("scroll forever")
        await session.waitUntilSettled()
        XCTAssertEqual(model.requestCount, 3)
        XCTAssertEqual(log.errors.count, 1)
    }

    func testTooManyCommandsInOneAnswer() async {
        let (session, model, performer, _, _) = makeSession(answers: [
            (1...8).map { "click \($0) \($0)" }.joined(separator: "\n") + "\n", "done\n",
        ], config: AgentConfig(maxCommandsPerAnswer: 3))
        await session.submit("go")
        await session.waitUntilSettled()
        XCTAssertEqual(performer.performed.count, 3)
        XCTAssertTrue(model.requests[1].turns.last!.text.contains("Only 3 commands run per answer"))
    }
}
