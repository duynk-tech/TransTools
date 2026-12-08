import XCTest
import AVFoundation
import PDFKit
@testable import TransTools
@testable import SharedCore

final class MeetingProTests: XCTestCase {
    private func caption(_ start: Double, _ original: String, _ translation: String = "") -> Caption {
        Caption(id: UUID(), start: start, end: start + 2, original: original, vietnamese: translation)
    }

    // MARK: Glossary & transcript

    func testGlossaryRulesParseTermsAndKeepRules() {
        let rules = AITranslator.glossaryRules("""
        # bình luận bị bỏ qua
        sprint = sprint
        backlog → danh sách việc tồn

        Kubernetes
        = thiếu thuật ngữ
        """)
        XCTAssertEqual(rules, [#""sprint" → "sprint""#, #""backlog" → "danh sách việc tồn""#, #""Kubernetes" → keep as is"#])
    }

    func testTranscriptLinesKeepNewestWithinLimit() {
        let captions = [caption(5, "First line", "Dòng một"), caption(65, "Second"), caption(130, "  "), caption(200, "Third", "Ba")]
        XCTAssertEqual(MeetingTranscript.lines(captions[...]), "[00:05] First line ⇒ Dòng một\n[01:05] Second\n[03:20] Third ⇒ Ba")
        let limited = MeetingTranscript.lines(captions[...], limit: 40)
        XCTAssertFalse(limited.contains("First"))
        XCTAssertTrue(limited.hasSuffix("[03:20] Third ⇒ Ba"))
    }

    func testTranscriptSearchMatchesAllWordsIgnoringAccents() {
        let captions = [caption(0, "We approved the budget", "Chúng ta đã duyệt ngân sách"),
                        caption(10, "Budget review next week", "Xem lại ngân sách tuần sau"),
                        caption(20, "Hiring plan")]
        XCTAssertEqual(MeetingTranscript.search("ngan sach duyet", in: captions).map(\.start), [0])
        XCTAssertEqual(MeetingTranscript.search("BUDGET", in: captions).count, 2)
        XCTAssertTrue(MeetingTranscript.search("   ", in: captions).isEmpty)
    }

    // MARK: Minutes

    private var session: MeetingSession {
        MeetingSession(title: "Họp sprint", durationSeconds: 1800, audioSource: "Âm thanh hệ thống", notes: "Ghi chú tay",
                       captions: [CaptionRecord(id: UUID(), start: 3, end: 5, original: "Let's ship on Friday", vietnamese: "Hãy phát hành vào thứ Sáu")])
    }

    private let insights = MeetingInsights(summary: "Nhóm chốt ngày phát hành.", decisions: ["Phát hành thứ Sáu"],
                                           actionItems: [.init(task: "Viết release note", owner: "An", due: "Thứ Năm")],
                                           openQuestions: ["Ai trực cuối tuần?"])

    func testMinutesMarkdownHasAllSections() {
        let md = MeetingMinutesExporter.markdown(session, insights: insights)
        for needle in ["# Biên bản: Họp sprint", "Thời lượng: khoảng 30 phút", "## Tóm tắt", "## Quyết định", "- Phát hành thứ Sáu",
                       "- [ ] Viết release note (An, Thứ Năm)", "## Câu hỏi còn mở", "## Ghi chú", "Ghi chú tay",
                       "**[00:03]** Let's ship on Friday", "→ _Hãy phát hành vào thứ Sáu_"] {
            XCTAssertTrue(md.contains(needle), "missing \(needle)")
        }
        XCTAssertFalse(MeetingMinutesExporter.markdown(session, insights: nil).contains("## Quyết định"))
    }

    func testMinutesExportWritesEveryFormat() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for format in MeetingMinutesExporter.Format.allCases {
            let url = folder.appendingPathComponent("minutes.\(format.fileExtension)")
            try MeetingMinutesExporter.write(format, session: session, insights: insights, to: url)
            let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            XCTAssertGreaterThan(size, 40, "\(format) is empty")
        }
        let pdf = try XCTUnwrap(PDFDocument(url: folder.appendingPathComponent("minutes.pdf")))
        XCTAssertTrue(pdf.string?.contains("Viết release note") == true)
        let docx = try NSAttributedString(url: folder.appendingPathComponent("minutes.docx"), options: [:], documentAttributes: nil)
        XCTAssertTrue(docx.string.contains("Hãy phát hành vào thứ Sáu"))
        let srt = try String(contentsOf: folder.appendingPathComponent("minutes.srt"), encoding: .utf8)
        XCTAssertTrue(srt.hasPrefix("1\n00:00:03,000 --> 00:00:05,000\nLet's ship on Friday\nHãy phát hành vào thứ Sáu"))
    }

    // MARK: SpeechAnalyzer engine

    /// Synthesises English speech with `say`, feeds it in chunks and expects the words back.
    func testSpeechAnalyzerTranscribesSynthesizedSpeech() async throws {
        guard #available(macOS 26.0, *) else { throw XCTSkip("needs macOS 26") }
        await SpeechAnalyzerBackend.refreshInstalledLocales()
        try XCTSkipUnless(SpeechAnalyzerBackend.isInstalled("en-US"), "en-US SpeechTranscriber model not installed")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("tt-speech-\(UUID().uuidString).aiff")
        defer { try? FileManager.default.removeItem(at: file) }
        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-v", "Samantha", "-o", file.path, "The quarterly budget was approved by the board yesterday."]
        try say.run(); say.waitUntilExit()
        let audio = try AVAudioFile(forReading: file)

        let backend = SpeechAnalyzerBackend(localeIdentifier: "en-US")
        let done = expectation(description: "transcript")
        let collected = LockedText()
        backend.onEvent = { event in
            if case .finalized(let text, let words) = event {
                collected.append(text)
                XCTAssertFalse(words.isEmpty, "finalized results carry word timings")
                if collected.value.lowercased().contains("budget") { done.fulfill() }
            }
        }
        backend.onFailure = { XCTFail("analyzer failed: \($0)") }
        backend.start()
        while audio.framePosition < audio.length {
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 4096))
            try audio.read(into: buffer)
            backend.feed(buffer)
        }
        // Trailing silence lets the transcriber finalise the sentence.
        let silence = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.processingFormat.sampleRate * 2)))
        silence.frameLength = silence.frameCapacity
        backend.feed(silence)
        await fulfillment(of: [done], timeout: 30)
        backend.stop()
        XCTAssertTrue(collected.value.lowercased().contains("approved"))
    }

    // MARK: Live streaming translation (TT_LIVE_AI=1)

    func testStreamingTranslationAppliesGlossaryLive() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TT_LIVE_AI"] == "1", "Set TT_LIVE_AI=1 to call real providers")
        let key = CredentialStore.read(for: .gemini)
        try XCTSkipIf(key.isEmpty, "no Gemini key")
        var partials: [String] = []
        for try await partial in AITranslator.streamTranslate(
            "Let's move the remaining tickets from the backlog into the next sprint.", from: .english, to: .vietnamese,
            domain: .developer, provider: .gemini, model: AIConnections.model(for: AIConnections.connection("gemini")!),
            context: [("We finished the demo.", "Chúng ta đã xong bản demo.")], glossary: "backlog = danh sách việc tồn\nsprint") {
            partials.append(partial)
        }
        let final = try XCTUnwrap(partials.last)
        print("Streamed \(partials.count) partials:", final)
        XCTAssertTrue(final.contains("danh sách việc tồn"))
        XCTAssertTrue(final.lowercased().contains("sprint"))
    }
}

private final class LockedText: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    var value: String { lock.lock(); defer { lock.unlock() }; return text }
    func append(_ more: String) { lock.lock(); text += " " + more; lock.unlock() }
}
