import XCTest
@testable import TransTools

@MainActor
final class WritingSpellingTests: XCTestCase {
    func testFindsAMisspelledWordWithItsFirstGuess() throws {
        let text = "I will see you tomorow at the office."
        let found = SpellingChecker.check(text)
        let suggestion = try XCTUnwrap(found.first)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(suggestion.original, "tomorow")
        XCTAssertEqual(suggestion.replacement, "tomorrow")
        XCTAssertEqual(suggestion.kind, .spelling)
        XCTAssertEqual(suggestion.ruleId, "spelling")
        XCTAssertEqual(suggestion.source, .spellChecker)
        XCTAssertEqual((text as NSString).substring(with: suggestion.range), "tomorow")
        XCTAssertFalse(suggestion.explanation.isEmpty)
    }

    func testRepeatedMistakesAreEachFound() {
        let found = SpellingChecker.check("The recieve step and the second recieve step.")
        XCTAssertEqual(found.map(\.original), ["recieve", "recieve"])
        XCTAssertNotEqual(found[0].range, found[1].range)
    }

    func testCorrectTextLinksEmailsAndVietnameseAreNotFlagged() {
        XCTAssertTrue(SpellingChecker.check("Please send the report before Friday.").isEmpty)
        XCTAssertTrue(SpellingChecker.check("Open https://exmaple.com/qwrtz or mail nguyenvan@acmeqq.com today.").isEmpty)
        XCTAssertTrue(SpellingChecker.check("Gửi báo cáo trước thứ Sáu nhé.").isEmpty)
    }

    func testPersonalDictionaryWordsAreSkipped() {
        XCTAssertEqual(SpellingChecker.check("We recieve builds daily.").map(\.original), ["recieve"])
        XCTAssertTrue(SpellingChecker.check("We recieve builds daily.", dictionary: ["Recieve"]).isEmpty)
    }

    func testOnDeviceFilterKeepsOnlyClearErrors() {
        let text = "It's fine. There is many bugs in this module today."
        let issues = [
            RawWritingIssue(original: "It's", replacement: "It is", kind: "grammar", rule: nil, explanation: "x"),
            RawWritingIssue(original: "bugs", replacement: "issues", kind: "wordChoice", rule: nil, explanation: "x"),
            RawWritingIssue(original: "There is many bugs in this module today.", replacement: "Many bugs exist.", kind: "grammar", rule: nil, explanation: "x"),
            RawWritingIssue(original: "There is many", replacement: "There are many", kind: "grammar", rule: nil, explanation: "x"),
        ]
        XCTAssertEqual(OnDeviceWritingChecker.keepClearErrors(issues, in: text).map(\.original), ["There is many"])
        XCTAssertEqual(OnDeviceWritingChecker.expandingContractions("Let’s  go, I'm in"), "let us go, i am in")
        // Word choice: small edits stay, synonym swaps and insertions go.
        XCTAssertTrue(OnDeviceWritingChecker.isSmallEdit("datas", "data"))
        XCTAssertTrue(OnDeviceWritingChecker.isSmallEdit("to", "too"))
        XCTAssertTrue(OnDeviceWritingChecker.isSmallEdit("more better", "better"))
        XCTAssertFalse(OnDeviceWritingChecker.isSmallEdit("bugs", "issues"))
        XCTAssertFalse(OnDeviceWritingChecker.isSmallEdit("Let's sync up", "Let's meet up"))
        XCTAssertFalse(OnDeviceWritingChecker.isSmallEdit("Let me know", "Please let me know"))
    }
}
