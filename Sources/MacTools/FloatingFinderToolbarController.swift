import SharedCore
import Foundation
import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers

// MARK: - Custom Floating Panel with Key Window Capability

final class FloatingFinderPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Explicit drag surface: SwiftUI controls otherwise consume the entire toolbar.
private struct FinderToolbarDragHandle: NSViewRepresentable {
    let beginDrag: () -> Void
    func makeNSView(context: Context) -> Handle {
        let view = Handle(); view.beginDrag = beginDrag
        view.toolTip = "Kéo để di chuyển và ghim thanh Finder nổi"
        return view
    }
    func updateNSView(_ view: Handle, context: Context) { view.beginDrag = beginDrag }
    final class Handle: NSView {
        var beginDrag: (() -> Void)?
        override func mouseDown(with event: NSEvent) {
            beginDrag?()
            window?.performDrag(with: event)
        }
        override func draw(_ dirtyRect: NSRect) {
            NSColor(srgbRed: 0.20, green: 0.48, blue: 0.42, alpha: 0.65).setFill()
            for x in [5.0, 10.0] {
                for y in [9.0, 15.0, 21.0] {
                    NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 2, height: 2)).fill()
                }
            }
        }
    }
}

// MARK: - Floating Finder Toolbar Context

public enum FinderSelectionContext: Equatable {
    case images(count: Int)
    case pdf(count: Int)
    case archives(count: Int)
    case media(count: Int)
    case code(count: Int)
    case folderOrGeneral(folderName: String, selectedCount: Int)

    public var title: String {
        switch self {
        case .images(let c): return "Hình ảnh (\(c))"
        case .pdf(let c): return "Tài liệu PDF (\(c))"
        case .archives(let c): return "File nén (\(c))"
        case .media(let c): return "Video & Âm thanh (\(c))"
        case .code(let c): return "Mã nguồn (\(c))"
        case .folderOrGeneral(let name, let c):
            return c > 0 ? "\(c) mục đang chọn" : name
        }
    }

    public var icon: String {
        switch self {
        case .images: return "photo.stack"
        case .pdf: return "doc.richtext"
        case .archives: return "doc.zipper"
        case .media: return "film.stack"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .folderOrGeneral: return "folder.fill"
        }
    }
}

// MARK: - Floating Finder Toolbar Controller

@MainActor
public final class FloatingFinderToolbarController: ObservableObject {
    public static let shared = FloatingFinderToolbarController()

    @Published public var isVisible: Bool = false
    @Published public var isPinned: Bool = false
    @Published public var currentContext: FinderSelectionContext = .folderOrGeneral(folderName: "Finder", selectedCount: 0)
    @Published public var currentFolderURL: URL = FileManager.default.homeDirectoryForCurrentUser
    @Published public var selectedURLs: [URL] = []
    private var hasSyncedFinder = false
    private var hasContext = false
    @Published public var toastMessage: String? = nil

    private var panel: NSPanel?
    private var trackingTimer: Timer?
    @Published public private(set) var isActuallyVisible = false
    private var actionSuspended = false
    private var isProgrammaticMove = false
    private var hasBeenPositioned = false
    private var activationObserver: NSObjectProtocol?
    private var moveObserver: NSObjectProtocol?
    private var toastWorkItem: DispatchWorkItem?
    private var isSyncingFinder = false
    private nonisolated static let positionScriptQueue = DispatchQueue(label: "com.transtools.finder.position", qos: .utility)

