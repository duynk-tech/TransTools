import XCTest
@testable import TransTools
@testable import SharedCore

final class NotebookSubtitleExportTests: XCTestCase {
    func testBilingualSubtitlePreservesTextAndValidTiming() {
        let records = [CaptionRecord(id: UUID(), start: 1.25, end: 2.5, original: "Hello!", vietnamese: "Xin chào!"),
                       CaptionRecord(id: UUID(), start: 3, end: 3, original: "Goodbye.", vietnamese: "")]
        let result = NotebookSubtitleExport.content(captions: records, mode: 0)
        XCTAssertTrue(result.contains("1\n00:00:01,250 --> 00:00:02,500\nHello!\nXin chào!\n\n2\n"))
        XCTAssertTrue(result.contains("00:00:03,000 --> 00:00:03,100"))
    }
    func testTwoStreamExportPrefixesSpeakers() {
        var partner = CaptionRecord(id: UUID(), start: 0, end: 1, original: "Hello!", vietnamese: "Xin chào!")
        partner.streamRole = .partner
        var me = CaptionRecord(id: UUID(), start: 1, end: 2, original: "Chào anh.", vietnamese: "Hi.")
        me.streamRole = .me
        let result = NotebookSubtitleExport.content(captions: [partner, me], mode: 0)
        XCTAssertTrue(result.contains("Đối tác: Hello!\nXin chào!"))
        XCTAssertTrue(result.contains("Tôi: Chào anh.\nHi."))
        XCTAssertTrue(NotebookSubtitleExport.content(captions: [partner, me], mode: 2).contains("Tôi: Hi."))
    }
    func testSingleStreamExportKeepsTheOldFormat() {
        var partner = CaptionRecord(id: UUID(), start: 0, end: 1, original: "Hello!", vietnamese: "Xin chào!")
        partner.streamRole = .partner
        let result = NotebookSubtitleExport.content(captions: [partner], mode: 0)
        XCTAssertTrue(result.contains("\nHello!\nXin chào!"))
        XCTAssertFalse(result.contains("Đối tác"))
    }
    func testEchoSuspectedCaptionsAreNotExported() {
        var partner = CaptionRecord(id: UUID(), start: 0, end: 1, original: "Hello!", vietnamese: "Xin chào!")
        partner.streamRole = .partner
        var echo = CaptionRecord(id: UUID(), start: 0.5, end: 1, original: "hê lô", vietnamese: "")
        echo.streamRole = .me
        echo.echoSuspected = true
        let result = NotebookSubtitleExport.content(captions: [partner, echo], mode: 0)
        XCTAssertFalse(result.contains("hê lô"))
        XCTAssertFalse(result.contains("2\n"), "numbering skips the hidden row")
    }
    func testTranslationOnlyFallsBackWhenTranslationMissing() {
        let records = [CaptionRecord(id: UUID(), start: 0, end: 1, original: "Hello!", vietnamese: "Xin chào!"),
                       CaptionRecord(id: UUID(), start: 1, end: 2, original: "Goodbye.", vietnamese: "")]
        let result = NotebookSubtitleExport.content(captions: records, mode: 2)
        XCTAssertFalse(result.contains("Hello!"))
        XCTAssertTrue(result.contains("Xin chào!"))
        XCTAssertTrue(result.contains("Goodbye."))
    }
}
