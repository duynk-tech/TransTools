import Foundation

/// Streamed practice replies: the spoken reply first, then a marker line and an optional
/// Vietnamese correction. Unlike the old JSON format the reply can be shown and spoken
/// while it is still being generated.
enum PracticeStreamFormat {
    static let marker = "###FEEDBACK"

    /// Reply visible so far, and the feedback once the marker has arrived. A marker that
    /// is only partly streamed ("#", "###FEED") is hidden from the reply.
    static func split(_ text: String) -> (reply: String, feedback: String?) {
        if let range = text.range(of: marker) {
            return (clean(text[..<range.lowerBound]), clean(text[range.upperBound...]))
        }
        var visible = Substring(text)
        for length in stride(from: min(marker.count - 1, text.count), through: 1, by: -1) where marker.hasPrefix(String(text.suffix(length))) {
            visible = text.dropLast(length)
            break
        }
        return (clean(visible), nil)
    }

    private static func clean(_ text: Substring) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func instructions(opening: Bool) -> String {
        """
        Write only the spoken reply first (1-3 short sentences ending with one natural follow-up question), as plain text.
        Then on a new line write exactly \(marker) and, after it, \(opening ? "nothing" : "only if the learner's last message has a real mistake: one short explanation written in Vietnamese (tiếng Việt) quoting the wrong words and the correction; otherwise nothing").
        Do not use JSON, quotes, labels or markdown.
        """
    }
}

/// Splits a growing reply into sentences so speech can start with the first one.
enum SentenceChunker {
    private static let terminators: Set<Character> = [".", "!", "?", "…", "。", "！", "？"]
    /// Sentences shorter than this are joined with the next one to avoid choppy speech.
    static let minimumLength = 12

    /// Complete sentences in `text` after the first `consumed` characters, and the new
    /// consumed count. With `final` the remainder is returned as the last sentence.
    static func take(_ text: String, consumed: Int, final: Bool) -> (sentences: [String], consumed: Int) {
        let characters = Array(text)
        var sentences: [String] = []
        var start = min(consumed, characters.count)
        var index = start
        while index < characters.count {
            let isEnd = terminators.contains(characters[index])
            let followedBySpace = index + 1 < characters.count && characters[index + 1].isWhitespace
            if isEnd && followedBySpace {
                let sentence = String(characters[start...index]).trimmingCharacters(in: .whitespacesAndNewlines)
                if sentence.count >= minimumLength {
                    sentences.append(sentence)
                    start = index + 1
                }
            }
            index += 1
        }
        if final {
            let rest = String(characters[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { sentences.append(rest) }
            start = characters.count
        }
        return (sentences, start)
    }
}

/// Detects the learner starting to talk over the AI's voice. Only meaningful with
/// headphones: through speakers the AI's own voice would trip it.
final class BargeInDetector: @unchecked Sendable {
    private let lock = NSLock()
    private var armed = false
    private var voiced: Double = 0
    private var lastVoice = Date.distantPast
    var threshold: Double = 0.035
    var required: Double = 0.35

    var isArmed: Bool { lock.lock(); defer { lock.unlock() }; return armed }

    func arm(_ value: Bool) {
        lock.lock(); armed = value; voiced = 0; lock.unlock()
    }

    /// Feeds one buffer's level; true once enough voiced audio has accumulated.
    func feed(rms: Double, duration: Double, at now: Date = Date()) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard armed else { return false }
        if rms >= threshold {
            // Gaps longer than half a second start the count again.
            if now.timeIntervalSince(lastVoice) > 0.5 { voiced = 0 }
            voiced += duration
            lastVoice = now
        }
        if voiced >= required {
            armed = false
            return true
        }
        return false
    }
}
