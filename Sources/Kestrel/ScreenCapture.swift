import AppKit
import CoreImage
import CoreMedia
import KestrelCore
import ScreenCaptureKit

enum CaptureError: Error, LocalizedError {
    case noDisplay
    case noFrame
    case notPermitted

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "No display to capture."
        case .noFrame: return "The screen stream has not delivered a picture yet."
        case .notPermitted: return "Screen Recording is not allowed for Kestrel (System Settings > Privacy & Security > Screen & System Audio Recording)."
        }
    }
}

/// A running stream of the main display. The newest picture is always at hand, so a
/// model request never waits for a screenshot.
final class ScreenCapture: NSObject, SCStreamOutput, SCStreamDelegate, ScreenProvider, @unchecked Sendable {
    private let queue = DispatchQueue(label: "kestrel.capture")
    private let lock = NSLock()
    private var stream: SCStream?
    private var latest: CVPixelBuffer?
    private var lastChange = Date.distantPast
    private var info = FrameInfo(imageWidth: 0, imageHeight: 0, displayWidth: 0, displayHeight: 0)
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private(set) var maxEdge = 1280

    var isRunning: Bool { lock.withLock { stream != nil } }

    func start(maxEdge: Int) async throws {
        if isRunning, maxEdge == self.maxEdge { return }
        await stop()
        guard CGPreflightScreenCaptureAccess() else { throw CaptureError.notPermitted }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first else {
            throw CaptureError.noDisplay
        }
        // Our own windows (overlay, control bar) stay out of the picture.
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let scale = min(1.0, Double(maxEdge) / Double(max(display.width, display.height)))
        let width = max(2, Int((Double(display.width) * scale).rounded()))
        let height = max(2, Int((Double(display.height) * scale).rounded()))

        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 10)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = true
        configuration.queueDepth = 3

        let bounds = CGDisplayBounds(display.displayID)
        let newStream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await newStream.startCapture()
        lock.withLock {
            self.stream = newStream
            self.maxEdge = maxEdge
            self.info = FrameInfo(imageWidth: width, imageHeight: height, displayX: bounds.minX, displayY: bounds.minY,
                                  displayWidth: bounds.width, displayHeight: bounds.height)
        }
    }

    func stop() async {
        let old = lock.withLock { () -> SCStream? in
            let s = stream
            stream = nil
            latest = nil
            return s
        }
        try? await old?.stopCapture()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int,
              SCFrameStatus(rawValue: rawStatus) == .complete,
              let buffer = sampleBuffer.imageBuffer else { return }
        // A complete frame only arrives when something on the screen changed.
        lock.withLock {
            latest = buffer
            lastChange = Date()
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.withLock { self.stream = nil }
        NSLog("Kestrel: screen stream stopped: \(error.localizedDescription)")
    }

    func frame(settle: Bool) async throws -> Frame {
        let began = Date()
        if settle {
            // After an action, give the screen a moment: at least 120 ms, then until
            // nothing has changed for 200 ms, at most 1.5 s.
            try await Task.sleep(for: .milliseconds(120))
            while Date().timeIntervalSince(began) < 1.5 {
                let quietFor = Date().timeIntervalSince(lock.withLock { lastChange })
                if quietFor > 0.2 { break }
                try await Task.sleep(for: .milliseconds(40))
            }
        }
        // Right after the stream starts there may be no picture yet.
        var buffer: CVPixelBuffer?
        var currentInfo = info
        for _ in 0..<50 {
            (buffer, currentInfo) = lock.withLock { (latest, info) }
            if buffer != nil { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        guard let buffer else { throw CaptureError.noFrame }
        let image = CIImage(cvPixelBuffer: buffer)
        guard let jpeg = ciContext.jpegRepresentation(of: image, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                      options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.7]) else {
            throw CaptureError.noFrame
        }
        return Frame(jpeg: jpeg, info: currentInfo)
    }
}
