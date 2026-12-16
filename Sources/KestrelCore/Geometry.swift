import Foundation

/// What the model was shown and where that is on the real screen.
public struct FrameInfo: Equatable, Sendable {
    /// Size of the screenshot sent to the model, in pixels.
    public var imageWidth: Int
    public var imageHeight: Int
    /// The captured display in global screen points, origin at the top-left of the main display.
    public var displayX: Double
    public var displayY: Double
    public var displayWidth: Double
    public var displayHeight: Double

    public init(imageWidth: Int, imageHeight: Int, displayX: Double = 0, displayY: Double = 0,
                displayWidth: Double, displayHeight: Double) {
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.displayX = displayX
        self.displayY = displayY
        self.displayWidth = displayWidth
        self.displayHeight = displayHeight
    }

    /// Maps a point written by the model to global screen points, kept inside the display.
    public func screenPoint(_ point: Point2, convention: CoordConvention) -> Point2 {
        let fx: Double, fy: Double
        switch convention {
        case .pixels:
            fx = point.x / Double(max(imageWidth, 1))
            fy = point.y / Double(max(imageHeight, 1))
        case .norm1000:
            fx = point.x / 1000
            fy = point.y / 1000
        case .norm1:
            fx = point.x
            fy = point.y
        }
        let x = displayX + min(max(fx, 0), 1) * displayWidth
        let y = displayY + min(max(fy, 0), 1) * displayHeight
        return Point2(min(x, displayX + displayWidth - 1), min(y, displayY + displayHeight - 1))
    }
}

public struct Frame: Sendable {
    public var jpeg: Data
    public var info: FrameInfo
    /// What the screenshot cannot show: an app still opening, one that just finished.
    public var notes: [String]
    public init(jpeg: Data, info: FrameInfo, notes: [String] = []) {
        self.jpeg = jpeg
        self.info = info
        self.notes = notes
    }
}

public protocol ScreenProvider: Sendable {
    /// The newest picture of the screen. With `settle`, waits briefly for the screen
    /// to stop changing after an action.
    func frame(settle: Bool) async throws -> Frame
}

public enum PerformError: Error, LocalizedError, Equatable {
    /// Refused on purpose (password field, missing permission); the model is told why.
    case blocked(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .blocked(let why): return "blocked: \(why)"
        case .failed(let why): return "failed: \(why)"
        }
    }
}

public protocol ActionPerformer: Sendable {
    func perform(_ action: Action, frame: FrameInfo, convention: CoordConvention) async throws
}

public enum Calibration {
    /// Given where a target really is (as a fraction of the image) and the point a model
    /// answered, says which convention the model most likely uses.
    public static func guessConvention(answer: Point2, truthFraction: Point2, imageWidth: Int, imageHeight: Int)
        -> (convention: CoordConvention, errorFraction: Double) {
        var best: (CoordConvention, Double) = (.pixels, .infinity)
        for convention in CoordConvention.allCases {
            let fx: Double, fy: Double
            switch convention {
            case .pixels: fx = answer.x / Double(imageWidth); fy = answer.y / Double(imageHeight)
            case .norm1000: fx = answer.x / 1000; fy = answer.y / 1000
            case .norm1: fx = answer.x; fy = answer.y
            }
            let error = ((fx - truthFraction.x) * (fx - truthFraction.x) + (fy - truthFraction.y) * (fy - truthFraction.y)).squareRoot()
            if error < best.1 { best = (convention, error) }
        }
        return (best.0, best.1)
    }
}
