import Foundation

/// Streams meeting read-aloud ("Đọc vào tai nghe") one finished sentence at a time.
///
/// Each time a caption's translation is shown, live or final, the planner returns the
/// translated sentences that are finished and not yet handed to speech. Reading starts after the
/// first sentence instead of after the whole caption is finalized, and a sentence is never read
/// twice when the caption later grows or is finalized.
struct LiveSpeechPlanner {
    /// Translated sentences already handed to speech, per caption.
    private var spoken: [UUID: Int] = [:]
    private var order: [UUID] = []
    private let memory = 400

    /// Sentences of `translation` that are ready to read now.
    ///
    /// - While the caption is live, only sentences whose source has finished are ready: all of
    ///   them when the source ends with a full stop, question or exclamation mark, otherwise all
    ///   but the last (its source is still being spoken). A one-word live sentence waits for the
    ///   final text, which may still change ("Okay." → "Okay, so…").
    /// - When `final` is true every sentence is ready.
    mutating func sentencesToSpeak(id: UUID, source: String, translation: String, final: Bool) -> [String] {
        let parts = Self.sentences(translation)
        guard !parts.isEmpty else { return [] }
        let ready: Int
        if final {
            ready = parts.count
        } else {
            let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
            let sourceFinished = trimmedSource.last.map { Self.terminators.contains($0) } ?? false
            ready = sourceFinished && SpeechTextReconciler.words(trimmedSource).count >= 2
                ? parts.count : parts.count - 1
        }
        let already = spoken[id] ?? 0
        guard ready > already else { return [] }
        remember(id, count: ready)
        return Array(parts[already..<ready])
    }

    mutating func reset() {
        spoken.removeAll()
        order.removeAll()
    }

    private mutating func remember(_ id: UUID, count: Int) {
        if spoken[id] == nil {
            order.append(id)
            if order.count > memory { spoken[order.removeFirst()] = nil }
        }
        spoken[id] = count
    }

    static let terminators: Set<Character> = [".", "!", "?", "…", "。", "！", "？"]

    /// Splits text after sentence-ending marks followed by a space or the end. Decimal points
    /// ("3.5") and marks inside words stay in their sentence.
    static func sentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            current.append(character)
            guard terminators.contains(character) else { continue }
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            if let next, terminators.contains(next) { continue } // "?!" or "..." stays together
            if next == nil || next!.isWhitespace || "。！？".contains(character) {
                let sentence = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !sentence.isEmpty { result.append(sentence) }
                current = ""
            }
        }
        let rest = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { result.append(rest) }
        return result
    }
}
