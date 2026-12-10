import Foundation

/// Fixes the user accepted from the writing assistant, counted by (wrong → right). A mistake
/// made `notebookThreshold` times goes into the vocabulary notebook so the mascot quiz and the
/// flashcards bring it back. Kept locally; only the two short spans are stored, never the text.
@MainActor
final class WritingMistakeLog: ObservableObject {
    static let shared = WritingMistakeLog(defaults: .standard)
    static let defaultsKey = "WritingMistakeLog"
    static let notebookThreshold = 3
    static let limit = 300

    struct Entry: Codable, Equatable, Sendable {
        var original: String
        var replacement: String
        var kind: String
        var explanation: String
        var count: Int
        var lastSeen: Date
        var savedToNotebook = false

        var key: String { WritingMistakeLog.key(original, replacement) }
    }

    @Published private(set) var entries: [Entry] = []
    private let defaults: UserDefaults?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    nonisolated static func key(_ original: String, _ replacement: String) -> String {
        original.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() + "→"
            + replacement.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Only short word-level fixes are worth remembering: spelling, grammar and word choice of
    /// at most a few words, not rewrites of whole sentences or punctuation.
    nonisolated static func isMemorable(_ suggestion: Suggestion) -> Bool {
        guard [.spelling, .grammar, .wordChoice].contains(suggestion.kind) else { return false }
        let original = suggestion.original.trimmingCharacters(in: .whitespacesAndNewlines)
        let replacement = suggestion.replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.isEmpty, !replacement.isEmpty, original.lowercased() != replacement.lowercased() else { return false }
        return original.split(separator: " ").count <= 4 && replacement.split(separator: " ").count <= 4
            && original.count <= 40 && replacement.count <= 40
    }

    /// How many times this mistake was fixed before.
    func count(for suggestion: Suggestion) -> Int {
        let key = Self.key(suggestion.original, suggestion.replacement)
        return entries.first { $0.key == key }?.count ?? 0
    }

    /// Counts accepted fixes; returns the entries that just reached the notebook threshold.
    @discardableResult
    func record(_ suggestions: [Suggestion], now: Date = Date()) -> [Entry] {
        var reached: [Entry] = []
        for suggestion in suggestions where Self.isMemorable(suggestion) {
            let key = Self.key(suggestion.original, suggestion.replacement)
            if let index = entries.firstIndex(where: { $0.key == key }) {
                entries[index].count += 1
                entries[index].lastSeen = now
                if !suggestion.explanation.isEmpty { entries[index].explanation = suggestion.explanation }
                let entry = entries.remove(at: index)
                entries.insert(entry, at: 0)
            } else {
                entries.insert(Entry(original: suggestion.original.trimmingCharacters(in: .whitespacesAndNewlines),
                                     replacement: suggestion.replacement.trimmingCharacters(in: .whitespacesAndNewlines),
                                     kind: suggestion.kind.rawValue, explanation: suggestion.explanation,
                                     count: 1, lastSeen: now), at: 0)
            }
            if entries[0].count >= Self.notebookThreshold, !entries[0].savedToNotebook {
                entries[0].savedToNotebook = true
                reached.append(entries[0])
            }
        }
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
        save()
        return reached
    }

    /// The most frequent mistakes, for a summary.
    func top(_ n: Int = 10) -> [Entry] {
        Array(entries.sorted { $0.count != $1.count ? $0.count > $1.count : $0.lastSeen > $1.lastSeen }.prefix(n))
    }

    func clear() {
        entries = []
        save()
    }

    private func save() {
        guard let defaults, let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}

extension WritingMistakeLog.Entry {
    /// The notebook card: the right form as the word, the mistake as its meaning.
    var notebookMeaning: String {
        let note = explanation.isEmpty ? "" : " — \(explanation)"
        return "Hay viết nhầm: “\(original)”\(note)"
    }
}
