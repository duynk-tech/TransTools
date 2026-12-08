import XCTest
@testable import TransTools

/// "Sao chép" in the Meeting panel copies the same bilingual rows the text export writes.
final class TranscriptCopyTests: XCTestCase {
    func testCopiedTranscriptHasOriginalAndTranslation() {
        var first = Caption(id: UUID(), start: 1, end: 3, original: "Can you share your screen?")
        first.vietnamese = "Bạn chia sẻ màn hình được không?"
        let text = MeetingModel.transcriptText([first])
        XCTAssertTrue(text.contains("[00:00:01,000]"))
        XCTAssertTrue(text.contains("Can you share your screen?\nBạn chia sẻ màn hình được không?"))
    }

    func testNoCaptionsCopiesNothing() {
        XCTAssertEqual(MeetingModel.transcriptText([]), "")
    }
}
