import Foundation

// MARK: - Adapter protocol

/// Turns an `AIRequest` into an HTTP request for one wire format and reads its
/// Server-Sent Events back into `AIStreamEvent`s.
protocol AIAdapter {
    func makeRequest(_ request: AIRequest, connection: AIConnection, key: String) throws -> URLRequest
    func makeParser() -> AIStreamParser
}

/// Stateful reader for one response stream. Fed one SSE `data:` payload at a time.
protocol AIStreamParser: AnyObject {
    func consume(_ data: String) throws -> [AIStreamEvent]
    /// Events still buffered when the stream ends (e.g. tool calls without a stop event).
    func finish() -> [AIStreamEvent]
}

enum AIAdapters {
    static func adapter(for format: AIWireFormat) -> AIAdapter? {
        switch format {
        case .openAICompatible: return OpenAICompatibleAdapter()
        case .anthropic: return AnthropicAdapter()
        case .gemini: return GeminiAdapter()
        case .appleOnDevice: return nil
        }
    }

    static func jsonBody(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    static func parse(_ data: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(data.utf8))) as? [String: Any]
    }

    static func argumentsObject(_ json: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data((json.isEmpty ? "{}" : json).utf8))) as? [String: Any] ?? [:]
    }

    static func jsonString(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Splits a byte stream into SSE `data:` payloads. Every provider used here sends one
/// JSON document per `data:` line, so each line is dispatched on its own.
struct SSELineParser {
    /// Returns the payload of a `data:` line, nil for comments, `event:` lines and blanks.
    static func payload(of line: String) -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        return payload.isEmpty ? nil : payload
    }
}

// MARK: - OpenAI-compatible (OpenAI, DeepSeek, OpenRouter, Groq, Mistral, xAI, Ollama, LM Studio, custom)

