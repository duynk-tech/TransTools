import SharedCore
import AVFoundation
import SwiftUI

// MARK: - Palette

/// Dark palette for the editor only; the setup and library screens keep the app theme.
/// Photo and video studio colours: always dark, like professional editors (CapCut,
/// Lightroom), so the picture is judged against a neutral surround. The area right behind
/// the picture is chosen with `StudioCanvasBackdrop`.
enum StudioPalette {
    static let background = Color(red: 0.059, green: 0.071, blue: 0.086)
    static let panel = Color(red: 0.090, green: 0.106, blue: 0.129)
    static let raised = Color(red: 0.122, green: 0.141, blue: 0.169)
    static let hairline = Color.white.opacity(0.08)
    static let text = Color.white.opacity(0.92)
    static let secondaryText = Color.white.opacity(0.55)
    /// Quiet control fills (chips, tabs) on the panel.
    static let fill = Color.white.opacity(0.06)
    static let fillStrong = Color.white.opacity(0.11)
    /// Recessed wells: histogram, curves, tab bar.
    static let well = Color.black.opacity(0.3)
    static let trim = Color(red: 1.0, green: 0.78, blue: 0.24)
    static let cut = Color(red: 0.95, green: 0.30, blue: 0.32)
    static let zoom = Color(red: 0.36, green: 0.58, blue: 1.0)
    static let waveform = Color(red: 0.38, green: 0.86, blue: 0.72)
    static let subtitle = Color(red: 0.78, green: 0.62, blue: 1.0)
}

private struct StudioPopoverSurfaceModifier: ViewModifier {
    var background: Color = StudioPalette.panel

    func body(content: Content) -> some View {
        if #available(macOS 13.3, *) {
            content
                .foregroundStyle(StudioPalette.text)
                .background(background)
                .environment(\.colorScheme, .dark)
                .preferredColorScheme(.dark)
                .presentationBackground(background)
        } else {
            content
                .foregroundStyle(StudioPalette.text)
                .background(background)
                .environment(\.colorScheme, .dark)
                .preferredColorScheme(.dark)
        }
    }
}

extension View {
    /// Forces a dark Studio surface and color scheme inside `.popover(...)` and `.sheet(...)`
    /// so macOS Light Mode never renders washed-out grey popovers under white Studio text.
    func studioPopoverSurface(background: Color = StudioPalette.panel) -> some View {
        modifier(StudioPopoverSurfaceModifier(background: background))
    }
}

// MARK: - Undo History

/// Undo / redo of editor settings. Changes arriving in quick succession (a drag, a
/// slider) collapse into one step so a single ⌘Z undoes the whole gesture.
struct DemoEditHistory {
    private(set) var undoStack: [DemoEdits] = []
    private(set) var redoStack: [DemoEdits] = []
    private var lastRecord: Date = .distantPast
    var limit = 50
    var coalesceWindow: TimeInterval = 0.45

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Call with the edits that are about to be replaced.
    mutating func record(_ previous: DemoEdits, at now: Date = Date()) {
        defer { lastRecord = now }
        redoStack.removeAll()
        guard now.timeIntervalSince(lastRecord) > coalesceWindow else { return }
        undoStack.append(previous)
        if undoStack.count > limit { undoStack.removeFirst(undoStack.count - limit) }
    }

    mutating func undo(current: DemoEdits) -> DemoEdits? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        lastRecord = .distantPast
        return previous
    }

    mutating func redo(current: DemoEdits) -> DemoEdits? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        lastRecord = .distantPast
        return next
    }

    mutating func reset() { self = DemoEditHistory() }
}

// MARK: - Thumbnails & Waveform

