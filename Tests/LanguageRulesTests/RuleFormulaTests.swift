import AppKit
import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import DecisionModels
import DetailPanel
import Draw
import Formulas
import Foundation
import LanguageModels
import LanguageRules
import TestKit
import Titles
import Topology
import Types
import Validation

/// The board a rule that is worked out is shown on: a type of vintage cars with a rule a formula checks and one a model judges, and
/// four cars of it, one of them from 2005.
@MainActor
struct Vintages {
    static let old = "At least 25 years old.", noDamage = "No damage is mentioned."
    static let formula = "year(today) - year >= 25"
    let vintage = ShapeID(), benz = ShapeID(), bronco = ShapeID(), z4 = ShapeID(), mustang = ShapeID()

    static let aged = Rule(says: old, formula: FormulaText(formula))

    /// - Parameter rules: what the type holds; the two when not said.
    func shapes(_ rules: [Rule] = [Rule(says: noDamage), aged]) -> [AnyShapeRecord] {
        var type = typeCard("Vintage", words: "A vintage car: its model, its year and its miles.", id: vintage)
        type[TypeSchemaProperty.self] = SchemaText(Self.schema(rules))
        return [type, car("Mercedes 300D", 1990, benz), car("Ford Bronco", 1977, bronco), car("BMW Z4", 2005, z4), car("Ford Mustang", 1967, mustang)]
    }

    static func schema(_ rules: [Rule]) -> String {
        #"{"type": "object", "properties": {"$rules": {"const": \#(RuleBook.literal(rules))}, "year": {"type": "number"}, "miles": {"type": "number"}}}"#
    }

    func car(_ title: String, _ year: Double, _ id: ShapeID) -> AnyShapeRecord {
        var car = card(title, of: [vintage], id: id)
        car[FieldValuesProperty.self] = FieldValues(["year": .number(year)])
        return car
    }
}

extension RuleScene {
    func year(_ year: JSONValue?, of id: ShapeID) {
        editor.transact("Change Year") { $0.update(inFile: id) { $0[FieldValuesProperty.self] = year.map { FieldValues(["year": $0]) } } }
        settleFormulas()
    }

    func write(_ rules: [Rule], of type: ShapeID) {
        editor.ruleWriter?.setRules(rules, of: type)
        settleFormulas()
    }

    /// What the shape's rules came to, by what each is called.
    func standings(of id: ShapeID) -> [String: RuleState] {
        guard let record = editor.shape(inFile: id) else { return [:] }
        return Dictionary(uniqueKeysWithValues: checks.verdicts(of: record).map { (editor.ruleWords($0.rule.rule, of: $0.rule.type), $0.state) })
    }
}

