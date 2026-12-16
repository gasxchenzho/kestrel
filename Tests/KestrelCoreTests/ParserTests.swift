import XCTest
@testable import KestrelCore

final class ParserTests: XCTestCase {
    private func actions(_ line: String) -> [Action] {
        if case .actions(let list) = ActionParser.parse(line) { return list }
        return []
    }

    func testClicks() {
        XCTAssertEqual(actions("click 412 300"), [.click(Point2(412, 300), button: .left, count: 1)])
        XCTAssertEqual(actions("click (412, 300)"), [.click(Point2(412, 300), button: .left, count: 1)])
        XCTAssertEqual(actions("click x=412, y=300"), [.click(Point2(412, 300), button: .left, count: 1)])
        XCTAssertEqual(actions("doubleclick 10 20"), [.click(Point2(10, 20), button: .left, count: 2)])
        XCTAssertEqual(actions("double_click 10 20"), [.click(Point2(10, 20), button: .left, count: 2)])
        XCTAssertEqual(actions("rightclick 0.25 0.5"), [.click(Point2(0.25, 0.5), button: .right, count: 1)])
        XCTAssertEqual(actions("- click 5 6"), [.click(Point2(5, 6), button: .left, count: 1)])
        XCTAssertEqual(actions("1. click 5 6"), [.click(Point2(5, 6), button: .left, count: 1)])
        XCTAssertEqual(actions("`click 5 6`"), [.click(Point2(5, 6), button: .left, count: 1)])
    }

    func testProseIsNotACommand() {
        XCTAssertEqual(ActionParser.parse("Click on the blue button"), .prose("Click on the blue button"))
        XCTAssertEqual(ActionParser.parse("click the blue button"), .prose("click the blue button"))
        XCTAssertEqual(ActionParser.parse("Type your name here"), .prose("Type your name here"))
        XCTAssertEqual(ActionParser.parse("I will open Safari first."), .prose("I will open Safari first."))
        XCTAssertEqual(ActionParser.parse("clicking 3 4"), .prose("clicking 3 4"))
        XCTAssertEqual(ActionParser.parse("```"), .empty)
        XCTAssertEqual(ActionParser.parse("   "), .empty)
    }

    func testTypeKeepsTextExactly() {
        XCTAssertEqual(actions("type hello world"), [.type("hello world")])
        XCTAssertEqual(actions("type \"quoted text\""), [.type("quoted text")])
        XCTAssertEqual(actions("type line one\\nline two"), [.type("line one\nline two")])
        XCTAssertEqual(actions("type 你好，世界"), [.type("你好，世界")])
        XCTAssertEqual(actions("type click 3 4"), [.type("click 3 4")])
    }

    func testKeys() {
        XCTAssertEqual(actions("key cmd+t"), [.key("cmd+t")])
        XCTAssertEqual(actions("key Command+Shift+Z"), [.key("cmd+shift+z")])
        XCTAssertEqual(actions("key enter"), [.key("return")])
        XCTAssertEqual(actions("press esc"), [.key("escape")])
        XCTAssertEqual(actions("key cmd+a backspace"), [.key("cmd+a"), .key("delete")])
        XCTAssertEqual(actions("key cmd++"), [.key("cmd+shift+=")])
        XCTAssertEqual(ActionParser.parse("key the any key"), .prose("key the any key"))
        XCTAssertEqual(KeyMap.parse("cmd+shift+z"), KeyStroke(keyCode: 6, command: true, shift: true))
        XCTAssertEqual(KeyMap.parse("return"), KeyStroke(keyCode: 36))
        XCTAssertNil(KeyMap.parse("cmd+bogus"))
        XCTAssertNil(KeyMap.parse("cmd"))
    }

