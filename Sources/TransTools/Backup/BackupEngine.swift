import CryptoKit
import Foundation

/// Builds and restores backup payloads from a data folder. It holds no app state and takes
/// every location as a parameter, so tests run it on throwaway folders.
struct BackupEngine {
    struct Options: Equatable {
        var includeScreenshots = true
        var includeVideoProjects = false
    }

    /// `Application Support/TransTools` (or a test folder).
    let dataRoot: URL

    /// Items copied from `dataRoot`. API keys (`credentials.enc`) are never included: they are
    /// tied to this Mac's hardware and the user re-enters them on a new Mac.
    static func items(for options: Options) -> [String] {
        var items = ["Notes", "Activity", "Reels", "Presets.json", "meeting_sessions.json", "meeting_sessions.json.backup", "meeting-in-progress.json"]
        if options.includeScreenshots { items.append("Screenshots") }
        if options.includeVideoProjects { items.append("DemoProjects") }
        return items
    }

    /// A zip of the chosen data plus the app's preferences, and its summary.
    func makePayload(options: Options, defaults: [String: Any], machine: String, appVersion: String) throws -> (zip: Data, summary: BackupSummary) {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("TransToolsBackup-\(UUID().uuidString)", isDirectory: true)
        let dataFolder = staging.appendingPathComponent("TransTools", isDirectory: true)
        try fm.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        for name in Self.items(for: options) {
            let source = dataRoot.appendingPathComponent(name)
            guard fm.fileExists(atPath: source.path) else { continue }
            try fm.copyItem(at: source, to: dataFolder.appendingPathComponent(name))
        }
        let plist = try PropertyListSerialization.data(fromPropertyList: Self.storable(defaults), format: .binary, options: 0)
        try plist.write(to: staging.appendingPathComponent("defaults.plist"))
        try JSONEncoder.notes.encode(options.includeScreenshots).write(to: staging.appendingPathComponent("screenshots-included.json"))

        let zipURL = fm.temporaryDirectory.appendingPathComponent("TransToolsBackup-\(UUID().uuidString).zip")
        defer { try? fm.removeItem(at: zipURL) }
        try Self.run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", staging.path, zipURL.path])
        let zip = try Data(contentsOf: zipURL)

        let summary = BackupSummary(
            createdAt: Date(), machine: machine, appVersion: appVersion,
            notes: Self.count(jsonArrayAt: dataRoot.appendingPathComponent("Notes/notes.json")),
            meetings: Self.count(jsonArrayAt: dataRoot.appendingPathComponent("meeting_sessions.json")),
            screenshots: options.includeScreenshots ? Self.count(foldersIn: dataRoot.appendingPathComponent("Screenshots")) : 0,
            includesScreenshots: options.includeScreenshots, includesVideoProjects: options.includeVideoProjects,
            payloadBytes: zip.count)
        return (zip, summary)
    }

    /// Replaces the data the backup contains and returns its preferences. Folders the backup
    /// does not include (screenshots or video projects left out) are left untouched.
    func restore(zip: Data) throws -> [String: Any] {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("TransToolsRestore-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let zipURL = work.appendingPathComponent("payload.zip")
        try zip.write(to: zipURL)
        let unpacked = work.appendingPathComponent("unpacked", isDirectory: true)
        try Self.run("/usr/bin/ditto", ["-x", "-k", zipURL.path, unpacked.path])

        // ditto keeps the staging folder's name as the archive root.
        let root = (try? fm.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil))?
            .first { fm.fileExists(atPath: $0.appendingPathComponent("defaults.plist").path) } ?? unpacked
        let data = root.appendingPathComponent("TransTools", isDirectory: true)
        try fm.createDirectory(at: dataRoot, withIntermediateDirectories: true)
        for item in (try? fm.contentsOfDirectory(at: data, includingPropertiesForKeys: nil)) ?? [] {
            let target = dataRoot.appendingPathComponent(item.lastPathComponent)
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try fm.moveItem(at: item, to: target)
        }
        let plist = try Data(contentsOf: root.appendingPathComponent("defaults.plist"))
        return (try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]) ?? [:]
    }

    // MARK: Rotation

    /// File names to keep: "latest", one per day for 7 days, one per week for 4 weeks,
    /// plus "pre-restore" copies (kept 30 days).
    static func dailyName(_ date: Date) -> String { "daily-\(stamp(date, "yyyy-MM-dd")).transtools-backup" }
    static func weeklyName(_ date: Date) -> String {
        let calendar = Calendar(identifier: .iso8601)
        let week = calendar.component(.weekOfYear, from: date), year = calendar.component(.yearForWeekOfYear, from: date)
        return String(format: "weekly-%04d-W%02d.transtools-backup", year, week)
    }
    static let latestName = "latest.transtools-backup"

    /// Backups to delete from a folder's file names.
    static func expired(_ names: [String], now: Date = Date()) -> [String] {
        let daily = names.filter { $0.hasPrefix("daily-") }.sorted(by: >)
        let weekly = names.filter { $0.hasPrefix("weekly-") }.sorted(by: >)
        var drop = Array(daily.dropFirst(7)) + Array(weekly.dropFirst(4))
        let cutoff = stamp(now.addingTimeInterval(-30 * 86_400), "yyyy-MM-dd")
        drop += names.filter { $0.hasPrefix("pre-restore-") && String($0.dropFirst("pre-restore-".count).prefix(10)) < cutoff }
        return drop
    }

    static func stamp(_ date: Date, _ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    /// Latest modification under the backed-up items, to skip backups when nothing changed.
    func fingerprint(options: Options, defaults: [String: Any]) -> String {
        let fm = FileManager.default
        var newest = Date.distantPast
        var count = 0
        for name in Self.items(for: options) {
            let url = dataRoot.appendingPathComponent(name)
            let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.contentModificationDateKey])
            var urls = [url]
            while let next = enumerator?.nextObject() as? URL { urls.append(next) }
            for file in urls {
                if let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                    newest = max(newest, date)
                    count += 1
                }
            }
        }
        // XML plists serialise keys in order, so equal preferences give equal digests.
        let prefsData = (try? PropertyListSerialization.data(fromPropertyList: Self.storable(defaults), format: .xml, options: 0)) ?? Data()
        let prefs = SHA256.hash(data: prefsData).map { String(format: "%02x", $0) }.joined()
        return "\(newest.timeIntervalSince1970)-\(count)-\(prefs)"
    }

    // MARK: Helpers

    /// Only property-list values survive a round trip; anything else is dropped.
    static func storable(_ defaults: [String: Any]) -> [String: Any] {
        defaults.filter { PropertyListSerialization.propertyList($0.value, isValidFor: .binary) }
    }

    static func count(jsonArrayAt url: URL) -> Int {
        guard let data = try? Data(contentsOf: url), let array = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return 0 }
        return array.count
    }

    static func count(foldersIn url: URL) -> Int {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }.count
    }

    static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "Backup", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "Không nén/giải nén được dữ liệu sao lưu."])
        }
    }
}
