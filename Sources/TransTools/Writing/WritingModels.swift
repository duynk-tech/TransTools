import Foundation

/// What kind of mistake a suggestion fixes. Drives the underline colour and the card dot.
enum SuggestionKind: String, Codable, CaseIterable, Sendable {
    case spelling, grammar, punctuation, wordChoice, clarity

    var title: String {
        switch self {
        case .spelling: return "Chính tả"
        case .grammar: return "Ngữ pháp"
        case .punctuation: return "Dấu câu"
        case .wordChoice: return "Cách dùng từ"
        case .clarity: return "Độ rõ ràng"
        }
    }
}

/// Which checker produced a suggestion; shown as a small label on the card.
enum SuggestionSource: String, Codable, Sendable {
    case spellChecker, onDeviceModel, ai

    var label: String {
        switch self {
        case .spellChecker: return "Chính tả trên máy"
        case .onDeviceModel: return "Trên máy"
        case .ai: return "AI"
        }
    }
}

enum SuggestionStatus: String, Codable, Sendable {
    case pending, accepted, ignored
}

/// One fix for one span of the checked text. Ranges are UTF-16 offsets into that text.
struct Suggestion: Identifiable, Equatable, Sendable {
    let id: UUID
    var range: NSRange
    let original: String
    let replacement: String
    let kind: SuggestionKind
    let ruleId: String
    let explanation: String
    let source: SuggestionSource
    var status: SuggestionStatus

    init(id: UUID = UUID(), range: NSRange, original: String, replacement: String, kind: SuggestionKind,
         ruleId: String, explanation: String, source: SuggestionSource, status: SuggestionStatus = .pending) {
        self.id = id
        self.range = range
        self.original = original
        self.replacement = replacement
        self.kind = kind
        self.ruleId = ruleId
        self.explanation = explanation
        self.source = source
        self.status = status
    }
}

/// The checked text and its suggestions, sorted by position and never overlapping.
///
/// Accepted edits are applied from the last range to the first, so every other suggestion
/// keeps pointing at the original text (FR-003).
struct SuggestionSet: Equatable, Sendable {
    let text: String
    private(set) var suggestions: [Suggestion] = []

    init(text: String, suggestions: [Suggestion] = []) {
        self.text = text
        merge(suggestions)
    }

    /// Adds suggestions that fit the text and do not overlap any already kept; earlier ones win.
    /// Adds suggestions that do not overlap one already kept. One exception: a model's
    /// grammar fix replaces spell-checker suggestions it fully covers that are still pending
    /// ("dont respond → doesn't respond" beats "dont → don't").
    mutating func merge(_ more: [Suggestion]) {
        let ns = text as NSString
        for candidate in more {
            let range = candidate.range
            guard range.location >= 0, range.length > 0, NSMaxRange(range) <= ns.length,
                  ns.substring(with: range) == candidate.original else { continue }
            let overlapping = suggestions.indices.filter { NSIntersectionRange(suggestions[$0].range, range).length > 0 }
            if !overlapping.isEmpty {
                let upgrades = candidate.source != .spellChecker && candidate.kind != .spelling
                    && overlapping.allSatisfy {
                        suggestions[$0].source == .spellChecker && suggestions[$0].status == .pending
                            && NSIntersectionRange(suggestions[$0].range, range) == suggestions[$0].range
                    }
                guard upgrades else { continue }
                for index in overlapping.reversed() { suggestions.remove(at: index) }
            }
            suggestions.append(candidate)
        }
        suggestions.sort { $0.range.location < $1.range.location }
    }

    var pending: [Suggestion] { suggestions.filter { $0.status == .pending } }
    var pendingCount: Int { pending.count }
    var acceptedCount: Int { suggestions.filter { $0.status == .accepted }.count }

    mutating func accept(_ id: Suggestion.ID) { setStatus(.accepted, for: id) }
    mutating func ignore(_ id: Suggestion.ID) { setStatus(.ignored, for: id) }

    mutating func acceptAll() {
        for index in suggestions.indices where suggestions[index].status == .pending {
            suggestions[index].status = .accepted
        }
    }

    /// Ignores every pending suggestion whose original text matches `word`, case-insensitively.
    mutating func ignoreAll(matching word: String) {
        let key = word.lowercased()
        for index in suggestions.indices where suggestions[index].status == .pending
            && suggestions[index].original.lowercased() == key {
            suggestions[index].status = .ignored
        }
    }

    /// The text with every accepted suggestion applied.
    var result: String {
        let output = NSMutableString(string: text)
        for suggestion in suggestions.reversed() where suggestion.status == .accepted {
            output.replaceCharacters(in: suggestion.range, with: suggestion.replacement)
        }
        return output as String
    }

    private mutating func setStatus(_ status: SuggestionStatus, for id: Suggestion.ID) {
        guard let index = suggestions.firstIndex(where: { $0.id == id }) else { return }
        suggestions[index].status = status
    }
}

/// A mistake as a checker reported it, before it is located in the text and filtered.
struct RawWritingIssue: Equatable, Sendable {
    var original: String
    var replacement: String
    var kind: String
    var rule: String?
    var explanation: String
}
