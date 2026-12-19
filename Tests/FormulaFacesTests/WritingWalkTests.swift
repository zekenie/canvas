import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Geometry
import Keyboard
import Selection
import TestKit
import TextEditing
import Types

// The design's two examples, written: a trip with no types, and a sprint with the types of its tasks, by the pointer and then by keys alone.

/// Counts the frames the editor asks its view for.
private final class DisplayCounter: CanvasEditorDelegate {
    var redraws = 0
    func editorNeedsDisplay(_ editor: CanvasEditor) { redraws += 1 }
    func editorCursorDidChange(_ editor: CanvasEditor) {}
    func editorEditingDidChange(_ editor: CanvasEditor) {}
}

@MainActor let writingWalkTests = Suite("Writing the trip and the sprint", [
    // MARK: The trip, by the pointer

    test("the trip by the pointer: a cost on Insurance, a formula on Hotel, a name changed on every shape") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        // A shape with no value says nothing of one; its menu gives it the first.
        rig.hover(trip.insurance)
        expect(!(rig.editor.inPlaceWriting?.isOffering(trip.insurance) ?? true), "no line on a shape with no value")
        try require(rig.h.secondaryClick(at: rig.editor.camera.toView(CGPoint(x: 80, y: 600)))).choose("Add Value")
        rig.window.settle()
        expect(rig.isOpen)
        expectEqual(rig.texts, ["cost", ""], "the likely name is filled in")
        rig.type("180")
        rig.press(.return)
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.line(trip.insurance), ["cost 180"])
        expectEqual(try rig.line(trip.total), ["cost = 2500"])
        expectEqual(try rig.line(trip.each), ["cost = 625"])
        // Click the hotel's answer and type = and a formula: for that shape alone.
        try rig.click(FormulaCell(trip.hotel, "cost"))
        expect(rig.isOpen)
        rig.type("=4 * 150")
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.formula(trip.hotel, "cost"), "4 * 150")
        expectEqual(try rig.line(trip.total), ["cost = 2680"])
        // Click a value's name and type another: where others have one, the list offers them too.
        try rig.click(FormulaCell(trip.insurance, "cost", .name))
        expectEqual(rig.text, "cost")
        rig.type("fee")
        rig.press(.return)
        expectEqual(rig.rows, ["Rename it on the other 5 too", "Only here"])
        rig.press(.return)
        rig.settle()
        // The next ones are given on the line after the values it has, which shows while the pointer is on them.
        try rig.point(at: FormulaCell(trip.insurance, "fee"))
        expect(rig.editor.inPlaceWriting?.isOffering(trip.insurance) ?? false, "the line shows while the pointer is on the value")
        try rig.click(FormulaCell(trip.insurance, "", .new))
        expect(rig.isOpen, "a press on it opens it")
        rig.press(.escape)
        for shape in [trip.flights, trip.hotel, trip.food, trip.insurance, trip.total, trip.each] {
            let said = try rig.line(shape)
            expect(said.allSatisfy { $0.hasPrefix("fee") }, "\(said)")
        }
        expectEqual(try rig.formula(trip.total, "fee"), "sum(incoming.fee)")
        expectEqual(try rig.line(trip.total), ["fee = 2680"], "to the same")
        expectEqual(try rig.line(trip.each), ["fee = 670"])
    },
    test("the trip by the pointer: a number typed over Total, and Total split between four") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        try rig.click(FormulaCell(trip.total, "cost"))
        rig.type("2000")
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.line(trip.total), ["cost 2000"])
        expectEqual(try rig.line(trip.each), ["cost = 500"], "what reads it follows")
        try rig.click(FormulaCell(trip.each, "cost"))
        rig.type("=incoming.cost / 2")
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.line(trip.each), ["cost = 1000"])
        rig.editor.undo()
        rig.settle()
        expectEqual(try rig.line(trip.each), ["cost = 500"], "each of them is one step")
    },

    test("the line that adds a value shows while the pointer is on the values a shape has, and at no other time: not over its words, not for being selected, not where a list names the shape, and never where there are none") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip(), writing = try require(rig.editor.inPlaceWriting)
        for shape in [trip.flights, trip.hotel, trip.total] {
            rig.hover(shape)
            expect(!writing.isOffering(shape), "over its words")
            for cell in [FormulaCell(shape, "cost"), FormulaCell(shape, "cost", .name), FormulaCell(shape, "", .new)] {
                try rig.point(at: cell)
                expect(writing.isOffering(shape), "\(cell.content)")
            }
            rig.h.move(to: rig.editor.camera.toView(CGPoint(x: 700, y: 700)))
            expect(!writing.isOffering(shape), "the pointer off it")
            rig.editor.selection = shape
            expect(!writing.isOffering(shape), "selected")
            rig.editor.selection = nil
            // A row of the table of contents, or a mention, hovers the shape it names.
            rig.editor.hovered = shape
            expect(!writing.isOffering(shape), "named elsewhere")
            try rig.point(at: FormulaCell(shape, "cost"))
            rig.editor.pointerExited()
            rig.editor.hovered = shape
            expect(!writing.isOffering(shape), "named elsewhere, the pointer last on its value")
            rig.editor.hovered = nil
        }
        // Where the first would stand on a shape with none, a press is the shape's.
        let place = FormulaCell(trip.insurance, "", .new)
        try rig.point(at: place)
        expect(!writing.isOffering(trip.insurance))
        try rig.click(place)
        expect(!rig.isOpen)
        expectEqual(rig.editor.selectedShapeIDs, [trip.insurance])
    },
    test("the pointer going onto a shape's values, and off them within the shape, draws the board again; moving about its words or its values doesn't") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip(), counter = DisplayCounter()
        rig.editor.delegate = counter
        /// Whether the pointer's move asks for a frame, once the board is drawn as it stood.
        @MainActor func redraws(_ move: () throws -> Void) rethrows -> Bool {
            _ = renderBitmap(rig.editor, size: CGSize(width: 1200, height: 800))
            let before = counter.redraws
            try move()
            return counter.redraws > before
        }
        rig.hover(trip.flights)
        expect(try redraws { try rig.point(at: FormulaCell(trip.flights, "cost")) }, "onto its values")
        expect(!(try redraws { try rig.point(at: FormulaCell(trip.flights, "cost", .name)) }), "from one to another")
        expect(redraws { rig.hover(trip.flights) }, "back to its words")
        expect(!redraws { rig.h.move(to: rig.editor.camera.toView(CGPoint(x: 90, y: 84))) }, "about its words")
        // On one with none there is nothing to draw.
        rig.hover(trip.insurance)
        expect(!(try redraws { try rig.point(at: FormulaCell(trip.insurance, "", .new)) }), "where the first would stand")
    },

    test("a frame's line that adds a value stands off the frame, on a ground of its own, and is a canvas button; none on a frame with no value, or on a shape of a type") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        let bare = rig.pen("Later", frame: CGRect(x: 400, y: 700, width: 300, height: 60))
        rig.hover(bare)
        try rig.point(at: FormulaCell(bare, "", .new))
        expect(!(rig.editor.inPlaceWriting?.isOffering(bare) ?? true), "a frame with no value")
        expect(rig.editor.hoveredButton == nil)
        let plan = rig.pen("Plan", frame: CGRect(x: 40, y: 700, width: 300, height: 60), values: ["budget": 900])
        rig.hover(plan)
        expect(!(rig.editor.inPlaceWriting?.isOffering(plan) ?? true), "on the frame, off its values")
        try rig.point(at: FormulaCell(plan, "budget"))
        expect(rig.editor.inPlaceWriting?.isOffering(plan) ?? false, "the line shows while the pointer is on its values")
        let line = try rig.place(FormulaCell(plan, "", .new)).rect
        rig.h.move(to: rig.editor.camera.toView(CGPoint(x: line.midX, y: line.midY)))
        expect(rig.editor.hoveredButton != nil, "the pointer is on a button")
        try rig.click(FormulaCell(plan, "", .new))
        expect(rig.isOpen, "a press on it opens the field")
        expectEqual(rig.card?.placement, .over(leading: 0, line: 18), "a tab's words are small")
        rig.press(.escape)
        rig.hover(board.thirteen)
        try rig.point(at: FormulaCell(board.thirteen, "capacity"))
        expect(!(rig.editor.inPlaceWriting?.isOffering(board.thirteen) ?? true), "one of a type says what its type has: no faint line")
    },
    test("an undo while the field is open takes the field down and loses nothing the file kept; a shape that goes takes it too") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost")))
        rig.type("7")
        rig.editor.closeCard(.undo)
        expect(!rig.isOpen)
        expectEqual(rig.closings.last, .left)
        expect(rig.open(FormulaCell(trip.food, "cost")))
        rig.editor.transact("Delete") { $0.delete([trip.food]) }
        rig.settle()
        expect(!rig.isOpen, "the shape went")
        expect(rig.editor.formulaLight?.writing == nil)
    },

    // MARK: The trip, by keys alone

    test("the trip by keys alone: = on a selected shape, the value, a formula, Escape out one level at a time") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        rig.editor.selection = trip.insurance
        rig.window.type("=")
        rig.window.settle()
        expect(rig.isOpen, "= pressed with one shape selected opens its next value")
        expectEqual(rig.texts, ["cost", ""], "with = typed on it: the keyboard is in the formula")
        rig.type("4 * 45")
        rig.press(.return)
        rig.press(.escape)
        rig.settle()
        expect(!rig.isOpen)
        expectEqual(try rig.formula(trip.insurance, "cost"), "4 * 45")
        expectEqual(try rig.line(trip.total), ["cost = 2500"])
        expectEqual(rig.editor.selection, trip.insurance, "the shape stays selected")
        // The line that adds a value is a part of the shape, which ⌥Tab reaches and Return opens.
        rig.window.press(.optionTab)
        rig.window.settle()
        expect(rig.editor.focusedPart != nil, "a part has the keyboard")
        rig.window.press(.return)
        rig.window.settle()
        expect(rig.isOpen, "Return opens it")
        expectEqual(rig.label, "add value")
        rig.press(.escape)
        expect(!rig.isOpen)
    },
    test("= with nothing or several shapes selected is not for a value: it zooms in as it did") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        let zoom = rig.editor.camera.zoom
        rig.window.type("=")
        rig.window.settle()
        expect(rig.editor.camera.zoom > zoom || rig.editor.cameraTarget.zoom > zoom, "nothing selected: zoom in")
        expect(!rig.isOpen)
        rig.editor.selection = trip.insurance
        rig.editor.selection = nil
        rig.editor.selectedShapeIDs = [trip.flights, trip.hotel]
        rig.window.type("=")
        rig.window.settle()
        expect(!rig.isOpen, "two shapes selected")
    },
    test("Add Value is a command with the key =, and Add Field is what it is called on a type") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.editor.registry.claims(.addValue))
        expectEqual(rig.editor.registry.title(of: .addValue), "Add Value")
        expect(rig.editor.registry.keyboardHelpRows.contains { $0.title == "Add Value" && $0.keys == ["="] })
        rig.editor.selection = board.login
        expect(rig.editor.canPerform(.addValue))
        rig.editor.selection = board.task
        expect(rig.editor.canPerform(.addValue))
        expectEqual(rig.editor.menuTitle(of: .addValue), "Add Field")
        rig.editor.selection = board.login
        expectEqual(rig.editor.menuTitle(of: .addValue), "Add Value")
    },

    // MARK: The sprint, by the pointer

    test("the sprint by the pointer: points typed over on a tab, the list of those typed over, back to the formula") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        // A tab is outside its shape: whoever draws it hands the press on to the light.
        expect(rig.open(FormulaCell(board.twelve, "points")))
        expectEqual(rig.card?.placement, .over(leading: 0, line: 18), "a field over a tab's words is the small one")
        rig.type("50")
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points 50 | 14"])
        // The type says how many are typed over; a click on that lists them.
        try rig.click(FormulaCell(board.sprint, "points", .overs))
        expectEqual(rig.rows, ["Sprint 12 | 50 → 14"])
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 14"])
        // A click on the type's formula changes it for every shape of the type.
        try rig.click(FormulaCell(board.sprint, "points", .formula))
        expectEqual(rig.text, "sum(inside.points)")
        rig.type(" * 2")
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 28"])
        expectEqual(try rig.line(board.thirteen), ["capacity 22", "points = 16"])
    },

    // MARK: The sprint, by keys alone

    test("the sprint by keys alone: a field on a type with a formula, and its answers on every sprint") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        rig.editor.selection = board.sprint
        rig.window.type("=")
        rig.window.settle()
        expect(rig.isOpen, "= on a type adds a field")
        rig.type("left")
        rig.press(.return)
        rig.type("capacity - points")
        rig.press(.return)
        rig.settle()
        expectEqual(rig.giverFormula(board.sprint, "left"), "capacity - points")
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 14", "left = 8"])
        expectEqual(try rig.line(board.thirteen), ["capacity 22", "points = 8", "left = 14"])
        rig.press(.escape)
        expect(!rig.isOpen)
        // A change of an order of the tasks moves them all: a type's formula, typed over a type's formula, by keys.
        rig.editor.selection = board.login
        rig.window.type("=")
        rig.window.settle()
        expect(rig.isOpen, "= on a task adds a value of its own")
        rig.press(.backTab)
        rig.type("note")
        rig.press(.return)
        rig.press(.delete)
        rig.type("Dana")
        rig.press(.return)
        rig.press(.escape)
        expectEqual(try rig.typed(board.login)["note"], .string("Dana"))
    },
])
