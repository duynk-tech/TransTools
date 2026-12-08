import SharedCore
import SwiftUI
import AVKit
import PhotosUI
import UniformTypeIdentifiers

struct ReelMusicRangeView: View {
    @ObservedObject var model: ReelEditorModel
    @State private var liveRange: ClosedRange<Double>?

    private func resolvedLength(for music: ReelMusic) -> Double {
        if let d = model.sourceDurations[music.path], d > 0.05 { return d }
        let asset = AVURLAsset(url: music.url)
        let d = Double(CMTimeGetSeconds(asset.duration))
        if d.isFinite && d > 0.05 {
            DispatchQueue.main.async { model.recordSourceDuration(d, for: music.path) }
            return d
        }
        return max(30, music.endOffset ?? 30)
    }

    var body: some View {
        if let music = model.project.music {
            let length = resolvedLength(for: music)
            let committedRange = ReelTimelineEngine.audioRange(
                start: music.startOffset,
                end: music.endOffset ?? min(length, music.startOffset + 30),
                sourceLength: length
            )
            let range = liveRange ?? committedRange

            VStack(alignment: .leading, spacing: 8) {
                Text("Đoạn nhạc: \(range.lowerBound, specifier: "%.1f") – \(range.upperBound, specifier: "%.1f") s · \(range.upperBound - range.lowerBound, specifier: "%.1f") s")
                    .font(.caption.monospacedDigit())

                ReelMusicWaveformControl(
                    peaks: model.musicWaveform,
                    length: length,
                    committedRange: committedRange,
                    isLocked: music.locked,
                    onBeginDrag: {
                        _ = model.beginTimelineGesture()
                    },
                    onDragRangeChanged: { updated in
                        liveRange = updated
                    },
                    onEndDrag: { final in
                        liveRange = nil
                        model.project.music?.startOffset = final.lowerBound
                        model.project.music?.endOffset = final.upperBound
                        model.endTimelineGesture()
                        model.scheduleSave()
                    }
                )
                .frame(maxWidth: .infinity, minHeight: 48, maxHeight: 48)

                Text("Kéo hai mép để chọn đoạn; kéo vùng chọn để đổi điểm bắt đầu. Bản dựng sẽ khớp thời lượng này.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Nghe đoạn") {
                        model.player.pause()
                        do { try StudioMusicLibrary.shared.previewRange(url: music.url, start: range.lowerBound, end: range.upperBound) }
                        catch { model.exportMessage = error.localizedDescription }
                    }
                    Button("Dừng") { StudioMusicLibrary.shared.stopPreview() }
                }.buttonStyle(StudioToolbarButtonStyle())
            }
            .disabled(music.locked)
            .onDisappear { StudioMusicLibrary.shared.stopPreview() }
        }
    }
}

private struct ReelMusicWaveformControl: NSViewRepresentable {
    let peaks: [Float]
    let length: Double
    let committedRange: ClosedRange<Double>
    let isLocked: Bool
    var onBeginDrag: () -> Void
    var onDragRangeChanged: (ClosedRange<Double>) -> Void
    var onEndDrag: (ClosedRange<Double>) -> Void

    func makeNSView(context: Context) -> ReelMusicWaveformNSView {
        let view = ReelMusicWaveformNSView()
        view.peaks = peaks
        view.length = length
        view.committedRange = committedRange
        view.isLocked = isLocked
        view.onBeginDrag = onBeginDrag
        view.onDragRangeChanged = onDragRangeChanged
        view.onEndDrag = onEndDrag
        return view
    }

    func updateNSView(_ nsView: ReelMusicWaveformNSView, context: Context) {
        nsView.peaks = peaks
        nsView.length = length
        if !nsView.isTrackingDrag {
            nsView.committedRange = committedRange
        }
        nsView.isLocked = isLocked
        nsView.onBeginDrag = onBeginDrag
        nsView.onDragRangeChanged = onDragRangeChanged
        nsView.onEndDrag = onEndDrag
    }
}

