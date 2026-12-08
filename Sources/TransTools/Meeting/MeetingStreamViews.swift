import SwiftUI
import SharedCore

// Meeting screen parts from contracts/meeting-ui.md, built on docs/design/ui-guidelines.md tokens.

/// A stream's label: text and colour, never colour alone (FR-009a).
struct MeetingStreamLabel: View {
    let role: MeetingStreamRole
    var compact = false

    var body: some View {
        let color = role.statusColor.color
        HStack(spacing: TransToolsSpacing.xs) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(role.label)
                .lineLimit(1)
        }
        .fixedSize()
        .font(compact ? TransToolsTypography.caption.font.weight(.semibold) : TransToolsTypography.footnote.font.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, TransToolsSpacing.s)
        .padding(.vertical, 2)
        .background(color.opacity(TransToolsStatusColor.tintOpacity), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Người nói: \(role.label)")
    }
}

extension MeetingStreamRole {
    var statusColor: TransToolsStatusColor { self == .me ? .streamMe : .streamPartner }
}

extension MeetingStreamState {
    var title: String {
        switch self {
        case .off: return "Tắt"
        case .preparing: return "Đang chuẩn bị"
        case .listening: return "Đang nghe"
        case .paused: return "Tạm dừng"
        case .blocked: return "Bị chặn"
        case .degraded: return "Có lỗi dịch"
        }
    }

    var statusColor: TransToolsStatusColor {
        switch self {
        case .listening: return .listening
        case .off, .preparing, .paused: return .paused
        case .degraded: return .warning
        case .blocked: return .error
        }
    }
}

/// A small coloured chip with text (status values in the guideline).
struct MeetingStatusChip: View {
    let text: String
    let status: TransToolsStatusColor
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: TransToolsSpacing.xs) {
            if let systemImage { Image(systemName: systemImage) } else { Circle().fill(status.color).frame(width: 6, height: 6) }
            Text(text)
        }
        .font(TransToolsTypography.caption.font.weight(.medium))
        .foregroundStyle(status.color)
        .padding(.horizontal, TransToolsSpacing.s)
        .padding(.vertical, 2)
        .background(status.color.opacity(TransToolsStatusColor.tintOpacity), in: Capsule())
    }
}

// MARK: - Before the meeting (§1)

/// The Đối tác and Tôi stream cards with readiness checks and the headphone hint.
struct MeetingStreamSetupView: View {
    @ObservedObject var model: MeetingModel
    /// In the menu bar panel the source and pair are already in the selector row above.
    var compact = false

    var body: some View {
        if compact { compactBody } else { fullBody }
    }

    private var fullBody: some View {
        let items = model.readinessItems
        return VStack(alignment: .leading, spacing: TransToolsSpacing.s) {
            HStack(alignment: .top, spacing: TransToolsSpacing.l) {
                streamColumn(.partner, items: items.filter { $0.role == .partner })
                Divider()
                streamColumn(.me, items: items.filter { $0.role == .me })
            }
            .fixedSize(horizontal: false, vertical: true)
            if model.showsHeadphoneHint {
                Label("Dùng tai nghe để micro không thu tiếng loa.", systemImage: "headphones")
                    .font(TransToolsTypography.footnote.font)
                    .foregroundStyle(TransToolsStatusColor.warning.color)
                    .accessibilityLabel("Gợi ý: dùng tai nghe để micro không thu tiếng loa")
            }
        }
        .modifier(ReadinessRefresh(model: model, key: readinessKey))
    }

    // MARK: Menu bar panel card