struct OpenAICompatibleAdapter: AIAdapter {
    func makeRequest(_ request: AIRequest, connection: AIConnection, key: String) throws -> URLRequest {
        guard let url = URL(string: connection.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/chat/completions") else {
            throw AIError.unavailable("Địa chỉ \(connection.name) không hợp lệ.")
        }
        var messages: [[String: Any]] = []
        if let system = request.system, !system.isEmpty { messages.append(["role": "system", "content": system]) }
        for message in request.messages {
            switch message.role {
            case .system: messages.append(["role": "system", "content": message.text])
            case .user:
                if message.images.isEmpty {
                    messages.append(["role": "user", "content": message.text])
                } else {
                    var parts: [[String: Any]] = [["type": "text", "text": message.text]]
                    for img in message.images {
                        parts.append([
                            "type": "image_url",
                            "image_url": ["url": "data:image/jpeg;base64,\(img.base64EncodedString())"]
                        ])
                    }
                    messages.append(["role": "user", "content": parts])
                }
            case .assistant:
                var item: [String: Any] = ["role": "assistant", "content": message.text]
                if !message.toolCalls.isEmpty {
                    item["tool_calls"] = message.toolCalls.map {
                        ["id": $0.id, "type": "function", "function": ["name": $0.name, "arguments": $0.arguments]]
                    }
                }
                messages.append(item)
            case .tool:
                messages.append(["role": "tool", "tool_call_id": message.toolCallID ?? "", "content": message.text])
            }
        }
        var body: [String: Any] = ["model": request.model.model, "messages": messages, "stream": true]
        // OpenAI's newer models only accept max_completion_tokens; others use max_tokens.
        body[connection.id == "openai" ? "max_completion_tokens" : "max_tokens"] = request.maxTokens
        if let temperature = request.temperature { body["temperature"] = temperature }
        if ["openai", "deepseek", "openrouter", "groq"].contains(connection.id) {
            body["stream_options"] = ["include_usage": true]
        }
        if !request.tools.isEmpty {
            body["tools"] = request.tools.map {
                ["type": "function", "function": ["name": $0.name, "description": $0.description, "parameters": $0.parametersObject]]
            }
        }
        if case .json(let schema) = request.responseFormat {
            body["response_format"] = ["type": "json_object"]
            if let schema, !schema.isEmpty {
                // json_object mode requires the word JSON in the prompt; the schema goes there too.
                messages.insert(["role": "system", "content": "Trả lời bằng JSON theo schema: \(schema)"], at: 0)
                body["messages"] = messages
            } else if !messages.contains(where: { ($0["content"] as? String)?.localizedCaseInsensitiveContains("json") == true }) {
                messages.insert(["role": "system", "content": "Trả lời bằng JSON."], at: 0)
                body["messages"] = messages
            }
        }
        var http = URLRequest(url: url)
        http.httpMethod = "POST"
        http.timeoutInterval = 120
        http.setValue("application/json", forHTTPHeaderField: "Content-Type")
        http.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !key.isEmpty { http.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        if connection.id == "openrouter" {
            http.setValue("https://transtools.local", forHTTPHeaderField: "HTTP-Referer")
            http.setValue("TransTools", forHTTPHeaderField: "X-Title")
        }
        http.httpBody = try AIAdapters.jsonBody(body)
        return http
    }

    func makeParser() -> AIStreamParser { Parser() }

    final class Parser: AIStreamParser {
        private var calls: [Int: AIToolCall] = [:]
        private var usage: AIUsage?
        private var finished = false

        func consume(_ data: String) throws -> [AIStreamEvent] {
            if data == "[DONE]" { return finish() }
            guard let object = AIAdapters.parse(data) else { return [] }
            if let error = object["error"] as? [String: Any] {
                throw AIError.http(0, error["message"] as? String ?? "Lỗi từ máy chủ")
            }
            if let u = object["usage"] as? [String: Any] {
                usage = AIUsage(inputTokens: u["prompt_tokens"] as? Int, outputTokens: u["completion_tokens"] as? Int)
            }
            var events: [AIStreamEvent] = []
            guard let choice = (object["choices"] as? [[String: Any]])?.first else { return events }
            let delta = choice["delta"] as? [String: Any] ?? [:]
            if let text = delta["content"] as? String, !text.isEmpty { events.append(.textDelta(text)) }
            for fragment in delta["tool_calls"] as? [[String: Any]] ?? [] {
                let index = fragment["index"] as? Int ?? 0
                var call = calls[index] ?? AIToolCall(id: "", name: "", arguments: "")
                if let id = fragment["id"] as? String, !id.isEmpty { call.id = id }
                let function = fragment["function"] as? [String: Any] ?? [:]
                if let name = function["name"] as? String, !name.isEmpty { call.name = name }
                if let args = function["arguments"] as? String { call.arguments += args }
                calls[index] = call
            }
            if let reason = choice["finish_reason"] as? String {
                events += flushCalls()
                events.append(.finish(reason: reason, usage: usage))
                finished = true
            }
            return events
        }

        func finish() -> [AIStreamEvent] {
            guard !finished else { return [] }
            finished = true
            return flushCalls() + [.finish(reason: nil, usage: usage)]
        }

        private func flushCalls() -> [AIStreamEvent] {
            defer { calls.removeAll() }
            return calls.keys.sorted().compactMap { index in
                guard var call = calls[index], !call.name.isEmpty else { return nil }
                if call.id.isEmpty { call.id = "call_\(index)_\(UUID().uuidString.prefix(8))" }
                return .toolCall(call)
            }
        }
    }
}

// MARK: - Anthropic Messages API

struct AnthropicAdapter: AIAdapter {
    func makeRequest(_ request: AIRequest, connection: AIConnection, key: String) throws -> URLRequest {
        guard let url = URL(string: connection.baseURL + "/messages") else { throw AIError.unavailable("Địa chỉ Claude không hợp lệ.") }
        var messages: [[String: Any]] = []
        var pendingResults: [[String: Any]] = []
        func flushResults() {
            guard !pendingResults.isEmpty else { return }
            messages.append(["role": "user", "content": pendingResults])
            pendingResults = []
        }
        for message in request.messages {
            switch message.role {
            case .tool:
                pendingResults.append(["type": "tool_result", "tool_use_id": message.toolCallID ?? "", "content": message.text])
            case .user, .system:
                flushResults()
                if message.images.isEmpty {
                    messages.append(["role": "user", "content": message.text])
                } else {
                    var blocks: [[String: Any]] = message.images.map {
                        ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": $0.base64EncodedString()]]
                    }
                    blocks.append(["type": "text", "text": message.text])
                    messages.append(["role": "user", "content": blocks])
                }
            case .assistant:
                flushResults()
                var content: [[String: Any]] = []
                if !message.text.isEmpty { content.append(["type": "text", "text": message.text]) }
                for call in message.toolCalls {
                    content.append(["type": "tool_use", "id": call.id, "name": call.name, "input": AIAdapters.argumentsObject(call.arguments)])
                }
                messages.append(["role": "assistant", "content": content])
            }
        }
        flushResults()
        var body: [String: Any] = ["model": request.model.model, "messages": messages, "max_tokens": request.maxTokens, "stream": true]
        if let system = request.systemWithFormatHint, !system.isEmpty { body["system"] = system }
        if let temperature = request.temperature { body["temperature"] = temperature }
        if !request.tools.isEmpty {
            body["tools"] = request.tools.map { ["name": $0.name, "description": $0.description, "input_schema": $0.parametersObject] }
        }
        var http = URLRequest(url: url)
        http.httpMethod = "POST"
        http.timeoutInterval = 120
        http.setValue("application/json", forHTTPHeaderField: "Content-Type")
        http.setValue(key, forHTTPHeaderField: "x-api-key")
        http.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        http.httpBody = try AIAdapters.jsonBody(body)
        return http
    }