/// Filmstrip thumbnails and an audio waveform for the timeline, built off the main
/// thread once per project. The waveform is cached as `waveform.bin` in the project folder.
@MainActor
final class DemoTimelineMedia: ObservableObject {
    @Published private(set) var thumbnails: [CGImage] = []
    /// Peak level per bucket, 0...1, evenly spread over the source duration.
    @Published private(set) var waveform: [Float] = []
    @Published private(set) var thumbnailAspect: CGFloat = 16 / 9
    private var loadedFolder: URL?
    private var task: Task<Void, Never>?

    nonisolated static let thumbnailCount = 48
    nonisolated static let waveformBuckets = 1200

    func load(folder: URL, duration: Double) {
        guard loadedFolder != folder else { return }
        loadedFolder = folder
        thumbnails = []
        waveform = []
        task?.cancel()
        task = Task { [weak self] in
            let source = folder.appendingPathComponent("source.mp4")
            async let peaks = Self.waveform(folder: folder, duration: duration)
            await self?.loadThumbnails(source: source, duration: duration)
            let values = await peaks
            guard !Task.isCancelled else { return }
            self?.waveform = values
        }
    }

    private func loadThumbnails(source: URL, duration: Double) async {
        let asset = AVURLAsset(url: source)
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let natural = try? await track.load(.naturalSize),
           let transform = try? await track.load(.preferredTransform) {
            let size = natural.applying(transform)
            if abs(size.height) > 0 { thumbnailAspect = abs(size.width) / abs(size.height) }
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        let tolerance = CMTime(seconds: max(0.1, duration / Double(Self.thumbnailCount) / 2), preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        let step = duration / Double(Self.thumbnailCount)
        let times = (0..<Self.thumbnailCount).map { CMTime(seconds: (Double($0) + 0.5) * step, preferredTimescale: 600) }
        var images: [CGImage] = []
        for await result in generator.images(for: times) {
            guard !Task.isCancelled else { return }
            if let image = try? result.image {
                images.append(image)
                // Publish in small batches so the strip fills in progressively.
                if images.count % 8 == 0 || images.count == Self.thumbnailCount { thumbnails = images }
            }
        }
        thumbnails = images
    }

    nonisolated private static func waveform(folder: URL, duration: Double) async -> [Float] {
        let cache = folder.appendingPathComponent("waveform.bin")
        if let data = try? Data(contentsOf: cache), data.count == waveformBuckets * MemoryLayout<Float>.size {
            return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        var peaks = [Float](repeating: 0, count: waveformBuckets)
        for name in ["source.mp4", "microphone.m4a"] {
            let url = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let file = await readPeaks(url: url, duration: duration, buckets: waveformBuckets)
            for i in peaks.indices { peaks[i] = max(peaks[i], file[i]) }
        }
        let maxPeak = peaks.max() ?? 0
        if maxPeak > 0 { peaks = peaks.map { sqrt($0 / maxPeak) } }
        let data = peaks.withUnsafeBufferPointer { Data(buffer: $0) }
        try? data.write(to: cache, options: .atomic)
        return peaks
    }

    /// Decodes the first audio track as 8 kHz mono PCM and keeps the peak of each bucket.
    nonisolated private static func readPeaks(url: URL, duration: Double, buckets: Int) async -> [Float] {
        var peaks = [Float](repeating: 0, count: buckets)
        let asset = AVURLAsset(url: url)
        guard duration > 0,
              let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return peaks }
        let sampleRate = 8000.0
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: sampleRate
        ])
        guard reader.canAdd(output) else { return peaks }
        reader.add(output)
        guard reader.startReading() else { return peaks }
        let samplesPerBucket = max(1, sampleRate * duration / Double(buckets))
        var index = 0
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &pointer) == noErr,
                  let pointer else { continue }
            let count = length / MemoryLayout<Int16>.size
            pointer.withMemoryRebound(to: Int16.self, capacity: count) { samples in
                for i in 0..<count {
                    let bucket = min(buckets - 1, Int(Double(index + i) / samplesPerBucket))
                    let level = Float(abs(Int32(samples[i]))) / Float(Int16.max)
                    if level > peaks[bucket] { peaks[bucket] = level }
                }
            }
            index += count
        }
        return peaks
    }
}

