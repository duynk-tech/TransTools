import XCTest
@testable import TransTools

final class WritingSuggestionFilterTests: XCTestCase {
    private func issue(_ original: String, _ replacement: String, kind: String = "grammar",
                       explanation: String = "Giải thích.") -> RawWritingIssue {
        RawWritingIssue(original: original, replacement: replacement, kind: kind, rule: nil, explanation: explanation)
    }

    private func kept(_ issues: [RawWritingIssue], in text: String, dictionary: Set<String> = []) -> [String] {
        WritingSuggestionFilter.filter(issues, in: text, source: .ai, dictionary: dictionary).map(\.original)
    }

    func testLocatesTheOriginalAndSetsTheRange() {
        let text = "She don't knows the answer."
        let result = WritingSuggestionFilter.filter([issue("don't knows", "doesn't know")], in: text, source: .ai)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].range, (text as NSString).range(of: "don't knows"))
        XCTAssertEqual(result[0].ruleId, "grammar-other")
    }

    func testFindsRepeatedWordsInOrder() {
        let text = "I has a cat and I has a dog."
        let result = WritingSuggestionFilter.filter([issue("has", "have"), issue("has", "have")], in: text, source: .ai)
        XCTAssertEqual(result.map(\.range.location), [2, 18])
    }

    func testDropsWhatCannotBeFoundOrChangesNothing() {
        let text = "This is a correct sentence."
        XCTAssertEqual(kept([issue("missing words", "x"), issue("correct", "correct")], in: text), [])
    }

    func testDropsUnknownKindsLikeNone() {
        // The on-device probe returned kind "none" for a correct sentence (research R1).
        let text = "This is a correct sentence."
        XCTAssertEqual(kept([issue("This is a correct sentence.", "", kind: "none")], in: text), [])
        XCTAssertEqual(kept([issue("correct", "right", kind: "style")], in: text), [])
    }

    func testEmptyReplacementIsAllowedExceptForSpelling() {
        let text = "Although it was late but we finished."
        XCTAssertEqual(kept([issue("but ", "")], in: text), ["but "])
        XCTAssertEqual(kept([issue("late", "", kind: "spelling")], in: text), [])
    }

    func testProtectedSpansAreNeverTouched() {
        let cases: [(String, String)] = [
            ("Please review https://github.com/acme/app/pull/42 today.", "https://github.com/acme/app/pull/42"),
            ("Email support@example.com before noon.", "support@example.com"),
            ("Ask @minh.tran to approve.", "@minh.tran"),
            ("The tag #release-notes has details.", "#release-notes"),
            ("The function `fetchUserData()` returns nil.", "fetchUserData"),
            ("Latency dropped to 85ms after the fix.", "85ms"),
            ("Use userId in the payload.", "userId"),
            ("Set MAX_RETRY_COUNT to three.", "MAX_RETRY_COUNT"),
            ("Edit config.yaml first.", "config.yaml"),
            ("Open ~/Library/Logs/app.log now.", "~/Library/Logs/app.log"),
        ]
        for (text, span) in cases {
            XCTAssertEqual(kept([issue(span, "changed")], in: text), [], text)
        }
    }

    func testOrdinaryWordsNextToProtectedSpansStayCheckable() {
        let text = "Please reviews https://example.com today."
        XCTAssertEqual(kept([issue("reviews", "review")], in: text), ["reviews"])
    }

    func testVietnameseTextIsNeverTouched() {
        let text = "Mình đã gửi file rồi, please checks it."
        XCTAssertEqual(kept([issue("file", "the file")], in: text), [])
        XCTAssertEqual(kept([issue("checks", "check")], in: text), ["checks"])
        XCTAssertEqual(kept([issue("please", "vui lòng")], in: "Hi, please check it."), [])
    }

    func testOversizedEditsAreDroppedExceptClarity() {
        let text = "It works."
        let long = "It works perfectly well in every single environment we have tested so far."
        XCTAssertEqual(kept([issue("It works.", long)], in: text), [])
        XCTAssertEqual(kept([issue("It works.", long, kind: "clarity")], in: text), ["It works."])
    }

    func testOverlappingSuggestionsKeepTheFirst() {
        let text = "She don't knows it."
        XCTAssertEqual(kept([issue("don't knows", "doesn't know"), issue("knows it", "know it")], in: text), ["don't knows"])
    }

    func testPersonalDictionaryWordsAreSkipped() {
        let text = "Run kubectl now."
        XCTAssertEqual(kept([issue("kubectl", "kubect", kind: "spelling")], in: text, dictionary: ["Kubectl"]), [])
    }

    func testExplanationContradictingTheSubjectIsDropped() {
        // Probe output: "ngôi thứ nhất" for a sentence whose subject is "She" (research R1).
        let text = "She don't knows the answer."
        let wrong = issue("don't knows", "doesn't know", explanation: "Dùng thì hiện tại đơn với chủ ngữ ngôi thứ nhất số ít.")
        XCTAssertEqual(kept([wrong], in: text), [])
    }

    func testProbeSuggestionInAgreeIsKeptOnlyWhenItMatchesTheText() {
        // "agree → in agree" is located but is a wrong fix the AI made; the filter cannot judge
        // meaning, so it relies on the checker prompt. It must at least map to real text.
        let text = "I am agree with you."
        let result = WritingSuggestionFilter.filter([issue("agree", "in agree", kind: "wordChoice")], in: text, source: .onDeviceModel)
        XCTAssertEqual(result.first?.range, (text as NSString).range(of: "agree"))
    }

    func testExplanationIsClampedToTwoSentencesAndTheLengthLimit() {
        let long = "Câu một. Câu hai. Câu ba."
        XCTAssertEqual(WritingSuggestionFilter.clampExplanation(long), "Câu một. Câu hai.")
        let huge = String(repeating: "a", count: 400)
        XCTAssertLessThanOrEqual(WritingSuggestionFilter.clampExplanation(huge).count, WritingSuggestionFilter.maxExplanationLength + 1)
    }
}
