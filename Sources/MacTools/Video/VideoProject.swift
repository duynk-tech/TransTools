import SharedCore
import Foundation
import CoreGraphics

enum DemoPhase: String { case idle, countdown, recording, paused, finishing, editing, exporting, failed }
struct DemoPointerSample: Codable, Equatable {
    var time: Double
    var x: Double
    var y: Double
    var click: Bool
    var inside: Bool
}
struct DemoZoom: Codable, Equatable, Identifiable {
    var id = UUID()
    var start: Double
    var end: Double
    var x: Double
    var y: Double
    var scale: Double = 1.6
    var automatic = false
}
struct DemoCropRect: Codable, Equatable {
    var x: Double = 0
    var y: Double = 0
    var width: Double = 1
    var height: Double = 1

    static let full = DemoCropRect(x: 0, y: 0, width: 1, height: 1)

    var isFull: Bool {
        abs(x) < 0.001 && abs(y) < 0.001 && abs(width - 1) < 0.001 && abs(height - 1) < 0.001
    }

    func clamped() -> DemoCropRect {
        let w = min(1.0, max(0.15, width))
        let h = min(1.0, max(0.15, height))
        let cx = min(1.0 - w, max(0.0, x))
        let cy = min(1.0 - h, max(0.0, y))
        return DemoCropRect(x: cx, y: cy, width: w, height: h)
    }
}

struct DemoCutSegment: Codable, Equatable, Identifiable {
    var id = UUID()
    var start: Double
    var end: Double
    var label: String = "Đoạn cắt"
}

/// One subtitle line, timed in source (recording) time so trims and cuts never shift it.
struct DemoSubtitleCue: Codable, Equatable, Identifiable {
    var id = UUID()
    var start: Double
    var end: Double
    var text: String
    var translation: String = ""

    /// Text shown for a line mode: "original", "translation" or "both".
    func display(_ lines: String) -> String {
        let original = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let translated = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        switch lines {
        case "translation": return translated.isEmpty ? original : translated
        case "both": return translated.isEmpty ? original : original + "\n" + translated
        default: return original
        }
    }
}

struct DemoEdits: Codable, Equatable {
    var trimStart: Double = 0
    var trimEnd: Double = 0
    var automaticZoom = true
    var zooms: [DemoZoom] = []
    var cursorScale: Double = 1.5
    var clickHighlight = true
    var padding: Double = 48
    var cornerRadius: Double = 18
    var originalAspect = false
    var background = "mint"
    var backgroundImage: String?

    // Crop & Aspect Ratio
    var crop: DemoCropRect = .full
    var aspectPreset: String = "16:9" // "16:9", "original", "9:16", "1:1", "4:3"

    // Multi-segment Cut & Speed
    var cuts: [DemoCutSegment] = []
    var playbackSpeed: Double = 1.0

    // Audio Mixer & Background Music (BGM)
    var systemAudioVolume: Double = 0.85
    var microphoneVolume: Double = 1.0
    var bgmFileName: String? = nil
    var bgmDisplayName: String? = nil
    var bgmVolume: Double = 0.35
    var bgmStartOffset: Double = 0.0
    var bgmLoop: Bool = true
    var bgmFadeInOut: Bool = true

    // Text / Watermark Overlay
    var overlayText: String = ""
    var overlayPosition: String = "bottom" // "bottom", "top", "topRight", "bottomLeft"
    var overlayStyle: String = "pill" // "pill", "glass", "minimal", "accent"

    // Color Grading & Frame Styling (Studio Pro)
    var colorFilter: String = "none" // "none", "vibrant", "warm", "cool", "cinema", "mono"
    var brightness: Double = 0.0 // -0.25 ... 0.25
    var contrast: Double = 1.0 // 0.75 ... 1.35
    var saturation: Double = 1.0 // 0.0 ... 1.6
    var sharpness: Double = 0.0 // 0.0 ... 1.0
    var vignette: Double = 0.0 // 0.0 ... 1.0
    var fadeInDuration: Double = 0.0 // 0.0 ... 2.0
    var fadeOutDuration: Double = 0.0 // 0.0 ... 2.0
    var shadowOpacity: Double = 0.35 // 0.0 ... 0.85
    var borderOpacity: Double = 0.22 // 0.0 ... 0.8

    // Subtitles
    var subtitles: [DemoSubtitleCue] = []
    var burnSubtitles = false
    var subtitleLines: String = "original" // "original", "translation", "both"
    var subtitleSize: Double = 1.0 // 0.7 ... 1.5

    init() {}

