import AppKit
import XCTest
@testable import TransTools
@testable import SharedCore

@MainActor
final class GlobalHotkeyClipboardTests: XCTestCase {
    private var isolatedDefaultsSuite: String!
    private var isolatedDefaults: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        isolatedDefaultsSuite = "GlobalHotkeyClipboardTests.\(UUID().uuidString)"
        isolatedDefaults = UserDefaults(suiteName: isolatedDefaultsSuite)!
    }

    override func tearDownWithError() throws {
        if let isolatedDefaultsSuite {
            UserDefaults.standard.removePersistentDomain(forName: isolatedDefaultsSuite)
        }
        try super.tearDownWithError()
    }

    func testPasteboardSnapshotPreservesMultiRepresentationRichItemsInMemory() {
        let htmlData = Data("<b>Important</b> quote".utf8)
        let customType = NSPasteboard.PasteboardType("com.transtools.test.custom-binary")
        let customBytes = Data([0xDE, 0xAD, 0xBE, 0xEF])

        let originalItem = NSPasteboardItem()
        originalItem.setString("Important quote", forType: .string)
        originalItem.setData(htmlData, forType: .html)
        originalItem.setData(customBytes, forType: customType)

        let snapshot = PasteboardSnapshot.capture(from: [originalItem])
        XCTAssertEqual(snapshot.items.count, 1)

        let rebuilt = snapshot.makePasteboardItems()
        XCTAssertEqual(rebuilt.count, 1)
        XCTAssertEqual(rebuilt[0].string(forType: .string), "Important quote")
        XCTAssertEqual(rebuilt[0].data(forType: .html), htmlData)
        XCTAssertEqual(rebuilt[0].data(forType: customType), customBytes)
    }

    func testPasteboardSnapshotLiveDaemonRoundTripWhenAvailable() throws {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }

        let htmlData = Data("<b>Live</b> quote".utf8)
        let customType = NSPasteboard.PasteboardType("com.transtools.test.live-binary")
        let customBytes = Data([0xCA, 0xFE, 0xBA, 0xBE])

        let originalItem = NSPasteboardItem()
        originalItem.setString("Live quote", forType: .string)
        originalItem.setData(htmlData, forType: .html)
        originalItem.setData(customBytes, forType: customType)

        guard pb.writeObjects([originalItem]) else {
            throw XCTSkip("pboard XPC daemon is unavailable in this sandbox")
        }

        let snapshot = PasteboardSnapshot.capture(from: pb)
        pb.clearContents()
        pb.setString("temporary-selected-word", forType: .string)
        XCTAssertEqual(pb.string(forType: .string), "temporary-selected-word")

        snapshot.restore(to: pb)
        XCTAssertEqual(pb.string(forType: .string), "Live quote")
        XCTAssertEqual(pb.data(forType: .html), htmlData)
        XCTAssertEqual(pb.data(forType: customType), customBytes)
    }

    func testEmptyPasteboardSnapshotProducesNoItems() {
        let snapshot = PasteboardSnapshot.capture(from: [NSPasteboardItem]())
        XCTAssertTrue(snapshot.items.isEmpty)
        XCTAssertTrue(snapshot.makePasteboardItems().isEmpty)
    }

    func testHotkeyTogglePersistenceDefaultsTrueAndTogglesCleanly() {
        for kind in GlobalHotkeyKind.allCases {
            XCTAssertTrue(GlobalHotkeyManager.isHotkeyEnabled(kind, in: isolatedDefaults))
        }
        GlobalHotkeyManager.setHotkeyEnabled(false, for: .ocr, in: isolatedDefaults)
        XCTAssertFalse(GlobalHotkeyManager.isHotkeyEnabled(.ocr, in: isolatedDefaults))
        XCTAssertTrue(GlobalHotkeyManager.isHotkeyEnabled(.translate, in: isolatedDefaults))

        GlobalHotkeyManager.setHotkeyEnabled(true, for: .ocr, in: isolatedDefaults)
        XCTAssertTrue(GlobalHotkeyManager.isHotkeyEnabled(.ocr, in: isolatedDefaults))
    }

    func testMultiLanguageDetectionChoosesAccurateSourceAndTargetPairs() {
        let vi = GlobalHotkeyManager.detectSourceAndTarget(for: "Hãy kiểm tra lại tiến độ dự án nhé", preferredTarget: .vietnamese)
        XCTAssertEqual(vi.source, .vietnamese)
        XCTAssertEqual(vi.target, .english)

        let en = GlobalHotkeyManager.detectSourceAndTarget(for: "Please deploy the release build", preferredTarget: .vietnamese)
        XCTAssertEqual(en.source, .english)
        XCTAssertEqual(en.target, .vietnamese)

        let ja = GlobalHotkeyManager.detectSourceAndTarget(for: "明日の会議は十時からです", preferredTarget: .vietnamese)
        XCTAssertEqual(ja.source, .japanese)
        XCTAssertEqual(ja.target, .vietnamese)

        let ko = GlobalHotkeyManager.detectSourceAndTarget(for: "프로젝트 일정을 다시 확인해 주세요", preferredTarget: .vietnamese)
        XCTAssertEqual(ko.source, .korean)
        XCTAssertEqual(ko.target, .vietnamese)
    }
}
