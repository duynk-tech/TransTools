import AppKit
import SharedCore
import ShopeeCore
import SwiftUI

// MARK: - macOS Theme Tokens

private enum MacShopeeTheme {
    static let orange = Color(red: 1.0, green: 0.34, blue: 0.13)
    static let coral = Color(red: 0.93, green: 0.23, blue: 0.14)
    static let gold = Color(red: 1.0, green: 0.76, blue: 0.15)
    static let emerald = Color(red: 0.10, green: 0.68, blue: 0.42)
    static let indigo = Color(red: 0.35, green: 0.34, blue: 0.84)

    static let heroGradient = LinearGradient(
        colors: [
            Color(red: 1.00, green: 0.46, blue: 0.16),
            Color(red: 0.94, green: 0.26, blue: 0.14),
            Color(red: 0.82, green: 0.15, blue: 0.13)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static func slotColor(_ slot: VoucherSlot) -> Color {
        switch slot {
        case .shop: return orange
        case .platform: return coral
        case .freeship: return emerald
        }
    }

    static func slotIcon(_ slot: VoucherSlot) -> String {
        switch slot {
        case .shop: return "storefront.fill"
        case .platform: return "ticket.fill"
        case .freeship: return "shippingbox.fill"
        }
    }

    static func statusColor(_ status: HuntRunStatus) -> Color {
        switch status {
        case .done, .dryRunPassed: return emerald
        case .blockedByRule, .failed: return .red
        case .needsUserAction, .running, .preWarming, .claimingVoucher: return orange
        case .scheduled: return .blue
        case .stopped: return .secondary
        }
    }
}

enum MacNavSection: String, CaseIterable, Identifiable {
    case hunts = "Săn đơn"
    case voucherHunt = "Săn mã App Shopee"
    case syncAndAudit = "Cloud Sync & Nhật ký"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .hunts: return "bolt.circle.fill"
        case .voucherHunt: return "gift.fill"
        case .syncAndAudit: return "icloud.and.arrow.up.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .hunts: return "Hẹn giờ theo đồng hồ server Shopee, tối ưu mã và kiểm tra Rule trước khi đặt"
        case .voucherHunt: return "Tự mở màn hình Mã giảm giá trên iPhone và bấm Lưu đúng giờ 9h · 12h · 15h · 18h"
        case .syncAndAudit: return "Đồng bộ 2 chiều Mac ↔ iPhone qua Wi-Fi / 4G / 5G và nhật ký kiểm toán"
        }
    }
}

// MARK: - Root Split Layout (Pixel-Aligned Hidden Title Bar)

struct ShopeeMacRootView: View {
    @ObservedObject private var store = ShopeeMacStore.shared
    @ObservedObject private var remoteDriver = ShopeeRemoteiPhoneDriver.shared
    @ObservedObject private var wda = ShopeeWDAManager.shared
    @State private var showWDALogs = false

