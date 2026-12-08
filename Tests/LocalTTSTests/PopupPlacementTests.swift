import XCTest
@testable import TransTools
@testable import SharedCore

final class PopupPlacementTests: XCTestCase {
    func testClampOnNegativeOriginDisplay() {
        let screen = CGRect(x: -1440, y: -200, width: 1440, height: 900)
        let result = PopupPlacementResolver.fit(CGRect(x: -50, y: 650, width: 560, height: 600), in: screen)
        XCTAssertTrue(screen.insetBy(dx: 12, dy: 12).contains(result))
        XCTAssertEqual(result.size, CGSize(width: 560, height: 600))
    }
    func testOversizedPanelFitsSmallScreen() {
        let result = PopupPlacementResolver.fit(CGRect(x: 0, y: 0, width: 1200, height: 900),
                                                in: CGRect(x: 0, y: 0, width: 800, height: 600))
        XCTAssertEqual(result, CGRect(x: 12, y: 12, width: 776, height: 576))
    }
    func testMenuAnchorsBelowButtonAndClampsAtRight() {
        let anchor = CGRect(x: 980, y: 780, width: 20, height: 20)
        let result = PopupPlacementResolver.below(anchor, size: CGSize(width: 400, height: 500),
                                                  in: CGRect(x: 0, y: 0, width: 1000, height: 780))
        XCTAssertEqual(result.maxY, 768)
        XCTAssertEqual(result.maxX, 988)
    }
    func testMenubarAnchorsFlushAgainstMenubarEdge() {
        let anchor = CGRect(x: 980, y: 780, width: 32, height: 24)
        let result = PopupPlacementResolver.menubar(anchor: anchor, size: CGSize(width: 360, height: 530),
                                                    in: CGRect(x: 0, y: 0, width: 1440, height: 780))
        // Verify frame.maxY is exactly equal to anchor.minY (zero gap, arrow tip touches the menubar edge)
        XCTAssertEqual(result.maxY, anchor.minY)
        XCTAssertEqual(result.height, 530)
        XCTAssertEqual(result.width, 360)
    }
    func testFinderAboveWhenSpaceAvailable() {
        let anchor = CGRect(x: 200, y: 200, width: 700, height: 400)
        let result = PopupPlacementResolver.finder(anchor: anchor, size: CGSize(width: 560, height: 48),
                                                   in: CGRect(x: 0, y: 0, width: 1400, height: 900))
        XCTAssertEqual(result.minY, anchor.maxY + 8)
        XCTAssertFalse(result.intersects(anchor))
    }
    func testOversizedMenubarPanelStaysBelowMenuOnSmallNegativeDisplay() {
        let visible = CGRect(x: -800, y: -300, width: 800, height: 560)
        let anchor = CGRect(x: -30, y: 260, width: 24, height: 24)
        let result = PopupPlacementResolver.menubar(anchor: anchor,
            size: CGSize(width: 1000, height: 900), in: visible)
        XCTAssertEqual(result.width, 776)
        XCTAssertEqual(result.maxY, anchor.minY)
        XCTAssertGreaterThanOrEqual(result.minY, visible.minY + 12)
        XCTAssertGreaterThanOrEqual(result.minX, visible.minX + 12)
        XCTAssertLessThanOrEqual(result.maxX, visible.maxX - 12)
    }
    func testAvoidanceCanUseOnlyAvailableSpaceAbove() {
        let visible = CGRect(x: 0, y: 0, width: 600, height: 700)
        let obstacle = CGRect(x: 12, y: 12, width: 576, height: 300)
        let result = PopupPlacementResolver.avoiding(CGRect(x: 100, y: 100, width: 400, height: 200),
            in: visible, obstacles: [obstacle])
        XCTAssertFalse(result.intersects(obstacle))
        XCTAssertGreaterThan(result.minY, obstacle.maxY)
    }
    func testMaximizedFinderLeavesTitlebarClear() {
        let screen = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let result = PopupPlacementResolver.finder(anchor: screen, size: CGSize(width: 720, height: 48), in: screen)
        XCTAssertTrue(screen.insetBy(dx: 12, dy: 12).contains(result))
        XCTAssertLessThanOrEqual(result.maxY, screen.maxY - 76)
    }
    func testAvoidsExistingPanelWhenSpaceAvailable() {
        let obstacle = CGRect(x: 700, y: 200, width: 400, height: 400)
        let result = PopupPlacementResolver.avoiding(obstacle, in: CGRect(x: 0, y: 0, width: 1400, height: 900), obstacles: [obstacle])
        XCTAssertFalse(result.intersects(obstacle))
    }
}
