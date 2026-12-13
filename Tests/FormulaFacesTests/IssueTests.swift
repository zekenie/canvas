@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Foundation
import TestKit
import Validation

// What is wrong with formulas, as issues: a slip in a giver's formula, a loop, a shape's own values.

@MainActor private func issues(_ stage: Stage, _ shape: Int) -> [ValidationIssue] {
    stage.editor.validation?.result(for: id(shape))?.issues ?? []
}

@MainActor let issueTests = Suite("Formula issues", [
    test("a slip is an error on the type that has it, said once with what was meant, and on none of its shapes") {
        var records = customers()
        let index = try require(records.firstIndex { $0.id == id(1) })
        records[index] = type(1, "Customer", 40, 92, 250, 150, tint: 0x2FA7A7, [("name", nil), ("region", nil), ("average order", "avg(ordrs.total)")])
        let stage = try Stage(records)
        let giver = issues(stage, 1)
        expectEqual(giver.map(\.message), ["Nothing is called “ordrs”; “orders”?"])
        expectEqual(giver.map(\.severity), [.error])
        expectEqual(giver.map(\.field), ["averageOrder"])
        for customer in [11, 12, 13] { expectEqual(issues(stage, customer).map(\.message), [], "Customer \(customer) only waits for it") }
        // Fixed, it goes.
        stage.editor.transact("Fix") { transaction in
            transaction.update(inFile: id(1)) { record in
                var recipe = record[Recipes.self] ?? Recipe()
                recipe.fields[2].formula = "avg(orders.total)"
                record[Recipes.self] = recipe
            }
        }
        stage.editor.formulas?.namesDidChange()
        try stage.settle()
        expectEqual(issues(stage, 1).map(\.message), [])
    },
    test("a type no shape is of says its slip too, and stops as it is mended, though no answer moves") {
        let records = [type(1, "Customer", 40, 92, 250, 150, tint: 0x2FA7A7, [("name", nil), ("average order", "avg(name")]),
                       type(2, "Order", 40, 588, 250, 150, tint: 0xD9A511, [("total", nil)])]
        let stage = try Stage(records)
        expectEqual(issues(stage, 1).count, 1)
        @MainActor func give(_ formula: String?) throws {
            stage.editor.transact("Formula") { transaction in
                transaction.update(inFile: id(1)) { record in
                    var recipe = record[Recipes.self] ?? Recipe()
                    recipe.fields[1].formula = formula
                    record[Recipes.self] = recipe
                }
            }
            stage.index.namesDidChange()
            try stage.wait(200)
        }
        try give("name")
        expectEqual(issues(stage, 1).map(\.message), [])
        try give("nmae")
        expectEqual(issues(stage, 1).map(\.message), ["Nothing is called “nmae”; “name”?"])
        try give(nil)
        expectEqual(issues(stage, 1).map(\.message), [], "taken away")
        try give("nmae")
        stage.editor.transact("Delete") { $0.delete([id(1)]) }
        stage.index.namesDidChange()
        try stage.wait(200)
        stage.editor.undo()
        stage.index.namesDidChange()
        try stage.wait(200)
        expectEqual(issues(stage, 1).count, 1, "brought back, it is wrong again")
    },
    test("a slip that only shows as a shape is worked out, a name its arrows have as well, is the type's to say, and goes with what made it one") {
        var records = customers()
        let wire = try require(records.firstIndex { $0.id == id(30) })
        records[wire][Typed.self] = TypedValues(values: ["total": 5])
        let relationship = try require(records.firstIndex { $0.id == id(3) })
        records[relationship][Recipes.self]?.fields = [Recipe.Field(key: "total", label: "total")]
        let stage = try Stage(records)
        expectEqual(issues(stage, 1).map(\.message), ["“total” is on Order and on Placed by; “arrow.total”?"])
        expectEqual(issues(stage, 1).map(\.field), ["averageOrder"])
        expectEqual(issues(stage, 11).map(\.message), [])
        stage.editor.transact("Fields") { transaction in
            transaction.update(inFile: id(3)) { $0[Recipes.self]?.fields = [] }
            transaction.update(inFile: id(30)) { $0[Typed.self] = nil }
        }
        stage.index.namesDidChange()
        try stage.wait(200)
        expectEqual(issues(stage, 1).map(\.message), [])
        stage.editor.undo()
        stage.index.namesDidChange()
        try stage.wait(200)
        expectEqual(issues(stage, 1).count, 1)
    },
    test("a slip is said by what the names are called on the board, a type's and a shape's own: both are kept by key") {
        var records = customers()
        let (type, card) = (try require(records.firstIndex { $0.id == id(1) }), try require(records.firstIndex { $0.id == id(12) }))
        let formula = "count(orders[total > averageOrder])", said = "An Order has no “average order”; “me.average order”?"
        records[type][Recipes.self]?.fields.append(Recipe.Field(key: "above", label: "above", formula: formula))
        records[card][FormulasProperty.self] = ShapeFormulas(["own": KeptFormula(FormulaText(formula))])
        let stage = try Stage(records)
        expectEqual(stage.index.problem(ofGiver: id(1), "above")?.message, "An Order has no “averageOrder”.", "as it is kept")
        expectEqual(issues(stage, 1).map(\.message), [said])
        expectEqual(issues(stage, 12).map(\.message), [said])
        expectEqual(issues(stage, 12).map(\.field), ["own"])
        expectEqual(issues(stage, 11).map(\.message), [], "what waits for the type says nothing")
    },
    test("a loop is an error on each shape in it, and one that only reads it has none") {
        var records = steps()
        records.append(wire(35, 10, 13, of: 2))
        let stage = try Stage(records)
        for shape in [10, 11, 12, 13] {
            let found = issues(stage, shape)
            expectEqual(found.map(\.message), ["Design, Build, Copy and Test wait for each other."], "shape \(shape)")
            expectEqual(found.map(\.field), ["ends"])
        }
        expectEqual(issues(stage, 14).map(\.message), [], "Launch waits for them and says nothing of it")
        // Take the arrow away: the loop and its issues go.
        stage.editor.transact("Delete") { $0.delete([id(35)]) }
        try stage.settle()
        for shape in [10, 11, 12, 13, 14] { expectEqual(issues(stage, shape).map(\.message), [], "shape \(shape) after the arrow went") }
    },
    test("a value that can't be worked with is an error on the shape that read it, an answer that doesn't fit is one too") {
        var records = customers()
        let index = try require(records.firstIndex { $0.id == id(1) })
        records[index] = type(1, "Customer", 40, 92, 250, 150, tint: 0x2FA7A7, [("name", nil), ("region", nil), ("average order", "region * 2")])
        let stage = try Stage(records)
        let found = issues(stage, 11)
        expectEqual(found.count, 1)
        expect(found.first?.message.contains("“West”") == true, "\(found.map(\.message))")
        expectEqual(found.first?.severity, .error)
        expectEqual(found.first?.field, "averageOrder")
    },
    test("an answer waiting for its first answer says nothing, and :invalid waits for the answers") {
        let stage = try Stage(customers())
        for shape in [1, 2, 11, 12, 13, 21] { expectEqual(issues(stage, shape).map(\.message), [], "shape \(shape)") }
        expect(stage.editor.validation?.results.values.allSatisfy(\.isValid) ?? false)
    },
])
