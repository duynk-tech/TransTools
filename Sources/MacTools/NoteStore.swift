import SharedCore
import Foundation

/// Where notes, their history and the notes trash live. Tests point it at a temporary folder.
struct NoteStorageLocation {
    let folder: URL

    /// The user's notes folder; under XCTest a throwaway folder, so tests can never
    /// overwrite real notes through the shared MacUtilitiesManager.
    static var standard: NoteStorageLocation {
        if AppDataGuard.isRunningTests {
            return NoteStorageLocation(folder: FileManager.default.temporaryDirectory
                .appendingPathComponent("TransToolsTestNotes-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true))
        }
        return NoteStorageLocation(folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TransTools/Notes", isDirectory: true))
    }

    var notesURL: URL { folder.appendingPathComponent("notes.json") }
    var historyFolder: URL { folder.appendingPathComponent("history", isDirectory: true) }
    var trashURL: URL { folder.appendingPathComponent("trash.json") }
    var archiveURL: URL { folder.appendingPathComponent("archive.json") }
}

enum AppDataGuard {
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil
}

/// Notes as a JSON file written atomically, keeping the previous good copy as `.backup`
/// (the same safety SessionStore gives meeting notebooks).
struct NoteStore {
    let location: NoteStorageLocation

    private var backupURL: URL { location.notesURL.appendingPathExtension("backup") }

    /// Notes from disk; falls back to the backup when the main file is unreadable.
    func load() -> [StickyNoteItem]? {
        if let notes = Self.decode(location.notesURL) { return notes }
        return Self.decode(backupURL)
    }

    func save(_ notes: [StickyNoteItem]) throws {
        try FileManager.default.createDirectory(at: location.folder, withIntermediateDirectories: true)
        let data = try JSONEncoder.notes.encode(notes)
        // Keep the last copy that still reads back as the backup before replacing it.
        if Self.decode(location.notesURL) != nil {
            try? FileManager.default.removeItem(at: backupURL)
            try? FileManager.default.copyItem(at: location.notesURL, to: backupURL)
        }
        try data.write(to: location.notesURL, options: .atomic)
    }

    static func decode(_ url: URL) -> [StickyNoteItem]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder.notes.decode([StickyNoteItem].self, from: data)
    }
}

/// One saved version of a note.
struct NoteRevision: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var title: String
    var content: String
    var checklist: [QuickChecklistItem]

    init(of note: StickyNoteItem, date: Date = Date()) {
        self.date = date
        title = note.title
        content = note.content
        checklist = note.checklist
    }

    func sameText(as note: StickyNoteItem) -> Bool {
        title == note.title && content == note.content && checklist == note.checklist
    }
}

/// Version history per note: at most 50 versions and none older than 30 days.
struct NoteHistoryStore {
    static let maxRevisions = 50
    static let maxAge: TimeInterval = 30 * 86_400

    let location: NoteStorageLocation

    private func url(_ id: UUID) -> URL { location.historyFolder.appendingPathComponent("\(id.uuidString).json") }

    /// Newest first.
    func revisions(of id: UUID, now: Date = Date()) -> [NoteRevision] {
        guard let data = try? Data(contentsOf: url(id)),
              let revisions = try? JSONDecoder.notes.decode([NoteRevision].self, from: data) else { return [] }
        return Self.pruned(revisions, now: now)
    }

    /// Saves the note as a new version unless it equals the latest one. Returns whether it did.
    @discardableResult
    func record(_ note: StickyNoteItem, now: Date = Date()) -> Bool {
        var list = revisions(of: note.id, now: now)
        if let latest = list.first, latest.sameText(as: note) { return false }
        if list.isEmpty, note.content.isEmpty, note.checklist.isEmpty { return false }
        list.insert(NoteRevision(of: note, date: now), at: 0)
        write(Self.pruned(list, now: now), for: note.id)
        return true
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: url(id))
    }

    private func write(_ revisions: [NoteRevision], for id: UUID) {
        try? FileManager.default.createDirectory(at: location.historyFolder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder.notes.encode(revisions) { try? data.write(to: url(id), options: .atomic) }
    }

    static func pruned(_ revisions: [NoteRevision], now: Date = Date()) -> [NoteRevision] {
        Array(revisions.filter { now.timeIntervalSince($0.date) <= maxAge }.prefix(maxRevisions))
    }
}

/// A deleted note, kept 30 days so it can be put back.
struct DeletedNote: Codable, Identifiable, Equatable {
    var note: StickyNoteItem
    var deletedAt = Date()
    var id: UUID { note.id }
}

struct NoteTrashStore {
    static let maxAge: TimeInterval = 30 * 86_400
    let location: NoteStorageLocation

    func load(now: Date = Date()) -> [DeletedNote] {
        guard let data = try? Data(contentsOf: location.trashURL),
              let items = try? JSONDecoder.notes.decode([DeletedNote].self, from: data) else { return [] }
        return items.filter { now.timeIntervalSince($0.deletedAt) <= Self.maxAge }
    }

    @discardableResult func save(_ items: [DeletedNote]) -> Bool {
        do {
            try FileManager.default.createDirectory(at: location.folder, withIntermediateDirectories: true)
            try JSONEncoder.notes.encode(items).write(to: location.trashURL, options: .atomic)
            return true
        } catch { return false }
    }
}

/// Archived notes: off the dock, kept until the user brings them back or deletes them.
struct NoteArchiveStore {
    let location: NoteStorageLocation

    func load() -> [StickyNoteItem] { NoteStore.decode(location.archiveURL) ?? [] }

    @discardableResult func save(_ notes: [StickyNoteItem]) -> Bool {
        do {
            try FileManager.default.createDirectory(at: location.folder, withIntermediateDirectories: true)
            try JSONEncoder.notes.encode(notes).write(to: location.archiveURL, options: .atomic)
            return true
        } catch { return false }
    }
}

// JSONEncoder.notes and JSONDecoder.notes are defined in SharedCore.
