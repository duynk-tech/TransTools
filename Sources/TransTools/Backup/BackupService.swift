import AppKit
import Foundation
import SharedCore

/// Encrypted backups of the user's data to iCloud Drive (and this Mac), automatic and on
/// demand, with restore applied on the next launch before anything is loaded.
@MainActor
final class BackupService: ObservableObject {
    static let shared = BackupService()

    struct BackupFile: Identifiable, Equatable {
        let url: URL
        let summary: BackupSummary?
        let inCloud: Bool
        /// Not downloaded from iCloud yet.
        let isPlaceholder: Bool
        var id: URL { url }
        var kindTitle: String {
            let name = url.lastPathComponent
            if name.hasPrefix("latest") { return "Mới nhất" }
            if name.hasPrefix("daily-") { return "Hằng ngày" }
            if name.hasPrefix("weekly-") { return "Hằng tuần" }
            if name.hasPrefix("pre-restore-") { return "Trước khi khôi phục" }
            return "Thủ công"
        }
    }

    nonisolated static let enabledKey = "TransTools_BackupEnabled"
    nonisolated static let screenshotsKey = "TransTools_BackupScreenshots"
    nonisolated static let videoKey = "TransTools_BackupVideoProjects"
    nonisolated static let lastKey = "TransTools_BackupLast"
    nonisolated static let restoredKey = "TransTools_BackupRestoredAt"

    @Published private(set) var isWorking = false
    @Published private(set) var lastError: String?
    @Published private(set) var backups: [BackupFile] = []
    @Published var hasPassword = BackupKeychain.password != nil

    private var timer: Timer?
    private var lastFingerprint: String?

    // MARK: Locations

