import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Geometry
import TestKit
import Types

// A field that has to close as a commit is being delivered: its shape was moved out of the view or taken off the board by somebody else. What
// is typed is written once the commit is, since nothing may be written while one is delivered.

@MainActor let writingDeliveryTests = Suite("A field that closes while a commit is delivered", [
    test("a line half typed is taken in when a commit moves its shape out of the view") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Plan")
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("cost 5")
        rig.editor.transact("Move") { $0.translate([shape], by: CGPoint(x: 5000, y: 0)) }
        rig.settle()
        expect(!rig.isOpen)
        expectEqual(rig.closings, [.left])
        expectEqual(try rig.typed(shape), ["cost": .number(5)])
    },
    test("a name half typed is taken in when a commit moves its shape out of the view") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        rig.type("fare")
        rig.editor.transact("Move") { $0.translate([trip.flights], by: CGPoint(x: 5000, y: 0)) }
        rig.settle()
        expect(!rig.isOpen)
        expectEqual(try rig.typed(trip.flights), ["fare": .number(1480)])
    },
    test("a row tried on the board is put back when a commit moves its shape out of the view") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.clear()
        rig.press(.down)
        rig.press(.down)
        rig.land()
        expectEqual(try rig.line(trip.total), ["cost = 4"], "tried")
        rig.editor.transact("Move") { $0.translate([trip.total], by: CGPoint(x: 5000, y: 0)) }
        rig.settle()
        expect(!rig.isOpen)
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)")
    },
    test("a row tried on the board is put back when a commit takes the shape the field is on off it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        rig.type("fare")
        rig.press(.return)
        expectEqual(rig.lit, 0)
        expectEqual(try rig.line(trip.food), ["fare 420"], "tried on the others")
        rig.editor.transact("Delete") { $0.delete([trip.flights]) }
        rig.settle()
        expect(!rig.isOpen)
        expectEqual(try rig.line(trip.food), ["cost 420"], "put back on the others")
    },
    test("a formula tried on a type is put back when a commit takes the type off the board") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.clear()
        rig.press(.down)
        rig.press(.down)
        rig.land()
        rig.editor.transact("Delete") { $0.delete([board.sprint]) }
        rig.settle()
        expect(!rig.isOpen)
        rig.editor.undo()
        rig.settle()
        expectEqual(rig.giverFormula(board.sprint, "points"), "sum(inside.points)")
    },
    test("somebody else's commit while a row is tried leaves the field with what it had, not with what was tried") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.clear()
        rig.press(.down)
        rig.press(.down)
        rig.land()
        expectEqual(try rig.line(trip.total), ["cost = 4"], "tried")
        rig.editor.transact("Move") { $0.translate([trip.food], by: CGPoint(x: 10, y: 0)) }
        rig.land()
        expect(rig.isOpen)
        expectEqual(rig.text, "", "what is typed is still what was typed")
        rig.press(.escape)
        rig.press(.escape)
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)", "and the formula it had stays")
    },
    test("a commit on another board while a row is tried leaves the field with what it had, not with what was tried") {
        let rig = try WritingRig(more: [PocketsPlugin()])
        defer { rig.close() }
        let trip = rig.trip()
        let pocket = ShapeID()
        rig.editor.transact("Pocket") { $0.insert(ShapeRecord(id: pocket, Pocket(CGRect(x: 900, y: 600, width: 100, height: 100)))) }
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.clear()
        rig.press(.down)
        rig.press(.down)
        rig.land()
        expectEqual(try rig.line(trip.total), ["cost = 4"], "tried")
        rig.editor.transact(on: BoardID(owner: pocket), "Elsewhere") { $0.insert(ShapeRecord(Slab(frame: CGRect(x: 0, y: 0, width: 50, height: 50)))) }
        rig.land()
        expect(rig.isOpen)
        expectEqual(rig.text, "", "what is typed is still what was typed")
        expectEqual(try rig.line(trip.total), ["cost = 4"], "and the row is still tried")
        rig.press(.escape)
        rig.press(.escape)
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)", "and the formula it had stays")
    },
    test("a list that holds the keyboard closes the field as the keyboard goes elsewhere, and the row tried is put back") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        rig.type("fare")
        rig.press(.return)
        expectEqual(rig.lit, 0)
        expect(rig.isOpen && rig.field == nil, "the list has the keyboard, no text")
        expectEqual(try rig.line(trip.food), ["fare 420"], "tried on the others")
        rig.window.makeFirstResponder(rig.canvas)
        rig.settle()
        expect(!rig.isOpen)
        expectEqual(try rig.line(trip.food), ["cost 420"], "put back on the others")
    },
    test("the list of what is typed over, opened by a click, has its first row tried on the board once the press is over") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.twelve, "points")))
        rig.type("50")
        rig.press(.return)
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points 50 | 14"])
        try rig.click(FormulaCell(board.sprint, "points", .overs))
        rig.settle()
        expectEqual(rig.rows, ["Sprint 12 | 50 → 14"])
        expectEqual(rig.lit, 0)
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 14"], "tried")
        expectEqual(rig.editor.formulaLight?.marks.count, 1, "and ringed")
        rig.press(.escape)
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points 50 | 14"], "and put back")
    },
])
