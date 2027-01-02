import Foundation

/// Claude, over Anthropic's Messages API (`POST https://api.anthropic.com/v1/messages`), straight
/// from the app: no SDK. `respond` is one request, no streaming, no retries (a caller that wants one
/// offers it: `LanguageModelError.isTransient`); `stream` reads the answer as it is written, serves
/// the reads of the request's files, a request each time the model has read, and asks again by itself
/// while the service is busy (AnthropicStream). The key is read from `keys` at every call, so a
/// key saved in Settings works at once, and one removed stops working at once.
public struct AnthropicModel: LanguageModel {
    /// Claude Haiku 5.5: the small model where Claude is what's asked, and the one every feature's prompt is
    /// tested on. The evals in scripts/ read it here.
    public static let small = "claude-haiku-5-5"
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    /// Where the models the key can use are listed (`catalog()`).
    public static let modelsEndpoint = URL(string: "https://api.anthropic.com/v1/models?limit=1000")!
    /// The `anthropic-version` header.
    public static let apiVersion = "2023-06-01"
    /// The `anthropic-beta` header a request sends to a model the service falls back from.
    public static let fallbackBeta = "server-side-fallback-2026-07-01"
    /// The models the service answers for with another when they decline (the body's `"fallbacks": "default"`):
    /// Sonnet 5.5's cyber and frontier-LLM declines go to Sonnet 5, and the rest still come back as refusals.
    static let fallsBack: Set<String> = ["claude-sonnet-5-5"]

    /// The small model's id: the one that answers a request that names none (`ModelChoice.small`).
    public let model: String
    /// Where the key is read from.
    public let keys: AnthropicKeyStore
    /// Seconds to wait for an answer, at the least: a request that may be answered at length waits
    /// longer (`timeout(for:)`).
    public let timeout: TimeInterval
    /// Nil for `URLSession.shared`, taken at the first call: the app makes its model as it starts,
    /// and the launch needn't make a session nothing uses until a type asks Claude something.
    let session: URLSession?
    /// Seconds a streamed answer may go without a byte: the service sends one every few seconds
    /// while the model thinks.
    let idleTimeout: TimeInterval
    /// Waits before a busy service is asked again.
    let pause: @Sendable (Duration) async throws -> Void

    /// `session` and `sleep` are for tests, which stub the network with a `URLProtocol`.
    public init(model: String = AnthropicModel.small, keys: AnthropicKeyStore = .standard, timeout: TimeInterval = 60,
                session: URLSession? = nil, idleTimeout: TimeInterval = 120,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.model = model
        self.keys = keys
        self.timeout = timeout
        self.session = session
        self.idleTimeout = idleTimeout
        self.pause = sleep
    }

    public func respond(to request: ModelRequest) async throws(LanguageModelError) -> ModelResponse {
        // A file is read over several requests, which `stream` makes.
        if request.files != nil { return try await stream(request) { _ in } }
        if Task.isCancelled { throw .cancelled }
        guard let key = keys.read() else { throw .noKey }
        let urlRequest = self.urlRequest(for: request, key: key)
        let data: Data, response: URLResponse
        do {
            (data, response) = try await (session ?? .shared).data(for: urlRequest)
        } catch {
            throw Self.transportError(error)
        }
        if Task.isCancelled { throw .cancelled }
        guard let http = response as? HTTPURLResponse else { throw .malformedResponse }
        guard (200..<300).contains(http.statusCode) else { throw Self.error(status: http.statusCode, body: data, key: key) }
        return try Self.decode(data)
    }

    // MARK: The request

    /// Haiku writes some 150 tokens a second; a request waits for its answer as if this many, a
    /// second for each of them it may write.
    static let slowestTokensPerSecond = 100.0

    /// How long to wait for the answer to `request`: `timeout`, and a second for every
    /// `slowestTokensPerSecond` tokens it may write. It comes whole, all at once (nothing streams),
    /// so a long answer is a long silence: 16,000 tokens wait 220 s.
    public func timeout(for request: ModelRequest) -> TimeInterval {
        timeout + Double(request.maxTokens) / Self.slowestTokensPerSecond
    }

    /// What's sent, in the API's names (snake case); what's nil is left out. An answer another model
    /// gave in the asked one's place (`fallsBack`) is read as any other: the block that marks the
    /// switch isn't text.
    private struct Body: Encodable {
        struct Message: Encodable {
            let role: String
            let content: String
        }

