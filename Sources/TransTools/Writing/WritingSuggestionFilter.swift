import Foundation
import NaturalLanguage

/// Turns raw checker output into suggestions that are safe to show (research R5).
///
/// A suggestion is dropped when it cannot be found in the text, changes nothing, has an
/// unknown kind, touches a protected span (links, emails, mentions, tags, numbers, code,
/// identifiers, names), touches Vietnamese text, rewrites far more than its sentence,
/// overlaps a suggestion already kept, or hits a word in the personal dictionary.
enum WritingSuggestionFilter {
    static let maxExplanationLength = 240

    static func filter(_ issues: [RawWritingIssue], in text: String, source: SuggestionSource,
                       dictionary: Set<String> = [], keeping existing: [NSRange] = []) -> [Suggestion] {
        let ns = text as NSString
        let protected = protectedRanges(in: text)
        let vietnamese = vietnameseRanges(in: text)
        let sentences = WritingTextSplitter.sentenceRanges(in: text)
        let dictionary = Set(dictionary.map { $0.lowercased() })
        var kept: [Suggestion] = []
        var taken = existing
        var cursor = 0

        for issue in issues {
            guard let kind = SuggestionKind(rawValue: issue.kind) else { continue }
            let original = issue.original
            let replacement = issue.replacement.trimmingCharacters(in: .newlines)
            guard !original.trimmingCharacters(in: .whitespaces).isEmpty, replacement != original else { continue }
            if replacement.isEmpty && kind == .spelling { continue }

            guard let range = locate(original, in: ns, from: cursor, avoiding: taken) else { continue }
            if protected.contains(where: { NSIntersectionRange($0, range).length > 0 }) { continue }
            if vietnamese.contains(where: { NSIntersectionRange($0, range).length > 0 }) { continue }
            if containsVietnameseLetters(original) || containsVietnameseLetters(replacement) { continue }
            // An English fix never adds accented letters the original did not have ("please" → "vui lòng").
            if hasAccents(replacement) && !hasAccents(original) { continue }
            if words(in: original).contains(where: { dictionary.contains($0.lowercased()) }) { continue }

            let sentence = sentences.first { NSLocationInRange(range.location, $0) } ?? NSRange(location: 0, length: ns.length)
            if kind != .clarity {
                let change = abs((replacement as NSString).length - range.length)
                if Double(change) > max(12, 0.6 * Double(sentence.length)) { continue }
            }
            let explanation = clampExplanation(issue.explanation)
            let sentenceText = ns.substring(with: sentence)
            if explanationContradicts(explanation, sentence: sentenceText) { continue }

            let rule = (issue.rule?.trimmingCharacters(in: .whitespaces)).flatMap { $0.isEmpty ? nil : $0 }
                ?? (kind == .spelling ? "spelling" : "\(kind.rawValue)-other")
            kept.append(Suggestion(range: range, original: original, replacement: replacement, kind: kind,
                                   ruleId: rule, explanation: explanation, source: source))
            taken.append(range)
            cursor = NSMaxRange(range)
        }
        return kept
    }

    /// Finds `needle` at or after `cursor` (else anywhere) without overlapping taken ranges.
    private static func locate(_ needle: String, in text: NSString, from cursor: Int, avoiding taken: [NSRange]) -> NSRange? {
        for start in [cursor, 0] where start <= text.length {
            var searchStart = start
            while searchStart < text.length {
                let found = text.range(of: needle, options: [], range: NSRange(location: searchStart, length: text.length - searchStart))
                guard found.location != NSNotFound else { break }
                if !taken.contains(where: { NSIntersectionRange($0, found).length > 0 }) { return found }
                searchStart = found.location + 1
            }
        }
        return nil
    }

    // MARK: - Protected spans

