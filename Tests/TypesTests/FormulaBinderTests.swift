@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Mentions
import Queries
import TestKit
import Titles
import Topology
import Types

// The names of a type's formulas, kept with what they name as the step that writes them closes, whoever wrote them (`FormulaBinder`).

@MainActor private struct Desk {
    let editor: CanvasEditor
    let customer: ShapeID, order: ShapeID, placed: ShapeID, orders: ShapeID

    /// A Customer, an Order and the relationship between them, whose arrow from the Customer makes its row `orders`.
    init(customer formula: String? = nil, linked: Bool = true, file: CanvasFile? = nil) throws {
        editor = try bondEditor(file: file, more: [QueriesPlugin(), TitleQueriesPlugin(), TypeQueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin()])
        customer = editor.addType(Self.schema(formula), title: "Customer")
        order = editor.addType(#"{"properties": {"total": {"type": "number", "title": "order total"}}}"#, title: "Order")
        placed = editor.addRelationshipType("Placed by")
        orders = linked ? editor.addBond(customer, placed, name: "orders") : ShapeID()
        if linked { editor.addBond(placed, order) }
        editor.settleFormulas()
    }

    static func schema(_ formula: String?) -> String {
        """
        {
          "properties": {
            "region": {"enum": ["East", "West"]},
            "averageOrder": {"type": "number"\(formula.map { #", "x-canvas-formula": "\#($0)""# } ?? "")}
          }
        }
        """
    }

    func kept(_ type: ShapeID? = nil) -> FormulaText? { editor.fieldDefiner?.formula(ofField: "averageOrder", in: type ?? customer).formula }

    func write(_ formula: String?, coalescing key: String? = nil) {
        editor.transact("Change JSON", coalescing: key) { $0.update(inFile: customer) { $0[TypeSchemaProperty.self] = SchemaText(Self.schema(formula)) } }
    }

    var steps: Int {
        var count = 0
        let redo = editor
        while redo.canUndo { redo.undo(); count += 1 }
        for _ in 0..<count { redo.redo() }
        return count
    }
}

extension CanvasEditor {
    /// Lets what formulas have to work out land.
    fileprivate func settleFormulas() {
        guard let scheduler = scheduler as? ManualScheduler else { return }
        scheduler.advance(by: .zero)
        guard formulas?.isBusy == true else { return }
        spinRunLoop(until: {
            scheduler.advance(by: .milliseconds(200))
            return self.formulas?.isBusy != true
        }, timeout: 5)
    }
}

@MainActor let formulaBinderTests = Suite("The names of a type's formulas, kept", [
    test("a formula written in a type's schema is kept with the shapes it names, each value by its key, in the step that wrote it; the rest of the text stays as typed") {
        let desk = try Desk()
        let before = desk.editor.schema(desk.customer), steps = desk.steps
        desk.write("avg(orders.'order total')")
        expectEqual(desk.kept(), FormulaText("avg(orders.total)", names: ["orders": desk.orders]))
        let written = try require(desk.editor.schema(desk.customer))
        let id = desk.orders.rawValue.uuidString
        expectEqual(written, """
        {
          "properties": {
            "$formulas": {"const": {"averageOrder": {"names": {"orders": "\(id)"}}}},
            "region": {"enum": ["East", "West"]},
            "averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}
          }
        }
        """)
        expectEqual(desk.steps, steps + 1)
        desk.editor.undo()
        expectEqual(desk.editor.schema(desk.customer), before)
        expectEqual(desk.editor.undoHistory.redoName, "Change JSON")
        desk.editor.redo()
        expectEqual(desk.editor.schema(desk.customer), written)
    },
    test("a row renamed later is still the row the formula reads") {
        let desk = try Desk()
        desk.write("avg(orders.total)")
        desk.editor.transact { $0.update(desk.orders, as: Bond.self) { $0.props.text = MentionText(plain: "purchases") } }
        let index = try require(desk.editor.formulas), kept = try require(desk.kept())
        expectEqual(index.problem(with: kept, for: FormulaNamesKey([desk.customer])), nil)
        expectEqual(index.worded(kept, for: FormulaNamesKey([desk.customer])).text, "avg(purchases.order total)")
    },
    test("JSON typed key by key is kept as it is typed until the run ends, and then in the same step") {
        let desk = try Desk()
        let steps = desk.steps, before = desk.editor.schema(desk.customer)
        for length in ["avg(", "avg(orders", "avg(orders.total)"] { desk.write(length, coalescing: "json") }
        expectEqual(desk.editor.schema(desk.customer), Desk.schema("avg(orders.total)"), "as typed")
        desk.editor.undoHistory.seal()
        expectEqual(desk.kept()?.names, ["orders": desk.orders])
        expectEqual(desk.steps, steps + 1)
        desk.editor.undo()
        expectEqual(desk.editor.schema(desk.customer), before)
    },
    test("a formula set through the one writer of fields, in a group and by an agent is kept alike, and an agent's stays an agent's") {
        let desk = try Desk()
        let written = FormulaText("avg(orders.total)"), kept = FormulaText("avg(orders.total)", names: ["orders": desk.orders])
        _ = try require(desk.editor.fieldDefiner).setFormula(KeptFormula(written), ofField: "averageOrder", in: desk.customer)
        expectEqual(desk.kept(), kept)
        desk.editor.undo()
        desk.editor.undoHistory.group("Both") {
            desk.write(nil)
            desk.write("avg(orders.total)")
            expectEqual(desk.kept(), written, "not before the group ends")
        }
        expectEqual(desk.kept(), kept)
        desk.editor.undo()
        let sync = try require(desk.editor.service(TypeSync<TypeSchemaProperty>.self))
        desk.editor.transact("Draw") { transaction in
            transaction.byAgent = true
            transaction.update(desk.customer) { $0[TypeSchemaProperty.self] = SchemaText(Desk.schema("avg(orders.'order total')")) }
        }
        expectEqual(desk.kept(), kept)
        expect(!sync.isWaiting(desk.customer), "an agent's schema asks for no words")
        desk.editor.undo()
        desk.write("avg(orders.'order total')")
        expect(sync.isWaiting(desk.customer), "a person's does")
    },
    test("a formula written before what it names is kept with it by the step that makes that: a row by the arrow that declares it, a title by the shape called so") {
        let desk = try Desk(customer: "avg(orders.total) + {\\\"Budget\\\"}.total", linked: false)
        expectEqual(desk.kept()?.names, [:])
        let orders = desk.editor.addBond(desk.customer, desk.placed, name: "orders")
        desk.editor.settleFormulas()
        desk.editor.addBond(desk.placed, desk.order)
        desk.editor.settleFormulas()
        expectEqual(desk.kept()?.names, [:], "there is no Budget yet, so the formula is wrong still")
        let steps = desk.steps
        let budget = desk.editor.addInstance("b", of: [desk.order], title: "Budget")
        expectEqual(desk.kept()?.names, ["orders": orders, "Budget": budget])
        expectEqual(desk.steps, steps + 1)
        desk.editor.undo()
        expectEqual(desk.kept()?.names, [:])
        expectEqual(desk.editor.document[budget], nil)
    },
    test("so it is by the very next step, before any answer has said that it is wrong, and by an agent's as an agent's") {
        let desk = try Desk(customer: "avg(orders.'order total')", linked: false)
        let sync = try require(desk.editor.service(TypeSync<TypeSchemaProperty>.self))
        desk.editor.transact("Draw") { transaction in
            transaction.byAgent = true
            for (from, to, name) in [(desk.customer, desk.placed, "orders"), (desk.placed, desk.order, "")] {
                transaction.insert(AnyShapeRecord(ShapeRecord(id: ShapeID(), Bond(from: from, to: to, text: MentionText(plain: name)))))
            }
        }
        let kept = try require(desk.kept())
        expectEqual(kept.text, "avg(orders.total)")
        expectEqual(Array(kept.names.keys), ["orders"])
        expect(!sync.isWaiting(desk.customer), "nobody changed what the type says")
        desk.editor.undo()
        expectEqual(desk.kept(), FormulaText("avg(orders.'order total')"))
    },
    test("names alone, kept with a formula that says what it said, ask the model for no words") {
        let desk = try Desk(customer: "avg(orders.total)", linked: false)
        let sync = try require(desk.editor.service(TypeSync<TypeSchemaProperty>.self))
        (desk.editor.scheduler as? ManualScheduler)?.advance(by: .seconds(10))
        desk.editor.settleFormulas()
        let wasWaiting = sync.isWaiting(desk.customer)
        desk.editor.addBond(desk.customer, desk.placed, name: "orders")
        desk.editor.addBond(desk.placed, desk.order)
        expectEqual(desk.kept()?.names.count, 1)
        expectEqual(sync.isWaiting(desk.customer), wasWaiting)
    },
    test("a formula with something wrong keeps the names it has, whatever else is done: the shape one named comes back with an undo") {
        let desk = try Desk(customer: "avg(orders.total)")
        desk.write("avg(orders.total) * 1")
        let kept = try require(desk.kept())
        expectEqual(kept.names, ["orders": desk.orders])
        desk.editor.transact("Delete") { $0.delete([desk.orders]) }
        desk.editor.settleFormulas()
        expect(desk.editor.formulas?.problem(ofGiver: desk.customer, "averageOrder") != nil)
        let note = desk.editor.addInstance("n", of: [desk.order], title: "Elsewhere")
        desk.editor.transact("Move") { $0.translate([note], by: CGPoint(x: 10, y: 0)) }
        expectEqual(desk.kept(), kept)
        for _ in 0..<3 { desk.editor.undo() }
        desk.editor.settleFormulas()
        expectEqual(desk.editor.formulas?.problem(ofGiver: desk.customer, "averageOrder"), nil)
        expectEqual(desk.kept(), kept)
    },
    test("a step that has nothing to keep is the step it was, and undo and redo write nothing") {
        let desk = try Desk()
        desk.write("avg(orders.total)")
        let schema = desk.editor.schema(desk.customer), revision = desk.editor.revision
        desk.editor.transact("Rename") { $0.update(desk.customer) { $0[TitleProperty.self] = "Client" } }
        expectEqual(desk.editor.revision, revision + 1, "one commit")
        expectEqual(desk.editor.schema(desk.customer), schema)
        let after = desk.editor.revision
        desk.editor.undo()
        desk.editor.redo()
        expectEqual(desk.editor.revision, after + 2)
    },
    test("a type on a board that isn't shown is kept in the step made there") {
        let owner = ShapeID()
        let pocket = AnyShapeRecord(ShapeRecord(id: owner, Pocket(CGRect(x: 900, y: 0, width: 100, height: 100))))
        let desk = try Desk(file: CanvasFile(root: CanvasDocument(shapes: [pocket])))
        let there = BoardID(owner: owner)
        let supplier = slipTypeRecord(Desk.schema("avg({\\\"Elsewhere\\\"}.total)"), title: "Supplier")
        let named = instanceRecord("", of: [desk.order], title: "Elsewhere")
        let before = desk.editor.file
        desk.editor.transact(on: there, "Draw") { $0.insert(supplier); $0.insert(named) }
        let schema = try require(desk.editor.shape(inFile: supplier.id)?[TypeSchemaProperty.self]?.text)
        expectEqual(TypeFormulaBook.names(inSchema: schema), ["averageOrder": ["Elsewhere": named.id]])
        expectEqual(desk.editor.board, .root)
        desk.editor.undo()
        expectEqual(desk.editor.board, there)
        expectEqual(desk.editor.file, before, "one step, made there")
        desk.editor.redo()
        expectEqual(desk.editor.shape(inFile: supplier.id)?[TypeSchemaProperty.self]?.text, schema)
    },
])
