import XCTest
@testable import MacTools
@testable import SharedCore

@MainActor final class NoteEditorGeometryTests: XCTestCase {
    func testHeightTracksActualLinesWithoutExtraBlankParagraph() {
        let single = NoteEditorGeometry.height(text: "hello", width: 600, fontSize: 14)
        let multiple = NoteEditorGeometry.height(text: "hellokk\njkkhkj\njhkjhjk\njjjjjj", width: 600, fontSize: 14)
        XCTAssertLessThan(single, 32)
        XCTAssertLessThan(multiple, 90)
        XCTAssertGreaterThan(multiple, single * 2)
        XCTAssertGreaterThan(NoteEditorGeometry.height(text: "hello\n", width: 600, fontSize: 14), single)
        XCTAssertGreaterThan(NoteEditorGeometry.height(text: String(repeating: "Tiếng Việt nhiều dấu ", count: 20), width: 120, fontSize: 14), multiple)
    }
}
