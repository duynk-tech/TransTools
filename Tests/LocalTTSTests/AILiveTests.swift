import XCTest
@testable import TransTools
@testable import SharedCore

/// Calls real providers with the keys saved on this Mac. Skipped unless TT_LIVE_AI=1,
/// so normal test runs never spend quota or need a network.
final class AILiveTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TT_LIVE_AI"] == "1", "Set TT_LIVE_AI=1 to call real providers")
    }

    private func liveRef(_ id: String) throws -> AIModelRef {
        let connection = try XCTUnwrap(AIConnections.connection(id))
        try XCTSkipUnless(connection.isConfigured, "\(connection.name) is not configured on this Mac")
        return AIModelRef(connectionID: id, model: AIConnections.model(for: connection))
    }

    func testAppleOnDeviceStreams() async throws {
        try XCTSkipUnless(AppleOnDeviceModel.isAvailable, AppleOnDeviceModel.unavailableReason ?? "unavailable")
        var deltas = 0
        var text = ""
        for try await delta in AI.streamText(AIRequest(model: AIModelRef(connectionID: AIConnections.appleID, model: "on-device"),
                                                       messages: [.user("Viết một câu ngắn chào buổi sáng bằng tiếng Việt.")], maxTokens: 80)) {
            deltas += 1
            text += delta
        }
        print("Apple on-device (\(deltas) deltas):", text)
        XCTAssertFalse(text.isEmpty)
    }

    func testGeminiStreamsAndCallsTools() async throws {
        let ref = try liveRef("gemini")
        let text = try await AI.generateText(AIRequest(model: ref, messages: [.user("Reply with exactly: OK")], maxTokens: 64))
        print("Gemini:", text)
        XCTAssertTrue(text.uppercased().contains("OK"))

        let weather = AITool(name: "get_time", description: "Trả về giờ hiện tại ở một thành phố",
                             parameters: #"{"type":"object","properties":{"city":{"type":"string"}},"required":["city"]}"#) { args in
            "10:30 sáng tại \(AIAdapters.argumentsObject(args)["city"] as? String ?? "?")"
        }
        var used: [String] = []
        var answer = ""
        for try await event in AIAgent(model: ref, system: "Dùng công cụ khi cần.", tools: [weather]).run([.user("Bây giờ ở Hà Nội mấy giờ?")]) {
            if case .toolFinished(let call, _) = event { used.append(call.name) }
            if case .textDelta(let delta) = event { answer += delta }
        }
        print("Gemini agent:", used, answer)
        XCTAssertEqual(used, ["get_time"])
        XCTAssertTrue(answer.contains("10:30") || answer.contains("10 giờ 30"))
    }

    struct Facts: Decodable { var city: String; var country: String }

    func testGeminiGeneratesObject() async throws {
        let ref = try liveRef("gemini")
        let facts = try await AI.generateObject(Facts.self, AIRequest(model: ref, messages: [.user("Thủ đô của Nhật Bản? Trả về city và country (tiếng Anh).")]),
                                                schema: #"{"type":"object","properties":{"city":{"type":"string"},"country":{"type":"string"}},"required":["city","country"]}"#)
        XCTAssertEqual(facts.city.lowercased(), "tokyo")
    }
}
