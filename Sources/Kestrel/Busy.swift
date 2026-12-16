import AppKit

/// Knows which apps are still opening: started (or brought forward) and not yet showing a window.
/// The screen barely changes while an app starts, so without this a screenshot taken a moment
/// after "open Safari" looks like nothing happened, and the model tries again.
final class LaunchWatcher: @unchecked Sendable {
    static let shared = LaunchWatcher()

    private struct Pending {
        var name: String
        var since: Date
    }
    private let lock = NSLock()
    private var pending: [pid_t: Pending] = [:]
    private var finished: [String] = []
    private var tokens: [NSObjectProtocol] = []
    /// After this long an app counts as open even without a window (some never show one).
    private let giveUpAfter: TimeInterval = 15

    func start() {
        guard tokens.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        tokens.append(center.addObserver(forName: NSWorkspace.willLaunchApplicationNotification, object: nil, queue: nil) { [weak self] note in
            self?.began(note)
        })
        tokens.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil) { [weak self] note in
            self?.began(note)
        })
    }

    /// Kestrel itself asked for this app: count it as opening from now, even before macOS says so.
    func expect(_ app: NSRunningApplication) {
        lock.withLock { pending[app.processIdentifier] = Pending(name: app.localizedName ?? "The app", since: pending[app.processIdentifier]?.since ?? Date()) }
    }

    private func began(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.activationPolicy == .regular, app.processIdentifier != getpid() else { return }
        lock.withLock {
            if pending[app.processIdentifier] == nil {
                pending[app.processIdentifier] = Pending(name: app.localizedName ?? "An app", since: Date())
            }
        }
    }

    /// Apps still opening, with how long they have taken so far. Ones that are ready are moved to `takeFinished()`.
    func opening() -> [(name: String, seconds: Double)] {
        let snapshot = lock.withLock { pending }
        guard !snapshot.isEmpty else { return [] }
        let windows = Self.pidsWithWindows()
        var still: [(String, Double)] = []
        var done: [pid_t] = []
        for (pid, entry) in snapshot {
            let age = Date().timeIntervalSince(entry.since)
            let app = NSRunningApplication(processIdentifier: pid)
            let ready = app == nil || app?.isTerminated == true || ((app?.isFinishedLaunching ?? true) && windows.contains(pid))
            if ready || age > giveUpAfter { done.append(pid) } else { still.append((entry.name, age)) }
        }
        lock.withLock {
            for pid in done {
                if let entry = pending.removeValue(forKey: pid) { finished.append(entry.name) }
            }
        }
        return still.sorted { $0.1 > $1.1 }
    }

    /// Apps that finished opening since the last call.
    func takeFinished() -> [String] {
        lock.withLock {
            defer { finished = [] }
            return Array(Set(finished)).sorted()
        }
    }

    /// Processes that have a normal window on screen.
    private static func pidsWithWindows() -> Set<pid_t> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        var pids = Set<pid_t>()
        for window in list {
            guard (window[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Double],
                  (bounds["Width"] ?? 0) > 100, (bounds["Height"] ?? 0) > 80,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t else { continue }
            pids.insert(pid)
        }
        return pids
    }
}