    private static let protectedPatterns: [NSRegularExpression] = [
        (#"(?:https?://|www\.)[^\s<>"]+"#, true),                // links
        (#"[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#, true),     // emails
        (#"(?<![\w@])@[\w.\-]*\w"#, true),                       // @mentions
        (#"(?<![\w&])#[\w\-]+"#, true),                          // #tags
        (#"`[^`\n]+`"#, true),                                   // inline code
        (#"[+]?\b\w*\d[\w.,:/%\-]*"#, true),                     // numbers and words with digits
        (#"\b[a-z]+[A-Z]\w*\b"#, false),                         // camelCase (case-sensitive)
        (#"\b\w+_\w+\b"#, true),                                 // snake_case and CONSTANTS
        (#"\b[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)+(?:\(\))?"#, true),  // dotted names, file.ext, a.b()
        (#"\b[A-Za-z_]\w*\(\)"#, true),                          // calls
        (#"(?:~|\.{1,2})?/[\w.\-]+(?:/[\w.\-]*)+"#, true),       // paths
    ].map { try! NSRegularExpression(pattern: $0.0, options: $0.1 ? [.caseInsensitive] : []) }

    /// Spans no suggestion may touch (FR-005, SC-004).
    static func protectedRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        var ranges: [NSRange] = []
        for regex in protectedPatterns {
            ranges += regex.matches(in: text, range: whole).map(\.range)
        }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue
                                                  | NSTextCheckingResult.CheckingType.phoneNumber.rawValue) {
            ranges += detector.matches(in: text, range: whole).map(\.range)
        }
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
                             options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, range in
            if let tag, [.personalName, .placeName, .organizationName].contains(tag) {
                ranges.append(NSRange(range, in: text))
            }
            return true
        }
        return ranges.filter { $0.length > 0 }
    }

    // MARK: - Vietnamese

    private static let vietnameseLetters = CharacterSet(charactersIn:
        "ăâđêôơưĂÂĐÊÔƠƯ" +
        "ạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ" +
        "ẠẢẤẦẨẪẬẮẰẲẴẶẸẺẼẾỀỂỄỆỈỊỌỎỐỒỔỖỘỚỜỞỠỢỤỦỨỪỬỮỰỲỴỶỸ" +
        "ìíĩòóõùúũỳýềàáãèéÌÍĨÒÓÕÙÚŨỲÝÀÁÃÈÉ")
    private static let strictlyVietnamese = CharacterSet(charactersIn:
        "ăđơưĂĐƠƯạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ" +
        "ẠẢẤẦẨẪẬẮẰẲẴẶẸẺẼẾỀỂỄỆỈỊỌỎỐỒỔỖỘỚỜỞỠỢỤỦỨỪỬỮỰỲỴỶỸĩũĨŨ")

    /// True when the text has letters only Vietnamese uses (so "café" stays English).
    static func containsVietnameseLetters(_ text: String) -> Bool {
        text.unicodeScalars.contains { strictlyVietnamese.contains($0) }
    }

    private static func hasAccents(_ text: String) -> Bool {
        text.unicodeScalars.contains { vietnameseLetters.contains($0) }
    }

    /// Ranges of words written in Vietnamese, widened to the clause around them.
    static func vietnameseRanges(in text: String) -> [NSRange] {
        let ns = text as NSString
        var ranges: [NSRange] = []
        let clause = try! NSRegularExpression(pattern: #"[^,.;:!?\n]+"#)
        for match in clause.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let part = ns.substring(with: match.range)
            let tokens = words(in: part)
            let marked = tokens.filter { $0.unicodeScalars.contains { vietnameseLetters.contains($0) } }.count
            if containsVietnameseLetters(part) || (tokens.count > 0 && marked * 2 >= tokens.count && marked > 0) {
                ranges.append(match.range)
            }
        }
        return ranges
    }

    // MARK: - Explanations

    static func clampExplanation(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var sentences: [String] = []
        trimmed.enumerateSubstrings(in: trimmed.startIndex..<trimmed.endIndex, options: .bySentences) { sub, _, _, stop in
            if let sub { sentences.append(sub.trimmingCharacters(in: .whitespaces)) }
            if sentences.count == 2 { stop = true }
        }
        var result = sentences.isEmpty ? trimmed : sentences.joined(separator: " ")
        if result.count > maxExplanationLength {
            let cut = result.prefix(maxExplanationLength)
            if let end = cut.lastIndex(where: { ".!?".contains($0) }) {
                result = String(cut[...end])
            } else {
                result = String(cut).trimmingCharacters(in: .whitespaces) + "…"
            }
        }
        return result
    }

    /// Obvious mismatches between an explanation and the sentence (research R5).
    static func explanationContradicts(_ explanation: String, sentence: String) -> Bool {
        let lower = explanation.lowercased()
        let subject = words(in: sentence).first?.lowercased() ?? ""
        let thirdSingular: Set<String> = ["he", "she", "it"]
        if lower.contains("ngôi thứ nhất") && thirdSingular.contains(subject) { return true }
        if lower.contains("ngôi thứ ba") && ["i", "we", "you", "they"].contains(subject) { return true }
        return false
    }

    static func words(in text: String) -> [String] {
        text.split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "’") }.map(String.init)
    }
}
