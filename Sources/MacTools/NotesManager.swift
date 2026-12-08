import SharedCore
import AppKit
import SwiftUI

@MainActor enum NoteEditorGeometry {
    static func height(text: String, width: CGFloat, fontSize: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize)
        let storage = NSTextStorage(string: text, attributes: [.font: font])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: max(20, width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 5
        layout.addTextContainer(container); storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).maxY
        let extra = layout.extraLineFragmentTextContainer == nil ? 0 : layout.extraLineFragmentRect.height
        return ceil(max(layout.defaultLineHeight(for: font), used + extra) + 8)
    }
}

/// List helpers for the notes manager, kept apart from the view so they can be tested.
enum NotesManagerList {
    /// Title shown in the list: the note's title, else its first line.
    static func displayTitle(_ note: StickyNoteItem) -> String {
        let title = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        let firstLine = note.content.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return firstLine.isEmpty ? "Ghi chú mới" : firstLine
    }

    /// Body text after the title, on one line, for the list preview.
    static func preview(_ note: StickyNoteItem) -> String {
        var lines = note.content.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if note.title.trimmingCharacters(in: .whitespaces).isEmpty, !lines.isEmpty { lines.removeFirst() }
        return lines.joined(separator: " ")
    }

    /// Notes matching the search (title, text or checklist), most recently edited first.
    static func filtered(_ notes: [StickyNoteItem], query: String) -> [StickyNoteItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = q.isEmpty ? notes : notes.filter { note in
            note.title.localizedCaseInsensitiveContains(q) || note.content.localizedCaseInsensitiveContains(q)
                || note.checklist.contains { $0.title.localizedCaseInsensitiveContains(q) }
        }
        return matching.sorted { $0.updatedAt > $1.updatedAt }
    }

    static func relative(_ date: Date, now: Date = Date()) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.unitsStyle = .short
        return now.timeIntervalSince(date) < 60 ? "Vừa xong" : formatter.localizedString(for: date, relativeTo: now)
    }
}

/// "Tất cả ghi chú": every dock note in one window to find, read and edit, plus the archive
/// (notes taken off the dock but kept).
struct NotesManagerView: View {
    @ObservedObject var manager = MacUtilitiesManager.shared
    var embedded = false
    @State private var section: Section = .all
    @State private var query = ""
    @State private var selectedID: UUID?
    @State private var showHistory = false
    @State private var newChecklistItem = ""
    @State private var editorWidth: CGFloat = 600
    @FocusState private var focus: Field?

    enum Field: Hashable { case title, content, task }

    enum Section: Hashable { case all, archive }

    private var notes: [StickyNoteItem] { NotesManagerList.filtered(manager.stickyNotes, query: query) }
    private var archived: [StickyNoteItem] { NotesManagerList.filtered(manager.archivedNotes, query: query) }
    private var shown: [StickyNoteItem] { section == .all ? notes : archived }
    private var selectedNote: StickyNoteItem? {
        (section == .all ? manager.stickyNotes : manager.archivedNotes).first { $0.id == selectedID }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 290)
            Divider()
            Group {
                if let note = selectedNote {
                    editor(note)
                } else {
                    TransToolsEmptyState(icon: section == .all ? "note.text" : "archivebox",
                                         title: section == .all ? "Chọn một ghi chú" : "Lưu trữ",
                                         message: section == .all ? "Hoặc tạo ghi chú mới ở góc dưới bên trái."
                                                                  : "Ghi chú lưu trữ được cất khỏi Dock nhưng vẫn giữ nguyên, có thể đưa lại lên Dock bất cứ lúc nào.",
                                         color: .notebook)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(TransToolsTheme.background)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 760, minHeight: 480)
        // Content runs under the transparent title bar; the top rows line up with the window buttons.
        .ignoresSafeArea(.container, edges: embedded ? [] : .top)
        .onAppear {
            selectFirstIfNeeded()
        }
        .onChange(of: section) { _, _ in selectedID = nil; selectFirstIfNeeded() }
    }

