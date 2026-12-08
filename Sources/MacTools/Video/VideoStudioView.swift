import SharedCore
import SwiftUI
import AVKit

enum VideoEditorInspectorTab: String, CaseIterable, Identifiable {
    case cut = "Cắt & Tốc độ"
    case crop = "Khung & Nền"
    case color = "Màu & Bộ lọc"
    case audio = "Âm thanh"
    case effects = "Zoom & Chữ"
    case subtitles = "Phụ đề"

    var id: String { rawValue }
    var shortTitle: String {
        switch self {
        case .cut: return "Cắt"
        case .crop: return "Khung"
        case .color: return "Màu"
        case .audio: return "Âm thanh"
        case .effects: return "Zoom & Chữ"
        case .subtitles: return "Phụ đề"
        }
    }
    var icon: String {
        switch self {
        case .cut: return "scissors"
        case .crop: return "crop.rotate"
        case .color: return "camera.filters"
        case .audio: return "waveform.badge.mic"
        case .effects: return "sparkles.rectangle.stack"
        case .subtitles: return "captions.bubble"
        }
    }
}

struct StudioBackgroundPreset: Identifiable {
    let id: String
    let title: String
    let colors: [Color]
}

private let studioBackgroundPresets: [StudioBackgroundPreset] = [
    StudioBackgroundPreset(id: "none", title: "Không nền", colors: [Color(white: 0.10), Color(white: 0.22)]),
    StudioBackgroundPreset(id: "mint", title: "Mint Studio", colors: [Color(red: 0.34, green: 0.66, blue: 0.57), Color(red: 0.84, green: 0.94, blue: 0.88)]),
    StudioBackgroundPreset(id: "ocean", title: "Đại dương", colors: [Color(red: 0.11, green: 0.38, blue: 0.68), Color(red: 0.44, green: 0.82, blue: 0.94)]),
    StudioBackgroundPreset(id: "sunset", title: "Hoàng hôn", colors: [Color(red: 0.86, green: 0.36, blue: 0.34), Color(red: 0.98, green: 0.78, blue: 0.52)]),
    StudioBackgroundPreset(id: "aurora", title: "Cực quang", colors: [Color(red: 0.16, green: 0.18, blue: 0.48), Color(red: 0.20, green: 0.78, blue: 0.68)]),
    StudioBackgroundPreset(id: "royal", title: "Hoàng gia", colors: [Color(red: 0.24, green: 0.16, blue: 0.46), Color(red: 0.54, green: 0.36, blue: 0.82)]),
    StudioBackgroundPreset(id: "rose", title: "Hồng lụa", colors: [Color(red: 0.74, green: 0.26, blue: 0.48), Color(red: 0.96, green: 0.68, blue: 0.76)]),
    StudioBackgroundPreset(id: "emerald", title: "Ngọc lục bảo", colors: [Color(red: 0.07, green: 0.34, blue: 0.28), Color(red: 0.24, green: 0.68, blue: 0.54)]),
    StudioBackgroundPreset(id: "obsidian", title: "Đen Obsidian", colors: [Color(red: 0.06, green: 0.07, blue: 0.09), Color(red: 0.16, green: 0.20, blue: 0.24)]),
    StudioBackgroundPreset(id: "dark", title: "Đêm Slate", colors: [Color(red: 0.11, green: 0.14, blue: 0.17), Color(red: 0.22, green: 0.28, blue: 0.32)]),
    StudioBackgroundPreset(id: "sand", title: "Cát vàng", colors: [Color(red: 0.82, green: 0.75, blue: 0.64), Color(red: 0.95, green: 0.92, blue: 0.86)]),
    StudioBackgroundPreset(id: "white", title: "Trắng tinh", colors: [Color(red: 0.96, green: 0.97, blue: 0.96), Color.white])
]

struct StudioColorFilterPreset: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let previewColors: [Color]
}

private let studioColorFilters: [StudioColorFilterPreset] = [
    StudioColorFilterPreset(id: "none", title: "Nguyên bản", subtitle: "Màu chuẩn gốc", icon: "circle.lefthalf.filled", previewColors: [Color.teal, Color.blue]),
    StudioColorFilterPreset(id: "vibrant", title: "Rực rỡ", subtitle: "Tăng độ tươi & tương phản", icon: "sun.max.fill", previewColors: [Color.orange, Color.pink]),
    StudioColorFilterPreset(id: "warm", title: "Ấm áp", subtitle: "Tông vàng nắng dịu", icon: "flame.fill", previewColors: [Color.orange, Color.yellow]),
    StudioColorFilterPreset(id: "cool", title: "Mát lạnh", subtitle: "Tông xanh hiện đại", icon: "snowflake", previewColors: [Color.cyan, Color.indigo]),
    StudioColorFilterPreset(id: "cinema", title: "Điện ảnh", subtitle: "Độ sâu màu phim nhựa", icon: "film.stack.fill", previewColors: [Color(red: 0.14, green: 0.32, blue: 0.42), Color(red: 0.76, green: 0.52, blue: 0.30)]),
    StudioColorFilterPreset(id: "mono", title: "Đen trắng", subtitle: "Tương phản nghệ thuật", icon: "moon.stars.fill", previewColors: [Color(white: 0.2), Color(white: 0.75)])
]

/// Which part of the studio a view shows: the dashboard splits recording and editing into
/// two sidebar entries, the detached window shows both.
enum DemoStudioMode { case all, record, edit }

struct DemoStudioView: View {
    @ObservedObject var controller: DemoRecordingController
    var mode: DemoStudioMode = .all
    /// Dashboard only: jumps to the other sidebar entry.
    var onSwitchMode: ((DemoStudioMode) -> Void)?
    @State private var inspectorTab: VideoEditorInspectorTab = .crop
    @AppStorage(StudioCanvasBackdrop.storageKey) private var backdropRaw = StudioCanvasBackdrop.auto.rawValue
    @Environment(\.colorScheme) private var colorScheme
    private var backdrop: StudioCanvasBackdrop { StudioCanvasBackdrop(rawValue: backdropRaw) ?? .auto }
    @StateObject private var timelineMedia = DemoTimelineMedia()
    @State private var timelineScale: CGFloat = 1
    @State private var timelineHeight: CGFloat = 158
    @State private var timelineDragStart: CGFloat?
    @State private var renamingProjectID: UUID?
    @State private var renameDraft: String = ""
    @State private var sourceSearchText: String = ""
    @State private var showLibrarySidebar: Bool = true
    @State private var showInspector: Bool = true
    @State private var showingMusicLibrary = false
    @State private var selectedCueID: UUID?
    @ObservedObject private var subtitleMaker = DemoSubtitleController.shared

    var body: some View {
        VStack(spacing: 0) {
            if let project = controller.project, [.editing, .exporting].contains(controller.phase) {
                if mode == .record {
                    editingElsewhere(project)
                } else {
                    editorWorkspace(project)
                        .onAppear { if mode == .edit { StudioChrome.shared.immersiveTabs.insert(9) } }
                        .onDisappear { StudioChrome.shared.immersiveTabs.remove(9) }
                }
            } else if mode == .edit {
                editLibrary
            } else {
                headerBar
                Divider().opacity(0.45)
                setup
            }

            if !controller.message.isEmpty {
                statusBanner
            }
        }
        .background(TransToolsTheme.background)
        .tint(TransToolsTheme.accent)
        .task {
            // The dashboard embeds this view without calling show(), so load the library here too.
            if controller.projects.isEmpty {
                controller.projects = controller.store.projects()
            }
        }
    }

    // MARK: - Top Studio Header Bar (Compact Single-Line Toolbar)

    private var headerBar: some View {
        TransToolsFlowLayout(spacing: 8) {
            if controller.phase == .editing {
                Button {
                    controller.exitEditor()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("Quay lại")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 32))
                .help("Lưu thay đổi và quay lại màn hình Studio / Chọn nguồn quay")

                Divider().frame(height: 18)
            }

            if controller.phase == .editing, let project = controller.project {
                HStack(spacing: 7) {
                    Image(systemName: "pencil.line")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(TransToolsTheme.accent)
                    TextField(
                        "Tên dự án Video…",
                        text: Binding(
                            get: { project.title },
                            set: { controller.updateCurrentTitle($0) }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .frame(minWidth: 160, maxWidth: 260)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(TransToolsTheme.accent.opacity(0.25), lineWidth: 1)
                )
                .help("Đổi tên dự án Video (tự động dùng làm tên file khi xuất MP4)")
            }


            if controller.phase == .editing {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showInspector.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: showInspector, height: 32))
                .help(showInspector ? "Ẩn bảng công cụ để mở rộng toàn màn hình video & timeline" : "Hiện bảng công cụ chỉnh sửa")

                Button {
                    controller.exportCurrentFrameSnapshot()
                } label: {
                    Image(systemName: "camera.viewfinder")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 32))
                .help("Chụp và lưu khung hình hiện tại (kèm nền gradient & hiệu ứng) thành ảnh PNG độ phân giải cao")

                Button {
                    controller.resetEdits()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 32))
                .help("Đặt lại toàn bộ thiết lập chỉnh sửa về mặc định")

