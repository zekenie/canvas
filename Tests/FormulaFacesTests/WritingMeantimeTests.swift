import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Geometry
import TestKit
import TextEditing
import Titles
import Types

// What happens on the board while the field is open: answers that move, a script that writes the same value, the shape locked, moved or gone,
// its type taken away, and the camera going somewhere else.

/// Shapes whose title starts with a lock can't change.
@MainActor private func lockedByTitle() -> Contributor {
    Contributor(id: "locked-by-title") { $0.readOnlyShapes { $0[TitleProperty.self]?.hasPrefix("🔒") == true } }
}

@MainActor let writingMeantimeTests = Suite("While a field is open", [
    test("answers move under a formula half written, and the field keeps its text, its caret and its slip") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.type(" + 1")
        expectEqual(rig.editor.inPlaceWriting?.answer, "2321")
        rig.field?.setSelectedRange(NSRange(location: 4, length: 0))
        rig.editor.fieldWriter?.put([trip.flights: HeldValue(typed: 1000)], as: "cost")
        rig.settle()
        expectEqual(rig.editor.inPlaceWriting?.answer, "1841", "what it comes to follows")
        expectEqual(rig.text, "sum(incoming.cost) + 1")
        expectEqual(rig.field?.selectedRange().location, 4)
        rig.field?.setSelectedRange(NSRange(location: 22, length: 0))
        rig.type(" + (")
        rig.editor.fieldWriter?.put([trip.flights: HeldValue(typed: 2000)], as: "cost")
        rig.settle()
        expectEqual(rig.text, "sum(incoming.cost) + 1 + (")
        expectEqual(try rig.line(trip.total), ["cost = 2841"], "the last text that read goes on")
    },
    test("a script that writes the value the field is open on: the field says what it wrote, and goes on from there") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost")))
        rig.type("7")
        rig.editor.fieldWriter?.put([trip.flights: HeldValue(typed: 900)], as: "cost")
        rig.settle()
        expectEqual(rig.text, "900")
        rig.press(.return)
        expectEqual(try rig.typed(trip.flights)["cost"], .number(900), "Return on what is there writes nothing over it")
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.type(" + 1")
        rig.editor.fieldWriter?.setFormula(FormulaText("max(incoming.cost)"), of: trip.total, "cost")
        rig.settle()
        expectEqual(rig.text, "max(incoming.cost)")
        rig.type(" * 2")
        expectEqual(try rig.formula(trip.total, "cost"), "max(incoming.cost) * 2")
    },
    test("a type's formula a script writes while it is open is the one in the field") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.type(" + 1")
        rig.editor.fieldDefiner?.setFormula(KeptFormula(FormulaText("count(inside)")), ofField: "points", in: board.sprint)
        rig.settle()
        expectEqual(rig.text, "count(inside)")
        rig.press(.escape)
        expectEqual(rig.giverFormula(board.sprint, "points"), "count(inside)")
    },
    test("the shape locked, the value taken away or called something else, the type no type any more or without the field: the field closes, and what was written stays") {
        for change in ["no changes", "gone", "renamed"] {
            let rig = try WritingRig(more: [lockedByTitle()])
            defer { rig.close() }
            let trip = rig.trip()
            expect(rig.open(FormulaCell(trip.flights, "cost")))
            rig.type("7")
            expectEqual(try rig.typed(trip.flights)["cost"], .number(7))
            switch change {
            case "no changes": rig.editor.transact("Lock") { $0.update(trip.flights) { $0[TitleProperty.self] = "🔒 Flights" } }
            case "gone": rig.editor.fieldWriter?.put([trip.flights: HeldValue()], as: "cost")
            default: rig.editor.fieldWriter?.renameValue("cost", to: "fare", of: trip.flights)
            }
            rig.settle()
            expect(!rig.isOpen, change)
            expectEqual(rig.closings, [.left], change)
            expectEqual(try rig.typed(trip.flights), change == "gone" ? [:] : [change == "no changes" ? "cost" : "fare": .number(7)], change)
        }
        for change in ["no type", "no field"] {
            let rig = try WritingRig()
            defer { rig.close() }
            let board = rig.sprints()
            expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
            rig.type(" + 1")
            rig.editor.transact("Change") { transaction in
                transaction.update(board.sprint) { $0[TypeSchemaProperty.self] = change == "no type" ? nil : SchemaText("{\"type\": \"object\", \"properties\": {}}") }
            }
            rig.settle()
            expect(!rig.isOpen, change)
            expectEqual(rig.closings, [.left], change)
        }
    },
    test("a line typed for the next value outlives a lock, to be read and copied; it is not taken in where the shape can't change") {
        let rig = try WritingRig(more: [lockedByTitle()])
        defer { rig.close() }
        let shape = rig.slab("Plan")
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("cost 5")
        rig.editor.transact("Lock") { $0.update(shape) { $0[TitleProperty.self] = "🔒 Plan" } }
        rig.settle()
        expect(rig.isOpen)
        expectEqual(rig.texts, ["cost", "5"])
        rig.editor.transact("Unlock") { $0.update(shape) { $0[TitleProperty.self] = "Plan" } }
        rig.press(.return)
        expectEqual(try rig.typed(shape), ["cost": .number(5)])
    },
    test("the shape deleted with a half-typed value, line, name or list on it takes the field with it, and an undo brings back what was written") {
        for content in [FormulaCell.Content.value, .new, .name] {
            let rig = try WritingRig()
            defer { rig.close() }
            let trip = rig.trip()
            expect(rig.open(FormulaCell(trip.flights, content == .new ? "" : "cost", content)))
            rig.type("7")
            rig.editor.transact("Delete") { $0.delete([trip.flights]) }
            rig.settle()
            expect(!rig.isOpen)
            expectEqual(rig.closings, [.left])
            expect(rig.editor.formulaLight?.writing == nil)
            rig.editor.undo()
            expectEqual(try rig.typed(trip.flights)["cost"], .number(content == .value ? 7 : 1480))
        }
    },
    test("the field goes along with its shape, and with the camera, at any zoom it is shown at") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost")))
        let box = try require(rig.card).anchor
        rig.editor.transact("Move") { $0.translate([trip.total], by: CGPoint(x: 30, y: 12)) }
        rig.settle()
        expectEqual(try require(rig.card).anchor, box.offsetBy(dx: 30, dy: 12))
        for zoom in [3, 1.5, 1, 0.8, 0.5] as [CGFloat] {
            rig.editor.camera = Camera(origin: CGPoint(x: 400, y: 280), zoom: zoom)
            rig.settle()
            expect(rig.isOpen, "open at \(zoom)")
            rig.canvas.layoutSubtreeIfNeeded()
            // As large as the words on screen, and the small look, of 11 points, from there down.
            expectClose(rig.field?.font?.pointSize ?? 0, 14 * zoom <= 11.5 ? 11 : 14 * zoom)
        }
    },
    test("text an input method is composing is no part of the value: nothing is written of it, its keys are its own, and a click elsewhere takes it as it stands") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost")))
        rig.type("7")
        let field = try require(rig.field)
        field.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        expect(field.hasMarkedText())
        expectEqual(try rig.typed(trip.flights)["cost"], .number(7), "not written while it is composed")
        rig.window.press(.return)
        rig.window.settle()
        expect(rig.isOpen, "Return is the input method's")
        rig.editor.closeCard(.pressedElsewhere)
        expectEqual(try rig.typed(trip.flights)["cost"], .string("7か"))
        expect(rig.open(FormulaCell(trip.insurance, "", .new)))
        let value = try require(rig.field)
        value.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        rig.editor.closeCard(.pressedElsewhere)
        expectEqual(try rig.typed(trip.insurance)["cost"], .string("に"))
    },
])
