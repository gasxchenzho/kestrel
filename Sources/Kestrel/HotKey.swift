import AppKit
import Carbon.HIToolbox

/// A system-wide shortcut (Carbon hot key: needs no permission).
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    /// Default: Control-Option-Space.
    init(keyCode: UInt32 = UInt32(kVK_Space), modifiers: UInt32 = UInt32(controlKey | optionKey), action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let me = Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { me.action() }
            return noErr
        }, 1, &spec, pointer, &handler)
        let id = EventHotKeyID(signature: OSType(0x4B45_5354), id: 1)
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}

/// Watches what the person does with their own mouse and keyboard, so the agent can
/// step back the moment they take over, and stop on Escape pressed twice.
@MainActor
final class InputWatcher {
    private var monitors: [Any] = []
    private var lastEscape = Date.distantPast
    private var travelled: CGFloat = 0
    private var travelWindowStart = Date.distantPast
    var isOwnEvent: (NSEvent) -> Bool = { _ in false }
    var onTakeover: () -> Void = {}
    /// When the person last touched their own mouse or keyboard.
    private(set) var lastInput = Date.distantPast
    var onDoubleEscape: () -> Void = {}

    func start() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel, .keyDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleEscape(event) }
            return event
        }) { monitors.append(local) }
    }

    private func handleEscape(_ event: NSEvent) {
        guard event.type == .keyDown, event.keyCode == 53 else { return }
        if Date().timeIntervalSince(lastEscape) < 0.6 {
            lastEscape = .distantPast
            onDoubleEscape()
        } else {
            lastEscape = Date()
        }
    }

    private func handle(_ event: NSEvent) {
        if isOwnEvent(event) { return }
        lastInput = Date()
        switch event.type {
        case .keyDown:
            if event.keyCode == 53 { handleEscape(event) } else { onTakeover() }
        case .mouseMoved, .leftMouseDragged:
            // A nudge of the desk is not a takeover: require real travel within a short time.
            if Date().timeIntervalSince(travelWindowStart) > 0.4 {
                travelWindowStart = Date()
                travelled = 0
            }
            travelled += abs(event.deltaX) + abs(event.deltaY)
            if travelled > 24 {
                travelled = 0
                onTakeover()
            }
        default:
            onTakeover()
        }
    }
}
