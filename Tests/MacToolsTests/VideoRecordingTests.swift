import XCTest
import CoreImage
import AVFoundation
@testable import MacTools
@testable import SharedCore

final class VideoRecordingTests: XCTestCase {
    func testCoordinatesOnNegativeOriginDisplay() {
        let bounds = CGRect(x: -1920, y: -300, width: 1920, height: 1080)
        XCTAssertEqual(DemoGeometry.normalize(CGPoint(x: -960, y: 240), in: bounds), CGPoint(x: 0.5, y: 0.5))
        XCTAssertNil(DemoGeometry.normalize(CGPoint(x: 10, y: 0), in: bounds))
    }
    func testRetinaCaptureCapsWithoutUpscaling() {
        XCTAssertEqual(DemoGeometry.captureSize(points: CGSize(width: 2560, height: 1440), scale: 2), CGSize(width: 3840, height: 2160))
        XCTAssertEqual(DemoGeometry.captureSize(points: CGSize(width: 640, height: 480), scale: 1), CGSize(width: 640, height: 480))
    }
    func testPauseRemovesSameTimeForEveryTrack() {
        var timeline = DemoTimeline(); timeline.begin(100)
        XCTAssertEqual(timeline.time(102), 2)
        timeline.pause(103); XCTAssertNil(timeline.time(104))
        timeline.resume(110); XCTAssertEqual(timeline.time(111), 4)
        timeline.pause(112); timeline.resume(116)
        XCTAssertEqual(timeline.time(118), 7)
    }
    func testZoomGroupsClicksAndIgnoresOutside() {
        let clicks = [DemoPointerSample(time: 1, x: 0.9, y: 0.1, click: true, inside: true),
                      DemoPointerSample(time: 2, x: 0.8, y: 0.1, click: true, inside: true),
                      DemoPointerSample(time: 9, x: 0.2, y: 0.1, click: true, inside: false)]
        let zooms = DemoMotion.automaticZooms(clicks)
        XCTAssertEqual(zooms.count, 1); XCTAssertEqual(zooms[0].end, 3.45, accuracy: 0.001)
        let crop = DemoMotion.crop(at: 1.5, zooms: zooms)
        XCTAssertLessThanOrEqual(crop.maxX, 1); XCTAssertGreaterThanOrEqual(crop.minY, 0)
        XCTAssertLessThan(crop.width, 1)
        XCTAssertEqual(DemoMotion.crop(at: 8, zooms: zooms).width, 1)
    }
    func testZoomOverlapMergeAndClamping() {
        let result = DemoMotion.merge([DemoZoom(start: -1, end: 3, x: 2, y: -2, scale: 4), DemoZoom(start: 2, end: 5, x: 0, y: 0)])
        XCTAssertEqual(result.count, 1); XCTAssertEqual(result[0].start, 0); XCTAssertEqual(result[0].end, 5)
        XCTAssertEqual(result[0].scale, 2); XCTAssertEqual(result[0].x, 1); XCTAssertEqual(result[0].y, 0)
    }
    func testPointerDoesNotInterpolateAcrossClickOrOutside() {
        let samples = [DemoPointerSample(time: 1, x: 0, y: 0, click: false, inside: true),
                       DemoPointerSample(time: 1.03, x: 1, y: 1, click: true, inside: true),
                       DemoPointerSample(time: 1.06, x: 0, y: 0, click: false, inside: false)]
        XCTAssertEqual(DemoMotion.pointer(at: 1.02, samples: samples)?.x, 0)
        XCTAssertEqual(DemoMotion.pointer(at: 1.03, samples: samples)?.x, 1)
        XCTAssertNil(DemoMotion.pointer(at: 1.07, samples: samples))
    }
    func testProjectAtomicRoundTripAndInterruptedRecoveryListing() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = DemoProjectStore(root: root)
        var project = DemoProject(title: "Test", width: 1920, height: 1080)
        try store.save(project)
        XCTAssertEqual(store.projects().first?.id, project.id); XCTAssertTrue(store.projects()[0].interrupted)
        project.interrupted = false; project.duration = 12; project.edits.trimEnd = 12
        try store.save(project)
        XCTAssertEqual(store.projects().count, 1); XCTAssertFalse(store.projects()[0].interrupted)
        XCTAssertEqual(store.projects()[0].duration, 12)
    }
    func testSharedRendererProducesExpectedCanvas() throws {
        let project = DemoProject(title: "Test", width: 1280, height: 800)
        let settings = DemoRenderSettings(project: project, samples: [], folder: FileManager.default.temporaryDirectory)
        let image = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 1280, height: 800))
        let result = DemoRenderer.render(image, time: 0, settings: settings)
        XCTAssertEqual(result.extent, CGRect(x: 0, y: 0, width: 1920, height: 1080))
        XCTAssertNotNil(CIContext().createCGImage(result, from: result.extent))
    }
    func testNoBackgroundFillsTheFrameEdgeToEdge() throws {
        var project = DemoProject(title: "Test", width: 1600, height: 900)
        project.edits.background = "none"
        project.edits.padding = 48
        project.edits.cornerRadius = 18
        let settings = DemoRenderSettings(project: project, samples: [], folder: FileManager.default.temporaryDirectory)
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 1600, height: 900))
        let result = DemoRenderer.render(red, time: 0, settings: settings)
        let cg = try XCTUnwrap(CIContext().createCGImage(result, from: result.extent))
        // A 16:9 source in the 16:9 output: the very corner pixel is video, not background.
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        XCTAssertGreaterThan(pixel[0], 200)
        XCTAssertLessThan(pixel[1], 40)
    }
    func testSyntheticSourceExportsPlayableH264WithoutFFmpeg() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source.mp4")
        let writer = try AVAssetWriter(outputURL: source, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180, AVVideoCompressionPropertiesKey: [AVVideoAllowFrameReorderingKey: false]])
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
        writer.add(input)
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180, kCVPixelBufferCGImageCompatibilityKey as String: true])
        XCTAssertTrue(writer.startWriting()); writer.startSession(atSourceTime: .zero)
        let context = CIContext()
        for frame in 0..<30 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, adapter.pixelBufferPool!, &buffer), kCVReturnSuccess)
            let image = CIImage(color: CIColor(red: Double(frame)/30, green: 0.3, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 320, height: 180))
            context.render(image, to: buffer!)
            XCTAssertTrue(adapter.append(buffer!, withPresentationTime: CMTime(value: Int64(frame), timescale: 30)))
        }
        input.markAsFinished(); await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        var project = DemoProject(title: "Synthetic", width: 320, height: 180)
        project.duration = 1; project.edits.trimStart = 0.1; project.edits.trimEnd = 0.9
        let audioFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let audioBuffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: 48_000)!
        audioBuffer.frameLength = 48_000
        for channel in 0..<2 { for index in 0..<48_000 { audioBuffer.floatChannelData![channel][index] = Float(sin(Double(index) * 2 * .pi * 440 / 48_000) * 0.1) } }
        do {
            let audio = try AVAudioFile(forWriting: directory.appendingPathComponent("microphone.m4a"), settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2], commonFormat: .pcmFormatFloat32, interleaved: false)
            try audio.write(from: audioBuffer)
        }
        project.hasMicrophone = true
        let composition = try await DemoComposition.make(project: project, samples: [], folder: directory)
        let output = directory.appendingPathComponent("demo.mp4")
        try await DemoExporter.export(composition, to: output) { _ in }
        let result = AVURLAsset(url: output)
        let tracks = try await result.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let size = try await tracks[0].load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1920, height: 1080))
        let duration = try await result.load(.duration).seconds
        XCTAssertEqual(duration, 0.8, accuracy: 0.08)
        let descriptions = try await tracks[0].load(.formatDescriptions)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(descriptions[0]), kCMVideoCodecType_H264)
        let generator = AVAssetImageGenerator(asset: result)
        let frame = try await generator.image(at: CMTime(seconds: 0.3, preferredTimescale: 600))
        XCTAssertEqual(frame.image.width, 1920)
        let audioTracks = try await result.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1)
        let audioDescriptions = try await audioTracks[0].load(.formatDescriptions)
        let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(audioDescriptions[0])!.pointee
        XCTAssertEqual(asbd.mSampleRate, 48_000); XCTAssertEqual(asbd.mChannelsPerFrame, 2)
        XCTAssertEqual(asbd.mFormatID, kAudioFormatMPEG4AAC)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        let canceled = directory.appendingPathComponent("canceled.mp4")
        let task = Task { try await DemoExporter.export(composition, to: canceled) { _ in } }
        task.cancel()
        do { try await task.value; XCTFail("Canceled export should not succeed") } catch is CancellationError {} catch { XCTFail("Unexpected cancellation error: \(error)") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: canceled.path))
    }

    func testCropAndAspectRatioPresetsProduceExpectedCanvas() throws {
        var project = DemoProject(title: "Vertical Video", width: 1920, height: 1080)
        project.edits.aspectPreset = "9:16"
        project.edits.crop = DemoCropRect(x: 0.25, y: 0.1, width: 0.5, height: 0.8)
        project.edits.overlayText = "Trans Tools Video Studio"
        project.edits.overlayPosition = "bottom"
        project.edits.background = "ocean"

        let settings916 = DemoRenderSettings(project: project, samples: [], folder: FileManager.default.temporaryDirectory)
        XCTAssertEqual(settings916.size, CGSize(width: 1080, height: 1920))
        let source = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let rendered = DemoRenderer.render(source, time: 0, settings: settings916)
        XCTAssertEqual(rendered.extent, CGRect(x: 0, y: 0, width: 1080, height: 1920))

        project.edits.aspectPreset = "1:1"
        let settings11 = DemoRenderSettings(project: project, samples: [], folder: FileManager.default.temporaryDirectory)
        XCTAssertEqual(settings11.size, CGSize(width: 1080, height: 1080))
    }

    func testTimeMapMultiSegmentCutAndPlaybackSpeed() {
        var edits = DemoEdits()
        edits.trimStart = 1.0
        edits.trimEnd = 9.0
        edits.cuts = [
            DemoCutSegment(start: 3.0, end: 5.0, label: "Cut 1"),
            DemoCutSegment(start: 6.0, end: 7.0, label: "Cut 2")
        ]
        edits.playbackSpeed = 1.25

        let kept = DemoTimeMap.keptRanges(duration: 10.0, edits: edits)
        XCTAssertEqual(kept.count, 3)
        XCTAssertEqual(kept[0].lowerBound, 1.0, accuracy: 0.001)
        XCTAssertEqual(kept[0].upperBound, 3.0, accuracy: 0.001)
        XCTAssertEqual(kept[1].lowerBound, 5.0, accuracy: 0.001)
        XCTAssertEqual(kept[1].upperBound, 6.0, accuracy: 0.001)
        XCTAssertEqual(kept[2].lowerBound, 7.0, accuracy: 0.001)
        XCTAssertEqual(kept[2].upperBound, 9.0, accuracy: 0.001)

        // Kept duration = (3-1) + (6-5) + (9-7) = 5.0s; at 1.25x -> 4.0s output
        let outSec = DemoTimeMap.outputDuration(duration: 10.0, edits: edits)
        XCTAssertEqual(outSec, 4.0, accuracy: 0.001)

        // At compTime = 2.0s (which is 2.5s of kept source time):
        // First range [1...3] consumes 2.0s of source time; remaining 0.5s falls into [5...6] -> 5.5s source time!
        let mappedSource = DemoTimeMap.sourceTime(forCompositionTime: 2.0, keptRanges: kept, speed: 1.25)
        XCTAssertEqual(mappedSource, 5.5, accuracy: 0.001)
        let roundTripComp = DemoTimeMap.compositionTime(forSourceTime: 5.5, keptRanges: kept, speed: 1.25)
        XCTAssertEqual(roundTripComp, 2.0, accuracy: 0.001)
    }

    func testMultiCutSpeedAndBackgroundMusicExportProducesPlayableMP4() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = directory.appendingPathComponent("source.mp4")
        let writer = try AVAssetWriter(outputURL: source, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 320,
            AVVideoHeightKey: 180,
            AVVideoCompressionPropertiesKey: [AVVideoAllowFrameReorderingKey: false]
        ])
        writer.add(input)
        let adapter = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 320,
                kCVPixelBufferHeightKey as String: 180,
                kCVPixelBufferCGImageCompatibilityKey as String: true
            ]
        )
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let context = CIContext()
        // 60 frames at 30fps = 2.0 seconds
        for frame in 0..<60 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, adapter.pixelBufferPool!, &buffer), kCVReturnSuccess)
            let image = CIImage(color: CIColor(red: 0.2, green: Double(frame) / 60.0, blue: 0.6)).cropped(to: CGRect(x: 0, y: 0, width: 320, height: 180))
            context.render(image, to: buffer!)
            XCTAssertTrue(adapter.append(buffer!, withPresentationTime: CMTime(value: Int64(frame), timescale: 30)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)

        // Create a 0.6s BGM track that will loop across the video
        let bgmFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let bgmBuffer = AVAudioPCMBuffer(pcmFormat: bgmFormat, frameCapacity: 28_800)!
        bgmBuffer.frameLength = 28_800
        for ch in 0..<2 {
            for idx in 0..<28_800 {
                bgmBuffer.floatChannelData![ch][idx] = Float(sin(Double(idx) * 2 * .pi * 330 / 48_000) * 0.15)
            }
        }
        do {
            let bgmFile = try AVAudioFile(
                forWriting: directory.appendingPathComponent("bgm.m4a"),
                settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2],
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            try bgmFile.write(from: bgmBuffer)
        }

        var project = DemoProject(title: "Edited Video", width: 320, height: 180)
        project.duration = 2.0
        project.edits.trimStart = 0.0
        project.edits.trimEnd = 2.0
        // Cut out 0.5s in the middle (0.5s -> 1.0s), leaving 1.5s of video
        project.edits.cuts = [DemoCutSegment(start: 0.5, end: 1.0, label: "Middle Cut")]
        project.edits.playbackSpeed = 1.5 // 1.5s / 1.5x = 1.0s final output
        project.edits.bgmFileName = "bgm.m4a"
        project.edits.bgmVolume = 0.5
        project.edits.bgmLoop = true
        project.edits.bgmFadeInOut = true

        let composition = try await DemoComposition.make(project: project, samples: [], folder: directory)
        XCTAssertNotNil(composition.audioMix)
        let output = directory.appendingPathComponent("edited-bgm.mp4")
        try await DemoExporter.export(composition, to: output) { _ in }

        let asset = AVURLAsset(url: output)
        let outDuration = try await asset.load(.duration).seconds
        XCTAssertEqual(outDuration, 1.0, accuracy: 0.12)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1)
    }

    func testStudioColorGradingShadowBorderAndBackdropsRenderAndPersist() throws {
        var edits = DemoEdits()
        edits.background = "aurora"
        edits.colorFilter = "cinema"
        edits.brightness = 0.08
        edits.contrast = 1.15
        edits.saturation = 1.10
        edits.shadowOpacity = 0.45
        edits.borderOpacity = 0.35
        edits.overlayText = "Trans Tools Studio Pro"
        edits.overlayStyle = "accent"
        edits.overlayPosition = "bottomLeft"

        let encoded = try JSONEncoder().encode(edits)
        let decoded = try JSONDecoder().decode(DemoEdits.self, from: encoded)
        XCTAssertEqual(decoded.background, "aurora")
        XCTAssertEqual(decoded.colorFilter, "cinema")
        XCTAssertEqual(decoded.brightness, 0.08, accuracy: 0.001)
        XCTAssertEqual(decoded.contrast, 1.15, accuracy: 0.001)
        XCTAssertEqual(decoded.saturation, 1.10, accuracy: 0.001)
        XCTAssertEqual(decoded.shadowOpacity, 0.45, accuracy: 0.001)
        XCTAssertEqual(decoded.borderOpacity, 0.35, accuracy: 0.001)
        XCTAssertEqual(decoded.overlayStyle, "accent")
        XCTAssertEqual(decoded.overlayPosition, "bottomLeft")

        let sourceFrame = CIImage(color: CIColor(red: 0.25, green: 0.55, blue: 0.85))
            .cropped(to: CGRect(x: 0, y: 0, width: 640, height: 360))
        for filter in ["none", "vibrant", "warm", "cool", "cinema", "mono"] {
            var project = DemoProject(title: "Studio Filter \(filter)", width: 640, height: 360)
            project.edits = decoded
            project.edits.colorFilter = filter
            let settings = DemoRenderSettings(project: project, samples: [], folder: FileManager.default.temporaryDirectory)
            let out = DemoRenderer.render(sourceFrame, time: 0.5, settings: settings)
            XCTAssertEqual(out.extent, CGRect(x: 0, y: 0, width: 1920, height: 1080))
        }
    }

    // MARK: - Crop & orientation regressions (2026-10-28)

    func testCropCornerNeverPushesTheBox() {
        let base = DemoCropRect(x: 0.5, y: 0.5, width: 0.4, height: 0.4)
        // Dragging the bottom-right corner past the frame caps at the edge; x/y stay.
        let grown = DemoInteractiveCropOverlay.resized(base, corner: .bottomRight, dx: 0.5, dy: 0.5)
        XCTAssertEqual(grown.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(grown.y, 0.5, accuracy: 0.0001)
        XCTAssertEqual(grown.width, 0.5, accuracy: 0.0001)
        XCTAssertEqual(grown.height, 0.5, accuracy: 0.0001)
        // Shrinking stops at the minimum size with the opposite corner fixed.
        let shrunk = DemoInteractiveCropOverlay.resized(base, corner: .topLeft, dx: 0.9, dy: 0.9)
        XCTAssertEqual(shrunk.x + shrunk.width, 0.9, accuracy: 0.0001)
        XCTAssertEqual(shrunk.width, 0.15, accuracy: 0.0001)
        let topRight = DemoInteractiveCropOverlay.resized(base, corner: .topRight, dx: -0.1, dy: -0.2)
        XCTAssertEqual(topRight.x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(topRight.width, 0.3, accuracy: 0.0001)
        XCTAssertEqual(topRight.y + topRight.height, 0.9, accuracy: 0.0001)
    }

    func testCropOverlayFollowsTheFittedVideo() {
        // A 16:9 video in a square view is letterboxed; the crop maps onto that band.
        let fitted = DemoInteractiveCropOverlay.fittedRect(source: CGSize(width: 1920, height: 1080), in: CGRect(x: 0, y: 0, width: 400, height: 400))
        XCTAssertEqual(fitted.width, 400, accuracy: 0.001)
        XCTAssertEqual(fitted.height, 225, accuracy: 0.001)
        XCTAssertEqual(fitted.minY, 87.5, accuracy: 0.001)
    }

    @MainActor
    func testCropCanvasShowsTheWholeSource() {
        var project = DemoProject(title: "t", width: 1280, height: 720)
        project.edits.crop = DemoCropRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
        project.edits.padding = 60
        project.edits.aspectPreset = "9:16"
        project.edits.overlayText = "Hi"
        let canvas = DemoRecordingController.cropCanvas(project)
        XCTAssertTrue(canvas.edits.crop.isFull)
        XCTAssertEqual(canvas.edits.padding, 0)
        let settings = DemoRenderSettings(project: canvas, samples: [], folder: FileManager.default.temporaryDirectory)
        XCTAssertEqual(settings.size.width / settings.size.height, 1280.0 / 720.0, accuracy: 0.01)
        XCTAssertNil(settings.overlayBadge)
    }

    func testPortraitPhoneVideoIsTurnedUpright() {
        let portrait = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
        XCTAssertEqual(DemoRenderer.orientation(for: portrait), .right)
        XCTAssertEqual(DemoRenderer.orientation(for: .identity), .up)
        let raw = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let upright = DemoRenderer.upright(raw, orientation: .right)
        XCTAssertEqual(upright.extent, CGRect(x: 0, y: 0, width: 1080, height: 1920))
    }

    // MARK: Region picker & recording

    func testRegionSourceRectIsRelativeToItsDisplay() {
        // Second display to the left of and above the primary one.
        let display = CGRect(x: -1920, y: -300, width: 1920, height: 1080)
        let selection = CGRect(x: -1800, y: -200, width: 640, height: 360)
        XCTAssertEqual(ScreenRegionGeometry.sourceRect(for: selection, displayFrame: display), CGRect(x: 120, y: 100, width: 640, height: 360))
        XCTAssertEqual(ScreenRegionGeometry.pixelSize(for: CGSize(width: 641, height: 359), scale: 2), CGSize(width: 1282, height: 718))
        XCTAssertEqual(ScreenRegionGeometry.pixelSize(for: CGSize(width: 333.3, height: 101), scale: 1), CGSize(width: 334, height: 102))
    }

    func testRegionPointerNormalizesInsideTheRegion() {
        let source = DemoSource(id: "region:1", title: "Vùng", region: CGRect(x: 100, y: 50, width: 400, height: 200))
        XCTAssertEqual(source.frame, CGRect(x: 100, y: 50, width: 400, height: 200))
        XCTAssertEqual(DemoGeometry.normalize(CGPoint(x: 300, y: 150), in: source.frame), CGPoint(x: 0.5, y: 0.5))
        XCTAssertNil(DemoGeometry.normalize(CGPoint(x: 50, y: 150), in: source.frame))
    }

    func testRegionDragAndResizeStayInsideBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        XCTAssertEqual(ScreenRegionGeometry.rect(from: CGPoint(x: 300, y: 400), to: CGPoint(x: -50, y: 100), in: bounds),
                       CGRect(x: 0, y: 100, width: 300, height: 300))
        let rect = CGRect(x: 100, y: 100, width: 200, height: 100)
        // Opposite corner stays fixed; edges cannot cross.
        XCTAssertEqual(ScreenRegionGeometry.resized(rect, handle: .topLeft, to: CGPoint(x: 50, y: 20), in: bounds), CGRect(x: 50, y: 20, width: 250, height: 180))
        XCTAssertEqual(ScreenRegionGeometry.resized(rect, handle: .right, to: CGPoint(x: 0, y: 999), in: bounds, minimum: 8), CGRect(x: 100, y: 100, width: 8, height: 100))
        XCTAssertEqual(ScreenRegionGeometry.resized(rect, handle: .bottom, to: CGPoint(x: 0, y: 2000), in: bounds), CGRect(x: 100, y: 100, width: 200, height: 700))
        XCTAssertEqual(ScreenRegionGeometry.moved(rect, by: CGSize(width: 2000, height: -500), in: bounds), CGRect(x: 800, y: 0, width: 200, height: 100))
        XCTAssertEqual(ScreenRegionGeometry.handle(at: CGPoint(x: 302, y: 149), of: rect), .right)
        XCTAssertNil(ScreenRegionGeometry.handle(at: CGPoint(x: 200, y: 150), of: rect))
    }

    // MARK: Editor history & timeline

    func testEditHistoryCoalescesRapidChanges() {
        var history = DemoEditHistory()
        var a = DemoEdits(); a.padding = 10
        var b = DemoEdits(); b.padding = 20
        var c = DemoEdits(); c.padding = 30
        var d = DemoEdits(); d.padding = 40
        let t0 = Date(timeIntervalSince1970: 1000)
        // A drag: a → b → c within the coalescing window is one step.
        history.record(a, at: t0)
        history.record(b, at: t0.addingTimeInterval(0.1))
        history.record(c, at: t0.addingTimeInterval(0.2))
        // A separate click later is its own step.
        history.record(c, at: t0.addingTimeInterval(2))
        XCTAssertEqual(history.undoStack.map(\.padding), [10, 30])

        XCTAssertEqual(history.undo(current: d)?.padding, 30)
        XCTAssertEqual(history.undo(current: c)?.padding, 10)
        XCTAssertNil(history.undo(current: a))
        XCTAssertEqual(history.redo(current: a)?.padding, 30)
        // A new change after undoing drops the redo branch.
        history.record(c, at: t0.addingTimeInterval(10))
        XCTAssertFalse(history.canRedo)
    }

    func testEditHistoryKeepsAtMostLimit() {
        var history = DemoEditHistory()
        history.limit = 3
        for i in 0..<10 {
            var edits = DemoEdits(); edits.padding = Double(i)
            history.record(edits, at: Date(timeIntervalSince1970: Double(i) * 10))
        }
        XCTAssertEqual(history.undoStack.map(\.padding), [7, 8, 9])
    }

    func testTimelineTickStepKeepsTicksReadable() {
        XCTAssertEqual(StudioTimelineView.tickStep(duration: 60, width: 1200), 1)
        XCTAssertEqual(StudioTimelineView.tickStep(duration: 5, width: 1200), 0.1)
        XCTAssertEqual(StudioTimelineView.tickStep(duration: 3600, width: 800), 60)
        XCTAssertEqual(StudioTimelineView.label(65), "1:05")
        XCTAssertEqual(StudioTimelineView.label(2.5), "0:02.5")
    }
}

