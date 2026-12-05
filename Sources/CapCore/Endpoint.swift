import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum EndpointAPI: String, Codable, CaseIterable, Identifiable, Sendable {
    case chat, responses, messages, gemini

    public var id: Self { self }

    public var title: String {
        switch self {
        case .chat: "OpenAI Chat Completions"
        case .responses: "OpenAI Responses"
        case .messages: "Anthropic Messages"
        case .gemini: "Gemini Generate Content"
        }
    }
}

public enum EndpointAuth: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, bearer, anthropicKey, apiKey, googleKey

    public var id: Self { self }

    public var title: String {
        switch self {
        case .none: "None"
        case .bearer: "Bearer token"
        case .anthropicKey: "x-api-key"
        case .apiKey: "api-key"
        case .googleKey: "x-goog-api-key"
        }
    }

    var header: String? {
        switch self {
        case .none: nil
        case .bearer: "Authorization"
        case .anthropicKey: "x-api-key"
        case .apiKey: "api-key"
        case .googleKey: "x-goog-api-key"
        }
    }
}

public enum EndpointReasoning: String, Codable, CaseIterable, Identifiable, Sendable {
    case disabled = "none"
    case minimal, low, medium, high, xhigh, max

    public var id: Self { self }

    public var title: String {
        switch self {
        case .disabled: "None"
        case .xhigh: "Extra high"
        default: rawValue.capitalized
        }
    }
}

public struct EndpointProfile: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name = ""
    public var address = ""
    public var model = ""
    public var api: EndpointAPI = .chat
    public var auth: EndpointAuth = .none
    public var acceptsImages = false
    public var reasoning: EndpointReasoning?
    public var maxOutputTokens = 8_192

    public init() {}

    public func requiresCaptureReview() throws -> Bool {
        !Self.isLoopback(try validatedURL().host?.lowercased())
    }

    private static func isLoopback(_ host: String?) -> Bool {
        guard let host else { return false }
        return ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)
    }

    public func validatedURL() throws -> URL {
        guard !name.isEmpty, !model.isEmpty, (1...131_072).contains(maxOutputTokens) else {
            throw EndpointError.invalidProfile
        }
        let resolvedAddress: String
        if api == .gemini && address.contains("{model}") {
            let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.")
            guard model.unicodeScalars.allSatisfy(allowed.contains) else { throw EndpointError.invalidProfile }
            resolvedAddress = address.replacingOccurrences(of: "{model}", with: model)
        } else {
            resolvedAddress = address
        }
        guard let parts = URLComponents(string: resolvedAddress),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              parts.queryItems?.allSatisfy({ $0.name.lowercased() == "api-version" }) != false,
              let url = parts.url else {
            throw EndpointError.invalidAddress
        }
        let loopback = Self.isLoopback(host)
        guard parts.scheme?.lowercased() == "https" || (loopback && parts.scheme?.lowercased() == "http") else {
            throw EndpointError.invalidAddress
        }
        return url
    }
}

public extension EndpointProfile {
    static var openCodeGo: EndpointProfile {
        var profile = EndpointProfile()
        profile.auth = .bearer
        profile.name = "OpenCode Go DeepSeek Flash"
        profile.model = "deepseek-v4.1-flash"
        profile.address = "https://opencode.ai/inference/go/openai/v1/chat/completions"
        return profile
    }
}

public enum EndpointError: LocalizedError {
    case invalidProfile
    case invalidAddress
    case missingKey
    case response(Int)
    case invalidResponse
    case unavailable
    case timedOut
    case unexpectedProbeAnswer

