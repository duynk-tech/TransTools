import SharedCore
import AppKit
import SwiftUI

/// Settings › Sao lưu & iCloud.
struct BackupSettingsView: View {
    @ObservedObject private var service = BackupService.shared
    @AppStorage(BackupService.enabledKey) private var enabled = false
    @AppStorage(BackupService.screenshotsKey) private var includeScreenshots = true
    @AppStorage(BackupService.videoKey) private var includeVideo = false
    @AppStorage(BackupService.restoredKey) private var restoredAt: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.groupSpacing) {
            SettingsGroup { statusRow }
            if !service.hasPassword {
                SettingsGroup { passwordRow }
            }
            optionsGroup
            backupsGroup
        }
        .onAppear { service.refreshList() }
    }

    private var statusRow: some View {
        HStack(alignment: .top, spacing: 14) {
            SettingsIconBadge(symbol: BackupService.iCloudDrive == nil ? "externaldrive.fill" : "icloud.fill",
                              color: SettingsSection.backup.badgeColor, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(BackupService.iCloudDrive == nil ? "Không thấy iCloud Drive" : "iCloud Drive")
                    .font(.system(size: 15, weight: .semibold))
                Text(BackupService.iCloudDrive == nil
                     ? "Bật iCloud Drive trong Cài đặt hệ thống › Apple ID để bản sao lưu lên cloud. Hiện chỉ lưu trên máy này."
                     : "Bản sao lưu nằm trong iCloud Drive › TransTools › Backups › \(BackupService.machineName), được mã hoá trước khi tải lên.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let last = service.lastBackupDate {
                    Text("Lần sao lưu gần nhất: \(last.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.top, 2)
                }
                if let error = service.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .padding(.top, 2)
                }
                if restoredAt > 0 {
                    Text("Đã khôi phục từ bản sao lưu lúc \(Date(timeIntervalSince1970: restoredAt).formatted(date: .abbreviated, time: .shortened)). Bản dữ liệu trước đó nằm trong mục \"Trước khi khôi phục\".")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                HStack(spacing: 8) {
                    Button {
                        service.backUpNow()
                    } label: {
                        if service.isWorking { ProgressView().controlSize(.small) } else { Label("Sao lưu ngay", systemImage: "arrow.clockwise.icloud") }
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                    .disabled(!service.hasPassword || service.isWorking)
                    Button("Mở thư mục") {
                        let folder = BackupService.cloudRoot ?? BackupService.localFolder
                        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(folder)
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                }
                .padding(.top, 8)
            }
            Spacer(minLength: 0)
        }
        .padding(SettingsMetrics.rowInset)
    }

    private var passwordRow: some View {
        SettingsRow("Đặt mật khẩu sao lưu để bắt đầu",
                    subtitle: "Mật khẩu mã hoá bản sao lưu và cần để khôi phục trên máy khác. Khoá API không bao giờ nằm trong bản sao lưu.",
                    icon: "lock.fill", iconColor: .orange) {
            Button("Đặt mật khẩu…") { service.promptForNewPassword() }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
        }
    }

    private var optionsGroup: some View {
        SettingsGroup("Tuỳ chọn") {
            SettingsToggleRow("Tự động sao lưu",
                              subtitle: "Kiểm tra mỗi 5 phút và chỉ sao lưu khi có thay đổi. Giữ bản mới nhất, 7 bản theo ngày và 4 bản theo tuần.",
                              isOn: Binding(get: { enabled }, set: { value in
                                  if value && !service.hasPassword && !service.promptForNewPassword() { return }
                                  enabled = value
                                  service.isEnabled = value
                              }))
            SettingsDivider()
            VStack(alignment: .leading, spacing: 8) {
                SettingsRowText(title: "Nội dung sao lưu",
                                subtitle: "Luôn có: ghi chú và lịch sử ghi chú, sổ tay cuộc họp, hội thoại, từ vựng, tiến độ học và cài đặt.")
                Toggle("Kèm thư viện ảnh (ảnh gốc và chỉnh sửa)", isOn: $includeScreenshots)
                    .toggleStyle(.checkbox)
                Toggle("Kèm dự án video (có thể rất lớn)", isOn: $includeVideo)
                    .toggleStyle(.checkbox)
            }
            .font(.system(size: 13))
            .padding(.horizontal, SettingsMetrics.rowInset)
            .padding(.vertical, SettingsMetrics.rowVertical)
            if service.hasPassword {
                SettingsDivider()
                SettingsRow("Mật khẩu sao lưu", subtitle: "Cần để khôi phục trên máy khác.") {
                    Button("Đổi mật khẩu…") { service.promptForNewPassword() }
                        .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                }
            }
        }
    }

    private var backupsGroup: some View {
        SettingsGroup("Các bản sao lưu") {
            Button("Khôi phục từ file…") { service.restoreFromFile() }
                .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
        } content: {
            if service.backups.isEmpty {
                SettingsRow("Chưa có bản sao lưu nào.")
            }
            ForEach(Array(service.backups.enumerated()), id: \.element.id) { index, file in
                if index > 0 { SettingsDivider.afterIcon }
                HStack(spacing: 12) {
                    Image(systemName: file.inCloud ? "icloud" : "desktopcomputer")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(width: SettingsMetrics.rowIcon)
                    SettingsRowText(
                        title: "\(file.kindTitle) · \(file.summary?.machine ?? file.url.deletingLastPathComponent().lastPathComponent)",
                        subtitle: file.summary.map { summary in
                            "\(summary.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(summary.notes) ghi chú · \(summary.meetings) cuộc họp\(summary.includesScreenshots ? " · \(summary.screenshots) ảnh" : "") · \(ByteCountFormatter.string(fromByteCount: Int64(summary.payloadBytes), countStyle: .file))"
                        } ?? (file.isPlaceholder ? "Chưa tải về từ iCloud" : "Không đọc được thông tin"))
                    Button("Khôi phục…") { service.restore(file) }
                        .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                        .disabled(service.isWorking)
                        .fixedSize()
                }
                .padding(.horizontal, SettingsMetrics.rowInset)
                .padding(.vertical, SettingsMetrics.rowVertical)
            }
        }
    }
}
