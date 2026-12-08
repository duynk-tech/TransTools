import SharedCore
import SwiftUI

/// Settings for the unified AI layer: the free on-device model, which model each kind of
/// task uses, and extra connections (OpenRouter, Groq, local servers, custom endpoints).
struct AIConnectionsSettingsView: View {
    @State private var revision = 0
    @State private var showingAddCustom = false

    private var primaryConnections: [AIConnection] {
        let order = ["gemini", "openai", "claude", "deepseek"]
        return order.compactMap { id in AIConnections.all.first(where: { $0.id == id }) }
    }

    private var extraConnections: [AIConnection] {
        let primaryIDs: Set<String> = ["openai", "claude", "gemini", "deepseek", AIConnections.appleID]
        return AIConnections.all.filter { !primaryIDs.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.groupSpacing) {
            SettingsGroup("Model miễn phí trên máy") { freeModelRow }
            SettingsGroup("Model cho từng loại việc") {
                ForEach(Array(AITask.allCases.enumerated()), id: \.element.id) { index, task in
                    if index > 0 { SettingsDivider() }
                    AITaskRoutingRow(task: task)
                }
            }
            SettingsGroup("Nhà cung cấp AI phổ biến (BYOK)",
                          footer: "Nhập API Key để mở khoá các model mạnh cho dịch ngữ cảnh, viết lại câu, AI Agent và luyện hội thoại.") {
                ForEach(Array(primaryConnections.enumerated()), id: \.element.id) { index, connection in
                    if index > 0 { SettingsDivider.afterIcon }
                    AIConnectionRow(connection: connection) { revision += 1 }
                }
            }
            SettingsGroup("Nhà cung cấp khác & máy chủ trên máy",
                          footer: "Mọi endpoint tương thích OpenAI đều dùng được: OpenRouter, Groq, Mistral, xAI, Ollama, LM Studio hoặc máy chủ riêng.") {
                Button {
                    showingAddCustom = true
                } label: {
                    Label("Thêm endpoint", systemImage: "plus")
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: TransToolsControlSize.compact.height))
            } content: {
                if extraConnections.isEmpty {
                    SettingsRow("Chưa có endpoint nào")
                }
                ForEach(Array(extraConnections.enumerated()), id: \.element.id) { index, connection in
                    if index > 0 { SettingsDivider.afterIcon }
                    AIConnectionRow(connection: connection) { revision += 1 }
                }
            }
        }
        .id(revision)
        .sheet(isPresented: $showingAddCustom) {
            AICustomConnectionSheet { revision += 1 }
        }
    }

    private var freeModelRow: some View {
        HStack(alignment: .center, spacing: 12) {
            SettingsIconBadge(symbol: "apple.intelligence", color: TransToolsTheme.accentSecondary, size: SettingsMetrics.rowIcon)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Apple Intelligence · miễn phí trên máy")
                        .font(.system(size: 13))
                    statusBadge(AppleOnDeviceModel.isAvailable ? "Sẵn sàng" : "Chưa dùng được", ok: AppleOnDeviceModel.isAvailable)
                }
                Text(AppleOnDeviceModel.unavailableReason
                     ?? "Khi chưa có API key, tóm tắt, ghi chú và trò chuyện tự dùng model này. Dữ liệu không rời khỏi máy. Agent (dùng công cụ) vẫn cần một nhà cung cấp có key hoặc Ollama.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SettingsMetrics.rowInset)
        .padding(.vertical, SettingsMetrics.rowVertical)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

func statusBadge(_ text: String, ok: Bool) -> some View {
    Text(text)
        .font(.system(size: 9.5, weight: .bold))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background((ok ? Color.green : Color.glassSecondary).opacity(0.14), in: Capsule())
        .foregroundStyle(ok ? Color.green : Color.glassSecondary)
}

/// Picker for which connection a task uses. "Tự động" follows the router's order.
private struct AITaskRoutingRow: View {
    let task: AITask
    @State private var choice: String = ""

    private var options: [AIConnection] {
        AIConnections.all.filter { $0.isConfigured && (!task.needsTools || $0.supportsTools) }
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).font(.system(size: 13))
                availabilityText.font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 12)
            TransToolsPickerMenu(title: task.title, selection: $choice,
                                 current: options.first { $0.id == choice }.map { "\($0.name) · \(AIConnections.model(for: $0))" } ?? "Tự động",
                                 size: .compact) {
                Text("Tự động").tag("")
                ForEach(options) { connection in
                    Text("\(connection.name) · \(AIConnections.model(for: connection))").tag(connection.id)
                }
            }
            .frame(maxWidth: 260, alignment: .trailing)
            .onChange(of: choice) { _, id in
                guard let connection = AIConnections.connection(id) else { AIRouter.setChoice(nil, for: task); return }
                AIRouter.setChoice(AIModelRef(connectionID: id, model: AIConnections.model(for: connection)), for: task)
            }
        }
        .padding(.horizontal, SettingsMetrics.rowInset)
        .padding(.vertical, SettingsMetrics.rowVertical)
        .frame(minHeight: SettingsMetrics.rowMinHeight)
        .onAppear { choice = AIRouter.savedChoice(for: task)?.connectionID ?? "" }
    }

    private var availabilityText: Text {
        switch AIRouter.availability(for: task) {
        case .ready(let ref, let free):
            let name = AIConnections.connection(ref.connectionID)?.name ?? ref.connectionID
            return Text(free ? "Đang dùng \(name) (miễn phí)" : "Đang dùng \(name) · \(ref.model)")
        case .locked(let reason):
            return Text(Image(systemName: "lock.fill")) + Text(" ") + Text(reason)
        }
    }
}

