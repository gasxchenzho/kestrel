import AppKit
import ApplicationServices
import AVFoundation
import KestrelCore
import SwiftUI

/// First-run setup: the three permissions, each with the reason, a button that opens the
/// right page of System Settings, and the app itself as a tile to drag into the list there.
@MainActor
final class OnboardingModel: ObservableObject {
    @Published var screenOK = false
    @Published var controlOK = false
    @Published var micOK = false
    @Published var profile = ""
    @Published var askedScreen = false
    @Published var askedControl = false
    let adHoc = BuildIdentity.isAdHoc
    var onDone: () -> Void = {}
    var onChooseModel: () -> Void = {}

    func refresh() {
        screenOK = CGPreflightScreenCaptureAccess()
        controlOK = AXIsProcessTrusted()
        micOK = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }

    func allowScreen() {
        askedScreen = true
        // Asking once puts Kestrel into the list; the switch itself is the person's to flip.
        if !CGRequestScreenCaptureAccess() { open("Privacy_ScreenCapture") }
    }

    func allowControl() {
        askedControl = true
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) { open("Privacy_Accessibility") }
    }

    func allowMic() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in self.refresh() } }
        } else {
            open("Privacy_Microphone")
        }
    }

    /// The switch in System Settings is on and Kestrel still is not allowed: the entry there was
    /// made for an earlier build. Remove Kestrel's own entry and ask again.
    func startOver(_ service: String) {
        PermissionRepair.reset(service)
        if service == PermissionRepair.control { allowControl() } else { allowScreen() }
    }

    /// Screen Recording only applies to a newly started app.
    func reopen() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

/// The app as something you can pick up: dropping it on a privacy list in System Settings adds it there.
final class AppDragView: NSView, NSDraggingSource {
    private let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)

    override var intrinsicContentSize: NSSize { NSSize(width: 44, height: 44) }

    override func draw(_ dirtyRect: NSRect) {
        icon.draw(in: bounds.insetBy(dx: 2, dy: 2))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
        item.setDraggingFrame(bounds, contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .generic, .link]
    }
}

struct AppDragTile: NSViewRepresentable {
    func makeNSView(context: Context) -> AppDragView { AppDragView() }
    func updateNSView(_ view: AppDragView, context: Context) {}
}

struct OnboardingView: View {
    @ObservedObject var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set up Kestrel").font(.title2.bold())
                    Text("Kestrel needs your say-so for three things. macOS keeps each switch in System Settings.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            step(1, "See your screen", "Screen Recording. Screenshots go only to the model you choose.", ok: model.screenOK,
                 action: "Open Screen Recording", draggable: true) { model.allowScreen() }
            if model.askedScreen, !model.screenOK {
                HStack {
                    Text("Switched it on? Screen Recording only applies after a restart.").font(.caption).foregroundStyle(.secondary)
                    Button("Reopen Kestrel") { model.reopen() }.controlSize(.small)
                    Button("Still not? Start over") { model.startOver(PermissionRepair.screen) }.controlSize(.small)
                }
                .padding(.leading, 44)
            }
            step(2, "Use the mouse and keyboard", "Accessibility. Also lets Kestrel read the name of a button before it clicks, so it can stop at Send, Pay and Delete.",
                 ok: model.controlOK, action: "Open Accessibility", draggable: true) { model.allowControl() }
            if model.askedControl, !model.controlOK {
                HStack {
                    Text("Switched on in Settings, and still not ticked here? The entry is from an older build.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Start over") { model.startOver(PermissionRepair.control) }.controlSize(.small)
                }
                .padding(.leading, 44)
            }
            step(3, "Hear you", "Microphone, optional. Speech is turned into text on this Mac.", ok: model.micOK,
                 action: "Allow Microphone", draggable: false) { model.allowMic() }
            if model.adHoc {
                Text("This build is signed ad hoc, so macOS will ask for these again after every rebuild. Building with a code-signing identity keeps them (see scripts/bundle.sh).")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Model: \(model.profile)").font(.callout)
                    Text("Starts in dry run: Kestrel shows where it would click and touches nothing until you switch Live on.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Choose a model…") { model.onChooseModel() }
                Button(model.screenOK && model.controlOK ? "Start" : "Continue anyway") { model.onDone() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 600)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in model.refresh() }
    }

    private func step(_ number: Int, _ title: String, _ detail: String, ok: Bool, action: String, draggable: Bool,
                      perform: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(ok ? Color.green : Color.secondary.opacity(0.18)).frame(width: 30, height: 30)
                if ok { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white) }
                else { Text("\(number)").font(.system(size: 14, weight: .semibold)) }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !ok {
                    HStack(spacing: 10) {
                        Button(action, action: perform)
                        if draggable {
                            HStack(spacing: 8) {
                                AppDragTile().frame(width: 44, height: 44)
                                Text("or drag this into\nthe list in Settings").font(.caption).foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(.secondary.opacity(0.6)))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.07)))
    }
}

@MainActor
final class OnboardingWindow {
    private var window: NSWindow?
    let model = OnboardingModel()

    var isVisible: Bool { window?.isVisible ?? false }

    func show() {
        model.refresh()
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingView(rootView: OnboardingView(model: model))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: hosting.fittingSize), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Welcome to Kestrel"
        window.contentView = hosting
        window.isReleasedWhenClosed = false
        // Stays above System Settings, so the tile can be dragged straight across.
        window.level = .floating
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    func close() {
        window?.orderOut(nil)
    }
}
