import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Unified AI entry point in the spirit of the Vercel AI SDK: one request type, streaming
/// text, structured output and tool-calling agents, whatever provider is behind it.
enum AI {
    /// Swapped in tests to serve canned streams.
    nonisolated(unsafe) static var urlSession: URLSession = .shared

    // MARK: Streaming

    static func stream(_ request: AIRequest) -> AsyncThrowingStream<AIStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let connection = AIConnections.connection(request.model.connectionID) else {
                        throw AIError.unavailable("Không tìm thấy kết nối AI \(request.model.connectionID).")
                    }
                    if connection.format == .appleOnDevice {
                        try await AppleOnDeviceModel.stream(request) { continuation.yield($0) }
                        continuation.finish()
                        return
                    }
                    if connection.requiresKey && connection.key.isEmpty { throw AIError.notConfigured(connection.name) }
                    guard let adapter = AIAdapters.adapter(for: connection.format) else { throw AIError.unavailable(connection.name) }
                    let http = try adapter.makeRequest(request, connection: connection, key: connection.key)
                    let (bytes, response) = try await urlSession.bytes(for: http)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard (200...299).contains(status) else {
                        var body = Data()
                        for try await byte in bytes { body.append(byte); if body.count > 32_000 { break } }
                        throw AIError.from(status: status, body: body, connection: connection.name)
                    }
                    let parser = adapter.makeParser()
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard let payload = SSELineParser.payload(of: line) else { continue }
                        for event in try parser.consume(payload) { continuation.yield(event) }
                    }
                    for event in parser.finish() { continuation.yield(event) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Text deltas only.
    static func streamText(_ request: AIRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await event in stream(request) {
                        if case .textDelta(let text) = event { continuation.yield(text) }
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func generateText(_ request: AIRequest) async throws -> String {
        var text = ""
        for try await delta in streamText(request) { text += delta }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AIError.emptyResponse }
        return trimmed
    }

    static func generateText(_ request: AIRequest, timeout: TimeInterval) async throws -> String {
        let onDevice = AIConnections.connection(request.model.connectionID)?.format == .appleOnDevice
        let budget = onDevice ? max(timeout, 45) : min(180, max(1, timeout))
        return try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await generateText(request) }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(budget * 1_000_000_000))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }

    /// Decodes the model's JSON answer into `T`. One repair round-trip when the JSON is
    /// malformed, then the error is surfaced.
    static func generateObject<T: Decodable>(_ type: T.Type, _ request: AIRequest, schema: String? = nil) async throws -> T {
        var request = request
        request.responseFormat = .json(schema: schema)
        let raw = try await generateText(request)
        if let value = decode(T.self, from: raw) { return value }
        var repair = request
        repair.messages.append(.assistant(raw))
        repair.messages.append(.user("JSON trên không hợp lệ hoặc sai cấu trúc. Trả lại đúng một đối tượng JSON hợp lệ, không giải thích."))
        let fixed = try await generateText(repair)
        if let value = decode(T.self, from: fixed) { return value }
        throw AIError.invalidJSON(String(fixed.prefix(200)))
    }

    /// Extracts the outermost JSON object or array, tolerating ```json fences and prose.
    static func decode<T: Decodable>(_ type: T.Type, from raw: String) -> T? {
        let candidates = [raw, extractJSON(raw)].compactMap { $0 }
        for candidate in candidates {
            if let value = try? JSONDecoder().decode(T.self, from: Data(candidate.utf8)) { return value }
        }
        return nil
    }

    static func extractJSON(_ text: String) -> String? {
        guard let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }
        let closing: Character = text[start] == "{" ? "}" : "]"
        guard let end = text.lastIndex(of: closing), end > start else { return nil }
        return String(text[start...end])
    }

    // MARK: Convenience for feature code

    /// One prompt in, text out, routed to the model chosen for `task`.
    static func complete(
        _ prompt: String,
        task: AITask = .quick,
        system: String? = nil,
        temperature: Double? = nil,
        maxTokens: Int = 4096,
        timeout: TimeInterval = 45
    ) async throws -> String {
        let model: AIModelRef
        switch AIRouter.availability(for: task) {
        case .ready(let resolved, _):
            model = resolved
        case .locked(let reason):
            throw AIError.unavailable(reason)
        }
        let request = AIRequest(model: model, system: system, messages: [.user(prompt)], temperature: temperature, maxTokens: maxTokens)
        return try await generateText(request, timeout: timeout)
    }
}

// MARK: - Agent

/// A tool the model may call. `execute` receives the arguments as a JSON object string
/// and returns text (or JSON) that is handed back to the model.
struct AITool: Sendable {
    var spec: AIToolSpec
    var execute: @Sendable (String) async throws -> String