// MARK: - Timeline

/// Full-width dark timeline: ruler, filmstrip with trim handles and cuts, waveform,
/// zoom blocks and background music. Horizontal zoom via `scale` (1 = fit).
struct StudioTimelineView: View {
    let duration: Double
    let playhead: Double
    @Binding var edits: DemoEdits
    let pendingCutStart: Double?
    @ObservedObject var media: DemoTimelineMedia
    let scale: CGFloat
    let onScrub: (Double) -> Void
    var selectedCueID: UUID? = nil
    var onSelectCue: ((UUID) -> Void)? = nil

    @State private var hoveredCut: UUID?
    @State private var zoomDragOrigin: (id: UUID, start: Double, end: Double)?
    @State private var cueDragOrigin: (id: UUID, start: Double, end: Double)?

    private let rulerHeight: CGFloat = 20
    private let videoHeight: CGFloat = 52
    private let audioHeight: CGFloat = 34
    private let zoomHeight: CGFloat = 16
    private let subtitleHeight: CGFloat = 22
    private let trackGap: CGFloat = 6

    private var safeDuration: Double { max(0.1, duration) }

    var body: some View {
        GeometryReader { outer in
            let contentWidth = max(outer.size.width - 24, 1) * scale
            ScrollView(.horizontal, showsIndicators: scale > 1) {
                tracks(width: contentWidth)
                    .frame(width: contentWidth, alignment: .topLeading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
        }
        .background(StudioPalette.panel)
    }

    private func x(_ time: Double, _ width: CGFloat) -> CGFloat {
        CGFloat(min(1, max(0, time / safeDuration))) * width
    }

    private func time(_ x: CGFloat, _ width: CGFloat) -> Double {
        Double(min(1, max(0, x / max(1, width)))) * safeDuration
    }

    @ViewBuilder
    private func tracks(width: CGFloat) -> some View {
        let trimEnd = edits.trimEnd > 0 ? edits.trimEnd : safeDuration
        VStack(alignment: .leading, spacing: trackGap) {
            ruler(width: width)
                .frame(height: rulerHeight)
                .contentShape(Rectangle())
                .gesture(scrubGesture(width: width))

            videoTrack(width: width, trimEnd: trimEnd)
                .frame(width: width, height: videoHeight)

            audioTrack(width: width, trimEnd: trimEnd)
                .frame(width: width, height: audioHeight)
                .contentShape(Rectangle())
                .gesture(scrubGesture(width: width))

            zoomTrack(width: width)
                .frame(width: width, height: zoomHeight)

            if !edits.subtitles.isEmpty {
                subtitleTrack(width: width)
                    .frame(width: width, height: subtitleHeight)
            }

            if let bgm = edits.bgmDisplayName, !bgm.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "music.note")
                    Text(bgm).lineLimit(1)
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))
                .padding(.horizontal, 8)
                .frame(width: max(4, x(trimEnd, width) - x(edits.trimStart, width)), height: 18, alignment: .leading)
                .background(Color.purple.opacity(0.42), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .offset(x: x(edits.trimStart, width))
            }
        }
        .overlay(alignment: .topLeading) { playheadLine(width: width) }
        .coordinateSpace(name: "studioTimeline")
    }

    // MARK: Ruler & playhead

    private func ruler(width: CGFloat) -> some View {
        let step = Self.tickStep(duration: safeDuration, width: width)
        return Canvas { context, size in
            var t = 0.0
            while t <= safeDuration + 0.0001 {
                let px = x(t, width)
                let major = (t / step).rounded().truncatingRemainder(dividingBy: 5) == 0
                let rect = CGRect(x: px, y: major ? 8 : 13, width: 1, height: major ? 12 : 7)
                context.fill(Path(rect), with: .color(Color.primary.opacity(major ? 0.35 : 0.18)))
                if major {
                    context.draw(Text(Self.label(t)).font(.system(size: 9, weight: .medium, design: .monospaced)).foregroundColor(Color.primary.opacity(0.5)),
                                 at: CGPoint(x: px + 3, y: 4), anchor: .topLeading)
                }
                t += step
            }
        }
    }

    /// Minor tick spacing so ticks are at least ~12pt apart; every fifth tick is labelled.
    static func tickStep(duration: Double, width: CGFloat) -> Double {
        let candidates: [Double] = [0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300]
        let perPoint = duration / Double(max(1, width))
        return candidates.first { $0 / perPoint >= 12 } ?? 600
    }

    static func label(_ t: Double) -> String {
        let minutes = Int(t) / 60, seconds = t - Double(minutes * 60)
        return seconds.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%d:%02d", minutes, Int(seconds))
            : String(format: "%d:%04.1f", minutes, seconds)
    }

    private func playheadLine(width: CGFloat) -> some View {
        let px = x(playhead, width)
        return VStack(spacing: 0) {
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 9))
                .foregroundStyle(Color.primary)
            Rectangle()
                .fill(Color.primary)
                .frame(width: 1.5)
        }
        .frame(width: 10)
        .offset(x: px - 5, y: 6)
        .allowsHitTesting(false)
        .shadow(color: .black.opacity(0.5), radius: 2)
    }

    private func scrubGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in onScrub(time(value.location.x, width)) }
    }

    // MARK: Video track

    private func videoTrack(width: CGFloat, trimEnd: Double) -> some View {
        let startX = x(edits.trimStart, width), endX = x(trimEnd, width)
        return ZStack(alignment: .topLeading) {
            filmstrip(width: width)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
                .gesture(scrubGesture(width: width))

            // Trimmed-out ends
            Rectangle().fill(Color.black.opacity(0.62)).frame(width: startX, height: videoHeight).allowsHitTesting(false)
            Rectangle().fill(Color.black.opacity(0.62)).frame(width: max(0, width - endX), height: videoHeight)
                .offset(x: endX).allowsHitTesting(false)

            ForEach(edits.cuts) { cut in
                cutBlock(cut, width: width)
            }

            if let pending = pendingCutStart {
                Rectangle().fill(Color.orange).frame(width: 2, height: videoHeight)
                    .offset(x: x(pending, width) - 1).allowsHitTesting(false)
            }

            // Kept range outline and trim handles
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(StudioPalette.trim, lineWidth: 2)
                .frame(width: max(4, endX - startX), height: videoHeight)
                .offset(x: startX)
                .allowsHitTesting(false)
            // Handles sit inside the kept range so the end one is never clipped.
            trimHandle(isStart: true, width: width).offset(x: startX)
            trimHandle(isStart: false, width: width).offset(x: endX - 12)
        }
    }

    private func filmstrip(width: CGFloat) -> some View {
        let tileWidth = max(24, videoHeight * media.thumbnailAspect)
        let count = max(1, Int(ceil(width / tileWidth)))
        return HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                let thumbs = media.thumbnails
                Group {
                    if thumbs.isEmpty {
                        Rectangle().fill(StudioPalette.raised)
                    } else {
                        let index = min(thumbs.count - 1, Int((Double(i) + 0.5) / Double(count) * Double(DemoTimelineMedia.thumbnailCount)))
                        Image(decorative: thumbs[min(index, thumbs.count - 1)], scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    }
                }
                .frame(width: tileWidth, height: videoHeight)
                .clipped()
                .overlay(alignment: .trailing) { Rectangle().fill(Color.black.opacity(0.35)).frame(width: 0.5) }
            }
        }
        .frame(width: width, height: videoHeight, alignment: .leading)
        .clipped()
    }

    private func trimHandle(isStart: Bool, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(StudioPalette.trim)
            .frame(width: 12, height: videoHeight)
            .overlay(
                Image(systemName: isStart ? "chevron.compact.left" : "chevron.compact.right")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(Color.black.opacity(0.65))
            )
            .contentShape(Rectangle().inset(by: -4))
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("studioTimeline"))
                    .onChanged { value in
                        let t = time(value.location.x, width)
                        if isStart { edits.trimStart = t } else { edits.trimEnd = t }
                        onScrub(t)
                    }
            )
            .help(isStart ? "Kéo để đặt điểm bắt đầu (phím I)" : "Kéo để đặt điểm kết thúc (phím O)")
    }

    private func cutBlock(_ cut: DemoCutSegment, width: CGFloat) -> some View {
        let cx = x(cut.start, width), cw = max(4, x(cut.end, width) - cx)
        let hovered = hoveredCut == cut.id
        return ZStack {
            Rectangle().fill(StudioPalette.cut.opacity(0.45))
            Canvas { context, size in
                var path = Path()
                var offset: CGFloat = -size.height
                while offset < size.width {
                    path.move(to: CGPoint(x: offset, y: size.height))
                    path.addLine(to: CGPoint(x: offset + size.height, y: 0))
                    offset += 7
                }
                context.stroke(path, with: .color(Color.white.opacity(0.22)), lineWidth: 1.5)
            }
            if hovered, cw > 18 {
                Button {
                    edits.cuts.removeAll { $0.id == cut.id }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white, StudioPalette.cut)
                }
                .buttonStyle(.plain)
                .help("Khôi phục đoạn đã cắt")
            }
        }
        .frame(width: cw, height: videoHeight)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(StudioPalette.cut, lineWidth: 1))
        .offset(x: cx)
        .onHover { hoveredCut = $0 ? cut.id : (hoveredCut == cut.id ? nil : hoveredCut) }
    }

    // MARK: Audio & zoom tracks

    private func audioTrack(width: CGFloat, trimEnd: Double) -> some View {
        let peaks = media.waveform
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(StudioPalette.raised.opacity(0.7))
            if peaks.isEmpty || peaks.allSatisfy({ $0 < 0.001 }) {
                Text(peaks.isEmpty ? "Đang đọc âm thanh…" : "Không có âm thanh")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(StudioPalette.secondaryText)
                    .padding(.leading, 10)
            } else {
                Canvas { context, size in
                    let bars = max(1, Int(size.width / 2))
                    var path = Path()
                    for bar in 0..<bars {
                        let index = min(peaks.count - 1, bar * peaks.count / bars)
                        let h = max(1, CGFloat(peaks[index]) * (size.height - 6))
                        path.addRect(CGRect(x: CGFloat(bar) * 2, y: (size.height - h) / 2, width: 1.2, height: h))
                    }
                    context.fill(path, with: .color(StudioPalette.waveform.opacity(0.85)))
                }
                .padding(.vertical, 2)
            }
            Rectangle().fill(Color.black.opacity(0.55)).frame(width: x(edits.trimStart, width))
            Rectangle().fill(Color.black.opacity(0.55)).frame(width: max(0, width - x(trimEnd, width))).offset(x: x(trimEnd, width))
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func zoomTrack(width: CGFloat) -> some View {
        let zooms = edits.zooms.filter { edits.automaticZoom || !$0.automatic }
        return ZStack(alignment: .leading) {
            Color.clear
            ForEach(zooms) { zoom in
                let zx = x(zoom.start, width), zw = max(6, x(zoom.end, width) - zx)
                HStack(spacing: 3) {
                    Image(systemName: "plus.magnifyingglass").font(.system(size: 8, weight: .bold))
                    if zw > 60 { Text(String(format: "%.1f×", zoom.scale)).font(.system(size: 9, weight: .semibold)) }
                }
                .foregroundStyle(.white)
                .frame(width: zw, height: zoomHeight)
                .background(StudioPalette.zoom.opacity(zoom.automatic ? 0.55 : 0.85), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .offset(x: zx)
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            if zoomDragOrigin?.id != zoom.id { zoomDragOrigin = (zoom.id, zoom.start, zoom.end) }
                            guard let origin = zoomDragOrigin,
                                  let i = edits.zooms.firstIndex(where: { $0.id == zoom.id }) else { return }
                            let length = origin.end - origin.start
                            let delta = Double(value.translation.width / max(1, width)) * safeDuration
                            let start = min(max(0, origin.start + delta), safeDuration - length)
                            edits.zooms[i].start = start
                            edits.zooms[i].end = start + length
                        }
                        .onEnded { _ in zoomDragOrigin = nil }
                )
                .help("Kéo để dời đoạn zoom")
            }
        }
    }
}

