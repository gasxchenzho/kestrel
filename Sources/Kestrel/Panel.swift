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
    @Published var dryRun = true
    @Published var mode: AgentMode = .drive
    @Published var profile = ""
    @Published var profiles: [String] = []
    @Published var problem = ""
    @Published var focusToken = 0
    /// Replies are read aloud.
    @Published var speaks = false
    @Published var inDock = true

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
        case .idle: return dryRun ? "Ready · dry run" : "Ready · live"
        case .running: return activity.isEmpty ? "Looking at the screen…" : activity
        case .waiting: return "Waiting for you"
        case .paused: return "Paused: you took over"
        }
    }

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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsBubble { bubble }
            inputRow
            toolbar
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(width: 640)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 22).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 22).fill(Look.navy.opacity(0.82))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(frameColor, lineWidth: model.state == .running ? 1.5 : 1))
        .environment(\.colorScheme, .dark)
        .onChange(of: model.focusToken) { focused = true }
        .onAppear { focused = true }
        .onExitCommand { if model.state != .running { model.onHide() } }
    }

    private var frameColor: Color {
        switch model.state {
        case .running: return (model.dryRun ? Look.teal : Look.orange).opacity(0.8)
        case .waiting: return Look.orange.opacity(0.8)
        default: return Look.line
        }
    }

    // MARK: what Kestrel says

    private var showsBubble: Bool { !model.problem.isEmpty || !model.caption.isEmpty || model.isWaiting || model.state == .paused }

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
                if model.state == .paused {
                    HStack(spacing: 8) {
                        Text("You moved the mouse or typed, so Kestrel stopped.").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
                        Button { model.onResume() } label: { Label("Continue", systemImage: "play.fill") }
                            .buttonStyle(PillStyle(fill: Look.orange, text: .white))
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

    // MARK: asking

    private var inputRow: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(red: 1, green: 0.72, blue: 0.45), Look.orange], startPoint: .top, endPoint: .bottom))
                Image(systemName: "bird.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Look.navy)
            }
            .frame(width: 32, height: 32)
            .overlay(Circle().stroke(Look.orange.opacity(model.state == .running ? 0.6 : 0), lineWidth: 2).scaleEffect(pulse ? 1.45 : 1).opacity(pulse ? 0 : 1))
            .onAppear { withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { pulse = true } }

            TextField("", text: $model.input, prompt: Text(placeholder).foregroundStyle(.white.opacity(0.38)))
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .foregroundStyle(.white)
                .focused($focused)
                .onSubmit(send)

            Button(action: model.onMic) {
                Image(systemName: model.listening ? "waveform" : "mic.fill").font(.system(size: 14, weight: .semibold))
                    .symbolEffect(.variableColor.iterative, isActive: model.listening)
            }
            .buttonStyle(RoundStyle(fill: model.listening ? Color.red.opacity(0.85) : Look.chip))
            .help(model.listening ? "Stop listening" : "Talk to Kestrel")

            if model.state == .running {
                Button(action: model.onStop) { Image(systemName: "stop.fill").font(.system(size: 13, weight: .bold)) }
                    .buttonStyle(RoundStyle(fill: Color.red.opacity(0.85)))
                    .help("Stop (or press Esc twice)")
            } else {
                Button(action: send) { Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)) }
                    .buttonStyle(RoundStyle(fill: model.input.isEmpty ? Look.chip : Look.orange))
                    .disabled(model.input.isEmpty)
                    .help("Send (Return)")
            }
        }
    }

    private var placeholder: String {
        if model.listening { return model.heard.isEmpty ? "Listening…" : model.heard }
        return model.mode == .guide ? "What do you want to learn to do?" : "Tell Kestrel what to do…"
    }

    private func send() {
        let text = model.input
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.input = ""
        model.onSubmit(text)
    }

    // MARK: switches

    private var toolbar: some View {
        HStack(spacing: 8) {
            Circle().fill(statusColor).frame(width: 7, height: 7)
            Text(model.statusText).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6)).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            Picker("", selection: $model.mode) {
                Text("Do it").tag(AgentMode.drive)
                Text("Show me").tag(AgentMode.guide)
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small).frame(width: 128)
            .onChange(of: model.mode) { model.onChange() }
            .help("Do it: Kestrel clicks and types. Show me: it only points at things.")

            Button {
                model.dryRun.toggle()
                model.onChange()
            } label: {
                HStack(spacing: 5) {
                    Circle().fill(model.dryRun ? Look.teal : Look.orange).frame(width: 7, height: 7)
                    Text(model.dryRun ? "Dry run" : "Live").font(.system(size: 11.5, weight: .semibold))
                }
                .padding(.horizontal, 9).frame(height: 22)
                .background(Capsule().fill(model.dryRun ? Look.teal.opacity(0.16) : Look.orange.opacity(0.22)))
                .overlay(Capsule().strokeBorder((model.dryRun ? Look.teal : Look.orange).opacity(0.5)))
            }
            .buttonStyle(.plain)
            .help(model.dryRun ? "Dry run: Kestrel only shows where it would click. Click to go live." : "Live: Kestrel really clicks and types. Click for dry run.")

            Menu {
                ForEach(model.profiles, id: \.self) { name in
                    Button { model.profile = name; model.onChange() } label: {
                        if name == model.profile { Label(name, systemImage: "checkmark") } else { Text(name) }
                    }
                }
                Divider()
                Button("Add or change models…") { model.onSettings() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "cpu").font(.system(size: 10.5))
                    Text(shortName(model.profile)).font(.system(size: 11.5)).lineLimit(1)
                }
                .padding(.horizontal, 8).frame(height: 22)
                .background(Capsule().fill(Look.chip))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Model: \(model.profile)")

            Divider().frame(height: 14).overlay(Look.line)

            Button(action: model.onToggleSpeech) {
                Image(systemName: model.speaks ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.system(size: 11.5))
            }
            .buttonStyle(IconStyle(size: 24, tint: model.speaks ? Look.orange : .white.opacity(0.65)))
            .help(model.speaks ? "Replies are read aloud. Click to mute." : "Muted: replies are only shown. Click to hear them.")

            Menu {
                Button("New conversation") { model.onNewSession() }
                Button("Settings…") { model.onSettings() }
                Divider()
                Toggle("Show in Dock", isOn: Binding(get: { model.inDock }, set: { _ in model.onToggleDock() }))
                Toggle("Read replies aloud", isOn: Binding(get: { model.speaks }, set: { _ in model.onToggleSpeech() }))
                Divider()
                Button("Hide the bar  (⌃⌥Space)") { model.onHide() }
                Button("Quit Kestrel") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).frame(width: 24, height: 24)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .foregroundStyle(.white.opacity(0.65))
            .help("More")

            Button(action: model.onHide) { Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)) }
                .buttonStyle(IconStyle(size: 24))
                .help("Hide the bar. Bring it back with ⌃⌥Space, the Dock or the menu bar.")
        }
    }

    private var statusColor: Color {
        switch model.state {
        case .idle: return .white.opacity(0.35)
        case .running: return model.dryRun ? Look.teal : Look.orange
        case .waiting: return .yellow
        case .paused: return .white.opacity(0.6)
        }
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
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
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

/// The floating bar at the bottom of the screen. It can take the keyboard without
/// making Kestrel the active app, and gives it back before the agent types.
@MainActor
final class PanelController {
    let model = PanelModel()
    private let panel: KeyPanel
    private let hosting: NSHostingView<PanelView>

    init() {
        hosting = NSHostingView(rootView: PanelView(model: model))
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 620, height: 110),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        position()
    }

    /// The size the bar wants. Never empty: a bar of no size is on screen and cannot be seen.
    private var wantedSize: NSSize {
        let size = hosting.fittingSize
        return NSSize(width: max(size.width, 640), height: max(size.height, 60))
    }

    /// Bottom centre of the screen the pointer is on.
    private func position() {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let size = wantedSize
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 28, width: size.width, height: size.height), display: true)
    }

    var isVisible: Bool { panel.isVisible }
    var frame: NSRect { panel.frame }
    var fitting: NSSize { hosting.fittingSize }
    var hasKeyboard: Bool { panel.isKeyWindow }

    func showAndFocus() {
        if !panel.isVisible { position() }
        panel.makeKeyAndOrderFront(nil)
        model.focusToken += 1
    }

    func hide() { panel.orderOut(nil) }

    /// Hands the keyboard back to whatever app the person was using; the bar stays visible.
    func releaseKeyboard() {
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    /// Keeps the bar's bottom edge in place when its height changes.
    func refit() {
        let size = wantedSize
        guard abs(size.height - panel.frame.height) > 0.5 else { return }
        let origin = panel.frame.origin
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}
