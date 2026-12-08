import Foundation
import XCTest
@testable import TransTools
@testable import SharedCore

final class AIRouterUnificationTests: XCTestCase {
    private var previousSession: URLSession!
    private var savedQuickChoice: AIModelRef?
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        previousSession = AI.urlSession
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAIURLProtocol.self]
        AI.urlSession = URLSession(configuration: config)
        MockAIURLProtocol.replies = []
        MockAIURLProtocol.requests = []
        MockAIURLProtocol.bodies = []

        savedQuickChoice = AIRouter.savedChoice(for: .quick)
        suiteName = "AIRouterUnificationTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        AIRouter.setChoice(savedQuickChoice, for: .quick)
        AI.urlSession = previousSession
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        super.tearDown()
    }

    func testMigrateLegacyChoicesUpgradesDeprecatedGeminiAndMapsCoPilot() throws {
        defaults.set("gemini", forKey: "AIProvider")
        defaults.set("gemini-1.5-flash", forKey: "AIModel_gemini")
        defaults.set("openai", forKey: "AICoPilotProvider")
        defaults.set("gpt-4.1-mini", forKey: "AICoPilotModel_openai")

        let keys = ["gemini": "gem-test-key", "openai": "oa-test-key"]
        let migrated = AIRouter.migrateLegacyChoices(in: defaults) { keys[$0] ?? "" }
        XCTAssertTrue(migrated)

        let expectedGeminiDefault = try XCTUnwrap(AIConnections.connection("gemini")?.defaultModel)
        XCTAssertEqual(defaults.string(forKey: "AIModel_gemini"), expectedGeminiDefault)

        let quickData = try XCTUnwrap(defaults.data(forKey: AIRouter.choiceKey(.quick)))
        let quickRef = try JSONDecoder().decode(AIModelRef.self, from: quickData)
        XCTAssertEqual(quickRef, AIModelRef(connectionID: "gemini", model: expectedGeminiDefault))

        let smartData = try XCTUnwrap(defaults.data(forKey: AIRouter.choiceKey(.smart)))
        let smartRef = try JSONDecoder().decode(AIModelRef.self, from: smartData)
        XCTAssertEqual(smartRef, AIModelRef(connectionID: "openai", model: "gpt-4.1-mini"))

        let agentData = try XCTUnwrap(defaults.data(forKey: AIRouter.choiceKey(.agent)))
        let agentRef = try JSONDecoder().decode(AIModelRef.self, from: agentData)
        XCTAssertEqual(agentRef, AIModelRef(connectionID: "openai", model: "gpt-4.1-mini"))

        // Second pass must be a no-op
        XCTAssertFalse(AIRouter.migrateLegacyChoices(in: defaults) { keys[$0] ?? "" })
    }

    func testTranslateWithRouterExecutesThroughUnifiedAIProtocol() async throws {
        let ollama = AIModelRef(connectionID: "ollama", model: "llama3.2")
        AIRouter.setChoice(ollama, for: .quick)
        XCTAssertTrue(AIRouter.activeDescription(for: .quick).contains("llama3.2"))

        let payload = #"{"choices":[{"delta":{"content":"Xin chào thế giới"},"finish_reason":"stop"}]}"#
        MockAIURLProtocol.replies = [
            .init(status: 200, body: "data: \(payload)\n\ndata: [DONE]\n\n")
        ]

        let translated = try await AITranslator.translateWithRouter(
            "Hello world",
            from: .english,
            to: .vietnamese,
            domain: .developer,
            task: .quick
        )
        XCTAssertEqual(translated, "Xin chào thế giới")
        XCTAssertEqual(MockAIURLProtocol.requests.count, 1)
    }
}
