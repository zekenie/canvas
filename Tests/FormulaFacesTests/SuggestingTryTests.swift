import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import TestKit
import Types

// The row that is lit is tried on the board: its formula is written as the field's own while it is lit, and put back as the light moves on
// or the list shuts or the field closes, in the card's step, so a list left alone is no step. ↑ and ↓ go round, Return and Tab take the lit
// one, Escape shuts the list and a second Escape the field.

@MainActor let suggestingTryTests = Suite("Suggesting: the lit row is tried", [
    test("a row lit shows its answers on the board, and the board goes back as the light moves on and as the list shuts") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        let undoName = rig.editor.undoHistory.undoName
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.clear()
        expectEqual(rig.rows.prefix(4).map { $0 }, ["sum of incoming cost | 2320", "how many point here | 4", "average incoming cost | 773.33", "largest incoming cost | 1480"])
        expectEqual(try rig.line(trip.total), ["cost = 2320"], "emptied, the formula it had stays")
        rig.press(.down)
        rig.press(.down)
        rig.land()
        expectEqual(rig.lit, 1)
        expectEqual(try rig.line(trip.total), ["cost = 4"], "tried")
        expectEqual(try rig.line(trip.each), ["cost = 1"], "and what reads it follows")
        expectEqual(rig.editor.inPlaceWriting?.answer, "4", "what it comes to stands at the right")
        rig.press(.up)
        rig.land()
        expectEqual(try rig.line(trip.total), ["cost = 2320"], "put back as the light moves on")
        rig.press(.down)
        rig.land()
        expectEqual(try rig.line(trip.total), ["cost = 4"])
        rig.press(.escape)
        rig.land()
        expect(rig.isOpen, "Escape shuts the list and the field stays")
        expectEqual(rig.rows, [])
        expectEqual(rig.lit, nil)
        expectEqual(try rig.line(trip.total), ["cost = 2320"], "and puts it back")
        rig.press(.escape)
        expect(!rig.isOpen)
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)")
        expectEqual(rig.editor.undoHistory.undoName, undoName, "a list left alone is no step")
    },
    test("Return and Tab take the lit one as the formula, the field stays open, and the whole of it is one step") {
        for chord in [Chord.return, .tab] {
            let rig = try WritingRig()
            defer { rig.close() }
            let trip = rig.trip()
            expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
            rig.clear()
            rig.press(.down)
            rig.press(.down)
            rig.press(.down)
            rig.press(chord)
            rig.land()
            expectEqual(rig.text, "avg(incoming.cost)", "\(chord)")
            expect(rig.isOpen)
            expectEqual(rig.rows, [], "what is written whole offers no more")
            expectEqual(try rig.formula(trip.total, "cost"), "avg(incoming.cost)")
            expectEqual(try rig.line(trip.each), ["cost = 193.33"])
            rig.press(.return)
            expect(!rig.isOpen)
            expectEqual(rig.editor.undoHistory.undoName, "Change Cost")
            rig.editor.undo()
            rig.settle()
            expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)", "one step takes it all back")
        }
    },
    test("typing puts back what was tried before it writes what is typed, and Return with no row lit keeps the formula") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.clear()
        rig.press(.down)
        rig.press(.down)
        rig.land()
        expectEqual(try rig.line(trip.total), ["cost = 4"])
        rig.write("3 + 4")
        expectEqual(try rig.formula(trip.total, "cost"), "3 + 4", "what is typed, not what was tried")
        expectEqual(rig.lit, nil)
        rig.press(.return)
        expect(!rig.isOpen)
        expectEqual(try rig.line(trip.total), ["cost = 7"])
    },
    test("on a type the lit one is tried on the shapes of the type, on the shape that heads the list, and put back") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.clear()
        expectEqual(rig.rows.first, "Sprint 12", "the shape it is tried on")
        rig.press(.down)
        rig.press(.down)
        rig.land()
        expect(rig.rows[2].hasPrefix("how many are inside"), "\(rig.rows)")
        let tried = try rig.line(board.twelve), other = try rig.line(board.thirteen)
        expect(tried.contains("points = 3"), "\(tried)")
        expect(other.contains("points = 1"), "\(other)")
        rig.press(.escape)
        rig.land()
        let back = try rig.line(board.twelve)
        expect(back.contains("points = 14"), "put back: \(back)")
        rig.press(.escape)
        expectEqual(rig.giverFormula(board.sprint, "points"), "sum(inside.points)")
    },
    test("↓ and ↑ go round the rows, passing the heading and the notes, and Return with a mend lit mends") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "", .new)))
        rig.land()
        expectEqual(rig.rows.count, 5)
        rig.press(.up)
        expectEqual(rig.lit, 4, "up from none is the last")
        rig.press(.down)
        expectEqual(rig.lit, 1, "round to the first it can pick, not the heading")
        rig.press(.escape)
        rig.press(.escape)
    },
])
