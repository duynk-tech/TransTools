import XCTest
@testable import TransTools

final class ScreenOCRTranslationChunkTests: XCTestCase {
    private typealias Chunk = ScreenOCRService.TranslationChunk

    private func rejoin(_ chunks: [Chunk]) -> String {
        chunks.map { $0.text + $0.separator }.joined()
    }

    func testSplitsAtSentenceEndsAndKeepsWrappedSentencesTogether() {
        let text = """
        Meeting notes are saved automatically and can be
        exported to Markdown.
        Share them with
        your team in one click!

        Settings > Screen Recording must be enabled.
        """
        let chunks = ScreenOCRService.translationChunks(text)
        XCTAssertEqual(chunks, [
            Chunk(text: "Meeting notes are saved automatically and can be\nexported to Markdown.", separator: "\n"),
            Chunk(text: "Share them with\nyour team in one click!", separator: "\n\n"),
            Chunk(text: "Settings > Screen Recording must be enabled.", separator: ""),
        ])
        XCTAssertEqual(rejoin(chunks), text)
    }

    func testParagraphWithoutFinalPunctuationEndsAtBlankLine() {
        let chunks = ScreenOCRService.translationChunks("Tiêu đề chương\n\nNội dung chính “được trích dẫn.”\nDòng cuối")
        XCTAssertEqual(chunks, [
            Chunk(text: "Tiêu đề chương", separator: "\n\n"),
            Chunk(text: "Nội dung chính “được trích dẫn.”", separator: "\n"),
            Chunk(text: "Dòng cuối", separator: ""),
        ])
    }

    func testLongListWithoutSentenceEndsIsCutAtLineBreaks() {
        let items = (1...40).map { "Menu item number \($0)" }
        let chunks = ScreenOCRService.translationChunks(items.joined(separator: "\n"), maxLength: 120)
        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertTrue(chunks.allSatisfy { $0.text.count <= 140 })
        XCTAssertEqual(rejoin(chunks), items.joined(separator: "\n"))
    }

    func testSingleLineAndEmptyText() {
        XCTAssertEqual(ScreenOCRService.translationChunks("  Hello world  \n"), [Chunk(text: "Hello world", separator: "")])
        XCTAssertEqual(ScreenOCRService.translationChunks("  \n "), [])
    }
}
