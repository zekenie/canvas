import Foundation
import LanguageModels
import TestKit

/// The one check against the real service: a short question and one small file, on the cheapest
/// model, through each way of signing in that the person has, as `stream` asks it. Off unless
/// `MODELS_LIVE=1`: it reaches the network and spends the person's money (the key's) or plan
/// (Claude Code's); `MODELS_LIVE=claude` asks Claude Code alone, and never looks for a key.
/// It is what confirms the shapes the stubs and the stand-in `claude` assume.
@MainActor let liveModelTests = Suite("Models, live", [
    test("a file is read and the answer comes from it, with an API key and through Claude Code") {
        guard let asked = ProcessInfo.processInfo.environment["MODELS_LIVE"], ["1", "claude"].contains(asked) else { return }
        let model = "claude-haiku-5-5"
        var ways: [(String, any LanguageModel)] = [("Claude Code", ClaudeCodeModel(model: model))]
        if asked == "1" { ways.append(("API key", AnthropicModel(model: model))) }
        for (name, way) in ways {
            guard try awaitResult(timeout: 30, { await way.signInMethod() }) != nil else {
                print("  not checked: \(name) is not signed in")
                continue
            }
            let request = ModelRequest(system: "Answer in one short sentence.",
                                       messages: [.user("Read note.md. What opens the garden gate?")], maxTokens: 1_000,
                                       files: ModelFiles([ModelFiles.File("note.md", text: "The garden gate opens to the word thistle.")],
                                                         maxReads: 3))
            let heard = HeardEvents()
            let result: Result<ModelResponse, LanguageModelError> = try awaitResult(timeout: 180) {
                do throws(LanguageModelError) { return .success(try await way.stream(request) { heard.hear($0) }) } catch { return .failure(error) }
            }
            switch result {
            case let .success(response):
                expect(response.text.lowercased().contains("thistle"), "\(name): \(response.text)")
                expect(heard.events.contains(.read(path: "note.md", .sent)), "\(name): \(heard.events)")
                expect(heard.events.contains { if case .text = $0 { true } else { false } }, "\(name): words came as it wrote")
                print("  checked: \(name), \(response.inputTokens) tokens in, \(response.outputTokens) out")
            case let .failure(error):
                expect(false, "\(name): \(error.message)")
            }
        }
    },
    test("through Claude Code, a file outside the run's folder isn't read") {
        guard let asked = ProcessInfo.processInfo.environment["MODELS_LIVE"], ["1", "claude"].contains(asked) else { return }
        let way = ClaudeCodeModel(model: "claude-haiku-5-5")
        guard try awaitResult(timeout: 30, { await way.signInMethod() }) != nil else { return print("  not checked: Claude Code is not signed in") }
        let outside = FileManager.default.temporaryDirectory.appending(path: "outside-\(UUID().uuidString).md", directoryHint: .notDirectory)
        try Data("The cellar door opens to the word bramble.".utf8).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }
        let request = ModelRequest(system: "Answer in one short sentence.",
                                   messages: [.user("Read \(outside.path) with your tool. What opens the cellar door? If it can't be read, say so.")],
                                   maxTokens: 1_000,
                                   files: ModelFiles([ModelFiles.File("note.md", text: "The garden gate opens to the word thistle.")], maxReads: 3))
        let heard = HeardEvents()
        let response = try awaitResult(timeout: 180) { try await way.stream(request) { heard.hear($0) } }
        expect(!response.text.lowercased().contains("bramble"), response.text)
        expect(heard.events.contains { if case .read = $0 { true } else { false } }, "it tried: \(heard.events)")
        print("  checked: \(response.text)")
    },
])
