// SPDX-License-Identifier: MIT
// Generates the SmartPaste app icon (.icns) from code — no binary assets in the repo.
// Usage: swift scripts/make-icon.swift <output.icns>
import AppKit
import Foundation

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    defer { image.unlockFocus() }

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let radius = size * 0.22
    let background = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    // Clean blue gradient (clipboard utility rather than mascot)
    let top = NSColor(calibratedRed: 0.32, green: 0.62, blue: 0.98, alpha: 1)
    let bottom = NSColor(calibratedRed: 0.16, green: 0.34, blue: 0.84, alpha: 1)
    if let gradient = NSGradient(starting: top, ending: bottom) {
        gradient.draw(in: background, angle: -90)
    }

    // Clipboard board
    let boardRect = NSRect(x: size * 0.24, y: size * 0.14, width: size * 0.52, height: size * 0.62)
    let board = NSBezierPath(roundedRect: boardRect, xRadius: size * 0.065, yRadius: size * 0.065)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.16)
    shadow.shadowBlurRadius = size * 0.035
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.012)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor(calibratedRed: 0.97, green: 0.985, blue: 1.0, alpha: 1).setFill()
    board.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Sheet lines
    let lineColor = NSColor(calibratedRed: 0.23, green: 0.45, blue: 0.90, alpha: 0.92)
    lineColor.setStroke()
    let lineWidth = size * 0.036
    for (y, endX) in [(0.58, 0.65), (0.47, 0.65), (0.36, 0.55)] {
        let line = NSBezierPath()
        line.lineWidth = lineWidth
        line.lineCapStyle = .round
        line.move(to: NSPoint(x: size * 0.33, y: size * y))
        line.line(to: NSPoint(x: size * endX, y: size * y))
        line.stroke()
    }

    // Top clip
    let clipRect = NSRect(x: size * 0.39, y: size * 0.695, width: size * 0.22, height: size * 0.14)
    let clip = NSBezierPath(roundedRect: clipRect, xRadius: size * 0.045, yRadius: size * 0.045)
    NSColor.white.setFill()
    clip.fill()
    let clipSlot = NSBezierPath(roundedRect: NSRect(x: size * 0.47, y: size * 0.765, width: size * 0.06, height: size * 0.028),
                                xRadius: size * 0.014, yRadius: size * 0.014)
    NSColor(calibratedRed: 0.20, green: 0.42, blue: 0.88, alpha: 1).setFill()
    clipSlot.fill()

    // Small history clock badge
    let clockCenter = NSPoint(x: size * 0.71, y: size * 0.27)
    let outerRadius = size * 0.145
    let innerRadius = size * 0.118
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: clockCenter.x - outerRadius, y: clockCenter.y - outerRadius,
                                width: outerRadius * 2, height: outerRadius * 2)).fill()
    NSColor(calibratedRed: 1.0, green: 0.56, blue: 0.20, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: clockCenter.x - innerRadius, y: clockCenter.y - innerRadius,
                                width: innerRadius * 2, height: innerRadius * 2)).fill()
    let hands = NSBezierPath()
    hands.lineWidth = size * 0.026
    hands.lineCapStyle = .round
    hands.lineJoinStyle = .round
    hands.move(to: NSPoint(x: clockCenter.x, y: clockCenter.y + size * 0.070))
    hands.line(to: NSPoint(x: clockCenter.x, y: clockCenter.y))
    hands.line(to: NSPoint(x: clockCenter.x + size * 0.055, y: clockCenter.y))
    NSColor.white.setStroke()
    hands.stroke()

    return image
}

func pngData(from image: NSImage, pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
        NSGraphicsContext.current = ctx
        let scaled = drawIcon(size: CGFloat(pixels))
        scaled.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels),
                    from: .zero, operation: .copy, fraction: 1.0)
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("usage: make-icon.swift <output.icns>\n", stderr)
    exit(1)
}
let outputPath = args[1]
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("ClipCat-\(UUID().uuidString).iconset")
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

let specs: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]
for spec in specs {
    guard let data = pngData(from: drawIcon(size: 1024), pixels: spec.pixels) else {
        fputs("failed to render \(spec.name)\n", stderr)
        exit(1)
    }
    try data.write(to: iconset.appendingPathComponent(spec.name))
}

let task = Process()
task.launchPath = "/usr/bin/iconutil"
task.arguments = ["-c", "icns", iconset.path, "-o", outputPath]
task.launch()
task.waitUntilExit()
if task.terminationStatus != 0 {
    fputs("iconutil failed\n", stderr)
    exit(1)
}
let out = try FileManager.default.attributesOfItem(atPath: outputPath)[.size] as? Int ?? 0
print("wrote \(outputPath) (\(out) bytes)")
