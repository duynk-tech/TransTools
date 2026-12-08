import XCTest
@testable import TransTools

final class MascotWheelLayoutTests: XCTestCase {
    private let groups = [3, 4, 3, 1]
    /// A 1440×900 screen with the Dock at the bottom.
    private let screen = CGRect(x: 0, y: 70, width: 1440, height: 805)

    func testOpenSpaceUsesOneFullRingWithTheFirstChipOnTop() {
        let layout = MascotWheelLayout.make(groups: groups, center: CGPoint(x: 720, y: 450), screen: screen)
        XCTAssertTrue(layout.isFullRing)
        XCTAssertEqual(layout.chipOffsets.count, 11)
        XCTAssertEqual(layout.chipOffsets[0].x, 0, accuracy: 0.001)
        XCTAssertLessThan(layout.chipOffsets[0].y, 0)
        XCTAssertEqual(layout.canvasSize, 360)
        XCTAssertEqual(layout.powerOffset, CGPoint(x: 0, y: 66), "the hide button sits under the mascot")
    }

    func testEdgesAndCornersFanIntoTheScreenWithoutMovingTheMascot() {
        let centers = [
            CGPoint(x: 720, y: 126),  // on the Dock
            CGPoint(x: 103, y: 450),  // left edge
            CGPoint(x: 1337, y: 450), // right edge
            CGPoint(x: 720, y: 820),  // under the menu bar
            CGPoint(x: 103, y: 126),  // bottom-left corner
            CGPoint(x: 1337, y: 780), // top-right corner
        ]
        let area = screen.insetBy(dx: 8, dy: 8)
        for center in centers {
            let layout = MascotWheelLayout.make(groups: groups, center: center, screen: screen)
            XCTAssertFalse(layout.isFullRing, "\(center)")
            XCTAssertFalse(layout.needsClamp, "\(center)")
            XCTAssertEqual(layout.chipOffsets.count, 11)
            let half = MascotWheelLayout.chipSize / 2
            for (i, p) in layout.chipOffsets.enumerated() {
                let x = center.x + p.x, y = center.y - p.y
                XCTAssertTrue(area.insetBy(dx: half, dy: half).contains(CGPoint(x: x, y: y)), "chip \(i) off screen at \(center)")
                XCTAssertGreaterThanOrEqual(hypot(p.x, p.y), 99, "chip \(i) covers the mascot at \(center)")
                XCTAssertGreaterThanOrEqual(hypot(p.x - layout.powerOffset.x, p.y - layout.powerOffset.y), 40,
                                            "chip \(i) touches the hide button at \(center)")
                for q in layout.chipOffsets[(i + 1)...] {
                    XCTAssertGreaterThanOrEqual(hypot(p.x - q.x, p.y - q.y), 46, "chips overlap at \(center)")
                }
            }
            let power = CGPoint(x: center.x + layout.powerOffset.x, y: center.y - layout.powerOffset.y)
            XCTAssertTrue(area.insetBy(dx: 13, dy: 13).contains(power), "hide button off screen at \(center)")
        }
    }

    func testChipsAreEvenlySpacedOnEveryRingAndArc() {
        let centers = [
            CGPoint(x: 720, y: 450), CGPoint(x: 720, y: 126), CGPoint(x: 103, y: 450),
            CGPoint(x: 720, y: 820), CGPoint(x: 103, y: 126), CGPoint(x: 1337, y: 780),
        ]
        for center in centers {
            let layout = MascotWheelLayout.make(groups: groups, center: center, screen: screen)
            // Chips on one arc share a radius; neighbours on it must all be the same distance apart.
            var gaps: [Int: [CGFloat]] = [:]
            for (p, q) in zip(layout.chipOffsets, layout.chipOffsets.dropFirst()) {
                let r = hypot(p.x, p.y), s = hypot(q.x, q.y)
                guard abs(r - s) < 0.5 else { continue }
                gaps[Int(r.rounded()), default: []].append(hypot(p.x - q.x, p.y - q.y))
            }
            for (radius, list) in gaps {
                XCTAssertLessThan((list.max() ?? 0) - (list.min() ?? 0), 0.5, "uneven arc r=\(radius) at \(center)")
            }
            if layout.isFullRing, let first = layout.chipOffsets.first, let last = layout.chipOffsets.last {
                let closing = hypot(first.x - last.x, first.y - last.y)
                XCTAssertEqual(closing, gaps.values.first?.first ?? 0, accuracy: 0.5, "ring does not close evenly")
            }
        }
    }

    func testWithoutAScreenTheRingStaysFull() {
        let layout = MascotWheelLayout.make(groups: groups, center: .zero, screen: nil)
        XCTAssertTrue(layout.isFullRing)
        XCTAssertFalse(layout.needsClamp)
    }
}
