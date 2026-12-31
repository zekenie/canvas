import Canvas
import CanvasTesting
import FormulaWords
import Formulas
import LanguageModels
import Queries
import QueryTranslation
import TestKit
import Topology

// The second asking, each failure in the app's words, a question taken back, and a file closed with one out.

@MainActor let askingAgainTests = Suite("Asking again", [
    test("a formula that reads is given at once, and the model is asked once") {
        let model = ScriptedLanguageModel(answers: ["avg(orders.total)"])
        expectEqual(try asked("the average of its orders", on: try wordsHarness(model)), .success("avg(orders.total)"))
        expectEqual(model.requests.count, 1)
    },
    test("a slip is asked again once, with the formula, the slip's words and where it is, and the second answer is given") {
        let model = ScriptedLanguageModel(answers: ["avg(ordrs.total)", "avg(orders.total)"])
        expectEqual(try asked("the average of its orders", on: try wordsHarness(model)), .success("avg(orders.total)"))
        expectEqual(model.requests.count, 2)
        let second = try require(model.requests.last)
        expectEqual(second.system, "WRITE A FORMULA")
        expectEqual(second.messages.map(\.role), [.user, .assistant, .user, ])
        expectEqual(second.messages[0].text, message(model))
        expectEqual(second.messages[1].text, "avg(ordrs.total)")
        expectEqual(second.messages[2].text, """
        <error>
        formula: avg(ordrs.total)
        slip: Nothing is called “ordrs”; “orders”? At characters 5 to 9: ordrs
        </error>
        """)
    },
    test("a second answer with a slip of its own is given as it is, and nothing is asked a third time") {
        let model = ScriptedLanguageModel(answers: ["avg(ordrs.total)", "avg(ordres.total)", "avg(orders.total)"])
        expectEqual(try asked("the average of its orders", on: try wordsHarness(model)), .success("avg(ordres.total)"))
        expectEqual(model.requests.count, 2)
        expectEqual(model.queued.count, 1)
    },
    test("a formula that doesn't stop is a slip, and a second answer that is CANNOT ends it") {
        let model = ScriptedLanguageModel(answers: ["avg(orders.total", "CANNOT: nothing adds up here"])
        expectEqual(try asked("the average of its orders", on: try wordsHarness(model)), .failure(.cannot("nothing adds up here")))
        expect(model.requests.last?.messages.last?.text.contains("slip:") ?? false)
    },
    test("one that reads, but comes to nothing that can go there on the sample, is asked again too: words for a number, a choice that is none, a loop") {
        for (slot, written, said) in [("averageOrder", "region", "average order is a number."), ("region", "'North'", "region is East or West."), ("averageOrder", "average order + 1", "wait")] {
            let model = ScriptedLanguageModel(answers: [written, "CANNOT"])
            expectEqual(try asked("the words", on: try wordsHarness(model), filling: slot), .failure(.cannot("")), written)
            expectEqual(model.requests.count, 2, written)
            let again = model.requests.last?.messages.last?.text ?? ""
            expect(again.lowercased().contains("slip: ") && again.lowercased().contains(said.lowercased()), again)
        }
    },
    test("a test is asked for in the prompt's words and its own, with what it is for and the formula it had; what isn't yes or no is asked again, and never given") {
        let test = FormulaWordsTest(prompt: "IT IS A RULE", fills: "whether a rule holds", had: "count(orders) > 1", accepts: .yesNo)
        @MainActor func tested(_ answers: String..., sample: ShapeID? = acme) throws -> (ScriptedLanguageModel, Result<String, FormulaWordsProblem>) {
            let model = ScriptedLanguageModel(answers: answers), h = try wordsHarness(model), writer = try require(h.editor.formulaWords)
            return (model, try awaitResult { () async -> Result<String, FormulaWordsProblem> in
                do throws(FormulaWordsProblem) { return .success(try await writer.ask("It has orders.", for: FormulaNamesKey([customerType]), as: test, on: sample)) } catch { return .failure(error) }
            })
        }
        let (model, given) = try tested("count(orders) > 0")
        expectEqual(given, .success("count(orders) > 0"))
        expectEqual(model.requests.first?.system, "WRITE A FORMULA\nIT IS A RULE")
        expect(message(model).contains("<fills>\nwhether a rule holds\n</fills>\n\n<had>\ncount(orders) > 1\n</had>"), message(model))
        for sample in [acme, nil] {
            let (again, mended) = try tested("count(orders)", "count(orders) > 0", sample: sample)
            expectEqual(mended, .success("count(orders) > 0"))
            expect(again.requests.last?.messages.last?.text.contains("slip: It has to come to yes or no.") ?? false)
            expectEqual(try tested("count(orders)", "name", sample: sample).1, .failure(.unusable))
        }
        expectEqual(try tested("ordrs.total > 1", "ordrs.total > 2").1, .failure(.unusable))
        expectEqual(try tested("CANNOT judge it").1, .failure(.cannot("judge it")))
    },
    test("a test that takes several gives a list as it is, the model told it may, and a slip is asked again and never given") {
        let lines = FormulaWordsTest(prompt: "THEY ARE LINES", fills: "lines written into a page", accepts: .several)
        @MainActor func written(_ answers: String..., sample: ShapeID? = acme) throws -> (ScriptedLanguageModel, Result<String, FormulaWordsProblem>) {
            let model = ScriptedLanguageModel(answers: answers), h = try wordsHarness(model), writer = try require(h.editor.formulaWords)
            return (model, try awaitResult { () async -> Result<String, FormulaWordsProblem> in
                do throws(FormulaWordsProblem) { return .success(try await writer.ask("every title", for: FormulaNamesKey([]), as: lines, on: sample)) } catch { return .failure(error) }
            })
        }
        for sample in [acme, nil] {
            let (model, given) = try written("{*}.title", sample: sample)
            expectEqual(given, .success("{*}.title"))
            expectEqual(model.requests.count, 1, "two values are what was asked for")
            expectEqual(model.requests.first?.system, "WRITE A FORMULA\nTHEY ARE LINES")
            expect(message(model).contains("<fills>\nlines written into a page. It takes one value or several: give several as a list, never joined.\n</fills>"), message(model))
        }
        expectEqual(try written("{*}.titel[", "{*}.titel[").1, .failure(.unusable))
    },
    test("a property's slot that holds several is called by its caption, its model told it may give a list, and one is given") {
        let model = ScriptedLanguageModel(answers: ["{*}.title"])
        let h = try wordsHarness(model, more: [PickedPlugin()])
        expectEqual(try asked("every title", on: h, filling: "$pick:a", of: []), .success("{*}.title"))
        expectEqual(model.requests.count, 1)
        expect(message(model).contains("<fills>\nwhat was picked. It takes one value or several: give several as a list, never joined.\n</fills>"), message(model))
        let one = ScriptedLanguageModel(answers: ["{*}.title", "CANNOT"])
        _ = try asked("every title", on: try wordsHarness(one), filling: "region")
        expectEqual(one.requests.count, 2, "where one goes, several are a slip")
    },
    test("what the sample's own values are to blame for is nothing to write the formula again for") {
        let model = ScriptedLanguageModel(answers: ["{\"Van\"}.cost * 2"])
        expectEqual(try asked("twice what the van costs", on: try wordsHarness(model)), .success("{\"Van\"}.cost * 2"))
        expectEqual(model.requests.count, 1)
    },
    test("a value written by its key comes back as its row says it") {
        let model = ScriptedLanguageModel(answers: ["averageOrder * 2"])
        expectEqual(try asked("twice the average", on: try wordsHarness(model), filling: ""), .success("average order * 2"))
    },
    test("a failure of the second asking is the failure") {
        let model = ScriptedLanguageModel(answers: ["avg(ordrs.total)"])
        model.queue(.rateLimited)
        expectEqual(try asked("the average of its orders", on: try wordsHarness(model)), .failure(.model(.rateLimited)))
    },
])

