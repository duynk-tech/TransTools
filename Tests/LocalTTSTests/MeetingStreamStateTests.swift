import XCTest
@testable import TransTools

/// data-model.md: MeetingStreamState transitions and MeetingStreamConfig validation.
final class MeetingStreamStateTests: XCTestCase {
    private let micIssue = MeetingStreamIssue(reason: .microphonePermission, action: .openPrivacySettings)
    private let quotaIssue = MeetingStreamIssue(reason: .quota, action: .switchToOnDevice)

    func testHappyPathStartListenPauseResumeStop() {
        var state = MeetingStreamState.off
        state = state.applying(.start); XCTAssertEqual(state, .preparing)
        state = state.applying(.ready); XCTAssertEqual(state, .listening)
        state = state.applying(.pause); XCTAssertEqual(state, .paused)
        state = state.applying(.resume); XCTAssertEqual(state, .listening)
        state = state.applying(.stop); XCTAssertEqual(state, .off)
    }

    func testPreparingFailureBlocksWithReasonAndAction() {
        let state = MeetingStreamState.preparing.applying(.fail(micIssue, recoverable: false))
        XCTAssertEqual(state, .blocked(micIssue))
        XCTAssertEqual(state.issue?.action, .openPrivacySettings)
        XCTAssertFalse(state.isCapturing)
    }

    func testRecoverableFailureDegradesAndRecovers() {
        let degraded = MeetingStreamState.listening.applying(.fail(quotaIssue, recoverable: true))
        XCTAssertEqual(degraded, .degraded(quotaIssue))
        XCTAssertTrue(degraded.isCapturing, "captions keep flowing while translation is degraded")
        XCTAssertEqual(degraded.applying(.recover), .listening)
    }

    func testUnrecoverableFailureWhileRunningBlocks() {
        XCTAssertEqual(MeetingStreamState.listening.applying(.fail(micIssue, recoverable: false)), .blocked(micIssue))
        XCTAssertEqual(MeetingStreamState.paused.applying(.fail(micIssue, recoverable: false)), .blocked(micIssue))
        XCTAssertEqual(MeetingStreamState.degraded(quotaIssue).applying(.fail(micIssue, recoverable: false)), .blocked(micIssue))
    }

    func testBlockedStreamCanRetryAndEveryStateStops() {
        XCTAssertEqual(MeetingStreamState.blocked(micIssue).applying(.start), .preparing)
        for state: MeetingStreamState in [.off, .preparing, .listening, .paused, .blocked(micIssue), .degraded(quotaIssue)] {
            XCTAssertEqual(state.applying(.stop), .off)
        }
    }

    func testInvalidTransitionsAreIgnored() {
        XCTAssertEqual(MeetingStreamState.off.applying(.ready), .off)
        XCTAssertEqual(MeetingStreamState.off.applying(.pause), .off)
        XCTAssertEqual(MeetingStreamState.preparing.applying(.resume), .preparing)
        XCTAssertEqual(MeetingStreamState.listening.applying(.start), .listening)
    }

    // MARK: MeetingStreamConfig

    func testDefaultsMatchDataModel() {
        let partner = MeetingStreamConfig.defaults(for: .partner)
        XCTAssertEqual(partner.audioSource, "system")
        XCTAssertEqual(partner.sourceLanguage, .english)
        XCTAssertEqual(partner.targetLanguage, .vietnamese)
        XCTAssertEqual(partner.provider, "apple")
        XCTAssertTrue(partner.enabled)
        let me = MeetingStreamConfig.defaults(for: .me)
        XCTAssertEqual(me.audioSource, MeetingStreamConfig.microphoneSource)
        XCTAssertEqual(me.sourceLanguage, .vietnamese)
        XCTAssertEqual(me.targetLanguage, .english)
        XCTAssertFalse(me.enabled)
        XCTAssertTrue(partner.validationErrors.isEmpty)
        XCTAssertTrue(me.validationErrors.isEmpty)
    }

    func testMeStreamOnlyAcceptsMicrophone() {
        var me = MeetingStreamConfig.defaults(for: .me)
        me.audioSource = "system"
        XCTAssertEqual(me.validationErrors, [.meRequiresMicrophone])
    }

    func testPartnerStreamNeverUsesMicrophone() {
        var partner = MeetingStreamConfig.defaults(for: .partner)
        partner.audioSource = MeetingStreamConfig.microphoneSource
        XCTAssertEqual(partner.validationErrors, [.partnerCannotUseMicrophone])
        partner.audioSource = "com.microsoft.teams2"
        XCTAssertTrue(partner.validationErrors.isEmpty, "an application source is allowed")
    }

    func testTargetLanguageMustDifferFromSource() {
        var partner = MeetingStreamConfig.defaults(for: .partner)
        partner.targetLanguage = .english
        XCTAssertEqual(partner.validationErrors, [.sameLanguage])
    }

    func testConfigPersistsPerRole() throws {
        let suite = "MeetingStreamStateTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(MeetingStreamConfig.load(.me, from: defaults), .defaults(for: .me))
        var me = MeetingStreamConfig.defaults(for: .me)
        me.enabled = true
        me.save(to: defaults)
        XCTAssertEqual(MeetingStreamConfig.load(.me, from: defaults), me)
        XCTAssertEqual(MeetingStreamConfig.load(.partner, from: defaults), .defaults(for: .partner))
    }

    // MARK: Translation failures (US1, FR-012, FR-013)

    func testTranslationFailuresMapToActionableIssues() {
        let key = MeetingStreamIssue.translationFailure(AIError.unauthorized("OpenAI"), provider: .openai)
        XCTAssertEqual(key.reason, .invalidKey)
        XCTAssertEqual(key.action, .openAISettings)
        XCTAssertEqual(MeetingStreamIssue.translationFailure(AIError.rateLimited("Gemini"), provider: .gemini).reason, .quota)
        let offline = MeetingStreamIssue.translationFailure(URLError(.notConnectedToInternet), provider: .gemini)
        XCTAssertEqual(offline.reason, .network)
        XCTAssertEqual(offline.action, .switchToOnDevice, "an online provider suggests on-device; it never switches itself")
        let pack = MeetingStreamIssue.translationFailure(NSError(domain: "AppleTranslation", code: 2), provider: .apple)
        XCTAssertEqual(pack.reason, .languagePackMissing)
        XCTAssertEqual(pack.action, .installLanguagePack)
        XCTAssertEqual(MeetingStreamIssue.translationFailure(NSError(domain: "X", code: 9), provider: .apple).reason, .translationFailed)
    }

    func testTranslationFailureDegradesThenRecovers() {
        let issue = MeetingStreamIssue.translationFailure(URLError(.timedOut), provider: .gemini)
        let degraded = MeetingStreamState.listening.applying(.fail(issue, recoverable: true))
        XCTAssertEqual(degraded, .degraded(issue))
        XCTAssertTrue(degraded.isCapturing, "original captions keep flowing while translation fails")
        XCTAssertFalse(issue.message.isEmpty)
        XCTAssertEqual(degraded.applying(.recover), .listening)
    }
}
