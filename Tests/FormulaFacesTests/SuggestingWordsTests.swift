import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import FormulaWords
import Formulas
import LanguageModels
import TestKit
import Types

// Words handed to the model: two words or more that don't read as one end the list with `✦` and the words; that, or Return where nothing
// else in the list is meant, asks. The line reads `Interpreting…` and the board keeps what it had; the answer is the field's text, tried as
// typed text is. Escape takes the question back, a failure stands in the line in the app's words, and with no model there is no line.

@MainActor
private func wordsRig(_ model: ScriptedLanguageModel) throws -> (WritingRig, Trip) {
    let rig = try WritingRig(more: [FormulaWordsPlugin(prompt: "WRITE A FORMULA")], model: model)
    return (rig, rig.trip())
}

@MainActor let suggestingWordsTests = Suite("Suggesting: words for the model", [
    test("words that read as no formula end the list with them, and with no model in the plugins there is no such line") {
        let model = ScriptedLanguageModel()
        let (rig, trip) = try wordsRig(model)
        defer { rig.close() }
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("the share of the grand total")
        expectEqual(rig.rows, ["✦ the share of the grand total"])
        expectEqual(model.requests.count, 0, "nothing is asked until it is meant")
        rig.press(.escape)
        rig.press(.escape)
        let bare = try WritingRig()
        defer { bare.close() }
        let other = bare.trip()
        expect(bare.open(FormulaCell(other.total, "", .new), typed: "="))
        bare.write("the share of the grand total")
        expectEqual(bare.rows, [], "no model")
        bare.press(.escape)
        bare.press(.escape)
    },
    test("Return asks: the line reads Interpreting…, the board keeps what it had, and the answer is the text, tried as typed text is") {
        let model = ScriptedLanguageModel(answers: ["sum(incoming.cost) / 4"])
        model.holdsAnswers = true
        let (rig, trip) = try wordsRig(model)
        defer { rig.close() }
        expect(rig.open(FormulaCell(trip.each, "cost"), part: .formula))
        rig.clear()
        rig.write("a quarter of what points at it")
        let before = try rig.line(trip.each)
        rig.press(.return)
        rig.land()
        expectEqual(rig.rows, ["Interpreting…"])
        expectEqual(model.requests.count, 1)
        expect(model.requests[0].messages.first?.text.contains("a quarter of what points at it") == true)
        expectEqual(model.requests[0].system?.hasPrefix("WRITE A FORMULA"), true)
        expectEqual(try rig.line(trip.each), before, "the board keeps what it had")
        model.release()
        _ = spinRunLoop(until: { rig.editor.inPlaceWriting?.isAsking != true }, timeout: 5)
        rig.land()
        expectEqual(rig.text, "sum(incoming.cost) / 4")
        expectEqual(rig.field?.selectedRange().location, rig.text.count, "the caret at its end")
        expectEqual(try rig.formula(trip.each, "cost"), "sum(incoming.cost) / 4", "written as a typed one is")
        expectEqual(try rig.line(trip.each), ["cost = 580"])
        rig.press(.escape)
    },
    test("Escape takes the question back, with the words kept and the field open") {
        let model = ScriptedLanguageModel(answers: ["sum(incoming.cost) / 4"])
        model.holdsAnswers = true
        let (rig, trip) = try wordsRig(model)
        defer { rig.close() }
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("a quarter of what points at it")
        rig.press(.return)
        rig.land()
        expectEqual(rig.rows, ["Interpreting…"])
        rig.press(.escape)
        rig.land()
        model.release()
        _ = spinRunLoop(until: { model.answered > 0 }, timeout: 5)
        rig.land()
        expect(rig.isOpen)
        expectEqual(rig.text, "a quarter of what points at it")
        expect(!rig.rows.contains("Interpreting…"))
        rig.press(.escape)
        rig.press(.escape)
        expect(!rig.isOpen)
    },
    test("a failure stands in the line in the app's words, words no formula says say so, and what was typed is kept") {
        for (queued, said) in [(Result<String, LanguageModelError>.failure(.rateLimited), FormulaWordsProblem.model(.rateLimited).words),
                               (.success("CANNOT: nothing a formula says"), FormulaWordsProblem.noFormula)] {
            let model = ScriptedLanguageModel()
            switch queued {
            case .success(let text): model.queue(text)
            case .failure(let error): model.queue(error)
            }
            let (rig, trip) = try wordsRig(model)
            defer { rig.close() }
            expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
            rig.write("what is the weather like")
            rig.press(.return)
            rig.land()
            expectEqual(rig.rows, [try require(said)])
            expectEqual(rig.text, "what is the weather like")
            expect(rig.isOpen)
            rig.press(.escape)
            rig.land()
            expect(!rig.rows.contains(try require(said)), "Escape takes the line away")
            rig.press(.escape)
        }
    },
    test("the line picked from the list asks too, and where one formula in words says them Return takes it instead of asking") {
        let model = ScriptedLanguageModel(answers: ["max(incoming.cost) - min(incoming.cost)"])
        let (rig, trip) = try wordsRig(model)
        defer { rig.close() }
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("the biggest cost")
        expectEqual(rig.rows, ["largest incoming cost | 1480", "✦ the biggest cost"])
        rig.press(.return)
        rig.land()
        expectEqual(rig.text, "max(incoming.cost)", "the one formula that says it, no model asked")
        expectEqual(model.requests.count, 0)
        rig.press(.escape)
        rig.press(.escape)
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("how far apart the extremes are")
        rig.press(.down)
        rig.press(.return)
        rig.land()
        expectEqual(model.requests.count, 1, "the ✦ line, picked")
        expectEqual(rig.text, "max(incoming.cost) - min(incoming.cost)")
        rig.press(.escape)
        rig.press(.escape)
    },
])
