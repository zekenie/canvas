import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import TestKit
import TextEditing
import Types

// A value's name typed over, and the short lists that have the keys.

@MainActor let writingNameTests = Suite("Writing a name and choosing from a list", [
    test("a name typed over moves the value, and Return respells what reads it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        expectEqual(rig.text, "cost")
        rig.type("fare")
        rig.press(.return)
        expectEqual(try rig.typed(trip.flights), ["fare": .number(1480)])
        expectEqual(rig.editor.undoHistory.undoName, "Rename Value")
    },
    test("where other shapes have a value of that name, a list offers it on them too, the first lit and tried on the board") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        rig.type("fare")
        rig.press(.return)
        expectEqual(rig.rows, ["Rename it on the other 4 too", "Only here"])
        expectEqual(rig.lit, 0)
        let ringed = rig.editor.formulaLight?.marks.keys.filter { $0.content == .name }.count
        expectEqual(ringed, 4, "the lit one is ringed on the shapes it reaches")
        rig.press(.return)
        expect(!rig.isOpen)
        for shape in [trip.hotel, trip.food, trip.total, trip.each] {
            let said = try rig.line(shape)
            expect(said.allSatisfy { $0.hasPrefix("fare") }, "\(said)")
        }
        expectEqual(try rig.formula(trip.total, "fare"), "sum(incoming.fare)", "and what read it says the new name")
        rig.settle()
        expectEqual(try rig.line(trip.total), ["fare = 2320"], "to the same")
    },
    test("a name changed here and on the others is one step, taken back whole") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        rig.type("fare")
        rig.press(.return)
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.line(trip.food), ["fare 420"])
        rig.editor.undo()
        rig.settle()
        expectEqual(try rig.line(trip.food), ["cost 420"], "the others come back")
        expectEqual(try rig.line(trip.flights), ["cost 1480"], "and so does this one: it is one step")
    },
    test("Only here leaves the others as they are, and the rings are taken off") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        rig.type("fare")
        rig.press(.return)
        rig.press(.down)
        expectEqual(rig.editor.formulaLight?.marks.keys.filter { $0.content == .name }.count, 0, "the light moving on puts the try back")
        rig.press(.return)
        expectEqual(try rig.line(trip.food), ["cost 420"])
        expectEqual(try rig.line(trip.flights), ["fare 1480"])
    },
    test("a list's Escape and Tab shut it and put back what was tried") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        for chord in [Chord.escape, .tab] {
            expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
            rig.type("fare")
            rig.press(.return)
            rig.press(chord)
            expect(!rig.isOpen)
            expectEqual(try rig.line(trip.food), ["cost 420"])
            expectEqual(rig.editor.formulaLight?.marks.keys.filter { $0.content == .name }.count, 0)
            expect(rig.open(FormulaCell(trip.flights, "fare", .name)))
            rig.type("cost")
            rig.press(.return)
        }
    },
    test("Escape in the name leaves it as it was") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        rig.type("fare")
        rig.press(.escape)
        expectEqual(try rig.typed(trip.flights), ["cost": .number(1480)])
        expectEqual(rig.closings, [.escaped])
    },
    test("a name that can't be had says why and keeps the field open") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Venue", values: ["cost": 1480, "tax": 20])
        expect(rig.open(FormulaCell(shape, "tax", .name)))
        rig.type("cost")
        rig.press(.return)
        expect(rig.isOpen)
        expectEqual(rig.rows, ["It has a cost already."])
        rig.press(.escape)
        expect(rig.open(FormulaCell(shape, "tax", .name)))
        rig.type("today")
        rig.press(.return)
        expectEqual(rig.rows, ["“today” is a word formulas use."])
    },
    test("a name a type gives is changed at the type: its name has no field") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(!rig.open(FormulaCell(board.login, "points", .name)))
    },

    // MARK: Typed over

    test("the shapes that say something over a type's formula are listed: use it for all, then each, the first lit and tried") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        for (sprint, value) in [(board.twelve, "50"), (board.thirteen, "70")] {
            expect(rig.open(FormulaCell(sprint, "points")))
            rig.type(value)
            rig.press(.return)
        }
        rig.settle()
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points 50 | 14"])
        expect(rig.open(FormulaCell(board.sprint, "points", .overs)))
        expectEqual(rig.rows, ["Use the formula for all 2", "Sprint 12 | 50 → 14", "Sprint 13 | 70 → 8"])
        expectEqual(rig.lit, 0)
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 14"], "the lit one is tried on the board")
        expectEqual(rig.editor.formulaLight?.marks.count, 2, "and ringed there")
        rig.press(.down)
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 14"])
        expectEqual(try rig.line(board.thirteen), ["capacity 22", "points 70 | 8"], "the one before is put back as the light moves on")
        rig.press(.down)
        rig.press(.escape)
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points 50 | 14"], "Escape shuts it and puts it back")
        expect(!rig.isOpen)
    },
    test("Return picks: the formula for that one, or for all; Space picks too") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        for (sprint, value) in [(board.twelve, "50"), (board.thirteen, "70")] {
            expect(rig.open(FormulaCell(sprint, "points")))
            rig.type(value)
            rig.press(.return)
        }
        expect(rig.open(FormulaCell(board.sprint, "points", .overs)))
        rig.press(.down)
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 14"])
        expectEqual(try rig.line(board.thirteen), ["capacity 22", "points 70 | 8"])
        expect(rig.open(FormulaCell(board.sprint, "points", .overs)))
        expectEqual(rig.rows, ["Sprint 13 | 70 → 8"], "not for one alone")
        rig.press(.space)
        rig.settle()
        expectEqual(try rig.line(board.thirteen), ["capacity 22", "points = 8"])
    },
    test("it opens nothing where nothing is typed over") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(!rig.open(FormulaCell(board.sprint, "points", .overs)))
    },
])
