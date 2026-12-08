import Foundation
import ShopeeCore
import SwiftUI
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif
#if canImport(ActivityKit)
import ActivityKit
#endif

@MainActor
public final class ShopeeHuntiOSStore: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    public static let shared = ShopeeHuntiOSStore()

    @Published public var tasks: [HuntTaskItem] = []
    @Published public var vouchers: [VaultVoucher] = []
    @Published public var auditLogs: [HuntAuditEntry] = []
    @Published public var liveStatusMessage: String = ""
    @Published public var clockRTTms: Int?
    @Published public var clockSynced: Bool = false

    /// Seconds before `saleTime` to automatically jump into the real Shopee iOS app when `Săn Shopee` is open.
    @Published public var launchLeadSeconds: Double = 1.5 {
        didSet { UserDefaults.standard.set(launchLeadSeconds, forKey: "SanShopee_LaunchLeadSeconds") }
    }
    /// Keeps the iPhone screen awake while waiting for an upcoming scheduled hunt.
    @Published public var keepScreenAwake: Bool = true {
        didSet {
            UserDefaults.standard.set(keepScreenAwake, forKey: "SanShopee_KeepScreenAwake")
            updateIdleTimer()
        }
    }
    @Published public var notificationAuthorized: Bool = false

    @Published public var syncConfig: CloudSyncConfig = CloudSyncConfig()
    @Published public var isSyncingCloud: Bool = false
    @Published public var lastCloudSyncAt: Date?
    @Published public var lastCloudSyncMessage: String = ""

    private var deletedTaskIDs: Set<UUID> = []
    private var deletedVoucherIDs: Set<UUID> = []
    private var schedulerTask: Task<Void, Never>?

    // MARK: Wi-Fi link to the Mac runner
    let lan = ShopeeLANClient.shared
    /// Deletes made while the Mac was unreachable; replayed on reconnect.
    private var pendingLANTaskDeletes: Set<UUID> = []
    /// Items edited on this iPhone while the Mac was unreachable — the ONLY ones replayed on reconnect.
    /// (Replaying everything newer than the last Mac state resurrected tasks the Mac had deleted.)
    private var offlineEditedTaskIDs: Set<UUID> = []
    private var offlineEditedVoucherIDs: Set<UUID> = []
    private var pendingLANVoucherDeletes: Set<UUID> = []
    private var lastMacStateAt: Date = UserDefaults.standard.object(forKey: "SanShopee_LastMacStateAt") as? Date ?? .distantPast
    private var needsReconnectPush = true

    /// When paired with a Mac, the Mac drives the iPhone through WDA: this app must not auto-open Shopee
    /// itself (it would fight the Mac's deep link) nor mark tasks as done.
    public var macAutomationEnabled: Bool { lan.hasPairingCode }

    private var storageDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("ShopeeHuntiOS", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private override init() {
        super.init()
        if let savedLead = UserDefaults.standard.object(forKey: "SanShopee_LaunchLeadSeconds") as? Double {
            launchLeadSeconds = savedLead
        }
        if let savedAwake = UserDefaults.standard.object(forKey: "SanShopee_KeepScreenAwake") as? Bool {
            keepScreenAwake = savedAwake
        }
        UNUserNotificationCenter.current().delegate = self
        loadAll()
        startSchedulerLoop()
        lan.onMacState = { [weak self] state in self?.applyMacState(state) }
        lan.start()
        Task {
            await syncServerClock()
            await refreshNotificationStatus()
        }
    }

    // MARK: - Persistence

    private func loadAll() {
        tasks = loadJSON("tasks.json") ?? []
        vouchers = loadJSON("vouchers.json") ?? []
        auditLogs = loadJSON("audit.json") ?? []
        syncConfig = loadJSON("cloud-sync.json") ?? CloudSyncConfig()
        if syncConfig.hydrateTokenFromKeychain() {
            saveJSON(syncConfig, to: "cloud-sync.json") // strip the legacy plain-text token
        }
        updateIdleTimer()
    }

    public func saveTasks() { saveJSON(tasks, to: "tasks.json"); updateIdleTimer() }
    public func saveVouchers() { saveJSON(vouchers, to: "vouchers.json") }
    public func saveAuditLogs() { saveJSON(auditLogs, to: "audit.json") }
    public func saveSyncConfig() {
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

    // MARK: - Idle Timer & Clock

    public func updateIdleTimer() {
        #if os(iOS)
        let now = PrecisionClock.shared.now()
        let hasActiveUpcoming = tasks.contains { $0.enabled && $0.status == .scheduled && $0.saleTime > now }
        UIApplication.shared.isIdleTimerDisabled = keepScreenAwake && hasActiveUpcoming
        #endif
    }

    public func syncServerClock() async {
        let ok = await PrecisionClock.shared.syncWithShopee(sampleCount: 3)
        clockSynced = PrecisionClock.shared.isSynced || ok
        clockRTTms = PrecisionClock.shared.lastRTTMilliseconds
    }

    // MARK: - Background Time-Sensitive Notifications & Tap-to-Open Shopee App

    public func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            Task { @MainActor in
                self.notificationAuthorized = granted
            }
        }
    }

    public func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationAuthorized = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    public func scheduleBackgroundAlerts(for task: HuntTaskItem) {
        cancelBackgroundAlerts(for: task.id)
        guard task.enabled && task.status == .scheduled else { return }

        let deepLinkStr = ShopeeCoreLink.nativeAppDeepLink(for: task.productURL)?.absoluteString ?? task.productURL
        let titleName = task.title.isEmpty ? "Đơn săn Shopee" : task.title
        let maxTotalStr = ShopeeCoreText.formatMoney(task.rules.maxTotal)

        let alerts: [(suffix: String, offset: TimeInterval, title: String, body: String)] = [
            ("pre30", -30, "Còn 30s đến giờ săn Shopee", "\(titleName) · Trần \(maxTotalStr). Chạm để chuẩn bị App Shopee!"),
            ("drop", -2, "⚡ ĐẾN GIỜ SĂN SALE!", "Chạm ngay để mở thẳng \(titleName) trên App Shopee!")
        ]

        let center = UNUserNotificationCenter.current()
        for alert in alerts {
            let fireDate = task.saleTime.addingTimeInterval(alert.offset)
            guard fireDate > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            content.userInfo = [
                "taskID": task.id.uuidString,
                "productURL": task.productURL,
                "deepLink": deepLinkStr
            ]
            if #available(iOS 15.0, *) {
                content.interruptionLevel = .timeSensitive
            }
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(identifier: "hunt-\(task.id.uuidString)-\(alert.suffix)", content: content, trigger: trigger)
            center.add(req)
        }
    }

    public func cancelBackgroundAlerts(for id: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [
            "hunt-\(id.uuidString)-pre30",
            "hunt-\(id.uuidString)-drop"
        ])
    }

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    /// When the user taps the background/lock-screen notification, immediately jump into the real Shopee iOS app!
    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let deepLink = (userInfo["deepLink"] as? String) ?? ""
        let productURL = (userInfo["productURL"] as? String) ?? ""
        let taskIDStr = (userInfo["taskID"] as? String) ?? ""

        Task { @MainActor in
            if let uuid = UUID(uuidString: taskIDStr),
               let task = self.tasks.first(where: { $0.id == uuid }) {
                self.launchNativeShopeeApp(for: task, reason: "Mở App Shopee từ thông báo chạy nền.")
            } else if let url = URL(string: deepLink.isEmpty ? productURL : deepLink) {
                #if os(iOS)
                await UIApplication.shared.open(url)
                #endif
            }
            completionHandler()
        }
    }

    // MARK: - Cloud Sync (Mac ↔ iPhone over Wi-Fi & 4G/5G)

    public func syncWithCloudNow() async {
        guard syncConfig.isConfigured else {
            lastCloudSyncMessage = "Chưa nhập Token hoặc URL Cloud Sync."
            return
        }
        guard !isSyncingCloud else { return }
        isSyncingCloud = true
        defer { isSyncingCloud = false }

        let local = ShopeeSyncPayload(
            updatedAt: Date(),
            sourceDevice: "iPhone",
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
            for task in tasks where task.enabled && task.status == .scheduled {
                scheduleBackgroundAlerts(for: task)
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

    // MARK: - CRUD

    public func upsertTask(_ item: HuntTaskItem) {
        var item = item
        item.touch()
        if !lan.send(.upsertTask(item)) { offlineEditedTaskIDs.insert(item.id) }
        if let idx = tasks.firstIndex(where: { $0.id == item.id }) {
            tasks[idx] = item
        } else {
            tasks.insert(item, at: 0)
        }
        saveTasks()
        scheduleBackgroundAlerts(for: item)
        triggerAutoCloudSyncIfEnabled()

        if item.enabled && item.status == .scheduled {
            #if os(iOS)
            HuntLiveActivityManager.shared.startOrUpdate(
                taskTitle: item.title.isEmpty ? "Săn Shopee" : item.title,
                targetDate: item.saleTime,
                maxTotalText: ShopeeCoreText.formatMoney(item.rules.maxTotal)
            )
            #endif
        }
    }

    public func deleteTask(id: UUID) {
        tasks.removeAll { $0.id == id }
        deletedTaskIDs.insert(id)
        if !lan.send(.deleteTask(id)) { pendingLANTaskDeletes.insert(id) }
        cancelBackgroundAlerts(for: id)
        saveTasks()
        triggerAutoCloudSyncIfEnabled()
    }

    public func addVoucher(_ voucher: VaultVoucher) {
        var voucher = voucher
        voucher.updatedAt = Date()
        if !lan.send(.upsertVoucher(voucher)) { offlineEditedVoucherIDs.insert(voucher.id) }
        vouchers.insert(voucher, at: 0)
        saveVouchers()
        triggerAutoCloudSyncIfEnabled()
    }

    public func deleteVoucher(id: UUID) {
        vouchers.removeAll { $0.id == id }
        deletedVoucherIDs.insert(id)
        if !lan.send(.deleteVoucher(id)) { pendingLANVoucherDeletes.insert(id) }
        saveVouchers()
        triggerAutoCloudSyncIfEnabled()
    }

    public func appendAudit(_ entry: HuntAuditEntry) {
        auditLogs.insert(entry, at: 0)
        if auditLogs.count > 200 { auditLogs = Array(auditLogs.prefix(200)) }
        saveAuditLogs()
    }

    // MARK: - High-Precision Foreground Auto-Launch into Real Shopee App

    private func startSchedulerLoop() {
        schedulerTask?.cancel()
        schedulerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 150_000_000) // 150ms precision
                await self?.tickScheduler()
            }
        }
    }

    private func tickScheduler() async {
        if lan.isConnected == false, needsReconnectPush == false { needsReconnectPush = true }
        guard !macAutomationEnabled else { return } // the Mac runner owns the schedule
        let now = PrecisionClock.shared.now()
        if let due = tasks.first(where: {
            $0.enabled && $0.status == .scheduled && $0.saleTime.timeIntervalSince(now) <= launchLeadSeconds
        }) {
            launchNativeShopeeApp(
                for: due,
                reason: "Tự động bật App Shopee lúc T-\(String(format: "%.1f", launchLeadSeconds))s theo đồng hồ server."
            )
        }
    }

    // MARK: - Mac runner control (Wi-Fi)

    /// Applies the Mac's authoritative state. On the first state after (re)connecting, local edits made
    /// while offline are pushed first so they are not lost.
    private func applyMacState(_ state: LANMacState) {
        if needsReconnectPush {
            needsReconnectPush = false
            let macTasks = Dictionary(uniqueKeysWithValues: state.tasks.map { ($0.id, $0) })
            for t in tasks where offlineEditedTaskIDs.contains(t.id) && (macTasks[t.id]?.updatedAt ?? .distantPast) < t.updatedAt {
                lan.send(.upsertTask(t))
            }
            for v in vouchers where offlineEditedVoucherIDs.contains(v.id) {
                lan.send(.upsertVoucher(v))
            }
            offlineEditedTaskIDs.removeAll()
            offlineEditedVoucherIDs.removeAll()
            for id in pendingLANTaskDeletes { lan.send(.deleteTask(id)) }
            for id in pendingLANVoucherDeletes { lan.send(.deleteVoucher(id)) }
            pendingLANTaskDeletes.removeAll()
            pendingLANVoucherDeletes.removeAll()
            lan.send(.requestState)
            return // the Mac answers with a fresh state that includes the pushed edits
        }
        tasks = state.tasks
        vouchers = state.vouchers
        auditLogs = state.auditLogs
        liveStatusMessage = state.liveStatus
        lastMacStateAt = state.sentAt
        UserDefaults.standard.set(state.sentAt, forKey: "SanShopee_LastMacStateAt")
        saveTasks()
        saveVouchers()
        saveAuditLogs()
        for task in tasks where task.enabled && task.status == .scheduled {
            scheduleBackgroundAlerts(for: task)
        }
    }

    public func runOnMac(_ task: HuntTaskItem, dryRun: Bool) {
        if lan.send(.runNow(taskID: task.id, dryRun: dryRun)) {
            ShopeeHaptics.notify(.success)
            liveStatusMessage = dryRun ? "Đã gửi lệnh chạy thử cho Mac..." : "Đã gửi lệnh săn cho Mac..."
        } else {
            liveStatusMessage = "Chưa kết nối được Mac qua Wi-Fi."
        }
    }

    public func stopOnMac() {
        lan.send(.stop)
    }

    public func launchNativeShopeeApp(for task: HuntTaskItem, reason: String = "Mở thẳng App Shopee vào trang sản phẩm.") {
        #if os(iOS)
        ShopeeHaptics.notify(.success)
        if let deepLink = ShopeeCoreLink.nativeAppDeepLink(for: task.productURL) {
            UIApplication.shared.open(deepLink)
        } else if let webURL = URL(string: task.productURL) {
            UIApplication.shared.open(webURL)
        }
        #endif

        // With a paired Mac the task stays scheduled: the Mac decides the outcome.
        if macAutomationEnabled {
            liveStatusMessage = "Đã mở App Shopee — Mac sẽ điều khiển phần săn."
            return
        }

        if let idx = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[idx].touch()
            tasks[idx].status = .done
            tasks[idx].lastSummary = reason
            saveTasks()
        }
        liveStatusMessage = "Đã mở App Shopee cho \(task.title.isEmpty ? "sản phẩm" : task.title)!"
        appendAudit(HuntAuditEntry(
            taskID: task.id,
            taskTitle: task.title.isEmpty ? task.productURL : task.title,
            phase: "NativeAppShopee",
            outcome: .done,
            message: reason
        ))
        #if os(iOS)
        Task { await HuntLiveActivityManager.shared.endAll() }
        #endif
    }
}
