import Foundation
import NaturalLanguage

/// A piece of the checked text sent to a checker in one request, with its UTF-16 offset.
struct WritingTextChunk: Equatable, Sendable {
    let text: String
    let offset: Int
}

/// Splits text into sentences and checker-sized chunks, skipping Vietnamese sentences (research R8).
enum WritingTextSplitter {
    static let chunkLimit = 1_500

    /// Sentence ranges (UTF-16) covering the text, in order.
    static func sentenceRanges(in text: String) -> [NSRange] {
        guard !text.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex).map { NSRange($0, in: text) }
    }

    /// True for a sentence written in Vietnamese (English with a stray Vietnamese name is not).
    static func isVietnamese(_ sentence: String) -> Bool {
        if WritingSuggestionFilter.containsVietnameseLetters(sentence) {
            let words = WritingSuggestionFilter.words(in: sentence)
            let marked = words.filter { WritingSuggestionFilter.containsVietnameseLetters($0) }.count
            if marked * 3 >= max(words.count, 1) { return true }
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .vietnamese]
        recognizer.processString(sentence)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        return (hypotheses[.vietnamese] ?? 0) > 0.8
    }

    /// Consecutive non-Vietnamese sentences grouped into chunks of at most `limit` UTF-16 units.
    /// Each chunk is a contiguous slice of `text`; a sentence longer than the limit is cut at word
    /// boundaries.
    static func chunks(_ text: String, limit: Int = chunkLimit) -> [WritingTextChunk] {
        let ns = text as NSString
        var result: [WritingTextChunk] = []
        var current: NSRange?

        func flush() {
            if let range = current, range.length > 0 {
                result.append(WritingTextChunk(text: ns.substring(with: range), offset: range.location))
            }
            current = nil
        }

        for sentence in sentenceRanges(in: text) {
            let body = ns.substring(with: sentence)
            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            if isVietnamese(body) { flush(); continue }
            for piece in split(sentence, in: ns, limit: limit) {
                if let range = current, NSMaxRange(piece) - range.location <= limit {
                    current = NSRange(location: range.location, length: NSMaxRange(piece) - range.location)
                } else {
                    flush()
                    current = piece
                }
            }
        }
        flush()
        return result
    }

    /// Cuts one long range into pieces no longer than `limit`, at the last space before the limit.
    private static func split(_ range: NSRange, in ns: NSString, limit: Int) -> [NSRange] {
        guard range.length > limit else { return [range] }
        var pieces: [NSRange] = []
        var start = range.location
        let end = NSMaxRange(range)
        while end - start > limit {
            let window = NSRange(location: start, length: limit)
            let space = ns.range(of: " ", options: .backwards, range: window)
            let hard = ns.rangeOfComposedCharacterSequence(at: start + limit).location
            let cut = space.location != NSNotFound && space.location > start
                ? space.location + 1
                : (hard > start ? hard : start + limit)
            pieces.append(NSRange(location: start, length: cut - start))
            start = cut
        }
        pieces.append(NSRange(location: start, length: end - start))
        return pieces
    }
}