@MainActor let failureTests = Suite("When there is no formula", [
    test("each failure of the model says itself in the app's words, and what can be done about it") {
        let cases: [(LanguageModelError, String, InterpretationStatus.Action?)] = [
            (.notSignedIn, "Not signed in", .openSettings), (.unauthorized, "Key rejected", .openSettings), (.rateLimited, "Rate limited", .retry),
            (.overloaded, "Anthropic overloaded", .retry), (.network("offline"), "Can’t reach Anthropic", .retry), (.timedOut, "Timed out", .retry),
            (.server(status: 503, message: ""), "Anthropic error 503", .retry), (.malformedResponse, "Unusable answer", .retry),
        ]
        for (error, words, action) in cases {
            let model = ScriptedLanguageModel()
            model.queue(error)
            let problem = try asked("the total", on: try wordsHarness(model))
            expectEqual(problem, .failure(.model(error)))
            guard case .failure(let failure) = problem else { continue }
            expectEqual(failure.words, words)
            expectEqual(failure.action, action, words)
        }
    },
    test("a refusal, an answer that is no formula and words no formula says have lines of their own") {
        expectEqual(FormulaWordsProblem.declined.words, "No formula for these words")
        expectEqual(FormulaWordsProblem.declined.action, .retry)
        expectEqual(FormulaWordsProblem.cannot("typed in").words, "No formula for these words")
        expectEqual(FormulaWordsProblem.cannot("typed in").action, nil)
        expectEqual(FormulaWordsProblem.unusable.words, "Unusable answer")
        expectEqual(FormulaWordsProblem.unusable.action, .retry)
        expectEqual(FormulaWordsProblem.unavailable.words, "Unavailable")
        expectEqual(FormulaWordsProblem.unavailable.action, nil)
        expectEqual(FormulaWordsProblem.cancelled.words, nil)
        expectEqual(FormulaWordsProblem.cancelled.action, nil)
    },
    test("a question taken back is cancelled, says nothing, and arms nothing of its own") {
        let model = ScriptedLanguageModel(answers: ["sum(orders.total)", "sum(orders.total)"])
        let h = try wordsHarness(model)
        expectEqual(try asked("the total", on: h), .success("sum(orders.total)"))
        let armed = h.scheduler.pendingCount
        model.holdsAnswers = true
        let writer = try require(h.editor.formulaWords)
        let box = Box()
        let task = ask("the total", of: writer, into: box)
        spinRunLoop(until: { model.waiting == 1 })
        task.cancel()
        spinRunLoop(until: { box.done })
        expectEqual(box.problem, .cancelled)
        expectEqual(box.formula, nil)
        expectEqual(box.problem?.words, nil)
        expectEqual(h.scheduler.pendingCount, armed)
    },
    test("a file closed with a question out ends it as one taken back") {
        let model = ScriptedLanguageModel(answers: ["sum(orders.total)"])
        model.holdsAnswers = true
        var h: EditorHarness? = try wordsHarness(model)
        let writer = try require(h?.editor.formulaWords)
        let box = Box()
        let task = ask("the total", of: writer, into: box)
        spinRunLoop(until: { model.waiting == 1 })
        h = nil
        model.release()
        spinRunLoop(until: { box.done })
        expectEqual(box.problem, .cancelled)
        expectEqual(box.formula, nil)
        _ = task
    },
])

