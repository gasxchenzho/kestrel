import AppKit
import ApplicationServices
import Carbon.HIToolbox
import KestrelCore

/// Runs commands on the real Mac: moves the pointer, clicks, types, presses keys.
/// In dry-run mode it only shows where it would act.
final class MacPerformer: ActionPerformer, @unchecked Sendable {
    /// Marks our own events so the takeover watcher can tell them from the person's.
    static let eventTag: Int64 = 0x4B45_5354

    private let lock = NSLock()
    private var _dryRun = true
    private var _speed: Double = 2400
    private var lastSyntheticPoint: CGPoint?
    private var lastSyntheticAt = Date.distantPast
    private let source: CGEventSource?
    weak var overlay: OverlayController?

    var dryRun: Bool {
        get { lock.withLock { _dryRun } }
        set { lock.withLock { _dryRun = newValue } }
    }

    var speed: Double {
        get { lock.withLock { _speed } }
        set { lock.withLock { _speed = max(300, newValue) } }
    }

    init() {
        source = CGEventSource(stateID: .combinedSessionState)
        source?.userData = MacPerformer.eventTag
    }

    static var canControl: Bool { AXIsProcessTrusted() }

    /// True when an observed event is one we posted ourselves.
    func isOwnEvent(_ event: NSEvent) -> Bool {
        if let cg = event.cgEvent, cg.getIntegerValueField(.eventSourceUserData) == MacPerformer.eventTag { return true }
        // Fallback in case the tag is lost on the way: a mouse event exactly where we just put the pointer.
        let (point, at) = lock.withLock { (lastSyntheticPoint, lastSyntheticAt) }
        guard let point, Date().timeIntervalSince(at) < 0.25, event.type != .keyDown, let cg = event.cgEvent else { return false }
        return abs(cg.location.x - point.x) < 2 && abs(cg.location.y - point.y) < 2
    }

    func perform(_ action: Action, frame: FrameInfo, convention: CoordConvention) async throws {
        func screen(_ p: Point2) -> CGPoint {
            let mapped = frame.screenPoint(p, convention: convention)
            return CGPoint(x: mapped.x, y: mapped.y)
        }
        let dry = dryRun
        if action.touchesComputer, !dry, !MacPerformer.canControl {
            throw PerformError.blocked("Kestrel is not allowed to control the computer yet (Accessibility permission)")
        }
        switch action {
        case .click(let p, let button, let count):
            let target = screen(p)
            try await glide(to: target, dry: dry)
            await overlay?.pulse(at: target)
            if !dry { try await click(at: target, button: button, count: count) }
        case .move(let p):
            try await glide(to: screen(p), dry: dry)
        case .drag(let from, let to):
            let start = screen(from), end = screen(to)
            try await glide(to: start, dry: dry)
            if dry {
                try await glide(to: end, dry: true)
            } else {
                try await drag(from: start, to: end)
            }
        case .type(let text):
            if IsSecureEventInputEnabled() {
                throw PerformError.blocked("a password field has focus; the person has to type this themselves")
            }
            if !dry { try await type(text) } else { try await Task.sleep(for: .milliseconds(80)) }
        case .key(let combo):
            guard let stroke = KeyMap.parse(combo) else { throw PerformError.failed("unknown key \(combo)") }
            if !dry { try await press(stroke) } else { try await Task.sleep(for: .milliseconds(50)) }
        case .scroll(let at, let direction, let amount):
            if let at { try await glide(to: screen(at), dry: dry) }
            if !dry { try await scroll(direction, amount: amount) }
        case .open(let name):
            if !dry { try await open(name) }
        case .wait(let seconds):
            try await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
        case .circle(let p, let label):
            await overlay?.addAnnotation(.init(kind: .circle, point: screen(p), label: label))
        case .arrow(let p, let label):
            await overlay?.addAnnotation(.init(kind: .arrow, point: screen(p), label: label))
        case .clear:
            await overlay?.clearAnnotations()
        case .say, .look, .confirm, .ask, .done:
            break
        }
    }

    // MARK: pointer

    private var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    private func post(_ event: CGEvent?) {
        guard let event else { return }
        event.setIntegerValueField(.eventSourceUserData, value: MacPerformer.eventTag)
        if event.type != .keyDown, event.type != .keyUp {
            lock.withLock {
                lastSyntheticPoint = event.location
                lastSyntheticAt = Date()
            }
        }
        event.post(tap: .cghidEventTap)
    }

