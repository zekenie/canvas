import Canvas
import CanvasRPC
import CanvasTesting
import Foundation
import LanguageModels
import Queries
import QueryLanguage
import QueryTranslation
import TestKit

// What `--ask` sends the model, exactly: the system prompt, and one message of tagged blocks (the
// question, the vocabulary, where the person is, the titles), a blank line between them, one with
// nothing to say left out; the second try's two more messages; and the model's settings, from
// `AskStyle`. Nothing else leaves the machine: no shape's text.

/// The `--ask` harness: the shelf, a scripted model, and what the person picked.
@MainActor func askHarness(_ model: ScriptedLanguageModel, desk: Desk = Desk(), askStyle: AskStyle = .shipped,
                           file: CanvasFile = shelf(), more: [any CanvasPlugin] = []) throws -> EditorHarness {
    try shelfHarness(commandPlugins(model: model, desk: desk, askStyle: askStyle) + more, file: file)
}

@MainActor let askRequestTests = Suite("--ask's request", [
    test("the request: the system prompt, and the question, the vocabulary, the board and the titles, in that order") {
        let model = ScriptedLanguageModel(answers: ["chore"])
        let desk = Desk()
        desk.picked = [id(1), id(21)]
        let h = try askHarness(model, desk: desk)
        _ = try answered(["query", "--ask", "  Which chores are in the pantry?\n"], on: h)
        let request = try require(model.lastRequest)
        expectEqual(request.system, systemPrompt)
        expectEqual(request.maxTokens, 4_096)
        expectEqual(request.temperature, nil)
        expectEqual(request.model, .small)
        expectEqual(request.effort, "high")
        expectEqual(request.stopSequences, [])
        let vocabulary = try require(h.editor.queries).vocabulary.text
        // Titles sharing a word with the question first, then the board shown's, then the rest, each
        // in file order.
        let expected = """
            <question>
            Which chores are in the pantry?
            </question>

            <vocabulary>
            \(vocabulary)
            </vocabulary>

            <board>
            The person is looking at the top board. Selected: "Alpha" (chore), an untitled chore, #\(uuid(21)).
            </board>

            <titles>
            "Pantry" pocket
            "Alpha" chore
            "Beta" chore, in Pantry
            "Gamma" chore, in Pantry › Untitled Pocket
            </titles>
            """
        expectEqual(request.messages, [.user(expected)])
        expect(!request.messages[0].text.contains("abab"), "no shape's text leaves the machine")
    },
    test("where the person is: a board inside others by its path, a title as a query writes it, and past 20 selected, how many more") {
        let model = ScriptedLanguageModel()
        model.fallback = { _ in .success(ModelResponse(text: "chore")) }
        let desk = Desk()
        let shelved = shelf()
        let many = (100..<125).map { chore(id($0), caption: $0 == 100 ? #"Say "hi" \ bye"# : nil) }
        let file = CanvasFile(root: CanvasDocument(shapes: shelved.root.shapes + many), children: shelved.children)
        let h = try askHarness(model, desk: desk, file: file)
        @MainActor func board() throws -> String {
            _ = try answered(["query", "--ask", "which?"], on: h)
            let text = try require(model.lastRequest?.messages.first?.text)
            let start = try require(text.range(of: "<board>\n")), end = try require(text.range(of: "\n</board>"))
            return String(text[start.upperBound..<end.lowerBound])
        }
        expectEqual(try board(), "The person is looking at the top board. Nothing is selected.")
        desk.picked = many.map(\.id)
        let named = (101..<120).map { "an untitled chore, #\(uuid($0))" }.joined(separator: ", ")
        expectEqual(try board(), #"The person is looking at the top board. Selected: "Say \"hi\" \\ bye" (chore), "# + named + ", and 5 more.")
        desk.picked = []
        expect(h.enter(id(2)) && h.enter(id(12)))
        expectEqual(try board(), "The person is looking at the board inside Pantry › Untitled Pocket. Nothing is selected.")
        let titles = try require(model.lastRequest?.messages.first?.text)
        expect(titles.contains(#""Say \"hi\" \\ bye" chore"#), "a title as a query writes it")
    },
    test("a block with nothing to say is left out: no titles, no titles block") {
        let model = ScriptedLanguageModel(answers: ["chore"])
        let file = CanvasFile(root: CanvasDocument(shapes: [chore(id(1)), chore(id(2))]))
        let h = try askHarness(model, file: file)
        _ = try answered(["query", "--ask", "all the chores"], on: h)
        let text = try require(model.lastRequest?.messages.first?.text)
        let vocabulary = try require(h.editor.queries).vocabulary.text
        expectEqual(text, """
            <question>
            all the chores
            </question>

            <vocabulary>
            \(vocabulary)
            </vocabulary>

            <board>
            The person is looking at the top board. Nothing is selected.
            </board>
            """)
    },
    test("a second try: the first answer as the model's, then only the error, the query and its refusal") {
        let model = ScriptedLanguageModel(answers: ["  chore:nope  ", "chore:top-level"])
        let h = try askHarness(model)
        let json = try answered(["query", "--ask", "top chores"], on: h)
        expectEqual(model.requests.count, 2)
        let first = try require(model.requests.first), second = try require(model.requests.last)
        let refusal = try require(checked("chore:nope", on: h))
        let error = "<error>\nquery: chore:nope\nrefused: unknown_pseudo_class: " + ([refusal.message] + (refusal.hint.map { [$0] } ?? [])).joined(separator: " ")
            + "\n</error>"
        expectEqual(second.messages, first.messages + [.assistant("chore:nope"), .user(error)])
        expectEqual(second.system, first.system)
        expectEqual(second.maxTokens, first.maxTokens)
        expectEqual(AskRequest.refusal(of: "chore:nope", refusal),
                    "query: chore:nope\nrefused: unknown_pseudo_class: \(refusal.message)" + (refusal.hint.map { " " + $0 } ?? ""))

        expectEqual(json["query"], "chore:top-level")
        expectEqual(json["asked"], "top chores")
        expectEqual(rowIDs(json), [uuid(1)])
        expectEqual(json["warnings"], [["reason": "repaired", "message": "The model's first query was refused (unknown_pseudo_class); this is its second."]])
    },
    test("a first answer of several lines, the last no query: a second try told to put it on one") {
        let model = ScriptedLanguageModel(answers: ["Here it is:\nIt's every chore.", "chore"])
        let h = try askHarness(model)
        let json = try answered(["query", "--ask", "chores"], on: h)
        let second = try require(model.lastRequest)
        expectEqual(Array(second.messages.dropFirst()), [.assistant("Here it is:\nIt's every chore."),
                                                              .user("<error>\nReply with the query alone, on one line.\n</error>")])
        expectEqual(json["count"], 4)
        expectEqual(json["warnings"]?.arrayValue?.first?["reason"], "repaired")
        expectEqual(json["warnings"]?.arrayValue?.first?["message"], "The model's first answer wasn't a query on one line; this is its second.")
    },
    test("reasoning, then the query on its last line: that query, run at once, with no second try") {
        let model = ScriptedLanguageModel(answers: ["Chores are what's asked, on every board.\n\nchore"])
        let h = try askHarness(model)
        let json = try answered(["query", "--ask", "chores"], on: h)
        expectEqual(model.requests.count, 1)
        expectEqual(json["query"], "chore")
        expectEqual(json["count"], 4)
        expectEqual(json["warnings"], nil)
    },
    test("AskStyle holds the model's settings: the small model's ship, no temperature, room to think, high effort") {
        expectEqual(AskStyle.haiku, AskStyle(model: .named("claude-haiku-4-5"), temperature: 0, maxTokens: 400, effort: nil))
        expectEqual(AskStyle.sonnet, AskStyle(model: .named("claude-sonnet-5-5"), temperature: nil, maxTokens: 2_048, effort: "low"))
        expectEqual(AskStyle.shipped, AskStyle(model: .small, temperature: nil, maxTokens: 4_096, effort: "high"), "Haiku 5.5, Claude's, refuses a temperature")
        expectEqual(AskStyle.named("claude-haiku-5-5"), .shipped, "Claude's small model is what ships")
        expectEqual(AskStyle.named("claude-sonnet-5-5"), .sonnet)
        expectEqual(AskStyle.named("claude-haiku-4-5"), .haiku)
        expectEqual(AskStyle.named("claude-opus-5-6").model, .named("claude-opus-5-6"))
        expectEqual(AskStyle.named("claude-opus-5-6").temperature, 0)
        expectEqual(AskStyle.deadline, .seconds(55))
        expectEqual(AskStyle.repairBefore, .seconds(40))
        expectEqual(AskStyle.titles, 200)
        expectEqual(AskStyle.selected, 20)

        // As shipped, a second try too.
        let model = ScriptedLanguageModel(answers: ["chor", "chore"])
        let h = try askHarness(model)
        let json = try answered(["query", "--ask", "chores"], on: h)
        expectEqual(json["query"], "chore")
        expectEqual(model.requests.count, 2)
        for request in model.requests {
            expectEqual(request.model, .small)
            expectEqual(request.temperature, nil)
            expectEqual(request.maxTokens, 4_096)
            expectEqual(request.effort, "high")
        }
        // Sonnet 5.5's, the other the evaluations ask: its effort.
        let sonnet = ScriptedLanguageModel(answers: ["chore"])
        _ = try answered(["query", "--ask", "chores"], on: try askHarness(sonnet, askStyle: .sonnet))
        let sonnetRequest = try require(sonnet.lastRequest)
        expectEqual(sonnetRequest.model, .named("claude-sonnet-5-5"))
        expectEqual(sonnetRequest.effort, "low")
        let haiku = ScriptedLanguageModel(answers: ["chore"])
        _ = try answered(["query", "--ask", "chores"], on: try askHarness(haiku, askStyle: .haiku))
        let request = try require(haiku.lastRequest)
        expectEqual(request.model, .named("claude-haiku-4-5"))
        expectEqual(request.temperature, 0)
        expectEqual(request.effort, nil)
    },
    test("what plugins tell of the file goes after the titles, each under its own tag, in order; an empty one is left out; a second try keeps them") {
        let model = ScriptedLanguageModel(answers: ["chor", "chore"])
        let seen = Asked()
        let facts = Contributor(id: "facts") { registrar in
            registrar.queryAskFact(tag: "fields") { _, question in
                seen.questions.append(question)
                return "Chore: caption (text)"
            }
            registrar.queryAskFact(tag: "nothing") { _, _ in "  " }
            registrar.queryAskFact(tag: "extra") { editor, _ in "\(editor.document.shapes.count) shapes" }
        }
        let h = try askHarness(model, file: shelf(), more: [facts])
        _ = try answered(["query", "--ask", "  the chores\n"], on: h)
        expectEqual(model.requests.count, 2, "the first query was refused: a second try")
        let tail = """

            <fields>
            Chore: caption (text)
            </fields>

            <extra>
            3 shapes
            </extra>
            """
        for request in model.requests {
            let text = try require(request.messages.first?.text)
            expect(text.contains("</titles>\n\n<fields>"), "after the titles")
            expect(text.hasSuffix(tail), text)
            expect(!text.contains("<nothing>"), "an empty fact is left out")
        }
        expectEqual(seen.questions, ["the chores"], "asked once, not once a try, with the question as asked, trimmed")
        expectEqual(AskFacts.reservedTags, Set(AskRequest.Tag.allCases.map(\.rawValue)), "every tag the request uses is reserved")
    },
    test("a tag the request uses, or that is no word, is refused, and so is one fact twice") {
        for tag in AskRequest.Tag.allCases.map(\.rawValue) + ["", "Two Words", "x1"] {
            do {
                _ = try Registry(plugins: commandPlugins() + [Contributor(id: "bad") { $0.queryAskFact(tag: tag) { _, _ in "x" } }])
                expect(false, "\"\(tag)\" was taken")
            } catch let error as RegistryError {
                expect("\(error)".contains("QueryAskFacts"), "\(error)")
            }
        }
        do {
            _ = try Registry(plugins: commandPlugins() + [Contributor(id: "one") { $0.queryAskFact(tag: "fields") { _, _ in "x" } },
                                                         Contributor(id: "two") { $0.queryAskFact(tag: "fields") { _, _ in "y" } }])
            expect(false, "two facts under one tag")
        } catch let error as RegistryError {
            expect("\(error)".contains("ask fact fields"), "\(error)")
        }
        let report = try Registry(plugins: commandPlugins() + [Contributor(id: "one") { $0.queryAskFact(tag: "fields") { _, _ in "x" } }]).report
        expect(report.contains("ask fact fields"), report)
    },
])

/// What the facts were asked.
@MainActor private final class Asked {
    var questions: [String] = []
}
