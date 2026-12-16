import AppKit
import ApplicationServices
import Security

/// What macOS knows this build as. Privacy permissions are tied to it: for an app signed ad hoc
/// that is the exact build, so a rebuild leaves switches in System Settings that look on and
/// no longer apply.
enum BuildIdentity {
    private static let info: [String: Any] = {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return [:] }
        var onDisk: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &onDisk) == errSecSuccess, let onDisk else { return [:] }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(onDisk, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return [:] }
        return (info as? [String: Any]) ?? [:]
    }()

    /// A fingerprint of this exact build.
    static var fingerprint: String {
        guard let hash = info[kSecCodeInfoUnique as String] as? Data else { return "" }
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    /// No certificate behind the signature: permissions will not survive the next rebuild.
    static var isAdHoc: Bool {
        ((info[kSecCodeInfoCertificates as String] as? [Any]) ?? []).isEmpty
    }
}

enum PermissionRepair {
    static let screen = "ScreenCapture"
    static let control = "Accessibility"

    /// Removes Kestrel's own entry from one privacy list, so that it can be added afresh.
    /// Touches nothing that belongs to another app.
    @discardableResult
    static func reset(_ service: String) -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        task.arguments = ["reset", service, id]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return false }
        task.waitUntilExit()
        return task.terminationStatus == 0
    }

    /// On the first start of a different build: a permission that is missing now may still have
    /// an entry left by the build before, which macOS shows as on. Remove those, so that asking
    /// again works. Returns the lists that were cleared.
    static func clearEntriesOfEarlierBuild() -> [String] {
        let key = "buildFingerprint"
        let now = BuildIdentity.fingerprint
        guard !now.isEmpty, UserDefaults.standard.string(forKey: key) != now else { return [] }
        UserDefaults.standard.set(now, forKey: key)
        var cleared: [String] = []
        if !CGPreflightScreenCaptureAccess(), reset(screen) { cleared.append(screen) }
        if !AXIsProcessTrusted(), reset(control) { cleared.append(control) }
        return cleared
    }
}

enum OtherCopies {
    /// The copy started last is the one that stays: after a rebuild, the one already running is the old build.
    static func quit() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.processIdentifier != me }
        guard !others.isEmpty else { return }
        others.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline, others.contains(where: { !$0.isTerminated }) { usleep(50_000) }
        others.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
    }
}