    func makeParser() -> AIStreamParser { Parser() }

    final class Parser: AIStreamParser {
        private var blocks: [Int: AIToolCall] = [:]
        private var usage = AIUsage()
        private var stopReason: String?
        private var finished = false

        func consume(_ data: String) throws -> [AIStreamEvent] {
            guard let object = AIAdapters.parse(data) else { return [] }
            switch object["type"] as? String {
            case "message_start":
                let u = (object["message"] as? [String: Any])?["usage"] as? [String: Any]
                usage.inputTokens = u?["input_tokens"] as? Int
            case "content_block_start":
                let index = object["index"] as? Int ?? 0
                if let block = object["content_block"] as? [String: Any], block["type"] as? String == "tool_use" {
                    blocks[index] = AIToolCall(id: block["id"] as? String ?? "", name: block["name"] as? String ?? "", arguments: "")
                }
            case "content_block_delta":
                let index = object["index"] as? Int ?? 0
                let delta = object["delta"] as? [String: Any] ?? [:]
                if delta["type"] as? String == "text_delta", let text = delta["text"] as? String, !text.isEmpty {
                    return [.textDelta(text)]
                }
                if delta["type"] as? String == "input_json_delta", let part = delta["partial_json"] as? String {
                    blocks[index]?.arguments += part
                }
            case "content_block_stop":
                let index = object["index"] as? Int ?? 0
                if var call = blocks.removeValue(forKey: index) {
                    if call.arguments.isEmpty { call.arguments = "{}" }
                    return [.toolCall(call)]
                }
            case "message_delta":
                stopReason = (object["delta"] as? [String: Any])?["stop_reason"] as? String
                if let output = (object["usage"] as? [String: Any])?["output_tokens"] as? Int { usage.outputTokens = output }
            case "message_stop":
                finished = true
                return [.finish(reason: stopReason, usage: usage)]
            case "error":
                let error = object["error"] as? [String: Any]
                throw AIError.http(0, error?["message"] as? String ?? "Claude báo lỗi")
            default:
                break
            }
            return []
        }

