import Foundation

// MARK: - Messages & requests

enum AIRole: String, Sendable {
    case system, user, assistant, tool
}

struct AIToolCall: Equatable, Sendable {
    var id: String
    var name: String
    /// Arguments as a JSON object string.
    var arguments: String
    /// Opaque provider data that must be sent back with the call, e.g. Gemini's
    /// `thoughtSignature`, without which the follow-up request is rejected.
    var signature: String? = nil
}

struct AIMessage: Equatable, Sendable {
    var role: AIRole
    var text: String
    /// Optional JPEG image payloads attached to a user turn for Vision-capable models.
    var images: [Data] = []
    /// Calls requested by the assistant in this turn.
    var toolCalls: [AIToolCall] = []
    /// For `.tool` messages: the call this result answers.
    var toolCallID: String?
    var toolName: String?

    static func user(_ text: String, images: [Data] = []) -> AIMessage {
        AIMessage(role: .user, text: text, images: images)
    }
    static func assistant(_ text: String, toolCalls: [AIToolCall] = []) -> AIMessage {
        AIMessage(role: .assistant, text: text, toolCalls: toolCalls)
    }
    static func toolResult(_ result: String, for call: AIToolCall) -> AIMessage {
        AIMessage(role: .tool, text: result, toolCallID: call.id, toolName: call.name)
    }
}

/// Tool description sent to the model. `parameters` is a JSON schema object kept as a
/// string so requests stay `Sendable`; keep schemas simple (object, properties,
/// required, string / number / integer / boolean / array) so Gemini accepts them.
struct AIToolSpec: Sendable {
    var name: String
    var description: String
    var parameters: String

    var parametersObject: [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(parameters.utf8))) as? [String: Any]
            ?? ["type": "object", "properties": [String: Any]()]
    }
}

enum AIResponseFormat: Sendable, Equatable {
    case text
    /// JSON output; `schema` (a JSON schema string) is shown to the model when given.
    case json(schema: String?)
}

struct AIModelRef: Codable, Hashable, Sendable {
    var connectionID: String
    var model: String
}

struct AIRequest: Sendable {
    var model: AIModelRef
    var system: String?
    var messages: [AIMessage]
    var tools: [AIToolSpec] = []
    var responseFormat: AIResponseFormat = .text
    var temperature: Double?
    var maxTokens: Int = 4096

    init(model: AIModelRef, system: String? = nil, messages: [AIMessage], tools: [AIToolSpec] = [],
         responseFormat: AIResponseFormat = .text, temperature: Double? = nil, maxTokens: Int = 4096) {
        self.model = model
        self.system = system
        self.messages = messages
        self.tools = tools
        self.responseFormat = responseFormat
        self.temperature = temperature
        self.maxTokens = maxTokens
    }

    /// System prompt plus a JSON instruction for providers without a native JSON mode.
    var systemWithFormatHint: String? {
        guard case .json(let schema) = responseFormat else { return system }
        var hint = "Chỉ trả lời bằng một đối tượng JSON hợp lệ, không thêm chữ hay markdown."
        if let schema { hint += " Tuân theo JSON schema sau:\n\(schema)" }
        return [system, hint].compactMap { $0 }.joined(separator: "\n\n")
    }
}

// MARK: - Stream events

struct AIUsage: Equatable, Sendable {
    var inputTokens: Int?
    var outputTokens: Int?
}

enum AIStreamEvent: Equatable, Sendable {
    case textDelta(String)
    case toolCall(AIToolCall)
    case finish(reason: String?, usage: AIUsage?)
}

// MARK: - Errors

enum AIError: LocalizedError, Equatable {
    case notConfigured(String)
    case unauthorized(String)
    case rateLimited(String)
    case http(Int, String)
    case emptyResponse
    case invalidJSON(String)
    case toolsUnsupported(String)
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured(let name): return "\(name) chưa được cấu hình. Thêm API key trong Cài đặt › AI."
        case .unauthorized(let name): return "\(name): API key không hợp lệ hoặc đã hết hạn."
        case .rateLimited(let name): return "\(name): đã vượt giới hạn gọi hoặc hết hạn mức. Thử lại sau ít phút."
        case .http(let code, let message): return "Lỗi \(code): \(message)"
        case .emptyResponse: return "Model không trả về nội dung."
        case .invalidJSON(let detail): return "Model trả về JSON không hợp lệ: \(detail)"
        case .toolsUnsupported(let name): return "\(name) chưa hỗ trợ gọi công cụ (agent)."
        case .unavailable(let reason): return reason
        }
    }

    static func from(status: Int, body: Data, connection: String) -> AIError {
        let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let error = object?["error"]
        let message = (error as? [String: Any])?["message"] as? String
            ?? error as? String
            ?? String(data: body, encoding: .utf8).map { String($0.prefix(300)) }
            ?? "Không rõ lỗi"
        switch status {
        case 401, 403: return .unauthorized(connection)
        case 429: return .rateLimited(connection)
        default: return .http(status, message)
        }
    }
}
