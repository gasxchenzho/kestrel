import Foundation

/// The `computer_use` function offered to models that work through function calling.
/// Its core actions and field names follow what GUI models are commonly trained on;
/// open_app, annotate and ask_user are additions.
public enum ComputerTool {
    public static let name = "computer_use"

    public static func schema(convention: CoordConvention) -> [String: Any] {
        let resolution: String
        switch convention {
        case .norm1000: resolution = "* The screen's resolution is 1000x1000: coordinates run from 0 to 1000 across the screenshot's width and from 0 to 1000 down its height."
        case .norm1: resolution = "* Coordinates run from 0 to 1 across the screenshot's width and from 0 to 1 down its height."
        case .pixels: resolution = "* Coordinates are pixels of the screenshot, from its top-left corner; its width and height come with each screenshot."
        }
        let description = """
        Use a mouse and keyboard to operate the person's Mac. After each answer you get a fresh screenshot.
        \(resolution)
        * Look at the screenshot to find an element's coordinates before you click it, and click the centre of the element.
        * Applications and pages need time: when the screen is still loading, use wait.
        """
        let actions = """
        The action to perform:
        * key: press a key or shortcut, given in keys, for example ["cmd", "t"] or ["return"].
        * type: type text into the field that has focus.
        * mouse_move: move the pointer to coordinate.
        * left_click, right_click, double_click: click at coordinate.
        * left_click_drag: press at start_coordinate (or where the pointer is), drag to coordinate, release.
        * scroll: scroll at coordinate by pixels; positive scrolls up, negative scrolls down.
        * wait: wait for time seconds.
        * open_app: start or switch to the application named in text, for example "Safari".
        * annotate: draw a circle at coordinate on the person's screen with text as its label, to show them where something is.
        * answer: say text to the person, in their language: an answer to their question, or what you did.
        * ask_user: ask the person the question in text and stop until they reply. Required before anything that sends, posts, buys, pays, deletes for good or cannot be undone.
        * terminate: the task is finished (status success) or cannot be done (status failure).
        """
        return [
            "type": "function",
            "function": [
                "name": name,
                "description": description,
                "parameters": [
                    "type": "object",
                    "required": ["action"],
                    "properties": [
                        "action": [
                            "type": "string",
                            "enum": ["key", "type", "mouse_move", "left_click", "left_click_drag", "right_click", "double_click",
                                     "scroll", "wait", "open_app", "annotate", "answer", "ask_user", "terminate"],
                            "description": actions,
                        ],
                        "keys": ["type": "array", "items": ["type": "string"], "description": "Required only by action=key."],
                        "text": ["type": "string", "description": "Required by action=type, open_app, annotate, answer and ask_user."],
                        "coordinate": ["type": "array", "items": ["type": "number"], "description": "(x, y) of the target."],
                        "start_coordinate": ["type": "array", "items": ["type": "number"], "description": "(x, y) where a drag starts. Only for action=left_click_drag."],
                        "pixels": ["type": "number", "description": "How far to scroll. Required only by action=scroll."],
                        "time": ["type": "number", "description": "Seconds. Required only by action=wait."],
                        "status": ["type": "string", "enum": ["success", "failure"], "description": "Required only by action=terminate."],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ]
    }

    public enum Translation: Equatable, Sendable {
        case actions([Action])
        /// The call cannot be run as written; the text is sent back to the model.
        case invalid(String)
    }

    /// Turns one function call into commands. `lastPoint` is where the pointer was last
    /// sent, in the model's coordinates (a drag without a start begins there).
    public static func translate(name: String, arguments: String, lastPoint: Point2?) -> Translation {
        guard let data = arguments.data(using: .utf8),
              let args = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .invalid("error: the arguments are not a JSON object")
        }
        guard let action = args["action"] as? String else { return .invalid("error: action is missing") }

        func point(_ key: String) -> Point2? {
            if let list = args[key] as? [Any], list.count >= 2,
               let x = (list[0] as? NSNumber)?.doubleValue, let y = (list[1] as? NSNumber)?.doubleValue {
                return Point2(x, y)
            }
            if let text = args[key] as? String {
                let (nums, _) = ActionParser.scanNumbers(Substring(text), max: 2)
                if nums.count == 2 { return Point2(nums[0], nums[1]) }
            }
            return nil
        }
        let text = (args["text"] as? String) ?? ""

        switch action {
        case "left_click", "click":
            guard let p = point("coordinate") else { return .invalid("error: left_click needs coordinate [x, y]") }
            return .actions([.click(p, button: .left, count: 1)])
        case "right_click":
            guard let p = point("coordinate") else { return .invalid("error: right_click needs coordinate [x, y]") }
            return .actions([.click(p, button: .right, count: 1)])
        case "double_click":
            guard let p = point("coordinate") else { return .invalid("error: double_click needs coordinate [x, y]") }
            return .actions([.click(p, button: .left, count: 2)])
        case "mouse_move":
            guard let p = point("coordinate") else { return .invalid("error: mouse_move needs coordinate [x, y]") }
            return .actions([.move(p)])
        case "left_click_drag":
            guard let end = point("coordinate") else { return .invalid("error: left_click_drag needs coordinate [x, y]") }
            guard let start = point("start_coordinate") ?? lastPoint else {
                return .invalid("error: left_click_drag needs start_coordinate [x, y]")
            }
            return .actions([.drag(from: start, to: end)])
        case "type":
            guard !text.isEmpty else { return .invalid("error: type needs text") }
            return .actions([.type(text)])
        case "key":
            var names: [String] = []
            if let list = args["keys"] as? [Any] { names = list.compactMap { $0 as? String } }
            if names.isEmpty, let single = (args["keys"] as? String) ?? (args["key"] as? String) ?? (text.isEmpty ? nil : text) {
                names = single.split(whereSeparator: { $0 == " " || $0 == "+" }).map(String.init)
            }
            guard !names.isEmpty else { return .invalid("error: key needs keys, for example [\"cmd\", \"t\"]") }
            // One list is one chord when it has a single non-modifier key; otherwise the keys are pressed in turn.
            let normalized = names.map { ActionParser.normalizeCombo($0) }
            let modifiers: Set<String> = ["cmd", "ctrl", "opt", "shift", "fn"]
            let plain = normalized.filter { !modifiers.contains($0) }
            let combos = plain.count <= 1 ? [normalized.joined(separator: "+")] : normalized
            guard combos.allSatisfy({ KeyMap.parse($0) != nil }) else {
                return .invalid("error: unknown key in \(names). Use names such as cmd, ctrl, opt, shift, return, escape, tab, space, delete, up, down, left, right, or a single character.")
            }
            return .actions(combos.map { .key($0) })
        case "scroll", "hscroll":
            let pixels = (args["pixels"] as? NSNumber)?.doubleValue ?? -3
            let magnitude = abs(pixels)
            let amount = min(max(Int((magnitude <= 20 ? magnitude : magnitude / 100).rounded()), 1), 10)
            let direction: ScrollDirection = action == "hscroll" ? (pixels >= 0 ? .left : .right) : (pixels >= 0 ? .up : .down)
            return .actions([.scroll(at: point("coordinate"), direction: direction, amount: amount)])
        case "wait":
            let seconds = (args["time"] as? NSNumber)?.doubleValue ?? 1
            return .actions([.wait(min(max(seconds, 0), 10))])
        case "open_app":
            guard !text.isEmpty else { return .invalid("error: open_app needs the application name in text") }
            return .actions([.open(text)])
        case "annotate":
            guard let p = point("coordinate") else { return .invalid("error: annotate needs coordinate [x, y]") }
            return .actions([.circle(p, label: text.isEmpty ? nil : text)])
        case "answer":
            guard !text.isEmpty else { return .invalid("error: answer needs text") }
            return .actions([.say(text)])
        case "ask_user":
            guard !text.isEmpty else { return .invalid("error: ask_user needs text") }
            return .actions([.ask(text)])
        case "terminate":
            let failed = (args["status"] as? String) == "failure"
            return .actions([.done(failed ? (text.isEmpty ? "I could not finish this." : text) : text)])
        default:
            return .invalid("error: unknown action \(action)")
        }
    }
}
