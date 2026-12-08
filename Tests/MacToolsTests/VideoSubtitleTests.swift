import AVFoundation
import CoreImage
import XCTest
@testable import MacTools
@testable import SharedCore

final class VideoSubtitleTests: XCTestCase {
    private func words(_ items: [(String, Double, Double)]) -> [DemoTimedWord] {
        items.map { DemoTimedWord(text: $0.0, start: $0.1, end: $0.2) }
    }

    func testCuesBreakAtSentencesPausesAndLength() {
        let cues = DemoSubtitles.cues(from: words([
            ("Xin", 0.0, 0.2), ("chào", 0.25, 0.5), ("mọi", 0.55, 0.7), ("người", 0.75, 1.0), (".", 1.0, 1.0),
            ("Hôm", 1.1, 1.3), ("nay", 1.35, 1.5),
            ("chúng", 3.0, 3.2), ("ta", 3.25, 3.4), ("demo", 3.45, 3.8)
        ]))
        XCTAssertEqual(cues.map(\.text), ["Xin chào mọi người.", "Hôm nay", "chúng ta demo"])
        XCTAssertEqual(cues[0].start, 0)
        XCTAssertEqual(cues[1].start, 1.1)
        XCTAssertEqual(cues[1].end, 1.9, accuracy: 0.001, "short cues stay up at least 0.8 s")
        XCTAssertEqual(cues[2].start, 3.0)

        let long = DemoSubtitles.cues(from: (0..<40).map { DemoTimedWord(text: "từ\($0)", start: Double($0) * 0.3, end: Double($0) * 0.3 + 0.25) })
        XCTAssertTrue(long.count > 2)
        XCTAssertTrue(long.allSatisfy { $0.text.count <= 84 && $0.end - $0.start <= 6.3 })
        for (a, b) in zip(long, long.dropFirst()) { XCTAssertLessThanOrEqual(a.end, b.start, "cues never overlap") }
    }

    func testJoinKeepsPunctuationAttached() {
        XCTAssertEqual(DemoSubtitles.join(["Hello", ",", "world", "!"]), "Hello, world!")
    }

    func testDisplayModes() {
        let cue = DemoSubtitleCue(start: 0, end: 1, text: "Hello", translation: "Xin chào")
        XCTAssertEqual(cue.display("original"), "Hello")
        XCTAssertEqual(cue.display("translation"), "Xin chào")
        XCTAssertEqual(cue.display("both"), "Hello\nXin chào")
        XCTAssertEqual(DemoSubtitleCue(start: 0, end: 1, text: "Hi").display("translation"), "Hi")
    }

    func testSRTFollowsTrimCutsAndSpeed() {
        var edits = DemoEdits()
        edits.trimStart = 1
        edits.cuts = [DemoCutSegment(start: 4, end: 6)]
        edits.playbackSpeed = 2
        edits.subtitleLines = "both"
        let cues = [
            DemoSubtitleCue(start: 0, end: 0.9, text: "Trimmed away"),
            DemoSubtitleCue(start: 2, end: 3, text: "Kept", translation: "Giữ"),
            DemoSubtitleCue(start: 4.2, end: 5.8, text: "Inside the cut"),
            DemoSubtitleCue(start: 3.5, end: 7, text: "Across the cut")
        ]
        let moved = DemoSubtitles.outputCues(cues, duration: 10, edits: edits)
        XCTAssertEqual(moved.map(\.text), ["Kept", "Across the cut"])
        XCTAssertEqual(moved[0].start, 0.5, accuracy: 0.001)
        XCTAssertEqual(moved[0].end, 1.0, accuracy: 0.001)
        XCTAssertEqual(moved[1].start, 1.25, accuracy: 0.001)
        XCTAssertEqual(moved[1].end, 2.0, accuracy: 0.001, "the cut part is dropped, speed halves the time")
        let srt = DemoSubtitles.srt(cues, duration: 10, edits: edits)
        XCTAssertTrue(srt.hasPrefix("1\n00:00:00,500 --> 00:00:01,000\nKept\nGiữ\n\n2\n00:00:01,250 --> 00:00:02,000\nAcross the cut\n"), srt)
    }

