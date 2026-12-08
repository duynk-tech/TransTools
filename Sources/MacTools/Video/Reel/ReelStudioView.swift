import SharedCore
import AVKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// "Tạo Reel": the project library, and the full-window reel editor when one is open.
struct ReelStudioView: View {
    @ObservedObject private var library = ReelLibrary.shared

    var body: some View {
        if let model = library.open {
            ReelEditorView(model: model)
                .id(ObjectIdentifier(model))
                .transition(.opacity)
        } else {
            ReelLibraryView(library: library)
        }
    }
}

// MARK: - Library

private struct ReelLibraryView: View {
    @ObservedObject var library: ReelLibrary
    @State private var renaming: UUID?
    @State private var renameDraft = ""
    @State private var pendingTrash: ReelProject?
    @State private var dropTargeted = false
    @State private var libraryPhotoPicks: [PhotosPickerItem] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tạo Reel").font(.system(size: 17, weight: .semibold))
                    Text("Ghép video, ảnh và nhạc thành video dọc 9:16 cho TikTok, Reels và Shorts.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                PhotosPicker(selection: $libraryPhotoPicks, matching: .images) {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.stack")
                        Text("Apple Photos")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                }
                .buttonStyle(StudioToolbarButtonStyle())
                .help("Chọn ảnh trực tiếp từ Thư viện Apple Photos để tạo Reel")
                .onChange(of: libraryPhotoPicks) { _, picks in
                    guard !picks.isEmpty else { return }
                    let model = library.create()
                    model.importPhotosPickerItems(picks)
                    libraryPhotoPicks = []
                }
                Menu {
                    Button("Mở từ Tải về (Downloads)", systemImage: "arrow.down.circle") {
                        chooseFiles(preferredFolder: .downloads)
                    }
                    Button("Mở từ Thư mục Ảnh (Pictures)", systemImage: "photo.on.rectangle") {
                        chooseFiles(preferredFolder: .pictures)
                    }
                    Divider()
                    Toggle("Mặc định mở Tải về", isOn: Binding(
                        get: { StudioFilePicker.preferredDefaultFolder == .downloads },
                        set: { if $0 { StudioFilePicker.preferredDefaultFolder = .downloads } }
                    ))
                    Toggle("Mặc định mở Thư mục Ảnh", isOn: Binding(
                        get: { StudioFilePicker.preferredDefaultFolder == .pictures },
                        set: { if $0 { StudioFilePicker.preferredDefaultFolder = .pictures } }
                    ))
                } label: {
                    Image(systemName: "plus.rectangle.on.rectangle")
                } primaryAction: {
                    chooseFiles()
                }
                .menuStyle(TransToolsDropdownMenuStyle())
                .help("Chọn nhiều video, ảnh (và một file nhạc) để bắt đầu reel mới")
                Button { withAnimation(.easeOut(duration: 0.18)) { _ = library.create() } } label: { Image(systemName: "plus") }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true))
                    .help("Tạo reel mới")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            Divider().opacity(0.45)

            if library.projects.isEmpty {
                VStack(spacing: 12) {
                    TransToolsEmptyState(icon: "play.rectangle.on.rectangle", title: "Chưa có reel nào",
                                         message: "Kéo video, ảnh hoặc nhạc vào đây, hoặc chọn từ máy để dựng reel đầu tiên.",
                                         actionTitle: "Chọn video, ảnh…", color: .reel) { chooseFiles() }
                    PhotosPicker(selection: $libraryPhotoPicks, matching: .images) {
                        HStack(spacing: 6) {
                            Image(systemName: "photo.stack")
                            Text("Chọn ảnh từ Thư viện Apple Photos")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                    }
                    .buttonStyle(StudioToolbarButtonStyle())
                    .help("Mở Apple Photos để chọn ảnh")
                    .padding(.bottom, 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 220), spacing: 14, alignment: .top)], spacing: 16) {
                        ForEach(library.projects) { card($0) }
                    }
                    .padding(20)
                }
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14).strokeBorder(TransToolsTheme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4])).padding(8)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            withAnimation(.easeOut(duration: 0.18)) { _ = library.create(with: urls) }
            return !urls.isEmpty
        } isTargeted: { dropTargeted = $0 }
        .confirmationDialog("Chuyển “\(pendingTrash?.title ?? "")” vào Thùng rác?", isPresented: Binding(get: { pendingTrash != nil }, set: { if !$0 { pendingTrash = nil } })) {
            Button("Chuyển vào Thùng rác", role: .destructive) { if let p = pendingTrash { library.trash(p) }; pendingTrash = nil }
            Button("Huỷ", role: .cancel) { pendingTrash = nil }
        } message: {
            Text("Chỉ dự án reel bị chuyển đi; video, ảnh và nhạc gốc vẫn ở nguyên chỗ. Có thể lấy lại từ Thùng rác.")
        }
    }

    private func chooseFiles(preferredFolder: StudioDefaultFolder? = nil) {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.movie, .video, .image, .audio],
            allowsMultiple: true,
            message: "Chọn video, ảnh và (tuỳ chọn) một file nhạc cho reel",
            preferredFolder: preferredFolder
        )
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        StudioFilePicker.rememberDirectory(from: panel.urls)
        withAnimation(.easeOut(duration: 0.18)) { _ = library.create(with: panel.urls) }
    }

    private func card(_ project: ReelProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeOut(duration: 0.18)) { library.edit(project) } } label: {
                Color.clear
                    .aspectRatio(9.0 / 16.0, contentMode: .fit)
                    .overlay {
                        ReelCover(clip: project.clips.first, colorPreset: project.colorPreset)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8)
                    )
                    .overlay(alignment: .bottomLeading) {
                        HStack(spacing: 5) {
                            Text(ReelTimelineView.label(project.duration))
                                .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.black.opacity(0.55), in: Capsule())
                            if project.aspect != "9:16" {
                                Text(project.aspect)
                                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.9))
                                    .padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(Color.black.opacity(0.45), in: Capsule())
                            }
                        }
                        .padding(8)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Mở để chỉnh")

            if renaming == project.id {
                TextField("Tên reel", text: $renameDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { library.rename(project, to: renameDraft); renaming = nil }
                    .onExitCommand { renaming = nil }
            } else {
                HStack(alignment: .top, spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(project.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                        Text("\(project.clips.count) clip · \(project.updatedAt.formatted(.relative(presentation: .named)))")
                            .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                        if let summary = project.aiSummary, !summary.isEmpty {
                            Text(summary)
                                .font(.system(size: 10))
                                .foregroundStyle(TransToolsTheme.accent)
                                .lineLimit(1)
                                .help(summary)
                        }
                    }
                    Spacer(minLength: 0)
                    Menu {
                        Button("Đổi tên") { renameDraft = project.title; renaming = project.id }
                        Button("Nhân bản") { library.duplicate(project) }
                        Divider()
                        Button("Chuyển vào Thùng rác…", role: .destructive) { pendingTrash = project }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).frame(width: 22, height: 20)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
            }
        }
    }
}

/// First frame of a reel for its card, always rendered and constrained to 9:16 reel ratio.
private struct ReelCover: View {
    let clip: ReelClip?
    var colorPreset: String?
    @State private var image: NSImage?

    private static let coverSize = CGSize(width: 270, height: 480)
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                FeatureColor.reel.gradient().opacity(0.4)
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    Image(systemName: "play.rectangle.on.rectangle")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .clipped()
        .task(id: "\(clip?.id.uuidString ?? "")|\(clip?.inPoint ?? 0)|\(clip?.fit.rawValue ?? "")|\(clip?.panX ?? 0)|\(clip?.panY ?? 0)|\(colorPreset ?? "")") {
            guard let clip else { image = nil; return }
            let source: CIImage?
            if clip.kind == .photo {
                source = ReelComposition.loadPhoto(clip.url, longest: 540)
            } else {
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: clip.url))
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 540, height: 540)
                if let cg = try? await generator.image(at: CMTime(seconds: clip.inPoint, preferredTimescale: 600)).image {
                    source = CIImage(cgImage: cg)
                } else {
                    source = nil
                }
            }
            guard let source else { image = nil; return }
            var framed = ReelRenderer.place(source, clip: clip, local: 0, in: Self.coverSize)
                .cropped(to: CGRect(origin: .zero, size: Self.coverSize))
            if let key = colorPreset, PhotoPreset.preset(key) != nil {
                var edits = PhotoEdits()
                edits.preset = key
                framed = PhotoProcessor.applyGlobal(edits, to: framed)
                    .cropped(to: CGRect(origin: .zero, size: Self.coverSize))
            }
            if let cg = Self.ciContext.createCGImage(framed, from: CGRect(origin: .zero, size: Self.coverSize)) {
                image = NSImage(cgImage: cg, size: Self.coverSize)
            }
        }
    }
}

// MARK: - Editor

private enum ReelInspectorTab: String, CaseIterable, Identifiable {
    case clip, text, music, color
    var id: String { rawValue }
    var title: String {
        switch self {
        case .clip: "Clip"
        case .text: "Chữ"
        case .music: "Nhạc"
        case .color: "Màu"
        }
    }
    var icon: String {
        switch self {
        case .clip: "film"
        case .text: "textformat"
        case .music: "music.note"
        case .color: "camera.filters"
        }
    }
}

private enum ReelStudioSheet: String, Identifiable {
    case export, renderPreview, socialPublish, smartDraft, creativeBrief
    var id: String { rawValue }
}

struct ReelEditorView: View {
    @ObservedObject var model: ReelEditorModel
    @ObservedObject private var library = ReelLibrary.shared
    @AppStorage(StudioCanvasBackdrop.storageKey) private var backdropRaw = StudioCanvasBackdrop.auto.rawValue
    @AppStorage("ReelShowSafeArea") private var showSafeArea = true
    @Environment(\.colorScheme) private var scheme
    @State private var tab: ReelInspectorTab = .clip
    @State private var zoom = 1.0
    @AppStorage("ReelShowMediaShelf") private var showMediaShelf = true
    @State private var timelineHeight: CGFloat = 240
    @State private var timelineDragHeight: CGFloat?
    @State private var inspectorWidth: CGFloat = 340
    @State private var inspectorDragWidth: CGFloat?
    @State private var showingMusicLibrary = false
    @State private var musicLibraryCategory = "Tất cả"
    @State private var activeSheet: ReelStudioSheet? = nil
    @State private var pendingCreativeBuild: (ReelCreativeBrief, ReelTargetDuration)?
    @State private var exportOptions = ReelExportOptions()
    @State private var dropTargeted = false
    @State private var symbolCategoryID = "social"
    @State private var comparingOriginal = false
    @State private var showSymbolPicker = false
    @State private var matchCutPace: ReelMatchCutPace = .fast
    @State private var showingHeaderTemplatePopover = false
    @State private var showingInspectorTemplatePopover = false
    @FocusState private var focused: Bool

