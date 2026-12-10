import XCTest
@testable import TransTools

final class WritingTextSplitterTests: XCTestCase {
    func testChunkOffsetsMapBackToTheFullText() {
        let text = "First sentence here. Second one follows! And a third?"
        let chunks = WritingTextSplitter.chunks(text)
        XCTAssertFalse(chunks.isEmpty)
        for chunk in chunks {
            XCTAssertEqual((text as NSString).substring(with: NSRange(location: chunk.offset, length: (chunk.text as NSString).length)), chunk.text)
        }
    }

    func testVietnameseSentencesAreSkipped() {
        let text = "I has a question. Mình sẽ gửi báo cáo vào ngày mai nhé. She go home."
        let chunks = WritingTextSplitter.chunks(text)
        let joined = chunks.map(\.text).joined()
        XCTAssertTrue(joined.contains("I has a question."))
        XCTAssertTrue(joined.contains("She go home."))
        XCTAssertFalse(joined.contains("Mình"))
        XCTAssertEqual(chunks.count, 2, "a Vietnamese sentence between two English ones splits the chunk")
    }

    func testEnglishWithAVietnameseNameIsNotSkipped() {
        XCTAssertFalse(WritingTextSplitter.isVietnamese("Please send the report to Nguyễn tomorrow morning."))
        XCTAssertTrue(WritingTextSplitter.isVietnamese("Anh ơi, em gửi báo cáo rồi ạ."))
    }

    func testLongTextIsCutIntoChunksUnderTheLimit() {
        let sentence = "This is a fairly ordinary English sentence about the release plan. "
        let text = String(repeating: sentence, count: 90) // about 6,000 characters
        let chunks = WritingTextSplitter.chunks(text)
        XCTAssertGreaterThanOrEqual(chunks.count, 4)
        XCTAssertTrue(chunks.allSatisfy { ($0.text as NSString).length <= WritingTextSplitter.chunkLimit })
    }

    func testAnOverlongSentenceIsCutAtWordBoundaries() {
        let text = String(repeating: "word ", count: 500) // one 2,500-character "sentence"
        let chunks = WritingTextSplitter.chunks(text, limit: 1_000)
        XCTAssertTrue(chunks.allSatisfy { ($0.text as NSString).length <= 1_000 })
        XCTAssertTrue(chunks.dropLast().allSatisfy { $0.text.hasSuffix(" ") })
    }
}
