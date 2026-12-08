import SharedCore
import AppKit
import AVFoundation
import CoreImage
import Speech
import UniformTypeIdentifiers

struct DemoTimedWord: Equatable, Sendable {
    var text: String
    var start: Double
    var end: Double
}

// MARK: - Cues & SRT

enum DemoSubtitles {
    /// Groups recognised words into readable cues: a cue ends at a sentence end, a pause,
    /// or when it gets too long to read.
    static func cues(from words: [DemoTimedWord], maxCharacters: Int = 84, maxDuration: Double = 6, pause: Double = 0.7,
                     minimumDuration: Double = 0.8) -> [DemoSubtitleCue] {
        var cues: [DemoSubtitleCue] = []
        var current: [DemoTimedWord] = []
        func flush() {
            guard let first = current.first, let last = current.last else { return }
            let text = join(current.map(\.text))
            if !text.isEmpty { cues.append(DemoSubtitleCue(start: first.start, end: max(last.end, first.start + 0.1), text: text)) }
            current = []
        }
        for word in words.sorted(by: { $0.start < $1.start }) {
            let piece = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !piece.isEmpty else { continue }
            if let first = current.first, let last = current.last {
                let length = join(current.map(\.text)).count + 1 + piece.count
                if word.start - last.end > pause || length > maxCharacters || word.end - first.start > maxDuration { flush() }
            }
            current.append(DemoTimedWord(text: piece, start: word.start, end: word.end))
            if let end = piece.last, ".?!…。？！".contains(end), join(current.map(\.text)).count >= 12 { flush() }
        }
        flush()
        // Short cues stay up long enough to read, without running into the next one.
        for index in cues.indices {
            let limit = index + 1 < cues.count ? cues[index + 1].start - 0.05 : .greatestFiniteMagnitude
            cues[index].end = min(max(cues[index].end, cues[index].start + minimumDuration), max(cues[index].end, limit))
        }
        return cues
    }

    /// Joins word pieces, without a space before punctuation.
    static func join(_ pieces: [String]) -> String {
        var text = ""
        for piece in pieces {
            if text.isEmpty || piece.first.map({ ",.;:!?…)%」』。，、？！".contains($0) }) == true { text += piece } else { text += " " + piece }
        }
        return text
    }

    /// Cues moved to output time: trims and cuts removed, playback speed applied. A cue
    /// that spans a cut keeps the part before and after it as one cue.
    static func outputCues(_ cues: [DemoSubtitleCue], duration: Double, edits: DemoEdits) -> [DemoSubtitleCue] {
        let kept = DemoTimeMap.keptRanges(duration: duration, edits: edits)
        let speed = edits.playbackSpeed
        return cues.sorted { $0.start < $1.start }.compactMap { cue in
            let overlapping = kept.filter { $0.upperBound > cue.start && $0.lowerBound < cue.end }
            guard let first = overlapping.first, let last = overlapping.last else { return nil }
            let start = DemoTimeMap.compositionTime(forSourceTime: max(cue.start, first.lowerBound), keptRanges: kept, speed: speed)
            let end = DemoTimeMap.compositionTime(forSourceTime: min(cue.end, last.upperBound), keptRanges: kept, speed: speed)
            guard end - start >= 0.15 else { return nil }
            var moved = cue
            moved.start = start
            moved.end = end
            return moved
        }
    }

    static func srt(_ cues: [DemoSubtitleCue], duration: Double, edits: DemoEdits) -> String {
        outputCues(cues, duration: duration, edits: edits)
            .map { ($0, $0.display(edits.subtitleLines)) }
            .filter { !$0.1.isEmpty }
            .enumerated()
            .map { index, entry in
                "\(index + 1)\n\(TimestampFormatter.format(entry.0.start)) --> \(TimestampFormatter.format(entry.0.end))\n\(entry.1)\n"
            }
            .joined(separator: "\n")
    }

    /// Cue showing at a source time.
    static func active(at time: Double, in cues: [DemoSubtitleCue]) -> DemoSubtitleCue? {
        cues.last { $0.start <= time && time < $0.end }
    }

    /// Keeps cues inside the recording, ordered, at least 0.2 s long.
    static func clamped(_ cues: [DemoSubtitleCue], duration: Double) -> [DemoSubtitleCue] {
        cues.map { cue in
            var cue = cue
            cue.start = max(0, min(cue.start, duration - 0.2))
            cue.end = max(cue.start + 0.2, min(duration, cue.end))
            return cue
        }.sorted { $0.start < $1.start }
    }
}

