import Foundation

/// Timing milestones of one caption, in seconds from the start of the session.
/// data-model.md `CaptionLatency`. Holds no spoken text.
struct CaptionLatency: Codable, Equatable, Sendable {
    var speechStartAt: Double
    var firstPartialShownAt: Double?
    var speechEndAt: Double?
    var finalizedAt: Double?
    var translationShownAt: Double?

    init(speechStartAt: Double, firstPartialShownAt: Double? = nil, speechEndAt: Double? = nil,
         finalizedAt: Double? = nil, translationShownAt: Double? = nil) {
        self.speechStartAt = speechStartAt
        self.firstPartialShownAt = firstPartialShownAt
        self.speechEndAt = speechEndAt
        self.finalizedAt = finalizedAt
        self.translationShownAt = translationShownAt
    }

    /// Time from the end of speech to the final translation on screen (SC-001).
    var translationDelay: Double? {
        guard let end = speechEndAt, let shown = translationShownAt else { return nil }
        return max(0, shown - end)
    }

    /// Time from the start of speech to the first partial caption on screen (SC-002).
    var firstPartialDelay: Double? {
        guard let shown = firstPartialShownAt else { return nil }
        return max(0, shown - speechStartAt)
    }
}
