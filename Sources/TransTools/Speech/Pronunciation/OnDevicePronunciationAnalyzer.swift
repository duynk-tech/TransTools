import AVFoundation
import Foundation
import Speech

// MARK: - Word & Score Breakdown Models

enum WordPronunciationStatus: String, Equatable, Sendable {
    case matched
    case approximated
    case missed
    case extra
}

struct WordPronunciationFeedback: Identifiable, Equatable, Sendable {
    var id: String { "\(index)-\(expected)-\(recognized)" }
    let index: Int
    let expected: String
    let recognized: String
    let status: WordPronunciationStatus
    let confidence: Double?
}

struct PronunciationScoreDetail: Equatable, Sendable {
    let overallScore: Double
    let phonemeAccuracy: Double
    let rhythm: Double
    let stress: Double
    let recognizedText: String
    let matchedWords: Int
    let expectedWords: Int
    let wordsPerMinute: Double
    let ipaHint: String?
    let wordFeedback: [WordPronunciationFeedback]
    let feedback: String

    var assessment: PronunciationAssessment {
        PronunciationAssessment(
            feedback: feedback,
            phonemeAccuracy: phonemeAccuracy,
            rhythm: rhythm,
            stress: stress
        )
    }
}

enum PronunciationAnalysisError: LocalizedError {
    case unsupportedLanguage(String)
    case audioMissingOrTooShort
    case recognizerUnavailable(String)
    case permissionDenied(String)
    case recognitionTimedOut
    case recordingConflict(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedLanguage(let lang):
            return "Chưa hỗ trợ phân tích phát âm cho ngôn ngữ '\(lang)'."
        case .audioMissingOrTooShort:
            return "Bản thu quá ngắn hoặc chưa có tiếng. Hãy nhấn Ghi âm và đọc rõ câu mẫu."
        case .recognizerUnavailable(let lang):
            return "Bộ nhận dạng giọng nói cho \(lang) hiện chưa sẵn sàng trên máy."
        case .permissionDenied(let detail):
            return detail
        case .recognitionTimedOut:
            return "Phân tích phát âm quá thời gian chờ. Hãy thử đọc ngắn gọn hơn."
        case .recordingConflict(let reason):
            return reason
        }
    }
}

// MARK: - On-Device Pronunciation Analyzer

struct OnDevicePronunciationAnalyzer: PronunciationAnalyzer {
    let supportedLanguages: Set<String> = ["en", "ja", "zh", "ko"]

    init() {}

    func analyze(_ request: PronunciationAnalysisRequest) async throws -> PronunciationAssessment {
        try await analyzeDetailed(request).assessment
    }

    func analyzeDetailed(
        _ request: PronunciationAnalysisRequest,
        ipaHint: String? = nil,
        compareReferenceDuration: Bool = true
    ) async throws -> PronunciationScoreDetail {
        let lang = Self.normalizedLanguageCode(request.language)
        guard supportedLanguages.contains(lang) else {
            throw PronunciationAnalysisError.unsupportedLanguage(request.language)
        }

        let learnerDuration = try Self.audioDuration(at: request.learnerAudio)
        guard learnerDuration >= 0.15 else {
            throw PronunciationAnalysisError.audioMissingOrTooShort
        }

        let shouldCompareReference = compareReferenceDuration
            && request.referenceAudio.standardizedFileURL != request.learnerAudio.standardizedFileURL
        let referenceDuration = shouldCompareReference ? (try? Self.audioDuration(at: request.referenceAudio)) : nil
        let locale = Self.speechLocale(for: lang)

        try await Self.ensureSpeechAuthorization()
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw PronunciationAnalysisError.recognizerUnavailable(locale.identifier)
        }

        let recognition = try await Self.recognizeAudioFile(
            at: request.learnerAudio,
            using: recognizer,
            referenceHint: request.referenceText
        )