// MARK: - Burned-in rendering

/// Rasterised cue images, a few at a time: frames are rendered in order, so the current
/// cue is nearly always cached.
final class DemoSubtitleImageCache: @unchecked Sendable {
    private let lock = NSLock()
    private var images: [String: CIImage] = [:]
    private var order: [String] = []

    func image(for key: String, make: () -> CIImage?) -> CIImage? {
        lock.lock()
        if let cached = images[key] { lock.unlock(); return cached }
        lock.unlock()
        guard let made = make() else { return nil }
        lock.lock()
        images[key] = made
        order.append(key)
        if order.count > 6 { images.removeValue(forKey: order.removeFirst()) }
        lock.unlock()
        return made
    }
}

extension DemoRenderer {
    /// White text on a dark rounded plate, wrapped to `maxWidth`; a translation line
    /// below the original is drawn smaller and warmer.
    static func makeSubtitleImage(_ text: String, outputHeight: CGFloat, maxWidth: CGFloat, scale: Double) -> CIImage? {
        let lines = text.components(separatedBy: "\n")
        guard let firstLine = lines.first, !firstLine.isEmpty else { return nil }
        let size = max(14, outputHeight * 0.042 * CGFloat(scale))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.6)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        let string = NSMutableAttributedString(string: firstLine, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph, .shadow: shadow
        ])
        if lines.count > 1 {
            string.append(NSAttributedString(string: "\n" + lines.dropFirst().joined(separator: " "), attributes: [
                .font: NSFont.systemFont(ofSize: size * 0.86, weight: .medium),
                .foregroundColor: NSColor(calibratedRed: 1.0, green: 0.90, blue: 0.58, alpha: 1), .paragraphStyle: paragraph, .shadow: shadow
            ]))
        }
        let padX = size * 0.6, padY = size * 0.32
        let bounds = string.boundingRect(with: NSSize(width: maxWidth - padX * 2, height: .greatestFiniteMagnitude),
                                         options: [.usesLineFragmentOrigin, .usesFontLeading])
        let width = Int(ceil(bounds.width + padX * 2)), height = Int(ceil(bounds.height + padY * 2))
        guard width > 4, height > 4,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let plate = CGRect(x: 0, y: 0, width: width, height: height)
        context.addPath(CGPath(roundedRect: plate, cornerWidth: size * 0.35, cornerHeight: size * 0.35, transform: nil))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.72))
        context.fillPath()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        string.draw(with: NSRect(x: padX, y: padY, width: CGFloat(width) - padX * 2, height: CGFloat(height) - padY * 2),
                    options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage().map { CIImage(cgImage: $0) }
    }

    /// Composites the cue active at `time` near the bottom, above a bottom watermark.
    static func overlaySubtitle(on image: CIImage, time: Double, settings: DemoRenderSettings, output: CGRect) -> CIImage {
        guard !settings.subtitles.isEmpty, let cue = DemoSubtitles.active(at: time, in: settings.subtitles) else { return image }
        let edits = settings.project.edits
        let text = cue.display(edits.subtitleLines)
        guard !text.isEmpty else { return image }
        let key = "\(cue.id)|\(text)|\(edits.subtitleSize)|\(Int(output.width))x\(Int(output.height))"
        guard let plate = settings.subtitleCache.image(for: key, make: {
            makeSubtitleImage(text, outputHeight: output.height, maxWidth: output.width * 0.86, scale: edits.subtitleSize)
        }) else { return image }
        var bottom = output.height * 0.06
        if let badge = settings.overlayBadge, ["bottom", "bottomLeft"].contains(edits.overlayPosition) {
            bottom = max(bottom, 28 + badge.extent.height + 14)
        }
        let origin = CGPoint(x: (output.width - plate.extent.width) / 2, y: bottom)
        return plate.transformed(by: CGAffineTransform(translationX: origin.x, y: origin.y)).composited(over: image).cropped(to: output)
    }
}

// MARK: - Transcription

