import ShopeeCore
import SwiftUI
#if os(iOS)
import UIKit

struct HuntDashboardTabView: View {
    @EnvironmentObject private var store: ShopeeHuntiOSStore

    enum TaskFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case waiting = "Chờ giờ"
        case done = "Đã mở"
        var id: String { rawValue }
    }

    @State private var filter: TaskFilter = .all
    @State private var editingItem: HuntTaskItem?
    @State private var draftFromClipboard: HuntTaskItem?
    @State private var showNewSheet = false
    @State private var isResolvingClipboard = false
    @State private var toastMessage = ""

    private var nextUpcoming: HuntTaskItem? {
        let now = PrecisionClock.shared.now()
        return store.tasks
            .filter { $0.enabled && $0.status == .scheduled && $0.saleTime > now }
            .min { $0.saleTime < $1.saleTime }
    }

    private var filteredTasks: [HuntTaskItem] {
        switch filter {
        case .all: return store.tasks
        case .waiting: return store.tasks.filter { $0.status == .scheduled }
        case .done: return store.tasks.filter { $0.status != .scheduled }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroCountdownCard
                    nativeLaunchConfigCard
                    quickStatsRow
                    quickPasteButton

                    if !toastMessage.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(ShopeeTheme.emerald)
                            Text(toastMessage)
                                .font(.caption.weight(.semibold))
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(ShopeeTheme.emerald.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    filterStrip

                    if filteredTasks.isEmpty {
                        emptyStateCard
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(filteredTasks) { task in
                                HuntTaskCardView(
                                    task: task,
                                    macConnected: store.lan.isConnected,
                                    runningOnMac: store.lan.macState?.runningTaskID == task.id,
                                    onRunOnMac: { dryRun in store.runOnMac(task, dryRun: dryRun) },
                                    onStopOnMac: { store.stopOnMac() },
                                    onToggleEnabled: { enabled in
                                        var updated = task
                                        updated.enabled = enabled
                                        if enabled && updated.saleTime > Date() {
                                            updated.status = .scheduled
                                        }
                                        store.upsertTask(updated)
                                        ShopeeHaptics.impact(.light)
                                    },
                                    onEdit: { editingItem = task },
                                    onOpenShopeeApp: {
                                        store.launchNativeShopeeApp(for: task, reason: "Mở thủ công sang App Shopee thật.")
                                    },
                                    onDelete: {
                                        ShopeeHaptics.impact(.rigid)
                                        store.deleteTask(id: task.id)
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(ShopeeTheme.groupedBackground)
            .navigationTitle("Săn Shopee")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if store.syncConfig.isConfigured {
                        Button {
                            ShopeeHaptics.impact(.light)
                            Task { await store.syncWithCloudNow() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: store.isSyncingCloud ? "arrow.triangle.2.circlepath" : "icloud.and.arrow.down")
                                    .font(.caption)
                                Text("Sync")
                                    .font(.caption.weight(.bold))
                            }
                            .foregroundStyle(ShopeeTheme.indigo)
                        }
                        .disabled(store.isSyncingCloud)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        ShopeeHaptics.impact(.light)
                        showNewSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(ShopeeTheme.orange)
                    }
                }
            }
            .sheet(isPresented: $showNewSheet) {
                HuntTaskEditorSheet(item: HuntTaskItem(productURL: "")) { saved in
                    store.upsertTask(saved)
                    ShopeeHaptics.notify(.success)
                }
            }
            .sheet(item: $draftFromClipboard) { item in
                HuntTaskEditorSheet(item: item) { saved in
                    store.upsertTask(saved)
                    ShopeeHaptics.notify(.success)
                }
            }
            .sheet(item: $editingItem) { item in
                HuntTaskEditorSheet(item: item) { saved in
                    store.upsertTask(saved)
                    ShopeeHaptics.notify(.success)
                }
            }
        }
    }

    // MARK: - Hero Countdown Card

    private var heroCountdownCard: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let serverNow = PrecisionClock.shared.now()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(ShopeeTheme.gold)
                        Text("APP SHOPEE NATIVE · 100% MÃ APP")
                            .font(.system(size: 10.5, weight: .heavy))
                            .tracking(0.5)
                    }
                    .foregroundStyle(.white.opacity(0.95))

                    Spacer()

                    Button {
                        ShopeeHaptics.impact(.light)
                        Task { await store.syncServerClock() }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: store.clockSynced ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                                .font(.caption2)
                            Text(store.clockRTTms.map { "\($0) ms" } ?? "Sync giờ")
                                .font(.caption2.monospacedDigit().weight(.bold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.18), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if let next = nextUpcoming {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("TỰ MỞ APP SHOPEE SAU")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.78))
                        Text(next.title.isEmpty ? next.productURL : next.title)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(CountdownFormatter.string(from: next.saleTime, now: serverNow))
                                .font(.system(size: 32, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                            Text("Trần \(ShopeeCoreText.formatMoney(next.rules.maxTotal))")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(ShopeeTheme.gold)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.22), in: Capsule())
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(serverNow.formatted(date: .omitted, time: .standard))
                            .font(.system(size: 30, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                        Text("Không dùng WebView · Mở thẳng App Shopee thật đúng giây săn sale")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.88))
                    }
                }

                if !store.liveStatusMessage.isEmpty {
                    Text(store.liveStatusMessage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(18)
            .background(ShopeeTheme.heroGradient)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: ShopeeTheme.coral.opacity(0.28), radius: 14, x: 0, y: 8)
        }
    }

    // MARK: - Background + Foreground Auto-Launch Settings Card

    private var nativeLaunchConfigCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Mở trước giờ săn", systemImage: "timer")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ShopeeTheme.orange)
                Spacer()
                Picker("", selection: $store.launchLeadSeconds) {
                    Text("0.5s").tag(0.5)
                    Text("1.0s").tag(1.0)
                    Text("1.5s").tag(1.5)
                    Text("2.0s").tag(2.0)
                    Text("3.0s").tag(3.0)
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
            }

            Toggle(isOn: $store.keepScreenAwake) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Giữ sáng màn hình khi đang canh giờ")
                        .font(.caption.weight(.semibold))
                    Text("Khi khóa máy / chạy nền: báo Time-Sensitive ở T-30s & T-2s, chạm là mở thẳng App Shopee.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(ShopeeTheme.orange)
        }
        .padding(13)
        .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(ShopeeTheme.orange.opacity(0.18), lineWidth: 1)
        )
    }

    // MARK: - Quick Stats & Paste Button

    private var quickStatsRow: some View {
        let scheduledCount = store.tasks.filter { $0.enabled && $0.status == .scheduled }.count
        let activeVouchers = store.vouchers.filter { !$0.isUsed }.count
        return HStack(spacing: 10) {
            statTile(title: "Chờ săn", value: "\(scheduledCount)", icon: "alarm.fill", tint: ShopeeTheme.orange)
            statTile(title: "Kho mã", value: "\(activeVouchers)", icon: "ticket.fill", tint: ShopeeTheme.emerald)
            statTile(title: "Thông báo", value: store.notificationAuthorized ? "Bật" : "Tắt", icon: "bell.badge.fill", tint: store.notificationAuthorized ? ShopeeTheme.emerald : .red)
        }
    }

    private func statTile(title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.title3.weight(.heavy).monospacedDigit())
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private var quickPasteButton: some View {
        Button {
            Task { await pasteFromClipboard() }
        } label: {
            HStack(spacing: 8) {
                if isResolvingClipboard {
                    ProgressView().tint(.white).scaleEffect(0.8)
                } else {
                    Image(systemName: "doc.on.clipboard.fill")
                }
                Text(isResolvingClipboard ? "Đang giải mã link Shopee..." : "Dán link từ App Shopee (hỗ trợ cả shp.ee)")
                    .font(.subheadline.weight(.bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(ShopeeTheme.orange, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isResolvingClipboard)
    }

    private func pasteFromClipboard() async {
        let raw = UIPasteboard.general.string ?? ""
        guard let extracted = ShopeeCoreLink.extractFirstShopeeURL(from: raw) else {
            ShopeeHaptics.notify(.warning)
            toastMessage = "Clipboard chưa có link shopee.vn hoặc shp.ee. Hãy bấm Chia sẻ → Sao chép liên kết trong App Shopee."
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { toastMessage = "" }
            return
        }
        isResolvingClipboard = true
        let resolved = await ShopeeCoreLink.resolveShortLinkIfNeeded(extracted)
        isResolvingClipboard = false

        let ids = ShopeeCoreLink.productIDs(from: resolved)
        let slugTitle = ShopeeCoreLink.titleFromSlug(of: resolved) ?? ""
        ShopeeHaptics.notify(.success)
        draftFromClipboard = HuntTaskItem(
            title: slugTitle,
            productURL: resolved,
            shopID: ids?.shopID ?? "",
            rules: CheckoutRuleSet(maxTotal: 200_000, dryRun: true)
        )
    }

    // MARK: - Filter & Empty State

    private var filterStrip: some View {
        HStack(spacing: 8) {
            ForEach(TaskFilter.allCases) { f in
                let active = filter == f
                Button {
                    withAnimation(.snappy(duration: 0.2)) { filter = f }
                    ShopeeHaptics.impact(.light)
                } label: {
                    Text(f.rawValue)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(active ? .white : .primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(active ? ShopeeTheme.orange : ShopeeTheme.cardBackground, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "bolt.bag.fill")
                .font(.system(size: 38))
                .foregroundStyle(ShopeeTheme.orange.opacity(0.85))
            Text("Chưa có đơn săn nào")
                .font(.headline)
            Text("Trong App Shopee, bấm Chia sẻ → Sao chép liên kết rồi quay lại đây bấm Dán link (hoặc đồng bộ từ Mac qua Cloud Sync).")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(26)
        .frame(maxWidth: .infinity)
        .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Task Card

private struct HuntTaskCardView: View {
    let task: HuntTaskItem
    var macConnected: Bool = false
    var runningOnMac: Bool = false
    var onRunOnMac: (Bool) -> Void = { _ in }
    var onStopOnMac: () -> Void = {}
    let onToggleEnabled: (Bool) -> Void
    let onEdit: () -> Void
    let onOpenShopeeApp: () -> Void
    let onDelete: () -> Void

    private var hasValidDeepLink: Bool {
        ShopeeCoreLink.nativeAppDeepLink(for: task.productURL) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 12) {
                ProductThumbnailView(urlString: task.imageURL, size: 56)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top) {
                        Text(task.title.isEmpty ? task.productURL : task.title)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        StatusPillBadge(status: task.status)
                    }

                    if !task.selectedVariants.isEmpty {
                        Text("Phân loại: \(task.selectedVariants.joined(separator: " / "))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(ShopeeTheme.indigo)
                            .lineLimit(1)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "alarm")
                            .font(.caption2)
                            .foregroundStyle(ShopeeTheme.orange)
                        Text(task.saleTime.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Toggle("", isOn: Binding(get: { task.enabled }, set: onToggleEnabled))
                            .labelsHidden()
                            .tint(ShopeeTheme.orange)
                            .scaleEffect(0.82)
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    RuleChipBadge(text: "Trần \(ShopeeCoreText.formatMoney(task.rules.maxTotal))", icon: "shield.checkered", tint: ShopeeTheme.orange)
                    if hasValidDeepLink {
                        RuleChipBadge(text: "App Shopee sẵn sàng", icon: "checkmark.seal.fill", tint: ShopeeTheme.emerald)
                    } else {
                        RuleChipBadge(text: "Link chưa có ID SP", icon: "exclamationmark.triangle", tint: .red)
                    }
                    if let minD = task.rules.minDiscountAmount, minD > 0 {
                        RuleChipBadge(text: "Giảm ≥ \(ShopeeCoreText.formatMoney(minD))", icon: "arrow.down.circle", tint: ShopeeTheme.emerald)
                    }
                }
            }

            if !task.lastSummary.isEmpty {
                Text(task.lastSummary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button(action: onEdit) {
                    Label("Sửa lịch & Rule", systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(action: onOpenShopeeApp) {
                    Label("Mở App Shopee", systemImage: "arrow.up.right.square.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.borderedProminent)
                .tint(ShopeeTheme.orange)
                .controlSize(.small)
            }

            if macConnected {
                HStack(spacing: 10) {
                    if runningOnMac {
                        Button(role: .destructive, action: onStopOnMac) {
                            Label("Dừng trên Mac", systemImage: "stop.circle.fill")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                    } else {
                        Button { onRunOnMac(true) } label: {
                            Label("Chạy thử trên Mac", systemImage: "play.circle")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button { onRunOnMac(false) } label: {
                            Label("Săn ngay trên Mac", systemImage: "bolt.fill")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ShopeeTheme.emerald)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(14)
        .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .contextMenu {
            Button("Mở thẳng App Shopee", systemImage: "arrow.up.right.square", action: onOpenShopeeApp)
            Button("Sửa lịch & Rule", systemImage: "slider.horizontal.3", action: onEdit)
            Button("Xóa đơn săn", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }
}

// MARK: - Task & Rule Editor Sheet (100% Native, Zero WebView)

struct HuntTaskEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var item: HuntTaskItem
    @State private var variantsText: String
    @State private var maxTotalText: String
    @State private var minDiscountText: String
    @State private var maxShipText: String
    @State private var addressKeyword: String
    @State private var selectedByGroup: [String: String] = [:]
    @State private var isResolvingLink = false
    @State private var linkHint = ""
    let onSave: (HuntTaskItem) -> Void

    init(item: HuntTaskItem, onSave: @escaping (HuntTaskItem) -> Void) {
        _item = State(initialValue: item)
        _variantsText = State(initialValue: item.selectedVariants.joined(separator: ", "))
        _maxTotalText = State(initialValue: "\(item.rules.maxTotal)")
        _minDiscountText = State(initialValue: item.rules.minDiscountAmount.map(String.init) ?? "")
        _maxShipText = State(initialValue: item.rules.maxShippingFee.map(String.init) ?? "")
        _addressKeyword = State(initialValue: item.rules.requiredAddressKeyword ?? "")
        var map: [String: String] = [:]
        for (idx, g) in item.availableVariantGroups.enumerated() {
            if idx < item.selectedVariants.count, g.options.contains(item.selectedVariants[idx]) {
                map[g.id] = item.selectedVariants[idx]
            } else if let first = g.options.first {
                map[g.id] = first
            }
        }
        _selectedByGroup = State(initialValue: map)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Sản phẩm trên App Shopee") {
                    HStack(spacing: 8) {
                        TextField("Dán link shopee.vn hoặc vn.shp.ee", text: $item.productURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            Task { await resolveLink() }
                        } label: {
                            if isResolvingLink {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("Tách link")
                                    .font(.caption.weight(.bold))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ShopeeTheme.orange)
                        .controlSize(.small)
                        .disabled(isResolvingLink || item.productURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if !linkHint.isEmpty {
                        Text(linkHint)
                            .font(.caption)
                            .foregroundStyle(ShopeeTheme.emerald)
                    }

                    TextField("Tên sản phẩm", text: $item.title)

                    if !item.availableVariantGroups.isEmpty {
                        ForEach(item.availableVariantGroups) { group in
                            Picker(group.name, selection: Binding(
                                get: { selectedByGroup[group.id] ?? group.options.first ?? "" },
                                set: { newVal in
                                    selectedByGroup[group.id] = newVal
                                    variantsText = item.availableVariantGroups.compactMap { selectedByGroup[$0.id] ?? $0.options.first }.joined(separator: ", ")
                                }
                            )) {
                                ForEach(group.options, id: \.self) { opt in Text(opt).tag(opt) }
                            }
                            .pickerStyle(.menu)
                        }
                    } else {
                        TextField("Phân loại ghi nhớ (vd: Cửa trên, Size L)", text: $variantsText)
                    }

                    DatePicker("Giờ mở bán", selection: $item.saleTime)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            quickTimeChip("+1 phút") { item.saleTime = Date().addingTimeInterval(60) }
                            quickTimeChip("00:00") { item.saleTime = nextSlot(hour: 0) }
                            quickTimeChip("12:00") { item.saleTime = nextSlot(hour: 12) }
                            quickTimeChip("20:00") { item.saleTime = nextSlot(hour: 20) }
                            quickTimeChip("21:00") { item.saleTime = nextSlot(hour: 21) }
                        }
                    }

                    Toggle("Bật lịch hẹn & thông báo chạy nền", isOn: $item.enabled)
                }

                Section("Mục tiêu giá & Rule (Đồng bộ sang Mac)") {
                    HStack {
                        Text("Giá trần (VNĐ)")
                        Spacer()
                        TextField("200000", text: $maxTotalText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Giảm tối thiểu (VNĐ)")
                        Spacer()
                        TextField("Không bắt buộc", text: $minDiscountText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Phí ship tối đa (VNĐ)")
                        Spacer()
                        TextField("0 = FreeShip", text: $maxShipText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    TextField("Từ khóa địa chỉ (tùy chọn)", text: $addressKeyword)
                    Toggle("Chạy thử trên Mac (dừng trước Đặt hàng)", isOn: $item.rules.dryRun)
                }
            }
            .navigationTitle("Cấu hình đơn săn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { saveAndDismiss() }
                        .fontWeight(.bold)
                        .disabled(item.productURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func resolveLink() async {
        isResolvingLink = true
        let resolved = await ShopeeCoreLink.resolveShortLinkIfNeeded(item.productURL)
        item.productURL = resolved
        if let ids = ShopeeCoreLink.productIDs(from: resolved) {
            item.shopID = ids.shopID
            linkHint = "Đã nhận dạng shopID \(ids.shopID) · itemID \(ids.itemID) — sẵn sàng mở thẳng App Shopee!"
        } else {
            linkHint = "Đã chuẩn hóa link Shopee."
        }
        if let slug = ShopeeCoreLink.titleFromSlug(of: resolved), item.title.isEmpty {
            item.title = slug
        }
        isResolvingLink = false
        ShopeeHaptics.notify(.success)
    }

    private func quickTimeChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            ShopeeHaptics.impact(.light)
        } label: {
            Text(label)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(ShopeeTheme.orange.opacity(0.12), in: Capsule())
                .foregroundStyle(ShopeeTheme.orange)
        }
        .buttonStyle(.plain)
    }

    private func nextSlot(hour: Int) -> Date {
        let cal = Calendar.current
        let now = Date()
        var comps = cal.dateComponents([.year, .month, .day], from: now)
        comps.hour = hour
        comps.minute = 0
        comps.second = 0
        let candidate = cal.date(from: comps) ?? now
        return candidate > now ? candidate : (cal.date(byAdding: .day, value: 1, to: candidate) ?? candidate)
    }

    private func saveAndDismiss() {
        var updated = item
        updated.productURL = ShopeeCoreLink.extractFirstShopeeURL(from: item.productURL) ?? item.productURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ids = ShopeeCoreLink.productIDs(from: updated.productURL), updated.shopID.isEmpty {
            updated.shopID = ids.shopID
        }
        if updated.title.isEmpty, let slug = ShopeeCoreLink.titleFromSlug(of: updated.productURL) {
            updated.title = slug
        }
        updated.selectedVariants = variantsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        updated.rules.maxTotal = Int(maxTotalText.filter(\.isNumber)) ?? 0
        updated.rules.minDiscountAmount = Int(minDiscountText.filter(\.isNumber))
        updated.rules.maxShippingFee = Int(maxShipText.filter(\.isNumber))
        let kw = addressKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.rules.requiredAddressKeyword = kw.isEmpty ? nil : kw
        updated.status = .scheduled
        onSave(updated)
        dismiss()
    }
}
#endif
