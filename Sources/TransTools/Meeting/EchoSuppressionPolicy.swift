import Foundation

/// One audio level reading of a stream, at most ten a second (contracts/stream-pipeline.md
/// `audioActivity`). `time` is seconds from the start of the session.
struct AudioActivitySample: Equatable, Sendable {
    var time: Double
    var level: Double // dBFS

    init(time: Double, level: Double) {
        self.time = time
        self.level = level
    }

    /// From the 0…1 RMS the level meter publishes.
    init(time: Double, rms: Double) {
        self.time = time
        self.level = 20 * log10(max(rms, 1e-6))
    }
}

/// Decides whether a finalized microphone caption is the speakers' sound picked up again
/// (research.md R2, FR-009b). Pure: tested with synthetic activity, calibrated in T045.
struct EchoSuppressionPolicy: Equatable, Sendable {
    enum Reason: String, Equatable, Sendable {
        case overlapDominated
        case lowVietnameseConfidence
    }

    enum Decision: Equatable, Sendable {
        case keep
        case suppress(Reason)
    }

    /// Share of the caption's time the partner stream was speaking.
    var overlapThreshold: Double = 0.7
    /// The microphone counts as echo when it is at most this much louder than the partner audio.
    var energyMarginDB: Double = 6
    /// Below this level a sample is silence.
    var voiceFloorDB: Double = -45
    /// Spacing of activity samples; each voiced sample covers this much time.
    var sampleInterval: Double = 0.1
    /// Partner overlap above which unusual Vietnamese text is treated as echo.
    var lowConfidenceOverlap: Double = 0.3
    /// Vietnamese recognition of English audio yields few words with Vietnamese letters.
    var minimumVietnameseWordRatio: Double = 0.2
    var minimumWordsForLanguageCheck: Int = 3

    static let `default` = EchoSuppressionPolicy()

    /// Thresholds for the trace, so calibration runs can be compared.
    var traceDescription: String {
        "overlap≥\(overlapThreshold) margin≤\(energyMarginDB)dB floor=\(voiceFloorDB)dB "
            + "lowConfidenceOverlap≥\(lowConfidenceOverlap) vietnameseWords<\(minimumVietnameseWordRatio)"
    }

    func evaluate(start: Double, end: Double, text: String,
                  partner: [AudioActivitySample], me: [AudioActivitySample]) -> Decision {
        let partnerVoiced = partner.filter { $0.time >= start && $0.time <= end && $0.level >= voiceFloorDB }
        guard !partnerVoiced.isEmpty else { return .keep }

        let overlap = Self.overlap(voicedCount: partnerVoiced.count, start: start, end: end, interval: sampleInterval)
        let meVoiced = me.filter { $0.time >= start && $0.time <= end && $0.level >= voiceFloorDB }
        if overlap >= overlapThreshold {
            // No microphone level means nothing louder than the echo was heard.
            guard let meLevel = Self.mean(meVoiced.map(\.level)) else { return .suppress(.overlapDominated) }
            let partnerLevel = Self.mean(partnerVoiced.map(\.level)) ?? meLevel
            if meLevel - partnerLevel <= energyMarginDB { return .suppress(.overlapDominated) }
        }
        if overlap >= lowConfidenceOverlap,
           let ratio = Self.vietnameseWordRatio(text, minimumWords: minimumWordsForLanguageCheck),
           ratio < minimumVietnameseWordRatio {
            return .suppress(.lowVietnameseConfidence)
        }
        return .keep
    }

    static func overlap(voicedCount: Int, start: Double, end: Double, interval: Double) -> Double {
        let duration = end - start
        guard duration > 0 else { return voicedCount > 0 ? 1 : 0 }
        return min(1, Double(voicedCount) * interval / duration)
    }

    /// Share of words that contain a letter only Vietnamese uses (đ or a tone/vowel mark).
    /// nil for text too short to judge.
    static func vietnameseWordRatio(_ text: String, minimumWords: Int) -> Double? {
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).filter { $0.contains(where: \.isLetter) }
        guard words.count >= minimumWords else { return nil }
        let marked = words.filter { word in word.unicodeScalars.contains(where: isVietnameseMark) }
        return Double(marked.count) / Double(words.count)
    }

    private static func isVietnameseMark(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == "đ" || scalar == "Đ" { return true }
        // Precomposed Latin letters with diacritics (À…ỹ), or combining marks.
        return (0x00C0...0x024F).contains(scalar.value) || (0x1E00...0x1EFF).contains(scalar.value)
            || (0x0300...0x036F).contains(scalar.value)
    }

    private static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
