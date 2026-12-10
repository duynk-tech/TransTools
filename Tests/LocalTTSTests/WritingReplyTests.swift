import XCTest
@testable import TransTools

final class WritingReplyTests: XCTestCase {
    func testPromptCarriesMessageIntentToneAndLanguageAsData() {
        let prompt = WritingReply.prompt(message: "Can you send the report by Friday?",
                                         intent: "đồng ý, gửi trước 5 giờ chiều", tone: .formal, language: .english)
        XCTAssertTrue(prompt.contains("Language of the reply: \(AppLanguage.english.displayName)"))
        XCTAssertTrue(prompt.contains(ReplyTone.formal.instruction))
        XCTAssertTrue(prompt.contains("Can you send the report by Friday?"))
        XCTAssertTrue(prompt.contains("gửi trước 5 giờ chiều"))
    }

    func testEmptyIntentAsksForAShortAcknowledgement() {
        let prompt = WritingReply.prompt(message: "Thanks!", intent: "  ", tone: .brief, language: .english)
        XCTAssertTrue(prompt.contains("acknowledges the message"))
    }

    func testParsesReplyAndMeaningAroundChatter() {
        let raw = "Here you go:\n```json\n{\"reply\":\"Sure, I'll send it by 5 pm.\",\"meaning\":\"Được, tôi sẽ gửi trước 5 giờ.\"}\n```"
        XCTAssertEqual(WritingReply.parse(raw), WritingReplyDraft(text: "Sure, I'll send it by 5 pm.", meaning: "Được, tôi sẽ gửi trước 5 giờ."))
        XCTAssertEqual(WritingReply.parse("{\"reply\":\"OK\"}")?.meaning, "")
        XCTAssertNil(WritingReply.parse("{\"reply\":\"  \"}"))
        XCTAssertNil(WritingReply.parse("no json"))
    }
}
