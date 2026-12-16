import Foundation

public struct Point2: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

public enum MouseButton: String, Sendable { case left, right }
public enum ScrollDirection: String, Sendable { case up, down, left, right }

/// One command of the language the model writes, one per line.
/// Coordinates are in the model's own convention until the performer maps them.
public enum Action: Equatable, Sendable {
    case say(String)
    case click(Point2, button: MouseButton, count: Int)
    case move(Point2)
    case drag(from: Point2, to: Point2)
    case type(String)
    case key(String)
    case scroll(at: Point2?, direction: ScrollDirection, amount: Int)
    case open(String)
    case wait(Double)
    case look
    case circle(Point2, label: String?)
    case arrow(Point2, label: String?)
    case clear
    case confirm(String)
    case ask(String)
    case done(String)

    /// True when the command moves the task forward on the computer, so the loop
    /// should look at the screen again afterwards.
    public var makesProgress: Bool {
        switch self {
        case .click, .move, .drag, .type, .key, .scroll, .open, .wait, .look: return true
        case .say, .circle, .arrow, .clear, .confirm, .ask, .done: return false
        }
    }

    /// True when nothing after this command in the same answer may run.
    public var endsAnswer: Bool {
        switch self {
        case .look, .confirm, .ask, .done: return true
        default: return false
        }
    }

    /// True for commands that change something on the computer.
    public var touchesComputer: Bool {
        switch self {
        case .click, .move, .drag, .type, .key, .scroll, .open: return true
        default: return false
        }
    }

    /// The command as the model would write it; used for logs and feedback.
    public var line: String {
        func n(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.3f", v) }
        func p(_ pt: Point2) -> String { "\(n(pt.x)) \(n(pt.y))" }
        switch self {
        case .say(let t): return "say \(t)"
        case .click(let pt, let button, let count):
            if button == .right { return "rightclick \(p(pt))" }
            return count >= 2 ? "doubleclick \(p(pt))" : "click \(p(pt))"
        case .move(let pt): return "move \(p(pt))"
        case .drag(let a, let b): return "drag \(p(a)) \(p(b))"
        case .type(let t): return "type \(t.replacingOccurrences(of: "\n", with: "\\n"))"
        case .key(let k): return "key \(k)"
        case .scroll(let at, let dir, let amount):
            if let at { return "scroll \(p(at)) \(dir.rawValue) \(amount)" }
            return "scroll \(dir.rawValue) \(amount)"
        case .open(let app): return "open \(app)"
        case .wait(let s): return "wait \(n(s))"
        case .look: return "look"
        case .circle(let pt, let label): return "circle \(p(pt))" + (label.map { " \($0)" } ?? "")
        case .arrow(let pt, let label): return "arrow \(p(pt))" + (label.map { " \($0)" } ?? "")
        case .clear: return "clear"
        case .confirm(let t): return "confirm \(t)"
        case .ask(let t): return "ask \(t)"
        case .done(let t): return "done \(t)"
        }
    }
}

public enum ParsedLine: Equatable, Sendable {
    case actions([Action])
    /// Text that is not a command (the model explaining itself).
    case prose(String)
    case empty
}

public enum ActionParser {
    private static let verbs: [String: String] = [
        "click": "click", "leftclick": "click", "tap": "click",
        "doubleclick": "doubleclick", "dblclick": "doubleclick",
        "rightclick": "rightclick",
        "move": "move", "hover": "move", "mousemove": "move",
        "drag": "drag",
        "type": "type", "write": "type",
        "key": "key", "press": "key", "hotkey": "key",
        "scroll": "scroll",
        "open": "open", "launch": "open",
        "wait": "wait", "sleep": "wait",
        "look": "look", "screenshot": "look",
        "circle": "circle", "highlight": "circle",
        "arrow": "arrow", "point": "arrow",
        "clear": "clear",
        "confirm": "confirm",
        "ask": "ask",
        "done": "done", "finish": "done",
        "say": "say", "tell": "say",
    ]