    public init() {
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncAndTrack()
            }
        }
    }

    func suspendForAction() {
        actionSuspended = true
        panel?.orderOut(nil)
        isActuallyVisible = false
    }

    func resumeFromAction() {
        actionSuspended = false
        if isVisible {
            syncAndTrack()
        }
    }

    // MARK: - Window Management

    public func show() {
        AppHostBridge.suppressReopen(for: 2.5)
        AppHostBridge.closeMenuBarPanelHandler?()
        if panel == nil {
            createPanel()
        }
        actionSuspended = false
        isVisible = true
        MacUtilitiesManager.shared.isFloatingFinderToolbarVisible = true
        if let panel {
            PopupPresentation.constrain(panel)
            panel.orderFrontRegardless()
        }
        isActuallyVisible = true
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate()
        syncAndTrack()
        panel?.invalidateShadow()
    }

    public func hide() {
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        isVisible = false
        isActuallyVisible = false
        MacUtilitiesManager.shared.isFloatingFinderToolbarVisible = false
        stopTracking()
    }

    public func toggle() {
        AppHostBridge.suppressReopen(for: 2.5)
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    public func showToast(_ text: String) {
        toastWorkItem?.cancel()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
            self.toastMessage = text
        }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.25)) {
                self?.toastMessage = nil
            }
        }
        toastWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    private func createPanel() {
        let p = FloatingFinderPanel(
            contentRect: NSRect(x: 100, y: 100, width: 780, height: 48),
            styleMask: [.nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false

        let rootView = FloatingFinderToolbarView(controller: self)
        let hosting = NSHostingView(rootView: rootView)
        p.contentView = hosting
        self.panel = p

        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
        }
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: p,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.isProgrammaticMove else { return }
                self.isPinned = true
                self.hasBeenPositioned = true
            }
        }
    }

    // MARK: - Tracking & Finder Positioning

    public func startTracking() {
        let interval: TimeInterval = (AppHostBridge.isEcoModeEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled) ? 3.5 : 2.5
        if let trackingTimer, trackingTimer.isValid, abs(trackingTimer.timeInterval - interval) < 0.05 {
            return
        }
        trackingTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.syncAndTrack()
            }
        }
        timer.tolerance = 0.6
        trackingTimer = timer
    }

    public func stopTracking() {
        trackingTimer?.invalidate()
        trackingTimer = nil
    }

    public func syncAndTrack() {
        guard isVisible else {
            stopTracking()
            return
        }
        guard !actionSuspended else {
            stopTracking()
            return
        }

        let isFinderFrontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
        if isFinderFrontmost {
            startTracking()
        } else {
            // Stop background polling completely while another app is active; wake via didActivateApplicationNotification.
            stopTracking()
        }

        if panel?.isVisible != true || !isActuallyVisible {
            panel?.orderFrontRegardless()
        }
        isActuallyVisible = true

        guard !isSyncingFinder else { return }
        if isFinderFrontmost || !hasSyncedFinder || (!isPinned && !hasBeenPositioned) {
            isSyncingFinder = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                defer { self.isSyncingFinder = false }
                if isFinderFrontmost || !self.hasSyncedFinder {
                    await MacUtilitiesManager.shared.syncFromFinderAsync(loadIntoRename: false, announce: false)
                    self.hasSyncedFinder = true
                    self.updateContext()
                }
                if !self.isPinned {
                    if isFinderFrontmost || !self.hasBeenPositioned {
                        await self.positionNearFinderAsync()
                    }
                } else if let panel = self.panel {
                    PopupPresentation.constrain(panel)
                }
            }
        } else if isPinned, let panel {
            PopupPresentation.constrain(panel)
        }
    }

    public func updateContext() {
        let manager = MacUtilitiesManager.shared
        // Unchanged Finder state: keep the published values so the toolbar does not redraw.
        if hasContext, currentFolderURL == manager.currentFinderFolder, selectedURLs == manager.currentFinderSelection { return }
        hasContext = true
        if currentFolderURL != manager.currentFinderFolder { self.currentFolderURL = manager.currentFinderFolder }
        if selectedURLs != manager.currentFinderSelection { self.selectedURLs = manager.currentFinderSelection }

        if selectedURLs.isEmpty {
            self.currentContext = .folderOrGeneral(folderName: currentFolderURL.lastPathComponent, selectedCount: 0)
            return
        }

        let exts = selectedURLs.map { $0.pathExtension.lowercased() }
        let imageExts: Set<String> = ["png", "jpg", "jpeg", "webp", "heic", "tiff", "bmp", "gif", "ico"]
        let pdfExts: Set<String> = ["pdf"]
        let archiveExts = MacArchiveEngine.supportedExtensions
        let mediaExts: Set<String> = ["mp4", "mov", "mkv", "avi", "mp3", "m4a", "wav", "aac", "flac"]
        let codeExts: Set<String> = ["swift", "py", "js", "ts", "json", "html", "css", "sh", "c", "cpp", "rs", "go", "md"]

        let imgCount = exts.filter { imageExts.contains($0) }.count
        let pdfCount = exts.filter { pdfExts.contains($0) }.count
        let archCount = exts.filter { archiveExts.contains($0) }.count
        let mediaCount = exts.filter { mediaExts.contains($0) }.count
        let codeCount = exts.filter { codeExts.contains($0) }.count

        let total = selectedURLs.count
        if imgCount > 0 && imgCount >= total / 2 {
            self.currentContext = .images(count: imgCount)
        } else if pdfCount > 0 && pdfCount >= total / 2 {
            self.currentContext = .pdf(count: pdfCount)
        } else if archCount > 0 && archCount >= total / 2 {
            self.currentContext = .archives(count: archCount)
        } else if mediaCount > 0 && mediaCount >= total / 2 {
            self.currentContext = .media(count: mediaCount)
        } else if codeCount > 0 && codeCount >= total / 2 {
            self.currentContext = .code(count: codeCount)
        } else {
            self.currentContext = .folderOrGeneral(folderName: currentFolderURL.lastPathComponent, selectedCount: total)
        }
    }

    private nonisolated static func queryFrontFinderWindowBounds() -> CGRect? {
        let script = """
        tell application "Finder"
            if exists (front Finder window) then
                return bounds of front Finder window
            end if
        end tell
        return ""
        """
        guard let appleScript = NSAppleScript(source: script) else { return nil }
        var errorInfo: NSDictionary?
        let result = appleScript.executeAndReturnError(&errorInfo)
        guard errorInfo == nil, let desc = result.coerce(toDescriptorType: typeAEList), desc.numberOfItems == 4 else {
            return nil
        }
        let left = CGFloat(desc.atIndex(1)?.int32Value ?? 0)
        let top = CGFloat(desc.atIndex(2)?.int32Value ?? 0)
        let right = CGFloat(desc.atIndex(3)?.int32Value ?? 0)
        let bottom = CGFloat(desc.atIndex(4)?.int32Value ?? 0)
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    private func positionNearFinderAsync() async {
        guard panel != nil else { return }
        let rawFinderRect: CGRect? = await withCheckedContinuation { continuation in
            Self.positionScriptQueue.async {
                continuation.resume(returning: Self.queryFrontFinderWindowBounds())
            }
        }
        guard let p = panel, isVisible else { return }
        if let rect = rawFinderRect {
            let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
            // rawFinderRect uses AppleScript top-down coords (`rect.origin.y + rect.height` == bottom).
            let anchor = CGRect(x: rect.minX, y: primaryTop - (rect.minY + rect.height), width: rect.width, height: rect.height)
            if let screen = PopupPresentation.screen(for: anchor) {
                let frame = PopupPlacementResolver.finder(anchor: anchor, size: CGSize(width: p.frame.width, height: p.frame.height), in: screen.visibleFrame)
                if p.frame != frame {
                    isProgrammaticMove = true
                    p.setFrame(frame, display: true)
                    isProgrammaticMove = false
                }
                hasBeenPositioned = true
                return
            }
        }

        // Fallback default position: top-right area of main screen only if not yet positioned or off-screen
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            if !hasBeenPositioned || !screen.visibleFrame.intersects(p.frame) {
                let targetX = screen.visibleFrame.maxX - p.frame.width - 24
                let targetY = screen.visibleFrame.maxY - p.frame.height - 12
                isProgrammaticMove = true
                p.setFrameOrigin(NSPoint(x: targetX, y: targetY))
                isProgrammaticMove = false
                hasBeenPositioned = true
            }
        }
    }
}