final class ReelMusicWaveformNSView: NSView {
    enum DragMode {
        case none
        case left
        case right
        case move
        case jumpAndMove
    }

    var peaks: [Float] = [] { didSet { if oldValue != peaks { needsDisplay = true } } }
    var length: Double = 30 { didSet { if abs(oldValue - length) > 0.001 { needsDisplay = true } } }
    var committedRange: ClosedRange<Double> = 0...30 {
        didSet {
            if dragMode == .none && oldValue != committedRange {
                needsDisplay = true
            }
        }
    }
    var isLocked: Bool = false { didSet { if oldValue != isLocked { needsDisplay = true } } }

    var onBeginDrag: (() -> Void)?
    var onDragRangeChanged: ((ClosedRange<Double>) -> Void)?
    var onEndDrag: ((ClosedRange<Double>) -> Void)?

    private(set) var dragMode: DragMode = .none
    private var dragAnchor: (start: Double, end: Double, startX: CGFloat) = (0, 30, 0)
    private var activeDragRange: ClosedRange<Double>?
    private var trackingArea: NSTrackingArea?

    var isTrackingDrag: Bool { dragMode != .none }
    var displayedRange: ClosedRange<Double> { activeDragRange ?? committedRange }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    /// Computes visual selection bounds `(visXA, visXB)` with a guaranteed minimum visual span
    /// so narrow selections (e.g. a 3–10s clip on a 4-minute song) always have a clear middle `.move` area
    /// and non-overlapping outer handles.
    private func visualSelectionBounds(for range: ClosedRange<Double>, width: CGFloat, safeLen: Double) -> (visXA: CGFloat, visXB: CGFloat, rawWidth: CGFloat) {
        let rawXA = CGFloat(range.lowerBound / safeLen) * width
        let rawXB = CGFloat(range.upperBound / safeLen) * width
        let rawWidth = max(0, rawXB - rawXA)
        let minVisualWidth: CGFloat = min(20.0, max(12.0, width * 0.08))
        if rawWidth >= minVisualWidth {
            let clampedA = max(3.5, min(width - minVisualWidth - 3.5, rawXA))
            let clampedB = max(clampedA + minVisualWidth, min(width - 3.5, rawXB))
            return (clampedA, clampedB, rawWidth)
        } else {
            let mid = (rawXA + rawXB) * 0.5
            let visXA = max(3.5, min(width - minVisualWidth - 3.5, mid - minVisualWidth * 0.5))
            let visXB = min(width - 3.5, visXA + minVisualWidth)
            return (visXA, visXB, rawWidth)
        }
    }

