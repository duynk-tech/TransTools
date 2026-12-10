import AppKit

/// The first, instant layer: spelling from the macOS spell checker, which works with no
/// network and no Apple Intelligence (research R1, User Story 2). It takes a few
/// milliseconds per sentence, so its results are shown before any model answers.
@MainActor
enum SpellingChecker {
    private static let tag = NSSpellChecker.uniqueSpellDocumentTag()

    /// Misspelled words with the checker's first guess, after the suggestion filter (links,
    /// emails, code, names and Vietnamese are never flagged; personal dictionary words skipped).
    static func check(_ text: String, dictionary: Set<String> = []) -> [Suggestion] {
        let checker = NSSpellChecker.shared
        let ns = text as NSString
        var issues: [RawWritingIssue] = []
        var offset = 0
        while offset < ns.length {
            let range = checker.checkSpelling(of: text, startingAt: offset, language: "en", wrap: false,
                                              inSpellDocumentWithTag: tag, wordCount: nil)
            guard range.location != NSNotFound, range.length > 0, range.location >= offset else { break }
            offset = NSMaxRange(range)
            let word = ns.substring(with: range)
            guard let guess = checker.guesses(forWordRange: range, in: text, language: "en", inSpellDocumentWithTag: tag)?.first,
                  guess != word else { continue }
            issues.append(RawWritingIssue(original: word, replacement: guess, kind: SuggestionKind.spelling.rawValue,
                                          rule: "spelling", explanation: "Sai chính tả, nên viết \"\(guess)\"."))
            if issues.count >= 200 { break }
        }
        return WritingSuggestionFilter.filter(issues, in: text, source: .spellChecker, dictionary: dictionary)
    }
}
