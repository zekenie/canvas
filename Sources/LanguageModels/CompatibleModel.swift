import CanvasRPC
import Foundation

/// A model asked as OpenAI's Chat Completions are (`POST <address>/chat/completions`), which OpenAI,
/// OpenRouter and the programs that run a model on the Mac (Ollama, LM Studio) all answer: one request, no
/// streaming, no retries, as `AnthropicModel.respond`. Models differ in which settings they take, and say so
/// only when asked: one that refuses a setting is asked again without it (`Setting`), so an effort or a
/// temperature a model doesn't have is left out rather than a failure. A request's files aren't
/// offered: only a prompt has any, and a prompt asks Claude.
public struct CompatibleModel: LanguageModel {
    /// What every path begins with: `https://api.openai.com/v1`.
    public let address: URL
    /// The model's id.
    public let model: String
    public let service: ModelService
    /// Where the key is read from, at every call; no key saved is none sent.
    public let keys: any KeyFile
    /// Seconds to wait for an answer, at the least, as `AnthropicModel.timeout`.
    public let timeout: TimeInterval
    let session: URLSession?

    public init(address: URL, model: String, service: ModelService, keys: any KeyFile, timeout: TimeInterval = 60, session: URLSession? = nil) {
        self.address = address
        self.model = model
        self.service = service
        self.keys = keys
        self.timeout = timeout
        self.session = session
    }

    /// A setting a model may refuse, by its name in the request.
    enum Setting: String, CaseIterable {
        case effort = "reasoning_effort"
        case temperature
        case stop

        /// Whether a refusal in these words is of it. A model that can't think says that, not the setting's name.
        func isRefused(in words: String) -> Bool {
            words.contains(rawValue) || self == .effort && (words.contains("reasoning") || words.contains("thinking"))
        }
    }

    public func respond(to request: ModelRequest) async throws(LanguageModelError) -> ModelResponse {
        let key = keys.read()
        if key == nil, service != .address { throw .noKey }
        var left = Setting.allCases.filter { setting in
            switch setting {
            case .effort: request.effort != nil
            case .temperature: request.temperature != nil
            case .stop: !request.stopSequences.isEmpty
            }
        }
        while true {
            let (data, status) = try await send(urlRequest(for: request, sending: Set(left), key: key))
            if (200..<300).contains(status) { return try Self.decode(data) }
            let refusal = Self.words(of: data)
            if status == 400 || status == 422, let refused = left.firstIndex(where: { $0.isRefused(in: refusal) }) {
                left.remove(at: refused)
                continue
            }
            throw Self.error(status: status, body: data, key: key ?? "")
        }
    }

