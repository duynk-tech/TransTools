import ShopeeCore
import SwiftUI
#if os(iOS)

struct AuditAndSettingsTabView: View {
    @EnvironmentObject private var store: ShopeeHuntiOSStore
    @State private var showCloudSyncSheet = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    MacLinkCard()
                    cloudSyncCard
                    systemHealthCard

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("NHẬT KÝ SĂN ĐƠN (\(store.auditLogs.count))")
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if !store.auditLogs.isEmpty {
                                Button("Xóa hết", role: .destructive) {
                                    store.auditLogs.removeAll()
                                    store.saveAuditLogs()
                                    ShopeeHaptics.impact(.rigid)
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }

                        if store.auditLogs.isEmpty {
                            Text("Chưa có lượt săn nào. Mọi lần tự mở App Shopee hoặc đồng bộ từ Mac sẽ được lưu tại đây.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(store.auditLogs) { entry in
                                    auditCard(entry)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(ShopeeTheme.groupedBackground)
            .navigationTitle("Đồng bộ & Nhật ký")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showCloudSyncSheet) {
                CloudSyncSettingsSheet()
                    .environmentObject(store)
            }
        }
    }

    private var cloudSyncCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("CLOUD SYNC (MAC ↔ IPHONE · 4G/5G)", systemImage: "icloud.and.arrow.up.fill")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(ShopeeTheme.indigo)
                Spacer()
                if store.isSyncingCloud {
                    ProgressView().scaleEffect(0.75)
                }
            }

            Text(store.syncConfig.isConfigured ? store.syncConfig.provider.displayName : "Chưa cấu hình Cloud Sync")
                .font(.subheadline.weight(.semibold))
            Text(store.lastCloudSyncMessage.isEmpty ? "Đồng bộ danh sách đơn săn, Kho mã & Nhật ký với Mac qua Internet" : store.lastCloudSyncMessage)
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button("Cấu hình") {
                    showCloudSyncSheet = true
                    ShopeeHaptics.impact(.light)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    ShopeeHaptics.impact(.medium)
                    Task { await store.syncWithCloudNow() }
                } label: {
                    Label("Đồng bộ ngay", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                .tint(ShopeeTheme.indigo)
                .controlSize(.small)
                .disabled(!store.syncConfig.isConfigured || store.isSyncingCloud)
            }
        }
        .padding(14)
        .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(ShopeeTheme.indigo.opacity(0.22), lineWidth: 1)
        )
    }

    private var systemHealthCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TRẠNG THÁI HỆ THỐNG")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(.secondary)

            HStack {
                Label("Đồng hồ Server Shopee", systemImage: "clock.badge.checkmark")
                    .font(.subheadline)
                Spacer()
                if let rtt = store.clockRTTms {
                    Text("RTT \(rtt) ms")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(ShopeeTheme.emerald)
                } else {
                    Button("Đồng bộ ngay") {
                        Task { await store.syncServerClock() }
                    }
                    .font(.caption.weight(.semibold))
                }
            }

            Divider()

            HStack {
                Label("Thông báo chạy nền (T-30s & T-2s)", systemImage: "bell.badge.fill")
                    .font(.subheadline)
                Spacer()
                if store.notificationAuthorized {
                    Text("Đã bật")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ShopeeTheme.emerald)
                } else {
                    Button("Cấp quyền") {
                        store.requestNotificationPermission()
                        ShopeeHaptics.impact(.light)
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ShopeeTheme.orange)
                }
            }
        }
        .padding(14)
        .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func auditCard(_ entry: HuntAuditEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.taskTitle)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                Spacer()
                StatusPillBadge(status: entry.outcome)
            }
            Text("[\(entry.phase)] \(entry.message)")
                .font(.caption)
            if let total = entry.observedTotal {
                Text("Tổng quan sát: \(ShopeeCoreText.formatMoney(total))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ShopeeTheme.orange)
            }
            Text(entry.timestamp.formatted(date: .abbreviated, time: .standard))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Wi-Fi link to the Mac runner

private struct MacLinkCard: View {
    @ObservedObject private var lan = ShopeeLANClient.shared
    @State private var codeDraft = ""

    private var tint: Color { lan.isConnected ? ShopeeTheme.emerald : ShopeeTheme.orange }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("KẾT NỐI MAC QUA WI-FI (TỰ ĐỘNG SĂN)", systemImage: "wifi")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(tint)

            Text(lan.state.label)
                .font(.subheadline.weight(.semibold))

            if let mac = lan.macState, lan.isConnected {
                VStack(alignment: .leading, spacing: 4) {
                    Label(mac.wdaReady ? "WDA sẵn sàng · \(mac.wdaEndpoint)" : "WDA chưa chạy\(mac.autoStartWDA ? " — Mac sẽ tự bật trước giờ săn" : "")",
                          systemImage: mac.wdaReady ? "checkmark.circle.fill" : "exclamationmark.circle")
                    if let u = mac.clockUncertaintyMs {
                        Label("Đồng hồ server ±\(u) ms", systemImage: "clock")
                    }
                    if !mac.liveStatus.isEmpty {
                        Text(mac.liveStatus).lineLimit(3)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            if !lan.lastAck.isEmpty {
                Text(lan.lastAck).font(.caption2).foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                TextField("Mã 6 số trên Mac", text: $codeDraft)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                Button(lan.hasPairingCode ? "Đổi mã" : "Ghép nối") {
                    lan.savePairingCode(codeDraft)
                    ShopeeHaptics.impact(.medium)
                }
                .buttonStyle(.borderedProminent)
                .tint(ShopeeTheme.emerald)
                .controlSize(.small)
                .disabled(codeDraft.filter(\.isNumber).count != 6)
            }

            if lan.hasPairingCode {
                HStack {
                    Button("Kết nối lại") { lan.restart() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Spacer()
                    Button("Bỏ ghép nối", role: .destructive) { lan.forgetPairing() }
                        .font(.caption)
                }
            }

            Text("Khi đã ghép nối, Mac giữ lịch săn và điều khiển iPhone qua WebDriverAgent; app này không tự mở Shopee nữa. iPhone và Mac cần cùng Wi-Fi. Trong lúc săn: mở khoá iPhone, đặt Tự động khoá = Không bao giờ.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(ShopeeTheme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(tint.opacity(0.25), lineWidth: 1)
        )
        .onAppear { codeDraft = lan.pairingCode }
    }
}

private struct CloudSyncSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: ShopeeHuntiOSStore
    @State private var draft = CloudSyncConfig()

    var body: some View {
        NavigationStack {
            Form {
                Section("Nhà cung cấp Cloud (Wi-Fi & 4G/5G)") {
                    Toggle("Bật Cloud Sync", isOn: $draft.enabled)
                    Picker("Dịch vụ", selection: $draft.provider) {
                        ForEach(CloudSyncProvider.allCases) { p in Text(p.displayName).tag(p) }
                    }
                    Toggle("Tự đồng bộ khi thay đổi", isOn: $draft.autoSyncOnChange)
                }
                if draft.provider == .githubGist {
                    Section("GitHub Private Gist (Miễn phí)") {
                        SecureField("GitHub Token (ghp_..., quyền gist)", text: $draft.token)
                            .textInputAutocapitalization(.never)
                        TextField("Gist ID (dùng chung với Mac)", text: $draft.gistID)
                            .textInputAutocapitalization(.never)
                    }
                } else {
                    Section("Custom API Endpoint") {
                        TextField("https://your-sync-api.up.railway.app/sync", text: $draft.customURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                        SecureField("Bearer Secret Token", text: $draft.token)
                            .textInputAutocapitalization(.never)
                    }
                }
            }
            .navigationTitle("Cấu hình Cloud Sync")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { draft = store.syncConfig }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu & Sync") {
                        store.syncConfig = draft
                        store.saveSyncConfig()
                        dismiss()
                        Task { await store.syncWithCloudNow() }
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }
}
#endif
