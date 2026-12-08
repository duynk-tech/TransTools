import SharedCore
import SwiftUI
import AppKit
import PDFKit
import UniformTypeIdentifiers

// MARK: - Main Dashboard View for "Tiện ích Mac" (All-in-One Mac Hub)

struct MacUtilitiesDashboardView: View {
    @ObservedObject private var manager = MacUtilitiesManager.shared
    @ObservedObject private var processor = MacMediaAndPDFProcessor.shared

    init() {}

    var body: some View {
        // The tool list lives in the app sidebar while this tab is open (see MainDashboardView).
        Group {
            if manager.selectedTool == .quickNotes {
                NotesManagerView(manager: manager, embedded: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                UtilityToolPage(tool: manager.selectedTool, manager: manager) {
                    toolContent
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { manager.refreshSystemSnapshot() }
    }

    @ViewBuilder
    private var toolContent: some View {
        switch manager.selectedTool {
        case .rename:
            FinderAndRenameSectionView(manager: manager, tool: .rename)
        case .archive:
            FinderAndRenameSectionView(manager: manager, tool: .archive)
        case .dropTray:
            DropTrayAndControlSectionView(manager: manager, processor: processor, mode: .tray)
        case .diskUsage:
            DiskAndDuplicatesSectionView(manager: manager, mode: .usage)
        case .duplicates:
            DiskAndDuplicatesSectionView(manager: manager, mode: .duplicates)
        case .images:
            ImageToolsSectionView(processor: processor, manager: manager)
        case .pdf:
            PDFToolsSectionView(processor: processor, manager: manager)
        case .media:
            MediaToolsSectionView(processor: processor, manager: manager)
        case .controls:
            DropTrayAndControlSectionView(manager: manager, processor: processor, mode: .controls)
        case .quickNotes:
            NotesManagerView(manager: manager, embedded: true)
        case .activity:
            ActivityPage(manager: manager)
        }
    }
}

// MARK: - Tool list & page scaffold

/// The app header owns the breadcrumb; this frame only lays out the workspace.
private struct UtilityToolPage<Content: View>: View {
    let tool: MacUtilityTool
    @ObservedObject var manager: MacUtilitiesManager
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, TransToolsLayout.page)
        .padding(.vertical, TransToolsLayout.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .id(tool)
        .transition(.opacity)
    }
}

// MARK: - Shared tool page parts

extension View {
    /// Flat bordered card used for the tool pages' option columns.
    fileprivate func utilityCard() -> some View {
        background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.secondary.opacity(0.12), lineWidth: 0.8))
    }
}

/// A titled group of settings in a tool's options column.
private struct UtilitySettingGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.secondary.opacity(0.12), lineWidth: 0.8))
    }
}

/// Options column on the left of a tool's workspace.
private struct UtilityInspector<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) { content() }
        }
        .frame(width: 300)
    }
}

/// Bordered area for lists and results; shows a compact drop hint when empty.
private struct UtilityWorkspace<Content: View>: View {
    var isEmpty: Bool
    var emptyIcon: String
    var emptyTitle: String
    var emptyMessage: String = ""
    var onDrop: (([URL]) -> Void)?
    @ViewBuilder let content: () -> Content
    @State private var targeted = false

    var body: some View {
        Group {
            if isEmpty {
                TransToolsEmptyState(icon: emptyIcon, title: emptyTitle, message: emptyMessage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(TransToolsTheme.accent.opacity(targeted ? 0.6 : 0.22), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    )
                    .background(TransToolsTheme.accent.opacity(targeted ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.secondary.opacity(0.12), lineWidth: 0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .onDrop(of: [.fileURL], isTargeted: onDrop == nil ? nil : $targeted) { providers in
            guard let onDrop else { return false }
            return handleFileDrop(providers) { onDrop($0) }
        }
    }
}

/// Status on the left, the tool's one main action on the right.
private struct UtilityFooter<Actions: View>: View {
    let status: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 8) {
            Text(status)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            actions()
        }
        .padding(.top, 2)
    }
}

/// One-row folder bar for the file tools.
private struct UtilityFinderBar: View {
    @ObservedObject var manager: MacUtilitiesManager
    var onTakeFromFinder: () -> Void
    @State private var showCreateFilePopover = false
    @State private var showGroupPopover = false
    @State private var groupFolderName = "Thư mục gom nhóm"

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Button("Chọn thư mục…") { manager.chooseTargetFolderPanel() }
                Button("Đồng bộ từ Finder") { manager.syncFromFinder(loadIntoRename: false) }
                Divider()
                Button("Mở trong Finder") { NSWorkspace.shared.open(manager.currentFinderFolder) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill").foregroundStyle(TransToolsTheme.accent)
                    Text(abbreviatedPath)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 320, alignment: .leading)
                }
            }
            .menuStyle(TransToolsDropdownMenuStyle())
            .help(manager.currentFinderFolder.path)

            Button(action: onTakeFromFinder) {
                Label("Lấy từ Finder", systemImage: "hand.point.up.left")
            }
            .buttonStyle(TransToolsActionButtonStyle())
            .help("Lấy thư mục và các file đang chọn trong cửa sổ Finder")

            Spacer(minLength: 8)

            Button {
                showCreateFilePopover = true
            } label: {
                Label("Tạo file", systemImage: "doc.badge.plus")
            }
            .buttonStyle(TransToolsActionButtonStyle())
            .popover(isPresented: $showCreateFilePopover, arrowEdge: .bottom) { createFilePopoverContent }
            .help("Tạo nhanh file mới theo mẫu (Word, Excel, Text, Markdown...)")

            Menu {
                ForEach(CopyPathStyle.allCases) { style in
                    Button {
                        manager.copyPathStyle = style
                        manager.copyFinderPaths()
                    } label: {
                        if manager.copyPathStyle == style { Label(style.title, systemImage: "checkmark") } else { Text(style.title) }
                    }
                }
            } label: {
                Label("Copy Path", systemImage: "doc.on.doc")
            }
            .menuStyle(TransToolsDropdownMenuStyle())
            .help("Sao chép đường dẫn của mục đang chọn trong Finder")

            Menu {
                Button("Gom file đã chọn vào thư mục mới…") { showGroupPopover = true }
                Button("Phân loại gọn '\(manager.currentFinderFolder.lastPathComponent)'") { manager.organizeFolderByCategory() }
                if !manager.lastOrganizeUndoStack.isEmpty {
                    Button("Hoàn tác phân loại vừa rồi") { manager.undoLastOrganize() }
                }
                Divider()
                Button("Mở Terminal tại đây") {
                    manager.syncFromFinder()
                    manager.openTerminal()
                }
                Button("Mở bằng VS Code") {
                    manager.syncFromFinder()
                    manager.openVSCode(at: manager.currentFinderFolder, selectedURLs: manager.currentFinderSelection)
                }
                Divider()
                Button(manager.systemSnapshot.showHiddenFiles ? "Ẩn file ẩn trong Finder" : "Hiện file ẩn trong Finder") {
                    manager.toggleHiddenFiles()
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(TransToolsDropdownMenuStyle())
            .popover(isPresented: $showGroupPopover, arrowEdge: .bottom) { groupFolderPopoverContent }
            .help("Thêm: gom & phân loại, Terminal, VS Code, file ẩn")
        }
    }

    private var abbreviatedPath: String {
        (manager.currentFinderFolder.path as NSString).abbreviatingWithTildeInPath
    }

    private var createFilePopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tạo file mới").font(.system(size: 13, weight: .semibold))
            TransToolsMenuPicker(title: "Loại file", selection: $manager.selectedNewFileTemplate,
                                 options: NewFileTemplate.allCases, label: { $0.displayName })
            TextField("Tên file (tuỳ chọn)", text: $manager.customNewFileName)
                .textFieldStyle(.plain)
                .transToolsControlBox(height: 32)
            HStack(spacing: 8) {
                Spacer()
                Button("Tạo ở Finder") {
                    manager.syncFromFinder()
                    manager.createNewFile()
                    showCreateFilePopover = false
                }
                .buttonStyle(TransToolsActionButtonStyle())
                Button("Tạo tại đây") {
                    manager.createNewFile()
                    showCreateFilePopover = false
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true))
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var groupFolderPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Gom file vào thư mục mới").font(.system(size: 13, weight: .semibold))
            Text("Các file đang chọn trong Finder sẽ được chuyển vào thư mục này.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            TextField("Tên thư mục", text: $groupFolderName)
                .textFieldStyle(.plain)
                .transToolsControlBox(height: 32)
            HStack {
                Spacer()
                Button("Gom file") {
                    manager.syncFromFinder()
                    manager.groupSelectedFilesIntoFolder(named: groupFolderName)
                    showGroupPopover = false
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true))
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}

// MARK: - 1. Batch rename & archives

private struct FinderAndRenameSectionView: View {
    @ObservedObject var manager: MacUtilitiesManager
    let tool: MacUtilityTool
    @ObservedObject private var archiver = MacArchiveEngine.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            UtilityFinderBar(manager: manager) {
                manager.syncFromFinder(loadIntoRename: tool == .rename)
            }
            if tool == .archive {
                archivePage
            } else {
                renamePage
            }
        }
    }

    // MARK: Rename

    private var renamePage: some View {
        let previews = manager.batchRenamePreviews
        let validCount = previews.filter { $0.willChange && !$0.hasConflict }.count
        return VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                UtilityInspector {
                    UtilitySettingGroup(title: "CÁCH ĐỔI TÊN") {
                        TransToolsMenuPicker(title: "Chế độ", selection: $manager.renameMode,
                                             options: BatchRenameMode.allCases, label: { $0.title })
                        renameRuleFields
                    }
                    UtilitySettingGroup(title: "ĐỊNH DẠNG") {
                        settingRow("Kiểu chữ") {
                            TransToolsMenuPicker(title: "Kiểu chữ", selection: $manager.renameCaseStyle,
                                                 options: BatchRenameCaseStyle.allCases, label: { $0.title }, size: .compact)
                        }
                        settingRow("Đuôi file") {
                            TextField("Giữ nguyên", text: $manager.renameCustomExtension)
                                .textFieldStyle(.plain)
                                .transToolsControlBox(height: 28, horizontalPadding: 8)
                                .frame(width: 110)
                                .help("Nhập đuôi mới (ví dụ: jpg, txt) hoặc để trống để giữ đuôi gốc")
                        }
                    }
                }

                UtilityWorkspace(isEmpty: previews.isEmpty, emptyIcon: "arrow.down.doc",
                                 emptyTitle: "Thả file vào đây",
                                 emptyMessage: "Hoặc chọn file trong Finder rồi bấm “Lấy từ Finder”. Tên mới hiện ngay để bạn xem trước.",
                                 onDrop: { urls in manager.renameFiles.append(contentsOf: urls.filter { !manager.renameFiles.contains($0) }) }) {
                    renamePreviewList(previews)
                }
            }

            UtilityFooter(status: previews.isEmpty ? "Chưa có file" : "\(previews.count) file · \(validCount) sẽ đổi tên") {
                Button("Thêm file…") { pickFilesForRename() }
                    .buttonStyle(TransToolsActionButtonStyle())
                if !manager.renameFiles.isEmpty {
                    Button("Xoá danh sách") { manager.renameFiles.removeAll() }
                        .buttonStyle(TransToolsActionButtonStyle())
                }
                if !manager.lastRenameUndoStack.isEmpty {
                    Button {
                        manager.undoLastBatchRename()
                    } label: {
                        Label("Hoàn tác", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                }
                Button {
                    manager.applyBatchRename()
                } label: {
                    Label(validCount == 0 ? "Đổi tên" : "Đổi tên \(validCount) file", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 36))
                .disabled(validCount == 0)
            }
        }
    }

    @ViewBuilder
    private var renameRuleFields: some View {
        switch manager.renameMode {
        case .pattern:
            TextField("{name}_{###}", text: $manager.renamePattern)
                .textFieldStyle(.plain)
                .transToolsControlBox(height: 32)
            Text("{name} tên gốc · {###} số thứ tự · {date} ngày hôm nay")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            settingRow("Bắt đầu từ") {
                Stepper("\(manager.renameStartNumber)", value: $manager.renameStartNumber, in: 0...99999)
                    .fixedSize()
            }
        case .findReplace:
            TextField("Tìm…", text: $manager.renameFindText)
                .textFieldStyle(.plain)
                .transToolsControlBox(height: 32)
            TextField("Thay bằng…", text: $manager.renameReplaceText)
                .textFieldStyle(.plain)
                .transToolsControlBox(height: 32)
            Toggle("Dùng Regex", isOn: $manager.renameUseRegex)
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
        case .prefixSuffix:
            TextField("Tiền tố…", text: $manager.renamePrefix)
                .textFieldStyle(.plain)
                .transToolsControlBox(height: 32)
            TextField("Hậu tố…", text: $manager.renameSuffix)
                .textFieldStyle(.plain)
                .transToolsControlBox(height: 32)
        case .caseAndClean:
            Text("Chỉ đổi kiểu chữ và làm sạch ký tự thừa trong tên.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    private func renamePreviewList(_ previews: [BatchRenamePreviewItem]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("TÊN HIỆN TẠI").frame(maxWidth: .infinity, alignment: .leading)
                Text("TÊN MỚI").frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 16)
            }
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(height: 30)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(previews) { item in
                        HStack(spacing: 10) {
                            Text(item.originalName)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(item.proposedName)
                                .fontWeight(item.willChange ? .semibold : .regular)
                                .foregroundStyle(item.hasConflict ? Color.red : (item.willChange ? TransToolsTheme.accent : .secondary))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button {
                                manager.renameFiles.removeAll { $0 == item.originalURL }
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .frame(width: 16)
                            .help("Bỏ khỏi danh sách")
                        }
                        .font(.system(size: 12))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        Divider().opacity(0.5)
                    }
                }
            }
        }
    }

    private func settingRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            control()
        }
    }

    private func pickFilesForRename() {
        let panel = NSOpenPanel()
        panel.title = "Chọn các file hoặc thư mục cần đổi tên"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls where !manager.renameFiles.contains(url) {
                manager.renameFiles.append(url)
            }
        }
    }

    // MARK: Archives

    private var archivePage: some View {
        let inspected = archiver.inspectedURL ?? manager.inspectedArchiveURL
        return VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                UtilityInspector {
                    UtilitySettingGroup(title: "NÉN FILE ĐANG CHỌN TRONG FINDER") {
                        TransToolsMenuPicker(title: "Định dạng", selection: $manager.archiveFormat,
                                             options: ArchiveFormat.allCases, label: { $0.title })
                        Toggle("Bỏ file rác (.DS_Store, __MACOSX)", isOn: $manager.archiveCleanJunk)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12))
                        Button {
                            compressFinderSelection()
                        } label: {
                            Label("Nén thành \(manager.archiveFormat.shortTitle)", systemImage: "archivebox")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TransToolsActionButtonStyle())
                        .disabled(archiver.isProcessing)
                    }
                    UtilitySettingGroup(title: "FILE NÉN ĐANG XEM") {
                        Text(inspected?.lastPathComponent ?? "Chưa chọn")
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Chọn file nén…") { pickArchive() }
                            .buttonStyle(TransToolsActionButtonStyle())
                    }
                    if !archiver.statusMessage.isEmpty {
                        Text(archiver.statusMessage)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }
                }

                UtilityWorkspace(isEmpty: archiver.inspectedEntries.isEmpty, emptyIcon: "doc.zipper",
                                 emptyTitle: "Thả file nén vào đây để xem",
                                 emptyMessage: "Hỗ trợ .zip, .7z, .rar, .tar, .gz, .xz",
                                 onDrop: { urls in if let first = urls.first { inspect(first) } }) {
                    archiveEntryList
                }
            }

            UtilityFooter(status: archiver.inspectedEntries.isEmpty ? "Chưa mở file nén" : "\(archiver.inspectedEntries.count) mục bên trong") {
                if archiver.isProcessing { ProgressView().controlSize(.small) }
                if let inspected {
                    Button("Giải nén tại chỗ") {
                        Task { _ = try? await archiver.extractArchive(url: inspected, createSubfolder: false) }
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                    Button {
                        Task { _ = try? await archiver.extractArchive(url: inspected, createSubfolder: true) }
                    } label: {
                        Label("Giải nén thư mục riêng", systemImage: "shippingbox.and.arrow.backward")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 36))
                }
            }
            .disabled(archiver.isProcessing)
        }
    }

    private var archiveEntryList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(archiver.inspectedEntries) { entry in
                    HStack(spacing: 8) {
                        Image(systemName: entry.isDirectory ? "folder.fill" : "doc")
                            .foregroundStyle(entry.isDirectory ? Color.orange : Color.secondary)
                            .frame(width: 16)
                        Text(entry.path)
                            .font(.system(size: 12))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(entry.sizeText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    Divider().opacity(0.5)
                }
            }
        }
    }

    private func compressFinderSelection() {
        manager.syncFromFinder()
        let items = manager.currentFinderSelection
        guard !items.isEmpty else {
            manager.notify("Hãy chọn ít nhất 1 file/thư mục trong Finder để nén.", isError: true)
            return
        }
        Task {
            _ = try? await archiver.compress(items: items, format: manager.archiveFormat, cleanJunk: manager.archiveCleanJunk)
        }
    }

    private func pickArchive() {
        let panel = NSOpenPanel()
        panel.title = "Chọn file nén (.zip, .7z, .rar, .tar, .gz, .xz)"
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { inspect(url) }
    }

    private func inspect(_ url: URL) {
        Task {
            _ = try? await archiver.inspectArchive(url: url)
            manager.inspectArchiveFile(url: url)
        }
    }
}

// MARK: - 1B. Disk Space & Duplicate Cleaner Section (Phân tích Dung lượng & Quét Trùng)

private struct DiskAndDuplicatesSectionView: View {
    @ObservedObject var manager: MacUtilitiesManager
    @ObservedObject private var analyzer = MacDiskAndDuplicateAnalyzer.shared
    @State private var targetFolder: URL = FileManager.default.homeDirectoryForCurrentUser
    @State private var minSizeFilterMB: Int = 1

