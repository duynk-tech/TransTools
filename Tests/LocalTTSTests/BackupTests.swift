import XCTest
@testable import TransTools
@testable import SharedCore

final class BackupTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("BackupTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func summary() -> BackupSummary {
        BackupSummary(createdAt: Date(timeIntervalSince1970: 1_800_000_000), machine: "Mac thử", appVersion: "1.5", notes: 3,
                      meetings: 2, screenshots: 1, includesScreenshots: true, includesVideoProjects: false, payloadBytes: 10)
    }

    func testEncryptionRoundTripAndWrongPassword() throws {
        let payload = Data("dữ liệu riêng tư".utf8)
        let sealed = try BackupCrypto.seal(payload, summary: summary(), password: "mat-khau-dai")
        XCTAssertNil(sealed.range(of: payload), "the payload is not stored in the clear")
        XCTAssertEqual(try BackupCrypto.summary(of: sealed).notes, 3, "the summary is readable without the password")
        XCTAssertEqual(try BackupCrypto.open(sealed, password: "mat-khau-dai").payload, payload)
        XCTAssertThrowsError(try BackupCrypto.open(sealed, password: "sai-mat-khau")) { error in
            XCTAssertEqual(error as? BackupCryptoError, .wrongPassword)
        }
        XCTAssertThrowsError(try BackupCrypto.summary(of: Data("không phải bản sao lưu".utf8)))
    }

    func testSummaryIsReadFromTheFileHeaderOnly() throws {
        let sealed = try BackupCrypto.seal(Data(count: 200_000), summary: summary(), password: "mat-khau-dai")
        let file = root.appendingPathComponent("latest.transtools-backup")
        try sealed.write(to: file)
        XCTAssertEqual(BackupService.readSummary(file)?.machine, "Mac thử")
    }

    func testPayloadRestoresDataAndPreferencesButNeverAPIKeys() throws {
        let source = root.appendingPathComponent("source", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: source.appendingPathComponent("Notes/history"), withIntermediateDirectories: true)
        try Data("[{\"title\":\"A\",\"content\":\"nội dung\"}]".utf8).write(to: source.appendingPathComponent("Notes/notes.json"))
        try Data("[{\"id\":1},{\"id\":2}]".utf8).write(to: source.appendingPathComponent("meeting_sessions.json"))
        try fm.createDirectory(at: source.appendingPathComponent("Screenshots/abc"), withIntermediateDirectories: true)
        try Data("bí mật".utf8).write(to: source.appendingPathComponent("credentials.enc"))

        let (zip, summary) = try BackupEngine(dataRoot: source).makePayload(
            options: .init(includeScreenshots: false), defaults: ["TransTools_X": 42, "Bad": NSObject()], machine: "Mac", appVersion: "1")
        XCTAssertEqual(summary.notes, 1)
        XCTAssertEqual(summary.meetings, 2)
        XCTAssertFalse(summary.includesScreenshots)

        // Restoring into a Mac that already has screenshots keeps them (they were not in the backup).
        let target = root.appendingPathComponent("target", isDirectory: true)
        try fm.createDirectory(at: target.appendingPathComponent("Screenshots/keep"), withIntermediateDirectories: true)
        try Data("cũ".utf8).write(to: target.appendingPathComponent("meeting_sessions.json"))
        let defaults = try BackupEngine(dataRoot: target).restore(zip: zip)

        XCTAssertEqual(defaults["TransTools_X"] as? Int, 42)
        XCTAssertNil(defaults["Bad"], "non-plist values are dropped instead of failing the backup")
        XCTAssertTrue(try String(contentsOf: target.appendingPathComponent("Notes/notes.json"), encoding: .utf8).contains("nội dung"))
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("meeting_sessions.json"), encoding: .utf8), "[{\"id\":1},{\"id\":2}]")
        XCTAssertTrue(fm.fileExists(atPath: target.appendingPathComponent("Screenshots/keep").path))
        XCTAssertFalse(fm.fileExists(atPath: target.appendingPathComponent("credentials.enc").path), "API keys never travel")
    }

    func testRotationKeepsSevenDaysFourWeeksAndRecentSafetyCopies() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let days = (0..<10).map { BackupEngine.dailyName(now.addingTimeInterval(-Double($0) * 86_400)) }
        let weeks = (0..<6).map { BackupEngine.weeklyName(now.addingTimeInterval(-Double($0) * 7 * 86_400)) }
        let safety = ["pre-restore-\(BackupEngine.stamp(now.addingTimeInterval(-40 * 86_400), "yyyy-MM-dd-HHmm")).transtools-backup",
                      "pre-restore-\(BackupEngine.stamp(now, "yyyy-MM-dd-HHmm")).transtools-backup"]
        let expired = Set(BackupEngine.expired(days + weeks + safety + [BackupEngine.latestName], now: now))
        XCTAssertEqual(expired.filter { $0.hasPrefix("daily-") }.count, 3)
        XCTAssertEqual(expired.filter { $0.hasPrefix("weekly-") }.count, 2)
        XCTAssertTrue(expired.contains(safety[0]))
        XCTAssertFalse(expired.contains(safety[1]))
        XCTAssertFalse(expired.contains(BackupEngine.latestName))
        XCTAssertFalse(expired.contains(days[0]), "the newest daily copy stays")
    }
}
