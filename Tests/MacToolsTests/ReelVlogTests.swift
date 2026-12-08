import XCTest
import AVFoundation
import CoreImage
@testable import MacTools
@testable import SharedCore

final class ReelVlogTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("Vlog-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }
    private func photo(_ color: CIColor = .red) throws -> URL {
        let url = folder.appendingPathComponent(UUID().uuidString + ".png")
        let image = CIImage(color: color).cropped(to: CGRect(x: 0,y: 0,width: 64,height: 96))
        try CIContext().writePNGRepresentation(of: image, to: url, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        return url
    }
    private func tone(seconds: Double) throws -> URL {
        let url = folder.appendingPathComponent(UUID().uuidString + ".wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(seconds*48000))!
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][i] = Float(sin(Double(i)*2*Double.pi*440/48000)*0.15) }
        let file = try AVAudioFile(forWriting: url, settings: format.settings); try file.write(from: buffer)
        return url
    }
    func testLegacyAudioLoopsButNewSelectionsDoNot() throws {
        let old = try JSONDecoder().decode(ReelMusic.self, from: Data(#"{"path":"/a.wav","title":"Cũ","startOffset":2}"#.utf8))
        XCTAssertTrue(old.loops); XCTAssertNil(old.endOffset)
        let music = ReelMusic(path: "/a.wav", title: "Mới")
        XCTAssertFalse(music.loops)
        let project = try JSONDecoder.notes.decode(ReelProject.self, from: Data(#"{"clips":[]}"#.utf8))
        XCTAssertEqual(project.schemaVersion, 2); XCTAssertTrue(project.overlays.isEmpty)
    }
    func testAudioRangeSnapAndDuckEnvelope() {
        XCTAssertEqual(ReelTimelineEngine.audioRange(start: -1, end: 60, sourceLength: 5), 0...5)
        XCTAssertEqual(ReelTimelineEngine.snap(2.08, targets: [0,2,3], tolerance: 0.1, enabled: true), 2)
        XCTAssertEqual(ReelTimelineEngine.snap(2.08, targets: [2], tolerance: 0.1, enabled: false), 2.08)
        let regions = ReelAudioEnvelope.merged([2...3, 2.8...4])
        XCTAssertEqual(regions, [2...4])
        XCTAssertEqual(ReelAudioEnvelope.gain(at: 3,start: 0,end: 8,fade: true,regions: regions), 0.25)
        XCTAssertEqual(ReelAudioEnvelope.gain(at: 6,start: 0,end: 8,fade: true,regions: regions), 1)
        XCTAssertEqual(ReelAudioEnvelope.gain(at: 8,start: 0,end: 8,fade: true,regions: regions), 0)
    }
    func testCollagePreservesDurationAndFollowsMainScene() throws {
        var project = ReelProject()
        project.clips = (0..<3).map { _ in ReelClip(kind: .photo, path: "/a.png", outPoint: 3) }
        project.clips[1].transition = .fade
        let result = ReelTimelineEngine.collage(project, indices: [0,1])
        XCTAssertEqual(result.duration, project.duration, accuracy: 0.001)
        XCTAssertEqual(result.clips.count, 2); XCTAssertEqual(result.overlays.count, 1)
        XCTAssertEqual(result.compositionClips[0].viewport?.width, 0.5)
        let ungrouped = ReelTimelineEngine.ungroup(result,at: 0)
        XCTAssertEqual(ungrouped.clips.count, 3); XCTAssertEqual(ungrouped.duration,result.duration,accuracy: 0.001)
        XCTAssertTrue(ungrouped.overlays.isEmpty)
        var changed = result; changed.clips[0].outPoint = 8
        XCTAssertEqual(changed.effectiveOverlays[0].clip.outputDuration, 8)
        let data = try JSONEncoder.notes.encode(changed)
        let restored = try JSONDecoder.notes.decode(ReelProject.self, from: data)
        XCTAssertEqual(restored.clips, changed.clips); XCTAssertEqual(restored.overlays, changed.overlays)
    }
    @MainActor func testTimelineTransactionSingleUndoAndEscape() throws {
        var project = ReelProject(); project.clips = [ReelClip(kind: .photo, path: "/not-read.png")]; project.clips[0].autoReframe = false
        let model = ReelEditorModel(project: project, store: ReelStore(root: folder))
        model.beginTimelineGesture()
        for i in 1...200 { model.update(project.clips[0].id) { $0.outPoint = 3 + Double(i)/100 } }
        model.endTimelineGesture(); XCTAssertEqual(model.project.duration, 5)
        model.undo(); XCTAssertEqual(model.project, project); XCTAssertFalse(model.canUndo)
        model.redo(); XCTAssertEqual(model.project.duration, 5)
        model.beginTimelineGesture(); model.update(project.clips[0].id) { $0.outPoint = 10 }
        model.cancelTimelineGesture(); XCTAssertFalse(model.beginTimelineGesture())
        model.endTimelineGesture(); XCTAssertEqual(model.project.duration, 5)
        model.project.clips[0].locked = true
        model.update(project.clips[0].id) { $0.outPoint = 99 }; XCTAssertEqual(model.project.duration, 5)
    }
    func testDraftFitsSelectedAudioAndKeepsOriginalUntouched() async throws {
        var project = ReelProject()
        let image = try photo(), audio = try tone(seconds: 8)
        project.clips = (0..<3).map { _ in ReelClip(kind: .photo, path: image.path, outPoint: 3) }
        project.music = ReelMusic(path: audio.path, title: "Nhạc")
        project.music?.startOffset = 2; project.music?.endOffset = 7
        var candidate = project; candidate.clips[1].transition = .fade
        let draft = try await ReelDraftValidator.prepare(candidate, original: project)
        XCTAssertEqual(draft.duration, 5, accuracy: 0.02)
        XCTAssertEqual(draft.music, project.music)
        XCTAssertEqual(project.duration, 9)
    }
    @MainActor func testDraftCancellationLateResultsAndOneStepApply() async throws {
        var project = ReelProject(); project.clips = [ReelClip(kind: .photo, path: try photo().path)]
        project.clips[0].autoReframe = false
        let model = ReelEditorModel(project: project, store: ReelStore(root: folder)) { source, _ in
            try? await Task.sleep(for: .milliseconds(80))
            var result = source; result.title = "Bản nháp"; return result
        }
        model.smartBuild(); model.cancelSmartBuild()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(model.smartDraft); XCTAssertEqual(model.project.title, project.title)
        model.smartBuild(); model.project.title = "Sửa tay"
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(model.smartDraft); XCTAssertEqual(model.project.title, "Sửa tay")
        model.smartBuild(); try await Task.sleep(for: .milliseconds(150))
        XCTAssertNotNil(model.smartDraft); XCTAssertEqual(model.project.title, "Sửa tay")
        model.applySmartDraft(); XCTAssertEqual(model.project.title, "Bản nháp")
        model.undo(); XCTAssertEqual(model.project.title, "Sửa tay")
    }
    @MainActor func testMatchCutIgnoresStaleResultsAndAppliesAsOneUndo() async throws {
        var project = ReelProject()
        project.clips = [ReelClip(kind: .photo, path: try photo().path, outPoint: 2), ReelClip(kind: .photo, path: try photo(.blue).path, outPoint: 2)]
        for i in project.clips.indices { project.clips[i].autoReframe = false }
        let model = ReelEditorModel(project: project, store: ReelStore(root: folder))
        // A manual edit while aligning wins over the late result.
        model.alignSubjectsForMatchCut(pace: .fast); model.project.title = "Sửa tay"
        for _ in 0..<40 where model.autoDirecting { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(model.project.clips.contains(where: \.subjectLock))
        XCTAssertEqual(model.project.title, "Sửa tay")
        // Cancelling never applies.
        model.alignSubjectsForMatchCut(pace: .fast); model.cancelSmartBuild()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertFalse(model.project.clips.contains(where: \.subjectLock))
        // An uninterrupted run applies as a single undo step.
        model.alignSubjectsForMatchCut(pace: .fast)
        for _ in 0..<40 where model.autoDirecting { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(model.project.clips.allSatisfy(\.subjectLock))
        XCTAssertEqual(model.project.clips.map(\.outputDuration), [0.3, 0.3])
        model.undo()
        XCTAssertFalse(model.project.clips.contains(where: \.subjectLock))
        XCTAssertEqual(model.project.title, "Sửa tay")
    }
    func testCompositionUsesSelectedAudioOnlyAndVoiceTimelineOffset() async throws {
        let image = try photo(), audio = try tone(seconds: 6)
        var project = ReelProject(); project.clips = [ReelClip(kind: .photo, path: image.path, outPoint: 8)]
        var music = ReelMusic(path: audio.path, title: "Nhạc"); music.startOffset = 1; music.endOffset = 3; music.fade = false; music.duckUnderSpeech = false
        project.music = music
        var voice = music; voice.startOffset = 4; voice.endOffset = 5
        project.voiceovers = [ReelAudioLayer(audio: voice, start: 3)]
        let composition = try await ReelComposition.make(project: project, scale: 0.1)
        let tracks = try await composition.asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 2)
        let ranges = try await tracks.asyncRanges()
        XCTAssertTrue(ranges.contains { abs($0.start.seconds-3)<0.01 && abs($0.duration.seconds-1)<0.01 })
        XCTAssertTrue(ranges.contains { abs($0.start.seconds)<0.01 && abs($0.duration.seconds-2)<0.01 })
        project.music?.muted = true; project.voiceovers[0].audio.muted = true
        let silent = try await ReelComposition.make(project: project, scale: 0.1)
        let count = try await silent.asset.loadTracks(withMediaType: .audio).count
        XCTAssertEqual(count, 0)
    }
    func testOverlayPreviewAndExportAgree() async throws {
        let red = try photo(.red), blue = try photo(.blue)
        var project = ReelProject(); project.aspect = "1:1"
        project.clips = [ReelClip(kind: .photo, path: red.path, outPoint: 1)]
        var overlay = ReelClip(kind: .photo, path: blue.path, outPoint: 1)
        overlay.viewport = ReelViewport(x: 0.5, y: 0, width: 0.5, height: 1)
        project.overlays = [ReelOverlay(clip: overlay, start: 0)]
        let composition = try await ReelComposition.make(project: project)
        XCTAssertEqual(composition.video.instructions.count, 1)
        let output = folder.appendingPathComponent("layers.mp4")
        _ = try await ReelExporter.export(project, options: ReelExportOptions(), to: output) { _ in }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output)); generator.appliesPreferredTrackTransform = true
        let frame = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        let preview = ReelRenderer.render(time: 0.5, clips: [0,1], frames: [:], settings: composition.settings)
        let expected = try XCTUnwrap(CIContext().createCGImage(preview, from: preview.extent))
        for point in [CGPoint(x: 270,y: 540),CGPoint(x: 810,y: 540)] {
            let a = sample(expected, point), b = sample(frame, point)
            XCTAssertEqual(a.0, b.0, accuracy: 15); XCTAssertEqual(a.2, b.2, accuracy: 15)
        }
        XCTAssertGreaterThan(sample(frame, CGPoint(x: 270,y: 540)).0, 200)
        XCTAssertGreaterThan(sample(frame, CGPoint(x: 810,y: 540)).2, 200)
    }
    func testPreviewProxyPreservesSelectionAndOriginal() async throws {
        let image = try photo()
        var project = ReelProject(); project.clips = [ReelClip(kind: .photo, path: image.path, outPoint: 1)]
        let output = folder.appendingPathComponent("portrait.mp4")
        _ = try await ReelExporter.export(project, options: ReelExportOptions(), to: output) { _ in }
        var clip = ReelClip(kind: .video, path: output.path, inPoint: 0.2, outPoint: 0.8)
        clip.focusPath = [ReelFocusPoint(time: 0.2,x: 0.5,y: 0.5)]
        project.clips = [clip]
        let cache = ReelPreviewProxy(root: folder.appendingPathComponent("proxies"))
        try await cache.build(clip)
        let proxy = await cache.readyProject(project)
        XCTAssertNotEqual(proxy.clips[0].path, clip.path)
        XCTAssertEqual(proxy.clips[0].inPoint, 0)
        XCTAssertEqual(proxy.duration, project.duration, accuracy: 0.001)
        XCTAssertEqual(proxy.clips[0].focusPath[0].time, 0)
        XCTAssertEqual(project.clips[0].inPoint, 0.2)
        let actual = try await AVURLAsset(url: proxy.clips[0].url).load(.duration).seconds
        XCTAssertEqual(actual, 0.6, accuracy: 0.08)
        if ProcessInfo.processInfo.environment["TRANS_TOOLS_KEEP_VLOG_QA"] == "1" {
            let qa = URL(fileURLWithPath: "/tmp/trans-tools-vlog-qa",isDirectory: true)
            try FileManager.default.createDirectory(at: qa, withIntermediateDirectories: true)
            try Data(contentsOf: image).write(to: qa.appendingPathComponent("red.png"),options: .atomic)
            try Data(contentsOf: photo(.blue)).write(to: qa.appendingPathComponent("blue.png"),options: .atomic)
            try Data(contentsOf: photo(.green)).write(to: qa.appendingPathComponent("green.png"),options: .atomic)
            try Data(contentsOf: output).write(to: qa.appendingPathComponent("portrait.mp4"),options: .atomic)
            try Data(contentsOf: tone(seconds: 12)).write(to: qa.appendingPathComponent("tone.wav"),options: .atomic)
        }
    }
    func testFiftySourceFiveMinuteTimelineBuildsBoundedInstructions() async throws {
        let image = try photo()
        var project = ReelProject(); project.clips = (0..<50).map { _ in ReelClip(kind: .photo, path: image.path, outPoint: 6) }
        let start = Date()
        let composition = try await ReelComposition.make(project: project, scale: 0.1)
        XCTAssertEqual(project.duration, 300)
        XCTAssertEqual(composition.video.instructions.count, 50)
        XCTAssertTrue(composition.video.instructions.allSatisfy { ($0 as? ReelInstruction)?.layers.count == 1 })
        print("VLOG_QA 50 sources, 300s timeline: \(Date().timeIntervalSince(start))s composition build")
    }
    func testBriefPreservesSelectedVideoRangeAndSpeed() async throws {
        var source = ReelProject()
        source.clips = [ReelClip(kind: .photo, path: try photo().path, outPoint: 2)]
        let video = folder.appendingPathComponent("speech-range.mp4")
        _ = try await ReelExporter.export(source, options: ReelExportOptions(), to: video) { _ in }
        var original = ReelProject()
        original.creativeBrief = ReelCreativeBrief()
        original.clips = [ReelClip(kind: .video, path: video.path, inPoint: 0.2, outPoint: 1.8)]
        var candidate = original
        candidate.clips[0].inPoint = 0.5; candidate.clips[0].outPoint = 0.9; candidate.clips[0].speed = 2
        let result = try await ReelDraftValidator.prepare(candidate, original: original)
        XCTAssertEqual(result.clips[0].inPoint, 0.2)
        XCTAssertEqual(result.clips[0].outPoint, 1.8)
        XCTAssertEqual(result.clips[0].speed, 1)
        candidate.clips[0].panX = .nan
        do { _ = try await ReelDraftValidator.prepare(candidate, original: original); XCTFail("Invalid pan accepted") } catch {}
    }

    @MainActor func testLongReelExportAndContinuousPlayback() async throws {
        guard ProcessInfo.processInfo.environment["TRANS_TOOLS_REEL_LONG_QA"] == "1" else {
            throw XCTSkip("Enable TRANS_TOOLS_REEL_LONG_QA for five-minute playback/export validation")
        }
        let outputFolder = FileManager.default.temporaryDirectory.appendingPathComponent("reel-story-long-qa")
        try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: true)
        var project = ReelProject()
        for i in 0..<50 {
            let image = try photo(CIColor(red: CGFloat(i % 7) / 7, green: CGFloat(i % 11) / 11, blue: 0.6))
            project.clips.append(ReelClip(kind: .photo, path: image.path, outPoint: 6))
        }
        let file = outputFolder.appendingPathComponent("fifty-sources-300s.mp4")
        let start = Date()
        _ = try await ReelExporter.export(project, options: ReelExportOptions(), to: file) { _ in }
        print("REEL_LONG_QA export_seconds=\(Date().timeIntervalSince(start)) pid=\(ProcessInfo.processInfo.processIdentifier)")
        let asset = AVURLAsset(url: file)
        let exportedDuration = try await asset.load(.duration).seconds
        XCTAssertEqual(exportedDuration, 300, accuracy: 0.1)
        let item = AVPlayerItem(asset: asset)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        item.add(output)
        let player = AVPlayer(playerItem: item)
        defer { player.pause(); player.replaceCurrentItem(with: nil) }
        player.play()
        var frames = 0
        let playbackStart = Date()
        while player.currentTime().seconds < 299.8 && Date().timeIntervalSince(playbackStart) < 330 {
            try await Task.sleep(for: .seconds(1))
            let time = player.currentTime()
            if output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) != nil { frames += 1 }
            if item.status == .failed { throw item.error ?? NSError(domain: "Playback", code: 1) }
        }
        XCTAssertGreaterThanOrEqual(player.currentTime().seconds, 299.8)
        XCTAssertGreaterThan(frames, 250, "Playback must actually deliver frames")
        for seconds in [240.0, 12, 180, 60] {
            await player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            XCTAssertEqual(player.currentTime().seconds, seconds, accuracy: 0.1)
        }
        print("REEL_LONG_QA playback_seconds=\(Date().timeIntervalSince(playbackStart)) sampled_frames=\(frames) output=\(file.path)")
    }
    private func sample(_ image: CGImage, _ point: CGPoint) -> (Double,Double,Double) {
        var bytes = [UInt8](repeating: 0,count: 4)
        bytes.withUnsafeMutableBytes { data in
            let ctx = CGContext(data: data.baseAddress,width: 1,height: 1,bitsPerComponent: 8,bytesPerRow: 4,space: CGColorSpaceCreateDeviceRGB(),bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.translateBy(x: -point.x,y: -point.y); ctx.draw(image,in: CGRect(x: 0,y: 0,width: image.width,height: image.height))
        }
        return (Double(bytes[0]),Double(bytes[1]),Double(bytes[2]))
    }
}
private extension Array where Element: AVAssetTrack {
    func asyncRanges() async throws -> [CMTimeRange] { var ranges: [CMTimeRange] = []; for track in self { let segments = try await track.load(.segments); ranges += segments.filter { !$0.isEmpty }.map { $0.timeMapping.target } }; return ranges }
}
