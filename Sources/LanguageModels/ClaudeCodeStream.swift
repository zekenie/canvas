import CanvasRPC
import Foundation
import Programs

// `ClaudeCodeModel.stream`: one `claude -p` run that prints a line of JSON for each thing that
// happens, read as they come. A request's files are written into a folder made for the run, which
// is all `claude` may read with its own Read tool (`--restricted` confines it to the folder it runs
// in, and nothing is asked for that isn't allowed, `--permission-mode dontAsk`); the system prompt
// goes beside that folder, never on the command line, where `ps` would show it.
//
// The live check (LanguageModelsTests, `MODELS_LIVE=claude`) runs one: with 2.1.353 a read, the
// answer's words, the tokens and a file outside the folder refused came as this reads them. The
// lines of a failure are Claude Code's documented ones, never seen from a run.

extension ClaudeCodeModel {
    /// About the tokens Claude Code adds of its own to a request, more when it's lent its reading
    /// tool (measured with 2.1.353 on Haiku 5.5).
    public static func addedTokens(reading: Bool) -> Int { reading ? 1_650 : 600 }

    public func signInMethod() async -> SignInMethod? {
        guard !claudeCode.isKnownSignedOut, await claudeCode.executable() != nil else { return nil }
        return .claudeCode
    }

    public func stream(_ request: ModelRequest, events: @escaping @Sendable (ModelEvent) async -> Void)
        async throws(LanguageModelError) -> ModelResponse {
        if Task.isCancelled { throw .cancelled }
        guard !claudeCode.isKnownSignedOut, let executable = await claudeCode.executable() else { throw .notSignedIn }
        let files = request.files.flatMap { $0.files.isEmpty ? nil : $0 }
        let folder: ClaudeCodeRunFolder
        do {
            folder = try ClaudeCodeRunFolder(in: claudeCode.runsDirectory, system: request.system ?? "", files: files)
        } catch {
            throw .claudeCode("Claude Code couldn’t start: \(error.localizedDescription)")
        }
        defer { folder.remove() }
        var run = ClaudeCodeRun(files: files, folder: folder.names)
        let (chunks, feed) = AsyncStream<Data>.makeStream()
        let arguments = streamArguments(for: request, system: folder.system)
        let input = Data(Self.prompt(for: request.messages).utf8), variables = Self.streamVariables(for: request)
        let program = Task { [claudeCode, runTimeout, idleTimeout] () -> Result<ProgramOutput, ProgramFailure> in
            defer { feed.finish() }
            do throws(ProgramFailure) {
                return .success(try await claudeCode.run(executable, arguments, input: input, extra: variables, directory: folder.files,
                                                         timeout: runTimeout, idleTimeout: idleTimeout, onOutput: { feed.yield($0) }))
            } catch {
                return .failure(error)
            }
        }
        await withTaskCancellationHandler {
            var lines = LineSplitter()
            for await chunk in chunks {
                for line in lines.add(chunk) {
                    for event in run.read(line) where !Task.isCancelled { await events(event) }
                    if run.isOver { return program.cancel() }
                }
            }
            if let line = lines.rest() {
                for event in run.read(line) where !Task.isCancelled { await events(event) }
            }
        } onCancel: {
            program.cancel()
        }
        let outcome = await program.value
        if Task.isCancelled { throw .cancelled }
        do throws(LanguageModelError) {
            let (last, response) = try run.end(outcome)
            for event in last { await events(event) }
            return response
        } catch {
            if error == .notSignedIn { claudeCode.remember(signedOut: true) }
            throw error
        }
    }

    // MARK: The request