@MainActor let outlivedTests = Suite("A question and who asks it", [
    test("one taken back, or whose file closes, while what the sample holds is worked out asks the model nothing") {
        for closes in [false, true] {
            let model = ScriptedLanguageModel(answers: ["sum(orders.total)"])
            var h: EditorHarness? = try wordsHarness(model)
            let writer = try require(h?.editor.formulaWords)
            let box = Box()
            let task = ask("the total", of: writer, into: box)
            spinRunLoop(until: { box.begun })
            expectEqual(model.requests.count, 0)
            if closes { h = nil } else { task.cancel() }
            spinRunLoop(until: { box.done })
            expectEqual(box.problem, .cancelled)
            expectEqual(model.requests.count, 0)
            _ = h
        }
    },
    test("two asked at once each get their own answer, and one taken back leaves the other") {
        let model = ScriptedLanguageModel()
        model.fallback = { request in .success(ModelResponse(text: request.messages[0].text.contains("how many") ? "count(orders)" : "sum(orders.total)")) }
        model.holdsAnswers = true
        let h = try wordsHarness(model)
        let writer = try require(h.editor.formulaWords)
        let boxes = [Box(), Box(), Box()]
        let tasks = zip(["how many", "the total", "the total"], boxes).map { ask($0, of: writer, into: $1) }
        spinRunLoop(until: { model.waiting == 3 })
        tasks[1].cancel()
        spinRunLoop(until: { boxes[1].done })
        model.release()
        spinRunLoop(until: { boxes.allSatisfy(\.done) })
        expectEqual(boxes.map(\.formula), ["count(orders)", nil, "sum(orders.total)"])
        expectEqual(boxes.map(\.problem), [nil, .cancelled, nil])
    },
])