        struct OutputConfig: Encodable {
            let effort: String
        }

        let model: String
        let maxTokens: Int
        let system: String?
        let messages: [Message]
        let temperature: Double?
        let stopSequences: [String]?
        let outputConfig: OutputConfig?
        let fallbacks: String?
    }

    /// A request to the service with `key`, and no body yet.
    func urlRequest(to url: URL, key: String, timeout: TimeInterval, fallsBack: Bool = false) -> URLRequest {
        var urlRequest = URLRequest(url: url, timeoutInterval: timeout)
        urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        if fallsBack { urlRequest.setValue(Self.fallbackBeta, forHTTPHeaderField: "anthropic-beta") }
        return urlRequest
    }

    func urlRequest(for request: ModelRequest, key: String) -> URLRequest {
        let model = request.model.id ?? model, fallsBack = Self.fallsBack.contains(model)
        var urlRequest = urlRequest(to: Self.endpoint, key: key, timeout: timeout(for: request), fallsBack: fallsBack)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        let body = Body(model: model, maxTokens: request.maxTokens,
                        system: request.system.flatMap { $0.isEmpty ? nil : $0 },
                        messages: request.messages.map { Body.Message(role: $0.role.rawValue, content: $0.text) },
                        temperature: request.temperature,
                        stopSequences: request.stopSequences.isEmpty ? nil : request.stopSequences,
                        outputConfig: request.effort.map(Body.OutputConfig.init), fallbacks: fallsBack ? "default" : nil)
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = .sortedKeys
        // Strings, numbers and arrays of them: nothing here can fail to encode.
        urlRequest.httpBody = try? encoder.encode(body)
        return urlRequest
    }

    // MARK: The answer

    private struct Reply: Decodable {
        struct Block: Decodable {
            let type: String
            let text: String?
        }

        struct Usage: Decodable {
            let inputTokens: Int?
            let outputTokens: Int?
        }

        let content: [Block]
        let stopReason: String
        let usage: Usage?
    }

    private struct ErrorReply: Decodable {
        struct Detail: Decodable {
            struct Details: Decodable {
                let errorCode: String?
            }

            let type: String?
            let message: String?
            let details: Details?
        }

        let error: Detail?
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    static func decode(_ data: Data) throws(LanguageModelError) -> ModelResponse {
        guard let reply = try? decoder.decode(Reply.self, from: data) else { throw .malformedResponse }
        return ModelResponse(text: reply.content.filter { $0.type == "text" }.compactMap(\.text).joined(),
                             stopReason: StopReason(rawValue: reply.stopReason),
                             inputTokens: reply.usage?.inputTokens ?? 0, outputTokens: reply.usage?.outputTokens ?? 0)
    }

    /// An error status as a `LanguageModelError`, with the service's message where it says one:
    /// shown to a person (`LanguageModelError.message`), so the key, were the service ever to say
    /// it, is taken out first.
    static func error(status: Int, body: Data, key: String) -> LanguageModelError {
        let detail = (try? decoder.decode(ErrorReply.self, from: body))?.error
        if detail?.type == "overloaded_error" { return .overloaded }
        let message = scrubbed(detail?.message ?? "", key: key)
        // Credit and limits have statuses of other things (400, 429): their words and codes tell.
        if status == 402 || detail?.type == "billing_error" || message.contains("credit balance is too low") { return .outOfCredit }
        if detail?.details?.errorCode == "enforced_spend_limit_reached" || message.contains("specified API usage limits") {
            return .usageLimit(message: message, resets: LanguageModelError.resets(in: message))
        }
        switch status {
        case 401: return .unauthorized
        case 404 where detail?.type == "not_found_error" && message.contains("model"): return .modelUnavailable(message)
        case 400 where message.contains("prompt is too long"), 413: return .tooLong
        case 429: return .rateLimited
        case 529: return .overloaded
        default: return .server(status: status, message: message)
        }
    }

    /// `text` with every occurrence of `key` replaced by `…`.
    static func scrubbed(_ text: String, key: String) -> String {
        key.isEmpty ? text : text.replacingOccurrences(of: key, with: "…")
    }

    static func transportError(_ error: any Error) -> LanguageModelError {
        if error is CancellationError { return .cancelled }
        if let error = error as? URLError {
            switch error.code {
            case .cancelled: return .cancelled
            case .timedOut: return .timedOut
            default: return .network(error.localizedDescription)
            }
        }
        return .network(error.localizedDescription)
    }
}
