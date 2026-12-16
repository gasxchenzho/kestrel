// Draws the Kestrel icon: a pointer landing in the middle of a hover ring.
//   swift scripts/make-icon.swift <folder>     writes icon-1024.png there
import AppKit

let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// The plate, on the macOS icon grid (824 pt square with rounded corners).
let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: plate, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
ctx.addPath(shape)
ctx.setFillColor(CGColor(red: 0.07, green: 0.09, blue: 0.18, alpha: 1))
ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(shape)
ctx.clip()
let sky = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    CGColor(red: 0.16, green: 0.21, blue: 0.42, alpha: 1), CGColor(red: 0.05, green: 0.06, blue: 0.14, alpha: 1),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// Hover rings.
let centre = CGPoint(x: 470, y: 560)
for (radius, width, alpha) in [(310.0, 14.0, 0.22), (215.0, 22.0, 0.55), (118.0, 34.0, 1.0)] {
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.54, blue: 0.22, alpha: alpha))
    ctx.setLineWidth(width)
    ctx.strokeEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
}
ctx.restoreGState()

// The pointer, its tip on the centre of the rings.
let scale = 1.28
let outline: [(Double, Double)] = [(0, 0), (0, 300), (70, 236), (122, 352), (178, 326), (128, 212), (224, 212)]
let pointer = CGMutablePath()
for (index, p) in outline.enumerated() {
    let point = CGPoint(x: centre.x + p.0 * scale, y: centre.y - p.1 * scale)
    if index == 0 { pointer.move(to: point) } else { pointer.addLine(to: point) }
}
pointer.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.5))
ctx.addPath(pointer)
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
ctx.fillPath()
ctx.restoreGState()
ctx.addPath(pointer)
ctx.setStrokeColor(CGColor(red: 0.07, green: 0.09, blue: 0.18, alpha: 1))
ctx.setLineWidth(16)
ctx.setLineJoin(.round)
ctx.strokePath()

let folder = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder).appendingPathComponent("icon-1024.png"))
