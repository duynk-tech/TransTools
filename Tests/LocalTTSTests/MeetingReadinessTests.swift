import XCTest
@testable import TransTools

/// contracts/meeting-ui.md §1: pre-start readiness per stream.
final class MeetingReadinessTests: XCTestCase {
    private func facts(screen: Bool = true, mic: Bool = true, speech: Bool = true,
                       onDevice: Set<String> = ["en-US", "vi-VN"], missing: Set<String> = []) -> MeetingReadinessFacts {
        MeetingReadinessFacts(screenCaptureAllowed: screen, microphoneAllowed: mic, speechAllowed: speech,
                              onDeviceLocales: onDevice, missingPacks: missing)
    }

    private func items(source: String = "system", me: Bool = true, apple: Bool = true,
                       _ facts: MeetingReadinessFacts) -> [MeetingReadinessItem] {
        MeetingReadiness.items(partnerSource: source, meEnabled: me, source: .english, target: .vietnamese,
                               usesAppleTranslation: apple, facts: facts)
    }

    func testAllReadyHasNoItems() {
        XCTAssertEqual(items(facts()), [])
    }

    func testMissingMicBlocksOnlyTheMeStream() {
        let result = items(facts(mic: false))
        XCTAssertEqual(result.map(\.role), [.me])
        XCTAssertEqual(result.first?.severity, .blocking)
        XCTAssertEqual(result.first?.action, .openPrivacySettings)
    }

    func testMissingScreenCaptureBlocksThePartnerStream() {
        let result = items(me: false, facts(screen: false))
        XCTAssertEqual(result.map(\.reason), [.screenCapturePermission])
        XCTAssertEqual(result.first?.role, .partner)
    }

    func testMicrophoneOnlyMeetingNeedsNoScreenCapture() {
        let result = items(source: "microphone", facts(screen: false))
        XCTAssertEqual(result, [])
    }

    func testOnlineRecognitionIsANoticeForTheRightLanguage() {
        let result = items(facts(onDevice: ["en-US"]))
        XCTAssertEqual(result.map(\.role), [.me], "the Tôi stream speaks Vietnamese")
        XCTAssertEqual(result.first?.severity, .notice)
        XCTAssertTrue(result.first?.text.contains("Tiếng Việt") ?? false || result.first?.text.contains("Việt") ?? false)
    }

    func testMissingReversePackOffersInstall() {
        let result = items(facts(missing: [MeetingReadinessFacts.packKey(.vietnamese, .english)]))
        XCTAssertEqual(result.map(\.reason), [.languagePackMissing])
        XCTAssertEqual(result.first?.role, .me)
        XCTAssertEqual(result.first?.action, .installLanguagePack)
        XCTAssertEqual(items(apple: false, facts(missing: [MeetingReadinessFacts.packKey(.vietnamese, .english)])), [],
                       "packs matter only for Apple translation")
    }

    func testIssueMessagesNameTheStream() {
        let issue = MeetingStreamIssue(reason: .microphonePermission, action: .openPrivacySettings)
        XCTAssertTrue(issue.formatted(role: .me).hasPrefix("Tôi · "))
        XCTAssertEqual(issue.action?.title, "Mở Cài đặt hệ thống")
    }
}