enum DemoSubtitleTranscriber {
    static func failure(_ text: String) -> NSError {
        NSError(domain: "DemoSubtitles", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
    }

    /// Mixes the recording's system audio and microphone into one temporary 16 kHz mono
    /// file, in source time.
    static func extractAudio(folder: URL) async throws -> URL {
        let composition = AVMutableComposition()
        // The composition reads through these assets, so they must outlive the reader.
        var sources: [AVURLAsset] = []
        for name in ["source.mp4", "microphone.m4a"] {
            let url = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let asset = AVURLAsset(url: url)
            sources.append(asset)
            for track in try await asset.loadTracks(withMediaType: .audio) {
                let range = try await track.load(.timeRange)
                guard range.duration.seconds > 0.05,
                      let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                try target.insertTimeRange(range, of: track, at: range.start)
            }
        }
        let tracks = composition.tracks(withMediaType: .audio)
        guard !tracks.isEmpty else { throw failure("Video này không có âm thanh để tạo phụ đề.") }
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false) else {
            throw failure("Không tách được âm thanh của video.")
        }
        let reader = try AVAssetReader(asset: composition)
        let mix = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false
        ])
        reader.add(mix)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("transtools-subtitle-\(UUID().uuidString).caf")
        do {
            let file = try AVAudioFile(forWriting: output, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            guard reader.startReading() else { throw reader.error ?? failure("Không đọc được âm thanh của video.") }
            while let sample = mix.copyNextSampleBuffer() {
                try Task.checkCancellation()
                let frames = CMSampleBufferGetNumSamples(sample)
                guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { continue }
                buffer.frameLength = AVAudioFrameCount(frames)
                let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList)
                guard status == noErr else { throw failure("Không đọc được âm thanh của video.") }
                try file.write(from: buffer)
            }
            guard reader.status == .completed else { throw reader.error ?? failure("Không đọc được âm thanh của video.") }
            withExtendedLifetime(sources) {}
        } catch {
            reader.cancelReading()
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        return output
    }

    /// Apple's newer on-device engine when available, else the classic recogniser.
    static func words(audio: URL, localeIdentifier: String, progress: @escaping @Sendable (Double) -> Void) async throws -> (words: [DemoTimedWord], engine: String) {
        if #available(macOS 26.0, *), SpeechTranscriber.isAvailable,
           await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeIdentifier)) != nil {
            do {
                let words = try await SpeechAnalyzerBackend.transcribeFile(audio, localeIdentifier: localeIdentifier)
                return (words.map { DemoTimedWord(text: $0.0, start: $0.1, end: $0.2) }, "SpeechAnalyzer")
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Fall through to the classic recogniser.
            }
        }
        return (try await classicWords(audio: audio, localeIdentifier: localeIdentifier, progress: progress), "SFSpeechRecognizer")
    }

    /// SFSpeechRecognizer in ~50 s chunks, on device when the locale allows it.
    static func classicWords(audio: URL, localeIdentifier: String, progress: @escaping @Sendable (Double) -> Void) async throws -> [DemoTimedWord] {
        // Asking without a usage description aborts the process (e.g. under xctest).
        guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else {
            throw failure("Ứng dụng thiếu mô tả quyền Nhận dạng lời nói.")
        }
        let status = await withCheckedContinuation { reply in SFSpeechRecognizer.requestAuthorization { reply.resume(returning: $0) } }
        guard status == .authorized else {
            throw failure("Cần cho phép Nhận dạng lời nói trong Cài đặt hệ thống › Quyền riêng tư & Bảo mật để tạo phụ đề.")
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)), recognizer.isAvailable else {
            throw failure("Máy chưa hỗ trợ nhận dạng ngôn ngữ này.")
        }
        let file = try AVAudioFile(forReading: audio)
        let format = file.processingFormat
        let chunk = AVAudioFrameCount(format.sampleRate * 50)
        var words: [DemoTimedWord] = []
        var position: AVAudioFramePosition = 0
        while position < file.length {
            try Task.checkCancellation()
            let count = min(chunk, AVAudioFrameCount(file.length - position))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { break }
            file.framePosition = position
            try file.read(into: buffer, frameCount: count)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = false
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            request.append(buffer)
            request.endAudio()
            let offset = Double(position) / format.sampleRate
            for segment in try await recognize(request, with: recognizer) {
                words.append(DemoTimedWord(text: segment.substring, start: offset + segment.timestamp, end: offset + segment.timestamp + segment.duration))
            }
            position += AVAudioFramePosition(count)
            progress(Double(position) / Double(max(1, file.length)))
        }
        return words
    }

    private static func recognize(_ request: SFSpeechAudioBufferRecognitionRequest, with recognizer: SFSpeechRecognizer) async throws -> [SFTranscriptionSegment] {
        final class Once: @unchecked Sendable { var done = false; var task: SFSpeechRecognitionTask? }
        let once = Once()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { reply in
                once.task = recognizer.recognitionTask(with: request) { result, error in
                    guard !once.done else { return }
                    if let result, result.isFinal {
                        once.done = true
                        reply.resume(returning: result.bestTranscription.segments)
                    } else if let error {
                        once.done = true
                        // "No speech detected" in a silent chunk is not a failure.
                        if (error as NSError).code == 1110 || (error as NSError).code == 203 { reply.resume(returning: []) }
                        else { reply.resume(throwing: error) }
                    }
                }
            }
        } onCancel: {
            once.task?.cancel()
        }
    }

    // MARK: - Supported speech languages

    enum SubtitleSpeechLanguage: String, CaseIterable, Identifiable {
        case vietnamese = "vi-VN"
        case english = "en-US"
        case japanese = "ja-JP"
        case chinese = "zh-CN"
        case korean = "ko-KR"

        var id: String { rawValue }
        var speechLocale: String { rawValue }

        var flag: String {
            switch self {
            case .vietnamese: return "🇻🇳"
            case .english: return "🇺🇸"
            case .japanese: return "🇯🇵"
            case .chinese: return "🇨🇳"
            case .korean: return "🇰🇷"
            }
        }

        var displayName: String {
            switch self {
            case .vietnamese: return "Tiếng Việt"
            case .english: return "Tiếng Anh"
            case .japanese: return "Tiếng Nhật"
            case .chinese: return "Tiếng Trung"
            case .korean: return "Tiếng Hàn"
            }
        }
    }
}