// MARK: - Subtitle track

extension StudioTimelineView {
    private enum CueDrag { case move, start, end }

    func subtitleTrack(width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Color.clear
            ForEach(edits.subtitles) { cue in
                let cx = x(cue.start, width), cw = max(6, x(cue.end, width) - cx)
                let selected = cue.id == selectedCueID
                ZStack(alignment: .leading) {
                    Text(cue.display(edits.subtitleLines).replacingOccurrences(of: "\n", with: " · "))
                        .font(.system(size: 9.5, weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(Color.black.opacity(0.8))
                        .padding(.horizontal, 6)
                        .frame(width: cw, height: subtitleHeight, alignment: .leading)
                        .clipped()
                        .contentShape(Rectangle())
                        .gesture(cueGesture(cue, width: width, kind: .move))
                        .help("Bấm để chọn và sửa, kéo để dời dòng phụ đề")
                    if selected, cw > 20 {
                        cueHandle(cue, width: width, kind: .start)
                        cueHandle(cue, width: width, kind: .end).offset(x: cw - 6)
                    }
                }
                .frame(width: cw, height: subtitleHeight)
                .background(StudioPalette.subtitle.opacity(selected ? 1 : 0.72), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white.opacity(selected ? 0.9 : 0), lineWidth: 1.5))
                .offset(x: cx)
            }
        }
    }