/// Key, model and connection test for one connection.
private struct AIConnectionRow: View {
    let connection: AIConnection
    let onChange: () -> Void
    @State private var keyDraft = ""
    @State private var modelDraft = ""
    @State private var models: [String] = []
    @State private var status = ""
    @State private var busy = false
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) { expanded.toggle() }
            } label: {
                HStack(spacing: 12) {
                    SettingsIconBadge(symbol: connection.icon, color: Color(white: 0.42), size: SettingsMetrics.rowIcon)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(connection.name).font(.system(size: 13))
                        Text(connection.isLocal ? connection.baseURL : AIConnections.model(for: connection))
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if connection.requiresKey {
                        statusBadge(connection.isConfigured ? "Đã lưu key" : "Chưa có key", ok: connection.isConfigured)
                    } else {
                        statusBadge("Không cần key", ok: true)
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.glassSecondary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .transToolsButtonCursor()

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    if connection.requiresKey {
                        HStack(spacing: 8) {
                            SecureField(connection.isConfigured ? "Đã lưu · nhập để thay key" : "Dán API key", text: $keyDraft)
                                .textFieldStyle(.roundedBorder)
                            Button("Lưu key") { saveKey() }
                                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 28))
                                .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                            if connection.isConfigured {
                                Button("Xoá key") { clearKey() }
                                    .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 28))
                            }
                            if let link = connection.keyURL, let url = URL(string: link) {
                                Link("Lấy key", destination: url).font(.system(size: 11.5))
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        TextField("Model", text: $modelDraft)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { updateModel(modelDraft) }
                        if !models.isEmpty {
                            Menu("Chọn") {
                                ForEach(models.prefix(80), id: \.self) { id in
                                    Button(id) { modelDraft = id; updateModel(id) }
                                }
                            }
                            .fixedSize()
                        }
                        Button("Lấy danh sách") { Task { await loadModels() } }
                            .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 28))
                            .disabled(busy || !connection.isConfigured)
                        Button("Kiểm tra") { Task { await test() } }
                            .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 28))
                            .disabled(busy || !connection.isConfigured)
                        if !connection.isBuiltIn {
                            Button(role: .destructive) {
                                AIConnections.removeCustom(connection.id)
                                NotificationCenter.default.post(name: AIRouter.changed, object: nil)
                                onChange()
                            } label: { Image(systemName: "trash") }
                            .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 28))
                            .help("Xoá endpoint này")
                        }
                    }
                    if busy { ProgressView().controlSize(.small) }
                    if !status.isEmpty {
                        Text(status).font(.system(size: 11)).foregroundStyle(.glassSecondary).textSelection(.enabled)
                    }
                }
                .padding(.leading, SettingsMetrics.rowIcon + 12)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, SettingsMetrics.rowInset)
        .padding(.vertical, SettingsMetrics.rowVertical)
        .onAppear { modelDraft = AIConnections.model(for: connection) }
    }

    private func updateModel(_ newModel: String) {
        let trimmed = newModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        AIConnections.setModel(trimmed, for: connection)
        if let legacy = AIProvider(rawValue: connection.id) {
            MeetingModel.shared?.updateModelName(trimmed, for: legacy)
        }
        NotificationCenter.default.post(name: AIRouter.changed, object: nil)
        onChange()
    }

    private func saveKey() {
        let trimmed = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try CredentialStore.save(trimmed, id: connection.id)
            if let legacy = AIProvider(rawValue: connection.id) {
                MeetingModel.shared?.saveKeyForProvider(trimmed, for: legacy)
            }
            keyDraft = ""
            status = "Đã lưu key (mã hoá trên máy)."
            NotificationCenter.default.post(name: AIRouter.changed, object: nil)
            onChange()
        } catch {
            status = "Chưa lưu được key: \(error.localizedDescription)"
        }
    }

    private func clearKey() {
        do {
            try CredentialStore.save("", id: connection.id)
            if let legacy = AIProvider(rawValue: connection.id) {
                MeetingModel.shared?.saveKeyForProvider("", for: legacy)
            }
            status = "Đã xoá API key."
            NotificationCenter.default.post(name: AIRouter.changed, object: nil)
            onChange()
        } catch {
            status = "Chưa xoá được key: \(error.localizedDescription)"
        }
    }

    private func loadModels() async {
        busy = true; defer { busy = false }
        do {
            models = try await AIConnections.fetchModels(connection)
            status = "Có \(models.count) model."
        } catch {
            status = error.localizedDescription
        }
    }

    private func test() async {
        busy = true; defer { busy = false }
        AIConnections.setModel(modelDraft, for: connection)
        let started = Date()
        do {
            let reply = try await AI.generateText(AIRequest(
                model: AIModelRef(connectionID: connection.id, model: AIConnections.model(for: connection)),
                messages: [.user("Reply with exactly: OK")], maxTokens: 16))
            status = String(format: "✓ Kết nối được · trả lời \"%@\" sau %.1fs", String(reply.prefix(40)), Date().timeIntervalSince(started))
        } catch {
            status = "✗ " + error.localizedDescription
        }
    }
}

