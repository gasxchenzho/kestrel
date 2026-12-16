import AppKit
import KestrelCore
import SwiftUI

@MainActor
final class PanelModel: ObservableObject {
    @Published var input = ""
    @Published var state: AgentState = .idle
    /// What the agent last said to the person.
    @Published var caption = ""
    /// What it is doing right now (last command).
    @Published var activity = ""
    @Published var heard = ""
    @Published var listening = false
    @Published var dryRun = false
    @Published var mode: AgentMode = .drive
    @Published var profile = ""
    @Published var profiles: [String] = []
    @Published var problem = ""
    @Published var focusToken = 0
    /// Replies are read aloud.
    @Published var speaks = false
    @Published var inDock = true
    /// The pointer is on the bar.
    @Published var hovering = false
    /// The bar has the keyboard (you clicked into it or pressed ⌃⌥Space).
    @Published var hasKeyboard = false
    /// Which corner of the bar stays put when it grows: it grows away from the nearest screen edges.
    @Published var growsLeft = false
    @Published var growsDown = false

    var onSubmit: (String) -> Void = { _ in }
    var onStop: () -> Void = {}
    var onResume: () -> Void = {}
    var onMic: () -> Void = {}
    var onSettings: () -> Void = {}
    var onNewSession: () -> Void = {}
    var onChange: () -> Void = {}
    var onHide: () -> Void = {}
    var onToggleSpeech: () -> Void = {}
    var onToggleDock: () -> Void = {}

    var statusText: String {
        switch state {
        case .idle: return dryRun ? "Ready · practice mode" : "Ready"
        case .running: return activity.isEmpty ? "Looking at the screen…" : activity
        case .waiting: return "Waiting for you"
        // Kestrel steps aside while the person uses the mouse, and carries on by itself: nothing to report.
        case .paused: return activity.isEmpty ? "Looking at the screen…" : activity
        }
    }

    /// Running, or stepped aside for a moment while the person uses the mouse: it looks the same.
    var isWorking: Bool { state == .running || state == .paused }

    var isWaiting: Bool { if case .waiting = state { return true } else { return false } }
}

/// Colours of the bar: always dark, so it reads the same over any window.
enum Look {
    static let orange = Color(red: 1.0, green: 0.54, blue: 0.22)
    static let teal = Color(red: 0.30, green: 0.80, blue: 0.78)
    static let navy = Color(red: 0.07, green: 0.09, blue: 0.20)
    static let chip = Color.white.opacity(0.08)
    static let line = Color.white.opacity(0.12)
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @FocusState private var focused: Bool
    @State private var pulse = false

