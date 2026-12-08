import XCTest
@testable import TransTools

/// Meeting read-aloud streams finished sentences as translations appear, never twice.
final class LiveSpeechPlannerTests: XCTestCase {
    func testFinishedLiveSentenceIsReadBeforeFinalizing() {
        var planner = LiveSpeechPlanner()
        let id = UUID()
        XCTAssertEqual(planner.sentencesToSpeak(id: id, source: "Can you share your screen?",
                                                translation: "Bạn chia sẻ màn hình được không?", final: false),
                       ["Bạn chia sẻ màn hình được không?"])
        // Finalizing the same text reads nothing again.
        XCTAssertEqual(planner.sentencesToSpeak(id: id, source: "Can you share your screen?",
                                                translation: "Bạn chia sẻ màn hình được không?", final: true), [])
    }

    func testLongCaptionIsReadSentenceBySentence() {
        var planner = LiveSpeechPlanner()
        let id = UUID()
        // The second sentence is still being spoken: only the first is read.
        XCTAssertEqual(planner.sentencesToSpeak(id: id, source: "We shipped the API. Next we need",
                                                translation: "Chúng tôi đã phát hành API. Tiếp theo chúng ta cần", final: false),
                       ["Chúng tôi đã phát hành API."])
        XCTAssertEqual(planner.sentencesToSpeak(id: id, source: "We shipped the API. Next we need tests.",
                                                translation: "Chúng tôi đã phát hành API. Tiếp theo chúng ta cần kiểm thử.", final: false),
                       ["Tiếp theo chúng ta cần kiểm thử."])
    }

    func testUnfinishedSpeechWaitsForFinalText() {
        var planner = LiveSpeechPlanner()
        let id = UUID()
        XCTAssertEqual(planner.sentencesToSpeak(id: id, source: "Let's ship the change after",
                                                translation: "Hãy phát hành thay đổi sau", final: false), [])
        XCTAssertEqual(planner.sentencesToSpeak(id: id, source: "Okay.", translation: "Được.", final: false), [],
                       "one word may still grow")
        XCTAssertEqual(planner.sentencesToSpeak(id: id, source: "Okay, so let's ship it",
                                                translation: "Được, vậy hãy phát hành nó", final: true),
                       ["Được, vậy hãy phát hành nó"])
    }

    func testSentenceSplitKeepsDecimalsAndEllipses() {
        XCTAssertEqual(LiveSpeechPlanner.sentences("Giá là 3.5 đô. Thật sao?! Ừ..."),
                       ["Giá là 3.5 đô.", "Thật sao?!", "Ừ..."])
    }

    func testCatchUpRateIsBounded() {
        XCTAssertEqual(TTSService.catchUpRate(backlog: 0), 1)
        XCTAssertEqual(TTSService.catchUpRate(backlog: 2), 1.16, accuracy: 0.0001)
        XCTAssertEqual(TTSService.catchUpRate(backlog: 9), 1.24, accuracy: 0.0001)
    }
}

/// The next sentence is generated during playback only on the same offline engine.
final class SentenceChainingTests: XCTestCase {
    func testOnlySameOfflineEngineChains() {
        XCTAssertTrue(TTSService.chainsNextSentence(current: .vieneu, next: .vieneu))
        XCTAssertTrue(TTSService.chainsNextSentence(current: .local, next: .local))
        XCTAssertFalse(TTSService.chainsNextSentence(current: .vieneu, next: .qwen))
        XCTAssertFalse(TTSService.chainsNextSentence(current: .edge, next: .edge))
        XCTAssertFalse(TTSService.chainsNextSentence(current: .system, next: .system))
    }
}