    enum TaskFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case waiting = "Chờ giờ"
        case done = "Hoàn tất"
        case blocked = "Bị chặn / Lỗi"
        case log = "Log"
        var id: String { rawValue }
    }

    @State private var selectedSection: MacNavSection = .hunts
    @State private var taskFilter: TaskFilter = .all
    @State private var editingTask: HuntTaskItem?
    @State private var showNewTaskSheet = false
    @State private var urlInput = "https://shopee.vn"
    @State private var toast = ""

    private var filteredTasks: [HuntTaskItem] {
        switch taskFilter {
        case .all: return store.tasks
        case .waiting: return store.tasks.filter { $0.status == .scheduled || $0.status == .running || $0.status == .preWarming || $0.status == .claimingVoucher }
        case .done: return store.tasks.filter { $0.status == .done || $0.status == .dryRunPassed }
        case .blocked: return store.tasks.filter { $0.status == .blockedByRule || $0.status == .failed || $0.status == .needsUserAction || $0.status == .stopped }
        case .log: return []
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebarView
                .frame(width: 232)
                .background(.ultraThinMaterial)

            Divider()

            VStack(spacing: 0) {
                unifiedHeaderBar
                Divider()
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(TransToolsTheme.background)
        }
        .ignoresSafeArea(.container, edges: .top)
        .tint(MacShopeeTheme.orange)
        .sheet(isPresented: $showNewTaskSheet) {
            MacTaskEditorSheet(item: HuntTaskItem(productURL: "")) { saved in
                store.upsertTask(saved)
            }
        }
        .sheet(item: $editingTask) { item in
            MacTaskEditorSheet(item: item) { saved in
                store.upsertTask(saved)
            }
        }
    }

    // MARK: - Sidebar

    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Space for macOS traffic lights + drag region
            Color.clear
                .frame(height: 36)
                .background(WindowDragGestureView())

            // Brand Title Row
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(MacShopeeTheme.heroGradient)
                        .frame(width: 32, height: 32)
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Săn Shopee")
                        .font(.system(size: 14, weight: .bold))
                    Text("Mac + iPhone Sync")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 16)

            // Navigation Items
            VStack(spacing: 4) {
                ForEach(MacNavSection.allCases) { section in
                    let isSelected = selectedSection == section
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            selectedSection = section
                        }
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: section.icon)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(isSelected ? .white : MacShopeeTheme.orange)
                                .frame(width: 20)
                            Text(section.rawValue)
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .white : .primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if let count = badgeCount(for: section), count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                    .foregroundStyle(isSelected ? MacShopeeTheme.orange : .secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(isSelected ? .white : Color.primary.opacity(0.08), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? MacShopeeTheme.orange : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            // Bottom System & Cloud Sync Footer Card
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.caption)
                        .foregroundStyle(store.clockSynced ? MacShopeeTheme.emerald : .secondary)
                    Text(store.clockRTTms.map { "Server RTT: \($0) ms" } ?? "Chưa đồng bộ giờ")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Task { await store.syncServerClock() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Đồng bộ lại giờ server Shopee")
                }

                Button {
                    Task { await store.syncWithCloudNow() }
                } label: {
                    HStack(spacing: 6) {
                        if store.isSyncingCloud {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "icloud.and.arrow.up")
                                .font(.caption.weight(.semibold))
                        }
                        Text(store.isSyncingCloud ? "Đang đồng bộ..." : "Cloud Sync ngay")
                            .font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: store.syncConfig.isConfigured, tint: MacShopeeTheme.indigo, height: 28))
                .disabled(!store.syncConfig.isConfigured || store.isSyncingCloud)
            }
            .padding(12)
            .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
            .padding(12)
        }
    }

    private func badgeCount(for section: MacNavSection) -> Int? {
        switch section {
        case .hunts: return store.tasks.filter { $0.enabled && $0.status == .scheduled }.count
        case .voucherHunt: return store.voucherPlan.enabled ? store.voucherPlan.dropMinutes.count : nil
        case .syncAndAudit: return store.auditLogs.count
        }
    }

    // MARK: - Unified Fixed-Height Header Bar (58pt, Zero Alignment Drift)

    private var unifiedHeaderBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(selectedSection.rawValue)
                    .font(.system(size: 16, weight: .bold))
                Text(selectedSection.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            switch selectedSection {
            case .hunts:
                Button {
                    pasteLinkFromClipboard()
                } label: {
                    Label("Dán link", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(TransToolsActionButtonStyle(height: 30))

                Button {
                    showNewTaskSheet = true
                } label: {
                    Label("Thêm đơn", systemImage: "plus")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: MacShopeeTheme.orange, height: 30))

            case .voucherHunt:
                if store.voucherHuntRunning {
                    Button(role: .destructive) { store.stopVoucherHunt() } label: {
                        Label("Dừng săn mã", systemImage: "stop.circle.fill")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: .red, height: 30))
                } else {
                    Button { store.runVoucherHunt(drop: nil) } label: {
                        Label("Săn mã ngay (thử)", systemImage: "bolt.fill")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: MacShopeeTheme.orange, height: 30))
                }

            case .syncAndAudit:
                if !store.auditLogs.isEmpty {
                    Button(role: .destructive) {
                        store.auditLogs.removeAll()
                        store.saveAuditLogs()
                    } label: {
                        Label("Xóa nhật ký", systemImage: "trash")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: 30))
                }
                Button {
                    store.saveSyncConfig()
                    Task { await store.syncWithCloudNow() }
                } label: {
                    Label("Đồng bộ ngay", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: MacShopeeTheme.indigo, height: 30))
                .disabled(!store.syncConfig.isConfigured || store.isSyncingCloud)
            }
        }
        .padding(.horizontal, 24)
        .frame(height: 58)
        .background(TransToolsTheme.cardSurface.opacity(0.65))
        .background(WindowDragGestureView())
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selectedSection {
        case .hunts:
            huntsDetailView
        case .voucherHunt:
            MacVoucherHuntView()
        case .syncAndAudit:
            syncAndAuditView
        }
    }

    // MARK: - Section 1: Săn đơn

    private var huntsDetailView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heroCountdownBanner
                remotePhoneControlCard

                if !toast.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill").foregroundStyle(MacShopeeTheme.orange)
                        Text(toast).font(.caption.weight(.semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(MacShopeeTheme.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                // While a hunt runs, keep a one-line status + stop button visible; the full log lives in the "Log" tab.
                if store.runningTaskID != nil && taskFilter != .log {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(store.liveStatusMessage).font(.callout.weight(.medium)).lineLimit(1)
                        Spacer()
                        Button("Xem log") { taskFilter = .log }
                            .buttonStyle(TransToolsActionButtonStyle(height: 26))
                        Button("Dừng ngay", role: .destructive) { store.stopActiveRun() }
                            .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: .red, height: 26))
                    }
                    .padding(10)
                    .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                // Filter bar
                HStack(spacing: 8) {
                    ForEach(TaskFilter.allCases) { f in
                        let active = taskFilter == f
                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) { taskFilter = f }
                        } label: {
                            HStack(spacing: 5) {
                                if f == .log {
                                    Image(systemName: "terminal")
                                    if store.runningTaskID != nil || store.voucherHuntRunning {
                                        Circle().fill(Color.green).frame(width: 6, height: 6)
                                    }
                                }
                                Text(f.rawValue)
                            }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(active ? .white : .primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(active ? MacShopeeTheme.orange : TransToolsTheme.cardSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    if taskFilter != .log {
                        Text("\(filteredTasks.count) đơn")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if taskFilter == .log {
                    MacHuntTerminalView(
                        running: store.runningTaskID != nil || store.voucherHuntRunning,
                        onStop: { store.runningTaskID != nil ? store.stopActiveRun() : store.stopVoucherHunt() },
                        height: 460
                    )
                } else if filteredTasks.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "bolt.bag.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(MacShopeeTheme.orange.opacity(0.85))
                        Text("Chưa có đơn săn nào trong mục này")
                            .font(.headline)
                        Text("Bấm \"Thêm đơn\" hoặc \"Dán link\", rồi \"Đọc từ iPhone\" để lấy tên, giá và phân loại từ App Shopee.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredTasks) { task in
                            macTaskCard(task)
                        }
                    }
                }
            }
            .frame(maxWidth: 1080)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    private var heroCountdownBanner: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let now = PrecisionClock.shared.now()
            let next = store.tasks.filter { $0.enabled && $0.status == .scheduled && $0.saleTime > now }.min { $0.saleTime < $1.saleTime }
            let scheduledCount = store.tasks.filter { $0.enabled && $0.status == .scheduled }.count
            let savedToday = store.vouchers.filter { Calendar.current.isDateInToday($0.createdAt) }.count

            HStack(alignment: .center, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(MacShopeeTheme.gold)
                        Text(next == nil ? "ĐỒNG HỒ SERVER SHOPEE" : "ĐƠN SĂN SẮP TỚI")
                            .font(.system(size: 11, weight: .heavy))
                            .tracking(0.6)
                    }
                    .foregroundStyle(.white.opacity(0.92))

                    if let next {
                        Text(next.title.isEmpty ? next.productURL : next.title)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        HStack(spacing: 12) {
                            Text(formatCountdown(to: next.saleTime, now: now))
                                .font(.system(size: 28, weight: .heavy, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                            Text("Trần \(ShopeeCoreText.formatMoney(next.rules.maxTotal))")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(MacShopeeTheme.gold)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.22), in: Capsule())
                        }
                    } else {
                        Text(now.formatted(date: .omitted, time: .standard))
                            .font(.system(size: 30, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                        Text("Săn trên App Shopee iPhone qua WDA (cáp USB) · Điều khiển từ iPhone qua Wi-Fi")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.86))
                    }
                }

                Spacer(minLength: 16)

                HStack(spacing: 10) {
                    heroStatPill(value: "\(scheduledCount)", label: "Chờ săn")
                    heroStatPill(value: "\(savedToday)", label: "Mã lưu hôm nay")
                    heroStatPill(value: "\(store.auditLogs.count)", label: "Lượt chạy")
                }
            }
            .padding(20)
            .background(MacShopeeTheme.heroGradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: MacShopeeTheme.coral.opacity(0.22), radius: 12, x: 0, y: 6)
        }
    }

    private var remotePhoneControlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Label("Điều khiển App Shopee trên iPhone (WDA · 100% mã App-only)", systemImage: "iphone.radiowaves.left.and.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(MacShopeeTheme.orange)
                Spacer()
                HStack(spacing: 6) {
                    Circle()
                        .fill(wda.state == .running || remoteDriver.isConnected ? MacShopeeTheme.emerald : (wda.state == .starting ? MacShopeeTheme.gold : MacShopeeTheme.orange))
                        .frame(width: 8, height: 8)
                    Text(wda.state == .running ? "WDA Sẵn sàng" : wda.state.rawValue)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(wda.state == .running ? MacShopeeTheme.emerald : .secondary)
                }
            }

            HStack(spacing: 10) {
                if !wda.devices.isEmpty {
                    Picker("iPhone", selection: $wda.selectedUDID) {
                        ForEach(wda.devices) { dev in
                            Text("\(dev.name) · \(dev.model) (\(dev.state))").tag(dev.udid)
                        }
                    }
                    .frame(maxWidth: 320)
                } else {
                    TextField("UDID iPhone", text: $wda.selectedUDID)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 240)
                }

                Button {
                    Task { await wda.refreshDevices() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(TransToolsActionButtonStyle(height: 28))
                .help("Quét lại iPhone kết nối")

                if wda.state == .running || wda.state == .starting {
                    Button(role: .destructive) {
                        wda.stopWDA()
                    } label: {
                        Label("Dừng WDA", systemImage: "stop.circle.fill")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: .red, height: 28))
                } else {
                    Button {
                        remoteDriver.transport = .webDriverAgent
                        wda.startWDA()
                    } label: {
                        Label("Khởi động WDA (1 chạm)", systemImage: "play.circle.fill")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: MacShopeeTheme.orange, height: 28))
                }

                Button("Kiểm tra") {
                    Task {
                        if await wda.pingStatus() {
                            wda.state = .running
                            remoteDriver.isConnected = true
                            remoteDriver.wdaBaseURL = wda.activeEndpointURL
                            await wda.refreshPreviewSnapshot()
                        } else {
                            _ = await remoteDriver.checkConnection()
                        }
                    }
                }
                .buttonStyle(TransToolsActionButtonStyle(height: 28))

                Spacer()

                Button(showWDALogs ? "Ẩn log" : "Xem log WDA") {
                    showWDALogs.toggle()
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Text(wda.statusDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Label(remoteDriver.wdaBaseURL.contains("127.0.0.1") ? "WDA qua cáp USB" : "WDA qua Wi-Fi", systemImage: remoteDriver.wdaBaseURL.contains("127.0.0.1") ? "cable.connector" : "wifi")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(MacShopeeTheme.orange)
            }

            if showWDALogs && !wda.recentLogs.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(wda.recentLogs.suffix(15).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 110)
                .padding(8)
                .background(Color.black.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(14)
        .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(wda.state == .running ? MacShopeeTheme.emerald.opacity(0.45) : MacShopeeTheme.orange.opacity(0.24), lineWidth: 1)
        )
    }

    private func heroStatPill(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.weight(.heavy).monospacedDigit())
                .foregroundStyle(.white)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white.opacity(0.82))
        }
        .frame(width: 78, height: 56)
        .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func macTaskCard(_ task: HuntTaskItem) -> some View {
        let statusColor = MacShopeeTheme.statusColor(task.status)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                MacProductThumbnail(urlString: task.imageURL, size: 60)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .center, spacing: 8) {
                        Text(task.title.isEmpty ? task.productURL : task.title)
                            .font(.system(size: 14.5, weight: .bold))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        HStack(spacing: 4) {
                            Circle().fill(statusColor).frame(width: 6, height: 6)
                            Text(task.status.displayName)
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(statusColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(statusColor.opacity(0.13), in: Capsule())
                    }

                    HStack(spacing: 10) {
                        Label(task.saleTime.formatted(date: .abbreviated, time: .shortened), systemImage: "alarm")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !task.shopName.isEmpty {
                            Label(task.shopName, systemImage: "storefront")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if !task.selectedVariants.isEmpty {
                            Text("Phân loại: \(task.selectedVariants.joined(separator: " / "))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(MacShopeeTheme.indigo)
                                .lineLimit(1)
                        }
                    }

                    HStack(spacing: 6) {
                        macChip("Trần \(ShopeeCoreText.formatMoney(task.rules.maxTotal))", tint: MacShopeeTheme.orange)
                        if let minD = task.rules.minDiscountAmount, minD > 0 {
                            macChip("Giảm ≥ \(ShopeeCoreText.formatMoney(minD))", tint: MacShopeeTheme.emerald)
                        }
                        if let maxS = task.rules.maxShippingFee {
                            macChip(maxS == 0 ? "FreeShip" : "Ship ≤ \(ShopeeCoreText.formatMoney(maxS))", tint: MacShopeeTheme.emerald)
                        }
                        if task.rules.allowedPaymentMethods == [.cod] {
                            macChip("Chỉ COD", tint: .blue)
                        }
                        if task.rules.dryRun {
                            macChip("Chạy thử", tint: MacShopeeTheme.indigo)
                        }
                    }
                }
            }

            if !task.lastSummary.isEmpty {
                Text(task.lastSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack(spacing: 8) {
                Toggle("Bật lịch", isOn: Binding(
                    get: { task.enabled },
                    set: { enabled in
                        var updated = task
                        updated.enabled = enabled
                        store.upsertTask(updated)
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                Spacer()

                Button("Sửa Rule") { editingTask = task }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))

                Button("Chạy thử") {
                    store.runNow(taskID: task.id, forceDryRun: true)
                }
                .buttonStyle(TransToolsActionButtonStyle(height: 28))
                .disabled(store.runningTaskID == task.id)

                Button("Săn ngay") {
                    store.runNow(taskID: task.id, forceDryRun: false)
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: MacShopeeTheme.orange, height: 28))
                .disabled(store.runningTaskID == task.id)

                Button(role: .destructive) { store.deleteTask(id: task.id) } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(TransToolsActionButtonStyle(height: 28))
                .help("Xóa đơn săn")
            }
        }
        .padding(16)
        .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(store.runningTaskID == task.id ? MacShopeeTheme.orange : Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func macChip(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
    }

    // MARK: - Section 4: Cloud Sync & Nhật ký

    private var syncAndAuditView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                MacLANPairingCard()

                // Cloud Sync Card with clean aligned Grid
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Label("Cấu hình Cloud Sync (Mac ↔ iPhone · 4G/5G)", systemImage: "icloud.and.arrow.up.fill")
                            .font(.headline)
                            .foregroundStyle(MacShopeeTheme.indigo)
                        Spacer()
                        Toggle("Bật Cloud Sync", isOn: $store.syncConfig.enabled)
                            .toggleStyle(.switch)
                            .onChange(of: store.syncConfig.enabled) { _, _ in store.saveSyncConfig() }
                    }

                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                        GridRow {
                            Text("Dịch vụ")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .frame(width: 140, alignment: .trailing)
                            Picker("", selection: $store.syncConfig.provider) {
                                ForEach(CloudSyncProvider.allCases) { p in Text(p.displayName).tag(p) }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .onChange(of: store.syncConfig.provider) { _, _ in store.saveSyncConfig() }
                        }

                        if store.syncConfig.provider == .githubGist {
                            GridRow {
                                Text("GitHub Token")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 140, alignment: .trailing)
                                SecureField("Personal Access Token (quyền gist)", text: $store.syncConfig.token)
                                    .textFieldStyle(.roundedBorder)
                            }
                            GridRow {
                                Text("Gist ID")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 140, alignment: .trailing)
                                TextField("Để trống để tự tạo Private Gist mới", text: $store.syncConfig.gistID)
                                    .textFieldStyle(.roundedBorder)
                            }
                        } else {
                            GridRow {
                                Text("Endpoint URL")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 140, alignment: .trailing)
                                TextField("https://your-sync-api.up.railway.app/sync", text: $store.syncConfig.customURL)
                                    .textFieldStyle(.roundedBorder)
                            }
                            GridRow {
                                Text("Secret Token")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 140, alignment: .trailing)
                                SecureField("Bearer Token (tùy chọn)", text: $store.syncConfig.token)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }

                    HStack {
                        Toggle("Tự đồng bộ khi thêm/sửa đơn hoặc mã", isOn: $store.syncConfig.autoSyncOnChange)
                            .onChange(of: store.syncConfig.autoSyncOnChange) { _, _ in store.saveSyncConfig() }
                        Spacer()
                        Button("Lưu cấu hình") { store.saveSyncConfig() }
                            .buttonStyle(TransToolsActionButtonStyle(height: 28))
                    }

                    if !store.lastCloudSyncMessage.isEmpty {
                        Text(store.lastCloudSyncMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(18)
                .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(MacShopeeTheme.indigo.opacity(0.22), lineWidth: 1)
                )

                // Audit Logs
                VStack(alignment: .leading, spacing: 10) {
                    Text("Nhật ký kiểm toán (\(store.auditLogs.count))")
                        .font(.headline)

                    if store.auditLogs.isEmpty {
                        Text("Chưa có lượt chạy nào được ghi lại.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(store.auditLogs) { entry in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(entry.taskTitle).font(.subheadline.weight(.bold))
                                        Spacer()
                                        Text(entry.outcome.displayName)
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(MacShopeeTheme.statusColor(entry.outcome))
                                    }
                                    Text("[\(entry.phase)] \(entry.message)")
                                        .font(.caption)
                                    if let total = entry.observedTotal {
                                        Text("Tổng quan sát: \(ShopeeCoreText.formatMoney(total))")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(MacShopeeTheme.orange)
                                    }
                                    if !entry.ruleViolations.isEmpty {
                                        VStack(alignment: .leading, spacing: 3) {
                                            ForEach(entry.ruleViolations, id: \.self) { v in
                                                Text("• \(v)").font(.caption2).foregroundStyle(.red)
                                            }
                                        }
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                }
                                .padding(14)
                                .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 1080)
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    // MARK: - Actions

    private func pasteLinkFromClipboard() {
        if let raw = NSPasteboard.general.string(forType: .string),
           let url = ShopeeCoreLink.extractFirstShopeeURL(from: raw) {
            let ids = ShopeeCoreLink.productIDs(from: url)
            editingTask = HuntTaskItem(
                title: ShopeeCoreLink.titleFromSlug(of: url) ?? "",
                productURL: url,
                shopID: ids?.shopID ?? "",
                rules: CheckoutRuleSet(maxTotal: 200_000, dryRun: true)
            )
        } else {
            toast = "Clipboard chưa có link shopee.vn hoặc shp.ee hợp lệ."
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { toast = "" }
        }
    }

    private func formatCountdown(to target: Date, now: Date) -> String {
        let diff = max(0, Int(target.timeIntervalSince(now)))
        let h = diff / 3600
        let m = (diff % 3600) / 60
        let s = diff % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }
}

// MARK: - Product Thumbnail

// MARK: - Wi-Fi pairing card (iPhone app ↔ Mac runner)

private struct MacLANPairingCard: View {
    @ObservedObject private var lan = ShopeeLANServer.shared
    @ObservedObject private var wda = ShopeeWDAManager.shared
    @ObservedObject private var remoteDriver = ShopeeRemoteiPhoneDriver.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Kết nối iPhone qua Wi-Fi (điều khiển & tự động săn)", systemImage: "wifi")
                    .font(.headline)
                    .foregroundStyle(MacShopeeTheme.emerald)
                Spacer()
                Toggle("Bật", isOn: $lan.enabled)
                    .toggleStyle(.switch)
            }

            HStack(alignment: .firstTextBaseline, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mã ghép nối")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(lan.pairingCode)
                        .font(.system(size: 30, weight: .bold, design: .monospaced))
                        .textSelection(.enabled)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(lan.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(lan.connectedDevices.isEmpty ? "Chưa có iPhone nào kết nối" : "Đang kết nối: \(lan.connectedDevices.joined(separator: ", "))")
                        .font(.callout.weight(.semibold))
                    if !wda.lastKnowniPhoneIP.isEmpty {
                        Text("IP iPhone: \(wda.lastKnowniPhoneIP) · WDA: \(remoteDriver.wdaBaseURL)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Đổi mã") { lan.regeneratePairingCode() }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))
            }

            Toggle("Tự khởi động WebDriverAgent trước giờ săn (T-3 phút, qua cáp hoặc Wi-Fi)", isOn: $wda.autoStartWDA)
            Toggle("Giữ iPhone luôn sáng khi WDA chạy (chạm thanh trạng thái mỗi 20 giây)", isOn: $wda.keepScreenAwake)

            Text("Trên iPhone: mở app Săn Shopee → Cài đặt → Kết nối Mac qua Wi-Fi, nhập mã 6 số. Mac và iPhone phải cùng mạng Wi-Fi. Để WDA chạy không dây, iPhone cần được ghép với Xcode (Window → Devices → Connect via network) một lần bằng cáp. Trong lúc săn: mở khoá iPhone và đặt Tự động khoá = Không bao giờ.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(MacShopeeTheme.emerald.opacity(0.25), lineWidth: 1)
        )
    }
}