    /// The menu bar panel's card: the two speakers side by side, each with one status line,
    /// then anything to fix as full-width rows under a hairline, then the headphone hint.
    private var compactBody: some View {
        let items = model.readinessItems
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                compactColumn(.partner, items: items.filter { $0.role == .partner })
                    .padding(.trailing, TransToolsSpacing.m)
                Rectangle().fill(Color.primary.opacity(0.09)).frame(width: 1)
                    .padding(.vertical, 2)
                compactColumn(.me, items: items.filter { $0.role == .me })
                    .padding(.leading, TransToolsSpacing.m)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            if !items.isEmpty {
                cardHairline
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(items) { item in compactReadinessRow(item, showsRole: showsBothStreams) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            if model.showsHeadphoneHint {
                cardHairline
                Label("Dùng tai nghe để micro không thu tiếng loa.", systemImage: "headphones")
                    .font(.system(size: 11.5))
                    .foregroundStyle(TransToolsStatusColor.warning.color)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .accessibilityLabel("Gợi ý: dùng tai nghe để micro không thu tiếng loa")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .meetingPanelCard()
        .modifier(ReadinessRefresh(model: model, key: readinessKey))
    }

    private var cardHairline: some View {
        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1).padding(.leading, 12)
    }

    private var showsBothStreams: Bool { model.meStreamEnabled && !isMicrophoneMeeting }

    private func compactColumn(_ role: MeetingStreamRole, items: [MeetingReadinessItem]) -> some View {
        let enabled = role == .partner ? !isMicrophoneMeeting : (model.meStreamEnabled || isMicrophoneMeeting)
        let color = role.statusColor.color
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Circle().fill(enabled ? color : Color.secondary.opacity(0.5)).frame(width: 7, height: 7)
                Text(role.label)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(enabled ? Color.primary : Color.glassSecondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if role == .me && !isMicrophoneMeeting {
                    Toggle("Bật luồng Tôi", isOn: $model.meStreamEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                        .disabled(model.running)
                        .help("Dịch cả giọng của bạn qua micro (⌘⇧M)")
                        .accessibilityLabel("Luồng Tôi")
                        .accessibilityValue(model.meStreamEnabled ? "đang bật" : "đang tắt")
                }
            }
            .frame(height: 18)
            compactStatus(role, enabled: enabled, items: items)
                .font(.system(size: 11.5))
                .lineLimit(1)
                .padding(.leading, 13)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Luồng \(role.label)")
    }

    @ViewBuilder
    private func compactStatus(_ role: MeetingStreamRole, enabled: Bool, items: [MeetingReadinessItem]) -> some View {
        let onDevice = model.provider == .apple || model.provider == .onDevice
        if !enabled {
            Text(role == .partner ? "Đang dùng micro làm nguồn" : "Tắt · bật để dịch giọng bạn")
                .foregroundStyle(.glassSecondary)
        } else if items.isEmpty {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(TransToolsStatusColor.listening.color)
                Text("Sẵn sàng · \(onDevice ? "Trên máy" : "Trực tuyến")")
                    .foregroundStyle(.glassSecondary)
            }
        } else {
            let blocking = items.contains { $0.severity == .blocking }
            let status: TransToolsStatusColor = blocking ? .error : .warning
            HStack(spacing: 4) {
                Image(systemName: blocking ? "exclamationmark.circle.fill" : "info.circle.fill")
                Text(blocking ? "Cần xử lý \(items.count) mục" : "Có \(items.count) lưu ý")
            }
            .foregroundStyle(status.color)
        }
    }

    private func compactReadinessRow(_ item: MeetingReadinessItem, showsRole: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: item.severity == .blocking ? "exclamationmark.circle.fill" : "info.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle((item.severity == .blocking ? TransToolsStatusColor.error : .warning).color)
            (showsRole ? Text("\(item.role.label) · ").fontWeight(.semibold) + Text(item.text) : Text(item.text))
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action = item.action {
                Button(action.title) { model.perform(action, for: item.role) }
                    .buttonStyle(TransToolsActionButtonStyle(height: 24))
                    .fixedSize()
                    .accessibilityLabel("\(action.title) cho luồng \(item.role.label)")
            }
        }
    }

    private var readinessKey: String {
        "\(model.source)|\(model.meStreamEnabled)|\(model.sourceLanguage.rawValue)|\(model.targetLanguage.rawValue)|\(model.provider.rawValue)"
    }

    private var isMicrophoneMeeting: Bool { model.source == MeetingStreamConfig.microphoneSource }

    @ViewBuilder
    private func streamColumn(_ role: MeetingStreamRole, items: [MeetingReadinessItem]) -> some View {
        let enabled = role == .partner ? !isMicrophoneMeeting : (model.meStreamEnabled || isMicrophoneMeeting)
        let pair = role == .me && !isMicrophoneMeeting
            ? (model.targetLanguage, model.sourceLanguage) : (model.sourceLanguage, model.targetLanguage)
        let onDevice = model.provider == .apple || model.provider == .onDevice
        VStack(alignment: .leading, spacing: TransToolsSpacing.xs) {
            HStack(spacing: TransToolsSpacing.s) {
                MeetingStreamLabel(role: role, compact: true)
                if enabled && !compact {
                    Text(role == .partner ? partnerSourceName : "Micro")
                        .font(TransToolsTypography.body.font.weight(.medium))
                        .lineLimit(1)
                    Text("\(pair.0.shortName) → \(pair.1.shortName)")
                        .font(TransToolsTypography.footnote.font)
                        .foregroundStyle(.glassSecondary)
                }
                Spacer(minLength: TransToolsSpacing.s)
                if role == .me && !isMicrophoneMeeting {
                    Toggle("Bật luồng Tôi", isOn: $model.meStreamEnabled)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                        .disabled(model.running)
                        .help("Dịch cả giọng của bạn qua micro (⌘⇧M)")
                        .accessibilityLabel("Luồng Tôi")
                        .accessibilityValue(model.meStreamEnabled ? "đang bật" : "đang tắt")
                }
            }
            if !enabled {
                Text(role == .partner ? "Đang dùng micro làm nguồn chính." : "Tắt. Bật để dịch cả giọng của bạn.")
                    .font(TransToolsTypography.footnote.font)
                    .foregroundStyle(.glassSecondary)
            } else if items.isEmpty {
                Label("Sẵn sàng · \(onDevice ? "Trên máy" : "Trực tuyến")", systemImage: "checkmark.circle")
                    .font(TransToolsTypography.footnote.font)
                    .foregroundStyle(.glassSecondary)
            } else {
                ForEach(items) { item in readinessRow(item) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Luồng \(role.label)")
    }

    private func readinessRow(_ item: MeetingReadinessItem) -> some View {
        HStack(spacing: TransToolsSpacing.s) {
            Image(systemName: item.severity == .blocking ? "exclamationmark.octagon" : "info.circle")
                .foregroundStyle((item.severity == .blocking ? TransToolsStatusColor.error : .warning).color)
            Text(item.text)
                .font(TransToolsTypography.footnote.font)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: TransToolsSpacing.xs)
            if let action = item.action {
                Button(action.title) { model.perform(action, for: item.role) }
                    .controlSize(.small)
                    .accessibilityLabel("\(action.title) cho luồng \(item.role.label)")
            }
        }
    }

    private var partnerSourceName: String {
        switch model.source {
        case "system": return "Âm thanh hệ thống"
        case "": return "Chưa chọn nguồn"
        default: return model.applications.first(where: { $0.bundleIdentifier == model.source })?.applicationName ?? model.source
        }
    }
}

/// Re-checks readiness when the inputs change and when the app comes back to the front.
private struct ReadinessRefresh: ViewModifier {
    let model: MeetingModel
    let key: String

    func body(content: Content) -> some View {
        content
            .task(id: key) { await model.refreshReadiness() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await model.refreshReadiness() }
            }
    }
}

extension View {
    /// The inset card of the menu bar panel: a faint fill and hairline over the glass.
    func meetingPanelCard() -> some View {
        modifier(MeetingPanelCard())
    }
}

private struct MeetingPanelCard: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        content
            .background(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.035), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07), lineWidth: 1))
    }
}