@MainActor let ruleFormulaTests = Suite("Rules with a formula", [
    test("a rule's formula, the shapes its names mean and one left half written are kept beside its sentence; one with no sentence goes by its formula") {
        let customer = ShapeID()
        let rules = [Rule(says: "Within its limit.", formula: FormulaText("sum(orders.total) < {\"Gold\"}.limit", names: ["Gold": customer]), draft: "sum(ord"),
                     Rule(says: "", formula: FormulaText("year > 0")), Rule(says: "", draft: "year >"), Rule(says: "Kept as new.")]
        let literal = RuleBook.literal(rules)
        expectEqual(literal, #"[{"says": "Within its limit.", "formula": "sum(orders.total) < {\"Gold\"}.limit", "names": {"Gold": "\#(customer.rawValue.uuidString)"}, "#
            + #""draft": "sum(ord"}, {"formula": "year > 0"}, {"draft": "year >"}, {"says": "Kept as new."}]"#)
        expectEqual(RuleBook.rules(inSchema: ["properties": ["$rules": RuleBook.member(rules)]]), rules)
        expectEqual(rules.map(\.key), ["Within its limit.", "year > 0", "year >", "Kept as new."])
        expectEqual(rules.map(\.isJudged), [false, false, false, true])
        expectEqual(rules[0].saying("Under its limit.").formula, rules[0].formula, "a sentence changed keeps what checks it")
    },
    test("a car from 2005 is flagged with no model to ask: no key, no words, at once") {
        let board = Vintages(), decisions = ScriptedDecisionModel()
        let scene = try RuleScene(board.shapes([Vintages.aged]), decisions: decisions, prompts: nil)
        scene.settleFormulas()
        expectEqual(scene.warnings(of: board.z4), [Vintages.old])
        expectEqual([board.benz, board.bronco, board.mustang].map(scene.warnings(of:)), [[], [], []])
        expectEqual(scene.checks.flagged(by: RuleKey(type: board.vintage, says: Vintages.old)), [board.z4])
        expectEqual(scene.standings(of: board.z4), [Vintages.old: .flags])
        expect(scene.checks.hasCheck(board.z4) && !scene.checks.isBusy)
        expectEqual(scene.checks.sent(for: board.z4)?.state, nil)
        scene.settle()
        expectEqual(decisions.requests.count, 0)
    },
    test("it follows the board: a year typed, one taken away, the type left") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Vintages.aged]))
        scene.settleFormulas()
        scene.year(1995, of: board.z4)
        expectEqual(scene.warnings(of: board.z4), [])
        expectEqual(scene.count(Vintages.old, of: board.vintage), 0)
        scene.year(2010, of: board.benz)
        expectEqual(scene.warnings(of: board.benz), [Vintages.old])
        // Nothing to say it of, nothing said.
        scene.year(nil, of: board.benz)
        expectEqual(scene.warnings(of: board.benz), [])
        expectEqual(scene.standings(of: board.benz), [Vintages.old: .unanswered(nil)])
        scene.editor.undo()
        scene.settleFormulas()
        expectEqual(scene.warnings(of: board.benz), [Vintages.old])
        scene.editor.transact { $0.update(inFile: board.benz) { $0[IsAProperty.self] = nil } }
        scene.settleFormulas()
        expectEqual(scene.warnings(of: board.benz), [])
        expectEqual(scene.count(Vintages.old, of: board.vintage), 0)
        expect(!scene.checks.hasCheck(board.benz))
    },
    test("ignored on a shape it warns of nothing there, and a rule with another formula is the same rule") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Vintages.aged]))
        scene.settleFormulas()
        let issue = try require(scene.editor.validation?.result(for: board.z4)?.issues.first)
        expectEqual(issue.actions.map(\.title), ["Ignore", "Show Rule"])
        try require(issue.actions.first).perform()
        scene.settleFormulas()
        expectEqual(scene.warnings(of: board.z4), [])
        expectEqual(scene.standings(of: board.z4), [Vintages.old: .ignored])
        expectEqual(scene.count(Vintages.old, of: board.vintage), 0)
        scene.write([Rule(says: Vintages.old, formula: FormulaText("year(today) - year >= 40"))], of: board.vintage)
        expectEqual(scene.warnings(of: board.z4), [])
        expectEqual(scene.warnings(of: board.benz), [Vintages.old], "36 years old")
        scene.editor.ruleWriter?.stopIgnoring(Vintages.old, on: board.z4)
        scene.settleFormulas()
        expectEqual(scene.count(Vintages.old, of: board.vintage), 2)
    },
    test("a formula that isn't yes or no is the type's slip, and its shapes are told nothing") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Rule(says: Vintages.old, formula: FormulaText("year(today) - year"))]))
        scene.settleFormulas()
        expectEqual(scene.editor.formulas?.slip(ofGiver: board.vintage, "$rule:" + Vintages.old)?.line, "A rule is yes or no.")
        expectEqual(scene.warnings(of: board.z4), [])
        expectEqual(scene.standings(of: board.z4), [Vintages.old: .unanswered("waits for Vintage")])
        scene.write([Vintages.aged], of: board.vintage)
        expectEqual(scene.warnings(of: board.z4), [Vintages.old])
    },
    test("a rule of a formula alone is called by it, by what things are called now, and two types' rules of one sentence are two") {
        let board = Vintages(), recent = ShapeID()
        var shapes = board.shapes([Rule(says: "", formula: FormulaText(Vintages.formula)), Rule(says: Vintages.old, formula: FormulaText("year < 2005"))])
        var other = typeCard("Recent", id: recent, at: CGPoint(x: 0, y: 200))
        other[TypeSchemaProperty.self] = SchemaText(Vintages.schema([Rule(says: Vintages.old, formula: FormulaText("year > 2000"))]))
        shapes.append(other)
        shapes[3][IsAProperty.self] = [TypeLink(board.vintage), TypeLink(recent)]
        let scene = try RuleScene(shapes)
        scene.settleFormulas()
        expectEqual(scene.warnings(of: board.z4).sorted(), ["= " + Vintages.formula, Vintages.old])
        expectEqual(scene.count(Vintages.formula, of: board.vintage), 1)
        expectEqual([scene.count(Vintages.old, of: board.vintage), scene.count(Vintages.old, of: recent)], [1, 0])
        scene.editor.ruleWriter?.ignore(Vintages.formula, on: board.z4)
        scene.settleFormulas()
        expectEqual(scene.warnings(of: board.z4), [Vintages.old])
    },
    test("beside one a model judges: it alone is asked, told what the other came to and the answers among the shape's values, and each warns") {
        let board = Vintages(), decisions = answering(["all": 0.1, "r0": 0.9])
        var shapes = board.shapes()
        let kept = #"{"type": "object", "properties": {"$rules": {"const": \#(RuleBook.literal([Rule(says: Vintages.noDamage), Vintages.aged]))}, "#
        shapes[0][TypeSchemaProperty.self] = SchemaText(kept + #""year": {"type": "number"}, "age": {"type": "number", "x-canvas-formula": "year(today) - year"}}}"#)
        let scene = try RuleScene(shapes, decisions: decisions)
        scene.settle()
        expectEqual(decisions.requests.count, 4)
        let sent = try require(scene.checks.check(of: board.z4)?.verdict)
        expectEqual(sent.rules.map(\.rule.says), [Vintages.noDamage])
        expectEqual(sent.sent.state["rules worked out already, true where it meets them"], [Vintages.old: false])
        expectEqual(sent.sent.state["shape"]?["values"], ["year": 2005, "age": 21])
        expectEqual(scene.warnings(of: board.z4), [Vintages.old, Vintages.noDamage])
        expectEqual(scene.warnings(of: board.benz), [Vintages.noDamage])
        expectEqual(scene.standings(of: board.z4), [Vintages.noDamage: .flags, Vintages.old: .flags])
        // An answer that moves is another thing to be told.
        scene.year(2004, of: board.z4)
        scene.settle()
        expectEqual(decisions.requests.last?.state["shape"]?["values"], ["year": 2004, "age": 22])
        // Given a formula, the other goes to nobody.
        let before = decisions.requests.count
        scene.write([Rule(says: Vintages.noDamage, formula: FormulaText("year > 0")), Vintages.aged], of: board.vintage)
        scene.settle()
        expectEqual(decisions.requests.count, before)
        expectEqual(scene.warnings(of: board.z4), [Vintages.old])
        expectEqual(scene.checks.check(of: board.z4) == nil, true)
    },
    test("the shapes a formula read are what it shows for itself") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Rule(says: "The oldest of them.", formula: FormulaText("year <= min({card:is-a(\"Vintage\")}.year)"))]))
        scene.settleFormulas()
        expectEqual(scene.count("The oldest of them.", of: board.vintage), 3)
        let formulas = try require(scene.editor.ruleFormulas)
        expectEqual(formulas.shown(of: board.z4), [], "not yet asked")
        spinRunLoop(until: {
            scene.scheduler.advance(by: .milliseconds(20))
            return !formulas.shown(of: board.z4).isEmpty
        })
        expectEqual(formulas.shown(of: board.z4).map(\.label), ["The oldest of them."])
        expectEqual(Set(formulas.shown(of: board.z4).first?.shapes ?? []), [board.benz, board.bronco, board.z4, board.mustang])
        scene.year(1990, of: board.z4)
        expectEqual(formulas.shown(of: board.z4), [], "asked again once an answer moved")
    },
    test("what a formula read stays through a commit that only moves shapes, drag after drag") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Rule(says: "The oldest of them.", formula: FormulaText("year <= min({card:is-a(\"Vintage\")}.year)"))]))
        scene.settleFormulas()
        let formulas = try require(scene.editor.ruleFormulas)
        _ = formulas.shown(of: board.z4)
        spinRunLoop(until: {
            scene.scheduler.advance(by: .milliseconds(20))
            return !formulas.shown(of: board.z4).isEmpty
        })
        let shown = formulas.shown(of: board.z4)
        expect(!shown.isEmpty)
        for _ in 0..<3 {
            scene.editor.transact("Move") { $0.translate([board.z4], by: CGPoint(x: 10, y: 5)) }
            expectEqual(formulas.shown(of: board.z4), shown, "still what it read, with nothing asked again")
        }
    },
    test("a formula is kept with the shapes it names as the step that wrote it ends, whoever wrote it, so a rename changes nothing and a copy names its copies") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([]))
        scene.settleFormulas()
        scene.editor.transact("Edit Schema") {
            $0.update(inFile: board.vintage) { $0[TypeSchemaProperty.self] = SchemaText(Vintages.schema([Rule(says: "As old as the Mustang.", formula: FormulaText("year <= {\"Ford Mustang\"}.year"))])) }
        }
        scene.settleFormulas()
        let kept = try require(RuleBook.rules(of: board.vintage, in: scene.editor).first?.formula)
        expectEqual(kept.names, ["Ford Mustang": board.mustang])
        expectEqual(scene.count("As old as the Mustang.", of: board.vintage), 3)
        scene.editor.transact { $0.update(inFile: board.mustang) { $0[TitleProperty.self] = "The Pony" } }
        scene.settleFormulas()
        expectEqual(scene.count("As old as the Mustang.", of: board.vintage), 3)
        expectEqual(scene.editor.ruleWords(Rule(says: "", formula: kept), of: board.vintage), "= year <= {\"The Pony\"}.year")
        let copy = ShapeID(), text = try require(scene.editor.shape(inFile: board.vintage)?[TypeSchemaProperty.self])
        expectEqual(RuleBook.rules(inSchema: text.renamingShapes { $0 == board.mustang ? copy : nil }.text).first?.formula?.names, ["Ford Mustang": copy])
        var named: [ShapeID] = []
        text.forEachNamedShape { named.append($0) }
        expectEqual(named, [board.mustang])
        // Undone, the schema is as it was, names and all.
        scene.editor.undo()
        scene.editor.undo()
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [])
        expect(!scene.editor.undoHistory.canUndo)
    },
])