    enum Mode { case usage, duplicates }
    let mode: Mode

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            folderBar
            if mode == .usage { usagePage } else { duplicatesPage }
        }
        .onAppear {
            if analyzer.currentAnalyzedFolder == nil {
                targetFolder = manager.currentFinderFolder
            }
        }
    }

    // Folder to scan plus quick presets, one row.
    private var folderBar: some View {
        HStack(spacing: 8) {
            Menu {
                presetButton("Thư mục Finder", url: manager.currentFinderFolder)
                presetButton("Downloads", url: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first)
                presetButton("Documents", url: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first)
                presetButton("Desktop", url: FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first)
                presetButton("Home", url: FileManager.default.homeDirectoryForCurrentUser)
                Divider()
                Button("Chọn thư mục…") {
                    let panel = NSOpenPanel()
                    panel.title = "Chọn thư mục cần quét"
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.directoryURL = targetFolder
                    if panel.runModal() == .OK, let url = panel.url { targetFolder = url }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill").foregroundStyle(.orange)
                    Text((targetFolder.path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 320, alignment: .leading)
                }
            }
            .menuStyle(TransToolsDropdownMenuStyle())
            .help(targetFolder.path)

            if mode == .duplicates {
                TransToolsMenuPicker(title: "Dung lượng tối thiểu", selection: $minSizeFilterMB, options: [0, 1, 10],
                                     label: { $0 == 0 ? "Mọi file" : "Từ \($0) MB" })
            }
            Spacer(minLength: 0)
        }
    }

    private func presetButton(_ title: String, url: URL?) -> some View {
        Button {
            if let url { targetFolder = url }
        } label: {
            if url?.path == targetFolder.path { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
        .disabled(url == nil)
    }

    private func scanUsage() {
        Task { await analyzer.analyzeFolderSpace(at: targetFolder) }
    }

    private func scanDuplicates() {
        let minBytes = minSizeFilterMB == 0 ? Int64(1024) : Int64(minSizeFilterMB) * 1024 * 1024
        Task { await analyzer.scanForDuplicates(in: targetFolder, minimumSizeBytes: minBytes) }
    }

    // MARK: Usage

    private var usagePage: some View {
        VStack(spacing: 12) {
            if analyzer.isAnalyzingSpace {
                progressState("Đang tính dung lượng…")
            } else {
                let scanned = analyzer.currentAnalyzedFolder?.path == targetFolder.path
                UtilityWorkspace(isEmpty: analyzer.diskUsageItems.isEmpty, emptyIcon: scanned ? "folder" : "chart.bar.xaxis",
                                 emptyTitle: scanned ? "Không có gì để hiển thị" : "Xem thư mục nào chiếm nhiều dung lượng",
                                 emptyMessage: scanned ? "Thư mục trống, hoặc app chưa được cấp quyền đọc thư mục này (Cài đặt hệ thống › Quyền riêng tư)." :
                                    "Chọn thư mục ở trên rồi bấm “Quét dung lượng”.") {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(analyzer.diskUsageItems) { item in
                                usageRow(item)
                                Divider().opacity(0.5)
                            }
                        }
                    }
                }
            }
            UtilityFooter(status: analyzer.diskUsageItems.isEmpty ? (analyzer.currentAnalyzedFolder == nil ? "Chưa quét" : "0 mục") :
                            "\(analyzer.diskUsageItems.count) mục · tổng \(ByteCountFormatter.string(fromByteCount: analyzer.totalScannedBytes, countStyle: .file))") {
                Button {
                    scanUsage()
                } label: {
                    Label("Quét dung lượng", systemImage: "arrow.clockwise")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 36))
                .disabled(analyzer.isAnalyzingSpace)
            }
        }
    }

    private func usageRow(_ item: DiskUsageEntry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.isDirectory ? "folder.fill" : "doc.fill")
                .font(.system(size: 14))
                .foregroundStyle(item.isDirectory ? Color.orange : Color.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(item.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    if item.isDirectory {
                        Text("\(item.childCount) mục")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text(item.formattedSize)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(colorForTint(item.colorTint))
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.12))
                        Capsule().fill(colorForTint(item.colorTint))
                            .frame(width: max(4, geo.size.width * CGFloat(item.fractionOfTotal)))
                    }
                }
                .frame(height: 4)
            }
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(TransToolsActionButtonStyle(height: 28))
            .help("Hiện trong Finder")
            Button {
                try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                scanUsage()
            } label: {
                Image(systemName: "trash").foregroundStyle(.red)
            }
            .buttonStyle(TransToolsActionButtonStyle(height: 28))
            .help("Bỏ vào Thùng rác")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: Duplicates

    private var duplicatesPage: some View {
        VStack(spacing: 12) {
            if analyzer.isScanningDuplicates {
                progressState("Đang so khớp nội dung từng file…")
            } else {
                UtilityWorkspace(isEmpty: analyzer.duplicateGroups.isEmpty, emptyIcon: "doc.on.doc",
                                 emptyTitle: analyzer.statusMessage.isEmpty ? "Tìm file lưu trùng nhiều bản" : analyzer.statusMessage,
                                 emptyMessage: "So khớp theo nội dung (SHA-256). Bản gốc luôn được giữ, bản sao chỉ chuyển vào Thùng rác.") {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(analyzer.duplicateGroups) { group in
                                duplicateGroupView(group)
                                Divider().opacity(0.5)
                            }
                        }
                    }
                }
            }
            UtilityFooter(status: analyzer.duplicateGroups.isEmpty ? "Chưa quét" :
                            "\(analyzer.duplicateGroups.count) nhóm · có thể giải phóng \(ByteCountFormatter.string(fromByteCount: analyzer.totalWastedDuplicateBytes, countStyle: .file))") {
                if !analyzer.duplicateGroups.isEmpty {
                    Button("Chọn tất cả") { analyzer.selectAllDuplicates() }
                        .buttonStyle(TransToolsActionButtonStyle())
                    Button("Bỏ chọn") { analyzer.deselectAll() }
                        .buttonStyle(TransToolsActionButtonStyle())
                    Button {
                        let result = analyzer.cleanSelectedDuplicates()
                        manager.notify("Đã chuyển \(result.deletedCount) bản sao vào Thùng rác.")
                    } label: {
                        Label("Xoá bản sao", systemImage: "trash")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 36))
                    .help("Chuyển các bản sao đã chọn vào Thùng rác (giữ nguyên bản gốc)")
                }
                Button {
                    scanDuplicates()
                } label: {
                    Label(analyzer.duplicateGroups.isEmpty ? "Quét file trùng" : "Quét lại", systemImage: "sparkles")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: analyzer.duplicateGroups.isEmpty, height: analyzer.duplicateGroups.isEmpty ? 36 : 32))
                .disabled(analyzer.isScanningDuplicates)
            }
        }
    }

    private func duplicateGroupView(_ group: DuplicateGroup) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(group.files.first?.name ?? "File")
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text(group.formattedSize)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(group.files.count) bản · thừa \(group.formattedWastedSize)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            ForEach(group.files) { file in
                HStack(spacing: 8) {
                    Toggle("", isOn: Binding(
                        get: { file.isSelected },
                        set: { newVal in
                            if let gIdx = analyzer.duplicateGroups.firstIndex(where: { $0.id == group.id }),
                               let fIdx = analyzer.duplicateGroups[gIdx].files.firstIndex(where: { $0.id == file.id }) {
                                analyzer.duplicateGroups[gIdx].files[fIdx].isSelected = newVal
                            }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                    .disabled(file.isOriginal)
                    Text((file.path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 11.5))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(file.isSelected ? Color.red : Color.primary)
                    Spacer(minLength: 8)
                    Text(file.modifiedDate.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text(file.isOriginal ? "Bản gốc" : "Bản sao")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((file.isOriginal ? TransToolsTheme.accent : Color.orange).opacity(0.14), in: Capsule())
                        .foregroundStyle(file.isOriginal ? TransToolsTheme.accent : Color.orange)
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([file.url])
                    } label: {
                        Image(systemName: "magnifyingglass").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .help("Hiện trong Finder")
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func progressState(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func colorForTint(_ tint: String) -> Color {
        switch tint {
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        default: return TransToolsTheme.accent
        }
    }
}

// MARK: - 2. Image Tools Section (Photo Studio Pro)

private struct ImageToolsSectionView: View {
    @ObservedObject var processor: MacMediaAndPDFProcessor
    @ObservedObject var manager: MacUtilitiesManager
    @State private var selectedPreviewURL: URL?

    var body: some View {
        VStack(spacing: 12) {
        HStack(alignment: .top, spacing: 14) {
            // Left: Photo Studio Settings Inspector
            VStack(alignment: .leading, spacing: 12) {
                // Visual Format Selector Pills
                VStack(alignment: .leading, spacing: 6) {
                    Text("Định dạng đầu ra")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach(ImageOutputFormat.allCases) { fmt in
                            let active = processor.imageFormat == fmt
                            Button {
                                processor.imageFormat = fmt
                            } label: {
                                Text(fmt.rawValue.uppercased())
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .foregroundStyle(active ? Color.white : Color.primary)
                                    .background(
                                        active ? AnyShapeStyle(TransToolsTheme.accentGradient) : AnyShapeStyle(Color.primary.opacity(0.06)),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if processor.imageFormat == .jpeg || processor.imageFormat == .heic {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Chất lượng nén tối ưu")
                                .font(.system(size: 11.5, weight: .semibold))
                            Spacer()
                            Text("\(Int(round(processor.imageQuality * 100)))%")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(TransToolsTheme.accent)
                        }
                        Slider(value: $processor.imageQuality, in: 0.15...1.0, step: 0.05)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Kích thước ảnh xuất (Resize Preset)")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.secondary)
                    TransToolsPickerMenu(title: "Kích thước", selection: $processor.imageResizePreset,
                                         current: processor.imageResizePreset.title, fill: true) {
                        ForEach(ImageResizePreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Chèn chữ ký / Đóng dấu bản quyền (Watermark)", isOn: $processor.imageWatermarkEnabled)
                        .font(.system(size: 12, weight: .semibold))

                    if processor.imageWatermarkEnabled {
                        TextField("Nội dung đóng dấu (VD: © Studio / Tên thương hiệu)", text: $processor.imageWatermarkText)
                            .textFieldStyle(.plain)
                            .transToolsControlBox(height: 32)
                    }

                    Toggle("Khung viền thông số máy ảnh (Polaroid EXIF Frame)", isOn: $processor.imageEXIFFrameEnabled)
                        .font(.system(size: 12, weight: .semibold))
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Ghép ảnh Collage & Contact Sheet", systemImage: "rectangle.split.2x2.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(TransToolsTheme.accent)
                        Spacer()
                    }
                    TransToolsPickerMenu(title: "Bố cục Collage", selection: $processor.collageLayout,
                                         current: ["horizontal": "Ghép ngang (Horizontal Strip)", "vertical": "Ghép dọc (Vertical Strip)"][processor.collageLayout] ?? "Lưới tự động (Grid 2×2 / 3×3)",
                                         fill: true) {
                        Text("Lưới tự động (Grid 2×2 / 3×3)").tag("grid")
                        Text("Ghép ngang (Horizontal Strip)").tag("horizontal")
                        Text("Ghép dọc (Vertical Strip)").tag("vertical")
                    }
                    TransToolsFlowLayout(spacing: 8) {
                        Button {
                            Task { await processor.createPhotoCollage() }
                        } label: {
                            Label("Ghép Collage", systemImage: "rectangle.split.2x2")
                                .fixedSize()
                        }
                        .buttonStyle(TransToolsActionButtonStyle(height: 32))
                        .disabled(processor.imageInputURLs.count < 2 || processor.isProcessingImages)

                        Button {
                            Task { await processor.createContactSheetPDF() }
                        } label: {
                            Label("Trang PDF", systemImage: "doc.richtext")
                                .fixedSize()
                        }
                        .buttonStyle(TransToolsActionButtonStyle(height: 32))
                        .disabled(processor.imageInputURLs.isEmpty || processor.isProcessingImages)
                        .help("Tạo trang Contact Sheet PDF từ danh sách ảnh")
                    }
                }
                .padding(11)
                .background(TransToolsTheme.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(width: 300)
            .utilityCard()

            // Right: Live Photo Preview Stage + Image Queue
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TransToolsSectionHeader(
                        title: processor.imageInputURLs.isEmpty ? "Ảnh" : "\(processor.imageInputURLs.count) ảnh",
                        subtitle: nil,
                        icon: "photo.stack.fill"
                    ) {
                        HStack(spacing: 8) {
                            Button {
                                manager.syncFromFinder()
                                let imgs = manager.currentFinderSelection.filter {
                                    ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "bmp"].contains($0.pathExtension.lowercased())
                                }
                                for img in imgs where !processor.imageInputURLs.contains(img) {
                                    processor.imageInputURLs.append(img)
                                }
                                if selectedPreviewURL == nil { selectedPreviewURL = processor.imageInputURLs.first }
                            } label: {
                                Label("Lấy từ Finder", systemImage: "hand.point.up.left.fill")
                            }
                            .buttonStyle(TransToolsActionButtonStyle(height: 28))
                            .help("Lấy các ảnh đang được chọn trong cửa sổ Finder")

                            Button {
                                pickImages()
                            } label: {
                                Label("Thêm ảnh…", systemImage: "plus")
                            }
                            .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 28))

                            Button {
                                ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate()
                            } label: {
                                Label("Chụp màn hình", systemImage: "camera.viewfinder")
                            }
                            .buttonStyle(TransToolsActionButtonStyle(height: 28))
                            .help("Chụp màn hình và mở bàn vẽ chú thích ảnh")

                            if !processor.imageInputURLs.isEmpty {
                                Button {
                                    processor.imageInputURLs.removeAll()
                                    processor.imageResults.removeAll()
                                    selectedPreviewURL = nil
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(TransToolsActionButtonStyle(height: 28))
                                .help("Xóa toàn bộ ảnh trong danh sách")
                            }
                        }
                    }
                    .help("Chọn ảnh để xem trước độ nét, thông số EXIF và chấm sao (đồng bộ Finder Tags)")
                }

                if processor.imageInputURLs.isEmpty {
                    VStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(TransToolsTheme.accent.opacity(0.12))
                                .frame(width: 56, height: 56)
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(TransToolsTheme.accent)
                        }
                        Text("Kéo thả ảnh (HEIC, PNG, JPG, WebP, TIFF) vào đây")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(TransToolsTheme.accent.opacity(0.30), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                    )
                    .help("Hỗ trợ nén hàng loạt giảm tới 80% dung lượng, đổi định dạng tức thì, ghép Collage, đóng khung thông số máy ảnh EXIF và chấm sao chọn ảnh.")
                    .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                        handleFileDrop(providers) { urls in
                            for u in urls where !processor.imageInputURLs.contains(u) {
                                processor.imageInputURLs.append(u)
                            }
                            if selectedPreviewURL == nil { selectedPreviewURL = processor.imageInputURLs.first }
                        }
                    }
                } else {
                    // Live Selected Image Spotlight Card
                    if let activeURL = selectedPreviewURL ?? processor.imageInputURLs.first,
                       let nsImg = NSImage(contentsOf: activeURL) {
                        HStack(spacing: 14) {
                            Image(nsImage: nsImg)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 150, height: 105)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .shadow(color: .black.opacity(0.20), radius: 6, y: 2)

                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(activeURL.lastPathComponent)
                                        .font(.system(size: 13.5, weight: .bold))
                                        .lineLimit(1)
                                    Spacer()
                                    TransToolsStudioBadge(
                                        title: activeURL.pathExtension.uppercased(),
                                        icon: "camera.aperture",
                                        tint: TransToolsTheme.accent
                                    )
                                }

                                Text(MacMediaAndPDFProcessor.readEXIFSummary(from: activeURL) ?? "\(Int(nsImg.size.width)) × \(Int(nsImg.size.height)) px")
                                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)

                                HStack(spacing: 8) {
                                    Button {
                                        NSWorkspace.shared.open(activeURL)
                                    } label: {
                                        Label("Xem lớn", systemImage: "arrow.up.left.and.arrow.down.right")
                                    }
                                    .buttonStyle(TransToolsActionButtonStyle(height: 26))

                                    Button {
                                        NSWorkspace.shared.activateFileViewerSelecting([activeURL])
                                    } label: {
                                        Label("Mở Finder", systemImage: "folder")
                                    }
                                    .buttonStyle(TransToolsActionButtonStyle(height: 26))
                                }
                                .padding(.top, 2)
                            }
                        }
                        .padding(12)
                        .background(
                            LinearGradient(
                                colors: [TransToolsTheme.accent.opacity(0.10), Color(nsColor: .textBackgroundColor).opacity(0.7)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(TransToolsTheme.accent.opacity(0.28), lineWidth: 1)
                        )
                    }

                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(processor.imageInputURLs, id: \.self) { url in
                                imageRowView(for: url)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                        handleFileDrop(providers) { urls in
                            for u in urls where !processor.imageInputURLs.contains(u) {
                                processor.imageInputURLs.append(u)
                            }
                            if selectedPreviewURL == nil { selectedPreviewURL = processor.imageInputURLs.first }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .utilityCard()
        }

            UtilityFooter(status: processor.imageInputURLs.isEmpty ? "Chưa có ảnh" :
                            "\(processor.imageInputURLs.count) ảnh · xuất sang \(processor.imageFormat.rawValue.uppercased())") {
                if let outDir = processor.lastImageOutputDirectory {
                    Button {
                        NSWorkspace.shared.open(outDir)
                    } label: {
                        Label("Mở thư mục", systemImage: "folder")
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                }
                Button {
                    Task { await processor.processBatchImages() }
                } label: {
                    Label(processor.isProcessingImages ? "Đang xử lý ảnh…" :
                            (processor.imageInputURLs.isEmpty ? "Xuất ảnh" : "Xuất \(processor.imageInputURLs.count) ảnh"),
                          systemImage: "sparkles")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 36))
                .disabled(processor.imageInputURLs.isEmpty || processor.isProcessingImages)
            }
        }
    }

    private func imageRowView(for url: URL) -> some View {
        let result = processor.imageResults.first { $0.sourceURL == url }
        let stars = manager.photoRating(for: url)
        let subText = MacMediaAndPDFProcessor.readEXIFSummary(from: url) ?? url.deletingLastPathComponent().path
        let isSelected = (selectedPreviewURL ?? processor.imageInputURLs.first) == url

        return HStack(spacing: 12) {
            if let thumb = NSImage(contentsOf: url) {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(TransToolsTheme.accent.opacity(0.12))
                        .frame(width: 44, height: 44)
                    Image(systemName: "photo")
                        .foregroundStyle(TransToolsTheme.accent)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(url.lastPathComponent)
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)
                Text(subText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { index in
                    Button {
                        let next = (stars == index) ? 0 : index
                        manager.setPhotoRating(for: url, stars: next)
                    } label: {
                        Image(systemName: index <= stars ? "star.fill" : "star")
                            .font(.system(size: 11.5))
                            .foregroundStyle(index <= stars ? Color.yellow : Color.secondary.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                    .help("Đánh dấu \(index) sao (đồng bộ Finder Tag)")
                }
            }
            if let result {
                let fmt = ByteCountFormatter()
                let savedLabel = result.savedPercent >= 0 ? "-\(result.savedPercent)%" : "+\(abs(result.savedPercent))%"
                Text("\(fmt.string(fromByteCount: result.originalBytes)) → \(fmt.string(fromByteCount: result.outputBytes)) (\(savedLabel))")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(TransToolsTheme.accent.opacity(0.14), in: Capsule())
                    .foregroundStyle(TransToolsTheme.accent)

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([result.outputURL])
                } label: {
                    Image(systemName: "magnifyingglass.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(TransToolsTheme.accent)
                }
                .buttonStyle(.plain)
                .help("Xem trong Finder")
            }
            Button {
                processor.imageInputURLs.removeAll { $0 == url }
                if selectedPreviewURL == url {
                    selectedPreviewURL = processor.imageInputURLs.first
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(
            isSelected ? TransToolsTheme.accent.opacity(0.10) : Color(nsColor: .textBackgroundColor).opacity(0.65),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? TransToolsTheme.accent.opacity(0.40) : Color.primary.opacity(0.06), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            selectedPreviewURL = url
        }
    }

    private func pickImages() {
        let panel = NSOpenPanel()
        panel.title = "Chọn ảnh cần xử lý"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for u in panel.urls where !processor.imageInputURLs.contains(u) {
                processor.imageInputURLs.append(u)
            }
            if selectedPreviewURL == nil {
                selectedPreviewURL = processor.imageInputURLs.first
            }
        }
    }
}

// MARK: - 3. PDF Tools Section

private struct PDFToolsSectionView: View {
    @ObservedObject var processor: MacMediaAndPDFProcessor
    @ObservedObject var manager: MacUtilitiesManager

    var body: some View {
        VStack(spacing: 12) {
        HStack(alignment: .top, spacing: 14) {
            // Left: PDF Operation Controls
            VStack(alignment: .leading, spacing: 14) {
                ForEach(PDFToolOperation.allCases) { op in
                    let isSelected = processor.pdfOperation == op
                    Button {
                        processor.pdfOperation = op
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: op.icon)
                                .frame(width: 20)
                            Text(op.title)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                            }
                        }
                        .padding(10)
                        .foregroundStyle(isSelected ? Color.white : .primary)
                        .background(
                            isSelected ? TransToolsTheme.accent : Color.secondary.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }

                if processor.pdfOperation == .extractRange {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Khoảng trang cần lấy (VD: 1-3, 5, 8-10):")
                            .font(.caption.weight(.semibold))
                        TextField("1-3, 5", text: $processor.pdfExtractRangeText)
                            .textFieldStyle(.roundedBorder)
                    }
                } else if processor.pdfOperation == .compress {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Mức chất lượng ảnh PDF:")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text("\(Int(round(processor.pdfCompressQuality * 100)))%")
                                .font(.caption.monospacedDigit())
                        }
                        Slider(value: $processor.pdfCompressQuality, in: 0.30...0.90, step: 0.05)
                    }
                } else if processor.pdfOperation == .watermark {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nội dung đóng dấu chìm (Watermark):")
                            .font(.caption.weight(.semibold))
                        TextField("CONFIDENTIAL · TransTools", text: $processor.pdfWatermarkText)
                            .textFieldStyle(.roundedBorder)
                    }
                } else if processor.pdfOperation == .documentsToPDF {
                    Text("Hỗ trợ chuyển đổi Word (.docx, .doc), RTF, Markdown (.md), Text (.txt), HTML và Hình ảnh sang chuẩn PDF.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(width: 300)
            .utilityCard()

            // Right: PDF File List & Reordering
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(processor.pdfInputURLs.isEmpty ? "Tài liệu" : "\(processor.pdfInputURLs.count) tài liệu", systemImage: "doc.on.doc")
                        .font(.headline)
                        .foregroundStyle(TransToolsTheme.accent)
                    Spacer()

                    Button {
                        manager.syncFromFinder()
                        let allowed = ["pdf", "docx", "doc", "rtf", "txt", "md", "html", "png", "jpg", "jpeg", "heic"]
                        let docs = manager.currentFinderSelection.filter { allowed.contains($0.pathExtension.lowercased()) }
                        for p in docs where !processor.pdfInputURLs.contains(p) {
                            processor.pdfInputURLs.append(p)
                        }
                    } label: {
                        Label("Lấy từ Finder", systemImage: "hand.point.up.left.fill")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))

                    Button {
                        pickPDFs()
                    } label: {
                        Label("Thêm file…", systemImage: "plus")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))

                    if !processor.pdfInputURLs.isEmpty {
                        Button {
                            processor.pdfInputURLs.removeAll()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(TransToolsActionButtonStyle(height: 28))
                    }
                }

                if processor.pdfInputURLs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 34))
                            .foregroundStyle(TransToolsTheme.accent.opacity(0.7))
                        Text("Kéo thả các file PDF hoặc Tài liệu (.docx, .rtf, .md, .txt, .html, ảnh) vào đây để ghép nối, tách trang, nén dung lượng, đóng dấu Watermark hoặc chuyển sang PDF.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 440)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(TransToolsTheme.accent.opacity(0.28), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    )
                    .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                        handleFileDrop(providers) { urls in
                            for u in urls where !processor.pdfInputURLs.contains(u) {
                                processor.pdfInputURLs.append(u)
                            }
                        }
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(Array(processor.pdfInputURLs.enumerated()), id: \.element) { idx, url in
                                let pageCount = PDFDocument(url: url)?.pageCount ?? 0
                                HStack(spacing: 10) {
                                    Text("#\(idx + 1)")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(TransToolsTheme.accent)
                                        .frame(width: 28)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(url.lastPathComponent)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        Text(pageCount > 0 ? "\(pageCount) trang · \(url.deletingLastPathComponent().lastPathComponent)" : url.deletingLastPathComponent().lastPathComponent)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Button {
                                        guard idx > 0 else { return }
                                        processor.pdfInputURLs.swapAt(idx, idx - 1)
                                    } label: {
                                        Image(systemName: "arrow.up")
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == 0)

                                    Button {
                                        guard idx < processor.pdfInputURLs.count - 1 else { return }
                                        processor.pdfInputURLs.swapAt(idx, idx + 1)
                                    } label: {
                                        Image(systemName: "arrow.down")
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == processor.pdfInputURLs.count - 1)

                                    Button {
                                        processor.pdfInputURLs.remove(at: idx)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(10)
                                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                        handleFileDrop(providers) { urls in
                            for u in urls where !processor.pdfInputURLs.contains(u) {
                                processor.pdfInputURLs.append(u)
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .utilityCard()
        }

            UtilityFooter(status: processor.pdfInputURLs.isEmpty ? "Chưa có tài liệu" :
                            "\(processor.pdfInputURLs.count) tài liệu · \(processor.pdfOperation.title)") {
                if let outURL = processor.lastPDFOutputURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([outURL])
                    } label: {
                        Label("Hiện kết quả", systemImage: "folder")
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                }
                Button {
                    Task { await processor.processPDFOperation() }
                } label: {
                    Label(processor.isProcessingPDF ? "Đang xử lý PDF…" : "Thực hiện", systemImage: "play.fill")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 36))
                .disabled(processor.pdfInputURLs.isEmpty || processor.isProcessingPDF)
            }
        }
    }

    private func pickPDFs() {
        let panel = NSOpenPanel()
        panel.title = "Chọn file PDF hoặc Tài liệu (.docx, .rtf, .md, .txt, ảnh)"
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for u in panel.urls where !processor.pdfInputURLs.contains(u) {
                processor.pdfInputURLs.append(u)
            }
        }
    }
}

// MARK: - 4. Video & Audio Tools Section

private struct MediaToolsSectionView: View {
    @ObservedObject var processor: MacMediaAndPDFProcessor
    @ObservedObject var manager: MacUtilitiesManager

    var body: some View {
        VStack(spacing: 12) {
        HStack(alignment: .top, spacing: 14) {
            // Left: Media Operation Picker
            VStack(alignment: .leading, spacing: 14) {
                ForEach(MediaToolOperation.allCases) { op in
                    let isSelected = processor.mediaOperation == op
                    Button {
                        processor.mediaOperation = op
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: op.icon)
                                .frame(width: 20)
                            Text(op.title)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                            }
                        }
                        .padding(10)
                        .foregroundStyle(isSelected ? Color.white : .primary)
                        .background(
                            isSelected ? TransToolsTheme.accent : Color.secondary.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Khuếch đại âm lượng (Volume):")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Text("\(Int(round(processor.mediaVolumeBoost * 100)))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(TransToolsTheme.accent)
                    }
                    Slider(value: $processor.mediaVolumeBoost, in: 0.5...2.0, step: 0.1)
                }

                if processor.mediaOperation == .createGIF {
                    HStack {
                        Text("Tốc độ khung hình (FPS):")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        TransToolsPickerMenu(title: "FPS", selection: $processor.gifFPS,
                                             current: "\(processor.gifFPS) FPS", size: .compact) {
                            Text("8 FPS").tag(8)
                            Text("10 FPS").tag(10)
                            Text("12 FPS").tag(12)
                            Text("15 FPS").tag(15)
                        }
                    }
                    HStack {
                        Text("Chiều rộng ảnh GIF:")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        TransToolsPickerMenu(title: "Chiều rộng", selection: $processor.gifWidth,
                                             current: "\(processor.gifWidth) px", size: .compact) {
                            Text("360 px").tag(360)
                            Text("480 px").tag(480)
                            Text("640 px").tag(640)
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(width: 300)
            .utilityCard()

            // Right: Media File & Timeline Range or Audio Join Queue
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(
                        processor.mediaOperation == .joinAudio
                            ? "Danh sách file Âm thanh cần ghép (\(processor.audioJoinURLs.count))"
                            : "File Video / Audio nguồn",
                        systemImage: processor.mediaOperation == .joinAudio ? "waveform.badge.plus" : "play.rectangle.on.rectangle"
                    )
                    .font(.headline)
                    .foregroundStyle(TransToolsTheme.accent)
                    Spacer()
                    Button {
                        manager.syncFromFinder()
                        if processor.mediaOperation == .joinAudio {
                            for u in manager.currentFinderSelection where !processor.audioJoinURLs.contains(u) {
                                processor.audioJoinURLs.append(u)
                            }
                        } else if let first = manager.currentFinderSelection.first {
                            processor.mediaInputURL = first
                        }
                    } label: {
                        Label("Lấy từ Finder", systemImage: "hand.point.up.left.fill")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))

                    Button {
                        pickMediaFile()
                    } label: {
                        Label(processor.mediaOperation == .joinAudio ? "Thêm nhạc…" : "Chọn file…", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))

                    if processor.mediaOperation == .joinAudio && !processor.audioJoinURLs.isEmpty {
                        Button {
                            processor.audioJoinURLs.removeAll()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(TransToolsActionButtonStyle(height: 28))
                    }
                }

                if processor.mediaOperation == .joinAudio {
                    if processor.audioJoinURLs.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "waveform.badge.plus")
                                .font(.system(size: 34))
                                .foregroundStyle(TransToolsTheme.accent.opacity(0.7))
                            Text("Kéo thả từ 2 file âm thanh (.mp3, .m4a, .wav) trở lên vào đây để ghép nối tuần tự thành 1 file M4A duy nhất.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 440)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(TransToolsTheme.accent.opacity(0.28), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        )
                        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                            handleFileDrop(providers) { urls in
                                for u in urls where !processor.audioJoinURLs.contains(u) {
                                    processor.audioJoinURLs.append(u)
                                }
                            }
                        }
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(Array(processor.audioJoinURLs.enumerated()), id: \.element) { idx, url in
                                    HStack(spacing: 10) {
                                        Text("#\(idx + 1)")
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundStyle(TransToolsTheme.accent)
                                            .frame(width: 26)
                                        Image(systemName: "music.note")
                                            .foregroundStyle(TransToolsTheme.accent)
                                        Text(url.lastPathComponent)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .lineLimit(1)
                                        Spacer()
                                        Button {
                                            guard idx > 0 else { return }
                                            processor.audioJoinURLs.swapAt(idx, idx - 1)
                                        } label: {
                                            Image(systemName: "arrow.up")
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(idx == 0)

                                        Button {
                                            guard idx < processor.audioJoinURLs.count - 1 else { return }
                                            processor.audioJoinURLs.swapAt(idx, idx + 1)
                                        } label: {
                                            Image(systemName: "arrow.down")
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(idx == processor.audioJoinURLs.count - 1)

                                        Button {
                                            processor.audioJoinURLs.remove(at: idx)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(10)
                                    .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else if let mediaURL = processor.mediaInputURL {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Image(systemName: "film.circle.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(TransToolsTheme.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(mediaURL.lastPathComponent)
                                    .font(.headline)
                                Text("Thời lượng tổng: \(formatSeconds(processor.mediaDurationSeconds)) · \(mediaURL.deletingLastPathComponent().path)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Đổi file khác") {
                                pickMediaFile()
                            }
                            .buttonStyle(TransToolsActionButtonStyle(height: 28))
                        }
                        .padding(12)
                        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                        if processor.mediaDurationSeconds > 0 {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Chọn khoảng thời gian cần cắt / xử lý")
                                    .font(.subheadline.weight(.semibold))

                                HStack {
                                    Text("Bắt đầu: \(formatSeconds(processor.trimStartSeconds))")
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .frame(width: 130, alignment: .leading)
                                    Slider(
                                        value: $processor.trimStartSeconds,
                                        in: 0...max(0.1, processor.mediaDurationSeconds - 0.2)
                                    )
                                }

                                HStack {
                                    Text("Kết thúc: \(formatSeconds(processor.trimEndSeconds))")
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .frame(width: 130, alignment: .leading)
                                    Slider(
                                        value: $processor.trimEndSeconds,
                                        in: min(processor.trimStartSeconds + 0.2, processor.mediaDurationSeconds)...max(0.5, processor.mediaDurationSeconds)
                                    )
                                }

                                HStack {
                                    Text("Độ dài đoạn được chọn: \(formatSeconds(max(0, processor.trimEndSeconds - processor.trimStartSeconds)))")
                                        .font(.caption)
                                        .foregroundStyle(TransToolsTheme.accent)
                                    Spacer()
                                    Button("Chọn toàn bộ") {
                                        processor.trimStartSeconds = 0
                                        processor.trimEndSeconds = processor.mediaDurationSeconds
                                    }
                                    .buttonStyle(TransToolsActionButtonStyle(height: 26))
                                }
                            }
                            .padding(14)
                            .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        }
                        Spacer()
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "video.badge.plus")
                            .font(.system(size: 34))
                            .foregroundStyle(TransToolsTheme.accent.opacity(0.7))
                        Text("Kéo thả một file Video (.mp4, .mov) hoặc Audio (.mp3, .m4a, .wav) vào đây để cắt đoạn, tách nhạc MP3 hoặc tạo ảnh động GIF.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 440)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(TransToolsTheme.accent.opacity(0.28), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    )
                    .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                        handleFileDrop(providers) { urls in
                            if let first = urls.first {
                                processor.mediaInputURL = first
                            }
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .utilityCard()
        }

            let canRunMedia = processor.mediaOperation == .joinAudio
                ? processor.audioJoinURLs.count >= 2
                : processor.mediaInputURL != nil
            UtilityFooter(status: processor.mediaOperation.title) {
                if let outURL = processor.lastMediaOutputURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([outURL])
                    } label: {
                        Label("Mở Finder", systemImage: "folder")
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                }
                Button {
                    Task { await processor.processMediaOperation() }
                } label: {
                    Label(processor.isProcessingMedia ? "Đang xử lý…" : "Xuất file", systemImage: "sparkles")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 36))
                .disabled(!canRunMedia || processor.isProcessingMedia)
            }
        }
    }

    private func pickMediaFile() {
        let panel = NSOpenPanel()
        panel.title = processor.mediaOperation == .joinAudio ? "Chọn các file Âm thanh cần ghép" : "Chọn file Video hoặc Âm thanh"
        panel.allowedContentTypes = [.movie, .video, .audio, .mpeg4Movie, .quickTimeMovie, .mp3, .wav]
        panel.allowsMultipleSelection = processor.mediaOperation == .joinAudio
        if panel.runModal() == .OK {
            if processor.mediaOperation == .joinAudio {
                for u in panel.urls where !processor.audioJoinURLs.contains(u) {
                    processor.audioJoinURLs.append(u)
                }
            } else if let url = panel.url {
                processor.mediaInputURL = url
            }
        }
    }

    private func formatSeconds(_ value: Double) -> String {
        let total = max(0, Int(round(value)))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

// MARK: - 5. Drop Tray & System Controls Section

private struct DropTrayAndControlSectionView: View {
    enum Mode { case tray, controls, notes }
    @ObservedObject var manager: MacUtilitiesManager
    @ObservedObject var processor: MacMediaAndPDFProcessor
    let mode: Mode
    @State private var newChecklistTitle: String = ""
    @State private var controlsWidth: CGFloat = 0

    var body: some View {
        switch mode {
        case .tray: trayPage
        case .controls: controlsPage
        case .notes: notesPage
        }
    }

    // MARK: Drop tray

    private var trayPage: some View {
        VStack(spacing: 12) {
            DropTrayGridListView(manager: manager)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            UtilityFooter(status: manager.dropTrayItems.isEmpty ? "Khay trống" : "\(manager.dropTrayItems.count) file trong khay") {
                Button {
                    manager.toggleFloatingDropTray()
                } label: {
                    Label(manager.isFloatingDropTrayVisible ? "Ẩn khay nổi" : "Ghim khay nổi", systemImage: "pip.enter")
                }
                .buttonStyle(TransToolsActionButtonStyle())

                if !manager.dropTrayItems.isEmpty {
                    Menu {
                        Button("Đổi tên hàng loạt") {
                            manager.renameFiles = manager.dropTrayItems
                            manager.selectedTool = .rename
                        }
                        Button("Xử lý ảnh") {
                            processor.imageInputURLs = manager.dropTrayItems
                            manager.selectedTool = .images
                        }
                        Button("Ghép PDF") {
                            processor.pdfInputURLs = manager.dropTrayItems.filter { $0.pathExtension.lowercased() == "pdf" }
                            manager.selectedTool = .pdf
                        }
                        Divider()
                        Button("Xoá khay") { manager.clearDropTray() }
                    } label: {
                        Text("Gửi tới…")
                    }
                    .menuStyle(TransToolsDropdownMenuStyle())

                    Button {
                        manager.zipDropTrayItems()
                    } label: {
                        Label("Nén ZIP", systemImage: "doc.zipper")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 36))
                }
            }
        }
    }

    // MARK: Quick controls

    /// Three card columns from this width up, two below it.
    private static let controlsWideWidth: CGFloat = 1000

    private var controlsPage: some View {
        let wide = controlsWidth >= Self.controlsWideWidth
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                systemStatsRow(columns: wide ? 4 : 2)

                Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 14) {
                    if wide {
                        GridRow { keepAwakeCard; appearanceCard; quickActionsCard }
                        GridRow { windowSnapCard.gridCellColumns(2); networkCard }
                    } else {
                        GridRow { keepAwakeCard; appearanceCard }
                        GridRow { windowSnapCard.gridCellColumns(2) }
                        GridRow { networkCard; quickActionsCard }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { proxy in
                Color.clear
                    .onAppear { controlsWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, width in controlsWidth = width }
            })
            .padding(.bottom, 8)
        }
        .task {
            // CPU and RAM move constantly: keep the stat tiles live while the page is open.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { break }
                manager.refreshSystemSnapshot()
            }
        }
    }

    // MARK: Stats

    private func systemStatsRow(columns: Int) -> some View {
        let snap = manager.systemSnapshot
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: columns), spacing: 14) {
            ControlStatTile(icon: "cpu", color: .translate, title: "CPU",
                            value: "\(Int(snap.cpuUsagePercent.rounded()))%",
                            detail: "\(snap.cpuCoreCount) lõi",
                            fraction: snap.cpuUsagePercent / 100)
            ControlStatTile(icon: "memorychip", color: .reader, title: "Bộ nhớ",
                            value: "\(Int((snap.memoryUsageFraction * 100).rounded()))%",
                            detail: snap.memorySummaryText,
                            fraction: snap.memoryUsageFraction)
            ControlStatTile(icon: "internaldrive", color: .orange, title: "Ổ đĩa khởi động",
                            value: "\(Int((snap.diskUsageFraction * 100).rounded()))%",
                            detail: snap.diskSummaryText,
                            fraction: snap.diskUsageFraction)
            if snap.hasBattery {
                ControlStatTile(icon: batterySymbol(snap), color: .learning, title: "Pin",
                                value: "\(snap.batteryPercent)%",
                                detail: snap.isCharging ? "Đang sạc · \(snap.batteryTimeRemaining)" : snap.batteryTimeRemaining,
                                fraction: Double(snap.batteryPercent) / 100,
                                lowIsWarning: true)
            } else {
                ControlStatTile(icon: "clock", color: .learning, title: "Đã chạy",
                                value: snap.uptimeSummaryText,
                                detail: "Từ lần khởi động gần nhất",
                                fraction: nil)
            }
        }
    }

    private func batterySymbol(_ snap: MacSystemSnapshot) -> String {
        if snap.isCharging { return "battery.100percent.bolt" }
        switch snap.batteryPercent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    // MARK: Keep awake

    private var keepAwakeCard: some View {
        ControlCard(title: "CHỐNG NGỦ") {
            HStack(spacing: 12) {
                Image(systemName: manager.isKeepAwakeActive ? "cup.and.saucer.fill" : "moon.zzz")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(manager.isKeepAwakeActive ? Color.white : Color.secondary)
                    .frame(width: 40, height: 40)
                    .background(manager.isKeepAwakeActive ? AnyShapeStyle(TransToolsTheme.accentGradient) : AnyShapeStyle(Color.secondary.opacity(0.10)),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(manager.isKeepAwakeActive ? "Mac đang được giữ thức" : "Mac ngủ theo hệ thống")
                        .font(.system(size: 13, weight: .semibold))
                    Text(keepAwakeStatus)
                        .font(.system(size: 11.5))
                        .foregroundStyle(manager.isKeepAwakeActive ? TransToolsTheme.accent : .secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(
                    get: { manager.isKeepAwakeActive },
                    set: { _ in manager.toggleKeepAwake(duration: manager.keepAwakeDuration) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
            }

            Divider().opacity(0.6)

            VStack(alignment: .leading, spacing: 6) {
                Text("Thời lượng").font(.system(size: 11.5)).foregroundStyle(.secondary)
                TransToolsSegmented(selection: Binding(
                    get: { manager.keepAwakeDuration },
                    set: { duration in
                        // While active, a new duration restarts the timer from now.
                        if manager.isKeepAwakeActive {
                            manager.startKeepAwake(duration: duration)
                        } else {
                            manager.keepAwakeDuration = duration
                        }
                    }
                ), options: KeepAwakeDuration.allCases.map { ($0, keepAwakeShortTitle($0)) }, size: .compact)
            }

            Text("Giữ màn hình sáng khi trình chiếu, tải file hoặc họp. Tự tắt khi thoát ứng dụng.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var keepAwakeStatus: String {
        guard manager.isKeepAwakeActive else { return "Bật để màn hình không tắt" }
        let until = UserDefaults.standard.double(forKey: MacUtilitiesManager.keepAwakeUntilKey)
        guard manager.keepAwakeDuration != .indefinite, until > 0 else { return "Luôn bật cho tới khi bạn tắt" }
        return "Tự tắt lúc \(Date(timeIntervalSince1970: until).formatted(date: .omitted, time: .shortened))"
    }

    private func keepAwakeShortTitle(_ duration: KeepAwakeDuration) -> String {
        switch duration {
        case .indefinite: return "Luôn bật"
        case .minutes30: return "30 phút"
        case .hour1: return "1 giờ"
        case .hours2: return "2 giờ"
        }
    }

    // MARK: Appearance

    private var appearanceCard: some View {
        ControlCard(title: "GIAO DIỆN & ÂM THANH") {
            VStack(spacing: 4) {
                controlToggle("Chế độ tối", icon: "moon.fill", color: .indigo, isOn: manager.systemSnapshot.isDarkMode) { manager.toggleSystemDarkMode() }
                controlToggle("Tắt tiếng", icon: "speaker.slash.fill", color: .record, isOn: manager.systemSnapshot.isMuted) { manager.toggleSystemMute() }
                controlToggle("Hiện icon Desktop", icon: "menubar.dock.rectangle", color: .photos, isOn: manager.systemSnapshot.showDesktopIcons) { manager.toggleDesktopIcons() }
                controlToggle("Hiện file ẩn trong Finder", icon: "eye.fill", color: .utilities, isOn: manager.systemSnapshot.showHiddenFiles) { manager.toggleHiddenFiles() }
            }
        }
    }

    private func controlToggle(_ title: String, icon: String, color: FeatureColor, isOn: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            FeatureIcon(symbol: icon, color: color, size: 26)
                .saturation(isOn ? 1 : 0.15)
                .opacity(isOn ? 1 : 0.75)
            Text(title).font(.system(size: 12.5))
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { isOn }, set: { _ in action() }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .frame(height: 34)
    }

    // MARK: Quick actions

    private var quickActionsCard: some View {
        let volumes = manager.systemSnapshot.externalVolumes.count
        return ControlCard(title: "TÁC VỤ NHANH") {
            VStack(spacing: 6) {
                quickAction("Chụp vùng & chú thích", icon: "text.viewfinder") {
                    ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate(mode: .area)
                }
                quickAction("Khoá màn hình", icon: "lock.fill") {
                    manager.lockMacScreen()
                }
                quickAction(volumes > 0 ? "Đẩy \(volumes) ổ đĩa ngoài" : "Không có ổ đĩa ngoài", icon: "eject.fill") {
                    manager.ejectAllExternalVolumes()
                }
                .disabled(volumes == 0)
                quickAction("Làm mới số liệu", icon: "arrow.clockwise") {
                    manager.refreshSystemSnapshot()
                }
            }
        }
    }

    private func quickAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(TransToolsTheme.accent)
                    .frame(width: 18)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(TransToolsActionButtonStyle(height: 32))
    }

    // MARK: Window snap

    private var windowSnapCard: some View {
        ControlCard(title: "CHIA CỬA SỔ") {
            if let app = manager.lastActiveExternalApp {
                HStack(spacing: 6) {
                    if let icon = app.icon {
                        Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                    }
                    Text(app.localizedName ?? "Ứng dụng")
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(Color.secondary.opacity(0.08), in: Capsule())
            }
        } content: {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 140), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach([
                    WindowSnapPreset.leftHalf, .rightHalf, .topHalf, .bottomHalf,
                    .leftThird, .centerThird, .rightThird,
                    .topLeft, .topRight, .bottomLeft, .bottomRight,
                    .center80, .maximize
                ]) { preset in
                    WindowSnapTile(preset: preset) { manager.snapActiveWindow(preset) }
                }
            }
            Text(manager.lastActiveExternalApp == nil
                 ? "Mở một ứng dụng khác rồi quay lại đây để sắp xếp cửa sổ của nó."
                 : "Áp dụng cho cửa sổ trước của ứng dụng đang chọn. Cần quyền Trợ năng.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Network

    private var networkCard: some View {
        let snap = manager.systemSnapshot
        return ControlCard(title: "MẠNG & MÁY") {
            VStack(spacing: 6) {
                BalancedCopyableInfoRow(icon: "wifi", label: "IP nội bộ", value: snap.localIPAddress)
                BalancedCopyableInfoRow(icon: "point.3.connected.trianglepath.dotted", label: "Gateway", value: snap.gatewayIPAddress)
            }
            VStack(spacing: 0) {
                infoRow("Tên máy", snap.hostName)
                infoRow("macOS", macOSVersionText)
                infoRow("Đã chạy", snap.uptimeSummaryText)
            }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
        }
        .frame(height: 26)
    }

    private var macOSVersionText: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.patchVersion > 0 ? "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" : "\(v.majorVersion).\(v.minorVersion)"
    }

    // MARK: Quick notes

    private var notesPage: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .topLeading) {
                    if manager.quickStickyNoteText.isEmpty {
                        Text("Gõ nhanh ý tưởng, nội dung cần nhớ hoặc nháp văn bản…")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.secondary.opacity(0.6))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $manager.quickStickyNoteText)
                        .font(.system(size: 13))
                        .lineSpacing(3.5)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.secondary.opacity(0.14), lineWidth: 0.8))

                let words = manager.quickStickyNoteText.split(whereSeparator: \.isWhitespace).count
                UtilityFooter(status: "\(words) từ · \(manager.quickStickyNoteText.count) ký tự") {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(manager.quickStickyNoteText, forType: .string)
                    } label: {
                        Label("Sao chép", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                    .disabled(manager.quickStickyNoteText.isEmpty)
                    Button {
                        QuickNotePanelController.shared.toggle()
                    } label: {
                        Label(manager.isFloatingQuickNoteVisible ? "Ẩn cửa sổ nổi" : "Mở cửa sổ nổi", systemImage: "pip.enter")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 36))
                }
            }

            UtilityInspector {
                UtilitySettingGroup(title: "VIỆC CẦN LÀM") {
                    HStack(spacing: 6) {
                        TextField("Thêm việc…", text: $newChecklistTitle)
                            .textFieldStyle(.plain)
                            .transToolsControlBox(height: 28)
                            .onSubmit(addChecklistItem)
                        Button(action: addChecklistItem) {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 28))
                        .disabled(newChecklistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if manager.quickChecklistItems.isEmpty {
                        Text("Chưa có việc nào.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(manager.quickChecklistItems) { item in
                        HStack(spacing: 8) {
                            Button {
                                manager.toggleChecklistItem(item.id)
                            } label: {
                                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.isDone ? TransToolsTheme.accent : .secondary)
                            }
                            .buttonStyle(.plain)
                            Text(item.title)
                                .font(.system(size: 12))
                                .strikethrough(item.isDone)
                                .foregroundStyle(item.isDone ? .secondary : .primary)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                manager.removeChecklistItem(item.id)
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Xoá việc này")
                        }
                    }
                }

                if NSScreen.screens.count > 1 {
                    UtilitySettingGroup(title: "MÀN HÌNH CỦA DOCK GHI CHÚ") {
                        DockScreenPicker()
                    }
                }

                UtilitySettingGroup(title: "GHI CHÚ ĐÃ XOÁ (30 NGÀY)") {
                    DeletedNotesSection(manager: manager)
                }

                UtilitySettingGroup(title: "GHI CHÚ Ở CẠNH MÀN HÌNH") {
                    HStack {
                        Text("Bật").font(.system(size: 12.5))
                        Spacer()
                        Toggle("", isOn: $manager.notesEdgeEnabled)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .labelsHidden()
                    }
                    if manager.notesEdgeEnabled {
                        HStack {
                            Text("Cạnh").font(.system(size: 12)).foregroundStyle(.secondary)
                            Spacer()
                            TransToolsSegmented(selection: $manager.notesDockPosition,
                                                options: [(NotesDockPosition.left, "Trái"), (NotesDockPosition.right, "Phải")], size: .compact)
                        }
                        HStack {
                            Text("Hiện khi rê chuột").font(.system(size: 12)).foregroundStyle(.secondary)
                            Spacer()
                            TransToolsMenuPicker(title: "Độ trễ hover", selection: $manager.notesHoverDelay, options: [0.10, 0.20, 0.35],
                                                 label: { $0 < 0.15 ? "Nhanh" : ($0 < 0.3 ? "Chuẩn" : "Chậm") }, size: .compact)
                        }
                    }
                }
            }
        }
    }

    private func addChecklistItem() {
        manager.addChecklistItem(newChecklistTitle)
        newChecklistTitle = ""
    }
}

// MARK: - Quick controls parts

/// Card for the quick-controls grid; fills its grid cell so cards in a row share one height.
private struct ControlCard<Accessory: View, Content: View>: View {
    let title: String
    let accessory: () -> Accessory
    let content: () -> Content

    init(title: String, @ViewBuilder accessory: @escaping () -> Accessory, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.accessory = accessory
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                accessory()
            }
            .frame(minHeight: 22)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .utilityCard()
    }
}

extension ControlCard where Accessory == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, accessory: { EmptyView() }, content: content)
    }
}

/// One live system figure: icon, big value, detail line and a usage bar.
private struct ControlStatTile: View {
    let icon: String
    let color: FeatureColor
    let title: String
    let value: String
    let detail: String
    /// nil hides the usage bar.
    let fraction: Double?
    /// Battery-style figure: a low value is the warning, not a high one.
    var lowIsWarning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                FeatureIcon(symbol: icon, color: color, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 5) {
                if let fraction {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.12))
                            Capsule()
                                .fill(barColor(fraction))
                                .frame(width: max(4, proxy.size.width * min(1, max(0, fraction))))
                        }
                    }
                    .frame(height: 5)
                }
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .utilityCard()
        .animation(.easeInOut(duration: 0.35), value: value)
    }

    /// Accent normally; amber, then red, as the resource fills up (or, for a battery, runs low).
    private func barColor(_ fraction: Double) -> Color {
        switch lowIsWarning ? 1 - fraction : fraction {
        case 0.9...: return .red
        case 0.75...: return TransToolsTheme.gold
        default: return TransToolsTheme.accent
        }
    }
}

/// Window-snap preset drawn as a tiny screen with the target area filled in.
private struct WindowSnapTile: View {
    let preset: WindowSnapPreset
    let action: () -> Void
    @State private var hovered = false

    private static let screen = CGSize(width: 1200, height: 750)

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                GeometryReader { proxy in
                    let frame = preset.targetFrame(in: CGRect(origin: .zero, size: Self.screen), primaryScreenHeight: Self.screen.height)
                    let sx = proxy.size.width / Self.screen.width
                    let sy = proxy.size.height / Self.screen.height
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.secondary.opacity(0.10))
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(TransToolsTheme.accent.opacity(hovered ? 0.95 : 0.7))
                            .frame(width: max(0, frame.width * sx - 3), height: max(0, frame.height * sy - 3))
                            .offset(x: frame.minX * sx + 1.5, y: frame.minY * sy + 1.5)
                    }
                }
                .aspectRatio(16 / 10, contentMode: .fit)
                .frame(maxWidth: 64)

                Text(preset.title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background(hovered ? TransToolsTheme.accent.opacity(0.08) : Color.secondary.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(hovered ? TransToolsTheme.accent.opacity(0.35) : Color.secondary.opacity(0.10), lineWidth: 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.12), value: hovered)
        .help(preset.title)
    }
}

// MARK: - 8-Icon Quick Control Hub (Điều khiển nhanh, Chống ngủ, CPU/RAM, Mạng, Ổ đĩa, Pin, Cửa sổ, Chụp & Quay)

struct BalancedCopyableInfoRow: View {
    let icon: String
    let label: String
    let value: String
    var monospaced: Bool = true
    @State private var copied: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11.5))
                .foregroundStyle(TransToolsTheme.accent)
                .frame(width: 16)

            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(value)
                .font(monospaced ? .system(size: 12, weight: .bold, design: .monospaced) : .system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
                MacUtilitiesManager.shared.notify("Đã sao chép: \(value)")
                copied = true
                Task {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    copied = false
                }
            } label: {
                Image(systemName: copied ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.system(size: 10.5, weight: copied ? .bold : .medium))
                    .foregroundStyle(copied ? Color.green : Color.secondary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(copied ? Color.green.opacity(0.12) : Color.primary.opacity(0.05))
                    )
            }
            .buttonStyle(.plain)
            .help("Sao chép \(label): \(value)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.secondary.opacity(0.07))
        )
    }
}