    private var backdrop: StudioCanvasBackdrop { StudioCanvasBackdrop(rawValue: backdropRaw) ?? .auto }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                StudioHairline()
                HStack(spacing: 0) {
                    if showMediaShelf { ReelMediaShelf(model: model) }
                    VStack(spacing: 0) {
                        preview
                        transport
                    }
                    .background(backdrop.color(for: scheme))
                    Rectangle().fill(StudioPalette.hairline).frame(width: 5)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(coordinateSpace: .global).onChanged { value in
                            if inspectorDragWidth == nil { inspectorDragWidth = inspectorWidth }
                            inspectorWidth = min(440, max(300, (inspectorDragWidth ?? 340) - value.translation.width))
                        }.onEnded { _ in inspectorDragWidth = nil })
                    inspector.frame(width: inspectorWidth)
                }
                StudioHairline()
                timelineBar
                Rectangle().fill(StudioPalette.hairline).frame(height: 5).contentShape(Rectangle())
                    .gesture(DragGesture(coordinateSpace: .global).onChanged { value in
                        if timelineDragHeight == nil { timelineDragHeight = timelineHeight }
                        timelineHeight = min(400, max(176, (timelineDragHeight ?? 240) - value.translation.height))
                    }.onEnded { _ in timelineDragHeight = nil })
                ReelTimelineView(model: model, zoom: $zoom).frame(height: timelineHeight)
            }
            .blur(radius: model.isProcessing ? 4 : 0)
            .disabled(model.isProcessing)

            if model.isProcessing {
                studioProcessingOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.isProcessing)
        .background(StudioPalette.background)
        .foregroundStyle(StudioPalette.text)
        .environment(\.colorScheme, .dark)
        .modifier(ReelStudioShortcutsModifier(model: model))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear {
            focused = true
            StudioChrome.shared.immersiveTabs.insert(11)
        }
        .onDisappear {
            model.player.pause()
            pendingCreativeBuild = nil
            model.stopBackgroundEditing()
            model.saveNow()
            StudioChrome.shared.immersiveTabs.remove(11)
        }
        .sheet(item: $activeSheet, onDismiss: {
            guard let pending = pendingCreativeBuild else { return }
            pendingCreativeBuild = nil
            model.buildFromBrief(pending.0, duration: pending.1)
        }) { sheet in
            switch sheet {
            case .export:
                exportSheet
            case .renderPreview:
                ReelRenderPreviewSheet(model: model, onUseCover: { exportOptions.coverTime = $0 }) {
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { activeSheet = .socialPublish }
                }
            case .socialPublish:
                ReelSocialPublishSheet(model: model) { platform in
                    exportOptions.platform = platform
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { openExport(keepCoverTime: true) }
                }
            case .creativeBrief:
                ReelCreativeBriefSheet(model: model) { brief, duration in
                    pendingCreativeBuild = (brief,duration)
                    activeSheet = nil
                }
            case .smartDraft:
                if let draft = model.smartDraft {
                    ReelSmartDraftSheet(model: model, draft: draft)
                }
            }
        }
        .onChange(of: model.showingSocialPublish) { _, show in
            if show && activeSheet != .socialPublish {
                activeSheet = .socialPublish
            } else if !show && activeSheet == .socialPublish {
                activeSheet = nil
            }
        }
        .onChange(of: model.smartDraft) { _, draft in
            if draft != nil && activeSheet != .smartDraft {
                activeSheet = .smartDraft
            } else if draft == nil && activeSheet == .smartDraft {
                activeSheet = nil
            }
        }
        .onChange(of: activeSheet) { _, current in
            if current != .socialPublish && model.showingSocialPublish {
                model.showingSocialPublish = false
            }
            if current != .smartDraft && model.smartDraft != nil {
                model.smartDraft = nil
            }
        }
        .onChange(of: model.selectedLayer) { _, id in if let id { tab = id == ReelEditorModel.musicLayerID ? .music : .clip } }
        .onChange(of: model.selectedText) { _, id in if id != nil { tab = .text } }
        .onChange(of: model.selectedClip) { _, id in if id != nil { tab = .clip } }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.18)) { library.close() } } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(StudioIconButtonStyle())
            .help("Về danh sách reel (đã tự lưu)")

            Button { model.saveNow() } label: {
                Image(systemName: model.saveState.icon).foregroundStyle(model.saveState.hasError ? Color.orange : StudioPalette.secondaryText)
            }.buttonStyle(StudioIconButtonStyle()).help(model.saveState.message + (model.saveState.hasError ? " · Bấm để thử lưu lại" : ""))

            TextField("Tên reel", text: $model.project.title)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: 260)

            Text("\(ReelTimelineView.label(model.duration)) · \(Int(model.project.renderSize.width))×\(Int(model.project.renderSize.height))")
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(StudioPalette.secondaryText)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(StudioPalette.fill, in: Capsule())

            Menu {
                Section("Tổng thời lượng toàn bộ Reel") {
                    ForEach(ReelTargetDuration.allCases) { dur in
                        Button {
                            model.applyTargetDuration(dur)
                        } label: {
                            HStack {
                                Text(dur.title)
                                if model.targetDuration == dur {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                        .font(.system(size: 10))
                        .foregroundStyle(TransToolsTheme.accent)
                    Text("Tổng: \(model.targetDuration.shortTitle)")
                        .font(.system(size: 10.5, weight: .semibold))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(StudioPalette.secondaryText)
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(StudioPalette.fill, in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .help("Chọn tổng thời lượng cho toàn bộ Reel (15s, 30s, 60s, 120s hoặc Tự động cân chỉnh theo ảnh & video)")

            if model.autoDirecting {
                Button("Hủy") { model.cancelSmartBuild() }.buttonStyle(StudioToolbarButtonStyle())
                HStack(spacing: 5) {
                    ProgressView().controlSize(.mini)
                    Text(model.directingStatus)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(TransToolsTheme.accent)
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(StudioPalette.fill, in: Capsule())
            } else if let summary = model.project.aiSummary, !summary.isEmpty {
                Text(summary)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(TransToolsTheme.accent)
                    .lineLimit(1)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(StudioPalette.fill, in: Capsule())
                    .help(summary)
            }

            Spacer(minLength: 8)

            Button { activeSheet = .creativeBrief } label: {
                Image(systemName: "sparkles.rectangle.stack")
            }.buttonStyle(StudioIconButtonStyle()).disabled(model.project.clips.isEmpty || model.autoDirecting)
                .help("Dựng theo mục tiêu: mô tả câu chuyện, chọn nhịp dựng và xem bản nháp")

            Button {
                showingHeaderTemplatePopover.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5, weight: .bold))
                    Text("Mẫu dựng (20)")
                        .font(.system(size: 11.5, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .opacity(0.85)
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(TransToolsTheme.accent.opacity(0.18), in: Capsule())
                .overlay(Capsule().strokeBorder(TransToolsTheme.accent.opacity(0.45), lineWidth: 0.8))
                .foregroundStyle(TransToolsTheme.accent)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .disabled(model.project.clips.isEmpty || model.autoDirecting)
            .help("Tìm kiếm & chọn nhanh trong 20 mẫu dựng phim chuyên nghiệp (Gia đình, Bữa tiệc, Vlog, Du lịch, Điện ảnh, Beat Sync…)")
            .popover(isPresented: $showingHeaderTemplatePopover, arrowEdge: .bottom) {
                ReelTemplateBrowserPopover(model: model, isPresented: $showingHeaderTemplatePopover)
            }

            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(StudioIconButtonStyle()).disabled(!model.canUndo)
                .keyboardShortcut("z", modifiers: .command).help("Hoàn tác (⌘Z)")
            Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .buttonStyle(StudioIconButtonStyle()).disabled(!model.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift]).help("Làm lại (⇧⌘Z)")

            Menu {
                Picker("Khổ hình", selection: $model.project.aspect) {
                    Text("9:16 · Dọc TikTok / Reels / Shorts").tag("9:16")
                    Text("16:9 · Ngang YouTube / Màn ảnh").tag("16:9")
                    Text("1:1 · Vuông Feed").tag("1:1")
                    Text("4:5 · Chân dung Instagram").tag("4:5")
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: model.project.aspect == "16:9" ? "rectangle.ratio.16.to.9" : (model.project.aspect == "1:1" ? "square" : "rectangle.ratio.9.to.16"))
                        .font(.system(size: 11))
                    Text(model.project.aspect).font(.system(size: 11.5, weight: .semibold))
                }
                .padding(.horizontal, 6)
                .frame(height: 24)
                .background(StudioPalette.raised, in: RoundedRectangle(cornerRadius: 5))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Đổi khổ khung hình video (9:16, 16:9, 1:1, 4:5)")

            Button {
                comparingOriginal.toggle()
                model.setBypassEffects(comparingOriginal)
            } label: {
                Image(systemName: comparingOriginal ? "eye.slash.fill" : "eye")
            }
            .buttonStyle(StudioIconButtonStyle(active: comparingOriginal))
            .help(comparingOriginal ? "Đang xem bản gốc (Tắt hiệu ứng & màu) — bấm để bật lại" : "Bấm để so sánh nhanh với ảnh/video gốc (Before / After)")

            Button { showSafeArea.toggle() } label: { Image(systemName: "rectangle.dashed") }
                .buttonStyle(StudioIconButtonStyle(active: showSafeArea))
                .help("Hiện vùng bị nút của TikTok / Reels che")
            StudioBackdropMenu()

            Menu {
                Button("Thêm ảnh / video từ máy…", systemImage: "photo.badge.plus") { chooseMedia() }
                Button("Từ Tải về (Downloads)…", systemImage: "arrow.down.circle") { chooseMedia(preferredFolder: .downloads) }
                Button("Từ Thư mục Ảnh (Pictures)…", systemImage: "photo.on.rectangle") { chooseMedia(preferredFolder: .pictures) }
                Divider()
                Button("Thêm làm lớp chồng (PIP)…", systemImage: "square.2.layers.3d.top.filled") { model.chooseOverlay() }
                    .disabled(model.project.clips.isEmpty)
                Button("Thêm nhạc nền từ máy…", systemImage: "music.note") { chooseMusic() }
            } label: {
                Label("Thêm ảnh", systemImage: "photo.badge.plus")
                    .font(.system(size: 11.5, weight: .semibold))
            } primaryAction: {
                chooseMedia()
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(StudioPalette.raised, in: Capsule())
            .help("Thêm ảnh hoặc video vào cuối Reel (bấm mũi tên để chọn thêm tuỳ chọn)")

            Button { activeSheet = .renderPreview } label: {
                Label("Xem thử Render", systemImage: "play.tv.fill").font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(StudioToolbarButtonStyle())
            .disabled(model.project.clips.isEmpty || model.exportProgress != nil || model.isProcessing)
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .help("Phát thử bản hoàn chỉnh giống hệt file xuất, kèm mô phỏng giao diện TikTok / Reels / Shorts (⇧⌘P)")

            Button { activeSheet = .socialPublish } label: {
                Label("Xuất Video", systemImage: "paperplane.fill").font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(StudioToolbarButtonStyle())
            .disabled(model.project.clips.isEmpty || model.isProcessing)
            .help("Caption, hashtag, kiểm tra chuẩn và xuất video đăng lên TikTok, Facebook, Instagram, YouTube")

            Button {
                openExport(keepCoverTime: false)
            } label: { Image(systemName: "square.and.arrow.up") }
                .buttonStyle(StudioToolbarButtonStyle(prominent: true))
                .disabled(model.project.clips.isEmpty || model.exportProgress != nil || model.isProcessing)
                .keyboardShortcut("e", modifiers: .command)
                .help("Xuất reel (⌘E)")
        }
        .padding(.leading, 68)
        .padding(.trailing, 12)
        .frame(height: 46)
        .background { WindowDragGestureView() }
        .background(StudioPalette.panel)
    }

    // MARK: Preview

    private func openExport(keepCoverTime: Bool) {
        exportOptions.includeMusic = model.project.music != nil || model.project.voiceovers.contains { $0.role == .music }
        if !keepCoverTime { exportOptions.coverTime = model.currentTime }
        exportOptions.frameRate = model.project.exportFrameRate
        if exportOptions.coverTitle.isEmpty {
            exportOptions.coverTitle = model.project.coverTitle
        }
        activeSheet = .export
    }

    private var preview: some View {
        GeometryReader { proxy in
            let size = model.project.renderSize
            let scale = min((proxy.size.width - 32) / size.width, (proxy.size.height - 24) / size.height)
            let frame = CGSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
            ZStack {
                if model.project.clips.isEmpty {
                    emptyCanvas.frame(width: frame.width, height: frame.height)
                } else {
                    ReelPlayerView(player: model.player)
                        .frame(width: frame.width, height: frame.height)
                        .background(Color.black)
                        .overlay {
                            ReelCanvasTextOverlay(
                                model: model,
                                frame: frame,
                                renderSize: size,
                                showSafeArea: showSafeArea && model.project.aspect == "9:16"
                            )
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(alignment: .top) {
                            if let error = model.previewError {
                                StudioPill(text: error, icon: "exclamationmark.triangle.fill", tint: StudioPalette.trim).padding(8)
                            }
                        }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12).strokeBorder(StudioPalette.trim, style: StrokeStyle(lineWidth: 2, dash: [6, 4])).padding(10)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in model.add(urls); return !urls.isEmpty } isTargeted: { dropTargeted = $0 }
        .overlay(alignment: .bottom) {
            if let message = model.exportMessage {
                Button { model.exportMessage = nil } label: {
                    StudioPill(text: message, icon: "checkmark.circle.fill", tint: StudioPalette.waveform)
                }
                .buttonStyle(.plain)
                .padding(10)
                .help("Bấm để ẩn")
                .task(id: message) { try? await Task.sleep(for: .seconds(6)); if model.exportMessage == message { model.exportMessage = nil } }
            }
        }
    }

    private var emptyCanvas: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 28, weight: .light))
            Text("Kéo video, ảnh hoặc nhạc vào đây").font(.system(size: 13, weight: .semibold))
            Text("hoặc").font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
            Button { chooseMedia() } label: { Label("Thêm tệp…", systemImage: "plus") }
                .buttonStyle(StudioToolbarButtonStyle(prominent: true))
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).strokeBorder(StudioPalette.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
    }

    /// Where TikTok / Reels draw their caption and buttons: keep text out of it.
    private func safeArea(_ frame: CGSize) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear
            Rectangle().fill(Color.black.opacity(0.28)).frame(width: frame.width * 0.15, height: frame.height * 0.55).padding(.bottom, frame.height * 0.2)
            Rectangle().fill(Color.black.opacity(0.28)).frame(height: frame.height * 0.2)
        }
        .overlay(alignment: .top) { Rectangle().fill(Color.black.opacity(0.28)).frame(height: frame.height * 0.08) }
        .allowsHitTesting(false)
    }

    private var transport: some View {
        HStack(spacing: 10) {
            Text("\(Self.time(model.currentTime)) / \(Self.time(model.duration))")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(StudioPalette.secondaryText)
                .frame(width: 130, alignment: .leading)
            Spacer()
            Button { model.step(frames: -1) } label: { Image(systemName: "backward.frame.fill") }
                .buttonStyle(StudioIconButtonStyle()).help("Lùi 1 khung (←)")
            Button { model.togglePlay() } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 14, weight: .bold))
                    .frame(width: 34, height: 34).background(StudioPalette.fillStrong, in: Circle())
            }
            .buttonStyle(.plain).help("Phát / dừng (Space)")
            Button { model.step(frames: 1) } label: { Image(systemName: "forward.frame.fill") }
                .buttonStyle(StudioIconButtonStyle()).help("Tới 1 khung (→)")
            Spacer()
            Color.clear.frame(width: 130)
        }
        .disabled(model.project.clips.isEmpty)
        .padding(.horizontal, 14)
        .frame(height: 46)
    }

    static func time(_ t: Double) -> String {
        let total = max(0, t)
        return String(format: "%d:%04.1f", Int(total) / 60, total.truncatingRemainder(dividingBy: 60))
    }

    // MARK: Timeline toolbar

    private var timelineBar: some View {
        HStack(spacing: 6) {
            Button { showMediaShelf.toggle() } label: { Image(systemName: "sidebar.left") }.buttonStyle(StudioIconButtonStyle()).help("Hiện/ẩn tư liệu")
            Toggle("Bắt dính", isOn: $model.snapping).toggleStyle(.button).help("Bắt dính vào mép cảnh và đầu phát")
            Button { chooseMedia() } label: { Label("Thêm ảnh", systemImage: "plus").labelStyle(.titleAndIcon) }
                .buttonStyle(StudioToolbarButtonStyle()).help("Thêm ảnh, video hoặc nhạc")
            Divider().frame(height: 18).opacity(0.4)
            Button { model.jumpToPreviousCut() } label: { Image(systemName: "chevron.left.to.line") }
                .buttonStyle(StudioIconButtonStyle()).help("Nhảy về điểm cắt trước (⌥←)")
                .disabled(model.project.clips.isEmpty)
            Button { model.jumpToNextCut() } label: { Image(systemName: "chevron.right.to.line") }
                .buttonStyle(StudioIconButtonStyle()).help("Nhảy đến điểm cắt sau (⌥→)")
                .disabled(model.project.clips.isEmpty)
            Button { model.splitAtPlayhead() } label: { Image(systemName: "scissors") }
                .buttonStyle(StudioIconButtonStyle()).help("Tách clip tại đầu phát (S hoặc ⌘B)")
                .disabled(model.project.clips.isEmpty)
            Button { model.duplicateSelected() } label: { Image(systemName: "plus.square.on.square") }
                .buttonStyle(StudioIconButtonStyle()).help("Nhân bản mục đang chọn")
                .disabled(model.selected == nil && model.selectedText == nil && model.selectedLayer == nil)
            Button { model.removeSelected() } label: { Image(systemName: "trash") }
                .buttonStyle(StudioIconButtonStyle()).help("Xoá mục đang chọn (⌫)")
                .disabled(model.selected == nil && model.selectedText == nil && model.selectedLayer == nil)
            Menu {
                Section("Mẫu chữ TikTok & CapCut") {
                    ForEach(ReelTextTemplate.allCases) { tpl in
                        Button("\(tpl.title) · \(tpl.subtitle)") { model.addText(style: tpl.rawValue) }
                    }
                }
                Section("Nhãn Callout 1 chạm") {
                    ForEach(ReelStickerCatalog.callouts) { callout in
                        Button {
                            model.addCallout(callout)
                        } label: {
                            Label(callout.title, systemImage: callout.iconSymbol)
                        }
                    }
                }
                Divider()
                Button("Thêm Sticker ảnh (PNG)…") { chooseStickerImage() }
                Button("Dán Sticker từ Clipboard (⌘V)") { _ = model.pasteStickerFromClipboard() }
            } label: { Image(systemName: "textformat").font(.system(size: 12.5, weight: .semibold)) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Thêm chữ, nhãn thiết kế hoặc sticker tại đầu phát")
                .disabled(model.project.clips.isEmpty)
            Spacer()
            if !model.proxyStatus.isEmpty { Text(model.proxyStatus).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Image(systemName: "minus.magnifyingglass").foregroundStyle(StudioPalette.secondaryText)
            Slider(value: $zoom, in: 1...8).frame(width: 120).controlSize(.small)
            Image(systemName: "plus.magnifyingglass").foregroundStyle(StudioPalette.secondaryText)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .frame(height: 38)
        .background(StudioPalette.panel)
    }

    private func chooseMedia(preferredFolder: StudioDefaultFolder? = nil) {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.movie, .video, .image, .audio],
            allowsMultiple: true,
            message: "Chọn video, ảnh hoặc nhạc để thêm vào reel",
            preferredFolder: preferredFolder
        )
        guard panel.runModal() == .OK else { return }
        StudioFilePicker.rememberDirectory(from: panel.urls)
        model.add(panel.urls)
    }

    // MARK: Inspector

    private var inspector: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(ReelInspectorTab.allCases) { item in
                    StudioTabButton(icon: item.icon, title: item.title, selected: tab == item) { tab = item }
                }
            }
            .padding(6)
            .background(StudioPalette.well)
            StudioHairline()
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    switch tab {
                    case .clip:
                        clipInspector
                        ReelLayersInspector(model: model)
                    case .text: textInspector
                    case .music: musicInspector
                    case .color: colorInspector
                    }
                }
                .frame(width: max(252, inspectorWidth - 28), alignment: .leading)
                .padding(14)
            }
        }
        .background(StudioPalette.panel)
        .clipped()
    }

    private func section(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(StudioPalette.secondaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private func clipBinding<T>(_ id: UUID, _ key: WritableKeyPath<ReelClip, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { model.project.clips.first { $0.id == id }?[keyPath: key] ?? fallback },
                set: { value in
                    if key == \ReelClip.locked, let i = model.project.clips.firstIndex(where: { $0.id == id }) { model.project.clips[i][keyPath:key] = value }
                    else { model.update(id) { $0[keyPath: key] = value } }
                })
    }

    @ViewBuilder private var photoTemplatesCard: some View {
        if !model.project.clips.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(TransToolsTheme.accent)
                    Text("Mẫu Dựng & Thời Lượng")
                        .font(.system(size: 11.5, weight: .bold))
                        .lineLimit(1)
                    Spacer()
                    Text("20 mẫu")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(TransToolsTheme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(TransToolsTheme.accent.opacity(0.16), in: Capsule())
                }

                // Total Reel Duration selector (applies immediately across all photos & videos)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Tổng thời lượng cả Reel:", systemImage: "timer")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(StudioPalette.text)
                            .lineLimit(1)
                        Spacer()
                        Text(String(format: "%.1f s", model.duration))
                            .font(.system(size: 11, weight: .bold).monospacedDigit())
                            .foregroundStyle(TransToolsTheme.accent)
                    }
                    HStack(spacing: 4) {
                        ForEach(ReelTargetDuration.allCases) { dur in
                            let suggested = ReelTargetDuration.suggest(for: model.project.clips) == dur
                            Button {
                                model.applyTargetDuration(dur)
                            } label: {
                                HStack(spacing: 2) {
                                    Text(dur.shortTitle)
                                    if suggested && dur != .auto {
                                        Image(systemName: "sparkle")
                                            .font(.system(size: 7.5))
                                    }
                                }
                                .font(.system(size: 10, weight: model.targetDuration == dur ? .bold : .medium))
                                .frame(maxWidth: .infinity)
                                .frame(height: 24)
                                .background(
                                    model.targetDuration == dur
                                        ? TransToolsTheme.accent.opacity(0.32)
                                        : StudioPalette.raised,
                                    in: RoundedRectangle(cornerRadius: 4)
                                )
                                .foregroundStyle(
                                    model.targetDuration == dur
                                        ? TransToolsTheme.accent
                                        : StudioPalette.secondaryText
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Slider(
                        value: Binding(
                            get: { max(3.0, min(180.0, model.duration)) },
                            set: { model.setTotalReelDuration($0) }
                        ),
                        in: 5.0...180.0,
                        step: 1.0
                    )
                    .controlSize(.small)
                    .help("Kéo để đặt tổng thời lượng cho toàn bộ Reel (tự chia đều thời gian cho các ảnh)")

                    Text(ReelTargetDuration.suggestionDescription(for: model.project.clips))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(TransToolsTheme.accent.opacity(0.9))
                        .lineLimit(1)
                }
                .padding(7)
                .background(StudioPalette.panel.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))

                // Compact Search & Browse Button that opens the Tall Popover
                Button {
                    showingInspectorTemplatePopover.toggle()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(TransToolsTheme.accent)
                        Text("Tìm mẫu: Tiệc, Gia đình, Bé, Du lịch…")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(StudioPalette.text.opacity(0.9))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        HStack(spacing: 3) {
                            Text("Mở 20 mẫu")
                                .font(.system(size: 9.5, weight: .bold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .foregroundStyle(TransToolsTheme.accent)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .background(StudioPalette.raised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(TransToolsTheme.accent.opacity(0.45), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(model.isProcessing || model.autoDirecting)
                .help("Bấm để mở khung tìm kiếm dài với đầy đủ 20 mẫu dựng phân theo chủ đề")
                .popover(isPresented: $showingInspectorTemplatePopover, arrowEdge: .leading) {
                    ReelTemplateBrowserPopover(model: model, isPresented: $showingInspectorTemplatePopover)
                }

                // On-device Vision scene summary (ReelVisionIntelligence; not Apple Intelligence)
                if let profile = model.visualProfile, !profile.summaryDescription.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(LinearGradient(colors: [.purple, .blue, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Text("Vision nhận diện:")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(StudioPalette.text)
                        Text(profile.summaryDescription)
                            .font(.system(size: 9.5))
                            .foregroundStyle(StudioPalette.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.purple.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.purple.opacity(0.32), lineWidth: 0.8)
                    )
                }

                // Quick 2x2 grid of Top 4 Recommended Templates for 1-click access
                let quickTemplates = Array(model.suggestedTemplates.prefix(4))
                VStack(alignment: .leading, spacing: 5) {
                    Text("✨ Gợi ý phù hợp nhất cho bộ ảnh/video này:")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.secondaryText)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                        ForEach(quickTemplates) { template in
                            let reason = model.visualProfile?.reason(for: template) ?? template.description
                            Button {
                                model.applyPhotoTemplate(template)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: template.icon)
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.yellow)
                                    Text(template.shortTitle)
                                        .font(.system(size: 10.5, weight: .bold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                    Text("✨")
                                        .font(.system(size: 9))
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(Color.yellow.opacity(0.55), lineWidth: 0.9)
                                    )
                            }
                            .buttonStyle(StudioToolbarButtonStyle())
                            .help("✨ Gợi ý: \(template.title) — \(reason)")
                            .disabled(model.isProcessing || model.autoDirecting)
                        }
                    }
                }
            }
            .padding(10)
            .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(StudioPalette.hairline, lineWidth: 1)
            )
        }
    }

    @ViewBuilder private var matchCutCard: some View {
        if model.project.clips.count >= 2 {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "person.crop.rectangle.stack.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(TransToolsTheme.accent)
                    Text("1 Góc · Nhiều Cảnh (Match-Cut)")
                        .font(.system(size: 11.5, weight: .bold))
                        .lineLimit(1)
                    Spacer()
                    if model.project.clips.contains(where: \.subjectLock) {
                        Button("Mở khóa") { model.unlockAllSubjects() }
                            .buttonStyle(StudioToolbarButtonStyle())
                            .controlSize(.mini)
                            .help("Tắt ghim chủ thể và khôi phục lia máy tự nhiên")
                    }
                }
                Text("Tự nhận diện người/vật thể trong từng ảnh, phóng thu đồng nhất chiều cao và ghim cố định vị trí để chuyển cảnh nhanh.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(StudioPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 4) {
                    ForEach(ReelMatchCutPace.allCases) { pace in
                        let active = matchCutPace == pace
                        Button {
                            matchCutPace = pace
                        } label: {
                            Text(pace.shortTitle)
                                .font(.system(size: 9.5, weight: active ? .bold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity)
                                .frame(height: 24)
                                .background(
                                    active ? TransToolsTheme.accent.opacity(0.32) : StudioPalette.raised,
                                    in: RoundedRectangle(cornerRadius: 5)
                                )
                                .foregroundStyle(active ? TransToolsTheme.accent : StudioPalette.secondaryText)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .strokeBorder(active ? TransToolsTheme.accent.opacity(0.6) : StudioPalette.hairline, lineWidth: 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(pace.title)
                    }
                }

                Button {
                    model.alignSubjectsForMatchCut(pace: matchCutPace)
                } label: {
                    HStack(spacing: 6) {
                        if model.autoDirecting {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "scope")
                        }
                        Text("Canh cùng chiều cao & Chuyển nhanh (\(matchCutPace.shortTitle))")
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(StudioToolbarButtonStyle(prominent: true))
                .disabled(model.autoDirecting)
                .help("Phân tích Vision trên mọi ảnh để khớp chủ thể cùng chiều cao, cùng vị trí khung hình và cắt nhanh")
            }
            .padding(10)
            .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(StudioPalette.hairline, lineWidth: 1)
            )
        }
    }

    @ViewBuilder private var clipInspector: some View {
        photoTemplatesCard
        matchCutCard

        if let clip = model.selected, let index = model.selectedIndex {
            HStack(spacing: 8) {
                Image(systemName: clip.kind == .photo ? "photo" : "film")
                Text(clip.displayFileName).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            }
            if !FileManager.default.fileExists(atPath: clip.url.path) {
                Label("Không tìm thấy file gốc", systemImage: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(StudioPalette.trim)
            }

            Toggle("Khóa clip", isOn: clipBinding(clip.id, \.locked, false))
            section("Đoạn dùng riêng của ảnh / clip đang chọn")
            if clip.kind == .video {
                let limit = model.sourceDuration(clip) ?? max(clip.outPoint, 1)
                labeledSlider("Bắt đầu", value: clipBinding(clip.id, \.inPoint, 0), range: 0...max(0.1, min(limit, clip.outPoint) - 0.15), format: Self.time)
                labeledSlider("Kết thúc", value: clipBinding(clip.id, \.outPoint, 1), range: min(clip.inPoint + 0.15, limit)...max(limit, clip.inPoint + 0.15), format: Self.time)
            } else {
                labeledSlider(
                    "Thời lượng ảnh này",
                    value: clipBinding(clip.id, \.outPoint, 3),
                    range: 0.15...max(30, clip.outPoint),
                    format: { $0 < 1.0 ? String(format: "%.2f s", $0) : String(format: "%.1f s", $0) }
                )
            }
            Text("Ảnh/clip này: \(clip.outputDuration < 1.0 ? String(format: "%.2f", clip.outputDuration) : String(format: "%.1f", clip.outputDuration)) s · Tổng cả Reel: \(String(format: "%.1f", model.duration)) s")
                .font(.system(size: 10.5)).foregroundStyle(StudioPalette.secondaryText)

            if clip.kind == .video {
                section("Tốc độ")
                HStack(spacing: 4) {
                    ForEach([0.5, 1.0, 1.5, 2.0, 3.0], id: \.self) { rate in
                        let active = abs(clip.speed - rate) < 0.05
                        Button {
                            model.update(clip.id) { $0.speed = rate }
                        } label: {
                            Text(String(format: "%g×", rate))
                                .font(.system(size: 10, weight: active ? .bold : .medium))
                                .frame(maxWidth: .infinity, minHeight: 24)
                                .background(active ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 5))
                                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(active ? StudioPalette.trim : StudioPalette.hairline, lineWidth: active ? 1.2 : 0.7))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button("Tắt âm thanh gốc toàn bộ") { model.muteAllOriginalAudio() }.buttonStyle(StudioToolbarButtonStyle())
            Toggle("Tắt tiếng clip", isOn: clipBinding(clip.id, \.muted, false))
            labeledSlider("Âm lượng gốc", value: clipBinding(clip.id, \.volume, 1), range: 0...1.5, format: { "\(Int(($0 * 100).rounded()))%" })
            }

            section("Khung hình & Canh chủ thể")
            Picker("", selection: clipBinding(clip.id, \.fit, .fill)) {
                Text("Lấp đầy").tag(ReelClip.Fit.fill)
                Text("Vừa khung").tag(ReelClip.Fit.fit)
            }
            .pickerStyle(.segmented).labelsHidden()

            if clip.fit == .fill {
                Toggle(isOn: clipBinding(clip.id, \.autoReframe, true)) {
                    HStack(spacing: 6) {
                        Text("Tự nhận diện chủ thể")
                        if model.analysing.contains(clip.id) { ProgressView().controlSize(.mini) }
                    }
                }
                .toggleStyle(.switch).controlSize(.small)
                .help("Khung dọc tự nhận diện mặt người hoặc vật nổi bật")

                Toggle(isOn: clipBinding(clip.id, \.subjectLock, false)) {
                    Text("Khóa cố định vị trí & chiều cao")
                }
                .toggleStyle(.switch).controlSize(.small)
                .help("Ghim chủ thể đứng yên tại toạ độ chuẩn và tắt hiệu ứng trôi Ken Burns để khớp cảnh (Match-Cut)")

                labeledSlider(
                    "Thu phóng (Zoom)",
                    value: clipBinding(clip.id, \.zoom, 1.0),
                    range: 0.5...2.4,
                    format: { "\(Int(($0 * 100).rounded()))%" }
                )

                if clip.subjectLock {
                    labeledSlider(
                        "Độ cao chuẩn trên khung",
                        value: clipBinding(clip.id, \.targetY, 0.38),
                        range: 0.20...0.75,
                        format: { "\(Int(($0 * 100).rounded()))%" }
                    )
                    HStack(spacing: 5) {
                        Button("Mắt 38%") { model.update(clip.id) { $0.targetY = 0.38 } }
                            .buttonStyle(StudioToolbarButtonStyle())
                        Button("Giữa 50%") { model.update(clip.id) { $0.targetY = 0.50 } }
                            .buttonStyle(StudioToolbarButtonStyle())
                        Button("Đồng bộ mọi ảnh") {
                            let y = clip.targetY
                            let x = clip.targetX
                            for other in model.project.clips {
                                model.update(other.id) {
                                    $0.targetX = x
                                    $0.targetY = y
                                    $0.subjectLock = true
                                }
                            }
                        }
                        .buttonStyle(StudioToolbarButtonStyle())
                        .help("Áp dụng cùng một độ cao chuẩn trên khung cho toàn bộ ảnh trong Reel")
                    }
                }

                labeledSlider("Tinh chỉnh ngang", value: clipBinding(clip.id, \.panX, 0), range: -1...1, format: { String(format: "%+.0f%%", $0 * 100) })
                labeledSlider("Tinh chỉnh dọc", value: clipBinding(clip.id, \.panY, 0), range: -1...1, format: { String(format: "%+.0f%%", $0 * 100) })

                if abs(clip.zoom - 1.0) > 0.01 || abs(clip.panX) > 0.01 || abs(clip.panY) > 0.01 {
                    Button("Đặt lại thu phóng & vị trí") {
                        model.update(clip.id) {
                            $0.zoom = 1.0
                            $0.panX = 0
                            $0.panY = 0
                        }
                    }
                    .buttonStyle(StudioToolbarButtonStyle())
                }

                if clip.kind == .photo {
                    section("Chuyển động Camera & Chiều sâu 3D")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                        ForEach(ReelClip.CameraMotion.allCases) { motion in
                            let active = clip.cameraMotion == motion
                            Button {
                                model.update(clip.id) {
                                    $0.cameraMotion = motion
                                    if motion == .zoomInParallax { $0.parallaxDepth = true }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: motion.icon).font(.system(size: 10))
                                    Text(motion.title).font(.system(size: 10, weight: active ? .bold : .medium)).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, minHeight: 26)
                                .background(active ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? StudioPalette.trim : .clear, lineWidth: 1.2))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Toggle(isOn: clipBinding(clip.id, \.parallaxDepth, false)) {
                        Text("Tách chủ thể 2.5D Parallax (Chiều sâu 3D)")
                    }
                    .toggleStyle(.switch).controlSize(.small)
                    .help("Dùng AI Vision tách người/vật thể tiền cảnh khỏi hậu cảnh để phóng to 2 tốc độ tạo chiều sâu 3D")
                }
            } else {
                Text("Hình nằm trọn trong khung, nền là chính hình đó làm mờ.").font(.system(size: 10.5)).foregroundStyle(StudioPalette.secondaryText)
            }

            HStack {
                section("Chuyển cảnh vào clip (14 hiệu ứng)")
                Spacer()
                Menu {
                    Button("Phối tổng hợp (Smart Mix)") { model.applySmartTransitions(mode: "auto") }
                    Button("Phối Điện ảnh (Mờ, Cháy phim)") { model.applySmartTransitions(mode: "cinema") }
                    Button("Phối Sôi động (Lia nhanh, Zoom, Xoay)") { model.applySmartTransitions(mode: "dynamic") }
                    Button("Phối Xu hướng (Glitch, Chớp, Iris)") { model.applySmartTransitions(mode: "trend") }
                } label: {
                    Label("Phối tự động", systemImage: "wand.and.stars")
                        .font(.system(size: 10, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Tự động phối hiệu ứng chuyển cảnh thông minh cho toàn bộ Reel")
            }

            if index == 0 {
                Text("Clip đầu tiên không có chuyển cảnh vào. Chọn từ clip thứ 2 hoặc bấm biểu tượng [⇄] giữa 2 clip trên Timeline.")
                    .font(.system(size: 10.5)).foregroundStyle(StudioPalette.secondaryText)
            } else {
                ForEach(ReelClip.TransitionCategory.allCases) { category in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(category.title)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(StudioPalette.secondaryText)
                        let items = ReelClip.Transition.allCases.filter { $0.category == category }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                            ForEach(items) { tr in
                                let active = clip.transition == tr
                                Button {
                                    model.update(clip.id) { $0.transition = tr }
                                } label: {
                                    HStack(spacing: 3) {
                                        Image(systemName: tr.icon).font(.system(size: 9.5))
                                        Text(tr.title).font(.system(size: 9.5, weight: active ? .bold : .medium)).lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 25)
                                    .background(active ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 5))
                                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(active ? StudioPalette.trim : .clear, lineWidth: 1.2))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if clip.transition != .cut {
                    labeledSlider(
                        "Thời lượng chuyển cảnh",
                        value: Binding(
                            get: { clip.transitionDuration ?? clip.transition.defaultDuration },
                            set: { val in model.update(clip.id) { $0.transitionDuration = val } }
                        ),
                        range: 0.15...1.20,
                        format: { String(format: "%.2f s", $0) }
                    )
                }

                Toggle("Âm thanh chuyển cảnh (Whoosh / Shutter / Glitch SFX)", isOn: $model.project.enableTransitionSFX)
                    .toggleStyle(.switch).controlSize(.small)
                    .help("Tự động chèn hiệu ứng âm thanh (Whoosh, Màn trập máy ảnh, Glitch) khớp đúng điểm chuyển cảnh")

                Button("Áp chuyển cảnh này cho mọi clip") {
                    for other in model.project.clips.dropFirst() {
                        model.update(other.id) {
                            $0.transition = clip.transition
                            $0.transitionDuration = clip.transitionDuration
                        }
                    }
                }
                .buttonStyle(StudioToolbarButtonStyle())
                .help("Áp dụng hiệu ứng và thời lượng chuyển cảnh này cho tất cả clip trong reel")
            }
        } else {
            if let layerID = model.selectedLayer, let layer = model.project.overlays.first(where: { $0.id == layerID }) {
                HStack(spacing: 8) {
                    Image(systemName: "square.2.layers.3d.top.filled")
                        .foregroundStyle(TransToolsTheme.accent)
                    Text("Đang chọn lớp phủ: \(layer.clip.url.lastPathComponent)")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                }
                .padding(.vertical, 4)
            } else {
                Text("Chọn một clip trên timeline để chỉnh đoạn dùng, tốc độ, khung hình và chuyển cảnh.")
                    .font(.system(size: 12)).foregroundStyle(StudioPalette.secondaryText)
            }
        }
    }

    private func labeledSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.system(size: 11.5))
                Spacer()
                Text(format(value.wrappedValue)).font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(StudioPalette.secondaryText)
            }
            Slider(value: value, in: range).controlSize(.small)
        }
    }

    private func textBinding<T>(_ id: UUID, _ key: WritableKeyPath<ReelText, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { model.project.texts.first { $0.id == id }?[keyPath: key] ?? fallback },
                set: { value in model.updateText(id) { $0[keyPath: key] = value } })
    }

    private func chooseStickerImage() {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.png, .webP, .gif, .image],
            allowsMultiple: false,
            message: "Chọn ảnh PNG trong suốt hoặc nhãn dán (Sticker)",
            prompt: "Chọn nhãn dán"
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }
        StudioFilePicker.rememberDirectory(from: [url])
        model.addStickerImage(from: url)
    }

    @ViewBuilder private var textInspector: some View {
        // 1. Quick Add Bar
        section("Thêm Chữ & Sticker")
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: inspectorWidth < 330 ? 2 : 3), spacing: 5) {
            Button { model.addText(style: "hook") } label: {
                Label("Hook", systemImage: "sparkles").frame(maxWidth: .infinity)
            }
            .help("Thêm tiêu đề mở đầu nổi bật")
            Button { model.addText(style: "tiktok") } label: {
                Label("TikTok", systemImage: "text.bubble.fill").frame(maxWidth: .infinity)
            }
            .help("Thêm hộp chữ ôm dòng kiểu TikTok")
            Button { model.addText(style: "label", iconSymbol: "flame.fill") } label: {
                Label("Nhãn", systemImage: "tag.fill").frame(maxWidth: .infinity)
            }
            .help("Thêm nhãn viên thuốc kèm biểu tượng")
            Button { model.addText(style: "caption") } label: {
                Label("Phụ đề", systemImage: "captions.bubble").frame(maxWidth: .infinity)
            }
            .help("Thêm phụ đề hộp kính mờ")
            Button { chooseStickerImage() } label: {
                Label("Ảnh", systemImage: "photo.badge.plus").frame(maxWidth: .infinity)
            }
            .help("Thêm ảnh Sticker PNG trong suốt từ máy")
            Button {
                if !model.pasteStickerFromClipboard() {
                    model.exportMessage = "Clipboard chưa có ảnh để dán làm Sticker"
                }
            } label: {
                Label("Dán ảnh", systemImage: "doc.on.clipboard").frame(maxWidth: .infinity)
            }
            .help("Dán ảnh hoặc chủ thể vừa tách nền từ Clipboard làm Sticker")
        }
        .buttonStyle(StudioToolbarButtonStyle())
        .lineLimit(1)
        .disabled(model.project.clips.isEmpty)

        // 2. 1-Click Social Callouts (TikTok / CapCut Badges)
        section("Nhãn Callout 1 chạm")
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(ReelStickerCatalog.callouts) { callout in
                    Button {
                        model.addCallout(callout)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: callout.iconSymbol)
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 11))
                            Text(callout.title)
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(StudioPalette.fill, in: Capsule())
                        .overlay(Capsule().strokeBorder(StudioPalette.hairline, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .help("Thêm nhãn “\(callout.defaultText)”")
                }
            }
        }
        .disabled(model.project.clips.isEmpty)

        // 3. Built-in SF Symbol & Emoji Library
        DisclosureGroup(isExpanded: $showSymbolPicker) {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                  HStack(spacing: 8) {
                    ForEach(ReelStickerCatalog.categories) { cat in
                        let active = symbolCategoryID == cat.id
                        Button {
                            symbolCategoryID = cat.id
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: cat.icon).font(.system(size: 9.5))
                                Text(cat.title).font(.system(size: 10, weight: active ? .semibold : .regular))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(active ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                  }.fixedSize(horizontal: true, vertical: false)
                }
                .padding(.top, 4)

                let currentSymbols = ReelStickerCatalog.categories.first { $0.id == symbolCategoryID }?.symbols ?? []
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 6), spacing: 5) {
                    ForEach(currentSymbols, id: \.self) { sym in
                        let isSelectedIcon = model.selectedText.flatMap { id in model.project.texts.first { $0.id == id }?.iconSymbol } == sym
                        Button {
                            if let id = model.selectedText, model.project.texts.contains(where: { $0.id == id }) {
                                model.updateText(id) { $0.iconSymbol = ($0.iconSymbol == sym ? nil : sym) }
                            } else {
                                model.addStandaloneSymbol(sym)
                            }
                        } label: {
                            Group {
                                if NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil {
                                    Image(systemName: sym)
                                        .symbolRenderingMode(.multicolor)
                                        .font(.system(size: 15))
                                } else {
                                    Text(sym).font(.system(size: 16))
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 30)
                            .background(isSelectedIcon ? StudioPalette.trim.opacity(0.28) : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelectedIcon ? StudioPalette.trim : .clear, lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)
                        .help(model.selectedText != nil ? "Gắn/bỏ biểu tượng vào nhãn đang chọn" : "Thả biểu tượng lên màn hình")
                    }
                }

                HStack(spacing: 6) {
                    if let id = model.selectedText,
                       let current = model.project.texts.first(where: { $0.id == id }),
                       current.iconSymbol != nil {
                        Button("Bỏ icon") {
                            model.updateText(id) { $0.iconSymbol = nil }
                        }
                        .buttonStyle(StudioToolbarButtonStyle())
                    }
                    Button {
                        NSApp.orderFrontCharacterPalette(nil)
                    } label: {
                        Label("Bảng Emoji macOS", systemImage: "face.smiling")
                    }
                    .buttonStyle(StudioToolbarButtonStyle())
                    .help("Mở bảng Emoji & Ký tự đặc biệt của macOS (🌐)")
                }
            }
            .padding(.top, 4)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(TransToolsTheme.accent)
                Text("Kho Biểu tượng & Emoji")
                    .font(.system(size: 11.5, weight: .semibold))
            }
        }
        .disabled(model.project.clips.isEmpty)

        // 4. Selected Label / Sticker Inspector
        if let id = model.selectedText, let selectedItem = model.project.texts.first(where: { $0.id == id }) {
            Divider().opacity(0.4)
            Toggle("Khóa nhãn", isOn: Binding(get: { model.project.texts.first { $0.id == id }?.locked ?? false }, set: { value in
                if let i = model.project.texts.firstIndex(where: { $0.id == id }) { model.project.texts[i].locked = value }
            }))
            HStack {
                section("Chỉnh sửa Nhãn đang chọn")
                Spacer()
                Button {
                    model.duplicateText(id)
                } label: {
                    Image(systemName: "plus.square.on.square").font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .help("Nhân bản nhãn này")
                Button(role: .destructive) {
                    model.removeSelected()
                } label: {
                    Image(systemName: "trash").font(.system(size: 11)).foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .help("Xoá nhãn này")
            }

            HStack(alignment: .top, spacing: 6) {
                TextField("Nhập nội dung chữ (để trống nếu chỉ dùng Sticker)…", text: textBinding(id, \.text, ""), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                if let sym = selectedItem.iconSymbol, !sym.isEmpty {
                    Button {
                        model.updateText(id) { $0.iconSymbol = nil }
                    } label: {
                        HStack(spacing: 3) {
                            if NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil {
                                Image(systemName: sym).symbolRenderingMode(.multicolor).font(.system(size: 12))
                            } else {
                                Text(sym).font(.system(size: 12))
                            }
                            Image(systemName: "xmark.circle.fill").font(.system(size: 9.5)).foregroundStyle(StudioPalette.secondaryText)
                        }
                        .padding(.horizontal, 6).padding(.vertical, 5)
                        .background(StudioPalette.fillStrong, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help("Bấm để gỡ biểu tượng khỏi nhãn")
                }
            }

            if selectedItem.stickerPath != nil {
                Toggle("Viền trắng nổi quanh Sticker (Die-cut)", isOn: textBinding(id, \.stickerOutline, true))
                    .toggleStyle(.switch).controlSize(.small)
            }

            if !selectedItem.isStickerOnly {
                Toggle("Đặt chữ ẩn sau lưng chủ thể (Depth 3D)", isOn: textBinding(id, \.behindSubject, false))
                    .toggleStyle(.switch).controlSize(.small)
                    .help("Dùng AI Vision tách người/vật thể tiền cảnh để vẽ chữ nằm phía sau lưng chủ thể như tạp chí điện ảnh")

                section("Mẫu thiết kế (TikTok & CapCut)")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], spacing: 5) {
                    ForEach(ReelTextTemplate.allCases) { tpl in
                        templateCard(tpl, selected: selectedItem.template == tpl) {
                            model.updateText(id) {
                                $0.style = tpl.rawValue
                                $0.bgStyle = .templateDefault
                                $0.animation = tpl.defaultAnimation
                            }
                        }
                    }
                }

                section("Phông chữ & Căn lề")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], spacing: 5) {
                    ForEach(ReelFontDesign.allCases) { f in
                        let active = selectedItem.fontDesign == f
                        Button {
                            model.updateText(id) { $0.fontDesign = f }
                        } label: {
                            Text(f.title)
                                .font(.system(size: 10, weight: active ? .bold : .medium, design: swiftUIFontDesign(f)))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .background(active ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 5))
                                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(active ? StudioPalette.trim : .clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 6) {
                    ForEach(ReelTextAlignment.allCases) { align in
                        let active = selectedItem.alignment == align
                        Button {
                            model.updateText(id) { $0.alignment = align }
                        } label: {
                            Image(systemName: align.icon)
                                .font(.system(size: 11, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .background(active ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help(align.title)
                    }
                }
                section("Nền chữ")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 5) {
                    ForEach([ReelBackgroundStyle.none, .wrappedBox, .pill, .glass], id: \.id) { boxStyle in
                        let active = selectedItem.bgStyle == boxStyle
                        Button {
                            model.updateText(id) {
                                $0.bgStyle = ($0.bgStyle == boxStyle ? .templateDefault : boxStyle)
                            }
                        } label: {
                            Text(boxStyle.title)
                                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                .font(.system(size: 9.5, weight: active ? .semibold : .regular))
                                .padding(.horizontal, 6)
                                .frame(minHeight: 28)
                                .background(active ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help("Kiểu hộp nền: \(boxStyle.title)")
                    }
                }

                section("Màu chữ & Màu nền / Hào quang")
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Text("Chữ").font(.system(size: 10.5)).foregroundStyle(StudioPalette.secondaryText).frame(width: 28, alignment: .leading)
                        ForEach(ReelStickerCatalog.colorSwatches, id: \.hex) { swatch in
                            colorDot(hex: swatch.hex, name: swatch.name, selected: selectedItem.textColorHex?.uppercased() == swatch.hex) {
                                model.updateText(id) { $0.textColorHex = swatch.hex }
                            }
                        }
                        Spacer(minLength: 0)
                        if selectedItem.textColorHex != nil || selectedItem.bgColorHex != nil {
                            Button("Mặc định") {
                                model.updateText(id) { $0.textColorHex = nil; $0.bgColorHex = nil }
                            }
                            .font(.system(size: 9.5))
                            .buttonStyle(.plain)
                            .foregroundStyle(StudioPalette.secondaryText)
                        }
                    }
                    HStack(spacing: 5) {
                        Text("Nền").font(.system(size: 10.5)).foregroundStyle(StudioPalette.secondaryText).frame(width: 28, alignment: .leading)
                        ForEach(ReelStickerCatalog.colorSwatches, id: \.hex) { swatch in
                            colorDot(hex: swatch.hex, name: swatch.name, selected: selectedItem.bgColorHex?.uppercased() == swatch.hex) {
                                model.updateText(id) { $0.bgColorHex = swatch.hex }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }

                labeledSlider("Độ dày viền", value: textBinding(id, \.strokeWidth, 1.0), range: 0...2.0, format: { String(format: "%.1f×", $0) })
            }

            section("Hiệu ứng Chuyển động (Animation)")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 5) {
                ForEach(ReelTextAnimation.allCases) { anim in
                    let active = selectedItem.animation == anim
                    Button {
                        model.updateText(id) { $0.animation = anim }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: anim.icon).font(.system(size: 10))
                            Text(anim.title).font(.system(size: 10, weight: active ? .semibold : .regular)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background(active ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? StudioPalette.trim : .clear, lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)
                }
            }

            section("Vị trí, Cỡ & Thời gian")
            HStack(spacing: 5) {
                Button("Giữa") { model.updateText(id) { $0.x = 0.5; $0.y = 0.5 } }
                    .help("Đặt vào chính giữa khung hình")
                Button("Trên (Hook)") { model.updateText(id) { $0.x = 0.5; $0.y = 0.20 } }
                    .help("Đặt ở vùng tiêu đề mở đầu phía trên")
                Button("Dưới (Sub)") { model.updateText(id) { $0.x = 0.5; $0.y = 0.74 } }
                    .help("Đặt ở vùng phụ đề chuẩn phía dưới (tránh nút TikTok)")
                Button("100% · 0°") { model.updateText(id) { $0.scale = 1.0; $0.rotation = 0 } }
                    .help("Đặt lại kích thước 100% và góc xoay 0°")
            }
            .buttonStyle(StudioToolbarButtonStyle())

            labeledSlider("Kích thước", value: textBinding(id, \.scale, 1.0), range: 0.35...2.8, format: { "\(Int(($0 * 100).rounded()))%" })
            labeledSlider("Góc xoay", value: textBinding(id, \.rotation, 0.0), range: -45...45, format: { String(format: "%+.0f°", $0) })
            labeledSlider("Bắt đầu", value: textBinding(id, \.start, 0), range: 0...max(0.1, model.duration), format: Self.time)
            labeledSlider("Độ dài", value: textBinding(id, \.duration, 2.5), range: 0.4...max(0.5, min(15, model.duration)), format: { String(format: "%.1f s", $0) })

            HStack {
                Button("Đặt tại đây") { model.updateText(id) { $0.start = model.currentTime } }
                    .help("Đặt thời điểm bắt đầu chữ tại vị trí đầu phát hiện tại")
                Button("Hết Reel") {
                    model.updateText(id) {
                        $0.duration = max(0.5, model.duration - $0.start)
                    }
                }
                .help("Kéo dài hiển thị tới hết video")
            }
            .buttonStyle(StudioToolbarButtonStyle())
        } else {
            Text("Mẹo: Bấm trực tiếp vào chữ/sticker trên màn hình xem trước để kéo vị trí, nắm góc phóng to/xoay, hoặc bấm đúp để sửa chữ.")
                .font(.system(size: 11)).foregroundStyle(StudioPalette.secondaryText)
        }

        if !model.project.texts.isEmpty {
            section("Tất cả lớp chữ & sticker (\(model.project.texts.count))")
            ForEach(model.project.texts.sorted { $0.start < $1.start }) { text in
                Button {
                    model.selectedText = text.id; model.selectedClip = nil
                    if model.currentTime < text.start || model.currentTime >= text.start + text.duration {
                        model.seek(to: text.start + 0.05)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(Self.time(text.start)).font(.system(size: 10).monospacedDigit()).foregroundStyle(StudioPalette.secondaryText)
                        if let sym = text.iconSymbol, !sym.isEmpty {
                            if NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil {
                                Image(systemName: sym).symbolRenderingMode(.multicolor).font(.system(size: 11))
                            } else {
                                Text(sym).font(.system(size: 11))
                            }
                        } else if text.stickerPath != nil {
                            Image(systemName: "photo").font(.system(size: 10.5))
                        }
                        Text(text.text.isEmpty ? (text.stickerPath != nil ? "Sticker ảnh" : "Sticker biểu tượng") : text.text)
                            .font(.system(size: 11.5, weight: model.selectedText == text.id ? .semibold : .regular))
                            .lineLimit(1)
                        Spacer()
                        Text(text.template.title)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(StudioPalette.secondaryText)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(StudioPalette.well, in: Capsule())
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(model.selectedText == text.id ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func swiftUIFontDesign(_ design: ReelFontDesign) -> Font.Design {
        switch design {
        case .rounded: return .rounded
        case .serif: return .serif
        case .monospaced: return .monospaced
        case .system, .condensed: return .default
        }
    }

    private func templateCard(_ tpl: ReelTextTemplate, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(StudioPalette.well)
                        .frame(height: 28)
                    templateBadgePreview(tpl)
                }
                Text(tpl.title)
                    .font(.system(size: 9.5, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? StudioPalette.text : StudioPalette.secondaryText)
                    .lineLimit(1)
            }
            .padding(3)
            .background(selected ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(selected ? StudioPalette.trim : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .help(tpl.subtitle)
    }

    @ViewBuilder
    private func templateBadgePreview(_ tpl: ReelTextTemplate) -> some View {
        switch tpl {
        case .hook:
            Text("HOOK")
                .font(.system(size: 11, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black, radius: 1, x: 0, y: 1)
        case .tiktok:
            Text("TikTok")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color(red: 0.996, green: 0.173, blue: 0.333), in: RoundedRectangle(cornerRadius: 4))
        case .label:
            Text("NHÃN")
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color(red: 1.0, green: 0.84, blue: 0.04), in: Capsule())
        case .caption:
            Text("Phụ đề")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.3), lineWidth: 0.7))
        case .neon:
            Text("NEON")
                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .cyan, radius: 4)
        case .pop3d:
            Text("3D POP")
                .font(.system(size: 10.5, weight: .black))
                .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.04))
                .shadow(color: Color(red: 0.996, green: 0.173, blue: 0.333), radius: 0, x: 1.5, y: 1.5)
        case .cinema:
            Text("Cinema")
                .font(.system(size: 10.5, weight: .semibold, design: .serif))
                .foregroundStyle(Color(red: 1.0, green: 0.86, blue: 0.28))
                .shadow(color: .black, radius: 1.5)
        case .minimal:
            Text("M I N I")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
        }
    }

    private func colorDot(hex: String, name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let nsCol = ReelTextRenderer.parseHex(hex) ?? .white
        return Button(action: action) {
            Circle()
                .fill(Color(nsColor: nsCol))
                .frame(width: 17, height: 17)
                .overlay(
                    Circle().strokeBorder(selected ? StudioPalette.trim : Color.white.opacity(0.3), lineWidth: selected ? 2.2 : 0.8)
                )
        }
        .buttonStyle(.plain)
        .help(name)
    }

    private func musicBinding<T>(_ key: WritableKeyPath<ReelMusic, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { model.project.music?[keyPath: key] ?? fallback },
                set: { value in
                    guard model.project.music?.locked != true || key == \ReelMusic.locked else { return }
                    model.project.music?[keyPath: key] = value
                })
    }

    @ViewBuilder private var musicInspector: some View {
        HStack {
            Button("Kho nhạc", systemImage: "music.note.list") { musicLibraryCategory = "Tất cả"; showingMusicLibrary = true }
            Button("Nhập từ máy", systemImage: "folder") { chooseMusic() }
        }
        .buttonStyle(StudioToolbarButtonStyle())
        .sheet(isPresented: $showingMusicLibrary) {
            StudioMusicLibrarySheet(initialCategory: musicLibraryCategory) { url, title in model.setMusic(url, title: title) }
        }
        if let category = model.project.suggestedMusicCategory {
            Button("Gợi ý nhạc: \(category)", systemImage: "sparkles") { musicLibraryCategory = category; showingMusicLibrary = true }
                .buttonStyle(StudioToolbarButtonStyle())
            Text("Chọn để xem và nghe thử; nhạc hiện tại được giữ nguyên.").font(.caption).foregroundStyle(.secondary)
        }
        if let music = model.project.music {
            HStack(alignment: .center, spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(StudioPalette.waveform.opacity(0.22))
                        .frame(width: 30, height: 30)
                    Image(systemName: "music.note")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(StudioPalette.waveform)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tệp nhạc đang dùng")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(StudioPalette.secondaryText)
                    Text(music.displayTitle)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(StudioPalette.text)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(StudioPalette.waveform.opacity(0.45), lineWidth: 1)
            )
            ReelMusicRangeView(model: model)
            Toggle("Lặp đoạn nhạc", isOn: musicBinding(\.loops, false))
            Toggle("Tắt tiếng nhạc", isOn: musicBinding(\.muted, false))
            Toggle("Khóa nhạc", isOn: musicBinding(\.locked, false))
            labeledSlider("Âm lượng", value: musicBinding(\.volume, 0.8), range: 0...1.5, format: { "\(Int(($0 * 100).rounded()))%" })
            Toggle("Giảm nhạc khi có lời nói", isOn: musicBinding(\.duckUnderSpeech, true))
            Toggle("Mờ vào và mờ ra", isOn: musicBinding(\.fade, true)).toggleStyle(.switch).controlSize(.small)
            HStack {
                Button("Đổi nhạc…") { chooseMusic() }
                Button("Bỏ nhạc", role: .destructive) { model.project.music = nil }
            }
            .buttonStyle(StudioToolbarButtonStyle())
        } else {
            Text("Chọn nhạc rồi kéo vùng chọn để đặt đầu/cuối đoạn dùng.").font(.system(size: 12)).foregroundStyle(StudioPalette.secondaryText)
            Button { chooseMusic() } label: { Label("Chọn nhạc…", systemImage: "music.note") }
                .buttonStyle(StudioToolbarButtonStyle(prominent: true))
        }
    }

    private func chooseMusic() {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.audio],
            allowsMultiple: false,
            message: "Chọn file âm thanh nhạc nền",
            prompt: "Chọn nhạc",
            preferredFolder: .downloads
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }
        StudioFilePicker.rememberDirectory(from: [url])
        model.setMusic(url)
    }

    @ViewBuilder private var colorInspector: some View {
        Text("Bộ màu áp cho cả reel.").font(.system(size: 12)).foregroundStyle(StudioPalette.secondaryText)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            colorChip(nil, "Gốc")
            ForEach(PhotoPreset.all) { colorChip($0.key, $0.title) }
        }

        section("Quang học Điện ảnh (Cinema Optical FX)")
        Toggle("Quầng sáng phim Kodak (Halation)", isOn: $model.project.opticalFX.halation)
            .toggleStyle(.switch).controlSize(.small)
            .help("Tạo quầng sáng đỏ-cam ấm áp quanh vùng đèn/nắng gắt giống phim nhựa Kodak Vision3")

        labeledSlider(
            "Hạt phim 35mm (Film Grain)",
            value: $model.project.opticalFX.filmGrain,
            range: 0...1.0,
            format: { "\(Int(($0 * 100).rounded()))%" }
        )

        labeledSlider(
            "Viền tối điện ảnh (Vignette)",
            value: $model.project.opticalFX.vignette,
            range: 0...1.0,
            format: { "\(Int(($0 * 100).rounded()))%" }
        )

        if model.project.opticalFX.isActive {
            Button("Tắt hiệu ứng quang học") {
                model.project.opticalFX = ReelOpticalFX()
            }
            .buttonStyle(StudioToolbarButtonStyle())
        }
    }

    private func colorChip(_ key: String?, _ title: String) -> some View {
        let active = model.project.colorPreset == key
        return Button { model.project.colorPreset = key } label: {
            Text(title).font(.system(size: 11.5, weight: active ? .semibold : .regular))
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(active ? StudioPalette.fillStrong : StudioPalette.fill, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? StudioPalette.trim : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    // MARK: Export

    private var exportSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Xuất reel").font(.system(size: 15, weight: .semibold))
            Picker("Nền tảng", selection: $exportOptions.platform) {
                ForEach(ReelExportOptions.Platform.allCases) { Text($0.title).tag($0) }
            }
            Picker("Khung hình/giây", selection: $exportOptions.frameRate) {
                Text("30 fps").tag(30); Text("60 fps").tag(60)
            }
            .pickerStyle(.segmented)
            Picker("Định dạng", selection: $exportOptions.hevc) {
                Text("H.264 (tương thích nhất)").tag(false); Text("HEVC (file nhỏ hơn)").tag(true)
            }
            Toggle("Kèm nhạc nền", isOn: $exportOptions.includeMusic)
                .disabled(model.project.music == nil)
            Text("Tắt nhạc để dùng âm thanh khác khi đăng video. Tiếng gốc của clip vẫn được giữ.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Text("Ảnh bìa: khung tại \(Self.time(exportOptions.coverTime)) (lưu cạnh video dạng .cover.jpg). Di chuyển đầu phát để chọn khung khác.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text("Tiêu đề in lên Ảnh bìa (.cover.jpg)").font(.system(size: 11.5, weight: .medium))
                TextField("Để trống nếu xuất ảnh bìa trơn không chữ…", text: $exportOptions.coverTitle)
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                Button("Huỷ") { activeSheet = nil }.keyboardShortcut(.cancelAction)
                Button("Xuất…") {
                    activeSheet = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        let panel = NSSavePanel()
                        panel.allowedContentTypes = [.mpeg4Movie]
                        panel.nameFieldStringValue = ReelExporter.fileName(for: model.project, options: exportOptions)
                        panel.directoryURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
                        guard panel.runModal() == .OK, let url = panel.url else { return }
                        model.export(options: exportOptions, to: url)
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
        .studioPopoverSurface()
    }

    private var studioProcessingOverlay: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.45))
                .ignoresSafeArea()

            VStack(spacing: 16) {
                ProgressView()
                    .controlSize(.large)
                    .tint(TransToolsTheme.accent)

                VStack(spacing: 6) {
                    Text(model.processingTitle.isEmpty ? "Đang xử lý…" : model.processingTitle)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(StudioPalette.text)

                    Text(model.processingStatus.isEmpty ? "Vui lòng đợi giây lát…" : model.processingStatus)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
                }

                if let progress = model.processingProgress ?? model.exportProgress {
                    VStack(spacing: 4) {
                        ProgressView(value: progress)
                            .frame(width: 260)
                            .tint(TransToolsTheme.accent)
                        Text("\(Int(progress * 100))%")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(TransToolsTheme.accent)
                    }
                }

                Button {
                    model.cancelCurrentOperation()
                } label: {
                    Text("Hủy tác vụ")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                }
                .buttonStyle(StudioToolbarButtonStyle())
                .keyboardShortcut(.cancelAction)
            }
            .padding(26)
            .background(StudioPalette.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(StudioPalette.hairline, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.4), radius: 24, x: 0, y: 12)
        }
    }
}

private struct ReelPlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView(); view.player = player; view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.allowsVideoFrameAnalysis = false; return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) { if view.player !== player { view.player = player } }
    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player = nil }
}