    public var errorDescription: String? {
        switch self {
        case .invalidProfile: "Enter a name, model ID, and an output limit between 1 and 131,072."
        case .invalidAddress: "Enter the full HTTPS inference URL. HTTP is allowed for localhost. Enter credentials in the API key field."
        case .missingKey: "Save an API key in Settings for this endpoint."
        case .response(401), .response(403): "The endpoint rejected the credentials or model access."
        case .response(404): "The endpoint URL or model was unavailable."
        case .response(429): "The endpoint reached its request or quota limit."
        case .response(let status): "The endpoint returned HTTP \(status). Check the URL, protocol, and model in Settings."
        case .invalidResponse: "The endpoint response did not match the selected protocol."
        case .unavailable: "Cap couldn’t reach the endpoint. Check the URL and connection in Models."
        case .timedOut: "The endpoint took too long to answer. Try again or choose a faster model."
        case .unexpectedProbeAnswer: "The endpoint responded without the expected answer to the sample question."
        }
    }
}

public struct EndpointVerification: Equatable, Sendable {
    public enum ImageResult: Equatable, Sendable {
        case notConfigured
        case verified
        case failed(String)
    }

    public let images: ImageResult
}

public struct EndpointClient: Sendable {
    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 360
        configuration.timeoutIntervalForResource = 420
        session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }

    public func answer(_ question: Question, profile: EndpointProfile, key: String?, deep: Bool) async throws -> Answer {
        try await answer(question, profile: profile, key: key, deep: deep, timeout: 360)
    }

    public func verify(profile: EndpointProfile, key: String?) async throws -> EndpointVerification {
        var probe = profile
        probe.maxOutputTokens = min(profile.maxOutputTokens, 1_024)
        let text = try await answer(Question(text: "What integer does the Swift function func f() -> Int { 7 * 6 } return? Give the numeral as your answer."),
                                    profile: probe, key: key, deep: false, timeout: 35)
        let numeral = text.summary.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !text.incomplete, numeral == "42" else { throw EndpointError.unexpectedProbeAnswer }
        guard probe.acceptsImages else { return EndpointVerification(images: .notConfigured) }

        do {
            let image = try Self.probeImage()
            let visual = try await answer(Question(text: "What is the color of the large rectangle in this image?",
                                                   image: image), profile: probe, key: key, deep: false, timeout: 35)
            let color = visual.summary.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard !visual.incomplete, color.caseInsensitiveCompare("red") == .orderedSame else {
                throw EndpointError.unexpectedProbeAnswer
            }
            return EndpointVerification(images: .verified)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return EndpointVerification(images: .failed(error.localizedDescription))
        }
    }

    private func answer(_ question: Question, profile: EndpointProfile, key: String?, deep: Bool,
                        timeout: TimeInterval) async throws -> Answer {
        var request = try Self.makeRequest(question, profile: profile, key: key, deep: deep)
        request.timeoutInterval = timeout
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled || Task.isCancelled { throw CancellationError() }
            if error.code == .timedOut { throw EndpointError.timedOut }
            if [.cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet].contains(error.code) {
                throw EndpointError.unavailable
            }
            throw error
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw EndpointError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw EndpointError.response(http.statusCode) }
        return try Self.decode(data, profile: profile).matchingDropdownOptions(question.choices)
    }

    private static func probeImage() throws -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 128, height: 128)
        let data = NSMutableData()
        guard let context = CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw EndpointError.invalidResponse
        }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(bounds)
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(bounds.insetBy(dx: 16, dy: 28))
        guard let image = context.makeImage() else { throw EndpointError.invalidResponse }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw EndpointError.invalidResponse }
        return data as Data
    }

    static func makeRequest(_ question: Question, profile: EndpointProfile, key: String?, deep: Bool) throws -> URLRequest {
        let url = try profile.validatedURL()
        let image = profile.acceptsImages ? question.image?.base64EncodedString() : nil
        let context = question.inferenceContext(includesImage: image != nil)
        guard question.hasInput(includesImage: image != nil) else {
            throw question.image == nil ? InferenceError.missingInput : InferenceError.requiresVision
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if url.host?.lowercased() == "opencode.ai", url.path.hasPrefix("/inference/go/") {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
            request.setValue("Cap/" + version, forHTTPHeaderField: "User-Agent")
            // Each Cap request is a separate conversation.
            request.setValue("ses_" + UUID().uuidString.lowercased(), forHTTPHeaderField: "x-opencode-session")
        }
        if let header = profile.auth.header {
            guard let key, !key.isEmpty, !key.contains(where: \.isNewline) else { throw EndpointError.missingKey }
            request.setValue(profile.auth == .bearer ? "Bearer " + key : key, forHTTPHeaderField: header)
        }

        let limit = deep ? profile.maxOutputTokens : min(2_048, profile.maxOutputTokens)
        var body: [String: Any] = ["model": profile.model]
        switch profile.api {
        case .chat:
            body["reasoning_effort"] = profile.reasoning?.rawValue
            var content: Any = context
            if let image {
                content = [
                    ["type": "text", "text": context],
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + image]]
                ] as [[String: Any]]
            }
            body["messages"] = [
                ["role": "system", "content": Question.answerInstruction],
                ["role": "user", "content": content]
            ]
            if url.host?.lowercased() == "api.openai.com" {
                body["max_completion_tokens"] = limit
            } else {
                body["max_tokens"] = limit
            }
        case .responses:
            if let effort = profile.reasoning {
                body["reasoning"] = ["effort": effort.rawValue]
            }
            var content: [[String: Any]] = [["type": "input_text", "text": context]]
            if let image {
                content.append(["type": "input_image", "image_url": "data:image/jpeg;base64," + image, "detail": "auto"])
            }
            body["instructions"] = Question.answerInstruction
            body["input"] = [["role": "user", "content": content]]
            body["max_output_tokens"] = limit
            body["store"] = false
        case .messages:
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            var content: [[String: Any]] = [["type": "text", "text": context]]
            if let image {
                content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": image]])
            }
            body["system"] = Question.answerInstruction
            body["messages"] = [["role": "user", "content": content]]
            body["max_tokens"] = limit
        case .gemini:
            var parts: [[String: Any]] = [["text": context]]
            if let image {
                parts.append(["inline_data": ["mime_type": "image/jpeg", "data": image]])
            }
            body = [
                "system_instruction": ["parts": [["text": Question.answerInstruction]]],
                "contents": [["role": "user", "parts": parts]],
                "generationConfig": ["maxOutputTokens": limit]
            ]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func decode(_ data: Data, profile: EndpointProfile) throws -> Answer {
        guard let response = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw EndpointError.invalidResponse
        }
        let text: String
        let incomplete: Bool
        switch profile.api {
        case .chat:
            guard let choices = response["choices"] as? [[String: Any]], let first = choices.first,
                  let message = first["message"] as? [String: Any] else { throw EndpointError.invalidResponse }
            text = (message["content"] as? String) ?? Self.textBlocks(message["content"], type: "text")
            incomplete = first["finish_reason"] as? String == "length"
        case .responses:
            guard let output = response["output"] as? [[String: Any]] else { throw EndpointError.invalidResponse }
            text = output.filter { $0["type"] as? String == "message" }
                .map { Self.textBlocks($0["content"], type: "output_text") }
                .filter { !$0.isEmpty }.joined(separator: "\n")
            incomplete = response["status"] as? String == "incomplete"
        case .messages:
            guard response["content"] is [[String: Any]] else { throw EndpointError.invalidResponse }
            text = Self.textBlocks(response["content"], type: "text")
            incomplete = response["stop_reason"] as? String == "max_tokens"
        case .gemini:
            guard let candidates = response["candidates"] as? [[String: Any]], let first = candidates.first,
                  let content = first["content"] as? [String: Any],
                  let parts = content["parts"] as? [[String: Any]] else { throw EndpointError.invalidResponse }
            text = parts.filter { $0["thought"] as? Bool != true }
                .compactMap { $0["text"] as? String }.joined(separator: "\n")
            incomplete = first["finishReason"] as? String == "MAX_TOKENS"
        }
        return try Answer.parse(text, model: response["model"] as? String ?? profile.model,
                                calculation: nil, incomplete: incomplete)
    }

    private static func textBlocks(_ value: Any?, type: String) -> String {
        (value as? [[String: Any]] ?? []).filter { $0["type"] as? String == type }
            .compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
