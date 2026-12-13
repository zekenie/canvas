import AppKit
import Canvas
import CanvasRPC
import CanvasTesting
import DecisionModels
import DetailPanel
import Formulas
import Foundation
import LanguageModels
import LanguageRules
import TestKit
import Types
import Validation

// A sentence's formula from the model: asked for as the sentence is written in the panel, landing in its step, and let go where it was
// taken back, where the rule is another by then, and where the sentence has to be judged.

/// A type of cars whose rules are written as its Rules tab writes them, and the model asked about them.
@MainActor
private struct Asking {
    let board = Vintages()
    let model: ScriptedLanguageModel
    let scene: RuleScene
    var editor: CanvasEditor { scene.editor }
    var rules: [Rule] { RuleBook.rules(of: board.vintage, in: editor) }

    init(_ rules: [Rule] = [], answers: [String] = []) throws {
        model = ScriptedLanguageModel(answers: answers)
        scene = try RuleScene(board.shapes(rules), language: model, asksFormulas: true)
        scene.settleFormulas()
    }

    /// Types a sentence in a rule's box, or the one that adds one, and is done with it.
    func write(_ says: String, at index: Int? = nil) throws {
        let chips = try require(editor.ruleChips), box = RuleBox(type: board.vintage, index: index)
        chips.typed(says, in: box, stored: index.map { rules[$0] })
        chips.commit(box)
    }

    /// Lets the questions out be answered, and what they came to be worked out.
    func answered(_ count: Int = 1) {
        scene.settleFormulas()
        spinRunLoop(until: { model.answered >= count })
        for _ in 0..<5 { scene.settleFormulas() }
    }

    /// Waits for a question to be out, with the model holding its answers.
    func out() {
        scene.settleFormulas()
        spinRunLoop(until: { model.waiting == 1 })
    }
}

private let aged = "year(today) - year >= 25"