        return Self.scoreAlignment(
            reference: request.referenceText,
            recognized: recognition.text,
            language: lang,
            confidences: recognition.confidences,
            durations: recognition.durations,
            totalDuration: learnerDuration,
            referenceDuration: referenceDuration,
            ipaHint: ipaHint
        )
    }

    // MARK: - Language & Audio Helpers

    static func normalizedLanguageCode(_ language: String) -> String {
        let lower = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("en") { return "en" }
        if lower.hasPrefix("ja") { return "ja" }
        if lower.hasPrefix("zh") || lower.hasPrefix("cmn") || lower.hasPrefix("yue") { return "zh" }
        if lower.hasPrefix("ko") { return "ko" }
        return lower
    }

    static func speechLocale(for language: String) -> Locale {
        switch normalizedLanguageCode(language) {
        case "ja": return Locale(identifier: "ja-JP")
        case "zh": return Locale(identifier: "zh-CN")
        case "ko": return Locale(identifier: "ko-KR")
        default: return Locale(identifier: "en-US")
        }
    }

    static func audioDuration(at url: URL) throws -> TimeInterval {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw PronunciationAnalysisError.audioMissingOrTooShort
        }
        let file = try AVAudioFile(forReading: url)
        let rate = file.processingFormat.sampleRate
        guard rate > 0 else { return 0 }
        return Double(file.length) / rate
    }

    private struct RecognitionOutput: Sendable {
        let text: String
        let confidences: [Double]
        let durations: [TimeInterval]
    }

    private static func ensureSpeechAuthorization() async throws {
        let status = SFSpeechRecognizer.authorizationStatus()
        switch status {
        case .authorized:
            return
        case .notDetermined:
            let resolved: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard resolved == .authorized else {
                throw PronunciationAnalysisError.permissionDenied(
                    "Cần cấp quyền Speech Recognition trong System Settings > Privacy & Security để chấm phát âm."
                )
            }
        case .denied, .restricted:
            throw PronunciationAnalysisError.permissionDenied(
                "Chưa có quyền Speech Recognition. Mở System Settings > Privacy & Security > Speech Recognition để bật."
            )
        @unknown default:
            throw PronunciationAnalysisError.permissionDenied("Không thể xác minh quyền Speech Recognition.")
        }
    }

    private static func recognizeAudioFile(
        at url: URL,
        using recognizer: SFSpeechRecognizer,
        referenceHint: String
    ) async throws -> RecognitionOutput {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        if #available(macOS 14.0, *) {
            let hints = normalizeTokens(referenceHint, language: recognizer.locale.identifier)
            if !hints.isEmpty {
                request.contextualStrings = Array(hints.prefix(64))
            }
        }

        final class ContinuationBox: @unchecked Sendable {
            private let lock = NSLock()
            private var continuation: CheckedContinuation<RecognitionOutput, Error>?
            var task: SFSpeechRecognitionTask?

            init(_ continuation: CheckedContinuation<RecognitionOutput, Error>) {
                self.continuation = continuation
            }

            func finish(with result: Result<RecognitionOutput, Error>) {
                let target: CheckedContinuation<RecognitionOutput, Error>? = lock.withLock {
                    defer { continuation = nil }
                    return continuation
                }
                guard let target else { return }
                task?.cancel()
                switch result {
                case .success(let value): target.resume(returning: value)
                case .failure(let error): target.resume(throwing: error)
                }
            }
        }

        return try await withCheckedThrowingContinuation { continuation in
            let box = ContinuationBox(continuation)
            let timeoutTask = Task {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                box.finish(with: .failure(PronunciationAnalysisError.recognitionTimedOut))
            }
            box.task = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    timeoutTask.cancel()
                    let segments = result.bestTranscription.segments
                    let output = RecognitionOutput(
                        text: result.bestTranscription.formattedString,
                        confidences: segments.map { Double($0.confidence) },
                        durations: segments.map { $0.duration }
                    )
                    box.finish(with: .success(output))
                } else if let error {
                    timeoutTask.cancel()
                    // Apple Speech returns code 1110 ("No speech detected") when silent: return empty text instead of hard crash.
                    let nsError = error as NSError
                    if nsError.code == 1110 || nsError.domain == "kAFAssistantErrorDomain" {
                        box.finish(with: .success(RecognitionOutput(text: "", confidences: [], durations: [])))
                    } else {
                        box.finish(with: .failure(error))
                    }
                }
            }
        }
    }

    // MARK: - Pure-Swift Deterministic Alignment & Scoring

    static func normalizeTokens(_ text: String, language: String) -> [String] {
        let lang = normalizedLanguageCode(language)
        let normalized = text
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .lowercased()

        // Japanese and Chinese transcripts often have no spaces between words: tokenize each CJK scalar
        // while keeping contiguous Latin/digit sequences intact.
        if lang == "ja" || lang == "zh" {
            var tokens: [String] = []
            var asciiBuffer = ""
            for scalar in normalized.unicodeScalars {
                if CharacterSet.alphanumerics.contains(scalar) && scalar.isASCII {
                    asciiBuffer.unicodeScalars.append(scalar)
                } else {
                    if !asciiBuffer.isEmpty {
                        tokens.append(asciiBuffer)
                        asciiBuffer = ""
                    }
                    if !CharacterSet.whitespacesAndNewlines.contains(scalar)
                        && !CharacterSet.punctuationCharacters.contains(scalar)
                        && !CharacterSet.symbols.contains(scalar) {
                        tokens.append(String(scalar))
                    }
                }
            }
            if !asciiBuffer.isEmpty { tokens.append(asciiBuffer) }
            return tokens
        }

        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'"))
        return normalized
            .components(separatedBy: CharacterSet.whitespacesAndNewlines)
            .map { raw -> String in
                let filtered = raw.unicodeScalars.filter { allowed.contains($0) }
                return String(String.UnicodeScalarView(filtered)).trimmingCharacters(in: CharacterSet(charactersIn: "'"))
            }
            .filter { !$0.isEmpty }
    }

    static func scoreAlignment(
        reference: String,
        recognized: String,
        language: String = "en",
        confidences: [Double] = [],
        durations: [TimeInterval] = [],
        totalDuration: TimeInterval = 0,
        referenceDuration: TimeInterval? = nil,
        ipaHint: String? = nil
    ) -> PronunciationScoreDetail {
        let lang = normalizedLanguageCode(language)
        let expectedTokens = normalizeTokens(reference, language: lang)
        let recognizedTokens = normalizeTokens(recognized, language: lang)

        guard !expectedTokens.isEmpty else {
            return PronunciationScoreDetail(
                overallScore: 0,
                phonemeAccuracy: 0,
                rhythm: 0,
                stress: 0,
                recognizedText: recognized,
                matchedWords: 0,
                expectedWords: 0,
                wordsPerMinute: 0,
                ipaHint: ipaHint,
                wordFeedback: [],
                feedback: "Chưa có câu mẫu để phân tích."
            )
        }

        if recognizedTokens.isEmpty {
            let missed = expectedTokens.enumerated().map { idx, tok in
                WordPronunciationFeedback(index: idx, expected: tok, recognized: "", status: .missed, confidence: nil)
            }
            return PronunciationScoreDetail(
                overallScore: 0,
                phonemeAccuracy: 0,
                rhythm: 0,
                stress: 0,
                recognizedText: recognized,
                matchedWords: 0,
                expectedWords: expectedTokens.count,
                wordsPerMinute: 0,
                ipaHint: ipaHint,
                wordFeedback: missed,
                feedback: "Không nhận diện được lời nói. Hãy nói gần micro và phát âm rõ từng từ."
            )
        }

        let aligned = alignTokens(expected: expectedTokens, recognized: recognizedTokens, confidences: confidences)
        let exactMatches = aligned.filter { $0.status == .matched }.count
        let approxMatches = aligned.filter { $0.status == .approximated }.count

        let alignmentRatio = (Double(exactMatches) + Double(approxMatches) * 0.65) / Double(expectedTokens.count)
        let validConfidences = confidences.filter { $0 > 0 }
        let avgConfidence = validConfidences.isEmpty
            ? alignmentRatio
            : validConfidences.reduce(0, +) / Double(validConfidences.count)

        let phonemeAccuracy = clamp01(
            validConfidences.isEmpty
                ? alignmentRatio
                : alignmentRatio * 0.68 + avgConfidence * 0.32
        )

        let wpm: Double = totalDuration > 0.25
            ? (Double(recognizedTokens.count) / totalDuration) * 60.0
            : 0

        let rhythm = computeRhythmScore(
            expectedCount: expectedTokens.count,
            recognizedCount: recognizedTokens.count,
            totalDuration: totalDuration,
            referenceDuration: referenceDuration,
            durations: durations,
            language: lang
        )

        let stress = computeStressScore(
            aligned: aligned,
            durations: durations,
            confidences: validConfidences,
            language: lang
        )

        let overall = (phonemeAccuracy * 0.55 + rhythm * 0.23 + stress * 0.22) * 100.0
        let feedback = buildCoachingFeedback(
            overallScore: overall,
            phonemeAccuracy: phonemeAccuracy,
            rhythm: rhythm,
            stress: stress,
            wordsPerMinute: wpm,
            aligned: aligned,
            language: lang,
            ipaHint: ipaHint
        )

        return PronunciationScoreDetail(
            overallScore: (overall * 10).rounded() / 10,
            phonemeAccuracy: phonemeAccuracy,
            rhythm: rhythm,
            stress: stress,
            recognizedText: recognized,
            matchedWords: exactMatches,
            expectedWords: expectedTokens.count,
            wordsPerMinute: wpm.rounded(),
            ipaHint: ipaHint,
            wordFeedback: aligned,
            feedback: feedback
        )
    }

    // MARK: - Private Alignment & Metrics Helpers

    private static func alignTokens(
        expected: [String],
        recognized: [String],
        confidences: [Double]
    ) -> [WordPronunciationFeedback] {
        let m = expected.count
        let n = recognized.count
        var dp = Array(repeating: Array(repeating: 0.0, count: n + 1), count: m + 1)

        for i in 0...m { dp[i][0] = Double(i) }
        for j in 0...n { dp[0][j] = Double(j) }

        for i in 1...m {
            for j in 1...n {
                let sim = tokenSimilarity(expected[i - 1], recognized[j - 1])
                let subCost = sim == 1.0 ? 0.0 : (sim >= 0.62 ? 0.45 : 1.05)
                dp[i][j] = min(
                    dp[i - 1][j] + 1.0,
                    dp[i][j - 1] + 1.0,
                    dp[i - 1][j - 1] + subCost
                )
            }
        }

        var result: [WordPronunciationFeedback] = []
        var i = m
        var j = n
        while i > 0 {
            if j > 0 {
                let sim = tokenSimilarity(expected[i - 1], recognized[j - 1])
                let subCost = sim == 1.0 ? 0.0 : (sim >= 0.62 ? 0.45 : 1.05)
                if abs(dp[i][j] - (dp[i - 1][j - 1] + subCost)) < 1e-6 {
                    let conf = (j - 1) < confidences.count && confidences[j - 1] > 0 ? confidences[j - 1] : nil
                    let status: WordPronunciationStatus = sim == 1.0 ? .matched : (sim >= 0.62 ? .approximated : .missed)
                    result.append(WordPronunciationFeedback(
                        index: i - 1,
                        expected: expected[i - 1],
                        recognized: recognized[j - 1],
                        status: status,
                        confidence: conf
                    ))
                    i -= 1
                    j -= 1
                    continue
                }
            }
            if j > 0 && abs(dp[i][j] - (dp[i][j - 1] + 1.0)) < 1e-6 {
                j -= 1
            } else {
                result.append(WordPronunciationFeedback(
                    index: i - 1,
                    expected: expected[i - 1],
                    recognized: "",
                    status: .missed,
                    confidence: nil
                ))
                i -= 1
            }
        }
        return result.reversed()
    }

    static func tokenSimilarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1.0 }
        let lhs = Array(a)
        let rhs = Array(b)
        let maxLen = max(lhs.count, rhs.count)
        guard maxLen > 0 else { return 0 }
        var dist = Array(repeating: Array(repeating: 0, count: rhs.count + 1), count: lhs.count + 1)
        for i in 0...lhs.count { dist[i][0] = i }
        for j in 0...rhs.count { dist[0][j] = j }
        for i in 1...lhs.count {
            for j in 1...rhs.count {
                let cost = lhs[i - 1] == rhs[j - 1] ? 0 : 1
                dist[i][j] = min(dist[i - 1][j] + 1, dist[i][j - 1] + 1, dist[i - 1][j - 1] + cost)
            }
        }
        return 1.0 - (Double(dist[lhs.count][rhs.count]) / Double(maxLen))
    }

    private static func computeRhythmScore(
        expectedCount: Int,
        recognizedCount: Int,
        totalDuration: TimeInterval,
        referenceDuration: TimeInterval?,
        durations: [TimeInterval],
        language: String
    ) -> Double {
        let completeness = min(1.0, Double(recognizedCount) / Double(max(1, expectedCount)))
        var tempoScore = completeness

        if let refDur = referenceDuration, refDur > 0.25, totalDuration > 0.25 {
            let ratio = min(refDur, totalDuration) / max(refDur, totalDuration)
            tempoScore = ratio * 0.75 + completeness * 0.25
        } else if totalDuration > 0.25 {
            let ratePerMinute = (Double(recognizedCount) / totalDuration) * 60.0
            let (low, high): (Double, Double) = switch language {
            case "ja", "zh": (130, 260)
            case "ko": (75, 145)
            default: (100, 170)
            }
            if ratePerMinute >= low && ratePerMinute <= high {
                tempoScore = 0.92 * completeness + 0.08
            } else {
                let dist = ratePerMinute < low ? (low - ratePerMinute) / low : (ratePerMinute - high) / high
                tempoScore = max(0.3, (1.0 - min(0.7, dist)) * completeness)
            }
        }

        let positiveDurations = durations.filter { $0 > 0.04 }
        guard positiveDurations.count >= 3 else {
            return clamp01(tempoScore)
        }
        let mean = positiveDurations.reduce(0, +) / Double(positiveDurations.count)
        let variance = positiveDurations.reduce(0) { $0 + pow($1 - mean, 2) } / Double(positiveDurations.count)
        let cv = mean > 0 ? sqrt(variance) / mean : 0
        // Natural speech has moderate syllable/word duration variation (cv ~ 0.25..0.65); robotic or choppy has extreme cv.
        let smoothness = cv <= 0.85 ? max(0.6, 1.0 - abs(cv - 0.4) * 0.45) : 0.5
        return clamp01(tempoScore * 0.72 + smoothness * 0.28)
    }

    private static func computeStressScore(
        aligned: [WordPronunciationFeedback],
        durations: [TimeInterval],
        confidences: [Double],
        language: String
    ) -> Double {
        let nonFunctionPenaltyTokens = Set(["a", "an", "the", "to", "of", "in", "on", "at", "is", "are", "and", "or"])
        let contentTokens = aligned.filter {
            language != "en" || !nonFunctionPenaltyTokens.contains($0.expected)
        }
        let targetPool = contentTokens.isEmpty ? aligned : contentTokens
        let contentHitRate = targetPool.reduce(0.0) { partial, item in
            switch item.status {
            case .matched: return partial + 1.0
            case .approximated: return partial + 0.65
            case .missed, .extra: return partial
            }
        } / Double(max(1, targetPool.count))

        var dynamicComponent = contentHitRate
        let positiveDurations = durations.filter { $0 > 0.04 }
        if positiveDurations.count >= 2, let maxD = positiveDurations.max(), let minD = positiveDurations.min(), minD > 0 {
            let ratio = maxD / minD
            // Healthy stressed/unstressed contrast typically ranges from 1.3x to 3.8x.
            if ratio >= 1.25 && ratio <= 4.5 {
                dynamicComponent = min(1.0, contentHitRate * 0.8 + 0.2)
            } else {
                dynamicComponent = contentHitRate * 0.88
            }
        }

        if !confidences.isEmpty {
            let avgConf = confidences.reduce(0, +) / Double(confidences.count)
            return clamp01(dynamicComponent * 0.75 + avgConf * 0.25)
        }
        return clamp01(dynamicComponent)
    }

    private static func buildCoachingFeedback(
        overallScore: Double,
        phonemeAccuracy: Double,
        rhythm: Double,
        stress: Double,
        wordsPerMinute: Double,
        aligned: [WordPronunciationFeedback],
        language: String,
        ipaHint: String?
    ) -> String {
        var notes: [String] = []
        if overallScore >= 85 {
            notes.append("Phát âm rõ ràng và tự nhiên.")
        } else if overallScore >= 65 {
            notes.append("Khá tốt! Luyện thêm vài lượt để tăng độ trôi chảy.")
        } else {
            notes.append("Cần nói chậm, nhấn rõ âm đầu và âm cuối hơn.")
        }

        let weakWords = aligned
            .filter { $0.status == .missed || $0.status == .approximated }
            .prefix(4)
            .map { $0.expected }
        if !weakWords.isEmpty {
            notes.append("Chú ý từ: \(weakWords.joined(separator: ", ")).")
        }

        if wordsPerMinute > 0 {
            let speedHint: String
            switch language {
            case "ja", "zh":
                speedHint = wordsPerMinute < 110 ? "Nhịp hơi chậm" : (wordsPerMinute > 280 ? "Nhịp hơi nhanh" : "Nhịp độ cân đối")
            case "ko":
                speedHint = wordsPerMinute < 70 ? "Nhịp hơi chậm" : (wordsPerMinute > 155 ? "Nhịp hơi nhanh" : "Nhịp độ cân đối")
            default:
                speedHint = wordsPerMinute < 95 ? "Nhịp hơi chậm (\(Int(wordsPerMinute)) từ/phút)" : (wordsPerMinute > 175 ? "Nhịp hơi nhanh (\(Int(wordsPerMinute)) từ/phút)" : "Nhịp độ chuẩn (\(Int(wordsPerMinute)) từ/phút)")
            }
            notes.append(speedHint + ".")
        }

        if phonemeAccuracy < 0.75, let ipaHint, !ipaHint.isEmpty {
            notes.append("Gợi ý phiên âm: \(ipaHint).")
        } else if stress < 0.7 && language == "en" {
            notes.append("Hãy nhấn mạnh trọng âm ở danh từ và động từ chính.")
        } else if rhythm < 0.7 {
            notes.append("Nghe câu mẫu 0.7x và bắt nhịp theo cụm.")
        }
        return notes.joined(separator: " ")
    }

    private static func clamp01(_ value: Double) -> Double {
        min(1.0, max(0.0, value))
    }
}
