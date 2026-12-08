// Renders the MacTools app icon (distinct from the Trans Tools mascot icon).
// Usage: swift scripts/prepare-mactools-icon.swift
// Outputs Resources/MacToolsIcon.png and Resources/MacToolsIcon.icns.
import AppKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let size: CGFloat = 1024

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

func symbol(_ name: String, pointSize: CGFloat, weight: NSFont.Weight) -> NSImage {
    let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)!
        .withSymbolConfiguration(config)!
}

/// Fills `rect` with `gradient`, clipped to the symbol's alpha.
func drawSymbol(_ image: NSImage, in rect: NSRect, gradient: NSGradient, angle: CGFloat) {
    let mask = NSImage(size: rect.size, flipped: false) { r in
        image.draw(in: r)
        return true
    }
    let tinted = NSImage(size: rect.size, flipped: false) { r in
        gradient.draw(in: r, angle: angle)
        mask.draw(in: r, from: .zero, operation: .destinationIn, fraction: 1)
        return true
    }
    tinted.draw(in: rect)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// macOS icon grid: 824pt body centred on a 1024 canvas.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let squircle = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)

// 1. Drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: color(0x000000, 0.32).cgColor)
color(0x2B2F7A).setFill()
squircle.fill()
ctx.restoreGState()

// 2. Tile gradient: indigo → violet, lit from the top-left.
ctx.saveGState()
squircle.addClip()
NSGradient(colors: [color(0x5B8CFF), color(0x5560F0), color(0x6A3FD0)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!
    .draw(in: body, angle: -60)

// Soft radial glow behind the tools.
NSGradient(colors: [color(0xFFFFFF, 0.26), color(0xFFFFFF, 0.08), color(0xFFFFFF, 0)],
           atLocations: [0, 0.45, 0.8], colorSpace: .sRGB)!
    .draw(in: squircle, relativeCenterPosition: NSPoint(x: -0.05, y: 0.1))

// Top gloss.
let gloss = NSBezierPath(roundedRect: NSRect(x: body.minX, y: body.midY + 40, width: body.width, height: body.height / 2),
                         xRadius: 186, yRadius: 186)
NSGradient(colors: [color(0xFFFFFF, 0.16), color(0xFFFFFF, 0)])!.draw(in: gloss, angle: -90)

// Subtle dot grid (precision / workshop feel), fading toward the bottom.
for row in 0..<9 {
    for col in 0..<9 {
        let x = body.minX + 92 + CGFloat(col) * 80
        let y = body.minY + 92 + CGFloat(row) * 80
        color(0xFFFFFF, 0.035 + 0.012 * CGFloat(row)).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 5, y: y - 5, width: 10, height: 10)).fill()
    }
}
ctx.restoreGState()

// 3. Hairline inner border for crispness on dark Docks.
ctx.saveGState()
let border = NSBezierPath(roundedRect: body.insetBy(dx: 2, dy: 2), xRadius: 184, yRadius: 184)
border.lineWidth = 4
color(0xFFFFFF, 0.18).setStroke()
border.stroke()
ctx.restoreGState()

// 4. Main glyph: wrench + screwdriver (matches the menu bar icon).
let tools = symbol("wrench.and.screwdriver.fill", pointSize: 400, weight: .semibold)
let toolSize = tools.size
let scale = 500 / max(toolSize.width, toolSize.height)
let toolRect = NSRect(x: (size - toolSize.width * scale) / 2,
                      y: (size - toolSize.height * scale) / 2 - 6,
                      width: toolSize.width * scale, height: toolSize.height * scale)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 30, color: color(0x1B1350, 0.45).cgColor)
drawSymbol(tools, in: toolRect,
           gradient: NSGradient(colors: [color(0xFFFFFF), color(0xE4E8FF)])!, angle: -90)
ctx.restoreGState()

// 5. Mint spark badge — nods to the Trans Tools leaf green so the pair reads as a family.
let badgeCenter = NSPoint(x: body.maxX - 168, y: body.maxY - 168)
let badgeRect = NSRect(x: badgeCenter.x - 78, y: badgeCenter.y - 78, width: 156, height: 156)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: color(0x10204A, 0.4).cgColor)
NSGradient(colors: [color(0x7FF0C2), color(0x2FC48D)])!.draw(in: NSBezierPath(ovalIn: badgeRect), angle: -90)
ctx.restoreGState()
let ring = NSBezierPath(ovalIn: badgeRect.insetBy(dx: 2, dy: 2))
ring.lineWidth = 4
color(0xFFFFFF, 0.55).setStroke()
ring.stroke()
let spark = symbol("sparkles", pointSize: 90, weight: .bold)
    .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [.white]))!
let sparkScale = 92 / max(spark.size.width, spark.size.height)
let sparkRect = NSRect(x: badgeCenter.x - spark.size.width * sparkScale / 2,
                       y: badgeCenter.y - spark.size.height * sparkScale / 2,
                       width: spark.size.width * sparkScale, height: spark.size.height * sparkScale)
spark.draw(in: sparkRect)

NSGraphicsContext.restoreGraphicsState()

// Write PNG + iconset + icns.
let png = rep.representation(using: .png, properties: [:])!
let pngURL = root.appendingPathComponent("Resources/MacToolsIcon.png")
try png.write(to: pngURL)

let iconset = root.appendingPathComponent("work/MacToolsIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let source = NSImage(data: png)!
for side in [16, 32, 128, 256, 512] {
    for scaleFactor in [1, 2] {
        let px = side * scaleFactor
        let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
        NSGraphicsContext.current!.imageInterpolation = .high
        source.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scaleFactor == 2 ? "@2x" : ""
        try out.representation(using: .png, properties: [:])!
            .write(to: iconset.appendingPathComponent("icon_\(side)x\(side)\(suffix).png"))
    }
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/MacToolsIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
print("✅ Wrote Resources/MacToolsIcon.png and Resources/MacToolsIcon.icns")
