import Foundation
import ShopeeCore
import SwiftUI

@MainActor
final class ShopeeMacStore: ObservableObject {
    static let shared = ShopeeMacStore()

    @Published var tasks: [HuntTaskItem] = []
    @Published var vouchers: [VaultVoucher] = []
    @Published var auditLogs: [HuntAuditEntry] = []
    @Published var runningTaskID: UUID?
    @Published var liveStatusMessage: String = ""
    @Published var clockRTTms: Int?
    @Published var clockSynced: Bool = false

    @Published var syncConfig: CloudSyncConfig = CloudSyncConfig()
    /// Daily voucher-drop hunt in the Shopee app's "Mã giảm giá" screen.
    @Published var voucherPlan: VoucherHuntPlan = VoucherHuntPlan()
    @Published var voucherHuntRunning = false
    @Published var voucherHuntStatus = ""
    private var voucherHuntTask: Task<Void, Never>?
    private var warmedUpDrop: Date?
    @Published var isSyncingCloud: Bool = false
    @Published var lastCloudSyncAt: Date?
    @Published var lastCloudSyncMessage: String = ""

    private var deletedTaskIDs: Set<UUID> = []
    private var deletedVoucherIDs: Set<UUID> = []
    private var schedulerTask: Task<Void, Never>?
    private var activeRunTask: Task<Void, Never>?
    /// Identifies the current run so a cancelled run can never clobber the state of a newer one.
    private var activeRunToken: UUID?
    private var warmedUpTaskIDs: Set<UUID> = []
    /// Prevents App Nap (timer throttling) and idle sleep while a hunt is imminent or running.
    private var keepAwakeActivity: NSObjectProtocol?