private struct MacProductThumbnail: View {
    let urlString: String
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
    }

    private var placeholder: some View {
        ZStack {
            MacShopeeTheme.orange.opacity(0.14)
            Image(systemName: "bag.fill")
                .font(.system(size: size * 0.36))
                .foregroundStyle(MacShopeeTheme.orange)
        }
    }
}

// MARK: - Mac Task & Rule Editor Sheet

private struct MacTaskEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var item: HuntTaskItem
    @State private var variantsText: String
    @State private var maxTotalText: String
    @State private var minDiscountText: String
    @State private var maxShipText: String
    @State private var addressKeyword: String
    @State private var requirePlatformVoucher: Bool
    @State private var requireFreeshipVoucher: Bool
    @State private var payment: PaymentChoice
    @State private var selectedByGroup: [String: String] = [:]
    @State private var isInspectingLink = false
    @State private var inspectStatus = ""
    @State private var readPrice: Int?
    @State private var showAdvanced: Bool
    let onSave: (HuntTaskItem) -> Void

    enum PaymentChoice: String, CaseIterable, Identifiable {
        case asShopee = "Giữ như trên Shopee"
        case codOnly = "Chỉ COD"
        case shopeePayOnly = "Chỉ ShopeePay / thẻ liên kết"
        var id: String { rawValue }

        var methods: Set<CheckoutPaymentMethod> {
            switch self {
            case .asShopee: return [.cod, .shopeePay, .bankTransfer, .creditCard, .sPayLater]
            case .codOnly: return [.cod]
            case .shopeePayOnly: return [.shopeePay]
            }
        }

        var help: String {
            switch self {
            case .asShopee: return "Không đổi phương thức đang chọn trong App Shopee."
            case .codOnly: return "Nếu Shopee đang chọn cách khác, app sẽ tự chuyển sang Thanh toán khi nhận hàng."
            case .shopeePayOnly: return "Chỉ đặt khi Shopee đang chọn ShopeePay (kể cả thẻ ngân hàng liên kết ví)."
            }
        }

        init(_ methods: Set<CheckoutPaymentMethod>) {
            if methods == [.cod] { self = .codOnly } else if methods == [.shopeePay] { self = .shopeePayOnly } else { self = .asShopee }
        }
    }

    init(item: HuntTaskItem, onSave: @escaping (HuntTaskItem) -> Void) {
        _item = State(initialValue: item)
        _variantsText = State(initialValue: item.selectedVariants.joined(separator: ", "))
        _maxTotalText = State(initialValue: item.rules.maxTotal > 0 ? ShopeeCoreText.formatMoney(item.rules.maxTotal).replacingOccurrences(of: "₫", with: "") : "")
        _minDiscountText = State(initialValue: item.rules.minDiscountAmount.map(String.init) ?? "")
        _maxShipText = State(initialValue: item.rules.maxShippingFee.map(String.init) ?? "")
        _addressKeyword = State(initialValue: item.rules.requiredAddressKeyword ?? "")
        _requirePlatformVoucher = State(initialValue: item.rules.requiredVoucherSlots.contains(.platform))
        _requireFreeshipVoucher = State(initialValue: item.rules.requiredVoucherSlots.contains(.freeship))
        _payment = State(initialValue: PaymentChoice(item.rules.allowedPaymentMethods))
        let r = item.rules
        _showAdvanced = State(initialValue: (r.minDiscountAmount ?? 0) > 0 || r.maxShippingFee != nil || r.requiredAddressKeyword != nil || r.expectedQuantity != 1 || !r.requiredVoucherSlots.isEmpty || r.allowShopeeCoins)
        var initialMap: [String: String] = [:]
        for g in item.availableVariantGroups {
            if let chosen = g.options.first(where: { item.selectedVariants.contains($0) }) { initialMap[g.id] = chosen }
        }
        _selectedByGroup = State(initialValue: initialMap)
        self.onSave = onSave
    }

    private var maxTotal: Int { Int(maxTotalText.filter(\.isNumber)) ?? 0 }
    private var chosenVariants: [String] {
        if !item.availableVariantGroups.isEmpty {
            return item.availableVariantGroups.compactMap { selectedByGroup[$0.id] }
        }
        return variantsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    private var missingVariant: Bool {
        item.availableVariantGroups.contains { selectedByGroup[$0.id] == nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    productStep
                    timeStep
                    ruleStep
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .frame(width: 600, height: 720)
        .background(TransToolsTheme.background)
        .task {
            if item.title.isEmpty, let slug = ShopeeCoreLink.titleFromSlug(of: item.productURL) { item.title = slug }
        }
    }

    // MARK: Header / footer

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Đơn săn").font(.title3.weight(.bold))
                Text("Chọn sản phẩm → giờ mở bán → điều kiện chốt đơn")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var summary: String {
        var parts: [String] = []
        parts.append(maxTotal > 0 ? "tổng ≤ \(ShopeeCoreText.formatMoney(maxTotal))" : "CHƯA đặt giá trần")
        if !chosenVariants.isEmpty { parts.append("đúng phân loại \(chosenVariants.joined(separator: ", "))") }
        parts.append("\(item.rules.expectedQuantity) sản phẩm")
        parts.append(payment == .asShopee ? "thanh toán như Shopee" : payment.rawValue.lowercased())
        if item.rules.effectivePriceRetryLimit > 0 { parts.append("giá chưa đạt thì làm mới & chọn lại mã tối đa \(item.rules.effectivePriceRetryLimit) lần") }
        if let d = Int(minDiscountText.filter(\.isNumber)), d > 0 { parts.append("giảm ≥ \(ShopeeCoreText.formatMoney(d))") }
        if let sfee = Int(maxShipText.filter(\.isNumber)) { parts.append(sfee == 0 ? "phải FreeShip" : "ship ≤ \(ShopeeCoreText.formatMoney(sfee))") }
        return "Sẽ đặt nếu: " + parts.joined(separator: " · ")
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(summary)
                .font(.callout.weight(.medium))
                .foregroundStyle(maxTotal > 0 ? Color.primary : Color.red)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if !item.rules.dryRun {
                    Label("SẼ ĐẶT HÀNG THẬT khi đạt điều kiện", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.bold)).foregroundStyle(.red)
                } else {
                    Label("Chạy thử: dừng trước nút Đặt hàng", systemImage: "checkmark.shield.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(MacShopeeTheme.emerald)
                }
                Spacer()
                Button("Hủy") { dismiss() }
                    .buttonStyle(TransToolsActionButtonStyle(height: 30))
                Button("Lưu đơn săn") { saveAndDismiss() }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: MacShopeeTheme.orange, height: 30))
                    .keyboardShortcut(.defaultAction)
                    .disabled(maxTotal <= 0 || item.productURL.trimmingCharacters(in: .whitespaces).isEmpty || missingVariant)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(TransToolsTheme.cardSurface)
    }

    // MARK: Step 1 – product

    private var productStep: some View {
        StepCard(number: 1, title: "Sản phẩm") {
            HStack(spacing: 8) {
                TextField("Dán link sản phẩm Shopee (shopee.vn hoặc shp.ee)", text: $item.productURL)
                    .textFieldStyle(.roundedBorder)
                Button {
                    Task { await inspectCurrentLink() }
                } label: {
                    HStack(spacing: 6) {
                        if isInspectingLink { ProgressView().controlSize(.small) } else { Image(systemName: "iphone") }
                        Text(isInspectingLink ? "Đang đọc..." : "Đọc từ iPhone")
                    }
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: MacShopeeTheme.indigo, height: 28))
                .disabled(isInspectingLink || item.productURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !inspectStatus.isEmpty {
                Text(inspectStatus).font(.caption).foregroundStyle(.secondary)
            }

            FieldRow(label: "Tên") {
                TextField("Tên sản phẩm", text: $item.title).textFieldStyle(.roundedBorder)
            }
            if let readPrice {
                FieldRow(label: "Giá đọc được") {
                    Text(ShopeeCoreText.formatMoney(readPrice)).font(.callout.weight(.semibold)).foregroundStyle(MacShopeeTheme.orange)
                }
            }

            if item.availableVariantGroups.isEmpty {
                FieldRow(label: "Phân loại", help: "Bấm \"Đọc từ iPhone\" để chọn bằng nút, hoặc gõ đúng chữ trên Shopee, cách nhau bằng dấu phẩy. Để trống nếu sản phẩm chỉ có 1 loại.") {
                    TextField("vd: Cửa trên, Size L", text: $variantsText).textFieldStyle(.roundedBorder)
                }
            } else {
                ForEach(item.availableVariantGroups) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        FlowLayout(spacing: 6) {
                            ForEach(group.options, id: \.self) { opt in
                                let on = selectedByGroup[group.id] == opt
                                Button(opt) { selectedByGroup[group.id] = opt }
                                    .buttonStyle(TransToolsActionButtonStyle(prominent: on, tint: MacShopeeTheme.orange, height: 26))
                            }
                        }
                    }
                }
                if missingVariant {
                    Text("Hãy chọn 1 phân loại trong mỗi nhóm.").font(.caption).foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: Step 2 – time

    private var timeStep: some View {
        StepCard(number: 2, title: "Giờ mở bán") {
            HStack {
                DatePicker("", selection: $item.saleTime)
                    .labelsHidden()
                Spacer()
            }
            HStack(spacing: 6) {
                Text("Nhanh:").font(.caption).foregroundStyle(.secondary)
                ForEach([0, 9, 12, 15, 18, 21], id: \.self) { h in
                    Button(String(format: "%02d:00", h)) { item.saleTime = Self.nextOccurrence(hour: h) }
                        .buttonStyle(TransToolsActionButtonStyle(height: 24))
                }
            }
            Text("App mở sẵn sản phẩm lúc T-15 giây và tải lại đúng giây mở bán (theo đồng hồ server Shopee). Không bấm mua trước giờ.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    static func nextOccurrence(hour: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = VoucherHuntPlan.vietnam
        let now = Date()
        var d = cal.date(bySettingHour: hour, minute: 0, second: 0, of: now) ?? now
        if d <= now { d = cal.date(byAdding: .day, value: 1, to: d) ?? d }
        return d
    }

    // MARK: Step 3 – rules

    private var ruleStep: some View {
        StepCard(number: 3, title: "Điều kiện chốt đơn") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Chỉ đặt khi Tổng thanh toán ≤").font(.callout.weight(.semibold))
                HStack(spacing: 8) {
                    TextField("vd: 250.000", text: $maxTotalText)
                        .textFieldStyle(.roundedBorder)
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .frame(width: 180)
                        .onChange(of: maxTotalText) { _, v in
                            let n = Int(v.filter(\.isNumber)) ?? 0
                            let f = n > 0 ? ShopeeCoreText.formatMoney(n).replacingOccurrences(of: "₫", with: "") : ""
                            if f != v { maxTotalText = f }
                        }
                    Text("₫").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                    if let readPrice {
                        ForEach([(1.0, "= giá hiện tại"), (0.9, "-10%"), (0.8, "-20%")], id: \.1) { pair in
                            Button(pair.1) {
                                maxTotalText = ShopeeCoreText.formatMoney(Int(Double(readPrice) * pair.0)).replacingOccurrences(of: "₫", with: "")
                            }
                            .buttonStyle(TransToolsActionButtonStyle(height: 24))
                        }
                    }
                }
                Text("Là số tiền cuối cùng phải trả (đã áp voucher tốt nhất + phí ship). Cao hơn mức này → không đặt.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Thanh toán").font(.callout.weight(.semibold))
                Picker("", selection: $payment) {
                    ForEach(PaymentChoice.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                Text(payment.help).font(.caption).foregroundStyle(.secondary)
            }

            Toggle(isOn: $item.rules.dryRun) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chạy thử").font(.callout.weight(.semibold))
                    Text("Đi hết các bước nhưng dừng trước nút Đặt hàng. Tắt để săn thật.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .tint(MacShopeeTheme.emerald)

            DisclosureGroup(isExpanded: $showAdvanced) {
                VStack(alignment: .leading, spacing: 12) {
                    FieldRow(label: "Giảm tối thiểu", help: "Chỉ đặt khi tiết kiệm được ít nhất số tiền này (giá gốc + ship − tổng phải trả). Để trống = không xét.") {
                        TextField("vd: 50000", text: $minDiscountText).textFieldStyle(.roundedBorder)
                    }
                    FieldRow(label: "Phí ship tối đa", help: "0 = bắt buộc được miễn phí vận chuyển. Để trống = không xét.") {
                        TextField("vd: 0", text: $maxShipText).textFieldStyle(.roundedBorder)
                    }
                    FieldRow(label: "Từ khoá địa chỉ", help: "Địa chỉ giao hàng phải chứa từ này (vd tên phường) để tránh giao nhầm.") {
                        TextField("vd: Tân Sơn Nhất", text: $addressKeyword).textFieldStyle(.roundedBorder)
                    }
                    FieldRow(label: "Số lượng") {
                        Stepper("\(item.rules.expectedQuantity) sản phẩm", value: $item.rules.expectedQuantity, in: 1...20)
                    }
                    FieldRow(label: "Thử lại khi giá chưa đạt", help: "Ở màn thanh toán, nếu tổng vượt trần / chưa đủ giảm: quay lại, làm mới, mua lại và chọn lại mã tốt nhất. Sai phân loại / địa chỉ / thanh toán thì luôn dừng ngay.") {
                        Stepper("\(item.rules.effectivePriceRetryLimit) lần", value: Binding(
                            get: { item.rules.effectivePriceRetryLimit },
                            set: { item.rules.priceRetryLimit = $0 }
                        ), in: 0...20)
                    }
                    Toggle("Bắt buộc có Mã giảm giá Shopee", isOn: $requirePlatformVoucher)
                    Toggle("Bắt buộc có mã Miễn phí vận chuyển", isOn: $requireFreeshipVoucher)
                    Toggle("Cho phép dùng Shopee Xu", isOn: $item.rules.allowShopeeCoins)
                }
                .padding(.top, 8)
            } label: {
                Text("Nâng cao (tuỳ chọn)").font(.callout.weight(.semibold))
            }
        }
    }

    /// Reads title, price and the variant list by opening the product in the Shopee app on the iPhone (WDA).
    /// Stops at the variant sheet and closes it — never confirms a purchase.
    private func inspectCurrentLink() async {
        let raw = item.productURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        isInspectingLink = true
        inspectStatus = "Đang mở sản phẩm trên iPhone để đọc tên, giá và phân loại..."
        if let slugTitle = ShopeeCoreLink.titleFromSlug(of: raw), item.title.isEmpty {
            item.title = slugTitle
        }
        let resolved = await ShopeeCoreLink.resolveShortLinkIfNeeded(raw)
        if let ids = ShopeeCoreLink.productIDs(from: resolved) { item.shopID = ids.shopID }
        if let info = await ShopeeRemoteiPhoneDriver.shared.inspectProductOnPhone(resolved) {
            if !info.title.isEmpty { item.title = info.title }
            readPrice = info.price
            if let t = info.saleTime, t > Date() { item.saleTime = t }
            if let price = info.price, maxTotal <= 0 {
                maxTotalText = ShopeeCoreText.formatMoney(price).replacingOccurrences(of: "₫", with: "")
            }
            if !info.variantGroups.isEmpty {
                let previous = chosenVariants
                item.availableVariantGroups = info.variantGroups
                var nextMap: [String: String] = [:]
                for g in info.variantGroups {
                    if let keep = g.options.first(where: { previous.contains($0) }) { nextMap[g.id] = keep }
                }
                selectedByGroup = nextMap
                inspectStatus = "Đã đọc \(info.variantGroups.count) nhóm phân loại — bấm chọn đúng loại cần săn."
            } else if let t = info.saleTime {
                inspectStatus = "Sản phẩm chưa mở bán (nút \"Nhắc nhở tôi\") — đã điền giờ mở bán \(t.formatted(date: .abbreviated, time: .shortened)). Phân loại chưa xem được trước giờ mở bán: hãy gõ tay."
            } else {
                inspectStatus = "Đã đọc sản phẩm: không thấy bảng phân loại (sản phẩm 1 loại hoặc chưa mở bán)."
            }
        } else {
            inspectStatus = "Không đọc được trên iPhone — kiểm tra WDA đang chạy (cáp USB) và iPhone đã mở khoá. Có thể nhập tay."
        }
        isInspectingLink = false
    }

    private func saveAndDismiss() {
        var updated = item
        updated.productURL = ShopeeCoreLink.extractFirstShopeeURL(from: item.productURL) ?? item.productURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ids = ShopeeCoreLink.productIDs(from: updated.productURL), updated.shopID.isEmpty {
            updated.shopID = ids.shopID
        }
        updated.selectedVariants = chosenVariants
        updated.voucherClaimURL = ""
        updated.rules.maxTotal = maxTotal
        let md = Int(minDiscountText.filter(\.isNumber))
        updated.rules.minDiscountAmount = (md ?? 0) > 0 ? md : nil
        updated.rules.maxShippingFee = maxShipText.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Int(maxShipText.filter(\.isNumber))
        let kw = addressKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.rules.requiredAddressKeyword = kw.isEmpty ? nil : kw
        var slots = Set<VoucherSlot>()
        if requirePlatformVoucher { slots.insert(.platform) }
        if requireFreeshipVoucher { slots.insert(.freeship) }
        updated.rules.requiredVoucherSlots = slots
        updated.rules.allowedPaymentMethods = payment.methods
        updated.status = .scheduled
        onSave(updated)
        dismiss()
    }
}

// MARK: - Editor building blocks

private struct StepCard<Content: View>: View {
    let number: Int
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("\(number)")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(MacShopeeTheme.orange, in: Circle())
                Text(title).font(.headline)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
}

private struct FieldRow<Content: View>: View {
    let label: String
    var help: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 12) {
                Text(label).font(.callout).foregroundStyle(.secondary).frame(width: 120, alignment: .leading)
                content
            }
            if let help {
                Text(help).font(.caption).foregroundStyle(.secondary).padding(.leading, 132).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Wrapping row layout for variant chips.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 500
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            widest = max(widest, x)
        }
        return CGSize(width: min(maxW, widest), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

// MARK: - Voucher drop hunt (Shopee app "Mã giảm giá" screen on the iPhone)

private struct MacVoucherHuntView: View {
    @ObservedObject private var store = ShopeeMacStore.shared
    @ObservedObject private var wda = ShopeeWDAManager.shared
    @State private var newTime = Date()
    private let presets = [9 * 60, 12 * 60, 15 * 60, 18 * 60, 0, 21 * 60]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Lịch săn mã tự động", systemImage: "alarm.fill")
                            .font(.headline)
                            .foregroundStyle(MacShopeeTheme.orange)
                        Spacer()
                        Toggle("Bật", isOn: Binding(
                            get: { store.voucherPlan.enabled },
                            set: { store.voucherPlan.enabled = $0; store.saveVoucherPlan() }
                        ))
                        .toggleStyle(.switch)
                    }

                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        if let next = store.voucherPlan.nextDrop(after: PrecisionClock.shared.now()) {
                            let secs = max(0, Int(next.timeIntervalSince(PrecisionClock.shared.now())))
                            Text("Lượt kế tiếp: \(VoucherHuntPlan.label(minutes: ShopeeRemoteiPhoneDriver.vnMinutes(next))) (giờ VN) · còn \(String(format: "%02d:%02d:%02d", secs / 3600, secs % 3600 / 60, secs % 60))")
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .foregroundStyle(store.voucherPlan.enabled ? .primary : .secondary)
                                .id(ctx.date)
                        }
                    }

                    Text("Khung giờ (bấm để bật/tắt)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        ForEach(Array(Set(presets + store.voucherPlan.dropMinutes)).sorted(), id: \.self) { m in
                            let on = store.voucherPlan.dropMinutes.contains(m)
                            Button(VoucherHuntPlan.label(minutes: m)) {
                                if on { store.voucherPlan.dropMinutes.removeAll { $0 == m } } else { store.voucherPlan.dropMinutes.append(m) }
                                store.voucherPlan.dropMinutes.sort()
                                store.saveVoucherPlan()
                            }
                            .buttonStyle(TransToolsActionButtonStyle(prominent: on, tint: MacShopeeTheme.orange, height: 28))
                        }
                    }
                    HStack(spacing: 8) {
                        DatePicker("Thêm giờ", selection: $newTime, displayedComponents: .hourAndMinute)
                            .environment(\.timeZone, VoucherHuntPlan.vietnam)
                            .frame(width: 180)
                        Button("Thêm") {
                            let m = ShopeeRemoteiPhoneDriver.vnMinutes(newTime)
                            if !store.voucherPlan.dropMinutes.contains(m) {
                                store.voucherPlan.dropMinutes.append(m)
                                store.voucherPlan.dropMinutes.sort()
                                store.saveVoucherPlan()
                            }
                        }
                        .buttonStyle(TransToolsActionButtonStyle(height: 28))
                    }

                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                        GridRow {
                            Text("Link màn hình mã").foregroundStyle(.secondary)
                            TextField(VoucherHuntPlan.defaultScreenURL, text: Binding(
                                get: { store.voucherPlan.screenURL },
                                set: { store.voucherPlan.screenURL = $0; store.saveVoucherPlan() }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }
                        GridRow {
                            Text("Mở trước").foregroundStyle(.secondary)
                            Stepper("\(Int(store.voucherPlan.leadSeconds)) giây", value: Binding(
                                get: { store.voucherPlan.leadSeconds },
                                set: { store.voucherPlan.leadSeconds = $0; store.saveVoucherPlan() }
                            ), in: 5...120, step: 5)
                        }
                        GridRow {
                            Text("Bấm Lưu trong").foregroundStyle(.secondary)
                            Stepper("\(Int(store.voucherPlan.burstSeconds)) giây sau giờ mở", value: Binding(
                                get: { store.voucherPlan.burstSeconds },
                                set: { store.voucherPlan.burstSeconds = $0; store.saveVoucherPlan() }
                            ), in: 5...120, step: 5)
                        }
                    }
                    .font(.callout)
                }
                .padding(18)
                .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                MacHuntTerminalView(running: store.voucherHuntRunning, onStop: { store.stopVoucherHunt() })

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Mã đã lưu gần đây", systemImage: "ticket.fill").font(.headline)
                        Spacer()
                        Text("Lúc thanh toán, app chọn \"Lựa chọn tốt nhất\" trong Shopee Voucher")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    let recent = store.vouchers.filter(\.isClaimed).sorted { $0.createdAt > $1.createdAt }.prefix(30)
                    if recent.isEmpty {
                        Text("Chưa có — mã bấm Lưu thành công sẽ hiện ở đây.").font(.callout).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(recent)) { v in
                            HStack {
                                Image(systemName: v.slot == .freeship ? "shippingbox.fill" : "percent")
                                    .foregroundStyle(v.slot == .freeship ? MacShopeeTheme.emerald : MacShopeeTheme.orange)
                                Text(v.title).font(.callout).lineLimit(1)
                                Spacer()
                                Text(v.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                Button { store.deleteVoucher(id: v.id) } label: { Image(systemName: "xmark") }
                                    .buttonStyle(.plain).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 8) {
                    Label("Trạng thái", systemImage: store.voucherHuntRunning ? "bolt.circle.fill" : "info.circle")
                        .font(.headline)
                    Text(store.voucherHuntStatus.isEmpty ? "Chưa chạy lượt nào." : store.voucherHuntStatus)
                        .font(.callout)
                    Text("WDA: \(wda.state.rawValue). Trùng giờ với đơn săn sản phẩm thì ưu tiên đơn sản phẩm. Mã đã lưu được thêm vào Kho mã.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TransToolsTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(24)
        }
    }
}

// MARK: - Terminal-style live log

struct MacHuntTerminalView: View {
    @ObservedObject private var driver = ShopeeRemoteiPhoneDriver.shared
    let running: Bool
    let onStop: () -> Void
    var height: CGFloat = 240

    private func color(_ k: ShopeeRemoteiPhoneDriver.LogLine.Kind) -> Color {
        switch k {
        case .info: return Color(white: 0.86)
        case .screen: return Color(red: 0.45, green: 0.75, blue: 1.0)
        case .action: return Color(red: 1.0, green: 0.62, blue: 0.25)
        case .success: return Color(red: 0.35, green: 0.9, blue: 0.5)
        case .warning: return Color(red: 1.0, green: 0.85, blue: 0.3)
        case .error: return Color(red: 1.0, green: 0.42, blue: 0.42)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(running ? Color.green : Color.gray).frame(width: 8, height: 8)
                Text(running ? "ĐANG CHẠY" : "LOG")
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
                Text("\(driver.logLines.count) dòng")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
                Button("Mở file log") { NSWorkspace.shared.open(ShopeeRemoteiPhoneDriver.traceFileURL) }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                Button("Xoá") { driver.clearLog() }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                    .disabled(running)
                if running {
                    Button("Dừng ngay", role: .destructive, action: onStop)
                        .buttonStyle(TransToolsActionButtonStyle(prominent: true, tint: .red, height: 24))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.06))

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if driver.logLines.isEmpty {
                            Text("$ chưa có lượt chạy — bấm Chạy thử để xem log từng bước")
                                .foregroundStyle(.white.opacity(0.4))
                        }
                        ForEach(driver.logLines) { line in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(String(format: "%6.2fs", line.elapsed))
                                    .foregroundStyle(.white.opacity(0.35))
                                Text(line.text)
                                    .foregroundStyle(color(line.kind))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .id(line.id)
                        }
                    }
                    .font(.system(size: 12, design: .monospaced))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: driver.logLines.last?.id) { _, id in
                    guard let id else { return }
                    withAnimation(.linear(duration: 0.12)) { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
            .frame(height: height)
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}