    private func cueHandle(_ cue: DemoSubtitleCue, width: CGFloat, kind: CueDrag) -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.85))
            .frame(width: 6, height: subtitleHeight)
            .contentShape(Rectangle().inset(by: -3))
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(cueGesture(cue, width: width, kind: kind))
            .help(kind == .start ? "Kéo để đổi thời điểm bắt đầu" : "Kéo để đổi thời điểm kết thúc")
    }

    private func cueGesture(_ cue: DemoSubtitleCue, width: CGFloat, kind: CueDrag) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if cueDragOrigin?.id != cue.id {
                    cueDragOrigin = (cue.id, cue.start, cue.end)
                    onSelectCue?(cue.id)
                }
                guard let origin = cueDragOrigin, abs(value.translation.width) > 1,
                      let i = edits.subtitles.firstIndex(where: { $0.id == cue.id }) else { return }
                let delta = Double(value.translation.width / max(1, width)) * safeDuration
                switch kind {
                case .move:
                    let length = origin.end - origin.start
                    let start = min(max(0, origin.start + delta), safeDuration - length)
                    edits.subtitles[i].start = start
                    edits.subtitles[i].end = start + length
                    onScrub(start)
                case .start:
                    edits.subtitles[i].start = min(max(0, origin.start + delta), origin.end - 0.2)
                    onScrub(edits.subtitles[i].start)
                case .end:
                    edits.subtitles[i].end = max(min(safeDuration, origin.end + delta), origin.start + 0.2)
                    onScrub(edits.subtitles[i].end)
                }
            }
            .onEnded { value in
                if abs(value.translation.width) <= 1 { onScrub(cue.start + 0.01) }
                cueDragOrigin = nil
            }
    }
}

