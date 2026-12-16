import Foundation

/// Key names to macOS virtual key codes (ANSI layout). Pure data, so it can be tested
/// without posting events.
public struct KeyStroke: Equatable, Sendable {
    public var keyCode: UInt16
    public var command = false
    public var control = false
    public var option = false
    public var shift = false
    public var function = false

    public init(keyCode: UInt16, command: Bool = false, control: Bool = false, option: Bool = false,
                shift: Bool = false, function: Bool = false) {
        self.keyCode = keyCode
        self.command = command
        self.control = control
        self.option = option
        self.shift = shift
        self.function = function
    }
}

public enum KeyMap {
    static let codes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
        "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "return": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43,
        "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50,
        "delete": 51, "escape": 53,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111,
        "home": 115, "pageup": 116, "forwarddelete": 117, "end": 119, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
    ]

    /// Parses a normalized combo such as "cmd+shift+t". Nil when a part is unknown
    /// or there is not exactly one non-modifier key.
    public static func parse(_ combo: String) -> KeyStroke? {
        var stroke: KeyStroke?
        var mods = KeyStroke(keyCode: 0)
        // "cmd++" means cmd and the plus key; handle a trailing "+" literally.
        var text = combo
        var literalPlus = false
        if text.hasSuffix("++") || text == "+" {
            literalPlus = true
            text = String(text.dropLast(text == "+" ? 1 : 2))
        }
        let parts = text.split(separator: "+").map(String.init)
        for part in parts {
            switch part {
            case "cmd": mods.command = true
            case "ctrl": mods.control = true
            case "opt": mods.option = true
            case "shift": mods.shift = true
            case "fn": mods.function = true
            default:
                guard stroke == nil, let code = codes[part] else { return nil }
                stroke = KeyStroke(keyCode: code)
            }
        }
        if literalPlus {
            guard stroke == nil else { return nil }
            stroke = KeyStroke(keyCode: 24)
            mods.shift = true
        }
        guard var result = stroke else { return nil }
        result.command = mods.command
        result.control = mods.control
        result.option = mods.option
        result.shift = mods.shift
        result.function = mods.function
        return result
    }
}
