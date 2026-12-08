import XCTest
@testable import TransTools
@testable import SharedCore

final class ConversationLocalSuggestionsTests: XCTestCase {
    func testAppleSuggestionsReturnThreeBilingualReplies() async throws {
        guard AppleOnDeviceModel.isAvailable else { throw XCTSkip("Apple Intelligence unavailable") }
        let suggestions = try await ConversationLocalSuggestions.generate(prompt: "Help an English learner at B1 level reply to a developer colleague asking: How is the API migration going? Return three short English replies, each with an accurate Vietnamese meaning.")
        XCTAssertEqual(suggestions.count, 3)
        XCTAssertTrue(suggestions.allSatisfy { !$0.text.isEmpty && !$0.vietnamese.isEmpty })
        XCTAssertEqual(Set(suggestions.map(\.text)).count, 3)
    }
}