    private func send(_ urlRequest: URLRequest) async throws(LanguageModelError) -> (Data, Int) {
        if Task.isCancelled { throw .cancelled }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await (session ?? .shared).data(for: urlRequest)
        } catch {
            throw AnthropicModel.transportError(error)
        }
        if Task.isCancelled { throw .cancelled }
        guard let http = response as? HTTPURLResponse else { throw .malformedResponse }
        return (data, http.statusCode)
    }

    // MARK: The request

    private func urlRequest(_ path: String, key: String?, timeout: TimeInterval) -> URLRequest {
        var urlRequest = URLRequest(url: address.appending(path: path), timeoutInterval: timeout)
        if let key { urlRequest.setValue("Bearer \(key)", forHTTPHeaderField: "authorization") }
        return urlRequest
    }

    func urlRequest(for request: ModelRequest, sending settings: Set<Setting>, key: String?) -> URLRequest {
        var messages = request.messages.map { JSON.object(["role": .string($0.role.rawValue), "content": .string($0.text)]) }
        if let system = request.system, !system.isEmpty { messages.insert(["role": "system", "content": .string(system)], at: 0) }
        var body: [String: JSON] = ["model": .string(request.model.id ?? model), "messages": .array(messages)]
        // OpenAI's newer models refuse the name every other server knows.
        body[service == .openAI ? "max_completion_tokens" : "max_tokens"] = .number(Double(request.maxTokens))
        if settings.contains(.effort), let effort = request.effort {
            // The most the others know is `high`.
            body[Setting.effort.rawValue] = .string(effort == "xhigh" || effort == "max" ? "high" : effort)
        }
        if settings.contains(.temperature), let temperature = request.temperature { body[Setting.temperature.rawValue] = .number(temperature) }
        if settings.contains(.stop) { body[Setting.stop.rawValue] = .array(request.stopSequences.map(JSON.string)) }
        var urlRequest = urlRequest("chat/completions", key: key, timeout: timeout + Double(request.maxTokens) / AnthropicModel.slowestTokensPerSecond)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        urlRequest.httpBody = try? encoder.encode(JSON.object(body))
        return urlRequest
    }

    // MARK: The answer

    static func decode(_ data: Data) throws(LanguageModelError) -> ModelResponse {
        guard let reply = try? JSON(data: data), let choice = reply["choices"]?.arrayValue?.first, let message = choice["message"] else {
            throw .malformedResponse
        }
        let declined = message["refusal"]?.stringValue?.isEmpty == false
        let stopReason: StopReason = switch choice["finish_reason"]?.stringValue {
        case _ where declined: .refusal
        case "length"?: .maxTokens
        case "content_filter"?: .refusal
        case "stop"?, nil: .endTurn
        case let other?: StopReason(rawValue: other)
        }
        return ModelResponse(text: message["content"]?.stringValue ?? "", stopReason: stopReason,
                             inputTokens: reply["usage"]?["prompt_tokens"]?.intValue ?? 0,
                             outputTokens: reply["usage"]?["completion_tokens"]?.intValue ?? 0)
    }

    /// What a refusal says: its message and the setting it names. Some servers say the error as a bare string.
    private static func words(of body: Data) -> String {
        guard let error = (try? JSON(data: body))?["error"] else { return "" }
        return [error.stringValue, error["message"]?.stringValue, error["param"]?.stringValue].compactMap { $0 }.joined(separator: " ")
    }

    /// An error status as a `LanguageModelError`, the key taken out of the service's words.
    static func error(status: Int, body: Data, key: String) -> LanguageModelError {
        let detail = (try? JSON(data: body))?["error"]
        let code = detail?["code"]?.stringValue ?? detail?["type"]?.stringValue
        let message = AnthropicModel.scrubbed(detail?["message"]?.stringValue ?? detail?.stringValue ?? "", key: key)
        switch status {
        case _ where code == "insufficient_quota", 402: return .outOfCredit
        case _ where code == "context_length_exceeded", 413: return .tooLong
        case 401, 403: return .unauthorized
        case 404 where message.localizedCaseInsensitiveContains("model"): return .modelUnavailable(message)
        case 429: return .rateLimited
        case 503: return .overloaded
        default: return .server(status: status, message: message)
        }
    }

    // MARK: The models

    /// The models the address lists, those that answer a question: nil where it can't be had.
    public func models() async throws(LanguageModelError) -> ModelCatalog {
        let key = keys.read()
        let (data, status) = try await send(urlRequest("models", key: key, timeout: timeout))
        guard (200..<300).contains(status) else { throw Self.error(status: status, body: data, key: key ?? "") }
        guard let listed = (try? JSON(data: data))?["data"]?.arrayValue else { throw .malformedResponse }
        let models = listed.compactMap { $0["id"]?.stringValue }.filter { Self.answers($0, of: service) }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return ModelCatalog(models.map { ModelInfo(id: $0, name: $0) }, isComplete: true)
    }

    public func catalog() async -> ModelCatalog {
        do throws(LanguageModelError) { return try await models() } catch { return ModelCatalog([]) }
    }

    /// Whether `model` is one to ask: a service lists with them the ones that draw, speak or make vectors, by nothing but
    /// their names, and a model again for each way of paying for it.
    static func answers(_ model: String, of service: ModelService) -> Bool {
        let other = ["embed", "audio", "realtime", "image", "tts", "transcribe", "whisper", "moderation", "dall-e", "sora", "instruct", "search"]
        switch service {
        case .openAI: return model.hasPrefix("gpt-") && !other.contains(where: model.contains)
        case .openRouter: return !model.contains(":")
        case .claude: return true
        case .address: return !model.contains("embed")
        }
    }
}
