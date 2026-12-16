import AppKit
import ApplicationServices
import AVFoundation
import KestrelCore

@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    // Kestrel acts on what you say; pointing-only "guide" mode stays in the core for the command line.
    private var config: KestrelConfig = {
        var config = KestrelConfig.load()
        config.mode = .drive
        return config
    }()
    private let capture = ScreenCapture()
    private let performer = MacPerformer()
    private let speech = SpeechInput()
    private let speaker = Speaker()
    private let watcher = InputWatcher()
    private let settings = SettingsWindow()
    private let onboarding = OnboardingWindow()
    private let log = RunLog()
    private var overlay: OverlayController!
    private var panel: PanelController!
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var session: AgentSession?
    private var sessionProfile: ProviderProfile?
    private var eventPump: Task<Void, Never>?
    private let launchedAt = Date()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !FileManager.default.fileExists(atPath: KestrelConfig.fileURL.path) { try? config.save() }
        overlay = OverlayController()
        panel = PanelController()
        performer.overlay = overlay
        applyConfigToUI()

        let model = panel.model
        model.onSubmit = { [weak self] in self?.submit($0) }
        model.onStop = { [weak self] in self?.stop() }
        model.onResume = { [weak self] in self?.resume() }
        model.onMic = { [weak self] in self?.toggleMic() }
        model.onSettings = { [weak self] in self?.showSettings() }
        model.onNewSession = { [weak self] in self?.newConversation() }
        model.onChange = { [weak self] in self?.panelChanged() }
        model.onHide = { [weak self] in self?.panel.hide() }
        model.onToggleSpeech = { [weak self] in self?.toggleSpeech() }
        model.onToggleDock = { [weak self] in self?.toggleDock() }
        applyDock()
        NSApp.mainMenu = makeMainMenu()

        speech.onPartial = { [weak self] in self?.panel.model.heard = $0 }
        speech.onFinal = { [weak self] text in
            self?.panel.model.heard = ""
            self?.submit(text)
        }
        speech.onStatus = { [weak self] in self?.panel.model.problem = $0 }

        watcher.isOwnEvent = { [performer] in performer.isOwnEvent($0) }
        watcher.onTakeover = { [weak self] in self?.personTookOver() }
        watcher.onDoubleEscape = { [weak self] in self?.stop() }
        watcher.start()
        LaunchWatcher.shared.start()

        hotKey = HotKey { [weak self] in self?.hotKeyPressed() }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "bird", accessibilityDescription: "Kestrel")
            ?? NSImage(systemSymbolName: "cursorarrow.rays", accessibilityDescription: "Kestrel")
        item.menu = makeStatusMenu()
        statusItem = item

        let cleared = PermissionRepair.clearEntriesOfEarlierBuild()
        onboarding.model.onDone = { [weak self] in self?.finishSetup() }
        onboarding.model.onChooseModel = { [weak self] in self?.showSettings() }
        // Shown on the first start, and again whenever a permission is missing (a rebuilt app
        // that is signed ad hoc loses them).
        if config.onboarded != true || !CGPreflightScreenCaptureAccess() || !AXIsProcessTrusted() {
            showSetup()
        } else {
            panel.showAndFocus()
        }
        log.write(["event": "launch", "screen": CGPreflightScreenCaptureAccess(), "control": AXIsProcessTrusted(),
                   "adHoc": BuildIdentity.isAdHoc, "cleared": cleared.joined(separator: ",")])
    }

    /// Kestrel has no Dock icon and no window of its own, so opening it again while it runs
    /// (Finder, Spotlight, `open`) must bring something to the front.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        log.write(["event": "reopen"])
        if let built = try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           built > launchedAt {
            // The app was rebuilt while this copy was running: hand over to the new build.
            onboarding.model.reopen()
            return false
        }
        if !CGPreflightScreenCaptureAccess() || !AXIsProcessTrusted() {
            showSetup()
        } else if panel.isVisible {
            // Like a window you minimise: the Dock icon puts the bar away and brings it back.
            panel.hide()
        } else {
            panel.show()
        }
        return false
    }

    @objc private func menuShow() { panel.showAndFocus() }
    @objc private func menuHide() { panel.hide() }
    @objc private func menuSpeech() { toggleSpeech() }
    @objc private func menuDock() { toggleDock() }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Show Kestrel  (⌃⌥Space)", action: #selector(menuShow), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Hide Kestrel", action: #selector(menuHide), keyEquivalent: "").target = self
        menu.addItem(withTitle: "New Conversation", action: #selector(menuNew), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Read Replies Aloud", action: #selector(menuSpeech), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Show in Dock", action: #selector(menuDock), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(menuSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Permissions and Setup…", action: #selector(menuSetup), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Kestrel", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    /// The menu bar of a Dock app. Edit gives the text field copy and paste.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let app = NSMenu(title: "Kestrel")
        app.addItem(withTitle: "Show Kestrel", action: #selector(menuShow), keyEquivalent: "").target = self
        app.addItem(withTitle: "Settings…", action: #selector(menuSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Permissions and Setup…", action: #selector(menuSetup), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Kestrel", action: #selector(menuHide), keyEquivalent: "h").target = self
        app.addItem(withTitle: "Quit Kestrel", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        return main
    }

    private func toggleSpeech() {
        config.speakReplies.toggle()
        if !config.speakReplies { speaker.stop() }
        try? config.save()
        applyConfigToUI()
    }

    private func toggleDock() {
        config.showInDock = !(config.showInDock ?? true)
        try? config.save()
        applyDock()
        applyConfigToUI()
        // Leaving the Dock also takes the app out of the foreground: keep the bar in sight.
        DispatchQueue.main.async { [weak self] in self?.panel.showAndFocus() }
    }

    private func applyDock() {
        NSApp.setActivationPolicy((config.showInDock ?? true) ? .regular : .accessory)
    }
    @objc private func menuNew() { newConversation() }
    @objc private func menuSettings() { showSettings() }
    @objc private func menuSetup() { showSetup() }

    private func showSetup() {
        onboarding.model.profile = config.current?.id ?? "none"
        onboarding.show()
    }

    private func finishSetup() {
        config.onboarded = true
        try? config.save()
        onboarding.close()
        panel.showAndFocus()
    }

    // MARK: settings

    private func applyConfigToUI() {
        let model = panel.model
        model.profiles = config.profiles.map(\.id)
        model.profile = config.current?.id ?? ""
        model.mode = config.mode
        model.dryRun = config.dryRun
        model.speaks = config.speakReplies
        model.inDock = config.showInDock ?? true
        performer.dryRun = config.dryRun
        performer.speed = config.mouseSpeed
    }

    private func panelChanged() {
        let model = panel.model
        let profileChanged = model.profile != config.selectedProfile
        config.selectedProfile = model.profile
        config.mode = model.mode
        config.dryRun = model.dryRun
        performer.dryRun = config.dryRun
        try? config.save()
        if profileChanged {
            newConversation()
        } else {
            let mode = config.mode
            Task { await session?.setMode(mode) }
        }
        overlay.setActive(model.isWorking, live: !config.dryRun)
    }

    private func showSettings() {
        settings.show(config: config) { [weak self] newConfig in
            guard let self else { return }
            let modelChanged = newConfig.current != self.config.current
            self.config = newConfig
            self.applyConfigToUI()
            self.applyDock()
            self.onboarding.model.profile = newConfig.current?.id ?? "none"
            if modelChanged { self.newConversation() }
        }
    }

    // MARK: session

    private func newConversation() {
        let old = session
        session = nil
        sessionProfile = nil
        Task { await old?.stop() }
        panel.model.caption = ""
        panel.model.problem = ""
        panel.model.activity = ""
        panel.model.state = .idle
        overlay.clearAnnotations()
        overlay.setActive(false, live: !config.dryRun)
        overlay.setPaused(false)
        refitSoon()
    }

    private func ensureSession() async throws -> AgentSession {
        guard let profile = config.current else { throw ModelError.missingKey("(no profile)") }
        if let session, sessionProfile == profile {
            try await startCapture(profile)
            return session
        }
        let client: ModelClient
        if profile.id == KestrelConfig.demoProfileID {
            client = ScriptedModelClient(answers: [
                "say Demo: no model is being called.\nmove 640 400\ncircle 640 400 Kestrel is pointing here\nwait 1\n",
                "move 300 200\nwait 1\n",
                "clear\ndone That was the demo.\n",
            ], chunkSize: 6, chunkDelay: .milliseconds(25))
        } else {
            client = try ModelClients.make(for: profile)
        }
        try await startCapture(profile)
        let (events, continuation) = AsyncStream<AgentEvent>.makeStream()
        let newSession = AgentSession(model: client, screen: capture, performer: performer, inspector: performer,
                                      config: AgentConfig(convention: profile.coords, dialect: profile.usesTools ? .tools : .lines, mode: config.mode)) { event in
            continuation.yield(event)
        }
        eventPump?.cancel()
        eventPump = Task { [weak self] in
            for await event in events { self?.handle(event) }
        }
        session = newSession
        sessionProfile = profile
        return newSession
    }

    private func startCapture(_ profile: ProviderProfile) async throws {
        do {
            try await capture.start(maxEdge: profile.maxImageEdge)
        } catch CaptureError.notPermitted {
            CGRequestScreenCaptureAccess()
            throw CaptureError.notPermitted
        }
    }

    private func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        panel.model.problem = ""
        // The agent types into whatever has the keyboard: it must not be our own bar.
        panel.releaseKeyboard()
        speaker.stop()
        log.write(["event": "person", "text": trimmed])
        Task {
            do {
                let session = try await ensureSession()
                await session.submit(trimmed)
            } catch {
                panel.model.problem = error.localizedDescription
                refitSoon()
            }
        }
    }

    private func stop() {
        speaker.stop()
        Task { await session?.stop() }
    }

    private func resume() {
        panel.releaseKeyboard()
        Task { await session?.resume() }
    }

    private var resumeWatch: Task<Void, Never>?

    /// The person uses their own mouse or keyboard: step aside without a word,
    /// and carry on once they have left them alone for a couple of seconds.
    private func personTookOver() {
        // In practice mode nothing is being controlled, so the person's own input is no conflict.
        guard panel.model.state == .running, !config.dryRun else { return }
        Task { await session?.pause() }
        resumeWatch?.cancel()
        resumeWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                guard let self else { return }
                guard self.panel.model.state == .paused else { return }
                if Date().timeIntervalSince(self.watcher.lastInput) > 2 {
                    self.log.write(["event": "resume", "after": "person idle 2 s"])
                    await self.session?.resume()
                    return
                }
            }
        }
    }

    private func hotKeyPressed() {
        // The same keys show the bar and put it away.
        if panel.isVisible, panel.hasKeyboard || panel.model.state == .idle {
            panel.hide()
            return
        }
        // While it works, a new message simply comes first; no need to stop it.
        panel.showAndFocus()
    }

    private func toggleMic() {
        if speech.isRunning {
            panel.model.listening = false
            panel.model.heard = ""
            Task { await speech.stop() }
            return
        }
        panel.model.listening = true
        let locale = config.speechLocale
        Task {
            do {
                try await speech.start(localeID: locale)
                panel.model.problem = ""
            } catch {
                panel.model.listening = false
                panel.model.problem = error.localizedDescription
            }
            refitSoon()
        }
    }

    // MARK: events from the agent

    private func handle(_ event: AgentEvent) {
        let model = panel.model
        switch event {
        case .state(let state):
            model.state = state
            overlay.setActive(state == .running || state == .paused, live: !config.dryRun)
            if state != .running, state != .paused { model.activity = "" }
            if state == .idle { overlay.hideMarker() }
            log.write(["event": "state", "state": String(describing: state)])
        case .modelText:
            return
        case .actionStarted(let action):
            model.activity = action.line
        case .actionFinished(let action, let error):
            log.write(["event": "command", "line": action.line, "error": error ?? "", "dryRun": config.dryRun])
        case .say(let text):
            model.caption = text
            if config.speakReplies { speaker.say(text, localeID: config.speechLocale) }
            log.write(["event": "say", "text": text])
        case .ask(let text), .confirm(let text):
            model.caption = text
            if config.speakReplies { speaker.say(text, localeID: config.speechLocale) }
            log.write(["event": "question", "text": text])
        case .done(let text):
            if !text.isEmpty { model.caption = text }
            log.write(["event": "done", "text": text])
        case .error(let text):
            model.problem = text
            log.write(["event": "error", "text": text])
        case .timing(let timing):
            log.write(["event": "timing", "step": timing.step, "frameMs": timing.frameMs,
                       "firstTokenMs": timing.firstTokenMs ?? -1, "firstActionMs": timing.firstActionMs ?? -1,
                       "totalMs": timing.totalMs, "commands": timing.commands,
                       "inputTokens": timing.inputTokens, "outputTokens": timing.outputTokens])
        }
        refitSoon()
    }

    private func refitSoon() {
        DispatchQueue.main.async { [weak self] in self?.panel.refit() }
    }
}

extension AppController: NSMenuDelegate {
    /// Ticks in the menu bar menu follow the settings, whichever place changed them.
    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items {
            switch item.action {
            case #selector(menuSpeech): item.state = config.speakReplies ? .on : .off
            case #selector(menuDock): item.state = (config.showInDock ?? true) ? .on : .off
            default: break
            }
        }
    }
}
