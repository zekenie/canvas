import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import FormulaWords
import Geometry
import LanguageModels
import Selection
import TestKit
import Titles
import Types
import Validation

// A property's slot on a shape that holds no values, one of many with a caption of its own: written where it stands from nothing, said
// by its caption wherever a person reads it, and never a value of the shape's.

/// A card with two places a formula picks for, and nothing else on it.
struct Leaf: BoxShapeProps {
    static let kind: ShapeKind = "leaf"
    static let properties = Properties<Leaf>(title: "Leaf") {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(frame: CGRect = CGRect(x: 0, y: 0, width: 240, height: 120)) { self.frame = frame }
    init() { self.init(frame: CGRect(x: 0, y: 0, width: 240, height: 120)) }
}

@MainActor
private struct LeafDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Leaf>, in context: RenderContext) {
        context.cg.setFillColor(CGColor(gray: 0.95, alpha: 1))
        context.cg.fill(shape.frame)
    }
}

/// Takes picks, but keeps no formulas.
private struct Twig: BoxShapeProps {
    static let kind: ShapeKind = "twig"
    static let properties = Properties<Twig>(title: "Twig") {
        Property("frame", \.frame).required()
    }
    var frame = CGRect(x: 60, y: 500, width: 240, height: 120)
    init() {}
}

@MainActor
private struct TwigDefinition: ShapeDefinition {
    func render(_: ShapeRecord<Twig>, in _: RenderContext) {}
}

private enum Picked: ShapeProperty {
    static let key: PropertyKey = "picked"
    static var defaultValue: String? { nil }
}

private struct Picks: FormulaTarget {
    static let name = "pick"
    static let hasManySlots = true
    static let holdsSeveral = true
    func caption(of _: String) -> String { "picked" }
    func typed(on _: AnyShapeRecord) -> FormulaValue? { nil }
    func problem(with _: FormulaValue) -> FormulaProblem? { nil }
}

private struct LeafPlugin: CanvasPlugin {
    var id: PluginID { "leaves" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.declare(Picked.self)
        registrar.readOnlyShapes { $0[TitleProperty.self]?.hasPrefix("🔒") == true }
        registrar.shape(LeafDefinition()) { $0.title() }
        registrar.shape(TwigDefinition())
        registrar.optIn(Leaf.self, to: Picked.self)
        registrar.optIn(Twig.self, to: Picked.self)
        registrar.optIn(Leaf.self, to: FormulasProperty.self)
        registrar.forShapes(holding: Picked.self) { leaves in
            leaves.takesFormula(Picks())
            leaves.formulaPlaces { _, record in
                guard let box = record.box else { return [] }
                return ["$pick:a", "$pick:b"].enumerated().map { row, slot in
                    FormulaPlace(slot, CGRect(x: box.minX + 16, y: box.minY + 40 + CGFloat(row) * 30, width: 120, height: 19))
                }
            }
            leaves.shapeParts { editor, record in
                let sources = editor.formulas?.sources(of: record.id) ?? [:]
                return editor.formulaPlaces(of: record).filter { sources[$0.slot] != nil }.map { place in
                    let cell = FormulaCell(record.id, place.slot)
                    return ShapePart(id: cell, title: "Picked", role: .button, rect: place.rect, press: { _ = $0.formulaLight?.press(cell) })
                }
            }
        }
    }
}

/// A page with two orders that point at it.
@MainActor private func rigged(more: [any CanvasPlugin] = [], model: ScriptedLanguageModel = ScriptedLanguageModel()) throws
    -> (rig: WritingRig, leaf: ShapeID, cell: FormulaCell) {
    let rig = try WritingRig(more: [LeafPlugin(), FormulaIssuesPlugin()] + more, model: model)
    let order = rig.type("Order", [("cost", WritingRig.text, nil)])
    let orders = [rig.slab("A", at: CGPoint(x: 700, y: 300), of: [order], values: ["cost": "soon"]),
                  rig.slab("B", at: CGPoint(x: 700, y: 500), of: [order], values: ["cost": "later"])]
    var record = AnyShapeRecord(ShapeRecord(id: ShapeID(), Leaf(frame: CGRect(x: 60, y: 300, width: 240, height: 120))))
    record[TitleProperty.self] = "Page"
    rig.editor.transact { $0.insert(record) }
    orders.forEach { rig.wire($0, record.id) }
    rig.editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
    rig.settle()
    return (rig, record.id, FormulaCell(record.id, "$pick:a"))
}