/// Asks, as a field does: a task whose end is kept in `box`.
@MainActor private func ask(_ words: String, of writer: FormulaTranslator, into box: Box) -> Task<Void, Never> {
    Task { @MainActor in
        box.begun = true
        do throws(FormulaWordsProblem) { box.formula = try await writer.ask(words, for: FormulaNamesKey([customerType]), filling: "averageOrder", on: acme) } catch { box.problem = error }
        box.done = true
    }
}

@MainActor let availabilityTests = Suite("Whether a question can be asked", [
    test("with a model, a prompt and an engine it can") {
        let h = try wordsHarness(ScriptedLanguageModel())
        expectEqual(h.editor.formulaWords?.isAvailable, true)
    },
    test("without a model, a prompt or an engine it is unavailable, and asks nothing") {
        let model = ScriptedLanguageModel(answers: ["sum(orders.total)"])
        let noModel = try wordsHarness(nil)
        expectEqual(noModel.editor.formulaWords?.isAvailable, false)
        expectEqual(try asked("the total", on: noModel), .failure(.unavailable))
        let noEngine = try wordsHarness(model, formulas: false)
        expectEqual(noEngine.editor.formulaWords?.isAvailable, false)
        expectEqual(try asked("the total", on: noEngine), .failure(.unavailable))
        expectEqual(model.requests.count, 0)
    },
    test("the product's own plugin, with no shipped text to read in a test, has no prompt and asks nothing") {
        let model = ScriptedLanguageModel(answers: ["sum(orders.total)"])
        let h = try EditorHarness(plugins: [ChoresPlugin(), TopologyPlugin(), QueriesPlugin(), FormulasPlugin(), namesPlugin(extra: 0), LanguageModelsPlugin(model: model), FormulaWordsPlugin()])
        expectEqual(h.editor.formulaWords?.isAvailable, false)
        expectEqual(try asked("the total", on: h, sample: nil), .failure(.unavailable))
        expectEqual(model.requests.count, 0)
    },
])

@MainActor final class Box {
    var formula: String?
    var problem: FormulaWordsProblem?
    var begun = false
    var done = false
}

/// A property of many slots, each of which holds several values.
private struct Picks: FormulaTarget {
    static let name = "pick"
    static let hasManySlots = true
    static let holdsSeveral = true
    func caption(of _: String) -> String { "what was picked" }
    func typed(on _: AnyShapeRecord) -> FormulaValue? { nil }
    func problem(with _: FormulaValue) -> FormulaProblem? { nil }
}

private enum Picked: ShapeProperty {
    static let key: PropertyKey = "picked"
    static var defaultValue: String? { nil }
}

private struct PickedPlugin: CanvasPlugin {
    var id: PluginID { "picked" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.declare(Picked.self)
        registrar.optIn(Chore.self, to: Picked.self)
        registrar.forShapes(holding: Picked.self) { $0.takesFormula(Picks()) }
    }
}
