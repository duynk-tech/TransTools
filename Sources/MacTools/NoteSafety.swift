import SharedCore
import Foundation

extension MacUtilitiesManager {
    /// Writes notes to their file (with backup) and, for one more release, to the old
    /// UserDefaults key so a downgrade still finds them.
    func persistNotes() {
        try? NoteStore(location: noteLocation).save(stickyNotes)
        if let data = try? JSONEncoder().encode(stickyNotes) {
            UserDefaults.standard.set(data, forKey: "TransTools_StickyNotes_V2")
        }
    }

    /// Notes whose text changed get a history version 30 seconds after typing stops, or at
    /// once when a lot changed in one go (a paste, a deletion).
    func noteTextChanged(from old: [StickyNoteItem]) {
        let previous = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var bigChange = false
        for note in stickyNotes {
            guard let before = previous[note.id] else { continue }
            guard before.content != note.content || before.title != note.title || before.checklist != note.checklist else { continue }
            if dirtyNoteIDs.isEmpty || !dirtyNoteIDs.contains(note.id) {
                // Keep the text as it was before this burst of typing.
                NoteHistoryStore(location: noteLocation).record(before)
            }
            dirtyNoteIDs.insert(note.id)
            if abs(before.content.count - note.content.count) > 200 { bigChange = true }
        }
        guard !dirtyNoteIDs.isEmpty else { return }
        noteHistoryTimer?.invalidate()
        if bigChange {
            flushNoteHistory()
        } else {
            noteHistoryTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.flushNoteHistory() }
            }
        }
    }

    /// Saves a version of every note edited since the last one.
    func flushNoteHistory() {
        noteHistoryTimer?.invalidate()
        noteHistoryTimer = nil
        let history = NoteHistoryStore(location: noteLocation)
        for id in dirtyNoteIDs {
            if let note = stickyNotes.first(where: { $0.id == id }) { history.record(note) }
        }
        dirtyNoteIDs.removeAll()
    }

    func noteRevisions(_ id: UUID) -> [NoteRevision] {
        NoteHistoryStore(location: noteLocation).revisions(of: id)
    }

    /// Puts an older version back; the current text is saved as a version first.
    func restoreRevision(_ revision: NoteRevision, of id: UUID) {
        guard let index = stickyNotes.firstIndex(where: { $0.id == id }) else { return }
        flushNoteHistory()
        NoteHistoryStore(location: noteLocation).record(stickyNotes[index])
        stickyNotes[index].title = revision.title
        stickyNotes[index].content = revision.content
        stickyNotes[index].checklist = revision.checklist
        stickyNotes[index].updatedAt = Date()
        dirtyNoteIDs.remove(id)
        syncLegacyQuickNoteState()
    }

    /// Deleted notes stay 30 days in the notes trash (empty ones are not kept).
    @discardableResult func moveToNoteTrash(_ note: StickyNoteItem) -> Bool {
        guard !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !note.checklist.isEmpty else { return true }
        NoteHistoryStore(location: noteLocation).record(note)
        var candidate = deletedNotes.filter { $0.id != note.id }
        candidate.insert(DeletedNote(note: note), at: 0)
        guard NoteTrashStore(location: noteLocation).save(candidate) else {
            statusMessage = "Chưa lưu được vào Thùng rác. Ghi chú được giữ nguyên; hãy kiểm tra dung lượng và quyền ghi rồi thử lại."
            isStatusError = true
            return false
        }
        deletedNotes = candidate
        return true
    }

    func restoreDeletedNote(_ id: UUID) {
        guard let deleted = deletedNotes.first(where: { $0.id == id }) else { return }
        var note = deleted.note
        note.isDetached = false
        note.updatedAt = Date()
        if stickyNotes.contains(where: { $0.id == note.id }) { note.id = UUID() }
        // A lone empty placeholder note is replaced rather than kept beside the restored one.
        if stickyNotes.count == 1, let only = stickyNotes.first, only.content.isEmpty, only.checklist.isEmpty {
            stickyNotes = [note]
        } else {
            stickyNotes.append(note)
        }
        guard persistRestoredNoteCopy() else { return }
        deletedNotes.removeAll { $0.id == id }
        NoteTrashStore(location: noteLocation).save(deletedNotes)
        syncLegacyQuickNoteState()
        QuickNotePanelController.shared.updateHandlePosition()
    }

    func loadNoteTrash() {
        deletedNotes = NoteTrashStore(location: noteLocation).load()
    }

    // MARK: Archive

    /// Never remove the recovery copy until the active notes file is durable.
    private func persistRestoredNoteCopy() -> Bool {
        do {
            try NoteStore(location: noteLocation).save(stickyNotes)
            return true
        } catch {
            statusMessage = "Chưa lưu được ghi chú đã khôi phục. Bản trong Lưu trữ hoặc Thùng rác vẫn được giữ để thử lại."
            isStatusError = true
            return false
        }
    }

    /// Takes a note off the dock into the archive (kept with no time limit).
    func archiveNote(id: UUID) {
        guard let note = stickyNotes.first(where: { $0.id == id }) else { return }
        var archived = note
        archived.isDetached = false
        var candidate = archivedNotes.filter { $0.id != id }
        candidate.insert(archived, at: 0)
        guard NoteArchiveStore(location: noteLocation).save(candidate) else {
            statusMessage = "Chưa lưu trữ được ghi chú. Ghi chú vẫn ở Dock; hãy kiểm tra dung lượng và quyền ghi rồi thử lại."
            isStatusError = true
            return
        }
        archivedNotes = candidate
        removeFromDock(id: id)
    }

    /// Puts an archived note back on the dock.
    func unarchiveNote(id: UUID) {
        guard var note = archivedNotes.first(where: { $0.id == id }) else { return }
        note.updatedAt = Date()
        if stickyNotes.contains(where: { $0.id == note.id }) { note.id = UUID() }
        if stickyNotes.count == 1, let only = stickyNotes.first, only.content.isEmpty, only.checklist.isEmpty {
            stickyNotes = [note]
        } else {
            stickyNotes.append(note)
        }
        guard persistRestoredNoteCopy() else { return }
        archivedNotes.removeAll { $0.id == id }
        NoteArchiveStore(location: noteLocation).save(archivedNotes)
        syncLegacyQuickNoteState()
        QuickNotePanelController.shared.updateHandlePosition()
    }

    /// Deletes an archived note into the 30-day notes trash (still recoverable).
    func deleteArchivedNote(id: UUID) {
        guard let note = archivedNotes.first(where: { $0.id == id }) else { return }
        guard moveToNoteTrash(note) else { return }
        archivedNotes.removeAll { $0.id == id }
        NoteArchiveStore(location: noteLocation).save(archivedNotes)
    }

    func updateArchivedNote(id: UUID, mutate: (inout StickyNoteItem) -> Void) {
        guard let index = archivedNotes.firstIndex(where: { $0.id == id }) else { return }
        mutate(&archivedNotes[index])
        archivedNotes[index].updatedAt = Date()
        NoteArchiveStore(location: noteLocation).save(archivedNotes)
    }
}