    private var storageDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("SanShopee", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {
        loadAll()
        startSchedulerLoop()
        Task { await syncServerClock() }
    }

    private func loadAll() {
        tasks = loadJSON("tasks.json") ?? []
        vouchers = loadJSON("vouchers.json") ?? []
        auditLogs = loadJSON("audit.json") ?? []
        voucherPlan = loadJSON("voucher-hunt.json") ?? VoucherHuntPlan()
        syncConfig = loadJSON("cloud-sync.json") ?? CloudSyncConfig()
        if syncConfig.hydrateTokenFromKeychain() {
            saveJSON(syncConfig, to: "cloud-sync.json") // strip the legacy plain-text token
        }
    }

    func saveTasks() { saveJSON(tasks, to: "tasks.json") }
    func saveVouchers() { saveJSON(vouchers, to: "vouchers.json") }
    func saveAuditLogs() { saveJSON(auditLogs, to: "audit.json") }
    func saveVoucherPlan() { saveJSON(voucherPlan, to: "voucher-hunt.json") }

    func saveSyncConfig() {
        syncConfig.persistTokenToKeychain()
        saveJSON(syncConfig, to: "cloud-sync.json")
    }

    private func loadJSON<T: Decodable>(_ filename: String) -> T? {
        let url = storageDirectory.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func saveJSON<T: Encodable>(_ value: T, to filename: String) {
        let url = storageDirectory.appendingPathComponent(filename)
        if let data = try? JSONEncoder().encode(value) {
            try? data.write(to: url, options: .atomic)
        }
    }

    func syncServerClock() async {
        let ok = await PrecisionClock.shared.syncWithShopee(sampleCount: 3)
        clockSynced = PrecisionClock.shared.isSynced || ok
        clockRTTms = PrecisionClock.shared.lastRTTMilliseconds
    }

    func syncWithCloudNow() async {
        guard syncConfig.isConfigured else {
            lastCloudSyncMessage = "Chưa nhập Token hoặc URL Cloud Sync."
            return
        }
        guard !isSyncingCloud else { return }
        isSyncingCloud = true
        defer { isSyncingCloud = false }

        let local = ShopeeSyncPayload(
            updatedAt: Date(),
            sourceDevice: Host.current().localizedName ?? "Mac",
            tasks: tasks,
            vouchers: vouchers,
            auditLogs: auditLogs,
            deletedTaskIDs: deletedTaskIDs,
            deletedVoucherIDs: deletedVoucherIDs
        )
        do {
            let result = try await ShopeeCloudSyncClient.shared.sync(local: local, config: syncConfig)
            // Tasks may have changed while the network round trip was in flight (e.g. a hunt updating its
            // status): merge per item instead of overwriting memory with the snapshot taken at sync start.
            let current = ShopeeSyncPayload(
                updatedAt: Date(), sourceDevice: local.sourceDevice, tasks: tasks, vouchers: vouchers,
                auditLogs: auditLogs, deletedTaskIDs: deletedTaskIDs, deletedVoucherIDs: deletedVoucherIDs
            )
            let merged = ShopeeSyncPayload.merge(local: current, remote: result.mergedPayload)
            tasks = merged.tasks
            vouchers = merged.vouchers
            auditLogs = merged.auditLogs
            deletedTaskIDs = merged.deletedTaskIDs
            deletedVoucherIDs = merged.deletedVoucherIDs
            if let newID = result.createdGistID, !newID.isEmpty {
                syncConfig.gistID = newID
                saveSyncConfig()
            }
            saveTasks()
            saveVouchers()
            saveAuditLogs()
            lastCloudSyncAt = result.syncedAt
            lastCloudSyncMessage = "Đồng bộ thành công (\(tasks.count) đơn · \(vouchers.count) mã)"
        } catch {
            lastCloudSyncMessage = error.localizedDescription
        }
    }

    private func triggerAutoCloudSyncIfEnabled() {
        guard syncConfig.enabled, syncConfig.autoSyncOnChange, syncConfig.isConfigured else { return }
        Task { await syncWithCloudNow() }
    }

    func upsertTask(_ item: HuntTaskItem) {
        var item = item
        item.touch()
        if let idx = tasks.firstIndex(where: { $0.id == item.id }) {
            tasks[idx] = item
        } else {
            tasks.insert(item, at: 0)
        }
        saveTasks()
        triggerAutoCloudSyncIfEnabled()
    }

    func deleteTask(id: UUID) {
        tasks.removeAll { $0.id == id }
        deletedTaskIDs.insert(id)
        saveTasks()
        triggerAutoCloudSyncIfEnabled()
    }

    func addVoucher(_ v: VaultVoucher) {
        upsertVoucher(v)
    }

    func upsertVoucher(_ v: VaultVoucher) {
        var v = v
        v.updatedAt = Date()
        if let idx = vouchers.firstIndex(where: { $0.id == v.id }) {
            vouchers[idx] = v
        } else {
            vouchers.insert(v, at: 0)
        }
        saveVouchers()
        triggerAutoCloudSyncIfEnabled()
    }

    func deleteVoucher(id: UUID) {
        vouchers.removeAll { $0.id == id }
        deletedVoucherIDs.insert(id)
        saveVouchers()
        triggerAutoCloudSyncIfEnabled()
    }

    func appendAudit(_ entry: HuntAuditEntry) {
        auditLogs.insert(entry, at: 0)
        if auditLogs.count > 200 { auditLogs = Array(auditLogs.prefix(200)) }
        saveAuditLogs()
    }

    private func startSchedulerLoop() {
        schedulerTask?.cancel()
        schedulerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                await self?.tickScheduler()
            }
        }
    }

