import XCTest
@testable import TransTools

final class MascotMenuStyleTests: XCTestCase {
    private let groups = [3, 4, 3, 1]
    /// A 1440×900 screen with the Dock at the bottom.
    private let screen = CGRect(x: 0, y: 70, width: 1440, height: 805)
    private let centers = [
        CGPoint(x: 720, y: 450), CGPoint(x: 720, y: 126), CGPoint(x: 103, y: 450), CGPoint(x: 1337, y: 450),
        CGPoint(x: 720, y: 820), CGPoint(x: 103, y: 126), CGPoint(x: 1337, y: 780),
    ]

    func testEveryStyleBuildsItsOwnLayout() {
        for style in MascotMenuStyle.allCases {
            let g = MascotMenuGeometry.make(style: style, groups: groups, center: CGPoint(x: 720, y: 450), screen: screen)
            XCTAssertEqual(g.style, style)
            XCTAssertFalse(g.needsClamp, "\(style)")
            XCTAssertGreaterThanOrEqual(g.canvasSize, 360)
        }
    }

    func testLetterDHasAStemRightOfTheMascotAndABowlRoundIt() {
        let d = MascotShapeLayout.letterD(count: 11, center: CGPoint(x: 720, y: 450), screen: screen)
        let stem = d.chipOffsets.filter { abs($0.x - 96) < 0.5 }
        XCTAssertGreaterThanOrEqual(stem.count, 4, "a straight stem, its foot on the bowl")
        let gaps = zip(d.chipOffsets, d.chipOffsets.dropFirst()).map { hypot($0.x - $1.x, $0.y - $1.y) }
        XCTAssertLessThan(gaps.max()! - gaps.min()!, 0.5, "every neighbour the same distance apart, bowl and stem alike")
        XCTAssertLessThan(stem.map(\.y).min()!, -100, "the stem rises above the mascot's head")
        XCTAssertTrue(d.chipOffsets.contains { $0.x < -90 }, "the bowl goes round the left of the mascot")
        XCTAssertTrue(d.chipOffsets.contains { $0.y > 90 }, "and under it")
    }

    func testRoundChipShapesStayOnScreenWithoutOverlapping() {
        let area = screen.insetBy(dx: 8, dy: 8)
        for style in [MascotMenuStyle.letterD, .halfMoon] {
            for center in centers {
                let g = MascotMenuGeometry.make(style: style, groups: groups, center: center, screen: screen)
                guard let chips = g.chips else { return XCTFail("\(style)") }
                XCTAssertFalse(g.needsClamp, "\(style) at \(center)")
                let half = MascotWheelLayout.chipSize / 2
                for (i, p) in chips.chipOffsets.enumerated() {
                    XCTAssertTrue(area.insetBy(dx: half, dy: half).contains(CGPoint(x: center.x + p.x, y: center.y - p.y)),
                                  "\(style) chip \(i) off screen at \(center)")
                    XCTAssertGreaterThanOrEqual(hypot(p.x, p.y), 90, "\(style) chip \(i) covers the mascot")
                    XCTAssertGreaterThanOrEqual(hypot(p.x - chips.powerOffset.x, p.y - chips.powerOffset.y), 40,
                                                "\(style) chip \(i) touches the hide button")
                    for q in chips.chipOffsets[(i + 1)...] {
                        XCTAssertGreaterThanOrEqual(hypot(p.x - q.x, p.y - q.y), 46, "\(style) chips overlap at \(center)")
                    }
                }
            }
        }
    }

