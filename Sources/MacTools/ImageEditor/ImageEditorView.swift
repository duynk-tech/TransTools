import SharedCore
import AppKit
import SwiftUI

enum ImageEditorTool: Hashable {
    case select
    case crop
    case erase
    case draw(AnnotationTool)
}

/// Screenshot editor: annotations are objects you can select, move, resize and restyle.
/// Edits are saved back to the library item as they happen.
struct ImageEditorView: View {
    /// The untouched capture (point size); everything else is derived from it.
    let image: NSImage
    let item: ScreenshotItem?
    var onClose: (() -> Void)?
    /// Shown inside the Ảnh page (with a back button) rather than in its own window.
    var embedded = false
    private let original: CGImage?
    /// Downscaled original the live preview renders from; exports use `original`.
    private let preview: CGImage?

    @State private var annotations: [AnnotationElement]
    @State private var look: ImageLook
    /// The capture rotated/flipped and colour graded: what annotations sit on.
    @State private var base: NSImage
    @State private var history = EditHistory<ScreenshotEdits>()
    @State private var inspectorTab: InspectorTab = .annotate
    @State private var cropDraft: CGRect = .zero
    @State private var cropRatio = "free"
    @State private var cropDrag: CropDrag?
    @State private var selection: Set<UUID> = []
    @State private var tool: ImageEditorTool = .draw(.arrow)

    // Style for new objects (and the last one applied in the inspector).
    @State private var colorHex = "#EF4444"
    @State private var lineWidth: CGFloat = 4.5
    @State private var fontSize: CGFloat = 22
    @State private var textBackground = true

    @State private var zoom: CGFloat?
    @State private var drag: DragState = .idle
    /// Annotations when a move or resize started, recorded for undo only if they changed.
    @State private var dragBefore: [AnnotationElement] = []
    @State private var textEdit: TextEdit?
    @State private var clipboard: [AnnotationElement] = []
    @State private var title: String
    @State private var saveTask: Task<Void, Never>?
    @State private var saving = false
    @State private var toast: String?
    @State private var exportFormat = ScreenshotPreferences.format
    // Photo studio
    /// Identifies this image's cached Vision masks (the library item's id when there is one).
    @State private var maskKey: String
    @State private var rendering = false
    @State private var renderPending = false
    @State private var histogram: HistogramData?
    @State private var maskOverlay: NSImage?
    @State private var showMaskOverlay = true
    @State private var comparing = false
    @State private var detectingMasks: Set<String> = []
    @State private var subjectFound: Bool?
    @State private var selectedMask: UUID?
    @State private var brush = BrushSettings()
    @State private var refiningCutout = false
    @State private var brushHover: CGPoint?
    /// Edits when a paint or mask drag started, recorded for undo when it ends.
    @State private var paintBefore: ScreenshotEdits?
    @State private var beforeImage: NSImage?
    @State private var presetThumbnails: [String: NSImage] = [:]
    @State private var userPresets = UserPresetStore.load()
    /// Scene, faces, sky and tone found in the photo (nil until the analysis finishes).
    @State private var insights: PhotoInsights?
    @AppStorage(StudioCanvasBackdrop.storageKey) private var backdropRaw = StudioCanvasBackdrop.auto.rawValue
    @Environment(\.colorScheme) private var colorScheme
    private var backdrop: StudioCanvasBackdrop { StudioCanvasBackdrop(rawValue: backdropRaw) ?? .auto }
    @State private var analyzing = false
    @State private var planning = false
    // Object eraser
    @State private var eraseMode: EraseMode = .object
    @State private var eraseBrushSize = 0.03
    /// Brush or lasso points being drawn (oriented image points).
    @State private var eraseStroke: [CGPoint] = []
    @State private var pendingErase: PendingErase?
    @State private var erasing = false
    /// Passers-by and stray objects found in the photo (nil until looked for).
    @State private var distractions: [Distraction]?
    @State private var findingDistractions = false
    @State private var hoveredDistraction: Int?
    @FocusState private var canvasFocused: Bool
    @FocusState private var textFocused: Bool

    private enum DragState {
        case idle
        case drawing(start: CGPoint, current: CGPoint, points: [CGPoint])
        case moving(originals: [AnnotationElement], start: CGPoint)
        case resizing(original: AnnotationElement, handle: AnnotationHandle)
        case marquee(start: CGPoint, current: CGPoint, base: Set<UUID>)
        case tap(CGPoint)
    }

    private struct TextEdit {
        var id: UUID?
        var position: CGPoint
        var draft: String
    }

    private enum InspectorTab: String, CaseIterable {
        case annotate = "Chú thích", adjust = "Điều chỉnh", masks = "Vùng", cutout = "Xoá phông", erase = "Xoá", frame = "Khung"

        var icon: String {
            switch self {
            case .annotate: return "pencil.tip.crop.circle"
            case .adjust: return "slider.horizontal.3"
            case .masks: return "circle.lefthalf.filled"
            case .cutout: return "person.crop.rectangle"
            case .erase: return "eraser"
            case .frame: return "square.on.square"
            }
        }
    }

    /// What a drag on the canvas paints or places instead of annotating.
    private enum PaintTarget: Equatable {
        case brush(UUID), linear(UUID), radial(UUID), cutout
    }

    private struct CropDrag {
        var start: CGPoint
        var original: CGRect
        /// Box handle being dragged; nil moves the whole crop.
        var handle: Int?
    }

    init(image: NSImage, item: ScreenshotItem?, embedded: Bool = false, onClose: (() -> Void)? = nil) {
        self.image = image
        self.item = item
        self.embedded = embedded
        self.onClose = onClose
        let original = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let look = item?.edits.look ?? ImageLook()
        let preview = original.map { ImageRenderPipeline.downscaled($0, maxSide: 2400) }
        let maskKey = item?.id.uuidString ?? UUID().uuidString
        self.original = original
        self.preview = preview
        _annotations = State(initialValue: item?.edits.annotations ?? [])
        _look = State(initialValue: look)
        _maskKey = State(initialValue: maskKey)
        _base = State(initialValue: preview.map {
            ImageRenderPipeline.base(original: $0, pointSize: image.size, look: look, maskKey: maskKey, computeMasks: false)
        } ?? image)
        _title = State(initialValue: item?.title ?? "Ảnh chụp")
    }

    private var edits: ScreenshotEdits { ScreenshotEdits(annotations: annotations, look: look) }
    private var pixelsPerPoint: CGFloat { CGFloat(original?.width ?? Int(image.size.width)) / max(image.size.width, 1) }
    private var fullRect: CGRect { CGRect(origin: .zero, size: base.size) }
    /// Part of the oriented image shown: everything while cropping, otherwise the crop.
    private var visibleRect: CGRect { tool == .crop ? fullRect : (look.crop?.intersection(fullRect) ?? fullRect) }

    /// Rotation, flips and colour change the pixels annotations sit on.
    private static func sameBase(_ a: ImageLook, _ b: ImageLook) -> Bool {
        a.orientation == b.orientation && a.filter == b.filter && a.brightness == b.brightness && a.contrast == b.contrast
            && a.saturation == b.saturation && a.temperature == b.temperature && a.sharpness == b.sharpness
            && a.photo == b.photo
    }

