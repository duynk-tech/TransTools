import XCTest
import AppKit
@testable import MacTools
@testable import SharedCore

@MainActor
final class ScreenshotLibraryTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ScreenshotLibraryTests_\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeImage(width: Int = 40, height: Int = 20) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor.systemTeal.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    func testBackgroundImportPersistsFullResolutionAndRejectsMissingSource() async throws {
        let source = root.appendingPathComponent("source.png")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try ScreenshotStore.write(makeImage(width: 1200, height: 800), to: source, type: .png)
        let library = ScreenshotLibrary(store: ScreenshotStore(root: root.appendingPathComponent("library")), recognizesText: false)
        let result = await library.importImageInBackground(at: source)
        let item = try XCTUnwrap(result)
        XCTAssertEqual(item.source, .imported)
        XCTAssertEqual(library.store.original(item.id)?.width, 1200)
        XCTAssertEqual(library.thumbnail(for: item.id)?.size.width, 520)
        let missing = await library.importImageInBackground(at: root.appendingPathComponent("missing.png"))
        XCTAssertNil(missing)
        XCTAssertEqual(library.items.count, 1)
        let dataItem = await library.importImageInBackground(data: try Data(contentsOf: source), title: "Ảnh từ Photos")
        XCTAssertEqual(dataItem?.title, "Ảnh từ Photos")
        XCTAssertEqual(dataItem?.source, .imported)
        let invalid = await library.importImageInBackground(data: Data([0, 1, 2]), title: "Hỏng")
        XCTAssertNil(invalid)
        XCTAssertEqual(library.items.count, 2)
    }

    func testCaptureIsStoredWithOriginalThumbnailAndPointSize() throws {
        let library = ScreenshotLibrary(store: ScreenshotStore(root: root), recognizesText: false)
        let item = try XCTUnwrap(library.add(makeImage(width: 80, height: 40), pointSize: CGSize(width: 40, height: 20)))
        XCTAssertEqual(item.dimensionText, "80×40")
        XCTAssertEqual(item.pointSize, CGSize(width: 40, height: 20))
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.store.originalURL(item.id).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.store.thumbnailURL(item.id).path))

        let reopened = ScreenshotLibrary(store: ScreenshotStore(root: root), recognizesText: false)
        reopened.reload()
        XCTAssertEqual(reopened.activeItems.map(\.id), [item.id])
        XCTAssertEqual(reopened.store.original(item.id)?.width, 80)
    }

    func testAnnotationsSurviveReopeningAndUseStableKeys() throws {
        let library = ScreenshotLibrary(store: ScreenshotStore(root: root), recognizesText: false)
        let item = try XCTUnwrap(library.add(makeImage(), pointSize: CGSize(width: 40, height: 20)))
        let arrow = AnnotationElement(tool: .arrow, startPoint: CGPoint(x: 1, y: 2), endPoint: CGPoint(x: 30, y: 15), text: "")
        let step = AnnotationElement(tool: .stepCounter, startPoint: .zero, endPoint: .zero, stepNumber: 3)
        library.saveEdits(item.id, edits: ScreenshotEdits(annotations: [arrow, step]))

        let reopened = ScreenshotLibrary(store: ScreenshotStore(root: root), recognizesText: false)
        reopened.reload()
        let saved = try XCTUnwrap(reopened.item(item.id))
        XCTAssertEqual(saved.edits.annotations, [arrow, step])
        XCTAssertTrue(saved.isEdited)

        // Tools are stored by key, not by their (translatable) display label.
        let json = try String(contentsOf: root.appendingPathComponent(item.id.uuidString).appendingPathComponent("item.json"), encoding: .utf8)
        XCTAssertTrue(json.contains("\"arrow\""))
        XCTAssertFalse(json.contains("Mũi tên"))
    }

    func testOlderItemWithoutEditsStillDecodes() throws {
        let json = """
        {"id":"\(UUID().uuidString)","title":"Cũ","pixelWidth":10,"pixelHeight":5}
        """
        let item = try JSONDecoder().decode(ScreenshotItem.self, from: Data(json.utf8))
        XCTAssertEqual(item.title, "Cũ")
        XCTAssertFalse(item.isEdited)
        XCTAssertEqual(item.pointSize, CGSize(width: 10, height: 5))
    }

    func testTrashUndoAndRestoreKeepFilesUntilEmptied() throws {
        let library = ScreenshotLibrary(store: ScreenshotStore(root: root), recognizesText: false)
        let a = try XCTUnwrap(library.add(makeImage(), pointSize: CGSize(width: 40, height: 20)))
        let b = try XCTUnwrap(library.add(makeImage(), pointSize: CGSize(width: 40, height: 20)))

        library.moveToTrash([a.id])
        XCTAssertEqual(library.activeItems.map(\.id), [b.id])
        XCTAssertEqual(library.trashedItems.map(\.id), [a.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.store.originalURL(a.id).path), "trash keeps the file")

        library.undoTrash()
        XCTAssertEqual(Set(library.activeItems.map(\.id)), [a.id, b.id])
        XCTAssertTrue(library.lastTrashed.isEmpty)
    }

    func testCleanupNeverPicksFavourites() throws {
        let library = ScreenshotLibrary(store: ScreenshotStore(root: root), recognizesText: false)
        var old = try XCTUnwrap(library.add(makeImage(), pointSize: CGSize(width: 40, height: 20)))
        var favourite = try XCTUnwrap(library.add(makeImage(), pointSize: CGSize(width: 40, height: 20)))
        let recent = try XCTUnwrap(library.add(makeImage(), pointSize: CGSize(width: 40, height: 20)))
        old.createdAt = Date().addingTimeInterval(-40 * 86_400)
        favourite.createdAt = old.createdAt
        favourite.isFavorite = true
        library.update(old)
        library.update(favourite)

        XCTAssertEqual(library.itemsOlder(thanDays: 30).map(\.id), [old.id])
        XCTAssertFalse(library.itemsOlder(thanDays: 30).contains { $0.id == recent.id })
    }

    func testSearchMatchesTitleAndRecognisedText() throws {
        let library = ScreenshotLibrary(store: ScreenshotStore(root: root), recognizesText: false)
        var invoice = try XCTUnwrap(library.add(makeImage(), pointSize: CGSize(width: 40, height: 20)))
        invoice.ocrText = "Hoá đơn tháng 10 · Total 120$"
        library.update(invoice)
        library.rename(invoice.id, to: "Thanh toán")

        library.searchText = "total"
        XCTAssertEqual(library.visibleItems.map(\.id), [invoice.id])
        library.searchText = "thanh"
        XCTAssertEqual(library.visibleItems.map(\.id), [invoice.id])
        library.searchText = "không có"
        XCTAssertTrue(library.visibleItems.isEmpty)
    }
}
