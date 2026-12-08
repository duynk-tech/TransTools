import SharedCore
import SwiftUI

/// Versions of one note, newest first, with a preview and "Khôi phục bản này".
struct NoteHistoryPopover: View {
    let noteID: UUID
    @ObservedObject var manager: MacUtilitiesManager
    var onDone: () -> Void
    @State private var revisions: [NoteRevision] = []
    @State private var selected: NoteRevision?

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Lịch sử ghi chú")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                if revisions.isEmpty {
                    Text("Chưa có phiên bản cũ. App lưu một phiên bản khi bạn ngưng gõ khoảng 30 giây.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(revisions) { revision in
                                Button {
                                    selected = revision
                                } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(revision.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.system(size: 12, weight: .medium))
                                        Text(revision.content.isEmpty ? "(trống)" : revision.content)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(selected?.id == revision.id ? TransToolsTheme.accent.opacity(0.14) : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 200)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                if let revision = selected {
                    Text(revision.title).font(.system(size: 13, weight: .semibold))
                    ScrollView {
                        Text(revision.content.isEmpty ? "(trống)" : revision.content)
                            .font(.system(size: 12))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                        if !revision.checklist.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(revision.checklist) { item in
                                    Label(item.title, systemImage: item.isDone ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 11.5))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                        }
                    }
                    HStack {
                        Spacer()
                        Button("Khôi phục bản này") {
                            manager.restoreRevision(revision, of: noteID)
                            onDone()
                        }
                        .buttonStyle(TransToolsActionButtonStyle(prominent: true))
                    }
                    Text("Nội dung hiện tại sẽ được lưu thành một phiên bản trước khi khôi phục.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else {
                    Text("Chọn một thời điểm để xem trước.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(12)
            .frame(width: 280)
        }
        .frame(height: 320)
        .onAppear {
            manager.flushNoteHistory()
            revisions = manager.noteRevisions(noteID)
            selected = revisions.first
        }
    }
}

/// "Ghi chú đã xoá": deleted notes kept 30 days.
struct DeletedNotesSection: View {
    @ObservedObject var manager: MacUtilitiesManager

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if manager.deletedNotes.isEmpty {
                Text("Không có ghi chú nào bị xoá trong 30 ngày qua.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            ForEach(manager.deletedNotes) { deleted in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(deleted.note.title.isEmpty ? "Ghi chú" : deleted.note.title)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Text("Xoá \(deleted.deletedAt.formatted(.relative(presentation: .named)))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Khôi phục") { manager.restoreDeletedNote(deleted.id) }
                        .buttonStyle(TransToolsActionButtonStyle(height: 28))
                }
            }
        }
    }
}

/// Which display the notes dock sits on (shown only with more than one display).
struct DockScreenPicker: View {
    @AppStorage(QuickNotePanelController.dockDisplayKey) private var displayID = 0

    var body: some View {
        let screens = NSScreen.screens
        TransToolsMenuPicker(title: "Màn hình", selection: Binding(
            get: { QuickNotePanelController.displayID(of: QuickNotePanelController.dockScreen).map(Int.init) ?? 0 },
            set: { value in
                displayID = value
                QuickNotePanelController.shared.updateHandlePosition()
            }
        ), options: screens.compactMap { QuickNotePanelController.displayID(of: $0).map(Int.init) }, label: { id in
            let screen = screens.first { QuickNotePanelController.displayID(of: $0).map(Int.init) == id }
            let name = screen?.localizedName ?? "Màn hình"
            return screen == screens.first ? "\(name) (có menu bar)" : name
        }, size: .compact)
    }
}