    private func setStatus(_ id: UUID, _ status: HuntRunStatus, _ summary: String) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[i].status = status
        tasks[i].lastSummary = summary
        tasks[i].touch()
    }

    private func tickScheduler() async {
        let now = PrecisionClock.shared.now()
        let scheduled = tasks.filter { $0.enabled && $0.status == .scheduled }
        updateKeepAwake(now: now, scheduled: scheduled)

        var changed = false
        for task in scheduled {
            switch HuntSchedulePolicy.decide(saleTime: task.saleTime, now: now) {
            case .missed:
                setStatus(task.id, .failed, "Bỏ lỡ giờ mở bán (Mac ngủ/tắt hoặc đang bận đơn khác) — không tự chạy trễ.")
                changed = true
            case .warmUpDevice:
                if !warmedUpTaskIDs.contains(task.id) {
                    warmedUpTaskIDs.insert(task.id)
                    Task { await self.warmUpDevice() }
                }
            case .startHunt, .idle:
                break
            }
        }
        if changed { saveTasks() }

        tickVoucherHunt(now: now, scheduled: scheduled)

        guard runningTaskID == nil, !voucherHuntRunning else { return }
        // The iPhone engine prepares itself from T-60s and waits for the exact marks internally.
        let lead = HuntSchedulePolicy.prepareLead
        if let due = scheduled
            .filter({ HuntSchedulePolicy.decide(saleTime: $0.saleTime, now: now) == .startHunt && $0.saleTime.timeIntervalSince(now) <= lead })
            .min(by: { $0.saleTime < $1.saleTime }) {
            runNow(taskID: due.id, forceDryRun: nil, honorSchedule: true)
        }
    }

    /// T-180s: make sure WebDriverAgent is up so the T-60s preparation only has to open a session.
    private func warmUpDevice() async {
        let driver = ShopeeRemoteiPhoneDriver.shared
        if await driver.checkConnection() { return }
        let manager = ShopeeWDAManager.shared
        if await manager.pingStatus() {
            driver.wdaBaseURL = manager.activeEndpointURL
            return
        }
        if manager.autoStartWDA {
            liveStatusMessage = "Sắp tới giờ săn — đang tự khởi động WebDriverAgent..."
            manager.ensureRunning()
        }
    }

    private func updateKeepAwake(now: Date, scheduled: [HuntTaskItem]) {
        var times = scheduled.map(\.saleTime)
        if voucherPlan.enabled, let drop = voucherPlan.nextDrop(after: now) { times.append(drop) }
        let needed = runningTaskID != nil || voucherHuntRunning || HuntSchedulePolicy.needsKeepAwake(saleTimes: times, now: now)
        if needed, keepAwakeActivity == nil {
            keepAwakeActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled, .latencyCritical],
                reason: "Săn Shopee: giữ hẹn giờ chính xác trước giờ mở bán"
            )
        } else if !needed, let activity = keepAwakeActivity {
            ProcessInfo.processInfo.endActivity(activity)
            keepAwakeActivity = nil
        }
    }

    /// - Parameter honorSchedule: true when started by the scheduler (engine waits for the sale marks);
    ///   false for manual runs, which start immediately.
    /// Returns false when the iPhone is busy with a voucher hunt (one phone = one run at a time).
    @discardableResult
    func runNow(taskID: UUID, forceDryRun: Bool?, honorSchedule: Bool = false) -> Bool {
        guard let idx = tasks.firstIndex(where: { $0.id == taskID }) else { return false }
        if voucherHuntRunning {
            if honorSchedule {
                stopVoucherHunt() // scheduled product hunts win
            } else {
                liveStatusMessage = "iPhone đang săn mã — hãy dừng săn mã trước khi chạy đơn này."
                ShopeeRemoteiPhoneDriver.shared.log(.warning, liveStatusMessage)
                return false
            }
        }
        stopActiveRun()
        var item = tasks[idx]
        if let forceDryRun { item.rules.dryRun = forceDryRun }
        let token = UUID()
        activeRunToken = token
        runningTaskID = item.id
        setStatus(item.id, .running, "Đang chạy...")
        liveStatusMessage = "Đang chạy \(item.title.isEmpty ? "đơn săn" : item.title)..."
        saveTasks()

        let progress: @MainActor (HuntRunStatus, String) -> Void = { [weak self] status, msg in
            guard let self, self.activeRunToken == token else { return }
            self.liveStatusMessage = msg
            if let i = self.tasks.firstIndex(where: { $0.id == item.id }) {
                self.tasks[i].status = status
                self.tasks[i].lastSummary = msg
                self.tasks[i].touch()
            }
        }

        activeRunTask = Task { [weak self] in
            guard let self else { return }
            let entry = await ShopeeRemoteiPhoneDriver.shared.executeRemoteHunt(task: item, honorSchedule: honorSchedule, onProgress: progress)
            // Always keep the audit trail, but only the current run may update task/run state.
            self.appendAudit(entry)
            guard self.activeRunToken == token else { return }
            self.setStatus(item.id, entry.outcome, entry.message)
            self.runningTaskID = nil
            self.activeRunToken = nil
            self.activeRunTask = nil
            self.liveStatusMessage = entry.message
            self.saveTasks()
            self.triggerAutoCloudSyncIfEnabled()
        }
        return true
    }

    // MARK: - Voucher drop hunt

    /// Starts the voucher hunt ~T-60s before each drop. Product hunts win when both fall in the same window,
    /// because one iPhone cannot be on two screens at once.
    private func tickVoucherHunt(now: Date, scheduled: [HuntTaskItem]) {
        guard voucherPlan.enabled, !voucherHuntRunning, runningTaskID == nil,
              let drop = voucherPlan.nextDrop(after: now) else { return }
        let untilDrop = drop.timeIntervalSince(now)
        if untilDrop > HuntSchedulePolicy.prepareLead {
            if untilDrop <= HuntSchedulePolicy.deviceWarmupLead, warmedUpDrop != drop {
                warmedUpDrop = drop
                Task { await self.warmUpDevice() }
            }
            return
        }
        if untilDrop < -voucherPlan.burstSeconds { return }
        let productClash = scheduled.contains { abs($0.saleTime.timeIntervalSince(drop)) < 180 }
        if productClash {
            voucherPlan.lastRunDrop = drop
            saveVoucherPlan()
            appendAudit(HuntAuditEntry(taskTitle: "Săn mã \(VoucherHuntPlan.label(minutes: ShopeeRemoteiPhoneDriver.vnMinutes(drop)))", phase: "VoucherHunt", outcome: .stopped,
                                       message: "Bỏ qua lượt săn mã vì trùng giờ với đơn săn sản phẩm (ưu tiên đơn sản phẩm)."))
            return
        }
        runVoucherHunt(drop: drop)
    }

    /// `drop == nil` = run right now (manual test).
    func runVoucherHunt(drop: Date?) {
        guard !voucherHuntRunning, runningTaskID == nil else {
            voucherHuntStatus = "iPhone đang bận một lượt săn khác."
            return
        }
        voucherHuntRunning = true
        if let drop {
            voucherPlan.lastRunDrop = drop
            saveVoucherPlan()
        }
        let plan = voucherPlan
        voucherHuntTask = Task { [weak self] in
            let result = await ShopeeRemoteiPhoneDriver.shared.executeVoucherHunt(plan: plan, drop: drop) { msg in
                self?.voucherHuntStatus = msg
            }
            guard let self else { return }
            for title in result.claimed {
                let f = ShopeeCoreText.fold(title)
                let slot: VoucherSlot = f.contains("van chuyen") || f.contains("freeship") || f.contains("free ship") ? .freeship : .platform
                if !self.vouchers.contains(where: { $0.title == title && Calendar.current.isDateInToday($0.createdAt) }) {
                    self.upsertVoucher(VaultVoucher(title: String(title.prefix(80)), slot: slot, isClaimed: true))
                }
            }
            self.appendAudit(result.audit)
            self.voucherHuntStatus = result.audit.message
            self.voucherHuntRunning = false
        }
    }

    func stopVoucherHunt() {
        voucherHuntTask?.cancel()
        voucherHuntTask = nil
        voucherHuntRunning = false
        voucherHuntStatus = "Đã dừng săn mã."
    }

    func stopActiveRun() {
        activeRunTask?.cancel()
        activeRunTask = nil
        activeRunToken = nil
        if let id = runningTaskID {
            setStatus(id, .stopped, "Đã dừng bởi người dùng.")
            saveTasks()
        }
        runningTaskID = nil
    }
}
