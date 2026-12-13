import CanvasTesting
import FormulaWords
import LanguageModels
import TestKit

// What the model writes is read as a formula, or as no formula: fences, tags, a `=`, reasoning before it, CANNOT in any case.

/// What `ask` comes to when the model writes `text`.
@MainActor private func formula(of text: String, stop: StopReason = .endTurn) throws -> Result<String, FormulaWordsProblem> {
    let model = ScriptedLanguageModel()
    model.queue(ModelResponse(text: text, stopReason: stop))
    return try asked("the total of its orders", on: try wordsHarness(model), filling: "total")
}

@MainActor let answerTests = Suite("Reading what the model wrote", [
    test("a formula alone is the answer, whatever wraps it") {
        for text in ["sum(orders.total)", "  sum(orders.total)\n", "```\nsum(orders.total)\n```", "`sum(orders.total)`", "<formula>\nsum(orders.total)\n</formula>",
                     "= sum(orders.total)", "=sum(orders.total)"] {
            expectEqual(try formula(of: text), .success("sum(orders.total)"), text)
        }
    },
    test("a model that reasons first and writes the formula last is read by its last line") {
        expectEqual(try formula(of: "The total of its orders is a sum of their totals.\nsum(orders.total)"), .success("sum(orders.total)"))
        expectEqual(try formula(of: "Each order has a total.\n\n`sum(orders.total)`"), .success("sum(orders.total)"))
    },
    test("CANNOT, in any case and any dress, is words no formula says, and why") {
        for (text, why) in [("CANNOT: a total is typed in", "a total is typed in"), ("cannot - a total is typed in.", "a total is typed in."),
                            ("**CANNOT** a total is typed in", "a total is typed in"), ("CANNOT", ""), ("Hmm.\nCANNOT: nothing is called that", "nothing is called that"),
                            ("CANNOT: nothing is called that\n", "nothing is called that")] {
            expectEqual(try formula(of: text), .failure(.cannot(why)), text)
        }
    },
    test("a refusal is declined, a cut-off or empty answer unusable, and nothing is asked again") {
        let model = ScriptedLanguageModel()
        model.queue(ModelResponse(text: "", stopReason: .refusal))
        expectEqual(try asked("x", on: try wordsHarness(model)), .failure(.declined))
        for (text, stop) in [("sum(orders.", StopReason.maxTokens), ("   \n", .endTurn), ("```\n```", .endTurn), ("sum(orders.total)", .stopSequence)] {
            let again = ScriptedLanguageModel()
            again.queue(ModelResponse(text: text, stopReason: stop))
            expectEqual(try asked("x", on: try wordsHarness(again)), .failure(.unusable), "\(text) \(stop)")
            expectEqual(again.requests.count, 1)
        }
    },
])
