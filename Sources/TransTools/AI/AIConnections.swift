import Foundation

/// Wire protocol a connection speaks.
enum AIWireFormat: String, Codable, Sendable {
    case openAICompatible
    case anthropic
    case gemini
    /// Apple Intelligence on-device model (FoundationModels); free, no key.
    case appleOnDevice
}

/// One place the app can send AI requests to: a cloud provider, a local server such as
/// Ollama, a user-added OpenAI-compatible endpoint, or the on-device Apple model.
struct AIConnection: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var format: AIWireFormat
    var baseURL: String
    var requiresKey: Bool
    var isBuiltIn: Bool = true
    var keyURL: String?
    var defaultModel: String
    var icon: String = "sparkles"

    var supportsTools: Bool { format != .appleOnDevice }
    var isLocal: Bool { format == .appleOnDevice || baseURL.contains("localhost") || baseURL.contains("127.0.0.1") }
    var key: String { requiresKey ? CredentialStore.read(id: id).trimmingCharacters(in: .whitespacesAndNewlines) : "" }
    /// Usable without asking the user for anything else.
    var isConfigured: Bool {
        if format == .appleOnDevice { return AppleOnDeviceModel.isAvailable }
        return !requiresKey || !key.isEmpty
    }
}

enum AIConnections {
    static let appleID = "apple-intelligence"
    private static let customKey = "TransTools_AICustomConnections"

    static let builtIn: [AIConnection] = [
        AIConnection(id: appleID, name: "Apple Intelligence (trên máy)", format: .appleOnDevice, baseURL: "", requiresKey: false,
                     defaultModel: "on-device", icon: "apple.intelligence"),
        AIConnection(id: "openai", name: "OpenAI", format: .openAICompatible, baseURL: "https://api.openai.com/v1", requiresKey: true,
                     keyURL: "https://platform.openai.com/api-keys", defaultModel: "gpt-4.1-mini", icon: "cpu"),
        AIConnection(id: "claude", name: "Anthropic Claude", format: .anthropic, baseURL: "https://api.anthropic.com/v1", requiresKey: true,
                     keyURL: "https://console.anthropic.com/settings/keys", defaultModel: "claude-haiku-4-5", icon: "brain"),
        AIConnection(id: "gemini", name: "Google Gemini", format: .gemini, baseURL: "https://generativelanguage.googleapis.com/v1beta", requiresKey: true,
                     keyURL: "https://aistudio.google.com/apikey", defaultModel: "gemini-3.5-flash-lite", icon: "sparkles"),
        AIConnection(id: "deepseek", name: "DeepSeek", format: .openAICompatible, baseURL: "https://api.deepseek.com", requiresKey: true,
                     keyURL: "https://platform.deepseek.com/api_keys", defaultModel: "deepseek-chat", icon: "network"),
        AIConnection(id: "openrouter", name: "OpenRouter", format: .openAICompatible, baseURL: "https://openrouter.ai/api/v1", requiresKey: true,
                     keyURL: "https://openrouter.ai/keys", defaultModel: "openrouter/auto", icon: "arrow.triangle.branch"),
        AIConnection(id: "groq", name: "Groq", format: .openAICompatible, baseURL: "https://api.groq.com/openai/v1", requiresKey: true,
                     keyURL: "https://console.groq.com/keys", defaultModel: "llama-3.3-70b-versatile", icon: "bolt"),
        AIConnection(id: "mistral", name: "Mistral", format: .openAICompatible, baseURL: "https://api.mistral.ai/v1", requiresKey: true,
                     keyURL: "https://console.mistral.ai/api-keys", defaultModel: "mistral-small-latest", icon: "wind"),
        AIConnection(id: "xai", name: "xAI Grok", format: .openAICompatible, baseURL: "https://api.x.ai/v1", requiresKey: true,
                     keyURL: "https://console.x.ai", defaultModel: "grok-3-mini", icon: "xmark.circle"),
        AIConnection(id: "ollama", name: "Ollama (trên máy)", format: .openAICompatible, baseURL: "http://localhost:11434/v1", requiresKey: false,
                     defaultModel: "llama3.2", icon: "desktopcomputer"),
        AIConnection(id: "lmstudio", name: "LM Studio (trên máy)", format: .openAICompatible, baseURL: "http://localhost:1234/v1", requiresKey: false,
                     defaultModel: "local-model", icon: "server.rack"),
    ]

    static var custom: [AIConnection] {
        guard let data = UserDefaults.standard.data(forKey: customKey),
              let list = try? JSONDecoder().decode([AIConnection].self, from: data) else { return [] }
        return list
    }

    static var all: [AIConnection] { builtIn + custom }

    static func connection(_ id: String) -> AIConnection? { all.first { $0.id == id } }

