import XCTest
@testable import TransTools
@testable import SharedCore

final class ConversationStreamingTests: XCTestCase {
    func testSplitHidesPartialMarkerAndExtractsFeedback() {
        XCTAssertEqual(PracticeStreamFormat.split("Hello there! How are").reply, "Hello there! How are")
        XCTAssertEqual(PracticeStreamFormat.split("Nice to meet you.\n##").reply, "Nice to meet you.")
        XCTAssertEqual(PracticeStreamFormat.split("Nice to meet you.\n###FEED").reply, "Nice to meet you.")
        XCTAssertNil(PracticeStreamFormat.split("Nice to meet you.\n###FEED").feedback)
        let done = PracticeStreamFormat.split("Great job! What do you do?\n###FEEDBACK\nDùng \"I am\" thay vì \"I is\".")
        XCTAssertEqual(done.reply, "Great job! What do you do?")
        XCTAssertEqual(done.feedback, "Dùng \"I am\" thay vì \"I is\".")
        XCTAssertEqual(PracticeStreamFormat.split("Hi! Ready to start?\n###FEEDBACK\n").feedback, "")
        // A lone '#' inside the reply is not a marker.
        XCTAssertEqual(PracticeStreamFormat.split("Room #4 is free").reply, "Room #4 is free")
    }

    func testSentenceChunkerSpeaksCompleteSentencesEarly() {
        var consumed = 0
        var spoken: [String] = []
        for partial in ["Hello", "Hello there, nice to", "Hello there, nice to meet you. What", "Hello there, nice to meet you. What brings you here today? I"] {
            let chunk = SentenceChunker.take(partial, consumed: consumed, final: false)
            spoken += chunk.sentences
            consumed = chunk.consumed
        }
        XCTAssertEqual(spoken, ["Hello there, nice to meet you.", "What brings you here today?"])
        let rest = SentenceChunker.take("Hello there, nice to meet you. What brings you here today? I like tea", consumed: consumed, final: true)
        XCTAssertEqual(rest.sentences, ["I like tea"])
    }

    func testSentenceChunkerJoinsVeryShortSentences() {
        // "Oh. Okay!" is under the minimum length, so it is spoken together with the next sentence.
        let chunk = SentenceChunker.take("Oh. Okay! That sounds wonderful to me. And", consumed: 0, final: false)
        XCTAssertEqual(chunk.sentences, ["Oh. Okay! That sounds wonderful to me."])
    }

    func testBargeInNeedsSustainedVoiceWhileArmed() {
        let detector = BargeInDetector()
        let start = Date()
        XCTAssertFalse(detector.feed(rms: 0.5, duration: 1, at: start), "disarmed detector never fires")
        detector.arm(true)
        XCTAssertFalse(detector.feed(rms: 0.01, duration: 0.5, at: start), "silence")
        XCTAssertFalse(detector.feed(rms: 0.1, duration: 0.2, at: start))
        // A long gap resets the count: a cough then silence is not barge-in.
        XCTAssertFalse(detector.feed(rms: 0.1, duration: 0.2, at: start.addingTimeInterval(2)))
        XCTAssertTrue(detector.feed(rms: 0.1, duration: 0.2, at: start.addingTimeInterval(2.1)))
        XCTAssertFalse(detector.isArmed, "fires once, then disarms")
    }

    // MARK: Live format compliance (TT_LIVE_AI=1)

    private func streamPractice(_ ref: AIModelRef) async throws -> (deltas: Int, reply: String, feedback: String?) {
        let prompt = AITranslator.practiceStreamPrompt(history: "Bạn: I is a teacher and I like coffee.", language: "English", level: "A2",
                                                       goal: "Everyday conversation", topicContext: "Coffee shop chat", opening: false, learnerName: "")
        var raw = ""
        var deltas = 0
        for try await delta in AI.streamText(AIRequest(model: ref, messages: [.user(prompt)], maxTokens: 400)) {
            raw += delta
            deltas += 1
        }
        let split = PracticeStreamFormat.split(raw)
        print("[\(ref.connectionID)] \(deltas) deltas\nreply: \(split.reply)\nfeedback: \(split.feedback ?? "nil")")
        return (deltas, split.reply, split.feedback)
    }

    func testLivePracticeFormatGemini() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TT_LIVE_AI"] == "1", "Set TT_LIVE_AI=1")
        let connection = try XCTUnwrap(AIConnections.connection("gemini"))
        try XCTSkipUnless(connection.isConfigured, "no Gemini key")
        let result = try await streamPractice(AIModelRef(connectionID: "gemini", model: AIConnections.model(for: connection)))
        XCTAssertFalse(result.reply.isEmpty)
        XCTAssertFalse(result.reply.contains("{"), "no JSON")
        XCTAssertNotNil(result.feedback, "marker present")
    }

    func testLivePracticeFormatAppleOnDevice() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TT_LIVE_AI"] == "1", "Set TT_LIVE_AI=1")
        try XCTSkipUnless(AppleOnDeviceModel.isAvailable, "Apple Intelligence unavailable")
        let result = try await streamPractice(AIModelRef(connectionID: AIConnections.appleID, model: "on-device"))
        XCTAssertFalse(result.reply.isEmpty)
        XCTAssertFalse(result.reply.contains("###"))
    }
}