// MARK: - Editor Controls

struct StudioHairline: View {
    var body: some View { Rectangle().fill(StudioPalette.hairline).frame(height: 1) }
}

struct StudioPill: View {
    let text: String
    let icon: String
    var tint: Color = StudioPalette.text

    var body: some View {
        Label(text, systemImage: icon)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.55), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
    }
}

/// Which dashboard tabs show a full-height editor (their page title bar is hidden).
@MainActor
final class StudioChrome: ObservableObject {
    static let shared = StudioChrome()
    @Published var immersiveTabs = ImmersiveTabs()
}

/// Editors open per tab, counted: when one editor replaces another (a different photo),
/// SwiftUI may run the new one's `onAppear` before the old one's `onDisappear`, and a plain
/// set would then lose the tab and bring the sidebar and title bar back.
struct ImmersiveTabs: Equatable {
    private var counts: [Int: Int] = [:]
    mutating func insert(_ tab: Int) { counts[tab, default: 0] += 1 }
    mutating func remove(_ tab: Int) {
        guard let count = counts[tab] else { return }
        counts[tab] = count > 1 ? count - 1 : nil
    }
    func contains(_ tab: Int) -> Bool { counts[tab] != nil }
}

/// What sits behind the photo or video: neutral so colours are judged correctly.
enum StudioCanvasBackdrop: String, CaseIterable, Identifiable {
    case auto, dark, grey, light
    static let storageKey = "StudioCanvasBackdrop"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Tối"
        case .dark: return "Tối sâu"
        case .grey: return "Xám"
        case .light: return "Sáng"
        }
    }
    func color(for scheme: ColorScheme) -> Color {
        switch self {
        case .auto: return Color(white: 0.11)
        case .dark: return Color(white: 0.11)
        case .grey: return Color(white: 0.42)
        case .light: return Color(white: 0.9)
        }
    }
    /// Text and icons drawn straight on the backdrop.
    func ink(for scheme: ColorScheme) -> Color {
        switch self {
        case .light: return Color.black.opacity(0.75)
        default: return Color.white.opacity(0.9)
        }
    }
}

