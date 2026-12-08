import XCTest
@testable import TransTools

/// contracts/stream-pipeline.md: merged ordering, locking, echo filtering.
final class MeetingStreamCoordinatorTests: XCTestCase {
    private func caption(_ start: Double, _ role: MeetingStreamRole?, _ text: String = "x") -> Caption {
        Caption(id: UUID(), start: start, end: start + 1, original: text, streamRole: role)
    }

    // MARK: Locking (US1, FR-003)

    func testFinalizedCaptionLocksWhenItsTranslationIsShown() {
        var row = caption(0, .partner)
        row.state = .finalized
        MeetingStreamCoordinator.markTranslationShown(&row, isLive: false)
        XCTAssertEqual(row.state, .locked)
    }

    func testLiveCaptionDoesNotLock() {
        var row = caption(0, .partner)
        MeetingStreamCoordinator.markTranslationShown(&row, isLive: true)
        XCTAssertEqual(row.state, .partial)
        row.state = .finalized
        MeetingStreamCoordinator.markTranslationShown(&row, isLive: true)
        XCTAssertEqual(row.state, .finalized, "a row that is still live keeps receiving speech")
    }

    func testLockedCaptionRejectsSourceUpdates() {
        var row = caption(0, .partner, "We meet today.")
        row.state = .locked
        XCTAssertFalse(MeetingStreamCoordinator.acceptsSourceUpdate(row))
        XCTAssertFalse(MeetingStreamCoordinator.applySourceUpdate(&row, text: "We meet today. Also"))
        XCTAssertEqual(row.original, "We meet today.")
        XCTAssertEqual(row.sourceRevision, 0)
    }

    func testOpenCaptionAcceptsSourceUpdatesAndCountsRevisions() {
        var row = caption(0, .partner, "We meet")
        XCTAssertTrue(MeetingStreamCoordinator.applySourceUpdate(&row, text: "We meet today"))
        XCTAssertEqual(row.original, "We meet today")
        XCTAssertEqual(row.sourceRevision, 1)
        XCTAssertTrue(MeetingStreamCoordinator.applySourceUpdate(&row, text: "We meet today"))
        XCTAssertEqual(row.sourceRevision, 1, "identical text is not a revision")
    }

    func testStateOnlyMovesForward() {
        var row = caption(0, .partner)
        MeetingStreamCoordinator.advance(&row, to: .locked)
        MeetingStreamCoordinator.advance(&row, to: .finalized)
        MeetingStreamCoordinator.advance(&row, to: .partial)
        XCTAssertEqual(row.state, .locked)
    }

    // MARK: Ordering (US2, FR-009a)

    func testSingleStreamAlwaysAppends() {
        var rows: [Caption] = []
        for start in [0.0, 1, 1, 2.5] { MeetingStreamCoordinator.insert(caption(start, .partner), into: &rows) }
        XCTAssertEqual(rows.map(\.start), [0, 1, 1, 2.5])
    }

    func testTwoStreamsAreOrderedByStartWithPartnerFirstOnTies() {
        var rows: [Caption] = []
        let a = caption(0, .partner, "a"), b = caption(3, .partner, "b")
        let c = caption(1.5, .me, "c"), d = caption(3, .me, "d"), e = caption(3, .partner, "e")
        for row in [a, b, c, d, e] { MeetingStreamCoordinator.insert(row, into: &rows) }
        XCTAssertEqual(rows.map(\.original), ["a", "c", "b", "e", "d"])
        XCTAssertEqual(rows.map(\.streamRole), [.partner, .me, .partner, .partner, .me])
    }

    func testLegacyRowsWithoutRoleSortWithPartner() {
        var rows = [caption(0, nil, "old")]
        MeetingStreamCoordinator.insert(caption(0, .me, "me"), into: &rows)
        XCTAssertEqual(rows.map(\.original), ["old", "me"])
    }

    func testEachCaptionKeepsItsRoleAfterMerging() {
        var rows: [Caption] = []
        for (start, role) in [(0.0, MeetingStreamRole.me), (0.5, .partner), (0.2, .me), (0.2, .partner)] {
            MeetingStreamCoordinator.insert(caption(start, role, "\(role.rawValue)@\(start)"), into: &rows)
        }
        XCTAssertEqual(rows.map(\.original), ["me@0.0", "partner@0.2", "me@0.2", "partner@0.5"])
        XCTAssertTrue(rows.allSatisfy { $0.original.hasPrefix($0.streamRole!.rawValue) })
    }

    // MARK: Two streams (US2, FR-008)

    func testRolesForSource() {
        XCTAssertEqual(MeetingStreamCoordinator.roles(source: "system", meEnabled: false), [.partner])
        XCTAssertEqual(MeetingStreamCoordinator.roles(source: "system", meEnabled: true), [.partner, .me])
        XCTAssertEqual(MeetingStreamCoordinator.roles(source: "com.zoom.us", meEnabled: true), [.partner, .me])
        XCTAssertEqual(MeetingStreamCoordinator.roles(source: "microphone", meEnabled: true), [.me],
                       "a microphone-only meeting is already the user's stream")
    }

    func testBlockedMicStreamDoesNotStopPartner() {
        let micDenied = MeetingStreamIssue(reason: .microphonePermission, action: .openPrivacySettings)
        let states: [MeetingStreamRole: MeetingStreamState] = [
            .partner: .listening,
            .me: MeetingStreamState.preparing.applying(.fail(micDenied, recoverable: false))
        ]
        XCTAssertEqual(states[.me], .blocked(micDenied))
        XCTAssertEqual(MeetingStreamCoordinator.runningRoles(states), [.partner])
        let degraded = states.merging([.partner: .degraded(micDenied)]) { $1 }
        XCTAssertEqual(MeetingStreamCoordinator.runningRoles(degraded), [.partner], "degraded still captures")
    }

    func testTwoStreamsShareAtMostFourTranslations() {
        XCTAssertEqual(MeetingStreamCoordinator.maxConcurrentTranslations(streamCount: 1), 3)
        XCTAssertEqual(MeetingStreamCoordinator.maxConcurrentTranslations(streamCount: 2) * 2, 4)
    }

    // MARK: Echo (US2, FR-009b)

    func testEchoSuspectedCaptionsAreHiddenFromLiveList() {
        var echo = caption(1, .me, "echo")
        echo.echoSuspected = true
        let rows = [caption(0, .partner, "a"), echo, caption(2, .me, "b")]
        XCTAssertEqual(MeetingStreamCoordinator.liveCaptions(rows).map(\.original), ["a", "b"])
    }
}