    /// Moves the pointer (or, in dry run, only the on-screen marker) along an eased path.
    private func glide(to target: CGPoint, dry: Bool) async throws {
        let start = dry ? (await overlay?.markerPosition() ?? pointer) : pointer
        let distance = hypot(target.x - start.x, target.y - start.y)
        let duration = min(0.45, max(0.04, distance / speed))
        let steps = max(1, Int(duration / 0.008))
        for step in 1...steps {
            try Task.checkCancellation()
            let t = Double(step) / Double(steps)
            let eased = t * t * (3 - 2 * t)
            let point = CGPoint(x: start.x + (target.x - start.x) * eased, y: start.y + (target.y - start.y) * eased)
            if !dry {
                post(CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left))
            }
            await overlay?.moveMarker(to: point)
            try await Task.sleep(for: .milliseconds(8))
        }
    }

    private func click(at point: CGPoint, button: MouseButton, count: Int) async throws {
        let down: CGEventType = button == .left ? .leftMouseDown : .rightMouseDown
        let up: CGEventType = button == .left ? .leftMouseUp : .rightMouseUp
        let cgButton: CGMouseButton = button == .left ? .left : .right
        for index in 1...max(1, count) {
            let press = CGEvent(mouseEventSource: source, mouseType: down, mouseCursorPosition: point, mouseButton: cgButton)
            press?.setIntegerValueField(.mouseEventClickState, value: Int64(index))
            post(press)
            // The button must come up again even if we are interrupted in between.
            try? await Task.sleep(for: .milliseconds(35))
            let release = CGEvent(mouseEventSource: source, mouseType: up, mouseCursorPosition: point, mouseButton: cgButton)
            release?.setIntegerValueField(.mouseEventClickState, value: Int64(index))
            post(release)
            if index < count { try? await Task.sleep(for: .milliseconds(60)) }
        }
        try Task.checkCancellation()
    }

    private func drag(from start: CGPoint, to end: CGPoint) async throws {
        post(CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left))
        var last = start
        defer { post(CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: last, mouseButton: .left)) }
        try await Task.sleep(for: .milliseconds(80))
        let steps = 30
        for step in 1...steps {
            try Task.checkCancellation()
            let t = Double(step) / Double(steps)
            last = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            post(CGEvent(mouseEventSource: source, mouseType: .leftMouseDragged, mouseCursorPosition: last, mouseButton: .left))
            await overlay?.moveMarker(to: last)
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(60))
    }

    private func scroll(_ direction: ScrollDirection, amount: Int) async throws {
        for _ in 0..<max(1, amount) {
            try Task.checkCancellation()
            var vertical: Int32 = 0, horizontal: Int32 = 0
            switch direction {
            case .up: vertical = 3
            case .down: vertical = -3
            case .left: horizontal = 3
            case .right: horizontal = -3
            }
            post(CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 2, wheel1: vertical, wheel2: horizontal, wheel3: 0))
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    // MARK: keyboard

    private func press(_ stroke: KeyStroke) async throws {
        var flags: CGEventFlags = []
        if stroke.command { flags.insert(.maskCommand) }
        if stroke.control { flags.insert(.maskControl) }
        if stroke.option { flags.insert(.maskAlternate) }
        if stroke.shift { flags.insert(.maskShift) }
        if stroke.function { flags.insert(.maskSecondaryFn) }
        let down = CGEvent(keyboardEventSource: source, virtualKey: stroke.keyCode, keyDown: true)
        down?.flags = flags
        post(down)
        try? await Task.sleep(for: .milliseconds(20))
        let up = CGEvent(keyboardEventSource: source, virtualKey: stroke.keyCode, keyDown: false)
        up?.flags = flags
        post(up)
        try await Task.sleep(for: .milliseconds(30))
    }

    /// Types text as Unicode, so it does not depend on the keyboard layout or input method.
    private func type(_ text: String) async throws {
        for piece in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if piece.offset > 0 { try await press(KeyStroke(keyCode: 36)) }
            let units = Array(String(piece.element).utf16)
            var index = 0
            while index < units.count {
                try Task.checkCancellation()
                var end = min(index + 16, units.count)
                // Never split a surrogate pair.
                if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }
                let chunk = Array(units[index..<end])
                let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)
                down?.flags = []
                down?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                post(down)
                let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
                up?.flags = []
                up?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                post(up)
                index = end
                try await Task.sleep(for: .milliseconds(12))
            }
        }
    }

    // MARK: applications

    private func open(_ name: String) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", name]
        process.standardError = Pipe()
        process.standardOutput = Pipe()
        do { try process.run() } catch { throw PerformError.failed("could not start \(name)") }
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw PerformError.failed("no application named \(name)") }
        // `open` returns as soon as macOS has the request; the app may take seconds to show a window.
        // Count it as opening from now, so the next look waits for it.
        try await Task.sleep(for: .milliseconds(150))
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() {
            LaunchWatcher.shared.expect(app)
        }
    }
}

// MARK: what a command is aimed at

extension MacPerformer: TargetInspector {
    func targetLabel(of action: Action, frame: FrameInfo, convention: CoordConvention) async -> String? {
        guard AXIsProcessTrusted() else { return nil }
        switch action {
        case .click(let point, let button, _) where button == .left:
            let target = frame.screenPoint(point, convention: convention)
            return Self.controlName(at: CGPoint(x: target.x, y: target.y))
        case .key(let combo):
            guard let last = combo.split(separator: "+").last, last == "return" || last == "enter" else { return nil }
            return Self.defaultButtonName()
        default:
            return nil
        }
    }

    private static func text(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func child(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    /// The name of the button, link or menu item at a point of the screen (global points, top-left origin).
    static func controlName(at point: CGPoint) -> String? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.4)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success, var element = hit else { return nil }
        let controls: Set<String> = ["AXButton", "AXLink", "AXMenuItem", "AXMenuButton", "AXPopUpButton"]
        var inner: String?
        // The hit is often the text inside the control: walk a few levels up.
        for _ in 0..<4 {
            let name = text(element, kAXTitleAttribute) ?? text(element, kAXDescriptionAttribute) ?? text(element, kAXValueAttribute)
            if controls.contains(text(element, kAXRoleAttribute) ?? "") { return name ?? inner }
            if inner == nil { inner = name }
            guard let parent = child(element, kAXParentAttribute) else { break }
            element = parent
        }
        return nil
    }

    /// The name of the button Return would press in the window that has the keyboard.
    static func defaultButtonName() -> String? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.4)
        guard let app = child(system, kAXFocusedApplicationAttribute),
              let window = child(app, kAXFocusedWindowAttribute),
              let button = child(window, kAXDefaultButtonAttribute) else { return nil }
        return text(button, kAXTitleAttribute) ?? text(button, kAXDescriptionAttribute)
    }
}
