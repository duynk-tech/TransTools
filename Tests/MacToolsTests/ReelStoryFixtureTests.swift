import XCTest
import AVFoundation
import CoreImage
#if canImport(FoundationModels)
import FoundationModels
#endif
@testable import MacTools
@testable import SharedCore

final class ReelStoryFixtureTests: XCTestCase {
    func testLiveAppleStoryPlan() async throws {
        guard ProcessInfo.processInfo.environment["TRANS_TOOLS_REEL_LIVE_AI_QA"] == "1" else {
            throw XCTSkip("Explicit opt-in required for real Apple model validation")
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { throw XCTSkip("Apple Intelligence unavailable") }
            let clips = ["Cây xanh trong vườn", "Lối đi giữa cây", "Bầu trời trên khu vườn"].enumerated().map {
                ReelClipInsight(id: UUID(), index: $0.offset, kind: .photo, fileName: "scene\($0.offset)", sceneSummary: $0.element)
            }
            var brief = ReelCreativeBrief(); brief.goal = "Một buổi sáng yên bình trong vườn"; brief.allowReordering = true
            let start = Date()
            let response = await ReelAutoDirector.askAppleIntelligence(clips: clips, audio: ReelAudioInsight(), vibe: .story, brief: brief)
            let plan = try XCTUnwrap(response)
            XCTAssertEqual(Set(plan.order), Set(clips.indices))
            XCTAssertFalse(plan.shots.isEmpty)
            XCTAssertTrue(plan.shots.allSatisfy { !$0.reason.isEmpty && $0.duration.isFinite && ($0.sourceStart ?? 0).isFinite })
            print("REEL_LIVE_AI seconds=\(Date().timeIntervalSince(start)) scenes=\(plan.shots.count) source=\(plan.source)")
            return
        }
        #endif
        throw XCTSkip("Foundation Models unsupported")
    }
    func testThreeSyntheticStoryFixtures() async throws {
        guard ProcessInfo.processInfo.environment["TRANS_TOOLS_REEL_FIXTURE_QA"] == "1" else {
            throw XCTSkip("Enable TRANS_TOOLS_REEL_FIXTURE_QA to retain three synthetic MP4 fixtures")
        }
        let root = URL(fileURLWithPath: "/tmp/reel-story-fixtures", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var photos: [ReelClip] = []
        for (i, color) in [CIColor.red, .green, .blue].enumerated() {
            let file = root.appendingPathComponent("scene-\(i).png")
            try CIContext().writePNGRepresentation(of: CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: 360, height: 640)),
                to: file, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            photos.append(ReelClip(kind: .photo, path: file.path, outPoint: 3))
        }
        let narration = root.appendingPathComponent("narration.aiff")
        let speechLength = try await AVURLAsset(url: narration).load(.duration).seconds
        var speechSource = ReelProject()
        speechSource.clips = [photos[0]]; speechSource.clips[0].outPoint = speechLength
        var speech = ReelMusic(path: narration.path, title: "Synthetic narration")
        speech.fade = false; speech.volume = 1; speech.duckUnderSpeech = false
        speechSource.music = speech
        let spokenVideo = root.appendingPathComponent("spoken-source.mp4")
        _ = try await ReelExporter.export(speechSource, options: ReelExportOptions(), to: spokenVideo) { _ in }

        var travel = ReelProject(); travel.clips = photos
        var vlog = ReelProject(); vlog.clips = [ReelClip(kind: .video, path: spokenVideo.path, outPoint: speechLength)]
        var mixed = ReelProject(); mixed.clips = photos
        mixed.music = speech
        for (name, source) in [("travel-photos", travel), ("spoken-vlog", vlog), ("mixed-audio", mixed)] {
            var original = source
            var brief = ReelCreativeBrief(); brief.goal = "Kể lại tư liệu thử \(name)"; brief.generateCaptions = false; brief.allowCollage = false
            original.creativeBrief = brief
            let candidate = await ReelAutoDirector.build(from: original, vibe: .story)
            let draft = try await ReelDraftValidator.prepare(candidate, original: original)
            XCTAssertEqual(original.clips.map(\.id), draft.clips.map(\.id))
            XCTAssertEqual(draft.music, original.music)
            let file = root.appendingPathComponent(name + ".mp4")
            _ = try await ReelExporter.export(draft, options: ReelExportOptions(), to: file) { _ in }
            let duration = try await AVURLAsset(url: file).load(.duration).seconds
            XCTAssertEqual(duration, draft.duration, accuracy: 0.1)
            if name == "spoken-vlog" {
                let tracks = try await AVURLAsset(url: file).loadTracks(withMediaType: .audio)
                XCTAssertFalse(tracks.isEmpty)
                XCTAssertEqual(duration, speechLength, accuracy: 0.1)
                let sourceOnset = try await firstAudible(narration)
                let outputOnset = try await firstAudible(file)
                XCTAssertEqual(outputOnset, sourceOnset, accuracy: 0.1)
                print("REEL_FIXTURE audio_onset_delta_seconds=\(abs(outputOnset-sourceOnset))")
            }
            try JSONEncoder.notes.encode(draft).write(to: root.appendingPathComponent(name + ".json"), options: .atomic)
            print("REEL_FIXTURE \(name) duration=\(duration) output=\(file.path)")
        }
    }

    private func firstAudible(_ url: URL) async throws -> Double {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? NSError(domain: "AudioQA", code: 1) }
        defer { reader.cancelReading() }
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            var values = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size)
            let status = values.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else { throw NSError(domain: "AudioQA", code: 2) }
            if let index = values.firstIndex(where: { abs($0) > 0.01 }) {
                return CMSampleBufferGetPresentationTimeStamp(sample).seconds + Double(index) / 48000
            }
        }
        throw NSError(domain: "AudioQA", code: 3, userInfo: [NSLocalizedDescriptionKey: "No audible samples"])
    }
}
