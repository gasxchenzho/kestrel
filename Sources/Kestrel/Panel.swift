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

    var onSubmit: (String) -> Void = { _ in }
    var onStop: () -> Void = {}
    var onResume: () -> Void = {}
    var onMic: () -> Void = {}
    var onSettings: () -> Void = {}
    var onNewSession: () -> Void = {}
    var onChange: () -> Void = {}

    var statusText: String {
        switch state {
        case .idle: return dryRun ? "Ready · dry run (shows, does not click)" : "Ready · live"
        case .running: return activity.isEmpty ? "Looking…" : activity
        case .waiting: return "Waiting for you"
        case .paused: return "Paused: you took over"
        }
    }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.problem.isEmpty {
                Text(model.problem)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.caption.isEmpty {
                Text(model.caption)
                    .font(.system(size: 15, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if case .waiting(let question) = model.state {
                HStack {
                    if question != model.caption {
                        Text(question).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                    }
                    Spacer()
                    Button("No") { model.onSubmit("No, do not do that.") }
                    Button("Yes, go ahead") { model.onSubmit("Yes, go ahead.") }
                        .keyboardShortcut(.defaultAction)
                }
            }
            if model.state == .paused {
                HStack {
                    Text("You moved the mouse or typed, so I stopped.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Continue") { model.onResume() }
                }
            }
            HStack(spacing: 8) {
                Button(action: model.onMic) {
                    Image(systemName: model.listening ? "mic.fill" : "mic")
                        .foregroundStyle(model.listening ? Color.red : Color.primary)
                }
                .help(model.listening ? "Stop listening" : "Talk")
                TextField(model.listening && !model.heard.isEmpty ? model.heard : "Tell me what to do…", text: $model.input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($focused)
                    .onSubmit {
                        let text = model.input
                        model.input = ""
                        model.onSubmit(text)
                    }
                if model.state == .running {
                    Button(action: model.onStop) { Image(systemName: "stop.fill") }
                        .help("Stop (or press Escape twice)")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
            HStack(spacing: 10) {
                Circle()
                    .fill(model.state == .running ? (model.dryRun ? Color.teal : Color.orange) : Color.secondary.opacity(0.5))
                    .frame(width: 8, height: 8)
                Text(model.statusText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Picker("", selection: $model.profile) {
                    ForEach(model.profiles, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(maxWidth: 170)
                .onChange(of: model.profile) { model.onChange() }
                Picker("", selection: $model.mode) {
                    Text("Do it").tag(AgentMode.drive)
                    Text("Show me").tag(AgentMode.guide)
                }
                .labelsHidden()
                .frame(maxWidth: 100)
                .onChange(of: model.mode) { model.onChange() }
                Toggle("Live", isOn: Binding(get: { !model.dryRun }, set: { model.dryRun = !$0; model.onChange() }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help("Off: only shows what it would do. On: really clicks and types.")
                Menu {
                    Button("New conversation") { model.onNewSession() }
                    Button("Settings…") { model.onSettings() }
                    Divider()
                    Button("Quit Kestrel") { NSApp.terminate(nil) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 28)
            }
            .font(.caption)
        }
        .padding(12)
        .frame(width: 620)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.12)))
        .onChange(of: model.focusToken) { focused = true }
        .onAppear { focused = true }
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
        return NSSize(width: max(size.width, 620), height: max(size.height, 60))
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
