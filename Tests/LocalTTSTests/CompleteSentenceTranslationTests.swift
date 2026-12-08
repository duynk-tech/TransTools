import XCTest
@testable import TransTools

/// A finished sentence is translated without waiting for finalization; unfinished speech only
/// with "dịch sớm" on (FR-006); the "Tôi" stream keeps its echo check (FR-009b).
final class CompleteSentenceTranslationTests: XCTestCase {
    private func early(_ text: String, _ role: MeetingStreamRole = .partner, on: Bool = false) -> Bool {
        MeetingStreamPipeline.translatesBeforeFinalizing(text, role: role, earlyTranslation: on)
    }

    func testFinishedSentenceIsTranslatedBeforeFinalizing() {
        XCTAssertTrue(early("Let's ship the API change after the review."))
        XCTAssertTrue(early("Can you share your screen?"))
        XCTAssertTrue(early("Chúng ta deploy lên staging nhé!"))
    }

    func testUnfinishedSpeechWaitsUnlessEarlyTranslationIsOn() {
        XCTAssertFalse(early("Let's ship the API change after"))
        XCTAssertFalse(early("Okay."), "one word is too little to translate on its own")
        XCTAssertTrue(early("Let's ship the API change after", on: true))
    }

    func testMicrophoneStreamWaitsForItsEchoCheck() {
        XCTAssertFalse(early("Let's ship the API change after the review.", .me))
        XCTAssertTrue(early("Let's ship the API change after", .me, on: true))
    }
}