    /// Small by default; the field and buttons appear when the pointer is on it,
    /// while you type or talk, and while Kestrel asks you something.
    private var open: Bool {
        model.hovering || model.hasKeyboard || model.listening || !model.input.isEmpty || model.isWaiting
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsBubble && !model.growsDown { bubble.transition(bubbleIn) }
            row
            if showsBubble && model.growsDown { bubble.transition(bubbleIn) }
        }
        // The same inset open or closed, so the bird never shifts when the bar opens.
        .padding(PanelController.inset)
        .frame(width: wide ? 460 : nil)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: corner, style: .continuous).fill(
                    LinearGradient(colors: [Look.navy.opacity(0.78), Look.navy.opacity(0.92)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(frameColor, lineWidth: model.isWorking || model.isWaiting ? 1.5 : 0))
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        .environment(\.colorScheme, .dark)
        .animation(Self.spring, value: open)
        .animation(Self.spring, value: showsBubble)
        .animation(Self.spring, value: model.isWorking)
        .onChange(of: model.focusToken) { focused = true }
        .onExitCommand { if !model.isWorking { model.onHide() } }
    }

    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.86)

    private var wide: Bool { open || showsBubble }

    private var bubbleIn: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .move(edge: model.growsDown ? .top : .bottom)), removal: .opacity)
    }

    /// Appears out of the bird and slides back into it.
    private var reveal: AnyTransition {
        .opacity.combined(with: .scale(scale: 0.92, anchor: model.growsLeft ? .trailing : .leading))
    }

    /// The bird stays where it is; the rest unfolds away from the screen edge.
    private var row: some View {
        HStack(spacing: 8) {
            if !model.growsLeft { orb }
            if open {
                controls.transition(reveal)
            } else if model.isWorking {
                HStack(spacing: 8) {
                    Text(model.statusText).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1).truncationMode(.middle).frame(maxWidth: 220, alignment: .leading)
                    stopButton
                }
                .transition(reveal)
            } else if model.dryRun {
                Text("Practice").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Look.teal).padding(.horizontal, 4)
                    .transition(reveal)
            }
            if model.growsLeft { orb }
        }
    }

    private var corner: CGFloat { wide ? 20 : 24 }

    private var frameColor: Color {
        switch model.state {
        case .running, .paused: return (model.dryRun ? Look.teal : Look.orange).opacity(0.8)
        case .waiting: return Look.orange.opacity(0.8)
        default: return Look.line
        }
    }

    // MARK: small

    private var orb: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(red: 1, green: 0.72, blue: 0.45), Look.orange], startPoint: .top, endPoint: .bottom))
            Image(systemName: "bird.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.navy)
        }
        .frame(width: 30, height: 30)
        .shadow(color: Look.orange.opacity(model.isWorking ? 0.55 : 0.25), radius: model.isWorking ? 8 : 4)
        .overlay(Circle().stroke(Look.orange.opacity(model.isWorking ? 0.6 : 0), lineWidth: 2).scaleEffect(pulse ? 1.45 : 1).opacity(pulse ? 0 : 1))
        .onAppear { withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { pulse = true } }
    }

    private var stopButton: some View {
        Button(action: model.onStop) { Image(systemName: "stop.fill").font(.system(size: 11, weight: .bold)) }
            .buttonStyle(RoundStyle(fill: Color.red.opacity(0.85), size: 28))
            .help("Stop (or press Esc twice)")
    }

    // MARK: what Kestrel says

    private var showsBubble: Bool { !model.problem.isEmpty || !model.caption.isEmpty || model.isWaiting }

    private var bubble: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: model.problem.isEmpty ? "bubble.left.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundStyle(model.problem.isEmpty ? Look.orange : Color.red)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 8) {
                if !model.problem.isEmpty {
                    Text(model.problem).font(.system(size: 13)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !model.caption.isEmpty {
                    Text(model.caption).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                if case .waiting(let question) = model.state {
                    if question != model.caption {
                        Text(question).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(3)
                    }
                    HStack(spacing: 8) {
                        Button { model.onSubmit("Yes, go ahead.") } label: {
                            Label("Yes, go ahead", systemImage: "checkmark").padding(.horizontal, 4)
                        }
                        .buttonStyle(PillStyle(fill: Look.orange, text: .white))
                        .keyboardShortcut(.defaultAction)
                        Button { model.onSubmit("No, do not do that.") } label: {
                            Label("No", systemImage: "xmark").padding(.horizontal, 4)
                        }
                        .buttonStyle(PillStyle(fill: Look.chip, text: .white))
                    }
                }
            }
            Spacer(minLength: 0)
            if !model.isWaiting {
                Button {
                    model.caption = ""
                    model.problem = ""
                } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                .buttonStyle(IconStyle(size: 20))
                .help("Hide this message")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
    }

    // MARK: open

    private var controls: some View {
        HStack(spacing: 8) {
            TextField("", text: $model.input, prompt: Text(placeholder).foregroundStyle(.white.opacity(0.4)))
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .focused($focused)
                .onSubmit(send)

            Button(action: model.onMic) {
                Image(systemName: model.listening ? "waveform" : "mic.fill").font(.system(size: 13, weight: .semibold))
                    .symbolEffect(.variableColor.iterative, isActive: model.listening)
            }
            .buttonStyle(RoundStyle(fill: model.listening ? Color.red.opacity(0.85) : Look.chip, size: 28))
            .help(model.listening ? "Stop listening" : "Talk to Kestrel")

            if model.isWorking {
                stopButton
            } else {
                Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)) }
                    .buttonStyle(RoundStyle(fill: model.input.isEmpty ? Look.chip : Look.orange, size: 28))
                    .disabled(model.input.isEmpty)
                    .help("Send (Return)")
            }
            more
        }
    }

    private var placeholder: String {
        if model.listening { return model.heard.isEmpty ? "Listening…" : model.heard }
        if model.isWorking { return model.statusText }
        return model.dryRun ? "Practice mode · tell Kestrel what to do" : "Tell Kestrel what to do"
    }

    private func send() {
        let text = model.input
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.input = ""
        model.onSubmit(text)
    }

    /// Everything else lives here, out of the way.
    private var more: some View {
        Menu {
            Button("New conversation") { model.onNewSession() }
            Menu("Model: \(shortName(model.profile))") {
                ForEach(model.profiles, id: \.self) { name in
                    Button { model.profile = name; model.onChange() } label: {
                        if name == model.profile { Label(name, systemImage: "checkmark") } else { Text(name) }
                    }
                }
                Divider()
                Button("Add or change models…") { model.onSettings() }
            }
            Divider()
            Toggle("Read replies aloud", isOn: Binding(get: { model.speaks }, set: { _ in model.onToggleSpeech() }))
            Toggle("Practice mode (only show, do not click)", isOn: Binding(get: { model.dryRun }, set: { model.dryRun = $0; model.onChange() }))
            Toggle("Show in Dock", isOn: Binding(get: { model.inDock }, set: { _ in model.onToggleDock() }))
            Divider()
            Button("Settings…") { model.onSettings() }
            Button("Hide  (⌃⌥Space or click the Dock icon)") { model.onHide() }
            Button("Quit Kestrel") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).frame(width: 24, height: 28)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .foregroundStyle(.white.opacity(0.65))
        .help("More")
    }

    /// "vLLM: qwen4-35b-a3b" reads as "qwen4-35b-a3b": the model is what people recognise.
    private func shortName(_ profile: String) -> String {
        let tail = profile.split(separator: ":").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? profile
        return tail.count > 22 ? String(tail.prefix(21)) + "…" : tail
    }
}

