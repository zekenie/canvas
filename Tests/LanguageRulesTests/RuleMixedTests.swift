import AppKit
import Canvas
import CanvasRPC
import CanvasTesting
import DecisionModels
import Formulas
import Foundation
import LanguageRules
import TestKit
import Titles
import Types
import Validation

// A type's rules of both kinds beside each other: what each is warned of, walked, ignored and counted as; what the model that judges is
// asked again for; and a formula that comes to nothing, or can't.

private let older = "Older than the Mustang.", roomy = "Seats its family."

/// Vintages whose type judges one rule and works out two, and a model that says which cars break the judged one, by title.
@MainActor
private final class Both {
    let board = Vintages()
    let decisions = ScriptedDecisionModel()
    var broken: Set<String> = ["BMW Z4", "Ford Bronco"]
    private(set) var scene: RuleScene!
    var editor: CanvasEditor { scene.editor }
    var z4: ShapeID { board.z4 }

    init(_ rules: [Rule] = [Rule(says: Vintages.noDamage), Vintages.aged, Rule(says: "", formula: FormulaText("year > 1970"))]) throws {
        decisions.fallback = { [unowned self] request in
            let breaks = request.state["shape"]?["title"]?.stringValue.map(broken.contains) ?? false
            return .success(DecisionAnswers(model: "scripted", yes: Dictionary(uniqueKeysWithValues: request.questions.map { ($0.id, breaks == ($0.id != "all") ? 0.9 : 0.1) })))
        }
        scene = try RuleScene(board.shapes(rules), decisions: decisions)
        scene.settle()
    }

    func key(_ says: String) -> RuleKey { RuleKey(type: board.vintage, says: says) }
    /// The titles the model was asked about since `count` requests.
    func asked(since count: Int) -> [String] { decisions.requests.dropFirst(count).compactMap { $0.state["shape"]?["title"]?.stringValue }.sorted() }
}