// TransToolsPanelQuickActionButtonStyle is defined in SharedCore/Theme.swift

@MainActor
public struct MacQuickControlHubCard: View {
    @ObservedObject var manager: MacUtilitiesManager
    /// Horizontal padding of the container; inner dividers extend through it so they
    /// run edge to edge like the popover's header and footer lines.
    var dividerBleed: CGFloat = 0
    @State private var systemSubTab: SystemSubTab = .overview

    private enum SystemSubTab: String, CaseIterable, Identifiable {
        case overview = "Tổng quan"
        case cpuRam = "CPU & RAM"
        case storage = "Ổ đĩa"
        case network = "Mạng"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .overview: return "square.grid.2x2"
            case .cpuRam: return "cpu"
            case .storage: return "internaldrive"
            case .network: return "wifi"
            }
        }
    }

    public init(manager: MacUtilitiesManager, dividerBleed: CGFloat = 0) {
        self.manager = manager
        self.dividerBleed = dividerBleed
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top 6-Icon Strip (Modern segmented control style with zero harsh borders)
            HStack(spacing: 3) {
                ForEach(MacQuickControlTab.allCases) { tab in
                    let isSelected = manager.selectedControlTab == tab
                    Button {
                        manager.selectedControlTab = tab
                        if [.system, .battery].contains(tab) { manager.refreshSystemSnapshot() }
                    } label: {
                        Image(systemName: tab.icon)
                            .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? TransToolsTheme.accent : Color(red: 0.38, green: 0.44, blue: 0.52))
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(isSelected ? Color.white : Color.clear)
                                    .shadow(color: isSelected ? Color.black.opacity(0.08) : Color.clear, radius: 2.5, y: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(tab.title)
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.black.opacity(0.04))
            )

            Divider().padding(.horizontal, -dividerBleed)

            // Active Tab Header
            HStack {
                Text(manager.selectedControlTab.title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(TransToolsTheme.accent)
                Spacer()
                Button {
                    manager.refreshSystemSnapshot()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.38, green: 0.44, blue: 0.52))
                }
                .buttonStyle(.plain)
                .help("Làm mới thông số")
            }

            // Active Tab Body (Dynamic flexible height, never cut off)
            activeTabDetailView
                .frame(maxWidth: .infinity, minHeight: 172, alignment: .topLeading)

            Divider().padding(.horizontal, -dividerBleed)

            // Finder & file utilities (2 × 3)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                MenuBarUtilityTile(title: "Copy Path", icon: "doc.on.doc", color: .indigo, help: "Sao chép đường dẫn của file/thư mục đang chọn trong Finder") {
                    manager.syncFromFinder()
                    manager.copyFinderPaths()
                }
                MenuBarUtilityTile(title: "Terminal", icon: "terminal", color: .settings, help: "Mở Terminal tại thư mục Finder hiện tại") {
                    manager.syncFromFinder()
                    manager.openTerminal()
                }
                MenuBarUtilityTile(title: "AirDrop", icon: "square.and.arrow.up", color: .photos, help: "Chia sẻ nhanh file qua AirDrop, Mail hoặc Tin nhắn") {
                    shareCurrentFilesViaAirDrop()
                }
                MenuBarUtilityTile(title: "Khay thả", icon: "tray.and.arrow.down", color: .orange, isOn: manager.isFloatingDropTrayVisible, help: "Bật/Tắt khay gom file nổi") {
                    manager.toggleFloatingDropTray()
                }
                MenuBarUtilityTile(title: "Ghi chú nổi", icon: "note.text", color: .notebook, isOn: manager.isFloatingQuickNoteVisible, help: "Bật/Tắt ghi chú nổi") {
                    QuickNotePanelController.shared.toggle()
                }
            }
            // "Hoạt động gần đây" lives in Tiện ích Mac › Hoạt động, not in this popover.
        }
    }

    @ViewBuilder
    private var activeTabDetailView: some View {
        switch manager.selectedControlTab {
        case .battery:
            batteryTabView
        case .system, .cpuMemory, .network, .disks:
            systemCombinedTabView
        case .controls:
            quickControlsTabView
        case .keepAwake:
            keepAwakeTabView
        case .windowSnap:
            windowSnapTabView
        case .capture:
            // Legacy tab: capture moved to the popover's quick action strip.
            quickControlsTabView
        }
    }

    @ViewBuilder
    private var systemCombinedTabView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 3) {
                ForEach(SystemSubTab.allCases) { sub in
                    let isSelected = systemSubTab == sub
                    Button {
                        systemSubTab = sub
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: sub.icon)
                                .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                        }
                        .foregroundStyle(isSelected ? TransToolsTheme.accent : Color(red: 0.38, green: 0.44, blue: 0.52))
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color.white : Color.clear)
                                .shadow(color: isSelected ? Color.black.opacity(0.08) : Color.clear, radius: 2, y: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help(sub.rawValue)
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.black.opacity(0.04))
            )

            switch systemSubTab {
            case .overview:
                systemOverviewView
            case .cpuRam:
                cpuMemoryTabView
            case .storage:
                disksTabView
            case .network:
                networkTabView
            }
        }
    }

    private var systemOverviewView: some View {
        let snap = manager.systemSnapshot
        return VStack(alignment: .leading, spacing: 7) {
            // Row 1: CPU & RAM Side by Side
            HStack(spacing: 7) {
                // CPU Mini Card
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: "cpu")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(TransToolsTheme.accent)
                        Text("CPU (\(snap.cpuCoreCount)N)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(red: 0.08, green: 0.12, blue: 0.18))
                        Spacer()
                        Text(String(format: "%.1f%%", snap.cpuUsagePercent))
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(TransToolsTheme.accent)
                    }
                    ProgressView(value: min(1.0, snap.cpuUsagePercent / 100.0))
                        .tint(TransToolsTheme.accent)
                }
                .padding(7)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                // RAM Mini Card
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: "memorychip")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.purple)
                        Text("RAM")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(red: 0.08, green: 0.12, blue: 0.18))
                        Spacer()
                        Text(snap.memorySummaryText)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.purple)
                    }
                    ProgressView(value: snap.memoryUsageFraction)
                        .tint(.purple)
                }
                .padding(7)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Row 2: Macintosh HD Disk Storage
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(red: 0.20, green: 0.48, blue: 0.42))
                    Text("Macintosh HD")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(red: 0.08, green: 0.12, blue: 0.18))
                    Spacer()
                    Text(snap.diskSummaryText)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.40, green: 0.45, blue: 0.52))
                }
                ProgressView(value: snap.diskUsageFraction)
                    .tint(Color(red: 0.20, green: 0.48, blue: 0.42))
            }
            .padding(7)
            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            // Row 3: Network & Uptime (LAN IP & System Uptime)
            HStack(spacing: 7) {
                // Network LAN IP
                HStack(spacing: 5) {
                    Image(systemName: "wifi")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(TransToolsTheme.accent)
                    Text("IP:")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(snap.localIPAddress)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(snap.localIPAddress, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Sao chép IP LAN")
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 6)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                // Uptime
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text("Bật:")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(snap.uptimeSummaryText)
                        .font(.system(size: 10.5, weight: .bold))
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 6)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // External Volumes if attached
            if !snap.externalVolumes.isEmpty {
                HStack {
                    Image(systemName: "externaldrive.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(TransToolsTheme.accent)
                    Text("\(snap.externalVolumes.count) ổ đĩa ngoài đang gắn")
                        .font(.system(size: 11, weight: .medium))
                    Spacer()
                    Button("Chi tiết / Đẩy ra") {
                        systemSubTab = .storage
                    }
                    .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 22))
                }
                .padding(6)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private var batteryTabView: some View {
        let snap = manager.systemSnapshot
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: snap.isCharging ? "battery.100.bolt" : "battery.100")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(snap.batteryPercent > 20 ? Color.green : Color.orange)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text("\(snap.batteryPercent)%")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.08, green: 0.12, blue: 0.18))
                        Text(snap.isCharging ? "Đang sạc" : (snap.isACPowered ? "Nguồn AC" : "Pin"))
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(TransToolsTheme.accent.opacity(0.12), in: Capsule())
                            .foregroundStyle(TransToolsTheme.accent)
                    }
                    Text(snap.batteryTimeRemaining)
                        .font(.system(size: 10))
                        .foregroundStyle(Color(red: 0.40, green: 0.45, blue: 0.52))
                }
                Spacer()
            }

            ProgressView(value: Double(snap.batteryPercent) / 100.0)
                .tint(snap.batteryPercent > 20 ? Color.green : Color.orange)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                metricPill(label: "Độ chai pin", value: "\(snap.batteryWearPercent)% · còn \(snap.batteryMaxCapacityPercent)%")
                    .help("Dung lượng tối đa so với lúc mới (giống Cài đặt hệ thống › Pin). Dưới 80% là pin đã chai nhiều.")
                metricPill(label: "Chu kỳ sạc", value: snap.batteryDesignCycleCount.map { "\(snap.batteryCycleCount)/\($0) vòng" } ?? "\(snap.batteryCycleCount) vòng")
                    .help("Số lần sạc đầy tích lũy so với số chu kỳ pin được thiết kế.")
                if let full = snap.batteryFullChargeCapacityMAh, let design = snap.batteryDesignCapacityMAh {
                    metricPill(label: "Dung lượng", value: "\(full) / \(design) mAh")
                        .help("Dung lượng sạc đầy hiện tại / dung lượng thiết kế xuất xưởng.")
                }
                if snap.batteryTemperatureC != nil || snap.chipTemperatureC != nil {
                    metricPill(label: "Nhiệt độ", value: [
                        snap.batteryTemperatureC.map { String(format: "Pin %.0f °C", $0) },
                        snap.chipTemperatureC.map { String(format: "Chip %.0f °C", $0) }
                    ].compactMap { $0 }.joined(separator: " · "))
                    .help("Đo từ cảm biến của máy: pin và nhân chip nóng nhất (°C).")
                } else {
                    // macOS no longer reports a battery temperature on every Mac; show how hot the
                    // machine is instead of a made-up number.
                    metricPill(label: "Nhiệt máy", value: ThermalStatus.current.title)
                        .help("macOS không cung cấp nhiệt độ pin trên máy này. Đây là mức nhiệt chung của máy.")
                }
                metricPill(label: "Tình trạng", value: snap.batteryCondition)
            }
        }
    }

    private var quickControlsTabView: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
            Button {
                manager.toggleSystemDarkMode()
            } label: {
                Label(
                    manager.systemSnapshot.isDarkMode ? "Giao diện tối" : "Giao diện sáng",
                    systemImage: manager.systemSnapshot.isDarkMode ? "moon.fill" : "sun.max.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 30, prominent: manager.systemSnapshot.isDarkMode))

            Button {
                manager.toggleSystemMute()
            } label: {
                Label(
                    manager.systemSnapshot.isMuted ? "Đã tắt tiếng" : "Tắt tiếng",
                    systemImage: manager.systemSnapshot.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 30, prominent: manager.systemSnapshot.isMuted))

            Button {
                manager.toggleDesktopIcons()
            } label: {
                Label(
                    manager.systemSnapshot.showDesktopIcons ? "Ẩn Desktop" : "Hiện Desktop",
                    systemImage: "menubar.dock.rectangle"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 30))

            Button {
                manager.toggleHiddenFiles()
            } label: {
                Label(
                    manager.systemSnapshot.showHiddenFiles ? "Ẩn file ẩn" : "Hiện file ẩn",
                    systemImage: manager.systemSnapshot.showHiddenFiles ? "eye.slash" : "eye"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 30))

            Button {
                manager.emptySystemTrash()
            } label: {
                Label("Dọn Thùng rác", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 30))

            Button {
                manager.lockMacScreen()
            } label: {
                Label("Khóa màn hình", systemImage: "lock.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 30))
        }
    }

    private var keepAwakeTabView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(manager.isKeepAwakeActive ? "Đang giữ máy luôn thức" : "Chế độ chống ngủ đang tắt")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(manager.isKeepAwakeActive ? TransToolsTheme.accent : .secondary)
                Spacer()
                Button {
                    manager.toggleKeepAwake(duration: manager.keepAwakeDuration)
                } label: {
                    Label(
                        manager.isKeepAwakeActive ? "Tắt ngay" : "Bật ngay",
                        systemImage: manager.isKeepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer"
                    )
                }
                .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 28, prominent: manager.isKeepAwakeActive))
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(KeepAwakeDuration.allCases) { dur in
                    let active = manager.isKeepAwakeActive && manager.keepAwakeDuration == dur
                    Button {
                        manager.startKeepAwake(duration: dur)
                    } label: {
                        Text(dur.title)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 28, prominent: active))
                }
            }
        }
    }

    private var cpuMemoryTabView: some View {
        let snap = manager.systemSnapshot
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Tải CPU (\(snap.cpuCoreCount) nhân):")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.1f%%", snap.cpuUsagePercent))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(TransToolsTheme.accent)
            }
            ProgressView(value: min(1.0, snap.cpuUsagePercent / 100.0))
                .tint(TransToolsTheme.accent)

            HStack {
                Text("Bộ nhớ RAM đang dùng:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(snap.memorySummaryText)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
            }
            ProgressView(value: snap.memoryUsageFraction)
                .tint(.purple)

            HStack {
                Text("Thời gian hoạt động (Uptime):")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(snap.uptimeSummaryText)
                    .font(.caption.weight(.semibold))
            }
        }
    }

    private var networkTabView: some View {
        let snap = manager.systemSnapshot
        return VStack(spacing: 6) {
            BalancedCopyableInfoRow(
                icon: "wifi",
                label: "IP Nội bộ (LAN):",
                value: snap.localIPAddress
            )

            BalancedCopyableInfoRow(
                icon: "network",
                label: "Gateway / Router:",
                value: snap.gatewayIPAddress
            )

            BalancedCopyableInfoRow(
                icon: "laptopcomputer",
                label: "Tên máy (Host):",
                value: snap.hostName,
                monospaced: false
            )
        }
    }

    private var disksTabView: some View {
        let snap = manager.systemSnapshot
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Macintosh HD:")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(snap.diskSummaryText)
                    .font(.caption.weight(.semibold))
            }
            ProgressView(value: snap.diskUsageFraction)
                .tint(TransToolsTheme.accent)

            if snap.externalVolumes.isEmpty {
                Text("Không có ổ đĩa ngoài / USB / DMG nào đang gắn.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(snap.externalVolumes, id: \.self) { vol in
                    HStack {
                        Image(systemName: "externaldrive.fill")
                            .foregroundStyle(TransToolsTheme.accent)
                        Text(vol.lastPathComponent)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                        Button {
                            manager.ejectVolume(vol)
                        } label: {
                            Label("Đẩy ra", systemImage: "eject.fill")
                        }
                        .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 24))
                    }
                }
                Button {
                    manager.ejectAllExternalVolumes()
                } label: {
                    Label("Đẩy an toàn tất cả ổ đĩa ngoài", systemImage: "eject.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 28, prominent: true))
            }
        }
    }

    private var windowSnapTabView: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
            ForEach([
                WindowSnapPreset.leftHalf, .rightHalf, .maximize,
                .leftThird, .centerThird, .rightThird,
                .topLeft, .topRight, .center80
            ]) { preset in
                Button {
                    manager.snapActiveWindow(preset)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: preset.icon)
                        Text(preset.title)
                    }
                    .font(.system(size: 11))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 28))
            }
        }
    }

    private func metricPill(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color(red: 0.42, green: 0.48, blue: 0.55))
            Text(value)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(red: 0.10, green: 0.14, blue: 0.20))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(red: 0.965, green: 0.972, blue: 0.985), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func shareCurrentFilesViaAirDrop() {
        manager.syncFromFinder()
        let items: [URL]
        if !manager.dropTrayItems.isEmpty {
            items = manager.dropTrayItems
        } else if !manager.currentFinderSelection.isEmpty {
            items = manager.currentFinderSelection
        } else {
            let panel = NSOpenPanel()
            panel.title = "Chọn file để chia sẻ nhanh (AirDrop / Mail / Tin nhắn)"
            panel.canChooseFiles = true
            panel.allowsMultipleSelection = true
            guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
            items = panel.urls
        }
        guard let contentView = NSApp.keyWindow?.contentView else { return }
        let picker = NSSharingServicePicker(items: items)
        picker.show(relativeTo: contentView.bounds, of: contentView, preferredEdge: .minY)
        manager.notify("Đã mở bảng Chia sẻ nhanh cho \(items.count) mục.")
    }
}

