import SwiftUI
import SharedCore

/// Settings → meeting glossary table (contracts/glossary.md "Giao diện quản lý"): term,
/// rendering, stream, enabled; add, inline edit, delete with undo, paste-import of text lines.
struct GlossaryEditorView: View {
    @ObservedObject var model: MeetingModel
    @State private var lastDeleted: (entry: GlossaryEntry, index: Int)?
    @State private var importing = false
    @State private var importText = ""
    @FocusState private var focusedTerm: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: TransToolsSpacing.s) {
            Text("Áp dụng cho cả hai luồng: giúp nhận diện đúng tên riêng, hiển thị đúng cách viết, giữ nguyên hoặc dịch theo ý bạn khi dịch bằng Apple trên máy và AI.")
                .font(TransToolsTypography.footnote.font)
                .foregroundStyle(.glassSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.glossary.entries.isEmpty {
                Text("Chưa có thuật ngữ. Thêm từng cụm, hoặc dán nhiều dòng dạng `thuật ngữ = cách dịch`.")
                    .font(TransToolsTypography.footnote.font)
                    .foregroundStyle(.glassSecondary)
                    .padding(.vertical, TransToolsSpacing.s)
            } else {
                header
                ForEach($model.glossary.entries) { $entry in
                    row($entry)
                }
            }

            HStack(spacing: TransToolsSpacing.s) {
                Button {
                    let entry = GlossaryEntry(sourceTerm: "")
                    model.glossary.entries.append(entry)
                    focusedTerm = entry.id
                } label: { Label("Thêm thuật ngữ", systemImage: "plus") }
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))

                Button { importing = true } label: { Label("Nhập từ văn bản…", systemImage: "doc.on.clipboard") }
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                    .help("Dán nhiều dòng: `thuật ngữ = cách dịch`, hoặc chỉ thuật ngữ để giữ nguyên")

                if let lastDeleted {
                    Button {
                        let index = min(lastDeleted.index, model.glossary.entries.count)
                        model.glossary.entries.insert(lastDeleted.entry, at: index)
                        self.lastDeleted = nil
                    } label: { Label("Hoàn tác xóa “\(lastDeleted.entry.trimmedTerm)”", systemImage: "arrow.uturn.backward") }
                        .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                }
                Spacer()
                Text("\(model.glossary.active(for: nil).count) thuật ngữ đang áp dụng")
                    .font(TransToolsTypography.caption.font)
                    .foregroundStyle(.glassSecondary)
            }
        }
        .sheet(isPresented: $importing) { importSheet }
    }

    private var header: some View {
        HStack(spacing: TransToolsSpacing.s) {
            Text("Bật").frame(width: 32, alignment: .leading)
            Text("Cụm từ").frame(maxWidth: .infinity, alignment: .leading)
            Text("Cách hiển thị").frame(width: 260, alignment: .leading)
            Text("Áp dụng cho").frame(width: 110, alignment: .leading)
            Color.clear.frame(width: 28)
        }
        .font(TransToolsTypography.caption.font.weight(.semibold))
        .foregroundStyle(.glassSecondary)
        .accessibilityHidden(true)
    }

    private func row(_ entry: Binding<GlossaryEntry>) -> some View {
        let problems = model.glossary.problems(of: entry.wrappedValue)
        let term = entry.wrappedValue.trimmedTerm.isEmpty ? "thuật ngữ mới" : entry.wrappedValue.trimmedTerm
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: TransToolsSpacing.s) {
                Toggle("Bật", isOn: entry.enabled)
                    .labelsHidden()
                    .frame(width: 32, alignment: .leading)
                    .accessibilityLabel("Áp dụng \(term)")
                    .accessibilityValue(entry.wrappedValue.enabled ? "đang bật" : "đang tắt")
                TextField("Cụm từ", text: entry.sourceTerm)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedTerm, equals: entry.wrappedValue.id)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Cụm từ")
                renderingEditor(entry, term: term)
                    .frame(width: 260, alignment: .leading)
                Picker("Áp dụng cho", selection: entry.appliesTo) {
                    ForEach(GlossaryEntry.Scope.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .frame(width: 110)
                .accessibilityLabel("Áp dụng cho luồng")
                Button {
                    delete(entry.wrappedValue)
                } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .frame(width: 28)
                    .help("Xóa thuật ngữ (có thể hoàn tác)")
                    .accessibilityLabel("Xóa \(term)")
            }
            if !problems.isEmpty {
                Text(problems.map(message).joined(separator: " "))
                    .font(TransToolsTypography.caption.font)
                    .foregroundStyle(TransToolsStatusColor.error.color)
                    .padding(.leading, 40)
            }
        }
    }

    @ViewBuilder
    private func renderingEditor(_ entry: Binding<GlossaryEntry>, term: String) -> some View {
        let isTranslate: Bool = { if case .translate = entry.wrappedValue.rendering { return true } else { return false } }()
        HStack(spacing: TransToolsSpacing.xs) {
            Picker("Cách hiển thị", selection: Binding(
                get: { isTranslate },
                set: { translate in
                    entry.wrappedValue.rendering = translate ? .translate(translationText(entry.wrappedValue)) : .keep
                })) {
                Text("Giữ nguyên").tag(false)
                Text("Dịch thành").tag(true)
            }
            .labelsHidden()
            .frame(width: 110)
            .accessibilityLabel("Cách hiển thị \(term)")
            if isTranslate {
                TextField("Cách dịch", text: Binding(
                    get: { translationText(entry.wrappedValue) },
                    set: { entry.wrappedValue.rendering = .translate($0) }))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Dịch \(term) thành")
            }
        }
    }

    private func translationText(_ entry: GlossaryEntry) -> String {
        if case .translate(let text) = entry.rendering { return text }
        return ""
    }

    private func message(_ problem: GlossaryEntry.Problem) -> String {
        switch problem {
        case .emptyTerm: return "Cần nhập cụm từ."
        case .duplicateTerm: return "Cụm từ đã có cho cùng luồng."
        case .emptyTranslation: return "Cần nhập cách dịch, hoặc chọn Giữ nguyên."
        }
    }

    private func delete(_ entry: GlossaryEntry) {
        guard let index = model.glossary.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        model.glossary.entries.remove(at: index)
        lastDeleted = (entry, index)
    }

    private var importSheet: some View {
        VStack(alignment: .leading, spacing: TransToolsSpacing.m) {
            Text("Nhập thuật ngữ từ văn bản").font(TransToolsTypography.headline.font)
            Text("Mỗi dòng một thuật ngữ: `thuật ngữ = cách dịch`, hoặc chỉ thuật ngữ để giữ nguyên. Cụm đã có sẽ được bỏ qua.")
                .font(TransToolsTypography.footnote.font)
                .foregroundStyle(.glassSecondary)
            TextEditor(text: $importText)
                .font(.system(.body, design: .monospaced))
                .frame(minWidth: 460, minHeight: 180)
                .accessibilityLabel("Văn bản thuật ngữ")
            HStack {
                Spacer()
                Button("Hủy") { importing = false; importText = "" }
                    .keyboardShortcut(.cancelAction)
                Button("Nhập \(MeetingGlossary.parseLegacy(importText).count) thuật ngữ") {
                    importEntries()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(MeetingGlossary.parseLegacy(importText).isEmpty)
            }
        }
        .padding(TransToolsSpacing.xl)
    }

    private func importEntries() {
        var glossary = model.glossary
        for entry in MeetingGlossary.parseLegacy(importText) {
            let exists = glossary.entries.contains {
                $0.appliesTo == entry.appliesTo && $0.trimmedTerm.caseInsensitiveCompare(entry.trimmedTerm) == .orderedSame
            }
            if !exists { glossary.entries.append(entry) }
        }
        model.glossary = glossary
        importing = false
        importText = ""
    }
}