    private func selectFirstIfNeeded() {
        guard selectedID == nil else { return }
        selectedID = shown.first?.id
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            // The tabs share the title bar row with the window buttons (x 0…70).
            HStack {
                Spacer(minLength: 78)
                TransToolsSegmented(selection: $section, options: [
                    (Section.all, "Tất cả (\(manager.stickyNotes.count))"),
                    (Section.archive, "Lưu trữ (\(manager.archivedNotes.count))")
                ], size: .compact)
                Spacer(minLength: 12)
            }
            .frame(height: 52)
            TransToolsSearchField(placeholder: "Tìm trong ghi chú", text: $query, width: 258)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(shown) { note in
                        row(id: note.id, title: NotesManagerList.displayTitle(note), color: note.colorTheme,
                            time: NotesManagerList.relative(note.updatedAt), detail: rowDetail(note))
                    }
                    if shown.isEmpty {
                        Text(query.isEmpty ? (section == .all ? "Chưa có ghi chú." : "Chưa lưu trữ ghi chú nào.") : "Không tìm thấy ghi chú phù hợp.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.top, 24)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }

            Divider()
            HStack {
                Button {
                    manager.createNewStickyNote(colorTheme: StickyColorTheme.suggested(excluding: manager.stickyNotes.map(\.colorTheme)))
                    section = .all
                    query = ""
                    selectedID = manager.stickyNotes.last?.id
                } label: {
                    Label("Ghi chú mới", systemImage: "plus")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                Spacer()
                Text("\(manager.stickyNotes.count) ghi chú")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
        }
        .background(TransToolsTheme.elevatedSurface)
    }

    private func rowDetail(_ note: StickyNoteItem) -> String {
        let done = note.checklist.filter(\.isDone).count
        let tasks = note.checklist.isEmpty ? "" : "☑︎ \(done)/\(note.checklist.count)  "
        return tasks + NotesManagerList.preview(note)
    }

    private func row(id: UUID, title: String, color: StickyColorTheme, time: String, detail: String) -> some View {
        let selected = selectedID == id
        return Button {
            selectedID = id
        } label: {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color.accentColor)
                    .frame(width: 4)
                    .padding(.vertical, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(time).foregroundStyle(.secondary)
                        Text(detail).foregroundStyle(.tertiary).lineLimit(1)
                    }
                    .font(.system(size: 11))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(selected ? TransToolsTheme.accent.opacity(0.13) : Color.clear,
                        in: RoundedRectangle(cornerRadius: TransToolsRadius.small, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Editor

    /// Edits a note on the dock or in the archive, wherever it is.
    private func update(_ id: UUID, _ change: @escaping (inout StickyNoteItem) -> Void) {
        if manager.stickyNotes.contains(where: { $0.id == id }) {
            manager.updateNote(id: id, mutate: change)
        } else {
            manager.updateArchivedNote(id: id, mutate: change)
        }
    }

    /// Text of a note field. Writes that change nothing are dropped, and a field is never
    /// emptied unless the user is typing in it: a title was once wiped when this window
    /// opened, with no keystroke.
    private func text(_ id: UUID, _ key: WritableKeyPath<StickyNoteItem, String>, field: Field) -> Binding<String> {
        Binding(
            get: { (manager.stickyNotes + manager.archivedNotes).first { $0.id == id }?[keyPath: key] ?? "" },
            set: { value in
                let current = (manager.stickyNotes + manager.archivedNotes).first { $0.id == id }?[keyPath: key] ?? ""
                guard value != current else { return }
                if value.isEmpty, !current.isEmpty, focus != field { return }
                update(id) { $0[keyPath: key] = value }
            }
        )
    }

    private func editor(_ note: StickyNoteItem) -> some View {
        let id = note.id
        let ink = note.colorTheme.tabTextColor
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                TextField("Tiêu đề", text: text(id, \.title, field: .title))
                    .focused($focus, equals: .title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(ink)
                Text("Đã lưu · " + NotesManagerList.relative(note.updatedAt))
                    .font(.system(size: 11))
                    .foregroundStyle(ink.opacity(0.6))
                    .fixedSize()
                    .padding(.trailing, 6)
                headerButton("textformat.size.smaller", help: "Chữ nhỏ hơn") {
                    update(id) { $0.fontSize = max(10, Double($0.resolvedFontSize) - 1) }
                }
                headerButton("textformat.size.larger", help: "Chữ lớn hơn") {
                    update(id) { $0.fontSize = min(24, Double($0.resolvedFontSize) + 1) }
                }
                headerButton("clock.arrow.circlepath", help: "Lịch sử phiên bản") { showHistory = true }
                    .popover(isPresented: $showHistory) {
                        NoteHistoryPopover(noteID: id, manager: manager) { showHistory = false }
                    }
                if section == .all {
                    headerButton("macwindow.on.rectangle", help: "Mở thành cửa sổ nổi trên màn hình") {
                        manager.detachNote(id: id)
                    }
                }
            }
            .padding(.horizontal, 22)
            .frame(height: 52)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextEditor(text: text(id, \.content, field: .content))
                        .focused($focus, equals: .content)
                        .font(.system(size: note.resolvedFontSize))
                        .foregroundStyle(ink)
                        .scrollContentBackground(.hidden)
                        .scrollDisabled(true)
                        .frame(height: NoteEditorGeometry.height(text: note.content, width: editorWidth, fontSize: note.resolvedFontSize))
                        .background(GeometryReader { geometry in
                            Color.clear.onAppear { editorWidth = geometry.size.width }
                                .onChange(of: geometry.size.width) { _, width in editorWidth = width }
                        })
                        .accessibilityLabel("Nội dung ghi chú")
                    checklist(note)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
            }

            HStack(spacing: 8) {
                ForEach(StickyColorTheme.palette) { theme in
                    Button {
                        update(id) { $0.colorTheme = theme }
                    } label: {
                        Circle()
                            .fill(theme.accentColor)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: note.colorTheme == theme ? 2 : 0))
                            .overlay(Circle().strokeBorder(ink.opacity(note.colorTheme == theme ? 0.5 : 0), lineWidth: 1).padding(-2))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(theme.title)
                }
                Spacer()
                let next = shown.first { $0.id != id }?.id
                if section == .all {
                    Button {
                        manager.archiveNote(id: id)
                        selectedID = next
                    } label: {
                        Label("Lưu trữ", systemImage: "archivebox")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                    .help("Cất ghi chú khỏi Dock, vẫn giữ nguyên trong mục Lưu trữ")
                } else {
                    Button {
                        manager.unarchiveNote(id: id)
                        selectedID = next
                    } label: {
                        Label("Đưa lên Dock", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                }
                Button(role: .destructive) {
                    if section == .all { manager.deleteStickyNote(id: id) } else { manager.deleteArchivedNote(id: id) }
                    selectedID = next
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                .help("Xoá ghi chú (khôi phục được trong 30 ngày ở Tiện ích Mac › Ghi chú › Ghi chú đã xoá)")
            }
            .padding(.horizontal, 22)
            .frame(height: 52)
        }
        .background(note.colorTheme.cardPastelBackground)
    }

    private func headerButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(selectedNote?.colorTheme.tabTextColor ?? .primary)
        .transToolsButtonCursor()
        .help(help)
    }

    @ViewBuilder
    private func checklist(_ note: StickyNoteItem) -> some View {
        let ink = note.colorTheme.tabTextColor
        VStack(alignment: .leading, spacing: 6) {
            if !note.checklist.isEmpty {
                Text("VIỆC CẦN LÀM · \(note.checklist.filter(\.isDone).count)/\(note.checklist.count)")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(ink.opacity(0.7))
            }
            ForEach(note.checklist) { item in
                HStack(spacing: 8) {
                    Button {
                        update(note.id) { note in
                            if let i = note.checklist.firstIndex(where: { $0.id == item.id }) { note.checklist[i].isDone.toggle() }
                        }
                    } label: {
                        Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 14))
                    }
                    .buttonStyle(.plain)
                    Text(item.title)
                        .font(.system(size: note.resolvedFontSize))
                        .strikethrough(item.isDone)
                        .opacity(item.isDone ? 0.55 : 1)
                    Spacer()
                    Button {
                        update(note.id) { $0.checklist.removeAll { $0.id == item.id } }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .opacity(0.5)
                    .help("Bỏ việc này")
                }
                .foregroundStyle(ink)
            }
            HStack(spacing: 8) {
                Image(systemName: "plus.circle").font(.system(size: 14)).foregroundStyle(ink.opacity(0.6))
                TextField("Thêm việc cần làm", text: $newChecklistItem)
                    .focused($focus, equals: .task)
                    .textFieldStyle(.plain)
                    .font(.system(size: note.resolvedFontSize))
                    .foregroundStyle(ink)
                    .onSubmit {
                        let title = newChecklistItem.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !title.isEmpty else { return }
                        update(note.id) { $0.checklist.append(QuickChecklistItem(title: title)) }
                        newChecklistItem = ""
                    }
            }
        }
        .padding(.horizontal, 6)
    }

}

/// The notes manager window (one instance, brought forward when opened again).
@MainActor
final class NotesManagerWindowController: NSObject, NSWindowDelegate {
    static let shared = NotesManagerWindowController()
    private var window: NSWindow?

    var isVisible: Bool { window?.isVisible == true }

    func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 600),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Ghi chú"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: 760, height: 480)
            let hosting = NSHostingController(rootView: NotesManagerView())
            // Only the minimum size comes from SwiftUI; the window keeps the size it is given.
            hosting.sizingOptions = [.minSize]
            window.contentViewController = hosting
            if !window.setFrameUsingName("TransTools.NotesManager") {
                // Centre on the display the user is working on (where the pointer is).
                let mouse = NSEvent.mouseLocation
                let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
                let area = screen.visibleFrame
                let size = NSSize(width: min(920, area.width - 40), height: min(600, area.height - 40))
                window.setFrame(NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                                       width: size.width, height: size.height), display: false)
            }
            window.setFrameAutosaveName("TransTools.NotesManager")
            window.delegate = self
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        AppActivation.becomeRegularApp()
        // Open with nothing focused, so no note field starts in editing mode.
        DispatchQueue.main.async { [weak window] in window?.makeFirstResponder(nil) }
    }

    func windowWillClose(_ notification: Notification) {
        // Back to a menu-bar-only app when no other app window is open.
        if AppHostBridge.mainWindow?.isVisible != true {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
