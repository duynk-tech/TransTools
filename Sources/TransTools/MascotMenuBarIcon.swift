import AppKit

/// Menu bar glyph: the Chip Chip mascot, a rounded head with a face and a sprout on top.
/// Idle it is a template image so it follows the menu bar's light or dark tint; while live
/// translation runs it gets a green status dot.
enum MascotMenuBarIcon {
    static let size = NSSize(width: 18, height: 18)

    static func image(live: Bool) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            // Drawn at display time, so labelColor resolves for the current menu bar.
            draw(color: live ? .labelColor : .black, badge: live)
            return true
        }
        image.isTemplate = !live
        image.accessibilityDescription = live ? "Trans Tools (Đang dịch)" : "Trans Tools"
        return image
    }

    private static func draw(color: NSColor, badge: Bool) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        color.setFill()
        color.setStroke()

        // Chip Chip: a rounded head with dot eyes and a smile, and a two-leaf sprout on top.
        let head = NSBezierPath(roundedRect: NSRect(x: 2.3, y: 1.15, width: 13.4, height: 10.2), xRadius: 3.6, yRadius: 3.6)
        head.lineWidth = 1.3
        head.stroke()

        let stem = NSBezierPath()
        stem.move(to: NSPoint(x: 9, y: 11.6))
        stem.line(to: NSPoint(x: 9, y: 14.1))
        stem.lineWidth = 1.0
        stem.lineCapStyle = .round
        stem.stroke()
        for mirrored in [false, true] {
            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: mirrored ? 18 - x : x, y: y) }
            let leaf = NSBezierPath()
            leaf.move(to: point(8.6, 14.4))
            leaf.curve(to: point(2.35, 16.1), controlPoint1: point(8.4, 16.3), controlPoint2: point(4.3, 17.7))
            leaf.curve(to: point(8.1, 13.6), controlPoint1: point(3.6, 13.7), controlPoint2: point(6.6, 12.8))
            leaf.close()
            leaf.fill()
        }

        for eyeX in [5.65, 12.35] as [CGFloat] {
            NSBezierPath(ovalIn: NSRect(x: eyeX - 1.1, y: 3.9, width: 2.2, height: 2.2)).fill()
        }
        let smile = NSBezierPath()
        smile.appendArc(withCenter: NSPoint(x: 9, y: 4.75), radius: 1.0, startAngle: 200, endAngle: 340)
        smile.lineWidth = 0.75
        smile.lineCapStyle = .round
        smile.stroke()

        if badge {
            // Live dot with a cut-out ring so it reads against the head.
            let dot = NSRect(x: 12, y: 0, width: 6, height: 6)
            context.saveGState()
            context.setBlendMode(.destinationOut)
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.2, dy: -1.2)).fill()
            context.restoreGState()
            NSColor.systemGreen.setFill()
            NSBezierPath(ovalIn: dot).fill()
        }
    }
}
