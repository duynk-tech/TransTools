import Foundation

/// Rules for the merged caption list of all streams (contracts/stream-pipeline.md).
/// The list itself stays on `MeetingModel` because the existing views read it directly;
/// these pure functions keep ordering, locking and filtering testable.
enum MeetingStreamCoordinator {
    /// Order key: start time, then `partner` before `me` on a tie, then insertion order.
    static func precedes(_ lhs: Caption, _ rhs: Caption) -> Bool {
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        return rank(lhs.streamRole) < rank(rhs.streamRole)
    }

    private static func rank(_ role: MeetingStreamRole?) -> Int {
        switch role {
        case .partner, .none: return 0
        case .me: return 1
        }
    }

    /// Inserts `caption` keeping the list ordered. A single stream always appends,
    /// because its new captions never start before its earlier ones.
    static func insert(_ caption: Caption, into captions: inout [Caption]) {
        var index = captions.endIndex
        while index > captions.startIndex, precedes(caption, captions[index - 1]) {
            index -= 1
        }
        captions.insert(caption, at: index)
    }

    // MARK: Locking (FR-003)

    /// Moves the lifecycle forward only.
    static func advance(_ caption: inout Caption, to state: CaptionLifecycle) {
        if caption.state < state { caption.state = state }
    }

    /// A finalized caption that is no longer live locks once its final translation is shown.
    static func markTranslationShown(_ caption: inout Caption, isLive: Bool) {
        guard !isLive, caption.state == .finalized else { return }
        caption.state = .locked
    }

    /// Recognition may no longer change a locked caption; only the user can.
    static func acceptsSourceUpdate(_ caption: Caption) -> Bool { caption.state != .locked }

    /// Applies recognized text to an open caption and counts a revision when it changed.
    @discardableResult
    static func applySourceUpdate(_ caption: inout Caption, text: String) -> Bool {
        guard acceptsSourceUpdate(caption) else { return false }
        if caption.original != text {
            caption.original = text
            caption.sourceRevision += 1
        }
        return true
    }

    // MARK: Two streams (US2, FR-008)

    /// Roles a meeting runs: the microphone source alone is the user's own stream; any other
    /// source is the partner, joined by the user's microphone when that stream is enabled.
    static func roles(source: String, meEnabled: Bool) -> [MeetingStreamRole] {
        if source == MeetingStreamConfig.microphoneSource { return [.me] }
        return meEnabled ? [.partner, .me] : [.partner]
    }

    /// Roles still producing captions. A blocked stream drops out without stopping the other.
    static func runningRoles(_ states: [MeetingStreamRole: MeetingStreamState]) -> [MeetingStreamRole] {
        MeetingStreamRole.allCases.filter { states[$0]?.isCapturing ?? false }
    }

    /// Translation jobs per stream so two streams together run at most four (research.md R8).
    static func maxConcurrentTranslations(streamCount: Int) -> Int { streamCount > 1 ? 2 : 3 }

    /// Captions to show live: hides microphone captions judged to be speaker echo.
    static func liveCaptions(_ captions: [Caption]) -> [Caption] {
        captions.filter { !$0.echoSuspected }
    }
}