// MARK: - Floating Finder Toolbar View (Liquid Glass Style)

public struct FloatingFinderToolbarView: View {
    @ObservedObject var controller: FloatingFinderToolbarController
    @ObservedObject private var manager = MacUtilitiesManager.shared
    @ObservedObject private var archiver = MacArchiveEngine.shared
    @ObservedObject private var analyzer = MacDiskAndDuplicateAnalyzer.shared

    @State private var isDropTargeted: Bool = false

    public init(controller: FloatingFinderToolbarController) {
        self.controller = controller
    }

    public var body: some View {
        HStack(spacing: 8) {
            FinderToolbarDragHandle { controller.isPinned = true }
                .frame(width: 16, height: 30)
                .accessibilityLabel("Kéo để di chuyển Finder nổi")
            // Drag handle & Folder badge (Tự động co giãn theo độ dài tên thư mục)
            HStack(spacing: 6) {
                Image(systemName: "macwindow.badge.plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(TransToolsTheme.accent)

                VStack(alignment: .leading, spacing: 0) {
                    Text(controller.currentFolderURL.lastPathComponent)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(controller.currentContext.title)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: 130, alignment: .leading)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.leading, 2)

            Divider()
                .frame(height: 22)

            // Center Actions / Toast notification
            if let toast = controller.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.green)
                    Text(toast)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.green.opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.green.opacity(0.25), lineWidth: 1))
                .transition(.scale(scale: 0.95).combined(with: .opacity))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        // Nút Chụp luôn hiện diện trên thanh Finder nổi
                        actionButton(
                            title: "Chụp",
                            icon: "pencil.and.outline",
                            prominent: true
                        ) {
                            if let first = controller.selectedURLs.first, let img = NSImage(contentsOf: first) {
                                ScreenshotAnnotationService.shared.openAnnotatorWithImage(img)
                            } else {
                                ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate()
                            }
                        }
                        .help("Chụp màn hình & mở Bàn vẽ chú thích chuyên nghiệp (hoặc chú thích ảnh đang chọn)")
                        .contextMenu {
                            Button("Chụp tương tác & Chú thích") {
                                ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate()
                            }
                            Button("Chụp toàn màn hình") {
                                ScreenshotAnnotationService.shared.startInteractiveCaptureAndAnnotate(mode: .screen)
                            }
                            if let first = controller.selectedURLs.first, let img = NSImage(contentsOf: first) {
                                Button("Mở ảnh đang chọn để chú thích") {
                                    ScreenshotAnnotationService.shared.openAnnotatorWithImage(img)
                                }
                            }
                        }

