import Foundation

public struct LocalModel: Codable, Identifiable, Equatable, Sendable {
    public let name: String
    let size: Int64
    let capabilities: [String]?

    // Leave room for the OS, other apps, the image encoder and the context cache.
    public static func recommended(in models: [LocalModel], deep: Bool,
                                   memory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> LocalModel? {
        let vision = models.filter(\.supportsVision)
        let candidates = vision.isEmpty ? models : vision
        if deep, let best = candidates.filter({ $0.size <= Int64(memory / 3) }).max(by: { $0.size < $1.size }) {
            return best
        }
        return candidates.min { $0.size < $1.size }
    }

    public static func recommended(in models: [LocalModel], deep: Bool, question: Question,
                                   memory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> LocalModel? {
        let eligible = models.filter { $0.capabilities?.contains("embedding") != true || $0.capabilities?.contains("completion") == true }
        let fitting = eligible.filter { $0.size <= Int64(memory / 3) }
        let available = question.image == nil ? fitting : fitting.filter(\.supportsVision)
        let reasoning = available.filter(\.supportsThinking)
        if deep && !reasoning.isEmpty && (question.hasNotation || question.text.count > 600 ||
            question.layout?.regions.contains(where: \.isTable) == true) {
            return reasoning.max { $0.size < $1.size }
        }
        if question.image == nil, !available.isEmpty {
            return deep ? available.max { $0.size < $1.size } : available.min { $0.size < $1.size }
        }
        return recommended(in: eligible, deep: deep, memory: memory)
    }

    public var id: String { name }
    public var supportsVision: Bool { capabilities?.contains("vision") == true }
    public var supportsThinking: Bool { capabilities?.contains("thinking") == true }
}

public enum InferenceError: LocalizedError {
    case timedOut, modelUnavailable
    case offline
    case noLocalModels
    case remoteModel
    case missingInput
    case requiresVision
    case emptyReply
    case invalidStructuredReply
    case server(String)
    case tooManyTools

    public var errorDescription: String? {
        switch self {
        case .timedOut: "Ollama took too long. Try a smaller model or turn off Deep analysis in Models."
        case .modelUnavailable: "This model is no longer installed. Choose Automatic or another installed model in Models."
        case .offline: "Cap couldn't reach Ollama on this Mac. Open Ollama or run ollama serve, then reconnect."
        case .noLocalModels: "Ollama is running. Install a local model, then reconnect."
        case .remoteModel: "Select a model installed on this Mac. Cap only uses local models."
        case .missingInput: "Enter a question or provide an image."
        case .requiresVision: "Choose a vision model or turn on OCR so the model has text to read."
        case .emptyReply: "The model returned no final answer. Try Deep analysis mode or a different model."
        case .invalidStructuredReply: "The model returned an unreadable answer. Try again or choose a different model."
        case .server(let message): message
        case .tooManyTools: "The model did not finish after the calculator calls. Try asking again."
        }
    }
}

public struct Ollama: Sendable {
    private static let endpoint = URL(string: "http://127.0.0.1:11434")!

    public init() {}

    public func models() async throws -> [LocalModel] {
        let response: Tags = try await request("api/tags")
        return response.models.filter { $0.size > 0 && !Self.cloudName($0.name) }.sorted { lhs, rhs in
            let left = (lhs.supportsVision ? 2 : 0) + (lhs.supportsThinking ? 1 : 0)
            let right = (rhs.supportsVision ? 2 : 0) + (rhs.supportsThinking ? 1 : 0)
            if left != right { return left > right }
            if lhs.size != rhs.size { return lhs.size > rhs.size }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    public func answer(_ question: Question, model: LocalModel, deep: Bool) async throws -> Answer {
        guard !Self.cloudName(model.name), model.size > 0 else { throw InferenceError.remoteModel }
        if deep, let exact = try Answer.exactCount(for: question) { return exact }
        let details: ModelDetails = try await request("api/show", body: ["model": model.name])
        guard details.remoteHost?.isEmpty != false, details.remoteModel?.isEmpty != false else {
            throw InferenceError.remoteModel
        }
        let capabilities = details.capabilities ?? model.capabilities ?? []
        let image = capabilities.contains("vision") ? question.image : nil
        guard question.hasInput(includesImage: image != nil) else {
            throw question.image == nil ? InferenceError.missingInput : InferenceError.requiresVision
        }
        let calculationTool = capabilities.contains("tools") && deep
        let thinking = capabilities.contains("thinking") ? details.thinking?.selection(deep: deep) : nil
        let context = question.inferenceContext(includesImage: image != nil)
        let system = Question.answerInstruction + (calculationTool ? """

        For exact counts of fixed-size subsets of consecutive integers 1...n with minimum spacing and a modular sum constraint, you must call count_spaced_subsets before giving a number. The calculator result is exact for the supplied arguments. Give a recurrence if requested, and check the arguments against the question.
        """ : "")
        var messages = [
            Message(role: "system", content: system),
            Message(role: "user", content: context, images: image.map { [$0.base64EncodedString()] })
        ]
        var calculation: Calculation?
        for step in 0...2 {
            try Task.checkCancellation()
            let allowTools = calculationTool && step < 2
            let payload = ChatRequest(
                model: model.name, messages: messages,
                tools: allowTools ? [.counter] : nil,
                think: thinking, format: allowTools ? nil : "json",
                options: Options(temperature: deep ? 0.1 : 0.2, numCtx: deep ? 12288 : 8192, numPredict: deep ? 8192 : 2048)
            )
            let response: Reply = try await request("api/chat", body: payload)
            let calls = response.message.toolCalls ?? []
            if calls.isEmpty {
                return try Answer.parse(response.message.content, model: response.model ?? model.name,
                                        calculation: calculation, incomplete: response.incomplete)
                    .matchingOptions(in: question)
            }
            guard calculationTool, step < 2, calls.count <= 3 else { throw InferenceError.tooManyTools }
            messages.append(response.message)
            for call in calls {
                do {
                    guard call.function.name == "count_spaced_subsets" else { throw CountError.invalidArguments }
                    let problem = try Self.countProblem(call.function.arguments)
                    let value = try problem.solve()
                    calculation = Calculation(problem: problem, result: value)
                    messages.append(Message(role: "tool", content: "Exact count: \(value). \(CountProblem.recurrence)",
                                            toolName: call.function.name))
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    messages.append(Message(role: "tool", content: error.localizedDescription, toolName: call.function.name))
                }
            }
        }
        throw InferenceError.tooManyTools
    }

    private static func cloudName(_ name: String) -> Bool {
        let name = name.lowercased()
        return name.hasSuffix("-cloud") || name.hasSuffix(":cloud")
    }

    private func request<Response: Decodable>(_ path: String) async throws -> Response {
        try await request(path, body: Optional<String>.none)
    }

    private func request<Body: Encodable, Response: Decodable>(_ path: String, body: Body?) async throws -> Response {
        var request = URLRequest(url: Self.endpoint.appendingPathComponent(path))
        if path == "api/show" { request.timeoutInterval = 15 }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let encoder = JSONEncoder()
            // JPEG base64 contains frequent slashes. JSON permits them verbatim.
            encoder.outputFormatting = .withoutEscapingSlashes
            request.httpBody = try encoder.encode(body)
        } else {
            request.timeoutInterval = 5
        }
        let (data, response): (Data, HTTPURLResponse)
        do {
            (data, response) = try await InferenceHTTP.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw InferenceError.timedOut
        } catch let error as URLError where [.badServerResponse, .cannotConnectToHost, .networkConnectionLost,
                                             .notConnectedToInternet].contains(error.code) {
            throw InferenceError.offline
        }
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 404 && path != "api/tags" { throw InferenceError.modelUnavailable }
            let error = try? JSONDecoder().decode(ServerError.self, from: data)
            throw InferenceError.server(error?.error ?? "Ollama returned HTTP \(response.statusCode).")
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }

    private struct Tags: Decodable { let models: [LocalModel] }
    private struct ServerError: Decodable { let error: String }
    private struct ModelDetails: Decodable {
        let capabilities: [String]?
        let thinking: Thinking?
        let remoteHost: String?
        let remoteModel: String?
        enum CodingKeys: String, CodingKey {
            case capabilities, thinking
            case remoteHost = "remote_host"
            case remoteModel = "remote_model"
        }
    }

    private enum Think: Codable, Equatable {
        case toggle(Bool)
        case level(String)

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(Bool.self) { self = .toggle(value) }
            else { self = .level(try container.decode(String.self)) }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .toggle(let value): try container.encode(value)
            case .level(let value): try container.encode(value)
            }
        }
    }

    private struct Thinking: Decodable {
        let values: [Think]
        func selection(deep: Bool) -> Think? {
            let levels: [Think] = (deep ? ["high", "medium", "low"] : ["low", "medium", "high"]).map(Think.level)
            return ([.toggle(deep)] + levels).first(where: values.contains)
        }
    }

    private struct Message: Codable {
        let role: String
        var content: String
        var images: [String]?
        var thinking: String?
        var toolCalls: [ToolCall]?
        var toolName: String?
        enum CodingKeys: String, CodingKey {
            case role, content, images, thinking
            case toolCalls = "tool_calls"
            case toolName = "tool_name"
        }
    }

    private struct ToolCall: Codable {
        struct Function: Codable {
            let name: String
            let arguments: [String: Argument]
        }
        let function: Function
    }

    private enum Argument: Codable {
        case value(Int)
        case text(String)
        case unsupported

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(Int.self) { self = .value(value) }
            else if let value = try? container.decode(String.self) { self = .text(value) }
            else { self = .unsupported }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .value(let value): try container.encode(value)
            case .text(let value): try container.encode(value)
            case .unsupported: try container.encodeNil()
            }
        }