    enum CodingKeys: String, CodingKey {
        case trimStart, trimEnd, automaticZoom, zooms, cursorScale, clickHighlight
        case padding, cornerRadius, originalAspect, background, backgroundImage
        case crop, aspectPreset, cuts, playbackSpeed
        case systemAudioVolume, microphoneVolume, bgmFileName, bgmDisplayName
        case bgmVolume, bgmStartOffset, bgmLoop, bgmFadeInOut
        case overlayText, overlayPosition, overlayStyle
        case colorFilter, brightness, contrast, saturation, sharpness, vignette
        case fadeInDuration, fadeOutDuration, shadowOpacity, borderOpacity
        case subtitles, burnSubtitles, subtitleLines, subtitleSize
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        trimStart = try c.decodeIfPresent(Double.self, forKey: .trimStart) ?? 0
        trimEnd = try c.decodeIfPresent(Double.self, forKey: .trimEnd) ?? 0
        automaticZoom = try c.decodeIfPresent(Bool.self, forKey: .automaticZoom) ?? true
        zooms = try c.decodeIfPresent([DemoZoom].self, forKey: .zooms) ?? []
        cursorScale = try c.decodeIfPresent(Double.self, forKey: .cursorScale) ?? 1.5
        clickHighlight = try c.decodeIfPresent(Bool.self, forKey: .clickHighlight) ?? true
        padding = try c.decodeIfPresent(Double.self, forKey: .padding) ?? 48
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 18
        originalAspect = try c.decodeIfPresent(Bool.self, forKey: .originalAspect) ?? false
        background = try c.decodeIfPresent(String.self, forKey: .background) ?? "mint"
        backgroundImage = try c.decodeIfPresent(String.self, forKey: .backgroundImage)
        crop = (try c.decodeIfPresent(DemoCropRect.self, forKey: .crop) ?? .full).clamped()
        let decodedAspect = try c.decodeIfPresent(String.self, forKey: .aspectPreset)
        aspectPreset = decodedAspect ?? (originalAspect ? "original" : "16:9")
        cuts = try c.decodeIfPresent([DemoCutSegment].self, forKey: .cuts) ?? []
        playbackSpeed = min(2.0, max(0.5, try c.decodeIfPresent(Double.self, forKey: .playbackSpeed) ?? 1.0))
        systemAudioVolume = min(1.5, max(0.0, try c.decodeIfPresent(Double.self, forKey: .systemAudioVolume) ?? 0.85))
        microphoneVolume = min(1.5, max(0.0, try c.decodeIfPresent(Double.self, forKey: .microphoneVolume) ?? 1.0))
        bgmFileName = try c.decodeIfPresent(String.self, forKey: .bgmFileName)
        bgmDisplayName = try c.decodeIfPresent(String.self, forKey: .bgmDisplayName)
        bgmVolume = min(1.5, max(0.0, try c.decodeIfPresent(Double.self, forKey: .bgmVolume) ?? 0.35))
        bgmStartOffset = max(0.0, try c.decodeIfPresent(Double.self, forKey: .bgmStartOffset) ?? 0.0)
        bgmLoop = try c.decodeIfPresent(Bool.self, forKey: .bgmLoop) ?? true
        bgmFadeInOut = try c.decodeIfPresent(Bool.self, forKey: .bgmFadeInOut) ?? true
        overlayText = try c.decodeIfPresent(String.self, forKey: .overlayText) ?? ""
        overlayPosition = try c.decodeIfPresent(String.self, forKey: .overlayPosition) ?? "bottom"
        overlayStyle = try c.decodeIfPresent(String.self, forKey: .overlayStyle) ?? "pill"
        colorFilter = try c.decodeIfPresent(String.self, forKey: .colorFilter) ?? "none"
        brightness = min(0.3, max(-0.3, try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 0.0))
        contrast = min(1.5, max(0.6, try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1.0))
        saturation = min(1.8, max(0.0, try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 1.0))
        sharpness = min(1.0, max(0.0, try c.decodeIfPresent(Double.self, forKey: .sharpness) ?? 0.0))
        vignette = min(1.0, max(0.0, try c.decodeIfPresent(Double.self, forKey: .vignette) ?? 0.0))
        fadeInDuration = min(2.0, max(0.0, try c.decodeIfPresent(Double.self, forKey: .fadeInDuration) ?? 0.0))
        fadeOutDuration = min(2.0, max(0.0, try c.decodeIfPresent(Double.self, forKey: .fadeOutDuration) ?? 0.0))
        shadowOpacity = min(0.9, max(0.0, try c.decodeIfPresent(Double.self, forKey: .shadowOpacity) ?? 0.35))
        borderOpacity = min(0.9, max(0.0, try c.decodeIfPresent(Double.self, forKey: .borderOpacity) ?? 0.22))
        subtitles = try c.decodeIfPresent([DemoSubtitleCue].self, forKey: .subtitles) ?? []
        burnSubtitles = try c.decodeIfPresent(Bool.self, forKey: .burnSubtitles) ?? false
        subtitleLines = try c.decodeIfPresent(String.self, forKey: .subtitleLines) ?? "original"
        subtitleSize = min(1.5, max(0.7, try c.decodeIfPresent(Double.self, forKey: .subtitleSize) ?? 1.0))
    }
}

