import Foundation

/// One run of words in a rewrite diff (data-model.md `RewriteResult.diff`).
struct DiffToken: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case same, removed, inserted }
    var kind: Kind
    /// Space-joined words of this run.
    var text: String
}

/// Word-level diff between the original and a rewrite. Words are split on whitespace, so
/// punctuation stays attached to its word ("report." is one word).
enum WordDiff {
    static func words(in text: String) -> [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    static func diff(from old: String, to new: String) -> [DiffToken] {
        let before = words(in: old), after = words(in: new)
        let changes = after.difference(from: before)
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in changes {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }

        var tokens: [DiffToken] = []
        func append(_ kind: DiffToken.Kind, _ word: String) {
            if let last = tokens.last, last.kind == kind {
                tokens[tokens.count - 1].text += " " + word
            } else {
                tokens.append(DiffToken(kind: kind, text: word))
            }
        }
        var i = 0, j = 0
        while i < before.count || j < after.count {
            if i < before.count, removed.contains(i) {
                append(.removed, before[i]); i += 1
            } else if j < after.count, inserted.contains(j) {
                append(.inserted, after[j]); j += 1
            } else if i < before.count, j < after.count {
                append(.same, after[j]); i += 1; j += 1
            } else if j < after.count {
                append(.inserted, after[j]); j += 1
            } else {
                append(.removed, before[i]); i += 1
            }
        }
        return tokens
    }
}