@MainActor let ruleFormulaPanelTests = Suite("A rule's formula in the panel", [
    test("the = in a rule's corner begins a formula: the keyboard on its line, typed as keyed, kept on Return as one step with the count beside it") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Rule(says: Vintages.old)]))
        let panel = RulesPanelWindow(scene)
        defer { panel.window.close() }
        try panel.show(board.vintage, on: .of(RulesTab.self))
        panel.window.spin { panel.starts.count == 1 }
        try require(panel.starts.first).performClick(nil)
        panel.window.spin { panel.boxes.count == 3 && panel.window.firstResponder === panel.boxes[1] }
        expect(panel.window.firstResponder === panel.boxes[1], "the keyboard is on the formula's line")
        panel.window.type("year(today) - year >= 25")
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: Vintages.old)], "nothing is written while it is typed")
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Vintages.aged])
        expectEqual(scene.editor.undoHistory.undoName, "Change Rules")
        scene.settleFormulas()
        panel.window.spin { panel.buttons.count == 1 }
        expectEqual(panel.starts.count, 0)
        try require(panel.buttons.first).performClick(nil)
        scene.scheduler.advance(by: .zero)
        expectEqual(scene.editor.issueWalk?.currentRow?.shape, board.z4, "its count begins the walk, as any rule's")
        scene.editor.issueWalk?.end()
        scene.editor.undo()
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: Vintages.old)])
        expect(!scene.editor.undoHistory.canUndo)
    },
    test("= typed first in add rule is a rule with a formula and no words; typed under a sentence it is that sentence's") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([]))
        let panel = RulesPanelWindow(scene)
        defer { panel.window.close() }
        try panel.show(board.vintage, on: .of(RulesTab.self))
        panel.window.spin { panel.boxes.count == 1 }
        panel.type("= year > 1960", in: panel.boxes[0])
        panel.window.spin { panel.boxes.count == 3 }
        expectEqual(panel.boxes.map(\.string), ["", "year > 1960", ""])
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: "", formula: FormulaText("year > 1960"))])
        let add = panel.boxes[2]
        panel.window.makeFirstResponder(add)
        panel.window.type(Vintages.old)
        panel.window.press(Chord(Key.return, .shift))
        panel.window.type("=year(today) - year >= 25")
        panel.window.pressReturn()
        panel.window.spin { panel.boxes.count == 5 }
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor).last, Vintages.aged)
        // The words of a rule that had none are typed where they would stand.
        panel.type("Newer than 1960.", in: panel.boxes[0])
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor).first, Rule(says: "Newer than 1960.", formula: FormulaText("year > 1960")))
        scene.settleFormulas()
        expectEqual(scene.warnings(of: board.z4), [Vintages.old])
    },
    test("a model that can't be reached is said over a type's rules only where one of them, or of those it builds on, is the model's to judge; a formula's goes on checking") {
        for (rules, says) in [([Vintages.aged], false), ([Vintages.aged, Rule(says: Vintages.noDamage)], true)] {
            let board = Vintages(), decisions = ScriptedDecisionModel(), classic = ShapeID(), boat = ShapeID()
            decisions.fallback = { _ in .failure(DecisionModelError(.network("offline"), provider: "TypeSafe")) }
            var boats = typeCard("Boat", id: boat)
            boats[TypeSchemaProperty.self] = SchemaText(Vintages.schema([Rule(says: Vintages.noDamage)]))
            let scene = try RuleScene(board.shapes(rules) + [typeCard("Classic", builds: [board.vintage], id: classic), boats, card("Tern", of: [boat])], decisions: decisions)
            scene.settle()
            expect(scene.checks.failure != nil)
            expectEqual(scene.warnings(of: board.z4), [Vintages.old])
            let panel = RulesPanelWindow(scene)
            defer { panel.window.close() }
            // What can be pressed on each: Retry, and each rule's count, or the rule a type has from another, which goes there.
            for (type, count) in [(board.vintage, 1), (classic, rules.count), (boat, 0)] {
                try panel.show(type, on: .of(RulesTab.self))
                let wanted = count + (says || type == boat ? 1 : 0)
                panel.window.spin { panel.buttons.count == wanted }
                expectEqual(panel.buttons.count, wanted, "\(scene.editor.shape(inFile: type)?[TitleProperty.self] ?? "") with \(rules.count) rules")
            }
        }
    },
    test("a formula is typed over where it stands; a slip is kept beside the one that reads, which goes on checking, and is said under it once it is left") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Vintages.aged]))
        scene.settleFormulas()
        let panel = RulesPanelWindow(scene)
        defer { panel.window.close() }
        try panel.show(board.vintage, on: .of(RulesTab.self))
        panel.window.spin { panel.boxes.count == 3 }
        let box = panel.boxes[1], formulas = try require(scene.editor.ruleFormulas)
        expectEqual(box.string, Vintages.formula)
        expectEqual(box.accessibilityLabel(), "Rule 1 formula")
        panel.window.makeFirstResponder(box)
        box.selectAll(nil)
        panel.window.type("year(today) - yaer >= 40")
        panel.window.pressReturn()
        panel.window.settle()
        let kept = try require(RuleBook.rules(of: board.vintage, in: scene.editor).first)
        expectEqual(kept, Rule(says: Vintages.old, formula: FormulaText(Vintages.formula), draft: "year(today) - yaer >= 40"))
        expectEqual(formulas.problem(of: kept, in: board.vintage)?.line, "Nothing is called “yaer”; “year”?")
        scene.settleFormulas()
        expectEqual(scene.warnings(of: board.z4), [Vintages.old], "still checked by the one before")
        expectEqual(box.string, "year(today) - yaer >= 40")
        box.selectAll(nil)
        panel.window.type("= year(today) - year >= 40")
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: Vintages.old, formula: FormulaText("year(today) - year >= 40"))])
        // A number is no yes or no: kept, and said so.
        box.selectAll(nil)
        panel.window.type("year(today) - year")
        panel.window.pressReturn()
        panel.window.settle()
        scene.settleFormulas()
        expectEqual(formulas.problem(of: try require(RuleBook.rules(of: board.vintage, in: scene.editor).first), in: board.vintage)?.line, "A rule is yes or no.")
    },
    test("emptied and left, a formula is as it was; emptied with Return it goes, and a model judges the sentence, for which none is asked for again; a rule of a formula alone goes with it") {
        let board = Vintages(), model = ScriptedLanguageModel()
        let scene = try RuleScene(board.shapes([Vintages.aged, Rule(says: "", formula: FormulaText("year > 1960"))]), language: model, asksFormulas: true)
        let panel = RulesPanelWindow(scene)
        defer { panel.window.close() }
        try panel.show(board.vintage, on: .of(RulesTab.self))
        panel.window.spin { panel.boxes.count == 5 }
        @MainActor func empty(_ box: NSTextView) {
            panel.window.makeFirstResponder(box)
            box.selectAll(nil)
            panel.window.press(Chord(Key.delete))
        }
        empty(panel.boxes[1])
        panel.window.makeFirstResponder(panel.boxes[0])
        panel.window.settle()
        expectEqual(panel.boxes[1].string, Vintages.formula)
        expect(!scene.editor.undoHistory.canUndo)
        empty(panel.boxes[3])
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Vintages.aged])
        panel.window.spin { panel.boxes.count == 3 }
        empty(panel.boxes[1])
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: Vintages.old)])
        panel.window.spin { panel.boxes.count == 2 }
        expectEqual(panel.boxes.count, 2)
        empty(panel.boxes[0])
        panel.window.pressReturn()
        panel.window.spin { panel.boxes.count == 1 }
        panel.type(Vintages.old, in: panel.boxes[0])
        scene.settleFormulas()
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: Vintages.old)])
        expectEqual(model.requests.count, 0)
    },
    test("a sentence changed keeps its formula, and one emptied leaves the formula to be the rule") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Vintages.aged]))
        let panel = RulesPanelWindow(scene)
        defer { panel.window.close() }
        try panel.show(board.vintage, on: .of(RulesTab.self))
        panel.window.spin { panel.boxes.count == 3 }
        panel.window.makeFirstResponder(panel.boxes[0])
        panel.boxes[0].selectAll(nil)
        panel.window.type("A real vintage.")
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: "A real vintage.", formula: FormulaText(Vintages.formula))])
        panel.boxes[0].selectAll(nil)
        panel.window.press(Chord(Key.delete))
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: "", formula: FormulaText(Vintages.formula))])
    },
    test("by keys: Tab goes from a sentence to its formula and on, Shift-Tab back; in a formula, what it reads is asked to be lit, and let go as the keyboard leaves") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Vintages.aged, Rule(says: Vintages.noDamage)]), decisions: answering(["all": 0.9, "r0": 0.1]))
        scene.settle()
        let panel = RulesPanelWindow(scene)
        defer { panel.window.close() }
        try panel.show(board.vintage, on: .of(RulesTab.self))
        panel.window.spin { panel.boxes.count == 4 }
        let walk = KeyWalk(panel.window, editor: scene.editor, menu: nil, readers: [], settle: .both(scene.scheduler))
        walk.standardControls = ["window/flags 1", "window/Check rule 2 with a formula"]
        panel.window.makeFirstResponder(panel.boxes[0])
        panel.window.settle()
        scene.scheduler.advance(by: .milliseconds(100))
        walk.expectCycle(inOrder: ["window/Rule 1", "window/Rule 1 formula", "window/Rule 2", "window/add rule"], wraps: .closed)
        walk.expectShows([walk.focus])
        let light = try require(scene.editor.formulaLight)
        expectEqual(light.focused, nil)
        panel.window.makeFirstResponder(panel.boxes[1])
        panel.window.settle()
        expectEqual(light.focused, FormulaCell(board.vintage, "$rule:" + Vintages.old, .formula))
        walk.press(.tab)
        expectEqual(light.focused, nil)
    },
    test("a checked shape's section says each rule's formula under it, and what it read under Shown") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Rule(says: "The oldest of them.", formula: FormulaText("year <= min({card:is-a(\"Vintage\")}.year)"))]))
        scene.settleFormulas()
        let panel = RulesPanelWindow(scene)
        defer { panel.window.close() }
        try panel.show(board.z4, on: .of(IssuesTab.self))
        let formulas = try require(scene.editor.ruleFormulas)
        panel.window.spin {
            scene.scheduler.advance(by: .milliseconds(20))
            return !formulas.shown(of: board.z4).isEmpty && !panel.hosting.descendants(NSTableView.self).isEmpty
        }
        let table = try require(panel.hosting.descendants(NSTableView.self).first)
        expectEqual(table.numberOfRows, 5, "the rule, and the four it read")
    },
])

