import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageTools {
    public static func jpeg(from image: CGImage, quality: Double = 0.7) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    public static func load(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Scales so the longest side is at most `maxEdge` pixels. Never enlarges.
    public static func scaled(_ image: CGImage, maxEdge: Int) -> CGImage {
        let longest = max(image.width, image.height)
        guard longest > maxEdge, maxEdge > 0 else { return image }
        let scale = Double(maxEdge) / Double(longest)
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    /// A plain window-like picture with one red dot, for measuring how a model names points.
    /// `fraction` is the dot's centre as a fraction of width and height, from the top-left.
    public static func calibrationImage(width: Int, height: Int, fraction: Point2) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        // CoreGraphics has its origin at the bottom-left; flip so we can think top-left.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(CGColor(red: 0.95, green: 0.95, blue: 0.96, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // A title bar and some grey blocks, so it is not an empty canvas.
        context.setFillColor(CGColor(red: 0.82, green: 0.83, blue: 0.85, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: 28))
        context.setFillColor(CGColor(red: 0.88, green: 0.89, blue: 0.91, alpha: 1))
        for row in 0..<5 {
            for column in 0..<4 {
                let x = 40 + column * (width - 80) / 4
                let y = 60 + row * (height - 100) / 5
                context.fill(CGRect(x: x, y: y, width: (width - 80) / 4 - 24, height: (height - 100) / 5 - 24))
            }
        }
        let cx = fraction.x * Double(width), cy = fraction.y * Double(height)
        let radius = Double(max(width, height)) * 0.012
        context.setFillColor(CGColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1))
        context.fillEllipse(in: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2))
        return context.makeImage()
    }

    public struct LabelledBox: Sendable {
        public var label: String
        /// Pixels, origin top-left.
        public var x: Double, y: Double, width: Double, height: Double
        public init(label: String, x: Double, y: Double, width: Double, height: Double) {
            self.label = label
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
        public func contains(_ px: Double, _ py: Double) -> Bool {
            px >= x && px <= x + width && py >= y && py <= y + height
        }
    }

    /// A window-like picture with labelled buttons at given places, for measuring whether a
    /// model clicks the thing it was asked to click.
    public static func buttonsImage(width: Int, height: Int, boxes: [LabelledBox]) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        // Bottom-left origin here; convert each box by hand so text is not mirrored.
        context.setFillColor(CGColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.85, green: 0.86, blue: 0.88, alpha: 1))
        context.fill(CGRect(x: 0, y: height - 30, width: width, height: 30))
        let font = CTFontCreateWithName("Helvetica" as CFString, 15, nil)
        for box in boxes {
            let rect = CGRect(x: box.x, y: Double(height) - box.y - box.height, width: box.width, height: box.height)
            context.setFillColor(CGColor(red: 0.20, green: 0.45, blue: 0.90, alpha: 1))
            let path = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
            context.addPath(path)
            context.fillPath()
            let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(red: 1, green: 1, blue: 1, alpha: 1)] as CFDictionary
            guard let attributed = CFAttributedStringCreate(nil, box.label as CFString, attributes) else { continue }
            let line = CTLineCreateWithAttributedString(attributed)
            let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
            context.textPosition = CGPoint(x: rect.midX - bounds.width / 2, y: rect.midY - bounds.height / 2 + 3)
            CTLineDraw(line, context)
        }
        return context.makeImage()
    }
}
