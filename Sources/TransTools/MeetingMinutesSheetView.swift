import SharedCore
import SwiftUI

/// Template minutes for one recording: generate with AI, export to Markdown / Word / PDF,
/// open an email draft, and turn action items into reminders one confirmed item at a time.
struct MeetingMinutesSheetView: View {
    @ObservedObject var model: MeetingModel
    let session: MeetingSession
    @Environment(\.dismiss) private var dismiss
    @State private var template: MeetingMinutesTemplate = .team
    @State private var minutes: MeetingMinutes?
    @State private var generating = false
    @State private var generation: Task<Void, Never>?
    @State private var message = ""
    @State private var showReminders = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Label("Biên bản", systemImage: "doc.richtext")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(TransToolsTheme.accent)
                Spacer()
                Button("Đóng") { dismiss() }
                    .buttonStyle(TransToolsActionButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
            Text(session.title).font(.system(size: 13)).foregroundStyle(.glassSecondary).lineLimit(2)

            Picker("Mẫu", selection: $template) {
                ForEach(MeetingMinutesTemplate.allCases) { item in
                    Label(item.title, systemImage: item.icon).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            TransToolsFlowLayout(spacing: 8) {
                Button(action: generate) {
                    Label(generating ? "Đang viết…" : (minutes?.template == template ? "Viết lại" : "Viết biên bản"), systemImage: "sparkles")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true))
                .disabled(generating || lockReason != nil || session.captions.isEmpty)
                .help("Tạo biên bản cuộc họp theo mẫu đã chọn bằng AI")
                if generating {
                    ProgressView().controlSize(.small)
                    Button("Hủy") { generation?.cancel(); generating = false }
                        .buttonStyle(TransToolsActionButtonStyle())
                }
                Menu {
                    ForEach(MeetingMinutesExporter.Format.allCases) { format in
                        Button(format.title) {
                            if let result = MeetingMinutesExporter.export(format, session: current, minutes: shownMinutes) { message = result }
                        }
                    }
                } label: {
                    Label("Xuất file", systemImage: "square.and.arrow.up")
                }
                .menuStyle(TransToolsDropdownMenuStyle())
                .fixedSize()
                Button {
                    message = MeetingMinutesExporter.openEmailDraft(current, minutes: shownMinutes)
                } label: {
                    Label("Soạn email", systemImage: "envelope")
                }
                .buttonStyle(TransToolsActionButtonStyle())
                .help("Mở bản nháp trong Mail. Không tự gửi: bạn tự thêm người nhận và bấm Gửi.")
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { showReminders.toggle() }
                } label: {
                    Label("Tạo lời nhắc", systemImage: "checklist")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: showReminders))
                .disabled((shownMinutes?.actionItems ?? []).isEmpty)
                .help("Chọn từng việc cần làm để thêm vào Nhắc nhở")
            }