    /// `claude`'s arguments for a streamed run: a line of JSON for each thing that happens, the
    /// answer's words among them as they are written; and, with files to read, its Read tool and no
    /// other, shut inside the folder it runs in, for one turn more than there may be reads.
    func streamArguments(for request: ModelRequest, system: URL) -> [String] {
        var arguments = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--model",
                         request.model.id ?? model, "--system-prompt-file", system.path, "--strict-mcp-config", "--disable-slash-commands",
                         "--no-session-persistence"]
        if let files = request.files, !files.files.isEmpty {
            arguments += ["--restricted", "--permission-mode", "dontAsk", "--tools", "Read", "--max-turns", String(files.maxReads + 2)]
        } else {
            arguments += ["--tools", ""]
        }
        if let effort = request.effort { arguments += ["--effort", effort] }
        return arguments
    }

    /// `variables(for:)`, and what keeps a run to what the request says: no `@path` in the prompt
    /// attaching a file, no instructions or memory of Claude Code's read, no other model in the
    /// asked one's place, an answer that breaks off not asked for whole a second way, a few tries
    /// while the service is busy, and every file read whole.
    static func streamVariables(for request: ModelRequest) -> [String: String] {
        var variables = variables(for: request)
        for name in ["ATTACHMENTS", "CLAUDE_MDS", "AUTO_MEMORY", "REFUSAL_FALLBACK", "MODEL_ACCESS_FALLBACK", "NONSTREAMING_FALLBACK"] {
            variables["CLAUDE_CODE_DISABLE_\(name)"] = "1"
        }
        variables["CLAUDE_CODE_MAX_RETRIES"] = "3"
        let sizes = request.files?.files.map { file in
            if case let .text(text) = file.content { ModelTokens.estimate(text) } else { 0 }
        }
        // Twice the estimate, for the line numbers it reads a file with; 25,000 is its own limit.
        if let largest = sizes?.max() { variables["CLAUDE_CODE_FILE_READ_MAX_OUTPUT_TOKENS"] = String(max(25_000, largest * 2)) }
        return variables
    }
}

/// A run's folder: `files`, where `claude` runs and may read, holding the request's files and no
/// others, and `system`, the system prompt, beside it. Only its owner may look in.
struct ClaudeCodeRunFolder {
    /// The longest a folder is left behind by a run that never removed it (the app quit), before the
    /// next run takes it away; longer than any run.
    static let longestKept: TimeInterval = 7_200

    /// What its Read tool reads as pictures or documents. A line of words there isn't one, and the
    /// service refuses the whole run for it: a file of these not given isn't there at all.
    static let unreadableAsText: Set = ["png", "jpg", "jpeg", "gif", "webp", "pdf", "ipynb"]

    let root: URL
    let files: URL
    let system: URL
    /// `files` as `claude` may name it: as made, and with every link followed.
    let names: [String]

