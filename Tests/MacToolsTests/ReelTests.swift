import XCTest
import AVFoundation
import CoreImage
@testable import MacTools
@testable import SharedCore

final class ReelTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ReelTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Timing

    func testTransitionsOverlapTheClipBefore() {
        var project = ReelProject()
        project.clips = [
            ReelClip(kind: .video, path: "/a.mov", inPoint: 0, outPoint: 4),
            ReelClip(kind: .photo, path: "/b.jpg", inPoint: 0, outPoint: 3),
            ReelClip(kind: .video, path: "/c.mov", inPoint: 2, outPoint: 6)
        ]
        project.clips[1].transition = .fade
        project.clips[2].transition = .cut
        project.clips[2].speed = 2

        XCTAssertEqual(project.transitionLength(at: 0), 0)
        XCTAssertEqual(project.transitionLength(at: 1), ReelProject.transitionLength, accuracy: 0.0001)
        XCTAssertEqual(project.transitionLength(at: 2), 0)
        XCTAssertEqual(project.clipStarts[0], 0, accuracy: 0.0001)
        XCTAssertEqual(project.clipStarts[1], 4 - 0.4, accuracy: 0.0001)
        XCTAssertEqual(project.clipStarts[2], 3.6 + 3, accuracy: 0.0001)
        // The last clip lasts 4 s of source at 2× speed.
        XCTAssertEqual(project.duration, 6.6 + 2, accuracy: 0.0001)
    }

    func testTransitionIsShortenedForShortClips() {
        var project = ReelProject()
        project.clips = [
            ReelClip(kind: .photo, path: "/a.jpg", inPoint: 0, outPoint: 0.5),
            ReelClip(kind: .photo, path: "/b.jpg", inPoint: 0, outPoint: 3)
        ]
        project.clips[1].transition = .slide
        XCTAssertEqual(project.transitionLength(at: 1), 0.25, accuracy: 0.0001)
    }

    func testOldProjectWithoutNewFieldsStillOpens() throws {
        let json = #"{"id":"6C3E7C1A-3C7B-4D10-9B9B-1B0C9E0E4A11","title":"Cũ","clips":[{"path":"/x.mov","kind":"video"}]}"#
        let project = try JSONDecoder.notes.decode(ReelProject.self, from: Data(json.utf8))
        XCTAssertEqual(project.title, "Cũ")
        XCTAssertEqual(project.aspect, "9:16")
        XCTAssertEqual(project.clips.first?.outPoint, 3)
        XCTAssertEqual(project.clips.first?.autoReframe, true)
        XCTAssertEqual(project.clips.first?.focusPath, [])
    }

    func testStoreSavesAndLoadsNewestFirst() throws {
        let store = ReelStore(root: folder)
        var older = ReelProject(); older.title = "Một"; older.updatedAt = Date(timeIntervalSinceNow: -60)
        var newer = ReelProject(); newer.title = "Hai"
        newer.clips = [ReelClip(kind: .photo, path: "/p.jpg")]
        newer.texts = [ReelText(text: "Xin chào")]
        try store.save(older)
        try store.save(newer)
        let loaded = store.load()
        XCTAssertEqual(loaded.map(\.title), ["Hai", "Một"])
        XCTAssertEqual(loaded.first?.texts.first?.text, "Xin chào")
    }

    func testInstructionsCoverTheWholeReelWithoutGaps() {
        var project = ReelProject()
        project.clips = [ReelClip(kind: .photo, path: "/a.jpg", inPoint: 0, outPoint: 2), ReelClip(kind: .photo, path: "/b.jpg", inPoint: 0, outPoint: 2)]
        project.clips[1].transition = .fade
        let starts = project.clipStarts
        let ranges = project.clips.indices.map { CMTimeRange(start: ReelComposition.time(starts[$0]), duration: ReelComposition.time(project.clips[$0].outputDuration)) }
        let total = ranges.map(\.end).max()!
        let settings = ReelRenderSettings(project: project, size: CGSize(width: 108, height: 192), orientations: [:], photos: [:])
        let instructions = ReelComposition.instructions(ranges: ranges, tracks: [nil, nil], total: total, settings: settings)
        XCTAssertEqual(instructions.first?.timeRange.start, .zero)
        XCTAssertEqual(instructions.last?.timeRange.end, total)
        for (a, b) in zip(instructions, instructions.dropFirst()) { XCTAssertEqual(a.timeRange.end, b.timeRange.start) }
        // The middle piece is the cross-fade: both clips on screen.
        XCTAssertEqual(instructions.map { $0.layers.count }, [1, 2, 1])
    }

    // MARK: Framing

    func testFillKeepsTheSubjectInFrameWithoutShowingEdges() {
        let wide = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let canvas = CGSize(width: 1080, height: 1920)
        let scale = max(canvas.width / 1920, canvas.height / 1080)

        let centred = ReelRenderer.framed(wide, scale: scale, focus: CGPoint(x: 0.5, y: 0.5), in: canvas)
        XCTAssertEqual(centred.extent.midX, canvas.width / 2, accuracy: 1)

        let right = ReelRenderer.framed(wide, scale: scale, focus: CGPoint(x: 0.75, y: 0.5), in: canvas)
        XCTAssertLessThan(right.extent.midX, centred.extent.midX, "frame slides left to show the right side")

        let edge = ReelRenderer.framed(wide, scale: scale, focus: CGPoint(x: 1, y: 0.5), in: canvas)
        XCTAssertEqual(edge.extent.maxX, canvas.width, accuracy: 1, "never past the image edge")
        XCTAssertEqual(edge.extent.height, canvas.height, accuracy: 1)
    }

    func testFocusPathIsInterpolatedAndSmoothed() {
        let path = [ReelFocusPoint(time: 0, x: 0.2, y: 0.5), ReelFocusPoint(time: 2, x: 0.6, y: 0.5)]
        XCTAssertEqual(ReelFocus.point(at: 1, in: path)!.x, 0.4, accuracy: 0.0001)
        XCTAssertEqual(ReelFocus.point(at: -1, in: path)!.x, 0.2, accuracy: 0.0001)
        XCTAssertEqual(ReelFocus.point(at: 9, in: path)!.x, 0.6, accuracy: 0.0001)
        XCTAssertNil(ReelFocus.point(at: 1, in: []))

        // A jump from left to right in half a second becomes a pan no faster than the cap.
        let jumpy = (0..<6).map { ReelFocusPoint(time: Double($0) * 0.5, x: $0 < 3 ? 0.1 : 0.9, y: 0.5) }
        let smooth = ReelReframer.smooth(jumpy, window: 0, maxSpeed: 0.35)
        for (a, b) in zip(smooth, smooth.dropFirst()) {
            XCTAssertLessThanOrEqual(abs(b.x - a.x), 0.35 * 0.5 + 0.0001)
        }
    }

    func testTextRendersCentredAtItsHeight() throws {
        let text = ReelText(text: "Câu mở đầu", start: 0, duration: 2, style: "hook", y: 0.2)
        let image = try XCTUnwrap(ReelTextRenderer.image(text, width: 1080))
        XCTAssertGreaterThan(image.extent.width, 200)
        let canvas = CGRect(x: 0, y: 0, width: 1080, height: 1920)
        let placed = ReelRenderer.overlay(image, text: text, time: 1, canvas: canvas)
        XCTAssertEqual(placed.extent.midX, 540, accuracy: 2)
        XCTAssertEqual(placed.extent.midY, 1920 * 0.8, accuracy: 4)
        XCTAssertNil(ReelTextRenderer.image(ReelText(text: "   "), width: 1080))
    }

    func testAllTemplatesSymbolsAnd2DTransformsRender() throws {
        let canvas = CGRect(x: 0, y: 0, width: 1080, height: 1920)
        for tpl in ReelTextTemplate.allCases {
            let item = ReelText(
                text: "Dòng một\nDòng hai",
                start: 0,
                duration: 3,
                style: tpl.rawValue,
                x: 0.35,
                y: 0.65,
                scale: 1.25,
                rotation: 0,
                fontDesign: .rounded,
                iconSymbol: "flame.fill"
            )
            let img = try XCTUnwrap(ReelTextRenderer.image(item, width: 1080), "Template \(tpl.rawValue) should render")
            XCTAssertGreaterThan(img.extent.width, 150)
            let placed = ReelRenderer.overlay(img, text: item, time: 1.5, canvas: canvas)
            XCTAssertEqual(placed.extent.midX, 1080 * 0.35, accuracy: 3)
            XCTAssertEqual(placed.extent.midY, 1920 * (1 - 0.65), accuracy: 5)
        }

        // Standalone SF Symbol sticker (empty text)
        let sticker = ReelText(text: "", start: 0, duration: 2, iconSymbol: "heart.fill")
        let stickerImg = try XCTUnwrap(ReelTextRenderer.image(sticker, width: 1080))
        XCTAssertGreaterThan(stickerImg.extent.width, 100)

        // Typewriter progressive reveal
        let typed = ReelText(text: "Xin chào Việt Nam", start: 0, duration: 3, animation: .typewriter)
        let early = ReelRenderer.visibleText(for: typed, time: 0.15)
        let late = ReelRenderer.visibleText(for: typed, time: 2.5)
        XCTAssertLessThan(early.text.count, late.text.count)
        XCTAssertEqual(late.text, "Xin chào Việt Nam")
    }

    func testSubjectLockAlignsSubjectsToExactTargetCoordinateWithoutDrift() throws {
        let canvas = CGSize(width: 1080, height: 1920)
        // Create two synthetic images where a bright marker dot is at two completely different positions:
        // Image A: dot at (0.30, 0.25) from top-left
        // Image B: dot at (0.72, 0.60) from top-left
        func makeMarkedImage(dotX: CGFloat, dotYTopDown: CGFloat) -> CIImage {
            let w: CGFloat = 1080, h: CGFloat = 1920
            let bg = CIImage(color: CIColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)).cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
            let dotRect = CGRect(x: dotX * w - 20, y: (1 - dotYTopDown) * h - 20, width: 40, height: 40)
            let dot = CIImage(color: CIColor(red: 1, green: 0, blue: 0, alpha: 1)).cropped(to: dotRect)
            return dot.composited(over: bg)
        }

        let imgA = makeMarkedImage(dotX: 0.30, dotYTopDown: 0.25)
        let imgB = makeMarkedImage(dotX: 0.72, dotYTopDown: 0.60)

        var clipA = ReelClip(kind: .photo, path: "/tmp/a.jpg", inPoint: 0, outPoint: 0.3)
        clipA.subjectLock = true
        clipA.targetX = 0.50
        clipA.targetY = 0.38
        clipA.zoom = 1.25
        clipA.focusPath = [ReelFocusPoint(time: 0, x: 0.30, y: 0.25, subjectHeight: 0.16)]

        var clipB = ReelClip(kind: .photo, path: "/tmp/b.jpg", inPoint: 0, outPoint: 0.3)
        clipB.subjectLock = true
        clipB.targetX = 0.50
        clipB.targetY = 0.38
        clipB.zoom = 1.50
        clipB.focusPath = [ReelFocusPoint(time: 0, x: 0.72, y: 0.60, subjectHeight: 0.13)]

        let outAStart = ReelRenderer.place(imgA, clip: clipA, local: 0.0, in: canvas)
        let outAEnd = ReelRenderer.place(imgA, clip: clipA, local: 0.29, in: canvas)
        let outB = ReelRenderer.place(imgB, clip: clipB, local: 0.15, in: canvas)

        let ctx = CIContext()
        let samplePoint = CGPoint(x: 0.50 * canvas.width, y: (1 - 0.38) * canvas.height)
        func redAtTarget(_ image: CIImage) -> UInt8 {
            var pixel = [UInt8](repeating: 0, count: 4)
            ctx.render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: samplePoint.x - 1, y: samplePoint.y - 1, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            return pixel[0]
        }

        // Both photos place their red subject dot right on the target coordinate (0.50, 0.38), and clipA does not drift over time.
        XCTAssertGreaterThan(redAtTarget(outAStart), 220)
        XCTAssertGreaterThan(redAtTarget(outAEnd), 220)
        XCTAssertGreaterThan(redAtTarget(outB), 220)
    }

    // MARK: End to end

    func testExportIsVerticalFullHDWithMusicAndRightLength() async throws {
        let video = try await makeVideo(seconds: 2, size: CGSize(width: 640, height: 360))
        let photo = try makePhoto()
        let song = try makeTone(seconds: 1.5)

        var project = ReelProject()
        project.clips = [
            ReelClip(kind: .video, path: video.path, inPoint: 0, outPoint: 2),
            ReelClip(kind: .photo, path: photo.path, inPoint: 0, outPoint: 1.5)
        ]
        project.clips[1].transition = .zoom
        project.clips[0].autoReframe = false
        project.texts = [ReelText(text: "Thử reel", start: 0.2, duration: 1)]
        project.colorPreset = "warmFilm"
        project.music = ReelMusic(path: song.path, bookmark: nil, title: "Tone")

        let output = folder.appendingPathComponent("reel.mp4")
        _ = try await ReelExporter.export(project, options: ReelExportOptions(), to: output) { _ in }
        let asset = AVURLAsset(url: output)
        let track = try await XCTUnwrapAsync(try await asset.loadTracks(withMediaType: .video).first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size.width, 1080); XCTAssertEqual(size.height, 1920)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, project.duration, accuracy: 0.15)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(audio.isEmpty, "music is mixed in (looped past its 1.5 s)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: ReelExporter.coverURL(for: output).path))

        // Without music and with a silent video, nothing is left to hear.
        let silent = folder.appendingPathComponent("reel-no-music.mp4")
        var options = ReelExportOptions(); options.includeMusic = false
        _ = try await ReelExporter.export(project, options: options, to: silent) { _ in }
        let silentAudio = try await AVURLAsset(url: silent).loadTracks(withMediaType: .audio)
        XCTAssertTrue(silentAudio.isEmpty)
    }

    func testPreviewRasterMatchesExportFrame() async throws {
        let qa = URL(fileURLWithPath: "/tmp/trans-tools-reel-qa", isDirectory: true)
        try FileManager.default.createDirectory(at: qa, withIntermediateDirectories: true)
        let canvas = CGRect(x: 0, y: 0, width: 1080, height: 1920)
        let context = CIContext()
        let background = CIImage(color: CIColor(red: 0.15, green: 0.15, blue: 0.15)).cropped(to: canvas)
        let photo = folder.appendingPathComponent("flat.png")
        try context.writePNGRepresentation(of: background, to: photo, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        var project = ReelProject()
        var clip = ReelClip(kind: .photo, path: photo.path, inPoint: 0, outPoint: 1)
        clip.subjectLock = false; clip.autoReframe = false
        project.clips = [clip]
        var text = ReelText(text: "Đà Lạt, Việt Nam\nẤm áp · Cảm ơn bạn 🌿", start: 0, duration: 1, style: "minimal", animation: ReelTextAnimation.none)
        text.rotation = 45; text.y = 0.5; text.iconSymbol = "mappin.circle.fill"
        project.texts = [text]
        let url = qa.appendingPathComponent("text-preview-export.mp4")
        try? FileManager.default.removeItem(at: url)
        _ = try await ReelExporter.export(project, options: ReelExportOptions(), to: url) { _ in }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let actualCG = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        let raster = try XCTUnwrap(ReelTextRenderer.nsImage(text, width: 1080))
        let rasterCG = try XCTUnwrap(raster.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let expected = ReelRenderer.overlay(CIImage(cgImage: rasterCG), text: text, time: 0.5, canvas: canvas).composited(over: background)
        let actual = CIImage(cgImage: actualCG)
        try context.writePNGRepresentation(of: expected, to: qa.appendingPathComponent("preview-reference.png"), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        try context.writePNGRepresentation(of: actual, to: qa.appendingPathComponent("export-frame.png"), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        let width = 1080, height = 1920
        var expectedBytes = [UInt8](repeating: 0, count: width * height * 4)
        var actualBytes = expectedBytes
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        context.render(expected, toBitmap: &expectedBytes, rowBytes: width * 4, bounds: canvas, format: .RGBA8, colorSpace: space)
        context.render(actual, toBitmap: &actualBytes, rowBytes: width * 4, bounds: canvas, format: .RGBA8, colorSpace: space)
        var total = 0, textTotal = 0, textSamples = 0
        for i in stride(from: 0, to: expectedBytes.count, by: 4) {
            let delta = (0..<3).reduce(0) { $0 + abs(Int(expectedBytes[i+$1]) - Int(actualBytes[i+$1])) }
            total += delta
            if expectedBytes[i] > 220 && expectedBytes[i+1] > 220 && expectedBytes[i+2] > 220 {
                textTotal += delta; textSamples += 1
            }
        }
        XCTAssertGreaterThan(textSamples, 1000)
        XCTAssertLessThan(Double(total) / Double(width * height * 3), 6)
        XCTAssertLessThan(Double(textTotal) / Double(max(1, textSamples) * 3), 25, "Encoded glyphs must match the upright preview at the exact same timestamp")
    }

    func testPhotoOnlyReelRendersFrames() async throws {
        let photo = try makePhoto()
        var project = ReelProject()
        project.clips = [ReelClip(kind: .photo, path: photo.path, inPoint: 0, outPoint: 1)]
        let composition = try await ReelComposition.make(project: project, scale: 0.25)
        XCTAssertEqual(composition.video.renderSize, CGSize(width: 270, height: 480))
        let generator = AVAssetImageGenerator(asset: composition.asset)
        generator.videoComposition = composition.video
        let frame = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        XCTAssertEqual(frame.width, 270)
    }

    // MARK: Fixtures

    private func XCTUnwrapAsync<T>(_ value: T?) async throws -> T { try XCTUnwrap(value) }

    /// A wallpaper thumbnail, or a generated gradient when it is missing.
    private func makePhoto() throws -> URL {
        let wallpaper = URL(fileURLWithPath: "/System/Library/Desktop Pictures/.thumbnails/Big Sur Coastline.heic")
        if FileManager.default.fileExists(atPath: wallpaper.path) { return wallpaper }
        let url = folder.appendingPathComponent("photo.png")
        let image = CIImage(color: CIColor(red: 0.2, green: 0.5, blue: 0.8)).cropped(to: CGRect(x: 0, y: 0, width: 800, height: 600))
        try CIContext().writePNGRepresentation(of: image, to: url, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return url
    }

    /// A short H.264 video whose colour changes every frame.
    private func makeVideo(seconds: Double, size: CGSize) async throws -> URL {
        let url = folder.appendingPathComponent("clip.mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height)
        ])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let context = CIContext()
        let frames = Int(seconds * 30)
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var buffer: CVPixelBuffer?
            if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
            if buffer == nil {
                CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
                    [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &buffer)
            }
            guard let buffer else { throw NSError(domain: "ReelTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot allocate video fixture pixel buffer"]) }
            let t = CGFloat(i) / CGFloat(frames)
            context.render(CIImage(color: CIColor(red: t, green: 0.4, blue: 1 - t)).cropped(to: CGRect(origin: .zero, size: size)), to: buffer)
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        return url
    }

    /// A 440 Hz tone as an AAC file.
    private func makeTone(seconds: Double) throws -> URL {
        let url = folder.appendingPathComponent("tone.m4a")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
        let count = AVAudioFrameCount(seconds * 44_100)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
        buffer.frameLength = count
        for i in 0..<Int(count) { buffer.floatChannelData![0][i] = 0.3 * sin(Float(i) * 2 * .pi * 440 / 44_100) }
        try file.write(from: buffer)
        return url
    }

    func testReelSourceResolveHandlesFileSchemeAndPercentEncoding() throws {
        let sample = folder.appendingPathComponent("Test Photo 123.jpg")
        try "test".write(to: sample, atomically: true, encoding: .utf8)

        // 1. Path with file:// scheme
        let fileSchemePath = sample.absoluteString
        let resolvedA = ReelSource.resolve(path: fileSchemePath, bookmark: nil)
        XCTAssertEqual(resolvedA.standardizedFileURL.path, sample.standardizedFileURL.path)

        // 2. Direct path
        let resolvedB = ReelSource.resolve(path: sample.path, bookmark: nil)
        XCTAssertEqual(resolvedB.standardizedFileURL.path, sample.standardizedFileURL.path)
    }

    func testLoadPhotoResilientFallback() throws {
        let photoURL = try makePhoto()
        // Standard load
        let imageA = ReelComposition.loadPhoto(photoURL, longest: 300)
        XCTAssertNotNil(imageA)
        XCTAssertGreaterThan(imageA?.extent.width ?? 0, 0)

        // Very small size
        let imageB = ReelComposition.loadPhoto(photoURL, longest: 64)
        XCTAssertNotNil(imageB)

        // Very large size
        let imageC = ReelComposition.loadPhoto(photoURL, longest: 4000)
        XCTAssertNotNil(imageC)
    }

    func testStudioFilePickerNeverDefaultsToPrivate() throws {
        // Rejects /private, /var, /tmp
        XCTAssertFalse(StudioFilePicker.isSafeUserDirectory("/private/var/folders/xyz"))
        XCTAssertFalse(StudioFilePicker.isSafeUserDirectory("/var/tmp"))
        XCTAssertFalse(StudioFilePicker.isSafeUserDirectory("/tmp/cache"))

        // Preferred folders
        XCTAssertFalse(StudioDefaultFolder.pictures.url.path.hasPrefix("/private"))
        XCTAssertFalse(StudioDefaultFolder.downloads.url.path.hasPrefix("/private"))

        // Safe starting directory
        let safeURL = StudioFilePicker.safeStartingDirectory()
        XCTAssertFalse(safeURL.path.hasPrefix("/private"))
        XCTAssertFalse(safeURL.path.hasPrefix("/var"))
        XCTAssertFalse(safeURL.path.hasPrefix("/tmp"))

        // Panel configuration
        let panel = NSOpenPanel()
        StudioFilePicker.configure(panel, preferredFolder: .downloads)
        XCTAssertEqual(panel.directoryURL?.standardizedFileURL.path, StudioDefaultFolder.downloads.url.standardizedFileURL.path)
        XCTAssertFalse(panel.directoryURL?.path.hasPrefix("/private") ?? true)
    }

    func testAspectRatioRenderSizes() {
        var p = ReelProject()
        p.aspect = "9:16"
        XCTAssertEqual(p.renderSize, CGSize(width: 1080, height: 1920))
        p.aspect = "16:9"
        XCTAssertEqual(p.renderSize, CGSize(width: 1920, height: 1080))
        p.aspect = "1:1"
        XCTAssertEqual(p.renderSize, CGSize(width: 1080, height: 1080))
        p.aspect = "4:5"
        XCTAssertEqual(p.renderSize, CGSize(width: 1080, height: 1350))
    }

    func testTransitionsInAndOut() {
        let canvas = CGRect(x: 0, y: 0, width: 360, height: 640)
        let layer = CIImage(color: .red).cropped(to: canvas)

        for kind in ReelClip.Transition.allCases {
            let inHalf = ReelRenderer.transitionIn(layer, kind, progress: 0.5, canvas: canvas)
            XCTAssertNotNil(inHalf)
            let outHalf = ReelRenderer.transitionOut(layer, kind, progress: 0.5, canvas: canvas)
            XCTAssertNotNil(outHalf)
        }
    }

    @MainActor
    func testJumpToCutPointsAndToggleMute() {
        var project = ReelProject()
        project.clips = [
            ReelClip(kind: .photo, path: "/tmp/a.jpg", inPoint: 0, outPoint: 2.0),
            ReelClip(kind: .photo, path: "/tmp/b.jpg", inPoint: 0, outPoint: 3.0),
            ReelClip(kind: .photo, path: "/tmp/c.jpg", inPoint: 0, outPoint: 2.0)
        ]
        let model = ReelEditorModel(project: project, store: .standard)

        model.seek(to: 0.5)
        model.jumpToNextCut()
        // Clip 1 ends / Clip 2 starts around 2.0 (minus overlap)
        XCTAssertGreaterThan(model.currentTime, 1.0)

        model.jumpToNextCut()
        XCTAssertGreaterThan(model.currentTime, 3.0)

        model.jumpToPreviousCut()
        XCTAssertLessThan(model.currentTime, 4.0)

        // Toggle mute
        model.selectedClip = project.clips.first?.id
        XCTAssertFalse(model.selected?.muted ?? true)
        model.toggleSelectedMute()
        XCTAssertTrue(model.selected?.muted ?? false)
        model.toggleSelectedMute()
        XCTAssertFalse(model.selected?.muted ?? true)
    }

    @MainActor
    func testAddOverlayAndRemoveOverlay() {
        var project = ReelProject()
        project.clips = [
            ReelClip(kind: .photo, path: "/tmp/main.jpg", inPoint: 0, outPoint: 4.0)
        ]
        let model = ReelEditorModel(project: project, store: .standard)
        XCTAssertEqual(model.project.overlays.count, 0)

        let overlaySource = ReelClip(kind: .photo, path: "/tmp/overlay.jpg", inPoint: 0, outPoint: 2.0)
        model.addOverlay(overlaySource)
        XCTAssertEqual(model.project.overlays.count, 1)
        XCTAssertEqual(model.project.overlays[0].clip.viewport?.width, 0.4)
        XCTAssertFalse(model.project.overlays[0].clip.subjectLock)

        let overlayID = model.project.overlays[0].id
        model.removeOverlay(overlayID)
        XCTAssertEqual(model.project.overlays.count, 0)
    }

    @MainActor
    func testCollageAndUngroup() {
        var project = ReelProject()
        project.clips = [
            ReelClip(kind: .photo, path: "/tmp/p1.jpg", inPoint: 0, outPoint: 2.0),
            ReelClip(kind: .photo, path: "/tmp/p2.jpg", inPoint: 0, outPoint: 2.0)
        ]
        let model = ReelEditorModel(project: project, store: .standard)
        model.selectedClip = model.project.clips[0].id
        model.collageSelected(count: 2)

        XCTAssertEqual(model.project.clips.count, 1)
        XCTAssertEqual(model.project.overlays.count, 1)
        XCTAssertEqual(model.project.clips[0].viewport?.width, 0.5)
        XCTAssertEqual(model.project.overlays[0].clip.viewport?.width, 0.5)

        model.ungroupSelected()
        XCTAssertEqual(model.project.clips.count, 2)
        XCTAssertEqual(model.project.overlays.count, 0)
    }

    @MainActor
    func testTimelineDurationIncludesOverlays() {
        var project = ReelProject()
        project.clips = [
            ReelClip(kind: .photo, path: "/tmp/main.jpg", inPoint: 0, outPoint: 3.0)
        ]
        var overlayClip = ReelClip(kind: .photo, path: "/tmp/over.jpg", inPoint: 0, outPoint: 3.0)
        overlayClip.viewport = ReelViewport(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        let overlay = ReelOverlay(clip: overlayClip, start: 2.0) // runs 2.0 -> 5.0
        project.overlays = [overlay]

        let model = ReelEditorModel(project: project, store: .standard)
        XCTAssertEqual(model.duration, 3.0)
        XCTAssertEqual(model.timelineDuration, 5.0)
    }

    @MainActor
    func testImportedPhotosPersistAfterProjectReload() async throws {
        let store = ReelStore(root: folder)
        var project = ReelProject()
        project.title = "Persistent Project"
        try store.save(project)

        let imgURL = folder.appendingPathComponent("test-sample.jpg")
        let ci = CIImage(color: .green).cropped(to: CGRect(x: 0, y: 0, width: 200, height: 200))
        let context = CIContext()
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return }
        try context.writeJPEGRepresentation(of: ci, to: imgURL, colorSpace: colorSpace)

        let model = ReelEditorModel(project: project, store: store)
        model.add([imgURL])

        // Allow MainActor task to finish file copy and atomic store.save
        try await Task.sleep(for: .milliseconds(150))

        let loaded = store.load().first { $0.id == project.id }
        XCTAssertNotNil(loaded)
        XCTAssertFalse(loaded?.clips.isEmpty ?? true, "Clips must be saved to project.json")
        guard let firstClip = loaded?.clips.first else { return }
        XCTAssertTrue(FileManager.default.fileExists(atPath: firstClip.path), "Imported photo must exist permanently on disk")
        XCTAssertTrue(firstClip.path.contains("media"), "Imported photo should be copied to project media directory")
    }

    func testReelSourceRecoversPurgedPathFromSafeFolders() throws {
        let testFilename = "tt-recovery-test-\(UUID().uuidString).jpg"
        let safeFile = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(testFilename)
        try Data("dummy-photo".utf8).write(to: safeFile)
        defer { try? FileManager.default.removeItem(at: safeFile) }

        // Simulate a purged /var/folders/ path that no longer exists
        let deadPath = "/var/folders/ab/12345/T/TemporaryItems/\(testFilename)"
        let resolved = ReelSource.resolve(path: deadPath, bookmark: nil)
        XCTAssertEqual(resolved.path, safeFile.path, "ReelSource should recover missing file from safe candidate folder")
    }

    func testPhotoOnlyAllocationForTargetDurations() {
        let photos = (0..<10).map { i in
            ReelClip(kind: .photo, path: "/tmp/photo-\(i).jpg", inPoint: 0, outPoint: 3.0)
        }

        let dur15 = ReelAutoDirector.calculatePhotoDuration(clips: photos, targetDuration: 15.0)
        XCTAssertEqual(dur15, 1.5, accuracy: 0.05, "10 photos for 15s target should allocate ~1.5s per photo")

        let dur30 = ReelAutoDirector.calculatePhotoDuration(clips: photos, targetDuration: 30.0)
        XCTAssertEqual(dur30, 3.0, accuracy: 0.05, "10 photos for 30s target should allocate ~3.0s per photo")

        let dur60 = ReelAutoDirector.calculatePhotoDuration(clips: photos, targetDuration: 60.0)
        XCTAssertEqual(dur60, 6.0, accuracy: 0.05, "10 photos for 60s target should allocate ~6.0s per photo")
    }

    func testMixedVideoAndPhotoSmartAllocation() {
        let videoClip = ReelClip(kind: .video, path: "/tmp/video.mp4", inPoint: 0, outPoint: 15.0)
        let photos = (0..<5).map { i in
            ReelClip(kind: .photo, path: "/tmp/photo-\(i).jpg", inPoint: 0, outPoint: 3.0)
        }
        var allClips = [videoClip]
        allClips.append(contentsOf: photos)

        let perPhotoDur = ReelAutoDirector.calculatePhotoDuration(clips: allClips, targetDuration: 30.0)
        XCTAssertEqual(perPhotoDur, 3.0, accuracy: 0.05, "5 photos in 30s target with 15s video should allocate ~3.0s per photo")
    }

    func testTargetDurationAutoSuggestionFromInputClips() {
        let shortPhotos = (0..<5).map { ReelClip(kind: .photo, path: "/tmp/p\($0).jpg", inPoint: 0, outPoint: 2.5) }
        XCTAssertEqual(ReelTargetDuration.suggest(for: shortPhotos), .seconds15)

        let mediumPhotos = (0..<12).map { ReelClip(kind: .photo, path: "/tmp/p\($0).jpg", inPoint: 0, outPoint: 2.5) }
        XCTAssertEqual(ReelTargetDuration.suggest(for: mediumPhotos), .seconds30)

        let longVideoAndPhotos = [ReelClip(kind: .video, path: "/tmp/v.mp4", inPoint: 0, outPoint: 45.0)] + shortPhotos
        XCTAssertEqual(ReelTargetDuration.suggest(for: longVideoAndPhotos), .seconds60)
    }

    @MainActor
    func testProcessingStateDisablesAndCancelsSafely() {
        var project = ReelProject()
        project.clips = [ReelClip(kind: .photo, path: "/tmp/p1.jpg", inPoint: 0, outPoint: 3.0)]
        let model = ReelEditorModel(project: project, store: .standard)

        XCTAssertFalse(model.isProcessing)
        model.setProcessing(true, title: "Đang xử lý", status: "Bước 1", progress: 0.4)
        XCTAssertTrue(model.isProcessing)
        XCTAssertEqual(model.processingTitle, "Đang xử lý")
        XCTAssertEqual(model.processingStatus, "Bước 1")
        XCTAssertEqual(model.processingProgress, 0.4)

        model.cancelCurrentOperation()
        XCTAssertFalse(model.isProcessing)
        XCTAssertFalse(model.autoDirecting)
        XCTAssertNil(model.processingProgress)
    }

    func testAllTrendingTemplatesGenerateValidProject() async {
        var project = ReelProject()
        project.clips = (0..<6).map { i in
            ReelClip(kind: .photo, path: "/tmp/photo-\(i).jpg", inPoint: 0, outPoint: 3.0)
        }

        for template in ReelPhotoTemplate.allCases {
            let built = await ReelAutoDirector.buildPhotoTemplate(
                from: project,
                template: template,
                targetDuration: 30.0,
                allowCloud: false
            )
            XCTAssertEqual(built.compositionClips.count, project.clips.count, "Template \(template.rawValue) should retain all clips across timeline and overlays")
            XCTAssertGreaterThan(built.duration, 0, "Template \(template.rawValue) should have non-zero duration")
            XCTAssertFalse(built.aiSummary?.isEmpty ?? true, "Template \(template.rawValue) should have an AI summary")
        }
    }

    @MainActor
    func testMusicWaveformMultiDragSessions() {
        let control = ReelMusicWaveformNSView(frame: NSRect(x: 0, y: 0, width: 280, height: 48))
        control.length = 227.0 // Like the 227s song in the user's screenshot
        control.committedRange = 0.0...37.3
        control.isLocked = false

        var endCallbacks: [ClosedRange<Double>] = []
        control.onEndDrag = { finalRange in
            control.committedRange = finalRange
            endCallbacks.append(finalRange)
        }

        // Session 1: Drag the middle of the selection (around x = 23pt) to the right by +138pt (~112s)
        let firstStartMidX = CGFloat((0.0 + 37.3) * 0.5 / 227.0) * 280.0
        XCTAssertEqual(control.hitMode(at: firstStartMidX), .move, "Center of narrow selection on long song must hit .move, not .left")
        control.beginDragSession(at: firstStartMidX)
        control.continueDragSession(at: firstStartMidX + 138.6)
        control.finishDragSession()

        XCTAssertEqual(endCallbacks.count, 1)
        let afterFirst = control.committedRange
        XCTAssertEqual(afterFirst.lowerBound, 112.4, accuracy: 0.5)
        XCTAssertEqual(afterFirst.upperBound, 149.7, accuracy: 0.5)

        // Session 2: Immediately drag the middle of the NEW selection back left by -60pt
        let secondStartMidX = CGFloat((afterFirst.lowerBound + afterFirst.upperBound) * 0.5 / 227.0) * 280.0
        XCTAssertEqual(control.hitMode(at: secondStartMidX), .move, "Second drag on moved selection must still hit .move")
        control.beginDragSession(at: secondStartMidX)
        control.continueDragSession(at: secondStartMidX - 60.0)
        control.finishDragSession()

        XCTAssertEqual(endCallbacks.count, 2, "Second drag must complete and commit")
        let afterSecond = control.committedRange
        XCTAssertLessThan(afterSecond.lowerBound, afterFirst.lowerBound - 40.0)
        XCTAssertEqual(afterSecond.upperBound - afterSecond.lowerBound, 37.3, accuracy: 0.2)

        // Session 3: Drag the right handle to extend duration by +25pt
        let rightEdgeX = CGFloat(afterSecond.upperBound / 227.0) * 280.0
        XCTAssertEqual(control.hitMode(at: rightEdgeX), .right, "Right edge must hit .right, never overlapped by .left")
        control.beginDragSession(at: rightEdgeX)
        control.continueDragSession(at: rightEdgeX + 25.0)
        control.finishDragSession()

        XCTAssertEqual(endCallbacks.count, 3, "Third drag on right handle must complete and commit")
        let afterThird = control.committedRange
        XCTAssertEqual(afterThird.lowerBound, afterSecond.lowerBound, accuracy: 0.05)
        XCTAssertGreaterThan(afterThird.upperBound, afterSecond.upperBound + 15.0)

        // Session 4: Click outside the selection (at x = 20pt) to jump & slide
        XCTAssertEqual(control.hitMode(at: 20.0), .jumpAndMove)
        control.beginDragSession(at: 20.0)
        control.continueDragSession(at: 35.0)
        control.finishDragSession()

        XCTAssertEqual(endCallbacks.count, 4, "Fourth drag (jump and slide) must complete and commit")

        // Session 5: Very small selection width (3.0s on 227s song -> rawWidth ~3.7pt)
        control.committedRange = 50.0...53.0
        let narrowMidX = CGFloat(51.5 / 227.0) * 280.0
        XCTAssertEqual(control.hitMode(at: narrowMidX), .move, "Even a 3.7pt narrow selection must have a generous .move center zone")
        control.beginDragSession(at: narrowMidX)
        control.continueDragSession(at: narrowMidX + 50.0)
        control.finishDragSession()

        XCTAssertEqual(endCallbacks.count, 5, "Dragging narrow selection from center must slide smoothly")
        XCTAssertGreaterThan(control.committedRange.lowerBound, 85.0)
        XCTAssertEqual(control.committedRange.upperBound - control.committedRange.lowerBound, 3.0, accuracy: 0.1)

        // Session 6: Dragging inward from left edge of narrow selection must slide instead of freezing
        let movedMidX = CGFloat((control.committedRange.lowerBound + control.committedRange.upperBound) * 0.5 / 227.0) * 280.0
        let outerLeftX = movedMidX - 10.0
        XCTAssertEqual(control.hitMode(at: outerLeftX), .left)
        let beforeLeftSlide = control.committedRange.lowerBound
        control.beginDragSession(at: outerLeftX)
        control.continueDragSession(at: outerLeftX + 40.0)
        control.finishDragSession()

        XCTAssertGreaterThan(control.committedRange.lowerBound, beforeLeftSlide + 20.0, "Dragging narrow left handle to the right must slide instead of freezing")
    }

    func testProTemplatesTransitionsCameraMotionAndSFX() async throws {
        // 1. All 20 photo templates exist across 5 categories and suggestedTemplates returns top 4
        XCTAssertEqual(ReelPhotoTemplate.allCases.count, 20)
        XCTAssertEqual(ReelTemplateCategory.allCases.count, 5)
        let photoURL = try makePhoto()
        var project = ReelProject()
        project.title = "Bữa tiệc ngoài trời"
        project.clips = (0..<5).map { idx in ReelClip(kind: .photo, path: "/tmp/synth-photo-\(idx).jpg", inPoint: 0, outPoint: 2.0) }

        let suggested = ReelAutoDirector.suggestedTemplates(for: project)
        XCTAssertEqual(suggested.count, 4)
        XCTAssertEqual(suggested.first, .familyParty)

        // Verify diacritic-insensitive Vietnamese & English search
        XCTAssertTrue(ReelPhotoTemplate.familyParty.matchesSearch("bua tiec gia dinh"))
        XCTAssertTrue(ReelPhotoTemplate.kidsMoment.matchesSearch("bé yêu"))
        XCTAssertTrue(ReelPhotoTemplate.goldenHour.matchesSearch("hoang hon"))
        XCTAssertFalse(ReelPhotoTemplate.cyberNeon.matchesSearch("bua tiec gia dinh"))

        for template in ReelPhotoTemplate.allCases {
            let built = await ReelAutoDirector.buildPhotoTemplate(
                from: project,
                template: template,
                targetDuration: 15.0,
                allowCloud: false
            )
            XCTAssertFalse(built.clips.isEmpty, "Template \(template.rawValue) must produce clips")
        }

        // 2. Smart transition mixer
        for mode in ["auto", "cinema", "dynamic", "trend"] {
            let mixed = ReelAutoDirector.applySmartTransitions(to: project, mode: mode)
            XCTAssertEqual(mixed.clips.first?.transition, .cut)
            XCTAssertTrue(mixed.clips.dropFirst().contains { $0.transition != .cut })
        }

        // 3. All 14 transitions render non-empty frames via transitionIn & transitionOut
        XCTAssertEqual(ReelClip.Transition.allCases.count, 14)
        let canvas = CGRect(x: 0, y: 0, width: 270, height: 480)
        let baseImg = CIImage(color: CIColor(red: 0.3, green: 0.6, blue: 0.9, alpha: 1)).cropped(to: canvas)
        for tr in ReelClip.Transition.allCases {
            let inImg = ReelRenderer.transitionIn(baseImg, tr, progress: 0.5, canvas: canvas)
            let outImg = ReelRenderer.transitionOut(baseImg, tr, progress: 0.5, canvas: canvas)
            XCTAssertFalse(inImg.extent.isEmpty, "Transition in \(tr.rawValue) must not have empty extent")
            XCTAssertFalse(outImg.extent.isEmpty, "Transition out \(tr.rawValue) must not have empty extent")
        }

        // 4. All 5 CameraMotion presets & Cinema Optical FX render non-empty frames
        XCTAssertEqual(ReelClip.CameraMotion.allCases.count, 5)
        for motion in ReelClip.CameraMotion.allCases {
            var clip = ReelClip(kind: .photo, path: photoURL.path, inPoint: 0, outPoint: 2.0)
            clip.cameraMotion = motion
            let placed = ReelRenderer.place(baseImg, clip: clip, local: 1.0, in: canvas.size)
            XCTAssertFalse(placed.extent.isEmpty)
        }
        let fx = ReelOpticalFX(halation: true, filmGrain: 0.4, vignette: 0.5)
        let fxOut = ReelRenderer.applyOpticalFX(fx, to: baseImg, time: 0.5, canvas: canvas)
        XCTAssertEqual(fxOut.extent.size, canvas.size)

        // 5. Word-by-word Karaoke Highlight sets activeWordIndex and renders CGImage
        let karaokeText = ReelText(text: "Chào mừng đến Đà Lạt", start: 0, duration: 2.0, animation: .karaokeHighlight)
        let midText = ReelRenderer.visibleText(for: karaokeText, time: 1.1)
        XCTAssertNotNil(midText.activeWordIndex)
        let renderedKaraoke = ReelTextRenderer.cgImage(midText, width: 540)
        XCTAssertNotNil(renderedKaraoke)

        // 6. Procedural Transition SFX synthesizer creates valid WAV files
        for tr in [ReelClip.Transition.whipPan, .slide, .glitch, .zoom] {
            if let sfxKind = ReelSoundFXGenerator.kind(for: tr) {
                let wavURL = try XCTUnwrap(try ReelSoundFXGenerator.url(for: sfxKind))
                XCTAssertTrue(FileManager.default.fileExists(atPath: wavURL.path))
            }
        }
    }

    // MARK: - Social Assistant, Preview Render & Title Resolution Tests

    func testSocialAssistantReadinessAndHashtagGeneration() {
        var project = ReelProject()
        project.title = "Chuyến đi Đà Lạt mùa xuân ngắm hoa mai anh đào"
        project.clips = [
            ReelClip(kind: .video, path: "/path/to/clip1.mov", inPoint: 0, outPoint: 15),
            ReelClip(kind: .photo, path: "/path/to/clip2.jpg", inPoint: 0, outPoint: 5)
        ]
        project.texts = [
            ReelText(text: "Check-in Đà Lạt tuyệt đẹp", y: 0.05) // Near top edge, unsafe for TikTok/Reels UI
        ]

        // 1. Hashtags & Captions
        let hashtags = ReelSocialAssistant.hashtags(for: project, platform: .tiktok)
        XCTAssertTrue(hashtags.contains("#dulich") || hashtags.contains("#xuhuong"))
        let caption = ReelSocialAssistant.caption(for: project, platform: .reels)
        XCTAssertFalse(caption.isEmpty)

        // 2. Safe Area detection & fix
        XCTAssertTrue(ReelSocialAssistant.isInUnsafeZone(project.texts[0]))

        let movedCount = ReelSocialAssistant.fixSafeArea(&project)
        XCTAssertEqual(movedCount, 1)
        XCTAssertFalse(ReelSocialAssistant.isInUnsafeZone(project.texts[0]))
        XCTAssertGreaterThanOrEqual(project.texts[0].y, 0.12)

        // 3. Readiness checks
        let tiktokChecks = ReelSocialAssistant.readiness(for: project, platform: .tiktok, caption: caption)
        XCTAssertTrue(tiktokChecks.contains { $0.id == "aspect" && $0.status == .ok })
        XCTAssertTrue(tiktokChecks.contains { $0.id == "duration" && $0.status == .ok })

        // 4. Platform properties
        for p in ReelExportOptions.Platform.allCases {
            XCTAssertFalse(p.title.isEmpty)
            XCTAssertFalse(p.icon.isEmpty)
            XCTAssertNotNil(p.uploadURL)
            XCTAssertGreaterThan(p.maxDuration, 0)
        }
    }

    func testDisplayFileNameAndOpaqueHashResolution() {
        // Clean display name should strip UUID prefixes: <UUID>-MyTrack.mp3 -> MyTrack.mp3
        let rawWithUUID = "A1B2C3D4-E5F6-7A8B-9C0D-1E2F3A4B5C6D-Chill_Beats.mp3"
        XCTAssertEqual(StudioMusicLibrary.cleanDisplayFileName(rawWithUUID), "Chill_Beats.mp3")

        // Opaque hashes and UUIDs detection
        let sha256 = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        XCTAssertTrue(StudioMusicLibrary.isOpaqueHashOrGeneratedName(sha256))
        XCTAssertTrue(StudioMusicLibrary.isOpaqueHashOrGeneratedName("966C776F-1B2C-4A8E-981F-E96238F01234.mov"))
        XCTAssertTrue(StudioMusicLibrary.isOpaqueHashOrGeneratedName("music-966C776F-1B2C-4A8E-981F-E96238F01234"))
        XCTAssertFalse(StudioMusicLibrary.isOpaqueHashOrGeneratedName("bai-ca-dat-phuong-nam.mp3"))

        // ReelClip displayFileName fallback for raw UUID photos/videos
        let uuidPhotoClip = ReelClip(kind: .photo, path: "/tmp/966C776F-1B2C-4A8E-981F-E96238F01234.jpg")
        XCTAssertEqual(uuidPhotoClip.displayFileName, "Ảnh (966C776F)")

        let friendlyClip = ReelClip(kind: .photo, path: "/tmp/DSC_0012_DaLat.jpg")
        XCTAssertEqual(friendlyClip.displayFileName, "DSC_0012_DaLat.jpg")
    }

    // MARK: - Apple Intelligence Vision Recommendation Tests

    func testReelVisualProjectProfileRankingHeuristics() {
        // 1. Test Kids / Baby profile
        var babyFeatures = ReelClipVisualFeatures(path: "/tmp/baby.jpg")
        babyFeatures.kidsScore = 0.95
        babyFeatures.familyPartyScore = 0.70
        babyFeatures.birthdayScore = 0.80
        babyFeatures.facesCount = 2
        babyFeatures.humanCount = 2
        babyFeatures.primarySubjectBox = CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.6)
        babyFeatures.normalizedSubjectHeight = 0.6
        babyFeatures.detectedLabels = ["baby", "child", "infant"]

        let babyProfile = ReelVisionIntelligence.shared.buildProfile(
            featuresList: [babyFeatures],
            clipCount: 1,
            photoCount: 1,
            title: "Bé tròn 1 tuổi"
        )
        XCTAssertTrue(babyProfile.summaryDescription.contains("Bé yêu") || babyProfile.summaryDescription.contains("gia đình"))
        let topBabyTemplate = babyProfile.rankedTemplates.first?.template
        XCTAssertTrue(topBabyTemplate == .kidsMoment || topBabyTemplate == .familyParty || topBabyTemplate == .birthdayCelebration)
        XCTAssertNotNil(babyProfile.reason(for: .kidsMoment))

        // 2. Test Foodie / Cafe profile
        var foodFeatures = ReelClipVisualFeatures(path: "/tmp/food.jpg")
        foodFeatures.foodScore = 0.95
        foodFeatures.detectedLabels = ["dish", "cuisine", "food", "tableware"]

        let foodProfile = ReelVisionIntelligence.shared.buildProfile(
            featuresList: [foodFeatures],
            clipCount: 1,
            photoCount: 1,
            title: "Ăn sập Sài Gòn"
        )
        XCTAssertTrue(foodProfile.summaryDescription.contains("Món ăn") || foodProfile.summaryDescription.contains("quán cafe"))
        let topFoodTemplate = foodProfile.rankedTemplates.first?.template
        XCTAssertEqual(topFoodTemplate, .foodCafe)

        // 3. Test Nature / Landscape profile
        var natureFeatures = ReelClipVisualFeatures(path: "/tmp/nature.jpg")
        natureFeatures.natureScore = 0.92
        natureFeatures.travelScore = 0.85
        natureFeatures.detectedLabels = ["mountain", "tree", "forest", "wilderness"]

        let natureProfile = ReelVisionIntelligence.shared.buildProfile(
            featuresList: [natureFeatures],
            clipCount: 1,
            photoCount: 1,
            title: "Tây Bắc mộng mơ"
        )
        XCTAssertTrue(natureProfile.summaryDescription.contains("thiên nhiên") || natureProfile.summaryDescription.contains("sân vườn") || natureProfile.summaryDescription.contains("Sân vườn"))
        let topNatureTemplate = natureProfile.rankedTemplates.first?.template
        XCTAssertTrue(topNatureTemplate == .natureChill || topNatureTemplate == .travel)

        // 4. Test Sunset / Golden Hour profile
        var sunsetFeatures = ReelClipVisualFeatures(path: "/tmp/sunset.jpg")
        sunsetFeatures.sunsetScore = 0.98
        sunsetFeatures.detectedLabels = ["sunset", "sunrise", "horizon", "sun"]

        let sunsetProfile = ReelVisionIntelligence.shared.buildProfile(
            featuresList: [sunsetFeatures],
            clipCount: 1,
            photoCount: 1,
            title: "Hoàng hôn Phú Quốc"
        )
        let topSunsetTemplate = sunsetProfile.rankedTemplates.first?.template
        XCTAssertEqual(topSunsetTemplate, .goldenHour)

        // Verify all 20 templates are ranked
        XCTAssertEqual(natureProfile.rankedTemplates.count, ReelPhotoTemplate.allCases.count)
    }

    func testReelVisionIntelligenceOnActualSyntheticImages() async throws {
        // Create 2 test photos: one green nature photo, one warm sunset photo
        let photoA = try makePhoto()
        let photoB = try makePhoto()

        // More requests than the work limiter capacity: Vision must suspend,
        // rather than blocking every cooperative executor worker.
        let clips = (0..<6).map { index in
            ReelClip(kind: .photo, path: (index.isMultiple(of: 2) ? photoA : photoB).path)
        }

        let profile = await ReelVisionIntelligence.shared.analyzeProject(clips: clips, title: "Kỳ nghỉ hè")
        XCTAssertFalse(profile.summaryDescription.isEmpty)
        XCTAssertEqual(profile.clipFeatures.count, 6)
        XCTAssertEqual(profile.rankedTemplates.count, ReelPhotoTemplate.allCases.count)
        XCTAssertFalse(profile.topSuggestedTemplates.isEmpty)
    }
}