        func finish() -> [AIStreamEvent] {
            guard !finished else { return [] }
            finished = true
            return [.finish(reason: stopReason, usage: usage)]
        }
    }
}

// MARK: - Gemini streamGenerateContent

struct GeminiAdapter: AIAdapter {
    func makeRequest(_ request: AIRequest, connection: AIConnection, key: String) throws -> URLRequest {
        let model = request.model.model.replacingOccurrences(of: "models/", with: "")
        guard model.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil,
              let url = URL(string: "\(connection.baseURL)/models/\(model):streamGenerateContent?alt=sse") else {
            throw AIError.unavailable("Tên model Gemini không hợp lệ.")
        }
        var contents: [[String: Any]] = []
        for message in request.messages {
            switch message.role {
            case .user, .system:
                var parts: [[String: Any]] = message.images.map {
                    ["inlineData": ["mimeType": "image/jpeg", "data": $0.base64EncodedString()]]
                }
                parts.append(["text": message.text])
                contents.append(["role": "user", "parts": parts])
            case .assistant:
                var parts: [[String: Any]] = []
                if !message.text.isEmpty { parts.append(["text": message.text]) }
                for call in message.toolCalls {
                    var part: [String: Any] = ["functionCall": ["name": call.name, "args": AIAdapters.argumentsObject(call.arguments)]]
                    if let signature = call.signature { part["thoughtSignature"] = signature }
                    parts.append(part)
                }
                contents.append(["role": "model", "parts": parts])
            case .tool:
                let part: [String: Any] = ["functionResponse": ["name": message.toolName ?? "", "response": ["result": message.text]]]
                // Consecutive tool results belong in one user turn.
                if var last = contents.last, last["role"] as? String == "user",
                   let parts = last["parts"] as? [[String: Any]], parts.allSatisfy({ $0["functionResponse"] != nil }) {
                    last["parts"] = parts + [part]
                    contents[contents.count - 1] = last
                } else {
                    contents.append(["role": "user", "parts": [part]])
                }
            }
        }
        var config: [String: Any] = ["maxOutputTokens": request.maxTokens]
        if let temperature = request.temperature { config["temperature"] = temperature }
        if case .json = request.responseFormat { config["responseMimeType"] = "application/json" }
        var body: [String: Any] = ["contents": contents, "generationConfig": config]
        if let system = request.systemWithFormatHint, !system.isEmpty { body["systemInstruction"] = ["parts": [["text": system]]] }
        if !request.tools.isEmpty {
            body["tools"] = [["functionDeclarations": request.tools.map {
                ["name": $0.name, "description": $0.description, "parameters": $0.parametersObject]
            }]]
        }
        var http = URLRequest(url: url)
        http.httpMethod = "POST"
        http.timeoutInterval = 120
        http.setValue("application/json", forHTTPHeaderField: "Content-Type")
        http.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        http.httpBody = try AIAdapters.jsonBody(body)
        return http
    }

    func makeParser() -> AIStreamParser { Parser() }

    final class Parser: AIStreamParser {
        private var usage: AIUsage?
        private var reason: String?
        private var finished = false

        func consume(_ data: String) throws -> [AIStreamEvent] {
            guard let object = AIAdapters.parse(data) else { return [] }
            if let error = object["error"] as? [String: Any] {
                throw AIError.http(error["code"] as? Int ?? 0, error["message"] as? String ?? "Gemini báo lỗi")
            }
            if let u = object["usageMetadata"] as? [String: Any] {
                usage = AIUsage(inputTokens: u["promptTokenCount"] as? Int, outputTokens: u["candidatesTokenCount"] as? Int)
            }
            var events: [AIStreamEvent] = []
            let candidate = (object["candidates"] as? [[String: Any]])?.first
            let parts = (candidate?["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
            for part in parts {
                if part["thought"] as? Bool == true { continue }
                if let text = part["text"] as? String, !text.isEmpty { events.append(.textDelta(text)) }
                if let call = part["functionCall"] as? [String: Any], let name = call["name"] as? String {
                    events.append(.toolCall(AIToolCall(id: "call_\(UUID().uuidString.prefix(8))", name: name,
                                                       arguments: AIAdapters.jsonString(call["args"] ?? [String: Any]()),
                                                       signature: part["thoughtSignature"] as? String)))
                }
            }
            if let finish = candidate?["finishReason"] as? String { reason = finish }
            return events
        }

        func finish() -> [AIStreamEvent] {
            guard !finished else { return [] }
            finished = true
            return [.finish(reason: reason, usage: usage)]
        }
    }
}