    init(in runs: URL, system prompt: String, files snapshot: ModelFiles?) throws {
        let manager = FileManager.default
        Self.sweep(runs)
        root = runs.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let made = root.appending(path: "files", directoryHint: .isDirectory)
        try manager.createDirectory(at: made, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        // A sandbox compares paths with links followed (/var is one), which Foundation's own
        // resolving leaves as they were.
        let real = made.path.withCString { path in
            realpath(path, nil).map { resolved in
                defer { free(resolved) }
                return String(cString: resolved)
            }
        } ?? made.path
        files = URL(fileURLWithPath: real, isDirectory: true)
        names = [real, made.path.hasSuffix("/") ? String(made.path.dropLast()) : made.path]
        system = root.appending(path: "system.txt", directoryHint: .notDirectory)
        do {
            try write(system: prompt, snapshot)
        } catch {
            remove()
            throw error
        }
    }

    private func write(system prompt: String, _ snapshot: ModelFiles?) throws {
        try Data(prompt.utf8).write(to: system)
        for file in snapshot?.files ?? [] {
            guard let path = ModelFiles.normalized(file.path) else { continue }
            let url = files.appending(path: path, directoryHint: .notDirectory)
            // A file not given says why where it would be read, as the key's way answers.
            let text: String
            switch file.content {
            case let .text(words): text = words
            case let .refused(why):
                if Self.unreadableAsText.contains(url.pathExtension.lowercased()) { continue }
                text = why
            }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    static func sweep(_ runs: URL) {
        let manager = FileManager.default
        let kept = (try? manager.contentsOfDirectory(at: runs, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for folder in kept {
            guard let changed = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  -changed.timeIntervalSinceNow > longestKept else { continue }
            try? manager.removeItem(at: folder)
        }
    }
}

/// What a streamed run's lines have said so far: the answer, the reads, the usage, and how it went.
struct ClaudeCodeRun {
    let files: ModelFiles?
    /// The folder `claude` reads in, by the names it may give it.
    let folder: [String]

    private var answer = StreamedAnswer()
    /// The files asked for and not yet answered, by the call's id.
    private var calls: [String: String] = [:]
    private var stopReason: String?
    /// Whether the turn under way has called a tool, and whether it has written words and not ended.
    private var turnCalls = false
    private var isWriting = false
    /// The tokens of the turns that ended, and of the one under way.
    private var earlier = (input: 0, output: 0)
    private var turn = (input: 0, output: 0)
    /// What a rejected limit said.
    private var limit: (code: String?, resets: Date?)?
    /// The last of the API's errors it named.
    private var apiError: String?
    private var result: JSON?
    /// The run is to be stopped where it is. Left to itself, Claude Code goes on from an answer cut
    /// off, turn after turn, and has one that broke off (`broken`) written again from the start, so
    /// what was said would be said twice.
    private(set) var isOver = false
    private var broken: LanguageModelError?

    init(files: ModelFiles?, folder: [String]) {
        self.files = files
        self.folder = folder
    }

    /// What one line says happened. A line that isn't JSON, or is of a sort not known, says nothing.
    mutating func read(_ line: Data) -> [ModelEvent] {
        guard let entry = try? JSONDecoder().decode(JSON.self, from: line) else { return [] }
        // A sub-agent's lines aren't the answer's. No tool here starts one.
        if entry["parent_tool_use_id"]?.stringValue != nil { return [] }
        switch entry["type"]?.stringValue {
        case "stream_event":
            return entry["event"].map { stream($0) } ?? []
        case "assistant":
            if let error = entry["error"]?.stringValue { apiError = error }
            for block in entry["message"]?["content"]?.arrayValue ?? [] where block["type"]?.stringValue == "tool_use" {
                turnCalls = true
                if let id = block["id"]?.stringValue, block["name"]?.stringValue == "Read" {
                    calls[id] = asked(block["input"]?["file_path"]?.stringValue ?? "")
                }
            }
            return []
        case "user":
            return (entry["message"]?["content"]?.arrayValue ?? []).compactMap { block in
                guard block["type"]?.stringValue == "tool_result", let id = block["tool_use_id"]?.stringValue,
                      let path = calls.removeValue(forKey: id) else { return nil }
                answer.pause()
                isWriting = false
                return .read(path: path, outcome(of: path, failed: block["is_error"]?.boolValue == true))
            }
        case "system" where entry["subtype"]?.stringValue == "api_retry":
            let error = entry["error"]?.stringValue
            apiError = error ?? apiError
            let busy: LanguageModelError = switch (entry["error_status"]?.intValue, error) {
            case (429, _), (nil, "rate_limit"): .rateLimited
            case (529, _), (nil, "overloaded"): .overloaded
            case let (status?, _): .server(status: status, message: "")
            case (nil, "server_error"): .server(status: 500, message: "")
            default: .network(error ?? "")
            }
            if isWriting {
                breakOff(busy)
                return []
            }
            return [.waiting(busy, seconds: (entry["retry_delay_ms"]?.numberValue ?? 0) / 1_000)]
        case "rate_limit_event":
            let info = entry["rate_limit_info"] ?? entry
            if info["status"]?.stringValue == "rejected" {
                limit = (info["errorCode"]?.stringValue, info["resetsAt"]?.numberValue.map { Date(timeIntervalSince1970: $0) })
            }
            return []
        case "result":
            result = entry
            return []
        default:
            return []
        }
    }

    /// One of the service's own events, which Claude Code passes on as it has them.
    private mutating func stream(_ event: JSON) -> [ModelEvent] {
        switch event["type"]?.stringValue {
        case "message_start":
            if isWriting {
                breakOff(.network("The answer ended early"))
                return []
            }
            earlier = (earlier.input + turn.input, earlier.output + turn.output)
            let usage = event["message"]?["usage"]
            turn = (["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + (usage?[$1]?.intValue ?? 0) },
                    usage?["output_tokens"]?.intValue ?? 0)
            turnCalls = false
        case "content_block_start":
            let block = event["content_block"]
            switch block?["type"]?.stringValue {
            case "thinking", "redacted_thinking": return [.thinking]
            case "tool_use": turnCalls = true
            case "text": return said(block?["text"]?.stringValue)
            default: break
            }
        case "content_block_delta" where event["delta"]?["type"]?.stringValue == "text_delta":
            return said(event["delta"]?["text"]?.stringValue)
        case "message_delta":
            if let stop = event["delta"]?["stop_reason"]?.stringValue {
                stopReason = stop
                isWriting = false
                if [StopReason.maxTokens, .contextWindow].contains(StopReason(rawValue: stop)), !turnCalls { isOver = true }
            }
            if let output = event["usage"]?["output_tokens"]?.intValue { turn.output = output }
            return [.usage(input: earlier.input + turn.input, output: earlier.output + turn.output)]
        default:
            break
        }
        return []
    }

    private mutating func said(_ delta: String?) -> [ModelEvent] {
        guard let words = answer.add(delta ?? "") else { return [] }
        isWriting = true
        return [.text(words)]
    }

    private mutating func breakOff(_ error: LanguageModelError) {
        broken = error
        isOver = true
    }

    /// The path a read asked for, as the files name it.
    private func asked(_ path: String) -> String {
        for root in folder where path.hasPrefix(root + "/") { return String(path.dropFirst(root.count + 1)) }
        return path
    }

    /// What came of reading `path`, judged by the files the request holds.
    private func outcome(of path: String, failed: Bool) -> ModelRead {
        switch files?.file(path)?.content {
        case nil: .missing
        case let .refused(why)?: .refused(why)
        case .text?: failed ? .refused("Claude Code couldn’t read it") : .sent
        }
    }

    /// The run over, `outcome` being how the program ended: what's still to be said, and the answer,
    /// or why there is none.
    mutating func end(_ outcome: Result<ProgramOutput, ProgramFailure>) throws(LanguageModelError)
        -> ([ModelEvent], ModelResponse) {
        var last: [ModelEvent] = []
        var tokens = (input: earlier.input + turn.input, output: earlier.output + turn.output)
        if let usage = result?["usage"] {
            let total = (input: ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
                            .reduce(0) { $0 + (usage[$1]?.intValue ?? 0) },
                         output: usage["output_tokens"]?.intValue ?? 0)
            if total.input + total.output > 0, total != tokens {
                tokens = total
                last.append(.usage(input: total.input, output: total.output))
            }
        }
        func response(_ stop: StopReason) -> ([ModelEvent], ModelResponse) {
            (last, ModelResponse(text: answer.text, stopReason: stop, inputTokens: tokens.input, outputTokens: tokens.output))
        }
        if let broken { throw broken }
        if isOver, let stopReason { return response(StopReason(rawValue: stopReason)) }
        if stopReason == StopReason.refusal.rawValue { return response(.refusal) }
        if let result {
            let words = result["result"]?.stringValue ?? result["errors"]?.arrayValue?.first?.stringValue ?? ""
            if result["is_error"]?.boolValue != true, result["subtype"]?.stringValue?.hasPrefix("error") != true {
                // An answer whose words never came piece by piece is said whole.
                if answer.text.isEmpty { last += said(words) }
                let stop = stopReason.flatMap { $0 == "tool_use" ? nil : $0 } ?? result["stop_reason"]?.stringValue
                return response(StopReason(rawValue: stop ?? StopReason.endTurn.rawValue))
            }
            if words.contains("output token maximum") { return response(.maxTokens) }
            let lowered = words.lowercased()
            if ["can’t help with this", "can't help with this", "safeguards flagged"].contains(where: lowered.contains) {
                return response(.refusal)
            }
            throw failure(result, words: words)
        }
        switch outcome {
        case .failure(.cancelled): throw .cancelled
        case .failure(.timedOut): throw .timedOut
        case let .failure(.notStarted(why)): throw .claudeCode("Claude Code couldn’t start: \(why)")
        case let .success(output):
            let errors = String(decoding: output.stderr, as: UTF8.self)
            // An older one refuses what confines a run, and is never run without it.
            if errors.contains("unknown option") { throw .claudeCode("Update Claude Code") }
            let said = errors.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .last { !$0.isEmpty && !$0.hasPrefix("[claude-code:") }
            throw ClaudeCodeModel.error(status: nil, message: said ?? "Claude Code exited with status \(output.status)")
        }
    }

    /// Why a run whose result is an error failed: by what its lines named, else as `respond`'s.
    private func failure(_ result: JSON, words: String) -> LanguageModelError {
        if result["terminal_reason"]?.stringValue == "prompt_too_long" { return .tooLong }
        if result["subtype"]?.stringValue == "error_max_turns" { return .claudeCode("It asked for too many files") }
        if let limit {
            if limit.code == "credits_required" { return .outOfCredit }
            return .usageLimit(message: words, resets: limit.resets ?? LanguageModelError.resets(in: words))
        }
        switch apiError {
        case "billing_error": return .outOfCredit
        case "model_not_found": return .modelUnavailable(words)
        case "authentication_failed": return .notSignedIn
        default: return ClaudeCodeModel.error(status: result["api_error_status"]?.intValue, message: words)
        }
    }
}
