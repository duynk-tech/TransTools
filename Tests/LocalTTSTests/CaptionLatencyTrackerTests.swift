import XCTest
@testable import TransTools

/// research.md R6: per-caption milestones and p50/p95 per role (SC-001, SC-002).
final class CaptionLatencyTrackerTests: XCTestCase {
    private func tracker(delays: [Double], role: MeetingStreamRole = .partner,
                         into tracker: inout CaptionLatencyTracker, startAt: Double = 0) {
        for (offset, delay) in delays.enumerated() {
            let id = UUID()
            let start = startAt + Double(offset) * 5
            tracker.speechStarted(id: id, role: role, at: start)
            tracker.partialShown(id: id, at: start + 0.4)
            tracker.finalized(id: id, speechEndAt: start + 2, at: start + 2.1)
            tracker.translationShown(id: id, at: start + 2 + delay)
        }
    }

    func testMilestonesProduceDelays() throws {
        var tracker = CaptionLatencyTracker()
        let id = UUID()
        tracker.speechStarted(id: id, role: .partner, at: 10)
        tracker.partialShown(id: id, at: 10.6)
        tracker.partialShown(id: id, at: 11.5) // only the first partial counts
        tracker.speechEnded(id: id, at: 12)
        tracker.finalized(id: id, speechEndAt: 13, at: 13.2)
        tracker.translationShown(id: id, at: 13.9)
        let latency = try XCTUnwrap(tracker.latency(for: id))
        XCTAssertEqual(latency.firstPartialShownAt, 10.6)
        XCTAssertEqual(latency.speechEndAt, 13)
        XCTAssertEqual(try XCTUnwrap(latency.firstPartialDelay), 0.6, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(latency.translationDelay), 0.9, accuracy: 1e-9)
    }

    func testLaterTranslationReplacesShownTime() throws {
        var tracker = CaptionLatencyTracker()
        let id = UUID()
        tracker.speechStarted(id: id, role: .me, at: 0)
        tracker.translationShown(id: id, at: 1) // early translation of a partial
        tracker.finalized(id: id, speechEndAt: 3, at: 3.1)
        tracker.translationShown(id: id, at: 3.5)
        XCTAssertEqual(try XCTUnwrap(tracker.latency(for: id)?.translationDelay), 0.5, accuracy: 1e-9)
    }

    func testPercentilesPerRole() throws {
        var t = CaptionLatencyTracker()
        tracker(delays: [0.5, 0.7, 0.9, 1.1, 1.3, 1.5, 1.7, 1.9, 2.1, 4.0], into: &t)
        tracker(delays: [3, 3, 3], role: .me, into: &t, startAt: 100)
        let partner = try XCTUnwrap(t.translationDelaySummary(for: .partner))
        XCTAssertEqual(partner.count, 10)
        XCTAssertEqual(partner.p50, 1.3, accuracy: 1e-9)
        XCTAssertEqual(partner.p95, 4.0, accuracy: 1e-9)
        let me = try XCTUnwrap(t.translationDelaySummary(for: .me))
        XCTAssertEqual(me.count, 3)
        XCTAssertEqual(me.p50, 3, accuracy: 1e-9)
        let partial = try XCTUnwrap(t.firstPartialDelaySummary(for: .partner))
        XCTAssertEqual(partial.p95, 0.4, accuracy: 1e-9)
    }

    func testWindowUsesMostRecentCaptions() throws {
        var t = CaptionLatencyTracker()
        tracker(delays: Array(repeating: 5, count: 10) + Array(repeating: 1, count: 10), into: &t)
        XCTAssertEqual(try XCTUnwrap(t.translationDelaySummary(for: .partner, window: 10)).p50, 1, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(t.translationDelaySummary(for: .partner)).count, 20)
    }

    func testNoDataGivesNoSummary() {
        var t = CaptionLatencyTracker()
        XCTAssertNil(t.translationDelaySummary(for: .partner))
        let id = UUID()
        t.speechStarted(id: id, role: .partner, at: 0)
        XCTAssertNil(t.translationDelaySummary(for: .partner), "untranslated captions are not counted")
    }

    func testTrackerStoresNoText() {
        // CaptionLatency is the only stored value; it has no String fields.
        var latency = CaptionLatency(speechStartAt: 0)
        latency.firstPartialShownAt = 1
        latency.speechEndAt = 2
        latency.finalizedAt = 3
        latency.translationShownAt = 4
        for child in Mirror(reflecting: latency).children {
            let type = "\(Swift.type(of: child.value))"
            XCTAssertTrue(type == "Double" || type == "Optional<Double>", "\(child.label ?? "?") is \(type)")
        }
    }

    func testPercentileIsNearestRank() {
        XCTAssertEqual(CaptionLatencyTracker.percentile([3, 1, 2], 0.5), 2)
        XCTAssertEqual(CaptionLatencyTracker.percentile([1, 2, 3, 4], 0.95), 4)
        XCTAssertNil(CaptionLatencyTracker.percentile([], 0.5))
    }
}
