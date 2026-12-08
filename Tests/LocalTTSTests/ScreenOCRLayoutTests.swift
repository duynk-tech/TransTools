import CoreGraphics
import XCTest
@testable import TransTools
@testable import SharedCore

final class ScreenOCRLayoutTests: XCTestCase {
    func testAssembleLayoutOrdersLinesTopToBottomLeftToRightAndPreservesParagraphGaps() {
        // Vision coordinates: origin at bottom-left, y=1 is top.
        let boxes: [ScreenOCRService.OCRTextBox] = [
            // Same first row (top): "world" is on right, "Hello" is on left
            .init(text: "world", boundingBox: CGRect(x: 0.35, y: 0.85, width: 0.20, height: 0.04)),
            .init(text: "Hello", boundingBox: CGRect(x: 0.10, y: 0.852, width: 0.18, height: 0.04)),
            // Second row right below first row (small vertical gap -> single newline)
            .init(text: "Second line", boundingBox: CGRect(x: 0.10, y: 0.79, width: 0.30, height: 0.04)),
            // Third row much further down (vertical gap > medianHeight * 0.85 -> blank paragraph line)
            .init(text: "Paragraph two", boundingBox: CGRect(x: 0.10, y: 0.62, width: 0.32, height: 0.04)),
            // Whitespace noise should be ignored
            .init(text: "   \n ", boundingBox: CGRect(x: 0.10, y: 0.50, width: 0.10, height: 0.04))
        ]

        let assembled = ScreenOCRService.assembleLayoutText(from: boxes)
        XCTAssertEqual(assembled, "Hello world\nSecond line\n\nParagraph two")
    }

    func testAssembleLayoutEmptyBoxesReturnsEmptyString() {
        XCTAssertEqual(ScreenOCRService.assembleLayoutText(from: []), "")
        XCTAssertEqual(
            ScreenOCRService.assembleLayoutText(from: [.init(text: "  ", boundingBox: CGRect(x: 0, y: 0, width: 0.2, height: 0.1))]),
            ""
        )
    }

    func testDetectLanguageIdentifiesCommonScripts() {
        XCTAssertEqual(ScreenOCRService.detectLanguage("Xin chào, hôm nay cuộc họp bắt đầu lúc chín giờ."), .vietnamese)
        XCTAssertEqual(ScreenOCRService.detectLanguage("Let's review the deployment timeline for next quarter."), .english)
        XCTAssertEqual(ScreenOCRService.detectLanguage("本日の会議の議事録を共有いたします。"), .japanese)
        XCTAssertEqual(ScreenOCRService.detectLanguage("오늘 회의 일정을 확인해 주세요."), .korean)
    }
}
