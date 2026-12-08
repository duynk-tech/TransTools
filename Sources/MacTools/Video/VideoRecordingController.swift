import SharedCore
import AppKit
import AVKit
import ScreenCaptureKit
import SwiftUI

@MainActor final class DemoRecordingController: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = DemoRecordingController()
    @Published var phase: DemoPhase = .idle {
        didSet {
            updateRegionOutline()
            if phase == .editing { installEditorKeyMonitor() } else if phase == .idle { removeEditorKeyMonitor() }
        }
    }
    @Published var sources: [DemoSource] = []
    @Published var selectedSource = ""
    @Published var sourceKind = "window"
    @Published var microphones: [DemoMicrophone] = []
    @Published var microphoneID = ""
    @Published var systemAudio = false
    @Published var microphone = false
    @Published var preview: NSImage?
    @Published var message = ""
    @Published var countdown = 3
    @Published var elapsed: Double = 0
    @Published var projects: [DemoProject] = []
    @Published var project: DemoProject? {
        didSet { if oldValue?.id != project?.id { history.reset() } }
    }
    @Published var player = AVPlayer()
    @Published var playhead: Double = 0
    @Published var exportProgress: Double = 0
    @Published var loading = false
    @Published var customRecordingTitle = ""
    /// While cropping, the preview shows the whole uncropped source so the crop
    /// frame can be drawn over the real pixels it selects.
    @Published var isEditingCrop = false {
        didSet {
            guard oldValue != isEditingCrop, phase == .editing else { return }
            editOperation?.cancel()
            editOperation = Task { await rebuildPreview() }
        }
    }
    @Published var pendingCutStart: Double?
    @Published private(set) var history = DemoEditHistory()
    private var editorKeyMonitor: Any?
    @Published var isPlaying = false
    let store = DemoProjectStore()
    private var capture: DemoCapture?
    private var window: NSWindow?
    private var recordingPanel: NSPanel?
    private var operation: Task<Void, Never>?
    private var sourceMonitor: Task<Void, Never>?
    private var editOperation: Task<Void, Never>?
    private var playerObserver: Any?
    private var baseline: DemoEdits?
    private var hiddenMascot: NSWindow?
    private var samples: [DemoPointerSample] = []
    private var generation = UUID()
    var busy: Bool { [.countdown, .recording, .paused, .finishing].contains(phase) }
    var dirty: Bool { baseline != nil && project?.edits != baseline && project != nil }
    /// Area picked with the region overlay; not part of `sources`, which only lists windows and displays.
    @Published var regionSource: DemoSource?
    private var regionOutline: NSPanel?
    var selected: DemoSource? {
        if let regionSource, regionSource.id == selectedSource { return regionSource }
        return sources.first { $0.id == selectedSource }
    }

    func show() {
        PopupPresentation.beginAction()
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 760), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "Video Studio · Trans Tools"
            window.minSize = NSSize(width: 940, height: 660)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: DemoStudioView(controller: self))
            window.center(); self.window = window
        }
        if [.recording, .paused].contains(phase) { recordingPanel?.orderFrontRegardless(); return }
        if let window {
            PopupPresentation.constrain(window)
            PopupPresentation.registerAction(window)
        }
        window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        projects = store.projects()
        if sources.isEmpty { Task { await refreshSources() } }
    }
    private var livePreviewTask: Task<Void, Never>?

    func startLivePreview() {
        livePreviewTask?.cancel()
        livePreviewTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.phase == .idle, !self.selectedSource.isEmpty else { break }
                await self.refreshPreview()
                try? await Task.sleep(nanoseconds: 380_000_000)
            }
        }
    }

    func stopLivePreview() {
        livePreviewTask?.cancel()
        livePreviewTask = nil
    }

    func refreshSources() async {
        loading = true; defer { loading = false }
        do {
            sources = try await DemoCapture.sources()
            microphones = DemoMicrophones.all()
            if !microphones.contains(where: { $0.id == microphoneID }) { microphoneID = microphones.first?.id ?? "" }
            if !sources.contains(where: { $0.id == selectedSource }), selectedSource != regionSource?.id { selectedSource = "" }
            await refreshPreview()
            startLivePreview()
        } catch { message = "Chưa lấy được nguồn quay. Cho phép Ghi màn hình trong Cài đặt hệ thống, sau đó tải lại. \(error.localizedDescription)" }
    }
    func refreshPreview() async {
        guard let source = selected else { preview = nil; return }
        let token = source.id
        let filter: SCContentFilter
        if let window = source.window { filter = SCContentFilter(desktopIndependentWindow: window) }
        else if let display = source.display { filter = SCContentFilter(display: display, excludingWindows: []) }
        else { return }
        let config = SCStreamConfiguration(); config.width = 640; config.height = 360; config.scalesToFit = true; config.preservesAspectRatio = true
        if let region = source.region, let display = source.display {
            config.sourceRect = ScreenRegionGeometry.sourceRect(for: region, displayFrame: display.frame)
        }
        do { let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            if selectedSource == token { preview = NSImage(cgImage: image, size: .zero) }
        } catch { if selectedSource == token { preview = nil; message = "Chưa xem trước được nguồn quay. Hãy kiểm tra quyền màn hình." } }
    }
    func start() {
        guard !busy, phase != .exporting, let source = selected else { return }
        stopLivePreview()
        message = ""
        phase = .countdown; countdown = 3
        operation = Task {
            if microphone {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard granted else { phase = .idle; message = "Chưa có quyền microphone. Bạn có thể tắt microphone để quay."; return }
                guard !microphoneID.isEmpty else { phase = .idle; message = "Chọn microphone trước khi quay."; return }
            }
            var pointer = CGPreflightListenEventAccess()
            if !pointer { _ = CGRequestListenEventAccess(); pointer = CGPreflightListenEventAccess() }
            if !pointer { message = "Chưa có quyền theo dõi chuột: dùng con trỏ gốc, chưa có zoom tự động/làm mượt." }
            do {
                for remaining in stride(from: 3, through: 1, by: -1) { countdown = remaining; try await Task.sleep(for: .seconds(1)) }
                try Task.checkCancellation()
                let scale = NSScreen.screens.first(where: { screen in
                    let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
                    return displayID == source.display?.displayID || (source.window != nil && CGDisplayBounds(displayID ?? 0).intersects(source.frame))
                })?.backingScaleFactor ?? 2
                let size = DemoGeometry.captureSize(points: source.frame.size, scale: scale)
                let customTitle = customRecordingTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                let initialTitle = customTitle.isEmpty ? source.title : customTitle
                var project = DemoProject(title: initialTitle, width: Int(size.width), height: Int(size.height))
                project.bakedCursor = !pointer; project.hasSystemAudio = systemAudio; project.hasMicrophone = microphone
                try store.save(project); self.project = project
                let capture = DemoCapture(); self.capture = capture
                capture.onError = { [weak self] text in Task { @MainActor in self?.message = text; await self?.finish(interrupted: true) } }
                capture.onProgress = { [weak self] time, _ in Task { @MainActor in self?.elapsed = time } }
                capture.onPreviewImage = { [weak self] cgImage in
                    Task { @MainActor in
                        guard let self, [.recording, .paused].contains(self.phase) else { return }
                        self.preview = NSImage(cgImage: cgImage, size: .zero)
                    }
                }
                if source.display != nil {
                    window?.orderOut(nil)
                }
                try await capture.start(source: source, size: size, folder: store.folder(project.id), systemAudio: systemAudio, microphoneID: microphone ? microphoneID : nil, pointer: pointer)
                self.project?.bakedCursor = !capture.pointerCaptured
                if let current = self.project { try store.save(current) }
                phase = .recording; elapsed = 0
                showRecordingPanel()
                sourceMonitor = Task {
                    var lastCheckpoint: Double = 0
                    while !Task.isCancelled, busy {
                        try? await Task.sleep(for: .seconds(1))
                        guard !Task.isCancelled else { return }
                        do {
                            elapsed = await capture.currentElapsed()
                            if elapsed - lastCheckpoint >= 10, var checkpoint = self.project {
                                checkpoint.duration = elapsed; try store.save(checkpoint); lastCheckpoint = elapsed
                            }
                            let latest = try await DemoCapture.sources()
                            // A region is not in the source list; it lives as long as its display does.
                            let updated = source.region == nil
                                ? latest.first(where: { $0.id == source.id })
                                : latest.first(where: { $0.display?.displayID == source.display?.displayID })
                            guard let updated else { message = "Nguồn quay đã đóng hoặc không còn khả dụng."; await finish(interrupted: true); return }
                            if source.region == nil { capture.updateSourceFrame(updated.frame) }
                            if microphone, !DemoMicrophones.all().contains(where: { $0.id == microphoneID }) { message = "Microphone đã ngắt kết nối."; await finish(interrupted: true); return }
                            let capacity = try store.folder(project.id).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? Int64.max
                            if capacity < 100_000_000 { message = "Ổ đĩa gần đầy. Bản ghi đã được kết thúc an toàn."; await finish(interrupted: true); return }
                        } catch { message = error.localizedDescription; await finish(interrupted: true); return }
                    }
                }
            } catch {
                if error is CancellationError { phase = .idle }
                else { phase = .failed; message = error.localizedDescription }
                self.capture = nil; restoreMascot(); projects = store.projects(); window?.makeKeyAndOrderFront(nil)
            }
        }
    }
    /// Opens the region overlay to choose an area, a window or a screen. With
    /// `startAfter` recording starts right away (menu bar quick action).
    func pickSource(startAfter: Bool) {
        guard !busy, phase != .exporting else {
            if busy { recordingPanel?.orderFrontRegardless() } else { show() }
            return
        }
        Task {
            guard let selection = await ScreenRegionPicker.shared.pick(intent: .record, mode: .area) else { return }
            guard await applySelection(selection) else {
                message = "Không tìm thấy nguồn quay vừa chọn. Hãy thử lại."
                show()
                return
            }
            if startAfter {
                guard confirmDiscard() else { return }
                start()
            } else {
                await refreshPreview()
                startLivePreview()
            }
        }
    }

    func startQuickRecording() { pickSource(startAfter: true) }

    private func applySelection(_ selection: ScreenSelection) async -> Bool {
        guard let latest = try? await DemoCapture.sources() else { return false }
        sources = latest
        if let windowID = selection.windowID, let source = latest.first(where: { $0.window?.windowID == windowID }) {
            sourceKind = "window"; regionSource = nil; selectedSource = source.id
            return true
        }
        guard let displaySource = latest.first(where: { $0.display?.displayID == selection.displayID }),
              let display = displaySource.display else { return false }
        if selection.rect.integral == display.frame.integral {
            sourceKind = "display"; regionSource = nil; selectedSource = displaySource.id
            return true
        }
        let region = DemoSource(id: "region:\(display.displayID)",
                                title: "Vùng \(Int(selection.rect.width))×\(Int(selection.rect.height)) · \(displaySource.title)",
                                display: display, region: selection.rect)
        regionSource = region; sourceKind = "region"; selectedSource = region.id
        return true
    }

    /// Dashed red frame just outside the recorded area while counting down or recording.
    /// It sits outside `sourceRect` and is excluded from sharing, so it never appears in the video.
    private func updateRegionOutline() {
        guard [.countdown, .recording, .paused].contains(phase), let region = selected?.region else {
            regionOutline?.orderOut(nil); regionOutline = nil
            return
        }
        guard regionOutline == nil else { return }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let frame = CGRect(x: region.minX - 4, y: primaryHeight - region.maxY - 4, width: region.width + 8, height: region.height + 8)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.sharingType = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView:
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(Color.red.opacity(0.85), style: StrokeStyle(lineWidth: 2, dash: [7, 4]))
        )
        panel.orderFrontRegardless()
        regionOutline = panel
    }

    func cancelCountdown() { operation?.cancel(); operation = nil; phase = .idle; startLivePreview() }
    func togglePause() {
        guard let capture else { return }
        Task { if phase == .recording { await capture.pause(); phase = .paused } else if phase == .paused { await capture.resume(); phase = .recording } }
    }
    func finish(interrupted: Bool = false) async {
        guard [.recording, .paused].contains(phase), let capture else { return }
        phase = .finishing; sourceMonitor?.cancel(); sourceMonitor = nil
        recordingPanel?.orderOut(nil)
        do {
            let result = try await capture.finish()
            if var project {
                samples = store.samples(project.id)
                project.edits.zooms = DemoMotion.automaticZooms(samples)
                project.duration = result.duration; project.edits.trimEnd = result.duration
                project.interrupted = interrupted; project.stopReason = interrupted ? message : nil; project.droppedFrames = result.droppedFrames; project.hasMicrophone = result.microphoneWritten
                try store.save(project); self.project = project; baseline = project.edits
            }
            self.capture = nil; restoreMascot(); phase = .editing
            customRecordingTitle = ""
            projects = store.projects(); samples = project.map { store.samples($0.id) } ?? []
            show()
            await rebuildPreview(); window?.makeKeyAndOrderFront(nil)
        } catch { self.capture = nil; restoreMascot(); phase = .failed; message = error.localizedDescription; projects = store.projects(); show() }
    }
    private func restoreMascot() { hiddenMascot?.orderFrontRegardless(); hiddenMascot = nil }
    private func showRecordingPanel() {
        if recordingPanel == nil {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.title = "Đang quay Video"
            panel.level = .floating
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: DemoRecordingBar(controller: self))
            if let screen = NSScreen.main?.visibleFrame {
                panel.setFrameOrigin(NSPoint(x: screen.midX - 210, y: screen.maxY - 78))
            } else {
                panel.center()
            }
            recordingPanel = panel
        }
        recordingPanel?.orderFrontRegardless()
    }
    func open(_ item: DemoProject, presentWindow: Bool = true) {
        guard !busy, phase != .exporting, confirmDiscard() else { return }
        editOperation?.cancel(); generation = UUID()
        isEditingCrop = false; pendingCutStart = nil
        player.pause(); project = item; baseline = item.edits; samples = store.samples(item.id); phase = .editing; message = item.interrupted ? (item.stopReason ?? "Bản ghi bị gián đoạn. Đang kiểm tra phần video đã lưu.") : ""
        if presentWindow { show() }
        Task {
            if item.duration <= 0 || item.interrupted {
                do {
                    let asset = AVURLAsset(url: store.folder(item.id).appendingPathComponent("source.mp4"))
                    let duration = try await asset.load(.duration).seconds
                    guard duration.isFinite, duration > 0 else { throw failure("Bản ghi chưa có dữ liệu video hợp lệ.") }
                    project?.duration = duration; project?.edits.trimEnd = duration
                } catch { message = "Không đọc được video gián đoạn. Tệp nguồn vẫn được giữ trong thư mục dự án."; return }
            }
            await rebuildPreview()
            window?.makeKeyAndOrderFront(nil)
        }
    }
    func renameProject(_ item: DemoProject, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updated = item
        updated.title = trimmed
        do {
            try store.save(updated)
            if project?.id == item.id {
                project?.title = trimmed
            }
            projects = store.projects()
            message = "Đã đổi tên Video thành: \(trimmed)"
        } catch {
            message = error.localizedDescription
        }
    }
    func updateCurrentTitle(_ newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var current = project else { return }
        current.title = trimmed
        project = current
        try? store.save(current)
        projects = store.projects()
    }
    func importExternalVideo(presentWindow: Bool = true) {
        guard !busy, phase != .exporting, confirmDiscard() else { return }
        let panel = NSOpenPanel()
        panel.title = "Chọn Video để biên tập (Crop, Cut, Lồng nhạc)"
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .movie]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loading = true
        message = "Đang nhập Video…"
        Task {
            defer { loading = false }
            do {
                let asset = AVURLAsset(url: url)
                guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
                    throw failure("Tệp đã chọn không có luồng hình ảnh hợp lệ.")
                }
                let naturalSize = try await videoTrack.load(.naturalSize)
                let transform = try await videoTrack.load(.preferredTransform)
                let transformed = naturalSize.applying(transform)
                let width = max(2, Int(abs(transformed.width)))
                let height = max(2, Int(abs(transformed.height)))
                let duration = try await asset.load(.duration).seconds
                guard duration.isFinite, duration > 0.1 else {
                    throw failure("Video có thời lượng quá ngắn hoặc không hợp lệ.")
                }
                let audioTracks = try await asset.loadTracks(withMediaType: .audio)
                let baseTitle = url.deletingPathExtension().lastPathComponent
                var newProject = DemoProject(title: baseTitle.isEmpty ? "Video nhập vào" : baseTitle, width: width, height: height)
                newProject.duration = duration
                newProject.interrupted = false
                newProject.bakedCursor = true
                newProject.hasSystemAudio = !audioTracks.isEmpty
                newProject.hasMicrophone = false
                newProject.edits.trimStart = 0
                newProject.edits.trimEnd = duration
                let folder = store.folder(newProject.id)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let destURL = folder.appendingPathComponent("source.mp4")
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.copyItem(at: url, to: destURL)
                try store.save(newProject)
                projects = store.projects()
                open(newProject, presentWindow: presentWindow)
                message = "Đã nhập Video: \(newProject.title)"
            } catch {
                message = "Không thể nhập Video: \(error.localizedDescription)"
            }
        }
    }
    func setEdits(_ value: DemoEdits, recordingUndo: Bool = true) {
        guard phase == .editing, let project else { return }
        var edits = value
        edits.trimStart = max(0, min(edits.trimStart, project.duration - 0.1))
        edits.trimEnd = max(edits.trimStart + 0.1, min(project.duration, edits.trimEnd))
        edits.crop = edits.crop.clamped()
        edits.playbackSpeed = min(2.0, max(0.5, edits.playbackSpeed))
        edits.cuts = edits.cuts.compactMap { cut in
            let s = max(edits.trimStart, min(edits.trimEnd - 0.05, cut.start))
            let e = max(s + 0.05, min(edits.trimEnd, cut.end))
            guard e - s >= 0.05 else { return nil }
            return DemoCutSegment(id: cut.id, start: s, end: e, label: cut.label)
        }.sorted { $0.start < $1.start }
        edits.zooms = edits.zooms.map { zoom in
            var zoom = zoom; zoom.start = max(0, min(project.duration - 0.1, zoom.start)); zoom.end = max(zoom.start + 0.1, min(project.duration, zoom.end)); return zoom
        }
        edits.subtitles = DemoSubtitles.clamped(edits.subtitles, duration: project.duration)
        let previous = self.project?.edits
        if recordingUndo, let previous, previous != edits { history.record(previous) }
        self.project?.edits = edits
        // The crop canvas ignores the crop itself: dragging the frame needs no new preview.
        if isEditingCrop, var unchanged = previous {
            unchanged.crop = edits.crop
            if unchanged == edits { return }
        }
        editOperation?.cancel(); editOperation = Task { try? await Task.sleep(for: .milliseconds(220)); guard !Task.isCancelled else { return }; await rebuildPreview() }
    }

    /// The project as the crop canvas shows it: full source frame, no padding, framing,
    /// zoom or overlay, so normalized crop coordinates line up with what is on screen.
    static func cropCanvas(_ project: DemoProject) -> DemoProject {
        var canvas = project
        canvas.edits.crop = .full
        canvas.edits.padding = 0
        canvas.edits.cornerRadius = 0
        canvas.edits.aspectPreset = "original"
        canvas.edits.originalAspect = true
        canvas.edits.zooms = []
        canvas.edits.automaticZoom = false
        canvas.edits.overlayText = ""
        canvas.edits.shadowOpacity = 0
        canvas.edits.borderOpacity = 0
        canvas.edits.burnSubtitles = false
        return canvas
    }
    func rebuildPreview() async {
        guard let project else { return }
        let token = UUID(); generation = token
        do {
            let shown = isEditingCrop ? Self.cropCanvas(project) : project
            let composition = try await DemoComposition.make(project: shown, samples: samples, folder: store.folder(project.id))
            guard generation == token else { return }
            let position = player.currentTime().seconds
            let item = AVPlayerItem(asset: composition.asset)
            item.videoComposition = composition.video
            item.audioMix = composition.audioMix
            player.pause(); isPlaying = false; player.replaceCurrentItem(with: item)
            await player.seek(to: CMTime(seconds: max(0, min(position.isFinite ? position : 0, composition.asset.duration.seconds)), preferredTimescale: 600))
            if playerObserver == nil {
                playerObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.08, preferredTimescale: 600), queue: .main) { [weak self] time in
                    Task { @MainActor in
                        guard let self, let current = self.project else { return }
                        self.isPlaying = self.player.rate > 0.01
                        let kept = DemoTimeMap.keptRanges(duration: current.duration, edits: current.edits)
                        self.playhead = DemoTimeMap.sourceTime(
                            forCompositionTime: time.seconds,
                            keptRanges: kept,
                            speed: current.edits.playbackSpeed
                        )
                    }
                }
            }
        } catch { message = error.localizedDescription }
    }
    func undoEdit() {
        guard let current = project?.edits, let previous = history.undo(current: current) else { return }
        setEdits(previous, recordingUndo: false)
    }

    func redoEdit() {
        guard let current = project?.edits, let next = history.redo(current: current) else { return }
        setEdits(next, recordingUndo: false)
    }

    /// Sets the trim in or out point at the playhead (keys I and O).
    func setTrim(atPlayhead isStart: Bool) {
        guard var edits = project?.edits else { return }
        if isStart { edits.trimStart = playhead } else { edits.trimEnd = playhead }
        setEdits(edits)
    }

    func setPlaybackRate(_ rate: Float) {
        guard project != nil else { return }
        if rate < 0, player.currentItem?.canPlayReverse != true {
            stepBy(seconds: -1)
            return
        }
        player.rate = rate
        isPlaying = rate != 0
    }

    /// Editor shortcuts that would fight with typing are ignored while a text field has focus.
    private func installEditorKeyMonitor() {
        guard editorKeyMonitor == nil else { return }
        editorKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleEditorKey(event) ? nil : event
        }
    }

    private func removeEditorKeyMonitor() {
        if let editorKeyMonitor { NSEvent.removeMonitor(editorKeyMonitor) }
        editorKeyMonitor = nil
    }

    private func handleEditorKey(_ event: NSEvent) -> Bool {
        guard phase == .editing, project != nil, let eventWindow = event.window else { return false }
        let embeddedVisible = eventWindow === MacToolsAppState.shared.mainWindow && MacToolsAppState.shared.selectedDashboardTab == 9
        guard eventWindow === window || embeddedVisible else { return false }
        if eventWindow.firstResponder is NSText { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (key, flags) {
        case ("z", [.command]): undoEdit(); return true
        case ("z", [.command, .shift]): redoEdit(); return true
        case ("e", [.command]): export(); return true
        default: break
        }
        guard flags.subtracting(.shift).isEmpty else { return false }
        switch event.keyCode {
        case 123: stepBy(seconds: flags.contains(.shift) ? -1 : -1.0 / 30); return true
        case 124: stepBy(seconds: flags.contains(.shift) ? 1 : 1.0 / 30); return true
        default: break
        }
        guard flags.isEmpty else { return false }
        switch key {
        case "j": setPlaybackRate(-1)
        case "k": player.pause(); isPlaying = false
        case "l": setPlaybackRate(player.rate >= 1 ? min(2, player.rate * 2) : 1)
        case "i": setTrim(atPlayhead: true)
        case "o": setTrim(atPlayhead: false)
        case "c": if pendingCutStart == nil { markCutStart() } else { commitCutEnd() }
        case "r": isEditingCrop.toggle()
        default: return false
        }
        return true
    }

    func togglePlayPause() {
        guard project != nil else { return }
        if player.rate > 0.01 {
            player.pause()
            isPlaying = false
        } else {
            if let duration = player.currentItem?.duration.seconds,
               duration.isFinite,
               player.currentTime().seconds >= duration - 0.08 {
                player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            StudioMusicLibrary.shared.stopPreview()
            player.play()
            isPlaying = true
        }
    }
    func stepBy(seconds: Double) {
        guard let project else { return }
        player.pause()
        isPlaying = false
        let target = max(project.edits.trimStart, min(project.edits.trimEnd > 0 ? project.edits.trimEnd : project.duration, playhead + seconds))
        seekToSourceTime(target)
    }
    func resetEdits() {
        guard var project else { return }
        var fresh = DemoEdits()
        fresh.trimStart = 0
        fresh.trimEnd = project.duration
        if !project.bakedCursor {
            fresh.zooms = DemoMotion.automaticZooms(samples)
        }
        project.edits = fresh
        pendingCutStart = nil
        isEditingCrop = false
        setEdits(fresh)
        message = "Đã đặt lại toàn bộ thông số chỉnh sửa về mặc định."
    }
    func exportCurrentFrameSnapshot() {
        guard let project else { return }
        player.pause()
        isPlaying = false
        let sourceURL = store.folder(project.id).appendingPathComponent("source.mp4")
        let asset = AVURLAsset(url: sourceURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let targetTime = CMTime(seconds: max(0, playhead), preferredTimescale: 600)
        do {
            let cgFrame = try generator.copyCGImage(at: targetTime, actualTime: nil)
            let settings = DemoRenderSettings(project: project, samples: samples, folder: store.folder(project.id))
            let renderedCI = DemoRenderer.render(CIImage(cgImage: cgFrame), time: playhead, settings: settings)
            let context = CIContext(options: [.cacheIntermediates: false])
            guard let outCG = context.createCGImage(renderedCI, from: CGRect(origin: .zero, size: settings.size)) else {
                message = "Không thể kết xuất ảnh chụp khung hình."
                return
            }
            let rep = NSBitmapImageRep(cgImage: outCG)
            guard let pngData = rep.representation(using: .png, properties: [:]) else { return }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            let sanitized = project.title.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
            panel.nameFieldStringValue = String(format: "%@ - Frame %.1fs.png", sanitized.isEmpty ? "Video Studio" : sanitized, playhead)
            if panel.runModal() == .OK, let dest = panel.url {
                try pngData.write(to: dest, options: .atomic)
                message = "Đã lưu ảnh chụp khung hình Studio: \(dest.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            }
        } catch {
            message = "Không thể chụp khung hình: \(error.localizedDescription)"
        }
    }
    func seekToSourceTime(_ sourceTime: Double) {
        guard let project else { return }
        let clamped = max(0, min(project.duration, sourceTime))
        playhead = clamped
        let kept = DemoTimeMap.keptRanges(duration: project.duration, edits: project.edits)
        let compTime = DemoTimeMap.compositionTime(forSourceTime: clamped, keptRanges: kept, speed: project.edits.playbackSpeed)
        player.seek(to: CMTime(seconds: max(0, compTime), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func markCutStart() {
        guard let project else { return }
        pendingCutStart = max(project.edits.trimStart, min(project.edits.trimEnd, playhead))
        message = String(format: "Đã đánh dấu đầu đoạn cắt tại %.1fs. Di chuyển thanh trượt đến điểm cuối rồi bấm 'Cắt bỏ đoạn này'.", pendingCutStart ?? 0)
    }
    func commitCutEnd() {
        guard var project, let startMark = pendingCutStart else { return }
        let endMark = max(project.edits.trimStart, min(project.edits.trimEnd, playhead))
        let lower = min(startMark, endMark)
        let upper = max(startMark, endMark)
        guard upper - lower >= 0.1 else {
            message = "Khoảng cắt phải dài ít nhất 0.1 giây."
            return
        }
        let seg = DemoCutSegment(start: lower, end: upper, label: "Đoạn cắt #\(project.edits.cuts.count + 1)")
        project.edits.cuts.append(seg)
        pendingCutStart = nil
        setEdits(project.edits)
        message = String(format: "Đã cắt bỏ đoạn %.1fs – %.1fs", lower, upper)
    }
    func cutAroundPlayhead(duration: Double = 2.0) {
        guard var project else { return }
        let center = max(project.edits.trimStart, min(project.edits.trimEnd, playhead))
        let half = duration / 2
        let lower = max(project.edits.trimStart, center - half)
        let upper = min(project.edits.trimEnd, center + half)
        guard upper - lower >= 0.1 else { return }
        project.edits.cuts.append(DemoCutSegment(start: lower, end: upper, label: "Đoạn cắt #\(project.edits.cuts.count + 1)"))
        setEdits(project.edits)
        message = String(format: "Đã cắt nhanh đoạn %.1fs – %.1fs", lower, upper)
    }
    func removeCut(_ id: UUID) {
        guard var project else { return }
        project.edits.cuts.removeAll { $0.id == id }
        setEdits(project.edits)
    }
    func clearAllCuts() {
        guard var project else { return }
        project.edits.cuts.removeAll()
        pendingCutStart = nil
        setEdits(project.edits)
    }
    func applyCropPreset(_ preset: String) {
        guard var project else { return }
        switch preset {
        case "center80":
            project.edits.crop = DemoCropRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
        case "noBars":
            project.edits.crop = DemoCropRect(x: 0.0, y: 0.04, width: 1.0, height: 0.90)
        case "leftHalf":
            project.edits.crop = DemoCropRect(x: 0.0, y: 0.0, width: 0.5, height: 1.0)
        case "rightHalf":
            project.edits.crop = DemoCropRect(x: 0.5, y: 0.0, width: 0.5, height: 1.0)
        default:
            project.edits.crop = .full
        }
        setEdits(project.edits)
    }
    func setAspectPreset(_ preset: String) {
        guard var project else { return }
        project.edits.aspectPreset = preset
        project.edits.originalAspect = (preset == "original")
        setEdits(project.edits)
    }
    func chooseBackgroundMusic() {
        let panel = NSOpenPanel()
        panel.title = "Chọn nhạc nền (MP3, M4A, WAV)"
        panel.allowedContentTypes = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importBackgroundMusic(url)
    }
    func importBackgroundMusic(_ sourceURL: URL, title: String? = nil) {
        guard var project else { return }
        do {
            let resolvedTitle = StudioMusicLibrary.shared.resolvedTitle(for: sourceURL, explicitTitle: title)
            let managedURL = try StudioMusicLibrary.shared.importFile(sourceURL, title: resolvedTitle)
            let ext = managedURL.pathExtension.isEmpty ? (sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension) : managedURL.pathExtension
            let name = "bgm-\(UUID().uuidString).\(ext)"
            let dest = store.folder(project.id).appendingPathComponent(name)
            try FileManager.default.copyItem(at: managedURL, to: dest)
            try StudioMusicLibrary.writeProvenance(source: managedURL, destination: dest)
            project.edits.bgmFileName = name
            project.edits.bgmDisplayName = resolvedTitle
            setEdits(project.edits)
            message = "Đã lồng nhạc nền: \(resolvedTitle)"
        } catch {
            message = "Không thể thêm nhạc nền: \(error.localizedDescription)"
        }
    }
    func removeBackgroundMusic() {
        guard var project else { return }
        project.edits.bgmFileName = nil
        project.edits.bgmDisplayName = nil
        setEdits(project.edits)
        message = "Đã gỡ nhạc nền."
    }
    func save() {
        guard let project else { return }
        do { try store.save(project); baseline = project.edits; projects = store.projects(); message = "Đã lưu dự án Video trên máy." }
        catch { message = error.localizedDescription }
    }
    func exitEditor() {
        if dirty { save() }
        player.pause()
        editOperation?.cancel()
        isEditingCrop = false
        pendingCutStart = nil
        phase = .idle
        project = nil
        baseline = nil
        projects = store.projects()
        Task {
            await refreshSources()
            startLivePreview()
        }
    }
    func newRecording() { guard confirmDiscard(), phase != .exporting else { return }; editOperation?.cancel(); generation = UUID(); isEditingCrop = false; pendingCutStart = nil; player.pause(); project = nil; baseline = nil; phase = .idle; Task { await refreshSources() } }
    func addZoom() {
        guard var project, !project.bakedCursor else { return }
        let time = min(max(project.edits.trimStart, playhead), project.edits.trimEnd - 0.1)
        let point = DemoMotion.pointer(at: time, samples: samples)
        project.edits.zooms.append(DemoZoom(start: time, end: min(project.duration, time+2), x: point?.x ?? 0.5, y: point?.y ?? 0.5))
        setEdits(project.edits)
    }
    func chooseBackground() {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.png, .jpeg, .heic],
            allowsMultiple: false,
            message: "Chọn ảnh nền cho video",
            prompt: "Chọn ảnh",
            preferredFolder: .pictures
        )
        guard panel.runModal() == .OK, let url = panel.url, var project else { return }
        StudioFilePicker.rememberDirectory(from: [url])
        do {
            let name = "background-\(UUID().uuidString).\(url.pathExtension)"
            try FileManager.default.copyItem(at: url, to: store.folder(project.id).appendingPathComponent(name))
            project.edits.backgroundImage = name; project.edits.background = "image"; setEdits(project.edits)
        } catch { message = error.localizedDescription }
    }
    func export() {
        guard phase == .editing, let project else { return }
        let sanitized = project.title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let defaultName = sanitized.isEmpty ? "Video Studio.mp4" : (sanitized.lowercased().hasSuffix(".mp4") ? sanitized : "\(sanitized).mp4")
        let panel = NSSavePanel(); panel.allowedContentTypes = [.mpeg4Movie]; panel.nameFieldStringValue = defaultName
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        phase = .exporting; exportProgress = 0; player.pause()
        operation = Task {
            let temporary = store.folder(project.id).appendingPathComponent("export-\(UUID().uuidString).mp4")
            defer { try? FileManager.default.removeItem(at: temporary); phase = .editing }
            do {
                let composition = try await DemoComposition.make(project: project, samples: samples, folder: store.folder(project.id))
                try await DemoExporter.export(composition, to: temporary) { [weak self] value in Task { @MainActor in self?.exportProgress = value } }
                try Task.checkCancellation()
                if FileManager.default.fileExists(atPath: destination.path) { _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary) }
                else { try FileManager.default.moveItem(at: temporary, to: destination) }
                message = "Đã xuất MP4: \(destination.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([destination])
            } catch is CancellationError { message = "Đã hủy xuất. Dự án vẫn được giữ." }
            catch { message = error.localizedDescription }
        }
    }
    func cancelExport() { operation?.cancel() }
    func reveal(_ item: DemoProject) { NSWorkspace.shared.activateFileViewerSelecting([store.folder(item.id)]) }
    func delete(_ item: DemoProject) {
        guard !busy, phase != .exporting else { return }
        let alert = NSAlert(); alert.messageText = "Chuyển dự án Video vào Thùng rác?"; alert.informativeText = "Bao gồm video nguồn và thiết lập chỉnh sửa. Có thể khôi phục từ Thùng rác."; alert.addButton(withTitle: "Chuyển vào Thùng rác"); alert.addButton(withTitle: "Hủy")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do { try FileManager.default.trashItem(at: store.folder(item.id), resultingItemURL: nil); if project?.id == item.id { player.pause(); project = nil; baseline = nil; phase = .idle }; projects = store.projects() }
        catch { message = error.localizedDescription }
    }
    func confirmTermination() -> Bool {
        guard phase != .exporting else { message = "Chờ xuất video xong hoặc hủy xuất trước khi thoát."; show(); return false }
        return confirmDiscard()
    }
    private func confirmDiscard() -> Bool {
        guard dirty else { return true }
        let alert = NSAlert(); alert.messageText = "Lưu thay đổi của Video?"; alert.addButton(withTitle: "Lưu"); alert.addButton(withTitle: "Bỏ thay đổi"); alert.addButton(withTitle: "Hủy")
        let choice = alert.runModal()
        if choice == .alertFirstButtonReturn { save(); return !dirty }
        if choice == .alertSecondButtonReturn {
            if let baseline { project?.edits = baseline; Task { await rebuildPreview() } }
            return true
        }
        return false
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if busy {
            let alert = NSAlert(); alert.messageText = "Đang quay Video"; alert.addButton(withTitle: "Tiếp tục quay"); alert.addButton(withTitle: "Kết thúc")
            if alert.runModal() == .alertSecondButtonReturn { if phase == .countdown { cancelCountdown() } else { Task { await finish() } } }
            return false
        }
        guard phase != .exporting else { message = "Hủy xuất hoặc chờ xuất xong trước khi đóng."; return false }
        guard confirmDiscard() else { return false }; player.pause(); return true
    }
    private func failure(_ text: String) -> NSError { NSError(domain: "DemoStudio", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
}