            if let reason = lockReason {
                HStack(spacing: 10) {
                    Label(reason, systemImage: "lock.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.glassSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Thêm API key") {
                        dismiss()
                        PanelRouter.open(.settings(section: 1))
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: 28))
                }
            }

            Group {
                if showReminders, let shownMinutes {
                    MeetingRemindersPicker(session: current, items: shownMinutes.actionItems)
                } else {
                    preview
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(TransToolsTheme.accent.opacity(0.3)))

            if !message.isEmpty { Text(message).font(.system(size: 12)).foregroundStyle(.glassSecondary) }
            Text("AI chỉ dựa trên lời nói và ghi chú của bản ghi này. Hãy đọc lại trước khi gửi cho người khác.")
                .font(.system(size: 12)).foregroundStyle(.glassSecondary)
        }
        .padding(TransToolsLayout.page)
        .transToolsSheetSize(width: 760, height: 640)
        .background(TransToolsTheme.background)
        .onAppear(perform: load)
        .onDisappear { generation?.cancel() }
    }

    /// Latest saved copy of the recording (notes may have changed since the sheet opened).
    private var current: MeetingSession {
        model.sessions.first { $0.id == session.id } ?? session
    }

    private var lockReason: String? {
        if case .locked(let reason) = AIRouter.availability(for: .smart) { return reason }
        return nil
    }

    /// Generated minutes for the chosen template, else whatever insights exist so exports
    /// still work without AI.
    private var shownMinutes: MeetingMinutes? {
        guard let minutes else { return nil }
        if minutes.template == nil || minutes.template == template { return minutes }
        var plain = minutes
        plain.template = nil
        plain.sections = []
        return plain
    }

    private func load() {
        let saved = MeetingMinutesArchive().minutes(for: session.id)
        let live = MeetingInsightsStore.shared
        if let saved {
            minutes = saved
        } else if live.sessionID == session.id, !live.insights.isEmpty {
            minutes = MeetingMinutes(insights: live.insights)
        }
        if let chosen = saved?.template { template = chosen }
    }

    private func generate() {
        guard !generating, let ref = AIRouter.availability(for: .smart).model else { return }
        let session = current
        let template = template
        generating = true
        message = ref.connectionID == AIConnections.appleID ? "Đang viết bằng Apple Intelligence trên máy…" : ""
        generation = Task { @MainActor in
            defer { generating = false }
            do {
                let result = try await MeetingMinutesGenerator.generate(session, template: template, model: ref)
                guard !Task.isCancelled else { return }
                minutes = result
                showReminders = false
                try? MeetingMinutesArchive().save(result, for: session.id)
                message = "Đã viết \(template.heading.lowercased())."
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                message = "Chưa viết được biên bản: \(error.localizedDescription)"
            }
        }
    }

    private var preview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let shown = shownMinutes, !shown.isEmpty || shown.template != nil {
                    Text(MeetingMinutesExporter.title(current, minutes: shown))
                        .font(.system(size: 17, weight: .bold))
                    if shown.template == nil {
                        Text("Đang hiện tóm tắt trực tiếp. Bấm \"Viết biên bản bằng AI\" để có đủ các mục của mẫu \(template.title.lowercased()).")
                            .font(.system(size: 12)).foregroundStyle(.glassSecondary)
                    }
                    ForEach(Array(MeetingMinutesExporter.blocks(shown).enumerated()), id: \.offset) { _, block in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(block.title)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(TransToolsTheme.accent)
                            if block.items.isEmpty {
                                Text("Không có").font(.system(size: 13)).foregroundStyle(.glassSecondary)
                            }
                            ForEach(Array(block.items.enumerated()), id: \.offset) { _, line in
                                HStack(alignment: .firstTextBaseline, spacing: 7) {
                                    switch block.kind {
                                    case .paragraph: EmptyView()
                                    case .bullets: Text("•").foregroundStyle(TransToolsTheme.accent)
                                    case .tasks: Image(systemName: "square").font(.system(size: 11)).foregroundStyle(TransToolsTheme.accent)
                                    }
                                    Text(line).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                } else {
                    TransToolsEmptyState(
                        icon: template.icon,
                        title: "Chưa có biên bản",
                        message: "Chọn mẫu rồi bấm \"Viết biên bản bằng AI\". Mỗi mẫu có quyết định, rủi ro, câu hỏi còn mở và việc cần làm. Vẫn xuất được file chỉ gồm ghi chú và toàn văn."
                    )
                    .frame(maxWidth: .infinity)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One row per action item; each reminder is created only when its own button is pressed.
private struct MeetingRemindersPicker: View {
    let session: MeetingSession
    let items: [MeetingInsights.ActionItem]
    @State private var titles: [String] = []
    @State private var dueDates: [Date?] = []
    @State private var created: Set<Int> = []
    @State private var status = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Bấm \"Thêm\" ở từng việc để tạo lời nhắc trong danh sách mặc định của Nhắc nhở. Không có việc nào được thêm tự động.")
                .font(.system(size: 12))
                .foregroundStyle(.glassSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        if index < titles.count { row(index, item: item) }
                    }
                }
            }
            if !status.isEmpty { Text(status).font(.system(size: 12)).foregroundStyle(.glassSecondary) }
        }
        .onAppear {
            titles = items.map(\.task)
            dueDates = items.map { MeetingRemindersService.dueDate(from: $0.due) }
        }
    }

    private func row(_ index: Int, item: MeetingInsights.ActionItem) -> some View {
        let done = created.contains(index)
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                TextField("Nội dung", text: $titles[index])
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .disabled(done)
                HStack(spacing: 8) {
                    if let owner = item.owner, !owner.isEmpty {
                        Label(owner, systemImage: "person").font(.system(size: 11)).foregroundStyle(.glassSecondary)
                    }
                    if let due = dueDates[index] {
                        DatePicker("Hạn", selection: Binding(get: { due }, set: { dueDates[index] = $0 }), displayedComponents: .date)
                            .labelsHidden()
                            .controlSize(.small)
                            .disabled(done)
                        Button { dueDates[index] = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.glassSecondary).disabled(done).help("Bỏ hạn")
                    } else {
                        Button { dueDates[index] = Calendar.current.startOfDay(for: Date()) } label: {
                            Label(item.due.map { "Đặt hạn (\($0))" } ?? "Đặt hạn", systemImage: "calendar.badge.plus")
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(TransToolsTheme.accent)
                        .disabled(done)
                    }
                }
            }
            Spacer()
            Button {
                Task { await create(index, item: item) }
            } label: {
                Label(done ? "Đã thêm" : "Thêm", systemImage: done ? "checkmark" : "plus")
            }
            .buttonStyle(TransToolsActionButtonStyle(prominent: !done, height: 28))
            .disabled(done || titles[index].trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .transToolsPanel()
    }

    @MainActor private func create(_ index: Int, item: MeetingInsights.ActionItem) async {
        let service = MeetingRemindersService.shared
        if let denied = await service.ensureAccess() { status = denied; return }
        do {
            var edited = item
            edited.task = titles[index].trimmingCharacters(in: .whitespaces)
            _ = try service.create(title: edited.task, notes: MeetingRemindersService.notes(for: edited, session: session), due: dueDates[index])
            created.insert(index)
            status = "Đã thêm \"\(edited.task)\" vào Nhắc nhở."
        } catch {
            status = "Chưa thêm được: \(error.localizedDescription)"
        }
    }
}