enum DemoTimeMap {
    static func keptRanges(duration: Double, edits: DemoEdits) -> [ClosedRange<Double>] {
        let safeDuration = max(0.1, duration)
        let start = max(0, min(edits.trimStart, safeDuration - 0.05))
        let end = min(safeDuration, edits.trimEnd > 0 ? max(start + 0.05, edits.trimEnd) : safeDuration)
        guard end > start else { return [start...min(safeDuration, start + 0.05)] }

        let validCuts = edits.cuts
            .map { DemoCutSegment(id: $0.id, start: max(start, $0.start), end: min(end, $0.end), label: $0.label) }
            .filter { $0.end - $0.start >= 0.05 }
            .sorted { $0.start < $1.start }

        var mergedCuts: [ClosedRange<Double>] = []
        for cut in validCuts {
            let range = cut.start...cut.end
            if let last = mergedCuts.last, range.lowerBound <= last.upperBound + 0.01 {
                mergedCuts[mergedCuts.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                mergedCuts.append(range)
            }
        }

        var result: [ClosedRange<Double>] = []
        var cursor = start
        for cut in mergedCuts {
            if cut.lowerBound - cursor >= 0.04 {
                result.append(cursor...cut.lowerBound)
            }
            cursor = max(cursor, cut.upperBound)
        }
        if end - cursor >= 0.04 {
            result.append(cursor...end)
        }
        if result.isEmpty {
            return [start...min(end, start + 0.1)]
        }
        return result
    }

    static func outputDuration(duration: Double, edits: DemoEdits) -> Double {
        let speed = min(2.0, max(0.5, edits.playbackSpeed))
        let kept = keptRanges(duration: duration, edits: edits).reduce(0.0) { $0 + ($1.upperBound - $1.lowerBound) }
        return max(0.05, kept / speed)
    }

    static func sourceTime(forCompositionTime compTime: Double, keptRanges: [ClosedRange<Double>], speed: Double) -> Double {
        let safeSpeed = min(2.0, max(0.5, speed))
        var remainingSourceSeconds = max(0, compTime) * safeSpeed
        for range in keptRanges {
            let length = range.upperBound - range.lowerBound
            if remainingSourceSeconds <= length {
                return range.lowerBound + remainingSourceSeconds
            }
            remainingSourceSeconds -= length
        }
        return keptRanges.last?.upperBound ?? 0
    }

    static func compositionTime(forSourceTime sourceTime: Double, keptRanges: [ClosedRange<Double>], speed: Double) -> Double {
        let safeSpeed = min(2.0, max(0.5, speed))
        var accumulatedSource: Double = 0
        for range in keptRanges {
            if sourceTime <= range.lowerBound {
                return accumulatedSource / safeSpeed
            }
            if sourceTime <= range.upperBound {
                accumulatedSource += (sourceTime - range.lowerBound)
                return accumulatedSource / safeSpeed
            }
            accumulatedSource += (range.upperBound - range.lowerBound)
        }
        return accumulatedSource / safeSpeed
    }
}
struct DemoProject: Codable, Identifiable {
    var schemaVersion = 1
    var id = UUID()
    var created = Date()
    var title: String
    var width: Int
    var height: Int
    var duration: Double = 0
    var interrupted = true
    var stopReason: String?
    var bakedCursor = true
    var hasSystemAudio = false
    var hasMicrophone = false
    var droppedFrames = 0
    var edits = DemoEdits()
}
/// Coordinates are stored top-down in source space, independent of Retina scale.
enum DemoGeometry {
    static func normalize(_ point: CGPoint, in rect: CGRect) -> CGPoint? {
        guard rect.width > 0, rect.height > 0, rect.contains(point) else { return nil }
        return CGPoint(x: (point.x - rect.minX) / rect.width, y: (point.y - rect.minY) / rect.height)
    }
    static func captureSize(points: CGSize, scale: CGFloat) -> CGSize {
        let w = points.width * scale, h = points.height * scale
        let factor = min(1, 3840 / max(2, w, h))
        return CGSize(width: max(2, floor(w * factor / 2) * 2), height: max(2, floor(h * factor / 2) * 2))
    }
    static func crop(center: CGPoint, scale: Double) -> CGRect {
        let side = 1 / min(2, max(1, scale))
        return CGRect(x: min(1 - side, max(0, center.x - side / 2)),
                      y: min(1 - side, max(0, center.y - side / 2)), width: side, height: side)
    }
}
struct DemoTimeline {
    private(set) var start: Double?
    private(set) var pauseStart: Double?
    private(set) var removed: Double = 0
    mutating func begin(_ time: Double) { start = time; pauseStart = nil; removed = 0 }
    mutating func pause(_ time: Double) { if start != nil, pauseStart == nil { pauseStart = time } }
    mutating func resume(_ time: Double) {
        if let pauseStart { removed += max(0, time - pauseStart); self.pauseStart = nil }
    }
    func elapsed(_ hostTime: Double) -> Double { max(0, (pauseStart ?? hostTime) - (start ?? hostTime) - removed) }
    func time(_ hostTime: Double) -> Double? {
        guard let start, pauseStart == nil else { return nil }
        return max(0, hostTime - start - removed)
    }
}
enum DemoMotion {
    static func automaticZooms(_ samples: [DemoPointerSample]) -> [DemoZoom] {
        let clicks = samples.filter { $0.click && $0.inside }.sorted { $0.time < $1.time }
        var result: [DemoZoom] = []
        var lastClick: Double?
        for click in clicks {
            if let lastClick, click.time - lastClick < 1.5, !result.isEmpty {
                result[result.count - 1].end = click.time + 1.45
            } else {
                result.append(DemoZoom(start: max(0, click.time - 0.3), end: click.time + 1.45, x: click.x, y: click.y, automatic: true))
            }
            lastClick = click.time
        }
        return merge(result)
    }
    static func merge(_ zooms: [DemoZoom]) -> [DemoZoom] {
        var result: [DemoZoom] = []
        for var zoom in zooms.sorted(by: { $0.start < $1.start }) where zoom.end > zoom.start {
            zoom.start = max(0, zoom.start); zoom.scale = min(2, max(1, zoom.scale))
            zoom.x = min(1, max(0, zoom.x)); zoom.y = min(1, max(0, zoom.y))
            if let last = result.last, zoom.start <= last.end {
                result[result.count - 1].end = max(last.end, zoom.end)
                result[result.count - 1].scale = max(last.scale, zoom.scale)
            } else { result.append(zoom) }
        }
        return result
    }
    static func crop(at time: Double, zooms: [DemoZoom]) -> CGRect {
        guard let zoom = merge(zooms).first(where: { $0.start <= time && time <= $0.end }) else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let duration = zoom.end - zoom.start
        let ramp = min(0.3, duration / 2), tail = min(0.45, duration / 2)
        let factor = min(1, (time - zoom.start) / max(0.001, ramp), (zoom.end - time) / max(0.001, tail))
        let eased = factor * factor * (3 - 2 * factor)
        return DemoGeometry.crop(center: CGPoint(x: zoom.x, y: zoom.y), scale: 1 + (zoom.scale - 1) * eased)
    }
    static func pointer(at time: Double, samples: [DemoPointerSample]) -> DemoPointerSample? {
        guard !samples.isEmpty else { return nil }
        var low = 0, high = samples.count
        while low < high { let mid = (low + high) / 2; if samples[mid].time <= time { low = mid + 1 } else { high = mid } }
        guard low > 0 else { return nil }
        let a = samples[low - 1]
        guard a.inside, time - a.time < 0.25 else { return nil }
        guard low < samples.count else { return a }
        let b = samples[low]
        guard b.inside, !a.click, !b.click, b.time - a.time < 0.1 else { return a }
        let f = min(1, max(0, (time - a.time) / max(0.001, b.time - a.time)))
        return DemoPointerSample(time: time, x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f, click: false, inside: true)
    }
}

struct DemoProjectStore {
    let root: URL
    init(root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("TransTools/DemoProjects", isDirectory: true)) { self.root = root }
    func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func save(_ project: DemoProject) throws {
        let directory = folder(project.id)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(project).write(to: directory.appendingPathComponent("project.json"), options: .atomic)
    }
    func projects() -> [DemoProject] {
        let directories = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return directories.compactMap { url in
            guard let data = try? Data(contentsOf: url.appendingPathComponent("project.json")),
                  let project = try? JSONDecoder().decode(DemoProject.self, from: data), project.schemaVersion == 1 else { return nil }
            return project
        }.sorted { $0.created > $1.created }
    }
    func samples(_ id: UUID) -> [DemoPointerSample] {
        guard let data = try? Data(contentsOf: folder(id).appendingPathComponent("pointer.jsonl")), let text = String(data: data, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { try? JSONDecoder().decode(DemoPointerSample.self, from: Data($0.utf8)) }
    }
}
