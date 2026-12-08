import Foundation
import XCTest
@testable import TransTools
@testable import SharedCore

final class OnDevicePronunciationAnalyzerTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PronunciationTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    func testSupportedLanguagesAndLocaleMapping() {
        let analyzer = OnDevicePronunciationAnalyzer()
        XCTAssertEqual(analyzer.supportedLanguages, ["en", "ja", "zh", "ko"])
        XCTAssertEqual(OnDevicePronunciationAnalyzer.normalizedLanguageCode("en-US"), "en")
        XCTAssertEqual(OnDevicePronunciationAnalyzer.normalizedLanguageCode("ja-JP"), "ja")
        XCTAssertEqual(OnDevicePronunciationAnalyzer.normalizedLanguageCode("zh-Hans"), "zh")
        XCTAssertEqual(OnDevicePronunciationAnalyzer.normalizedLanguageCode("ko-KR"), "ko")
        XCTAssertEqual(OnDevicePronunciationAnalyzer.speechLocale(for: "ja").identifier, "ja-JP")
        XCTAssertEqual(OnDevicePronunciationAnalyzer.speechLocale(for: "zh").identifier, "zh-CN")
        XCTAssertEqual(OnDevicePronunciationAnalyzer.speechLocale(for: "ko").identifier, "ko-KR")
    }

    func testTokenNormalizationHandlesEnglishContractionsAndCJKCharacters() {
        let english = OnDevicePronunciationAnalyzer.normalizeTokens("We’re shipping today, aren't we?", language: "en")
        XCTAssertEqual(english, ["we're", "shipping", "today", "aren't", "we"])

        let japanese = OnDevicePronunciationAnalyzer.normalizeTokens("承知いたしました。", language: "ja")
        XCTAssertEqual(japanese, ["承", "知", "い", "た", "し", "ま", "し", "た"])

        let chinese = OnDevicePronunciationAnalyzer.normalizeTokens("你好，请问！", language: "zh")
        XCTAssertEqual(chinese, ["你", "好", "请", "问"])

        let korean = OnDevicePronunciationAnalyzer.normalizeTokens("안녕하세요, 감사합니다!", language: "ko")
        XCTAssertEqual(korean, ["안녕하세요", "감사합니다"])
    }

    func testScoreAlignmentExactMatchScoresHighAndConvertsToAssessment() {
        let detail = OnDevicePronunciationAnalyzer.scoreAlignment(
            reference: "Let's align on the action items today",
            recognized: "Let's align on the action items today",
            language: "en",
            confidences: [0.95, 0.92, 0.94, 0.96, 0.91, 0.93, 0.95],
            durations: [0.35, 0.42, 0.16, 0.14, 0.44, 0.36, 0.41],
            totalDuration: 3.1,
            ipaHint: "/əˈlaɪn/"
        )

        XCTAssertEqual(detail.matchedWords, 7)
        XCTAssertEqual(detail.expectedWords, 7)
        XCTAssertGreaterThanOrEqual(detail.overallScore, 88.0)
        XCTAssertGreaterThanOrEqual(detail.phonemeAccuracy, 0.90)
        XCTAssertGreaterThanOrEqual(detail.rhythm, 0.80)
        XCTAssertGreaterThanOrEqual(detail.stress, 0.85)
        XCTAssertTrue(detail.wordFeedback.allSatisfy { $0.status == .matched })

        let assessment = detail.assessment
        XCTAssertEqual(assessment.phonemeAccuracy, detail.phonemeAccuracy)
        XCTAssertEqual(assessment.rhythm, detail.rhythm)
        XCTAssertEqual(assessment.stress, detail.stress)
        XCTAssertFalse(assessment.feedback.isEmpty)
    }

    func testScoreAlignmentDetectsMissedAndApproximatedWordsWithCoachingHint() {
        let detail = OnDevicePronunciationAnalyzer.scoreAlignment(
            reference: "Please confirm the deployment schedule",
            recognized: "Please confurm the schedule",
            language: "en",
            confidences: [0.92, 0.65, 0.90, 0.88],
            durations: [0.30, 0.38, 0.12, 0.48],
            totalDuration: 2.2,
            ipaHint: "/dɪˈplɔɪmənt/"
        )

        XCTAssertLessThan(detail.overallScore, 85.0)
        XCTAssertEqual(detail.wordFeedback.first(where: { $0.expected == "deployment" })?.status, .missed)
        XCTAssertEqual(detail.wordFeedback.first(where: { $0.expected == "confirm" })?.status, .approximated)
        XCTAssertTrue(detail.feedback.contains("deployment") || detail.feedback.contains("confirm"))
    }

    func testScoreAlignmentEmptyRecognitionAndCJKScoring() {
        let emptyDetail = OnDevicePronunciationAnalyzer.scoreAlignment(
            reference: "Good morning",
            recognized: "",
            language: "en"
        )
        XCTAssertEqual(emptyDetail.overallScore, 0)
        XCTAssertEqual(emptyDetail.matchedWords, 0)
        XCTAssertEqual(emptyDetail.wordFeedback.filter { $0.status == .missed }.count, 2)

        let jpDetail = OnDevicePronunciationAnalyzer.scoreAlignment(
            reference: "おはようございます",
            recognized: "おはようございます",
            language: "ja",
            totalDuration: 2.8
        )
        XCTAssertGreaterThanOrEqual(jpDetail.overallScore, 85.0)
        XCTAssertEqual(jpDetail.matchedWords, 9)
    }

    func testAnalyzeRejectsUnsupportedLanguageMissingOrTooShortAudio() async throws {
        let analyzer = OnDevicePronunciationAnalyzer()
        let fakeRef = tempDir.appendingPathComponent("ref.wav")
        let missingLearner = tempDir.appendingPathComponent("missing.wav")

        do {
            _ = try await analyzer.analyze(
                PronunciationAnalysisRequest(
                    referenceText: "Bonjour",
                    language: "fr",
                    referenceAudio: fakeRef,
                    learnerAudio: missingLearner
                )
            )
            XCTFail("Expected unsupported language error")
        } catch let error as PronunciationAnalysisError {
            if case .unsupportedLanguage(let lang) = error {
                XCTAssertEqual(lang, "fr")
            } else {
                XCTFail("Unexpected error variant: \(error)")
            }
        }

        // Write a tiny 0.05s silent PCM16 WAV (16000 Hz * 0.05s * 2 bytes = 1600 bytes)
        let shortURL = tempDir.appendingPathComponent("too-short.wav")
        let pcm = Data(repeating: 0, count: 1600)
        var wav = PCM16Wave.header(bytes: UInt32(pcm.count), sampleRate: 16_000, channels: 1)
        wav.append(pcm)
        try wav.write(to: shortURL)

        do {
            _ = try await analyzer.analyze(
                PronunciationAnalysisRequest(
                    referenceText: "Hello world",
                    language: "en",
                    referenceAudio: shortURL,
                    learnerAudio: shortURL
                )
            )
            XCTFail("Expected audioMissingOrTooShort error")
        } catch let error as PronunciationAnalysisError {
            if case .audioMissingOrTooShort = error {
                // Expected
            } else {
                XCTFail("Expected audioMissingOrTooShort, got \(error)")
            }
        }
    }
}
