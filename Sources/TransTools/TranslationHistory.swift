import Foundation

/// Every finished translation from Dịch nhanh, Chụp & Dịch and the selection popover, kept
/// on disk so it can be found again from the Command Palette. Only text the user already
/// translated is stored, locally, newest first, at most `limit` entries.
@MainActor
final class TranslationHistory: ObservableObject {
    static let shared = TranslationHistory(url: TranslationHistory.defaultURL)
    static let limit = 500

    enum Origin: String, Codable, Sendable {
        case quick, ocr, selection

        var title: String {
            switch self {
            case .quick: return "Dịch nhanh"
            case .ocr: return "Chụp & Dịch"
            case .selection: return "Dịch chữ chọn"
            }
        }

        var symbol: String {
            switch self {
            case .quick: return "bolt.fill"
            case .ocr: return "text.viewfinder"
            case .selection: return "character.bubble.fill"
            }
        }
    }

    struct Item: Codable, Identifiable, Equatable, Sendable {
        var id = UUID()
        var date: Date
        var source: String
        var translation: String
        var from: String
        var to: String
        var origin: Origin
    }

    @Published private(set) var items: [Item] = []
    private let url: URL?
    private var saveTask: Task<Void, Never>?

    nonisolated static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("TransTools/translation-history.json")
    }

    init(url: URL?) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([Item].self, from: data) {
            items = saved
        }
    }

    /// Adds a translation at the top. Empty text is skipped; the same source translated again
    /// moves to the top instead of appearing twice.
    func record(source: String, translation: String, from: AppLanguage, to: AppLanguage,
                origin: Origin, date: Date = Date()) {
        let source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let translation = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, !translation.isEmpty, source != translation else { return }
        items.removeAll { $0.source == source && $0.to == to.rawValue }
        items.insert(Item(date: date, source: String(source.prefix(4_000)), translation: String(translation.prefix(4_000)),
                          from: from.rawValue, to: to.rawValue, origin: origin), at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        scheduleSave()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        scheduleSave()
    }

    func clear() {
        items = []
        scheduleSave()
    }

    /// Entries whose source or translation contain every word of `query`, ignoring case and
    /// accents; the newest `limit` when the query is empty.
    nonisolated static func search(_ items: [Item], query: String, limit: Int = 8) -> [Item] {
        let words = fold(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return Array(items.prefix(limit)) }
        return Array(items.lazy.filter { item in
            let haystack = fold(item.source + " " + item.translation)
            return words.allSatisfy { haystack.contains($0) }
        }.prefix(limit))
    }

    nonisolated static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "d")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
    }

    private func scheduleSave() {
        guard let url else { return }
        saveTask?.cancel()
        let snapshot = items
        saveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: url, options: .atomic) }
        }
    }
}
