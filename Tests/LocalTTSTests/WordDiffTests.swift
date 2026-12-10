import XCTest
@testable import TransTools

final class WordDiffTests: XCTestCase {
    private func render(_ tokens: [DiffToken]) -> String {
        tokens.map { token in
            switch token.kind {
            case .same: return token.text
            case .removed: return "[-\(token.text)-]"
            case .inserted: return "{+\(token.text)+}"
            }
        }.joined(separator: " ")
    }

    func testIdenticalTextsAreOneSameToken() {
        let tokens = WordDiff.diff(from: "send me the report", to: "send me the report")
        XCTAssertEqual(tokens, [DiffToken(kind: .same, text: "send me the report")])
    }

    func testInsertion() {
        XCTAssertEqual(render(WordDiff.diff(from: "send the report", to: "please send the report")),
                       "{+please+} send the report")
    }

    func testDeletion() {
        XCTAssertEqual(render(WordDiff.diff(from: "send me the report now", to: "send me the report")),
                       "send me the report [-now-]")
    }

    func testReplacementInTheMiddleShowsRemovedBeforeInserted() {
        XCTAssertEqual(render(WordDiff.diff(from: "send me the report now", to: "send me the summary now")),
                       "send me the [-report-] {+summary+} now")
    }

    func testPunctuationStaysAttachedToItsWord() {
        XCTAssertEqual(WordDiff.words(in: "Hi, team. Thanks!"), ["Hi,", "team.", "Thanks!"])
        XCTAssertEqual(render(WordDiff.diff(from: "thanks team", to: "Thanks, team.")),
                       "[-thanks team-] {+Thanks, team.+}")
    }

    func testEmptySides() {
        XCTAssertEqual(WordDiff.diff(from: "", to: "hello there"), [DiffToken(kind: .inserted, text: "hello there")])
        XCTAssertEqual(WordDiff.diff(from: "hello", to: ""), [DiffToken(kind: .removed, text: "hello")])
        XCTAssertEqual(WordDiff.diff(from: "", to: ""), [])
    }
}