    init(name: String, description: String, parameters: String = #"{"type":"object","properties":{}}"#,
         execute: @escaping @Sendable (String) async throws -> String) {
        spec = AIToolSpec(name: name, description: description, parameters: parameters)
        self.execute = execute
    }
}

enum AIAgentEvent: Equatable, Sendable {
    case textDelta(String)
    case toolStarted(AIToolCall)
    case toolFinished(AIToolCall, result: String)
    /// Full conversation after the run, ready to continue with the next user message.
    case finished([AIMessage])
}

/// Model → tool calls → results → model, until the model answers without calling a tool
/// or `maxSteps` model turns have been used.
struct AIAgent: Sendable {
    var model: AIModelRef
    var system: String?
    var tools: [AITool]
    var maxSteps: Int = 6

    func run(_ messages: [AIMessage]) -> AsyncThrowingStream<AIAgentEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var history = messages
                    for _ in 0..<max(1, maxSteps) {
                        let request = AIRequest(model: model, system: system, messages: history, tools: tools.map(\.spec))
                        var text = ""
                        var calls: [AIToolCall] = []
                        for try await event in AI.stream(request) {
                            switch event {
                            case .textDelta(let delta):
                                text += delta
                                continuation.yield(.textDelta(delta))
                            case .toolCall(let call):
                                calls.append(call)
                            case .finish:
                                break
                            }
                        }
                        history.append(.assistant(text, toolCalls: calls))
                        if calls.isEmpty { break }
                        for call in calls {
                            continuation.yield(.toolStarted(call))
                            let result: String
                            if let tool = tools.first(where: { $0.spec.name == call.name }) {
                                do { result = try await tool.execute(call.arguments) }
                                catch { result = "Lỗi khi chạy công cụ: \(error.localizedDescription)" }
                            } else {
                                result = "Không có công cụ tên \(call.name)."
                            }
                            continuation.yield(.toolFinished(call, result: result))
                            history.append(.toolResult(result, for: call))
                        }
                    }
                    continuation.yield(.finished(history))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Apple Intelligence on-device model

enum AppleOnDeviceModel {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// Why the free model cannot be used, in the user's words; nil when it can.
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Bật Apple Intelligence trong Cài đặt hệ thống để dùng miễn phí, hoặc thêm API key trong Cài đặt › AI."
            case .unavailable(.modelNotReady):
                return "Model Apple Intelligence đang tải về. Thử lại sau ít phút, hoặc thêm API key trong Cài đặt › AI."
            case .unavailable:
                return "Máy này không hỗ trợ Apple Intelligence. Thêm API key trong Cài đặt › AI để dùng tính năng này."
            }
        }
        #endif
        return "Cần macOS 26 trở lên để dùng AI miễn phí trên máy. Thêm API key trong Cài đặt › AI để dùng tính năng này."
    }

    /// The on-device model has no tool calling here; the conversation is flattened into
    /// one prompt with the system text as instructions.
    static func stream(_ request: AIRequest, yield: @escaping (AIStreamEvent) -> Void) async throws {
        guard request.tools.isEmpty else { throw AIError.toolsUnsupported("Apple Intelligence") }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            guard isAvailable else { throw AIError.unavailable(unavailableReason ?? "Apple Intelligence chưa sẵn sàng.") }
            let session = LanguageModelSession(instructions: request.systemWithFormatHint)
            let options = GenerationOptions(temperature: request.temperature, maximumResponseTokens: request.maxTokens)
            var previous = ""
            for try await snapshot in session.streamResponse(to: flattenedPrompt(request.messages), options: options) {
                let content = snapshot.content
                if content.hasPrefix(previous) {
                    let delta = String(content.dropFirst(previous.count))
                    if !delta.isEmpty { yield(.textDelta(delta)) }
                } else if !content.isEmpty {
                    yield(.textDelta(content))
                }
                previous = content
            }
            yield(.finish(reason: "stop", usage: nil))
            return
        }
        #endif
        throw AIError.unavailable(unavailableReason ?? "Apple Intelligence chưa sẵn sàng.")
    }

    static func flattenedPrompt(_ messages: [AIMessage]) -> String {
        guard messages.count > 1 else { return messages.first?.text ?? "" }
        return messages.map { message in
            switch message.role {
            case .user, .system: return "Người dùng: \(message.text)"
            case .assistant: return "Trợ lý: \(message.text)"
            case .tool: return "Kết quả công cụ: \(message.text)"
            }
        }.joined(separator: "\n\n") + "\n\nTrợ lý:"
    }
}