    func hitMode(at x: CGFloat) -> DragMode {
        let width = max(1, bounds.width)
        let safeLen = max(0.05, length)
        let range = displayedRange
        let (visXA, visXB, _) = visualSelectionBounds(for: range, width: width, safeLen: safeLen)
        let visWidth = max(12.0, visXB - visXA)
        let midX = (visXA + visXB) * 0.5
        // Guarantee at least 13pt (or 60% of visual width) in the middle for sliding (.move)
        let moveHalfWidth = max(6.5, visWidth * 0.30)
        let outerReach: CGFloat = 12.0

        if x >= midX - moveHalfWidth && x <= midX + moveHalfWidth {
            return .move
        } else if x >= visXA - outerReach && x < midX - moveHalfWidth {
            return .left
        } else if x > midX + moveHalfWidth && x <= visXB + outerReach {
            return .right
        } else {
            return .jumpAndMove
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard !isLocked, dragMode == .none else { return }
        let pt = convert(event.locationInWindow, from: nil)
        switch hitMode(at: pt.x) {
        case .left, .right:
            NSCursor.resizeLeftRight.set()
        case .move, .jumpAndMove:
            NSCursor.openHand.set()
        case .none:
            NSCursor.arrow.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        if dragMode == .none {
            NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard !isLocked, bounds.width > 1, length > 0.05 else { return }
        let startPt = convert(event.locationInWindow, from: nil)
        beginDragSession(at: startPt.x)

        guard let window = self.window else { return }
        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: NSEvent.foreverDuration, mode: .eventTracking) { [weak self] trackedEvent, stop in
            guard let self else {
                stop.pointee = true
                return
            }
            guard let trackedEvent else {
                self.finishDragSession()
                stop.pointee = true
                return
            }
            let pt = self.convert(trackedEvent.locationInWindow, from: nil)
            if trackedEvent.type == .leftMouseDragged {
                self.continueDragSession(at: pt.x)
            } else if trackedEvent.type == .leftMouseUp {
                self.continueDragSession(at: pt.x)
                self.finishDragSession()
                stop.pointee = true
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragMode != .none else { return }
        let pt = convert(event.locationInWindow, from: nil)
        continueDragSession(at: pt.x)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragMode != .none else { return }
        let pt = convert(event.locationInWindow, from: nil)
        continueDragSession(at: pt.x)
        finishDragSession()
    }

    func beginDragSession(at x: CGFloat) {
        guard !isLocked, bounds.width > 1, length > 0.05 else { return }
        let initialRange = displayedRange
        let mode = hitMode(at: x)
        onBeginDrag?()

        let anchorStart: Double
        let anchorEnd: Double
        if mode == .jumpAndMove {
            let span = max(0.5, initialRange.upperBound - initialRange.lowerBound)
            let clickTime = Double(min(max(0, x), bounds.width) / bounds.width) * length
            let newStart = min(max(0, clickTime - span * 0.5), max(0, length - span))
            anchorStart = newStart
            anchorEnd = min(length, newStart + span)
            let jumped = anchorStart...max(anchorStart + 0.05, anchorEnd)
            activeDragRange = jumped
            needsDisplay = true
            onDragRangeChanged?(jumped)
            dragMode = .move
        } else {
            anchorStart = initialRange.lowerBound
            anchorEnd = initialRange.upperBound
            activeDragRange = initialRange
            dragMode = mode
        }

        dragAnchor = (start: anchorStart, end: anchorEnd, startX: x)
        switch dragMode {
        case .left, .right:
            NSCursor.resizeLeftRight.set()
        case .move, .jumpAndMove:
            NSCursor.closedHand.set()
        case .none:
            break
        }
    }

    func continueDragSession(at x: CGFloat) {
        guard dragMode != .none, bounds.width > 1, length > 0.05 else { return }
        let deltaX = x - dragAnchor.startX
        let deltaTime = Double(deltaX / bounds.width) * length
        var newA = dragAnchor.start
        var newB = dragAnchor.end
        let minSpan = min(0.5, max(0.1, length * 0.02))
        let anchorSpan = max(minSpan, dragAnchor.end - dragAnchor.start)
        let rawAnchorWidth = CGFloat(anchorSpan / length) * bounds.width

        switch dragMode {
        case .left:
            let candidateA = dragAnchor.start + deltaTime
            if candidateA <= dragAnchor.end - minSpan {
                newA = max(0, candidateA)
            } else if rawAnchorWidth < 28.0 {
                // When selection width is small and user drags right from the left edge,
                // smoothly slide the selection instead of clamping and freezing.
                newA = min(max(0, length - anchorSpan), max(0, candidateA))
                newB = min(length, newA + anchorSpan)
            } else {
                newA = dragAnchor.end - minSpan
            }
        case .right:
            let candidateB = dragAnchor.end + deltaTime
            if candidateB >= dragAnchor.start + minSpan {
                newB = min(length, candidateB)
            } else if rawAnchorWidth < 28.0 {
                // When selection width is small and user drags left from the right edge,
                // smoothly slide the selection instead of clamping and freezing.
                newB = max(anchorSpan, min(length, candidateB))
                newA = max(0, newB - anchorSpan)
            } else {
                newB = dragAnchor.start + minSpan
            }
        case .move, .jumpAndMove:
            newA = min(max(0, length - anchorSpan), max(0, dragAnchor.start + deltaTime))
            newB = min(length, newA + anchorSpan)
        case .none:
            break
        }

        let updated = newA...max(newA + 0.05, newB)
        activeDragRange = updated
        needsDisplay = true
        onDragRangeChanged?(updated)
    }

    func finishDragSession() {
        guard dragMode != .none else { return }
        let finalRange = activeDragRange ?? committedRange
        dragMode = .none
        committedRange = finalRange
        activeDragRange = nil
        needsDisplay = true
        NSCursor.openHand.set()
        onEndDrag?(finalRange)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let w = max(1, bounds.width)
        let h = max(1, bounds.height)
        let safeLen = max(0.05, length)
        let range = displayedRange
        let (visXA, visXB, _) = visualSelectionBounds(for: range, width: w, safeLen: safeLen)
        let selWidth = max(12.0, visXB - visXA)

        let bgPath = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.saveGState()
        ctx.addPath(bgPath)
        ctx.clip()

        ctx.setFillColor(NSColor(calibratedWhite: 0.09, alpha: 1.0).cgColor)
        ctx.fill(bounds)

        let accent = NSColor(TransToolsTheme.accent)
        if !peaks.isEmpty {
            let step = max(1, peaks.count / 250)
            let unselectedPath = CGMutablePath()
            let selectedPath = CGMutablePath()
            let barW = max(1.2, w / 250)
            for i in stride(from: 0, to: peaks.count, by: step) {
                let x = CGFloat(i) / CGFloat(peaks.count) * w
                let barH = max(2, CGFloat(peaks[i]) * (h - 6))
                let rect = CGRect(x: x, y: (h - barH) / 2, width: barW, height: barH)
                if x >= visXA && x <= visXB {
                    selectedPath.addRect(rect)
                } else {
                    unselectedPath.addRect(rect)
                }
            }
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.22).cgColor)
            ctx.addPath(unselectedPath)
            ctx.fillPath()

            ctx.setFillColor(accent.cgColor)
            ctx.addPath(selectedPath)
            ctx.fillPath()
        }

        // Selected region tint & top/bottom borders
        let selRect = CGRect(x: visXA, y: 0, width: selWidth, height: h)
        ctx.setFillColor(accent.withAlphaComponent(0.18).cgColor)
        ctx.fill(selRect)

        ctx.setFillColor(accent.withAlphaComponent(0.88).cgColor)
        ctx.fill(CGRect(x: visXA, y: 0, width: selWidth, height: 1.5))
        ctx.fill(CGRect(x: visXA, y: h - 1.5, width: selWidth, height: 1.5))

        // Left & Right Handles placed so they never collapse onto the center drag area
        drawHandle(in: ctx, centerX: visXA, height: h, accent: accent)
        drawHandle(in: ctx, centerX: visXB, height: h, accent: accent)

        ctx.restoreGState()

        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.10).cgColor)
        ctx.setLineWidth(1)
        ctx.addPath(bgPath)
        ctx.strokePath()
    }