    func testEditsDecodeOldProjectsAndRoundTripSubtitles() throws {
        let old = try JSONDecoder().decode(DemoEdits.self, from: Data(#"{"trimStart":1}"#.utf8))
        XCTAssertEqual(old.subtitles, [])
        XCTAssertFalse(old.burnSubtitles)
        XCTAssertEqual(old.subtitleLines, "original")
        var edits = DemoEdits()
        edits.subtitles = [DemoSubtitleCue(start: 1, end: 2, text: "A", translation: "B")]
        edits.burnSubtitles = true
        edits.subtitleLines = "translation"
        edits.subtitleSize = 9
        let decoded = try JSONDecoder().decode(DemoEdits.self, from: JSONEncoder().encode(edits))
        XCTAssertEqual(decoded.subtitles, edits.subtitles)
        XCTAssertTrue(decoded.burnSubtitles)
        XCTAssertEqual(decoded.subtitleLines, "translation")
        XCTAssertEqual(decoded.subtitleSize, 1.5, "size is clamped")
    }

    func testClampedKeepsCuesInsideTheRecording() {
        let cues = DemoSubtitles.clamped([DemoSubtitleCue(start: 9.9, end: 12, text: "b"), DemoSubtitleCue(start: -1, end: 0.05, text: "a")], duration: 10)
        XCTAssertEqual(cues.map(\.text), ["a", "b"])
        XCTAssertEqual(cues[0].start, 0)
        XCTAssertEqual(cues[0].end, 0.2, accuracy: 0.001)
        XCTAssertEqual(cues[1].start, 9.8, accuracy: 0.001)
        XCTAssertEqual(cues[1].end, 10)
    }

    /// Darkened pixels in one output row near the bottom, where the subtitle plate sits
    /// (Core Image blends in linear light, so the plate over pure green reads about 160).
    private func darkPixelsNearBottom(_ image: CIImage) throws -> Int {
        let cg = try XCTUnwrap(CIContext().createCGImage(image, from: image.extent))
        let width = cg.width, height = cg.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Buffer rows run top-down; 6 % up from the bottom plus a little is inside the plate.
        let row = height - Int(Double(height) * 0.06) - 12
        return (0..<width).filter { data[(row * width + $0) * 4 + 1] < 200 }.count
    }

    @MainActor func testBurnedSubtitleShowsOnlyDuringItsCue() throws {
        var project = DemoProject(title: "Sub", width: 1920, height: 1080)
        project.duration = 10
        project.edits.background = "none"
        project.edits.subtitles = [DemoSubtitleCue(start: 2, end: 4, text: "Xin chào các bạn, đây là bản demo")]
        project.edits.burnSubtitles = true
        let green = CIImage(color: CIColor(red: 0, green: 1, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let settings = DemoRenderSettings(project: project, samples: [], folder: FileManager.default.temporaryDirectory)
        XCTAssertGreaterThan(try darkPixelsNearBottom(DemoRenderer.render(green, time: 3, settings: settings)), 200)
        XCTAssertEqual(try darkPixelsNearBottom(DemoRenderer.render(green, time: 5, settings: settings)), 0)

        project.edits.burnSubtitles = false
        let off = DemoRenderSettings(project: project, samples: [], folder: FileManager.default.temporaryDirectory)
        XCTAssertEqual(try darkPixelsNearBottom(DemoRenderer.render(green, time: 3, settings: off)), 0)
        XCTAssertFalse(DemoRecordingController.cropCanvas(project).edits.burnSubtitles)
    }

    func testSubtitleImageWrapsLongLinesAndStacksTranslation() throws {
        let one = try XCTUnwrap(DemoRenderer.makeSubtitleImage("Một dòng", outputHeight: 1080, maxWidth: 1600, scale: 1))
        let two = try XCTUnwrap(DemoRenderer.makeSubtitleImage("Một dòng\nA line", outputHeight: 1080, maxWidth: 1600, scale: 1))
        let long = try XCTUnwrap(DemoRenderer.makeSubtitleImage(String(repeating: "rất dài ", count: 40), outputHeight: 1080, maxWidth: 800, scale: 1))
        XCTAssertGreaterThan(two.extent.height, one.extent.height * 1.4)
        XCTAssertLessThanOrEqual(long.extent.width, 800)
        XCTAssertGreaterThan(long.extent.height, one.extent.height * 2)
        XCTAssertNil(DemoRenderer.makeSubtitleImage("", outputHeight: 1080, maxWidth: 1600, scale: 1))
    }

    func testAudioExtractionMixesRecordingAudio() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            _ = try await DemoSubtitleTranscriber.extractAudio(folder: folder)
            XCTFail("a folder without audio must fail")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("không có âm thanh"))
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 72_000)!
        buffer.frameLength = 72_000
        for index in 0..<72_000 { buffer.floatChannelData![0][index] = Float(sin(Double(index) * 2 * .pi * 300 / 48_000) * 0.2) }
        do {
            let file = try AVAudioFile(forWriting: folder.appendingPathComponent("microphone.m4a"),
                                       settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1],
                                       commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        }
        let audio = try await DemoSubtitleTranscriber.extractAudio(folder: folder)
        defer { try? FileManager.default.removeItem(at: audio) }
        let file = try AVAudioFile(forReading: audio)
        XCTAssertEqual(Double(file.length) / file.processingFormat.sampleRate, 1.5, accuracy: 0.1)
        XCTAssertEqual(file.processingFormat.sampleRate, 16_000)
        XCTAssertEqual(file.processingFormat.channelCount, 1)
    }
}

/// Real speech recognition and the real on-device model. Skipped unless TT_LIVE_AI=1.
final class Wave2LiveTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TT_LIVE_AI"] == "1", "Set TT_LIVE_AI=1 to run live speech and AI tests")
    }

    func testSpokenAudioBecomesTimedCues() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let speech = folder.appendingPathComponent("speech.aiff")
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-v", "Samantha", "-o", speech.path, "Hello everyone. Today we will record a short product demo. Thank you for watching."]
        try say.run()
        say.waitUntilExit()
        try XCTSkipUnless(say.terminationStatus == 0, "say could not synthesise speech")
        let result = try await DemoSubtitleTranscriber.words(audio: speech, localeIdentifier: "en-US") { _ in }
        let cues = DemoSubtitles.cues(from: result.words)
        print("Engine:", result.engine, cues.map { "\($0.start)-\($0.end) \($0.text)" })
        XCTAssertFalse(cues.isEmpty)
        XCTAssertTrue(cues.map(\.text).joined(separator: " ").lowercased().contains("demo"))
        XCTAssertTrue(zip(cues, cues.dropFirst()).allSatisfy { $0.0.start <= $0.1.start })
    }
}
