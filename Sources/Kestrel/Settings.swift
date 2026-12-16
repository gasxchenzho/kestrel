import AppKit
import ApplicationServices
import AVFoundation
import KestrelCore
import SwiftUI

@MainActor
final class SettingsModel: ObservableObject {
    @Published var config: KestrelConfig
    @Published var editing: String
    @Published var keyInput = ""
    @Published var keyStored = false
    @Published var testResult = ""
    @Published var screenOK = false
    @Published var controlOK = false
    @Published var micOK = false
    var onSave: (KestrelConfig) -> Void = { _ in }

    init(config: KestrelConfig) {
        self.config = config
        self.editing = config.selectedProfile
        refresh()
    }

    var index: Int? { config.profiles.firstIndex { $0.id == editing } }

    func refresh() {
        screenOK = CGPreflightScreenCaptureAccess()
        controlOK = AXIsProcessTrusted()
        micOK = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        keyStored = KeyStore.has(profile: editing)
    }

    func save() {
        try? config.save()
        onSave(config)
    }

    func storeKey() {
        guard !keyInput.isEmpty else { return }
        keyStored = KeyStore.write(profile: editing, key: keyInput)
        keyInput = ""
    }

    func add(_ preset: ProviderPreset) {
        var profile = Presets.profile(from: preset)
        var n = 2
        while config.profiles.contains(where: { $0.id == profile.id }) {
            profile.id = "\(preset.title) \(n)"
            n += 1
        }
        config.profiles.append(profile)
        editing = profile.id
        refresh()
        testResult = preset.note
    }

    func removeCurrent() {
        guard editing != KestrelConfig.demoProfileID, config.profiles.count > 1 else { return }
        config.profiles.removeAll { $0.id == editing }
        if config.selectedProfile == editing { config.selectedProfile = config.profiles[0].id }
        editing = config.selectedProfile
        refresh()
    }

    func test() {
        guard let index else { return }
        let profile = config.profiles[index]
        testResult = "Asking…"
        Task {
            let began = Date()
            var text = ""
            do {
                let client = try ModelClients.make(for: profile)
                for try await event in client.stream(ModelRequest(system: "Answer in five words or fewer.", turns: [ChatTurn(role: .user, text: "Say hello.")])) {
                    if case .text(let delta) = event { text += delta }
                    if case .error(let message) = event { throw ModelError.api(message) }
                }
                testResult = "Works (\(Int(Date().timeIntervalSince(began) * 1000)) ms): \(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))"
            } catch {
                testResult = "Failed: \(error.localizedDescription.prefix(300))"
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section("Permissions") {
                permissionRow("See the screen (Screen Recording)", ok: model.screenOK) {
                    if !CGRequestScreenCaptureAccess() { open("Privacy_ScreenCapture") }
                }
                permissionRow("Control mouse and keyboard (Accessibility)", ok: model.controlOK) {
                    let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                    if !AXIsProcessTrustedWithOptions(options) { open("Privacy_Accessibility") }
                }
                permissionRow("Hear you (Microphone)", ok: model.micOK) {
                    AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in model.refresh() } }
                }
                Text("Screen Recording takes effect after Kestrel is restarted.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Model") {
                Picker("Profile", selection: $model.editing) {
                    ForEach(model.config.profiles) { Text($0.id).tag($0.id) }
                }
                .onChange(of: model.editing) { model.refresh(); model.testResult = "" }
                HStack {
                    Menu("Add a provider…") {
                        ForEach(Presets.all, id: \.id) { preset in
                            Button(preset.title) { model.add(preset) }
                        }
                    }
                    .fixedSize()
                    Button("Use this one") { model.config.selectedProfile = model.editing }
                        .disabled(model.config.selectedProfile == model.editing)
                    Spacer()
                    Button("Remove") { model.removeCurrent() }.disabled(model.editing == KestrelConfig.demoProfileID)
                }
                if let index = model.index, model.editing != KestrelConfig.demoProfileID {
                    Picker("Format", selection: $model.config.profiles[index].format) {
                        Text("OpenAI chat (most providers and local servers)").tag(WireFormat.openai)
                        Text("Anthropic Messages (Claude)").tag(WireFormat.anthropic)
                        Text("Codex CLI (ChatGPT plan, no key)").tag(WireFormat.codex)
                    }
                    TextField(model.config.profiles[index].format == .codex ? "Path of codex (empty: find it)" : "Address", text: $model.config.profiles[index].baseURL)
                    TextField(model.config.profiles[index].format == .codex ? "Model (empty: the plan's default)" : "Model", text: $model.config.profiles[index].model)
                    Picker("Actions as", selection: Binding(
                        get: { model.config.profiles[index].dialect ?? .lines },
                        set: { model.config.profiles[index].dialect = $0 })) {
                        Text("text commands, one per line (any model)").tag(Dialect.lines)
                        Text("function calls (Qwen and other GUI-trained models)").tag(Dialect.tools)
                    }
                    Picker("Positions are", selection: $model.config.profiles[index].coords) {
                        Text("pixels of the screenshot").tag(CoordConvention.pixels)
                        Text("0 to 1000").tag(CoordConvention.norm1000)
                        Text("0 to 1").tag(CoordConvention.norm1)
                    }
                    TextField("Screenshot longest side (px)", value: $model.config.profiles[index].maxImageEdge, format: .number)
                    TextField("Extra request fields (JSON)", text: Binding(
                        get: { model.config.profiles[index].extraBodyJSON ?? "" },
                        set: { model.config.profiles[index].extraBodyJSON = $0.isEmpty ? nil : $0 }))
                    if model.config.profiles[index].format != .codex {
                    HStack {
                        SecureField(model.keyStored ? "A key is stored. Type a new one to replace it." : "API key", text: $model.keyInput)
                        Button("Store") { model.storeKey() }.disabled(model.keyInput.isEmpty)
                    }
                    }
                    HStack {
                        Button("Test") { model.save(); model.test() }
                        Text(model.testResult).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
            }
            Section("Voice and pointer") {
                TextField("Speech language (for example zh-CN, en-US)", text: $model.config.speechLocale)
                Toggle("Read replies aloud", isOn: $model.config.speakReplies)
                Toggle("Show Kestrel in the Dock", isOn: Binding(get: { model.config.showInDock ?? true }, set: { model.config.showInDock = $0 }))
                HStack {
                    Text("Pointer speed")
                    Slider(value: $model.config.mouseSpeed, in: 600...6000)
                }
            }
            HStack {
                Spacer()
                Button("Save") { model.save() }.keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 640)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in model.refresh() }
    }

    private func permissionRow(_ title: String, ok: Bool, grant: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(ok ? Color.green : Color.orange)
            Text(title)
            Spacer()
            if !ok { Button("Allow…", action: grant) }
        }
    }

    private func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

@MainActor
final class SettingsWindow {
    private var window: NSWindow?
    private var model: SettingsModel?

    func show(config: KestrelConfig, onSave: @escaping (KestrelConfig) -> Void) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let model = SettingsModel(config: config)
        model.onSave = onSave
        self.model = model
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Kestrel Settings"
        window.contentView = NSHostingView(rootView: SettingsView(model: model))
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.window = nil
                self?.model = nil
            }
        }
    }
}
