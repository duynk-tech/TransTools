import AppKit
import AVFoundation
import CoreImage
import Speech
import SharedCore

/// Shared source/timeline math, independent from the UI and used by preview/export.
enum ReelTimelineEngine {
    static func snap(_ value: Double, targets: [Double], tolerance: Double, enabled: Bool) -> Double {
        guard enabled, let nearest = targets.filter({ $0.isFinite }).min(by: { abs($0-value) < abs($1-value) }), abs(nearest-value) <= tolerance else { return max(0, value) }
        return max(0, nearest)
    }
    static func audioRange(start: Double, end: Double, sourceLength: Double) -> ClosedRange<Double> {
        let length = max(0.02, sourceLength.isFinite ? sourceLength : 0.02)
        let a = min(length - 0.02, max(0, start.isFinite ? start : 0))
        return a...min(length, max(a + 0.02, end.isFinite ? end : length))
    }
    static func collage(_ project: ReelProject, indices: [Int]) -> ReelProject {
        let indices = Array(Set(indices)).sorted().filter { project.clips.indices.contains($0) }
        guard (2...3).contains(indices.count), indices.allSatisfy({ project.clips[$0].kind == .photo && !project.clips[$0].locked }),
              indices == Array(indices[0]..<(indices[0] + indices.count)) else { return project }
        var result = project
        let first = indices[0], start = project.clipStarts[first]
        let duration = indices.reduce(0.0) { $0 + project.clips[$1].outputDuration - ($1 == first ? 0 : project.transitionLength(at: $1)) }
        for (column, index) in indices.enumerated() {
            var clip = project.clips[index]
            clip.inPoint = 0; clip.outPoint = duration
            clip.transition = column == 0 ? project.clips[first].transition : .cut
            clip.viewport = ReelViewport(x: Double(column)/Double(indices.count), y: 0, width: 1/Double(indices.count), height: 1)
            if column == 0 { result.clips[first] = clip }
            else { result.overlays.append(ReelOverlay(clip: clip, start: start, anchorClipID: project.clips[first].id)) }
        }
        for index in indices.dropFirst().reversed() { result.clips.remove(at: index) }
        return result
    }
    static func ungroup(_ project: ReelProject, at index: Int) -> ReelProject {
        guard project.clips.indices.contains(index), !project.clips[index].locked else { return project }
        let parent = project.clips[index]
        let members = project.overlays.filter { $0.anchorClipID == parent.id }
        guard !members.isEmpty, !members.contains(where: { $0.clip.locked }) else { return project }
        var result = project
        var clips = [parent] + members.map(\.clip)
        let duration = parent.outputDuration / Double(clips.count)
        for i in clips.indices {
            clips[i].viewport = nil; clips[i].inPoint = 0; clips[i].outPoint = duration
            if i > 0 { clips[i].transition = .cut }
        }
        result.clips.replaceSubrange(index...index, with: clips)
        result.overlays.removeAll { $0.anchorClipID == parent.id }
        return result
    }

}

enum ReelWaveform {
    /// Downsample on a worker task, never retain decoded audio for the full recording.
    static func read(_ url: URL) async -> [Float] {
        let worker = Task.detached(priority: .utility) { () -> [Float] in
            let asset = AVURLAsset(url: url)
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
                  let duration = try? await asset.load(.duration).seconds, duration > 0,
                  let reader = try? AVAssetReader(asset: asset) else { return [] }
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false])
            guard reader.canAdd(output) else { return [] }
            reader.add(output); guard reader.startReading() else { return [] }
            var peaks = [Float](repeating: 0, count: 600)
            while let sample = output.copyNextSampleBuffer() {
                if Task.isCancelled { reader.cancelReading(); return [] }
                guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
                var length = 0; var pointer: UnsafeMutablePointer<Int8>?
                guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &pointer) == kCMBlockBufferNoErr, let pointer else { continue }
                let values = UnsafeRawPointer(pointer).assumingMemoryBound(to: Float.self)
                let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                let bucket = min(599, max(0, Int(time / duration * 600)))
                for i in stride(from: 0, to: length / MemoryLayout<Float>.size, by: 8) { peaks[bucket] = max(peaks[bucket], abs(values[i])) }
            }
            let maximum = max(peaks.max() ?? 0, 0.001)
            return peaks.map { min(1, $0 / maximum) }
        }
        return await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
    }
}

