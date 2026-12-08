import XCTest
@testable import TransTools
@testable import SharedCore

@MainActor
final class CommandPaletteTests: XCTestCase {
    func testNormalizeFoldsVietnameseDiacriticsIncludingStrokeD() {
        XCTAssertEqual(CommandPaletteMatcher.normalize("Đọc văn bản & Cài đặt"), "doc van ban & cai dat")
        XCTAssertEqual(CommandPaletteMatcher.normalize("  Chụp & Dịch OCR  "), "chup & dich ocr")
    }

    func testFilterFindsVietnameseActionsWithoutTypingAccents() {
        let actions = CommandPaletteController.buildActions(
            isEcoMode: false,
            isOverlayVisible: false,
            isMascotVisible: true
        )

        let speechMatches = CommandPaletteMatcher.filter(actions: actions, query: "phat am")
        XCTAssertEqual(speechMatches.first?.id, "tab.learning")

        let ocrMatches = CommandPaletteMatcher.filter(actions: actions, query: "ocr")
        XCTAssertEqual(ocrMatches.first?.id, "ocr.screen")

        let ecoMatches = CommandPaletteMatcher.filter(actions: actions, query: "eco")
        XCTAssertEqual(ecoMatches.first?.id, "system.ecoMode")

        let aiSettingsMatches = CommandPaletteMatcher.filter(actions: actions, query: "airouter")
        XCTAssertTrue(aiSettingsMatches.contains(where: { $0.id == "tab.settingsAI" }))

        XCTAssertTrue(CommandPaletteMatcher.filter(actions: actions, query: "zzzzqqqq99").isEmpty)
        XCTAssertEqual(CommandPaletteMatcher.filter(actions: actions, query: "").count, actions.count)
    }

    func testBuildActionsReflectsToggleStates() {
        let onActions = CommandPaletteController.buildActions(
            isEcoMode: true,
            isOverlayVisible: true,
            isMascotVisible: true
        )
        XCTAssertEqual(onActions.first(where: { $0.id == "system.ecoMode" })?.title, "Tắt Chế độ Tiết kiệm (Eco Mode)")
        XCTAssertEqual(onActions.first(where: { $0.id == "util.mascot" })?.title, "Ẩn Trợ lý nổi")
        XCTAssertEqual(onActions.first(where: { $0.id == "util.overlay" })?.title, "Ẩn Phụ đề nổi")
    }
}
