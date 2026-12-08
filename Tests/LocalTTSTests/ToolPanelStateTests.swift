import XCTest
@testable import TransTools

/// T073: data-model.md ToolPanelState and MenuBarPanelPreferences.
final class ToolPanelStateTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "ToolPanelStateTests"

    override func setUp() {
        super.setUp()
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testSizeDefaultsToCompactAndIsSavedPerTool() {
        let prefs = ToolPanelPreferences(defaults: defaults)
        for tool in ToolKind.allCases { XCTAssertEqual(prefs.size(for: tool), .compact) }
        prefs.setSize(.expanded, for: .notebook)
        XCTAssertEqual(prefs.size(for: .notebook), .expanded)
        XCTAssertEqual(prefs.size(for: .learning), .compact)
    }

    func testExpandedFrameKeepsTheMinimumAndIsPerTool() {
        let prefs = ToolPanelPreferences(defaults: defaults)
        XCTAssertNil(prefs.expandedFrame(for: .notebook))
        prefs.setExpandedFrame(CGRect(x: 10, y: 20, width: 400, height: 300), for: .notebook)
        let saved = prefs.expandedFrame(for: .notebook)
        XCTAssertEqual(saved?.size, ToolPanelPreferences.minimumExpandedSize)
        XCTAssertEqual(saved?.origin, CGPoint(x: 10, y: 20))
        XCTAssertNil(prefs.expandedFrame(for: .learning))
    }

    func testExpandedFrameIsClampedToTheVisibleFrame() {
        let prefs = ToolPanelPreferences(defaults: defaults)
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        prefs.setExpandedFrame(CGRect(x: 1300, y: 700, width: 900, height: 700), for: .reader)
        let frame = prefs.expandedFrame(for: .reader, in: visible)
        XCTAssertTrue(visible.contains(frame), "\(frame)")
        XCTAssertEqual(frame.size, CGSize(width: 900, height: 700))

        let small = CGRect(x: 0, y: 0, width: 800, height: 600)
        let shrunk = prefs.expandedFrame(for: .reader, in: small)
        XCTAssertTrue(small.contains(shrunk), "a small screen shrinks the panel rather than overflowing")
    }

    func testDefaultExpandedFrameIsCentred() {
        let prefs = ToolPanelPreferences(defaults: defaults)
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let frame = prefs.expandedFrame(for: .conversation, in: visible)
        XCTAssertEqual(frame.midX, visible.midX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(frame.width, ToolPanelPreferences.minimumExpandedSize.width)
    }

    func testMenuBarPanelPreferenceDefaults() {
        let prefs = MenuBarPanelPreferences(defaults: defaults)
        XCTAssertFalse(prefs.pinned)
        XCTAssertTrue(prefs.openPanelHotkeyEnabled)
        XCTAssertTrue(prefs.mascotVisible)
        prefs.pinned = true
        XCTAssertTrue(MenuBarPanelPreferences(defaults: defaults).pinned)
    }

    func testTranscriptShowsOnlyTheLatestRows() {
        let rows = Array(0..<3_000)
        let visible = MenuBarPanelPreferences.visibleTranscript(rows)
        XCTAssertEqual(visible.count, MenuBarPanelPreferences.transcriptRowLimit)
        XCTAssertEqual(visible.last, 2_999)
    }
}