    func testGridAndDockStayOnScreen() {
        let area = screen.insetBy(dx: 8, dy: 8)
        for center in centers {
            for panel in [MascotPanelLayout.grid(count: 11, center: center, screen: screen),
                          MascotPanelLayout.dock(count: 11, center: center, screen: screen)] {
                XCTAssertFalse(panel.needsClamp, "\(center)")
                let rect = CGRect(x: center.x + panel.offset.x - panel.size.width / 2,
                                  y: center.y - panel.offset.y - panel.size.height / 2,
                                  width: panel.size.width, height: panel.size.height)
                XCTAssertTrue(area.contains(rect), "panel off screen at \(center)")
            }
        }
        XCTAssertTrue(MascotPanelLayout.dock(count: 11, center: CGPoint(x: 720, y: 450), screen: screen).below)
        XCTAssertFalse(MascotPanelLayout.dock(count: 11, center: CGPoint(x: 720, y: 126), screen: screen).below,
                       "on the Dock the bar goes over the mascot")
    }

    func testClicksOnEveryItemCountAsInsideTheMenu() {
        for style in MascotMenuStyle.allCases {
            for center in centers {
                let g = MascotMenuGeometry.make(style: style, groups: groups, center: center, screen: screen)
                var items: [CGPoint] = []
                if let chips = g.chips { items += chips.chipOffsets + [chips.powerOffset] }
                if let fan = g.fan { items += fan.iconOffsets + [fan.powerOffset] }
                if let card = g.card {
                    items += [CGPoint(x: card.offset.x - card.size.width / 2 + 10, y: card.offset.y - card.size.height / 2 + 10),
                              CGPoint(x: card.offset.x + card.size.width / 2 - 10, y: card.offset.y + card.size.height / 2 - 10)]
                }
                if let panel = g.panel {
                    items += [CGPoint(x: panel.offset.x - panel.size.width / 2 + 10, y: panel.offset.y),
                              CGPoint(x: panel.offset.x + panel.size.width / 2 - 10, y: panel.offset.y)]
                }
                XCTAssertFalse(items.isEmpty, "\(style)")
                for item in items {
                    XCTAssertTrue(g.contains(item), "\(style) item \(item) at \(center) would close the menu")
                }
                XCTAssertFalse(g.contains(CGPoint(x: 900, y: 900)), "\(style): far away closes the menu")
            }
        }
    }

    func testCardStaysOnScreenBesideTheMascot() {
        let area = screen.insetBy(dx: 8, dy: 8)
        for center in centers {
            let card = MascotCardLayout.make(groups: groups, center: center, screen: screen)
            XCTAssertFalse(card.needsClamp, "\(center)")
            let rect = CGRect(x: center.x + card.offset.x - card.size.width / 2, y: center.y - card.offset.y - card.size.height / 2,
                              width: card.size.width, height: card.size.height)
            XCTAssertTrue(area.contains(rect), "card off screen at \(center)")
            XCTAssertGreaterThanOrEqual(abs(card.offset.x) - card.size.width / 2, MascotCardLayout.inset - 0.5, "card covers the mascot")
            XCTAssertGreaterThanOrEqual(card.canvasSize / 2, max(abs(card.offset.x), abs(card.offset.y)) + card.size.height / 2 - card.size.height / 2)
        }
        XCTAssertFalse(MascotCardLayout.make(groups: groups, center: CGPoint(x: 1337, y: 450), screen: screen).opensRight)
    }

    func testFanRisesFromTheMascotAndLeansOutward() {
        let fan = MascotFanLayout.make(count: 11, center: CGPoint(x: 720, y: 300), screen: screen)
        XCTAssertTrue(fan.opensRight)
        let ys = fan.iconOffsets.map(\.y), xs = fan.iconOffsets.map(\.x)
        XCTAssertEqual(ys, ys.sorted(by: >), "each icon sits above the one before")
        XCTAssertEqual(xs, xs.sorted(), "the curve leans further out the higher it goes")
        let area = screen.insetBy(dx: 8, dy: 8)
        for center in centers {
            let fan = MascotFanLayout.make(count: 11, center: center, screen: screen)
            XCTAssertFalse(fan.needsClamp, "\(center)")
            let half = MascotFanLayout.iconSize / 2
            for p in fan.iconOffsets {
                XCTAssertTrue(area.insetBy(dx: half, dy: half).contains(CGPoint(x: center.x + p.x, y: center.y - p.y)), "icon off screen at \(center)")
            }
        }
    }
}