    private func drawHandle(in ctx: CGContext, centerX: CGFloat, height: CGFloat, accent: NSColor) {
        let handleRect = CGRect(x: centerX - 3.5, y: 1, width: 7, height: height - 2)
        let handlePath = CGPath(roundedRect: handleRect, cornerWidth: 3.5, cornerHeight: 3.5, transform: nil)
        ctx.setFillColor(accent.cgColor)
        ctx.addPath(handlePath)
        ctx.fillPath()

        let gripRect = CGRect(x: centerX - 0.75, y: (height - 18) / 2, width: 1.5, height: 18)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.4).cgColor)
        ctx.fill(gripRect)
    }
}

struct ReelSmartDraftSheet: View {
    @ObservedObject var model: ReelEditorModel
    let draft: ReelProject
    @State private var player = AVPlayer()
    @State private var error: String?
    @State private var ready = false
    @State private var previewRevision = 0
    var body: some View {
        VStack(spacing: 12) {
            HStack { Text("Xem thử bản dựng").font(.headline); Spacer(); Text("\(draft.duration, specifier: "%.1f") giây").monospacedDigit() }
            VideoPlayer(player: player).frame(maxWidth: .infinity, maxHeight: .infinity)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text(draft.aiSummary ?? "Bản dựng theo cảnh và nhịp âm thanh").font(.caption)
                    if let review = draft.storyReview {
                        Text("Dùng \(review.usedCount) tư liệu · Bỏ \(review.omittedCount)").font(.caption.bold())
                        ForEach(Array(review.scenes.enumerated()), id: \.offset) { index, scene in
                            Text("\(index + 1). \(scene.section) · \(scene.reason)").font(.caption)
                        }
                        ForEach(review.warnings, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 120)
            if let error {
                HStack { Text(error).foregroundStyle(.red); Button("Thử lại preview") { previewRevision += 1 } }
            }
            HStack {
                Button("Bỏ bản nháp") { player.pause(); model.smartDraft = nil }
                Button("Dựng lại") { player.pause(); model.smartDraft = nil; model.smartBuild(vibe: draft.creativeBrief?.vibe ?? .auto) }
                Spacer()
                Button("Áp dụng bản dựng") { player.pause(); model.applySmartDraft() }.disabled(!ready)
            }.buttonStyle(StudioToolbarButtonStyle())
        }.padding(TransToolsLayout.page).transToolsSheetSize(width: 680, height: 580)
        .foregroundStyle(StudioPalette.text).background(StudioPalette.background).environment(\.colorScheme, .dark)
        .task(id: previewRevision) {
            ready = false; error = nil; player.pause(); player.replaceCurrentItem(with: nil)
            do {
                StudioMusicLibrary.shared.stopPreview()
                let composition = try await ReelComposition.make(project: draft, scale: 0.5)
                try Task.checkCancellation()
                let item = AVPlayerItem(asset: composition.asset); item.videoComposition = composition.video; item.audioMix = composition.audioMix
                player.replaceCurrentItem(with: item); ready = true
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }.onDisappear { player.pause(); player.replaceCurrentItem(with: nil) }
    }
}

struct ReelMediaShelf: View {
    @ObservedObject var model: ReelEditorModel
    @State private var photoPicks: [PhotosPickerItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("TƯ LIỆU").font(.caption.bold()).foregroundStyle(.secondary)
                Spacer()
                PhotosPicker(selection: $photoPicks, matching: .images) {
                    Image(systemName: "photo.stack")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Chọn ảnh trực tiếp từ Thư viện Apple Photos")
                .onChange(of: photoPicks) { _, picks in
                    model.importPhotosPickerItems(picks)
                    photoPicks = []
                }
            }

            Menu {
                Button("Mở từ Tải về (Downloads)", systemImage: "arrow.down.circle") {
                    model.chooseMedia(preferred: .downloads)
                }
                Button("Mở từ Thư mục Ảnh (Pictures)", systemImage: "photo.on.rectangle") {
                    model.chooseMedia(preferred: .pictures)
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
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text("Thêm tư liệu…")
                }
            } primaryAction: {
                model.chooseMedia()
            }
            .menuStyle(TransToolsDropdownMenuStyle())
            .help("Chọn video, ảnh hoặc nhạc từ Tải về hoặc Ảnh (không mở /private)")
            ScrollView {
                LazyVStack(spacing: 8) {
                    if let music = model.project.music {
                        let isMusicSelected = model.selectedLayer == ReelEditorModel.musicLayerID
                        Button {
                            model.selectedLayer = ReelEditorModel.musicLayerID
                            model.selectedClip = nil
                            model.selectedText = nil
                        } label: {
                            HStack(spacing: 7) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(StudioPalette.waveform.opacity(0.24))
                                        .frame(width: 28, height: 28)
                                    Image(systemName: music.muted ? "speaker.slash.fill" : "music.note")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(StudioPalette.waveform)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("NHẠC NỀN")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(StudioPalette.waveform)
                                    Text(music.displayTitle)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(StudioPalette.text)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(8)
                            .background(isMusicSelected ? StudioPalette.waveform.opacity(0.16) : StudioPalette.well, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(isMusicSelected ? StudioPalette.waveform : StudioPalette.hairline, lineWidth: isMusicSelected ? 1.5 : 0.8)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Nhạc nền: \(music.displayTitle) — bấm để chỉnh đoạn nhạc")
                    }

                    ForEach(Array(model.project.clips.enumerated()), id: \.element.id) { index, clip in
                        let isSelected = model.selectedClip == clip.id
                        VStack(alignment: .leading, spacing: 6) {
                            VStack(alignment: .leading, spacing: 4) {
                                ZStack {
                                    if let image = model.thumbnails[clip.id]?.first {
                                        Image(nsImage: image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(height: 70)
                                            .clipped()
                                            .cornerRadius(4)
                                            .draggable(clip.id.uuidString)
                                    } else {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(StudioPalette.raised)
                                            .frame(height: 70)
                                            .overlay {
                                                Image(systemName: clip.kind == .photo ? "photo" : "film")
                                                    .font(.system(size: 20))
                                                    .foregroundStyle(.secondary)
                                            }
                                            .task {
                                                model.reloadThumbnail(for: clip)
                                            }
                                    }
                                }

                                Text(clip.displayFileName)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                model.selectedClip = clip.id
                                model.selectedLayer = nil
                                model.selectedText = nil
                                if model.project.clipStarts.indices.contains(index) {
                                    model.seek(to: model.project.clipStarts[index])
                                }
                            }

                            Button {
                                model.addOverlay(clip)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus.square.on.square")
                                        .font(.system(size: 11))
                                    Text("Thêm lớp chồng")
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                            }
                            .buttonStyle(StudioToolbarButtonStyle())
                        }
                        .padding(8)
                        .background(isSelected ? TransToolsTheme.accent.opacity(0.12) : StudioPalette.well, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isSelected ? TransToolsTheme.accent : StudioPalette.hairline, lineWidth: isSelected ? 1.5 : 0.8))
                    }
                }
            }
        }.padding(12).frame(width: 176).background(StudioPalette.panel)
    }
}

struct ReelLayersInspector: View {
    @ObservedObject var model: ReelEditorModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("LỚP NỘI DUNG").font(.caption.bold()).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                Button {
                    model.chooseOverlay()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.2.layers.3d.top.filled")
                        Text("Lớp phủ")
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                }
                .help("Thêm ảnh hoặc video phủ lên cảnh chính")

                Button {
                    model.chooseVoiceover()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "mic.fill")
                        Text("Giọng đọc")
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                }
                .help("Thêm file thu âm hoặc giọng đọc riêng")

                Button {
                    model.chooseVoiceover(role: .music)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "music.note")
                        Text("Thêm nhạc")
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                }
                .help("Thêm lớp nhạc nền phụ")

                Button {
                    model.ungroupSelected()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.split.3x1")
                        Text("Tách nhóm")
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                }
                .disabled(!canUngroup)
                .help("Tách ghép ảnh về từng cảnh đơn")

                Button {
                    model.collageSelected(count: 2)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.split.2x1")
                        Text("Ghép 2 ảnh")
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                }
                .help("Ghép 2 ảnh liên tiếp thành khung hình đôi")

                Button {
                    model.collageSelected(count: 3)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.split.3x1")
                        Text("Ghép 3 ảnh")
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                }
                .help("Ghép 3 ảnh liên tiếp thành bố cục đa khung hình")
            }
            .buttonStyle(StudioToolbarButtonStyle())