// MARK: - 60fps Interactive CapCut / TikTok Canvas Text & Sticker Overlay

@MainActor
private enum ReelCanvasImageCache {
    private static var cache: [String: NSImage] = [:]

    static func image(for text: ReelText, width: CGFloat) -> NSImage? {
        let key = text.cacheSignature + "|\(width)"
        if let existing = cache[key] { return existing }
        guard let rendered = ReelTextRenderer.nsImage(text, width: width) else { return nil }
        if cache.count > 96 { cache.removeAll() }
        cache[key] = rendered
        return rendered
    }
}

private struct ReelCanvasTextOverlay: View {
    @ObservedObject var model: ReelEditorModel
    let frame: CGSize
    let renderSize: CGSize
    let showSafeArea: Bool

    @State private var dragStartPos: (id: UUID, x: Double, y: Double)?
    @State private var scaleStart: (id: UUID, scale: Double)?
    @State private var rotateStart: (id: UUID, rotation: Double)?
    @State private var rotateCentre: CGPoint = .zero
    @State private var scaleCentre: CGPoint = .zero
    @State private var activeSnapX: Double?
    @State private var activeSnapY: Double?
    @State private var safeAreaWarning = false
    @State private var inlineEditingID: UUID?

    private var visibleTexts: [ReelText] {
        let t = model.currentTime
        return model.project.texts.map { model.textDraft?.id == $0.id ? model.textDraft! : $0 }.filter { t >= $0.start && t < $0.start + $0.duration }
    }

