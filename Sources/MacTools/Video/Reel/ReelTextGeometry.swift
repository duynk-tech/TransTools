import Foundation
import CoreGraphics

/// The same top-left canvas coordinates are used by the editor and export.
enum ReelTextGeometry {
    static func rotatedSize(_ size: CGSize, degrees: Double) -> CGSize {
        let a = degrees * .pi / 180
        return CGSize(width: abs(cos(a)) * size.width + abs(sin(a)) * size.height,
                      height: abs(sin(a)) * size.width + abs(cos(a)) * size.height)
    }
    static func centre(x: Double, y: Double, size: CGSize, degrees: Double, canvas: CGSize) -> CGPoint {
        let bounds = rotatedSize(size, degrees: degrees)
        func clamp(_ p: CGFloat, _ length: CGFloat, _ content: CGFloat) -> CGFloat {
            guard content < length else { return length / 2 }
            return min(length - content / 2, max(content / 2, p))
        }
        return CGPoint(x: clamp(CGFloat(x) * canvas.width, canvas.width, bounds.width),
                       y: clamp(CGFloat(y) * canvas.height, canvas.height, bounds.height))
    }
    static func angle(from start: CGPoint, to end: CGPoint, around centre: CGPoint) -> Double {
        let delta = atan2(end.y-centre.y, end.x-centre.x) - atan2(start.y-centre.y, start.x-centre.x)
        return atan2(sin(delta), cos(delta)) * 180 / .pi
    }
    static func scale(from start: CGPoint, to end: CGPoint, around centre: CGPoint) -> Double {
        hypot(end.x-centre.x, end.y-centre.y) / max(10, hypot(start.x-centre.x, start.y-centre.y))
    }
}