enum ReelDraftValidator {
    static func prepare(_ candidate: ReelProject, original: ReelProject) async throws -> ReelProject {
        var result = candidate
        guard !original.clips.contains(where: \.locked) else { throw failure("Hãy mở khóa các cảnh trước khi dựng lại toàn bộ. Các lớp chồng vẫn giữ thời điểm riêng.") }
        guard Set(candidate.compositionClips.map(\.id)) == Set(original.compositionClips.map(\.id)), candidate.compositionClips.count == original.compositionClips.count else { throw failure("Bản dựng chưa sử dụng đúng danh sách tư liệu. Hãy thử lại.") }
        for clip in candidate.compositionClips {
            guard let source = original.compositionClips.first(where: { $0.id == clip.id }), source.path == clip.path,
                  clip.inPoint.isFinite, clip.outPoint.isFinite, clip.speed.isFinite, clip.speed > 0,
                  clip.panX.isFinite, clip.panY.isFinite,
                  FileManager.default.isReadableFile(atPath: clip.url.path) else {
                throw failure("Tư liệu hoặc tọa độ không hợp lệ. Hãy chọn lại file gốc và tạo bản nháp lại.")
            }
        }
        var capacities: [Double] = []
        for i in result.clips.indices {
            try Task.checkCancellation()
            var clip = result.clips[i]
            if original.creativeBrief?.preserveOriginalAudio == true,
               clip.kind == .video, let source = original.clips.first(where: { $0.id == clip.id }) {
                // Until word boundaries are verified, preserve the entire user-selected
                // source range rather than risk cutting speech to a music beat.
                clip.inPoint = source.inPoint; clip.outPoint = source.outPoint
                clip.speed = source.speed; clip.volume = source.volume; clip.muted = source.muted
            }
            guard FileManager.default.isReadableFile(atPath: clip.url.path) else { throw failure("Không đọc được \(clip.url.lastPathComponent). Hãy chọn lại file gốc.") }
            if clip.kind == .video {
                let length = try await AVURLAsset(url: clip.url).load(.duration).seconds
                guard length.isFinite, length > 0.15 else { throw failure("Video không có thời lượng hợp lệ.") }
                clip.inPoint = min(max(0, clip.inPoint), length - 0.15)
                clip.outPoint = min(length, max(clip.inPoint + 0.15, clip.outPoint))
                capacities.append((length - clip.inPoint) / max(0.1, clip.speed))
            } else { capacities.append(30) }
            clip.panX = min(1, max(-1, clip.panX)); clip.panY = min(1, max(-1, clip.panY))
            clip.zoom = min(2, max(1, clip.zoom.isFinite ? clip.zoom : 1))
            result.clips[i] = clip
        }
        let voice = original.voiceovers.first(where: { $0.role == .voiceover && !$0.audio.muted })
        let audio = voice?.audio ?? original.music
        if let audio {
            let length = try await AVURLAsset(url: audio.url).load(.duration).seconds
            let range = ReelTimelineEngine.audioRange(start: audio.startOffset, end: audio.endOffset ?? min(length, audio.startOffset + 30), sourceLength: length)
            let target = range.upperBound - range.lowerBound + (voice?.start ?? 0)
            // Preserve the user's source selection, volume and fades.
            result.music = original.music
            result.voiceovers = original.voiceovers
            let overlap = result.clips.indices.reduce(0.0) { $0 + result.transitionLength(at: $1) }
            let required = target + overlap
            guard capacities.reduce(0,+) + 0.02 >= required else {
                throw failure("Tư liệu chỉ đủ khoảng \(Int(capacities.reduce(0,+))) giây. Hãy rút ngắn đoạn âm thanh hoặc thêm tư liệu; app không tự lặp video.")
            }
            guard target >= Double(result.clips.count) * 0.15 else { throw failure("Đoạn âm thanh quá ngắn cho số cảnh đã chọn. Hãy chọn đoạn dài hơn hoặc bớt cảnh.") }
            let weights = result.clips.map { max(0.15, $0.outputDuration) }
            var lengths = Array(repeating: 0.0, count: capacities.count)
            var remaining = required
            var active = Set(capacities.indices)
            if original.creativeBrief?.preserveOriginalAudio == true {
                for i in result.clips.indices where result.clips[i].kind == .video {
                    lengths[i] = result.clips[i].outputDuration
                    remaining -= lengths[i]
                    active.remove(i)
                }
                guard remaining >= -0.02 else { throw failure("Đoạn âm thanh ngắn hơn các cảnh video cần giữ tiếng gốc. Hãy chọn đoạn âm thanh dài hơn hoặc tự trim video trước.") }
                if active.isEmpty, abs(remaining) > 0.02 { throw failure("Không thể khớp nhạc mà vẫn giữ nguyên đoạn video có tiếng gốc. Hãy đổi đoạn âm thanh hoặc thêm ảnh.") }
            }
            while !active.isEmpty {
                let weight = active.reduce(0.0) { $0 + weights[$1] }
                let saturated = active.filter { capacities[$0] < remaining * weights[$0] / weight }
                if saturated.isEmpty { for i in active { lengths[i] = remaining * weights[i] / weight }; break }
                for i in saturated { lengths[i] = capacities[i]; remaining -= capacities[i]; active.remove(i) }
            }
            for i in result.clips.indices { result.clips[i].outPoint = result.clips[i].inPoint + lengths[i] * max(0.1, result.clips[i].speed) }
            // Resolve transition overlap after short scenes were resized, without stretching speech.
            if let last = result.clips.indices.last {
                let adjustment = target - result.duration
                if original.creativeBrief?.preserveOriginalAudio == true,
                   result.clips[last].kind == .video, abs(adjustment) > 0.02 {
                    throw failure("Không thể khớp cảnh cuối mà vẫn giữ nguyên tiếng gốc. Hãy thêm ảnh hoặc đổi đoạn âm thanh.")
                }
                let revised = result.clips[last].outputDuration + adjustment
                guard revised > 0, revised <= capacities[last] + 0.001 else { throw failure("Không đủ tư liệu ở cảnh cuối để khớp âm thanh. Hãy rút ngắn đoạn đã chọn.") }
                result.clips[last].outPoint += adjustment * max(0.1, result.clips[last].speed)
            }
            let speech = await ReelAutoDirector.cachedAudio(audio)
            let boundaries: [Double]
            if let cues = speech?.speechCues, !cues.isEmpty { boundaries = cues.map { $0.end + (voice?.start ?? 0) } }
            else if voice == nil { boundaries = await ReelAutoDirector.musicBeats(audio) }
            else { boundaries = [] }
            if result.clips.count > 1 {
                for i in 1..<result.clips.count {
                    if original.creativeBrief?.preserveOriginalAudio == true,
                       result.clips[i-1].kind == .video || result.clips[i].kind == .video { continue }
                    let current = result.clipStarts[i]
                    guard let boundary = boundaries.min(by: { abs($0-current) < abs($1-current) }), abs(boundary-current) < 0.45 else { continue }
                    let delta = boundary-current
                    let previous = result.clips[i-1].outputDuration + delta
                    let next = result.clips[i].outputDuration - delta
                    guard previous >= 0.8, next >= 0.8, previous <= capacities[i-1], next <= capacities[i] else { continue }
                    result.clips[i-1].outPoint += delta * max(0.1,result.clips[i-1].speed)
                    result.clips[i].outPoint -= delta * max(0.1,result.clips[i].speed)
                }
            }
        }
        result.schemaVersion = 2
        return result
    }
    private static func failure(_ message: String) -> NSError { NSError(domain: "ReelDraft", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

actor ReelInsightCache {
    static let shared = ReelInsightCache()
    private var clips: [String: ReelClipInsight] = [:]
    private var audios: [String: ReelAudioInsight] = [:]
    private var clipOrder: [String] = []
    private var audioOrder: [String] = []
    static func key(_ url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        return "\(url.path)|\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)|\(values?.fileSize ?? 0)"
    }
    func clip(_ key: String) -> ReelClipInsight? {
        if clips[key] != nil { clipOrder.removeAll { $0 == key }; clipOrder.append(key) }
        return clips[key]
    }
    func audio(_ key: String) -> ReelAudioInsight? {
        if audios[key] != nil { audioOrder.removeAll { $0 == key }; audioOrder.append(key) }
        return audios[key]
    }
    func put(_ item: ReelClipInsight, key: String) {
        clips[key] = item; clipOrder.removeAll { $0 == key }; clipOrder.append(key)
        while clipOrder.count > 64 { clips.removeValue(forKey: clipOrder.removeFirst()) }
    }
    func put(_ item: ReelAudioInsight, key: String) {
        audios[key] = item; audioOrder.removeAll { $0 == key }; audioOrder.append(key)
        while audioOrder.count > 32 { audios.removeValue(forKey: audioOrder.removeFirst()) }
    }
}

struct ReelShotSuggestion {
    var index: Int
    var duration: Double
    var zoom: Double
    var transition: String
    var reason: String = ""
    var sourceStart: Double? = nil
}
enum ReelPerceptualHash {
    static func make(_ image: CGImage) -> UInt64? {
        var bytes = [UInt8](repeating: 0, count: 64)
        let success = bytes.withUnsafeMutableBytes { data -> Bool in
            guard let context = CGContext(data: data.baseAddress, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 8)); return true
        }
        guard success else { return nil }
        let average = bytes.reduce(0) { $0 + Int($1) } / 64
        return bytes.enumerated().reduce(UInt64(0)) { $0 | (Int($1.element) >= average ? UInt64(1) << $1.offset : 0) }
    }
}

enum ReelAudioEnvelope {
    static func merged(_ ranges: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        var result: [ClosedRange<Double>] = []
        for range in ranges.filter({ $0.lowerBound.isFinite && $0.upperBound.isFinite }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = result.last, range.lowerBound <= last.upperBound + 0.35 { result[result.count-1] = last.lowerBound...max(last.upperBound,range.upperBound) }
            else { result.append(range) }
        }
        return result
    }
    static func gain(at time: Double, start: Double, end: Double, fade: Bool, regions: [ClosedRange<Double>]) -> Double {
        guard time >= start, time <= end, end > start else { return 0 }
        var gain = 1.0
        if fade {
            gain = min(1, max(0, (time-start)/max(0.001,min(0.6,(end-start)*0.1))), max(0,(end-time)/max(0.001,min(1.5,(end-start)*0.2))))
        }
        for region in regions {
            let duck: Double
            if region.contains(time) { duck = 0.25 }
            else if time < region.lowerBound { duck = 1 - 0.75*max(0,1-(region.lowerBound-time)/0.15) }
            else { duck = 1 - 0.75*max(0,1-(time-region.upperBound)/0.2) }
            gain = min(gain, duck)
        }
        return max(0,gain)
    }
}

actor ReelWorkLimiter {
    static let shared = ReelWorkLimiter()
    private var active = 0
    private var waiting: [CheckedContinuation<Void,Never>] = []
    func acquire() async {
        if active < 3 { active += 1; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    func release() {
        if waiting.isEmpty { active = max(0, active-1) }
        else { waiting.removeFirst().resume() }
    }
}

/// Only installed, authorised speech assets; never install a model as a side effect of preview.
enum ReelSpeechSnippet {
    static var available: Bool {
        get async {
            guard #available(macOS 26.0, *), SFSpeechRecognizer.authorizationStatus() == .authorized, SpeechTranscriber.isAvailable else { return false }
            return !(await SpeechTranscriber.installedLocales).isEmpty
        }
    }
    @available(macOS 26.0, *)
    static func transcribe(_ url: URL, range: ClosedRange<Double>, locale: String) async throws -> SpeechAnalyzerBackend.TimedWords {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: range.lowerBound, preferredTimescale: 600), duration: CMTime(seconds: range.upperBound-range.lowerBound, preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false])
        guard reader.canAdd(output) else { return [] }
        reader.add(output); guard reader.startReading() else { return [] }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        do {
            let file = try AVAudioFile(forWriting: temporary, settings: format.settings)
            while let sample = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
                let bytes = CMBlockBufferGetDataLength(block), frames = bytes/4
                guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)), let pointer = pcm.floatChannelData?[0] else { continue }
                pcm.frameLength = AVAudioFrameCount(frames)
                guard CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: pointer) == kCMBlockBufferNoErr else { continue }
                try file.write(from: pcm)
            }
        }
        try Task.checkCancellation()
        let words = try await SpeechAnalyzerBackend.transcribeFile(temporary, localeIdentifier: locale)
        return words.map { ($0.0, $0.1+range.lowerBound, $0.2+range.lowerBound) }
    }
}
