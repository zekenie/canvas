import CanvasRPC
import Foundation
import LanguageModels
import TestKit

/// Answers asked for as they are written: the API key's over a stub that sends its events in
/// pieces, Claude Code's over a script that writes its lines, and the scripted model's. Nothing
/// here reaches the network or the person's own Claude Code.
private let guide = ModelFiles([ModelFiles.File("examples.md", text: "One good example."),
                                ModelFiles.File("reference/style.md", text: "Short lines."),
                                ModelFiles.File("run.sh", refused: "Scripts don’t run here")])

private func asking(_ files: ModelFiles? = nil, maxTokens: Int = 1_024) -> ModelRequest {
    ModelRequest(messages: [.user("Write it")], maxTokens: maxTokens, files: files)
}

@MainActor let modelFilesTests = Suite("A request's files", [
    test("a path names a file among them however it is written, and nothing outside them") {
        expectEqual(ModelFiles.normalized(" ./reference//style.md "), "reference/style.md")
        expectEqual(ModelFiles.normalized("a/./b"), "a/b")
        for outside in ["", ".", "/etc/passwd", "../secret", "a/../../b", ".claude/settings.json", "a/.env"] {
            expectEqual(ModelFiles.normalized(outside), nil, outside)
        }
    },
    test("the tokens of a text are about its bytes over three, and none of none") {
        expectEqual(ModelTokens.estimate(""), 0)
        expectEqual(ModelTokens.estimate("abc"), 1)
        expectEqual(ModelTokens.estimate("abcd"), 2)
        expectEqual(ModelTokens.estimate("日本"), 2)
    },
])