@MainActor let propertySlotTests = Suite("A property's slot on a shape with no values", [
    test("a press on an empty slot opens a formula written from nothing, which is the property's and no value of the shape's") {
        let (rig, leaf, cell) = try rigged()
        defer { rig.close() }
        try rig.click(cell)
        expect(rig.isOpen)
        expectEqual(rig.text, "")
        expectEqual(rig.card?.stepName, "Change Picked")
        rig.type("1 + 1")
        rig.press(.return)
        expect(!rig.isOpen)
        expectEqual(try rig.formula(leaf, "$pick:a"), "1 + 1")
        expectEqual(try rig.record(leaf)[FieldValuesProperty.self], nil)
        expectEqual(rig.editor.formulas?.answer(of: leaf, "$pick:a")?.value, .number(2))
        expect(rig.open(cell))
        expectEqual(rig.text, "1 + 1")
        rig.press(.escape)
        expect(!rig.open(FormulaCell(leaf, "cost")), "it holds no values")
        expect(!rig.open(FormulaCell(leaf, "$other:a")), "and takes no such property")
    },
    test("a number is the formula there, and an emptied one goes at Return") {
        let (rig, leaf, cell) = try rigged()
        defer { rig.close() }
        expect(rig.open(cell))
        rig.type("7")
        rig.press(.return)
        expectEqual(try rig.formula(leaf, "$pick:a"), "7")
        expectEqual(try rig.typed(leaf), [:])
        expect(rig.open(cell))
        rig.field?.selectAll(nil)
        rig.press(.delete)
        rig.press(.return)
        expectEqual(try rig.record(leaf)[FormulasProperty.self], nil)
    },
    test("one shape is said by its title, or as one value where it has none") {
        let (rig, _, cell) = try rigged()
        defer { rig.close() }
        expect(rig.open(cell))
        rig.write("{\"A\"}")
        expectEqual(rig.editor.inPlaceWriting?.answer, "A")
        rig.slab("", at: CGPoint(x: 700, y: 650), values: ["cost": "never"])
        rig.clear()
        rig.write("{[fieldValues.cost=\"never\"]}")
        expectEqual(rig.editor.inPlaceWriting?.answer, "1 value")
        rig.press(.escape)
    },
    test("several values are said by the field as how many") {
        let (rig, _, cell) = try rigged()
        defer { rig.close() }
        expect(rig.open(cell))
        rig.type("{:is-a(\"Order\")}.cost")
        rig.settle()
        expectEqual(rig.editor.inPlaceWriting?.answer, "2 values")
        rig.press(.return)
        expect(rig.open(cell))
        rig.settle()
        expectEqual(rig.editor.inPlaceWriting?.answer, "2 values")
        rig.press(.escape)
    },
    test("where several go nothing offers to make one of them, and pointing at one of several writes the name that reads them all") {
        let (rig, _, cell) = try rigged()
        defer { rig.close() }
        expect(rig.open(cell))
        rig.write("incoming.cost")
        expectEqual(rig.rows.filter { $0.contains(" of ") || $0.hasPrefix("how many") }, [])
        rig.clear()
        let first = try require(rig.editor.document.shapes.first { $0[TitleProperty.self] == "A" })
        try rig.pointer(on: FormulaCell(first.id, "cost"))
        expectEqual(rig.editor.inPlaceWriting?.pointedName, "incoming.cost")
        expectEqual(rig.editor.inPlaceWriting?.pointedCells.count, 2)
        rig.press(.escape)
    },
    test("words are asked for as what the slot is called, and the list they come to stands") {
        let model = ScriptedLanguageModel(answers: ["{:is-a(\"Order\")}.cost"])
        let (rig, leaf, cell) = try rigged(more: [FormulaWordsPlugin(prompt: "WRITE A FORMULA")], model: model)
        defer { rig.close() }
        expect(rig.open(cell))
        rig.write("whatever everybody is waiting for")
        rig.press(.return)
        _ = spinRunLoop(until: { rig.editor.inPlaceWriting?.isAsking != true }, timeout: 5)
        rig.land()
        expectEqual(rig.text, "{:is-a(\"Order\")}.cost")
        expectEqual(model.requests.count, 1, "two values are no slip there")
        expect(model.requests.first?.messages.first?.text.contains("<fills>\npicked. It takes one value or several") == true)
        rig.press(.return)
        rig.settle()
        expectEqual(rig.editor.formulas?.answer(of: leaf, "$pick:a")?.value, .list([.text("soon"), .text("later")]))
    },
    test("it is one step to undo and redo, and a locked shape opens none and is written none") {
        let (rig, leaf, cell) = try rigged()
        defer { rig.close() }
        expect(rig.open(cell))
        rig.type("1 + 1")
        rig.press(.return)
        rig.editor.undo()
        expectEqual(try rig.record(leaf)[FormulasProperty.self], nil)
        rig.settle()
        expectEqual(rig.editor.formulas?.answer(of: leaf, "$pick:a"), nil)
        rig.editor.redo()
        rig.settle()
        expectEqual(rig.editor.formulas?.answer(of: leaf, "$pick:a")?.value, .number(2))
        rig.editor.transact { $0.update(leaf) { $0[TitleProperty.self] = "🔒 Page" } }
        expect(!rig.open(cell))
        expectEqual(rig.editor.fieldWriter?.writeOwnFormula("3", ofValue: "$pick:a", on: leaf, isDone: true), false)
        expectEqual(try rig.formula(leaf, "$pick:a"), "1 + 1")
    },
    test("a shape that takes picks but keeps no formulas is written none") {
        let (rig, _, _) = try rigged()
        defer { rig.close() }
        let twig = AnyShapeRecord(ShapeRecord(id: ShapeID(), Twig()))
        rig.editor.transact("Add") { $0.insert(twig) }
        expect(!rig.open(FormulaCell(twig.id, "$pick:a")))
        expectEqual(rig.editor.fieldWriter?.writeOwnFormula("3", ofValue: "$pick:a", on: twig.id, isDone: true), false)
        expectEqual(rig.editor.undoHistory.undoName, "Add", "nothing written is no step")
    },
    test("an issue about a slot of many is filed under its caption") {
        let (rig, leaf, cell) = try rigged()
        defer { rig.close() }
        expect(rig.open(cell))
        rig.type("sum({:is-a(\"Order\")}.cost)")
        rig.press(.return)
        rig.settle()
        let issues = rig.editor.validation?.result(for: leaf)?.issues ?? []
        expectEqual(issues.map(\.field), ["picked"])
    },
    test("the pill's stop follows the answer, and is called by the slot's caption") {
        let (rig, leaf, cell) = try rigged()
        defer { rig.close() }
        expect(rig.open(cell))
        rig.type("1 + 1")
        rig.press(.return)
        rig.editor.selection = leaf
        rig.window.press(.optionTab)
        rig.window.settle()
        rig.land()
        expectEqual(rig.editor.focusedPart?.id, AnyHashable(cell))
        rig.window.press(.optionTab)
        rig.window.settle()
        rig.land()
        expectEqual(rig.editor.focusedPart?.id, AnyHashable(FormulaPillStop(cell)))
        expectEqual(rig.editor.focusedPart?.title, "Formula of picked, 1 + 1")
        rig.window.press(.return)
        rig.window.settle()
        expectEqual(rig.text, "1 + 1", "Return opens the formula")
        rig.press(.escape)
    },
])
