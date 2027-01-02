import Foundation
import LanguageModels
import TestKit

// What is connected, and who answers for it: whose key one is, one service's key at a time, an address in a key's place, and the
// requests `CompatibleModel` sends. No model here is asked but the stub.

private let openAIKey = "sk-proj-test-0123456789"
private let openRouterKey = "sk-or-v1-test-0123456789"
private let local = URL(string: "http://localhost:11434/v1")!

/// A successful reply from Chat Completions.
private func completion(_ text: String, finish: String = "stop", refusal: String? = nil) -> String {
    let refused = refusal.map { #","refusal":"\#($0)""# } ?? ""
    return #"{"choices":[{"index":0,"message":{"role":"assistant","content":"\#(text)"\#(refused)},"finish_reason":"\#(finish)"}],"usage":{"prompt_tokens":12,"completion_tokens":3}}"#
}

private func refusal(_ message: String, code: String = "invalid_request_error", param: String? = nil) -> String {
    #"{"error":{"message":"\#(message)","type":"invalid_request_error","param":\#(param.map { "\"\($0)\"" } ?? "null"),"code":"\#(code)"}}"#
}

/// A model at `address` with `key` saved, over the stub.
@MainActor
private func withCompatible(_ service: ModelService = .openAI, key: String? = openAIKey, answering answers: [StubProtocol.Answer],
                            _ body: (CompatibleModel) throws -> Void) throws {
    try withTemporaryConnections { connections in
        if let key { try connections.serviceKey.write(key) }
        let session = StubProtocol.session(answering: answers[0])
        StubProtocol.answer(answers)
        let address = service == .address ? local : URL(string: "https://api.openai.com/v1")!
        try body(CompatibleModel(address: address, model: "m-1", service: service, keys: connections.serviceKey, session: session))
    }
}

private func sent() -> [String] { StubProtocol.received.map { String(decoding: $0.body, as: UTF8.self) } }

@MainActor let connectionTests = Suite("The connection", [
    test("whose key it is, by how it starts; one that doesn't say is nobody's") {
        expectEqual(["  \(testKey)\n", openAIKey, "sk-0123", openRouterKey, "AIza0123", ""].map(ModelService.init(key:)),
                    [.claude, .openAI, .openAI, .openRouter, nil, nil])
    },
    test("an address as it is kept: http on the Mac and its network, https elsewhere, /v1 where there's no path; never a key in the clear over the internet") {
        func kept(_ text: String) -> String? { ModelConnection.address(text)?.absoluteString }
        expectEqual(kept("localhost:11434"), "http://localhost:11434/v1")
        expectEqual(kept(" http://localhost:1234/v1/ "), "http://localhost:1234/v1")
        expectEqual(kept("192.168.1.20:8080"), "http://192.168.1.20:8080/v1")
        expectEqual(kept("studio.local:1234"), "http://studio.local:1234/v1")
        expectEqual(kept("api.example.com"), "https://api.example.com/v1")
        expectEqual(kept("https://api.example.com/openai/v1"), "https://api.example.com/openai/v1")
        for none in ["", "  ", "http://api.example.com/v1", "http://10.example.com", "http://127.0.0.1.example.com", "ftp://localhost", "not an address"] {
            expectEqual(kept(none), nil, none)
        }
    },
    test("a Claude key saved before there was anything to connect is Claude's connection, asking its small model, which is the tested one") {
        try withTemporaryConnections { connections in
            expectEqual(connections.read(), nil)
            try connections.claudeKey.write(testKey)
            let connection = try require(connections.read())
            expectEqual(connection, ModelConnection(.claude))
            expectEqual([connection.name, connection.model], ["Claude", "claude-haiku-5-5"])
            expect(connection.isTested)
        }
    },
    test("one service's key at a time: another's pasted over it takes its place, with its own model; the same service's keeps the model chosen") {
        try withTemporaryConnections { connections in
            expect(try connections.connect(key: testKey))
            try connections.choose("claude-sonnet-5-6")
            expect(try connections.connect(key: testKey + "9"))
            expectEqual(connections.read(), ModelConnection(.claude, chosen: "claude-sonnet-5-6"), "a new key of the same service's")
            expect(!connections.read()!.isTested)
            expect(try connections.connect(key: openAIKey))
            expectEqual(connections.read(), ModelConnection(.openAI))
            expectEqual(connections.read()?.model, "gpt-6-luna")
            expectEqual(connections.claudeKey.read(), nil, "the other's is gone")
            expect(try connections.connect(key: openRouterKey))
            expectEqual(connections.read()?.model, "anthropic/claude-haiku-5.5")
            expect(!(try connections.connect(key: "AIza0123")), "whose it is can't be told")
            expectEqual(connections.serviceKey.read(), openRouterKey, "and what was connected stays")
            expect(try connections.connect(key: testKey))
            expectEqual(connections.serviceKey.read(), nil)
            try connections.disconnect()
            expectEqual(connections.read(), nil)
            expectEqual(connections.claudeKey.read(), nil)
        }
    },
    test("an address leaves the service's key to go back to, and its own key never goes to another place") {
        try withTemporaryConnections { connections in
            _ = try connections.connect(key: testKey)
            try connections.connect(address: local, key: "local-key")
            expectEqual(connections.read(), ModelConnection(.address, address: local))
            expectEqual(connections.read()?.name, "localhost:11434")
            expectEqual(connections.read()?.model, nil, "none until one it has is chosen")
            try connections.choose("qwen3")
            try connections.connect(address: local, key: nil)
            expectEqual(connections.read()?.model, "qwen3")
            expectEqual(connections.addressKey.read(), "local-key", "the same place keeps it")
            try connections.connect(address: URL(string: "https://api.example.com/v1")!, key: nil)
            expectEqual(connections.addressKey.read(), nil, "another doesn't get it")
            expectEqual(connections.read()?.model, nil)
            try connections.useSavedKey()
            expectEqual(connections.read(), ModelConnection(.claude))
            expectEqual(connections.claudeKey.read(), testKey)
            try connections.connect(address: local, key: "local-key")
            expect(try connections.connect(key: openAIKey))
            expectEqual(connections.addressKey.read(), nil, "a service connected in its place leaves no key behind")
        }
    },
    test("the small model is what is connected, a named one Claude's, whatever is connected") {
        try withTemporaryAccount { account, claude in
            let connections = ModelConnectionStore(claudeKey: account.keys)
            let session = StubProtocol.session(answering: .http(status: 200, body: completion("From OpenAI")))
            try claude.answer(.print, stdout: claudeResult("From the plan"))
            let app = AppModel(small: ConnectedModel(connections: connections, session: session), named: SignedInModel(account: account))
            expectEqual(try outcome(of: app), .failure(.noKey), "never the plan, signed in or not")
            expect(!claude.ran(.print))
            _ = try connections.connect(key: openAIKey)
            expectEqual(try outcome(of: app).map(\.text), .success("From OpenAI"))
            expectEqual(StubProtocol.received.last?.request.url?.absoluteString, "https://api.openai.com/v1/chat/completions")
            expectEqual(try outcome(of: app, ModelRequest(messages: [.user("Hi")], model: .named("claude-sonnet-5-6"))).map(\.text), .success("From the plan"))
            expectEqual(StubProtocol.received.count, 1)
            try connections.connect(address: local, key: nil)
            expectEqual(try outcome(of: app), .failure(.modelUnavailable("No model chosen")))
        }
    },
    test("with Claude connected it asks the model chosen, with the key saved") {
        try withTemporaryConnections { connections in
            let model = ConnectedModel(connections: connections, session: StubProtocol.session(answering: .http(status: 200, body: reply("Hello"))))
            _ = try connections.connect(key: testKey)
            try connections.choose("claude-sonnet-5-6")
            expectEqual(try outcome(of: model).map(\.text), .success("Hello"))
            expectEqual(StubProtocol.received.last?.request.value(forHTTPHeaderField: "x-api-key"), testKey)
            expect(try require(sent().last).contains(#""model":"claude-sonnet-5-6""#))
        }
    },
])

@MainActor let compatibleModelTests = Suite("A model asked as OpenAI's are", [
    test("the request: the system prompt a message of its own, the key a bearer's, the effort its reasoning_effort; the answer and its tokens") {
        try withCompatible(answering: [.http(status: 200, body: completion("A dog."))]) { model in
            let request = ModelRequest(system: "Be brief.", messages: [.user("Name a pet."), .assistant("A cat."), .user("Another.")], maxTokens: 300, effort: "high")
            expectEqual(try outcome(of: model, request), .success(ModelResponse(text: "A dog.", inputTokens: 12, outputTokens: 3)))
            let received = try require(StubProtocol.received.first)
            expectEqual(received.request.url?.absoluteString, "https://api.openai.com/v1/chat/completions")
            expectEqual(received.request.httpMethod, "POST")
            expectEqual(received.request.value(forHTTPHeaderField: "authorization"), "Bearer \(openAIKey)")
            expectEqual(sent(), [#"{"max_completion_tokens":300,"messages":[{"content":"Be brief.","role":"system"},{"content":"Name a pet.","role":"user"},{"content":"A cat.","role":"assistant"},{"content":"Another.","role":"user"}],"model":"m-1","reasoning_effort":"high"}"#])
        }
    },
    test("elsewhere the tokens are max_tokens, the most an effort goes is high, and with no key none is sent") {
        try withCompatible(.address, key: nil, answering: [.http(status: 200, body: completion("OK"))]) { model in
            _ = try outcome(of: model, ModelRequest(messages: [.user("Hi")], maxTokens: 5, effort: "max"))
            expectEqual(sent(), [#"{"max_tokens":5,"messages":[{"content":"Hi","role":"user"}],"model":"m-1","reasoning_effort":"high"}"#])
            expectEqual(StubProtocol.received.first?.request.value(forHTTPHeaderField: "authorization"), nil)
        }
        try withCompatible(key: nil, answering: [.http(status: 200, body: completion("OK"))]) { model in
            expectEqual(try outcome(of: model), .failure(.noKey), "a service's is needed")
            expect(StubProtocol.received.isEmpty)
        }
    },
    test("a setting the model refuses is left out and it is asked again; another refusal is the failure it is") {
        let words = [refusal("Unsupported parameter", param: "reasoning_effort"), refusal("Unsupported value: 'temperature' does not support 0")]
        try withCompatible(answering: words.map { .http(status: 400, body: $0) } + [.http(status: 200, body: completion("OK"))]) { model in
            let request = ModelRequest(messages: [.user("Hi")], maxTokens: 5, temperature: 0, effort: "low")
            expectEqual(try outcome(of: model, request).map(\.text), .success("OK"))
            expectEqual(sent().map { [$0.contains("reasoning_effort"), $0.contains("temperature")] }, [[true, true], [false, true], [false, false]])
        }
        try withCompatible(.address, answering: [.http(status: 400, body: #"{"error":"\"gemma\" does not support thinking"}"#), .http(status: 200, body: completion("OK"))]) { model in
            expectEqual(try outcome(of: model, ModelRequest(messages: [.user("Hi")], effort: "low")).map(\.text), .success("OK"), "as Ollama says it")
        }
        try withCompatible(answering: [.http(status: 400, body: refusal("Unsupported parameter", param: "reasoning_effort"))]) { model in
            expectEqual(try outcome(of: model, ModelRequest(messages: [.user("Hi")], effort: "low")), .failure(.server(status: 400, message: "Unsupported parameter")),
                        "refused again without it: no third try")
            expectEqual(StubProtocol.received.count, 2)
        }
    },
    test("how an answer ended: cut short, filtered, declined; an answer that is none") {
        for (body, reason) in [(completion("A", finish: "length"), StopReason.maxTokens), (completion("", finish: "content_filter"), .refusal),
                               (completion("", refusal: "I can't."), .refusal), (completion("A"), .endTurn)] {
            try withCompatible(answering: [.http(status: 200, body: body)]) { expectEqual(try outcome(of: $0).map(\.stopReason), .success(reason), body) }
        }
        for none in ["", "{}", #"{"choices":[]}"#] {
            try withCompatible(answering: [.http(status: 200, body: none)]) { expectEqual(try outcome(of: $0), .failure(.malformedResponse), none) }
        }
    },
    test("a failure is the same error whoever's model it is, and never holds the key") {
        let cases: [(Int, String, LanguageModelError)] = [
            (401, refusal("Incorrect API key provided: \(openAIKey)", code: "invalid_api_key"), .unauthorized),
            (429, refusal("You exceeded your current quota", code: "insufficient_quota"), .outOfCredit),
            (402, refusal("More credits are required"), .outOfCredit),
            (429, refusal("Slow down", code: "rate_limit_exceeded"), .rateLimited),
            (404, refusal("The model m-1 does not exist", code: "model_not_found"), .modelUnavailable("The model m-1 does not exist")),
            (400, refusal("Too long", code: "context_length_exceeded"), .tooLong),
            (503, "", .overloaded),
            (500, "<html>", .server(status: 500, message: "")),
        ]
        for (status, body, expected) in cases {
            try withCompatible(answering: [.http(status: status, body: body)]) { expectEqual(try outcome(of: $0), .failure(expected), body) }
        }
        try withCompatible(answering: [.http(status: 418, body: refusal("Key \(openAIKey) is odd"))]) { model in
            guard case .failure(let told) = try outcome(of: model) else { return expect(false, "it answered") }
            expect(!"\(told)".contains(openAIKey) && "\(told)".contains("is odd"), "\(told)")
        }
    },
    test("the models it lists are those that answer, in order; the ones that draw, speak or make vectors left out") {
        func listed(_ ids: [String]) -> StubProtocol.Answer {
            .http(status: 200, body: #"{"data":[\#(ids.map { #"{"id":"\#($0)"}"# }.joined(separator: ","))]}"#)
        }
        try withCompatible(answering: [listed(["gpt-6-luna", "text-embedding-3-large", "gpt-6", "gpt-image-2", "whisper-1", "gpt-6-realtime"])]) { model in
            expectEqual(try awaitResult { await model.catalog() }.models.map(\.id), ["gpt-6", "gpt-6-luna"])
            expectEqual(StubProtocol.received.first?.request.url?.absoluteString, "https://api.openai.com/v1/models")
        }
        try withCompatible(.address, answering: [listed(["qwen3:8b", "nomic-embed-text"])]) { model in
            expectEqual(try awaitResult { await model.catalog() }.models.map(\.id), ["qwen3:8b"])
        }
        try withCompatible(.address, answering: [.failure(.cannotConnectToHost)]) { model in
            expectEqual(try awaitResult { await model.catalog() }, ModelCatalog([]))
        }
    },
])

/// The connection's settings over the stub, and what VoiceOver hears of them.
@MainActor
private func withSettings(_ connections: ModelConnectionStore, answering answers: [StubProtocol.Answer], _ body: (ConnectionSettings) throws -> Void) throws {
    let session = StubProtocol.session(answering: answers[0])
    StubProtocol.answer(answers)
    let settings = ConnectionSettings(model: ConnectedModel(connections: connections, session: session))
    settings.announce = { _ in }
    try body(settings)
}

private let claudeModels = StubProtocol.Answer.http(status: 200, body: #"{"data":[{"id":"claude-haiku-5-5","display_name":"Claude Haiku 5.5"},{"id":"claude-opus-5-6","display_name":"Claude Opus 5.6"}]}"#)
private let claudeWorks = StubProtocol.Answer.http(status: 200, body: reply("OK"))

@MainActor let connectionSettingsTests = Suite("The AI settings", [
    test("a key pasted is connected and tested at once: whose it is, its model, that it works, and whoever waits for it told, once") {
        try withTemporaryConnections { connections in
            try withSettings(connections, answering: [claudeModels, claudeWorks]) { settings in
                expectEqual(settings.connection, nil)
                expect(!settings.hasKey && !settings.canRemove && !settings.canTest && !settings.canSave)
                var told = 0
                let observer = NotificationCenter.default.addObserver(forName: .languageModelSignInDidChange, object: settings, queue: nil) { _ in
                    MainActor.assumeIsolated { told += 1 }
                }
                defer { NotificationCenter.default.removeObserver(observer) }
                settings.draft = testKey
                spinRunLoop(until: { settings.status == .works })
                expectEqual(settings.connection, ModelConnection(.claude))
                expectEqual(settings.draft, "")
                expectEqual(connections.claudeKey.read(), testKey)
                expectEqual(settings.models.map(\.name), ["Claude Haiku 5.5", "Claude Opus 5.6"])
                expect(!settings.isUntested)
                expectEqual(told, 1)
                expect(try require(sent().last).contains(#""effort":"low""#), "the tiny call")
            }
        }
    },
    test("a key typed waits for Save, and one that isn't of a service it knows says so and changes nothing") {
        try withTemporaryConnections { connections in
            try withSettings(connections, answering: [claudeModels, claudeWorks]) { settings in
                for end in testKey.indices { settings.draft = String(testKey[...end]) }
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
                expectEqual(connections.read(), nil, "not while it's typed: a key cut short is a wrong one")
                settings.save()
                spinRunLoop(until: { settings.status == .works })
                settings.draft = "AIza-0123456789-0123456789"
                settings.save()
                expectEqual(settings.status, .failed("Not a Claude, OpenAI or OpenRouter key"))
                expectEqual(settings.draft, "AIza-0123456789-0123456789", "kept, to put right")
                expectEqual(connections.claudeKey.read(), testKey)
            }
        }
    },
    test("a key the service refuses says so; another pasted over it is tried in its place") {
        try withTemporaryConnections { connections in
            let refused = StubProtocol.Answer.http(status: 401, body: errorBody("authentication_error", "invalid x-api-key"))
            try withSettings(connections, answering: [refused, refused, .http(status: 200, body: #"{"data":[{"id":"gpt-6"}]}"#), .http(status: 200, body: completion("OK"))]) { settings in
                settings.draft = testKey
                spinRunLoop(until: { settings.status.text == "API key rejected" })
                settings.draft = openAIKey
                spinRunLoop(until: { settings.status == .works })
                expectEqual(settings.connection?.name, "OpenAI")
                expectEqual(settings.models.map(\.id), ["gpt-6-luna", "gpt-6"], "the one asked is there, listed or not")
                expect(settings.isUntested, "no prompt has been run on it")
                expectEqual(settings.console.host(), "platform.openai.com")
            }
        }
    },
    test("another model chosen is asked from then on, tested at once, and said to be untested; the service's own again is not") {
        try withTemporaryConnections { connections in
            _ = try connections.connect(key: testKey)
            try withSettings(connections, answering: [claudeModels]) { settings in
                spinRunLoop(until: { settings.models.count == 2 })
                expectEqual(settings.status, .idle, "opening Settings costs nothing: only the list is asked for")
                expectEqual(StubProtocol.received.map { $0.request.url?.lastPathComponent }, ["models"])
                StubProtocol.answer([claudeModels, claudeWorks])
                settings.choose("claude-opus-5-6")
                expect(settings.isUntested)
                spinRunLoop(until: { settings.status == .works })
                expect(try require(sent().last).contains(#""model":"claude-opus-5-6""#))
                StubProtocol.answer([claudeModels, claudeWorks])
                settings.choose("claude-haiku-5-5")
                expect(!settings.isUntested)
                expectEqual(connections.read()?.chosen, nil)
                spinRunLoop(until: { settings.status == .works })
            }
        }
    },
    test("an address: its first model is picked, and only then is whoever waits told; Use an API key goes back to the one saved") {
        try withTemporaryConnections { connections in
            _ = try connections.connect(key: testKey)
            try withSettings(connections, answering: [claudeModels]) { settings in
                spinRunLoop(until: { settings.models.count == 2 })
                var told: [String?] = []
                let observer = NotificationCenter.default.addObserver(forName: .languageModelSignInDidChange, object: settings, queue: nil) { _ in
                    MainActor.assumeIsolated { told.append(settings.connection?.model) }
                }
                defer { NotificationCenter.default.removeObserver(observer) }
                settings.useAddress()
                expectEqual(settings.form, .address)
                expect(!settings.isConnected && !settings.canSave)
                expectEqual(connections.read()?.service, .claude, "until one is connected")
                settings.address = "nonsense here"
                settings.save()
                expectEqual(settings.status, .failed("Not an address"))
                StubProtocol.answer([.http(status: 200, body: #"{"data":[{"id":"qwen3"},{"id":"llama4"}]}"#), .http(status: 200, body: completion("OK"))])
                settings.address = "localhost:11434"
                settings.save()
                expectEqual(settings.address, "http://localhost:11434/v1")
                spinRunLoop(until: { settings.status == .works })
                expectEqual(settings.connection?.model, "llama4")
                expectEqual(told, ["llama4"])
                expect(settings.isUntested)
                StubProtocol.answer([claudeModels])
                settings.useKey()
                expectEqual(settings.form, .key)
                expectEqual(connections.read(), ModelConnection(.claude))
                expectEqual(told.count, 2)
            }
        }
    },
    test("a test under way is stopped as an address is asked for; the key's form again lists its models") {
        try withTemporaryConnections { connections in
            _ = try connections.connect(key: testKey)
            try withSettings(connections, answering: [claudeModels, claudeWorks]) { settings in
                settings.test()
                settings.useAddress()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
                expectEqual(settings.status, .idle, "what it said is of a key this form doesn't show")
                StubProtocol.answer([claudeModels])
                settings.useKey()
                spinRunLoop(until: { settings.models.count == 2 })
            }
        }
    },
    test("a model the service lists with its date is the one asked without it, listed once") {
        try withTemporaryConnections { connections in
            _ = try connections.connect(key: testKey)
            let dated = StubProtocol.Answer.http(status: 200, body: #"{"data":[{"id":"claude-opus-5-6","display_name":"Claude Opus 5.6"},{"id":"claude-haiku-5-5-20261001","display_name":"Claude Haiku 5.5","capabilities":{"effort":{"supported":true,"high":{"supported":true}}}}]}"#)
            try withSettings(connections, answering: [dated]) { settings in
                spinRunLoop(until: { settings.models.count == 2 })
                expectEqual(settings.models.map(\.id), ["claude-opus-5-6", "claude-haiku-5-5"])
            }
        }
    },
    test("an address nothing answers at says so, and one with no models") {
        try withTemporaryConnections { connections in
            try withSettings(connections, answering: [.failure(.cannotConnectToHost)]) { settings in
                settings.useAddress()
                settings.address = "localhost:11434"
                settings.save()
                spinRunLoop(until: { settings.status != .testing })
                expectEqual(settings.status.text, "Can’t reach the model")
                StubProtocol.answer([.http(status: 200, body: #"{"data":[]}"#)])
                settings.test()
                spinRunLoop(until: { settings.status != .testing })
                expectEqual(settings.status.text, "No models there")
            }
        }
    },
    test("removed, nothing is connected and the pane asks for a key again; not while a test runs") {
        try withTemporaryConnections { connections in
            _ = try connections.connect(key: testKey)
            try withSettings(connections, answering: [.hang]) { settings in
                settings.test()
                settings.remove()
                expectEqual(connections.claudeKey.read(), testKey, "not while it's tested")
            }
            try withSettings(connections, answering: [claudeModels]) { settings in
                settings.remove()
                expectEqual(connections.read(), nil)
                expectEqual(settings.connection, nil)
                expect(!settings.hasKey && !settings.canRemove)
                expectEqual(settings.status.text, nil)
            }
        }
    },
])
