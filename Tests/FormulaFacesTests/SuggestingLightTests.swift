import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import TestKit
import Types

// The light while a formula is written: what it reads on the shape it is tried on is lit as if its answer were rested on, and with the caret
// in one name, only what that name reads; with a row of the list lit, what that row's formula reads. Worked out off the main actor, so no
// letter waits for it; gone when the field is. A formula emptied leaves its answers faint.

@MainActor let suggestingLightTests = Suite("Suggesting: the light while writing", [
    test("what the formula reads is lit as its answer rested on, the board's rest dimmed, and it lets go as the field closes") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.land()
        for shape in [trip.flights, trip.hotel, trip.food] { expectEqual(rig.lit(shape, "cost"), .read) }
        expectEqual(rig.lit(trip.total, "cost"), .answer, "the answer is the one it is for")
        expectEqual(rig.lit(trip.insurance, "cost"), nil, "a note with no cost has none to light")
        expect(rig.editor.boardDim != nil, "the rest of the board steps back")
        rig.press(.escape)
        rig.land()
        for shape in [trip.flights, trip.hotel, trip.food, trip.total] { expectEqual(rig.lit(shape, "cost"), nil) }
        expect(rig.editor.boardDim == nil)
    },
    test("as it is typed it follows: a formula that reads nothing lights nothing and dims nothing, and one that doesn't read yet is lit by the last that did") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.clear()
        rig.write("5 * 3")
        expectEqual(rig.lit(trip.flights, "cost"), nil)
        expect(rig.editor.boardDim == nil, "it reads nothing of the board")
        rig.clear()
        rig.write("sum(incoming.cost)")
        expectEqual(rig.lit(trip.flights, "cost"), .read)
        rig.write(" + zzz")
        expectEqual(rig.lit(trip.flights, "cost"), .read, "half a formula goes on with the one before")
        expectEqual(rig.lit(trip.hotel, "cost"), .read)
        rig.press(.escape)
        rig.press(.escape)
    },
    test("the caret in one name lights what that name reads, and the others step back") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.clear()
        rig.write("sum(incoming.cost) + count(outgoing)")
        @MainActor func strength(_ shape: ShapeID) -> CGFloat? { rig.editor.formulaFaces?.reach?.cells[FormulaCell(shape, "cost")]?.strength }
        expectEqual(strength(trip.flights), 1, "the caret is at the end of the formula: it reads all of it")
        for (caret, flights) in [(10, CGFloat(1)), (30, 0.3)] {
            rig.field?.setSelectedRange(NSRange(location: caret, length: 0))
            rig.land()
            expectEqual(strength(trip.flights), flights, "caret at \(caret)")
        }
        rig.press(.escape)
        rig.press(.escape)
    },
    test("with a row of the list lit it is what that row's formula reads that is lit, and the typed text again as the light moves off") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.clear()
        rig.land()
        expectEqual(rig.lit(trip.total, "cost"), .faint, "emptied, the answers it leaves stand faint")
        for _ in 0..<3 { rig.press(.down) }
        rig.land()
        expect(rig.lit(trip.flights, "cost") == .read, "average incoming cost reads the costs")
        rig.press(.escape)
        rig.land()
        expectEqual(rig.lit(trip.flights, "cost"), nil)
        expectEqual(rig.lit(trip.total, "cost"), .faint)
        rig.press(.escape)
        rig.land()
        expectEqual(rig.lit(trip.total, "cost"), nil, "gone with the field")
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)", "what is emptied and left stays")
    },
    test("on a type the shape it is tried on is lit with the type's note, and a type's emptied formula leaves every answer faint") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.land()
        for shape in [board.login, board.csv, board.crash] { expect(rig.lit(shape, "points") == .read, "\(shape)") }
        rig.clear()
        for shape in [board.twelve, board.thirteen] { expectEqual(rig.lit(shape, "points"), .faint) }
        rig.press(.escape)
        rig.press(.escape)
    },
    test("nothing waits for it: the next letter is typed while the last is worked out, and what is lit is what the last that landed said") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.land()
        rig.window.type(" + 1")
        expect(rig.editor.formulaFaces?.isWorking == true, "the engine is asked, not waited for")
        rig.land()
        expectEqual(rig.lit(trip.flights, "cost"), .read)
        rig.press(.escape)
        rig.press(.escape)
    },
    test("a new value's line lights what it reads on the shape it is for, before the value is anywhere") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("sum(incoming.cost)")
        expectEqual(rig.lit(trip.flights, "cost"), .read)
        rig.press(.escape)
        rig.land()
        expectEqual(rig.lit(trip.flights, "cost"), nil)
    },
    test("a line that adds a value lights what the formula of a lit row reads before anything is typed") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new)))
        rig.land()
        expectEqual(rig.lit(trip.flights, "cost"), nil, "nothing is lit until a row is")
        rig.press(.down)
        rig.press(.down)
        rig.land()
        expect(rig.rows[1].hasPrefix("average incoming cost"), "\(rig.rows)")
        expectEqual(rig.lit(trip.flights, "cost"), .read)
        rig.press(.escape)
        rig.land()
        expectEqual(rig.lit(trip.flights, "cost"), nil, "and lets go as the list shuts")
        rig.press(.escape)
    },
])