    nonisolated static var dataRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TransTools", isDirectory: true)
    }

    nonisolated static var pendingRestoreFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TransTools-PendingRestore", isDirectory: true)
    }

    nonisolated static var iCloudDrive: URL? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    nonisolated static var machineName: String {
        let name = Host.current().localizedName ?? "Mac"
        return name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
    }

    nonisolated static var cloudRoot: URL? { iCloudDrive?.appendingPathComponent("TransTools/Backups", isDirectory: true) }
    nonisolated static var cloudFolder: URL? { cloudRoot?.appendingPathComponent(machineName, isDirectory: true) }
    nonisolated static var localFolder: URL { dataRoot.deletingLastPathComponent().appendingPathComponent("TransTools-Backups", isDirectory: true) }

    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey); newValue ? start() : stop() }
    }

    var options: BackupEngine.Options {
        BackupEngine.Options(
            includeScreenshots: UserDefaults.standard.object(forKey: Self.screenshotsKey) as? Bool ?? true,
            includeVideoProjects: UserDefaults.standard.bool(forKey: Self.videoKey))
    }

    var lastBackupDate: Date? { UserDefaults.standard.object(forKey: Self.lastKey) as? Date }

    // MARK: Automatic backups

    /// Checks every 5 minutes and backs up when something changed.
    func start() {
        guard !AppDataGuard.isRunningTests, isEnabled, timer == nil else { return }
        let scheduled = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
            Task { @MainActor in BackupService.shared.backUpIfChanged() }
        }
        scheduled.tolerance = 60
        timer = scheduled
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            self.backUpIfChanged()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func backUpIfChanged() {
        guard isEnabled, hasPassword, !isWorking,
              MeetingModel.shared?.running != true else { return }
        let engine = BackupEngine(dataRoot: Self.dataRoot)
        let fingerprint = engine.fingerprint(options: options, defaults: Self.currentDefaults)
        guard fingerprint != lastFingerprint else { return }
        backUpNow { [weak self] ok in if ok { self?.lastFingerprint = fingerprint } }
    }

    nonisolated static var currentDefaults: [String: Any] {
        UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "local.mactools.transtools") ?? [:]
    }

    // MARK: Backing up

    /// Writes "latest" plus today's and this week's copy to iCloud Drive and this Mac.
    func backUpNow(named name: String? = nil, cloud: Bool = true, completion: ((Bool) -> Void)? = nil) {
        guard let password = BackupKeychain.password else {
            lastError = "Chưa đặt mật khẩu sao lưu."
            completion?(false)
            return
        }
        isWorking = true
        lastError = nil
        let options = self.options
        let defaults = Self.currentDefaults
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let folders = [cloud ? Self.cloudFolder : nil, Self.localFolder].compactMap { $0 }
        Task.detached(priority: .utility) {
            let result: Result<Date, Error> = Result {
                let engine = BackupEngine(dataRoot: Self.dataRoot)
                let (zip, summary) = try engine.makePayload(options: options, defaults: defaults, machine: Self.machineName, appVersion: version)
                let sealed = try BackupCrypto.seal(zip, summary: summary, password: password)
                let now = Date()
                for folder in folders {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    if let name {
                        try sealed.write(to: folder.appendingPathComponent(name), options: .atomic)
                        continue
                    }
                    try sealed.write(to: folder.appendingPathComponent(BackupEngine.latestName), options: .atomic)
                    for copy in [BackupEngine.dailyName(now), BackupEngine.weeklyName(now)] {
                        let url = folder.appendingPathComponent(copy)
                        // Today's and this week's copies are refreshed, so they hold the newest state.
                        try sealed.write(to: url, options: .atomic)
                    }
                    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                    for old in BackupEngine.expired(names, now: now) {
                        try? FileManager.default.removeItem(at: folder.appendingPathComponent(old))
                    }
                }
                return now
            }
            await MainActor.run {
                let service = BackupService.shared
                service.isWorking = false
                switch result {
                case .success(let date):
                    if name == nil { UserDefaults.standard.set(date, forKey: Self.lastKey) }
                    service.refreshList()
                    completion?(true)
                case .failure(let error):
                    service.lastError = "Sao lưu không thành công: \(error.localizedDescription)"
                    completion?(false)
                }
            }
        }
    }

    // MARK: Listing

    func refreshList() {
        var files: [BackupFile] = []
        let fm = FileManager.default
        var folders: [(URL, Bool)] = [(Self.localFolder, false)]
        if let cloud = Self.cloudRoot {
            for machine in (try? fm.contentsOfDirectory(at: cloud, includingPropertiesForKeys: nil)) ?? [] {
                folders.append((machine, true))
            }
        }
        for (folder, inCloud) in folders {
            for url in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])) ?? [] {
                var name = url.lastPathComponent
                let placeholder = name.hasPrefix(".") && name.hasSuffix(".icloud")
                if placeholder { name = String(name.dropFirst().dropLast(".icloud".count)) }
                guard name.hasSuffix(".transtools-backup") else { continue }
                let real = folder.appendingPathComponent(name)
                files.append(BackupFile(url: real, summary: placeholder ? nil : Self.readSummary(real), inCloud: inCloud, isPlaceholder: placeholder))
            }
        }
        backups = files.sorted { ($0.summary?.createdAt ?? .distantPast) > ($1.summary?.createdAt ?? .distantPast) }
    }

    /// Reads only the unencrypted header.
    nonisolated static func readSummary(_ url: URL) -> BackupSummary? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 64 * 1024) else { return nil }
        return try? BackupCrypto.summary(of: head + Data(count: 32))
    }

    // MARK: Password

    /// Asks for a new password twice. Returns false when cancelled.
    @discardableResult
    func promptForNewPassword() -> Bool {
        let alert = NSAlert()
        alert.messageText = hasPassword ? "Đổi mật khẩu sao lưu" : "Đặt mật khẩu sao lưu"
        alert.informativeText = "Bản sao lưu được mã hoá bằng mật khẩu này trước khi lên iCloud Drive. Cần nó để khôi phục trên máy khác. Quên mật khẩu thì không mở được bản sao lưu."
        let first = NSSecureTextField(frame: NSRect(x: 0, y: 30, width: 280, height: 24))
        first.placeholderString = "Mật khẩu (ít nhất 8 ký tự)"
        let second = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        second.placeholderString = "Nhập lại mật khẩu"
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 56))
        box.addSubview(first)
        box.addSubview(second)
        alert.accessoryView = box
        alert.window.initialFirstResponder = first
        alert.addButton(withTitle: "Lưu mật khẩu")
        alert.addButton(withTitle: "Huỷ")
        while alert.runModal() == .alertFirstButtonReturn {
            guard first.stringValue.count >= 8 else { alert.informativeText = "Mật khẩu cần ít nhất 8 ký tự."; continue }
            guard first.stringValue == second.stringValue else { alert.informativeText = "Hai lần nhập không khớp."; continue }
            BackupKeychain.save(first.stringValue)
            hasPassword = true
            lastFingerprint = nil
            return true
        }
        return false
    }

    private func askPassword(for summary: BackupSummary) -> String? {
        let alert = NSAlert()
        alert.messageText = "Nhập mật khẩu của bản sao lưu"
        alert.informativeText = "Bản sao lưu từ \(summary.machine), \(summary.createdAt.formatted(date: .abbreviated, time: .shortened))."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Mở")
        alert.addButton(withTitle: "Huỷ")
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    // MARK: Restore

    /// Opens a backup, shows what it holds, and after confirmation stages it for the next
    /// launch. The current data is backed up first.
    func restore(_ file: BackupFile) {
        Task { @MainActor in
            do {
                let url = try await Self.downloadIfNeeded(file)
                let data = try Data(contentsOf: url)
                let summary = try BackupCrypto.summary(of: data)
                var opened: (summary: BackupSummary, payload: Data)?
                if let saved = BackupKeychain.password { opened = try? BackupCrypto.open(data, password: saved) }
                while opened == nil {
                    guard let typed = askPassword(for: summary) else { return }
                    do { opened = try BackupCrypto.open(data, password: typed) } catch { lastError = error.localizedDescription }
                }
                guard let opened, confirmRestore(opened.summary) else { return }
                // Safety copy of the current data on this Mac before anything is replaced.
                let stamp = BackupEngine.stamp(Date(), "yyyy-MM-dd-HHmm")
                backUpNow(named: "pre-restore-\(stamp).transtools-backup", cloud: false) { ok in
                    guard ok else {
                        BackupService.shared.lastError = "Chưa sao lưu được dữ liệu hiện tại nên chưa khôi phục."
                        return
                    }
                    Self.stageAndRelaunch(opened.payload)
                }
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    func restoreFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.data]
        panel.allowsOtherFileTypes = true
        panel.directoryURL = Self.cloudRoot ?? Self.localFolder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        restore(BackupFile(url: url, summary: Self.readSummary(url), inCloud: false, isPlaceholder: false))
    }

    private func confirmRestore(_ summary: BackupSummary) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Khôi phục bản sao lưu này?"
        var lines = ["Từ \(summary.machine), \(summary.createdAt.formatted(date: .abbreviated, time: .shortened))",
                     "\(summary.notes) ghi chú · \(summary.meetings) cuộc họp"]
        if summary.includesScreenshots { lines.append("\(summary.screenshots) ảnh") }
        lines.append("")
        lines.append("Dữ liệu hiện tại sẽ được thay bằng bản này. App sẽ tự sao lưu dữ liệu hiện tại trước, rồi khởi động lại để áp dụng.")
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: "Khôi phục và khởi động lại")
        alert.addButton(withTitle: "Huỷ")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func downloadIfNeeded(_ file: BackupFile) async throws -> URL {
        guard file.isPlaceholder else { return file.url }
        try FileManager.default.startDownloadingUbiquitousItem(at: file.url)
        for _ in 0..<120 {
            if FileManager.default.fileExists(atPath: file.url.path) { return file.url }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw NSError(domain: "Backup", code: 1, userInfo: [NSLocalizedDescriptionKey: "Chưa tải được bản sao lưu từ iCloud. Kiểm tra kết nối mạng rồi thử lại."])
    }

    private static func stageAndRelaunch(_ payload: Data) {
        let folder = pendingRestoreFolder
        try? FileManager.default.removeItem(at: folder)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try payload.write(to: folder.appendingPathComponent("payload.zip"), options: .atomic)
        } catch {
            BackupService.shared.lastError = "Không chuẩn bị được bản khôi phục: \(error.localizedDescription)"
            return
        }
        // Relaunch after this process has quit, so nothing it saves on the way out lands on top.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 1.5; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? process.run()
        NSApp.terminate(nil)
    }

    /// Called first thing at launch: applies a staged restore before any data is read.
    nonisolated static func applyPendingRestoreIfNeeded() {
        let zipURL = pendingRestoreFolder.appendingPathComponent("payload.zip")
        guard !AppDataGuard.isRunningTests, let zip = try? Data(contentsOf: zipURL) else { return }
        defer { try? FileManager.default.removeItem(at: pendingRestoreFolder) }
        guard let defaults = try? BackupEngine(dataRoot: dataRoot).restore(zip: zip),
              let bundleID = Bundle.main.bundleIdentifier else { return }
        var restored = BackupEngine.storable(defaults)
        // Keep this Mac's own backup settings rather than the source Mac's.
        for key in [enabledKey, screenshotsKey, videoKey, lastKey] {
            restored[key] = UserDefaults.standard.object(forKey: key)
        }
        restored[restoredKey] = Date()
        UserDefaults.standard.setPersistentDomain(restored.compactMapValues { $0 }, forName: bundleID)
    }
}