        var integer: Int? {
            switch self {
            case .value(let value): value
            case .text(let value): Int(value)
            case .unsupported: nil
            }
        }
    }

    private struct Tool: Encodable {
        struct Function: Encodable {
            struct Parameters: Encodable {
                struct Property: Encodable {
                    let type = "integer"
                    let description: String
                }
                let type = "object"
                let properties: [String: Property]
                var required: [String] { properties.keys.sorted() }

                func encode(to encoder: Encoder) throws {
                    var container = encoder.container(keyedBy: CodingKeys.self)
                    try container.encode(type, forKey: .type)
                    try container.encode(properties, forKey: .properties)
                    try container.encode(required, forKey: .required)
                }

                enum CodingKeys: String, CodingKey { case type, properties, required }
            }
            let name: String
            let description: String
            let parameters: Parameters
        }

        let type = "function"
        let function: Function

        static let counter = Tool(function: Function(
            name: "count_spaced_subsets",
            description: "Computes the exact count of subsets of 1 through upperBound with a fixed size, a minimum gap between neighboring chosen integers, and a sum congruent to residue modulo modulus.",
            parameters: Function.Parameters(properties: [
                "upperBound": .init(description: "Largest available integer."),
                "count": .init(description: "Number of chosen integers."),
                "minimumGap": .init(description: "Smallest difference between two chosen integers. Use 2 for no consecutive integers."),
                "modulus": .init(description: "Positive modulus."),
                "residue": .init(description: "Required sum residue in [0, modulus). Use 0 for divisible.")
            ])
        ))
    }

    private struct ChatRequest: Encodable {
        let model: String
        let messages: [Message]
        let tools: [Tool]?
        let think: Think?
        let format: String?
        let stream = false
        let options: Options
    }

    private struct Options: Encodable {
        let temperature: Double
        let numCtx: Int
        let numPredict: Int
        enum CodingKeys: String, CodingKey {
            case temperature
            case numCtx = "num_ctx"
            case numPredict = "num_predict"
        }
    }

    private struct Reply: Decodable {
        let message: Message
        let model: String?
        let done: Bool?
        let doneReason: String?
        var incomplete: Bool { done == false || (doneReason ?? "stop") != "stop" }
        enum CodingKeys: String, CodingKey {
            case message, model, done
            case doneReason = "done_reason"
        }
    }

    private static func countProblem(_ arguments: [String: Argument]) throws -> CountProblem {
        func integer(_ name: String) throws -> Int {
            guard let value = arguments[name]?.integer else { throw CountError.invalidArguments }
            return value
        }
        return try CountProblem(upperBound: integer("upperBound"), count: integer("count"),
                                minimumGap: integer("minimumGap"), modulus: integer("modulus"), residue: integer("residue"))
    }
}
