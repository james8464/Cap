import Foundation
import XCTest
@testable import CapCore

final class EndpointTests: XCTestCase {
    func testOnlyLocalOllamaChatRequestsJSONMode() throws {
        for (base, enabled) in [("http://127.0.0.1:11434", true), ("http://localhost:11434", true),
                                ("http://localhost:8080", false), ("https://example.com:11434", false)] {
            var profile = sample(.chat)
            profile.address = base + "/v1/chat/completions"
            let request = try EndpointClient.makeRequest(Question(text: "Question?"), profile: profile, key: nil, deep: false)
            let body = try json(request)
            XCTAssertEqual(body["response_format"] as? [String: String], enabled ? ["type": "json_object"] : nil)
            XCTAssertEqual(body["temperature"] as? Int, enabled ? 0 : nil)
        }
    }

    func testChatUsesBearerAndCanOmitImage() throws {
        var profile = sample(.chat, auth: .bearer)
        profile.address = "https://api.openai.com/v1/chat/completions"
        profile.acceptsImages = false
        profile.reasoning = .disabled
        let question = Question(text: "Choose an option.", image: Data([1, 2]), choices: ["A", "B"])
        let request = try EndpointClient.makeRequest(question, profile: profile, key: "sample", deep: false)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sample")
        let body = try json(request)
        XCTAssertEqual(body["max_completion_tokens"] as? Int, 2_048)
        let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
        XCTAssertTrue(try XCTUnwrap(messages.last?["content"]).contains("2. B"))
        XCTAssertNil(body["max_tokens"])
        XCTAssertEqual(body["reasoning_effort"] as? String, "none")
    }

    func testTextOnlyEndpointAcceptsOpenDropdownWithoutOCR() throws {
        let question = Question(text: "", choices: ["NEON-5F2A", "GOLD-6D9A"], pointerContext: true)
        XCTAssertTrue(question.hasInput(includesImage: false))
        XCTAssertFalse(Question(text: "").hasInput(includesImage: false))
        let request = try EndpointClient.makeRequest(question, profile: sample(.chat), key: nil, deep: false)
        let messages = try XCTUnwrap(try json(request)["messages"] as? [[String: String]])
        let content = try XCTUnwrap(messages.last?["content"])
        XCTAssertTrue(content.contains("1. NEON-5F2A\n2. GOLD-6D9A"))
        XCTAssertTrue(content.contains("Select one enabled dropdown choice"))
    }

    func testResponsesIncludesImageAndDisablesStorage() throws {
        var profile = sample(.responses, auth: .bearer)
        profile.reasoning = .high
        let question = Question(text: "", image: Data([1, 2]))
        let body = try json(EndpointClient.makeRequest(question, profile: profile, key: "sample", deep: true))
        let input = try XCTUnwrap((body["input"] as? [[String: Any]])?.first)
        let blocks = try XCTUnwrap(input["content"] as? [[String: String]])
        XCTAssertEqual(blocks.map { $0["type"] }, ["input_text", "input_image"])
        XCTAssertEqual(blocks.last?["image_url"], "data:image/jpeg;base64,AQI=")
        XCTAssertEqual(body["store"] as? Bool, false)
        XCTAssertEqual(body["max_output_tokens"] as? Int, 8_192)
        XCTAssertEqual(body["reasoning"] as? [String: String], ["effort": "high"])
    }

    func testMessagesSupportsAnthropicAndGatewayAuth() throws {
        let question = Question(text: "Read this", image: Data([1, 2]))
        for (auth, header, value) in [(EndpointAuth.anthropicKey, "x-api-key", "sample"),
                                      (.bearer, "Authorization", "Bearer sample")] {
            let request = try EndpointClient.makeRequest(question, profile: sample(.messages, auth: auth),
                                                        key: "sample", deep: true)
            XCTAssertEqual(request.value(forHTTPHeaderField: header), value)
            XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
            let body = try json(request)
            let message = try XCTUnwrap((body["messages"] as? [[String: Any]])?.first)
            let blocks = try XCTUnwrap(message["content"] as? [[String: Any]])
            XCTAssertEqual(blocks.last?["source"] as? [String: String],
                           ["type": "base64", "media_type": "image/jpeg", "data": "AQI="])
        }
    }