            ForEach(model.project.overlays) { layer in
                let selected = model.selectedLayer == layer.id
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: layer.clip.kind == .photo ? "photo" : "film")
                            .foregroundStyle(selected ? TransToolsTheme.accent : .secondary)
                        Text(layer.clip.displayFileName).font(.caption.bold()).lineLimit(1)
                        Spacer()
                        Button { model.removeOverlay(layer.id) } label: { Image(systemName: "trash") }.disabled(layer.clip.locked)
                    }
                    Toggle("Khóa", isOn: binding(layer.id, \.locked, false))
                    Toggle("Tắt tiếng", isOn: binding(layer.id, \.muted, false)).disabled(layer.clip.locked)
                    Group {
                        viewportSlider(layer, "Ngang", \.x, 0...max(0, 1-(layer.clip.viewport?.width ?? 0.4)))
                        viewportSlider(layer, "Dọc", \.y, 0...max(0, 1-(layer.clip.viewport?.height ?? 0.4)))
                        viewportSlider(layer, "Rộng", \.width, 0.1...max(0.1, 1-(layer.clip.viewport?.x ?? 0)))
                        viewportSlider(layer, "Cao", \.height, 0.1...max(0.1, 1-(layer.clip.viewport?.y ?? 0)))
                        HStack { Text("Zoom"); Slider(value: binding(layer.id, \.zoom, 1), in: 1...2) }
                        HStack { Text("Crop X"); Slider(value: binding(layer.id, \.panX, 0), in: -1...1) }
                        HStack { Text("Crop Y"); Slider(value: binding(layer.id, \.panY, 0), in: -1...1) }
                    }.disabled(layer.clip.locked)
                }
                .padding(10)
                .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? TransToolsTheme.accent : .clear, lineWidth: 1.5))
            }
            ForEach(model.project.voiceovers) { voice in
                VStack(alignment: .leading) {
                    Text((voice.role == .music ? "Nhạc · " : "Giọng đọc · ") + voice.audio.displayTitle).font(.caption.bold())
                    Toggle("Tắt tiếng", isOn: audioBinding(voice.id, \.muted, false))
                    Toggle("Khóa", isOn: audioBinding(voice.id, \.locked, false))
                    HStack { Text("Âm lượng"); Slider(value: audioBinding(voice.id, \.volume, 1), in: 0...1.5) }.disabled(voice.audio.locked)
                    Button("Bỏ lớp âm thanh", role: .destructive) { model.project.voiceovers.removeAll { $0.id == voice.id }; model.scheduleSave(); model.rebuildPreview(after: 0.05) }.disabled(voice.audio.locked)
                }.padding(10).background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8))
            }
        }.buttonStyle(StudioToolbarButtonStyle()).font(.caption)
    }

    private var canUngroup: Bool {
        if let clip = model.selected {
            return model.project.overlays.contains { $0.anchorClipID == clip.id }
        }
        if let id = model.selectedLayer, let overlay = model.project.overlays.first(where: { $0.id == id }) {
            return overlay.anchorClipID != nil
        }
        if let index = model.clipIndex(at: model.currentTime) {
            return model.project.overlays.contains { $0.anchorClipID == model.project.clips[index].id }
        }
        return false
    }

    private func binding<T>(_ id: UUID, _ key: WritableKeyPath<ReelClip,T>, _ fallback: T) -> Binding<T> {
        Binding(get: { model.project.overlays.first { $0.id == id }?.clip[keyPath:key] ?? fallback }, set: { value in
            guard let i = model.project.overlays.firstIndex(where: { $0.id == id }) else { return }
            model.project.overlays[i].clip[keyPath:key] = value
            model.scheduleSave()
            model.rebuildPreview(after: 0.05)
        })
    }
    private func audioBinding<T>(_ id: UUID, _ key: WritableKeyPath<ReelMusic,T>, _ fallback: T) -> Binding<T> {
        Binding(get: { model.project.voiceovers.first { $0.id == id }?.audio[keyPath:key] ?? fallback }, set: { value in
            guard let i = model.project.voiceovers.firstIndex(where: { $0.id == id }) else { return }
            model.project.voiceovers[i].audio[keyPath:key] = value
            model.scheduleSave()
            model.rebuildPreview(after: 0.05)
        })
    }
    private func viewportSlider(_ layer: ReelOverlay, _ title: String, _ key: WritableKeyPath<ReelViewport,Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).frame(width: 42, alignment: .leading)
            Slider(value: Binding(get: { model.project.overlays.first { $0.id == layer.id }?.clip.viewport?[keyPath:key] ?? 0 }, set: { value in
                guard let i = model.project.overlays.firstIndex(where: { $0.id == layer.id }) else { return }
                var viewport = model.project.overlays[i].clip.viewport ?? ReelViewport()
                viewport[keyPath:key] = value
                model.project.overlays[i].clip.viewport = viewport
                model.scheduleSave()
                model.rebuildPreview(after: 0.05)
            }), in: range)
        }
    }
}

