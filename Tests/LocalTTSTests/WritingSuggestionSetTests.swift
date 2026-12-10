import XCTest
@testable import TransTools

final class WritingSuggestionSetTests: XCTestCase {
    private let text = "She don't knows the answer. Their going too the meeting."

    private func suggestion(_ original: String, _ replacement: String, kind: SuggestionKind = .grammar) -> Suggestion {
        let range = (text as NSString).range(of: original)
        return Suggestion(range: range, original: original, replacement: replacement, kind: kind,
                          ruleId: "test", explanation: "", source: .ai)
    }

    private func makeSet() -> SuggestionSet {
        SuggestionSet(text: text, suggestions: [
            suggestion("too", "to"),
            suggestion("don't knows", "doesn't know"),
            suggestion("Their", "They're"),
        ])
    }

    func testSuggestionsAreSortedByPosition() {
        XCTAssertEqual(makeSet().suggestions.map(\.original), ["don't knows", "Their", "too"])
    }

    func testAcceptingOneKeepsTheOthersPointingAtTheOriginalText() {
        var set = makeSet()
        set.accept(set.suggestions[0].id)
        XCTAssertEqual(set.result, "She doesn't know the answer. Their going too the meeting.")
        for suggestion in set.suggestions {
            XCTAssertEqual((text as NSString).substring(with: suggestion.range), suggestion.original)
        }
        set.accept(set.suggestions[2].id)
        XCTAssertEqual(set.result, "She doesn't know the answer. Their going to the meeting.")
    }

    func testAcceptAllEqualsAcceptingEachInTurn() {
        var all = makeSet()
        all.acceptAll()
        var each = makeSet()
        for suggestion in each.suggestions { each.accept(suggestion.id) }
        XCTAssertEqual(all.result, each.result)
        XCTAssertEqual(all.result, "She doesn't know the answer. They're going to the meeting.")
        XCTAssertEqual(all.pendingCount, 0)
    }

    func testIgnoringChangesNothing() {
        var set = makeSet()
        set.ignore(set.suggestions[1].id)
        XCTAssertEqual(set.result, text)
        XCTAssertEqual(set.pendingCount, 2)
    }

    func testOverlappingAndMismatchedSuggestionsAreNotKept() {
        let overlap = Suggestion(range: (text as NSString).range(of: "knows the"), original: "knows the",
                                 replacement: "know the", kind: .grammar, ruleId: "x", explanation: "", source: .ai)
        let wrong = Suggestion(range: NSRange(location: 0, length: 3), original: "Her", replacement: "She",
                               kind: .grammar, ruleId: "x", explanation: "", source: .ai)
        var set = makeSet()
        set.merge([overlap, wrong])
        XCTAssertEqual(set.suggestions.count, 3)
    }

    func testIgnoreAllMatchingWord() {
        let doubled = "teh cat and teh dog"
        let ns = doubled as NSString
        let first = ns.range(of: "teh")
        let second = ns.range(of: "teh", range: NSRange(location: NSMaxRange(first), length: ns.length - NSMaxRange(first)))
        var set = SuggestionSet(text: doubled, suggestions: [first, second].map {
            Suggestion(range: $0, original: "teh", replacement: "the", kind: .spelling, ruleId: "spelling", explanation: "", source: .spellChecker)
        })
        set.ignoreAll(matching: "TEH")
        XCTAssertEqual(set.pendingCount, 0)
    }

    func testModelGrammarFixReplacesACoveredPendingSpellingSuggestion() {
        let text = "the server dont respond"
        let ns = text as NSString
        var set = SuggestionSet(text: text)
        set.merge([Suggestion(range: ns.range(of: "dont"), original: "dont", replacement: "don't", kind: .spelling,
                              ruleId: "spelling", explanation: "x", source: .spellChecker)])
        let grammar = Suggestion(range: ns.range(of: "dont respond"), original: "dont respond", replacement: "doesn't respond",
                                 kind: .grammar, ruleId: "subject-verb-agreement", explanation: "x", source: .onDeviceModel)
        set.merge([grammar])
        XCTAssertEqual(set.suggestions.map(\.replacement), ["doesn't respond"])

        // Not once the user has acted on the spelling suggestion.
        var accepted = SuggestionSet(text: text)
        accepted.merge([Suggestion(range: ns.range(of: "dont"), original: "dont", replacement: "don't", kind: .spelling,
                                   ruleId: "spelling", explanation: "x", source: .spellChecker)])
        accepted.accept(accepted.suggestions[0].id)
        accepted.merge([grammar])
        XCTAssertEqual(accepted.suggestions.map(\.replacement), ["don't"])
    }
}