// MARK: - Editor state

/// Runs subtitle generation for the open video project and reports progress to the editor.
@MainActor final class DemoSubtitleController: ObservableObject {
    static let shared = DemoSubtitleController()

    @Published private(set) var running = false
    @Published private(set) var progress: Double?
    @Published var status = ""
    @Published var sourceLanguage: DemoSubtitleTranscriber.SubtitleSpeechLanguage = DemoSubtitleTranscriber.SubtitleSpeechLanguage(rawValue: UserDefaults.standard.string(forKey: "TransTools_VideoSubtitleSource") ?? "") ?? .vietnamese {
        didSet { UserDefaults.standard.set(sourceLanguage.rawValue, forKey: "TransTools_VideoSubtitleSource") }
    }
    private var task: Task<Void, Never>?

    func cancel() {
        task?.cancel()
        task = nil
        running = false
        progress = nil
        status = "Đã dừng."
    }

    /// Transcribes the recording and replaces the project's cues (one undo step).
    func generate(for editor: DemoRecordingController) {
        guard !running, let project = editor.project else { return }
        let folder = editor.store.folder(project.id)
        let source = sourceLanguage
        running = true
        progress = nil
        status = "Đang tách âm thanh…"
        task = Task { [weak self] in
            guard let self else { return }
            var audio: URL?
            defer {
                if let audio { try? FileManager.default.removeItem(at: audio) }
                self.running = false
                self.progress = nil
            }
            do {
                let extracted = try await DemoSubtitleTranscriber.extractAudio(folder: folder)
                audio = extracted
                self.status = "Đang nhận dạng lời nói (\(source.displayName))…"
                let result = try await DemoSubtitleTranscriber.words(audio: extracted, localeIdentifier: source.speechLocale) { value in
                    Task { @MainActor in self.progress = value }
                }
                let cues = DemoSubtitles.cues(from: result.words)
                guard !cues.isEmpty else { self.status = "Không nghe thấy lời nói nào trong video."; return }
                try Task.checkCancellation()
                guard var edits = editor.project?.edits, editor.project?.id == project.id else { return }
                edits.subtitles = DemoSubtitles.clamped(cues, duration: project.duration)
                edits.burnSubtitles = true
                editor.setEdits(edits)
                self.status = "Đã tạo \(cues.count) dòng phụ đề (\(result.engine)). Sửa trực tiếp trên timeline hoặc trong danh sách."
            } catch is CancellationError {
                self.status = "Đã dừng tạo phụ đề."
            } catch {
                self.status = "Chưa tạo được phụ đề: \(error.localizedDescription)"
            }
        }
    }

    func exportSRT(for editor: DemoRecordingController) {
        guard let project = editor.project, !project.edits.subtitles.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "srt") ?? .plainText]
        let title = project.title.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = "\(title.isEmpty ? "Video Studio" : title).srt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try DemoSubtitles.srt(project.edits.subtitles, duration: project.duration, edits: project.edits).write(to: url, atomically: true, encoding: .utf8)
            status = "Đã xuất \(url.lastPathComponent). Mốc thời gian đã khớp với đoạn cắt và tốc độ."
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            status = "Chưa xuất được SRT: \(error.localizedDescription)"
        }
    }
}