/// Header menu that picks the canvas backdrop.
struct StudioBackdropMenu: View {
    @AppStorage(StudioCanvasBackdrop.storageKey) private var raw = StudioCanvasBackdrop.auto.rawValue

    var body: some View {
        Menu {
            Picker("Nền vùng xem", selection: $raw) {
                ForEach([StudioCanvasBackdrop.auto, .grey, .light]) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(StudioPalette.text)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Nền vùng xem: Tối / Xám / Sáng (nền trung tính giúp chỉnh màu chính xác)")
    }
}

struct StudioIconButtonStyle: ButtonStyle {
    var active = false
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(active ? StudioPalette.trim : StudioPalette.text.opacity(enabled ? 0.9 : 0.3))
            .frame(width: 30, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : (hovered || active ? 0.08 : 0)))
            )
            .contentShape(Rectangle())
            .onHover { hovered = $0 && enabled }
    }
}

/// Inspector tab in the photo, video and reel editors: icon only with the name as tooltip,
/// so six tabs fit without shrinking their labels unevenly.
struct StudioTabButton: View {
    let icon: String
    let title: String
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? StudioPalette.text : StudioPalette.secondaryText.opacity(hovered ? 1.4 : 1))
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(selected ? StudioPalette.panel : (hovered ? StudioPalette.fill : Color.clear),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Studio toolbar buttons: the app's standard button at the compact size.
struct StudioToolbarButtonStyle: ButtonStyle {
    var prominent = false
    var tint: Color = TransToolsTheme.accent

    func makeBody(configuration: Configuration) -> some View {
        TransToolsActionButtonStyle(prominent: prominent, tint: tint, height: 32)
            .makeBody(configuration: configuration)
    }
}
