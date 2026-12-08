import AppKit
import XCTest
@testable import TransTools
@testable import SharedCore

@MainActor
final class OCRCaptureWindowTests: XCTestCase {
    func testRestorePreservesVisibilityAlphaAndIsIdempotent() {
        let shown = NSPanel(contentRect: CGRect(x: 20, y: 20, width: 100, height: 100),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        let hidden = NSPanel(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        shown.alphaValue = 0.7
        shown.orderFront(nil)
        defer { shown.orderOut(nil); hidden.orderOut(nil) }
        let snapshot = OCRCaptureWindowSnapshot(windows: [shown, hidden])
        XCTAssertFalse(shown.isVisible)
        XCTAssertEqual(shown.alphaValue, 0)
        // Simulate a tracking controller trying to re-show an existing panel.
        shown.orderFront(nil)
        XCTAssertEqual(shown.alphaValue, 0)
        snapshot.restore()
        XCTAssertTrue(shown.isVisible)
        XCTAssertEqual(shown.alphaValue, 0.7, accuracy: 0.001)
        XCTAssertFalse(hidden.isVisible)
        shown.orderOut(nil)
        snapshot.restore()
        XCTAssertFalse(shown.isVisible, "Deferred cleanup must not re-open a restored window")
    }
}
