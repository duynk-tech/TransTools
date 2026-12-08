import XCTest
@testable import TransTools

/// T071: every old dashboard tab has a panel; nothing opens a main window (FR-022a).
final class PanelDestinationTests: XCTestCase {
    func testLegacyTabsMapToPanels() {
        XCTAssertEqual(PanelDestination(legacyTab: 0), .meeting)
        XCTAssertEqual(PanelDestination(legacyTab: 1), .tool(.notebook, expanded: true))
        XCTAssertEqual(PanelDestination(legacyTab: 2), .tool(.translation, expanded: true))
        XCTAssertEqual(PanelDestination(legacyTab: 3), .tool(.learning, expanded: true))
        XCTAssertEqual(PanelDestination(legacyTab: 4), .settings(section: nil))
        XCTAssertEqual(PanelDestination(legacyTab: 5), .tool(.conversation, expanded: true))
        XCTAssertEqual(PanelDestination(legacyTab: 6), .tool(.reader, expanded: true))
    }

    func testSettingsKeepsTheRequestedSection() {
        XCTAssertEqual(PanelDestination(legacyTab: 4, settingsSection: 3), .settings(section: 3))
    }

    func testUnknownTabsOpenTheMeetingPanel() {
        for tab in [-1, 7, 99] {
            XCTAssertEqual(PanelDestination(legacyTab: tab), .meeting, "tab \(tab)")
        }
    }

    func testEveryDestinationIsAPanelOrTheSettingsWindow() {
        let surfaces = Set((-1...8).map { PanelDestination(legacyTab: $0).surface })
        XCTAssertEqual(surfaces, [.menuBarPanel, .toolPanel, .settingsWindow])
        XCTAssertEqual(Set(PanelDestination.Surface.allCases), [.menuBarPanel, .toolPanel, .settingsWindow],
                       "no main-window surface exists")
    }
}