// MARK: - Menu Bar Quick Actions

/// Large capture / record / OCR tiles at the top of the menu bar popover. Each one
/// closes the popover first, then opens the region picker.
struct MenuBarQuickCaptureStrip: View {
    let open: (@escaping () -> Void) -> Void

    var body: some View {
        HStack(spacing: 6) {
            MenuBarCaptureTile(title: "Chụp vùng", icon: "rectangle.dashed", color: .photos, help: "Kéo chọn vùng rồi chụp và chú thích") {
                open { ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate(mode: .area) }
            }
            MenuBarCaptureTile(title: "Chụp cửa sổ", icon: "macwindow", color: .translate, help: "Bấm vào một cửa sổ để chụp và chú thích") {
                open { ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate(mode: .window) }
            }
            MenuBarCaptureTile(title: "Quay màn hình", icon: "record.circle", color: .record, help: "Chọn vùng, cửa sổ hoặc màn hình để quay video") {
                open { DemoRecordingController.shared.startQuickRecording() }
            }
            MenuBarCaptureTile(title: "Toàn màn hình", icon: "display", color: .reader, help: "Chụp toàn màn hình và chú thích") {
                open { ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate(mode: .screen) }
            }
            Menu {
                Button("Chụp toàn màn hình") {
                    open { ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate(mode: .screen) }
                }
                Menu("Hẹn giờ khi chụp") {
                    ForEach([0, 3, 5, 10], id: \.self) { seconds in
                        Button(seconds == 0 ? "Không hẹn giờ" : "\(seconds) giây") {
                            UserDefaults.standard.set(seconds, forKey: ScreenRegionPicker.delayKey)
                        }
                    }
                }
                Divider()
                Button("Mở Video Studio…") {
                    open { DemoRecordingController.shared.show() }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(red: 0.38, green: 0.44, blue: 0.52))
                    .frame(width: 22, height: 58)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Thêm: chụp toàn màn hình, hẹn giờ, Video Studio")
        }
    }
}

private struct MenuBarCaptureTile: View {
    let title: String
    let icon: String
    let color: FeatureColor
    let help: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                FeatureIcon(symbol: icon, color: color, size: 30)
                    .scaleEffect(hovered ? 1.06 : 1)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color(red: 0.18, green: 0.22, blue: 0.28))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(Color.black.opacity(hovered ? 0.05 : 0.025), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .onHover { hovered = $0 }
        .help(help)
    }
}