struct ReelOverlayCanvas: View {
    @ObservedObject var model: ReelEditorModel
    let frame: CGSize
    @State private var base: (UUID, ReelViewport)?
    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(model.project.effectiveOverlays.filter { model.currentTime >= $0.start && model.currentTime < $0.start+$0.clip.outputDuration }) { layer in
                let viewport = layer.clip.viewport ?? ReelViewport()
                let selected = model.selectedLayer == layer.id
                Rectangle().fill(Color.clear).contentShape(Rectangle())
                    .overlay(Rectangle().strokeBorder(selected ? TransToolsTheme.accent : .clear, lineWidth: 2))
                    .frame(width: viewport.width*frame.width, height: viewport.height*frame.height)
                    .overlay(alignment: .bottomTrailing) {
                        if selected && !layer.clip.locked {
                            Circle().fill(TransToolsTheme.accent).frame(width: 14,height: 14)
                                .gesture(drag(layer, resize: true)).help("Kéo để đổi kích thước lớp")
                        }
                    }
                    .offset(x: viewport.x*frame.width, y: viewport.y*frame.height)
                    .onTapGesture { model.selectedLayer = layer.id; model.selectedClip = nil; model.selectedText = nil }
                    .gesture(drag(layer, resize: false))
            }
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first.flatMap(UUID.init(uuidString:)), let clip = model.project.clips.first(where: { $0.id == id }) else { return false }
            model.addOverlay(clip); return true
        }
    }
    private func drag(_ layer: ReelOverlay, resize: Bool) -> some Gesture {
        DragGesture(minimumDistance: 2).onChanged { value in
            guard !layer.clip.locked, model.beginTimelineGesture(), let i = model.project.overlays.firstIndex(where: { $0.id == layer.id }) else { return }
            if base?.0 != layer.id { base = (layer.id, layer.clip.viewport ?? ReelViewport()) }
            guard var view = base?.1 else { return }
            let dx = Double(value.translation.width/max(1,frame.width)), dy = Double(value.translation.height/max(1,frame.height))
            if resize { view.width = min(1-view.x,max(0.1,view.width+dx)); view.height = min(1-view.y,max(0.1,view.height+dy)) }
            else { view.x = min(1-view.width,max(0,view.x+dx)); view.y = min(1-view.height,max(0,view.y+dy)) }
            model.selectedLayer = layer.id; model.selectedClip = nil; model.selectedText = nil
            model.project.overlays[i].clip.viewport = view
        }.onEnded { _ in base = nil; model.endTimelineGesture() }
    }
}
