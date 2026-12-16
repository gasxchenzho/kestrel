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
        select(profile.id)
        testResult = preset.note
    }

    /// The model shown is the model used.
    func select(_ id: String) {
        editing = id
        config.selectedProfile = id
        keyInput = ""
        testResult = ""
        refresh()
    }

    func removeCurrent() {
        guard editing != KestrelConfig.demoProfileID, config.profiles.count > 1 else { return }
        config.profiles.removeAll { $0.id == editing }
        select(config.profiles[0].id)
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
    @State private var advanced = false

    var body: some View {
        Form {
            Section {
                HStack {
                    Picker("Model", selection: Binding(get: { model.editing }, set: { model.select($0) })) {
                        ForEach(model.config.profiles) { Text(Self.friendly($0.id)).tag($0.id) }
                    }
                    Menu {
                        ForEach(Presets.all, id: \.id) { preset in
                            Button(preset.title) { model.add(preset) }
                        }
                    } label: { Image(systemName: "plus") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("Add a model")
                    Button { model.removeCurrent() } label: { Image(systemName: "minus") }
                        .buttonStyle(.borderless)
                        .disabled(model.editing == KestrelConfig.demoProfileID)
                        .help("Remove this model")
                }
                if let index = model.index {
                    profileDetails(index)
                }
            } header: {
                Text("Model")
            } footer: {
                Text("Kestrel sends screenshots only to the model chosen here.").font(.caption).foregroundStyle(.secondary)
            }

            Section("General") {
                Toggle("Read replies aloud", isOn: $model.config.speakReplies)
                Toggle("Show Kestrel in the Dock", isOn: Binding(get: { model.config.showInDock ?? true }, set: { model.config.showInDock = $0 }))
                Toggle("Practice mode (show where it would click, do not click)", isOn: $model.config.dryRun)
                TextField("Speech language", text: $model.config.speechLocale, prompt: Text("zh-CN, en-US …"))
            }

            Section("Permissions") {
                permissionRow("See the screen", ok: model.screenOK) {
                    if !CGRequestScreenCaptureAccess() { open("Privacy_ScreenCapture") }
                }
                permissionRow("Use the mouse and keyboard", ok: model.controlOK) {
                    let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                    if !AXIsProcessTrustedWithOptions(options) { open("Privacy_Accessibility") }
                }
                permissionRow("Hear you (optional)", ok: model.micOK) {
                    AVCaptureDevice.requestAccess(for: .audio) { _ in Task { @MainActor in model.refresh() } }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 560)
        .onChange(of: model.config) { model.save() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in model.refresh() }
    }

    @ViewBuilder
    private func profileDetails(_ index: Int) -> some View {
        let profile = model.config.profiles[index]
        if profile.id == KestrelConfig.demoProfileID {
            Text("A scripted demo: no model is called. Add a model with + to let Kestrel do real work.")
                .font(.callout).foregroundStyle(.secondary)
        } else if profile.format == .codex {
            Text("Uses your ChatGPT plan through the Codex CLI, no API key. Sign in once in Terminal with `codex login`.")
                .font(.callout).foregroundStyle(.secondary)
            testRow
        } else {
            TextField("Model name", text: $model.config.profiles[index].model, prompt: Text("for example claude-opus-5-5"))
            if Self.needsKey(profile) {
                HStack {
                    SecureField("API key", text: $model.keyInput, prompt: Text(model.keyStored ? "Stored. Paste a new one to replace it." : "Paste your key"))
                    Button("Save key") { model.storeKey() }.disabled(model.keyInput.isEmpty)
                }
                if let url = Self.keyPage(profile) {
                    Link("Get a key ↗", destination: url).font(.callout)
                }
            }
            testRow
            DisclosureGroup("Advanced", isExpanded: $advanced) {
                Picker("Format", selection: $model.config.profiles[index].format) {
                    Text("OpenAI chat").tag(WireFormat.openai)
                    Text("Anthropic Messages").tag(WireFormat.anthropic)
                    Text("Codex CLI").tag(WireFormat.codex)
                }
                TextField("Address", text: $model.config.profiles[index].baseURL)
                Picker("Actions as", selection: Binding(
                    get: { model.config.profiles[index].dialect ?? .lines },
                    set: { model.config.profiles[index].dialect = $0 })) {
                    Text("Text commands").tag(Dialect.lines)
                    Text("Function calls").tag(Dialect.tools)
                }
                Picker("Positions are", selection: $model.config.profiles[index].coords) {
                    Text("Pixels").tag(CoordConvention.pixels)
                    Text("0 to 1000").tag(CoordConvention.norm1000)
                    Text("0 to 1").tag(CoordConvention.norm1)
                }
                TextField("Screenshot size (px)", value: $model.config.profiles[index].maxImageEdge, format: .number)
                TextField("Extra request fields (JSON)", text: Binding(
                    get: { model.config.profiles[index].extraBodyJSON ?? "" },
                    set: { model.config.profiles[index].extraBodyJSON = $0.isEmpty ? nil : $0 }))
                HStack {
                    Text("Pointer speed")
                    Slider(value: $model.config.mouseSpeed, in: 600...6000)
                }
            }
        }
    }

    private var testRow: some View {
        HStack {
            Button("Test") { model.save(); model.test() }
            Text(model.testResult).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
    }

    /// "Claude (Anthropic): claude-opus-5-5" stays; long technical names lose nothing important.
    static func friendly(_ id: String) -> String { id }

    static func needsKey(_ profile: ProviderProfile) -> Bool {
        guard profile.format != .codex else { return false }
        let host = URL(string: profile.baseURL)?.host ?? ""
        return !(host == "localhost" || host == "127.0.0.1" || host.hasPrefix("192.168.") || host.hasPrefix("10."))
    }

    static func keyPage(_ profile: ProviderProfile) -> URL? {
        let host = URL(string: profile.baseURL)?.host ?? ""
        let pages = [
            "anthropic.com": "https://console.anthropic.com/settings/keys",
            "openai.com": "https://platform.openai.com/api-keys",
            "googleapis.com": "https://aistudio.google.com/apikey",
            "openrouter.ai": "https://openrouter.ai/keys",
            "deepseek.com": "https://platform.deepseek.com/api_keys",
            "aliyuncs.com": "https://bailian.console.aliyun.com/",
        ]
        return pages.first { host.hasSuffix($0.key) }.flatMap { URL(string: $0.value) }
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
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 560),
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