/// Adds a user-defined OpenAI-compatible endpoint.
private struct AICustomConnectionSheet: View {
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var baseURL = "https://"
    @State private var model = ""
    @State private var key = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Thêm endpoint tương thích OpenAI").font(.system(size: 15, weight: .bold))
            TextField("Tên hiển thị (ví dụ: Máy chủ công ty)", text: $name).textFieldStyle(.roundedBorder)
            TextField("Base URL (ví dụ: https://api.example.com/v1)", text: $baseURL).textFieldStyle(.roundedBorder)
            TextField("Model mặc định", text: $model).textFieldStyle(.roundedBorder)
            SecureField("API key (bỏ trống nếu không cần)", text: $key).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Huỷ") { dismiss() }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: false, height: 30))
                Button("Thêm") { save() }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 30))
                    .disabled(!isValid)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && URL(string: baseURL)?.host != nil && !model.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func save() {
        let id = "custom-\(UUID().uuidString.prefix(8))"
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        AIConnections.saveCustom(AIConnection(
            id: id, name: name.trimmingCharacters(in: .whitespaces), format: .openAICompatible,
            baseURL: baseURL.trimmingCharacters(in: .whitespaces), requiresKey: !trimmedKey.isEmpty,
            isBuiltIn: false, defaultModel: model.trimmingCharacters(in: .whitespaces), icon: "server.rack"))
        if !trimmedKey.isEmpty { try? CredentialStore.save(trimmedKey, id: id) }
        onSave()
        dismiss()
    }
}