/// Small icon-over-label utility button. Tinted only while its feature is on.
struct MenuBarUtilityTile: View {
    let title: String
    let icon: String
    var color: FeatureColor = .utilities
    var isOn: Bool = false
    let help: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                FeatureIcon(symbol: icon, color: color, size: 22)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color(red: 0.22, green: 0.27, blue: 0.34))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isOn ? color.tint.opacity(0.14) : Color.black.opacity(hovered ? 0.06 : 0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isOn ? color.tint.opacity(0.45) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .onHover { hovered = $0 }
        .help(help)
    }
}

private struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Menu Bar Popover View (TransTools All-in-One Control Popover)

@MainActor
struct MacToolsMenuBarPopoverView: View {
    @ObservedObject private var appState = MacToolsAppState.shared
    @ObservedObject private var manager = MacUtilitiesManager.shared
    var onClosePopover: (() -> Void)?

    private func open(_ action: @escaping () -> Void) {
        onClosePopover?()
        AppHostBridge.closeMenuBarPanelHandler?()
        DispatchQueue.main.async { action() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header: notes on the left, quick toggles on the right (the menu bar icon already
            // says which app this is). Icon buttons with tooltips, one style.
            HStack(spacing: 6) {
                Button {
                    open { NotesManagerWindowController.shared.show() }
                } label: {
                    Image(systemName: "note.text")
                        .overlay(alignment: .topTrailing) {
                            if !manager.stickyNotes.isEmpty {
                                Text("\(manager.stickyNotes.count)")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 3.5)
                                    .frame(minWidth: 13, minHeight: 13)
                                    .background(TransToolsTheme.accent, in: Capsule())
                                    .offset(x: 9, y: -8)
                            }
                        }
                }
                .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 28))
                .fixedSize()
                .accessibilityLabel("Tất cả ghi chú, \(manager.stickyNotes.count) ghi chú")
                .help("Tất cả ghi chú (\(manager.stickyNotes.count)) · ⇧⌘N")

                Button {
                    open { _ = manager.createNoteFromDock() }
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 28))
                .fixedSize()
                .help("Ghi chú mới trên Dock")