    static func saveCustom(_ connection: AIConnection) {
        var list = custom.filter { $0.id != connection.id }
        var item = connection
        item.isBuiltIn = false
        list.append(item)
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: customKey) }
    }

    static func removeCustom(_ id: String) {
        let list = custom.filter { $0.id != id }
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: customKey) }
    }

    /// Model the user picked for a connection, or its default.
    static func model(for connection: AIConnection) -> String {
        let saved = UserDefaults.standard.string(forKey: "AIModel_\(connection.id)")?.trimmingCharacters(in: .whitespaces) ?? ""
        return saved.isEmpty ? connection.defaultModel : saved
    }

    static func setModel(_ model: String, for connection: AIConnection) {
        UserDefaults.standard.set(model, forKey: "AIModel_\(connection.id)")
        NotificationCenter.default.post(name: AIRouter.changed, object: nil)
    }

    /// Models the connection offers. Built-in Gemini / Claude reuse the existing lister.
    static func fetchModels(_ connection: AIConnection) async throws -> [String] {
        switch connection.format {
        case .appleOnDevice:
            return ["on-device"]
        case .anthropic, .gemini:
            guard let provider = AIProvider(rawValue: connection.id) else { return [connection.defaultModel] }
            return try await AITransport.models(provider: provider, key: connection.key, session: AI.urlSession)
        case .openAICompatible:
            guard let url = URL(string: connection.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/models") else {
                throw AIError.unavailable("Địa chỉ \(connection.name) không hợp lệ.")
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            if !connection.key.isEmpty { request.setValue("Bearer \(connection.key)", forHTTPHeaderField: "Authorization") }
            let (data, response) = try await AI.urlSession.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(status) else { throw AIError.from(status: status, body: data, connection: connection.name) }
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let ids = (object?["data"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
            guard !ids.isEmpty else { throw AIError.unavailable("\(connection.name) không trả về model nào.") }
            return ids.sorted()
        }
    }

    /// Local servers have no key, so being configured is not enough: they must answer.
    static func isReachable(_ connection: AIConnection, timeout: TimeInterval = 1.5) async -> Bool {
        guard connection.isLocal, connection.format == .openAICompatible,
              let url = URL(string: connection.baseURL + "/models") else { return connection.isConfigured }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        guard let (_, response) = try? await AI.urlSession.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }
}

// MARK: - Task routing & feature gating

/// What a feature needs from a model. Each task can be pointed at a different model in
/// Settings; otherwise the router picks the best configured one.
enum AITask: String, CaseIterable, Identifiable, Sendable {
    /// Short, latency sensitive work: live translation, rewriting, quick replies.
    case quick
    /// Longer reasoning: summaries, minutes, lesson generation.
    case smart
    /// Tool calling agents.
    case agent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quick: return "Dịch & trả lời nhanh"
        case .smart: return "Tóm tắt & biên bản"
        case .agent: return "Agent (dùng công cụ)"
        }
    }

    var needsTools: Bool { self == .agent }
}

enum AIAvailability: Equatable {
    case ready(AIModelRef, freeDefault: Bool)
    case locked(String)

    var model: AIModelRef? {
        if case .ready(let model, _) = self { return model }
        return nil
    }
}

enum AIRouter {
    private static let legacyMigrationKey = "TransTools_LegacyAIMigrated_v1"
    static func choiceKey(_ task: AITask) -> String { "TransTools_AIModel_\(task.rawValue)" }

    static func savedChoice(for task: AITask) -> AIModelRef? {
        guard let data = UserDefaults.standard.data(forKey: choiceKey(task)) else { return nil }
        return try? JSONDecoder().decode(AIModelRef.self, from: data)
    }