extension RuleScene {
    /// Draws a script and says what the run says once the file has answered.
    fileprivate func draw(_ script: String, dryRun: Bool = false) throws -> JSONValue {
        let result = try Draw.draw(script: script, dryRun: dryRun, reveal: false, program: "test", in: editor)
        settleFormulas()
        return try JSONValue(encoding: result)
    }

    fileprivate func refusal(of script: String) throws -> DrawError {
        var refused: DrawError?
        do { _ = try draw(script) } catch { refused = error as? DrawError }
        return try require(refused, "drawn: \(script)")
    }
}

private func did(_ result: JSONValue) -> [String] { (result["changes"]?.arrayValue ?? []).compactMap { $0["did"]?.stringValue } }
private func messages(_ result: JSONValue) -> [String] { (result["warnings"]?.arrayValue ?? []).compactMap { $0["message"]?.stringValue } }

@MainActor let ruleDrawTests = Suite("rules: in canvas draw", [
    test("a rule by its sentence with its formula: written beside the type's other rules, in one step, and the same again is unchanged") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Rule(says: Vintages.noDamage)]))
        let script = "card \"Vintage\" rules: {\"At least 25 years old.\": \"year(today) - year >= 25\"}"
        expectEqual(did(try scene.draw(script)), ["updated"])
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: Vintages.noDamage), Vintages.aged])
        expectEqual(scene.warnings(of: board.z4), [Vintages.old])
        expectEqual(did(try scene.draw(script)), ["unchanged"])
        scene.editor.undo()
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: Vintages.noDamage)])
    },
    test("true leaves a rule to the model, null takes one away, each where it stood; another formula is the same rule's") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([Vintages.aged, Rule(says: "", formula: FormulaText("year > 1960")), Rule(says: Vintages.noDamage)]))
        _ = try scene.draw("card \"Vintage\" rules: {\"At least 25 years old.\": \"year <= 2001\", \"= year > 1960\": null, \"Runs.\": true}")
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor),
                    [Rule(says: Vintages.old, formula: FormulaText("year <= 2001")), Rule(says: Vintages.noDamage), Rule(says: "Runs.")])
        _ = try scene.draw("card \"Vintage\" rules: {\"At least 25 years old.\": true, \"No damage is mentioned.\": null, \"Runs.\": null}")
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: Vintages.old)])
        let missed = try scene.draw("card \"Vintage\" rules: {\"Runs.\": null}")
        expectEqual(messages(missed), ["\"Vintage\": “Runs.”: it has no rule that says that, so none was taken away"])
    },
    test("a formula that can't be read is refused with where, every one of them, and so is what checks nothing, and a shape that is no type") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([]))
        let error = try scene.refusal(of: "card \"Vintage\" rules: {\"One.\": \"year(today - year\", \"Two.\": \"year >\", \"Three.\": 25, \" \": \"year\"}")
        expectEqual(error.errors.map(\.reason), ["bad_formula", "bad_formula", "invalid_value", "invalid_value"])
        expectEqual(error.errors.first?.statement, "year(today - year")
        expect(error.message.contains("“One.”"), error.message)
        let onCar = try scene.refusal(of: "card \"BMW Z4\" rules: {\"One.\": \"year > 1\"}")
        expectEqual(onCar.reason, "invalid_value")
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [])
    },
    test("a rule and the field it reads, written by one statement: its name is kept with it, and neither takes the other's away") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([]))
        _ = try scene.draw("card \"Vintage\" formulas: {\"age\": \"{\\\"Ford Mustang\\\"}.year - year\"} rules: {\"Older than the Mustang.\": \"age > 0 and year < {\\\"Ford Mustang\\\"}.year\"}")
        let kept = try require(RuleBook.rules(of: board.vintage, in: scene.editor).first?.formula)
        expectEqual(kept.names, ["Ford Mustang": board.mustang])
        let schema = try require(scene.editor.shape(inFile: board.vintage)?[TypeSchemaProperty.self]?.text)
        expect(schema.contains("\"x-canvas-formula\""), schema)
        expectEqual(scene.count("Older than the Mustang.", of: board.vintage), 4)
    },
    test("the type's row says how many shapes each flags, how many it is blank for, and the first, in a dry run too") {
        let board = Vintages()
        var shapes = board.shapes([Rule(says: Vintages.noDamage)])
        shapes[1][FieldValuesProperty.self] = nil
        let scene = try RuleScene(shapes)
        let result = try scene.draw("card \"Vintage\" rules: {\"At least 25 years old.\": \"year(today) - year >= 25\", \"Old.\": \"year\"}", dryRun: true)
        expectEqual(result["changes"]?.arrayValue?.first?["rules"],
                    ["At least 25 years old.": ["shapes": 4, "flags": 1, "blank": 1, "first": [["title": "BMW Z4"]]],
                     "Old.": ["shapes": 4, "flags": 0, "blank": 4, "first": []]])
        expectEqual(messages(result), ["\"Vintage\": “Old.”: A rule is yes or no."])
        expectEqual(RuleBook.rules(of: board.vintage, in: scene.editor), [Rule(says: Vintages.noDamage)])
    },
    test("a rule of a formula alone is written by its formula twice, and given another by the one it had, once and again the same; it has no words to leave to a model") {
        let board = Vintages()
        let scene = try RuleScene(board.shapes([]))
        @MainActor func rules() -> [Rule] { RuleBook.rules(of: board.vintage, in: scene.editor) }
        let first = "card \"Vintage\" rules: {\"year > 1960\": \"year > 1960\"}", then = "card \"Vintage\" rules: {\"= year > 1960\": \"year > 1970\"}"
        for _ in 0..<2 { _ = try scene.draw(first) }
        expectEqual(rules(), [Rule(says: "", formula: FormulaText("year > 1960"))])
        for what in ["updated", "unchanged"] {
            expectEqual(did(try scene.draw(then)), [what])
            expectEqual(rules(), [Rule(says: "", formula: FormulaText("year > 1970"))])
        }
        let refused = try scene.refusal(of: "card \"Vintage\" rules: {\"year > 1970\": true}")
        expectEqual(refused.reason, "invalid_value")
        expectEqual(rules().count, 1)
        // One word is a sentence, whatever formula another rule has.
        _ = try scene.draw("card \"Vintage\" rules: {\"New\": \"year > 1970\"}")
        expectEqual(rules().map(\.says), ["", "New"])
    },
    test("scripts that write rules, in every order and each run twice: the second run changes nothing, and what stands last is what is checked") {
        let lines = ["rules: {\"At least 25 years old.\": \"year(today) - year >= 25\"}", "rules: {\"No damage is mentioned.\": true}",
                     "rules: {\"At least 25 years old.\": \"year(today) - year >= 60\"}", "formulas: {\"age\": \"year(today) - year\"}", "rules: {\"miles < 90000\": \"miles < 90000\"}"]
        func orders(_ of: [String]) -> [[String]] {
            of.isEmpty ? [[]] : of.indices.flatMap { i in orders(of.enumerated().filter { $0.offset != i }.map(\.element)).map { [of[i]] + $0 } }
        }
        for order in orders(lines) {
            let board = Vintages(), scene = try RuleScene(board.shapes([]))
            let scripts = order.map { "card \"Vintage\" \($0)" }
            for script in scripts {
                _ = try scene.draw(script)
                expectEqual(did(try scene.draw(script)), ["unchanged"], script)
            }
            @MainActor func rules() -> [Rule] { RuleBook.rules(of: board.vintage, in: scene.editor) }
            let once = rules()
            for script in scripts { _ = try scene.draw(script) }
            expectEqual(rules(), once, "\(order)")
            let last = try require(order.last { $0.contains("At least") }).contains("60") ? 60 : 25
            expectEqual(Set(RuleBook.rules(of: board.vintage, in: scene.editor).map(\.key)), [Vintages.old, Vintages.noDamage, "miles < 90000"], "\(order)")
            expectEqual(scene.count(Vintages.old, of: board.vintage), last == 25 ? 1 : 4, "\(order)")
        }
    },
])