    var body: some View {
        ZStack {
            // Tap background canvas to deselect text/inline editor
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    inlineEditingID = nil
                    if model.selectedText != nil {
                        model.selectedText = nil
                    }
                }

            ReelOverlayCanvas(model: model, frame: frame)

            // TikTok / Reels Safe Area Overlay (dims obstructed UI regions and warns on collision)
            if showSafeArea || safeAreaWarning {
                safeAreaGuides
            }

            // Magnetic Snap Alignment Guides (CapCut Cyan / Yellow lines)
            if let snapX = activeSnapX {
                Path { p in
                    let x = frame.width * CGFloat(snapX)
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: frame.height))
                }
                .stroke(Color.cyan, style: StrokeStyle(lineWidth: 1.3, dash: [5, 4]))
                .allowsHitTesting(false)
            }
            if let snapY = activeSnapY {
                Path { p in
                    let y = frame.height * CGFloat(snapY)
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: frame.width, y: y))
                }
                .stroke(snapY == 0.5 ? Color.cyan : Color.yellow.opacity(0.9), style: StrokeStyle(lineWidth: 1.3, dash: [5, 4]))
                .allowsHitTesting(false)
            }

            // Render each visible text / sticker layer
            ForEach(visibleTexts) { item in
                canvasLayer(for: item)
            }
        }
        .frame(width: frame.width, height: frame.height)
        .coordinateSpace(name: "reelCanvas")
        .onExitCommand { model.cancelTextGesture() }
        .onDisappear { model.cancelTextGesture(); model.commitTextGesture() }
    }

    private var safeAreaGuides: some View {
        let tint = safeAreaWarning ? Color.orange.opacity(0.36) : Color.black.opacity(0.26)
        let border = safeAreaWarning ? Color.orange.opacity(0.85) : Color.white.opacity(0.18)
        return ZStack(alignment: .bottomTrailing) {
            Color.clear
            // Right-side TikTok action buttons column
            Rectangle()
                .fill(tint)
                .frame(width: frame.width * 0.15, height: frame.height * 0.52)
                .overlay(alignment: .leading) { Rectangle().fill(border).frame(width: 1) }
                .padding(.bottom, frame.height * 0.20)
            // Bottom TikTok caption & music marquee zone
            Rectangle()
                .fill(tint)
                .frame(height: frame.height * 0.20)
                .overlay(alignment: .top) { Rectangle().fill(border).frame(height: 1) }
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(tint)
                .frame(height: frame.height * 0.08)
                .overlay(alignment: .bottom) { Rectangle().fill(border).frame(height: 1) }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func canvasLayer(for item: ReelText) -> some View {
        let selected = model.selectedText == item.id
        let effective = ReelRenderer.visibleText(for: item, time: model.currentTime)
        if let nsImg = ReelCanvasImageCache.image(for: effective, width: renderSize.width) {
            let state = ReelRenderer.animationState(for: item, time: model.currentTime, canvasHeight: frame.height)
            let canvasRatio = frame.width / max(1, renderSize.width)
            let baseW = nsImg.size.width * canvasRatio
            let baseH = nsImg.size.height * canvasRatio
            let displayW = max(24, baseW * state.scale)
            let displayH = max(20, baseH * state.scale)

            let centre = ReelTextGeometry.centre(x: item.x, y: item.y + Double(state.offsetY / frame.height),
                size: CGSize(width: displayW, height: displayH), degrees: item.rotation, canvas: frame)
            let posX = centre.x, posY = centre.y

            ZStack {
                Image(nsImage: nsImg)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: displayW, height: displayH)
                    .opacity(Double(state.alpha))

                if selected {
                    selectionBox(for: item, width: displayW, height: displayH)
                }
            }
            .rotationEffect(.degrees(item.rotation))
            .position(x: posX, y: posY)
            .zIndex(selected ? 10 : 1)
            .onTapGesture(count: 2) {
                model.selectedText = item.id
                model.selectedClip = nil
                inlineEditingID = item.id
            }
            .onTapGesture(count: 1) {
                model.selectedText = item.id
                model.selectedClip = nil
            }
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named("reelCanvas"))
                    .onChanged { value in
                        if dragStartPos?.id != item.id {
                            model.beginTextGesture(item.id)
                            dragStartPos = (item.id, item.x, item.y)
                        }
                        guard let start = dragStartPos else { return }
                        model.selectedText = item.id
                        model.selectedClip = nil

                        var nextX = min(0.94, max(0.06, start.x + Double(value.translation.width / max(1, frame.width))))
                        var nextY = min(0.92, max(0.06, start.y + Double(value.translation.height / max(1, frame.height))))

                        // Magnetic center & safe-zone snapping
                        if abs(nextX - 0.5) < 0.022 {
                            nextX = 0.5
                            activeSnapX = 0.5
                        } else {
                            activeSnapX = nil
                        }

                        let snapTargetsY = [0.20, 0.50, 0.74]
                        if let matchedY = snapTargetsY.first(where: { abs(nextY - $0) < 0.020 }) {
                            nextY = matchedY
                            activeSnapY = matchedY
                        } else {
                            activeSnapY = nil
                        }

                        // Warn when dragged into TikTok's bottom caption bar, top status bar, or right button column
                        safeAreaWarning = model.project.aspect == "9:16"
                            && (nextY > 0.80 || nextY < 0.08 || (nextX > 0.83 && nextY > 0.32))

                        model.updateText(item.id) {
                            $0.x = nextX
                            $0.y = nextY
                        }
                    }
                    .onEnded { _ in
                        model.commitTextGesture()
                        dragStartPos = nil
                        activeSnapX = nil
                        activeSnapY = nil
                        safeAreaWarning = false
                    }
            )
            .popover(isPresented: Binding(
                get: { inlineEditingID == item.id },
                set: { if !$0 && inlineEditingID == item.id { inlineEditingID = nil } }
            )) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sửa nhanh nội dung").font(.system(size: 11, weight: .semibold))
                    TextField("Nội dung chữ…", text: Binding(
                        get: { model.project.texts.first { $0.id == item.id }?.text ?? "" },
                        set: { val in model.updateText(item.id) { $0.text = val } }
                    ), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .frame(width: 240)
                }
                .padding(12)
                .studioPopoverSurface()
            }
        }
    }

    @ViewBuilder
    private func selectionBox(for item: ReelText, width: CGFloat, height: CGFloat) -> some View {
        let boxW = width + 12
        let boxH = height + 10
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.white, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.45), lineWidth: 2.5)
                )
                .frame(width: boxW, height: boxH)

            // Top-Left Handle: Delete
            Button {
                model.removeSelected()
            } label: {
                handleBadge(icon: "xmark", tint: .red)
            }
            .buttonStyle(.plain)
            .offset(x: -boxW / 2, y: -boxH / 2)
            .help("Xoá nhãn (⌫)")

            // Bottom-Left Handle: Duplicate
            Button {
                model.duplicateText(item.id)
            } label: {
                handleBadge(icon: "plus.square.on.square", tint: StudioPalette.raised)
            }
            .buttonStyle(.plain)
            .offset(x: -boxW / 2, y: boxH / 2)
            .help("Nhân bản nhãn")

            // Top-Right Handle: Drag to Rotate (double-click to reset to 0°)
            handleBadge(icon: "arrow.clockwise", tint: TransToolsTheme.accent)
                .offset(x: boxW / 2, y: -boxH / 2)
                .onTapGesture(count: 2) {
                    model.updateText(item.id) { $0.rotation = 0 }
                }
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .named("reelCanvas"))
                        .onChanged { value in
                            if rotateStart?.id != item.id {
                                model.beginTextGesture(item.id)
                                rotateStart = (item.id, item.rotation)
                                rotateCentre = ReelTextGeometry.centre(x: item.x, y: item.y, size: CGSize(width: width, height: height), degrees: item.rotation, canvas: frame)
                            }
                            guard let base = rotateStart else { return }
                            let centre = rotateCentre
                            var deg = base.rotation + ReelTextGeometry.angle(from: value.startLocation, to: value.location, around: centre)
                            deg = max(-180, min(180, deg))
                            for snap in [-90.0, -45.0, -30.0, -15.0, 0.0, 15.0, 30.0, 45.0, 90.0] {
                                if abs(deg - snap) < 3.0 {
                                    deg = snap
                                    break
                                }
                            }
                            model.updateText(item.id) { $0.rotation = deg }
                        }
                        .onEnded { _ in model.commitTextGesture(); rotateStart = nil }
                )
                .help("Kéo để xoay góc (bấm đúp để về 0°)")

            // Bottom-Right Handle: Drag to Scale (double-click to reset to 100%)
            handleBadge(icon: "arrow.up.left.and.arrow.down.right", tint: StudioPalette.trim, darkIcon: true)
                .offset(x: boxW / 2, y: boxH / 2)
                .onTapGesture(count: 2) {
                    model.updateText(item.id) { $0.scale = 1.0 }
                }
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .named("reelCanvas"))
                        .onChanged { value in
                            if scaleStart?.id != item.id {
                                model.beginTextGesture(item.id)
                                scaleStart = (item.id, item.scale)
                                scaleCentre = ReelTextGeometry.centre(x: item.x, y: item.y, size: CGSize(width: width, height: height), degrees: item.rotation, canvas: frame)
                            }
                            guard let base = scaleStart else { return }
                            let centre = scaleCentre
                            let nextScale = min(2.8, max(0.35, base.scale * ReelTextGeometry.scale(from: value.startLocation, to: value.location, around: centre)))
                            model.updateText(item.id) { $0.scale = nextScale }
                        }
                        .onEnded { _ in model.commitTextGesture(); scaleStart = nil }
                )
                .help("Kéo để phóng to / thu nhỏ (bấm đúp để về 100%)")

            // Live readout pill while scaling or rotating
            if scaleStart?.id == item.id || rotateStart?.id == item.id {
                Text("\(Int((item.scale * 100).rounded()))% · \(Int(item.rotation.rounded()))°")
                    .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.black.opacity(0.75), in: Capsule())
                    .offset(y: -boxH / 2 - 16)
            }
        }
    }

    private func handleBadge(icon: String, tint: Color, darkIcon: Bool = false) -> some View {
        Circle()
            .fill(tint)
            .frame(width: 20, height: 20)
            .overlay(
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(darkIcon ? Color.black : Color.white)
            )
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.2))
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .contentShape(Circle().inset(by: -4))
    }
}

