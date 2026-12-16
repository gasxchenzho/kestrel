import AppKit

struct Annotation {
    enum Kind { case circle, arrow }
    var kind: Kind
    /// Global screen points, origin at the top-left of the main display.
    var point: CGPoint
    var label: String?
}

/// A click-through window over the main display: shows where the agent is pointing,
/// its drawings, and a border while it is in control.
@MainActor
final class OverlayController {
    private let window: NSWindow
    private let view: OverlayView

    init() {
        let screen = NSScreen.screens.first ?? NSScreen.main!
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        view = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.displayOrigin = CGDisplayBounds(CGMainDisplayID()).origin
        window.contentView = view
        window.orderFrontRegardless()
    }

    func setActive(_ active: Bool, live: Bool) {
        view.active = active
        view.live = live
        view.needsDisplay = true
    }

    func setPaused(_ paused: Bool) {
        view.paused = paused
        view.needsDisplay = true
    }

    func markerPosition() -> CGPoint? { view.marker }

    func moveMarker(to point: CGPoint) {
        view.marker = point
        view.needsDisplay = true
    }

    func hideMarker() {
        view.marker = nil
        view.needsDisplay = true
    }

    func pulse(at point: CGPoint) {
        view.pulses.append((point, Date()))
        view.startAnimating()
    }

    func addAnnotation(_ annotation: Annotation) {
        view.annotations.append(annotation)
        view.needsDisplay = true
    }

    func clearAnnotations() {
        view.annotations.removeAll()
        view.needsDisplay = true
    }
}

final class OverlayView: NSView {
    var displayOrigin: CGPoint = .zero
    var active = false
    var live = false
    var paused = false
    var marker: CGPoint?
    var annotations: [Annotation] = []
    var pulses: [(point: CGPoint, start: Date)] = []
    private var timer: Timer?

    override var isFlipped: Bool { true }

    func startAnimating() {
        needsDisplay = true
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pulses.removeAll { Date().timeIntervalSince($0.start) > 0.5 }
                self.needsDisplay = true
                if self.pulses.isEmpty {
                    self.timer?.invalidate()
                    self.timer = nil
                }
            }
        }
    }

    private func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - displayOrigin.x, y: point.y - displayOrigin.y)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let accent = paused ? NSColor.systemGray : (live ? NSColor.systemOrange : NSColor.systemTeal)

        if active || paused {
            // A border says who is in control: orange when it really clicks, teal in dry run.
            context.setStrokeColor(accent.withAlphaComponent(0.85).cgColor)
            context.setLineWidth(5)
            context.stroke(bounds.insetBy(dx: 2.5, dy: 2.5))
        }

        for annotation in annotations {
            let p = local(annotation.point)
            context.setStrokeColor(NSColor.systemPink.cgColor)
            context.setLineWidth(4)
            var labelAnchor = CGPoint(x: p.x + 36, y: p.y - 12)
            switch annotation.kind {
            case .circle:
                context.strokeEllipse(in: CGRect(x: p.x - 28, y: p.y - 28, width: 56, height: 56))
            case .arrow:
                // Comes in from the upper left unless that would leave the screen.
                let dx: CGFloat = p.x > 140 ? -90 : 90
                let dy: CGFloat = p.y > 140 ? -90 : 90
                let tail = CGPoint(x: p.x + dx, y: p.y + dy)
                context.move(to: tail)
                context.addLine(to: p)
                let angle = atan2(p.y - tail.y, p.x - tail.x)
                for side in [-0.5, 0.5] {
                    context.move(to: p)
                    context.addLine(to: CGPoint(x: p.x - 22 * cos(angle + side), y: p.y - 22 * sin(angle + side)))
                }
                context.strokePath()
                labelAnchor = CGPoint(x: tail.x + (dx > 0 ? 8 : -8), y: tail.y - 12)
            }
            if let label = annotation.label, !label.isEmpty {
                drawLabel(label, at: labelAnchor, color: .systemPink)
            }
        }

        for pulse in pulses {
            let t = min(1, Date().timeIntervalSince(pulse.start) / 0.5)
            let p = local(pulse.point)
            let radius = 10 + 26 * t
            context.setStrokeColor(accent.withAlphaComponent(1 - t).cgColor)
            context.setLineWidth(3)
            context.strokeEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
        }

        if let marker, active {
            let p = local(marker)
            context.setFillColor(accent.withAlphaComponent(0.25).cgColor)
            context.fillEllipse(in: CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28))
            context.setStrokeColor(accent.cgColor)
            context.setLineWidth(2)
            context.strokeEllipse(in: CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28))
        }
    }

    private func drawLabel(_ text: String, at anchor: CGPoint, color: NSColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        var origin = anchor
        origin.x = min(max(8, origin.x), bounds.width - size.width - 24)
        origin.y = min(max(8, origin.y), bounds.height - size.height - 16)
        let box = CGRect(x: origin.x, y: origin.y, width: size.width + 16, height: size.height + 8)
        color.setFill()
        NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7).fill()
        string.draw(at: CGPoint(x: box.minX + 8, y: box.minY + 4))
    }
}
