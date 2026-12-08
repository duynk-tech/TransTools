import SharedCore
import AppKit
import AVFoundation
import Combine
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The reel projects and which one is open in the editor.
@MainActor
final class ReelLibrary: ObservableObject {
    static let shared = ReelLibrary()
    @Published private(set) var projects: [ReelProject] = []
    @Published var open: ReelEditorModel?
    let store: ReelStore

    init(store: ReelStore = .standard) {
        self.store = store
        projects = store.load()
    }

    func reload() { projects = store.load() }

    @discardableResult
    func create(with urls: [URL] = []) -> ReelEditorModel {
        var project = ReelProject()
        project.title = "Reel \(projects.count + 1)"
        let model = ReelEditorModel(project: project, store: store)
        model.saveNow()
        reload()
        open = model
        if !urls.isEmpty { model.add(urls) }
        return model
    }

    func edit(_ project: ReelProject) { open = ReelEditorModel(project: project, store: store) }

    func close() {
        open?.saveNow()
        guard open?.saveState.hasError != true else { return }
        open = nil
        reload()
    }

    func duplicate(_ project: ReelProject) {
        var copy = project
        copy.id = UUID()
        copy.title = project.title + " (bản sao)"
        copy.createdAt = Date(); copy.updatedAt = Date()
        try? store.save(copy)
        reload()
    }

    func rename(_ project: ReelProject, to title: String) {
        var renamed = project
        renamed.title = title.trimmingCharacters(in: .whitespaces).isEmpty ? project.title : title
        renamed.updatedAt = Date()
        try? store.save(renamed)
        reload()
    }

    /// Moves the project folder to the Trash (sources are never touched).
    func trash(_ project: ReelProject) {
        try? FileManager.default.trashItem(at: store.folder(project.id), resultingItemURL: nil)
        reload()
    }
}

/// One reel open in the editor: edits, undo, preview player, thumbnails and export.
@MainActor
final class ReelEditorModel: ObservableObject {
    @Published private(set) var saveState: ReelSaveState = .saved
    @Published var project: ReelProject { didSet { projectChanged(from: oldValue) } }
    @Published var selectedClip: UUID? { didSet { if selectedClip != nil { selectedLayer = nil } } }
    @Published var selectedLayer: UUID?
    @Published var selectedText: UUID? { didSet { if selectedText != nil { selectedLayer = nil } } }
    @Published private(set) var currentTime = 0.0
    @Published private(set) var isPlaying = false
    @Published private(set) var previewError: String?
    @Published private(set) var thumbnails: [UUID: [NSImage]] = [:]
    @Published private(set) var analysing: Set<UUID> = []
    @Published private(set) var autoDirecting = false
    @Published private(set) var exportProgress: Double?
    @Published var exportMessage: String?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    /// Length of each video source, for the trim limits.
    @Published var sourceDurations: [String: Double] = [:]

    func recordSourceDuration(_ length: Double, for path: String) {
        guard length.isFinite && length > 0 else { return }
        sourceDurations[path] = length
    }

    @Published private(set) var textDraft: ReelText?
    private var textGestureID: UUID?
    private var textGestureCancelled = false
    func beginTextGesture(_ id: UUID) {
        guard project.texts.first(where: { $0.id == id })?.locked != true else { return }
        if textGestureID != id {
            player.pause()
            textGestureID = id; textGestureCancelled = false
            textDraft = project.texts.first { $0.id == id }
        }
    }
    func commitTextGesture() {
        defer { textGestureID = nil; textGestureCancelled = false }
        guard !textGestureCancelled else { textDraft = nil; return }
        guard let draft = textDraft, let index = project.texts.firstIndex(where: { $0.id == draft.id }) else { textDraft = nil; return }
        textDraft = nil
        lastUndoMark = .distantPast
        project.texts[index] = draft
        lastUndoMark = .distantPast
    }
    func cancelTextGesture() { textGestureCancelled = true; textDraft = nil }

    @Published var smartDraft: ReelProject?
    /// The most recent exported MP4 (used by the social publish hub).
    @Published var lastExport: ReelLastExport?
    @Published var showingSocialPublish = false
    @Published var targetDuration: ReelTargetDuration = .seconds30
    /// Visual scene understanding and template recommendations generated via Apple Vision / Apple Intelligence.
    @Published private(set) var visualProfile: ReelVisualProjectProfile? = nil
    private var visionAnalysisTask: Task<Void, Never>?
    @Published private(set) var isProcessing: Bool = false
    @Published private(set) var processingTitle: String = ""
    @Published private(set) var processingStatus: String = ""
    @Published private(set) var processingProgress: Double? = nil

    func setProcessing(_ active: Bool, title: String = "", status: String = "", progress: Double? = nil) {
        isProcessing = active
        processingTitle = title
        processingStatus = status
        processingProgress = progress
    }

    func cancelCurrentOperation() {
        cancelSmartBuild()
        cancelExport()
        isProcessing = false
        autoDirecting = false
        directingStatus = ""
        exportProgress = nil
    }