// MARK: - Keyboard Shortcuts Modifier

private struct ReelStudioShortcutsModifier: ViewModifier {
    @ObservedObject var model: ReelEditorModel

    func body(content: Content) -> some View {
        content
            .onKeyPress(phases: .down) { press in
                handleKey(press)
            }
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        let hasCmd = press.modifiers.contains(.command)
        let hasOpt = press.modifiers.contains(.option)

        if press.key == .escape {
            model.cancelTextGesture()
            model.cancelTimelineGesture()
            return .handled
        }
        if press.key == .space && !hasCmd && !hasOpt {
            model.togglePlay()
            return .handled
        }
        if press.key == .leftArrow {
            if hasOpt {
                model.jumpToPreviousCut()
            } else {
                model.step(frames: -1)
            }
            return .handled
        }
        if press.key == .rightArrow {
            if hasOpt {
                model.jumpToNextCut()
            } else {
                model.step(frames: 1)
            }
            return .handled
        }
        if press.key == .delete || press.key == .deleteForward {
            model.removeSelected()
            return .handled
        }
        if (hasCmd && (press.characters == "b" || press.characters == "B")) ||
           (!hasCmd && (press.characters == "s" || press.characters == "S")) {
            model.splitAtPlayhead()
            return .handled
        }
        if !hasCmd && !hasOpt {
            if press.characters == "k" || press.characters == "K" {
                model.togglePlay()
                return .handled
            }
            if press.characters == "j" || press.characters == "J" {
                model.step(frames: -5)
                return .handled
            }
            if press.characters == "l" || press.characters == "L" {
                model.step(frames: 5)
                return .handled
            }
            if press.characters == "m" || press.characters == "M" {
                model.toggleSelectedMute()
                return .handled
            }
        }
        return .ignored
    }
}