@MainActor let ruleMixedTests = Suite("Rules of both kinds", [
    test("each warns, is counted and walked as any rule; an ignored one of either is neither, its row saying so, and comes back with an undo") {
        let both = try Both(), walk = try require(both.editor.issueWalk)
        expectEqual(both.scene.warnings(of: both.z4), [Vintages.old, Vintages.noDamage])
        expectEqual(both.scene.warnings(of: both.board.mustang), ["= year > 1970"])
        for says in [Vintages.old, Vintages.noDamage] {
            let count = both.scene.count(says, of: both.board.vintage)
            walk.begin(try require(both.editor.registry.issueScope(for: both.key(says).source, in: both.editor)), at: .shape(both.z4))
            expectEqual(walk.rows.map(\.shape).contains(both.z4), true)
            expectEqual(walk.rows.count, count, "\(says): a row for each it counts")
            both.editor.ruleWriter?.ignore(says, on: both.z4)
            both.scene.settle()
            both.scene.scheduler.advance(by: .zero)
            expectEqual(walk.rows.first { $0.shape == both.z4 }?.state, .ignored, says)
            expectEqual(both.scene.count(says, of: both.board.vintage), count - 1, says)
            expect(!both.scene.warnings(of: both.z4).contains(says))
            expectEqual(both.scene.warnings(of: both.z4).count, 1, "the other stands")
            both.editor.undo()
            both.scene.settle()
            expectEqual(both.scene.count(says, of: both.board.vintage), count, says)
            walk.end()
        }
        both.editor.ruleWriter?.ignore(Vintages.old, on: both.z4)
        both.editor.ruleWriter?.ignore(Vintages.noDamage, on: both.z4)
        both.scene.settle()
        expectEqual(both.scene.warnings(of: both.z4), [])
        expectEqual(both.editor.validation?.result(for: both.z4)?.issues.count ?? 0, 0, "no ring")
    },
    test("an ignore lapses as its sentence changes, whichever checks it; a formula changed under it, or given to it, leaves it") {
        let both = try Both([Rule(says: Vintages.noDamage), Vintages.aged])
        both.editor.ruleWriter?.ignore(Vintages.old, on: both.z4)
        both.editor.ruleWriter?.ignore(Vintages.noDamage, on: both.z4)
        both.scene.write([Rule(says: Vintages.noDamage, formula: FormulaText("miles > 0")), Rule(says: Vintages.old, formula: FormulaText("year < 1800"))], of: both.board.vintage)
        both.scene.settle()
        expectEqual(both.scene.warnings(of: both.z4), [])
        expectEqual(both.scene.standings(of: both.z4), [Vintages.noDamage: .ignored, Vintages.old: .ignored])
        both.scene.write([Rule(says: Vintages.noDamage), Rule(says: "Old enough.", formula: FormulaText("year < 1800"))], of: both.board.vintage)
        both.scene.settle()
        expectEqual(both.scene.warnings(of: both.z4), ["Old enough."])
        both.scene.write([Rule(says: "It is whole."), Rule(says: "Old enough.", formula: FormulaText("year < 1800"))], of: both.board.vintage)
        both.scene.settle()
        expectEqual(both.scene.warnings(of: both.z4), ["Old enough.", "It is whole."])
    },
    test("with nothing to reach a model by, the rules worked out say what they came to, and a shape says why of the others alone") {
        let decisions = ScriptedDecisionModel(), board = Vintages()
        decisions.fallback = { _ in .failure(DecisionModelError(.noKey, provider: "TypeSafe")) }
        let scene = try RuleScene(board.shapes(), decisions: decisions)
        scene.settle()
        expectEqual(scene.warnings(of: board.z4), [Vintages.old])
        expectEqual(scene.standings(of: board.z4)[Vintages.old], .flags)
        expect(scene.checks.check(of: board.z4) != nil, "what the model would judge failed")
        scene.write([Vintages.aged], of: board.vintage)
        scene.settle()
        expect(scene.checks.check(of: board.z4) == nil, "and nothing failed where nothing is judged")
        expect(scene.checks.failure == nil)
        expectEqual(scene.warnings(of: board.z4), [Vintages.old])
    },
    test("a sentence rewritten, its formula edited, then both: undone one by one, each warning is the one of that step, and redone") {
        let both = try Both([Vintages.aged]), type = both.board.vintage
        let steps = [Rule(says: "At least 30 years old.", formula: Vintages.aged.formula), Rule(says: "At least 30 years old.", formula: FormulaText("year(today) - year >= 60")),
                     Rule(says: "A car of the seventies.", formula: FormulaText("year > 1969 and year < 1980"))]
        var said: [[[String]]] = []
        @MainActor func say() -> [[String]] { [both.z4, both.board.mustang, both.board.bronco, both.board.benz].map(both.scene.warnings) }
        said.append(say())
        for rule in steps {
            both.scene.write([rule], of: type)
            said.append(say())
        }
        let thirty = ["At least 30 years old."], seventies = ["A car of the seventies."]
        expectEqual(said, [[[Vintages.old], [], [], []], [thirty, [], [], []], [thirty, thirty, thirty, thirty], [seventies, seventies, [], seventies]])
        for i in steps.indices.reversed() {
            both.editor.undo()
            both.scene.settle()
            expectEqual(say(), said[i], "undone to \(i)")
        }
        for i in steps.indices {
            both.editor.redo()
            both.scene.settle()
            expectEqual(say(), said[i + 1], "redone to \(i + 1)")
        }
        expectEqual(both.decisions.requests.count, 0)
    },
    test("a formula whose shape is deleted is its type's to mend and checks nothing until it is back; words and a blank flag nobody") {
        let both = try Both([])
        both.scene.write([Rule(says: older, formula: FormulaText("year < {\"Ford Mustang\"}.year"))], of: both.board.vintage)
        expectEqual(both.scene.warnings(of: both.z4), [older])
        both.editor.transact("Delete") { $0.delete([both.board.mustang]) }
        both.scene.settle()
        for car in [both.z4, both.board.benz, both.board.bronco] {
            expectEqual(both.scene.warnings(of: car), [])
            guard case .unanswered? = both.scene.standings(of: car)[older] else { throw Unexpected(said: "\(both.scene.standings(of: car))") }
        }
        expectEqual(both.scene.count(older, of: both.board.vintage), 0)
        expect(both.editor.formulas?.problem(ofGiver: both.board.vintage, RuleFormulas.slot(of: Rule(says: older))) != nil)
        both.editor.undo()
        both.scene.settle()
        expectEqual(both.scene.warnings(of: both.z4), [older])
        for value in [JSONValue.string("soon"), nil] as [JSONValue?] {
            both.scene.year(value, of: both.z4)
            expectEqual(both.scene.warnings(of: both.z4), [], "\(value?.compactText ?? "blank")")
        }
    },
    test("a rule over fields that go round, and one that asks for what is warned of, flag nobody and come to rest") {
        let board = Vintages()
        for (schema, what) in [(#"{"type": "object", "properties": {"$rules": {"const": [{"says": "One.", "formula": "a > 3"}]}, "a": {"type": "number", "x-canvas-formula": "b + 1"}, "b": {"type": "number", "x-canvas-formula": "a + 1"}}}"#, "round"),
                               (#"{"type": "object", "properties": {"$rules": {"const": [{"says": "One.", "formula": "count({:warned}) = 0"}]}}}"#, "of warnings")] {
            var shapes = board.shapes([])
            shapes[0][TypeSchemaProperty.self] = SchemaText(schema)
            let scene = try RuleScene(shapes)
            scene.settle()
            for car in [board.z4, board.benz] {
                expectEqual(scene.warnings(of: car), [], what)
                guard case .unanswered? = scene.standings(of: car)["One."] else { throw Unexpected(said: "\(what): \(scene.standings(of: car))") }
            }
            expectEqual(scene.count("One.", of: board.vintage), 0)
        }
    },
    test("the model is asked again only of what it reads: not as a formula's answer moves and comes to the same, not as one about other shapes does") {
        // Every car's rule reads every other's miles; none says which car they were.
        let both = try Both([Rule(says: Vintages.noDamage), Rule(says: roomy, formula: FormulaText("sum({:is-a(\"Vintage\")}.miles) < 1000"))])
        expectEqual(both.asked(since: 0).count, 4)
        var count = both.decisions.requests.count
        @MainActor func miles(_ miles: Double, of car: ShapeID) {
            both.editor.transact("Change Miles") { $0.update(inFile: car) { $0[FieldValuesProperty.self] = FieldValues(["year": 2005, "miles": .number(miles)]) } }
            both.scene.settle()
        }
        miles(10, of: both.z4)
        expectEqual(both.asked(since: count), ["BMW Z4"], "the one whose values it reads")
        count = both.decisions.requests.count
        miles(20, of: both.z4)
        expectEqual(both.asked(since: count), ["BMW Z4"])
        count = both.decisions.requests.count
        // Where the answer is another, the model is told it.
        miles(5000, of: both.z4)
        expectEqual(both.asked(since: count), ["BMW Z4", "Ford Bronco", "Ford Mustang", "Mercedes 300D"])
        count = both.decisions.requests.count
        both.scene.write([Rule(says: Vintages.noDamage), Rule(says: roomy, formula: FormulaText("sum({:is-a(\"Vintage\")}.miles) < 2000"))], of: both.board.vintage)
        both.scene.settle()
        expectEqual(both.asked(since: count), [], "another formula that comes to the same")
    },
])

private struct Unexpected: Error, CustomStringConvertible {
    let said: String
    var description: String { said }
}