                Spacer(minLength: 4)

                // Size Preset Menu (M / L / XL)
                Menu {
                    Button("Kích thước Tiêu chuẩn (360 × 530)") {
                        manager.setMenuBarPanelSize(width: 360, height: 530)
                    }
                    Button("Kích thước Rộng rãi (390 × 555)") {
                        manager.setMenuBarPanelSize(width: 390, height: 555)
                    }
                    Button("Kích thước Lớn (430 × 600)") {
                        manager.setMenuBarPanelSize(width: 430, height: 600)
                    }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .menuStyle(.button)
                .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 28))
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Kích thước bảng: Tiêu chuẩn / Rộng rãi / Lớn")

                // Button [Icon Finder nổi]
                Button {
                    AppHostBridge.suppressReopen(for: 2.5)
                    FloatingFinderToolbarController.shared.toggle()
                } label: {
                    Image(systemName: manager.isFloatingFinderToolbarVisible ? "macwindow.badge.plus" : "macwindow")
                }
                .buttonStyle(TransToolsPanelQuickActionButtonStyle(height: 28, prominent: manager.isFloatingFinderToolbarVisible))
                .fixedSize()
                .help("Bật/Ẩn thanh công cụ Finder nổi")
            }
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 10)

            Divider()

            // Capture & record quick actions
            MenuBarQuickCaptureStrip { action in open(action) }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

            Divider()

            // Embedded Quick Control Hub
            MacQuickControlHubCard(manager: manager, dividerBleed: 14)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

            Divider()

            // Bottom Footer Buttons (Mở App / Cài đặt / Thoát)
            HStack(spacing: 8) {
                Button {
                    open { appState.showMainWindow() }
                } label: {
                    Label("Mở App", systemImage: "macwindow")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 30))
                .help("Mở cửa sổ chính MacTools")

                Button {
                    open {
                        appState.selectedDashboardTab = 4
                        appState.showMainWindow()
                    }
                } label: {
                    Label("Cài đặt", systemImage: "gearshape")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TransToolsActionButtonStyle(height: 30))
                .help("Mở Cài đặt hệ thống")

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("Thoát", systemImage: "power")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TransToolsActionButtonStyle(height: 30))
                .help("Thoát ứng dụng TransTools")
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 18)
        }
        // A fixed width: otherwise the window follows the content's ideal width (500+ pt)
        // and the tiles and rows spread out of shape.
        .frame(width: manager.menuBarPanelWidth)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.14), radius: 12, y: 4)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(TransToolsTheme.accent.opacity(0.28), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .environment(\.colorScheme, .light)
        // No keyboard focus ring on the first button when the panel opens.
        .focusEffectDisabled()
    }
}

// MARK: - Shared Drop Tray List & Floating Window View

public struct DropTrayGridListView: View {
    @ObservedObject var manager: MacUtilitiesManager

    public var body: some View {
        Group {
            if manager.dropTrayItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 28))
                        .foregroundStyle(TransToolsTheme.accent.opacity(0.75))
                    Text("Kéo thả file hoặc thư mục vào đây để gom tạm")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(TransToolsTheme.accent.opacity(0.30), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(manager.dropTrayItems, id: \.self) { url in
                            HStack(spacing: 8) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable()
                                    .frame(width: 22, height: 22)
                                Text(url.lastPathComponent)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                } label: {
                                    Image(systemName: "folder")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(.plain)
                                .help("Mở vị trí trong Finder")

                                Button {
                                    manager.removeDropTrayItem(url)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                            .onDrag {
                                let provider = NSItemProvider(object: url as NSURL)
                                provider.suggestedName = url.lastPathComponent
                                return provider
                            }
                        }
                    }
                    .padding(4)
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleFileDrop(providers) { urls in
                manager.addDropTrayItems(urls)
            }
        }
    }
}

public struct FloatingDropTrayView: View {
    @ObservedObject private var manager = MacUtilitiesManager.shared

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Khay thả · \(manager.dropTrayItems.count) mục", systemImage: "tray.full.fill")
                    .font(.headline)
                    .foregroundStyle(TransToolsTheme.accent)
                Spacer()
                Button {
                    let state = MacToolsAppState.shared
                    state.selectedDashboardTab = 7
                    manager.selectedTool = .dropTray
                    state.showMainWindow()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.plain)
                .help("Mở đầy đủ trong TransTools")

                Button {
                    DropTrayPanelController.shared.hide()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
            }

            DropTrayGridListView(manager: manager)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 6) {
                Button {
                    manager.copyFinderPaths(urls: manager.dropTrayItems, style: .posix)
                } label: {
                    Label("Copy Path", systemImage: "doc.on.doc")
                }
                .buttonStyle(TransToolsActionButtonStyle(height: 28))
                .disabled(manager.dropTrayItems.isEmpty)

                Button {
                    manager.zipDropTrayItems()
                } label: {
                    Label("Nén ZIP", systemImage: "doc.zipper")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 28))
                .disabled(manager.dropTrayItems.isEmpty)

                Spacer()

                if !manager.dropTrayItems.isEmpty {
                    Button("Xóa hết") {
                        manager.clearDropTray()
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))
                }
            }
        }
        .padding(14)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

// MARK: - Native Window Dragging Helper for Sticky Notes

public struct StickyWindowDragArea<Content: View>: View {
    let content: Content
    var onDragStart: (() -> Void)? = nil

    public init(onDragStart: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.onDragStart = onDragStart
        self.content = content()
    }

    public var body: some View {
        content
            .background(StickyWindowDragNSViewRepresentable(onDragStart: onDragStart))
    }
}

public struct StickyWindowDragNSViewRepresentable: NSViewRepresentable {
    var onDragStart: (() -> Void)?

    public init(onDragStart: (() -> Void)? = nil) {
        self.onDragStart = onDragStart
    }

    public func makeNSView(context: Context) -> StickyWindowDragNSView {
        let v = StickyWindowDragNSView()
        v.onDragStart = onDragStart
        return v
    }

    public func updateNSView(_ nsView: StickyWindowDragNSView, context: Context) {
        nsView.onDragStart = onDragStart
    }
}

public final class StickyWindowDragNSView: NSView {
    var onDragStart: (() -> Void)?

    public override func mouseDown(with event: NSEvent) {
        onDragStart?()
        window?.performDrag(with: event)
    }
}

public struct StickyGripHandle: View {
    public init() {}

    public var body: some View {
        StickyWindowDragNSViewRepresentable()
            .frame(width: 22, height: 22)
            .overlay(
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(Color.secondary.opacity(0.85))
            )
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
            .help("Bấm và giữ để di chuyển cửa sổ ghi chú trên màn hình")
    }
}

// MARK: - Right-Edge Dock Notes Cluster (Cụm Sticky Notes Dính Mép Phải/Trái - Chuẩn MFinder)

/// Bounds of each dock tab, so the editor can float centred on its tab.
struct StickyTabBoundsKey: PreferenceKey {
    static let defaultValue: [UUID: Anchor<CGRect>] = [:]
    static func reduce(value: inout [UUID: Anchor<CGRect>], nextValue: () -> [UUID: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

extension AnyTransition {
    /// MFinder peek: the card slides out from behind the tab column (content is
    /// never scaled); its title strip starts exactly where the tab sits.
    static func stickyPeekSlide(leftDock: Bool) -> AnyTransition {
        let hidden = StickyDockGeometry.peekCardWidth - StickyDockGeometry.tabWidth
        return .modifier(
            active: StickyPeekSlideModifier(offsetX: leftDock ? -hidden : hidden, opacity: 0.9),
            identity: StickyPeekSlideModifier(offsetX: 0, opacity: 1)
        )
    }
}

private struct StickyPeekSlideModifier: ViewModifier {
    let offsetX: CGFloat
    let opacity: Double
    func body(content: Content) -> some View {
        content.offset(x: offsetX).opacity(opacity)
    }
}

public struct StickyDockClusterView: View {
    @ObservedObject private var manager = MacUtilitiesManager.shared
    public init() {}

    private var isLeftDock: Bool {
        manager.notesDockPosition == .left
    }

    public var body: some View {
        GeometryReader { geometry in
            StickyDockTabsList()
                .padding(.top, StickyDockGeometry.topInset(count: manager.stickyNotes.count, availableHeight: geometry.size.height, expanded: manager.isDockTabsPeeking))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLeftDock ? .topLeading : .topTrailing)
                // The editor floats above every tab instead of replacing its tab in the
                // column, so the tabs below it never shift.
                .overlayPreferenceValue(StickyTabBoundsKey.self) { anchors in
                    GeometryReader { proxy in
                        if let note = manager.activeVisibleNote,
                           let anchor = anchors[note.id],
                           let index = manager.stickyNotes.firstIndex(where: { $0.id == note.id }) {
                            StickyFlyoutNoteCardView(note: note, index: index)
                                .id(note.id)
                                .padding(.top, StickyDockGeometry.editorTop(tabFrame: proxy[anchor], containerHeight: proxy.size.height))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLeftDock ? .topLeading : .topTrailing)
                                .transition(.scale(scale: 0.94, anchor: isLeftDock ? .leading : .trailing).combined(with: .opacity))
                        }
                    }
                    .animation(.spring(response: 0.26, dampingFraction: 0.86), value: manager.activeVisibleNote?.id)
                }
        }
        .background(Color.clear)
        .onHover { inside in
            if inside { manager.handleCardHover(isHovered: true); manager.setDockPeeking(true) }
            else { manager.scheduleExitHoverCheck() }
        }
    }
}

public struct StickyDockTabsList: View {
    @ObservedObject private var manager = MacUtilitiesManager.shared

    public init() {}

    private var isLeftDock: Bool {
        manager.notesDockPosition == .left
    }

    public var body: some View {
        VStack(alignment: isLeftDock ? .leading : .trailing, spacing: 4) {
            // Individual separated Sticky Note Tabs (anchored to edge)
            ForEach(Array(manager.stickyNotes.enumerated()), id: \.element.id) { index, note in
                StickySingleNoteTab(note: note, index: index)
            }

            // Bottom Action: + Add note button (Visible when peeking)
            if manager.isDockTabsPeeking {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        manager.createNoteFromDock()
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.primary.opacity(0.8))
                        .frame(width: 26, height: 26)
                        .background(
                            TransToolsTheme.cardSurface,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8)
                        )
                        .shadow(color: Color.black.opacity(0.08), radius: 2, x: isLeftDock ? 1 : -1, y: 1)
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Tạo ghi chú mới (+)")
                .transition(.scale.combined(with: .opacity))
                .padding(isLeftDock ? .leading : .trailing, 1)
            }
        }
        .padding(.vertical, 4)
        .background(Color.clear)
    }
}

public struct StickySingleNoteTab: View {
    let note: StickyNoteItem
    let index: Int
    @ObservedObject private var manager = MacUtilitiesManager.shared
    @State private var isHovered = false
    @State private var lastHoverLocation: CGPoint?
    @State private var isDragging = false
    @State private var dragOffsetY: CGFloat = 0

    public init(note: StickyNoteItem, index: Int) {
        self.note = note
        self.index = index
    }

    private var theme: StickyColorTheme {
        note.colorTheme
    }

    private var isVisible: Bool {
        manager.activeVisibleNote?.id == note.id
    }

