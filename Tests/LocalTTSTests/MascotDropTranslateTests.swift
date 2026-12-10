import XCTest
@testable import TransTools

final class MascotDropTranslateTests: XCTestCase {
    func testDroppedFilesAreClassifiedByType() {
        XCTAssertEqual(MascotDropContent.classify(URL(fileURLWithPath: "/a/shot.PNG")), .image(URL(fileURLWithPath: "/a/shot.PNG")))
        XCTAssertEqual(MascotDropContent.classify(URL(fileURLWithPath: "/a/menu.jpeg")), .image(URL(fileURLWithPath: "/a/menu.jpeg")))
        XCTAssertEqual(MascotDropContent.classify(URL(fileURLWithPath: "/a/paper.pdf")), .pdf(URL(fileURLWithPath: "/a/paper.pdf")))
        XCTAssertEqual(MascotDropContent.classify(URL(fileURLWithPath: "/a/notes.txt")), .text(URL(fileURLWithPath: "/a/notes.txt")))
        XCTAssertNil(MascotDropContent.classify(URL(fileURLWithPath: "/a/song.mp3")))
        XCTAssertNil(MascotDropContent.classify(URL(fileURLWithPath: "/a/archive.zip")))
    }

    func testPDFTextLayerIsReadDirectly() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 300, height: 200)
        let consumer = CGDataConsumer(data: data as CFMutableData)!
        let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Hello from the PDF",
            attributes: [.font: NSFont.systemFont(ofSize: 18)]))
        context.textPosition = CGPoint(x: 20, y: 100)
        CTLineDraw(line, context)
        context.endPDFPage()
        context.closePDF()
        try (data as Data).write(to: url)
        XCTAssertTrue(MascotDropContent.pdfText(url).contains("Hello from the PDF"))
    }
}