    func testScrollOpenWaitAndOthers() {
        XCTAssertEqual(actions("scroll 400 300 down 5"), [.scroll(at: Point2(400, 300), direction: .down, amount: 5)])
        XCTAssertEqual(actions("scroll up"), [.scroll(at: nil, direction: .up, amount: 3)])
        XCTAssertEqual(actions("open Safari"), [.open("Safari")])
        XCTAssertEqual(actions("open \"Visual Studio Code\""), [.open("Visual Studio Code")])
        XCTAssertEqual(actions("wait 2"), [.wait(2)])
        XCTAssertEqual(actions("wait 99"), [.wait(10)])
        XCTAssertEqual(actions("look"), [.look])
        XCTAssertEqual(actions("drag 1 2 3 4"), [.drag(from: Point2(1, 2), to: Point2(3, 4))])
        XCTAssertEqual(actions("circle 300 200 点这里"), [.circle(Point2(300, 200), label: "点这里")])
        XCTAssertEqual(actions("arrow 300 200"), [.arrow(Point2(300, 200), label: nil)])
        XCTAssertEqual(actions("confirm Send the email to Pat"), [.confirm("Send the email to Pat")])
        XCTAssertEqual(actions("ask Which account?"), [.ask("Which account?")])
        XCTAssertEqual(actions("done Opened the page."), [.done("Opened the page.")])
        XCTAssertEqual(actions("done"), [.done("")])
        XCTAssertEqual(actions("say 好的，马上打开"), [.say("好的，马上打开")])
    }

    func testLineRoundTrip() {
        let samples: [Action] = [
            .click(Point2(1, 2), button: .left, count: 1), .click(Point2(1, 2), button: .left, count: 2),
            .click(Point2(1, 2), button: .right, count: 1), .move(Point2(3, 4)),
            .drag(from: Point2(1, 2), to: Point2(3, 4)), .type("a\nb"), .key("cmd+t"),
            .scroll(at: Point2(5, 6), direction: .down, amount: 4), .scroll(at: nil, direction: .up, amount: 2),
            .open("Notes"), .wait(2), .look, .circle(Point2(7, 8), label: "here"), .clear,
            .confirm("x"), .ask("y"), .done("z"), .say("hi"),
        ]
        for action in samples {
            XCTAssertEqual(actions(action.line), [action], action.line)
        }
    }

    func testAssembler() {
        var assembler = LineAssembler()
        XCTAssertEqual(assembler.feed("click 1"), [])
        XCTAssertEqual(assembler.feed("0 20\nty"), ["click 10 20"])
        XCTAssertEqual(assembler.feed("pe hi\r\nkey return\n"), ["type hi", "key return"])
        XCTAssertEqual(assembler.feed("done ok"), [])
        XCTAssertEqual(assembler.flush(), "done ok")
        XCTAssertNil(assembler.flush())
    }

    func testGeometry() {
        let info = FrameInfo(imageWidth: 1280, imageHeight: 800, displayX: 0, displayY: 0, displayWidth: 1512, displayHeight: 945)
        XCTAssertEqual(info.screenPoint(Point2(640, 400), convention: .pixels), Point2(756, 472.5))
        XCTAssertEqual(info.screenPoint(Point2(500, 500), convention: .norm1000), Point2(756, 472.5))
        XCTAssertEqual(info.screenPoint(Point2(0.5, 0.5), convention: .norm1), Point2(756, 472.5))
        // Out of range answers stay on the display.
        XCTAssertEqual(info.screenPoint(Point2(5000, -3), convention: .pixels), Point2(1511, 0))
        let second = FrameInfo(imageWidth: 1000, imageHeight: 500, displayX: 1512, displayY: -200, displayWidth: 2000, displayHeight: 1000)
        XCTAssertEqual(second.screenPoint(Point2(500, 250), convention: .pixels), Point2(2512, 300))
    }

    func testCalibrationGuess() {
        let truth = Point2(0.7, 0.3)
        XCTAssertEqual(Calibration.guessConvention(answer: Point2(896, 240), truthFraction: truth, imageWidth: 1280, imageHeight: 800).convention, .pixels)
        XCTAssertEqual(Calibration.guessConvention(answer: Point2(700, 300), truthFraction: truth, imageWidth: 1280, imageHeight: 800).convention, .norm1000)
        XCTAssertEqual(Calibration.guessConvention(answer: Point2(0.7, 0.3), truthFraction: truth, imageWidth: 1280, imageHeight: 800).convention, .norm1)
    }
}
