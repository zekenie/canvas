import CanvasRPC
import Foundation

// `AnthropicModel.stream`: the Messages API's server-sent events read as they come, and the one
// tool, `read_file`, served from the request's files. While the model stops to read, what it wrote is
// sent back to it block for block (its thinking's signatures with it, which the service checks), then
// every read's result in one message, and the history only ever grows.

extension AnthropicModel {
    /// The seconds waited before each time a busy service is asked again, where it doesn't say how
    /// long, and so how many times it is.
    static let retryDelays: [TimeInterval] = [2, 6, 18]
    /// A service that says to wait longer than this isn't waited for: that isn't busy.
    static let longestRetryDelay: TimeInterval = 60
    /// The tool that reads the request's files.
    static let readTool = "read_file"

    public func stream(_ request: ModelRequest, events: @escaping @Sendable (ModelEvent) async -> Void)
        async throws(LanguageModelError) -> ModelResponse {
        if Task.isCancelled { throw .cancelled }
        guard let key = keys.read() else { throw .noKey }
        let files = request.files.flatMap { $0.files.isEmpty ? nil : $0 }
        var messages = Self.messages(of: request)
        var answer = StreamedAnswer()
        var reading = files.map(ModelReading.init)
        var input = 0, output = 0
        var noMoreReads = false
        while true {
            let urlRequest = streamRequest(for: request, messages: messages, noMoreReads: noMoreReads, key: key)
            let turn = try await turn(urlRequest, key: key, answer: &answer, events: events)
            input += turn.input
            output += turn.output
            await events(.usage(input: input, output: output))
            if Task.isCancelled { throw .cancelled }
            // Only a turn that stopped to use a tool is answered: a call cut off half written isn't one.
            guard turn.stopReason == "tool_use", reading != nil, !noMoreReads else {
                return ModelResponse(text: answer.text, stopReason: StopReason(rawValue: turn.stopReason), inputTokens: input,
                                     outputTokens: output)
            }
            var results: [JSON] = []
            for block in turn.content where block["type"]?.stringValue == "tool_use" {
                guard let id = block["id"]?.stringValue else { throw .malformedResponse }
                var result: [String: JSON] = ["type": "tool_result", "tool_use_id": .string(id)]
                var refusal: String?
                if block["name"]?.stringValue != Self.readTool {
                    refusal = "No such tool."
                } else {
                    let path = block["input"]?["path"]?.stringValue ?? ""
                    let read = reading?.read(path) ?? (.missing, nil)
                    switch read.outcome {
                    case .sent: if let text = read.text, !text.isEmpty { result["content"] = .string(text) }
                    case .missing: refusal = "No file at \(path)."
                    case let .refused(why): refusal = why
                    case .overLimit:
                        refusal = "No more files can be read."
                        noMoreReads = true
                    }
                    await events(.read(path: path, read.outcome))
                }
                if let refusal {
                    result["content"] = .string(refusal)
                    result["is_error"] = true
                }
                results.append(.object(result))
            }
            guard !results.isEmpty else { throw .malformedResponse }
            messages.append(["role": "assistant", "content": .array(turn.content)])
            messages.append(["role": "user", "content": .array(results)])
            answer.pause()
        }
    }

    // MARK: The request

    /// The conversation so far, what was read for an earlier turn as the tool's calls and their results after it.
    static func messages(of request: ModelRequest) -> [JSON] {
        var made = 0
        return request.messages.flatMap { message -> [JSON] in
            let said: JSON = ["role": .string(message.role.rawValue), "content": .string(message.text)]
            guard !message.reads.isEmpty else { return [said] }
            let ids = message.reads.map { _ -> String in
                made += 1
                return "read_\(made)"
            }
            let calls = zip(message.reads, ids).map { file, id -> JSON in
                ["type": "tool_use", "id": .string(id), "name": .string(Self.readTool), "input": ["path": .string(file.path)]]
            }
            let results = zip(message.reads, ids).map { file, id -> JSON in
                var result: [String: JSON] = ["type": "tool_result", "tool_use_id": .string(id)]
                switch file.content {
                case let .text(text): if !text.isEmpty { result["content"] = .string(text) }
                case let .refused(why): (result["content"], result["is_error"]) = (.string(why), true)
                }
                return .object(result)
            }
            return [said, ["role": "assistant", "content": .array(calls)], ["role": "user", "content": .array(results)]]
        }
    }

