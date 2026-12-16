import AppKit
import KestrelCore
import SwiftUI

/// `Kestrel --snapshot <folder>` draws the control bar and the overlay into PNG files
/// without showing anything on screen. Used to check the interface after a change.
@MainActor
enum Snapshot {
    static func run(folder: String) {
        // The real control bar, as the app makes it: it once came out 0 x 0, on screen and invisible.
        let bar = PanelController()
        bar.showAndFocus()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let barFrame = bar.frame
        bar.hide()
        guard barFrame.width >= 40, barFrame.height >= 40 else {
            print("FAILED: the control bar has no size: \(barFrame)")
            exit(1)
        }
        print("control bar: \(Int(barFrame.width)) x \(Int(barFrame.height)) at \(Int(barFrame.minX)), \(Int(barFrame.minY)); fitting \(bar.fitting)")

        // Dropped anywhere, the bird stays where it was let go (or the nearest place that
        // leaves room), and the bar, open and with a message, stays on the screen.
        if let screen = NSScreen.main {
            let v = screen.visibleFrame
            let spots: [(String, NSPoint)] = [
                ("top right", NSPoint(x: v.maxX - 30, y: v.maxY - 30)), ("top left", NSPoint(x: v.minX + 30, y: v.maxY - 30)),
                ("bottom right", NSPoint(x: v.maxX - 30, y: v.minY + 30)), ("bottom left", NSPoint(x: v.minX + 30, y: v.minY + 30)),
                ("middle", NSPoint(x: v.midX, y: v.midY)),
                // Past the right edge of the whole desktop: with a second display on the right,
                // the main screen's edge is not an edge at all.
                ("past the right edge", NSPoint(x: (NSScreen.screens.map(\.frame.maxX).max() ?? v.maxX) + 200, y: v.midY - 100)),
                ("above the menu bar", NSPoint(x: v.midX + 300, y: v.maxY + 80)),
            ]
            var failed = false
            for (name, spot) in spots {
                bar.show()
                bar.model.hovering = false
                bar.model.caption = ""
                bar.drop(birdAt: spot)
                RunLoop.main.run(until: Date().addingTimeInterval(0.35))
                let closedBird = bar.birdOnScreen
                bar.model.caption = "A message long enough to need the whole width of the bar, and maybe a second line too."
                bar.model.hovering = true
                RunLoop.main.run(until: Date().addingTimeInterval(0.7))
                let open = bar.frame, openBird = bar.birdOnScreen
                // On one display, whichever it is: the bar may rightly land on a second screen.
                let inside = NSScreen.screens.contains { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(open) }
                let still = abs(openBird.x - closedBird.x) < 1.5 && abs(openBird.y - closedBird.y) < 1.5
                print("  dropped \(name): bird at \(Int(closedBird.x)),\(Int(closedBird.y)); open bar \(Int(open.minX))-\(Int(open.maxX)) x \(Int(open.minY))-\(Int(open.maxY))  \(inside ? "on screen" : "OFF SCREEN")  \(still ? "bird still" : "BIRD MOVED")")
                if !inside || !still { failed = true }
            }
            bar.hide()
            if failed { print("FAILED: the bar left the screen or the bird moved"); exit(1) }
        }

        _ = NSApplication.shared
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        func panel(_ name: String, _ configure: (PanelModel) -> Void) {
            let model = PanelModel()
            model.profiles = ["vLLM: qwen4-35b-a3b", "Claude (Anthropic): claude-opus-5-5"]
            model.profile = "vLLM: qwen4-35b-a3b"
            configure(model)
            let hosting = NSHostingView(rootView: PanelView(model: model).shadow(color: .black.opacity(0.35), radius: 16, y: 6).padding(28)
                .background(LinearGradient(colors: [Color(white: 0.93), Color(white: 0.80)], startPoint: .top, endPoint: .bottom)))
            let size = hosting.fittingSize
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = hosting
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            write(hosting, to: directory.appendingPathComponent(name))
        }

        panel("panel-idle.png") { _ in }
        panel("panel-hover.png") { $0.hovering = true }
        panel("panel-hover-left-down.png") {
            $0.hovering = true
            $0.growsLeft = true
            $0.growsDown = true
            $0.caption = "The March invoice is downloaded to your Downloads folder."
        }
        panel("panel-running-left.png") {
            $0.state = .running
            $0.growsLeft = true
            $0.activity = "Opening Safari"
        }
        panel("panel-running.png") {
            $0.state = .running
            $0.dryRun = false
            $0.activity = "Opening Safari"
        }
        panel("panel-waiting.png") {
            $0.state = .waiting("要把这封邮件发给 Pat 吗？")
            $0.caption = "要把这封邮件发给 Pat 吗？"
        }
        panel("panel-said.png") {
            $0.caption = "The March invoice is downloaded to your Downloads folder."
            $0.speaks = true
        }
        panel("panel-listening.png") {
            $0.listening = true
            $0.heard = "open the march invoice and"
        }
        panel("panel-problem.png") {
            $0.problem = "Screen Recording is not allowed for Kestrel."
        }

        let setup = OnboardingModel()
        setup.profile = "vLLM: qwen4-35b-a3b"
        let setupView = NSHostingView(rootView: OnboardingView(model: setup).background(Color(nsColor: .windowBackgroundColor)))
        setupView.frame = NSRect(origin: .zero, size: setupView.fittingSize)
        let setupWindow = NSWindow(contentRect: setupView.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setupWindow.contentView = setupView
        setupView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        write(setupView, to: directory.appendingPathComponent("onboarding.png"))
        // The same window after both buttons were pressed and nothing was granted.
        setup.askedScreen = true
        setup.askedControl = true
        let stuckView = NSHostingView(rootView: OnboardingView(model: setup).background(Color(nsColor: .windowBackgroundColor)))
        stuckView.frame = NSRect(origin: .zero, size: stuckView.fittingSize)
        write(stuckView, to: directory.appendingPathComponent("onboarding-stuck.png"))

        // Settings, with Claude chosen.
        var sample = KestrelConfig.standard
        if let claude = sample.profiles.first(where: { $0.format == .anthropic }) { sample.selectedProfile = claude.id }
        let settingsModel = SettingsModel(config: sample)
        let settingsView = NSHostingView(rootView: SettingsView(model: settingsModel))
        settingsView.frame = NSRect(x: 0, y: 0, width: 520, height: 560)
        let settingsWindow = NSWindow(contentRect: settingsView.frame, styleMask: .borderless, backing: .buffered, defer: false)
        settingsWindow.contentView = settingsView
        settingsView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        write(settingsView, to: directory.appendingPathComponent("settings.png"))

        // The whole picture: a page, the overlay and the control bar asking before a send.
        // `--snapshot <folder> <page.png> <x> <y>` puts the pointer on that spot of the page.
        let extra = CommandLine.arguments
        if extra.count >= 6, let page = NSImage(contentsOfFile: extra[3]), let x = Double(extra[4]), let y = Double(extra[5]) {
            let size = NSSize(width: 1280, height: 800)
            let scene = NSView(frame: NSRect(origin: .zero, size: size))
            let picture = NSImageView(frame: scene.bounds)
            picture.image = page
            picture.imageScaling = .scaleAxesIndependently
            scene.addSubview(picture)
            let layer = OverlayView(frame: scene.bounds)
            layer.active = true
            layer.live = true
            layer.marker = CGPoint(x: x, y: y)
            layer.pulses = [(CGPoint(x: x, y: y), Date().addingTimeInterval(-0.25))]
            scene.addSubview(layer)
            let model = PanelModel()
            model.profiles = ["vLLM: qwen4-35b-a3b"]
            model.profile = "vLLM: qwen4-35b-a3b"
            model.dryRun = false
            model.state = .waiting("About to click “Send”. Go ahead?")
            model.caption = "About to click “Send”. Go ahead?"
            let bar = NSHostingView(rootView: PanelView(model: model).shadow(color: .black.opacity(0.35), radius: 18, y: 6).padding(30))
            let barSize = bar.fittingSize
            bar.frame = NSRect(x: (size.width - barSize.width) / 2, y: 20, width: barSize.width, height: barSize.height)
            scene.addSubview(bar)
            let window = NSWindow(contentRect: scene.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = scene
            scene.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            write(scene, to: directory.appendingPathComponent("hero.png"))
        }

        let overlay = OverlayView(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        overlay.active = true
        overlay.live = true
        overlay.marker = CGPoint(x: 420, y: 260)
        overlay.annotations = [
            Annotation(kind: .circle, point: CGPoint(x: 250, y: 180), label: "点这里"),
            Annotation(kind: .arrow, point: CGPoint(x: 700, y: 380), label: "Settings"),
        ]
        overlay.pulses = [(CGPoint(x: 420, y: 260), Date().addingTimeInterval(-0.2))]
        let backdrop = NSView(frame: overlay.frame)
        backdrop.wantsLayer = true
        backdrop.layer?.backgroundColor = NSColor(white: 0.92, alpha: 1).cgColor
        backdrop.addSubview(overlay)
        write(backdrop, to: directory.appendingPathComponent("overlay.png"))
        print("wrote snapshots to \(directory.path)")
    }

    private static func write(_ view: NSView, to url: URL) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