// MARK: - Tall Searchable Template Browser Popover

private struct ReelTemplateBrowserPopover: View {
    @ObservedObject var model: ReelEditorModel
    @Binding var isPresented: Bool
    @State private var searchText = ""
    @State private var selectedFilter = "all"

    private var suggestedSet: Set<ReelPhotoTemplate> {
        Set(model.suggestedTemplates)
    }

    private var filteredTemplates: [ReelPhotoTemplate] {
        let base: [ReelPhotoTemplate]
        if selectedFilter == "all" {
            base = ReelPhotoTemplate.allCases
        } else if selectedFilter == "suggested" {
            base = model.suggestedTemplates
        } else if let cat = ReelTemplateCategory(rawValue: selectedFilter) {
            base = ReelPhotoTemplate.allCases.filter { $0.category == cat }
        } else {
            base = ReelPhotoTemplate.allCases
        }
        return base.filter { $0.matchesSearch(searchText) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(TransToolsTheme.accent)
                Text("Kho Mẫu Dựng Phim (\(ReelPhotoTemplate.allCases.count) Mẫu)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(StudioPalette.text)
                Spacer()
                Menu {
                    ForEach(ReelTargetDuration.allCases) { dur in
                        Button {
                            model.applyTargetDuration(dur)
                        } label: {
                            HStack {
                                Text(dur.title)
                                if model.targetDuration == dur {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "timer")
                            .font(.system(size: 10))
                        Text("Tổng: \(model.targetDuration.shortTitle)")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(StudioPalette.raised, in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(StudioPalette.secondaryText)
                }
                .buttonStyle(.plain)
            }

            // Search bar
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(TransToolsTheme.accent)
                TextField("Tìm mẫu: tiệc, gia đình, bé, du lịch, điện ảnh, beat…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(StudioPalette.text)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(StudioPalette.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(StudioPalette.hairline, lineWidth: 1)
            )

            // On-device Vision detection banner (ReelVisionIntelligence; not Apple Intelligence)
            if let profile = model.visualProfile, !profile.summaryDescription.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(LinearGradient(colors: [.purple, .blue, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text("Vision nhận diện:")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(StudioPalette.text)
                            Text(profile.summaryDescription)
                                .font(.system(size: 10))
                                .foregroundStyle(StudioPalette.secondaryText)
                                .lineLimit(1)
                        }
                        if let top = profile.rankedTemplates.first {
                            Text("Khuyên dùng: \(top.template.title) — \(top.reason)")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Color.yellow.opacity(0.95))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.purple.opacity(0.35), lineWidth: 0.9)
                )
            }

            // Horizontal category filter pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    filterPill(id: "all", title: "Tất cả (\(ReelPhotoTemplate.allCases.count))", icon: "square.grid.2x2")
                    filterPill(id: "suggested", title: "✨ Gợi ý AI (\(model.suggestedTemplates.count))", icon: nil)
                    ForEach(ReelTemplateCategory.allCases) { cat in
                        filterPill(id: cat.rawValue, title: cat.title, icon: cat.icon)
                    }
                }
                .padding(.vertical, 1)
            }

            // Tall scrollable template list
            ScrollView(.vertical) {
                LazyVStack(spacing: 7) {
                    if filteredTemplates.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 22))
                                .foregroundStyle(StudioPalette.secondaryText)
                            Text("Không tìm thấy mẫu dựng phù hợp với “\(searchText)”")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(StudioPalette.secondaryText)
                            Button("Xem tất cả 20 mẫu dựng") {
                                searchText = ""
                                selectedFilter = "all"
                            }
                            .buttonStyle(StudioToolbarButtonStyle())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else {
                        ForEach(filteredTemplates) { template in
                            templateRow(template)
                        }
                    }
                }
                .padding(.trailing, 2)
            }

            Divider().overlay(StudioPalette.hairline)

            // Quick AI Director footer
            HStack(spacing: 6) {
                Text("Đạo diễn AI:")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.secondaryText)
                ForEach([ReelVibe.auto, .matchCut, .dynamic, .cinematic, .story]) { vibe in
                    Button {
                        isPresented = false
                        model.smartBuild(vibe: vibe)
                    } label: {
                        Text(vibe == .auto ? "AI Tự chọn" : (vibe == .matchCut ? "1 Góc" : (vibe == .dynamic ? "Sôi động" : (vibe == .cinematic ? "Điện ảnh" : "Vlog"))))
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(StudioPalette.raised, in: RoundedRectangle(cornerRadius: 5))
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(StudioPalette.hairline, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .frame(width: 396, height: 550)
        .studioPopoverSurface()
    }

    private func filterPill(id: String, title: String, icon: String?) -> some View {
        let active = selectedFilter == id
        return Button {
            selectedFilter = id
        } label: {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 10.5, weight: active ? .bold : .medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                active ? TransToolsTheme.accent.opacity(0.28) : StudioPalette.raised,
                in: Capsule()
            )
            .foregroundStyle(active ? TransToolsTheme.accent : StudioPalette.text.opacity(0.86))
            .overlay(
                Capsule()
                    .strokeBorder(active ? TransToolsTheme.accent : StudioPalette.hairline, lineWidth: active ? 1.1 : 0.7)
            )
        }
        .buttonStyle(.plain)
    }

    private func templateRow(_ template: ReelPhotoTemplate) -> some View {
        let isRecommended = suggestedSet.contains(template)
        return Button {
            isPresented = false
            model.applyPhotoTemplate(template)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isRecommended ? Color.yellow.opacity(0.18) : TransToolsTheme.accent.opacity(0.16))
                        .frame(width: 34, height: 34)
                    Image(systemName: template.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isRecommended ? Color.yellow : TransToolsTheme.accent)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(template.title)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(StudioPalette.text)
                            .lineLimit(1)
                        if isRecommended {
                            Text("✨ Gợi ý")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Color.yellow)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color.yellow.opacity(0.16), in: Capsule())
                        }
                        Spacer(minLength: 4)
                        Text("Dựng ngay")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(TransToolsTheme.accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(TransToolsTheme.accent.opacity(0.15), in: Capsule())
                    }

                    Text(template.description)
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let aiReason = model.visualProfile?.reason(for: template) {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 8.5))
                                .foregroundStyle(Color.yellow)
                            Text("AI: \(aiReason)")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color.yellow.opacity(0.95))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                    }

                    HStack(spacing: 4) {
                        ForEach(template.summaryTags, id: \.self) { tag in
                            Text(tag)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(StudioPalette.text.opacity(0.8))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(StudioPalette.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isRecommended ? Color.yellow.opacity(0.45) : StudioPalette.hairline, lineWidth: isRecommended ? 1.0 : 0.7)
            )
        }
        .buttonStyle(.plain)
    }
}
