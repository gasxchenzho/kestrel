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