// MARK: - During the meeting (§2)

/// Per-stream state and the latest translation delay.
struct MeetingStreamStatusBar: View {
    @ObservedObject var model: MeetingModel

    var body: some View {
        TransToolsFlowLayout(spacing: TransToolsSpacing.s) {
            ForEach(roles, id: \.self) { role in
                if let status = model.streamStatus(role) { streamStatus(status) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Trạng thái các luồng")
    }

    private var roles: [MeetingStreamRole] {
        model.showsStreamLabels ? [.partner, .me] : [model.primaryRole]
    }

    @ViewBuilder
    private func streamStatus(_ status: MeetingModel.StreamStatus) -> some View {
        HStack(spacing: TransToolsSpacing.s) {
            if model.showsStreamLabels { MeetingStreamLabel(role: status.role, compact: true) }
            MeetingStatusChip(text: status.state.title, status: status.state.statusColor)
            MeetingStatusChip(text: status.recognizesOnDevice ? "Nhận diện trên máy" : "Nhận diện trực tuyến",
                              status: status.recognizesOnDevice ? .onDevice : .online)
            if let delay = status.recentDelay {
                let slow = model.latencyWarnings[status.role]?.isShown == true
                MeetingStatusChip(text: String(format: "Trễ dịch %.1f s", delay), status: slow ? .warning : .paused,
                                  systemImage: slow ? "exclamationmark.triangle" : "timer")
                    .help("Độ trễ dịch trung vị của 10 câu gần nhất")
            }
            if let issue = status.state.issue {
                Text(issue.message)
                    .font(TransToolsTypography.caption.font)
                    .foregroundStyle(status.state.statusColor.color)
                    .lineLimit(2)
                if let action = issue.action {
                    Button(action.title) { model.perform(action, for: status.role) }
                        .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Luồng \(status.role.label), \(status.state.title)")
    }
}

/// After the meeting: show the captions hidden as speaker echo (contracts/meeting-ui.md §2).
struct MeetingFilteredCaptionsToggle: View {
    @ObservedObject var model: MeetingModel

    var body: some View {
        let count = model.filteredCaptionCount
        if !model.running, count > 0 {
            Toggle("Hiện \(count) câu bị lọc (nghi tiếng vọng từ loa)", isOn: $model.showsFilteredCaptions)
                .toggleStyle(.checkbox)
                .font(TransToolsTypography.footnote.font)
                .help("Các câu micro bị coi là tiếng loa vọng lại; vẫn được lưu trong Sổ tay")
        }
    }
}
