import AppKit
import CoreGraphics
import Foundation
import ShopeeCore
import Vision

// MARK: - Remote iPhone Driver (WebDriverAgent over USB / Wi-Fi, phased closed-loop engine)

enum RemotePhoneTransport: String, Codable, CaseIterable, Identifiable {
    case webDriverAgent = "wda"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .webDriverAgent: return "WebDriverAgent (USB / Wi-Fi :8100)"
        }
    }
}

@MainActor
final class ShopeeRemoteiPhoneDriver: ObservableObject {
    static let shared = ShopeeRemoteiPhoneDriver()

    @Published var transport: RemotePhoneTransport = .webDriverAgent
    @Published var wdaBaseURL: String = UserDefaults.standard.string(forKey: "SanShopee_WDA_BaseURL") ?? "http://127.0.0.1:8100" {
        didSet { UserDefaults.standard.set(wdaBaseURL, forKey: "SanShopee_WDA_BaseURL") }
    }
    @Published var isConnected: Bool = false
    @Published var connectionStatus: String = "Chưa kiểm tra kết nối iPhone"
    /// Latency of the last fast observation (capture + OCR), for diagnostics.
    @Published var lastObserveMs: Int?

    let wda = WDAClient()
    private let mjpeg = MJPEGFrameStream()
    /// Last synthetic touch, used to keep the iPhone from dimming/auto-locking while waiting.
    private var lastTouchUptime: TimeInterval = 0

    private struct Observation {
        let kind: ShopeeAppScreenKind
        let boxes: [ScreenTextBox]
        /// Uptime at which the analysed frame was received.
        let frameUptime: TimeInterval
        let image: CGImage?
    }

    private static let buyKeywords = ["mua voi voucher", "mua ngay", "mua hang"]
    /// Interval between keep-awake touches while waiting (iOS minimum Auto-Lock is 30 s).
    private static let keepAwakeInterval: TimeInterval = 20

    private init() {}

    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: - Live terminal log (UI) + trace file

    struct LogLine: Identifiable, Equatable {
        enum Kind { case info, screen, action, success, warning, error }
        let id = UUID()
        let elapsed: TimeInterval
        let kind: Kind
        let text: String
    }

    @Published private(set) var logLines: [LogLine] = []
    private var lastLoggedKind: ShopeeAppScreenKind?

    func log(_ kind: LogLine.Kind, _ text: String) {
        logLines.append(LogLine(elapsed: uptime - traceStart, kind: kind, text: text))
        if logLines.count > 400 { logLines.removeFirst(logLines.count - 400) }
        trace("[\(kind)] \(text)")
    }

    func clearLog() { logLines.removeAll() }

    static var traceFileURL: URL { traceURL }

    private func beginRun(_ title: String) {
        traceStart = uptime
        try? Data().write(to: Self.traceURL)
        logLines.removeAll()
        lastLoggedKind = nil
        log(.info, title)
    }

    // MARK: - Trace log (~/Library/Application Support/SanShopee/hunt-trace.log)

