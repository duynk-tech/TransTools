import XCTest
@testable import TransTools

@MainActor
final class WritingMistakeLogTests: XCTestCase {
    private func fix(_ original: String, _ replacement: String, _ kind: SuggestionKind = .spelling) -> Suggestion {
        Suggestion(range: NSRange(location: 0, length: original.utf16.count), original: original, replacement: replacement,
                   kind: kind, ruleId: "test", explanation: "", source: .spellChecker)
    }

    func testCountsTheSameMistakeIgnoringCase() {
        let log = WritingMistakeLog(defaults: nil)
        log.record([fix("recieve", "receive")])
        log.record([fix("Recieve", "Receive")])
        XCTAssertEqual(log.entries.count, 1)
        XCTAssertEqual(log.count(for: fix("recieve", "receive")), 2)
    }

    func testReachesTheNotebookOnceAtTheThreshold() {
        let log = WritingMistakeLog(defaults: nil)
        var reached: [WritingMistakeLog.Entry] = []
        for _ in 0..<(WritingMistakeLog.notebookThreshold + 2) { reached += log.record([fix("its", "it's", .grammar)]) }
        XCTAssertEqual(reached.map(\.replacement), ["it's"])
        XCTAssertTrue(reached[0].notebookMeaning.contains("its"))
    }

    func testSkipsPunctuationAndLongRewrites() {
        XCTAssertFalse(WritingMistakeLog.isMemorable(fix("a,", "a.", .punctuation)))
        XCTAssertFalse(WritingMistakeLog.isMemorable(fix("this is a very long sentence here", "a better sentence", .clarity)))
        XCTAssertFalse(WritingMistakeLog.isMemorable(fix("one two three four five", "one", .grammar)))
        XCTAssertTrue(WritingMistakeLog.isMemorable(fix("definately", "definitely")))
    }

    func testSavedLogIsReadBack() {
        let suite = "WritingMistakeLogTests-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        WritingMistakeLog(defaults: defaults).record([fix("teh", "the")])
        XCTAssertEqual(WritingMistakeLog(defaults: defaults).entries.first?.replacement, "the")
    }
}
