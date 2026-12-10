import XCTest
@testable import TransTools

@MainActor
final class TranslationHistoryTests: XCTestCase {
    func testNewestFirstWithoutDuplicates() {
        let history = TranslationHistory(url: nil)
        history.record(source: "Hello", translation: "Xin chào", from: .english, to: .vietnamese, origin: .quick)
        history.record(source: "Thank you", translation: "Cảm ơn", from: .english, to: .vietnamese, origin: .ocr)
        history.record(source: "Hello", translation: "Chào bạn", from: .english, to: .vietnamese, origin: .selection)
        XCTAssertEqual(history.items.map(\.source), ["Hello", "Thank you"])
        XCTAssertEqual(history.items.first?.translation, "Chào bạn")
    }

    func testSkipsEmptyOrUntranslated() {
        let history = TranslationHistory(url: nil)
        history.record(source: "  ", translation: "x", from: .english, to: .vietnamese, origin: .quick)
        history.record(source: "API", translation: "API", from: .english, to: .vietnamese, origin: .quick)
        XCTAssertTrue(history.items.isEmpty)
    }

    func testKeepsAtMostTheLimit() {
        let history = TranslationHistory(url: nil)
        for i in 0..<(TranslationHistory.limit + 20) {
            history.record(source: "word \(i)", translation: "từ \(i)", from: .english, to: .vietnamese, origin: .quick)
        }
        XCTAssertEqual(history.items.count, TranslationHistory.limit)
        XCTAssertEqual(history.items.first?.source, "word \(TranslationHistory.limit + 19)")
    }

    func testSearchIgnoresCaseAndAccents() {
        let history = TranslationHistory(url: nil)
        history.record(source: "Quarterly report", translation: "Báo cáo quý", from: .english, to: .vietnamese, origin: .ocr)
        history.record(source: "Deadline", translation: "Hạn chót", from: .english, to: .vietnamese, origin: .quick)
        XCTAssertEqual(TranslationHistory.search(history.items, query: "bao cao").map(\.source), ["Quarterly report"])
        XCTAssertEqual(TranslationHistory.search(history.items, query: "HAN chot").map(\.source), ["Deadline"])
        XCTAssertEqual(TranslationHistory.search(history.items, query: "").count, 2)
        XCTAssertTrue(TranslationHistory.search(history.items, query: "zzz").isEmpty)
    }

    func testSavedHistoryIsReadBack() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())/history.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let history = TranslationHistory(url: url)
        history.record(source: "Hello", translation: "Xin chào", from: .english, to: .vietnamese, origin: .quick)
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertEqual(TranslationHistory(url: url).items.map(\.translation), ["Xin chào"])
    }
}