                        contextButtons
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()
                .frame(height: 22)

            // Pin & Close controls
            HStack(spacing: 4) {
                Button {
                    controller.isPinned.toggle()
                    controller.showToast(controller.isPinned ? "Đã ghim · Cố định vị trí" : "Đã bỏ ghim · Tự bám Finder")
                    if !controller.isPinned {
                        controller.syncAndTrack()
                    }
                } label: {
                    Image(systemName: controller.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(controller.isPinned ? TransToolsTheme.accent : Color.secondary)
                        .frame(width: 22, height: 22)
                        .background(controller.isPinned ? TransToolsTheme.accent.opacity(0.14) : TransToolsTheme.accent.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .help(controller.isPinned ? "Cố định vị trí hiện tại; bấm để tự bám Finder" : "Ghim vị trí thanh công cụ")

                Button {
                    controller.hide()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 22, height: 22)
                        .background(TransToolsTheme.accent.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Đóng thanh công cụ nổi")
            }
            .padding(.trailing, 2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(height: 48)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? TransToolsTheme.accent : TransToolsTheme.accent.opacity(0.28),
                    lineWidth: isDropTargeted ? 2 : 1
                )
        )
        .environment(\.colorScheme, .light)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers) { urls in
                manager.addDropTrayItems(urls)
                controller.selectedURLs = urls
                controller.showToast("✓ Đã nhận \(urls.count) file vào Khay thả")
            }
        }
    }

