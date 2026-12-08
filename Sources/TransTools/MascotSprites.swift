import AppKit
import SwiftUI

enum MascotFacing: String, CaseIterable {
    case front, frontRight = "front_right", right, backRight = "back_right"
    case back, backLeft = "back_left", left, frontLeft = "front_left"

    /// All 8 angles ordered clockwise starting from front
    static let clockwise: [MascotFacing] = [
        .front, .frontRight, .right, .backRight,
        .back, .backLeft, .left, .frontLeft
    ]

    /// Turn through the front with expressive timing curve
    static func turning(elapsed: TimeInterval, towardRight: Bool) -> MascotFacing {
        let t = max(0, min(1.2, elapsed))
        if towardRight {
            // Quay từ trái sang phải qua hướng nhìn thẳng
            if t < 0.20 { return .left }
            else if t < 0.45 { return .frontLeft }
            else if t < 0.85 { return .front }
            else if t < 1.05 { return .frontRight }
            else { return .right }
        } else {
            // Quay từ phải sang trái qua hướng nhìn thẳng
            if t < 0.20 { return .right }
            else if t < 0.45 { return .frontRight }
            else if t < 0.85 { return .front }
            else if t < 1.05 { return .frontLeft }
            else { return .left }
        }
    }

    /// Full 360-degree pirouette spin using all 8 angles
    static func spin(elapsed: TimeInterval, duration: TimeInterval = 0.72) -> MascotFacing {
        let count = clockwise.count
        let step = duration / Double(count)
        let index = min(count - 1, max(0, Int(elapsed / step) % count))
        return clockwise[index]
    }

    /// Turn smoothly from front to back (e.g. entering fishing activity)
    static func turningToBack(elapsed: TimeInterval, duration: TimeInterval = 0.8, fromRight: Bool = true) -> MascotFacing {
        let sequence: [MascotFacing] = fromRight
            ? [.front, .frontRight, .right, .backRight, .back]
            : [.front, .frontLeft, .left, .backLeft, .back]
        let step = duration / Double(sequence.count)
        let index = min(sequence.count - 1, max(0, Int(elapsed / step)))
        return sequence[index]
    }

    /// Turn smoothly from back to front (e.g. exiting fishing activity)
    static func turningFromBack(elapsed: TimeInterval, duration: TimeInterval = 0.8, toRight: Bool = false) -> MascotFacing {
        let sequence: [MascotFacing] = toRight
            ? [.back, .backRight, .right, .frontRight, .front]
            : [.back, .backLeft, .left, .frontLeft, .front]
        let step = duration / Double(sequence.count)
        let index = min(sequence.count - 1, max(0, Int(elapsed / step)))
        return sequence[index]
    }

    /// Idle look-around: glancing left, right, and returning to front naturally
    static func idleLookAround(time: Double) -> MascotFacing? {
        let cycle = time.truncatingRemainder(dividingBy: 24)
        // Mostly face the user; glance through three-quarter views, then return.
        if cycle >= 3 && cycle < 6 {
            let t = cycle - 3
            if t < 0.85 || t >= 1.45 { return .frontLeft }
            return .left
        }
        if cycle >= 14 && cycle < 17 {
            let t = cycle - 14
            if t < 0.85 || t >= 1.45 { return .frontRight }
            return .right
        }
        return nil
    }
}
