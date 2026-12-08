import XCTest
@testable import TransTools

/// contracts/session-record.md: new fields are optional, old notebooks decode unchanged.
final class MeetingRecordCompatibilityTests: XCTestCase {
    private let legacySessionJSON = """
    {"id":"6F1D2C3B-0A9E-4B8C-9D7E-1F2A3B4C5D6E","title":"Họp tuần","createdAt":720000000,
     "durationSeconds":42,"audioSource":"System","notes":"",
     "captions":[{"id":"11111111-2222-3333-4444-555555555555","start":0,"end":2.5,
                  "original":"Hello team","vietnamese":"Chào cả nhóm","sourceLanguage":"en",
                  "targetLanguage":"vi","translationProvider":"apple"}]}
    """

    func testLegacySessionDecodesWithoutNewFields() throws {
        let session = try JSONDecoder().decode(MeetingSession.self, from: Data(legacySessionJSON.utf8))
        XCTAssertNil(session.streams)
        XCTAssertEqual(session.audioSource, "System")
        let row = try XCTUnwrap(session.captions.first)
        XCTAssertNil(row.streamRole)
        XCTAssertNil(row.latency)
        XCTAssertFalse(row.isEchoSuspected)
        XCTAssertEqual(row.vietnamese, "Chào cả nhóm")
    }

    func testTwoStreamRecordRoundTrips() throws {
        let latency = CaptionLatency(speechStartAt: 12.4, firstPartialShownAt: 12.9, speechEndAt: 15.9,
                                     finalizedAt: 16.1, translationShownAt: 16.6)
        let partner = CaptionRecord(id: UUID(), start: 12.4, end: 15.9, original: "Can we move it?",
            vietnamese: "Dời được không?", sourceLanguage: "en", targetLanguage: "vi",
            translationProvider: "apple", streamRole: .partner, echoSuspected: false, latency: latency)
        let me = CaptionRecord(id: UUID(), start: 16.0, end: 18.0, original: "Được, thứ Sáu nhé",
            vietnamese: "Sure, Friday then", sourceLanguage: "vi", targetLanguage: "en",
            streamRole: .me, echoSuspected: true)
        let session = MeetingSession(title: "Hai luồng", durationSeconds: 20, audioSource: "system",
            captions: [partner, me], streams: [.defaults(for: .partner), .defaults(for: .me)])
        let decoded = try JSONDecoder().decode(MeetingSession.self, from: JSONEncoder().encode(session))
        XCTAssertEqual(decoded, session)
        XCTAssertEqual(decoded.captions[1].streamRole, .me)
        XCTAssertTrue(decoded.captions[1].isEchoSuspected)
        XCTAssertEqual(try XCTUnwrap(decoded.captions[0].latency?.translationDelay), 0.7, accuracy: 0.0001)
    }

    func testNewFieldsAreOmittedWhenAbsent() throws {
        let row = CaptionRecord(id: UUID(), start: 0, end: 1, original: "Hi", vietnamese: "Chào")
        let json = String(decoding: try JSONEncoder().encode(row), as: UTF8.self)
        XCTAssertFalse(json.contains("streamRole"))
        XCTAssertFalse(json.contains("echoSuspected"))
        XCTAssertFalse(json.contains("latency"))
    }

    func testCaptionRecordCarriesStreamFields() {
        var caption = Caption(id: UUID(), start: 1, end: 2, original: "Xin chào")
        caption.streamRole = .me
        caption.echoSuspected = true
        caption.latency = CaptionLatency(speechStartAt: 1, firstPartialShownAt: 1.2, speechEndAt: 2, finalizedAt: 2.1)
        let record = caption.record
        XCTAssertEqual(record.streamRole, .me)
        XCTAssertEqual(record.echoSuspected, true)
        XCTAssertEqual(record.latency, caption.latency)
    }
}
