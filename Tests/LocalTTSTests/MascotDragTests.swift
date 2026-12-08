import XCTest
import AppKit
@testable import TransTools
@testable import SharedCore

final class MascotDragTests: XCTestCase {
    @MainActor
    func testAvatarCanReachTopEdgeWhileCanvasGoesAboveIt() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 950)
        let window = NSSize(width: 190, height: 186)
        // Avatar sits in the lower half of the canvas (top-left based coordinates).
        let avatar = CGRect(x: 55, y: 90, width: 80, height: 92)
        let origin = MascotDragState.constrainedOrigin(NSPoint(x: 600, y: 2000), windowSize: window, content: avatar, in: screen)
        // Avatar top lands exactly on the screen top; the transparent canvas above it is off screen.
        XCTAssertEqual(origin.y + window.height - avatar.minY, screen.maxY)
        XCTAssertGreaterThan(origin.y + window.height, screen.maxY)
    }

    @MainActor
    func testMascotPanelDoesNotPullItselfBelowTheMenuBar() {
        let panel = MascotPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        let aboveTop = NSRect(x: 600, y: 900, width: 190, height: 186)
        XCTAssertEqual(panel.constrainFrameRect(aboveTop, to: NSScreen.main), aboveTop)
    }
}
