import AppKit
import ApplicationServices
import AVFoundation
import KestrelCore

// `Kestrel --status` prints what the app is allowed to do and exits; used to check an install.
if CommandLine.arguments.contains("--status") {
    let profile = KestrelConfig.load().current
    print("screen recording: \(CGPreflightScreenCaptureAccess() ? "allowed" : "not allowed")")
    print("accessibility (mouse and keyboard): \(AXIsProcessTrusted() ? "allowed" : "not allowed")")
    print("microphone: \(AVCaptureDevice.authorizationStatus(for: .audio) == .authorized ? "allowed" : "not allowed")")
    print("profile: \(profile?.id ?? "none")  model: \(profile?.model ?? "-")")
    print("config: \(KestrelConfig.fileURL.path)")
    exit(0)
}

setvbuf(stdout, nil, _IONBF, 0)

// `Kestrel --launch-check <App>` opens an app and prints what Kestrel would tell the model about it while it starts.
if let index = CommandLine.arguments.firstIndex(of: "--launch-check"), index + 1 < CommandLine.arguments.count {
    let name = CommandLine.arguments[index + 1]
    LaunchWatcher.shared.start()
    let began = Date()
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = ["-a", name]
    try? open.run()
    open.waitUntilExit()
    usleep(150_000)
    if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() { LaunchWatcher.shared.expect(app) }
    while Date().timeIntervalSince(began) < 10 {
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        let opening = LaunchWatcher.shared.opening()
        let done = LaunchWatcher.shared.takeFinished()
        print(String(format: "%.2f s", Date().timeIntervalSince(began)), "opening:", opening.map(\.name), "finished:", done)
        if opening.isEmpty, !done.isEmpty { break }
    }
    exit(0)
}

// `Kestrel --selftest` checks, from inside the app itself, the things that differ between
// the app and the command-line tool: reading the stored key, reaching the model, speech.
if CommandLine.arguments.contains("--selftest") {
    let done = DispatchSemaphore(value: 0)
    Task.detached {
        await SelfTest.run()
        done.signal()
    }
    done.wait()
    exit(0)
}

if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), index + 1 < CommandLine.arguments.count {
    MainActor.assumeIsolated { Snapshot.run(folder: CommandLine.arguments[index + 1]) }
    exit(0)
}

MainActor.assumeIsolated {
    OtherCopies.quit()
    let app = NSApplication.shared
    let controller = AppController()
    app.delegate = controller
    app.setActivationPolicy(.accessory)
    app.run()
}
