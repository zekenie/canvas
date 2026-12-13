import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Geometry
import TestKit
import Types

// Pointing: where a name can go, the pointer on a value of the board outlines it and says the shortest name that reads it from the shape the
// formula is for, and a click writes it; a second click on a value the formula already reads makes it that one shape's. By keys the same:
// ⌥Tab goes over the values in view and Return writes the one it is on. A press that could write nothing is any press.

extension WritingRig {
    /// The pointer on a value, resting.
    func pointer(on cell: FormulaCell) throws {
        let rect = try place(cell).rect
        h.move(to: editor.camera.toView(CGPoint(x: rect.midX, y: rect.midY)))
        window.settle()
        land()
    }

    func clickValue(_ cell: FormulaCell) throws {
        let rect = try place(cell).rect
        h.click(at: editor.camera.toView(CGPoint(x: rect.midX, y: rect.midY)))
        window.settle()
        land()
    }
}

@MainActor let suggestingPointTests = Suite("Suggesting: pointing at a value", [
    test("where a name can go the pointer on a value says the shortest name, outlines everything that name reads, and a click writes it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        let writing = try require(rig.editor.inPlaceWriting)
        expect(writing.canPoint, "a name goes at the start")
        try rig.pointer(on: FormulaCell(trip.flights, "cost"))
        expectEqual(writing.pointedName, "{\"Flights\"}.cost", "where one value goes, the one that was pointed at")
        rig.write("sum(")
        try rig.pointer(on: FormulaCell(trip.hotel, "cost"))
        expectEqual(writing.pointedName, "incoming.cost", "inside sum( all that a name reaches with it")
        expectEqual(Set(writing.pointedCells), Set([trip.flights, trip.hotel, trip.food, trip.insurance].map { FormulaCell($0, "cost") }))
        try rig.clickValue(FormulaCell(trip.hotel, "cost"))
        expectEqual(rig.text, "sum(incoming.cost")
        expect(rig.isOpen, "a click that writes a name keeps the field")
        expectEqual(writing.pointedName, nil)
        rig.write(" + ")
        rig.h.move(to: CGPoint(x: 1100, y: 700))
        try rig.pointer(on: FormulaCell(trip.hotel, "cost"))
        expectEqual(writing.pointedName, "{\"Hotel, three nights\"}.cost", "a second click on a value the formula reads makes it that one shape's")
        try rig.clickValue(FormulaCell(trip.hotel, "cost"))
        expectEqual(rig.text, "sum(incoming.cost + {\"Hotel, three nights\"}.cost")
        rig.press(.escape)
    },
    test("it points at nothing where no name can go, and on the value being written, and the pointer off a value points at none") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        let writing = try require(rig.editor.inPlaceWriting)
        rig.write("sum(incoming.cost")
        expect(!writing.canPoint, "the caret is after a name that reads")
        try rig.pointer(on: FormulaCell(trip.flights, "cost"))
        expectEqual(writing.pointedName, nil)
        rig.write(") * ")
        rig.h.move(to: CGPoint(x: 1100, y: 700))
        try rig.pointer(on: FormulaCell(trip.flights, "cost"))
        expect(writing.pointedName != nil)
        rig.h.move(to: CGPoint(x: 1100, y: 700))
        rig.land()
        expectEqual(writing.pointedName, nil, "off any value")
        rig.press(.escape)
    },
    test("a press that could write nothing is any press: it ends the field") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("sum(incoming.cost)")
        try rig.clickValue(FormulaCell(trip.flights, "cost"))
        expect(rig.editor.inPlaceWriting?.cell != FormulaCell(trip.total, "", .new), "the line is closed, and the click is what a click on that value is")
        expectEqual(try rig.line(trip.total), ["cost = 2320", "= sum(incoming.cost)"], "what was typed is kept, as a line with no name")
        rig.press(.escape)
    },
    test("by keys: ⌥Tab goes over the values in view, Return writes the one it is on, Escape lets go of it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        let writing = try require(rig.editor.inPlaceWriting)
        rig.write("sum(")
        rig.press(.optionTab)
        rig.land()
        expectEqual(writing.pointedName, "incoming.cost", "the first value in reading order")
        rig.press(.escape)
        expectEqual(writing.pointedName, nil)
        expect(rig.isOpen, "Escape lets go of the value, not of the field")
        rig.press(.optionTab)
        rig.press(.optionTab)
        rig.land()
        expectEqual(writing.pointedName, "incoming.cost", "the next")
        rig.press(.return)
        expectEqual(rig.text, "sum(incoming.cost")
        expect(rig.isOpen)
        rig.press(.escape)
    },
])