    private static let traceURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SanShopee", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("hunt-trace.log")
    }()
    private var traceStart: TimeInterval = 0

    private func trace(_ line: String) {
        let text = String(format: "%7.2fs ", uptime - traceStart) + line + "\n"
        guard let data = text.data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: Self.traceURL) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: Self.traceURL)
        }
    }

    // MARK: - Connection Check

    func checkConnection() async -> Bool {
        switch transport {
        case .webDriverAgent:
            await wda.setBaseURL(wdaBaseURL)
            if await wda.status() {
                isConnected = true
                connectionStatus = "WDA sẵn sàng (\(wdaBaseURL))"
                return true
            }
            isConnected = false
            await wda.resetSession()
            connectionStatus = "Không kết nối được WDA tại \(wdaBaseURL)."
            return false
        }
    }

    /// MJPEG endpoint next to the WDA endpoint: USB tunnel → 127.0.0.1:9100, Wi-Fi → <iphone-ip>:9100.
    private func mjpegURL() -> URL? {
        guard var comps = URLComponents(string: wdaBaseURL) else { return nil }
        comps.port = 9100
        comps.path = ""
        return comps.url
    }

    // MARK: - Hunt entry point

    /// - Parameter honorSchedule: true for scheduler-started hunts (wait for T-15s / T-1.5s marks);
    ///   false for manual "Chạy ngay / Chạy thử" which run immediately.
    func executeRemoteHunt(
        task: HuntTaskItem,
        honorSchedule: Bool = false,
        onProgress progress: @escaping @MainActor (HuntRunStatus, String) -> Void
    ) async -> HuntAuditEntry {
        let runStart = Date()
        beginRun("▶ \(task.title.isEmpty ? "Đơn săn" : task.title) — \(task.rules.dryRun ? "CHẠY THỬ (không bấm Đặt hàng)" : "SĂN THẬT") · trần \(ShopeeCoreText.formatMoney(task.rules.maxTotal)) · \(wdaBaseURL)")
        let onProgress: @MainActor (HuntRunStatus, String) -> Void = { [weak self] status, msg in
            if self?.logLines.last?.text != msg { self?.log(.info, msg) }
            progress(status, msg)
        }

        // ---- Phase 1: prepare everything that does not depend on the sale moment (T-60s) ----
        onProgress(.preWarming, "Đang đồng bộ đồng hồ server Shopee, phân giải link & kết nối iPhone...")
        async let clockOK = PrecisionClock.shared.syncWithShopee()
        async let resolvedURL = ShopeeCoreLink.resolveShortLinkIfNeeded(task.productURL)

        if let failure = await prepareTransport(onProgress: onProgress) {
            _ = await clockOK
            return makeAudit(task, "Connect", failure.status, failure.message)
        }
        _ = await clockOK
        let deepLink = ShopeeCoreLink.nativeAppDeepLink(for: await resolvedURL)?.absoluteString
        if transport == .webDriverAgent && deepLink == nil {
            return makeAudit(task, "Link", .failed, "Không lấy được shopID/itemID từ link sản phẩm — kiểm tra lại link.")
        }
        if Task.isCancelled { return makeAudit(task, "Cancelled", .stopped, "Đã dừng.") }

        // ---- Phase 2: open the product page early (T-15s) and stay there ----
        if honorSchedule {
            onProgress(.preWarming, "Đã sẵn sàng — chờ tới T-\(Int(HuntSchedulePolicy.openProductLead))s để mở sản phẩm...")
            await waitUntil(task.saleTime.addingTimeInterval(-HuntSchedulePolicy.openProductLead), keepAwake: true)
            if let failure = await ensureUnlocked() { return makeAudit(task, "KeepAwake", failure.status, failure.message) }
        }
        if Task.isCancelled { return makeAudit(task, "Cancelled", .stopped, "Đã dừng.") }
        await openProduct(deepLink: deepLink, onProgress: onProgress)

        // ---- Phase 3: idle on the page until T-1.5s, keeping popups away ----
        if honorSchedule {
            let refreshAt = task.saleTime.addingTimeInterval(-HuntSchedulePolicy.refreshLead)
            onProgress(.preWarming, "Đang đứng chờ trên trang sản phẩm tới T-\(HuntSchedulePolicy.refreshLead)s...")
            while PrecisionClock.shared.secondsUntil(refreshAt) > 1.2, !Task.isCancelled {
                let obs = await observe(fast: true, after: uptime)
                if obs.kind == .captchaOrVerify {
                    return makeAudit(task, "SecurityGate", .needsUserAction, "Shopee yêu cầu xác minh / đăng nhập — đã dừng an toàn để bạn tự xử lý trên iPhone.")
                }
                if obs.kind == .splashOrPopup { await dismissPopup(in: obs.boxes) }
                await nudgeAwakeIfIdle()
                if obs.kind == .unknown, transport == .webDriverAgent, let deepLink { _ = await wda.openURL(deepLink) }
                await sleepSeconds(min(2.0, max(0.1, PrecisionClock.shared.secondsUntil(refreshAt) - 1.0)))
            }
            await waitUntil(refreshAt)
        }

        // ---- Phase 4: closed loop ----
        onProgress(.running, "Bắt đầu săn!")
        return await closedLoop(task: task, deepLink: deepLink, honorSchedule: honorSchedule, runStart: runStart, onProgress: onProgress)
    }

    // MARK: - Product inspection on the iPhone (replaces the old web inspector)

    struct PhoneProductInfo {
        var title: String
        var price: Int?
        var variantGroups: [ProductVariantGroup]
        var saleTime: Date? = nil
    }

    /// Opens the product in the Shopee app, reads title/price, opens the variant sheet to list the options,
    /// then closes the sheet. Never goes further than the sheet (no "Mua ngay" confirmation).
    func inspectProductOnPhone(_ productURL: String) async -> PhoneProductInfo? {
        guard transport == .webDriverAgent else { return nil }
        if await prepareTransport(onProgress: { _, _ in }) != nil { return nil }
        let resolved = await ShopeeCoreLink.resolveShortLinkIfNeeded(productURL)
        guard let link = ShopeeCoreLink.nativeAppDeepLink(for: resolved)?.absoluteString else { return nil }
        _ = await wda.openURL(link)
        var page: Observation?
        let deadline = uptime + 8
        while uptime < deadline {
            let o = await observe(fast: true, after: uptime)
            if o.kind == .productDetail || o.kind == .notOnSaleYet { page = o; break }
            if o.kind == .splashOrPopup { await dismissPopup(in: o.boxes) }
        }
        guard let page else { return nil }
        let accurate = await observe(fast: false, after: page.frameUptime)
        // Title: the longest text line in the middle band of the product page.
        let rawTitle = accurate.boxes
            .filter { $0.center.y > 0.35 && $0.center.y < 0.8 && ShopeeCoreText.parseMoney(in: $0.text).isEmpty }
            .max { $0.text.count < $1.text.count }?.text ?? ""
        let title = ShopeeCoreText.cleanProductTitle(rawTitle)
        let price = accurate.boxes
            .filter { $0.center.y > 0.35 && $0.center.y < 0.8 }
            .compactMap { ShopeeCoreText.parseMoney(in: $0.text).first }
            .first
        var groups: [ProductVariantGroup] = []
        if accurate.kind != .notOnSaleYet,
           let cta = ShopeeVariantMatcher.bottomBarButton(in: accurate.boxes, keywords: Self.buyKeywords) {
            await tap(normalized: cta.center)
            // Fast OCR often misses the sheet's "Chỉ còn"/"Số lượng" labels: poll with accurate OCR instead.
            let sheetDeadline = uptime + 3.5
            await sleepSeconds(0.5)
            while uptime < sheetDeadline {
                let o = await observe(fast: false, after: uptime - 0.05)
                if o.kind == .variantSheet {
                    groups = ShopeeVariantSheetParser.groups(in: o.boxes)
                    log(.info, "Phân loại đọc được: " + groups.map { "\($0.name): \($0.options.joined(separator: " / "))" }.joined(separator: " · "))
                    await tap(normalized: CGPoint(x: 0.5, y: 0.12)) // close: tap the dimmed area above the sheet
                    break
                }
                if o.kind == .checkoutScreen { break } // single-variant product went straight on: stop here
                await sleepSeconds(0.3)
            }
        }
        let saleTime = ShopeeSaleTimeParser.saleTime(in: accurate.boxes)
        if let saleTime { log(.info, "Giờ mở bán đọc được: \(saleTime.formatted(date: .abbreviated, time: .shortened))") }
        return PhoneProductInfo(title: title, price: price, variantGroups: groups, saleTime: saleTime)
    }

    // MARK: - Voucher drop hunt (Shopee app "Mã giảm giá" screen)

    /// Opens the voucher screen before `drop`, then from the drop keeps refreshing and tapping every "Lưu"
    /// for `plan.burstSeconds`. `drop == nil` runs immediately (manual test).
    func executeVoucherHunt(plan: VoucherHuntPlan, drop: Date?, onProgress progressHandler: @escaping @MainActor (String) -> Void) async -> (claimed: [String], audit: HuntAuditEntry) {
        beginRun("▶ Săn mã \(drop.map { VoucherHuntPlan.label(minutes: Self.vnMinutes($0)) } ?? "ngay (thử)") · \(plan.screenURL)")
        let onProgress: @MainActor (String) -> Void = { [weak self] msg in
            self?.log(msg.hasPrefix("Đã bấm Lưu") ? .success : .info, msg)
            progressHandler(msg)
        }
        func audit(_ outcome: HuntRunStatus, _ msg: String) -> HuntAuditEntry {
            log(outcome == .done ? .success : (outcome == .failed ? .error : .warning), (outcome == .done ? "✔ " : "■ ") + msg)
            return HuntAuditEntry(taskTitle: "Săn mã \(drop.map { VoucherHuntPlan.label(minutes: Self.vnMinutes($0)) } ?? "thủ công")", phase: "VoucherHunt", outcome: outcome, message: msg)
        }
        guard transport == .webDriverAgent else { return ([], audit(.failed, "Săn mã cần WDA (cắm cáp USB).")) }
        onProgress("Đang chuẩn bị iPhone để săn mã...")
        _ = await PrecisionClock.shared.syncWithShopee()
        if let failure = await prepareTransport(onProgress: { _, msg in onProgress(msg) }) {
            return ([], audit(failure.status, failure.message))
        }
        if let drop {
            onProgress("Chờ tới T-\(Int(plan.leadSeconds))s để mở màn hình mã giảm giá...")
            await waitUntil(drop.addingTimeInterval(-plan.leadSeconds), keepAwake: true)
        }
        if Task.isCancelled { return ([], audit(.stopped, "Đã dừng.")) }
        onProgress("Đang mở màn hình mã giảm giá trên App Shopee...")
        _ = await wda.openURL(plan.screenURL)
        await sleepSeconds(2.0)
        if let drop {
            await waitUntil(drop.addingTimeInterval(min(0.3, max(0.03, Double(PrecisionClock.shared.lastUncertaintyMilliseconds ?? 30) / 1000))), keepAwake: true)
        }

        var claimed: [String] = []
        let end = uptime + plan.burstSeconds
        var round = 0
        while uptime < end, !Task.isCancelled {
            round += 1
            if round > 1 || drop != nil {
                await pullToRefresh()
                await sleepSeconds(0.6)
            }
            var obs = await observe(fast: false, after: uptime - 0.05)
            if obs.boxes.isEmpty { await tapStatusBar(); await sleepSeconds(0.3); continue }
            if obs.kind == .captchaOrVerify {
                return (claimed, audit(.needsUserAction, "Shopee yêu cầu xác minh — đã dừng săn mã (đã lưu \(claimed.count) mã)."))
            }
            // Tap every visible "Lưu", scroll, repeat a few screens deep.
            for _ in 0..<4 {
                let targets = ShopeeVoucherScreenParser.claimables(in: obs.boxes)
                for c in targets {
                    await tap(normalized: c.button.center)
                    claimed.append(c.title.isEmpty ? "Mã (không đọc được tên)" : c.title)
                    onProgress("Đã bấm Lưu: \(c.title.prefix(40)) (tổng \(claimed.count))")
                    await sleepSeconds(0.12)
                }
                if uptime >= end { break }
                await drag(from: CGPoint(x: 0.5, y: 0.75), to: CGPoint(x: 0.5, y: 0.35), duration: 0.2)
                await sleepSeconds(0.35)
                obs = await observe(fast: false, after: uptime - 0.05)
                if obs.boxes.isEmpty { break }
            }
            await tapStatusBar() // back to top for the next refresh
            await sleepSeconds(0.3)
        }
        let unique = Array(NSOrderedSet(array: claimed)) as? [String] ?? claimed
        return (unique, audit(.done, unique.isEmpty ? "Không thấy nút Lưu nào trong \(Int(plan.burstSeconds))s (mã chưa mở hoặc đã lưu hết)." : "Đã bấm Lưu \(claimed.count) lần (\(unique.count) mã)."))
    }

    static func vnMinutes(_ d: Date) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = VoucherHuntPlan.vietnam
        let c = cal.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    // MARK: - Phase helpers

    private struct PrepareFailure {
        let status: HuntRunStatus
        let message: String
    }

    private func prepareTransport(onProgress: @escaping @MainActor (HuntRunStatus, String) -> Void) async -> PrepareFailure? {
        let manager = ShopeeWDAManager.shared
        if !(await checkConnection()) {
            // 1. WDA may already be up on another endpoint (USB tunnel vs. iPhone Wi-Fi IP).
            if await manager.pingStatus() {
                wdaBaseURL = manager.activeEndpointURL
            } else if manager.autoStartWDA {
                onProgress(.preWarming, "WDA chưa chạy — đang tự khởi động WebDriverAgent (USB hoặc Wi-Fi)...")
                manager.ensureRunning()
                let deadline = uptime + 150
                var lockChecks = 0
                while uptime < deadline, !Task.isCancelled {
                    await sleepSeconds(1)
                    if manager.state == .failed { break }
                    lockChecks += 1
                    if lockChecks % 10 == 0, await manager.isDeviceLocked() {
                        onProgress(.preWarming, "iPhone đang khoá — hãy mở khoá để WDA khởi động...")
                    }
                    if await manager.pingStatus() {
                        wdaBaseURL = manager.activeEndpointURL
                        break
                    }
                }
            }
            guard await checkConnection() else {
                if !(await manager.isDeviceReachable()) {
                    return PrepareFailure(status: .needsUserAction, message: "Mac không thấy iPhone (trạng thái unavailable) — cắm lại cáp, mở khoá iPhone và bấm Tin cậy nếu được hỏi.")
                }
                if await manager.isDeviceLocked() {
                    return PrepareFailure(status: .needsUserAction, message: "iPhone đang khoá nên WDA không khởi động được — hãy mở khoá iPhone và đặt Tự động khoá = Không bao giờ khi săn.")
                }
                return PrepareFailure(status: .failed, message: "Không kết nối được WebDriverAgent (\(wdaBaseURL)). Kiểm tra iPhone đã mở khoá, cùng Wi-Fi/cắm cáp và WDA đang chạy.")
            }
        }

        _ = await manager.pingStatus() // also makes sure the USB MJPEG tunnel (:9100) is up

        guard await wda.ensureSession() != nil else {
            return PrepareFailure(status: .failed, message: "WDA phản hồi nhưng không tạo được phiên điều khiển.")
        }
        await wda.applySpeedSettings()
        _ = await wda.resolvedWindowSize()

        if await wda.isLocked() == true {
            _ = await wda.unlock()
            await sleepSeconds(0.8)
            if await wda.isLocked() == true {
                return PrepareFailure(status: .needsUserAction, message: "iPhone đang khoá màn hình — hãy mở khoá và đặt Tự động khoá = Không bao giờ trong lúc săn.")
            }
        }

        if let url = mjpegURL() { mjpeg.start(url: url) }

        // Warm up Vision: the first accurate recognition loads the language model (measured 33 s cold
        // vs ~130-260 ms warm). Doing it now keeps that cost away from the checkout screen.
        onProgress(.preWarming, "Đang nạp sẵn bộ đọc chữ (OCR)...")
        let warmImage: CGImage?
        if let f = await mjpeg.frame(after: 0, timeout: 2.0) { warmImage = f.image } else { warmImage = await captureFullScreenshot() }
        if let warmImage {
            _ = await ShopeeVisionOCR.recognize(warmImage, accurate: false)
            _ = await ShopeeVisionOCR.recognize(warmImage, accurate: true)
        }
        return nil
    }

    /// USB tunnel: `/screenshot` is full-res and ~0.27 s. Over Wi-Fi it is a 3-4 MB PNG taking ~3 s,
    /// so accurate reads use a fresh MJPEG frame instead.
    private var isWiFiEndpoint: Bool {
        guard let host = URL(string: wdaBaseURL)?.host else { return false }
        return host != "127.0.0.1" && host != "localhost"
    }

    private func openProduct(deepLink: String?, onProgress: @escaping @MainActor (HuntRunStatus, String) -> Void) async {
        if transport == .webDriverAgent, let deepLink {
            onProgress(.preWarming, "Đang mở thẳng sản phẩm trên App Shopee iPhone...")
            let sent = uptime
            _ = await wda.openURL(deepLink)
            // Wait until the product page (or a popup) is actually rendered instead of a fixed sleep.
            let deadline = uptime + 8
            var since = sent
            while uptime < deadline, !Task.isCancelled {
                let obs = await observe(fast: true, after: since)
                since = obs.frameUptime
                switch obs.kind {
                case .productDetail, .notOnSaleYet, .captchaOrVerify: return
                case .splashOrPopup: await dismissPopup(in: obs.boxes)
                default: break
                }
            }
        }
    }

    // MARK: - Closed loop

    private func closedLoop(
        task: HuntTaskItem,
        deepLink: String?,
        honorSchedule: Bool,
        runStart: Date,
        onProgress: @escaping @MainActor (HuntRunStatus, String) -> Void
    ) async -> HuntAuditEntry {
        var deadline = HuntSchedulePolicy.huntDeadline(saleTime: task.saleTime, startedAt: PrecisionClock.shared.now(), honorSchedule: honorSchedule)
        let hardDeadline = PrecisionClock.shared.now().addingTimeInterval(180)
        var priceRetries = 0
        var lastSeenTotal: Int?
        var refreshBeforeRebuy = false
        /// Top of the checkout (quantity / variant / address) read during THIS checkout visit, before the voucher
        /// sheet was opened. After "Đồng ý" the page stays scrolled where it was, so only the visible part is re-read.
        var cachedTopPage: CheckoutPageRead?
        var didCheckVoucherSheet = false
        var didSwitchPayment = false
        var variantTapRounds = 0
        var voucherPickRounds = 0
        var voucherNote = "Voucher: chưa mở bảng chọn"
        var voucherSheetOpens = 0
        var variantScrollAttempts = 0
        var unknownStreak = 0
        var refreshCount = 0
        var unstableReads = 0
        var lastActionUptime = uptime
        var pending: Observation?
        var buyTappedAt: Date?

        func since() -> TimeInterval { lastActionUptime }
        func markAction() { lastActionUptime = uptime }
        /// Before T0 a visible "Mua ngay" is the regular-price button: buying then would reach checkout at the
        /// old price and end the run on the max-total rule. So scheduled hunts never tap buy before T0.
        func saleStarted() -> Bool { !honorSchedule || PrecisionClock.shared.now() >= task.saleTime }
        /// First post-sale refresh fires at T0 + clock uncertainty so it is guaranteed to hit the server after T0.
        let postSaleMargin = min(0.3, max(0.03, Double(PrecisionClock.shared.lastUncertaintyMilliseconds ?? 30) / 1000))
        func alignRefreshToSaleStart() async {
            guard honorSchedule, !saleStarted(), PrecisionClock.shared.secondsUntil(task.saleTime) < 1.2 else { return }
            await waitUntil(task.saleTime.addingTimeInterval(postSaleMargin))
        }

        while PrecisionClock.shared.now() < deadline && !Task.isCancelled {
            let obs: Observation
            if let p = pending {
                obs = p
                pending = nil
            } else {
                obs = await observe(fast: true, after: since())
            }

            switch obs.kind {
            case .captchaOrVerify:
                return makeAudit(task, "SecurityGate", .needsUserAction, "Shopee yêu cầu xác minh / đăng nhập — đã dừng an toàn để bạn tự xử lý trên iPhone.")

            case .orderSuccess:
                return makeAudit(task, "OrderSuccess", .done, "Đặt hàng thành công trên App Shopee iPhone! \(timingSummary(task: task, buyTappedAt: buyTappedAt, runStart: runStart))")

            case .splashOrPopup:
                onProgress(.running, "Đang đóng popup...")
                await dismissPopup(in: obs.boxes)
                markAction()
                pending = await awaitTransition(from: .splashOrPopup, timeout: 1.0)

            case .notOnSaleYet:
                refreshCount += 1
                onProgress(.running, "Chưa mở bán — đang tải lại trang (lần \(refreshCount))...")
                await alignRefreshToSaleStart()
                if refreshCount % 10 == 0, let deepLink, transport == .webDriverAgent {
                    _ = await wda.openURL(deepLink) // occasionally reload from scratch in case pull-to-refresh stops working
                } else {
                    await pullToRefresh()
                }
                markAction()
                if let cta = await waitForBuyCTA(after: since(), timeout: 1.0), saleStarted() {
                    onProgress(.running, "Đã mở bán — chạm '\(cta.label)' ngay!")
                    await tap(normalized: cta.point)
                    buyTappedAt = PrecisionClock.shared.now()
                    markAction()
                    pending = await awaitTransition(from: .productDetail, timeout: 1.5)
                }

            case .productDetail:
                unknownStreak = 0
                cachedTopPage = nil
                if !saleStarted() {
                    onProgress(.running, "Chờ đúng giờ mở bán rồi tải lại (không mua giá thường trước T0)...")
                    if PrecisionClock.shared.secondsUntil(task.saleTime) >= 1.2 {
                        await sleepSeconds(0.2)
                        continue
                    }
                    await alignRefreshToSaleStart()
                    await pullToRefresh()
                    markAction()
                    continue
                }
                if refreshBeforeRebuy {
                    refreshBeforeRebuy = false
                    onProgress(.running, "Làm mới trang sản phẩm để lấy giá mới...")
                    await pullToRefresh()
                    await sleepSeconds(0.6)
                    markAction()
                    continue
                }
                if buyTappedAt != nil {
                    // Already tapped buy once: this is usually the variant sheet that fast OCR misread.
                    // Re-check accurately so the variant guard (selected-chip check) is never skipped.
                    let accurate = await observe(fast: false, after: since())
                    if accurate.kind != .productDetail { pending = accurate; continue }
                }
                if let buyCTA = ShopeeVariantMatcher.bottomBarButton(in: obs.boxes, keywords: Self.buyKeywords) {
                    onProgress(.running, "Đã thấy '\(buyCTA.text)' — chạm ngay!")
                    await tap(normalized: buyCTA.center)
                    if buyTappedAt == nil { buyTappedAt = PrecisionClock.shared.now() }
                    markAction()
                    pending = await awaitTransition(from: .productDetail, timeout: 1.5)
                }

            case .variantSheet:
                unknownStreak = 0
                // Accurate OCR so "Cửa trên" vs "Cửa trước" is exact; pixels tell which chip is selected.
                let accurate = await observe(fast: false, after: since())
                guard accurate.kind == .variantSheet else { pending = accurate; continue }
                let probe = accurate.image.flatMap { ShopeePixelProbe($0) }
                if !task.selectedVariants.isEmpty {
                    var unmatched: [String] = []
                    var matches: [ScreenTextBox] = []
                    for wanted in task.selectedVariants {
                        if let match = ShopeeVariantMatcher.bestMatch(for: wanted, in: accurate.boxes) {
                            matches.append(match)
                        } else {
                            unmatched.append(wanted)
                        }
                    }
                    if !unmatched.isEmpty {
                        if variantScrollAttempts < 2 {
                            variantScrollAttempts += 1
                            onProgress(.running, "Đang cuộn bảng phân loại để tìm '\(unmatched.joined(separator: ", "))'...")
                            await drag(from: CGPoint(x: 0.5, y: 0.72), to: CGPoint(x: 0.5, y: 0.45), duration: 0.16)
                            markAction()
                            continue
                        }
                        return makeAudit(task, "VariantGuard", .blockedByRule, "Không tìm thấy phân loại '\(unmatched.joined(separator: ", "))' trên bảng chọn — đã dừng, không đặt sai phân loại.")
                    }
                    // Shopee pre-selects a chip; tapping a selected chip DESELECTS it. Only tap chips not yet highlighted.
                    let needTap = matches.filter { !(probe?.isHighlighted($0) ?? false) }
                    if !needTap.isEmpty {
                        if variantTapRounds >= 2 {
                            return makeAudit(task, "VariantGuard", .blockedByRule, "Đã chạm nhưng không xác nhận được phân loại '\(needTap.map(\.text).joined(separator: ", "))' được chọn — đã dừng.")
                        }
                        variantTapRounds += 1
                        for match in needTap {
                            onProgress(.running, "Đang chọn đúng phân loại '\(match.text)'...")
                            await tap(normalized: match.center)
                            await sleepSeconds(0.15)
                        }
                        markAction()
                        continue // re-read: the selection must now be highlighted
                    }
                }
                if let confirmCTA = ShopeeVariantMatcher.bottomBarButton(in: accurate.boxes, keywords: ["mua voi voucher", "mua ngay", "xac nhan"]) {
                    onProgress(.running, "Phân loại đúng — xác nhận '\(confirmCTA.text)'...")
                    await tap(normalized: confirmCTA.center)
                    markAction()
                    pending = await awaitTransition(from: .variantSheet, timeout: 2.5)
                }

            case .cartScreen:
                if let buyCart = ShopeeVariantMatcher.bottomBarButton(in: obs.boxes, keywords: ["mua hang"]) {
                    onProgress(.running, "Đang chuyển từ Giỏ hàng sang Thanh toán...")
                    await tap(normalized: buyCart.center)
                    markAction()
                    pending = await awaitTransition(from: .cartScreen, timeout: 2.0)
                }

            case .voucherSheet:
                // The sheet slides in first and loads its voucher list afterwards: wait until the cards are there
                // ("Lựa chọn tốt nhất" tags or "Đơn tối thiểu" lines), up to 4 s, before deciding anything.
                await sleepSeconds(0.35)
                var accurate = await observe(fast: false, after: since() + 0.3)
                let listDeadline = uptime + 4
                func listLoaded(_ o: Observation) -> Bool {
                    o.boxes.contains { $0.folded.contains("lua chon tot nhat") || $0.folded.contains("don toi thieu") || $0.folded.contains("giam toi da") }
                }
                while accurate.kind == .voucherSheet, !listLoaded(accurate), uptime < listDeadline {
                    await sleepSeconds(0.3)
                    accurate = await observe(fast: false, after: uptime - 0.05)
                }
                trace("voucher sheet loaded=\(listLoaded(accurate)) boxes=\(accurate.boxes.count)")
                guard accurate.kind == .voucherSheet else { pending = accurate; continue }
                let probe = accurate.image.flatMap { ShopeePixelProbe($0) }
                let ticks = probe?.selectionMarkerYs(top: 0.12, bottom: 0.86) ?? []
                trace("voucher ticks=\(ticks.map { String(format: "%.3f", $0) }) tags=\(accurate.boxes.filter { $0.folded.contains("lua chon tot nhat") }.map { String(format: "%.3f", $0.center.y) })")
                // Each section tags its best voucher with "Lựa chọn tốt nhất"; the card sits just below the tag.
                // Shopee usually pre-selects it — tapping a ticked card would DESELECT it, so only tap unticked ones.
                let bestTags = accurate.boxes.filter { $0.folded.contains("lua chon tot nhat") && $0.center.y < 0.84 }
                let untickedBest = bestTags.filter { tag in !ticks.contains { $0 > tag.center.y && $0 < tag.center.y + 0.12 } }
                if !untickedBest.isEmpty && voucherPickRounds < 2 {
                    voucherPickRounds += 1
                    for tag in untickedBest {
                        onProgress(.running, "Đang chọn voucher 'Lựa chọn tốt nhất'...")
                        await tap(normalized: CGPoint(x: 0.5, y: tag.center.y + 0.055))
                        await sleepSeconds(0.25)
                    }
                    markAction()
                    continue // re-read: the best vouchers must now be ticked
                }
                let summary = accurate.boxes.first { $0.folded.contains("voucher da duoc chon") || $0.folded.contains("da ap dung") }?.text ?? ""
                voucherNote = "Voucher: \(bestTags.count) mục 'Lựa chọn tốt nhất' đã chọn\(summary.isEmpty ? "" : " — \(summary)")"
                if let okBtn = ShopeeVariantMatcher.bottomBarButton(in: accurate.boxes, keywords: ["dong y", "ok"]) {
                    didCheckVoucherSheet = true // done only once the selection was confirmed
                    onProgress(.running, "Đã chọn voucher tốt nhất\(summary.isEmpty ? "" : " (\(summary))") → Đồng ý...")
                    await tap(normalized: okBtn.center)
                    markAction()
                    pending = await awaitTransition(from: .voucherSheet, timeout: 2.5)
                }

            case .paymentSheet:
                didSwitchPayment = true
                let accurate = await observe(fast: false, after: since())
                if task.rules.allowedPaymentMethods.contains(.cod),
                   let codRow = accurate.boxes.first(where: { $0.folded.contains("thanh toan khi nhan hang") }) {
                    onProgress(.running, "Đang chuyển phương thức sang Thanh toán khi nhận hàng (COD)...")
                    await tap(normalized: codRow.center)
                    await sleepSeconds(0.2)
                }
                if let okBtn = ShopeeVariantMatcher.bottomBarButton(in: accurate.boxes, keywords: ["dong y", "xac nhan", "ok"]) {
                    await tap(normalized: okBtn.center)
                    markAction()
                    pending = await awaitTransition(from: .paymentSheet, timeout: 2.0)
                }

            case .checkoutScreen:
                unknownStreak = 0
                // Read the whole checkout (it is taller than the screen): top → payment → "Chi tiết thanh toán".
                let needsDetail = Self.rulesNeedDetailLines(task.rules)
                var quickRead: (pages: [CheckoutPageRead], last: Observation)?
                if didCheckVoucherSheet, let top = cachedTopPage {
                    let cur = await observe(fast: false, after: since())
                    guard cur.kind == .checkoutScreen, let img = cur.image, let probe = ShopeePixelProbe(img) else { pending = cur; continue }
                    let hasPayment = cur.boxes.contains { $0.folded.contains("phuong thuc thanh toan") }
                    let hasDetail = cur.boxes.contains { $0.folded.contains("tong thanh toan") && $0.center.y < 0.86 }
                    if hasPayment && (hasDetail || !needsDetail) {
                        quickRead = ([top, probe.checkoutPage(cur.boxes, image: img)], cur)
                        onProgress(.running, "Đọc nhanh tổng & thanh toán sau khi chọn mã (giữ phần đầu trang đã đọc)...")
                    }
                }
                if quickRead == nil {
                    onProgress(.running, "Đang đọc toàn bộ trang Thanh toán & kiểm tra Rule...")
                }
                let readResult: CheckoutRead
                if let quickRead {
                    readResult = .pages(quickRead)
                } else {
                    readResult = await readCheckoutPages(needsDetailLines: needsDetail, openVoucherSheet: !didCheckVoucherSheet && voucherSheetOpens < 2)
                }
                guard case let .pages(read) = readResult else {
                    if case let .openedVoucherSheet(pagesSoFar) = readResult {
                        cachedTopPage = pagesSoFar.first
                        voucherSheetOpens += 1
                        onProgress(.running, "Đang mở Shopee Voucher để chọn 'Lựa chọn tốt nhất'...")
                        markAction()
                        pending = await awaitTransition(from: .checkoutScreen, timeout: 2.5)
                    }
                    continue
                }
                let snapA = ShopeeOCRCheckoutParser.parse(pages: read.pages)
                // Second read of the final position must agree (totals recalculate asynchronously).
                await sleepSeconds(0.15)
                let second = await observe(fast: false, after: read.last.frameUptime)
                guard second.kind == .checkoutScreen, let img2 = second.image, let probe2 = ShopeePixelProbe(img2) else { pending = second; continue }
                var pages2 = read.pages
                pages2[pages2.count - 1] = probe2.checkoutPage(second.boxes, image: img2)
                let snapshot = ShopeeOCRCheckoutParser.parse(pages: pages2)
                guard ShopeeCheckoutStability.isStable(snapA, snapshot) else {
                    unstableReads += 1
                    if unstableReads >= 4 {
                        return makeAudit(task, "StabilityGuard", .blockedByRule, "Tổng thanh toán thay đổi liên tục / không đọc được ổn định — đã chặn đặt hàng.", total: snapshot.finalTotal)
                    }
                    continue
                }

                if !didSwitchPayment &&
                    task.rules.allowedPaymentMethods == [.cod] &&
                    snapshot.paymentMethod != .cod {
                    didSwitchPayment = true
                    if let codRow = second.boxes.first(where: { $0.folded.contains("thanh toan khi nhan hang") && $0.center.y < 0.86 }) {
                        onProgress(.running, "Đang chọn Thanh toán khi nhận hàng (COD)...")
                        await tap(normalized: codRow.center)
                        markAction()
                        await sleepSeconds(0.5)
                        continue
                    }
                    if let label = second.boxes.first(where: { $0.folded.contains("phuong thuc thanh toan") }),
                       let seeAll = second.boxes.first(where: { $0.folded.contains("xem tat ca") && abs($0.center.y - label.center.y) < 0.02 }) {
                        onProgress(.running, "Phương thức hiện tại không phải COD — đang mở danh sách để chọn COD...")
                        await tap(normalized: seeAll.center)
                        markAction()
                        pending = await awaitTransition(from: .checkoutScreen, timeout: 2.0)
                        continue
                    }
                }

                let report = CheckoutRuleEngine.evaluate(
                    snapshot: snapshot,
                    rules: task.rules,
                    expectedVariants: task.selectedVariants,
                    cancelled: Task.isCancelled
                )

                if let total = snapshot.finalTotal {
                    if let prev = lastSeenTotal, prev != total {
                        log(total < prev ? .success : .warning, "Giá thay đổi: \(ShopeeCoreText.formatMoney(prev)) → \(ShopeeCoreText.formatMoney(total))")
                    }
                    lastSeenTotal = total
                }

                // Price-only failure: go back, refresh, buy again and re-pick the best vouchers.
                if !report.passed, report.onlyPriceViolations,
                   priceRetries < task.rules.effectivePriceRetryLimit,
                   PrecisionClock.shared.now() < hardDeadline, !Task.isCancelled {
                    priceRetries += 1
                    onProgress(.running, "Chưa đạt (\(report.violationMessages.joined(separator: "; "))) — làm mới & chọn lại mã (lần \(priceRetries)/\(task.rules.effectivePriceRetryLimit))...")
                    // Fresh checkout next time: voucher sheet must be opened and re-picked again.
                    didCheckVoucherSheet = false
                    voucherSheetOpens = 0
                    voucherPickRounds = 0
                    variantTapRounds = 0
                    unstableReads = 0
                    cachedTopPage = nil
                    refreshBeforeRebuy = true
                    // Each retry gets time to complete (≈ back + refresh + buy + checkout + vouchers).
                    deadline = min(hardDeadline, max(deadline, PrecisionClock.shared.now().addingTimeInterval(20)))
                    await tap(normalized: CGPoint(x: 0.06, y: 0.065)) // checkout "←" back to the product page
                    markAction()
                    pending = await awaitTransition(from: .checkoutScreen, timeout: 2.5)
                    continue
                }

                if !report.passed {
                    if priceRetries > 0 { log(.warning, "Đã thử làm mới & chọn lại mã \(priceRetries) lần — giá vẫn chưa đạt.") }
                    return makeAudit(
                        task, "RuleGuard (WDA)", .blockedByRule,
                        "Đã chặn đặt hàng trên App Shopee vì vi phạm \(report.violations.count) quy tắc an toàn. \(voucherNote).",
                        total: snapshot.finalTotal, violations: report.violationMessages
                    )
                }

                if !report.permitsFinalOrder {
                    return makeAudit(
                        task, "DryRun (WDA)", .dryRunPassed,
                        "Chạy thử ĐẠT tất cả Rule — đã dừng ngay trước nút Đặt hàng. \(voucherNote). \(timingSummary(task: task, buyTappedAt: buyTappedAt, runStart: runStart))",
                        total: snapshot.finalTotal
                    )
                }

                guard let placeOrderBtn = ShopeeVariantMatcher.bottomBarButton(in: second.boxes, keywords: ["dat hang", "dat mua"]) else {
                    continue
                }
                // Hard stop, independent of the rule engine: a dry run can never reach the "Đặt hàng" tap.
                guard !task.rules.dryRun else {
                    return makeAudit(task, "DryRun (WDA)", .dryRunPassed, "Chạy thử — dừng trước nút Đặt hàng.", total: snapshot.finalTotal)
                }
                onProgress(.running, "Đạt 100% Rule — đang bấm ĐẶT HÀNG!")
                let delivered = await tap(normalized: placeOrderBtn.center)
                let orderTappedAt = PrecisionClock.shared.now()
                markAction()
                // From here on we NEVER tap "Đặt hàng" again, whatever happens.
                return await confirmOrder(task: task, total: snapshot.finalTotal, delivered: delivered, buyTappedAt: buyTappedAt, orderTappedAt: orderTappedAt, runStart: runStart)

            case .unknown:
                if obs.boxes.isEmpty, transport == .webDriverAgent {
                    // Black frame = display went to sleep. A synthetic drag does not reset iOS's idle timer; a tap does.
                    await tapStatusBar()
                    await sleepSeconds(0.3)
                    markAction()
                    continue
                }
                unknownStreak += 1
                if unknownStreak % 8 == 0, transport == .webDriverAgent, let deepLink {
                    onProgress(.running, "Màn hình chưa nhận diện được — đang mở lại sản phẩm...")
                    _ = await wda.openURL(deepLink)
                    markAction()
                } else {
                    await sleepSeconds(0.08)
                }
            }
        }

        if Task.isCancelled { return makeAudit(task, "Cancelled", .stopped, "Đã dừng bởi người dùng.") }
        return makeAudit(task, "Timeout", .failed, "Hết thời gian săn (\(Int(HuntSchedulePolicy.huntWindowAfterSale))s sau giờ mở bán).")
    }

    /// Scrolls the checkout from the top until both the payment section and the payment detail lines were seen.
    /// The bottom bar always shows the final total; the "Chi tiết thanh toán" lines are only needed for
    /// discount / shipping / voucher-slot rules.
    static func rulesNeedDetailLines(_ r: CheckoutRuleSet) -> Bool {
        (r.minDiscountAmount ?? 0) > 0 || (r.minDiscountPercent ?? 0) > 0 || r.maxShippingFee != nil || !r.requiredVoucherSlots.isEmpty
    }

    private enum CheckoutRead {
        case pages((pages: [CheckoutPageRead], last: Observation))
        case openedVoucherSheet([CheckoutPageRead])
        case failed
    }

    private func readCheckoutPages(needsDetailLines: Bool = true, openVoucherSheet: Bool = false, maxScrolls: Int = 3) async -> CheckoutRead {
        await tapStatusBar() // scroll to top: quantity/variant/address live there
        await sleepSeconds(0.3)
        var obs = await observe(fast: false, after: uptime - 0.05)
        var pages: [CheckoutPageRead] = []
        for i in 0...maxScrolls {
            if obs.boxes.isEmpty { // transient black frame right after a scroll
                await sleepSeconds(0.4)
                obs = await observe(fast: false, after: uptime)
            }
            guard obs.kind == .checkoutScreen, let img = obs.image, let probe = ShopeePixelProbe(img) else { return .failed }
            trace("checkout page \(i): voucherRow=\(obs.boxes.contains { $0.folded.contains("shopee voucher") }) payment=\(obs.boxes.contains { $0.folded.contains("phuong thuc thanh toan") }) open=\(openVoucherSheet)")
            if openVoucherSheet, obs.boxes.contains(where: { $0.folded.contains("shopee voucher") && $0.center.y > 0.1 && $0.center.y < 0.86 }) {
                // A tap while the list is still coasting only stops the scroll (measured on device):
                // wait for it to settle, re-locate the row, then tap.
                await sleepSeconds(0.35)
                let settled = await observe(fast: false, after: uptime - 0.05)
                if let row = settled.boxes.first(where: { $0.folded.contains("shopee voucher") && $0.center.y > 0.1 && $0.center.y < 0.86 }) {
                    await tap(normalized: CGPoint(x: 0.5, y: row.center.y))
                    return .openedVoucherSheet(pages)
                }
            }
            pages.append(probe.checkoutPage(obs.boxes, image: img))
            let seenPayment = pages.contains { $0.boxes.contains { $0.folded.contains("phuong thuc thanh toan") } }
            let atDetail = obs.boxes.contains { $0.folded.contains("tong thanh toan") && $0.center.y < 0.86 }
            if (seenPayment && (atDetail || !needsDetailLines)) || i == maxScrolls { break }
            // Slow drag = little momentum, so the page is (almost) still when we read and tap it.
            await drag(from: CGPoint(x: 0.5, y: 0.70), to: CGPoint(x: 0.5, y: 0.25), duration: 0.6)
            let t = uptime
            await sleepSeconds(0.35)
            obs = await observe(fast: false, after: t + 0.3)
        }
        return .pages((pages, obs))
    }

    private func confirmOrder(task: HuntTaskItem, total: Int?, delivered: Bool, buyTappedAt: Date?, orderTappedAt: Date, runStart: Date) async -> HuntAuditEntry {
        let deadline = uptime + 6
        var since = uptime
        while uptime < deadline {
            let obs = await observe(fast: true, after: since)
            since = obs.frameUptime
            switch obs.kind {
            case .orderSuccess:
                return makeAudit(task, "PlaceOrder (WDA)", .done, "Đặt hàng THÀNH CÔNG! \(timingSummary(task: task, buyTappedAt: buyTappedAt, orderTappedAt: orderTappedAt, runStart: runStart))", total: total)
            case .captchaOrVerify:
                return makeAudit(task, "PlaceOrder (WDA)", .needsUserAction, "Đã bấm Đặt hàng, Shopee yêu cầu xác minh — hãy hoàn tất trên iPhone.", total: total)
            default:
                continue
            }
        }
        let note = delivered ? "Đã bấm Đặt hàng" : "Lệnh bấm Đặt hàng không phản hồi"
        return makeAudit(task, "PlaceOrder (WDA)", .needsUserAction, "\(note) nhưng CHƯA thấy màn hình thành công — kiểm tra Đơn mua trên iPhone, KHÔNG bấm lại để tránh đặt trùng.", total: total)
    }

    private func timingSummary(task: HuntTaskItem, buyTappedAt: Date?, orderTappedAt: Date? = nil, runStart: Date) -> String {
        var parts: [String] = []
        if let buyTappedAt {
            parts.append("Chạm Mua: \(Int(buyTappedAt.timeIntervalSince(task.saleTime) * 1000)) ms sau giờ mở bán")
        }
        if let orderTappedAt {
            parts.append("Đặt hàng: \(Int(orderTappedAt.timeIntervalSince(task.saleTime) * 1000)) ms sau giờ mở bán")
        }
        parts.append("tổng \(Int(Date().timeIntervalSince(runStart) * 1000)) ms")
        if let u = PrecisionClock.shared.lastUncertaintyMilliseconds { parts.append("sai số đồng hồ ±\(u) ms") }
        return "(" + parts.joined(separator: " · ") + ")"
    }

    // MARK: - Observation

    private func observe(fast: Bool, after since: TimeInterval) async -> Observation {
        let t0 = uptime
        var image: CGImage?
        var frameUptime = t0
        if (fast || isWiFiEndpoint), transport == .webDriverAgent, mjpeg.isLive,
           let frame = await mjpeg.frame(after: since, timeout: fast ? 0.6 : 1.0) {
            image = frame.image
            frameUptime = frame.uptime
        }
        if image == nil {
            frameUptime = uptime
            image = await captureFullScreenshot()
        }
        guard let image else { return Observation(kind: .unknown, boxes: [], frameUptime: frameUptime, image: nil) }
        let boxes = await ShopeeVisionOCR.recognize(image, accurate: !fast)
        if fast { lastObserveMs = Int((uptime - t0) * 1000) }
        let kind = ShopeeScreenClassifier.classify(boxes)
        if kind != lastLoggedKind {
            lastLoggedKind = kind
            log(kind == .captchaOrVerify ? .warning : .screen, "Màn hình: \(kind.displayName) (\(fast ? "nhanh" : "chính xác") \(Int((uptime - t0) * 1000)) ms)")
        }
        trace("observe \(fast ? "fast" : "accurate") \(image.width)x\(image.height) \(Int((uptime - t0) * 1000))ms -> \(kind.rawValue) [\(boxes.count) boxes]")
        return Observation(kind: kind, boxes: boxes, frameUptime: frameUptime, image: image)
    }

    /// Polls fresh frames until the screen leaves `kind` (ignoring transient unknown frames).
    private func awaitTransition(from kind: ShopeeAppScreenKind, timeout: TimeInterval) async -> Observation? {
        let deadline = uptime + timeout
        var since = uptime
        while uptime < deadline, !Task.isCancelled {
            let obs = await observe(fast: true, after: since)
            since = obs.frameUptime
            if obs.kind != kind && obs.kind != .unknown { return obs }
        }
        return nil
    }

    /// After a refresh, watch only the bottom bar (AX tree or cropped OCR) for the buy CTA.
    private func waitForBuyCTA(after since: TimeInterval, timeout: TimeInterval) async -> (point: CGPoint, label: String)? {
        let deadline = uptime + timeout
        var last = since
        while uptime < deadline, !Task.isCancelled {
            var image: CGImage?
            if transport == .webDriverAgent, mjpeg.isLive, let f = await mjpeg.frame(after: last, timeout: 0.3) {
                image = f.image
                last = f.uptime
            } else if !mjpeg.isLive {
                image = await captureFullScreenshot()
            }
            guard let image else { continue }
            let bottom = await ShopeeVisionOCR.recognize(image, accurate: false, crop: CGRect(x: 0, y: 0.76, width: 1, height: 0.24))
            if let cta = ShopeeVariantMatcher.bottomBarButton(in: bottom, keywords: Self.buyKeywords) {
                return (cta.center, cta.text)
            }
        }
        return nil
    }

    private func dismissPopup(in boxes: [ScreenTextBox]) async {
        if let dismiss = boxes.first(where: { ["bo qua", "de sau", "khong, cam on", "cap nhat sau"].contains($0.folded) }) {
            await tap(normalized: dismiss.center)
        }
    }

    // MARK: - Capture & gestures

    private func captureFullScreenshot() async -> CGImage? {
        switch transport {
        case .webDriverAgent:
            guard let data = await wda.screenshotPNG(),
                  let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(src, 0, nil)
        }
    }

    @discardableResult
    private func tap(normalized point: CGPoint) async -> Bool {
        lastTouchUptime = uptime
        log(.action, String(format: "Chạm (%.2f, %.2f)", point.x, point.y))
        switch transport {
        case .webDriverAgent:
            return await wda.tap(normalized: point)
        }
    }

    private func pullToRefresh() async {
        await drag(from: CGPoint(x: 0.5, y: 0.28), to: CGPoint(x: 0.5, y: 0.72), duration: 0.16)
    }

    private func drag(from start: CGPoint, to end: CGPoint, duration: Double) async {
        // Not counted as keep-awake activity: measured on device, synthetic drags do not reset auto-lock.
        trace(String(format: "drag (%.2f,%.2f)->(%.2f,%.2f)", start.x, start.y, end.x, end.y))
        switch transport {
        case .webDriverAgent:
            _ = await wda.drag(from: start, to: end, duration: duration)
        }
    }

    // MARK: - Timing

    /// Sleeps until `target` on the server clock with ~10 ms precision (coarse sleeps, then short ones).
    private func waitUntil(_ target: Date, keepAwake: Bool = false) async {
        while !Task.isCancelled {
            let s = PrecisionClock.shared.secondsUntil(target)
            if s <= 0 { return }
            if keepAwake && s > 2 { await nudgeAwakeIfIdle() }
            await sleepSeconds(s > 0.5 ? min(1.0, s - 0.25) : min(s, 0.01))
        }
    }

    // MARK: - Keep the iPhone awake

    /// iOS cannot keep the screen on for another app (Shopee is frontmost), so while waiting we send a real
    /// touch every ~20 s. Tapping the status bar only scrolls the current view to the top: harmless on the
    /// product page and resets the auto-lock idle timer.
    private func nudgeAwakeIfIdle() async {
        guard transport == .webDriverAgent, uptime - lastTouchUptime > Self.keepAwakeInterval else { return }
        await tapStatusBar()
    }

    /// Public keep-awake hook for the WDA manager's idle loop (no-op if a touch happened recently).
    func keepAwakeTick() async {
        guard transport == .webDriverAgent else { return }
        if !(await wda.status()) { return }
        await nudgeAwakeIfIdle()
    }

    private func tapStatusBar() async {
        _ = await tap(normalized: CGPoint(x: 0.22, y: 0.015))
    }

    private func ensureUnlocked() async -> PrepareFailure? {
        guard transport == .webDriverAgent, await wda.isLocked() == true else { return nil }
        _ = await wda.unlock()
        await sleepSeconds(0.8)
        if await wda.isLocked() == true {
            return PrepareFailure(status: .needsUserAction, message: "iPhone đã tự khoá trong lúc chờ — hãy mở khoá và đặt Tự động khoá = Không bao giờ khi săn.")
        }
        return nil
    }

    private func sleepSeconds(_ s: Double) async {
        guard s > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000))
    }

    private func makeAudit(
        _ task: HuntTaskItem,
        _ phase: String,
        _ outcome: HuntRunStatus,
        _ message: String,
        total: Int? = nil,
        violations: [String] = []
    ) -> HuntAuditEntry {
        let kind: LogLine.Kind
        switch outcome {
        case .done, .dryRunPassed: kind = .success
        case .blockedByRule, .needsUserAction, .stopped: kind = .warning
        default: kind = .error
        }
        log(kind, (kind == .success ? "✔ " : kind == .warning ? "■ " : "✖ ") + message)
        for v in violations { log(.warning, "   · \(v)") }
        return HuntAuditEntry(
            taskID: task.id,
            taskTitle: task.title.isEmpty ? task.productURL : task.title,
            phase: phase,
            outcome: outcome,
            message: message,
            observedTotal: total,
            ruleViolations: violations
        )
    }
}

extension ShopeeAppScreenKind {
    var displayName: String {
        switch self {
        case .captchaOrVerify: return "Xác minh / Captcha"
        case .orderSuccess: return "Đặt hàng thành công"
        case .voucherSheet: return "Bảng chọn Shopee Voucher"
        case .paymentSheet: return "Chọn phương thức thanh toán"
        case .checkoutScreen: return "Thanh toán (checkout)"
        case .variantSheet: return "Bảng chọn phân loại"
        case .cartScreen: return "Giỏ hàng"
        case .notOnSaleYet: return "Chưa mở bán"
        case .productDetail: return "Trang sản phẩm"
        case .splashOrPopup: return "Popup"
        case .unknown: return "Chưa nhận diện"
        }
    }
}
