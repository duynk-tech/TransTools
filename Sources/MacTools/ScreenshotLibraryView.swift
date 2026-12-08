import SharedCore
import AppKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Sidebar "Ảnh": captures and imported photos grouped by day, searchable by title and recognised text.
struct ScreenshotLibraryView: View {
    @ObservedObject private var library = ScreenshotLibrary.shared
    @State private var showingTrash = false
    /// Selection mode: a click ticks a photo instead of selecting only it.
    @State private var selecting = false
    @AppStorage(ScreenshotPreferences.formatKey) private var formatKey = ScreenshotFormat.png.rawValue
    @AppStorage(ScreenshotPreferences.qualityKey) private var quality = 0.85
    @AppStorage(ScreenshotPreferences.retentionKey) private var retentionDays = 0
    @AppStorage(ScreenshotPreferences.folderKey) private var folderPath = ""
    @State private var photoPicks: [PhotosPickerItem] = []
    @State private var dropTargeted = false
    @State private var importingImages = false
    @State private var importError: String?

    var body: some View {
        if let session = library.editing {
            EmbeddedImageEditor(session: session)
                .equatable()
                .id(session.item.id)
                .transition(.opacity)
        } else {
            libraryPage
        }
    }

    private var libraryPage: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().opacity(0.45)
            if showingTrash {
                trashGrid
            } else if library.visibleItems.isEmpty {
                emptyState
            } else {
                grid
            }
            if !library.lastTrashed.isEmpty {
                undoBanner
            }
            Divider().opacity(0.45)
            footer
        }
        .background(TransToolsTheme.background)
        .alert("Không nhập được ảnh", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("Đóng", role: .cancel) { importError = nil }
        } message: { Text(importError ?? "") }
        .onAppear {
            library.loadIfNeeded()
            // After the page is on screen, so the question appears over the library it is about.
            DispatchQueue.main.async { library.promptAutoCleanupIfNeeded() }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            importDropped(providers)
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(TransToolsTheme.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .onExitCommand {
            guard selecting || !library.selection.isEmpty else { return }
            selecting = false
            library.selection.removeAll()
        }
        .background {
            Button("") {
                selecting = true
                library.selection = Set(library.visibleItems.map(\.id))
            }
            .keyboardShortcut("a", modifiers: .command)
            .disabled(showingTrash || library.visibleItems.isEmpty)
            .opacity(0)
            .accessibilityHidden(true)
        }
        .onDeleteCommand {
            guard !showingTrash, !library.selection.isEmpty else { return }
            library.moveToTrash(library.selection)
        }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            TransToolsSearchField(placeholder: "Tìm theo tên hoặc chữ trong ảnh", text: $library.searchText, width: 220)
            TransToolsSegmented(selection: $library.filter,
                                options: ScreenshotLibrary.Filter.allCases.map { ($0, $0.rawValue) })
            Menu {
                Picker("Nguồn", selection: $library.sourceFilter) {
                    ForEach(ScreenshotLibrary.SourceFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: library.sourceFilter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
            }
            .menuStyle(TransToolsDropdownMenuStyle())
            .fixedSize()
            .help("Lọc theo nguồn ảnh (\(library.sourceFilter.rawValue))")
            Spacer(minLength: 10)
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    selecting.toggle()
                    if !selecting { library.selection.removeAll() }
                }
            } label: {
                Image(systemName: selecting ? "checkmark.circle.fill" : "checkmark.circle")
            }
            .buttonStyle(TransToolsActionButtonStyle(prominent: selecting))
            .fixedSize()
            .help(selecting ? "Thoát chế độ chọn (Esc)" : "Chọn nhiều ảnh để xuất, chia sẻ, áp preset hoặc xoá (⌘A chọn tất cả)")
            optionsMenu
            Menu {
                ForEach(RegionPickerMode.allCases) { mode in
                    Button(mode.title) {
                        ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate(mode: mode)
                    }
                }
            } label: {
                Image(systemName: "camera.viewfinder")
            }
            .menuStyle(TransToolsDropdownMenuStyle())
            .help("Chụp vùng, cửa sổ hoặc toàn màn hình")
            PhotosPicker(selection: $photoPicks, matching: .images) {
                Image(systemName: "photo.stack")
            }
            .buttonStyle(TransToolsActionButtonStyle())
            .fixedSize()
            .disabled(importingImages)
            .help("Chọn ảnh từ thư viện Ảnh của máy")
            .onChange(of: photoPicks) { _, picks in importPhotos(picks) }
            Button {
                importImages()
            } label: {
                if importingImages { ProgressView().controlSize(.small) }
                else { Image(systemName: "photo.badge.plus") }
            }
            .buttonStyle(TransToolsActionButtonStyle(prominent: true))
            .fixedSize()
            .disabled(importingImages)
            .help("Nhập ảnh từ Finder (JPG, PNG, HEIC, RAW…), hoặc kéo thả ảnh vào đây")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var optionsMenu: some View {
        Menu {
            Picker("Định dạng xuất", selection: $formatKey) {
                ForEach(ScreenshotFormat.allCases) { Text("\($0.title) · \($0.hint)").tag($0.rawValue) }
            }
            Picker("Chất lượng JPG / HEIC", selection: $quality) {
                Text("Cao (95%)").tag(0.95)
                Text("Cân bằng (85%)").tag(0.85)
                Text("Nhẹ (70%)").tag(0.7)
            }
            Divider()
            Menu("Lưu nhanh vào: \(ScreenshotPreferences.exportFolder.lastPathComponent)") {
                ForEach([FileManager.SearchPathDirectory.desktopDirectory, .downloadsDirectory, .picturesDirectory, .documentDirectory], id: \.rawValue) { directory in
                    if let url = FileManager.default.urls(for: directory, in: .userDomainMask).first {
                        Button(url.lastPathComponent) { folderPath = url.path }
                    }
                }
                Divider()
                Button("Chọn thư mục khác…") { chooseFolder() }
            }
            Divider()
            Picker("Gợi ý dọn ảnh cũ", selection: $retentionDays) {
                Text("Không bao giờ").tag(0)
                Text("Sau 30 ngày").tag(30)
                Text("Sau 90 ngày").tag(90)
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
        }
        .menuStyle(TransToolsDropdownMenuStyle())
        .help("Định dạng xuất, thư mục lưu nhanh, dọn ảnh cũ (luôn hỏi trước, không đụng ảnh ★)")
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Chọn"
        panel.directoryURL = ScreenshotPreferences.exportFolder
        if panel.runModal() == .OK, let url = panel.url { folderPath = url.path }
    }

    // MARK: Grid

    private var grid: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(library.sections, id: \.title) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(section.title)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14, alignment: .top)], spacing: 14) {
                            ForEach(section.items) { item in
                                ScreenshotCard(item: item, selected: library.selection.contains(item.id), selecting: selecting)
                                    .onTapGesture(count: 2) { if !selecting { open(item) } }
                                    .onTapGesture { select(item) }
                                    .contextMenu { itemMenu(item) }
                                    .onDrag { dragProvider(item) }
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .contentShape(Rectangle())
        .onTapGesture { library.selection.removeAll() }
    }

    private var emptyState: some View {
        TransToolsEmptyState(
            icon: library.searchText.isEmpty ? "photo.on.rectangle.angled" : "magnifyingglass",
            title: library.searchText.isEmpty ? "Chưa có ảnh chụp" : "Không tìm thấy ảnh",
            message: library.searchText.isEmpty
                ? "Mọi ảnh bạn chụp sẽ tự lưu ở đây, kèm chú thích để sửa lại bất cứ lúc nào."
                : "Thử từ khác. Chữ trong ảnh được nhận dạng tự động sau khi chụp.",
            actionTitle: library.searchText.isEmpty ? "Chụp vùng màn hình" : nil,
            color: .photos
        ) {
            ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate(mode: .area)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var trashGrid: some View {
        Group {
            if library.trashedItems.isEmpty {
                TransToolsEmptyState(icon: "trash", title: "Thùng rác trống")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 14, alignment: .top)], spacing: 14) {
                        ForEach(library.trashedItems) { item in
                            ScreenshotCard(item: item, selected: false)
                                .opacity(0.75)
                                .contextMenu {
                                    Button("Khôi phục") { library.restore([item.id]) }
                                }
                                .onTapGesture(count: 2) { library.restore([item.id]) }
                        }
                    }
                    .padding(20)
                }
            }
        }
    }

    private var undoBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash")
                .foregroundStyle(.secondary)
            Text("Đã chuyển \(library.lastTrashed.count) ảnh vào Thùng rác của thư viện.")
                .font(.system(size: 12))
            Spacer()
            Button("Hoàn tác") { library.undoTrash() }
                .buttonStyle(TransToolsActionButtonStyle(height: 28))
                .keyboardShortcut("z", modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(TransToolsTheme.accent.opacity(0.08))
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            if showingTrash {
                Text("\(library.trashedItems.count) ảnh trong Thùng rác")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Khôi phục tất cả") { library.restore(Set(library.trashedItems.map(\.id))) }
                    .buttonStyle(TransToolsActionButtonStyle())
                    .disabled(library.trashedItems.isEmpty)
                Button("Xoá vĩnh viễn…") { library.confirmEmptyTrash() }
                    .buttonStyle(TransToolsActionButtonStyle())
                    .disabled(library.trashedItems.isEmpty)
                Button("Xong") { showingTrash = false }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true))
            } else {
                if library.selection.count > 1 || (selecting && !library.selection.isEmpty) {
                    Text("Đã chọn \(library.selection.count) ảnh")
                        .font(.system(size: 12, weight: .semibold))
                } else {
                    Text(statusText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                if selecting {
                    let allIDs = Set(library.visibleItems.map(\.id))
                    Button(library.selection == allIDs ? "Bỏ chọn" : "Chọn tất cả") {
                        library.selection = library.selection == allIDs ? [] : allIDs
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                    .disabled(allIDs.isEmpty)
                }
                Spacer()
                if !library.selection.isEmpty {
                    presetMenu(for: library.selection, compact: true)
                        .menuStyle(TransToolsDropdownMenuStyle())
                    Button {
                        library.exportItems(library.selection)
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                    .help("Xuất \(library.selection.count) ảnh ra \(ScreenshotPreferences.format.title) vào thư mục bạn chọn")
                    Button {
                        library.share(library.selection)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                    .help("Chia sẻ")
                    Button {
                        library.toggleFavorite(library.selection)
                    } label: {
                        Image(systemName: "star")
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                    .help("Yêu thích")
                    Button {
                        library.moveToTrash(library.selection)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                    .help("Chuyển vào Thùng rác")
                }
                if library.selection.isEmpty {
                Menu {
                    Button("Ảnh cũ hơn 30 ngày…") { library.confirmCleanup(olderThanDays: 30) }
                    Button("Ảnh cũ hơn 90 ngày…") { library.confirmCleanup(olderThanDays: 90) }
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .menuStyle(TransToolsDropdownMenuStyle())
                .help("Dọn ảnh cũ (trừ ảnh ★) vào Thùng rác của thư viện")
                Button {
                    library.selection.removeAll()
                    showingTrash = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                        if !library.trashedItems.isEmpty {
                            Text("\(library.trashedItems.count)")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        }
                    }
                }
                .buttonStyle(TransToolsActionButtonStyle())
                .help("Thùng rác (\(library.trashedItems.count))")
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var statusText: String {
        let count = library.activeItems.count
        guard count > 0 else { return "Chưa có ảnh" }
        let size = ByteCountFormatter.string(fromByteCount: library.totalBytes, countStyle: .file)
        let selected = library.selection.isEmpty ? "" : " · đã chọn \(library.selection.count)"
        return "\(count) ảnh · \(size)\(selected)"
    }

    // MARK: Actions

    @ViewBuilder
    private func itemMenu(_ item: ScreenshotItem) -> some View {
        Button("Mở để chỉnh sửa") { open(item) }
        Divider()
        Button("Sao chép ảnh") { library.copyToPasteboard(item) }
        Button("Lưu ra…") { library.saveAs(item) }
        Button("Lưu nhanh vào \(ScreenshotPreferences.exportFolder.lastPathComponent)") {
            if let url = library.quickSave(item) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        Button("Chia sẻ…") { library.share(library.selection.contains(item.id) ? library.selection : [item.id]) }
        Button("Hiện trong Finder") { library.revealInFinder(item) }
        Button("Ghim lên màn hình") { library.pin(item) }
        Divider()
        Button(item.isFavorite ? "Bỏ yêu thích" : "Yêu thích") { library.toggleFavorite([item.id]) }
        Button("Đổi tên…") { rename(item) }
        Button("Nhân bản") { library.duplicate(item.id) }
        presetMenu(for: library.selection.contains(item.id) ? library.selection : [item.id])
        if let text = item.ocrText, !text.isEmpty {
            Button("Sao chép chữ trong ảnh") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
        Divider()
        Button("Chuyển vào Thùng rác") {
            library.moveToTrash(library.selection.contains(item.id) ? library.selection : [item.id])
        }
    }

    private func select(_ item: ScreenshotItem) {
        if selecting {
            if library.selection.contains(item.id) { library.selection.remove(item.id) } else { library.selection.insert(item.id) }
            return
        }
        if NSEvent.modifierFlags.contains(.command) {
            if library.selection.contains(item.id) { library.selection.remove(item.id) } else { library.selection.insert(item.id) }
        } else if NSEvent.modifierFlags.contains(.shift), let anchor = library.selection.first,
                  let from = library.visibleItems.firstIndex(where: { $0.id == anchor }),
                  let to = library.visibleItems.firstIndex(where: { $0.id == item.id }) {
            library.selection = Set(library.visibleItems[min(from, to)...max(from, to)].map(\.id))
        } else {
            library.selection = [item.id]
        }
    }

    private func open(_ item: ScreenshotItem) {
        withAnimation(.easeOut(duration: 0.18)) { library.beginEditing(item) }
    }

    private func dragProvider(_ item: ScreenshotItem) -> NSItemProvider {
        guard let url = library.exportFile(item) else { return NSItemProvider() }
        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
    }

    private func rename(_ item: ScreenshotItem) {
        let alert = NSAlert()
        alert.messageText = "Đổi tên ảnh"
        let field = NSTextField(string: item.title)
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Đổi tên")
        alert.addButton(withTitle: "Huỷ")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        library.rename(item.id, to: field.stringValue)
    }

    /// Applies a built-in filter or a saved preset to the chosen images.
    private func presetMenu(for ids: Set<UUID>, compact: Bool = false) -> some View {
        let userPresets = UserPresetStore.load()
        let title = ids.count > 1 ? "Áp preset cho \(ids.count) ảnh" : "Áp preset"
        return Menu {
            if !userPresets.isEmpty {
                Section("Preset của tôi") {
                    ForEach(userPresets) { preset in
                        Button(preset.name) {
                            library.applyPhotoEdits(to: ids) { photo in
                                photo.adjust = preset.adjust
                                photo.curves = preset.curves
                                photo.hsl = preset.hsl
                                photo.preset = nil
                            }
                        }
                    }
                }
            }
            Section("Bộ lọc") {
                ForEach(PhotoPreset.all) { preset in
                    Button(preset.title) { library.applyPhotoEdits(to: ids) { $0.preset = preset.key; $0.presetAmount = 1 } }
                }
            }
            Divider()
            Button("Bỏ chỉnh màu") {
                library.applyPhotoEdits(to: ids) { photo in
                    let plain = PhotoEdits()
                    photo.adjust = plain.adjust
                    photo.curves = plain.curves
                    photo.hsl = plain.hsl
                    photo.preset = nil
                }
            }
        } label: {
            if compact {
                Image(systemName: "wand.and.stars")
            } else {
                Text(title)
            }
        }
        .help(title)
    }

    private func importPhotos(_ picks: [PhotosPickerItem]) {
        guard !picks.isEmpty else { return }
        photoPicks = []
        importingImages = true
        Task { @MainActor in
            defer { importingImages = false }
            var imported: [ScreenshotItem] = []
            for (index, pick) in picks.enumerated() {
                guard let data = try? await pick.loadTransferable(type: Data.self) else { continue }
                let title = picks.count > 1 ? "Ảnh nhập \(index + 1)" : "Ảnh nhập"
                if let item = await library.importImageInBackground(data: data, title: title) { imported.append(item) }
            }
            if imported.count == 1, let item = imported.first { open(item) }
            if imported.count < picks.count { importError = "Một số ảnh chưa tải hoặc đọc được. Hãy kiểm tra kết nối iCloud và thử lại." }
        }
    }

    private func importDropped(_ providers: [NSItemProvider]) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) else { return }
                Task { @MainActor in _ = await ScreenshotLibrary.shared.importImageInBackground(at: url) }
            }
        }
    }

    private func importImages() {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.image],
            allowsMultiple: true,
            message: "Chọn ảnh để nhập vào thư viện",
            prompt: "Nhập ảnh"
        )
        guard panel.runModal() == .OK else { return }
        StudioFilePicker.rememberDirectory(from: panel.urls)
        let urls = panel.urls
        importingImages = true
        Task { @MainActor in
            defer { importingImages = false }
            var failed: [String] = []
            var imported: [ScreenshotItem] = []
            for url in urls {
                if let item = await library.importImageInBackground(at: url) { imported.append(item) }
                else { failed.append(url.lastPathComponent) }
            }
            if urls.count == 1, let item = imported.first { open(item) }
            if !failed.isEmpty { importError = "Không đọc hoặc lưu được: " + failed.joined(separator: ", ") }
        }
    }
}

/// One capture in the grid: thumbnail on a checkerboard, title, time and size.
private struct ScreenshotCard: View {
    let item: ScreenshotItem
    let selected: Bool
    var selecting = false
    @ObservedObject private var library = ScreenshotLibrary.shared
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                CheckerboardBackground()
                if let image = library.thumbnail(for: item.id) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .padding(8)
                }
            }
            .frame(height: 140)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? TransToolsTheme.accent : Color.secondary.opacity(hovered ? 0.3 : 0.14),
                                  lineWidth: selected ? 2 : 0.8)
            )
            .overlay(alignment: .topTrailing) {
                if item.isFavorite || hovered {
                    Button {
                        library.toggleFavorite([item.id])
                    } label: {
                        Image(systemName: item.isFavorite ? "star.fill" : "star")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(item.isFavorite ? Color.yellow : Color.white)
                            .frame(width: 24, height: 24)
                            .background(Color.black.opacity(0.45), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(6)
                    .help(item.isFavorite ? "Bỏ yêu thích" : "Yêu thích (không bị dọn tự động)")
                }
            }
            .overlay(alignment: .topLeading) {
                if selecting {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, selected ? TransToolsTheme.accent : Color.black.opacity(0.25))
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        .padding(7)
                        .accessibilityLabel(selected ? "Đã chọn" : "Chưa chọn")
                } else if item.isEdited {
                    Image(systemName: "pencil")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(TransToolsTheme.accent, in: Circle())
                        .padding(6)
                        .help("Đã có chú thích")
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(item.createdAt.formatted(date: .omitted, time: .shortened)) · \(item.dimensionText)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .help("Bấm đúp để chỉnh sửa · kéo thả sang app khác")
    }
}

/// Light checkerboard behind thumbnails so transparent and white captures stay visible.
private struct CheckerboardBackground: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 8
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.97)))
            for row in 0..<Int(ceil(size.height / cell)) {
                for column in 0..<Int(ceil(size.width / cell)) where (row + column).isMultiple(of: 2) {
                    context.fill(Path(CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)),
                                 with: .color(Color(white: 0.92)))
                }
            }
        }
    }
}

/// The editor inside the Ảnh page. Equatable on the item so library updates (thumbnails,
/// saves) do not rebuild the editor and re-scale its image.
private struct EmbeddedImageEditor: View, Equatable {
    let session: ScreenshotLibrary.EditingSession

    var body: some View {
        ImageEditorView(image: session.image, item: session.item, embedded: true) {
            withAnimation(.easeOut(duration: 0.18)) { ScreenshotLibrary.shared.endEditing() }
        }
    }
}