    /// Drag a tab up or down to reorder the column.
    private var reorderDrag: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    manager.cancelHoverPeek()
                }
                dragOffsetY = value.translation.height
            }
            .onEnded { value in
                let step = StickyDockGeometry.tabHeight + StickyDockGeometry.rowSpacing
                let target = min(max(index + Int((value.translation.height / step).rounded()), 0), manager.stickyNotes.count - 1)
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    dragOffsetY = 0
                    manager.moveStickyNote(from: index, to: target)
                }
                // Keep the flag until the button's mouse-up action has seen it.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { isDragging = false }
            }
    }

    private var isPinned: Bool {
        manager.pinnedOpenNoteId == note.id
    }

    private var isPeekExpanded: Bool {
        manager.hoveredDockNoteId == note.id && manager.activeVisibleNote == nil && manager.isDockTabsPeeking
    }

    private var isLeftDock: Bool {
        manager.notesDockPosition == .left
    }

    public var body: some View {
        Group {
            if manager.isDockTabsPeeking || isVisible {
                    // MARK: Standard Vertical Tab (~28×86pt)
                    // The tab always keeps its 28×86 slot, even under an open editor.
                    // The peek card is an overlay (MFinder NotesPeekCard) and the editor
                    // floats in StickyDockClusterView, so sibling tabs never shift and
                    // the column never widens.
                    Button {
                        // A drag released over the tab must not also toggle it.
                        guard !isDragging else { return }
                        withAnimation(.easeInOut(duration: 0.22)) {
                            manager.selectTab(noteId: note.id)
                        }
                    } label: {
                        ZStack {
                            UnevenRoundedRectangle(
                                topLeadingRadius: isLeftDock ? 0 : 8,
                                bottomLeadingRadius: isLeftDock ? 0 : 8,
                                bottomTrailingRadius: isLeftDock ? 8 : 0,
                                topTrailingRadius: isLeftDock ? 8 : 0
                            )
                            .fill(theme.cardPastelBackground)

                            UnevenRoundedRectangle(
                                topLeadingRadius: isLeftDock ? 0 : 8,
                                bottomLeadingRadius: isLeftDock ? 0 : 8,
                                bottomTrailingRadius: isLeftDock ? 8 : 0,
                                topTrailingRadius: isLeftDock ? 8 : 0
                            )
                            .strokeBorder(
                                isVisible ? theme.tabTextColor.opacity(0.7) : (isHovered ? theme.tabTextColor.opacity(0.35) : Color.black.opacity(0.08)),
                                lineWidth: isVisible ? 1.4 : 0.8
                            )

                            // Vertical rotated title
                            Text(note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "GHI CHÚ \(index + 1)" : note.title)
                                .font(.system(size: 9, weight: .semibold, design: .rounded))
                                .textCase(.uppercase)
                                .lineLimit(1)
                                .foregroundStyle(theme.tabTextColor)
                                .frame(width: 76, height: 20)
                                .clipped()
                                .rotationEffect(.degrees(90))
                                // Rotation does not change layout: without this the 76pt
                                // text box widens the ZStack and its shapes past 28pt.
                                .frame(width: StickyDockGeometry.tabWidth, height: StickyDockGeometry.tabHeight)
                        }
                        // A hovered tab grows toward the screen centre instead of moving, so it
                        // stays attached to the screen edge (moving it opened a gap there).
                        .frame(width: StickyDockGeometry.tabWidth + (isHovered && !isPeekExpanded ? StickyDockGeometry.hoverLift : 0),
                               height: StickyDockGeometry.tabHeight)
                        .shadow(color: Color.black.opacity(isVisible ? 0.16 : 0.06), radius: isVisible ? 4 : 2, x: isLeftDock ? 2 : -2, y: 1)
                    }
                    .buttonStyle(.plain)
                    .transToolsButtonCursor()
                    // Tooltip belongs to the bare tab only, never to the peek card or editor.
                    .help(isPeekExpanded || isVisible ? "" : "\(note.title.isEmpty ? "Ghi chú \(index + 1)" : note.title) (Click để mở)")
                    .anchorPreference(key: StickyTabBoundsKey.self, value: .bounds) { [note.id: $0] }
                    .overlay(alignment: isLeftDock ? .topLeading : .topTrailing) {
                        if isPeekExpanded {
                            peekCard
                                // Slides out from behind the column; later tabs stay drawn above it.
                                .transition(.stickyPeekSlide(leftDock: isLeftDock))
                        }
                    }
                    .animation(.spring(response: 0.26, dampingFraction: 0.86), value: isPeekExpanded)
                    .offset(y: dragOffsetY)
                    .simultaneousGesture(reorderDrag)
                    .transition(.opacity)
            } else {
                // MARK: Collapsed State: colored sliver (~8×26pt) hugging the screen edge.
                // Same pastel as the open tab/card so the colour reads as the same note;
                // a white inner rim (dark backgrounds) and a theme-tinted outline (light
                // backgrounds) keep it visible over any app.
                let sliver = UnevenRoundedRectangle(
                    topLeadingRadius: isLeftDock ? 0 : 3,
                    bottomLeadingRadius: isLeftDock ? 0 : 3,
                    bottomTrailingRadius: isLeftDock ? 3 : 0,
                    topTrailingRadius: isLeftDock ? 3 : 0
                )
                Button {
                    withAnimation(.easeInOut(duration: 0.26)) {
                        manager.setDockPeeking(true)
                    }
                } label: {
                    sliver
                        .fill(theme.cardPastelBackground)
                        .frame(width: 8, height: 26)
                        .overlay(sliver.strokeBorder(Color.white.opacity(0.6), lineWidth: 0.5))
                        .overlay(sliver.stroke(theme.tabTextColor.opacity(0.35), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
            }
        }
        // Natural column order: a later tab draws above an earlier tab's peek card
        // (MFinder). The open editor floats above everything in the cluster.
        .zIndex(isDragging ? 1000 : Double(index))
        .onHover { hovered in
            withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                isHovered = hovered
            }
            manager.handleTabHover(noteId: note.id, isHovered: hovered)
        }
        .onContinuousHover { phase in
            // Dwell counts only while the pointer rests: moving restarts it.
            switch phase {
            case .active(let location):
                if let last = lastHoverLocation, hypot(location.x - last.x, location.y - last.y) < 4 { return }
                lastHoverLocation = location
                manager.restartHoverDwell(noteId: note.id)
            case .ended:
                lastHoverLocation = nil
            }
        }
        .contextMenu {
            Button(isPinned ? "Bỏ ghim mở" : "Ghim mở ghi chú này") {
                manager.pinOpen(noteId: note.id)
            }
            Divider()
            if index > 0 {
                Button("Di chuyển lên trên (Move Up)") {
                    manager.moveStickyNoteUp(id: note.id)
                }
            }
            if index < manager.stickyNotes.count - 1 {
                Button("Di chuyển xuống dưới (Move Down)") {
                    manager.moveStickyNoteDown(id: note.id)
                }
            }
            Divider()
            Button(isLeftDock ? "Chuyển sang cạnh phải màn hình" : "Chuyển sang cạnh trái màn hình") {
                withAnimation(.easeInOut(duration: 0.26)) {
                    manager.toggleDockPosition()
                }
            }
            if note.isDetached {
                Button("Dock lại vào mép màn hình") {
                    manager.dockNote(id: note.id)
                }
            } else {
                Button("Tách ra cửa sổ nổi trên màn hình") {
                    manager.detachNote(id: note.id)
                }
            }
            Divider()
            ForEach(StickyColorTheme.palette) { c in
                Button("Đổi sang màu \(c.title)") {
                    manager.updateNote(id: note.id) { $0.colorTheme = c }
                }
            }
            Divider()
            Button("Xóa ghi chú này", role: .destructive) {
                manager.deleteStickyNote(id: note.id)
            }
        }
    }

    private var peekCardShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: isLeftDock ? 0 : 10,
            bottomLeadingRadius: isLeftDock ? 0 : 10,
            bottomTrailingRadius: isLeftDock ? 10 : 0,
            topTrailingRadius: isLeftDock ? 10 : 0
        )
    }

    /// MFinder-style NotesPeekCard: the hovered tab "pulls out" into a card
    /// floating over the column. Vertical title strip stays on the inner side.
    private var peekCard: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.22)) {
                manager.selectTab(noteId: note.id)
            }
        } label: {
            HStack(spacing: 0) {
                if !isLeftDock {
                    peekTabStrip
                    peekDivider
                }
                peekContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if isLeftDock {
                    peekDivider
                    peekTabStrip
                }
            }
            .frame(width: StickyDockGeometry.peekCardWidth, height: StickyDockGeometry.peekCardHeight)
            .background(theme.cardPastelBackground)
            .clipShape(peekCardShape)
            .overlay(peekCardShape.strokeBorder(theme.tabTextColor.opacity(0.22), lineWidth: 0.8))
            .contentShape(peekCardShape)
        }
        .buttonStyle(.plain)
        .transToolsButtonCursor()
        .onHover { manager.handlePeekCardHover($0) }
    }

    private var peekTabStrip: some View {
        ZStack {
            theme.cardPastelBackground
            theme.tabTextColor.opacity(0.08)

            Text(note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "GHI CHÚ \(index + 1)" : note.title)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .textCase(.uppercase)
                .lineLimit(1)
                .foregroundStyle(theme.tabTextColor)
                .frame(width: StickyDockGeometry.peekCardHeight - 16, height: 26)
                .clipped()
                .rotationEffect(.degrees(90))
                .frame(width: 26, height: StickyDockGeometry.peekCardHeight)
        }
        .frame(width: 26)
    }

    private var peekDivider: some View {
        Rectangle()
            .fill(theme.tabTextColor.opacity(0.12))
            .frame(width: 0.8)
    }

    private var peekContent: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(note.title.isEmpty ? "Ghi chú \(index + 1)" : note.title)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(theme.tabTextColor)
                .lineLimit(1)
                .padding(.bottom, 2)

            if !note.checklist.isEmpty {
                VStack(alignment: .leading, spacing: 4.5) {
                    ForEach(note.checklist.prefix(5)) { item in
                        HStack(alignment: .top, spacing: 5) {
                            Image(systemName: item.isDone ? "checkmark.square.fill" : "square")
                                .font(.system(size: 10))
                                .foregroundStyle(theme.tabTextColor.opacity(0.75))
                            Text(item.title)
                                .font(.system(size: 11))
                                .foregroundStyle(theme.tabTextColor.opacity(0.9))
                                .lineLimit(2)
                        }
                    }
                }
            } else {
                Text(note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Chưa có nội dung…" : note.content)
                    .font(.system(size: 11.5))
                    .lineSpacing(3)
                    .foregroundStyle(theme.tabTextColor.opacity(0.82))
                    .lineLimit(7)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
    }
}

// MARK: - Modern Flyout Note Card (Theo Thiết Kế SideNotes / MFinder)

public struct StickyFlyoutNoteCardView: View {
    let note: StickyNoteItem
    let index: Int
    @ObservedObject private var manager = MacUtilitiesManager.shared
    @State private var newItemText: String = ""
    @State private var justCopied: Bool = false
    @State private var isTrashHovered: Bool = false
    @State private var showHistory = false
    @State private var isChecklistVisible: Bool = false
    @State private var isSearchVisible: Bool = false
    @State private var searchText: String = ""

    public init(note: StickyNoteItem, index: Int) {
        self.note = note
        self.index = index
    }

    private var theme: StickyColorTheme {
        note.colorTheme
    }

    private var isPinned: Bool {
        manager.pinnedOpenNoteId == note.id
    }

    private var isLeftDock: Bool {
        manager.notesDockPosition == .left
    }

