import XCTest
@testable import MacTools
@testable import SharedCore

@MainActor
final class NoteSafetyTests: XCTestCase {
    private var location: NoteStorageLocation!

    override func setUp() async throws {
        location = NoteStorageLocation(folder: FileManager.default.temporaryDirectory
            .appendingPathComponent("NoteSafetyTests_\(UUID().uuidString)", isDirectory: true))
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: location.folder)
    }

    private func note(_ content: String, title: String = "Ghi chú") -> StickyNoteItem {
        StickyNoteItem(title: title, content: content, checklist: [], colorTheme: .mint)
    }

    func testStandardLocationIsNeverTheRealFolderInTests() {
        XCTAssertFalse(NoteStorageLocation.standard.folder.path.contains("Application Support"))
    }

    func testFailedTrashOrArchiveWriteKeepsNoteOnDock() throws {
        let manager = MacUtilitiesManager.shared
        let saved = (manager.noteLocation, manager.stickyNotes, manager.deletedNotes,
                     manager.archivedNotes, manager.statusMessage, manager.isStatusError)
        defer {
            manager.noteLocation = saved.0
            manager.stickyNotes = saved.1
            manager.deletedNotes = saved.2
            manager.archivedNotes = saved.3
            manager.statusMessage = saved.4
            manager.isStatusError = saved.5
        }
        try Data("not a directory".utf8).write(to: location.folder)
        manager.noteLocation = location
        let item = note("Nội dung cần giữ")
        manager.stickyNotes = [item]
        manager.deletedNotes = []
        manager.archivedNotes = []
        manager.deleteStickyNote(id: item.id)
        XCTAssertEqual(manager.stickyNotes.first?.content, item.content)
        XCTAssertTrue(manager.deletedNotes.isEmpty)
        XCTAssertTrue(manager.isStatusError)
        manager.archiveNote(id: item.id)
        XCTAssertEqual(manager.stickyNotes.first?.id, item.id)
        XCTAssertTrue(manager.archivedNotes.isEmpty)
    }

    func testNotesFileFallsBackToTheBackupWhenCorrupted() throws {
        let store = NoteStore(location: location)
        try store.save([note("một")])
        try store.save([note("hai")])
        try Data("hỏng".utf8).write(to: location.notesURL)
        XCTAssertEqual(store.load()?.first?.content, "một", "the previous good copy is used")
    }

    func testHistoryKeepsDistinctVersionsWithinLimits() {
        let history = NoteHistoryStore(location: location)
        var item = note("bản 1")
        XCTAssertTrue(history.record(item))
        XCTAssertFalse(history.record(item), "unchanged text is not saved twice")
        item.content = "bản 2"
        history.record(item)
        XCTAssertEqual(history.revisions(of: item.id).map(\.content), ["bản 2", "bản 1"])

        let now = Date()
        for i in 0..<60 {
            item.content = "v\(i)"
            history.record(item, now: now)
        }
        XCTAssertEqual(history.revisions(of: item.id, now: now).count, NoteHistoryStore.maxRevisions)
        XCTAssertTrue(history.revisions(of: item.id, now: now.addingTimeInterval(31 * 86_400)).isEmpty, "older than 30 days is dropped")
    }

    func testRestoreSavesCurrentTextFirstAndDeleteGoesToTrash() throws {
        let manager = MacUtilitiesManager.shared
        let saved = (manager.noteLocation, manager.stickyNotes, manager.deletedNotes, manager.activeStickyNoteIndex)
        defer {
            manager.noteLocation = saved.0
            manager.stickyNotes = saved.1
            manager.deletedNotes = saved.2
            manager.activeStickyNoteIndex = saved.3
        }
        manager.noteLocation = location
        manager.deletedNotes = []
        let first = note("nội dung cũ", title: "A")
        manager.stickyNotes = [first, note("khác", title: "B")]
        manager.activeStickyNoteIndex = 0

        manager.updateNote(id: first.id) { $0.content = "nội dung mới" }
        manager.flushNoteHistory()
        let old = try XCTUnwrap(manager.noteRevisions(first.id).first { $0.content == "nội dung cũ" })
        manager.restoreRevision(old, of: first.id)
        XCTAssertEqual(manager.stickyNotes.first?.content, "nội dung cũ")
        XCTAssertTrue(manager.noteRevisions(first.id).contains { $0.content == "nội dung mới" }, "nothing typed is lost")

        manager.deleteStickyNote(id: first.id)
        XCTAssertEqual(manager.deletedNotes.first?.note.content, "nội dung cũ")
        XCTAssertEqual(NoteTrashStore(location: location).load().count, 1)
        manager.restoreDeletedNote(first.id)
        XCTAssertTrue(manager.stickyNotes.contains { $0.content == "nội dung cũ" })
        XCTAssertTrue(manager.deletedNotes.isEmpty)
        XCTAssertNotNil(NoteStore(location: location).load(), "every change is written to the notes file")
    }
}

final class NoteArchiveTests: XCTestCase {
    func testArchiveStoreRoundTripsInItsOwnFile() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NoteArchive-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let location = NoteStorageLocation(folder: folder)
        let store = NoteArchiveStore(location: location)
        XCTAssertEqual(store.load(), [])
        let note = StickyNoteItem(title: "Kế hoạch Q4", content: "chốt ngân sách")
        store.save([note])
        // Dates are stored to the second, so compare what the user sees.
        XCTAssertEqual(store.load().map(\.id), [note.id])
        XCTAssertEqual(store.load().first?.content, "chốt ngân sách")
        XCTAssertTrue(FileManager.default.fileExists(atPath: location.archiveURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: location.notesURL.path), "archived notes stay off the dock file")
    }
}
