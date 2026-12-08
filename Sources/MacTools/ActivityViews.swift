import SharedCore
import SwiftUI

/// One file operation: what happened, when, and what you can do with it now.
struct ActivityRow: View {
    let record: MacOperationRecord
    @ObservedObject var manager: MacUtilitiesManager
    var compact = false

    var body: some View {
        HStack(spacing: 9) {
            FeatureIcon(symbol: record.kind.icon, color: record.undone ? .settings : record.kind.color, size: compact ? 22 : 26)
                .opacity(record.undone ? 0.6 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(record.title)
                    .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
                    .strikethrough(record.undone)
                    .foregroundStyle(record.undone ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(record.undone ? "Đã hoàn tác · \(relative)" : "\(record.kind.title) · \(relative)")
                    .font(.system(size: compact ? 10 : 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            if manager.canUndo(record) {
                Button {
                    manager.undo(record)
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(TransToolsActionButtonStyle(height: 28))
                .help("Hoàn tác thao tác này")
            }
            if !record.undone, !record.paths.isEmpty {
                Button {
                    manager.reveal(record)
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(TransToolsActionButtonStyle(height: 28))
                .help("Hiện kết quả trong Finder")
            }
        }
        .padding(.vertical, compact ? 2 : 4)
    }

    private var relative: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: record.date, relativeTo: Date())
    }
}

/// Menu bar popup: the five latest operations and a link to the full list.
struct RecentActivitySection: View {
    @ObservedObject var manager: MacUtilitiesManager
    var onShowAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Hoạt động gần đây")
                    .font(.system(size: 12, weight: .semibold))
                if manager.activityTodayCount > 0 {
                    Text("hôm nay \(manager.activityTodayCount)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Xem tất cả", action: onShowAll)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(TransToolsTheme.accent)
            }
            if manager.activity.isEmpty {
                Text("Chưa có thao tác nào. Đổi tên, nén, chuyển ảnh/PDF… sẽ hiện ở đây để mở lại hoặc hoàn tác.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(manager.activity.prefix(5)) { record in
                    ActivityRow(record: record, manager: manager, compact: true)
                }
            }
        }
    }
}

/// Tiện ích › Hoạt động: every recorded operation, filterable by kind.
struct ActivityPage: View {
    @ObservedObject var manager: MacUtilitiesManager
    @State private var filter: MacOperationKind?

    private var shown: [MacOperationRecord] {
        manager.activity.filter { filter == nil || $0.kind == filter }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TransToolsMenuPicker(title: "Loại", selection: $filter,
                                     options: [nil] + MacOperationKind.allCases.map(Optional.some),
                                     label: { $0?.title ?? "Tất cả" })
                Spacer()
            }
            if shown.isEmpty {
                TransToolsEmptyState(icon: "clock.arrow.circlepath", title: "Chưa có hoạt động",
                                     message: "Từ phiên bản này, mỗi lần đổi tên, nén, giải nén, chuyển ảnh/PDF/media, tạo file hay xuất ảnh chụp sẽ được ghi lại để bạn mở lại kết quả hoặc hoàn tác.",
                                     color: .mint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { record in
                            ActivityRow(record: record, manager: manager)
                                .padding(.horizontal, 12)
                            Divider().opacity(0.5)
                        }
                    }
                }
                .background(Color(nsColor: .textBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.secondary.opacity(0.12), lineWidth: 0.8))
            }
            HStack {
                Text("\(manager.activity.count) hoạt động · giữ 30 ngày gần nhất")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Xoá lịch sử…") { manager.confirmClearActivity() }
                    .buttonStyle(TransToolsActionButtonStyle())
                    .disabled(manager.activity.isEmpty)
            }
        }
    }
}