    /// No fallback (`fallsBack`): what streams is a prompt's run on the model the person chose, which another's answer must not pass for.
    func streamRequest(for request: ModelRequest, messages: [JSON], noMoreReads: Bool, key: String) -> URLRequest {
        let model = request.model.id ?? model
        var body: [String: JSON] = ["model": .string(model), "max_tokens": .number(Double(request.maxTokens)), "stream": true,
                                    "messages": .array(messages)]
        if let system = request.system, !system.isEmpty { body["system"] = .string(system) }
        if let temperature = request.temperature { body["temperature"] = .number(temperature) }
        if !request.stopSequences.isEmpty { body["stop_sequences"] = .array(request.stopSequences.map(JSON.string)) }
        if let effort = request.effort { body["output_config"] = ["effort": .string(effort)] }
        if ModelCatalog.thinksOnlyWhenAsked(model) { body["thinking"] = ["type": "adaptive"] }
        let hasFiles = request.files?.files.isEmpty == false
        if hasFiles || request.messages.contains(where: { !$0.reads.isEmpty }) {
            body["tools"] = [["name": .string(Self.readTool), "description": .string((request.files ?? ModelFiles([])).about),
                              "input_schema": ["type": "object", "properties": ["path": ["type": "string"]], "required": ["path"]]]]
            // The tool stays named, as the history uses it, and may not be called again.
            if noMoreReads || !hasFiles { body["tool_choice"] = ["type": "none"] }
        }
        var urlRequest = urlRequest(to: Self.endpoint, key: key, timeout: idleTimeout)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        urlRequest.httpBody = try? encoder.encode(JSON.object(body))
        return urlRequest
    }

    // MARK: A turn

    /// One request's answer: its content blocks, as they are sent back to it, and how it ended.
    private struct Turn {
        var content: [JSON] = []
        var stopReason = ""
        var input = 0
        var output = 0
    }

    /// A request that failed, and what the service said about asking again.
    private struct Failure: Error {
        var error: LanguageModelError
        var retryAfter: TimeInterval?
        var mayRetry = true
    }

    /// `urlRequest` answered, asked again while the service is busy and the turn has written nothing
    /// (what it had written would be written twice).
    private func turn(_ urlRequest: URLRequest, key: String, answer: inout StreamedAnswer,
                      events: @escaping @Sendable (ModelEvent) async -> Void) async throws(LanguageModelError) -> Turn {
        var tries = 0
        while true {
            let written = answer.text.utf8.count
            let failure: Failure
            do {
                return try await once(urlRequest, key: key, answer: &answer, events: events)
            } catch let failed as Failure {
                failure = failed
            } catch {
                if Task.isCancelled { throw .cancelled }
                throw (error as? LanguageModelError) ?? Self.transportError(error)
            }
            guard failure.error.isBusy, failure.mayRetry, answer.text.utf8.count == written, tries < Self.retryDelays.count else {
                throw failure.error
            }
            let wait = failure.retryAfter ?? Self.retryDelays[tries]
            guard wait <= Self.longestRetryDelay else { throw failure.error }
            tries += 1
            await events(.waiting(failure.error, seconds: wait))
            do { try await pause(.seconds(wait)) } catch { throw .cancelled }
            if Task.isCancelled { throw .cancelled }
        }
    }