    public static func parse(_ rawLine: String) -> ParsedLine {
        var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty || line.hasPrefix("```") { return .empty }
        line = stripDecoration(line)
        if line.isEmpty { return .empty }

        // The verb is a run of lowercase letters (underscores allowed) at the very start.
        // Commands are lowercase; a sentence such as "Type your name" stays prose.
        var verbEnd = line.startIndex
        while verbEnd < line.endIndex, let scalar = line[verbEnd].unicodeScalars.first,
              line[verbEnd].unicodeScalars.count == 1,
              (scalar.value >= 97 && scalar.value <= 122) || scalar == "_" {
            verbEnd = line.index(after: verbEnd)
        }
        let rawVerb = line[..<verbEnd].replacingOccurrences(of: "_", with: "")
        guard let verb = verbs[rawVerb] else { return .prose(line) }
        if verbEnd < line.endIndex {
            let next = line[verbEnd]
            guard next == " " || next == "\t" || next == ":" || next == "(" else { return .prose(line) }
        }
        var rest = line[verbEnd...]
        if rest.first == ":" { rest = rest.dropFirst() }
        let restTrimmed = rest.trimmingCharacters(in: .whitespaces)

        switch verb {
        case "click", "doubleclick", "rightclick", "move":
            let (nums, _) = scanNumbers(Substring(restTrimmed), max: 2)
            guard nums.count == 2 else { return .prose(line) }
            let pt = Point2(nums[0], nums[1])
            switch verb {
            case "click": return .actions([.click(pt, button: .left, count: 1)])
            case "doubleclick": return .actions([.click(pt, button: .left, count: 2)])
            case "rightclick": return .actions([.click(pt, button: .right, count: 1)])
            default: return .actions([.move(pt)])
            }
        case "drag":
            let (nums, _) = scanNumbers(Substring(restTrimmed), max: 4)
            guard nums.count == 4 else { return .prose(line) }
            return .actions([.drag(from: Point2(nums[0], nums[1]), to: Point2(nums[2], nums[3]))])
        case "type":
            // Keep the text exactly as written after the single separator.
            var text = String(rest)
            if text.hasPrefix(" ") || text.hasPrefix("\t") { text.removeFirst() }
            text = unquote(text)
            guard !text.isEmpty else { return .prose(line) }
            return .actions([.type(unescape(text))])
        case "key":
            let combos = restTrimmed.split(whereSeparator: { $0 == " " || $0 == "," })
                .map { normalizeCombo(String($0)) }
                .filter { !$0.isEmpty }
            guard !combos.isEmpty, combos.allSatisfy({ KeyMap.parse($0) != nil }) else { return .prose(line) }
            return .actions(combos.map { .key($0) })
        case "scroll":
            let (nums, tail) = scanNumbers(Substring(restTrimmed), max: 2)
            let words = tail.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
            guard let dirWord = words.first, let dir = ScrollDirection(rawValue: dirWord) else { return .prose(line) }
            let amount = words.dropFirst().first.flatMap { Double($0) }.map { Int($0.rounded()) } ?? 3
            let at = nums.count == 2 ? Point2(nums[0], nums[1]) : nil
            return .actions([.scroll(at: at, direction: dir, amount: min(max(amount, 1), 20))])
        case "open":
            let name = unquote(restTrimmed)
            guard !name.isEmpty else { return .prose(line) }
            return .actions([.open(name)])
        case "wait":
            let (nums, _) = scanNumbers(Substring(restTrimmed), max: 1)
            return .actions([.wait(min(max(nums.first ?? 1, 0), 10))])
        case "look":
            return .actions([.look])
        case "circle", "arrow":
            let (nums, tail) = scanNumbers(Substring(restTrimmed), max: 2)
            guard nums.count == 2 else { return .prose(line) }
            let label = unquote(tail.trimmingCharacters(in: .whitespaces))
            let pt = Point2(nums[0], nums[1])
            return .actions([verb == "circle" ? .circle(pt, label: label.isEmpty ? nil : label)
                                              : .arrow(pt, label: label.isEmpty ? nil : label)])
        case "clear":
            return .actions([.clear])
        case "confirm":
            return restTrimmed.isEmpty ? .prose(line) : .actions([.confirm(unquote(restTrimmed))])
        case "ask":
            return restTrimmed.isEmpty ? .prose(line) : .actions([.ask(unquote(restTrimmed))])
        case "done":
            return .actions([.done(unquote(restTrimmed))])
        case "say":
            return restTrimmed.isEmpty ? .empty : .actions([.say(unquote(restTrimmed))])
        default:
            return .prose(line)
        }
    }

