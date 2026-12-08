import XCTest
@testable import TransTools
@testable import SharedCore

final class Wave2LiveTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TT_LIVE_AI"] == "1", "Set TT_LIVE_AI=1 to run live speech and AI tests")
    }

    func testOnDeviceModelAnswersFromNotebookContext() async throws {
        try XCTSkipUnless(AppleOnDeviceModel.isAvailable, AppleOnDeviceModel.unavailableReason ?? "unavailable")
        let session = MeetingSession(title: "Họp sprint", durationSeconds: 600, audioSource: "Micro",
                                     captions: [CaptionRecord(id: UUID(), start: 65, end: 70, original: "The Q4 budget is 200 million", vietnamese: "Ngân sách quý 4 là 200 triệu")])
        let context = NotebookToolContext()
        context.update(sessions: [session], minutes: [:], scopeStart: nil)
        let found = context.freeContext(question: "Ngân sách quý 4 là bao nhiêu?", limit: 3_200)
        let store = await NotebookAssistantStore()
        let system = await store.systemPrompt()
        let answer = try await AI.generateText(AIRequest(model: AIModelRef(connectionID: AIConnections.appleID, model: "on-device"), system: system,
                                                         messages: [.user("Dữ liệu từ Sổ tay:\n\(found)\n\nCâu hỏi: Ngân sách quý 4 là bao nhiêu?")], maxTokens: 300))
        print("Apple notebook answer:", answer)
        XCTAssertTrue(answer.contains("200"))
    }
}
