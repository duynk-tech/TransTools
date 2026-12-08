import Foundation

/// One glossary term (data-model.md `GlossaryEntry`, contracts/glossary.md).
struct GlossaryEntry: Codable, Identifiable, Equatable, Sendable {
    enum Rendering: Equatable, Sendable {
        /// Keep the term exactly as written.
        case keep
        /// Show this text in the translation.
        case translate(String)
    }

    enum Scope: String, Codable, CaseIterable, Sendable {
        case both, partner, me

        var title: String {
            switch self {
            case .both: return "Cả hai"
            case .partner: return MeetingStreamRole.partner.label
            case .me: return MeetingStreamRole.me.label
            }
        }

        func includes(_ role: MeetingStreamRole?) -> Bool {
            guard let role else { return true }
            switch self {
            case .both: return true
            case .partner: return role == .partner
            case .me: return role == .me
            }
        }
    }

    enum Problem: Equatable {
        case emptyTerm
        case duplicateTerm
        case emptyTranslation
    }

    var id = UUID()
    var sourceTerm: String
    var rendering: Rendering = .keep
    var appliesTo: Scope = .both
    var enabled = true

    var trimmedTerm: String { sourceTerm.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What the term becomes in a translation.
    var output: String {
        switch rendering {
        case .keep: return trimmedTerm
        case .translate(let text): return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// The line in the legacy text format.
    var legacyLine: String {
        switch rendering {
        case .keep: return trimmedTerm
        case .translate: return "\(trimmedTerm) = \(output)"
        }
    }
}

// JSON shape from contracts/glossary.md: {"keep": {}} or {"translate": "text"}.
extension GlossaryEntry.Rendering: Codable {
    private enum CodingKeys: String, CodingKey { case keep, translate }
    private struct Empty: Codable {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try container.decodeIfPresent(String.self, forKey: .translate) {
            self = .translate(text)
        } else {
            self = .keep
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .keep: try container.encode(Empty(), forKey: .keep)
        case .translate(let text): try container.encode(text, forKey: .translate)
        }
    }
}

/// The meeting glossary: storage, migration, validation and how it is applied (FR-023, FR-024).
struct MeetingGlossary: Equatable, Sendable {
    static let key = "TransTools_MeetingGlossaryEntries"
    static let legacyKey = "TransTools_MeetingGlossary"
    static let maximumRecognitionHints = 100

    var entries: [GlossaryEntry] = []

    // MARK: Storage

    /// Reads the structured list; on first use converts the legacy text, which is kept.
    static func load(from defaults: UserDefaults = .standard) -> MeetingGlossary {
        if let data = defaults.data(forKey: key),
           let entries = try? JSONDecoder().decode([GlossaryEntry].self, from: data) {
            return MeetingGlossary(entries: entries)
        }
        let migrated = MeetingGlossary(entries: parseLegacy(defaults.string(forKey: legacyKey) ?? ""))
        if let data = try? JSONEncoder().encode(migrated.entries) { defaults.set(data, forKey: key) }
        return migrated
    }

    /// Saves the list and writes the legacy text back so AI prompts and older releases keep working.
    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: Self.key) }
        defaults.set(legacyText(), forKey: Self.legacyKey)
    }