struct PillStyle: ButtonStyle {
    var fill: Color
    var text: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(text)
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(fill.opacity(configuration.isPressed ? 0.75 : 1)))
    }
}

struct RoundStyle: ButtonStyle {
    var fill: Color
    var size: CGFloat = 32
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(fill.opacity(configuration.isPressed ? 0.7 : 1)))
            .contentShape(Circle())
    }
}

struct IconStyle: ButtonStyle {
    var size: CGFloat
    var tint: Color = .white.opacity(0.65)
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(Circle().fill(Color.white.opacity(configuration.isPressed ? 0.16 : 0.0001)))
            .contentShape(Circle())
    }
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The bar inside a fixed, see-through window, pinned to the corner it grows away from.
/// The window never changes size, so the bar can grow and shrink with a smooth animation.
struct PanelCanvas: View {
    @ObservedObject var model: PanelModel
    var onFrame: (CGRect) -> Void

    var body: some View {
        PanelView(model: model)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onFrame($0) }
            .padding(PanelController.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: Alignment(horizontal: model.growsLeft ? .trailing : .leading, vertical: model.growsDown ? .top : .bottom))
    }
}

final class CanvasPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    /// Kestrel keeps the bar on screen itself. macOS would push the see-through window
    /// below the menu bar, and the bar inside it would jump away from where it was dropped.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// The floating bar. The bird is its anchor: it stays exactly where you put it, and the
/// rest of the bar opens away from the nearest screen edges. It can take the keyboard
/// without making Kestrel the active app, and gives it back before the agent types.
@MainActor
final class PanelController {
    static let margin: CGFloat = 28
    static let inset: CGFloat = 8
    static let orb: CGFloat = 30
    static let wide: CGFloat = 460
    static let canvas = NSSize(width: wide + 2 * margin, height: 440)
    /// From the canvas corner the bar is pinned to, to the centre of the bird.
    static let orbOffset = margin + inset + orb / 2

    let model = PanelModel()
    private let panel: CanvasPanel
    private let hosting: NSHostingView<PanelCanvas>
    private var watch: Timer?
    private var lastInside = Date.distantPast
    /// Where the bar is, in the window's own coordinates (top-left origin).
    private var barRect = CGRect.zero
    private var settingFrame = false
    private var draggedSincePress = false
    private var wasPressed = false

