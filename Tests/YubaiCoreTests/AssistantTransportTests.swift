import XCTest
@testable import YubaiCore

final class AssistantTransportTests: XCTestCase {
    func testThinkingSwitchIsEncodedOnlyWhenSpecified() async throws {
        for thinking in [false, true, nil] as [Bool?] {
            let stub = CloudTestStub { request in
                let payload = try CloudTestStub.payload(in: request)
                if let thinking { XCTAssertEqual(payload["thinking"] as? [String: String], ["type": thinking ? "enabled" : "disabled"]) }
                else { XCTAssertNil(payload["thinking"]) }
                return "连接正常"
            }
            defer { stub.close() }
            let reply = try await stub.send(ChatRequest(messages: [ChatMessage(role: .user, content: "你好")], thinking: thinking))
            XCTAssertEqual(reply.content, "连接正常")
        }
    }

    func testModelUnavailableErrorsAreRecognizableWithoutEchoingResponseBodies() async throws {
        for (status, body) in [(400, #"{"error":{"message":"Invalid model: secret-key"}}"#),
                               (404, #"{"error":{"message":"MODEL does not exist"}}"#),
                               (422, #"{"error":{"code":"model_not_found"}}"#)] {
            let stub = CloudTestStub(rawResponse: true, statusCode: status) { _ in body }
            defer { stub.close() }
            do {
                _ = try await stub.send(ChatRequest(messages: [ChatMessage(role: .user, content: "你好")]))
                XCTFail("An unavailable model must fail")
            } catch {
                XCTAssertEqual(error as? DeepSeekError, .modelUnavailable(DeepSeekConfiguration.defaultModel))
                XCTAssertFalse(error.localizedDescription.contains("secret-key"))
            }
        }
    }
    func testOtherHTTPFailuresDoNotBecomeModelErrors() async throws {
        for (status, body) in [(400, "invalid temperature"), (404, "route not found"), (401, "model access denied"), (500, "model temporarily busy")] {
            let stub = CloudTestStub(rawResponse: true, statusCode: status) { _ in body }
            defer { stub.close() }
            do {
                _ = try await stub.send(ChatRequest(messages: [ChatMessage(role: .user, content: "你好")]))
                XCTFail("HTTP failure must throw")
            } catch {
                // A refused key is its own typed failure (the settings fix it); nothing here is a model error.
                if status == 401 { XCTAssertEqual(error as? DeepSeekError, .unauthorized) } else { XCTAssertNil(error as? DeepSeekError) }
            }
        }
    }
    func testOpenAIEnvelopeAndNullContentToolResponse() async throws {
        let stub = CloudTestStub(rawResponse: true) { request in
            let payload = try CloudTestStub.payload(in: request)
            XCTAssertEqual(payload["model"] as? String, DeepSeekConfiguration.defaultModel)
            XCTAssertNil(payload["thinking"])
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
            let messages = try XCTUnwrap(payload["messages"] as? [[String: Any]])
            XCTAssertEqual(messages.compactMap { $0["role"] as? String }, ["system", "user", "assistant", "tool"])
            let content = try XCTUnwrap(messages[1]["content"] as? String)
            XCTAssertTrue(content.contains("联系人")); XCTAssertTrue(content.contains("****5678")); XCTAssertFalse(content.contains("张三"))
            XCTAssertEqual(messages[3]["tool_call_id"] as? String, "prior")
            let tools = try XCTUnwrap(payload["tools"] as? [[String: Any]])
            XCTAssertEqual(tools.first?["type"] as? String, "function")
            let function = try XCTUnwrap(tools.first?["function"] as? [String: Any])
            XCTAssertEqual(function["name"] as? String, "get_funds"); XCTAssertNotNil(function["parameters"])
            return #"{"choices":[{"message":{"role":"assistant","content":null,"tool_calls":[{"id":"call-1","type":"function","function":{"name":"get_funds","arguments":"{}"}}]}}]}"#
        }
        defer { stub.close() }
        let request = ChatRequest(messages: [ChatMessage(role: .system, content: "只读"),
            ChatMessage(role: .user, content: "微信转账-张三 12345678"),
            ChatMessage(role: .assistant, toolCalls: [ChatToolCall(id: "prior", name: "get_funds")]),
            ChatMessage(role: .tool, content: #"{"available":{"text":"¥1.00","cents":100}}"#, toolCallID: "prior")],
            tools: [ChatToolDefinition(name: ReadOnlyTool.getFunds.name, description: ReadOnlyTool.getFunds.description, parameters: ReadOnlyTool.getFunds.parameters)])
        let reply = try await stub.send(request)
        XCTAssertNil(reply.content); XCTAssertEqual(reply.role, .assistant)
        XCTAssertEqual(reply.toolCalls?.first?.function.name, "get_funds")
        XCTAssertEqual(reply.toolCalls?.first?.function.arguments, "{}")
    }

    func testTransportLogsSanitizedRequestWithoutHeaders() async throws {
        let stub = CloudTestStub { _ in "连接正常" }; defer { stub.close() }
        let purpose = "日志验证-" + UUID().uuidString + "-123456789012"
        _ = try await stub.send(ChatRequest(messages: [ChatMessage(role: .user, content: "红包-王五 62220212345678")], purpose: purpose))
        // A UUID can itself contain eight consecutive digits. Purpose is redacted too.
        let expectedPurpose = Redactor.shared.text(purpose)
        let item = try XCTUnwrap(SendLog.shared.items.first { $0.purpose == expectedPurpose })
        XCTAssertFalse(item.purpose.contains("123456789012"))
        XCTAssertFalse(item.requestText.contains("王五")); XCTAssertFalse(item.requestText.contains("62220212345678"))
        XCTAssertFalse(item.requestText.contains("Bearer")); XCTAssertFalse(item.requestText.contains("test-key"))
        XCTAssertGreaterThan(item.byteSize, 0)
    }
    func testEmptyContentDistinguishesTruncationReasoningAndEmptyOrMalformedReplies() async throws {
        let cases = [
            (#"{"choices":[{"finish_reason":"length","message":{"content":"","reasoning_content":"推理中"}}]}"#, "云端回复被截断"),
            (#"{"choices":[{"finish_reason":"stop","message":{"content":null,"reasoning_content":"推理中"}}]}"#, "只返回了推理内容"),
            (#"{"choices":[{"finish_reason":"stop","message":{"content":"  "}}]}"#, "云端返回空内容"),
            ("not-json", "云端响应无法解析")
        ]
        for (body, expected) in cases {
            let log = SendLog()
            let stub = CloudTestStub(rawResponse: true, sendLog: log) { _ in body }
            defer { stub.close() }
            do { _ = try await stub.send(ChatRequest(messages: [])); XCTFail("Empty body should fail") }
            catch { XCTAssertTrue(error.localizedDescription.contains(expected), error.localizedDescription) }
            XCTAssertTrue(log.items.first?.response?.errorDescription?.contains(expected) == true)
            XCTAssertEqual(log.items.first?.response?.httpStatus, 200)
        }
    }

    func testThinkingModeToolCallsAndMultiTurnRoundTripReasoningContent() async throws {
        var calls = 0
        let stub = CloudTestStub(rawResponse: true) { request in
            calls += 1
            let payload = try CloudTestStub.payload(in: request)
            let messages = try XCTUnwrap(payload["messages"] as? [[String: Any]])
            if calls == 1 {
                return #"{"choices":[{"message":{"role":"assistant","content":null,"reasoning_content":"先查一下 微信转账-张三 62220212345678 的资金","tool_calls":[{"id":"call-1","type":"function","function":{"name":"get_funds","arguments":"{}"}}]}}]}"#
            } else if calls == 2 {
                let assistant = try XCTUnwrap(messages.first { ($0["role"] as? String) == "assistant" })
                let reasoning = try XCTUnwrap(assistant["reasoning_content"] as? String)
                XCTAssertFalse(reasoning.isEmpty)
                XCTAssertFalse(reasoning.contains("张三"), "reasoning_content must still be redacted")
                XCTAssertFalse(reasoning.contains("62220212345678"), "reasoning_content must still redact card numbers")
                return #"{"choices":[{"message":{"role":"assistant","content":"一切正常。","reasoning_content":"资金已查完，直接答复"}}]}"#
            } else {
                let assistants = messages.filter { ($0["role"] as? String) == "assistant" }
                XCTAssertEqual(assistants.count, 1)
                XCTAssertEqual(assistants[0]["reasoning_content"] as? String, "资金已查完，直接答复")
                return #"{"choices":[{"message":{"role":"assistant","content":"好的，随时问我。","reasoning_content":"简短回应"}}]}"#
            }
        }
        defer { stub.close() }
        let ledger = AssistantFixtures.context().ledger
        let session = AskYubaiSession()
        let first = try await session.ask("我这个月还有多少要付的？", ledger: ledger, transport: stub.backend)
        XCTAssertEqual(first.text, "一切正常。")
        XCTAssertEqual(first.reasoningContent, "资金已查完，直接答复")
        let second = try await session.ask("hi", ledger: ledger, transport: stub.backend)
        XCTAssertEqual(second.text, "好的，随时问我。")
        XCTAssertEqual(calls, 3)
    }

    func testReasoning400ErrorIsNotMisclassifiedAsModelUnavailable() async throws {
        let stub = CloudTestStub(rawResponse: true, statusCode: 400) { _ in
            #"{"error":{"message":"The reasoning_content in the thinking mode must be passed back to the API for this model."}}"#
        }
        defer { stub.close() }
        do {
            _ = try await stub.send(ChatRequest(messages: [ChatMessage(role: .user, content: "你好")]))
            XCTFail("HTTP 400 must throw")
        } catch {
            XCTAssertNil(error as? DeepSeekError, "Ordinary 400 mentioning 'model' must not latch modelUnavailable")
        }
    }

    func testNonOrganizingRetiredModelAutoRecoversFromCatalog() async throws {
        var posts = 0
        let catalog = #"{"data":[{"id":"deepseek-flash"},{"id":"deepseek-v4-pro"}]}"#
        let stub = CloudTestStub(rawResponse: true, model: "deepseek-chat", responseStatus: { posts == 1 ? 400 : 200 },
                                 catalogReply: { _ in catalog }) { request in
            posts += 1
            let payload = try CloudTestStub.payload(in: request)
            if posts == 1 {
                XCTAssertEqual(payload["model"] as? String, "deepseek-chat")
                return #"{"error":{"message":"Model Not Exist","type":"invalid_request_error"}}"#
            }
            XCTAssertEqual(payload["model"] as? String, "deepseek-flash")
            return #"{"choices":[{"message":{"role":"assistant","content":"已自动切到可用模型。"}}]}"#
        }
        defer { stub.close() }
        let reply = try await stub.send(ChatRequest(messages: [ChatMessage(role: .user, content: "hi")], purpose: "问余白"))
        XCTAssertEqual(reply.content, "已自动切到可用模型。")
        XCTAssertEqual(posts, 2)
    }

    func testHTTP402ThrowsInsufficientBalanceAndVerifyKeyClassifiesResponses() async throws {
        let chat402 = CloudTestStub(rawResponse: true, statusCode: 402) { _ in #"{"error":{"message":"Insufficient Balance"}}"# }
        defer { chat402.close() }
        do {
            _ = try await chat402.send(ChatRequest(messages: [ChatMessage(role: .user, content: "hi")], purpose: "问余白"))
            XCTFail("HTTP 402 must throw")
        } catch {
            XCTAssertEqual(error as? DeepSeekError, .insufficientBalance)
        }

        let okStub = CloudTestStub(rawResponse: true, statusCode: 200) { request in
            XCTAssertEqual(request.url?.path, "/models")
            return #"{"data":[{"id":"deepseek-flash"},{"id":"deepseek-v4-pro"}]}"#
        }
        defer { okStub.close() }
        let ok = await okStub.verifyKey()
        XCTAssertEqual(ok, .connected(models: ["deepseek-flash", "deepseek-v4-pro"]))

        for (status, expected) in [(401, DeepSeekKeyCheckResult.unauthorized), (403, .unauthorized), (402, .insufficientBalance), (503, .serverError(503))] {
            let stub = CloudTestStub(rawResponse: true, statusCode: status) { _ in "test-key" }
            defer { stub.close() }
            let result = await stub.verifyKey()
            XCTAssertEqual(result, expected)
        }

        let offline = CloudTestStub { _ in throw URLError(.notConnectedToInternet) }
        defer { offline.close() }
        let offlineResult = await offline.verifyKey()
        XCTAssertEqual(offlineResult, .network)
    }

}