@MainActor let apiStreamTests = Suite("Streaming with an API key", [
    test("says the words as they come, wherever the bytes are cut, and the tokens; the answer is the words joined") {
        let turn = sse([messageStart(input: 7, cacheRead: 3)] + thinkingBlock(0, "Hm", signature: "sig")
                       + textBlock(1, ["One\u{2028}two, ", "three — ", "naïve"]) + messageEnd("end_turn", output: 9))
        try withStreamingModel(answering: [.events(turn, piece: 5)]) { model, waits in
            let (result, events) = try streamed(model, ModelRequest(system: "Be brief.", messages: [.user("Hi")], effort: "high"))
            expectEqual(try result.get(), ModelResponse(text: "One\u{2028}two, three — naïve", inputTokens: 10, outputTokens: 9))
            expectEqual(events, [.thinking, .text("One\u{2028}two, "), .text("three — "), .text("naïve"), .usage(input: 10, output: 9)])
            expectEqual(waits.all, [])
            let received = try require(StubProtocol.received.first)
            expectEqual(StubProtocol.received.count, 1)
            expectEqual(received.request.value(forHTTPHeaderField: "x-api-key"), testKey)
            expectEqual(received.request.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")
            expectEqual(received.request.timeoutInterval, 120)
            expectEqual(requestJSON(received), ["model": "claude-haiku-5-5", "max_tokens": 1024, "stream": true, "system": "Be brief.",
                                                "output_config": ["effort": "high"], "messages": [["role": "user", "content": "Hi"]]])
        }
    },
    test("a model that only thinks when asked is asked to") {
        try withStreamingModel(answering: [.events(answerTurn("OK"))]) { model, _ in
            _ = try streamed(model, ModelRequest(messages: [.user("Hi")], model: .named("claude-sonnet-4-6"))).result.get()
            expectEqual(requestJSON(try require(StubProtocol.received.first))["thinking"], ["type": "adaptive"])
        }
    },
    test("streamed, no other model answers for the one named: no fallback is asked for, even of a model the service falls back from") {
        try withStreamingModel(answering: [.events(answerTurn("OK"))]) { model, _ in
            _ = try streamed(model, ModelRequest(messages: [.user("Hi")], model: .named("claude-sonnet-5-5"))).result.get()
            let received = try require(StubProtocol.received.first)
            expectEqual(requestJSON(received)["fallbacks"], nil)
            expectEqual(received.request.value(forHTTPHeaderField: "anthropic-beta"), nil)
        }
    },
    test("a file it asks for is sent back after what it wrote, its thinking's signature with it, and it goes on") {
        let first = sse([messageStart(input: 100)] + thinkingBlock(0, "Which?", signature: "sig-1") + textBlock(1, ["Let me look."])
                        + toolBlock(2, id: "toolu_1", [#"{"path":"exam"#, #"ples.md"}"#]) + messageEnd("tool_use", output: 20))
        try withStreamingModel(answering: [.events(first), .events(answerTurn("Done.", input: 150, output: 8))]) { model, _ in
            let (result, events) = try streamed(model, asking(guide))
            expectEqual(try result.get(), ModelResponse(text: "Let me look.\n\nDone.", inputTokens: 250, outputTokens: 28))
            expectEqual(events, [.thinking, .text("Let me look."), .usage(input: 100, output: 20), .read(path: "examples.md", .sent),
                                 .text("\n\nDone."), .usage(input: 250, output: 28)])
            let requests = StubProtocol.received.map(requestJSON)
            expectEqual(requests.count, 2)
            expectEqual(requests[0]["tools"], [["name": "read_file", "description": "Read a file, by its path.",
                                                "input_schema": ["type": "object", "properties": ["path": ["type": "string"]], "required": ["path"]]]])
            expectEqual(requests[1]["messages"], [
                ["role": "user", "content": "Write it"],
                ["role": "assistant", "content": [["type": "thinking", "thinking": "Which?", "signature": "sig-1"],
                                                  ["type": "text", "text": "Let me look."],
                                                  ["type": "tool_use", "id": "toolu_1", "name": "read_file", "input": ["path": "examples.md"]]]],
                ["role": "user", "content": [["type": "tool_result", "tool_use_id": "toolu_1", "content": "One good example."]]],
            ])
        }
    },
    test("a turn before goes with what was read for it, as the tool's calls and results between it and its answer; with no file to read now, none may be asked for") {
        let said = ModelMessage.user("Write it", reading: [.init("examples.md", text: "One"), .init("run.sh", refused: "Scripts don’t run here")])
        for files in [ModelFiles([.init("examples.md", text: "One")]), nil] {
            try withStreamingModel(answering: [.events(answerTurn("OK"))]) { model, _ in
                _ = try streamed(model, ModelRequest(messages: [said, .assistant("Done"), .user("Again")], files: files)).result.get()
                let request = requestJSON(try require(StubProtocol.received.first))
                expectEqual(request["messages"], [
                    ["role": "user", "content": "Write it"],
                    ["role": "assistant", "content": [["type": "tool_use", "id": "read_1", "name": "read_file", "input": ["path": "examples.md"]],
                                                      ["type": "tool_use", "id": "read_2", "name": "read_file", "input": ["path": "run.sh"]]]],
                    ["role": "user", "content": [["type": "tool_result", "tool_use_id": "read_1", "content": "One"],
                                                 ["type": "tool_result", "tool_use_id": "read_2", "content": "Scripts don’t run here", "is_error": true]]],
                    ["role": "assistant", "content": "Done"],
                    ["role": "user", "content": "Again"],
                ])
                expectEqual(request["tools"]?.arrayValue?.count, 1, "named, as the turns before use it")
                expectEqual(request["tool_choice"], files == nil ? ["type": "none"] : nil)
            }
        }
    },
    test("a file refused, one that isn't there and one past the most each say so, and after the last it may not ask again") {
        var files = guide
        files.maxReads = 2
        let first = sse([messageStart(input: 1)] + toolBlock(0, id: "a", [#"{"path":"run.sh"}"#]) + toolBlock(1, id: "b", [#"{"path":"/etc/passwd"}"#])
                        + toolBlock(2, id: "c", [#"{"path":"examples.md"}"#]) + toolBlock(3, id: "d", name: "shell", [#"{}"#])
                        + messageEnd("tool_use", output: 1))
        try withStreamingModel(answering: [.events(first), .events(answerTurn("Fine."))]) { model, _ in
            let (result, events) = try streamed(model, asking(files))
            expectEqual(try result.get().text, "Fine.")
            expectEqual(events.filter { if case .read = $0 { true } else { false } },
                        [.read(path: "run.sh", .refused("Scripts don’t run here")), .read(path: "/etc/passwd", .missing),
                         .read(path: "examples.md", .overLimit)])
            let second = requestJSON(try require(StubProtocol.received.last))
            expectEqual(second["tool_choice"], ["type": "none"])
            expectEqual(second["messages"]?.arrayValue?.last?["content"], [
                ["type": "tool_result", "tool_use_id": "a", "content": "Scripts don’t run here", "is_error": true],
                ["type": "tool_result", "tool_use_id": "b", "content": "No file at /etc/passwd.", "is_error": true],
                ["type": "tool_result", "tool_use_id": "c", "content": "No more files can be read.", "is_error": true],
                ["type": "tool_result", "tool_use_id": "d", "content": "No such tool.", "is_error": true],
            ])
        }
    },
    test("a block of nothing but space before it asks for a file isn't sent back, as the service would refuse it") {
        let first = sse([messageStart(input: 1)] + textBlock(0, ["\n\n"]) + toolBlock(1, id: "a", [#"{"path":"examples.md"}"#])
                        + messageEnd("tool_use", output: 1))
        try withStreamingModel(answering: [.events(first), .events(answerTurn("Read."))]) { model, _ in
            _ = try streamed(model, asking(guide)).result.get()
            let sent = requestJSON(try require(StubProtocol.received.last))["messages"]?.arrayValue?[1]["content"]
            expectEqual(sent, [["type": "tool_use", "id": "a", "name": "read_file", "input": ["path": "examples.md"]]])
        }
    },
    test("an answer cut off in the middle of asking for a file is cut off, and nothing is read") {
        let turn = sse([messageStart(input: 1)] + textBlock(0, ["Some"]) + toolBlock(1, id: "a", [#"{"pa"#]) + messageEnd("max_tokens", output: 4))
        try withStreamingModel(answering: [.events(turn)]) { model, _ in
            let (result, events) = try streamed(model, asking(guide))
            expectEqual(try result.get().stopReason, .maxTokens)
            expectEqual(StubProtocol.received.count, 1)
            expectEqual(events, [.text("Some"), .usage(input: 1, output: 4)])
        }
    },
    test("respond reads the files too, the same way") {
        let first = sse([messageStart(input: 1)] + toolBlock(0, id: "a", [#"{"path":"examples.md"}"#]) + messageEnd("tool_use", output: 1))
        try withStreamingModel(answering: [.events(first), .events(answerTurn("Read."))]) { model, _ in
            expectEqual(try outcome(of: model, asking(guide)).map(\.text), .success("Read."))
            expectEqual(StubProtocol.received.count, 2)
        }
    },
    test("a busy service is asked again by itself, after the time it says or a few seconds, and says it is waiting") {
        let busy = errorBody("overloaded_error", "Overloaded")
        let limited = errorBody("rate_limit_error", "Too many requests")
        try withStreamingModel(answering: [.events(busy, status: 529), .events(limited, status: 429, headers: ["retry-after": "7"]),
                                           .events(answerTurn("OK"))]) { model, waits in
            let (result, events) = try streamed(model)
            expectEqual(try result.get().text, "OK")
            expectEqual(Array(events.prefix(2)), [.waiting(.overloaded, seconds: 2), .waiting(.rateLimited, seconds: 7)])
            expectEqual(waits.all, [.seconds(2), .seconds(7)])
            expectEqual(StubProtocol.received.count, 3)
        }
        try withStreamingModel(answering: [.events(busy, status: 529)]) { model, waits in
            expectEqual(try streamed(model).result, .failure(.overloaded), "three more tries, then it is the failure")
            expectEqual(waits.all, [.seconds(2), .seconds(6), .seconds(18)])
            expectEqual(StubProtocol.received.count, 4)
        }
    },
    test("nothing else is asked again: a long wait, a service that says not to, a failure of another sort") {
        let limited = errorBody("rate_limit_error", "Too many requests")
        let cases: [(StubProtocol.Answer, LanguageModelError)] = [
            (.events(limited, status: 429, headers: ["retry-after": "3600"]), .rateLimited),
            (.events(limited, status: 429, headers: ["x-should-retry": "false"]), .rateLimited),
            (.events(errorBody("authentication_error", "invalid x-api-key"), status: 401), .unauthorized),
            (.failure(.notConnectedToInternet), .network(URLError(.notConnectedToInternet).localizedDescription)),
        ]
        for (answer, expected) in cases {
            try withStreamingModel(answering: [answer]) { model, waits in
                let result = try streamed(model).result
                if case .network = expected {
                    guard case .failure(.network) = result else { return expect(false, "\(result)") }
                } else {
                    expectEqual(result, .failure(expected))
                }
                expectEqual(waits.all, [])
                expectEqual(StubProtocol.received.count, 1)
            }
        }
    },
    test("an error sent after the answer began is that error; asked again only while nothing was written") {
        let error: JSON = ["type": "error", "error": ["type": "overloaded_error", "message": "Overloaded"]]
        let early = sse([messageStart(input: 1), error])
        try withStreamingModel(answering: [.events(early), .events(answerTurn("OK"))]) { model, waits in
            expectEqual(try streamed(model).result.map(\.text), .success("OK"))
            expectEqual(waits.all.count, 1)
        }
        let late = sse([messageStart(input: 1)] + textBlock(0, ["Half"]) + [error])
        try withStreamingModel(answering: [.events(late)]) { model, waits in
            let (result, events) = try streamed(model)
            expectEqual(result, .failure(.overloaded))
            expectEqual(events, [.text("Half")])
            expectEqual(waits.all, [])
        }
        let keyed = sse([messageStart(input: 1), ["type": "error", "error": ["type": "invalid_request_error", "message": .string("Bad \(testKey)")]]])
        try withStreamingModel(answering: [.events(keyed)]) { model, _ in
            expectEqual(try streamed(model).result, .failure(.server(status: 400, message: "Bad …")))
        }
    },
    test("an answer that stops with no end is the network's failure") {
        try withStreamingModel(answering: [.events(sse([messageStart(input: 1)] + textBlock(0, ["Half"])))]) { model, _ in
            expectEqual(try streamed(model).result, .failure(.network("The answer ended early")))
        }
    },
    test("cancelling the task stops an answer on its way, keeping what was said") {
        let begun = sse([messageStart(input: 1)] + textBlock(0, ["Half"]))
        try withStreamingModel(answering: [.events(begun, hangs: true)]) { model, _ in
            let heard = HeardEvents()
            var result: Result<ModelResponse, LanguageModelError>?
            let task = Task {
                do throws(LanguageModelError) { result = .success(try await model.stream(asking()) { heard.hear($0) }) } catch { result = .failure(error) }
            }
            spinRunLoop(until: { !heard.events.isEmpty })
            expectEqual(heard.events, [.text("Half")])
            expectEqual(result, nil)
            task.cancel()
            spinRunLoop(until: { result != nil })
            expectEqual(result, .failure(.cancelled))
        }
    },
    test("with no key it is not signed in, and sends nothing") {
        try withTemporaryStore { keys in
            let model = AnthropicModel(keys: keys, session: StubProtocol.session(answering: .hang))
            expectEqual(try streamed(model).result, .failure(.noKey))
            expectEqual(try awaitResult { await model.signInMethod() }, nil)
            try keys.write(testKey)
            expectEqual(try awaitResult { await model.signInMethod() }, .apiKey)
            expect(StubProtocol.received.isEmpty)
        }
    },
])

@MainActor let catalogTests = Suite("The model catalog", [
    test("the app's own holds the current model of each family, each with its efforts and limits") {
        expectEqual(ModelCatalog.shipped.models.map(\.id), ["claude-fable-5-2", "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5"])
        expectEqual(ModelCatalog.shipped["claude-opus-5-6"]?.defaultEffort, "medium")
        expectEqual(ModelCatalog.shipped["claude-opus-5-6"]?.efforts, ["low", "medium", "high", "xhigh", "max"])
        expectEqual(ModelCatalog.shipped["claude-opus-5-6"]?.maxInputTokens, 1_000_000)
        expectEqual(ModelCatalog([ModelInfo(id: "claude-haiku-4-5-20251001", name: "H")], isComplete: true)["claude-haiku-4-5"]?.name, "H",
                    "the service lists some by their dated ids")
        expect(ModelCatalog.shipped["claude-opus-5"] == nil && ModelCatalog.shipped["claude"] == nil)
        expect(!ModelCatalog.shipped.isComplete && ModelCatalog.shipped["claude-fable-1"] == nil)
    },
    test("with a key, the service's list: its names, limits and efforts, the retired left out and the deprecated marked") {
        let effort: (Bool) -> JSON = { supported in ["supported": .bool(supported)] }
        let listed: JSON = ["data": [
            ["type": "model", "id": "claude-opus-6", "display_name": "Claude Opus 6", "max_input_tokens": 2_000_000, "max_tokens": 200_000,
             "capabilities": ["effort": ["supported": true, "low": effort(true), "medium": effort(true), "high": effort(true), "max": effort(false)]]],
            ["type": "model", "id": "claude-haiku-4-5", "display_name": "Claude Haiku 4.5", "max_input_tokens": 200_000, "max_tokens": 64_000,
             "capabilities": ["effort": ["supported": false]], "lifecycle": "deprecated"],
            ["type": "model", "id": "claude-old", "lifecycle": ["state": "retired"]],
            ["type": "model", "id": "claude-sonnet-5-6"],
        ]]
        try withTemporaryStore { keys in
            try keys.write(testKey)
            let model = AnthropicModel(keys: keys, session: StubProtocol.session(answering: .http(status: 200, body: line(listed))))
            let catalog = try awaitResult { await model.catalog() }
            expectEqual(catalog, ModelCatalog([
                ModelInfo(id: "claude-opus-6", name: "Claude Opus 6", efforts: ["low", "medium", "high"], defaultEffort: "high",
                          maxInputTokens: 2_000_000, maxOutputTokens: 200_000),
                ModelInfo(id: "claude-haiku-4-5", name: "Claude Haiku 4.5", efforts: [], defaultEffort: nil, maxInputTokens: 200_000,
                          maxOutputTokens: 64_000, isDeprecated: true),
                ModelInfo(id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6"),
            ], isComplete: true))
            let request = try require(StubProtocol.received.first).request
            expectEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/models?limit=1000")
            expectEqual(request.httpMethod, "GET")
            expectEqual(request.value(forHTTPHeaderField: "x-api-key"), testKey)
        }
    },
    test("with no key, or an answer that is no list, the app's own") {
        try withTemporaryStore { keys in
            let model = AnthropicModel(keys: keys, session: StubProtocol.session(answering: .http(status: 500, body: "no")))
            expectEqual(try awaitResult { await model.catalog() }, .shipped)
            expect(StubProtocol.received.isEmpty)
            try keys.write(testKey)
            expectEqual(try awaitResult { await model.catalog() }, .shipped)
            expectEqual(StubProtocol.received.count, 1)
        }
    },
    test("through Claude Code, the app's own, and nothing runs") {
        try withTemporaryAccount { account, claude in
            let model = SignedInModel(account: account)
            expectEqual(try awaitResult { await model.catalog() }, .shipped)
            expectEqual(try awaitResult { await model.signInMethod() }, .claudeCode)
            expect(!claude.ran(.print) && !claude.ran(.authStatus))
        }
    },
])

@MainActor let claudeCodeStreamTests = Suite("Streaming through Claude Code", [
    test("runs claude to print each event, the system prompt in a file, with no tool, in a folder of its own that is removed after") {
        try withTemporaryAccount { _, claude in
            try claude.stream(streamLines([messageStart(input: 5)] + thinkingBlock(0, "Hm", signature: "s") + textBlock(1, ["He", "llo"])
                                          + messageEnd("end_turn", output: 2)) + [resultLine("Hello", input: 5, output: 2)])
            let request = ModelRequest(system: "Be brief.", messages: [.user("Hi")], maxTokens: 500, model: .named("claude-haiku-5-5"), effort: "low")
            let (result, events) = try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode), request)
            expectEqual(try result.get(), ModelResponse(text: "Hello", inputTokens: 5, outputTokens: 2))
            expectEqual(events, [.thinking, .text("He"), .text("llo"), .usage(input: 5, output: 2)])
            let arguments = try require(claude.arguments(.print))
            let system = arguments[try require(arguments.firstIndex(of: "--system-prompt-file")) + 1]
            expectEqual(arguments, ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--model",
                                    "claude-haiku-5-5", "--system-prompt-file", system, "--strict-mcp-config", "--disable-slash-commands",
                                    "--no-session-persistence", "--tools", "", "--effort", "low"])
            expect(!arguments.contains("Be brief."), "the prompt isn't on the command line")
            expectEqual(claude.system, "Be brief.")
            expectEqual(claude.input(.print), "Hi")
            expectEqual(claude.seenFiles, [:])
            let folder = try require(claude.workingDirectory)
            expect(folder.contains("/runs/") && folder.hasSuffix("/files"), folder)
            expectEqual(claude.modes, ["700", "700", "644"], "only its owner may look in")
            expectEqual(try FileManager.default.contentsOfDirectory(atPath: claude.runsDirectory.path), [])
            let environment = claude.environment(.print)
            expectEqual(environment["CLAUDE_CODE_MAX_OUTPUT_TOKENS"], "500")
            expectEqual(environment["CLAUDE_CODE_EFFORT_LEVEL"], "low")
            for name in ["ATTACHMENTS", "CLAUDE_MDS", "AUTO_MEMORY", "REFUSAL_FALLBACK", "MODEL_ACCESS_FALLBACK", "NONSTREAMING_FALLBACK"] {
                expectEqual(environment["CLAUDE_CODE_DISABLE_\(name)"], "1", name)
            }
            expectEqual(environment["CLAUDE_CODE_MAX_RETRIES"], "3")
            expectEqual(environment["CLAUDE_CODE_FILE_READ_MAX_OUTPUT_TOKENS"], nil)
            expect(environment.keys.allSatisfy { !$0.hasPrefix("ANTHROPIC_") })
        }
    },
    test("with files, only they are in its folder and only its Read tool may read them; each read is said") {
        try withTemporaryAccount { _, claude in
            var files = guide
            files.maxReads = 5
            try claude.stream(streamLines([messageStart(input: 10)] + textBlock(0, ["Looking."]) + toolBlock(1, id: "t1", name: "Read", [#"{}"#]))
                              + [readCall("t1", "RUNDIR/reference/style.md")]
                              + streamLines(messageEnd("tool_use", output: 3))
                              + [readResult("t1", "1\tShort lines."), readCall("t2", "RUNDIR/run.sh"), readResult("t2", "1\tScripts don’t run here"),
                                 readCall("t3", "/etc/passwd"), readResult("t3", "Permission denied", isError: true)]
                              + streamLines([messageStart(input: 30)] + textBlock(0, ["Done."]) + messageEnd("end_turn", output: 4))
                              + [resultLine("Done.", input: 40, output: 7)])
            let (result, events) = try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode), asking(files))
            expectEqual(try result.get(), ModelResponse(text: "Looking.\n\nDone.", inputTokens: 40, outputTokens: 7))
            expectEqual(events, [.text("Looking."), .usage(input: 10, output: 3), .read(path: "reference/style.md", .sent),
                                 .read(path: "run.sh", .refused("Scripts don’t run here")), .read(path: "/etc/passwd", .missing),
                                 .text("\n\nDone."), .usage(input: 40, output: 7)])
            let arguments = try require(claude.arguments(.print))
            expectEqual(Array(arguments.suffix(7)), ["--restricted", "--permission-mode", "dontAsk", "--tools", "Read", "--max-turns", "7"])
            expectEqual(claude.seenFiles, ["examples.md": "One good example.", "reference/style.md": "Short lines.",
                                           "run.sh": "Scripts don’t run here"])
            expectEqual(claude.environment(.print)["CLAUDE_CODE_FILE_READ_MAX_OUTPUT_TOKENS"], "25000")
            expectEqual(try FileManager.default.contentsOfDirectory(atPath: claude.runsDirectory.path), [])
        }
    },
    test("an answer whose words never came piece by piece is said whole") {
        try withTemporaryAccount { _, claude in
            try claude.stream([resultLine("All at once", input: 3, output: 2)])
            let (result, events) = try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode))
            expectEqual(try result.get().text, "All at once")
            expectEqual(events, [.usage(input: 3, output: 2), .text("All at once")])
        }
    },
    test("a busy service it tries again by itself is said") {
        try withTemporaryAccount { _, claude in
            try claude.stream([line(["type": "system", "subtype": "api_retry", "attempt": 1, "retry_delay_ms": 1500, "error_status": 529,
                                     "error": "overloaded"]), resultLine("OK")])
            expectEqual(try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode)).events.first, .waiting(.overloaded, seconds: 1.5))
        }
    },
    test("an answer past its limit is cut off, and claude is stopped before it goes on from there") {
        try withTemporaryAccount { _, claude in
            try claude.stream(streamLines([messageStart(input: 1)] + textBlock(0, ["Too long"]) + messageEnd("max_tokens", output: 8)), thenHang: true)
            defer { claude.endAll(.print) }
            let (result, _) = try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode))
            expectEqual(try result.get(), ModelResponse(text: "Too long", stopReason: .maxTokens, inputTokens: 1, outputTokens: 8))
            expect(runsFor({ !claude.isRunning(.print) }), "claude was stopped")
        }
    },
    test("an answer that fills the model's window is cut off there too") {
        try withTemporaryAccount { _, claude in
            try claude.stream(streamLines([messageStart(input: 1)] + textBlock(0, ["Half"]) + messageEnd("model_context_window_exceeded", output: 8)),
                              thenHang: true)
            defer { claude.endAll(.print) }
            let (result, _) = try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode, idleTimeout: 3))
            expectEqual(try result.get(), ModelResponse(text: "Half", stopReason: .contextWindow, inputTokens: 1, outputTokens: 8))
        }
    },
    test("an answer that breaks off once it has words isn't written again from the start: it is the failure") {
        let half = streamLines([messageStart(input: 1)] + textBlock(0, ["Half"]))
        let again = streamLines([messageStart(input: 1)] + textBlock(0, ["Half and half"]) + messageEnd("end_turn", output: 3)) + [resultLine("Half and half")]
        let retry = line(["type": "system", "subtype": "api_retry", "attempt": 1, "retry_delay_ms": 500, "error_status": 529, "error": "overloaded"])
        for (lines, expected) in [(half + [retry] + again, LanguageModelError.overloaded), (half + again, .network("The answer ended early"))] {
            try withTemporaryAccount { _, claude in
                try claude.stream(lines)
                let (result, events) = try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode))
                expectEqual(result, .failure(expected))
                expectEqual(events, [.text("Half")])
            }
        }
    },
    test("a picture or a document not given isn't there to read, as words in its place would be read as one") {
        try withTemporaryAccount { _, claude in
            try claude.stream([readCall("t1", "RUNDIR/logo.PNG"), readResult("t1", "File does not exist.", isError: true), resultLine("OK")])
            let files = ModelFiles([ModelFiles.File("logo.PNG", refused: "Pictures aren’t sent"), ModelFiles.File("a.md", text: "A"),
                                    ModelFiles.File(".claude/settings.json", text: "{}")])
            let (_, events) = try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode), asking(files))
            expectEqual(events.first, .read(path: "logo.PNG", .refused("Pictures aren’t sent")))
            expectEqual(claude.seenFiles, ["a.md": "A"], "nor anything it could take for settings")
        }
    },
    test("a run whose files can't be written leaves no folder behind") {
        try withTemporaryAccount { _, claude in
            let files = ModelFiles([ModelFiles.File(String(repeating: "a", count: 300), text: "A")])
            guard case .failure(.claudeCode) = try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode), asking(files)).result else {
                return expect(false, "it ran")
            }
            expect(!claude.ran(.print))
            expectEqual(try FileManager.default.contentsOfDirectory(atPath: claude.runsDirectory.path), [])
        }
    },
    test("why a run failed, by what its lines name") {
        let rejected: (String?) -> String = { code in
            var info: [String: JSON] = ["status": "rejected", "resetsAt": 1_792_771_200]
            if let code { info["errorCode"] = .string(code) }
            return line(["type": "rate_limit_event", "rate_limit_info": .object(info)])
        }
        let reset = Date(timeIntervalSince1970: 1_792_771_200)
        let session = "You've hit your session limit · resets 4pm"
        let cases: [([String], Result<StopReason, LanguageModelError>)] = [
            ([rejected(nil), resultLine(session, isError: true, status: 429)], .failure(.usageLimit(message: session, resets: reset))),
            ([rejected("credits_required"), resultLine("No", isError: true, status: 429)], .failure(.outOfCredit)),
            ([line(["type": "rate_limit_event", "rate_limit_info": ["status": "allowed", "resetsAt": 1]]),
              resultLine("Too many requests", isError: true, status: 429)], .failure(.rateLimited)),
            ([resultLine("Prompt is too long", isError: true, terminalReason: "prompt_too_long")], .failure(.tooLong)),
            ([resultLine("", subtype: "error_max_turns", isError: true)], .failure(.claudeCode("It asked for too many files"))),
            ([line(["type": "assistant", "error": "model_not_found", "message": ["content": []]]),
              resultLine("There's an issue with the selected model", isError: true, status: 404)],
             .failure(.modelUnavailable("There's an issue with the selected model"))),
            ([resultLine("API Error: the response exceeded the 500 output token maximum.", isError: true)], .success(.maxTokens)),
            ([resultLine("I can’t help with this request.", isError: true)], .success(.refusal)),
            (streamLines([messageStart(input: 1)] + messageEnd("refusal", output: 1)) + [resultLine("", isError: false, stop: "refusal")],
             .success(.refusal)),
        ]
        for (lines, expected) in cases {
            try withTemporaryAccount { _, claude in
                try claude.stream(lines)
                expectEqual(try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode)).result.map(\.stopReason), expected, lines.last!)
            }
        }
    },
    test("signed out is remembered, and nothing runs while it is") {
        try withTemporaryAccount { _, claude in
            try claude.stream([resultLine("Not logged in · Please run /login", isError: true)], status: 1)
            let model = ClaudeCodeModel(claudeCode: claude.claudeCode)
            expectEqual(try streamed(model).result, .failure(.notSignedIn))
            expectEqual(try streamed(model).result, .failure(.notSignedIn))
            expectEqual(try awaitResult { await model.signInMethod() }, nil)
            expectEqual(claude.started(.print), 1)
        }
    },
    test("a claude too old to shut a run in is never run without that; it says to update") {
        try withTemporaryAccount { _, claude in
            try claude.stream([], stderr: "error: unknown option '--restricted'\n(Did you mean --resume?)\n", status: 1)
            expectEqual(try streamed(ClaudeCodeModel(claudeCode: claude.claudeCode), asking(guide)).result,
                        .failure(.claudeCode("Update Claude Code")))
            expectEqual(claude.started(.print), 1)
        }
    },
    test("cancelling the task stops claude, keeping what was said, and its folder goes") {
        try withTemporaryAccount { _, claude in
            try claude.stream(streamLines([messageStart(input: 1)] + textBlock(0, ["Half"])), thenHang: true)
            defer { claude.endAll(.print) }
            let model = ClaudeCodeModel(claudeCode: claude.claudeCode)
            let heard = HeardEvents()
            var result: Result<ModelResponse, LanguageModelError>?
            let task = Task {
                do throws(LanguageModelError) { result = .success(try await model.stream(asking()) { heard.hear($0) }) } catch { result = .failure(error) }
            }
            expect(runsFor({ !heard.events.isEmpty }), "its words came while it ran")
            expectEqual(heard.events, [.text("Half")])
            expectEqual(result, nil)
            task.cancel()
            expect(runsFor({ result != nil }))
            expectEqual(result, .failure(.cancelled))
            expect(runsFor({ !claude.isRunning(.print) }), "claude was stopped")
            expectEqual(try FileManager.default.contentsOfDirectory(atPath: claude.runsDirectory.path), [])
        }
    },
    test("a run that writes nothing for too long is stopped, and has timed out") {
        try withTemporaryAccount { _, claude in
            try claude.stream(streamLines([messageStart(input: 1)]), thenHang: true)
            defer { claude.endAll(.print) }
            let model = ClaudeCodeModel(claudeCode: claude.claudeCode, idleTimeout: 1)
            expectEqual(try streamed(model).result, .failure(.timedOut))
            expect(runsFor({ !claude.isRunning(.print) }), "claude was stopped")
        }
    },
    test("with no claude to run, it isn't signed in") {
        try withTemporaryAccount { _, claude in
            let missing = ClaudeCode(executable: URL(fileURLWithPath: "/nonexistent/claude"), configDirectory: claude.configDirectory)
            let model = ClaudeCodeModel(claudeCode: missing)
            expectEqual(try streamed(model).result, .failure(.notSignedIn))
            expectEqual(try awaitResult { await model.signInMethod() }, nil)
        }
    },
])

