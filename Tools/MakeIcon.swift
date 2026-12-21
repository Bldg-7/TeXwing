// Run with "xcrun swift Tools/MakeIcon.swift path/to/TeXwing.icns".
import AppKit
import ImageIO

// The artwork uses a 1024-point canvas with its origin at the upper left.
func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: 1024 - y) }

func tile() -> NSBezierPath {
    let shape = NSBezierPath()
    shape.move(to: point(367, 100))
    shape.line(to: point(657, 100))
    shape.curve(to: point(862, 162), controlPoint1: point(766, 100), controlPoint2: point(818, 118))
    shape.curve(to: point(924, 367), controlPoint1: point(906, 206), controlPoint2: point(924, 258))
    shape.line(to: point(924, 657))
    shape.curve(to: point(862, 862), controlPoint1: point(924, 766), controlPoint2: point(906, 818))
    shape.curve(to: point(657, 924), controlPoint1: point(818, 906), controlPoint2: point(766, 924))
    shape.line(to: point(367, 924))
    shape.curve(to: point(162, 862), controlPoint1: point(258, 924), controlPoint2: point(206, 906))
    shape.curve(to: point(100, 657), controlPoint1: point(118, 818), controlPoint2: point(100, 766))
    shape.line(to: point(100, 367))
    shape.curve(to: point(162, 162), controlPoint1: point(100, 258), controlPoint2: point(118, 206))
    shape.curve(to: point(367, 100), controlPoint1: point(206, 118), controlPoint2: point(258, 100))
    shape.close()
    return shape
}

let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("IconSource.png")
guard let art = NSImage(contentsOf:source), art.size.width == art.size.height else {
    fatalError("A square IconSource.png must be next to MakeIcon.swift")
}
func render(_ pixels: Int) -> NSBitmapImageRep {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let scale = CGFloat(pixels) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)
    let base = tile()
    base.addClip()
    context.imageInterpolation = .high
    art.draw(in:base.bounds,from:.zero,operation:.copy,fraction:1)
    NSGraphicsContext.restoreGraphicsState()
    return bitmap
}
guard CommandLine.arguments.count == 2 else {
    fatalError("Usage: xcrun swift MakeIcon.swift OUTPUT.icns or OUTPUT.iconset")
}
let output = URL(fileURLWithPath: CommandLine.arguments[1])
let sizes = [16, 32, 128, 256, 512]
let destination: CGImageDestination?
switch output.pathExtension {
case "icns":
    guard let writer = CGImageDestinationCreateWithURL(
        output as CFURL, "com.apple.icns" as CFString, sizes.count * 2, nil
    ) else { throw CocoaError(.fileWriteUnknown) }
    destination = writer
case "iconset":
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    destination = nil
default:
    fatalError("Expected an .icns file or .iconset directory")
}
for points in sizes {
    for density in 1...2 {
        let image = render(points * density)
        if let destination {
            let dpi = density * 72
            let metadata = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
            CGImageDestinationAddImage(destination, image.cgImage!, metadata as CFDictionary)
        } else {
            image.size = NSSize(width: points, height: points)
            let suffix = density == 1 ? "" : "@2x"
            let name = "icon_\(points)x\(points)\(suffix).png"
            let png = image.representation(using: .png, properties: [:])!
            try png.write(to: output.appendingPathComponent(name))
        }
    }
}
if let destination, !CGImageDestinationFinalize(destination) {
    throw CocoaError(.fileWriteUnknown)
}