                Button {
                    controller.save()
                } label: {
                    Image(systemName: controller.dirty ? "externaldrive.badge.checkmark" : "checkmark.circle")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 32))
                .disabled(!controller.dirty)
                .help(controller.dirty ? "Lưu các thay đổi của dự án hiện tại (⌘S)" : "Đã lưu")

                Button {
                    controller.export()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 32))
                .help("Kết xuất dự án ra file Video MP4 chất lượng cao")
            } else {
                if controller.loading {
                    ProgressView().controlSize(.small)
                }

                if mode == .all {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showLibrarySidebar.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "film.stack")
                            if !controller.projects.isEmpty {
                                Text("\(controller.projects.count)")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            }
                        }
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: showLibrarySidebar, height: 32))
                    .help(showLibrarySidebar ? "Ẩn thư viện" : "Thư viện (\(controller.projects.count))")
                } else if let onSwitchMode {
                    Button {
                        onSwitchMode(.edit)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "film.stack")
                            if !controller.projects.isEmpty {
                                Text("\(controller.projects.count)")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            }
                        }
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 32))
                    .help("Mở mục Biên tập video (\(controller.projects.count))")
                }

                Button {
                    Task { await controller.refreshSources() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 32))
                .disabled(controller.busy || controller.loading)
                .help("Làm mới danh sách cửa sổ ứng dụng và màn hình đang mở")

                if mode == .all {
                    Button {
                        controller.importExternalVideo(presentWindow: false)
                    } label: {
                        Image(systemName: "film.badge.plus")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 32))
                    .disabled(controller.busy)
                    .help("Nhập Video (.mp4 / .mov) có sẵn trên máy để cắt, crop, chỉnh màu hoặc lồng nhạc")
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.92))
    }

    private var statusBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles.tv.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(TransToolsTheme.accent)
            Text(controller.message)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
            Spacer()
            Button {
                controller.message = ""
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(TransToolsTheme.accent.opacity(0.10))
        .overlay(alignment: .top) {
            Divider().overlay(TransToolsTheme.accent.opacity(0.25))
        }
    }

    // MARK: - Edit tab: project library

    private var editLibrary: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Biên tập video")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Cắt, crop, chỉnh màu, thêm chữ và nhạc cho video đã quay hoặc nhập từ máy.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if controller.loading { ProgressView().controlSize(.small) }
                if let onSwitchMode {
                    Button {
                        onSwitchMode(.record)
                    } label: {
                        Image(systemName: "record.circle")
                    }
                    .buttonStyle(TransToolsActionButtonStyle())
                    .help("Quay video mới")
                }
                Button {
                    controller.importExternalVideo(presentWindow: false)
                } label: {
                    Image(systemName: "film.badge.plus")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true))
                .disabled(controller.busy)
                .help("Chọn file .mp4 hoặc .mov trên máy để biên tập")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider().opacity(0.45)

            if controller.projects.isEmpty {
                TransToolsEmptyState(icon: "film.stack", title: "Chưa có video nào",
                                     message: "Quay màn hình hoặc nhập một file .mp4 / .mov để bắt đầu biên tập.",
                                     actionTitle: "Nhập video…") {
                    controller.importExternalVideo(presentWindow: false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12, alignment: .top)], spacing: 12) {
                        ForEach(controller.projects) { item in
                            projectLibraryCard(item)
                        }
                    }
                    .padding(20)
                }
            }
        }
    }

    /// Record tab while a video is open in the editor.
    private func editingElsewhere(_ project: DemoProject) -> some View {
        TransToolsEmptyState(icon: "slider.horizontal.3", title: "Đang biên tập “\(project.title)”",
                             message: "Đóng trình biên tập để quay video mới.",
                             actionTitle: onSwitchMode == nil ? nil : "Mở Biên tập video") {
            onSwitchMode?(.edit)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Setup & Library Workspace

    private var setup: some View {
        VStack(spacing: 0) {
            topStudioRibbon

            HStack(alignment: .top, spacing: 14) {
                livePreviewStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if showLibrarySidebar && mode == .all {
                    projectLibrarySidebar
                        .frame(width: 330)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Compact Top Studio Ribbon (Replaces the tall stacked cards)

    private var selectedSourceTitle: String {
        if let current = controller.selected {
            return current.title
        }
        if controller.sourceKind == "region" { return "Chọn vùng cần quay…" }
        return "Chọn \(controller.sourceKind == "window" ? "cửa sổ ứng dụng" : "màn hình") cần quay…"
    }

    private var topStudioRibbon: some View {
        TransToolsFlowLayout(spacing: 8) {
            // 1. Mode Switcher (Window vs Full Display - Standard 32pt total height)
            HStack(spacing: 2) {
                let windowCount = controller.sources.filter { $0.id.hasPrefix("window") }.count
                let displayCount = controller.sources.filter { $0.id.hasPrefix("display") }.count

                Button {
                    controller.sourceKind = "window"
                    controller.selectedSource = ""
                    controller.preview = nil
                    controller.stopLivePreview()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "macwindow")
                            .font(.system(size: 11, weight: controller.sourceKind == "window" ? .bold : .medium))
                        Text("Cửa sổ (\(windowCount))")
                            .font(.system(size: 11.5, weight: controller.sourceKind == "window" ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .foregroundStyle(controller.sourceKind == "window" ? Color.white : Color.secondary)
                    .background(
                        controller.sourceKind == "window" ? AnyShapeStyle(TransToolsTheme.accentGradient) : AnyShapeStyle(Color.clear),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    controller.sourceKind = "display"
                    controller.selectedSource = ""
                    controller.preview = nil
                    controller.stopLivePreview()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "display")
                            .font(.system(size: 11, weight: controller.sourceKind == "display" ? .bold : .medium))
                        Text("Màn hình (\(displayCount))")
                            .font(.system(size: 11.5, weight: controller.sourceKind == "display" ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .foregroundStyle(controller.sourceKind == "display" ? Color.white : Color.secondary)
                    .background(
                        controller.sourceKind == "display" ? AnyShapeStyle(TransToolsTheme.accentGradient) : AnyShapeStyle(Color.clear),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    controller.pickSource(startAfter: false)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.dashed")
                            .font(.system(size: 11, weight: controller.sourceKind == "region" ? .bold : .medium))
                        Text("Vùng")
                            .font(.system(size: 11.5, weight: controller.sourceKind == "region" ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .foregroundStyle(controller.sourceKind == "region" ? Color.white : Color.secondary)
                    .background(
                        controller.sourceKind == "region" ? AnyShapeStyle(TransToolsTheme.accentGradient) : AnyShapeStyle(Color.clear),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .help("Kéo chọn một vùng trên màn hình để quay")
            }
            .padding(2)
            .frame(height: 32)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Divider().frame(height: 20)

            // 2. Source Picker Dropdown (Standard Studio 32pt height)
            let filteredSources = controller.sources.filter { source in
                guard source.id.hasPrefix(controller.sourceKind) else { return false }
                let q = sourceSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return q.isEmpty || source.title.lowercased().contains(q)
            }

            HStack(spacing: 6) {
                Menu {
                    Button {
                        controller.selectedSource = ""
                        controller.preview = nil
                        controller.stopLivePreview()
                    } label: {
                        Text("Chưa chọn nguồn quay")
                    }

                    Divider()

                    if controller.sourceKind == "region" {
                        Button("Chọn lại vùng…") { controller.pickSource(startAfter: false) }
                    } else if filteredSources.isEmpty {
                        Text("Không tìm thấy \(controller.sourceKind == "window" ? "cửa sổ nào" : "màn hình nào")")
                    } else {
                        ForEach(filteredSources) { source in
                            Button {
                                controller.selectedSource = source.id
                                Task {
                                    await controller.refreshPreview()
                                    controller.startLivePreview()
                                }
                            } label: {
                                HStack {
                                    Text(source.title)
                                    if controller.selectedSource == source.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: controller.sourceKind == "window" ? "macwindow" : controller.sourceKind == "region" ? "rectangle.dashed" : "display")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(controller.selectedSource.isEmpty ? Color.secondary : TransToolsTheme.accent)

                        Text(selectedSourceTitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(controller.selectedSource.isEmpty ? Color.secondary : Color.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 4)

                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.secondary.opacity(0.8))
                    }
                    .padding(.horizontal, 10)
                    .frame(minWidth: 190, maxWidth: 280)
                    .frame(height: 32)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    Task { await controller.refreshSources() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 32))
                .disabled(controller.loading || controller.busy)
                .help("Quét lại danh sách cửa sổ và màn hình đang mở")
            }

            Divider().frame(height: 20)

            // 3. Audio Quick Toggles (Standard Studio 32pt height)
            HStack(spacing: 6) {
                Button {
                    controller.systemAudio.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: controller.systemAudio ? "speaker.wave.2.fill" : "speaker.slash")
                            .font(.system(size: 11.5))
                        Text("Âm thanh")
                            .font(.system(size: 11.5, weight: controller.systemAudio ? .semibold : .regular))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .foregroundStyle(controller.systemAudio ? TransToolsTheme.accent : Color.secondary)
                    .background(
                        controller.systemAudio ? TransToolsTheme.accent.opacity(0.12) : Color.primary.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(controller.systemAudio ? TransToolsTheme.accent.opacity(0.3) : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help(controller.systemAudio ? "Đang bật thu âm hệ thống (Bấm để tắt)" : "Đang tắt thu âm hệ thống (Bấm để bật)")

                Button {
                    controller.microphone.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: controller.microphone ? "mic.fill" : "mic.slash")
                            .font(.system(size: 11.5))
                        Text("Mic")
                            .font(.system(size: 11.5, weight: controller.microphone ? .semibold : .regular))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .foregroundStyle(controller.microphone ? TransToolsTheme.accent : Color.secondary)
                    .background(
                        controller.microphone ? TransToolsTheme.accent.opacity(0.12) : Color.primary.opacity(0.04),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(controller.microphone ? TransToolsTheme.accent.opacity(0.3) : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help(controller.microphone ? "Đang bật Microphone (Bấm để tắt)" : "Đang tắt Microphone (Bấm để bật)")

                if controller.microphone && !controller.microphones.isEmpty {
                    Menu {
                        ForEach(controller.microphones) { mic in
                            Button {
                                controller.microphoneID = mic.id
                            } label: {
                                HStack {
                                    Text(mic.name)
                                    if controller.microphoneID == mic.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(controller.microphones.first(where: { $0.id == controller.microphoneID })?.name ?? "Chọn Mic")
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 9)
                        .frame(maxWidth: 135)
                        .frame(height: 32)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().frame(height: 20)

            // 4. Project Name Inline Field (Standard Studio 32pt height)
            HStack(spacing: 5) {
                Image(systemName: "tag")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                TextField("Tên dự án…", text: $controller.customRecordingTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .frame(minWidth: 90, maxWidth: 160)
                if !controller.customRecordingTitle.isEmpty {
                    Button {
                        controller.customRecordingTitle = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.70))
        .overlay(
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1),
            alignment: .bottom
        )
    }

    // MARK: - Fit-Full Live Source Preview Stage

    private var livePreviewStage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(backdrop.color(for: colorScheme))

            if let preview = controller.preview {
                Image(nsImage: preview)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(backdrop.ink(for: colorScheme).opacity(0.1))
                            .frame(width: 54, height: 54)
                        Image(systemName: "display.and.arrow.down")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(backdrop.ink(for: colorScheme).opacity(0.85))
                    }
                    Text("Chọn một cửa sổ hoặc màn hình ở thanh trên để xem trước trực tiếp")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(backdrop.ink(for: colorScheme))
                    Text("Hình ảnh sẽ được cập nhật thời gian thực (realtime). Sau khi quay xong, bạn có thể cắt đoạn, chỉnh màu, đổi nền Gradient và lồng nhạc.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(backdrop.ink(for: colorScheme).opacity(0.7))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 440)
                }
                .padding(24)
            }

            // Top Status Badges Overlay
            VStack {
                HStack(spacing: 8) {
                    if [.recording, .paused].contains(controller.phase) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(controller.phase == .paused ? Color.orange : Color.red)
                                .frame(width: 9, height: 9)
                            Text(controller.phase == .paused ? "ĐANG TẠM DỪNG" : "ĐANG GHI HÌNH")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                            Text(formatTimecode(controller.elapsed))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.75), in: Capsule())
                        .overlay(Capsule().strokeBorder(controller.phase == .paused ? Color.orange : Color.red, lineWidth: 1))
                    } else if controller.selected != nil {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 8, height: 8)
                            Text("TRỰC TIẾP (REALTIME)")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.65), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.green.opacity(0.5), lineWidth: 1))
                    }

                    Spacer()

                    if let src = controller.selected {
                        Text(src.title)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.65), in: Capsule())
                    }
                }
                .padding(14)

                Spacer()

                // Bottom Floating Action Dock
                recordingActionBar
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    .padding(.bottom, 16)
            }

            // Countdown Overlay
            if controller.phase == .countdown {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.72))
                VStack(spacing: 12) {
                    Text("\(controller.countdown)")
                        .font(.system(size: 68, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Chuẩn bị bắt đầu ghi hình…")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Button("Hủy đếm ngược") {
                        controller.cancelCountdown()
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 32))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(TransToolsTheme.accent.opacity(0.25), lineWidth: 1)
        )
    }

    private var recordingActionBar: some View {
        HStack(spacing: 12) {
            if [.recording, .paused].contains(controller.phase) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(controller.phase == .paused ? Color.orange : Color.red)
                        .frame(width: 10, height: 10)
                    Text(controller.phase == .paused ? "ĐANG TẠM DỪNG" : "ĐANG GHI HÌNH")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(controller.phase == .paused ? .orange : .red)
                    Text(formatTimecode(controller.elapsed))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.red.opacity(0.10), in: Capsule())

                Button {
                    controller.togglePause()
                } label: {
                    Label(
                        controller.phase == .paused ? "Tiếp tục quay" : "Tạm dừng",
                        systemImage: controller.phase == .paused ? "play.fill" : "pause.fill"
                    )
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false))

                Button {
                    Task { await controller.finish() }
                } label: {
                    Label("Dừng & Biên tập", systemImage: "stop.circle.fill")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true))
            } else {
                Button {
                    controller.start()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "record.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                        Text("Bắt đầu quay")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .padding(.horizontal, 20)
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 38))
                .disabled(controller.selected == nil || controller.busy)

                Button {
                    controller.importExternalVideo(presentWindow: false)
                } label: {
                    Label("Nhập video…", systemImage: "folder.badge.plus")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 38))
                .disabled(controller.busy)
            }
        }
    }

    private var projectLibrarySidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Thư viện Dự án Video", systemImage: "film.stack")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                Spacer()
                TransToolsStudioBadge(title: "\(controller.projects.count) video", tint: TransToolsTheme.accent)
            }

            if controller.projects.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "video.slash")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary.opacity(0.6))
                    Text("Chưa có dự án Video nào")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Bấm 'Bắt đầu quay' hoặc nhập một file .mp4 / .mov có sẵn để biên tập chuyên nghiệp.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity, minHeight: 280)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(controller.projects) { item in
                            projectLibraryCard(item)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(16)
        .transToolsLuxuryCard(emphasized: true)
    }

    private func projectLibraryCard(_ item: DemoProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if renamingProjectID == item.id {
                HStack(spacing: 6) {
                    TextField("Tên dự án…", text: $renameDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, weight: .semibold))
                        .onSubmit {
                            controller.renameProject(item, to: renameDraft)
                            renamingProjectID = nil
                        }
                    Button("Lưu") {
                        controller.renameProject(item, to: renameDraft)
                        renamingProjectID = nil
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 26))
                    Button("Hủy") {
                        renamingProjectID = nil
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 26))
                }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(TransToolsTheme.accent.opacity(0.14))
                            .frame(width: 34, height: 34)
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(TransToolsTheme.accent)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title)
                            .font(.system(size: 12.5, weight: .bold))
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            Text("\(Int(max(1, item.duration.rounded())))s")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(TransToolsTheme.accent.opacity(0.14), in: Capsule())
                                .foregroundStyle(TransToolsTheme.accent)

                            Text("\(item.width)×\(item.height)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)

                            if item.hasMicrophone {
                                Image(systemName: "mic.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                            if item.edits.bgmFileName != nil {
                                Image(systemName: "music.note")
                                    .font(.system(size: 9))
                                    .foregroundStyle(TransToolsTheme.accent)
                            }
                        }
                    }

                    Spacer(minLength: 0)

                    Button {
                        renameDraft = item.title
                        renamingProjectID = item.id
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Đổi tên dự án")
                }
            }

            HStack(spacing: 6) {
                Button {
                    controller.open(item, presentWindow: false)
                } label: {
                    Label("Biên tập", systemImage: "slider.horizontal.3")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 28))

                Button {
                    controller.reveal(item)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 28))
                .help("Mở thư mục chứa file gốc trên Finder")

                Button(role: .destructive) {
                    controller.delete(item)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 28))
                .help("Chuyển dự án vào Thùng rác")
            }
        }
        .padding(11)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Pro Video Editor Workspace

    // MARK: - Editor Workspace (dark NLE layout)

    private func editorWorkspace(_ project: DemoProject) -> some View {
        let edits = Binding(
            get: { controller.project?.edits ?? project.edits },
            set: { controller.setEdits($0) }
        )
        return VStack(spacing: 0) {
            editorHeader(project)
            StudioHairline()
            HStack(spacing: 0) {
                previewStage(project, edits: edits)
                if showInspector {
                    Rectangle().fill(StudioPalette.hairline).frame(width: 1)
                    inspectorPanel(project, edits: edits)
                        .frame(width: 300)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .frame(maxHeight: .infinity)
            StudioHairline()
            editorTransportBar(project, edits: edits)
            timelineResizeHandle
            StudioTimelineView(
                duration: max(0.1, project.duration),
                playhead: controller.playhead,
                edits: edits,
                pendingCutStart: controller.pendingCutStart,
                media: timelineMedia,
                scale: timelineScale,
                onScrub: { controller.seekToSourceTime($0) },
                selectedCueID: selectedCueID,
                onSelectCue: { id in
                    selectedCueID = id
                    inspectorTab = .subtitles
                    showInspector = true
                }
            )
            .frame(height: max(timelineHeight, subtitleTimelineMinimum(edits.wrappedValue)))
        }
        .background(StudioPalette.background)
        .foregroundStyle(StudioPalette.text)
        // Always dark, like professional video editors.
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .task(id: "\(project.id)-\(project.duration)") {
            guard project.duration > 0 else { return }
            timelineMedia.load(folder: controller.store.folder(project.id), duration: project.duration)
        }
    }

    private func editorHeader(_ project: DemoProject) -> some View {
        HStack(spacing: 8) {
            Button {
                controller.exitEditor()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(StudioIconButtonStyle())
            .help("Lưu thay đổi và quay lại thư viện")

            TextField("Tên video", text: Binding(
                get: { project.title },
                set: { controller.updateCurrentTitle($0) }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(StudioPalette.text)
            .frame(maxWidth: 280)
            .help("Đổi tên video (dùng làm tên file khi xuất)")

            Text(controller.dirty ? "Chưa lưu" : "Đã lưu")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(controller.dirty ? StudioPalette.trim : StudioPalette.secondaryText)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(StudioPalette.fill, in: Capsule())

            Spacer(minLength: 12)

            StudioBackdropMenu()

            Button { controller.undoEdit() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(StudioIconButtonStyle())
                .disabled(!controller.history.canUndo)
                .help("Hoàn tác (⌘Z)")
            Button { controller.redoEdit() } label: { Image(systemName: "arrow.uturn.forward") }
                .buttonStyle(StudioIconButtonStyle())
                .disabled(!controller.history.canRedo)
                .help("Làm lại (⇧⌘Z)")

            Rectangle().fill(StudioPalette.hairline).frame(width: 1, height: 18)

            Button { controller.exportCurrentFrameSnapshot() } label: { Image(systemName: "camera.viewfinder") }
                .buttonStyle(StudioIconButtonStyle())
                .help("Lưu khung hình hiện tại thành ảnh PNG")
            Button { controller.resetEdits() } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(StudioIconButtonStyle())
                .help("Đặt lại toàn bộ chỉnh sửa (hoàn tác được)")
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showInspector.toggle() }
            } label: { Image(systemName: "sidebar.right") }
                .buttonStyle(StudioIconButtonStyle(active: showInspector))
                .keyboardShortcut("i", modifiers: [.command, .option])
                .help(showInspector ? "Ẩn bảng thuộc tính (⌥⌘I)" : "Hiện bảng thuộc tính (⌥⌘I)")

            if controller.dirty {
                Button { controller.save() } label: { Image(systemName: "externaldrive.badge.checkmark") }
                    .buttonStyle(StudioIconButtonStyle())
                    .keyboardShortcut("s", modifiers: .command)
                    .help("Lưu dự án (⌘S)")
            }

            Button {
                inspectorTab = .subtitles
                withAnimation(.easeInOut(duration: 0.2)) { showInspector = true }
            } label: {
                Image(systemName: subtitleMaker.running ? "ellipsis.bubble" : "captions.bubble")
            }
            .buttonStyle(StudioIconButtonStyle(active: inspectorTab == .subtitles && showInspector))
            .disabled(controller.phase == .exporting)
            .help("Mở bảng Phụ đề: chọn ngôn ngữ nói, nhận dạng thành phụ đề, dịch, sửa trên timeline rồi xuất SRT hoặc ghi vào MP4")

            Button {
                controller.export()
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(StudioToolbarButtonStyle(prominent: true))
            .disabled(controller.phase == .exporting)
            .accessibilityLabel("Xuất video")
            .help("Xuất video MP4 (⌘E)")
        }
        .padding(.horizontal, 12)
        // In the dashboard the sidebar is hidden while editing: leave room for the window buttons.
        .padding(.leading, mode == .edit ? 68 : 0)
        .frame(height: 46)
        .background { WindowDragGestureView() }
        .background(StudioPalette.panel)
    }

    private func previewStage(_ project: DemoProject, edits: Binding<DemoEdits>) -> some View {
        ZStack {
            backdrop.color(for: colorScheme)

            DemoPlayerView(player: controller.player)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .padding(16)

            if controller.isEditingCrop {
                // Same inset as the player, so the frame sits on the video itself.
                DemoInteractiveCropOverlay(crop: edits.crop, sourceSize: CGSize(width: project.width, height: project.height))
                    .padding(16)
            }

            VStack {
                HStack(spacing: 6) {
                    StudioPill(text: edits.wrappedValue.aspectPreset == "original" ? "Gốc" : edits.wrappedValue.aspectPreset, icon: "aspectratio")
                    if edits.wrappedValue.colorFilter != "none" {
                        StudioPill(text: edits.wrappedValue.colorFilter.capitalized, icon: "camera.filters")
                    }
                    Spacer()
                    if controller.isEditingCrop {
                        StudioPill(text: "Đang crop · R để xong", icon: "crop", tint: StudioPalette.trim)
                    } else if !edits.wrappedValue.crop.isFull {
                        Button {
                            controller.applyCropPreset("full")
                        } label: {
                            StudioPill(text: "Crop \(Int(edits.wrappedValue.crop.width * 100))×\(Int(edits.wrappedValue.crop.height * 100))% · Bỏ", icon: "crop", tint: StudioPalette.trim)
                        }
                        .buttonStyle(.plain)
                        .help("Bỏ crop")
                    }
                }
                .padding(22)
                Spacer()
            }

            if controller.phase == .exporting {
                Color.black.opacity(0.7)
                VStack(spacing: 14) {
                    ProgressView(value: controller.exportProgress)
                        .progressViewStyle(.linear)
                        .frame(width: 260)
                    Text("Đang xuất MP4… \(Int(controller.exportProgress * 100))%")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    Button("Hủy xuất") { controller.cancelExport() }
                        .buttonStyle(StudioToolbarButtonStyle())
                }
                .padding(24)
                .background(StudioPalette.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .frame(minHeight: 260)
    }

    private func editorTransportBar(_ project: DemoProject, edits: Binding<DemoEdits>) -> some View {
        let outputDuration = DemoTimeMap.outputDuration(duration: project.duration, edits: edits.wrappedValue)
        return ZStack {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Text(formatTimecode(controller.playhead))
                        .foregroundStyle(StudioPalette.text)
                    Text("/ \(formatTimecode(project.duration))")
                        .foregroundStyle(StudioPalette.secondaryText)
                }
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                Text(String(format: "Xuất %.1fs", outputDuration))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(StudioPalette.secondaryText)

                Spacer()

                if let pending = controller.pendingCutStart {
                    Button {
                        controller.commitCutEnd()
                    } label: {
                        Label(String(format: "Cắt %.1fs → %.1fs", min(pending, controller.playhead), max(pending, controller.playhead)), systemImage: "scissors")
                    }
                    .buttonStyle(StudioToolbarButtonStyle(prominent: true, tint: StudioPalette.cut))
                    .help("Cắt bỏ đoạn đã đánh dấu (C)")
                    Button { controller.pendingCutStart = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(StudioIconButtonStyle())
                        .help("Bỏ đánh dấu")
                } else {
                    Button { controller.markCutStart() } label: { Image(systemName: "scissors") }
                        .buttonStyle(StudioIconButtonStyle())
                        .help("Đánh dấu đoạn cần cắt bỏ (C), bấm lần nữa ở điểm cuối")
                }
                Button {
                    controller.isEditingCrop.toggle()
                    if controller.isEditingCrop { inspectorTab = .crop; showInspector = true }
                } label: { Image(systemName: "crop") }
                    .buttonStyle(StudioIconButtonStyle(active: controller.isEditingCrop))
                    .help(controller.isEditingCrop ? "Xong crop (R)" : "Kéo khung crop trên video (R)")
                Button { controller.addZoom() } label: { Image(systemName: "plus.magnifyingglass") }
                    .buttonStyle(StudioIconButtonStyle())
                    .disabled(project.bakedCursor)
                    .help(project.bakedCursor ? "Video này không có dữ liệu con trỏ để zoom" : "Thêm đoạn zoom tại vị trí hiện tại")

                Menu {
                    ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { speed in
                        Button(String(format: "%gx", speed)) { edits.wrappedValue.playbackSpeed = speed }
                    }
                } label: {
                    Text(String(format: "%gx", edits.wrappedValue.playbackSpeed))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Tốc độ phát khi xuất")

                Rectangle().fill(StudioPalette.hairline).frame(width: 1, height: 18)

                Image(systemName: "minus.magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(StudioPalette.secondaryText)
                Slider(value: $timelineScale, in: 1...8)
                    .controlSize(.mini)
                    .frame(width: 90)
                    .help("Phóng to timeline")
                Image(systemName: "plus.magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(StudioPalette.secondaryText)
            }

            HStack(spacing: 6) {
                Button { controller.stepBy(seconds: -1.0 / 30) } label: { Image(systemName: "backward.frame.fill") }
                    .buttonStyle(StudioIconButtonStyle())
                    .help("Lùi 1 khung (←), giữ ⇧ để lùi 1 giây")
                Button { controller.togglePlayPause() } label: {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(TransToolsTheme.accentGradient, in: Circle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.space, modifiers: [])
                .help("Phát / Tạm dừng (Space) · J/K/L tua")
                Button { controller.stepBy(seconds: 1.0 / 30) } label: { Image(systemName: "forward.frame.fill") }
                    .buttonStyle(StudioIconButtonStyle())
                    .help("Tiến 1 khung (→), giữ ⇧ để tiến 1 giây")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(StudioPalette.panel)
    }

    private var timelineResizeHandle: some View {
        ZStack {
            StudioPalette.panel
            Rectangle().fill(StudioPalette.hairline).frame(height: 1)
            Capsule().fill(Color.primary.opacity(0.22)).frame(width: 36, height: 3)
        }
        .frame(height: 7)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if timelineDragStart == nil { timelineDragStart = timelineHeight }
                    timelineHeight = min(320, max(150, (timelineDragStart ?? timelineHeight) - value.translation.height))
                }
                .onEnded { _ in timelineDragStart = nil }
        )
        .help("Kéo để đổi chiều cao timeline")
    }

    private func inspectorPanel(_ project: DemoProject, edits: Binding<DemoEdits>) -> some View {
        VStack(spacing: 0) {
            inspectorTabSelector
                .padding(10)
            StudioHairline()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch inspectorTab {
                    case .cut, .crop:
                        cropAndFrameInspector(project: project, edits: edits)
                    case .color:
                        colorAndFilterInspector(edits: edits)
                    case .audio:
                        audioAndMusicInspector(project: project, edits: edits)
                    case .effects:
                        effectsAndTextInspector(project: project, edits: edits)
                    case .subtitles:
                        subtitlesInspector(project: project, edits: edits)
                    }
                }
                .padding(12)
            }
        }
        .background(StudioPalette.panel)
    }

    // MARK: - Inspector Tab Selector

    private var inspectorTabSelector: some View {
        HStack(spacing: 2) {
            ForEach(VideoEditorInspectorTab.allCases.filter { $0 != .cut }) { tab in
                let selected = inspectorTab == tab || (inspectorTab == .cut && tab == .crop)
                StudioTabButton(icon: tab.icon, title: tab.rawValue, selected: selected) { inspectorTab = tab }
            }
        }
        .padding(2)
        .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    // MARK: - Tab 2: Crop, Aspect Ratio & Background Swatches Inspector

    private func cropAndFrameInspector(project: DemoProject, edits: Binding<DemoEdits>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // Interactive Crop Card
            inspectorCard(title: "Cắt khung hình (Crop vùng quay)", icon: "crop") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Button {
                            controller.isEditingCrop.toggle()
                        } label: {
                            Label(
                                controller.isEditingCrop ? "Xong kéo Crop" : "Kéo vùng Crop",
                                systemImage: "crop"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TransToolsActionButtonStyle(prominent: controller.isEditingCrop, height: 32))
                        .help("Bật/tắt khung kéo vùng cắt trực tiếp trên màn hình xem trước (phím R)")

                        if !edits.wrappedValue.crop.isFull {
                            Button("Đặt lại") {
                                controller.applyCropPreset("full")
                            }
                            .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 32))
                        }
                    }

                    let presets: [(String, String, String)] = [
                        ("full", "Toàn bộ", "rectangle.dashed"),
                        ("noBars", "Ẩn Menu", "menubar.rectangle"),
                        ("center80", "Giữa 80%", "viewfinder"),
                        ("leftHalf", "Nửa trái", "rectangle.lefthalf.filled"),
                        ("rightHalf", "Nửa phải", "rectangle.righthalf.filled")
                    ]
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6)], spacing: 6) {
                        ForEach(presets, id: \.0) { item in
                            Button {
                                controller.applyCropPreset(item.0)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: item.2)
                                        .font(.system(size: 10))
                                    Text(item.1)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Aspect Ratio Cards
            inspectorCard(title: "Tỷ lệ khung hình xuất (Aspect Ratio)", icon: "aspectratio") {
                let aspects: [(String, String, String)] = [
                    ("16:9", "16:9 Ngang", "YouTube / Slide"),
                    ("original", "Tỷ lệ gốc", "Theo vùng Crop"),
                    ("9:16", "9:16 Dọc", "Reels / TikTok"),
                    ("1:1", "1:1 Vuông", " Bài đăng Feed"),
                    ("4:3", "4:3 Cổ điển", "Tài liệu / Web")
                ]
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(aspects, id: \.0) { asp in
                        let current = edits.wrappedValue.originalAspect ? "original" : edits.wrappedValue.aspectPreset
                        let active = current == asp.0
                        Button {
                            controller.setAspectPreset(asp.0)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(asp.1)
                                        .font(.system(size: 11.5, weight: .bold))
                                    Spacer()
                                    if active {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 11))
                                    }
                                }
                                Text(asp.2)
                                    .font(.system(size: 9.5))
                                    .opacity(0.8)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .foregroundStyle(active ? Color.white : Color.primary)
                            .background(
                                active ? AnyShapeStyle(TransToolsTheme.accentGradient) : AnyShapeStyle(Color.primary.opacity(0.06)),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Studio Wallpaper & Gradient Swatches
            inspectorCard(title: "Phông nền Studio (Gradient & Wallpaper)", icon: "swatchpalette.fill") {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                        ForEach(studioBackgroundPresets) { preset in
                            let selected = edits.wrappedValue.background == preset.id
                            Button {
                                edits.wrappedValue.background = preset.id
                            } label: {
                                VStack(spacing: 4) {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: preset.colors,
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(height: 36)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .strokeBorder(selected ? TransToolsTheme.accent : Color.black.opacity(0.15), lineWidth: selected ? 2.5 : 1)
                                        )
                                        .overlay {
                                            if selected {
                                                Image(systemName: "checkmark.circle.fill")
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .shadow(radius: 2)
                                            } else if preset.id == "none" {
                                                Image(systemName: "nosign")
                                                    .font(.system(size: 14, weight: .semibold))
                                                    .foregroundStyle(.white.opacity(0.7))
                                            }
                                        }
                                    Text(preset.title)
                                        .font(.system(size: 9.5, weight: selected ? .bold : .medium))
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        controller.chooseBackground()
                    } label: {
                        Label(
                            edits.wrappedValue.background == "image" ? "Đổi ảnh nền…" : "Chọn ảnh nền…",
                            systemImage: "photo.on.rectangle.angled"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: edits.wrappedValue.background == "image", height: 30))
                    .help("Chọn ảnh nền tùy chỉnh (.png / .jpg) từ máy Mac")
                }
            }

            // Padding, Corner Radius, Shadow & Border
            inspectorCard(title: "Viền, Bo góc & Đổ bóng 3D", icon: "square.on.square.intersection.dashed") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Lề phông nền (Padding): \(Int(edits.wrappedValue.padding))px")
                            .font(.caption)
                        Spacer()
                    }
                    Slider(value: edits.padding, in: 0...140)

                    HStack {
                        Text("Bo tròn góc Video: \(Int(edits.wrappedValue.cornerRadius))px")
                            .font(.caption)
                        Spacer()
                    }
                    Slider(value: edits.cornerRadius, in: 0...44)

                    HStack {
                        Text("Độ đậm bóng đổ (Drop Shadow): \(Int(edits.wrappedValue.shadowOpacity * 100))%")
                            .font(.caption)
                        Spacer()
                    }
                    Slider(value: edits.shadowOpacity, in: 0...0.85)

                    HStack {
                        Text("Viền sáng kính (Glass Border): \(Int(edits.wrappedValue.borderOpacity * 100))%")
                            .font(.caption)
                        Spacer()
                    }
                    Slider(value: edits.borderOpacity, in: 0...0.80)
                }
            }
        }
    }

    // MARK: - Tab 3: Color Grading & Filters Inspector

    private func colorAndFilterInspector(edits: Binding<DemoEdits>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            inspectorCard(title: "Bộ lọc màu Studio (LUT Presets)", icon: "camera.filters") {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(studioColorFilters) { filter in
                        let selected = edits.wrappedValue.colorFilter == filter.id
                        Button {
                            edits.wrappedValue.colorFilter = filter.id
                        } label: {
                            HStack(spacing: 8) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: filter.previewColors,
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 32, height: 32)
                                    Image(systemName: filter.icon)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(.white)
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(filter.title)
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(.primary)
                                    Text(filter.subtitle)
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(8)
                            .background(
                                selected ? TransToolsTheme.accent.opacity(0.14) : Color.primary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(selected ? TransToolsTheme.accent : Color.clear, lineWidth: 1.5)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            inspectorCard(title: "Tinh chỉnh Ánh sáng & Màu sắc", icon: "slider.horizontal.below.sun.max") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(String(format: "Độ sáng (Brightness): %+.0f%%", edits.wrappedValue.brightness * 100))
                            .font(.caption)
                        Spacer()
                        if abs(edits.wrappedValue.brightness) > 0.005 {
                            Button("0%") { edits.wrappedValue.brightness = 0 }
                                .font(.caption2)
                                .buttonStyle(.link)
                        }
                    }
                    Slider(value: edits.brightness, in: -0.25...0.25)

                    HStack {
                        Text(String(format: "Tương phản (Contrast): %.0f%%", edits.wrappedValue.contrast * 100))
                            .font(.caption)
                        Spacer()
                        if abs(edits.wrappedValue.contrast - 1.0) > 0.01 {
                            Button("100%") { edits.wrappedValue.contrast = 1.0 }
                                .font(.caption2)
                                .buttonStyle(.link)
                        }
                    }
                    Slider(value: edits.contrast, in: 0.75...1.35)

                    HStack {
                        Text(String(format: "Độ bão hòa màu (Saturation): %.0f%%", edits.wrappedValue.saturation * 100))
                            .font(.caption)
                        Spacer()
                        if abs(edits.wrappedValue.saturation - 1.0) > 0.01 {
                            Button("100%") { edits.wrappedValue.saturation = 1.0 }
                                .font(.caption2)
                                .buttonStyle(.link)
                        }
                    }
                    Slider(value: edits.saturation, in: 0.0...1.6)

                    HStack {
                        Text(String(format: "Độ sắc nét (Sharpness): %.0f%%", edits.wrappedValue.sharpness * 100))
                            .font(.caption)
                        Spacer()
                        if edits.wrappedValue.sharpness > 0.01 {
                            Button("0%") { edits.wrappedValue.sharpness = 0.0 }
                                .font(.caption2)
                                .buttonStyle(.link)
                        }
                    }
                    Slider(value: edits.sharpness, in: 0.0...1.0)

                    HStack {
                        Text(String(format: "Viền tối điện ảnh (Vignette): %.0f%%", edits.wrappedValue.vignette * 100))
                            .font(.caption)
                        Spacer()
                        if edits.wrappedValue.vignette > 0.01 {
                            Button("0%") { edits.wrappedValue.vignette = 0.0 }
                                .font(.caption2)
                                .buttonStyle(.link)
                        }
                    }
                    Slider(value: edits.vignette, in: 0.0...1.0)

                    Button {
                        edits.wrappedValue.colorFilter = "none"
                        edits.wrappedValue.brightness = 0.0
                        edits.wrappedValue.contrast = 1.0
                        edits.wrappedValue.saturation = 1.0
                        edits.wrappedValue.sharpness = 0.0
                        edits.wrappedValue.vignette = 0.0
                    } label: {
                        Label("Đặt lại màu gốc", systemImage: "arrow.uturn.backward")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 30))
                }
            }

            inspectorCard(title: "Mờ Vào / Mờ Ra Đầu & Cuối Video (Fade)", icon: "circle.lefthalf.filled") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(String(format: "Mờ vào đầu video (Fade In): %.1f s", edits.wrappedValue.fadeInDuration))
                            .font(.caption)
                        Spacer()
                        if edits.wrappedValue.fadeInDuration > 0.02 {
                            Button("Tắt") { edits.wrappedValue.fadeInDuration = 0.0 }
                                .font(.caption2)
                                .buttonStyle(.link)
                        }
                    }
                    Slider(value: edits.fadeInDuration, in: 0.0...2.0, step: 0.1)

                    HStack {
                        Text(String(format: "Mờ ra cuối video (Fade Out): %.1f s", edits.wrappedValue.fadeOutDuration))
                            .font(.caption)
                        Spacer()
                        if edits.wrappedValue.fadeOutDuration > 0.02 {
                            Button("Tắt") { edits.wrappedValue.fadeOutDuration = 0.0 }
                                .font(.caption2)
                                .buttonStyle(.link)
                        }
                    }
                    Slider(value: edits.fadeOutDuration, in: 0.0...2.0, step: 0.1)
                }
            }
        }
    }

    // MARK: - Tab 4: Audio Mixer & Background Music Inspector

    private func audioAndMusicInspector(project: DemoProject, edits: Binding<DemoEdits>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            inspectorCard(title: "Bàn trộn âm thanh gốc (Audio Mixer)", icon: "slider.vertical.3") {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Label("Âm thanh hệ thống", systemImage: edits.wrappedValue.systemAudioVolume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text("\(Int(edits.wrappedValue.systemAudioVolume * 100))%")
                                .font(.caption.monospacedDigit())
                            Button(edits.wrappedValue.systemAudioVolume < 0.01 ? "Bật" : "Tắt") {
                                edits.wrappedValue.systemAudioVolume = edits.wrappedValue.systemAudioVolume < 0.01 ? 0.85 : 0.0
                            }
                            .font(.caption2)
                            .buttonStyle(.link)
                        }
                        Slider(value: edits.systemAudioVolume, in: 0...1.5)
                    }

                    if project.hasMicrophone {
                        Divider()
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label("Giọng nói Microphone", systemImage: edits.wrappedValue.microphoneVolume < 0.01 ? "mic.slash.fill" : "mic.fill")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Text("\(Int(edits.wrappedValue.microphoneVolume * 100))%")
                                    .font(.caption.monospacedDigit())
                                Button(edits.wrappedValue.microphoneVolume < 0.01 ? "Bật" : "Tắt") {
                                    edits.wrappedValue.microphoneVolume = edits.wrappedValue.microphoneVolume < 0.01 ? 1.0 : 0.0
                                }
                                .font(.caption2)
                                .buttonStyle(.link)
                            }
                            Slider(value: edits.microphoneVolume, in: 0...1.5)
                        }
                    }
                }
            }

            inspectorCard(title: "Lồng nhạc nền (Background Music)", icon: "music.note.list") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Button("Kho nhạc", systemImage: "music.note.list") { showingMusicLibrary = true }
                        Button("Nhập từ máy", systemImage: "folder") { controller.chooseBackgroundMusic() }
                    }
                    .buttonStyle(StudioToolbarButtonStyle())
                    .sheet(isPresented: $showingMusicLibrary) {
                        StudioMusicLibrarySheet { url, title in controller.importBackgroundMusic(url, title: title) }
                    }
                    if let bgmName = edits.wrappedValue.bgmDisplayName, !bgmName.isEmpty {
                        HStack(spacing: 8) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.purple.opacity(0.15))
                                    .frame(width: 32, height: 32)
                                Image(systemName: "music.quarternote.3")
                                    .foregroundStyle(.purple)
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(bgmName)
                                    .font(.system(size: 12, weight: .bold))
                                    .lineLimit(1)
                                Text("Đang lồng vào Video xuất")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                controller.removeBackgroundMusic()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 28))
                        }
                        .padding(8)
                        .background(Color.purple.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        HStack {
                            Text("Âm lượng nhạc nền: \(Int(edits.wrappedValue.bgmVolume * 100))%")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            HStack(spacing: 4) {
                                ForEach([0.15, 0.30, 0.50, 0.80], id: \.self) { preset in
                                    Button("\(Int(preset * 100))%") {
                                        edits.wrappedValue.bgmVolume = preset
                                    }
                                    .font(.caption2)
                                    .buttonStyle(.link)
                                }
                            }
                        }
                        Slider(value: edits.bgmVolume, in: 0...1.2)

                        HStack {
                            Text(String(format: "Bỏ qua đoạn đầu bài nhạc: %.1fs", edits.wrappedValue.bgmStartOffset))
                                .font(.caption)
                            Spacer()
                        }
                        Slider(value: edits.bgmStartOffset, in: 0...120, step: 0.5)

                        Toggle("Tự động lặp lại nếu nhạc ngắn hơn Video", isOn: edits.bgmLoop)
                            .font(.caption)
                        Toggle("Làm mượt âm lượng đầu & cuối (Fade In/Out)", isOn: edits.bgmFadeInOut)
                            .font(.caption)
                    } else {
                        Text("Thêm nhạc nền MP3, M4A hoặc WAV để video giới thiệu sản phẩm sinh động và cuốn hút hơn.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        controller.chooseBackgroundMusic()
                    } label: {
                        Label(
                            edits.wrappedValue.bgmFileName == nil ? "Chọn nhạc nền…" : "Đổi nhạc nền…",
                            systemImage: "music.note.plus"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: edits.wrappedValue.bgmFileName == nil, height: 34))
                    .help("Chọn file âm thanh (.mp3, .m4a, .wav) làm nhạc nền")
                }
            }
        }
    }

    // MARK: - Tab 5: Cursor, Auto-Zoom & Watermark Text Inspector

    private func effectsAndTextInspector(project: DemoProject, edits: Binding<DemoEdits>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            inspectorCard(title: "Hiệu ứng Con trỏ & Tự động Phóng to (Auto-Zoom)", icon: "cursorarrow.motionlines") {
                if project.bakedCursor {
                    Text("Video này được nhập từ bên ngoài hoặc dùng con trỏ hệ thống có sẵn. Hãy dùng tab 'Khung & Nền' hoặc 'Màu & Bộ lọc' để trang trí.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Tự động Zoom mượt theo thao tác Click chuột", isOn: edits.automaticZoom)
                            .font(.caption.weight(.semibold))
                        Toggle("Hiệu ứng vòng sóng khi Click chuột", isOn: edits.clickHighlight)
                            .font(.caption.weight(.semibold))

                        HStack {
                            Text(String(format: "Kích thước con trỏ chuột: %.1fx", edits.wrappedValue.cursorScale))
                                .font(.caption)
                            Spacer()
                        }
                        Slider(value: edits.cursorScale, in: 1.0...2.6)

                        Divider()

                        HStack {
                            Text("Các mốc Phóng to (\(edits.wrappedValue.zooms.count))")
                                .font(.caption.weight(.bold))
                            Spacer()
                            Button {
                                controller.addZoom()
                            } label: {
                                Label("Thêm (\(String(format: "%.1fs", controller.playhead)))", systemImage: "plus.magnifyingglass")
                            }
                            .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 28))
                            .help("Thêm mốc phóng to tại vị trí đầu phát hiện tại")
                        }

                        ForEach(edits.wrappedValue.zooms) { zoom in
                            HStack(spacing: 8) {
                                Image(systemName: zoom.automatic ? "sparkles" : "magnifyingglass.circle.fill")
                                    .foregroundStyle(TransToolsTheme.accent)
                                Text(String(format: "%.1fs–%.1fs · %.1fx", zoom.start, zoom.end, zoom.scale))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                Spacer()
                                Button("Tới") {
                                    controller.seekToSourceTime(zoom.start)
                                }
                                .font(.caption2)
                                .buttonStyle(.link)
                                Button(role: .destructive) {
                                    var updated = edits.wrappedValue
                                    updated.zooms.removeAll { $0.id == zoom.id }
                                    controller.setEdits(updated)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(TransToolsTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }

            inspectorCard(title: "Chèn Chữ tiêu đề / Watermark Thương hiệu", icon: "textformat.alt") {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Nhập tiêu đề, tên kênh hoặc website…", text: edits.overlayText)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        Text("Kiểu nhãn:")
                            .font(.caption.weight(.semibold))
                        Picker("", selection: edits.overlayStyle) {
                            Text("Viên thuốc tối").tag("pill")
                            Text("Kính sáng").tag("glass")
                            Text("Xanh Ngọc").tag("accent")
                            Text("Tối giản").tag("minimal")
                        }
                        .labelsHidden()
                    }

                    HStack {
                        Text("Vị trí hiển thị:")
                            .font(.caption.weight(.semibold))
                        Picker("", selection: edits.overlayPosition) {
                            Text("Dưới giữa").tag("bottom")
                            Text("Trên giữa").tag("top")
                            Text("Góc phải trên").tag("topRight")
                            Text("Góc trái dưới").tag("bottomLeft")
                        }
                        .labelsHidden()
                    }

                    if !edits.wrappedValue.overlayText.isEmpty {
                        Button("Xoá chữ") {
                            edits.wrappedValue.overlayText = ""
                        }
                        .font(.caption)
                        .buttonStyle(.link)
                    }
                }
            }
        }
    }

    // MARK: - Tab 6: Subtitles Inspector

    /// Room for the subtitle lane (and the music lane) below the zoom track.
    private func subtitleTimelineMinimum(_ edits: DemoEdits) -> CGFloat {
        guard !edits.subtitles.isEmpty else { return 0 }
        return (edits.bgmDisplayName?.isEmpty == false) ? 214 : 190
    }

    private func subtitlesInspector(project: DemoProject, edits: Binding<DemoEdits>) -> some View {
        let cues = edits.wrappedValue.subtitles
        let selectedIndex = selectedCueID.flatMap { id in cues.firstIndex { $0.id == id } }
        return VStack(alignment: .leading, spacing: 12) {
            inspectorCard(title: "Tạo phụ đề tự động", icon: "waveform.and.mic") {
                VStack(alignment: .leading, spacing: 10) {
                    languageMenu("Ngôn ngữ nói", selection: $subtitleMaker.sourceLanguage)
                    if subtitleMaker.running {
                        if let progress = subtitleMaker.progress {
                            ProgressView(value: progress).progressViewStyle(.linear)
                        } else {
                            ProgressView().progressViewStyle(.linear)
                        }
                        Button("Dừng") { subtitleMaker.cancel() }
                            .buttonStyle(TransToolsActionButtonStyle(height: 32))
                    } else {
                        Button {
                            subtitleMaker.generate(for: controller)
                        } label: {
                            Label(cues.isEmpty ? "Tạo phụ đề" : "Tạo lại", systemImage: "captions.bubble")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TransToolsActionButtonStyle(prominent: cues.isEmpty, height: 32))
                        .help(cues.isEmpty ? "Nhận dạng toàn bộ lời nói trong video" : "Thay toàn bộ phụ đề hiện có (hoàn tác được bằng ⌘Z)")
                    }
                    if !subtitleMaker.status.isEmpty {
                        Text(subtitleMaker.status)
                            .font(.system(size: 11))
                            .foregroundStyle(StudioPalette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Nhận dạng chạy trên máy bằng engine của Apple.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudioPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !cues.isEmpty {
                inspectorCard(title: "Hiển thị & xuất", icon: "textformat") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Ghi phụ đề vào video MP4", isOn: edits.burnSubtitles)
                            .font(.system(size: 12))
                        Picker("Dòng hiển thị", selection: edits.subtitleLines) {
                            Text("Gốc").tag("original")
                            Text("Bản dịch").tag("translation")
                            Text("Song ngữ").tag("both")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        HStack(spacing: 8) {
                            Image(systemName: "textformat.size.smaller").font(.system(size: 10))
                            Slider(value: edits.subtitleSize, in: 0.7...1.5)
                            Image(systemName: "textformat.size.larger").font(.system(size: 10))
                        }
                        .foregroundStyle(StudioPalette.secondaryText)
                        Button {
                            subtitleMaker.exportSRT(for: controller)
                        } label: {
                            Label("Xuất file SRT", systemImage: "doc.text").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TransToolsActionButtonStyle(height: 32))
                        .help("Mốc thời gian theo video đã cắt và đổi tốc độ")
                    }
                }
            }

            inspectorCard(title: cues.isEmpty ? "Dòng phụ đề" : "Dòng phụ đề (\(cues.count))", icon: "list.bullet.rectangle") {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        addCue(edits: edits, duration: project.duration)
                    } label: {
                        Label("Thêm dòng tại đây", systemImage: "plus").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))
                    .help("Thêm dòng phụ đề mới tại vị trí đầu phát hiện tại")

                    if let index = selectedIndex {
                        cueEditor(index: index, edits: edits)
                    } else if !cues.isEmpty {
                        Text("Bấm một dòng trên timeline hoặc trong danh sách để sửa chữ và thời gian.")
                            .font(.system(size: 11))
                            .foregroundStyle(StudioPalette.secondaryText)
                    }

                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(cues) { cue in
                            Button {
                                selectedCueID = cue.id
                                controller.seekToSourceTime(cue.start + 0.01)
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(formatTimecode(cue.start))
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundStyle(StudioPalette.secondaryText)
                                    Text(cue.display(edits.wrappedValue.subtitleLines).replacingOccurrences(of: "\n", with: " · "))
                                        .font(.system(size: 11.5))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .background(cue.id == selectedCueID ? StudioPalette.subtitle.opacity(0.22) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func languageMenu(_ title: String, selection: Binding<DemoSubtitleTranscriber.SubtitleSpeechLanguage>) -> some View {
        HStack {
            Text(title).font(.system(size: 12))
            Spacer()
            Menu {
                ForEach(DemoSubtitleTranscriber.SubtitleSpeechLanguage.allCases) { language in
                    Button("\(language.flag) \(language.displayName)") { selection.wrappedValue = language }
                }
            } label: {
                Text("\(selection.wrappedValue.flag) \(selection.wrappedValue.displayName)")
            }
            .menuStyle(TransToolsDropdownMenuStyle())
            .fixedSize()
        }
    }

    private func cueEditor(index: Int, edits: Binding<DemoEdits>) -> some View {
        let cue = edits.wrappedValue.subtitles[index]
        let cues = edits.wrappedValue.subtitles
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Button { selectCue(at: index - 1, in: cues) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(StudioIconButtonStyle())
                    .disabled(index == 0)
                    .help("Dòng trước")
                Text("\(formatTimecode(cue.start)) → \(formatTimecode(cue.end))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .frame(maxWidth: .infinity)
                Button { selectCue(at: index + 1, in: cues) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(StudioIconButtonStyle())
                    .disabled(index + 1 >= cues.count)
                    .help("Dòng sau")
            }
            HStack(spacing: 6) {
                Button {
                    edits.wrappedValue.subtitles[index].start = min(controller.playhead, cue.end - 0.2)
                } label: { Label("Đầu", systemImage: "arrow.right.to.line") }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))
                    .help("Đặt điểm bắt đầu tại đầu phát")
                Button {
                    edits.wrappedValue.subtitles[index].end = max(controller.playhead, cue.start + 0.2)
                } label: { Label("Cuối", systemImage: "arrow.left.to.line") }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))
                    .help("Đặt điểm kết thúc tại đầu phát")
                Spacer(minLength: 0)
                Button(role: .destructive) {
                    edits.wrappedValue.subtitles.remove(at: index)
                    selectedCueID = nil
                } label: { Image(systemName: "trash") }
                    .buttonStyle(StudioIconButtonStyle())
                    .help("Xoá dòng này")
            }
            TextField("Lời thoại", text: Binding(
                get: { edits.wrappedValue.subtitles.indices.contains(index) ? edits.wrappedValue.subtitles[index].text : "" },
                set: { value in if edits.wrappedValue.subtitles.indices.contains(index) { edits.wrappedValue.subtitles[index].text = value } }
            ), axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .lineLimit(1...4)
            TextField("Bản dịch (tuỳ chọn)", text: Binding(
                get: { edits.wrappedValue.subtitles.indices.contains(index) ? edits.wrappedValue.subtitles[index].translation : "" },
                set: { value in if edits.wrappedValue.subtitles.indices.contains(index) { edits.wrappedValue.subtitles[index].translation = value } }
            ), axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .lineLimit(1...4)
        }
        .padding(10)
        .background(StudioPalette.subtitle.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func selectCue(at index: Int, in cues: [DemoSubtitleCue]) {
        guard cues.indices.contains(index) else { return }
        selectedCueID = cues[index].id
        controller.seekToSourceTime(cues[index].start + 0.01)
    }

    private func addCue(edits: Binding<DemoEdits>, duration: Double) {
        let start = min(max(0, controller.playhead), max(0, duration - 0.5))
        let next = edits.wrappedValue.subtitles.first { $0.start > start + 0.05 }?.start ?? duration
        let cue = DemoSubtitleCue(start: start, end: min(next - 0.05, start + 2.5) > start + 0.2 ? min(next - 0.05, start + 2.5) : start + 0.5,
                                  text: "Phụ đề mới")
        edits.wrappedValue.subtitles.append(cue)
        selectedCueID = cue.id
    }

    private func inspectorCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(TransToolsTheme.accent)
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(StudioPalette.text)
                    .lineLimit(1)
            }
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(StudioPalette.hairline, lineWidth: 1)
        )
    }

    private func formatTimecode(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00.0" }
        let mins = Int(seconds) / 60
        let secs = seconds - Double(mins * 60)
        return String(format: "%02d:%04.1f", mins, secs)
    }
}

// MARK: - Interactive Crop Overlay on Video Preview

struct DemoInteractiveCropOverlay: View {
    @Binding var crop: DemoCropRect
    /// Pixel size of the source video; the player shows it aspect-fit, so the crop
    /// frame is mapped onto that fitted rect rather than the whole view.
    var sourceSize: CGSize
    @State private var dragStartCrop: DemoCropRect?

    enum Corner { case topLeft, topRight, bottomLeft, bottomRight }

    var body: some View {
        GeometryReader { geo in
            let video = Self.fittedRect(source: sourceSize, in: CGRect(origin: .zero, size: geo.size))
            let c = crop.clamped()
            let rect = CGRect(
                x: video.minX + c.x * video.width,
                y: video.minY + c.y * video.height,
                width: c.width * video.width,
                height: c.height * video.height
            )

            ZStack(alignment: .topLeading) {
                Path { path in
                    path.addRect(video)
                    path.addRect(rect)
                }
                .fill(Color.black.opacity(0.48), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)

                // Rule-of-thirds guides help framing.
                Path { path in
                    for i in 1...2 {
                        let x = rect.minX + rect.width * CGFloat(i) / 3
                        let y = rect.minY + rect.height * CGFloat(i) / 3
                        path.move(to: CGPoint(x: x, y: rect.minY)); path.addLine(to: CGPoint(x: x, y: rect.maxY))
                        path.move(to: CGPoint(x: rect.minX, y: y)); path.addLine(to: CGPoint(x: rect.maxX, y: y))
                    }
                }
                .stroke(Color.white.opacity(0.35), lineWidth: 0.8)
                .allowsHitTesting(false)

                Rectangle()
                    .fill(Color.white.opacity(0.001))
                    .overlay(Rectangle().strokeBorder(Color.white, lineWidth: 2))
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                let base = startCrop()
                                crop = DemoCropRect(
                                    x: base.x + value.translation.width / video.width,
                                    y: base.y + value.translation.height / video.height,
                                    width: base.width,
                                    height: base.height
                                ).clamped()
                            }
                            .onEnded { _ in dragStartCrop = nil }
                    )

                cropCornerHandle(at: CGPoint(x: rect.minX, y: rect.minY), corner: .topLeft, video: video)
                cropCornerHandle(at: CGPoint(x: rect.maxX, y: rect.minY), corner: .topRight, video: video)
                cropCornerHandle(at: CGPoint(x: rect.minX, y: rect.maxY), corner: .bottomLeft, video: video)
                cropCornerHandle(at: CGPoint(x: rect.maxX, y: rect.maxY), corner: .bottomRight, video: video)
            }
        }
    }

    static func fittedRect(source: CGSize, in bounds: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0, bounds.width > 0, bounds.height > 0 else { return bounds }
        let scale = min(bounds.width / source.width, bounds.height / source.height)
        let size = CGSize(width: source.width * scale, height: source.height * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// Moves one corner while the opposite corner stays put. The edges are capped at
    /// the frame and at the minimum size, so a handle never pushes the whole box.
    static func resized(_ base: DemoCropRect, corner: Corner, dx: Double, dy: Double, minimum: Double = 0.15) -> DemoCropRect {
        var minX = base.x, minY = base.y, maxX = base.x + base.width, maxY = base.y + base.height
        switch corner {
        case .topLeft: minX = min(maxX - minimum, max(0, minX + dx)); minY = min(maxY - minimum, max(0, minY + dy))
        case .topRight: maxX = max(minX + minimum, min(1, maxX + dx)); minY = min(maxY - minimum, max(0, minY + dy))
        case .bottomLeft: minX = min(maxX - minimum, max(0, minX + dx)); maxY = max(minY + minimum, min(1, maxY + dy))
        case .bottomRight: maxX = max(minX + minimum, min(1, maxX + dx)); maxY = max(minY + minimum, min(1, maxY + dy))
        }
        return DemoCropRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func startCrop() -> DemoCropRect {
        if let dragStartCrop { return dragStartCrop }
        let base = crop.clamped()
        dragStartCrop = base
        return base
    }

    private func cropCornerHandle(at point: CGPoint, corner: Corner, video: CGRect) -> some View {
        Circle()
            .fill(TransToolsTheme.accent)
            .frame(width: 16, height: 16)
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
            .shadow(radius: 3)
            .contentShape(Circle().inset(by: -6))
            .position(point)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        crop = Self.resized(
                            startCrop(), corner: corner,
                            dx: value.translation.width / max(1, video.width),
                            dy: value.translation.height / max(1, video.height)
                        )
                    }
                    .onEnded { _ in dragStartCrop = nil }
            )
    }
}

// MARK: - Floating Recording Control Pill

typealias DemoRecordingBar = DemoRecordingBarView

struct DemoRecordingBarView: View {
    @ObservedObject var controller: DemoRecordingController

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(controller.phase == .paused ? Color.orange : Color.red)
                    .frame(width: 10, height: 10)
                Text(String(format: "%02d:%02d", Int(controller.elapsed) / 60, Int(controller.elapsed) % 60))
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.red.opacity(0.12), in: Capsule())

            if let title = controller.project?.title, !title.isEmpty {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .frame(maxWidth: 130, alignment: .leading)
            }

            Spacer(minLength: 4)

            Button {
                controller.togglePause()
            } label: {
                Label(
                    controller.phase == .paused ? "Tiếp tục" : "Tạm dừng",
                    systemImage: controller.phase == .paused ? "play.fill" : "pause.fill"
                )
                .font(.caption.weight(.semibold))
            }
            .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 32))
            .disabled(![.recording, .paused].contains(controller.phase))

            Button {
                Task { await controller.finish() }
            } label: {
                Label("Dừng & Sửa", systemImage: "stop.fill")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 32))
            .disabled(![.recording, .paused].contains(controller.phase))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.20), radius: 12, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(TransToolsTheme.accent.opacity(0.45), lineWidth: 1.2)
        )
        .tint(TransToolsTheme.accent)
    }
}