    // MARK: - Context Buttons Strip

    @ViewBuilder
    private var contextButtons: some View {
        switch controller.currentContext {
        case .images:
            actionButton(title: "Nén ảnh", icon: "arrow.down.right.and.arrow.up.left") {
                Task {
                    let processor = MacMediaAndPDFProcessor.shared
                    processor.imageInputURLs = controller.selectedURLs
                    await processor.processBatchImages()
                    controller.showToast("✓ Đã nén \(controller.selectedURLs.count) ảnh")
                }
            }

            menuButton(title: "Đổi ảnh", icon: "arrow.triangle.2.circlepath") {
                Button("Chuyển sang JPEG (.jpg)") {
                    Task {
                        let processor = MacMediaAndPDFProcessor.shared
                        processor.imageInputURLs = controller.selectedURLs
                        processor.imageFormat = .jpeg
                        await processor.processBatchImages()
                        controller.showToast("✓ Đã chuyển sang JPEG")
                    }
                }
                Button("Chuyển sang PNG (.png)") {
                    Task {
                        let processor = MacMediaAndPDFProcessor.shared
                        processor.imageInputURLs = controller.selectedURLs
                        processor.imageFormat = .png
                        await processor.processBatchImages()
                        controller.showToast("✓ Đã chuyển sang PNG")
                    }
                }
                Button("Chuyển sang HEIC (.heic)") {
                    Task {
                        let processor = MacMediaAndPDFProcessor.shared
                        processor.imageInputURLs = controller.selectedURLs
                        processor.imageFormat = .heic
                        await processor.processBatchImages()
                        controller.showToast("✓ Đã chuyển sang HEIC")
                    }
                }
            }

            actionButton(title: "Khung EXIF", icon: "camera.viewfinder") {
                Task {
                    let processor = MacMediaAndPDFProcessor.shared
                    processor.imageInputURLs = controller.selectedURLs
                    processor.imageEXIFFrameEnabled = true
                    await processor.processBatchImages()
                    controller.showToast("✓ Đã tạo khung Polaroid EXIF")
                }
            }

            actionButton(title: "Copy OCR", icon: "text.viewfinder") {
                guard let url = controller.selectedURLs.first,
                      let img = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    controller.showToast("Hãy chọn một file ảnh")
                    return
                }
                Task {
                    let text = await VisionOCRHelper.recognizeText(cgImage: img).text.trimmingCharacters(in: .whitespacesAndNewlines)
                    await MainActor.run {
                        if text.isEmpty {
                            controller.showToast("Không nhận diện được chữ")
                        } else {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                            controller.showToast("✓ Đã copy chữ từ ảnh")
                        }
                    }
                }
            }

            actionButton(title: "Vào Khay thả", icon: "tray.and.arrow.down", prominent: true) {
                manager.addDropTrayItems(controller.selectedURLs)
                controller.showToast("✓ Đã đưa \(controller.selectedURLs.count) ảnh vào Khay")
            }

        case .pdf:
            actionButton(title: "Nén PDF", icon: "doc.badge.arrow.up") {
                Task {
                    let processor = MacMediaAndPDFProcessor.shared
                    processor.pdfInputURLs = controller.selectedURLs
                    processor.pdfOperation = .compress
                    await processor.processPDFOperation()
                    controller.showToast("✓ Đã nén tối ưu PDF")
                }
            }

            actionButton(title: "Gộp PDF", icon: "plus.square.on.square") {
                Task {
                    let processor = MacMediaAndPDFProcessor.shared
                    processor.pdfInputURLs = controller.selectedURLs
                    processor.pdfOperation = .merge
                    await processor.processPDFOperation()
                    controller.showToast("✓ Đã gộp các file PDF")
                }
            }

            actionButton(title: "Xuất ảnh", icon: "photo.on.rectangle") {
                Task {
                    let processor = MacMediaAndPDFProcessor.shared
                    if let first = controller.selectedURLs.first {
                        processor.pdfInputURLs = [first]
                        processor.pdfOperation = .pdfToImages
                        await processor.processPDFOperation()
                        controller.showToast("✓ Đã xuất PDF thành ảnh")
                    }
                }
            }

            actionButton(title: "Vào Khay thả", icon: "tray.and.arrow.down", prominent: true) {
                manager.addDropTrayItems(controller.selectedURLs)
                controller.showToast("✓ Đã đưa \(controller.selectedURLs.count) PDF vào Khay")
            }

        case .archives:
            actionButton(title: "Xem nội dung", icon: "eye.fill") {
                if let first = controller.selectedURLs.first {
                    Task {
                        try? await archiver.inspectArchive(url: first)
                        manager.inspectArchiveFile(url: first)
                        controller.showToast("✓ Đang mở Archive Studio")
                    }
                }
            }

            actionButton(title: "Giải nén tại đây", icon: "shippingbox.and.arrow.backward") {
                if let first = controller.selectedURLs.first {
                    Task {
                        do {
                            _ = try await archiver.extractArchive(url: first, createSubfolder: false)
                            controller.showToast("✓ Đã giải nén \(first.lastPathComponent)")
                        } catch {
                            controller.showToast("✕ Không giải nén được \(first.lastPathComponent)")
                        }
                    }
                }
            }

            actionButton(title: "Giải nén thư mục riêng", icon: "folder.badge.plus") {
                if let first = controller.selectedURLs.first {
                    Task {
                        do {
                            _ = try await archiver.extractArchive(url: first, createSubfolder: true)
                            controller.showToast("✓ Đã giải nén vào thư mục riêng")
                        } catch {
                            controller.showToast("✕ Không giải nén được \(first.lastPathComponent)")
                        }
                    }
                }
            }

            actionButton(title: "Vào Khay thả", icon: "tray.and.arrow.down", prominent: true) {
                manager.addDropTrayItems(controller.selectedURLs)
                controller.showToast("✓ Đã đưa file nén vào Khay")
            }

        case .media:
            actionButton(title: "Video Studio Pro", icon: "video.badge.waveform.fill") {
                DemoRecordingController.shared.show()
            }

            actionButton(title: "Tách MP3", icon: "waveform") {
                Task {
                    let processor = MacMediaAndPDFProcessor.shared
                    if let first = controller.selectedURLs.first {
                        processor.mediaInputURL = first
                        processor.mediaOperation = .extractAudioMP3
                        await processor.processMediaOperation()
                        controller.showToast("✓ Đã trích xuất MP3")
                    }
                }
            }

            actionButton(title: "Vào Khay thả", icon: "tray.and.arrow.down", prominent: true) {
                manager.addDropTrayItems(controller.selectedURLs)
                controller.showToast("✓ Đã đưa media vào Khay")
            }

        case .code:
            actionButton(title: "VS Code", icon: "chevron.left.forwardslash.chevron.right", prominent: true) {
                manager.syncFromFinder()
                controller.updateContext()
                manager.openVSCode(at: manager.currentFinderFolder, selectedURLs: manager.currentFinderSelection)
                controller.showToast("✓ Đang mở VS Code")
            }

            actionButton(title: "Terminal", icon: "terminal.fill") {
                manager.syncFromFinder()
                controller.updateContext()
                manager.openTerminal(at: manager.currentFinderFolder)
            }

            menuButton(title: "Copy Path", icon: "doc.on.doc") {
                copyPathMenuItems
            }

            actionButton(title: "Vào Khay thả", icon: "tray.and.arrow.down") {
                manager.addDropTrayItems(controller.selectedURLs)
                controller.showToast("✓ Đã đưa code vào Khay")
            }

        case .folderOrGeneral:
            menuButton(title: "Tạo file", icon: "doc.badge.plus") {
                newFileMenuItems
            }

            menuButton(title: "Copy Path", icon: "doc.on.doc") {
                copyPathMenuItems
            }

            actionButton(
                title: manager.systemSnapshot.showHiddenFiles ? "Ẩn file ẩn" : "Hiện file ẩn",
                icon: manager.systemSnapshot.showHiddenFiles ? "eye.slash.fill" : "eye.fill",
                prominent: manager.systemSnapshot.showHiddenFiles
            ) {
                manager.toggleHiddenFiles()
                controller.showToast(manager.systemSnapshot.showHiddenFiles ? "✓ Đã hiện file ẩn" : "✓ Đã ẩn file ẩn")
            }

            actionButton(title: "VS Code", icon: "chevron.left.forwardslash.chevron.right") {
                manager.syncFromFinder()
                controller.updateContext()
                manager.openVSCode(at: manager.currentFinderFolder, selectedURLs: manager.currentFinderSelection)
                controller.showToast("✓ Đang mở VS Code")
            }

            actionButton(title: "Terminal", icon: "terminal.fill") {
                manager.syncFromFinder()
                controller.updateContext()
                manager.openTerminal(at: manager.currentFinderFolder)
            }

            actionButton(title: "Gom thư mục", icon: "folder.fill.badge.plus") {
                manager.syncFromFinder()
                manager.groupSelectedFilesIntoFolder(named: "ThuMucMoi")
                controller.showToast("✓ Đã gom nhóm file vào thư mục")
            }

            menuButton(title: "Nén file", icon: "doc.zipper") {
                Button("Nén dạng .ZIP") {
                    Task {
                        // Use the selection just read from Finder, not the last polled one.
                        manager.syncFromFinder(announce: false)
                        controller.updateContext()
                        let targets = !controller.selectedURLs.isEmpty ? controller.selectedURLs : [controller.currentFolderURL]
                        do {
                            _ = try await archiver.compress(items: targets, format: .zip)
                            controller.showToast("✓ Đã nén file .ZIP")
                        } catch {
                            controller.showToast("✕ Không nén được file .ZIP")
                        }
                    }
                }
                Button("Nén dung lượng cao .7z") {
                    Task {
                        // Use the selection just read from Finder, not the last polled one.
                        manager.syncFromFinder(announce: false)
                        controller.updateContext()
                        let targets = !controller.selectedURLs.isEmpty ? controller.selectedURLs : [controller.currentFolderURL]
                        do {
                            _ = try await archiver.compress(items: targets, format: .sevenZip)
                            controller.showToast("✓ Đã nén file .7z")
                        } catch {
                            controller.showToast("✕ Không nén được file .7z")
                        }
                    }
                }
            }

            actionButton(title: "Quét đĩa", icon: "chart.pie.fill") {
                Task {
                    await analyzer.analyzeFolderSpace(at: controller.currentFolderURL)
                    controller.showToast("✓ Đã quét dung lượng thư mục")
                }
            }

            if !controller.selectedURLs.isEmpty {
                actionButton(title: "Khay thả", icon: "tray.and.arrow.down", prominent: true) {
                    manager.addDropTrayItems(controller.selectedURLs)
                    controller.showToast("✓ Đã thêm \(controller.selectedURLs.count) mục vào Khay")
                }
            }
        }
    }

    // MARK: - Menu Item Subviews

    @ViewBuilder
    private var newFileMenuItems: some View {
        Button {
            createFile(template: .docx)
        } label: {
            Label("Tài liệu Word (.docx)", systemImage: "doc.text.fill")
        }

        Button {
            createFile(template: .xlsx)
        } label: {
            Label("Bảng tính Excel (.xlsx)", systemImage: "tablecells.fill")
        }

        Button {
            createFile(template: .pptx)
        } label: {
            Label("Bản trình chiếu (.pptx)", systemImage: "rectangle.inset.filled.and.person.filled")
        }

        Divider()

        Button {
            createFile(template: .markdown)
        } label: {
            Label("Ghi chú Markdown (.md)", systemImage: "text.quote")
        }

        Button {
            createFile(template: .txt)
        } label: {
            Label("Văn bản thuần (.txt)", systemImage: "doc.plaintext")
        }

        Divider()

        Button {
            createFile(template: .json)
        } label: {
            Label("Cấu hình JSON (.json)", systemImage: "curlybraces")
        }

        Button {
            createFile(template: .python)
        } label: {
            Label("Python Script (.py)", systemImage: "terminal")
        }

        Button {
            createFile(template: .shell)
        } label: {
            Label("Shell Script (.sh)", systemImage: "apple.terminal")
        }

        Button {
            createFile(template: .swift)
        } label: {
            Label("Swift File (.swift)", systemImage: "swift")
        }
    }

    @ViewBuilder
    private var copyPathMenuItems: some View {
        Button {
            manager.copyFinderPaths(urls: controller.selectedURLs, style: .posix)
            controller.showToast("✓ Đã chép Full POSIX Path")
        } label: {
            Label("Copy Full Path (POSIX)", systemImage: "doc.on.doc")
        }

        Button {
            manager.copyFinderPaths(urls: controller.selectedURLs, style: .terminalEscaped)
            controller.showToast("✓ Đã chép Terminal Path (Có escape \\ )")
        } label: {
            Label("Copy Terminal Path (Có escape \\ )", systemImage: "terminal")
        }

        Button {
            manager.copyFinderPaths(urls: controller.selectedURLs, style: .fileURL)
            controller.showToast("✓ Đã chép File URL (file://)")
        } label: {
            Label("Copy File URL (file://)", systemImage: "link")
        }

        Button {
            manager.copyFinderPaths(urls: controller.selectedURLs, style: .fileNameOnly)
            controller.showToast("✓ Đã chép Tên file")
        } label: {
            Label("Chỉ chép Tên file", systemImage: "character.textbox")
        }
    }

    private func createFile(template: NewFileTemplate) {
        manager.syncFromFinder()
        controller.updateContext()
        if let newURL = manager.createNewFile(template: template, in: manager.currentFinderFolder, revealInFinder: true) {
            controller.showToast("✓ Đã tạo \(newURL.lastPathComponent)")
        }
    }

    // MARK: - UI Action Buttons & Menu Buttons

    private func actionButton(
        title: String,
        icon: String,
        prominent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(prominent ? .white : TransToolsTheme.accent)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(prominent ? .white : Color.primary)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                prominent
                    ? AnyShapeStyle(TransToolsTheme.accent)
                    : AnyShapeStyle(TransToolsTheme.accent.opacity(0.07)),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        prominent
                            ? Color.white.opacity(0.2)
                            : TransToolsTheme.accent.opacity(0.18),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .transToolsButtonCursor()
    }

    private func menuButton<Content: View>(
        title: String,
        icon: String,
        prominent: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(prominent ? .white : TransToolsTheme.accent)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(prominent ? .white : Color.primary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(prominent ? .white.opacity(0.8) : Color.secondary)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                prominent
                    ? AnyShapeStyle(TransToolsTheme.accent)
                    : AnyShapeStyle(TransToolsTheme.accent.opacity(0.07)),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        prominent
                            ? Color.white.opacity(0.2)
                            : TransToolsTheme.accent.opacity(0.18),
                        lineWidth: 1
                    )
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .help(title)
        .transToolsButtonCursor()
    }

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
}
