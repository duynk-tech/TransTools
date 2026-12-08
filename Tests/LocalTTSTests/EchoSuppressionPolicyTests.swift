import XCTest
@testable import TransTools

/// contracts/stream-pipeline.md `EchoSuppressionPolicy`, research.md R2.
final class EchoSuppressionPolicyTests: XCTestCase {
    private let policy = EchoSuppressionPolicy.default
    private let vietnamese = "Chúng tôi sẽ gửi báo cáo vào thứ hai"

    /// Samples every 0.1 s over `[from, to)` at `level` dB.
    private func activity(_ from: Double, _ to: Double, level: Double) -> [AudioActivitySample] {
        stride(from: from, to: to, by: 0.1).map { AudioActivitySample(time: $0, level: level) }
    }

    func testOverlappingPartnerSpeechWithQuietMicIsSuppressed() {
        let decision = policy.evaluate(start: 10, end: 12, text: vietnamese,
                                       partner: activity(10, 12, level: -20), me: activity(10, 12, level: -24))
        XCTAssertEqual(decision, .suppress(.overlapDominated))
    }

    func testMicWithinMarginStillCountsAsEcho() {
        let decision = policy.evaluate(start: 0, end: 2, text: vietnamese,
                                       partner: activity(0, 2, level: -20), me: activity(0, 2, level: -15))
        XCTAssertEqual(decision, .suppress(.overlapDominated), "5 dB louder is within the 6 dB margin")
    }

    func testLoudMicDuringPartnerSpeechIsKept() {
        let decision = policy.evaluate(start: 0, end: 2, text: vietnamese,
                                       partner: activity(0, 2, level: -30), me: activity(0, 2, level: -12))
        XCTAssertEqual(decision, .keep, "the user speaking over the partner is not echo")
    }

    func testNoPartnerActivityAlwaysKeeps() {
        XCTAssertEqual(policy.evaluate(start: 0, end: 2, text: "hello the meeting", partner: [], me: activity(0, 2, level: -20)), .keep)
        let silent = activity(0, 2, level: -60)
        XCTAssertEqual(policy.evaluate(start: 0, end: 2, text: "hello the meeting", partner: silent, me: []), .keep)
    }

    func testPartnerActivityOutsideTheCaptionIsIgnored() {
        let decision = policy.evaluate(start: 5, end: 7, text: vietnamese,
                                       partner: activity(0, 4.9, level: -20), me: activity(5, 7, level: -24))
        XCTAssertEqual(decision, .keep)
    }

    func testShortOverlapKeepsVietnameseSpeech() {
        // Partner speaks 0.5 s of a 2 s caption: 25% overlap.
        let decision = policy.evaluate(start: 0, end: 2, text: vietnamese,
                                       partner: activity(0, 0.5, level: -20), me: activity(0, 2, level: -24))
        XCTAssertEqual(decision, .keep)
    }

    func testLowVietnameseConfidenceDuringPartnerSpeechIsSuppressedWithReason() {
        // English audio recognized by the vi-VN recognizer: few Vietnamese letters, 50% overlap.
        let decision = policy.evaluate(start: 0, end: 2, text: "oh the mi ting is so long",
                                       partner: activity(0, 1, level: -20), me: activity(0, 2, level: -10))
        XCTAssertEqual(decision, .suppress(.lowVietnameseConfidence))
    }

    func testShortTextSkipsTheLanguageCheck() {
        let decision = policy.evaluate(start: 0, end: 2, text: "ok",
                                       partner: activity(0, 1, level: -20), me: activity(0, 2, level: -10))
        XCTAssertEqual(decision, .keep)
    }

    func testVietnameseWordRatio() throws {
        XCTAssertEqual(try XCTUnwrap(EchoSuppressionPolicy.vietnameseWordRatio("Đi họp lúc ba giờ", minimumWords: 3)), 0.8, accuracy: 1e-9)
        XCTAssertNil(EchoSuppressionPolicy.vietnameseWordRatio("xin chào", minimumWords: 3))
        XCTAssertEqual(EchoSuppressionPolicy.vietnameseWordRatio("the meeting is long", minimumWords: 3), 0)
    }

    func testRmsConvertsToDecibels() {
        XCTAssertEqual(AudioActivitySample(time: 0, rms: 0.1).level, -20, accuracy: 1e-9)
        XCTAssertTrue(AudioActivitySample(time: 0, rms: 0).level.isFinite)
    }

    func testThresholdsAreTraceable() {
        XCTAssertTrue(policy.traceDescription.contains("0.7"))
        XCTAssertTrue(policy.traceDescription.contains("6.0dB"))
    }
}
