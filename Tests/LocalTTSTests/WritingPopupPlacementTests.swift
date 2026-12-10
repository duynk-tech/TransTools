import XCTest
import SharedCore

final class WritingPopupPlacementTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let size = CGSize(width: 360, height: 300)

    private func check(_ anchor: CGRect, in visible: CGRect? = nil, file: StaticString = #filePath, line: UInt = #line)
        -> PopupPlacementResolver.AnchoredPlacement {
        let visible = visible ?? screen
        let placement = PopupPlacementResolver.anchored(to: anchor, size: size, in: visible)
        XCTAssertTrue(visible.insetBy(dx: 8, dy: 8).contains(placement.frame), "off screen", file: file, line: line)
        return placement
    }

    func testOpensBelowTheSelectionWhenThereIsRoom() {
        let anchor = CGRect(x: 600, y: 600, width: 200, height: 18)
        let placement = check(anchor)
        XCTAssertEqual(placement.arrowEdge, .top)
        XCTAssertEqual(placement.frame.maxY, anchor.minY - 8)
        XCTAssertFalse(placement.frame.intersects(anchor))
        XCTAssertEqual(placement.frame.minX + placement.arrowOffset, anchor.midX)
    }

    func testFlipsAboveNearTheBottomEdge() {
        let anchor = CGRect(x: 600, y: 100, width: 200, height: 18)
        let placement = check(anchor)
        XCTAssertEqual(placement.arrowEdge, .bottom)
        XCTAssertEqual(placement.frame.minY, anchor.maxY + 8)
    }

    func testGoesSidewaysWhenATallSelectionLeavesNoRoomAboveOrBelow() {
        let anchor = CGRect(x: 100, y: 120, width: 300, height: 660)
        let placement = check(anchor)
        XCTAssertEqual(placement.arrowEdge, .leading)
        XCTAssertFalse(placement.frame.intersects(anchor))
    }

    func testCornersKeepThePopoverOnScreenWithTheArrowOnTheSelection() {
        for anchor in [CGRect(x: 2, y: 860, width: 40, height: 18), CGRect(x: 1400, y: 860, width: 30, height: 18),
                       CGRect(x: 2, y: 20, width: 40, height: 18), CGRect(x: 1400, y: 20, width: 30, height: 18)] {
            let placement = check(anchor)
            XCTAssertFalse(placement.frame.intersects(anchor), "\(anchor)")
            XCTAssertGreaterThanOrEqual(placement.arrowOffset, 16)
            XCTAssertLessThanOrEqual(placement.arrowOffset, placement.frame.width - 16)
        }
    }

    func testWorksOnADisplayWithANegativeOrigin() {
        let left = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let anchor = CGRect(x: -1000, y: 400, width: 120, height: 18)
        let placement = check(anchor, in: left)
        XCTAssertEqual(placement.arrowEdge, .top)
    }

    func testFullScreenSelectionStillClampsOntoTheScreen() {
        let placement = check(screen)
        XCTAssertTrue(screen.contains(placement.frame))
    }
}