// MARK: - Compact Video Recorder Launcher (Beside Chip Chip)

struct MiniVideoRecorderView: View {
    @ObservedObject var controller = DemoRecordingController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Picker("", selection: $controller.sourceKind) {
                    Text("Cửa sổ").tag("window")
                    Text("Màn hình").tag("display")
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .labelsHidden()
                .onChange(of: controller.sourceKind) { _, _ in
                    controller.selectedSource = ""
                }

                Button {
                    Task { await controller.refreshSources() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 28))
                .help("Làm mới danh sách cửa sổ/màn hình")

                Button {
                    controller.show()
                } label: {
                    Label("Studio Pro", systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 28))
                .help("Mở trình biên tập Video Studio đầy đủ")
            }

            HStack(spacing: 6) {
                Image(systemName: "tag.fill")
                    .font(.caption)
                    .foregroundStyle(TransToolsTheme.accent)
                TextField("Đặt tên Video trước khi quay (tuỳ chọn)…", text: $controller.customRecordingTitle)
                    .textFieldStyle(.plain)
                    .font(.caption)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))

            Picker("Nguồn", selection: $controller.selectedSource) {
                Text("Chọn cửa sổ hoặc màn hình…").tag("")
                ForEach(controller.sources.filter { $0.id.hasPrefix(controller.sourceKind) }) {
                    Text($0.title).tag($0.id)
                }
            }
            .labelsHidden()
            .frame(height: 32)

            HStack(spacing: 12) {
                Toggle("Âm thanh máy", isOn: $controller.systemAudio)
                    .font(.caption)
                Toggle("Microphone", isOn: $controller.microphone)
                    .font(.caption)
                Spacer()
            }

            HStack(spacing: 8) {
                if [.recording, .paused].contains(controller.phase) {
                    Button {
                        Task { await controller.finish() }
                    } label: {
                        Label("Dừng (\(Int(controller.elapsed))s) & Sửa", systemImage: "stop.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 34))
                } else {
                    Button {
                        controller.start()
                    } label: {
                        Label("Bắt đầu quay", systemImage: "record.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 34))
                    .disabled(controller.selected == nil || controller.busy)

                    Button {
                        controller.importExternalVideo()
                    } label: {
                        Label("Nhập Video…", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 34))
                }
            }

            if !controller.projects.isEmpty {
                Divider()
                Text("Dự án gần đây (bấm để Crop / Cut / Chỉnh màu / Lồng nhạc):")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(controller.projects.prefix(4)) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Text("\(Int(max(1, item.duration)))s · \(item.width)×\(item.height)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    controller.open(item)
                                } label: {
                                    Label("Sửa Studio", systemImage: "scissors")
                                        .font(.caption2.weight(.semibold))
                                }
                                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 26))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color(nsColor: .textBackgroundColor).opacity(0.8), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }
        }
        .task {
            controller.projects = controller.store.projects()
            if controller.sources.isEmpty {
                await controller.refreshSources()
            }
        }
    }
}

private struct DemoPlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        // The editor's own transport bar replaces AVKit's floating controls.
        let view = AVPlayerView(); view.player = player; view.controlsStyle = .none
        view.allowsVideoFrameAnalysis = false; return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) { if view.player !== player { view.player = player } }
    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) { view.player = nil }
}
