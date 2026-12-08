import XCTest
@testable import TransTools
@testable import SharedCore

/// Serves queued canned responses in order, recording each request body.
final class MockAIURLProtocol: URLProtocol {
    struct Reply { var status: Int; var body: String }
    nonisolated(unsafe) static var replies: [Reply] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var bodies: [[String: Any]] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.append(request)
        if let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            stream.close()
            Self.bodies.append((try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
        } else if let data = request.httpBody {
            Self.bodies.append((try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
        }
        let reply = Self.replies.isEmpty ? Reply(status: 500, body: "{}") : Self.replies.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class AICoreTests: XCTestCase {
    private var previousSession: URLSession!
    private let ollama = AIModelRef(connectionID: "ollama", model: "llama3.2")

    override func setUp() {
        super.setUp()
        previousSession = AI.urlSession
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAIURLProtocol.self]
        AI.urlSession = URLSession(configuration: config)
        MockAIURLProtocol.replies = []
        MockAIURLProtocol.requests = []
        MockAIURLProtocol.bodies = []
    }

    override func tearDown() {
        AI.urlSession = previousSession
        super.tearDown()
    }

    private func sse(_ payloads: [String]) -> String {
        payloads.map { "data: \($0)\n\n" }.joined()
    }

    private func events(_ request: AIRequest) async throws -> [AIStreamEvent] {
        var result: [AIStreamEvent] = []
        for try await event in AI.stream(request) { result.append(event) }
        return result
    }

    // MARK: Parsers

    func testOpenAIParserJoinsTextAndFragmentedToolCalls() throws {
        let parser = OpenAICompatibleAdapter().makeParser()
        var out: [AIStreamEvent] = []
        out += try parser.consume(#"{"choices":[{"delta":{"content":"Xin "}}]}"#)
        out += try parser.consume(#"{"choices":[{"delta":{"content":"chào"}}]}"#)
        out += try parser.consume(#"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","function":{"name":"search","arguments":"{\"q\":"}}]}}]}"#)
        out += try parser.consume(#"{"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\"họp\"}"}}]}}]}"#)
        out += try parser.consume(#"{"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#)
        out += try parser.consume("[DONE]")
        XCTAssertEqual(out, [
            .textDelta("Xin "), .textDelta("chào"),
            .toolCall(AIToolCall(id: "call_1", name: "search", arguments: #"{"q":"họp"}"#)),
            .finish(reason: "tool_calls", usage: nil)
        ])
    }

    func testAnthropicParserReadsToolUseJSONDeltas() throws {
        let parser = AnthropicAdapter().makeParser()
        var out: [AIStreamEvent] = []
        out += try parser.consume(#"{"type":"message_start","message":{"usage":{"input_tokens":12}}}"#)
        out += try parser.consume(#"{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#)
        out += try parser.consume(#"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Đang tìm"}}"#)
        out += try parser.consume(#"{"type":"content_block_stop","index":0}"#)
        out += try parser.consume(#"{"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_1","name":"search","input":{}}}"#)
        out += try parser.consume(#"{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"q\": \"ng"}}"#)
        out += try parser.consume(#"{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"ân sách\"}"}}"#)
        out += try parser.consume(#"{"type":"content_block_stop","index":1}"#)
        out += try parser.consume(#"{"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":30}}"#)
        out += try parser.consume(#"{"type":"message_stop"}"#)
        XCTAssertEqual(out, [
            .textDelta("Đang tìm"),
            .toolCall(AIToolCall(id: "toolu_1", name: "search", arguments: #"{"q": "ngân sách"}"#)),
            .finish(reason: "tool_use", usage: AIUsage(inputTokens: 12, outputTokens: 30))
        ])
    }

    func testGeminiParserSkipsThoughtsAndReadsFunctionCalls() throws {
        let parser = GeminiAdapter().makeParser()
        var out = try parser.consume(#"{"candidates":[{"content":{"parts":[{"text":"suy nghĩ","thought":true},{"text":"Kết quả"}]}}]}"#)
        out += try parser.consume(#"{"candidates":[{"content":{"parts":[{"functionCall":{"name":"translate","args":{"text":"hi"}},"thoughtSignature":"sig=="}]},"finishReason":"STOP"}]}"#)
        out += parser.finish()
        XCTAssertEqual(out.count, 3)
        XCTAssertEqual(out[0], .textDelta("Kết quả"))
        guard case .toolCall(let call) = out[1] else { return XCTFail("expected a tool call") }
        XCTAssertEqual(call.name, "translate")
        XCTAssertEqual(call.arguments, #"{"text":"hi"}"#)
        XCTAssertEqual(call.signature, "sig==")
        // The signature goes back with the call on the next turn.
        let request = AIRequest(model: AIModelRef(connectionID: "gemini", model: "gemini-x"),
                                messages: [.user("q"), .assistant("", toolCalls: [call]), .toolResult("r", for: call)])
        let http = try GeminiAdapter().makeRequest(request, connection: AIConnections.connection("gemini")!, key: "k")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: http.httpBody!) as? [String: Any])
        let modelTurn = try XCTUnwrap((body["contents"] as? [[String: Any]])?[1]["parts"] as? [[String: Any]])
        XCTAssertEqual(modelTurn.first?["thoughtSignature"] as? String, "sig==")
        XCTAssertEqual(out[2], .finish(reason: "STOP", usage: nil))
    }

    func testSSEPayloadIgnoresEventAndCommentLines() {
        XCTAssertEqual(SSELineParser.payload(of: "data: {\"a\":1}"), "{\"a\":1}")
        XCTAssertNil(SSELineParser.payload(of: "event: message_start"))
        XCTAssertNil(SSELineParser.payload(of: ": keep-alive"))
        XCTAssertNil(SSELineParser.payload(of: "data:"))
    }

    // MARK: Requests

    func testAnthropicRequestGroupsToolResultsInOneUserTurn() throws {
        let call1 = AIToolCall(id: "a", name: "x", arguments: "{}")
        let call2 = AIToolCall(id: "b", name: "y", arguments: #"{"n":1}"#)
        let request = AIRequest(model: AIModelRef(connectionID: "claude", model: "claude-haiku-4-5"), system: "S",
                                messages: [.user("hỏi"), .assistant("", toolCalls: [call1, call2]),
                                           .toolResult("r1", for: call1), .toolResult("r2", for: call2)])
        let http = try AnthropicAdapter().makeRequest(request, connection: AIConnections.connection("claude")!, key: "k")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: http.httpBody!) as? [String: Any])
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 3)
        XCTAssertEqual((messages[2]["content"] as? [[String: Any]])?.count, 2)
        XCTAssertEqual(http.value(forHTTPHeaderField: "x-api-key"), "k")
        XCTAssertEqual(body["system"] as? String, "S")
    }

    func testOpenAIRequestUsesMaxCompletionTokensOnlyForOpenAI() throws {
        let request = AIRequest(model: ollama, messages: [.user("hi")], maxTokens: 100)
        let local = try OpenAICompatibleAdapter().makeRequest(request, connection: AIConnections.connection("ollama")!, key: "")
        let localBody = try XCTUnwrap(JSONSerialization.jsonObject(with: local.httpBody!) as? [String: Any])
        XCTAssertEqual(localBody["max_tokens"] as? Int, 100)
        XCTAssertNil(local.value(forHTTPHeaderField: "Authorization"))
        let cloud = try OpenAICompatibleAdapter().makeRequest(request, connection: AIConnections.connection("openai")!, key: "sk")
        let cloudBody = try XCTUnwrap(JSONSerialization.jsonObject(with: cloud.httpBody!) as? [String: Any])
        XCTAssertEqual(cloudBody["max_completion_tokens"] as? Int, 100)
        XCTAssertEqual(cloud.url?.absoluteString, "https://api.openai.com/v1/chat/completions")
    }

    // MARK: End to end through the mock server

    func testStreamTextAndHTTPErrorMapping() async throws {
        MockAIURLProtocol.replies = [
            .init(status: 200, body: sse([#"{"choices":[{"delta":{"content":"Một "}}]}"#, #"{"choices":[{"delta":{"content":"hai"},"finish_reason":"stop"}]}"#, "[DONE]"])),
            .init(status: 429, body: #"{"error":{"message":"quota"}}"#)
        ]
        let text = try await AI.generateText(AIRequest(model: ollama, messages: [.user("đếm")]))
        XCTAssertEqual(text, "Một hai")
        do {
            _ = try await AI.generateText(AIRequest(model: ollama, messages: [.user("lại")]))
            XCTFail("expected rate limit")
        } catch let error as AIError {
            XCTAssertEqual(error, .rateLimited("Ollama (trên máy)"))
        }
    }

    struct Summary: Decodable, Equatable { var title: String; var count: Int }

    func testGenerateObjectRepairsMalformedJSONOnce() async throws {
        MockAIURLProtocol.replies = [
            .init(status: 200, body: sse([#"{"choices":[{"delta":{"content":"Đây là: {title: sai"},"finish_reason":"stop"}]}"#])),
            .init(status: 200, body: sse([#"{"choices":[{"delta":{"content":"```json\n{\"title\":\"Họp\",\"count\":2}\n```"},"finish_reason":"stop"}]}"#]))
        ]
        let value = try await AI.generateObject(Summary.self, AIRequest(model: ollama, messages: [.user("tóm tắt")]))
        XCTAssertEqual(value, Summary(title: "Họp", count: 2))
        XCTAssertEqual(MockAIURLProtocol.requests.count, 2)
        XCTAssertEqual((MockAIURLProtocol.bodies[0]["response_format"] as? [String: Any])?["type"] as? String, "json_object")
    }

    func testAgentRunsToolAndFeedsResultBack() async throws {
        MockAIURLProtocol.replies = [
            .init(status: 200, body: sse([#"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"c1","function":{"name":"add","arguments":"{\"a\":2,\"b\":3}"}}]},"finish_reason":"tool_calls"}]}"#])),
            .init(status: 200, body: sse([#"{"choices":[{"delta":{"content":"Kết quả là 5"},"finish_reason":"stop"}]}"#]))
        ]
        let add = AITool(name: "add", description: "Cộng hai số",
                         parameters: #"{"type":"object","properties":{"a":{"type":"number"},"b":{"type":"number"}},"required":["a","b"]}"#) { args in
            let object = AIAdapters.argumentsObject(args)
            return String((object["a"] as? Int ?? 0) + (object["b"] as? Int ?? 0))
        }
        var text = ""
        var toolResults: [String] = []
        var final: [AIMessage] = []
        for try await event in AIAgent(model: ollama, system: nil, tools: [add]).run([.user("2+3?")]) {
            switch event {
            case .textDelta(let delta): text += delta
            case .toolFinished(_, let result): toolResults.append(result)
            case .finished(let messages): final = messages
            case .toolStarted: break
            }
        }
        XCTAssertEqual(toolResults, ["5"])
        XCTAssertEqual(text, "Kết quả là 5")
        XCTAssertEqual(final.map(\.role), [.user, .assistant, .tool, .assistant])
        // The second request carries the tool result back to the model.
        let second = try XCTUnwrap(MockAIURLProtocol.bodies.last?["messages"] as? [[String: Any]])
        XCTAssertEqual(second.last?["role"] as? String, "tool")
        XCTAssertEqual(second.last?["content"] as? String, "5")
    }

    func testAgentStopsAtMaxSteps() async throws {
        let loop = #"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"c","function":{"name":"noop","arguments":"{}"}}]},"finish_reason":"tool_calls"}]}"#
        MockAIURLProtocol.replies = Array(repeating: .init(status: 200, body: sse([loop])), count: 5)
        let noop = AITool(name: "noop", description: "x") { _ in "ok" }
        var calls = 0
        for try await event in AIAgent(model: ollama, system: nil, tools: [noop], maxSteps: 3).run([.user("lặp")]) {
            if case .toolStarted = event { calls += 1 }
        }
        XCTAssertEqual(calls, 3)
        XCTAssertEqual(MockAIURLProtocol.requests.count, 3)
    }

    // MARK: Routing

    func testAgentTaskNeverRoutesToAppleOnDevice() {
        let saved = AIRouter.savedChoice(for: .agent)
        defer { AIRouter.setChoice(saved, for: .agent) }
        AIRouter.setChoice(AIModelRef(connectionID: AIConnections.appleID, model: "on-device"), for: .agent)
        if case .ready(let model, _) = AIRouter.availability(for: .agent) {
            XCTAssertNotEqual(model.connectionID, AIConnections.appleID)
        }
    }

    func testExtractJSONFromProse() {
        XCTAssertEqual(AI.extractJSON("Đây: {\"a\":[1,2]} xong"), "{\"a\":[1,2]}")
        XCTAssertEqual(AI.extractJSON("[1,2]"), "[1,2]")
        XCTAssertNil(AI.extractJSON("không có"))
    }
}