@MainActor let scriptedStreamTests = Suite("The scripted model's streams", [
    test("plays a script's events, its reads answered from the request's files") {
        let model = ScriptedLanguageModel()
        model.queue(script: [.thinking, .text("Looking."), .read("examples.md"), .read("run.sh"), .read("nope"), .text("Done."),
                             .usage(input: 3, output: 4), .end(.maxTokens)])
        let (result, events) = try streamed(model, asking(guide))
        expectEqual(try result.get(), ModelResponse(text: "Looking.\n\nDone.", stopReason: .maxTokens, inputTokens: 3, outputTokens: 4))
        expectEqual(events, [.thinking, .text("Looking."), .read(path: "examples.md", .sent),
                             .read(path: "run.sh", .refused("Scripts don’t run here")), .read(path: "nope", .missing), .text("\n\nDone."),
                             .usage(input: 3, output: 4)])
    },
    test("scripts and whole answers come from one queue, in order; a script may fail or wait, and respond gets its answer") {
        let model = ScriptedLanguageModel()
        model.queue(script: [.waiting(.overloaded, seconds: 2), .fail(.outOfCredit)])
        model.queue("whole")
        model.queue(script: [.text("pieces")])
        let first = try streamed(model)
        expectEqual(first.result, .failure(.outOfCredit))
        expectEqual(first.events, [.waiting(.overloaded, seconds: 2)])
        let second = try streamed(model)
        expectEqual(second.events, [.text("whole")])
        expectEqual(try outcome(of: model).map(\.text), .success("pieces"))
    },
    test("a script waits at a hold until released, and a cancelled one throws cancelled with what it said") {
        let model = ScriptedLanguageModel()
        model.queue(script: [.text("One "), .hold, .text("two")])
        model.queue(script: [.text("One "), .hold, .text("two")])
        for cancel in [false, true] {
            let heard = HeardEvents()
            var result: Result<ModelResponse, LanguageModelError>?
            let task = Task {
                do throws(LanguageModelError) { result = .success(try await model.stream(asking()) { heard.hear($0) }) } catch { result = .failure(error) }
            }
            spinRunLoop(until: { model.waiting == 1 })
            expectEqual(heard.events, [.text("One ")])
            if cancel { task.cancel() } else { model.release() }
            spinRunLoop(until: { result != nil })
            expectEqual(result?.map(\.text), cancel ? .failure(.cancelled) : .success("One two"))
            expectEqual(heard.events.count, cancel ? 1 : 2)
        }
    },
    test("how it is signed in and what models it has are the test's to say") {
        let model = ScriptedLanguageModel()
        expectEqual(try awaitResult { await model.signInMethod() }, .apiKey)
        expectEqual(try awaitResult { await model.catalog() }, .shipped)
        model.signedIn = nil
        model.models = ModelCatalog([ModelInfo(id: "m", name: "M")], isComplete: true)
        expectEqual(try awaitResult { await model.signInMethod() }, nil)
        expectEqual(try awaitResult { await model.catalog() }.models.map(\.id), ["m"])
    },
])