    init() {
        var report: (CGRect) -> Void = { _ in }
        hosting = NSHostingView(rootView: PanelCanvas(model: model, onFrame: { report($0) }))
        panel = CanvasPanel(contentRect: NSRect(origin: .zero, size: Self.canvas),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        report = { [weak self] rect in self?.barRect = rect }
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.settingFrame else { return }
                self.draggedSincePress = true
            }
        }
        placeAtBottomCentre()
        watchPointer()
    }

    /// The bar on screen (bottom-left origin).
    var frame: NSRect {
        let window = panel.frame
        return NSRect(x: window.minX + barRect.minX, y: window.maxY - barRect.maxY, width: barRect.width, height: barRect.height)
    }
    var fitting: NSSize { barRect.size }
    var isVisible: Bool { panel.isVisible }
    var hasKeyboard: Bool { panel.isKeyWindow }

    private func screen(for point: NSPoint) -> NSScreen? {
        NSScreen.screens.first(where: { $0.frame.contains(point) })
            ?? NSScreen.screens.min(by: { distance($0.frame, point) < distance($1.frame, point) })
    }

    private func distance(_ rect: NSRect, _ p: NSPoint) -> CGFloat {
        let dx = max(rect.minX - p.x, 0, p.x - rect.maxX), dy = max(rect.minY - p.y, 0, p.y - rect.maxY)
        return dx * dx + dy * dy
    }

    /// The centre of the bird on screen, from where the window is.
    private var orbCentre: NSPoint {
        let w = panel.frame
        return NSPoint(x: model.growsLeft ? w.maxX - Self.orbOffset : w.minX + Self.orbOffset,
                       y: model.growsDown ? w.maxY - Self.orbOffset : w.minY + Self.orbOffset)
    }

    /// The window frame that puts the bird's centre at `orb`.
    private func windowFrame(orb: NSPoint) -> NSRect {
        let size = Self.canvas
        let x = model.growsLeft ? orb.x + Self.orbOffset - size.width : orb.x - Self.orbOffset
        let y = model.growsDown ? orb.y + Self.orbOffset - size.height : orb.y - Self.orbOffset
        return NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }

    /// Below the middle of the screen, a little left of centre, so the open bar is centred.
    private func placeAtBottomCentre() {
        guard let screen = screen(for: NSEvent.mouseLocation) else { return }
        let visible = screen.visibleFrame
        model.growsLeft = false
        model.growsDown = false
        let orb = NSPoint(x: visible.midX - Self.wide / 2 + Self.inset + Self.orb / 2, y: visible.minY + 24 + Self.inset + Self.orb / 2)
        setWindow(windowFrame(orb: orb), animated: false)
    }

    private func setWindow(_ rect: NSRect, animated: Bool) {
        settingFrame = true
        if animated {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(rect, display: true)
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated { self?.settingFrame = false }
            })
        } else {
            panel.setFrame(rect, display: true)
            settingFrame = false
        }
    }

    /// After a drag: open away from the nearest edges, and keep the bird fully on screen
    /// with room for the whole bar to open.
    private func dropped(animated: Bool = true) {
        let orb = orbCentre
        guard let screen = screen(for: orb) else { return }
        let visible = screen.visibleFrame
        let left = orb.x > visible.midX
        let down = orb.y > visible.midY
        let reach = Self.wide - Self.inset - Self.orb / 2   // from the bird's centre to the far end of the open bar
        let near = Self.inset + Self.orb / 2 + 4            // from the bird's centre to the near end, plus air
        var x = orb.x, y = orb.y
        x = left ? min(max(x, visible.minX + reach + 4), visible.maxX - near) : max(min(x, visible.maxX - reach - 4), visible.minX + near)
        y = min(max(y, visible.minY + near), visible.maxY - near)
        // The direction may flip: re-pin the canvas without moving the bird, then glide it into place.
        if left != model.growsLeft || down != model.growsDown {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                model.growsLeft = left
                model.growsDown = down
            }
            setWindow(windowFrame(orb: orb), animated: false)
        }
        let target = windowFrame(orb: NSPoint(x: x, y: y))
        if abs(target.minX - panel.frame.minX) > 0.5 || abs(target.minY - panel.frame.minY) > 0.5 {
            setWindow(target, animated: animated)
        }
    }

    /// Opens the bar while the pointer is on it, closes it a moment after the pointer leaves,
    /// and lets clicks through everywhere else in the see-through window.
    private func watchPointer() {
        watch?.invalidate()
        watch = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard panel.isVisible else { return }
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        if pressed, !wasPressed { draggedSincePress = false }
        if !pressed, wasPressed, draggedSincePress {
            draggedSincePress = false
            dropped()
        }
        wasPressed = pressed
        let inside = frame.insetBy(dx: -6, dy: -6).contains(NSEvent.mouseLocation)
        if pressed, draggedSincePress {
            // Mid-drag: keep the bar small and keep the mouse.
            if model.hovering { model.hovering = false }
            return
        }
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        if inside { lastInside = Date() }
        let hovering = inside || Date().timeIntervalSince(lastInside) < 0.6
        if model.hovering != hovering { model.hovering = hovering }
        if model.hasKeyboard != panel.isKeyWindow { model.hasKeyboard = panel.isKeyWindow }
    }

    func showAndFocus() {
        panel.ignoresMouseEvents = false
        panel.makeKeyAndOrderFront(nil)
        model.hasKeyboard = true
        model.focusToken += 1
    }

    /// Shows the small bar without taking the keyboard.
    func show() {
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }

    /// Hands the keyboard back to whatever app the person was using; the bar stays visible.
    func releaseKeyboard() {
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
        model.hasKeyboard = false
    }

    /// The window no longer changes size: the bar animates inside it.
    func refit() {}

    // MARK: for the self-check

    /// Pretends the bird was dragged to `point` and let go there.
    func drop(birdAt point: NSPoint) {
        setWindow(windowFrame(orb: point), animated: false)
        dropped(animated: false)
    }
    /// Where the bird is drawn on screen, from the laid-out bar.
    var birdOnScreen: NSPoint {
        let bar = frame
        let y = model.growsDown ? bar.maxY - Self.inset - Self.orb / 2 : bar.minY + Self.inset + Self.orb / 2
        return NSPoint(x: model.growsLeft ? bar.maxX - Self.inset - Self.orb / 2 : bar.minX + Self.inset + Self.orb / 2, y: y)
    }
}