    /// Legacy lines: `term = translation`, a bare `term` to keep it, `→` also accepted. Splits at
    /// the first separator, so the translation may contain `=`. Blank lines and `#` comments are skipped.
    static func parseLegacy(_ text: String) -> [GlossaryEntry] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            guard let range = line.range(of: "=") ?? line.range(of: "→") else {
                return GlossaryEntry(sourceTerm: line)
            }
            let term = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let meaning = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !term.isEmpty else { return nil }
            return GlossaryEntry(sourceTerm: term, rendering: meaning.isEmpty ? .keep : .translate(meaning))
        }
    }

    /// Enabled entries as legacy text, for AI prompts (`AITranslator.glossaryRules`).
    func legacyText(for role: MeetingStreamRole? = nil) -> String {
        active(for: role).map(\.legacyLine).joined(separator: "\n")
    }

    // MARK: Validation

    func problems(of entry: GlossaryEntry) -> [GlossaryEntry.Problem] {
        var problems: [GlossaryEntry.Problem] = []
        let term = entry.trimmedTerm
        if term.isEmpty { problems.append(.emptyTerm) }
        if !term.isEmpty, entries.contains(where: {
            $0.id != entry.id && $0.appliesTo == entry.appliesTo && $0.trimmedTerm.caseInsensitiveCompare(term) == .orderedSame
        }) {
            problems.append(.duplicateTerm)
        }
        if case .translate(let text) = entry.rendering, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append(.emptyTranslation)
        }
        return problems
    }

    var isValid: Bool { entries.allSatisfy { problems(of: $0).isEmpty } }

    /// Entries used for a stream: enabled, valid, in scope. Longest first so longer phrases win.
    func active(for role: MeetingStreamRole?) -> [GlossaryEntry] {
        entries.filter { $0.enabled && $0.appliesTo.includes(role) && problems(of: $0).isEmpty }
    }

    // MARK: Recognition (contracts/glossary.md "Nhận diện")

    func contextualStrings(for role: MeetingStreamRole) -> [String] {
        var seen = Set<String>()
        return active(for: role).map(\.trimmedTerm)
            .filter { seen.insert($0.lowercased()).inserted }
            .prefix(Self.maximumRecognitionHints).map { $0 }
    }

    // MARK: Matching

    /// Matches a term ignoring case and the spaces or punctuation between its words.
    static func pattern(for term: String) -> NSRegularExpression? {
        let words = term.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !words.isEmpty else { return nil }
        let body = words.joined(separator: "[\\s\\p{P}]*")
        return try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])\(body)(?![\\p{L}\\p{N}])", options: [.caseInsensitive])
    }

    private func matchingEntries(for role: MeetingStreamRole?) -> [(GlossaryEntry, NSRegularExpression)] {
        active(for: role)
            .sorted { $0.trimmedTerm.count > $1.trimmedTerm.count }
            .compactMap { entry in Self.pattern(for: entry.trimmedTerm).map { (entry, $0) } }
    }

    /// Shows matched terms in the glossary spelling ("techcraft" → "Techcraft").
    func normalizingSpelling(_ text: String, role: MeetingStreamRole?) -> String {
        var result = text
        for (entry, regex) in matchingEntries(for: role) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range,
                                                    withTemplate: NSRegularExpression.escapedTemplate(for: entry.trimmedTerm))
        }
        return result
    }

    // MARK: Apple translation (contracts/glossary.md "Dịch bằng Apple")

    struct Protected: Equatable, Sendable {
        let text: String
        /// Placeholder → text that replaces it after translation.
        let replacements: [String: String]
        var isEmpty: Bool { replacements.isEmpty }
    }

    /// Placeholder for the n-th protected term; a made-up capitalised word translators leave alone.
    static func token(_ index: Int) -> String { "Zqx\(index)q" }

    /// Replaces matched terms with placeholders before translation.
    func protect(_ text: String, role: MeetingStreamRole?) -> Protected {
        var result = text
        var replacements: [String: String] = [:]
        for (entry, regex) in matchingEntries(for: role) {
            let range = NSRange(result.startIndex..., in: result)
            guard regex.firstMatch(in: result, range: range) != nil else { continue }
            let token = Self.token(replacements.count)
            replacements[token] = entry.output
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: token)
        }
        return Protected(text: result, replacements: replacements)
    }

    /// Puts the renderings back. nil when the translator dropped or changed a placeholder: the
    /// caller then uses a plain translation instead.
    static func restore(_ translated: String, _ protected: Protected) -> String? {
        var result = translated
        for (token, replacement) in protected.replacements {
            guard let range = result.range(of: token, options: .caseInsensitive) else { return nil }
            result.replaceSubrange(range, with: replacement)
            if result.range(of: token, options: .caseInsensitive) != nil {
                result = result.replacingOccurrences(of: token, with: replacement, options: .caseInsensitive)
            }
        }
        return result
    }
}