    public var body: some View {
        HStack(spacing: 0) {
            if !isLeftDock {
                cardTabStrip
                cardDivider
            }

            editorAreaView
                .background(theme.cardPastelBackground)

            if isLeftDock {
                cardDivider
                cardTabStrip
            }
        }
        .frame(width: 340, height: 380)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: isLeftDock ? 0 : 16,
                bottomLeadingRadius: isLeftDock ? 0 : 16,
                bottomTrailingRadius: isLeftDock ? 16 : 0,
                topTrailingRadius: isLeftDock ? 16 : 0
            )
            .fill(theme.cardPastelBackground)
        )
        // Flat card: no border or drop shadow (the shadow was cut off by the panel edge).
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: isLeftDock ? 0 : 16,
                bottomLeadingRadius: isLeftDock ? 0 : 16,
                bottomTrailingRadius: isLeftDock ? 16 : 0,
                topTrailingRadius: isLeftDock ? 16 : 0
            )
        )
    }

    private var cardTabStrip: some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                manager.closeActiveCard()
            }
        } label: {
            ZStack {
                theme.cardPastelBackground

                Text(note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "GHI CHÚ \(index + 1)" : note.title)
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .foregroundStyle(theme.tabTextColor)
                    .fixedSize()
                    .frame(width: 260, height: 26)
                    .rotationEffect(.degrees(90))
                    // Keeps the 260pt text box from widening the strip over the editor.
                    .frame(width: 28, height: 380)
            }
            .frame(width: 28, height: 380)
        }
        .buttonStyle(.plain)
        .transToolsButtonCursor()
        .help("Bấm vào tab để đóng lại")
    }

    private var cardDivider: some View {
        Rectangle()
            .fill(theme.tabTextColor.opacity(0.12))
            .frame(width: 1, height: 380)
    }

    private var editorAreaView: some View {
        VStack(spacing: 0) {
            // Header Bar (Title, Saved, A-, A+, Pin, Checklist, Aa, Search)
            HStack(spacing: 6) {
                TextField(
                    "Tiêu đề ghi chú…",
                    text: Binding(
                        get: { note.title },
                        set: { val in
                            manager.lockOpen(noteId: note.id)
                            manager.updateNote(id: note.id) { $0.title = val }
                        }
                    )
                )
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .textFieldStyle(.plain)
                .foregroundStyle(theme.tabTextColor)

                Text("Saved")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.tabTextColor.opacity(0.55))

                Spacer(minLength: 4)

                // Font size smaller SF / A
                Button {
                    manager.adjustFontSize(for: note.id, delta: -1)
                } label: {
                    Text("A")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.tabTextColor.opacity(0.85))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Giảm kích cỡ chữ (A-)")

                // Font size larger SF / A
                Button {
                    manager.adjustFontSize(for: note.id, delta: 1)
                } label: {
                    Text("A")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.tabTextColor.opacity(0.85))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Tăng kích cỡ chữ (A+)")

                // Pin button
                Button {
                    withAnimation(.spring(response: 0.25)) {
                        manager.pinOpen(noteId: note.id)
                    }
                } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: isPinned ? .bold : .medium))
                        .foregroundStyle(theme.tabTextColor)
                        .frame(width: 20, height: 20)
                        .background(
                            isPinned ? theme.tabTextColor.opacity(0.15) : Color.clear,
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help(isPinned ? "Bỏ ghim mở" : "Ghim mở (Giữ cố định trên màn hình)")

                // Version history
                Button {
                    manager.lockOpen(noteId: note.id)
                    showHistory = true
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.tabTextColor)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Lịch sử phiên bản")
                .popover(isPresented: $showHistory, arrowEdge: .bottom) {
                    NoteHistoryPopover(noteID: note.id, manager: manager) { showHistory = false }
                }

                // Checklist toggle
                Button {
                    withAnimation(.spring(response: 0.25)) {
                        isChecklistVisible.toggle()
                    }
                } label: {
                    Image(systemName: isChecklistVisible || !note.checklist.isEmpty ? "checklist.checked" : "checklist")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.tabTextColor.opacity(0.85))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Việc cần làm (Checklist)")

                // Aa Format button
                Menu {
                    ForEach([10, 12, 13, 14, 16, 18, 22], id: \.self) { size in
                        Button("Cỡ chữ \(size)") {
                            manager.updateNote(id: note.id) { $0.fontSize = Double(size) }
                        }
                    }
                } label: {
                    Text("Aa")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.tabTextColor.opacity(0.85))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Định dạng kiểu chữ")

                // Search button
                Button {
                    withAnimation(.spring(response: 0.25)) {
                        isSearchVisible.toggle()
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.tabTextColor.opacity(0.85))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Tìm kiếm trong ghi chú")
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 6)

            // Optional Search Bar
            if isSearchVisible {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.tabTextColor.opacity(0.6))
                    TextField("Tìm trong nội dung…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.tabTextColor)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(theme.tabTextColor.opacity(0.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(theme.tabTextColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
            }

            // Body Content: Clean TextEditor with Custom Font Size
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    if note.content.isEmpty {
                        Text("Gõ nhanh nội dung cần nhớ…")
                            .font(.system(size: note.resolvedFontSize))
                            .foregroundStyle(theme.tabTextColor.opacity(0.45))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }

                    TextEditor(
                        text: Binding(
                            get: { note.content },
                            set: { val in
                                manager.lockOpen(noteId: note.id)
                                manager.updateNote(id: note.id) { $0.content = val }
                            }
                        )
                    )
                    .font(.system(size: note.resolvedFontSize, weight: .regular))
                    .foregroundStyle(theme.tabTextColor)
                    .lineSpacing(4)
                    .scrollContentBackground(.hidden)
                    .background(theme.cardPastelBackground)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                }
                .frame(minHeight: 120, maxHeight: .infinity)

                // Checklist Section
                if !note.checklist.isEmpty || isChecklistVisible {
                    VStack(alignment: .leading, spacing: 4) {
                        Divider()
                            .background(theme.tabTextColor.opacity(0.18))
                            .padding(.horizontal, 12)

                        HStack {
                            Text("CHECKLIST")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(theme.tabTextColor.opacity(0.75))
                                .tracking(0.6)

                            Spacer()

                            let done = note.checklist.filter(\.isDone).count
                            Text("\(done)/\(note.checklist.count)")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(theme.tabTextColor.opacity(0.75))
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 2)

                        ScrollView {
                            VStack(spacing: 3) {
                                ForEach(note.checklist) { item in
                                    NoteChecklistItemRow(noteId: note.id, item: item, manager: manager)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 2)
                        }
                        .frame(maxHeight: 110)

                        // Add checklist item field
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.tabTextColor.opacity(0.8))

                            TextField("Thêm việc cần làm… (Enter)", text: $newItemText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11))
                                .foregroundStyle(theme.tabTextColor)
                                .onSubmit {
                                    submitTask()
                                }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(theme.tabTextColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                        .padding(.horizontal, 12)
                        .padding(.bottom, 4)
                    }
                }
            }

            Divider()
                .background(theme.tabTextColor.opacity(0.18))
                .padding(.horizontal, 12)

            // Seven theme colors and compact actions.
            HStack(spacing: 8) {
                // Keep the action row readable at the card minimum width.
                HStack(spacing: 6) {
                    ForEach(StickyColorTheme.palette.filter { $0 != .glass }) { c in
                        Button {
                            withAnimation(.spring(response: 0.25)) {
                                manager.updateNote(id: note.id) { $0.colorTheme = c }
                            }
                        } label: {
                            Circle()
                                .fill(c.accentColor)
                                .frame(width: 13, height: 13)
                                .overlay(
                                    Circle()
                                        .strokeBorder(theme.tabTextColor, lineWidth: theme == c ? 1.6 : 0)
                                        .padding(-2.5)
                                )
                        }
                        .buttonStyle(.plain)
                        .transToolsButtonCursor()
                        .help("Đổi màu \(c.title)")
                    }
                }

                Spacer(minLength: 4)

                // Copy full note
                Button {
                    copyContent()
                } label: {
                    Image(systemName: justCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5))
                        .foregroundStyle(justCopied ? Color.green : theme.tabTextColor.opacity(0.75))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help(justCopied ? "Đã sao chép" : "Sao chép toàn bộ")

                // Detach / Tách button
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        manager.detachNote(id: note.id)
                        manager.closeActiveCard()
                    }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 22)
                    .foregroundStyle(theme.tabTextColor.opacity(0.85))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(theme.tabTextColor.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Tách ra cửa sổ nổi độc lập trên Desktop")

                // Delete Trash Button
                Button {
                    withAnimation(.spring(response: 0.25)) {
                        manager.closeActiveCard()
                        manager.deleteStickyNote(id: note.id)
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(isTrashHovered ? Color.red : theme.tabTextColor.opacity(0.75))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .onHover { isTrashHovered = $0 }
                .help("Xóa ghi chú này")

                // Close Button
                Button {
                    manager.closeActiveCard()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 22)
                        .foregroundStyle(theme.tabTextColor.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(theme.tabTextColor.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Đóng ghi chú (Esc)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func submitTask() {
        let trimmed = newItemText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manager.lockOpen(noteId: note.id)
        manager.addChecklistItem(toNoteId: note.id, title: trimmed)
        newItemText = ""
    }

    private func copyContent() {
        var fullText = note.title.isEmpty ? "" : (note.title + "\n\n")
        fullText += note.content
        if !note.checklist.isEmpty {
            let checkText = note.checklist.map { ($0.isDone ? "[x] " : "[ ] ") + $0.title }.joined(separator: "\n")
            fullText += "\n\n" + checkText
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(fullText, forType: .string)
        justCopied = true
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            justCopied = false
        }
    }
}

// MARK: - Independent Floating Sticky Note (Cửa Sổ Nổi Tự Do Desktop với Drag Chuẩn Native)

public struct SingleFloatingStickyNoteView: View {
    let noteId: UUID
    @ObservedObject private var manager = MacUtilitiesManager.shared
    @State private var newItemText: String = ""
    @State private var justCopied: Bool = false
    @State private var isTrashHovered: Bool = false

    public init(noteId: UUID) {
        self.noteId = noteId
    }

    private var note: StickyNoteItem {
        manager.stickyNotes.first(where: { $0.id == noteId }) ?? StickyNoteItem(title: "Ghi chú")
    }

    private var theme: StickyColorTheme {
        note.colorTheme
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header Bar with StickyWindowDragArea for 100% reliable native dragging!
            StickyWindowDragArea {
                HStack(spacing: 6) {
                    // Traffic dots
                    HStack(spacing: 5) {
                        Circle().fill(Color.red.opacity(0.85)).frame(width: 9, height: 9)
                            .onTapGesture { manager.dockNote(id: noteId) }
                            .help("Dock lại vào cụm mép phải")

                        Circle().fill(Color.yellow.opacity(0.85)).frame(width: 9, height: 9)
                            .onTapGesture {
                                manager.updateNote(id: noteId) { $0.isCollapsed.toggle() }
                            }
                            .help("Thu gọn / Mở rộng thanh mini")
                    }
                    .padding(.trailing, 2)

                    // Dedicated Grip Handle
                    StickyGripHandle()

                    // Title
                    TextField(
                        "Tiêu đề…",
                        text: Binding(
                            get: { note.title },
                            set: { val in manager.updateNote(id: noteId) { $0.title = val } }
                        )
                    )
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .textFieldStyle(.plain)
                    .foregroundStyle(theme.tabTextColor)

                    Spacer(minLength: 4)

                    // Pin toggle
                    Button {
                        let newPin = !note.isPinned
                        manager.updateNote(id: noteId) { $0.isPinned = newPin }
                        QuickNotePanelController.shared.setDetachedWindowPinned(noteId: noteId, isPinned: newPin)
                    } label: {
                        Image(systemName: note.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10, weight: note.isPinned ? .bold : .medium))
                            .foregroundStyle(theme.tabTextColor)
                            .frame(width: 20, height: 20)
                            .background(
                                note.isPinned ? theme.tabTextColor.opacity(0.15) : Color.clear,
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .transToolsButtonCursor()
                    .help(note.isPinned ? "Đang ghim luôn trên cùng" : "Ghim luôn nổi trên cùng")

                    // Color Palette Selector
                    Menu {
                        ForEach(StickyColorTheme.palette) { c in
                            Button {
                                manager.updateNote(id: noteId) { $0.colorTheme = c }
                            } label: {
                                HStack {
                                    Text(c.title)
                                    if theme == c {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Circle()
                            .fill(theme.accentColor)
                            .frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(theme.tabTextColor, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .transToolsButtonCursor()
                    .help("Đổi màu ghi chú")

                    // Opacity Menu
                    Menu {
                        Button("Độ mờ 100%") { manager.updateNote(id: noteId) { $0.opacity = 1.0 } }
                        Button("Độ mờ 85%") { manager.updateNote(id: noteId) { $0.opacity = 0.85 } }
                        Button("Độ mờ 65%") { manager.updateNote(id: noteId) { $0.opacity = 0.65 } }
                        Button("Độ mờ 45%") { manager.updateNote(id: noteId) { $0.opacity = 0.45 } }
                    } label: {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.tabTextColor.opacity(0.75))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .transToolsButtonCursor()
                    .help("Độ mờ xuyên thấu")

                    // Dock Button
                    Button {
                        manager.dockNote(id: noteId)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.right.to.line")
                                .font(.system(size: 8, weight: .bold))
                            Text("Dock")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(theme.tabTextColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(theme.tabTextColor.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .transToolsButtonCursor()
                    .help("Dock lại vào cụm mép phải màn hình")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            }

            // Body if not collapsed
            if !note.isCollapsed {
                VStack(alignment: .leading, spacing: 0) {
                    Divider()
                        .background(theme.tabTextColor.opacity(0.18))

                    ZStack(alignment: .topLeading) {
                        if note.content.isEmpty {
                            Text("Gõ nội dung ghi chú…")
                                .font(.system(size: note.resolvedFontSize))
                                .foregroundStyle(theme.tabTextColor.opacity(0.45))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .allowsHitTesting(false)
                        }

                        TextEditor(
                            text: Binding(
                                get: { note.content },
                                set: { val in manager.updateNote(id: noteId) { $0.content = val } }
                            )
                        )
                        .font(.system(size: note.resolvedFontSize))
                        .foregroundStyle(theme.tabTextColor)
                        .lineSpacing(3.5)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                    .frame(minHeight: 80, maxHeight: .infinity)

                    // Checklist items
                    if !note.checklist.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Divider()
                                .background(theme.tabTextColor.opacity(0.18))

                            HStack {
                                Text("VIỆC CẦN LÀM")
                                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(theme.tabTextColor.opacity(0.75))
                                    .tracking(0.5)

                                Spacer()

                                let done = note.checklist.filter(\.isDone).count
                                Text("\(done)/\(note.checklist.count)")
                                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.tabTextColor.opacity(0.75))
                            }
                            .padding(.horizontal, 10)
                            .padding(.top, 3)

                            ScrollView {
                                VStack(spacing: 3) {
                                    ForEach(note.checklist) { item in
                                        NoteChecklistItemRow(noteId: noteId, item: item, manager: manager)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                            }
                            .frame(maxHeight: 120)
                        }
                    }

                    Divider()
                        .background(theme.tabTextColor.opacity(0.18))

                    // Bottom Bar
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(theme.tabTextColor.opacity(0.8))

                            TextField("Thêm việc…", text: $newItemText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.tabTextColor)
                                .onSubmit {
                                    submitTask()
                                }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(theme.tabTextColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))

                        Spacer(minLength: 2)

                        let words = note.content.split(whereSeparator: \.isWhitespace).count
                        Text("\(words) từ")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.tabTextColor.opacity(0.6))

                        Button {
                            copyNoteContent()
                        } label: {
                            Image(systemName: justCopied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 9.5))
                                .foregroundStyle(justCopied ? Color.green : theme.tabTextColor.opacity(0.75))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                        .transToolsButtonCursor()
                        .help(justCopied ? "Đã sao chép" : "Sao chép toàn bộ")

                        Button {
                            manager.deleteStickyNote(id: noteId)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 9.5))
                                .foregroundStyle(isTrashHovered ? Color.red : theme.tabTextColor.opacity(0.7))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                        .transToolsButtonCursor()
                        .onHover { isTrashHovered = $0 }
                        .help("Xóa ghi chú này")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                }
            }
        }
        .frame(minWidth: 260, maxWidth: .infinity, minHeight: note.isCollapsed ? 38 : 160, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(theme.cardPastelBackground.opacity(note.opacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.20), radius: 14, x: 0, y: 6)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.20), radius: 14, x: 0, y: 6)
    }

    private func submitTask() {
        let trimmed = newItemText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manager.addChecklistItem(toNoteId: noteId, title: trimmed)
        newItemText = ""
    }

    private func copyNoteContent() {
        var fullText = note.title.isEmpty ? "" : (note.title + "\n\n")
        fullText += note.content
        if !note.checklist.isEmpty {
            let checkText = note.checklist.map { ($0.isDone ? "[x] " : "[ ] ") + $0.title }.joined(separator: "\n")
            fullText += "\n\n" + checkText
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(fullText, forType: .string)
        justCopied = true
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            justCopied = false
        }
    }
}

// MARK: - Slide-Out Shelf Drawer (Danh Sách Toàn Bộ Note)

public struct StickyNotesDrawerView: View {
    @ObservedObject private var manager = MacUtilitiesManager.shared

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            // Header Bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "note.text.badge.plus")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(TransToolsTheme.accent)

                    Text("Ghi Chú & Việc Cần Làm")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.primary)

                    Text("\(manager.stickyNotes.count)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color(nsColor: .separatorColor).opacity(0.12), in: Capsule())
                }

                Spacer()

                Button {
                    manager.createNewStickyNote(colorTheme: .mint)
                } label: {
                    Label("Thêm Note", systemImage: "plus")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                .transToolsButtonCursor()
                .help("Tạo thêm một ghi chú độc lập mới")

                Button {
                    QuickNotePanelController.shared.closeDrawer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color(nsColor: .separatorColor).opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Thu gọn vào mép phải (Esc)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(TransToolsTheme.elevatedSurface)

            Rectangle()
                .fill(Color(nsColor: .separatorColor).opacity(0.2))
                .frame(height: 1)

            // Scrollable List of Independent Cards
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(manager.stickyNotes) { note in
                        StickyNoteCardView(note: note)
                    }
                }
                .padding(12)
            }
        }
        .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(TransToolsTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.2), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.20), radius: 14, x: -4, y: 4)
    }
}

public struct StickyNoteCardView: View {
    let note: StickyNoteItem
    @ObservedObject private var manager = MacUtilitiesManager.shared
    @State private var newItemText: String = ""
    @State private var justCopied: Bool = false
    @State private var isTrashHovered: Bool = false

    public init(note: StickyNoteItem) {
        self.note = note
    }

    private var theme: StickyColorTheme {
        note.colorTheme
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Card Header
            HStack(spacing: 6) {
                // Color Theme indicator dot
                Circle()
                    .fill(theme.accentColor)
                    .frame(width: 9, height: 9)
                    .shadow(color: theme.accentColor.opacity(0.4), radius: 2)

                // Editable Title
                TextField(
                    "Tiêu đề ghi chú…",
                    text: Binding(
                        get: { note.title },
                        set: { val in manager.updateNote(id: note.id) { $0.title = val } }
                    )
                )
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .textFieldStyle(.plain)
                .foregroundStyle(Color.primary)

                Spacer(minLength: 4)

                // Color Picker Menu
                Menu {
                    ForEach(StickyColorTheme.allCases) { c in
                        Button {
                            manager.updateNote(id: note.id) { $0.colorTheme = c }
                        } label: {
                            HStack {
                                Text(c.title)
                                if theme == c {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.accentColor)
                        .frame(width: 20, height: 20)
                        .background(theme.accentColor.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help("Đổi màu thẻ ghi chú")

                // Detach / Dock Floating Window Button
                if note.isDetached {
                    Button {
                        manager.dockNote(id: note.id)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.right.to.line")
                                .font(.system(size: 8.5, weight: .bold))
                            Text("Dock")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(theme.accentColor.opacity(0.15), in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.accentColor.opacity(0.35), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .transToolsButtonCursor()
                    .help("Thu ghi chú nổi trở lại ngăn kéo")
                } else {
                    Button {
                        manager.detachNote(id: note.id)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 8, weight: .bold))
                            Text("Tách nổi")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color(nsColor: .separatorColor).opacity(0.12), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor).opacity(0.2), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .transToolsButtonCursor()
                    .help("Tách ghi chú thành cửa sổ nổi độc lập trên màn hình")
                }

                // Delete Button
                Button {
                    manager.deleteStickyNote(id: note.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 9))
                        .foregroundStyle(isTrashHovered ? Color.red : Color.secondary.opacity(0.75))
                        .frame(width: 18, height: 18)
                        .background(
                            (isTrashHovered ? Color.red.opacity(0.12) : Color.clear),
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .onHover { isTrashHovered = $0 }
                .help("Xóa ghi chú này")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.headerBackground.opacity(0.65))

            Rectangle()
                .fill(theme.borderColor)
                .frame(height: 1)

            // Text Content Editor
            ZStack(alignment: .topLeading) {
                if note.content.isEmpty {
                    Text("Gõ nội dung cần nhớ…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.secondary.opacity(0.6))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .allowsHitTesting(false)
                }

                TextEditor(
                    text: Binding(
                        get: { note.content },
                        set: { val in
                            manager.updateNote(id: note.id) { $0.content = val }
                        }
                    )
                )
                .font(.system(size: 11.5))
                .lineSpacing(2.5)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            .frame(minHeight: 65, maxHeight: 130)

            // Inline Checklist Items
            if !note.checklist.isEmpty {
                VStack(spacing: 2) {
                    Rectangle()
                        .fill(theme.borderColor.opacity(0.7))
                        .frame(height: 1)
                    ForEach(note.checklist) { item in
                        NoteChecklistItemRow(noteId: note.id, item: item, manager: manager)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }

            Rectangle()
                .fill(theme.borderColor)
                .frame(height: 1)

            // Card Footer
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.accentColor)

                    TextField("Thêm việc…", text: $newItemText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5))
                        .onSubmit {
                            submitTask()
                        }
                }
                .transToolsControlBox(height: 24, horizontalPadding: 6)

                Spacer(minLength: 2)

                let words = note.content.split(whereSeparator: \.isWhitespace).count
                let done = note.checklist.filter(\.isDone).count
                let total = note.checklist.count
                if total > 0 {
                    Text("\(done)/\(total) việc")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.secondary)
                } else {
                    Text("\(words) từ")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.secondary)
                }

                Button {
                    copyNoteContent()
                } label: {
                    Image(systemName: justCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 9))
                        .foregroundStyle(justCopied ? Color.green : Color.secondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .help(justCopied ? "Đã sao chép" : "Sao chép nội dung")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(theme.headerBackground.opacity(0.4))
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(theme.backgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.borderColor, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: Color.black.opacity(0.08), radius: 3, x: 0, y: 1.5)
    }

    private func submitTask() {
        let trimmed = newItemText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        manager.addChecklistItem(toNoteId: note.id, title: trimmed)
        newItemText = ""
    }

    private func copyNoteContent() {
        var fullText = note.title.isEmpty ? "" : (note.title + "\n\n")
        fullText += note.content
        if !note.checklist.isEmpty {
            let checkText = note.checklist.map { ($0.isDone ? "[x] " : "[ ] ") + $0.title }.joined(separator: "\n")
            fullText += "\n\n" + checkText
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(fullText, forType: .string)
        justCopied = true
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            justCopied = false
        }
    }
}

// Backward-compatible alias
public struct StickyDockHandleView: View {
    public init() {}
    public var body: some View {
        StickyDockClusterView()
    }
}

public struct FloatingQuickNoteView: View {
    public init() {}
    public var body: some View {
        StickyNotesDrawerView()
    }
}

struct NoteChecklistItemRow: View {
    let noteId: UUID
    let item: QuickChecklistItem
    @ObservedObject var manager: MacUtilitiesManager
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                    manager.toggleChecklistItem(noteId: noteId, itemId: item.id)
                }
            } label: {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 11.5, weight: item.isDone ? .semibold : .regular))
                    .foregroundStyle(item.isDone ? TransToolsTheme.accent : Color.secondary.opacity(0.65))
            }
            .buttonStyle(.plain)
            .transToolsButtonCursor()

            Text(item.title)
                .font(.system(size: 11, weight: item.isDone ? .regular : .medium))
                .strikethrough(item.isDone, color: Color.secondary.opacity(0.6))
                .foregroundStyle(item.isDone ? Color.secondary.opacity(0.6) : Color.primary.opacity(0.88))
                .lineLimit(2)

            Spacer()

            if hovered {
                Button {
                    manager.deleteChecklistItem(noteId: noteId, itemId: item.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 14, height: 14)
                        .background(Color(nsColor: .separatorColor).opacity(0.15), in: Circle())
                }
                .buttonStyle(.plain)
                .transToolsButtonCursor()
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3.5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(hovered ? Color(nsColor: .separatorColor).opacity(0.12) : Color.clear)
        )
        .onHover { hovered = $0 }
    }
}

private struct ChecklistItemRow: View {
    let item: QuickChecklistItem
    @ObservedObject var manager: MacUtilitiesManager
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 6) {
            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                    manager.toggleChecklistItem(item.id)
                }
            } label: {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12, weight: item.isDone ? .semibold : .regular))
                    .foregroundStyle(item.isDone ? Color(red: 0.15, green: 0.65, blue: 0.35) : Color.secondary.opacity(0.65))
            }
            .buttonStyle(.plain)

            Text(item.title)
                .font(.system(size: 11.5, weight: item.isDone ? .regular : .medium))
                .strikethrough(item.isDone, color: Color.secondary.opacity(0.6))
                .foregroundStyle(item.isDone ? Color.secondary.opacity(0.6) : Color.primary.opacity(0.85))
                .lineLimit(2)

            Spacer()

            if hovered {
                Button {
                    manager.removeChecklistItem(item.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 15, height: 15)
                        .background(Color.black.opacity(0.04), in: Circle())
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(hovered ? Color.black.opacity(0.035) : Color.white.opacity(0.06))
        )
        .onHover { hovered = $0 }
    }
}

// MARK: - Drag & Drop URL Extraction Helper

private func handleFileDrop(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) -> Bool {
    guard !providers.isEmpty else { return false }
    for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let resolvedURL: URL?
            if let data = item as? Data {
                resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
            } else if let url = item as? URL {
                resolvedURL = url
            } else if let nsurl = item as? NSURL {
                resolvedURL = nsurl as URL
            } else {
                resolvedURL = nil
            }
            if let url = resolvedURL {
                Task { @MainActor in
                    completion([url])
                }
            }
        }
    }
    return true
}