    /// Re-renders the preview off the main thread; changes made meanwhile render once it finishes.
    private func refreshBase() {
        guard let preview else { return }
        prepareMasks()
        if rendering { renderPending = true; return }
        rendering = true
        let look = look, size = image.size, key = maskKey
        let overlay = overlayMask
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) { () -> PreviewRender in
                let rendered = ImageRenderPipeline.base(original: preview, pointSize: size, look: look, maskKey: key, computeMasks: false)
                let stats = rendered.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(HistogramData.compute)
                let layer = overlay.flatMap { ImageRenderPipeline.maskOverlay($0, original: preview, pointSize: size, look: look, maskKey: key) }
                return PreviewRender(base: rendered, histogram: stats, overlay: layer)
            }.value
            base = result.base
            histogram = result.histogram
            maskOverlay = result.overlay
            rendering = false
            if renderPending {
                renderPending = false
                refreshBase()
            }
        }
    }

    /// Starts Vision on masks the edits need but the cache lacks; the preview refreshes when they are ready.
    private func prepareMasks() {
        guard let preview else { return }
        let photo = look.photo.effective
        let key = "\(maskKey)-\(look.orientation)"
        var kinds: [SmartMaskCache.Kind] = []
        if photo.needsSubjectMask { kinds.append(.subject) }
        if photo.needsPersonMask { kinds.append(.person) }
        if photo.needsSkyMask { kinds.append(.sky) }
        if photo.needsFaceMask { kinds.append(.faces) }
        if photo.needsDarkAreasMask { kinds.append(.darkAreas) }
        for kind in kinds where SmartMaskCache.shared.mask(kind, key: key) == nil && !detectingMasks.contains(kind.rawValue) {
            if SmartMaskCache.shared.isMissing(kind, key: key) {
                if kind == .subject { subjectFound = false }
                continue
            }
            detectingMasks.insert(kind.rawValue)
            let oriented = ImageRenderPipeline.oriented(preview, look: look)
            SmartMaskCache.shared.prepare(kind, key: key, image: oriented) { found in
                detectingMasks.remove(kind.rawValue)
                if kind == .subject { subjectFound = found }
                if found { refreshBase() }
            }
        }
    }

    /// The mask shown in red while it is edited.
    private var overlayMask: LocalAdjustment? {
        guard inspectorTab == .masks, showMaskOverlay, let id = selectedMask else { return nil }
        return look.photo.masks.first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            StudioHairline()
            HStack(spacing: 0) {
                toolDock
                Rectangle().fill(StudioPalette.hairline).frame(width: 1)
                canvasArea
                Rectangle().fill(StudioPalette.hairline).frame(width: 1)
                inspector.frame(width: 284)
            }
        }
        .frame(minWidth: embedded ? 640 : 880, minHeight: 440)
        .background(StudioPalette.background)
        .background(shortcutButtons)
        // Always dark, like professional photo editors.
        .environment(\.colorScheme, .dark)
        .onChange(of: annotations) { _, _ in scheduleSave() }
        .onChange(of: selection) { _, value in if !value.isEmpty { inspectorTab = .annotate } }
        .onChange(of: inspectorTab) { old, new in
            refreshBase()
            if new == .erase {
                if tool != .erase { switchTool(.erase) }
                if distractions == nil { findDistractions() }
            } else if old == .erase {
                if tool == .erase { tool = .select }
                pendingErase = nil
                eraseStroke = []
            }
        }
        .onChange(of: look.orientation) { _, _ in analyzePhoto() }
        .onChange(of: selectedMask) { _, _ in refreshBase() }
        .onChange(of: showMaskOverlay) { _, _ in refreshBase() }
        .onChange(of: look) { old, new in
            if !Self.sameBase(old, new) { refreshBase() }
            scheduleSave()
        }
        .onAppear {
            canvasFocused = true
            prepareMasks()
            refreshBase()
            makePresetThumbnails()
            analyzePhoto()
            if embedded { StudioChrome.shared.immersiveTabs.insert(10) }
        }
        .onDisappear {
            saveNow()
            if embedded { StudioChrome.shared.immersiveTabs.remove(10) }
        }
    }

    private var selectedItems: [AnnotationElement] { annotations.filter { selection.contains($0.id) } }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            if embedded {
                Button {
                    commitTextEdit()
                    saveNow()
                    onClose?()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(StudioIconButtonStyle())
                .help("Lưu và quay về thư viện Ảnh (Esc)")
            }
            TextField("Tên ảnh", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(StudioPalette.text)
                .frame(maxWidth: 260)
                .onSubmit { if let id = item?.id { ScreenshotLibrary.shared.rename(id, to: title) } }
                .help("Đổi tên ảnh")
            chip(item == nil ? "Chưa lưu" : (saving ? "Đang lưu…" : "Đã lưu"))
            let output = ImageRenderPipeline.outputPixelSize(pointSize: image.size, pixelsPerPoint: pixelsPerPoint, look: look)
            chip("\(Int(output.width)) × \(Int(output.height)) px")

            Spacer(minLength: 12)

            Button { setComparing(!comparing) } label: { Image(systemName: comparing ? "rectangle.lefthalf.inset.filled" : "rectangle.split.2x1") }
                .buttonStyle(StudioIconButtonStyle())
                .help(comparing ? "Đang xem ảnh gốc, bấm để quay lại" : "So sánh trước/sau (giữ phím \\)")
                .disabled(look.photo.isDefault && !look.hasColor)

            Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(StudioIconButtonStyle())
                .disabled(!history.canUndo)
                .keyboardShortcut("z", modifiers: .command)
                .help("Hoàn tác (⌘Z)")
            Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .buttonStyle(StudioIconButtonStyle())
                .disabled(!history.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .help("Làm lại (⇧⌘Z)")

            Rectangle().fill(StudioPalette.hairline).frame(width: 1, height: 18)

            Menu {
                Button("Vừa khung (⌘0)") { zoom = nil }
                Divider()
                ForEach([0.5, 1.0, 2.0], id: \.self) { value in
                    Button("\(Int(value * 100))%") { zoom = value }
                }
            } label: {
                Text(zoom.map { "\(Int($0 * 100))%" } ?? "Vừa khung")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(StudioPalette.text)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Thu phóng (⌘0 vừa khung, ⌘1 100%, ⌘+ / ⌘−)")

            StudioBackdropMenu()

            Rectangle().fill(StudioPalette.hairline).frame(width: 1, height: 18)

            Button { copyTextWithOCR() } label: { Image(systemName: "text.viewfinder") }
                .buttonStyle(StudioIconButtonStyle())
                .help("Nhận diện & sao chép chữ trong ảnh (OCR)")
            Button { pinToScreen() } label: { Image(systemName: "pin") }
                .buttonStyle(StudioIconButtonStyle())
                .help("Ghim ảnh nổi trên màn hình")
            Rectangle().fill(StudioPalette.hairline).frame(width: 1, height: 18)

            dragHandle
            Button {
                sendToReelStudio()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Đưa vào Reel")
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            .buttonStyle(StudioToolbarButtonStyle())
            .help("Đưa ảnh đã chỉnh sửa (màu sắc, xoá vật thể, khung) sang Reel Studio để dựng video")
            exportMenu
            Button { copyImage() } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(StudioToolbarButtonStyle(prominent: true))
            .accessibilityLabel("Sao chép")
            .help("Sao chép ảnh đã chỉnh vào Clipboard (⌘C)")
        }
        .padding(.horizontal, 12)
        // Embedded, the sidebar is hidden: leave room for the window buttons.
        .padding(.leading, embedded ? 68 : 0)
        .frame(height: 44)
        .background { WindowDragGestureView() }
        .background(StudioPalette.panel)
    }

    /// Drag this onto Finder, Mail, Slack… to drop the edited image as a file.
    private var dragHandle: some View {
        Image(systemName: "hand.draw")
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(StudioPalette.text)
            .frame(width: 30, height: 28)
            .background(StudioPalette.fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
            .onDrag { dragProvider() }
            .help("Kéo ảnh đã chỉnh thả vào Finder hoặc app khác (\(exportFormat.title))")
    }

    private var exportMenu: some View {
        Menu {
            Button("Lưu ra… (⌘S)") { saveAs() }
            Button("Lưu nhanh vào \(ScreenshotPreferences.exportFolder.lastPathComponent) (⌘E)") { quickSave() }
            Divider()
            Picker("Định dạng", selection: Binding(get: { exportFormat }, set: { ScreenshotPreferences.format = $0; exportFormat = $0 })) {
                ForEach(ScreenshotFormat.allCases) { Text("\($0.title) · \($0.hint)").tag($0) }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Chia sẻ…") { share() }
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(StudioPalette.text)
                .frame(width: 30, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Xuất")
        .help("Xuất: lưu ra file (⌘S), lưu nhanh (⌘E), chọn định dạng hoặc chia sẻ")
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(StudioPalette.secondaryText)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(StudioPalette.fill, in: Capsule())
    }

    // MARK: - Tool dock

    private var toolDock: some View {
        let groups: [[AnnotationTool]] = [[.arrow, .line, .rectangle, .oval], [.text, .stepCounter], [.pen, .highlighter],
                                          [.mosaic, .blur, .spotlight, .magnifier]]
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 3) {
                dockButton(.select, icon: "cursorarrow", help: "Chọn, kéo, đổi kích thước (V)")
                dockButton(.crop, icon: "crop", help: "Cắt, xoay, lật (C)")
                dockButton(.erase, icon: "eraser", help: "Xoá vật thể (E)")
                ForEach(groups.indices, id: \.self) { index in
                    Rectangle().fill(StudioPalette.hairline).frame(width: 24, height: 1).padding(.vertical, 4)
                    ForEach(groups[index]) { tool in
                        dockButton(.draw(tool), icon: tool.icon, help: "\(tool.tooltip) (\(String(tool.shortcut).uppercased()))")
                    }
                }
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
        }
        .frame(width: 52)
        .background(StudioPalette.panel)
    }

    /// Leaving the crop tool keeps the crop, like closing a crop sheet with Done.
    private func switchTool(_ value: ImageEditorTool) {
        commitTextEdit()
        if value == .crop {
            if tool != .crop { enterCrop() }
        } else {
            if tool == .crop { applyCrop() }
            tool = value
            if case .draw = value { inspectorTab = .annotate }
            if value == .erase { inspectorTab = .erase }
        }
        canvasFocused = true
    }

    private func dockButton(_ value: ImageEditorTool, icon: String, help: String) -> some View {
        let selected = tool == value
        return Button {
            switchTool(value)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? Color.white : StudioPalette.secondaryText)
                .frame(width: 36, height: 32)
                .background(selected ? TransToolsTheme.accent.opacity(0.9) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Canvas

    private var canvasArea: some View {
        GeometryReader { geo in
            let layout = tool == .crop ? ImageFrameLayout(imageSize: base.size, look: ImageLook())
                                       : ImageFrameLayout(imageSize: visibleRect.size, look: look)
            let scale = zoom ?? fitScale(for: layout.canvas, in: geo.size)
            ScrollView([.horizontal, .vertical]) {
                framedCanvas(layout: layout, scale: scale)
                    .frame(width: layout.canvas.width * scale, height: layout.canvas.height * scale)
                    .padding(28)
                    .frame(minWidth: geo.size.width, minHeight: geo.size.height)
            }
            .scrollIndicators(zoom == nil ? .hidden : .automatic)
            .overlay(alignment: .bottom) { toastView }
            .overlay(alignment: .top) { eraseBar }
        }
        .background(backdrop.color(for: colorScheme))
    }

    private func fitScale(for content: CGSize, in area: CGSize) -> CGFloat {
        let width = max(40, area.width - 56), height = max(40, area.height - 56)
        return min(width / max(content.width, 1), height / max(content.height, 1), 1)
    }

    /// The image inside its optional background, padding, rounded corners and window bar,
    /// laid out exactly like the export.
    private func framedCanvas(layout: ImageFrameLayout, scale: CGFloat) -> some View {
        let framed = look.hasFrame && tool != .crop
        let content = layout.chrome.map { $0.union(layout.image) } ?? layout.image
        return ZStack(alignment: .topLeading) {
            if framed { frameBackground }
            VStack(spacing: 0) {
                if framed, let chrome = layout.chrome { chromeBar(width: chrome.width * scale, height: chrome.height * scale, scale: scale) }
                imageCanvas(scale: scale)
            }
            .clipShape(RoundedRectangle(cornerRadius: framed ? CGFloat(look.cornerRadius) * scale : 0, style: .continuous))
            .shadow(color: Color.black.opacity(framed ? look.shadow : 0.5), radius: framed ? 20 * scale : 16, y: framed ? 14 * scale : 6)
            .offset(x: content.minX * scale, y: content.minY * scale)
        }
    }

    @ViewBuilder
    private var frameBackground: some View {
        switch look.background {
        case "white": Color(red: 0.97, green: 0.98, blue: 0.97)
        case "black": Color(red: 0.06, green: 0.07, blue: 0.08)
        case "none": Color.clear
        default:
            let (start, end) = StudioLook.nsColors(look.background)
            LinearGradient(colors: [Color(nsColor: start), Color(nsColor: end)], startPoint: .bottomLeading, endPoint: .topTrailing)
        }
    }

    private func chromeBar(width: CGFloat, height: CGFloat, scale: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Color(red: 0.93, green: 0.93, blue: 0.94)
            HStack(spacing: 8 * scale) {
                Circle().fill(Color(red: 1, green: 0.37, blue: 0.34))
                Circle().fill(Color(red: 1, green: 0.74, blue: 0.18))
                Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25))
            }
            .frame(height: 12 * scale)
            .padding(.leading, 14 * scale)
            .fixedSize()
        }
        .frame(width: width, height: height)
    }

    private func imageCanvas(scale: CGFloat) -> some View {
        let visible = visibleRect
        let full = CGSize(width: base.size.width * scale, height: base.size.height * scale)
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                if showsCheckerboard {
                    CheckerboardView().frame(width: full.width, height: full.height)
                }
                Image(nsImage: comparing ? (beforeImage ?? base) : base)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: full.width, height: full.height)

                if let maskOverlay, !comparing {
                    Image(nsImage: maskOverlay)
                        .resizable()
                        .frame(width: full.width, height: full.height)
                        .allowsHitTesting(false)
                }

                Canvas { context, _ in
                    context.scaleBy(x: scale, y: scale)
                    let shown = displayedAnnotations
                    let surface = base
                    context.withCGContext { cg in
                        AnnotationRenderer.draw(shown, in: cg, baseImage: surface, imageSize: surface.size)
                    }
                }
                .frame(width: full.width, height: full.height)
                .allowsHitTesting(false)

                if tool == .crop {
                    cropOverlay(scale: scale)
                        .frame(width: full.width, height: full.height)
                        .allowsHitTesting(false)
                } else {
                    selectionOverlay(scale: scale)
                        .frame(width: full.width, height: full.height)
                        .allowsHitTesting(false)
                    maskGuides(scale: scale)
                        .frame(width: full.width, height: full.height)
                        .allowsHitTesting(false)
                    if tool == .erase {
                        eraseGuides(scale: scale)
                            .frame(width: full.width, height: full.height)
                            .allowsHitTesting(false)
                    }
                }
            }
            .offset(x: -visible.minX * scale, y: -visible.minY * scale)

            Color.white.opacity(0.001)
                .frame(width: visible.width * scale, height: visible.height * scale)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if tool == .crop {
                                dragCrop(from: imagePoint(value.startLocation, scale), to: imagePoint(value.location, scale), scale: scale)
                                return
                            }
                            if tool == .erase {
                                eraseDrag(from: imagePoint(value.startLocation, scale), to: imagePoint(value.location, scale))
                                return
                            }
                            if let target = paintTarget {
                                paint(target, from: imagePoint(value.startLocation, scale), to: imagePoint(value.location, scale))
                                brushHover = imagePoint(value.location, scale)
                                return
                            }
                            if case .idle = drag { beginDrag(at: imagePoint(value.startLocation, scale), scale: scale) }
                            updateDrag(to: imagePoint(value.location, scale))
                        }
                        .onEnded { value in
                            if tool == .crop { cropDrag = nil; return }
                            if tool == .erase { endEraseDrag(from: imagePoint(value.startLocation, scale), to: imagePoint(value.location, scale)); return }
                            if paintBefore != nil || paintTarget != nil { endPaint(); return }
                            endDrag(at: imagePoint(value.location, scale), scale: scale)
                        }
                )
                .simultaneousGesture(
                    SpatialTapGesture(count: 2).onEnded { value in
                        if tool == .crop { applyCrop() } else if tool != .erase { doubleClick(at: imagePoint(value.location, scale), scale: scale) }
                    }
                )
                .onContinuousHover { phase in updateCursor(phase, scale: scale) }

            if let edit = textEdit {
                textField(edit, scale: scale)
                    .offset(x: -visible.minX * scale, y: -visible.minY * scale)
            }
        }
        .frame(width: visible.width * scale, height: visible.height * scale, alignment: .topLeading)
        .clipped()
        .focusable()
        .focusEffectDisabled()
        .focused($canvasFocused)
        .onKeyPress(phases: [.down, .up]) { press in handleKey(press) }
    }

    /// Location in the visible (cropped) canvas to oriented image points.
    private func imagePoint(_ location: CGPoint, _ scale: CGFloat) -> CGPoint {
        CGPoint(x: location.x / scale + visibleRect.minX, y: location.y / scale + visibleRect.minY)
    }

    private func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), base.size.width), y: min(max(point.y, 0), base.size.height))
    }

    /// Saved objects plus the one being drawn, minus a text being retyped.
    private var displayedAnnotations: [AnnotationElement] {
        var shown = annotations.filter { $0.id != textEdit?.id }
        if let preview = drawingPreview { shown.append(preview) }
        return shown
    }

    private var drawingPreview: AnnotationElement? {
        guard case .drawing(let start, let current, let points) = drag, case .draw(let kind) = tool else { return nil }
        return newElement(kind, from: start, to: current, points: points)
    }

    private func newElement(_ kind: AnnotationTool, from start: CGPoint, to end: CGPoint, points: [CGPoint] = []) -> AnnotationElement {
        var element = AnnotationElement(tool: kind, startPoint: start, endPoint: end, points: kind.isFreehand ? points : [],
                                        colorHex: colorHex, lineWidth: lineWidth)
        if kind == .text {
            element.fontSize = fontSize
            element.textBackground = textBackground
        }
        return element
    }

    private func selectionOverlay(scale: CGFloat) -> some View {
        Canvas { context, _ in
            let accent = TransToolsTheme.accent
            for item in annotations where selection.contains(item.id) && item.id != textEdit?.id {
                let r = item.bounds
                let rect = CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale).insetBy(dx: -3, dy: -3)
                context.stroke(Path(rect), with: .color(accent), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            if selection.count == 1, let item = selectedItems.first, textEdit == nil {
                for handle in item.handles {
                    let center = CGPoint(x: handle.point.x * scale, y: handle.point.y * scale)
                    let square = CGRect(x: center.x - 4.5, y: center.y - 4.5, width: 9, height: 9)
                    context.fill(Path(roundedRect: square, cornerRadius: 2), with: .color(.white))
                    context.stroke(Path(roundedRect: square, cornerRadius: 2), with: .color(accent), lineWidth: 1.5)
                }
            }
            if case .marquee(let start, let current, _) = drag {
                let rect = CGRect(x: min(start.x, current.x) * scale, y: min(start.y, current.y) * scale,
                                  width: abs(current.x - start.x) * scale, height: abs(current.y - start.y) * scale)
                context.fill(Path(rect), with: .color(accent.opacity(0.12)))
                context.stroke(Path(rect), with: .color(accent), lineWidth: 1)
            }
        }
    }

    // MARK: - Pointer

    private func handle(at point: CGPoint, scale: CGFloat) -> (AnnotationElement, AnnotationHandle)? {
        guard selection.count == 1, let item = selectedItems.first else { return nil }
        let reach = 8 / scale
        guard let hit = item.handles.first(where: { hypot($0.point.x - point.x, $0.point.y - point.y) <= reach }) else { return nil }
        return (item, hit.handle)
    }

    private func beginDrag(at point: CGPoint, scale: CGFloat) {
        canvasFocused = true
        commitTextEdit()
        dragBefore = annotations
        let tolerance = 6 / scale
        let shift = NSEvent.modifierFlags.contains(.shift)

        if let (item, handle) = handle(at: point, scale: scale) {
            drag = .resizing(original: item, handle: handle)
            return
        }
        let hit = annotations.topmost(at: point, tolerance: tolerance)
        switch tool {
        case .select:
            if let hit {
                if shift {
                    if selection.contains(hit.id) { selection.remove(hit.id) } else { selection.insert(hit.id) }
                    drag = .tap(point)
                    return
                }
                if !selection.contains(hit.id) { selection = [hit.id] }
                drag = .moving(originals: selectedItems, start: point)
            } else {
                if !shift { selection = [] }
                drag = .marquee(start: point, current: point, base: selection)
            }
        case .crop, .erase:
            break
        case .draw(let kind):
            // With a drawing tool, the selected object can still be dragged; anything else draws.
            if let hit, selection.contains(hit.id) {
                drag = .moving(originals: selectedItems, start: point)
                return
            }
            selection = []
            if kind == .text || kind == .stepCounter {
                drag = .tap(point)
            } else {
                let start = clamped(point)
                drag = .drawing(start: start, current: start, points: [start])
            }
        }
    }

    private func updateDrag(to point: CGPoint) {
        let shift = NSEvent.modifierFlags.contains(.shift)
        switch drag {
        case .drawing(let start, _, var points):
            guard case .draw(let kind) = tool else { return }
            var current = clamped(point)
            if shift && kind.isLinear { current = clamped(AnnotationElement.snapped(current, from: start)) }
            if shift && kind.isBoxShaped { current = clamped(AnnotationElement.squared(current, from: start)) }
            if kind.isFreehand { points.append(current) }
            drag = .drawing(start: start, current: current, points: points)
        case .moving(let originals, let start):
            var dx = point.x - start.x, dy = point.y - start.y
            if shift { if abs(dx) > abs(dy) { dy = 0 } else { dx = 0 } }
            let moved = Dictionary(uniqueKeysWithValues: originals.map { ($0.id, $0.translated(by: CGVector(dx: dx, dy: dy))) })
            annotations = annotations.map { moved[$0.id] ?? $0 }
        case .resizing(let original, let handle):
            let resized = original.resized(handle, to: point, constrain: shift)
            annotations = annotations.map { $0.id == original.id ? resized : $0 }
        case .marquee(let start, _, let base):
            let rect = CGRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x), height: abs(point.y - start.y))
            selection = base.union(annotations.filter { $0.bounds.intersects(rect) }.map(\.id))
            drag = .marquee(start: start, current: point, base: base)
        case .tap, .idle:
            break
        }
    }

    private func endDrag(at point: CGPoint, scale: CGFloat) {
        defer { drag = .idle }
        switch drag {
        case .drawing(let start, let current, let points):
            guard case .draw(let kind) = tool else { return }
            if kind.isFreehand {
                guard points.count > 1 else { return }
            } else {
                guard hypot(current.x - start.x, current.y - start.y) >= 4 / scale else { return }
            }
            let element = newElement(kind, from: start, to: current, points: points)
            commit { $0.append(element) }
            selection = [element.id]
        case .tap(let at):
            guard case .draw(let kind) = tool else { return }
            if kind == .stepCounter {
                var element = newElement(.stepCounter, from: at, to: at)
                element.stepNumber = annotations.nextStepNumber
                commit { $0.append(element) }
                selection = [element.id]
            } else if kind == .text {
                startTextEdit(TextEdit(id: nil, position: at, draft: ""))
            }
        case .moving, .resizing:
            if annotations != dragBefore { history.record(ScreenshotEdits(annotations: dragBefore, look: look)) }
        case .marquee, .idle:
            break
        }
    }

    private func doubleClick(at point: CGPoint, scale: CGFloat) {
        guard let hit = annotations.topmost(at: point, tolerance: 6 / scale), hit.tool == .text else { return }
        selection = [hit.id]
        startTextEdit(TextEdit(id: hit.id, position: hit.startPoint, draft: hit.text))
    }

    private func updateCursor(_ phase: HoverPhase, scale: CGFloat) {
        guard case .active(let location) = phase else {
            NSCursor.arrow.set()
            brushHover = nil
            return
        }
        let point = imagePoint(location, scale)
        if tool == .erase {
            NSCursor.crosshair.set()
            brushHover = eraseMode == .brush ? point : nil
            return
        }
        if let target = paintTarget {
            NSCursor.crosshair.set()
            if case .brush = target { brushHover = point } else if target == .cutout { brushHover = point } else { brushHover = nil }
            return
        }
        brushHover = nil
        if handle(at: point, scale: scale) != nil {
            NSCursor.crosshair.set()
        } else if let hit = annotations.topmost(at: point, tolerance: 6 / scale),
                  tool == .select || selection.contains(hit.id) {
            NSCursor.openHand.set()
        } else if case .draw(let kind) = tool {
            (kind == .text ? NSCursor.iBeam : NSCursor.crosshair).set()
        } else {
            NSCursor.arrow.set()
        }
    }

    // MARK: - Text

    private func startTextEdit(_ edit: TextEdit) {
        textEdit = edit
        DispatchQueue.main.async { textFocused = true }
    }

    private func textField(_ edit: TextEdit, scale: CGFloat) -> some View {
        let existing = edit.id.flatMap { id in annotations.first { $0.id == id } }
        let size = (existing?.resolvedFontSize ?? fontSize) * scale
        let color = AnnotationColorPalette.color(from: existing?.colorHex ?? colorHex)
        let background = existing?.textBackground ?? textBackground
        return TextField("Nhập chữ…", text: Binding(
            get: { textEdit?.draft ?? "" },
            set: { textEdit?.draft = $0 }
        ), axis: .vertical)
        .textFieldStyle(.plain)
        .font(.system(size: size, weight: .bold))
        .foregroundStyle(color)
        .frame(minWidth: 140 * max(scale, 0.6), alignment: .leading)
        .fixedSize()
        .padding(.horizontal, 8 * scale)
        .padding(.vertical, 4 * scale)
        .background(background ? Color.white.opacity(0.92) : Color.black.opacity(0.25),
                    in: RoundedRectangle(cornerRadius: 6 * scale, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6 * scale, style: .continuous).strokeBorder(TransToolsTheme.accent, lineWidth: 1.5))
        .offset(x: (edit.position.x - 8) * scale, y: (edit.position.y - 4) * scale)
        .focused($textFocused)
        .onSubmit { commitTextEdit() }
        .onExitCommand { textEdit = nil; canvasFocused = true }
    }

    private func commitTextEdit() {
        guard let edit = textEdit else { return }
        textEdit = nil
        let trimmed = edit.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = edit.id {
            if trimmed.isEmpty {
                commit { $0.removeAll { $0.id == id } }
                selection.remove(id)
            } else if annotations.first(where: { $0.id == id })?.text != trimmed {
                commit { list in
                    if let index = list.firstIndex(where: { $0.id == id }) { list[index].text = trimmed }
                }
            }
        } else if !trimmed.isEmpty {
            var element = newElement(.text, from: edit.position, to: edit.position)
            element.text = trimmed
            commit { $0.append(element) }
            selection = [element.id]
        }
        canvasFocused = true
    }

    // MARK: - Keyboard

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard textEdit == nil, !press.modifiers.contains(.command) else { return .ignored }
        // Hold \ to see the original.
        if press.characters == "\\" {
            setComparing(press.phase != .up)
            return .handled
        }
        guard press.phase != .up else { return .ignored }
        switch press.key {
        case .delete, .deleteForward:
            deleteSelection()
            return .handled
        case .escape:
            if pendingErase != nil { pendingErase = nil; return .handled }
            if tool == .crop { cancelCrop() } else if !selection.isEmpty { selection = [] } else { onClose?() }
            return .handled
        case .leftArrow: nudge(dx: -1, dy: 0, big: press.modifiers.contains(.shift)); return .handled
        case .rightArrow: nudge(dx: 1, dy: 0, big: press.modifiers.contains(.shift)); return .handled
        case .upArrow: nudge(dx: 0, dy: -1, big: press.modifiers.contains(.shift)); return .handled
        case .downArrow: nudge(dx: 0, dy: 1, big: press.modifiers.contains(.shift)); return .handled
        case .return:
            if tool == .crop { applyCrop(); return .handled }
            if pendingErase != nil { confirmErase(); return .handled }
            if selection.count == 1, let item = selectedItems.first, item.tool == .text {
                startTextEdit(TextEdit(id: item.id, position: item.startPoint, draft: item.text))
                return .handled
            }
            return .ignored
        default:
            let key = press.characters.lowercased()
            if key == "v" { switchTool(.select); return .handled }
            if key == "c" { switchTool(.crop); return .handled }
            if key == "e" { switchTool(.erase); return .handled }
            if let match = AnnotationTool.allCases.first(where: { String($0.shortcut) == key }) {
                switchTool(.draw(match))
                return .handled
            }
            return .ignored
        }
    }

    /// ⌘ shortcuts. Disabled while typing so ⌘C/⌘V/⌘A act on the text field.
    private var shortcutButtons: some View {
        Group {
            Button("") { copySelectionOrImage() }.keyboardShortcut("c", modifiers: .command)
            Button("") { paste() }.keyboardShortcut("v", modifiers: .command)
            Button("") { duplicateSelection() }.keyboardShortcut("d", modifiers: .command)
            Button("") { selection = Set(annotations.map(\.id)) }.keyboardShortcut("a", modifiers: .command)
            Button("") { reorderSelection(toFront: true) }.keyboardShortcut("]", modifiers: .command)
            Button("") { reorderSelection(toFront: false) }.keyboardShortcut("[", modifiers: .command)
            Button("") { saveAs() }.keyboardShortcut("s", modifiers: .command)
            Button("") { quickSave() }.keyboardShortcut("e", modifiers: .command)
            Button("") { zoom = nil }.keyboardShortcut("0", modifiers: .command)
            Button("") { zoom = 1 }.keyboardShortcut("1", modifiers: .command)
            Button("") { zoom = min(4, (zoom ?? 1) * 1.25) }.keyboardShortcut("=", modifiers: .command)
            Button("") { zoom = max(0.1, (zoom ?? 1) / 1.25) }.keyboardShortcut("-", modifiers: .command)
        }
        .disabled(textEdit != nil)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    // MARK: - Edits

    /// One undoable change to annotations and/or image settings.
    private func commitEdits(coalescing key: String? = nil, _ change: (inout ScreenshotEdits) -> Void) {
        let before = edits
        var after = before
        change(&after)
        guard after != before else { return }
        history.record(before, coalescing: key)
        annotations = after.annotations
        look = after.look
    }

    private func commit(coalescing key: String? = nil, _ change: (inout [AnnotationElement]) -> Void) {
        commitEdits(coalescing: key) { change(&$0.annotations) }
    }

    private func commitLook(coalescing key: String? = nil, _ change: (inout ImageLook) -> Void) {
        commitEdits(coalescing: key) { change(&$0.look) }
    }

    private func restore(_ state: ScreenshotEdits) {
        annotations = state.annotations
        look = state.look
        cropDraft = look.crop ?? fullRect
        selection = selection.filter { id in state.annotations.contains { $0.id == id } }
    }

    private func undo() {
        commitTextEdit()
        guard let previous = history.undo(from: edits) else { return }
        restore(previous)
    }

    private func redo() {
        guard let next = history.redo(from: edits) else { return }
        restore(next)
    }

    private func deleteSelection() {
        guard !selection.isEmpty else { return }
        let removed = selection
        commit { list in
            list.removeAll { removed.contains($0.id) }
            list = list.renumberedSteps()
        }
        selection = []
    }

    private func nudge(dx: CGFloat, dy: CGFloat, big: Bool) {
        guard !selection.isEmpty else { return }
        let step: CGFloat = big ? 10 : 1
        let ids = selection
        commit(coalescing: "nudge") { list in
            for index in list.indices where ids.contains(list[index].id) {
                list[index] = list[index].translated(by: CGVector(dx: dx * step, dy: dy * step))
            }
        }
    }

    private func copySelectionOrImage() {
        if selection.isEmpty {
            copyImage()
        } else {
            clipboard = selectedItems
            showToast("Đã sao chép \(clipboard.count) đối tượng")
        }
    }

    private func paste() {
        guard !clipboard.isEmpty else { return }
        let copies = clipboard.map { item -> AnnotationElement in
            var copy = item.translated(by: CGVector(dx: 14, dy: 14))
            copy.id = UUID()
            return copy
        }
        commit { $0.append(contentsOf: copies) }
        clipboard = copies
        selection = Set(copies.map(\.id))
    }

    private func duplicateSelection() {
        guard !selection.isEmpty else { return }
        clipboard = selectedItems
        paste()
    }

    private func reorderSelection(toFront: Bool) {
        guard !selection.isEmpty else { return }
        let ids = selection
        commit { list in
            let moving = list.filter { ids.contains($0.id) }
            list.removeAll { ids.contains($0.id) }
            if toFront { list.append(contentsOf: moving) } else { list.insert(contentsOf: moving, at: 0) }
        }
    }

    /// Applies a style change to every selected object (one undo step per control drag).
    private func updateSelected(_ key: String, _ change: @escaping (inout AnnotationElement) -> Void) {
        let ids = selection
        commit(coalescing: key) { list in
            for index in list.indices where ids.contains(list[index].id) { change(&list[index]) }
        }
    }

    // MARK: - Inspector

    private var inspector: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                if tool == .crop {
                    cropInspector
                } else {
                    inspectorTabs
                    switch inspectorTab {
                    case .annotate:
                        if selection.isEmpty { toolSection } else { selectionSection }
                    case .adjust:
                        SmartSuggestionsPanel(photo: look.photo, insights: insights, analyzing: analyzing, planning: planning,
                                              onSmartEdit: runSmartEdit, onSmartChange: changeSmartEdit,
                                              onSmartRemove: { updatePhoto(nil) { $0.smartEdit = nil } },
                                              onSuggestion: applySuggestion,
                                              eraseSuggestion: eraseSuggestionTitle,
                                              onEraseSuggestion: { inspectorTab = .erase })
                        AdjustInspector(photo: look.photo, update: updatePhoto, histogram: histogram,
                                        presetThumbnails: presetThumbnails, userPresets: userPresets,
                                        onSavePreset: saveUserPreset, onApplyUserPreset: applyUserPreset,
                                        onDeleteUserPreset: deleteUserPreset, onReset: resetAdjustments)
                        if look.hasColor { legacyColorNote }
                    case .masks:
                        MaskInspector(photo: look.photo, update: updatePhoto, selected: $selectedMask, brush: $brush,
                                      detecting: !detectingMasks.isEmpty, showOverlay: $showMaskOverlay)
                    case .cutout:
                        CutoutInspector(photo: look.photo, update: updatePhoto, detecting: detectingMasks.contains(SmartMaskCache.Kind.subject.rawValue),
                                        foundSubject: subjectFound, refining: $refiningCutout, brush: $brush, onCopySubject: copySubject)
                    case .erase:
                        EraseInspector(photo: look.photo, update: updatePhoto, mode: $eraseMode, brushSize: $eraseBrushSize,
                                       distractions: distractions, finding: findingDistractions, erasing: erasing,
                                       hovered: $hoveredDistraction, onErase: eraseDistraction,
                                       onEraseAll: eraseAllDistractions, onFind: findDistractions)
                    case .frame:
                        frameInspector
                    }
                }
            }
            .frame(width: 256, alignment: .leading)
            .padding(14)
        }
        .background(StudioPalette.panel)
        .clipped()
    }

    private var toolSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch tool {
            case .select, .crop, .erase:
                inspectorTitle("Chọn", icon: "cursorarrow")
                hint("Bấm để chọn, kéo để di chuyển, kéo tay nắm để đổi kích thước. Giữ ⇧ để chọn nhiều hoặc giữ thẳng hàng. Kéo trên vùng trống để chọn theo khung.")
            case .draw(let kind):
                inspectorTitle(kind.tooltip, icon: kind.icon)
                colorSection
                if kind == .text {
                    sliderRow("Cỡ chữ", value: $fontSize, range: 10...96, format: "%.0f")
                    toggleRow("Nền nhãn", isOn: $textBackground)
                } else if kind != .spotlight {
                    sliderRow(kind == .blur ? "Độ mờ" : "Nét", value: $lineWidth, range: 1...24, format: "%.0f")
                }
                hint(drawHint(kind))
            }
        }
    }

    private func drawHint(_ kind: AnnotationTool) -> String {
        switch kind {
        case .text: return "Bấm vào ảnh để gõ chữ. Bấm đúp vào chữ có sẵn để sửa."
        case .stepCounter: return "Mỗi lần bấm thêm một số. Xoá một số, các số sau tự đánh lại."
        case .pen, .highlighter: return "Kéo để vẽ tự do."
        default: return "Kéo để vẽ. Giữ ⇧ để vẽ thẳng 45° hoặc hình vuông."
        }
    }

    private var selectionSection: some View {
        let items = selectedItems
        let kinds = Set(items.map(\.tool))
        let first = items.first
        return VStack(alignment: .leading, spacing: 14) {
            inspectorTitle(items.count == 1 ? (first?.tool.tooltip ?? "") : "\(items.count) đối tượng",
                           icon: items.count == 1 ? (first?.tool.icon ?? "square.on.square") : "square.on.square")
            if !kinds.isSubset(of: [.mosaic, .blur, .spotlight]) {
                colorSection
            }
            if !kinds.isSubset(of: [.text, .stepCounter, .spotlight]) {
                sliderRow(kinds == [.blur] ? "Độ mờ" : "Nét", value: Binding(
                    get: { first?.lineWidth ?? lineWidth },
                    set: { value in lineWidth = value; updateSelected("width") { $0.lineWidth = value } }
                ), range: 1...24, format: "%.0f")
            }
            sliderRow("Độ trong", value: Binding(
                get: { CGFloat(first?.opacity ?? 1) * 100 },
                set: { value in updateSelected("opacity") { $0.opacity = Double(value / 100) } }
            ), range: 10...100, format: "%.0f%%")

            if kinds.contains(.text) {
                sliderRow("Cỡ chữ", value: Binding(
                    get: { items.first(where: { $0.tool == .text })?.resolvedFontSize ?? fontSize },
                    set: { value in fontSize = value; updateSelected("font") { if $0.tool == .text { $0.fontSize = value } } }
                ), range: 10...96, format: "%.0f")
                toggleRow("Nền nhãn", isOn: Binding(
                    get: { items.first(where: { $0.tool == .text })?.textBackground ?? true },
                    set: { value in textBackground = value; updateSelected("textbg") { if $0.tool == .text { $0.textBackground = value } } }
                ))
                if items.count == 1, let text = first, text.tool == .text {
                    Button("Sửa chữ (↩)") { startTextEdit(TextEdit(id: text.id, position: text.startPoint, draft: text.text)) }
                        .buttonStyle(StudioToolbarButtonStyle())
                }
            }
            if kinds.contains(.arrow) {
                toggleRow("Mũi tên hai đầu", isOn: Binding(
                    get: { items.first(where: { $0.tool == .arrow })?.doubleHeaded ?? false },
                    set: { value in updateSelected("heads") { if $0.tool == .arrow { $0.doubleHeaded = value } } }
                ))
            }
            if !kinds.isDisjoint(with: [.rectangle, .oval]) {
                toggleRow("Tô nền", isOn: Binding(
                    get: { items.first(where: { $0.tool == .rectangle || $0.tool == .oval })?.filled ?? false },
                    set: { value in updateSelected("fill") { if $0.tool == .rectangle || $0.tool == .oval { $0.filled = value } } }
                ))
            }
            if kinds.isSubset(of: [.mosaic, .blur]) {
                VStack(alignment: .leading, spacing: 6) {
                    sectionLabel("KIỂU CHE")
                    Picker("", selection: Binding(
                        get: { first?.tool ?? .mosaic },
                        set: { value in updateSelected("cover") { $0.tool = value } }
                    )) {
                        Text("Ô pixel").tag(AnnotationTool.mosaic)
                        Text("Làm mờ").tag(AnnotationTool.blur)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            if kinds.contains(.magnifier) {
                sliderRow("Độ phóng", value: Binding(
                    get: { items.first(where: { $0.tool == .magnifier })?.magnification ?? 2 },
                    set: { value in updateSelected("zoom") { if $0.tool == .magnifier { $0.magnification = value } } }
                ), range: 1.5...4, format: "%.1f×")
            }

            Rectangle().fill(StudioPalette.hairline).frame(height: 1)
            HStack(spacing: 6) {
                Button { duplicateSelection() } label: { Image(systemName: "plus.square.on.square") }
                    .buttonStyle(StudioIconButtonStyle())
                    .help("Nhân bản (⌘D)")
                Button { reorderSelection(toFront: true) } label: { Image(systemName: "square.2.layers.3d.top.filled") }
                    .buttonStyle(StudioIconButtonStyle())
                    .help("Đưa lên trên (⌘])")
                Button { reorderSelection(toFront: false) } label: { Image(systemName: "square.2.layers.3d.bottom.filled") }
                    .buttonStyle(StudioIconButtonStyle())
                    .help("Đưa xuống dưới (⌘[)")
                Spacer()
                Button { deleteSelection() } label: { Image(systemName: "trash") }
                    .buttonStyle(StudioIconButtonStyle())
                    .help("Xoá (⌫)")
            }
        }
    }

    private var colorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("MÀU")
            HStack(spacing: 7) {
                ForEach(AnnotationColorPalette.colors, id: \.self) { hex in
                    let current = selection.isEmpty ? colorHex : (selectedItems.first?.colorHex ?? colorHex)
                    Button {
                        colorHex = hex
                        if !selection.isEmpty { updateSelected("color") { $0.colorHex = hex } }
                    } label: {
                        Circle()
                            .fill(AnnotationColorPalette.color(from: hex))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.8))
                            .padding(3)
                            .overlay(Circle().strokeBorder(StudioPalette.text, lineWidth: 1.6).padding(-2.5).opacity(current == hex ? 1 : 0))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func inspectorTitle(_ text: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(TransToolsTheme.accent)
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(StudioPalette.text)
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(StudioPalette.secondaryText)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(StudioPalette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func sliderRow(_ label: String, value: Binding<CGFloat>, range: ClosedRange<CGFloat>, format: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                sectionLabel(label.uppercased())
                Spacer()
                Text(String(format: format, Double(value.wrappedValue)))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(StudioPalette.text)
            }
            Slider(value: value, in: range)
                .controlSize(.small)
        }
    }

    private func toggleRow(_ label: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(StudioPalette.text)
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }

    // MARK: - Crop & orientation

    private func enterCrop() {
        commitTextEdit()
        selection = []
        cropDraft = look.crop?.intersection(fullRect) ?? fullRect
        tool = .crop
    }

    /// Keeps the drawn crop; the whole image means no crop.
    private func applyCrop() {
        let rect = cropDraft.intersection(fullRect).integral
        let crop: CGRect? = (rect.width < 4 || rect.height < 4 || rect == fullRect.integral) ? nil : rect
        commitLook { $0.crop = crop }
        tool = .select
    }

    private func cancelCrop() {
        cropDraft = look.crop ?? fullRect
        tool = .select
    }

    private func dragCrop(from start: CGPoint, to point: CGPoint, scale: CGFloat) {
        if cropDrag == nil {
            let reach = 10 / scale
            let rect = cropDraft
            let corners = AnnotationElement(tool: .rectangle, startPoint: rect.origin, endPoint: CGPoint(x: rect.maxX, y: rect.maxY)).handles
            if let hit = corners.first(where: { hypot($0.point.x - start.x, $0.point.y - start.y) <= reach }), case .box(let index) = hit.handle {
                cropDrag = CropDrag(start: start, original: rect, handle: index)
            } else if rect.contains(start) {
                cropDrag = CropDrag(start: start, original: rect, handle: nil)
            } else {
                // Dragging outside the crop draws a new one from that point.
                let origin = clamped(start)
                cropDrag = CropDrag(start: start, original: CGRect(origin: origin, size: .zero), handle: 4)
            }
        }
        guard let drag = cropDrag else { return }
        if let handle = drag.handle {
            let box = AnnotationElement(tool: .rectangle, startPoint: drag.original.origin,
                                        endPoint: CGPoint(x: drag.original.maxX, y: drag.original.maxY))
            var rect = box.resized(.box(handle), to: clamped(point)).box
            if let ratio = cropRatioValue, rect.width > 0 {
                // Keep the dragged corner's opposite side fixed and fit the height to the ratio.
                let height = rect.width / ratio
                if [0, 1, 2].contains(handle) { rect.origin.y = rect.maxY - height }
                rect.size.height = height
            }
            cropDraft = rect.intersection(fullRect)
        } else {
            var rect = drag.original.offsetBy(dx: point.x - drag.start.x, dy: point.y - drag.start.y)
            rect.origin.x = min(max(rect.minX, 0), fullRect.width - rect.width)
            rect.origin.y = min(max(rect.minY, 0), fullRect.height - rect.height)
            cropDraft = rect
        }
    }

    private var cropRatioValue: CGFloat? {
        cropRatio == "screen" ? (NSScreen.main.map { $0.frame.width / $0.frame.height } ?? 16 / 9) : ImageLook.aspectRatio(cropRatio)
    }

    /// Applies a fixed ratio to the current crop, centred on it.
    private func setCropRatio(_ key: String) {
        cropRatio = key
        guard let ratio = cropRatioValue else { return }
        var rect = cropDraft
        if rect.width / max(rect.height, 1) > ratio { rect.size.width = rect.height * ratio } else { rect.size.height = rect.width / ratio }
        rect.origin = CGPoint(x: cropDraft.midX - rect.width / 2, y: cropDraft.midY - rect.height / 2)
        cropDraft = rect.intersection(fullRect)
    }

    /// Rotates or flips the image; annotations and the crop move with the pixels.
    private func reorient(_ step: [Double]) {
        let transform = ImageLook.transform(step, for: base.size)
        let mappedDraft = cropDraft.applying(transform).standardized
        commitEdits { edits in
            edits.annotations = edits.annotations.map { $0.mapped(by: transform) }
            edits.look.orientation = edits.look.oriented(by: step)
            edits.look.crop = edits.look.crop.map { $0.applying(transform).standardized }
        }
        cropDraft = mappedDraft
    }

    private func cropOverlay(scale: CGFloat) -> some View {
        Canvas { context, size in
            let r = cropDraft
            let rect = CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale)
            var outside = Path(CGRect(origin: .zero, size: size))
            outside.addRect(rect)
            context.fill(outside, with: .color(Color.black.opacity(0.55)), style: FillStyle(eoFill: true))
            context.stroke(Path(rect), with: .color(.white), lineWidth: 1.5)
            for third in [1.0 / 3, 2.0 / 3] {
                var lines = Path()
                lines.move(to: CGPoint(x: rect.minX + rect.width * third, y: rect.minY))
                lines.addLine(to: CGPoint(x: rect.minX + rect.width * third, y: rect.maxY))
                lines.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * third))
                lines.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * third))
                context.stroke(lines, with: .color(Color.white.opacity(0.35)), lineWidth: 0.8)
            }
            let box = AnnotationElement(tool: .rectangle, startPoint: r.origin, endPoint: CGPoint(x: r.maxX, y: r.maxY))
            for handle in box.handles {
                let center = CGPoint(x: handle.point.x * scale, y: handle.point.y * scale)
                context.fill(Path(roundedRect: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10), cornerRadius: 2), with: .color(.white))
            }
        }
    }

    // MARK: - Image inspectors

    private var cropInspector: some View {
        VStack(alignment: .leading, spacing: 16) {
            inspectorTitle("Cắt & xoay", icon: "crop")
            VStack(alignment: .leading, spacing: 6) {
                sectionLabel("TỈ LỆ")
                let ratios = [("free", "Tự do"), ("1:1", "1:1"), ("4:3", "4:3"), ("16:9", "16:9"), ("9:16", "9:16"), ("screen", "Màn hình")]
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(ratios, id: \.0) { key, title in
                        chipButton(title, selected: cropRatio == key) { setCropRatio(key) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                sectionLabel("XOAY & LẬT")
                HStack(spacing: 6) {
                    iconButton("rotate.left", help: "Xoay trái 90°") { reorient(ImageLook.rotateLeft) }
                    iconButton("rotate.right", help: "Xoay phải 90°") { reorient(ImageLook.rotateRight) }
                    iconButton("arrow.left.and.right.righttriangle.left.righttriangle.right", help: "Lật ngang") { reorient(ImageLook.flipHorizontal) }
                    iconButton("arrow.up.and.down.righttriangle.up.righttriangle.down", help: "Lật dọc") { reorient(ImageLook.flipVertical) }
                }
            }
            let px = CGSize(width: cropDraft.width * pixelsPerPoint, height: cropDraft.height * pixelsPerPoint)
            hint("Vùng cắt: \(Int(px.width.rounded())) × \(Int(px.height.rounded())) px. Kéo góc hoặc cạnh để chỉnh, kéo bên trong để di chuyển, bấm đúp hoặc ↩ để áp dụng.")
            HStack(spacing: 8) {
                Button("Đặt lại") { cropDraft = fullRect; cropRatio = "free" }
                    .buttonStyle(StudioToolbarButtonStyle())
                Spacer()
                Button("Huỷ") { cancelCrop() }
                    .buttonStyle(StudioToolbarButtonStyle())
                Button("Xong") { applyCrop() }
                    .buttonStyle(StudioToolbarButtonStyle(prominent: true))
            }
        }
    }

    private var inspectorTabs: some View {
        HStack(spacing: 2) {
            ForEach(InspectorTab.allCases, id: \.self) { tab in
                StudioTabButton(icon: tab.icon, title: tab.rawValue, selected: inspectorTab == tab) { inspectorTab = tab }
            }
        }
        .padding(3)
        .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    /// Edits from the old colour panel still apply; offer a way to clear them.
    private var legacyColorNote: some View {
        HStack(spacing: 8) {
            Text("Ảnh có chỉnh màu từ phiên bản cũ.")
                .font(.system(size: 11))
                .foregroundStyle(StudioPalette.secondaryText)
            Spacer()
            Button("Bỏ") { commitLook { $0.clearLegacyColor() } }
                .buttonStyle(StudioToolbarButtonStyle())
        }
    }

    private var frameInspector: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("NỀN")
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 8), count: 6), alignment: .leading, spacing: 8) {
                    backgroundSwatch("none") {
                        Image(systemName: "circle.slash").font(.system(size: 14)).foregroundStyle(StudioPalette.secondaryText)
                    }
                    backgroundSwatch("white") { Color(red: 0.97, green: 0.98, blue: 0.97) }
                    backgroundSwatch("black") { Color(red: 0.06, green: 0.07, blue: 0.08) }
                    ForEach(StudioLook.gradients, id: \.key) { gradient in
                        let (start, end) = StudioLook.nsColors(gradient.key)
                        backgroundSwatch(gradient.key) {
                            LinearGradient(colors: [Color(nsColor: start), Color(nsColor: end)], startPoint: .bottomLeading, endPoint: .topTrailing)
                        }
                        .help(gradient.title)
                    }
                }
            }
            toggleRow("Khung cửa sổ macOS", isOn: Binding(get: { look.windowChrome }, set: { value in commitLook { $0.windowChrome = value } }))
            if look.hasFrame {
                lookSlider("Lề", \.padding, range: 0...160, scale: 1, format: "%.0f")
                lookSlider("Bo góc", \.cornerRadius, range: 0...48, scale: 1, format: "%.0f")
                lookSlider("Bóng đổ", \.shadow, range: 0...0.8, scale: 100, format: "%.0f%%")
                VStack(alignment: .leading, spacing: 6) {
                    sectionLabel("TỈ LỆ KHUNG")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(ImageLook.aspects, id: \.key) { aspect in
                            chipButton(aspect.title, selected: look.aspect == aspect.key) { commitLook { $0.aspect = aspect.key } }
                        }
                    }
                }
            } else {
                hint("Chọn một nền hoặc bật khung cửa sổ để thêm lề, bo góc và bóng đổ kiểu ảnh trình bày.")
            }
            Rectangle().fill(StudioPalette.hairline).frame(height: 1)
            VStack(alignment: .leading, spacing: 6) {
                sectionLabel("KÍCH THƯỚC XUẤT")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach([0.25, 0.5, 0.75, 1.0, 1.5, 2.0], id: \.self) { value in
                        chipButton("\(Int(value * 100))%", selected: abs(look.outputScale - value) < 0.001) { commitLook { $0.outputScale = value } }
                    }
                }
                let output = ImageRenderPipeline.outputPixelSize(pointSize: image.size, pixelsPerPoint: pixelsPerPoint, look: look)
                hint("Ảnh xuất: \(Int(output.width)) × \(Int(output.height)) px")
            }
        }
    }

    private func backgroundSwatch<Swatch: View>(_ key: String, @ViewBuilder swatch: () -> Swatch) -> some View {
        let selected = look.background == key
        return Button {
            commitLook { $0.background = key }
        } label: {
            swatch()
                .frame(width: 26, height: 26)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.8))
                .padding(2)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(StudioPalette.text, lineWidth: 1.6).opacity(selected ? 1 : 0))
        }
        .buttonStyle(.plain)
    }

    private func chipButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.white : StudioPalette.text)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(selected ? TransToolsTheme.accent.opacity(0.9) : StudioPalette.fill,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon) }
            .buttonStyle(StudioIconButtonStyle())
            .help(help)
    }

    /// Slider bound to an image setting; one undo step per drag.
    private func lookSlider(_ label: String, _ key: WritableKeyPath<ImageLook, Double>, range: ClosedRange<Double>,
                            scale: Double, format: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                sectionLabel(label.uppercased())
                Spacer()
                Text(String(format: format, look[keyPath: key] * scale))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(StudioPalette.text)
            }
            Slider(value: Binding(get: { look[keyPath: key] }, set: { value in commitLook(coalescing: label) { $0[keyPath: key] = value } }),
                   in: range)
                .controlSize(.small)
        }
    }

    // MARK: - Photo studio

    /// Finds the scene, faces, sky and subject in the background, then shows suggestions.
    private func analyzePhoto() {
        guard let preview, !analyzing else { return }
        analyzing = true
        let oriented = ImageRenderPipeline.oriented(preview, look: look)
        let key = "\(maskKey)-\(look.orientation)"
        Task { @MainActor in
            let result = await Task.detached(priority: .utility) { PhotoAnalyzer.analyze(oriented, maskKey: key) }.value
            insights = result
            analyzing = false
            refreshBase()
            distractions = nil
            findDistractions()
        }
    }

    /// Plans a smart edit in the background (Apple Intelligence when available) and applies it as one undo step.
    private func runSmartEdit() {
        guard let preview, let insights, !planning else { return }
        planning = true
        let oriented = ImageRenderPipeline.oriented(preview, look: look)
        let key = "\(maskKey)-\(look.orientation)"
        Task { @MainActor in
            let state = await Task.detached(priority: .userInitiated) {
                await SmartEditPlanner.plan(image: oriented, maskKey: key, insights: insights, allowCloud: true)
            }.value
            planning = false
            updatePhoto(nil) { photo in
                photo.smartEdit = state
                photo.autoEnhanced = false
            }
            showToast(state.steps.isEmpty ? "Ảnh đã cân bằng, không cần chỉnh thêm" : "Đã chỉnh thông minh · \(state.sourceTitle)")
        }
    }

    private func changeSmartEdit(_ key: String?, _ change: @escaping (inout SmartEditState) -> Void) {
        updatePhoto(key.map { "smart-\($0)" }) { photo in
            guard var smart = photo.smartEdit else { return }
            change(&smart)
            photo.smartEdit = smart
        }
    }

    private func toggleAutoEnhance() {
        guard let insights else { return }
        updatePhoto(nil) { photo in
            if photo.autoEnhanced {
                photo.adjust = PhotoAdjust()
                photo.autoEnhanced = false
            } else {
                photo.adjust = AutoEnhance.adjust(for: insights)
                photo.autoEnhanced = true
            }
        }
    }

    private func applySuggestion(_ suggestion: SmartSuggestion) {
        updatePhoto(nil) { suggestion.toggle(&$0) }
        showToast(suggestion.isApplied(look.photo) ? "Đã áp dụng “\(suggestion.title)” · ⌘Z để hoàn tác" : "Đã bỏ “\(suggestion.title)”")
    }

    // MARK: - Object eraser

    private func eraseDrag(from start: CGPoint, to point: CGPoint) {
        guard !erasing, eraseMode != .object else { return }
        pendingErase = nil
        let p = clamped(point)
        if eraseStroke.isEmpty { eraseStroke = [clamped(start)] }
        if eraseMode == .brush { brushHover = p }
        if let last = eraseStroke.last, hypot(last.x - p.x, last.y - p.y) < 1 { return }
        eraseStroke.append(p)
    }

    private func endEraseDrag(from start: CGPoint, to end: CGPoint) {
        let size = base.size
        func normal(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / max(size.width, 1), y: p.y / max(size.height, 1)) }
        let points = eraseStroke.map(normal)
        eraseStroke = []
        guard !erasing else { return }
        switch eraseMode {
        case .object:
            if hypot(end.x - start.x, end.y - start.y) < 6 { pickObject(at: normal(clamped(end))) }
        case .brush:
            if !points.isEmpty { runErase([EraseJob(input: .stroke(points, radius: eraseBrushSize), name: "Vùng tô bằng cọ")]) }
        case .lasso:
            if points.count > 2 { runErase([EraseJob(input: .lasso(points), name: "Vùng khoanh")]) }
        }
    }

    /// Finds the person or object under the click; it shows in red until confirmed.
    private func pickObject(at point: CGPoint) {
        guard let preview else { return }
        let look = look, key = maskKey
        Task { @MainActor in
            let picked = await Task.detached(priority: .userInitiated) {
                EraseWork.objectMask(at: point, in: ImageRenderPipeline.cleaned(preview, look: look, maskKey: key))
            }.value
            if let picked { pendingErase = picked } else { showToast("Không nhận ra vật thể ở đây · thử Cọ hoặc Khoanh vùng") }
        }
    }

    private func confirmErase() {
        guard let pending = pendingErase else { return }
        pendingErase = nil
        runErase([EraseJob(input: .mask(pending.mask), name: pending.name)])
    }

    private func eraseDistraction(_ item: Distraction) {
        hoveredDistraction = nil
        runErase([EraseJob(input: .mask(item.mask), name: item.title)], removing: [item.id])
    }

    private func eraseAllDistractions() {
        guard let list = distractions, !list.isEmpty else { return }
        hoveredDistraction = nil
        runErase(list.map { EraseJob(input: .mask($0.mask), name: $0.title) }, removing: Set(list.map(\.id)))
    }

    /// Erases on the full-resolution photo in the background, then adds the layers as one undo step.
    private func runErase(_ jobs: [EraseJob], removing found: Set<Int> = []) {
        guard let original, !erasing, !jobs.isEmpty else { return }
        erasing = true
        let look = look, key = maskKey
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try EraseWork.run(original: original, look: look, maskKey: key, jobs: jobs) }
            }.value
            erasing = false
            switch result {
            case .success(let layers) where !layers.isEmpty:
                updatePhoto(nil) { $0.erasures.append(contentsOf: layers) }
                distractions?.removeAll { found.contains($0.id) }
                let what = layers.count == 1 ? "“\(layers[0].name)”" : "\(layers.count) vùng"
                showToast("Đã xoá \(what) · ⌘Z để hoàn tác" + (layers.allSatisfy(\.usedModel) ? "" : " · Tải mô hình để lấp đẹp hơn"))
            case .success:
                showToast("Vùng chọn trống, không có gì để xoá")
            case .failure(let error):
                showToast("Không xoá được: \(error.localizedDescription)")
            }
        }
    }

    /// Looks for passers-by, stray objects and corner text (Apple Intelligence picks when available).
    private func findDistractions() {
        guard let preview, !findingDistractions else { return }
        findingDistractions = true
        let look = look, key = maskKey, document = insights?.scenes.contains(.document) ?? false
        Task { @MainActor in
            let found = await Task.detached(priority: .utility) {
                await DistractionFinder.find(in: ImageRenderPipeline.cleaned(preview, look: look, maskKey: key), isDocument: document)
            }.value
            distractions = found
            findingDistractions = false
        }
    }

    private var eraseSuggestionTitle: String? {
        guard let distractions, !distractions.isEmpty else { return nil }
        let people = distractions.filter { $0.kind == .person }.count
        return people == distractions.count ? "Xoá người thừa (\(people))" : "Xoá vật thừa (\(distractions.count))"
    }

    /// The picked or hovered object in red, and the brush or lasso being drawn.
    private func eraseGuides(scale: CGFloat) -> some View {
        let size = base.size
        let highlight = pendingErase?.mask ?? distractions?.first { $0.id == hoveredDistraction }?.mask
        let stroke = eraseStroke, mode = eraseMode, hover = brushHover
        let radius = eraseBrushSize * size.width
        return ZStack(alignment: .topLeading) {
            if let highlight {
                StudioPalette.cut.opacity(0.55)
                    .mask(Image(decorative: highlight, scale: 1).resizable().luminanceToAlpha())
            }
            Canvas { context, _ in
                context.scaleBy(x: scale, y: scale)
                if !stroke.isEmpty {
                    var path = Path()
                    path.addLines(stroke)
                    if mode == .brush {
                        context.stroke(path, with: .color(StudioPalette.cut.opacity(0.5)),
                                       style: StrokeStyle(lineWidth: radius * 2, lineCap: .round, lineJoin: .round))
                    } else {
                        path.closeSubpath()
                        context.fill(path, with: .color(StudioPalette.cut.opacity(0.25)))
                        context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1.5 / scale, dash: [5 / scale, 3 / scale]))
                    }
                }
                if mode == .brush, let hover {
                    let rect = CGRect(x: hover.x - radius, y: hover.y - radius, width: radius * 2, height: radius * 2)
                    context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.9)), lineWidth: 1.5 / scale)
                }
            }
        }
    }

    /// Progress while erasing, or the picked object waiting for confirmation.
    @ViewBuilder
    private var eraseBar: some View {
        if erasing || pendingErase != nil {
            HStack(spacing: 10) {
                if erasing {
                    ProgressView().controlSize(.small)
                    Text(EraserModelStore.isInstalled ? "Đang xoá và lấp nền…" : "Đang lấp nhanh…")
                } else if let pending = pendingErase {
                    Image(systemName: "eraser").foregroundStyle(StudioPalette.cut)
                    Text(pending.name).lineLimit(1)
                    Button("Huỷ") { pendingErase = nil }
                        .buttonStyle(StudioToolbarButtonStyle())
                        .help("Bỏ chọn (Esc)")
                    Button("Xoá") { confirmErase() }
                        .buttonStyle(StudioToolbarButtonStyle(prominent: true))
                        .help("Xoá và lấp nền (↩)")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(StudioPalette.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(StudioPalette.raised, in: Capsule())
            .overlay(Capsule().strokeBorder(StudioPalette.hairline))
            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            .padding(.top, 14)
        }
    }

    private func updatePhoto(_ key: String?, _ change: (inout PhotoEdits) -> Void) {
        commitLook(coalescing: key.map { "photo-\($0)" }) { change(&$0.photo) }
    }

    private func resetAdjustments() {
        commitLook { look in
            let plain = PhotoEdits()
            look.photo.adjust = plain.adjust
            look.photo.curves = plain.curves
            look.photo.hsl = plain.hsl
            look.photo.preset = nil
            look.photo.presetAmount = 1
            look.clearLegacyColor()
        }
    }

    private func setComparing(_ value: Bool) {
        guard value != comparing else { return }
        if value, let preview {
            beforeImage = NSImage(cgImage: ImageRenderPipeline.oriented(preview, look: look), size: look.orientedSize(image.size))
        }
        comparing = value
    }

    /// A transparent cutout needs a pattern behind it to read as transparent.
    private var showsCheckerboard: Bool {
        !comparing && look.photo.cutout.enabled && look.photo.cutout.background == .transparent
    }

    private var paintTarget: PaintTarget? {
        guard tool != .crop, !comparing else { return nil }
        if inspectorTab == .cutout, refiningCutout, look.photo.cutout.enabled { return .cutout }
        guard inspectorTab == .masks, let id = selectedMask, let local = look.photo.masks.first(where: { $0.id == id }) else { return nil }
        switch local.kind {
        case .brush, .sky, .faces: return .brush(id)
        case .linear: return .linear(id)
        case .radial: return .radial(id)
        default: return nil
        }
    }

    /// Live changes while dragging; `endPaint` records them as one undo step.
    private func paint(_ target: PaintTarget, from start: CGPoint, to point: CGPoint) {
        let size = base.size
        func normal(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x / max(size.width, 1), 0), 1), y: min(max(p.y / max(size.height, 1), 0), 1))
        }
        let beginning = paintBefore == nil
        if beginning { paintBefore = edits }
        var photo = look.photo
        func addStroke(_ strokes: inout [BrushStroke]) {
            if beginning {
                strokes.append(BrushStroke(points: [normal(start)], radius: brush.size, erase: brush.erase))
            }
            let next = normal(point)
            guard var last = strokes.popLast() else { return }
            if let previous = last.points.last, hypot(previous.x - next.x, previous.y - next.y) < 0.002 {
                strokes.append(last)
                return
            }
            last.points.append(next)
            strokes.append(last)
        }
        switch target {
        case .cutout:
            addStroke(&photo.cutout.strokes)
        case .brush(let id), .linear(let id), .radial(let id):
            guard let index = photo.masks.firstIndex(where: { $0.id == id }) else { return }
            switch target {
            case .brush:
                addStroke(&photo.masks[index].strokes)
            case .linear:
                photo.masks[index].start = normal(start)
                photo.masks[index].end = normal(point)
            default:
                photo.masks[index].center = normal(start)
                photo.masks[index].radius = max(0.02, hypot(point.x - start.x, point.y - start.y) / max(min(size.width, size.height), 1))
            }
        }
        look.photo = photo
    }

    private func endPaint() {
        if let before = paintBefore, before != edits { history.record(before) }
        paintBefore = nil
    }

    /// Gradient lines, the radial circle and the brush size, drawn over the image.
    private func maskGuides(scale: CGFloat) -> some View {
        let size = base.size
        let local = inspectorTab == .masks ? look.photo.masks.first { $0.id == selectedMask } : nil
        let hover = brushHover
        let brushRadius = brush.size * size.width
        let showBrush = paintTarget.map { if case .brush = $0 { return true }; return $0 == .cutout } ?? false
        return Canvas { context, _ in
            context.scaleBy(x: scale, y: scale)
            let line = 1.5 / scale
            func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
            func dot(_ p: CGPoint) {
                let r = 5 / scale
                let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: rect), with: .color(.white))
                context.stroke(Path(ellipseIn: rect), with: .color(.black.opacity(0.5)), lineWidth: line / 1.5)
            }
            if let local, local.kind == .linear {
                let a = point(local.start), b = point(local.end)
                let dx = b.x - a.x, dy = b.y - a.y
                let length = max(hypot(dx, dy), 0.001)
                let nx = -dy / length * 4000, ny = dx / length * 4000
                for p in [a, b] {
                    var across = Path()
                    across.move(to: CGPoint(x: p.x - nx, y: p.y - ny))
                    across.addLine(to: CGPoint(x: p.x + nx, y: p.y + ny))
                    context.stroke(across, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: line, dash: [6 / scale, 4 / scale]))
                }
                var axis = Path()
                axis.move(to: a)
                axis.addLine(to: b)
                context.stroke(axis, with: .color(.white), lineWidth: line)
                dot(a)
                dot(b)
            } else if let local, local.kind == .radial {
                let c = point(local.center)
                let r = local.radius * min(size.width, size.height)
                let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                context.stroke(circle, with: .color(.white), style: StrokeStyle(lineWidth: line, dash: [6 / scale, 4 / scale]))
                dot(c)
            }
            if showBrush, let hover {
                let rect = CGRect(x: hover.x - brushRadius, y: hover.y - brushRadius, width: brushRadius * 2, height: brushRadius * 2)
                context.stroke(Path(ellipseIn: rect), with: .color(.black.opacity(0.5)), lineWidth: line * 2)
                context.stroke(Path(ellipseIn: rect), with: .color(brush.erase ? .orange : .white), lineWidth: line)
            }
        }
    }

    private func makePresetThumbnails() {
        guard presetThumbnails.isEmpty, let preview else { return }
        let small = ImageRenderPipeline.downscaled(ImageRenderPipeline.oriented(preview, look: look), maxSide: 180)
        Task { @MainActor in
            let images = await Task.detached(priority: .utility) { () -> [String: CGImage] in
                let context = CIContext()
                let input = CIImage(cgImage: small)
                var out = ["none": small]
                for preset in PhotoPreset.all {
                    var photo = PhotoEdits()
                    photo.preset = preset.key
                    if let cg = context.createCGImage(PhotoProcessor.applyGlobal(photo, to: input), from: input.extent) { out[preset.key] = cg }
                }
                return out
            }.value
            presetThumbnails = images.mapValues { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        }
    }

    private func saveUserPreset() {
        let alert = NSAlert()
        alert.messageText = "Lưu preset của bạn"
        alert.informativeText = "Lưu phơi sáng, màu, đường cong và HSL hiện tại để dùng lại cho ảnh khác."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "Ví dụ: Chân dung ấm"
        alert.accessoryView = field
        alert.addButton(withTitle: "Lưu")
        alert.addButton(withTitle: "Huỷ")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let typed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = typed.isEmpty ? "Preset \(userPresets.count + 1)" : typed
        let photo = look.photo
        userPresets.append(UserPhotoPreset(name: name, adjust: photo.adjust, curves: photo.curves, hsl: photo.hsl))
        UserPresetStore.save(userPresets)
        showToast("Đã lưu preset “\(name)”")
    }

    private func applyUserPreset(_ preset: UserPhotoPreset) {
        updatePhoto(nil) { photo in
            photo.adjust = preset.adjust
            photo.curves = preset.curves
            photo.hsl = preset.hsl
            photo.preset = nil
        }
    }

    private func deleteUserPreset(_ preset: UserPhotoPreset) {
        let alert = NSAlert()
        alert.messageText = "Xoá preset “\(preset.name)”?"
        alert.informativeText = "Ảnh đã áp preset này không bị thay đổi."
        alert.addButton(withTitle: "Xoá")
        alert.addButton(withTitle: "Huỷ")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        userPresets.removeAll { $0.id == preset.id }
        UserPresetStore.save(userPresets)
    }

    /// The subject on a transparent background, at full resolution, as PNG on the clipboard.
    private func copySubject() {
        guard let original else { return }
        var cut = look
        cut.photo.cutout.enabled = true
        cut.photo.cutout.background = .transparent
        cut.photo.cutout.shadow = false
        let size = image.size, key = maskKey
        showToast("Đang tách chủ thể…")
        Task { @MainActor in
            let png = await Task.detached(priority: .userInitiated) { () -> Data? in
                let result = ImageRenderPipeline.base(original: original, pointSize: size, look: cut, maskKey: key)
                guard let cg = result.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
                return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
            }.value
            guard let png else { showToast("Không tách được chủ thể"); return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setData(png, forType: .png)
            showToast("Đã sao chép chủ thể (PNG trong suốt)")
        }
    }

    // MARK: - Saving & export

    private func scheduleSave() {
        guard let id = item?.id else { return }
        ScreenshotLibrary.shared.stage(id, edits: edits)
        saving = true
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            saveNow()
        }
    }

    private func saveNow() {
        saveTask?.cancel()
        guard let id = item?.id else { return }
        ScreenshotLibrary.shared.saveEdits(id, edits: edits, rendered: previewOutput())
        if title != item?.title { ScreenshotLibrary.shared.rename(id, to: title) }
        saving = false
    }

    /// Everything applied, at full resolution.
    private func renderedOutput() -> CGImage? {
        guard let original else { return nil }
        return ImageRenderPipeline.render(original: original, pointSize: image.size, edits: edits, maskKey: maskKey)
    }

    /// Everything applied at preview resolution: enough for the library thumbnail.
    private func previewOutput() -> CGImage? {
        guard let preview else { return nil }
        return ImageRenderPipeline.render(original: preview, pointSize: image.size, edits: edits, maskKey: maskKey)
    }

    private var composite: NSImage {
        guard let output = renderedOutput() else { return image }
        return NSImage(cgImage: output, size: CGSize(width: CGFloat(output.width) / pixelsPerPoint,
                                                     height: CGFloat(output.height) / pixelsPerPoint))
    }

    private func copyImage() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([composite])
        showToast("Đã sao chép ảnh (⌘V để dán)")
    }

    private var libraryItem: ScreenshotItem? {
        item.flatMap { ScreenshotLibrary.shared.item($0.id) }
    }

    private func saveAs() {
        commitTextEdit()
        saveNow()
        if let saved = libraryItem {
            ScreenshotLibrary.shared.saveAs(saved)
        } else if let output = renderedOutput() {
            _ = ScreenshotExporter.saveWithPanel(output, pointSize: composite.size, name: title)
        }
        exportFormat = ScreenshotPreferences.format
    }

    private func quickSave() {
        commitTextEdit()
        saveNow()
        let url: URL?
        if let saved = libraryItem {
            url = ScreenshotLibrary.shared.quickSave(saved)
        } else if let output = renderedOutput() {
            let target = ScreenshotExporter.uniqueURL(in: ScreenshotPreferences.exportFolder, name: title, format: exportFormat)
            url = (try? ScreenshotExporter.write(output, pointSize: composite.size, to: target, format: exportFormat)) != nil ? target : nil
        } else {
            url = nil
        }
        if let url { showToast("Đã lưu \(url.lastPathComponent) vào \(url.deletingLastPathComponent().lastPathComponent)") }
    }

    /// A file of the current result for sharing or dragging.
    private func exportedFile() -> URL? {
        if let saved = libraryItem { return ScreenshotLibrary.shared.exportFile(saved) }
        guard let output = renderedOutput() else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsScreenshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(ScreenshotLibrary.fileName(title)).appendingPathExtension(exportFormat.fileExtension)
        return (try? ScreenshotExporter.write(output, pointSize: composite.size, to: url, format: exportFormat)) != nil ? url : nil
    }

    private func share() {
        commitTextEdit()
        if let url = exportedFile() { ScreenshotExporter.share([url]) }
    }

    private func sendToReelStudio() {
        commitTextEdit()
        saveNow()
        guard let output = renderedOutput() else {
            showToast("Không xuất được ảnh để đưa vào Reel")
            return
        }
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TransTools/ReelImports", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(ScreenshotLibrary.fileName(title))-\(UUID().uuidString.prefix(6)).png")
        guard (try? ScreenshotExporter.write(output, pointSize: composite.size, to: url, format: .png)) != nil else {
            showToast("Không lưu được ảnh tạm cho Reel")
            return
        }
        if let activeReel = ReelLibrary.shared.open {
            activeReel.add([url])
            showToast("✓ Đã thêm ảnh vào Reel “\(activeReel.project.title)”")
        } else {
            _ = ReelLibrary.shared.create(with: [url])
            showToast("✓ Đã tạo Reel mới từ ảnh này (mở tab Tạo Reel để xem)")
        }
    }

    private func dragProvider() -> NSItemProvider {
        guard let url = exportedFile() else { return NSItemProvider() }
        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
    }

    private func pinToScreen() {
        PinnedScreenshotPanelController.shared.pin(image: composite)
        onClose?()
    }

    private func copyTextWithOCR() {
        guard let cgImage = composite.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        Task {
            let (text, _) = await VisionOCRHelper.recognizeText(cgImage: cgImage)
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            await MainActor.run {
                if cleaned.isEmpty {
                    MacUtilitiesManager.shared.notify("Không nhận diện được chữ nào trong ảnh.")
                } else {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cleaned, forType: .string)
                    MacUtilitiesManager.shared.notify("Đã sao chép chữ từ ảnh (\(cleaned.count) ký tự).")
                }
            }
        }
    }

    // MARK: - Toast

    @ViewBuilder
    private var toastView: some View {
        if let toast {
            Text(toast)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(StudioPalette.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(StudioPalette.raised, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
                .padding(.bottom, 14)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func showToast(_ message: String) {
        withAnimation(.easeOut(duration: 0.2)) { toast = message }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            withAnimation(.easeIn(duration: 0.2)) { if toast == message { toast = nil } }
        }
    }
}

/// One background render of the editor preview.
private struct PreviewRender: @unchecked Sendable {
    var base: NSImage
    var histogram: HistogramData?
    var overlay: NSImage?
}

/// Grey checks behind transparent pixels.
struct CheckerboardView: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 10
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.92)))
            var checks = Path()
            for row in 0..<Int(ceil(size.height / cell)) {
                for column in 0..<Int(ceil(size.width / cell)) where (row + column).isMultiple(of: 2) {
                    checks.addRect(CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell))
                }
            }
            context.fill(checks, with: .color(Color(white: 0.78)))
        }
        .allowsHitTesting(false)
    }
}
