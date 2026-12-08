import XCTest
import AppKit
import ImageIO
import PDFKit
@testable import MacTools
@testable import SharedCore

@MainActor
final class ScreenshotExportTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ScreenshotExportTests_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    /// 80×40 pixels of noise-free stripes (a Retina 40×20 point capture).
    private func makeImage() -> CGImage {
        let ctx = CGContext(data: nil, width: 80, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for x in stride(from: 0, to: 80, by: 8) {
            ctx.setFillColor((x / 8).isMultiple(of: 2) ? NSColor.systemTeal.cgColor : NSColor.systemOrange.cgColor)
            ctx.fill(CGRect(x: x, y: 0, width: 8, height: 40))
        }
        return ctx.makeImage()!
    }

    func testRasterFormatsEncodeTheirTypeAndRetinaDensity() throws {
        let image = makeImage()
        for format in [ScreenshotFormat.png, .jpeg, .heic] {
            let data = try XCTUnwrap(ScreenshotExporter.data(image, pointSize: CGSize(width: 40, height: 20), format: format), format.title)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            XCTAssertEqual(CGImageSourceGetType(source) as String?, format.type.identifier, format.title)
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            XCTAssertEqual(properties?[kCGImagePropertyPixelWidth] as? Int, 80)
            XCTAssertEqual((properties?[kCGImagePropertyDPIWidth] as? Double) ?? 0, 144, accuracy: 0.5,
                           "\(format.title) opens at its on-screen size")
        }
    }

    func testLowerQualityMakesSmallerJPEG() throws {
        let image = makeImage()
        let high = try XCTUnwrap(ScreenshotExporter.data(image, pointSize: CGSize(width: 40, height: 20), format: .jpeg, quality: 1))
        let low = try XCTUnwrap(ScreenshotExporter.data(image, pointSize: CGSize(width: 40, height: 20), format: .jpeg, quality: 0.3))
        XCTAssertLessThan(low.count, high.count)
    }

    func testPDFIsOnePageInPoints() throws {
        let data = try XCTUnwrap(ScreenshotExporter.data(makeImage(), pointSize: CGSize(width: 40, height: 20), format: .pdf))
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(document.pageCount, 1)
        XCTAssertEqual(document.page(at: 0)?.bounds(for: .mediaBox).size, CGSize(width: 40, height: 20))
    }

    func testQuickSaveNamesNeverOverwrite() throws {
        let first = ScreenshotExporter.uniqueURL(in: root, name: "Ảnh: báo cáo", format: .png)
        XCTAssertEqual(first.lastPathComponent, "Ảnh- báo cáo.png", "path separators are replaced")
        try Data().write(to: first)
        XCTAssertEqual(ScreenshotExporter.uniqueURL(in: root, name: "Ảnh: báo cáo", format: .png).lastPathComponent, "Ảnh- báo cáo 2.png")
        XCTAssertEqual(ScreenshotExporter.uniqueURL(in: root, name: "x", format: .jpeg).pathExtension, "jpg")
    }

    func testExportUsesTheLatestStagedEditsAndFormat() throws {
        let library = ScreenshotLibrary(store: ScreenshotStore(root: root.appendingPathComponent("store")), recognizesText: false)
        let item = try XCTUnwrap(library.add(makeImage(), pointSize: CGSize(width: 40, height: 20)))
        var edits = ScreenshotEdits()
        edits.look.outputScale = 0.5
        library.stage(item.id, edits: edits)

        let staged = try XCTUnwrap(library.item(item.id))
        XCTAssertEqual(library.renderedImage(staged)?.width, 40, "staged edits apply before the debounced save")
        let file = try XCTUnwrap(library.exportFile(staged, format: .jpeg))
        XCTAssertEqual(file.pathExtension, "jpg")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(file as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.jpeg")
    }
}