    // MARK: helpers

    static func stripDecoration(_ input: String) -> String {
        var line = input
        for bullet in ["- ", "* ", "• ", "> "] where line.hasPrefix(bullet) {
            line.removeFirst(bullet.count)
        }
        // "1. " or "2) "
        if let first = line.first, first.isNumber {
            var idx = line.startIndex
            while idx < line.endIndex, line[idx].isNumber { idx = line.index(after: idx) }
            if idx < line.endIndex, line[idx] == "." || line[idx] == ")" {
                let after = line.index(after: idx)
                if after < line.endIndex, line[after] == " " {
                    line = String(line[line.index(after: after)...])
                }
            }
        }
        if line.count >= 2, line.hasPrefix("`"), line.hasSuffix("`") {
            line = String(line.dropFirst().dropLast())
        }
        return line.trimmingCharacters(in: .whitespaces)
    }

    /// Reads up to `max` numbers from the start, skipping separators such as
    /// commas, brackets and "x=" / "y=". Returns what is left after them.
    public static func scanNumbers(_ input: Substring, max: Int) -> (nums: [Double], rest: Substring) {
        let skip: Set<Character> = [" ", "\t", ",", "(", ")", "[", "]", "=", ":", "x", "y", "X", "Y"]
        var nums: [Double] = []
        var idx = input.startIndex
        var restStart = input.startIndex
        while nums.count < max {
            var probe = idx
            while probe < input.endIndex, skip.contains(input[probe]) { probe = input.index(after: probe) }
            var end = probe
            if end < input.endIndex, input[end] == "-" { end = input.index(after: end) }
            let digitsStart = end
            var seenDot = false
            while end < input.endIndex, input[end].isASCII,
                  input[end].isNumber || (input[end] == "." && !seenDot) {
                if input[end] == "." { seenDot = true }
                end = input.index(after: end)
            }
            guard end > digitsStart, let value = Double(input[probe..<end]) else { break }
            nums.append(value)
            idx = end
            restStart = end
        }
        var rest = input[restStart...]
        while let first = rest.first, first == " " || first == "," || first == ")" || first == "]" {
            rest = rest.dropFirst()
        }
        return (nums, rest)
    }

    static func unquote(_ text: String) -> String {
        guard text.count >= 2, let first = text.first, let last = text.last else { return text }
        let pairs: [(Character, Character)] = [("\"", "\""), ("'", "'"), ("“", "”"), ("「", "」")]
        for (open, close) in pairs where first == open && last == close {
            return String(text.dropFirst().dropLast())
        }
        return text
    }

    static func unescape(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        var out = ""
        var iterator = text.makeIterator()
        while let ch = iterator.next() {
            guard ch == "\\" else { out.append(ch); continue }
            guard let next = iterator.next() else { out.append("\\"); break }
            switch next {
            case "n": out.append("\n")
            case "t": out.append("\t")
            case "\\": out.append("\\")
            case "\"": out.append("\"")
            default: out.append("\\"); out.append(next)
            }
        }
        return out
    }

    public static func normalizeCombo(_ combo: String) -> String {
        let aliases: [String: String] = [
            "command": "cmd", "⌘": "cmd", "meta": "cmd", "super": "cmd", "win": "cmd",
            "control": "ctrl", "⌃": "ctrl",
            "option": "opt", "alt": "opt", "⌥": "opt",
            "⇧": "shift",
            "enter": "return", "esc": "escape", "backspace": "delete", "del": "forwarddelete",
            "pgup": "pageup", "pgdn": "pagedown", "page_up": "pageup", "page_down": "pagedown",
            "arrowleft": "left", "arrowright": "right", "arrowup": "up", "arrowdown": "down",
            "spacebar": "space", "plus": "=",
        ]
        // A trailing "+" is the plus key itself: "cmd++" means cmd and plus.
        var text = combo.lowercased()
        if text == "+" { text = "shift+=" } else if text.hasSuffix("++") { text = String(text.dropLast(2)) + "+shift+=" }
        let parts = text.split(separator: "+", omittingEmptySubsequences: true).map { part -> String in
            let p = part.trimmingCharacters(in: .whitespaces)
            return aliases[p] ?? p
        }
        return parts.joined(separator: "+")
    }
}