    static func setChoice(_ ref: AIModelRef?, for task: AITask) {
        if let ref, let data = try? JSONEncoder().encode(ref) {
            UserDefaults.standard.set(data, forKey: choiceKey(task))
        } else {
            UserDefaults.standard.removeObject(forKey: choiceKey(task))
        }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static let changed = Notification.Name("TransToolsAIRoutingChanged")

    /// One-time idempotent migration from legacy `AIProvider` / `AICoPilotProvider` / `AICoPilotModel_*`
    /// UserDefaults into unified `AIRouter` task slots without erasing existing keys or choices.
    static func migrateLegacyChoicesIfNeeded() {
        migrateLegacyChoices(in: .standard) { CredentialStore.read(id: $0) }
    }

    @discardableResult
    static func migrateLegacyChoices(in defaults: UserDefaults, readKey: (String) -> String) -> Bool {
        guard !defaults.bool(forKey: legacyMigrationKey) else { return false }
        let keyedIDs: Set<String> = ["openai", "claude", "gemini", "deepseek"]

        func resolvedLegacyRef(providerID: String?, modelPrefix: String) -> AIModelRef? {
            guard let id = providerID, keyedIDs.contains(id), let conn = AIConnections.connection(id) else { return nil }
            let trimmedKey = readKey(id).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedKey.isEmpty else { return nil }

            let primaryModel = defaults.string(forKey: "AIModel_\(id)")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let scopedModel = defaults.string(forKey: "\(modelPrefix)\(id)")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var chosen = !scopedModel.isEmpty ? scopedModel : primaryModel
            if chosen.isEmpty || (id == "gemini" && chosen == "gemini-1.5-flash") {
                chosen = conn.defaultModel
            }
            if primaryModel.isEmpty || (id == "gemini" && primaryModel == "gemini-1.5-flash") {
                defaults.set(chosen, forKey: "AIModel_\(id)")
            }
            return AIModelRef(connectionID: id, model: chosen)
        }

        let legacyPrimary = defaults.string(forKey: "AIProvider")
        let legacyCoPilot = defaults.string(forKey: "AICoPilotProvider")
        let quickRef = resolvedLegacyRef(providerID: legacyPrimary, modelPrefix: "AIModel_")
            ?? resolvedLegacyRef(providerID: legacyCoPilot, modelPrefix: "AICoPilotModel_")
        let smartRef = resolvedLegacyRef(providerID: legacyCoPilot, modelPrefix: "AICoPilotModel_")
            ?? resolvedLegacyRef(providerID: legacyPrimary, modelPrefix: "AIModel_")

        if defaults.data(forKey: choiceKey(.quick)) == nil, let quickRef,
           let data = try? JSONEncoder().encode(quickRef) {
            defaults.set(data, forKey: choiceKey(.quick))
        }
        if defaults.data(forKey: choiceKey(.smart)) == nil, let smartRef,
           let data = try? JSONEncoder().encode(smartRef) {
            defaults.set(data, forKey: choiceKey(.smart))
        }
        if defaults.data(forKey: choiceKey(.agent)) == nil,
           let candidate = smartRef ?? quickRef,
           AIConnections.connection(candidate.connectionID)?.supportsTools == true,
           let data = try? JSONEncoder().encode(candidate) {
            defaults.set(data, forKey: choiceKey(.agent))
        }

        defaults.set(true, forKey: legacyMigrationKey)
        return true
    }

    static var isAnyModelReady: Bool { availability(for: .quick).model != nil }

    static func activeDescription(for task: AITask) -> String {
        switch availability(for: task) {
        case .ready(let ref, _):
            let name = AIConnections.connection(ref.connectionID)?.name ?? ref.connectionID
            return "\(name) · \(ref.model)"
        case .locked:
            return "Chưa cấu hình AI"
        }
    }

    /// Model for a task: the user's choice when still usable, then any configured paid
    /// provider, then the free on-device model. Agents need a tool-capable connection;
    /// with none configured the feature is locked until a key is added.
    static func availability(for task: AITask) -> AIAvailability {
        migrateLegacyChoicesIfNeeded()
        func usable(_ ref: AIModelRef) -> Bool {
            guard let connection = AIConnections.connection(ref.connectionID), connection.isConfigured else { return false }
            return !task.needsTools || connection.supportsTools
        }
        if let saved = savedChoice(for: task), usable(saved) {
            return .ready(saved, freeDefault: saved.connectionID == AIConnections.appleID)
        }
        for connection in AIConnections.all where connection.requiresKey && connection.isConfigured {
            if task.needsTools && !connection.supportsTools { continue }
            return .ready(AIModelRef(connectionID: connection.id, model: AIConnections.model(for: connection)), freeDefault: false)
        }
        if !task.needsTools, AppleOnDeviceModel.isAvailable {
            return .ready(AIModelRef(connectionID: AIConnections.appleID, model: "on-device"), freeDefault: true)
        }
        if task.needsTools {
            return .locked("Tính năng này cần một model hỗ trợ agent. Thêm API key (OpenAI, Claude, Gemini…) hoặc bật Ollama / LM Studio trong Cài đặt › AI.")
        }
        return .locked(AppleOnDeviceModel.unavailableReason ?? "Chưa có model AI. Thêm API key trong Cài đặt › AI để dùng tính năng này.")
    }

    /// Best configured external Cloud Vision model (Gemini, OpenAI, Claude, OpenRouter, xAI…) when available.
    static func cloudVisionModel() -> (model: AIModelRef, name: String)? {
        let visionCapableIDs: Set<String> = ["gemini", "openai", "claude", "openrouter", "xai", "mistral"]
        for task in [AITask.smart, .agent, .quick] {
            if let saved = savedChoice(for: task),
               saved.connectionID != AIConnections.appleID,
               let conn = AIConnections.connection(saved.connectionID),
               conn.isConfigured,
               (visionCapableIDs.contains(conn.id) || !conn.isBuiltIn) {
                return (saved, conn.name)
            }
        }
        // Prefer Gemini / OpenAI / Claude / OpenRouter in order when configured with an API key.
        let priority = ["gemini", "openai", "claude", "openrouter", "xai", "mistral"]
        for id in priority {
            if let conn = AIConnections.connection(id), conn.isConfigured {
                return (AIModelRef(connectionID: conn.id, model: AIConnections.model(for: conn)), conn.name)
            }
        }
        for conn in AIConnections.custom where conn.isConfigured {
            return (AIModelRef(connectionID: conn.id, model: AIConnections.model(for: conn)), conn.name)
        }
        return nil
    }
}