    func testGeminiResolvesModelAndSendsImage() throws {
        var profile = sample(.gemini, auth: .googleKey)
        profile.address = "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
        let request = try EndpointClient.makeRequest(Question(text: "Read this", image: Data([1, 2])),
                                                     profile: profile, key: "sample", deep: true)
        XCTAssertEqual(request.url?.path, "/v1beta/models/fixture-v1:generateContent")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "sample")
        let body = try json(request)
        let content = try XCTUnwrap((body["contents"] as? [[String: Any]])?.first)
        let parts = try XCTUnwrap(content["parts"] as? [[String: Any]])
        XCTAssertEqual(parts.last?["inline_data"] as? [String: String], ["mime_type": "image/jpeg", "data": "AQI="])
    }

    func testLiveOpenAICompatibleLocalEndpoint() async throws {
        guard ProcessInfo.processInfo.environment["CAP_LIVE_TEST"] == "1" else {
            throw XCTSkip("Set CAP_LIVE_TEST=1 to send a question to Ollama on this Mac.")
        }
        let model = try await Ollama().models().min { $0.size < $1.size }
        var profile = sample(.chat)
        profile.address = "http://127.0.0.1:11434/v1/chat/completions"
        profile.model = try XCTUnwrap(model).name
        profile.reasoning = .disabled
        let question = Question(text: "What is 6 multiplied by 7? Put the result in the answer field.")
        let answer = try await EndpointClient().answer(question, profile: profile, key: nil, deep: false)
        XCTAssertTrue(answer.summary.contains("42"), answer.clipboardText)
        XCTAssertFalse(answer.incomplete)
    }

    func testLiveLocalImageConnectionProbe() async throws {
        guard let model = ProcessInfo.processInfo.environment["CAP_LIVE_VISION_MODEL"], !model.isEmpty else {
            throw XCTSkip("Set CAP_LIVE_VISION_MODEL to an installed vision model to test the generated image probe.")
        }
        var profile = sample(.chat)
        profile.address = "http://127.0.0.1:11434/v1/chat/completions"
        profile.model = model
        profile.reasoning = .disabled
        let result = try await EndpointClient().verify(profile: profile, key: nil)
        XCTAssertEqual(result.images, .verified)
    }

    func testOpenCodeGoIdentifiesCapAndStartsSeparateSessions() throws {
        let question = Question(text: "What does this Swift function return?")
        let profile = EndpointProfile.openCodeGo
        let first = try EndpointClient.makeRequest(question, profile: profile, key: "sample", deep: false)
        let second = try EndpointClient.makeRequest(question, profile: profile, key: "sample", deep: false)
        XCTAssertEqual(first.url?.path, "/inference/go/openai/v1/chat/completions")
        XCTAssertEqual(try json(first)["model"] as? String, "deepseek-v4.1-flash")
        XCTAssertTrue(try XCTUnwrap(first.value(forHTTPHeaderField: "User-Agent")).hasPrefix("Cap/"))
        let session = try XCTUnwrap(first.value(forHTTPHeaderField: "x-opencode-session"))
        XCTAssertTrue(session.hasPrefix("ses_"))
        XCTAssertNotEqual(session, second.value(forHTTPHeaderField: "x-opencode-session"))
    }

    func testLiveOpenCodeGoConnectionAndReasoning() async throws {
        let key = try openCodeKey()
        var profile = EndpointProfile.openCodeGo
        let client = EndpointClient()
        let result = try await client.verify(profile: profile, key: key)
        XCTAssertEqual(result.images, .notConfigured)
        profile.maxOutputTokens = 4_096
        let answer = try await client.answer(
            Question(text: """
                A Swift generator emits every ordered 7-tuple of integers in 0 through 10 inclusive.
                A filter keeps tuples whose sum is 43. How many records will its output contain?
                In the answer field give only the number. Verify the count by inclusion-exclusion.
                """), profile: profile, key: key, deep: true)
        XCTAssertEqual(answer.summary.filter(\.isNumber), "594979")
        XCTAssertFalse(answer.incomplete)
        XCTAssertFalse(answer.explanation.isEmpty)
    }

    private func openCodeKey() throws -> String {
        guard let key = ProcessInfo.processInfo.environment["CAP_OPENCODE_API_KEY"], !key.isEmpty else {
            throw XCTSkip("Set CAP_OPENCODE_API_KEY to run OpenCode connection tests.")
        }
        return key
    }

    func testInterruptedRepliesNeverTriggerDelivery() throws {
        let text = #"{"answer":"42","question_type":"open_ended","confidence":1}"#
        let replies: [(EndpointAPI, [String: Any])] = [
            (.chat, ["choices": [["message": ["content": text], "finish_reason": "content_filter"]]]),
            (.responses, ["output": [["type": "message", "content": [["type": "output_text", "text": text]]]],
                          "status": "failed"]),
            (.messages, ["content": [["type": "text", "text": text]], "stop_reason": "pause_turn"]),
            (.gemini, ["candidates": [["content": ["parts": [["text": text]]], "finishReason": "SAFETY"]]])
        ]
        for (api, reply) in replies {
            let answer = try EndpointClient.decode(JSONSerialization.data(withJSONObject: reply), profile: sample(api))
            XCTAssertTrue(answer.requiresReview)
            XCTAssertNil(answer.automaticClipboardText)
            XCTAssertTrue(answer.capsLockPulses.isEmpty)
        }
    }

    func testEachProtocolDecodesAnswerAndTruncation() throws {
        let rendered = #"{"answer":"42","explanation":"Six times seven.","choices":[]}"#
        let endings: [(EndpointAPI, [String: Any])] = [
            (.chat, ["choices": [["message": ["content": rendered], "finish_reason": "length"]]]),
            (.responses, ["output": [["type": "reasoning"], ["type": "message",
                           "content": [["type": "output_text", "text": rendered]]]], "status": "incomplete"]),
            (.messages, ["content": [["type": "thinking"], ["type": "text", "text": rendered]], "stop_reason": "max_tokens"]),
            (.gemini, ["candidates": [["content": ["parts": [["thought": true, "text": "Draft"],
                                                            ["text": rendered]]], "finishReason": "MAX_TOKENS"]]])
        ]
        for (api, reply) in endings {
            let answer = try EndpointClient.decode(JSONSerialization.data(withJSONObject: reply), profile: sample(api))
            XCTAssertEqual(answer.summary, "42")
            XCTAssertEqual(answer.explanation, "Six times seven.")
            XCTAssertTrue(answer.incomplete)
        }
    }

    func testValidatesAddressesAndCredentialsBeforeSending() throws {
        var profile = sample(.chat, auth: .bearer)
        for address in ["http://example.org/chat", "https://test:secret@example.org/chat",
                        "https://example.org/chat?key=secret", "http://localhost.example.org/chat#key"] {
            profile.address = address
            XCTAssertThrowsError(try profile.validatedURL(), address)
        }
        profile.address = "http://[::1]:8080/v1/chat/completions"
        XCTAssertNoThrow(try profile.validatedURL())
        profile.address = "http://127.0.0.1:8080/v1/chat/completions"
        XCTAssertNoThrow(try profile.validatedURL())
        XCTAssertFalse(try profile.requiresCaptureReview())
        profile.address = "https://example.org/inference"
        XCTAssertTrue(try profile.requiresCaptureReview())
        XCTAssertThrowsError(try EndpointClient.makeRequest(Question(text: "Question"), profile: profile,
                                                           key: nil, deep: true))
        profile.acceptsImages = false
        XCTAssertThrowsError(try EndpointClient.makeRequest(Question(text: "", image: Data([1])),
                                                           profile: profile, key: "sample", deep: true))
    }

    func testInferenceSessionsDoNotStoreCookiesOrCredentials() throws {
        let local = InferenceHTTP.session(for: try XCTUnwrap(URL(string: "http://[::1]:11434")))
        let remote = InferenceHTTP.session(for: try XCTUnwrap(URL(string: "https://example.org/inference")))
        XCTAssertFalse(local === remote)
        for session in [local, remote] {
            let configuration = session.configuration
            XCTAssertFalse(configuration.httpShouldSetCookies)
            XCTAssertNil(configuration.httpCookieStorage)
            XCTAssertNil(configuration.urlCredentialStorage)
            XCTAssertNil(configuration.urlCache)
        }
    }

    private func sample(_ api: EndpointAPI, auth: EndpointAuth = .none) -> EndpointProfile {
        var profile = EndpointProfile()
        profile.name = "Fixture"
        profile.address = "https://example.org/inference"
        profile.model = "fixture-v1"
        profile.api = api
        profile.auth = auth
        profile.acceptsImages = true
        return profile
    }

    private func json(_ request: URLRequest) throws -> [String: Any] {
        let data = try XCTUnwrap(request.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