@MainActor let ruleFormulaWriterTests = Suite("A formula for a rule's sentence", [
    test("a sentence that needs no judging is given its formula, in the step that wrote it, whatever was clicked meanwhile; nothing is asked of the model that judges") {
        let asking = try Asking(answers: [aged])
        asking.model.holdsAnswers = true
        try asking.write(Vintages.old)
        expectEqual(asking.rules, [Rule(says: Vintages.old)], "a rule to be judged until the answer comes")
        asking.out()
        asking.editor.undoHistory.seal()
        asking.model.release()
        asking.answered()
        expectEqual(asking.rules, [Vintages.aged])
        expectEqual(asking.scene.warnings(of: asking.board.z4), [Vintages.old])
        asking.scene.settle()
        expectEqual(asking.scene.decisions.requests.count, 0)
        expectEqual(asking.editor.undoHistory.undoName, "Change Rules")
        asking.editor.undo()
        expectEqual(asking.rules, [])
        expect(!asking.editor.undoHistory.canUndo, "one step")
        asking.editor.redo()
        expectEqual(asking.rules, [Vintages.aged])
    },
    test("the request says it is a rule of the type, the names its shapes answer to and what they come to on one; its words are the prompt's with the rule's after them") {
        let asking = try Asking(answers: [aged])
        try asking.write(Vintages.old)
        asking.answered()
        let request = try require(asking.model.requests.first)
        expectEqual(request.system, formulaPrompt + "\n" + rulePrompt)
        let said = request.messages.first?.text ?? ""
        for part in ["<words>\nAt least 25 years old.\n</words>", "<fills>\nwhether a rule of the type Vintage holds (yes or no)\n</fills>", "- year (number): "] {
            expect(said.contains(part), "\(part) in \(said)")
        }
        expect(!said.contains("<had>"))
    },
    test("CANNOT leaves the sentence to the model that judges; so does a formula that isn't yes or no the second time, and a question that fails") {
        for answers in [["CANNOT somebody has to read it"], ["year", "CANNOT"], ["year", "miles"], []] {
            let asking = try Asking(answers: answers)
            try asking.write(Vintages.noDamage)
            asking.answered(max(answers.count, 1))
            expectEqual(asking.rules, [Rule(says: Vintages.noDamage)], "\(answers)")
            expectEqual(asking.model.requests.count, max(answers.count, 1))
        }
        let asking = try Asking(answers: ["year", aged])
        try asking.write(Vintages.old)
        asking.answered(2)
        expectEqual(asking.rules, [Vintages.aged], "mended")
        expect(asking.model.requests.last?.messages.last?.text.contains("It has to come to yes or no.") == true)
    },
    test("a sentence changed has its formula written again in its step, told the one it had; one to be judged now loses it, and a question that fails leaves it") {
        let asking = try Asking([Vintages.aged], answers: ["year(today) - year >= 30"])
        try asking.write("At least 30 years old.", at: 0)
        asking.answered()
        expectEqual(asking.rules, [Rule(says: "At least 30 years old.", formula: FormulaText("year(today) - year >= 30"))])
        expect(asking.model.requests.first?.messages.first?.text.contains("<had>\nyear(today) - year >= 25\n</had>") == true)
        asking.model.queue("CANNOT")
        try asking.write("In good condition.", at: 0)
        asking.answered(2)
        expectEqual(asking.rules, [Rule(says: "In good condition.")])
        asking.editor.undo()
        asking.editor.undo()
        expectEqual(asking.rules, [Vintages.aged])
        expect(!asking.editor.undoHistory.canUndo, "two steps")
        try asking.write("At least 20 years old.", at: 0)
        asking.answered(3)
        expectEqual(asking.rules, [Rule(says: "At least 20 years old.", formula: Vintages.aged.formula)], "nothing answered")
        expectEqual(asking.scene.warnings(of: asking.board.z4), ["At least 20 years old."], "checked by what it has, under its words now")
    },
    test("of a question that fails a rule checked by the formula its sentence had before says so, with Retry, until it has another or the formula is typed over; a new sentence says nothing") {
        let asking = try Asking([Vintages.aged])
        let panel = RulesPanelWindow(asking.scene), writer = try require(asking.editor.ruleFormulaWriter)
        defer { panel.window.close() }
        try panel.show(asking.board.vintage, on: .of(RulesTab.self))
        // Its count, and Retry where it says so.
        panel.window.spin { panel.buttons.count == 1 }
        try asking.write("No damage.")
        asking.answered()
        panel.window.settle()
        expectEqual(asking.rules.compactMap { writer.problem(of: $0, in: asking.board.vintage) }, [])
        expectEqual(panel.buttons.count, 1)
        try asking.write("At least 20 years old.", at: 0)
        asking.answered(2)
        @MainActor func failed() -> Bool { asking.rules.contains { writer.problem(of: $0, in: asking.board.vintage) != nil } }
        panel.window.spin { panel.buttons.count == 2 }
        expect(failed())
        expectEqual(panel.buttons.count, 2)
        asking.model.queue("year(today) - year >= 20")
        try require(panel.buttons.last).performClick(nil)
        asking.answered(3)
        panel.window.spin { panel.buttons.isEmpty }
        expectEqual(panel.buttons.count, 0, "nothing is younger than that, and nothing failed")
        expectEqual(asking.rules.first, Rule(says: "At least 20 years old.", formula: FormulaText("year(today) - year >= 20")))
        expect(!failed(), "answered")
        try asking.write("At least 30 years old.", at: 0)
        asking.answered(4)
        expect(failed(), "asked again of another sentence")
        asking.editor.ruleWriter?.setRules([Rule(says: "At least 30 years old.", formula: FormulaText("year(today) - year >= 30"))], of: asking.board.vintage)
        expect(!failed(), "typed over")
    },
    test("a phrase that finds shapes put in a sentence checked by a formula leaves it to the model that judges, in the one step; one already there changes nothing") {
        let asking = try Asking([Vintages.aged])
        let chips = try require(asking.editor.ruleChips), box = RuleBox(type: asking.board.vintage, index: 0)
        chips.chip(shape: asking.board.mustang, named: "Ford Mustang", in: box, text: "Older than the Ford Mustang.", stored: asking.rules[0])
        chips.commit(box)
        asking.scene.settleFormulas()
        expectEqual(asking.rules.map(\.formula), [nil])
        expectEqual(asking.rules.first?.find.map(\.phrase), ["Ford Mustang"])
        asking.editor.undo()
        expectEqual(asking.rules, [Vintages.aged])
        let both = Rule(says: "Older than the Ford Mustang.", find: [RuleChip(phrase: "Ford Mustang", query: "\"Ford Mustang\"")], formula: FormulaText("year < {\"Ford Mustang\"}.year"))
        asking.editor.ruleWriter?.setRules([both], of: asking.board.vintage)
        asking.scene.settleFormulas()
        try asking.write("Is older than the Ford Mustang.", at: 0)
        asking.scene.settleFormulas()
        expectEqual(asking.rules.first?.formula?.text, "year < {\"Ford Mustang\"}.year")
        expectEqual(asking.model.requests.count, 0)
    },
    test("a sentence whose formula went with it by hand, and was never taken off it, is asked about again after an undo of something else") {
        let asking = try Asking(answers: [aged, aged])
        try asking.write(Vintages.old)
        asking.answered()
        asking.editor.ruleWriter?.setRules([], of: asking.board.vintage)
        asking.editor.transact("Move") { $0.update(asking.board.z4) { $0[FieldValuesProperty.self] = FieldValues(["year": 1990]) } }
        asking.editor.undo()
        try asking.write(Vintages.old)
        asking.answered(2)
        expectEqual(asking.rules, [Vintages.aged])
        asking.editor.undo()
        expectEqual(asking.rules, [])
        try asking.write(Vintages.old)
        asking.scene.settleFormulas()
        expectEqual(asking.model.requests.count, 2, "taken back")
    },
    test("taken back, it isn't asked for again for that sentence; another sentence is") {
        let asking = try Asking(answers: [aged])
        try asking.write(Vintages.old)
        asking.answered()
        asking.editor.undo()
        try asking.write(Vintages.old)
        asking.scene.settleFormulas()
        expectEqual(asking.rules, [Rule(says: Vintages.old)])
        expectEqual(asking.model.requests.count, 1)
        asking.model.queue("year > 1960")
        try asking.write("Newer than 1960.")
        asking.answered(2)
        expectEqual(asking.rules.last?.formula, FormulaText("year > 1960"))
    },
    test("nothing is asked for a formula typed with its sentence, for words given to a formula that had none, for a sentence with a phrase that finds shapes, and for one written any other way") {
        let asking = try Asking([Rule(says: "", formula: FormulaText("year > 1960"))])
        try asking.write("Newer than 1960.", at: 0)
        try asking.write("Old.\n= \(aged)")
        let chips = try require(asking.editor.ruleChips), box = RuleBox(type: asking.board.vintage, index: nil)
        chips.chip(shape: asking.board.mustang, named: "Ford Mustang", in: box, text: "Like the Ford Mustang.", stored: nil)
        chips.commit(box)
        asking.editor.ruleWriter?.setRules(asking.rules + [Rule(says: "Runs.")], of: asking.board.vintage)
        asking.scene.settleFormulas()
        expectEqual(asking.rules.map(\.says), ["Newer than 1960.", "Old.", "Like the Ford Mustang.", "Runs."])
        expectEqual(asking.model.requests.count, 0)
    },
    test("an answer for a rule that is another by then is let go: a formula typed meanwhile, its sentence gone, its type gone") {
        let typed = Rule(says: Vintages.old, formula: FormulaText("year < 2000"))
        let changes: [(String, @MainActor (Asking) -> Void)] = [
            ("a formula typed", { asking in asking.editor.ruleWriter?.setRules([typed], of: asking.board.vintage) }),
            ("the sentence gone", { $0.editor.undo() }),
            ("the type gone", { asking in asking.editor.transact { $0.delete([asking.board.vintage]) } }),
        ]
        for (what, change) in changes {
            let asking = try Asking(answers: [aged])
            asking.model.holdsAnswers = true
            try asking.write(Vintages.old)
            asking.out()
            change(asking)
            let after = asking.rules
            asking.model.release()
            asking.answered()
            expectEqual(asking.rules, after, what)
        }
    },
])
