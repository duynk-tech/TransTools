import XCTest
@testable import TransTools
@testable import SharedCore

final class StickyDockGeometryTests: XCTestCase {
    func testHoverNeverMovesOtherTabRows() {
        let screen = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let tabs = StickyDockGeometry.frame(screen: screen, count: 3, expanded: true, preview: false, editor: false, left: false)
        let peek = StickyDockGeometry.frame(screen: screen, count: 3, expanded: true, preview: true, editor: false, left: false)
        XCTAssertEqual(tabs.maxY, peek.maxY)
        // Flush with the screen edge, like MFinder.
        XCTAssertEqual(tabs.maxX, screen.maxX)
        XCTAssertEqual(peek.maxX, screen.maxX)
        XCTAssertEqual(peek.height, tabs.height)
        XCTAssertEqual(peek.width, StickyDockGeometry.peekCardWidth + StickyDockGeometry.shadowMargin)
    }
    func testManyNotesFitShortDisplay() {
        let screen = CGRect(x: 0, y: -800, width: 1024, height: 720)
        let frame = StickyDockGeometry.frame(screen: screen, count: 20, expanded: true, preview: false, editor: true, left: false)
        XCTAssertTrue(screen.contains(frame))
        XCTAssertGreaterThan(frame.height, 0)
    }
    func testLeftDockMirrorsRightWithoutChangingRows() {
        let screen = CGRect(x: 100, y: 200, width: 1200, height: 900)
        let left = StickyDockGeometry.frame(screen: screen, count: 2, expanded: true, preview: true, editor: false, left: true)
        let right = StickyDockGeometry.frame(screen: screen, count: 2, expanded: true, preview: true, editor: false, left: false)
        XCTAssertEqual(left.minX, screen.minX)
        XCTAssertEqual(right.maxX, screen.maxX)
        XCTAssertEqual(left.minY, right.minY)
    }
    func testOpeningEditorPreservesShelfFrameAndTabCentre() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let tabs = StickyDockGeometry.frame(screen: screen, count: 4, expanded: true, preview: false, editor: false, left: false)
        let editor = StickyDockGeometry.frame(screen: screen, count: 4, expanded: true, preview: false, editor: true, left: false)
        XCTAssertEqual(tabs.midY, screen.midY)
        XCTAssertEqual(tabs.minY, editor.minY)
        XCTAssertEqual(tabs.height, editor.height)
        let inset = StickyDockGeometry.topInset(count: 4, availableHeight: tabs.height)
        XCTAssertEqual(inset + (4 * 90 + 34) / 2, tabs.height / 2)
    }
    func testEditorIsCentredOnItsTabAndLiftedNearTheBottom() {
        let height: CGFloat = 700
        let middle = CGRect(x: 0, y: 300, width: 28, height: 86)
        XCTAssertEqual(StickyDockGeometry.editorTop(tabFrame: middle, containerHeight: height) + StickyDockGeometry.editorHeight / 2, middle.midY)
        let last = CGRect(x: 0, y: 640, width: 28, height: 86)
        let top = StickyDockGeometry.editorTop(tabFrame: last, containerHeight: height)
        XCTAssertEqual(top + StickyDockGeometry.editorHeight, height - StickyDockGeometry.shadowMargin)
        let first = CGRect(x: 0, y: 0, width: 28, height: 86)
        XCTAssertEqual(StickyDockGeometry.editorTop(tabFrame: first, containerHeight: height), StickyDockGeometry.shadowMargin)
    }
    func testEveryStateSharesOneHeight() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let states = [(false, false, false), (true, false, false), (true, true, false), (true, false, true)]
        let heights = Set(states.map { StickyDockGeometry.frame(screen: screen, count: 4, expanded: $0.0, preview: $0.1, editor: $0.2, left: false).height })
        XCTAssertEqual(heights.count, 1)
    }
}