    @Published private(set) var proxyStatus = ""
    @Published private(set) var directingStatus = ""
    @Published var snapping = true
    @Published private(set) var musicBeats: [Double] = []
    @Published private(set) var musicWaveform: [Float] = []
    private var editingRevision = 0
    private var draftRevision = 0
    private var directingTask: Task<Void, Never>?
    private var directingGeneration = UUID()
    private var transaction: ReelProject?
    private var timelineCancelled = false
    @discardableResult func beginTimelineGesture() -> Bool {
        guard !timelineCancelled else { return false }
        guard transaction == nil else { return true }
        player.pause(); StudioMusicLibrary.shared.stopPreview(); saveTask?.cancel(); previewTask?.cancel(); previewTask = nil; transaction = project
        return true
    }
    func endTimelineGesture() {
        defer { timelineCancelled = false }
        guard let baseline = transaction else { return }
        transaction = nil
        guard baseline != project else { return }
        undoStack.append(baseline); redoStack.removeAll(); lastUndoMark = .distantPast
        canUndo = true; canRedo = false; scheduleSave(); rebuildPreview(after: 0)
        if baseline.music?.path != project.music?.path { loadMusicAnalysis() }
    }
    func cancelTimelineGesture() {
        guard let baseline = transaction else { return }
        transaction = nil; timelineCancelled = true; applyingHistory = true; project = baseline; applyingHistory = false
    }
    func cancelSmartBuild() {
        if autoDirecting { setProcessing(false) }
        directingGeneration = UUID(); directingTask?.cancel(); directingTask = nil
        autoDirecting = false; directingStatus = ""; smartDraft = nil
    }
    func applySmartDraft() {
        guard let draft = smartDraft else { return }
        smartDraft = nil
        _ = beginTimelineGesture()
        project = draft
        endTimelineGesture()
        selectedClip = draft.clips.first?.id; selectedText = nil; selectedLayer = nil
        for clip in draft.compositionClips { loadThumbnails(clip); loadDuration(clip) }
        saveNow()
        seek(to: 0)
        exportMessage = "✓ Đã áp dụng bản dựng vào Reel."
        player.play()
    }
    func addOverlay(_ source: ReelClip) {
        if duration <= 0.15 {
            add([source.url])
            exportMessage = "✓ Đã thêm \(source.url.lastPathComponent) vào cảnh chính."
            return
        }
        var clip = source
        clip.id = UUID()
        clip.transition = .cut
        clip.subjectLock = false
        clip.viewport = ReelViewport(x: 0.55, y: 0.05, width: 0.4, height: 0.4)
        let targetDuration = min(3.0, max(1.5, source.outputDuration > 0.1 ? source.outputDuration : 3.0))
        let start: Double
        if currentTime + 0.5 >= duration {
            start = max(0, duration - targetDuration)
        } else {
            start = currentTime
        }
        clip.inPoint = 0
        clip.outPoint = targetDuration * max(clip.speed, 0.1)

        // Ensure overlay asset is stored permanently in the project media folder
        let mediaFolder = store.folder(project.id).appendingPathComponent("media", isDirectory: true)
        try? FileManager.default.createDirectory(at: mediaFolder, withIntermediateDirectories: true)
        let isTemp = clip.path.contains("/var/folders/") || clip.path.contains("/tmp/") || clip.path.contains("/private/")
        if isTemp || clip.kind == .photo {
            let destName = "\(UUID().uuidString)-\(clip.url.lastPathComponent.isEmpty ? "overlay.jpg" : clip.url.lastPathComponent)"
            let dest = mediaFolder.appendingPathComponent(destName)
            if !FileManager.default.fileExists(atPath: dest.path), (try? FileManager.default.copyItem(at: clip.url, to: dest)) != nil {
                clip.path = dest.path
                clip.bookmark = ReelSource.bookmark(for: dest)
            }
        }

        let overlay = ReelOverlay(clip: clip, start: start)
        _ = beginTimelineGesture()
        project.overlays.append(overlay)
        endTimelineGesture()
        loadThumbnails(clip); loadDuration(clip)
        selectedLayer = overlay.id
        selectedClip = nil
        selectedText = nil
        seek(to: min(duration, start + 0.05))
        saveNow()
        exportMessage = "✓ Đã thêm lớp phủ: \(clip.url.lastPathComponent)"
    }
    func removeOverlay(_ id: UUID) {
        _ = beginTimelineGesture()
        project.overlays.removeAll { $0.id == id }
        endTimelineGesture()
        if selectedLayer == id { selectedLayer = nil }
        exportMessage = "✓ Đã xóa lớp phủ."
    }
    func chooseMedia(preferred: StudioDefaultFolder? = nil) {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.movie, .video, .image, .audio],
            allowsMultiple: true,
            message: "Chọn video, ảnh hoặc nhạc để thêm vào reel",
            prompt: "Thêm tư liệu",
            preferredFolder: preferred
        )
        guard panel.runModal() == .OK else { return }
        StudioFilePicker.rememberDirectory(from: panel.urls)
        add(panel.urls)
    }

    func importPhotosPickerItems(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let folder = self.store.folder(self.project.id).appendingPathComponent("media", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var urls: [URL] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let dest = folder.appendingPathComponent("photo-\(UUID().uuidString).jpg")
                    try? data.write(to: dest)
                    urls.append(dest)
                }
            }
            if !urls.isEmpty {
                self.add(urls)
            }
        }
    }

    func chooseOverlay() {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.image, .movie, .video, .quickTimeMovie],
            allowsMultiple: true,
            message: "Chọn ảnh hoặc video phủ lên cảnh chính",
            prompt: "Thêm lớp phủ"
        )
        guard panel.runModal() == .OK else { return }
        StudioFilePicker.rememberDirectory(from: panel.urls)
        let mediaFolder = store.folder(project.id).appendingPathComponent("media", isDirectory: true)
        try? FileManager.default.createDirectory(at: mediaFolder, withIntermediateDirectories: true)

        for url in panel.urls {
            let photo = UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
            let isTemp = url.path.contains("/var/folders/") || url.path.contains("/tmp/") || url.path.contains("/private/")
            let effectiveURL: URL
            if photo || isTemp {
                let dest = mediaFolder.appendingPathComponent("\(UUID().uuidString)-\(url.lastPathComponent)")
                if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
                    effectiveURL = dest
                } else {
                    effectiveURL = url
                }
            } else {
                effectiveURL = url
            }
            addOverlay(ReelClip(kind: photo ? .photo : .video, path: effectiveURL.path, bookmark: ReelSource.bookmark(for: effectiveURL)))
        }
    }
    static let musicLayerID = UUID(uuidString: "A9F79DC3-1660-4770-AB0D-010000000001")!
    func chooseVoiceover(role: ReelAudioLayer.Role = .voiceover) {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.audio, UTType("public.mp3") ?? .audio, UTType("public.audio") ?? .audio],
            allowsMultiple: false,
            message: role == .music ? "Chọn file nhạc bổ sung" : "Chọn file thu âm hoặc giọng đọc",
            prompt: "Chọn file",
            preferredFolder: .downloads
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }
        StudioFilePicker.rememberDirectory(from: [url])
        Task { [weak self] in
            guard let self else { return }
            do {
                let resolvedTitle = StudioMusicLibrary.shared.resolvedTitle(for: url)
                let managed = try StudioMusicLibrary.shared.importFile(url, title: resolvedTitle)
                let destination = self.store.folder(self.project.id).appendingPathComponent("voice-" + UUID().uuidString + "." + managed.pathExtension)
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: managed, to: destination)
                var audio = ReelMusic(path: destination.path, title: resolvedTitle)
                audio.volume = 1; audio.fade = false
                let length = try await AVURLAsset(url: destination).load(.duration).seconds
                guard length.isFinite, length > 0 else { return }
                audio.endOffset = length
                self.sourceDurations[destination.path] = length
                let startPos = min(self.currentTime, max(0, self.duration - 1.0))
                let newLayer = ReelAudioLayer(audio: audio, start: startPos, role: role)
                _ = self.beginTimelineGesture()
                self.project.voiceovers.append(newLayer)
                self.endTimelineGesture()
                self.selectedLayer = newLayer.id
                self.selectedClip = nil
                self.selectedText = nil
                self.seek(to: startPos)
                self.exportMessage = role == .music ? "✓ Đã thêm lớp nhạc: \(audio.title)" : "✓ Đã thêm giọng đọc: \(audio.title)"
            } catch { self.exportMessage = "Không thêm được âm thanh: \(error.localizedDescription)" }
        }
    }
    func ungroupSelected() {
        let targetIndex: Int?
        if let id = selectedClip {
            targetIndex = project.clips.firstIndex { $0.id == id }
        } else if let id = selectedLayer, let overlay = project.overlays.first(where: { $0.id == id }), let anchor = overlay.anchorClipID {
            targetIndex = project.clips.firstIndex { $0.id == anchor }
        } else {
            targetIndex = clipIndex(at: currentTime)
        }
        guard let index = targetIndex else {
            exportMessage = "Chọn nhóm ảnh hoặc lớp ghép để tách."
            return
        }
        _ = beginTimelineGesture()
        project = ReelTimelineEngine.ungroup(project, at: index)
        endTimelineGesture()
        selectedClip = project.clips.indices.contains(index) ? project.clips[index].id : nil
        selectedLayer = nil
        exportMessage = "✓ Đã tách nhóm ảnh về từng cảnh đơn."
    }
    func collageSelected(count: Int) {
        var targetIndex = selectedIndex ?? clipIndex(at: currentTime)
        if let index = targetIndex, index + count > project.clips.count {
            let fallbackStart = max(0, project.clips.count - count)
            if project.clips[fallbackStart..<project.clips.count].allSatisfy({ $0.kind == .photo }) {
                targetIndex = fallbackStart
            }
        }
        guard let index = targetIndex else {
            exportMessage = "Chọn một ảnh trên timeline để ghép."
            return
        }
        guard index + count <= project.clips.count else {
            exportMessage = "Cần ít nhất \(count) ảnh liên tiếp để ghép."
            return
        }
        let slice = project.clips[index..<(index+count)]
        if slice.contains(where: { $0.kind != .photo }) {
            exportMessage = "Ghép ảnh chỉ áp dụng cho các ảnh liên tiếp, không ghép video."
            return
        }
        _ = beginTimelineGesture()
        project = ReelTimelineEngine.collage(project, indices: Array(index..<(index+count)))
        endTimelineGesture()
        selectedClip = project.clips.indices.contains(index) ? project.clips[index].id : nil
        exportMessage = "✓ Đã ghép \(count) ảnh thành bố cục đa khung hình."
    }

    func applyPhotoTemplate(_ template: ReelPhotoTemplate) {
        guard !project.clips.isEmpty else {
            exportMessage = "Thêm ảnh vào dự án trước khi áp dụng mẫu dựng."
            return
        }
        autoDirecting = true
        directingStatus = "Đang dựng theo mẫu \(template.title)…"
        setProcessing(
            true,
            title: "Mẫu dựng: \(template.shortTitle)",
            status: "Đang phân tích bố cục, nhịp điệu và thời lượng \(targetDuration.shortTitle)…"
        )
        directingGeneration = UUID()
        let gen = directingGeneration
        let snapshot = project
        let targetSec = targetDuration.targetSeconds
        directingTask?.cancel()
        directingTask = Task { [weak self] in
            let draft = await ReelAutoDirector.buildPhotoTemplate(
                from: snapshot,
                template: template,
                targetDuration: targetSec,
                allowCloud: false
            )
            guard !Task.isCancelled, let self, self.directingGeneration == gen else { return }
            self.autoDirecting = false
            self.directingStatus = ""
            self.setProcessing(false)
            self.smartDraft = draft
            self.draftRevision = self.editingRevision
            self.exportMessage = "✓ Đã tạo bản nháp mẫu \(template.shortTitle). Bấm 'Áp dụng bản dựng' để xem ngay."
        }
    }

    func muteAllOriginalAudio() {
        _ = beginTimelineGesture()
        for i in project.clips.indices { project.clips[i].muted = true }
        for i in project.overlays.indices { project.overlays[i].clip.muted = true }
        endTimelineGesture()
        exportMessage = "✓ Đã tắt âm thanh gốc toàn bộ clip."
    }
    func loadMusicAnalysis() {
        guard let music = project.music else { musicWaveform = []; return }
        let path = music.path
        waveformTask?.cancel()
        waveformTask = Task { [weak self] in
            let values = await ReelWaveform.read(music.url)
            let beats = await ReelAutoDirector.musicBeats(music)
            let length = try? await AVURLAsset(url: music.url).load(.duration).seconds
            guard !Task.isCancelled, let self, self.project.music?.path == path else { return }
            self.musicWaveform = values; self.musicBeats = beats
            if let length, length.isFinite { self.sourceDurations[path] = length }
        }
    }

    let player = AVPlayer()
    private let director: (ReelProject, ReelVibe, Double?) async -> ReelProject
    private let store: ReelStore
    private var undoStack: [ReelProject] = []
    private var redoStack: [ReelProject] = []
    private var lastUndoMark = Date.distantPast
    private var applyingHistory = false
    private var silentChange = false
    private var saveTask: Task<Void, Never>?
    private var proxyTask: Task<Void, Never>?
    private var proxyKey = ""
    private var previewSettings: ReelRenderSettings?
    private var duckingTask: Task<Void, Never>?
    private var duckingKey = ""
    private var waveformTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    private var timeObserver: Any?
    private var rateObserver: NSKeyValueObservation?

    init(project: ReelProject, store: ReelStore, director: @escaping (ReelProject, ReelVibe, Double?) async -> ReelProject = { await ReelAutoDirector.build(from: $0, vibe: $1, targetDuration: $2, allowCloud: false) }) {
        self.project = project
        self.store = store
        self.director = director
        if !project.clips.isEmpty {
            self.targetDuration = ReelTargetDuration.suggest(for: project.clips)
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.currentTime = time.seconds.isFinite ? time.seconds : 0 }
        }
        rateObserver = player.observe(\.rate) { [weak self] player, _ in
            let playing = player.rate != 0
            Task { @MainActor in self?.isPlaying = playing }
        }
        rebuildPreview(after: 0)
        if let music = project.music {
            let asset = AVURLAsset(url: music.url)
            let d = Double(CMTimeGetSeconds(asset.duration))
            if d.isFinite && d > 0.05 { sourceDurations[music.path] = d }
        }
        for clip in project.clips { loadThumbnails(clip); loadDuration(clip) }
        for overlay in project.overlays { loadThumbnails(overlay.clip); loadDuration(overlay.clip) }
        analyseMissingFocus()
        loadMusicAnalysis()
        triggerVisionAnalysis()
    }

    convenience init(
        project: ReelProject,
        store: ReelStore,
        director: @escaping (ReelProject, ReelVibe) async -> ReelProject
    ) {
        self.init(project: project, store: store, director: { p, v, _ in await director(p, v) })
    }

    deinit {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
    }

    var duration: Double { project.duration }
    var timelineDuration: Double {
        max(
            duration,
            project.voiceovers.map { $0.start + max(0, ($0.audio.endOffset ?? duration) - $0.audio.startOffset) }.max() ?? 0,
            project.effectiveOverlays.map { $0.start + $0.clip.outputDuration }.max() ?? 0
        )
    }

    func sourceDuration(_ clip: ReelClip) -> Double? { sourceDurations[clip.path] }

    private func loadDuration(_ clip: ReelClip) {
        guard clip.kind == .video, sourceDurations[clip.path] == nil else { return }
        Task { [weak self] in
            if let length = try? await AVURLAsset(url: clip.url).load(.duration).seconds { self?.sourceDurations[clip.path] = length }
        }
    }
    var selected: ReelClip? { project.clips.first { $0.id == selectedClip } }
    var selectedIndex: Int? { project.clips.firstIndex { $0.id == selectedClip } }

    // MARK: Edits

    private func projectChanged(from old: ReelProject) {
        guard old != project else { return }
        if !silentChange { editingRevision += 1 }
        if transaction != nil {
            if old.overlays != project.overlays {
                previewSettings?.updatePlacements(project.effectiveOverlays.map(\.clip))
                if let item = player.currentItem, let video = item.videoComposition { item.videoComposition = video.copy() as? AVVideoComposition }
            }
            return
        }
        if !applyingHistory && !silentChange {
            // A drag or slider within 0.6 s is one undo step.
            if Date().timeIntervalSince(lastUndoMark) > 0.6 {
                undoStack.append(old)
                if undoStack.count > 80 { undoStack.removeFirst() }
                redoStack.removeAll()
            }
            lastUndoMark = Date()
        }
        canUndo = !undoStack.isEmpty; canRedo = !redoStack.isEmpty
        scheduleSave()
        if Self.affectsPicture(old, project) { rebuildPreview(after: 0.25) }
    }

    /// The title and text overlays do not require rebuilding the AVPlayerItem because
    /// the interactive editor canvas renders texts & stickers live at 60fps.
    private static func affectsPicture(_ a: ReelProject, _ b: ReelProject) -> Bool {
        var a = a, b = b
        a.title = ""; b.title = ""; a.updatedAt = .distantPast; b.updatedAt = .distantPast
        a.texts = []; b.texts = []
        a.aiSummary = nil; b.aiSummary = nil
        return a != b
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(project)
        applyingHistory = true; project = previous; applyingHistory = false
        canUndo = !undoStack.isEmpty; canRedo = !redoStack.isEmpty
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(project)
        applyingHistory = true; project = next; applyingHistory = false
        canUndo = !undoStack.isEmpty; canRedo = !redoStack.isEmpty
    }

    func update(_ id: UUID, _ change: (inout ReelClip) -> Void) {
        guard let index = project.clips.firstIndex(where: { $0.id == id }) else { return }
        guard !project.clips[index].locked, !timelineCancelled else { return }
        change(&project.clips[index])
    }

    func updateText(_ id: UUID, _ change: (inout ReelText) -> Void) {
        guard project.texts.first(where: { $0.id == id })?.locked != true else { return }
        if textGestureID == id && textGestureCancelled { return }
        if var draft = textDraft, draft.id == id {
            change(&draft); textDraft = draft; return
        }
        guard let index = project.texts.firstIndex(where: { $0.id == id }) else { return }
        change(&project.texts[index])
    }

    /// Videos and photos become clips at the end; an audio file becomes the music.
    /// Import never starts AI or replaces the current edit; direction is an explicit action.
    func add(_ urls: [URL]) {
        let wasEmpty = project.clips.isEmpty
        Task { @MainActor [weak self] in
            guard let self else { return }
            let mediaFolder = self.store.folder(self.project.id).appendingPathComponent("media", isDirectory: true)
            try? FileManager.default.createDirectory(at: mediaFolder, withIntermediateDirectories: true)
            var addedMusicTitles: [String] = []

            for url in urls {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }

                let ext = url.pathExtension.lowercased()
                let type = UTType(filenameExtension: ext)
                let isAudio = type?.conforms(to: .audio) == true || ["mp3", "m4a", "wav", "aac", "aiff", "flac"].contains(ext)
                let isPhoto = type?.conforms(to: .image) == true || ["jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "tiff", "tif", "bmp"].contains(ext)
                let isVideo = type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true || ["mov", "mp4", "m4v"].contains(ext)

                if isAudio {
                    let musicTitle = StudioMusicLibrary.shared.resolvedTitle(for: url)
                    self.setMusic(url, title: musicTitle)
                    addedMusicTitles.append(musicTitle)
                } else if isPhoto {
                    // Copy photo to project media folder for permanent retention
                    let cleanFilename = url.lastPathComponent.isEmpty ? "photo.jpg" : url.lastPathComponent
                    let destName = "\(UUID().uuidString)-\(cleanFilename)"
                    let destURL = mediaFolder.appendingPathComponent(destName)
                    let effectiveURL: URL
                    if (try? FileManager.default.copyItem(at: url, to: destURL)) != nil {
                        effectiveURL = destURL
                    } else {
                        effectiveURL = url
                    }
                    self.append(ReelClip(kind: .photo, path: effectiveURL.path, bookmark: ReelSource.bookmark(for: effectiveURL), inPoint: 0, outPoint: 3))
                } else if isVideo {
                    let length = (try? await AVURLAsset(url: url).load(.duration).seconds) ?? 0
                    guard length > 0.2 else { continue }
                    let isTemp = url.path.contains("/var/folders/") || url.path.contains("/tmp/") || url.path.contains("/private/")
                    let effectiveURL: URL
                    if isTemp {
                        let cleanFilename = url.lastPathComponent.isEmpty ? "video.mp4" : url.lastPathComponent
                        let destName = "\(UUID().uuidString)-\(cleanFilename)"
                        let destURL = mediaFolder.appendingPathComponent(destName)
                        if (try? FileManager.default.copyItem(at: url, to: destURL)) != nil {
                            effectiveURL = destURL
                        } else {
                            effectiveURL = url
                        }
                    } else {
                        effectiveURL = url
                    }
                    // Long videos start with their first 15 s; the trim handles pick another part.
                    self.append(ReelClip(kind: .video, path: effectiveURL.path, bookmark: ReelSource.bookmark(for: effectiveURL), inPoint: 0, outPoint: min(length, 15)))
                }
            }
            if !self.project.clips.isEmpty {
                let suggested = ReelTargetDuration.suggest(for: self.project.clips)
                self.applyTargetDuration(suggested, silent: true)
            }
            self.saveNow()
            self.rebuildPreview(after: 0.05)
            self.triggerVisionAnalysis()
            if !addedMusicTitles.isEmpty && urls.count == addedMusicTitles.count {
                self.exportMessage = "✓ Đã nhập nhạc nền: \(addedMusicTitles.joined(separator: ", "))"
            } else if wasEmpty, !self.project.clips.isEmpty {
                let suggested = ReelTargetDuration.suggest(for: self.project.clips)
                self.exportMessage = "Đã thêm tư liệu · Tổng thời lượng tự cân chỉnh: \(String(format: "%.0f", self.duration))s (Gợi ý \(suggested.shortTitle))."
            } else if !urls.isEmpty {
                let suggested = ReelTargetDuration.suggest(for: self.project.clips)
                self.exportMessage = "✓ Đã lưu \(urls.count) tư liệu · Tổng thời lượng Reel: \(String(format: "%.0f", self.duration))s (\(suggested.shortTitle))."
            }
        }
    }

    /// Immediately applies a target total duration (`15s`, `30s`, `60s`, `120s`, or `.auto`)
    /// across the entire Reel by keeping video durations and distributing the remaining time across photos.
    func applyTargetDuration(_ duration: ReelTargetDuration, silent: Bool = false) {
        targetDuration = duration
        guard !project.clips.isEmpty else { return }
        let effectiveTarget: Double
        if let target = duration.targetSeconds {
            effectiveTarget = target
        } else {
            let suggested = ReelTargetDuration.suggest(for: project.clips)
            effectiveTarget = suggested.targetSeconds ?? 30.0
        }
        setTotalReelDuration(effectiveTarget, updatePreset: false, silent: silent)
    }

    /// Immediately scales the total Reel duration to `totalSeconds` across all clips in the project.
    /// Video clips retain their natural duration while photos automatically adjust to fill the remaining time
    /// (or if the reel is video-only, scales unlocked video clip speeds/outPoints to fit).
    func setTotalReelDuration(_ totalSeconds: Double, updatePreset: Bool = true, silent: Bool = false) {
        guard !project.clips.isEmpty else { return }
        let clampedTotal = max(3.0, min(300.0, totalSeconds))
        if updatePreset {
            if abs(clampedTotal - 15) < 0.8 { targetDuration = .seconds15 }
            else if abs(clampedTotal - 30) < 0.8 { targetDuration = .seconds30 }
            else if abs(clampedTotal - 60) < 0.8 { targetDuration = .seconds60 }
            else if abs(clampedTotal - 120) < 0.8 { targetDuration = .seconds120 }
        }

        let unlockedPhotoIndices = project.clips.indices.filter { project.clips[$0].kind == .photo && !project.clips[$0].locked }
        if !unlockedPhotoIndices.isEmpty {
            let fixedTime = project.clips.enumerated().reduce(0.0) { acc, pair in
                unlockedPhotoIndices.contains(pair.offset) ? acc : acc + pair.element.outputDuration
            }
            let remaining = max(Double(unlockedPhotoIndices.count) * 0.4, clampedTotal - fixedTime)
            let perPhoto = min(30.0, max(0.4, (remaining / Double(unlockedPhotoIndices.count) * 100).rounded() / 100))

            for idx in unlockedPhotoIndices {
                let speed = max(0.1, project.clips[idx].speed)
                project.clips[idx].inPoint = 0
                project.clips[idx].outPoint = perPhoto * speed
            }
        } else {
            let unlockedVideoIndices = project.clips.indices.filter { !project.clips[$0].locked }
            let currentTotal = max(0.1, project.duration)
            let ratio = clampedTotal / currentTotal
            for idx in unlockedVideoIndices {
                let clip = project.clips[idx]
                let sourceMax = sourceDuration(clip) ?? clip.outPoint
                let desiredSpan = max(0.3, (clip.outPoint - clip.inPoint) * ratio)
                if clip.inPoint + desiredSpan <= sourceMax {
                    project.clips[idx].outPoint = clip.inPoint + desiredSpan
                } else {
                    project.clips[idx].outPoint = sourceMax
                    let rawSpan = max(0.2, sourceMax - clip.inPoint)
                    let desiredOutDur = max(0.3, clip.outputDuration * ratio)
                    project.clips[idx].speed = min(4.0, max(0.25, rawSpan / desiredOutDur))
                }
            }
        }

        // Sync anchored collage overlays to their parent clip's updated start and duration
        let starts = project.clipStarts
        for i in project.overlays.indices {
            if let anchorID = project.overlays[i].anchorClipID,
               let clipIdx = project.clips.firstIndex(where: { $0.id == anchorID }),
               starts.indices.contains(clipIdx) {
                project.overlays[i].start = starts[clipIdx]
                project.overlays[i].clip.inPoint = 0
                project.overlays[i].clip.outPoint = project.clips[clipIdx].outputDuration * max(0.1, project.overlays[i].clip.speed)
            }
        }

        // Keep background music range aligned with the updated total Reel duration when unlocked
        if let music = project.music, !music.locked {
            let sourceLen = sourceDurations[music.path] ?? max(clampedTotal, music.endOffset ?? clampedTotal)
            if sourceLen > 0.5 {
                let newEnd = min(sourceLen, music.startOffset + project.duration)
                if newEnd > music.startOffset + 0.5 {
                    project.music?.endOffset = newEnd
                }
            }
        }

        if currentTime > project.duration {
            seek(to: max(0, project.duration - 0.1))
        }
        if !silent {
            let photoCount = unlockedPhotoIndices.count
            if photoCount > 0 {
                let perPhoto = project.clips[unlockedPhotoIndices[0]].outputDuration
                exportMessage = String(format: "✓ Tổng thời lượng Reel: %.1fs (%.1fs / ảnh)", project.duration, perPhoto)
            } else {
                exportMessage = String(format: "✓ Đã đặt tổng thời lượng Reel: %.1fs", project.duration)
            }
            scheduleSave()
            rebuildPreview(after: 0.05)
        }
    }

    /// Uses Apple Intelligence Vision & audio beat/speech recognition to assemble or re-assemble
    /// the reel into a complete editable project (one undo step).
    func buildFromBrief(_ brief: ReelCreativeBrief, duration: ReelTargetDuration) {
        guard !autoDirecting, !project.clips.isEmpty else { return }
        let brief = brief.normalized
        guard !brief.goal.isEmpty else { return }
        project.creativeBrief = brief
        targetDuration = duration
        smartBuild(vibe: brief.vibe)
    }

    func smartBuild(vibe: ReelVibe = .auto, initialBuild: Bool = false) {
        guard !project.clips.isEmpty, !autoDirecting, exportProgress == nil, !isProcessing else { return }
        autoDirecting = true; directingStatus = "Đang phân tích cảnh và âm thanh…"
        setProcessing(
            true,
            title: "Dựng Reel thông minh",
            status: "Đang nhận diện chủ thể, phân tích nhịp điệu và phân bổ thời lượng (\(targetDuration.shortTitle))…"
        )
        player.pause(); smartDraft = nil
        let snapshot = project
        let revision = editingRevision
        let token = UUID(); directingGeneration = token
        let build = director
        let targetSec = targetDuration.targetSeconds
        directingTask = Task { [weak self] in
            var built = await build(snapshot, vibe, targetSec)
            guard let self, !Task.isCancelled, self.directingGeneration == token else { return }
            do {
                self.directingStatus = "Đang kiểm tra bản dựng…"
                built = try await ReelDraftValidator.prepare(built, original: snapshot)
                if let brief = snapshot.creativeBrief { built = brief.constrain(built, original: snapshot) }
                built.storyReview = ReelStoryReview.make(draft: built, original: snapshot)
                guard !Task.isCancelled, self.directingGeneration == token else { return }
                // A concurrent manual edit invalidates the captured context.
                guard self.editingRevision == revision else {
                    self.exportMessage = "Timeline đã thay đổi. Hãy tạo bản nháp lại để giữ các chỉnh sửa mới."
                    self.autoDirecting = false
                    self.setProcessing(false)
                    return
                }
                self.draftRevision = revision
                self.smartDraft = built
                self.exportMessage = "✓ Đã tạo bản nháp với thời lượng \(targetDuration.shortTitle). Bấm 'Áp dụng bản dựng' để xem ngay."
            } catch { if !Task.isCancelled { self.exportMessage = error.localizedDescription } }
            self.autoDirecting = false; self.directingStatus = ""
            self.setProcessing(false)
        }
    }

    /// Detects the primary face, person, or subject in every clip and locks them to the exact same
    /// canvas position `(targetX, targetY)` and normalized height (`zoom`) for a "1 góc · nhiều cảnh" Match-Cut.
    func alignSubjectsForMatchCut(pace: ReelMatchCutPace = .fast) {
        guard !project.clips.isEmpty, !autoDirecting else { return }
        guard !project.clips.contains(where: \.locked) else { exportMessage = "Hãy mở khóa các cảnh trước khi canh chủ thể."; return }
        autoDirecting = true; directingStatus = "Đang canh chủ thể…"
        setProcessing(
            true,
            title: "1 Góc · Nhiều Cảnh (Match-Cut)",
            status: "Đang nhận diện khuôn mặt, chủ thể và khóa vị trí trên toàn bộ clip…"
        )
        player.pause()
        let snapshot = project
        let revision = editingRevision
        let token = UUID(); directingGeneration = token
        directingTask = Task { [weak self] in
            let beatStep: Double? = if pace == .beatSync, snapshot.music != nil {
                await ReelAutoDirector.analyzeAudio(snapshot.music).beatStep
            } else {
                nil
            }
            let (aligned, count) = await ReelReframer.alignSubjects(in: snapshot, pace: pace, beatStep: beatStep)
            // Cancelled or superseded work never touches the project.
            guard let self, !Task.isCancelled, self.directingGeneration == token else { return }
            self.autoDirecting = false; self.directingStatus = ""
            self.setProcessing(false)
            guard self.editingRevision == revision else {
                self.exportMessage = "Timeline đã thay đổi trong lúc canh chủ thể. Hãy chạy lại."
                return
            }
            self.lastUndoMark = .distantPast
            var updated = aligned
            let summary = "Canh chủ thể bằng Vision: \(count)/\(updated.clips.count) cảnh cùng chiều cao & vị trí (\(pace.shortTitle))"
            updated.aiSummary = summary
            self.project = updated
            self.lastUndoMark = .distantPast
            self.saveNow()
            self.exportMessage = summary
        }
    }

    /// Top AI-recommended templates based on current media clips analyzed via Apple Vision / Apple Intelligence.
    var suggestedTemplates: [ReelPhotoTemplate] {
        if let profile = visualProfile, !profile.topSuggestedTemplates.isEmpty {
            return profile.topSuggestedTemplates
        }
        return ReelAutoDirector.suggestedTemplates(for: project)
    }

    /// Triggers an asynchronous Apple Intelligence scene classification and template scoring pass across all project clips.
    func triggerVisionAnalysis() {
        guard !project.clips.isEmpty else {
            visualProfile = nil
            return
        }
        visionAnalysisTask?.cancel()
        let clips = project.clips
        let title = project.title
        visionAnalysisTask = Task { [weak self] in
            let profile = await ReelVisionIntelligence.shared.analyzeProject(clips: clips, title: title)
            guard !Task.isCancelled, let self else { return }
            await MainActor.run {
                self.visualProfile = profile
                if self.project.suggestedMusicCategory == nil || self.project.suggestedMusicCategory?.isEmpty == true {
                    self.project.suggestedMusicCategory = profile.suggestedMusicVibe
                }
            }
        }
    }

    /// Applies a smart mix of transitions across all clips in the project.
    func applySmartTransitions(mode: String = "auto") {
        guard project.clips.count >= 2 else { return }
        lastUndoMark = .distantPast
        project = ReelAutoDirector.applySmartTransitions(to: project, mode: mode)
        lastUndoMark = .distantPast
        saveNow()
        let modeName: String = switch mode {
        case "cinema": "Điện ảnh & Ánh sáng"
        case "dynamic": "Chuyển động Camera"
        case "trend": "Xu hướng & Glitch"
        default: "Tự động đa dạng"
        }
        exportMessage = "✓ Đã phối chuyển cảnh (\(modeName)) cho toàn bộ Reel"
    }

    /// Toggles live Before/After original media comparison in the preview compositor.
    func setBypassEffects(_ bypass: Bool) {
        previewSettings?.bypassEffects = bypass
        // Trigger a non-destructive frame redraw at the current playhead
        if !isPlaying {
            let t = player.currentTime()
            player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    /// Unlocks subject lock on all clips and restores smooth camera motion.
    func unlockAllSubjects() {
        lastUndoMark = .distantPast
        for idx in project.clips.indices {
            project.clips[idx].subjectLock = false
            project.clips[idx].zoom = 1.0
            project.clips[idx].panX = 0
            project.clips[idx].panY = 0
        }
        exportMessage = "Đã mở khóa chủ thể — trở về lia khung tự nhiên"
    }

    private func append(_ clip: ReelClip) {
        project.clips.append(clip)
        if selectedClip == nil { selectedClip = clip.id }
        loadThumbnails(clip)
        loadDuration(clip)
        analyseFocus(clip.id)
    }

    func setMusic(_ sourceURL: URL, title: String? = nil) {
        do {
            let resolvedTitle = StudioMusicLibrary.shared.resolvedTitle(for: sourceURL, explicitTitle: title)
            let managedURL = try StudioMusicLibrary.shared.importFile(sourceURL, title: resolvedTitle)
            let folder = store.folder(project.id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let ext = managedURL.pathExtension.isEmpty ? sourceURL.pathExtension : managedURL.pathExtension
            let destination = folder.appendingPathComponent("music-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: managedURL, to: destination)
            try StudioMusicLibrary.writeProvenance(source: managedURL, destination: destination)

            let asset = AVURLAsset(url: destination)
            let durationSeconds: Double
            let syncDuration = Double(CMTimeGetSeconds(asset.duration))
            if syncDuration.isFinite && syncDuration > 0.05 {
                durationSeconds = syncDuration
            } else {
                durationSeconds = 30.0
            }
            sourceDurations[destination.path] = durationSeconds

            var music = ReelMusic(path: destination.path, bookmark: ReelSource.bookmark(for: destination), title: resolvedTitle)
            music.startOffset = 0
            music.endOffset = min(30.0, durationSeconds)
            project.music = music
            selectedLayer = Self.musicLayerID
            selectedClip = nil
            selectedText = nil
            exportMessage = "✓ Đã nhập nhạc nền: \(resolvedTitle)"
            saveNow()

            let path = destination.path
            Task { [weak self] in
                if let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0.05 {
                    await MainActor.run {
                        guard let self, self.project.music?.path == path else { return }
                        self.sourceDurations[path] = length
                        if let currentEnd = self.project.music?.endOffset, currentEnd <= 30.01 {
                            self.project.music?.endOffset = min(30.0, length)
                        }
                        self.saveNow()
                    }
                }
                await MainActor.run { self?.loadMusicAnalysis() }
            }
        } catch { exportMessage = "Không thêm được nhạc: \(error.localizedDescription)" }
    }

    func removeSelected() {
        if let id = selectedLayer {
            if id == Self.musicLayerID, project.music?.locked != true { project.music = nil; selectedLayer = nil; return }
            if let layer = project.overlays.first(where: { $0.id == id }), !layer.clip.locked { project.overlays.removeAll { $0.id == id } }
            if let layer = project.voiceovers.first(where: { $0.id == id }), !layer.audio.locked { project.voiceovers.removeAll { $0.id == id } }
            selectedLayer = nil; return
        }
        if let id = selectedText {
            guard project.texts.first(where: { $0.id == id })?.locked != true else { return }
            project.texts.removeAll { $0.id == id }
            selectedText = nil
        } else if let index = selectedIndex {
            guard !project.clips[index].locked else { return }
            project.clips.remove(at: index)
            selectedClip = project.clips.indices.contains(index) ? project.clips[index].id : project.clips.last?.id
            triggerVisionAnalysis()
        }
    }

    func duplicateSelected() {
        if let id = selectedLayer {
            if id == Self.musicLayerID, let music = project.music, !music.locked {
                let layer = ReelAudioLayer(audio: music, role: .music); project.voiceovers.append(layer); selectedLayer = layer.id; return
            }
            if var layer = project.effectiveOverlays.first(where: { $0.id == id }), !layer.clip.locked {
                layer.id = UUID(); layer.clip.id = UUID(); layer.anchorClipID = nil
                project.overlays.append(layer); selectedLayer = layer.id
            } else if var layer = project.voiceovers.first(where: { $0.id == id }), !layer.audio.locked {
                layer.id = UUID(); project.voiceovers.append(layer); selectedLayer = layer.id
            }
            return
        }
        if let id = selectedText, let index = project.texts.firstIndex(where: { $0.id == id }) {
            duplicateText(id, at: index)
            return
        }
        guard let index = selectedIndex else { return }
        guard !project.clips[index].locked else { return }
        var copy = project.clips[index]
        copy.id = UUID()
        project.clips.insert(copy, at: index + 1)
        thumbnails[copy.id] = thumbnails[project.clips[index].id]
        selectedClip = copy.id
    }

    func duplicateText(_ id: UUID, at existingIndex: Int? = nil) {
        guard let index = existingIndex ?? project.texts.firstIndex(where: { $0.id == id }) else { return }
        guard !project.texts[index].locked else { return }
        var copy = project.texts[index]
        copy.id = UUID()
        copy.y = min(0.88, max(0.10, copy.y + 0.07))
        project.texts.insert(copy, at: index + 1)
        selectedText = copy.id
        selectedClip = nil
    }

    func move(_ id: UUID, to target: Int) {
        guard let from = project.clips.firstIndex(where: { $0.id == id }) else { return }
        guard !project.clips[from].locked, !timelineCancelled else { return }
        let low = min(from, target), high = min(project.clips.count-1, max(from, target))
        guard !project.clips[low...high].contains(where: \.locked) else { return }
        let clip = project.clips.remove(at: from)
        project.clips.insert(clip, at: min(max(0, target), project.clips.count))
    }

    /// Clip on screen at `time` (the later one during a transition).
    func clipIndex(at time: Double) -> Int? {
        let starts = project.clipStarts
        return project.clips.indices.last { starts[$0] <= time + 0.0001 && time < starts[$0] + project.clips[$0].outputDuration }
            ?? (project.clips.isEmpty ? nil : project.clips.count - 1)
    }

    /// Splits the clip under the playhead in two (S).
    func splitAtPlayhead() {
        if let id = selectedLayer {
            beginTimelineGesture(); defer { endTimelineGesture() }
            if id == Self.musicLayerID, let music = project.music, !music.locked, let end = music.endOffset {
                let split = music.startOffset + currentTime
                guard split > music.startOffset+0.15, split < end-0.15 else { return }
                var second = music; second.startOffset = split; second.loops = false
                project.music?.endOffset = split; project.music?.loops = false
                project.voiceovers.append(ReelAudioLayer(audio: second, start: currentTime, role: .music)); return
            }
            if let i = project.overlays.firstIndex(where: { $0.id == id }) {
                let original = project.effectiveOverlays[i]
                guard !original.clip.locked else { return }
                let split = original.clip.inPoint + (currentTime-original.start)*original.clip.speed
                guard split > original.clip.inPoint+0.15, split < original.clip.outPoint-0.15 else { return }
                var second = original; second.id = UUID(); second.clip.id = UUID(); second.clip.inPoint = split; second.start = currentTime; second.anchorClipID = nil
                project.overlays[i] = original; project.overlays[i].clip.outPoint = split; project.overlays[i].anchorClipID = nil
                project.overlays.append(second)
            } else if let i = project.voiceovers.firstIndex(where: { $0.id == id }) {
                let original = project.voiceovers[i]
                guard !original.audio.locked, let end = original.audio.endOffset else { return }
                let split = original.audio.startOffset + currentTime-original.start
                guard split > original.audio.startOffset+0.15, split < end-0.15 else { return }
                var second = original; second.id = UUID(); second.audio.startOffset = split; second.start = currentTime
                project.voiceovers[i].audio.endOffset = split; project.voiceovers.append(second)
            }
            return
        }
        let time = currentTime
        guard let index = clipIndex(at: time) else { return }
        let clip = project.clips[index]
        guard !clip.locked else { return }
        let source = clip.inPoint + (time - project.clipStarts[index]) * clip.speed
        guard source > clip.inPoint + 0.2, source < clip.outPoint - 0.2 else { return }
        var second = clip
        second.id = UUID()
        second.inPoint = source
        second.transition = .cut
        project.clips[index].outPoint = source
        project.clips.insert(second, at: index + 1)
        thumbnails[second.id] = thumbnails[clip.id]
        selectedClip = second.id
    }

    func addText(style: String, iconSymbol: String? = nil) {
        let placeholder = switch style {
        case "tiktok": "Điểm nhấn không thể bỏ lỡ"
        case "caption": "Chú thích cảnh"
        case "label": "NHÃN NỔI BẬT"
        case "neon": "Đêm Rực Rỡ"
        case "pop3d": "CỰC ĐỈNH!"
        case "cinema": "Khoảnh khắc đáng nhớ"
        case "minimal": "Góc nhỏ bình yên"
        default: "Câu mở đầu gây chú ý"
        }
        let defaultY = switch style {
        case "caption", "cinema", "minimal": 0.74
        case "label": 0.16
        default: 0.22
        }
        let defaultFont: ReelFontDesign = switch style {
        case "cinema": .serif
        case "pop3d": .condensed
        case "minimal": .system
        default: .rounded
        }
        let text = ReelText(
            text: placeholder,
            start: min(currentTime, max(0, duration - 1)),
            duration: style == "hook" ? 2.5 : 3.0,
            style: style,
            x: 0.5,
            y: defaultY,
            fontDesign: defaultFont,
            iconSymbol: iconSymbol
        )
        project.texts.append(text)
        selectedText = text.id
        selectedClip = nil
    }

    func addCallout(_ preset: ReelCalloutPreset) {
        let text = ReelText(
            text: preset.defaultText,
            start: min(currentTime, max(0, duration - 1)),
            duration: 3.0,
            style: preset.style,
            x: 0.5,
            y: preset.y,
            fontDesign: .rounded,
            textColorHex: preset.textColorHex,
            bgColorHex: preset.bgColorHex,
            animation: .pop,
            iconSymbol: preset.iconSymbol
        )
        project.texts.append(text)
        selectedText = text.id
        selectedClip = nil
    }

    func addStandaloneSymbol(_ symbol: String) {
        let text = ReelText(
            text: "",
            start: min(currentTime, max(0, duration - 1)),
            duration: 2.8,
            style: "hook",
            x: 0.5,
            y: 0.45,
            scale: 1.0,
            animation: .bounce,
            iconSymbol: symbol
        )
        project.texts.append(text)
        selectedText = text.id
        selectedClip = nil
    }

    func addStickerImage(from url: URL) {
        let text = ReelText(
            text: "",
            start: min(currentTime, max(0, duration - 1)),
            duration: 3.0,
            style: "hook",
            x: 0.5,
            y: 0.48,
            scale: 1.0,
            animation: .pop,
            stickerPath: url.path,
            stickerBookmark: ReelSource.bookmark(for: url),
            stickerOutline: true
        )
        project.texts.append(text)
        selectedText = text.id
        selectedClip = nil
    }

    @discardableResult
    func pasteStickerFromClipboard() -> Bool {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first,
           UTType(filenameExtension: first.pathExtension.lowercased())?.conforms(to: .image) == true {
            addStickerImage(from: first)
            return true
        }
        guard let image = NSImage(pasteboard: pb),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return false }
        let stickersDir = store.folder(project.id).appendingPathComponent("stickers", isDirectory: true)
        try? FileManager.default.createDirectory(at: stickersDir, withIntermediateDirectories: true)
        let fileURL = stickersDir.appendingPathComponent("sticker-\(UUID().uuidString.prefix(8)).png")
        do {
            try png.write(to: fileURL, options: .atomic)
            addStickerImage(from: fileURL)
            return true
        } catch {
            return false
        }
    }

    // MARK: Preview

    func rebuildPreview(after delay: Double) {
        previewTask?.cancel()
        let snapshot = project
        previewTask = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, let self else { return }
            guard !snapshot.clips.isEmpty else {
                self.player.replaceCurrentItem(with: nil); self.previewError = nil; return
            }
            do {
                let previewProject = await ReelPreviewProxy.shared.readyProject(snapshot)
                let composition = try await ReelComposition.make(project: previewProject, scale: 0.5, burnTexts: false)
                guard !Task.isCancelled else { return }
                self.previewSettings = composition.settings
                let item = AVPlayerItem(asset: composition.asset)
                item.videoComposition = composition.video
                item.audioMix = composition.audioMix
                item.audioTimePitchAlgorithm = .spectral
                let time = self.player.currentTime()
                let wasPlaying = self.isPlaying
                self.player.replaceCurrentItem(with: item)
                await self.player.seek(to: min(time, composition.asset.duration), toleranceBefore: .zero, toleranceAfter: .zero)
                if wasPlaying { self.player.play() }
                self.previewError = nil
                self.prepareSpeechDucking(snapshot)
                self.prepareProxies(snapshot)
            } catch {
                self.previewError = error.localizedDescription
            }
        }
    }

    private func prepareProxies(_ snapshot: ReelProject) {
        let clips = snapshot.compositionClips.filter { $0.kind == .video }
        let key = clips.map(ReelPreviewProxy.key).joined(separator: ";")
        guard !clips.isEmpty, proxyKey != key else { return }
        proxyKey = key; proxyTask?.cancel()
        proxyTask = Task { [weak self] in
            for (index, clip) in clips.enumerated() {
                guard !Task.isCancelled else { return }
                self?.proxyStatus = "Chuẩn bị preview \(index+1)/\(clips.count)"
                do { try await ReelPreviewProxy.shared.build(clip) }
                catch is CancellationError { return }
                catch { /* Original media remains the fallback. */ }
            }
            guard let self, !Task.isCancelled, self.proxyKey == key else { return }
            self.proxyStatus = ""; self.rebuildPreview(after: 0)
        }
    }
    func stopBackgroundEditing() {
        previewTask?.cancel()
        proxyTask?.cancel(); proxyTask = nil; proxyKey = ""; proxyStatus = ""
        duckingTask?.cancel(); duckingTask = nil; duckingKey = ""
        waveformTask?.cancel(); cancelSmartBuild()
    }

    private func prepareSpeechDucking(_ snapshot: ReelProject) {
        guard snapshot.music?.duckUnderSpeech == true || snapshot.voiceovers.contains(where: { $0.role == .music && $0.audio.duckUnderSpeech }) else { return }
        let sources = snapshot.compositionClips.filter { $0.kind == .video && !$0.muted && $0.volume > 0.001 }
        let key = sources.map { ReelInsightCache.key($0.url) + "|\($0.inPoint)|\($0.outPoint)" }.joined(separator: ";")
        guard !sources.isEmpty, key != duckingKey else { return }
        duckingKey = key; duckingTask?.cancel()
        duckingTask = Task { [weak self] in
            guard await ReelSpeechSnippet.available else { return }
            for clip in sources {
                guard !Task.isCancelled else { return }
                var audio = ReelMusic(path: clip.path, bookmark: clip.bookmark, title: "Lời nói")
                audio.startOffset = clip.inPoint; audio.endOffset = clip.outPoint
                _ = await ReelAutoDirector.analyzeAudio(audio)
            }
            guard let self, !Task.isCancelled, self.duckingKey == key else { return }
            self.rebuildPreview(after: 0)
        }
    }

    func togglePlay() {
        if isPlaying { player.pause(); return }
        if currentTime >= duration - 0.05 { seek(to: 0) }
        StudioMusicLibrary.shared.stopPreview()
        player.play()
    }

    func seek(to time: Double) {
        let clamped = min(max(0, time), duration)
        currentTime = clamped
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func step(frames: Int) { seek(to: currentTime + Double(frames) / 30) }

    func jumpToPreviousCut() {
        let cuts = [0.0] + project.clipStarts + [duration]
        let current = currentTime
        if let target = cuts.filter({ $0 < current - 0.05 }).max() {
            seek(to: target)
        } else {
            seek(to: 0)
        }
    }

    func jumpToNextCut() {
        let cuts = project.clipStarts + [duration]
        let current = currentTime
        if let target = cuts.filter({ $0 > current + 0.05 }).min() {
            seek(to: target)
        } else {
            seek(to: duration)
        }
    }

    func toggleSelectedMute() {
        if let id = selectedLayer {
            if id == Self.musicLayerID {
                project.music?.muted.toggle()
                exportMessage = project.music?.muted == true ? "Đã tắt tiếng nhạc nền (M)" : "Đã bật tiếng nhạc nền (M)"
                return
            }
            if let index = project.overlays.firstIndex(where: { $0.id == id }) {
                project.overlays[index].clip.muted.toggle()
                exportMessage = project.overlays[index].clip.muted ? "Đã tắt tiếng lớp phủ (M)" : "Đã bật tiếng lớp phủ (M)"
                return
            }
            if let index = project.voiceovers.firstIndex(where: { $0.id == id }) {
                project.voiceovers[index].audio.muted.toggle()
                exportMessage = project.voiceovers[index].audio.muted ? "Đã tắt tiếng giọng đọc (M)" : "Đã bật tiếng giọng đọc (M)"
                return
            }
        }
        if let clip = selected {
            update(clip.id) { $0.muted.toggle() }
            exportMessage = clip.muted ? "Đã tắt tiếng clip (M)" : "Đã bật tiếng clip (M)"
        }
    }

    // MARK: Thumbnails and reframing

    func reloadThumbnail(for clip: ReelClip) {
        thumbnails.removeValue(forKey: clip.id)
        loadThumbnails(clip)
    }

    private func loadThumbnails(_ clip: ReelClip) {
        if let existing = thumbnails[clip.id], !existing.isEmpty { return }
        let owner = self
        Task.detached(priority: .utility) {
            await ReelWorkLimiter.shared.acquire()
            let images = Task.isCancelled ? [] : await Self.makeThumbnails(clip)
            await ReelWorkLimiter.shared.release()
            guard !images.isEmpty else { return }
            await MainActor.run { [weak owner] in owner?.thumbnails[clip.id] = images }
        }
    }

    nonisolated private static func makeThumbnails(_ clip: ReelClip) async -> [NSImage] {
        switch clip.kind {
        case .photo:
            let accessing = clip.url.startAccessingSecurityScopedResource()
            defer { if accessing { clip.url.stopAccessingSecurityScopedResource() } }

            // 1. Direct CGImageSource thumbnail is fastest and avoids heavy CIContext allocations
            if let source = CGImageSourceCreateWithURL(clip.url as CFURL, nil),
               let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                   kCGImageSourceCreateThumbnailFromImageAlways: true,
                   kCGImageSourceCreateThumbnailWithTransform: true,
                   kCGImageSourceThumbnailMaxPixelSize: 200
               ] as CFDictionary) {
                return [NSImage(cgImage: cg, size: .zero)]
            }
            // 2. High-level AppKit NSImage
            if let nsImage = NSImage(contentsOf: clip.url) ?? NSImage(contentsOfFile: clip.url.path) {
                return [nsImage]
            }
            // 3. Resilient loadPhoto with CIContext fallback
            if let image = ReelComposition.loadPhoto(clip.url, longest: 160) {
                let context = CIContext(options: [.cacheIntermediates: false])
                if let cg = context.createCGImage(image, from: image.extent) {
                    return [NSImage(cgImage: cg, size: .zero)]
                }
            }
            return []
        case .video:
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: clip.url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 160, height: 160)
            let length = (try? await AVURLAsset(url: clip.url).load(.duration).seconds) ?? 0
            var images: [NSImage] = []
            for i in 0..<6 {
                let t = length * (Double(i) + 0.5) / 6
                if let cg = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image {
                    images.append(NSImage(cgImage: cg, size: .zero))
                }
            }
            return images
        }
    }

    private func analyseMissingFocus() {
        for clip in project.clips where clip.autoReframe && clip.focusPath.isEmpty { analyseFocus(clip.id) }
    }

    /// Finds the subject along the clip in the background; not an undo step.
    func analyseFocus(_ id: UUID) {
        guard let clip = project.clips.first(where: { $0.id == id }), !analysing.contains(id) else { return }
        analysing.insert(id)
        Task { [weak self] in
            // Whole source, so trimming later does not need a new pass.
            var whole = clip
            if clip.kind == .video { whole.inPoint = 0; whole.outPoint = (try? await AVURLAsset(url: clip.url).load(.duration).seconds) ?? clip.outPoint }
            await ReelWorkLimiter.shared.acquire()
            let path = Task.isCancelled ? [] : await ReelReframer.focusPath(for: whole)
            await ReelWorkLimiter.shared.release()
            guard let self else { return }
            self.analysing.remove(id)
            self.silentChange = true
            for index in self.project.clips.indices where self.project.clips[index].path == clip.path {
                self.project.clips[index].focusPath = path
            }
            self.silentChange = false
        }
    }

    // MARK: Saving and export

    func scheduleSave() {
        saveState = .changed
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        var saved = project
        saved.updatedAt = Date()
        saveState = .saving
        do { try store.save(saved); saveState = .saved }
        catch { saveState = .failed(error.localizedDescription); exportMessage = "Chưa lưu được dự án. Các thay đổi vẫn còn trong editor; hãy thử lưu lại. " + error.localizedDescription }
    }

    func export(options: ReelExportOptions, to url: URL) {
        guard exportProgress == nil, !autoDirecting, !isProcessing else { return }
        player.pause()
        exportProgress = 0
        exportMessage = nil
        setProcessing(
            true,
            title: "Đang xuất video Reel",
            status: "Đang render các khung hình, hiệu ứng và mix âm thanh…",
            progress: 0
        )
        let snapshot = project
        exportTask = Task { [weak self] in
            do {
                let result = try await ReelExporter.export(snapshot, options: options, to: url) { value in
                    Task { @MainActor in
                        self?.exportProgress = value
                        self?.processingProgress = value
                    }
                }
                self?.exportProgress = nil
                self?.setProcessing(false)
                self?.exportMessage = "Đã xuất \(result.lastPathComponent)"
                self?.lastExport = ReelLastExport(video: result, platform: options.platform)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    self?.showingSocialPublish = true
                }
            } catch {
                self?.exportProgress = nil
                self?.setProcessing(false)
                self?.exportMessage = error is CancellationError ? "Đã huỷ xuất." : error.localizedDescription
            }
        }
    }

    func cancelExport() {
        exportTask?.cancel()
        exportProgress = nil
        setProcessing(false)
    }
}
