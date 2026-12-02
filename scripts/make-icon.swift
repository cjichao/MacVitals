import AppKit

let size = 1024
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
let context = NSGraphicsContext.current!.cgContext
let tile = CGPath(roundedRect: CGRect(x: 77, y: 77, width: 870, height: 870),
                  cornerWidth: 190, cornerHeight: 190, transform: nil)
let cyan = NSColor(srgbRed: 0.345, green: 0.898, blue: 0.949, alpha: 1).cgColor
let amber = NSColor(srgbRed: 1, green: 0.706, blue: 0.373, alpha: 1).cgColor
let rim = NSColor(srgbRed: 0.22, green: 0.29, blue: 0.36, alpha: 1).cgColor
context.saveGState()
context.addPath(tile)
context.clip()
let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [
    NSColor(srgbRed: 0.11, green: 0.18, blue: 0.25, alpha: 1).cgColor,
    NSColor(srgbRed: 0.035, green: 0.053, blue: 0.083, alpha: 1).cgColor
] as CFArray, locations: nil)!
context.drawLinearGradient(gradient, start: CGPoint(x: 200, y: 935),
                           end: CGPoint(x: 820, y: 75), options: .drawsBeforeStartLocation)
context.restoreGState()
context.addPath(tile)
context.setStrokeColor(rim)
context.setLineWidth(8)
context.strokePath()

let center = CGPoint(x: 512, y: 494)
func point(_ degrees: Double, _ radius: Double) -> CGPoint {
    let radians = degrees * .pi / 180
    return CGPoint(x: center.x + cos(radians) * radius, y: center.y + sin(radians) * radius)
}
for (lower, upper, color) in [(-33.0, 76.0, amber), (83.0, 213.0, cyan)] {
    context.setStrokeColor(color)
    context.setLineCap(.round)
    context.setLineWidth(25)
    context.addArc(center: center, radius: 280, startAngle: lower * .pi / 180,
                   endAngle: upper * .pi / 180, clockwise: false)
    context.strokePath()
}
for index in 0...16 {
    let angle = -32 + Double(index) * 244 / 16
    context.setStrokeColor(rim)
    context.setLineWidth(index.isMultiple(of: 4) ? 12 : 7)
    context.move(to: point(angle, 241))
    context.addLine(to: point(angle, index.isMultiple(of: 4) ? 211 : 223))
    context.strokePath()
}
let tip = point(57, 222)
context.setFillColor(NSColor.white.cgColor)
context.move(to: tip)
context.addLine(to: point(147, 17))
context.addLine(to: point(237, 41))
context.addLine(to: point(327, 17))
context.closePath()
context.fillPath()
context.setFillColor(cyan)
context.fillEllipse(in: CGRect(x: center.x - 27, y: center.y - 27, width: 54, height: 54))

func bigEndianBytes(_ value: Int) -> Data {
    var encoded = UInt32(value).bigEndian
    return withUnsafeBytes(of: &encoded) { Data($0) }
}

// Modern ICNS files store a PNG for each display size.
let source = bitmap.cgImage!
var elements = Data()
for (type, side) in [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128),
                     ("ic08", 256), ("ic09", 512), ("ic10", 1024)] {
    let output = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                           bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    output.interpolationQuality = .high
    output.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
    let png = NSBitmapImageRep(cgImage: output.makeImage()!).representation(using: .png, properties: [:])!
    elements.append(contentsOf: type.utf8)
    elements.append(bigEndianBytes(png.count + 8))
    elements.append(png)
}
var icon = Data("icns".utf8)
icon.append(bigEndianBytes(elements.count + 8))
icon.append(elements)
try icon.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