    private func once(_ urlRequest: URLRequest, key: String, answer: inout StreamedAnswer,
                      events: @escaping @Sendable (ModelEvent) async -> Void) async throws -> Turn {
        let (bytes, response) = try await (session ?? .shared).bytes(for: urlRequest)
        guard let http = response as? HTTPURLResponse else { throw LanguageModelError.malformedResponse }
        guard (200..<300).contains(http.statusCode) else {
            var body = Data()
            for try await byte in bytes where body.count < 65_536 { body.append(byte) }
            throw Failure(error: Self.error(status: http.statusCode, body: body, key: key),
                          retryAfter: http.value(forHTTPHeaderField: "retry-after").flatMap(TimeInterval.init),
                          mayRetry: http.value(forHTTPHeaderField: "x-should-retry") != "false")
        }
        var blocks: [Int: [String: JSON]] = [:]
        var inputs: [Int: String] = [:]     // a tool call's input, as its JSON arrives in pieces
        var turn = Turn()
        var lines = LineSplitter()
        for try await byte in bytes {
            guard let line = lines.add(byte), line.starts(with: Data("data:".utf8)),
                  let event = try? JSONDecoder().decode(JSON.self, from: line.dropFirst(5)) else { continue }
            var said: [ModelEvent] = []
            let index = event["index"]?.intValue ?? 0
            switch event["type"]?.stringValue {
            case "message_start":
                let usage = event["message"]?["usage"]
                turn.input = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
                    .reduce(0) { $0 + (usage?[$1]?.intValue ?? 0) }
                turn.output = usage?["output_tokens"]?.intValue ?? 0
            case "content_block_start":
                let block = event["content_block"]?.objectValue ?? [:]
                blocks[index] = block
                switch block["type"]?.stringValue {
                case "thinking", "redacted_thinking": said.append(.thinking)
                case "text": if let text = answer.add(block["text"]?.stringValue ?? "") { said.append(.text(text)) }
                default: break
                }
            case "content_block_delta":
                let delta = event["delta"]
                func append(_ member: String) {
                    let grown = (blocks[index]?[member]?.stringValue ?? "") + (delta?[member]?.stringValue ?? "")
                    blocks[index]?[member] = .string(grown)
                }
                switch delta?["type"]?.stringValue {
                case "text_delta":
                    append("text")
                    if let text = answer.add(delta?["text"]?.stringValue ?? "") { said.append(.text(text)) }
                case "thinking_delta": append("thinking")
                case "signature_delta": blocks[index]?["signature"] = delta?["signature"]
                case "input_json_delta": inputs[index, default: ""] += delta?["partial_json"]?.stringValue ?? ""
                default: break
                }
            case "content_block_stop":
                if blocks[index]?["type"]?.stringValue == "tool_use" {
                    let input = inputs[index].flatMap { try? JSONDecoder().decode(JSON.self, from: Data($0.utf8)) }
                    blocks[index]?["input"] = input?.objectValue.map(JSON.object) ?? .object([:])
                }
            case "message_delta":
                if let stop = event["delta"]?["stop_reason"]?.stringValue { turn.stopReason = stop }
                if let output = event["usage"]?["output_tokens"]?.intValue { turn.output = output }
            case "error":
                throw Failure(error: Self.streamError(line.dropFirst(5), key: key))
            default: break      // ping, message_stop, and what's added later
            }
            for event in said {
                await events(event)
                if Task.isCancelled { throw LanguageModelError.cancelled }
            }
        }
        if Task.isCancelled { throw LanguageModelError.cancelled }
        guard !turn.stopReason.isEmpty else { throw LanguageModelError.network("The answer ended early") }
        // A text block of nothing but space is one the service won't take back.
        turn.content = blocks.sorted { $0.key < $1.key }.map { JSON.object($0.value) }
            .filter { $0["type"]?.stringValue != "text" || $0["text"]?.stringValue?.contains { !$0.isWhitespace } == true }
        return turn
    }

    /// An `error` event, which may come after the 200: by its type, as the status it would have had.
    static func streamError(_ data: Data, key: String) -> LanguageModelError {
        let statuses = ["authentication_error": 401, "billing_error": 402, "not_found_error": 404, "request_too_large": 413,
                        "rate_limit_error": 429, "api_error": 500, "timeout_error": 504, "overloaded_error": 529]
        let type = (try? JSONDecoder().decode(JSON.self, from: data))?["error"]?["type"]?.stringValue
        return error(status: statuses[type ?? ""] ?? 400, body: data, key: key)
    }

    // MARK: Signing in, and the models

    public func signInMethod() async -> SignInMethod? { keys.hasKey ? .apiKey : nil }

    /// The models the service lists for the key (which costs nothing), else the app's own.
    public func catalog() async -> ModelCatalog {
        guard let key = keys.read() else { return .shipped }
        let request = urlRequest(to: Self.modelsEndpoint, key: key, timeout: timeout)
        guard let (data, response) = try? await (session ?? .shared).data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, let listed = ModelCatalog.listed(data) else { return .shipped }
        return listed
    }
}
