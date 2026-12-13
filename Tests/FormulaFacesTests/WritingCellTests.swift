import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import TestKit
import TextEditing
import Types

// A value or a formula that stands somewhere, written over where it stands: the field's look, a value typed over an answer, a formula
// written as it is typed, and what each key does.

@MainActor let writingCellTests = Suite("Writing where a value stands", [
    // MARK: The field

    test("the field opens over the words with the value all selected, and the card holds one step") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expectEqual(try rig.line(trip.total), ["cost = 2320"])
        expect(rig.open(FormulaCell(trip.total, "cost")))
        expect(rig.isOpen)
        expectEqual(rig.text, "2320")
        expectEqual(rig.field?.selectedRange().length, 4, "all of it is selected")
        expectEqual(rig.card?.stepName, "Change Cost")
        expectEqual(rig.editor.formulaLight?.writing?.cell, FormulaCell(trip.total, "cost"))
    },
    test("the field is laid over the words it changes: 14-point type at 100%, a 24-point line, the value's width from 92 to 300") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost")))
        let card = try require(rig.card)
        expectEqual(card.placement, .over(leading: 1, line: 24))
        let size = card.size(CGSize(width: 1000, height: 1000))
        expectEqual(size.height, 24)
        expect(size.width >= 92 && size.width <= 300, "its width is \(size.width)")
        expectEqual(rig.field?.font?.pointSize, 14)
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        let formula = try require(rig.card).size(CGSize(width: 1000, height: 1000))
        expect(formula.width >= 176, "a formula is from 176 wide: \(formula.width)")
    },
    test("a field over small words is 11 points on an 18-point line, ring 1.5") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.twelve, "capacity")))
        let card = try require(rig.card)
        expectEqual(card.placement, .over(leading: 0, line: 18))
        expectEqual(rig.field?.font?.pointSize, 11)
    },
    test("a field opened over a rect of its own (a type's formula opened out) is the dark one, 26 tall") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        let over = CGRect(x: 60, y: 340, width: 160, height: 22)
        expect(rig.editor.formulaLight?.open(FormulaOpening(FormulaCell(board.sprint, "points", .formula), over: over)) ?? false)
        let card = try require(rig.card)
        expectEqual(card.placement, .over(leading: 8, line: 26))
        let size = card.size(CGSize(width: 1000, height: 1000))
        expect(size.width >= 190 && size.width <= 420, "\(size.width)")
        expectEqual(size.height, 26)
    },
    test("it opens nowhere for a shape that can't change, and for a value the shape doesn't have") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(!rig.open(FormulaCell(trip.insurance, "cost", .name)), "no such value to be called anything")
        expect(!rig.isOpen)
    },

    // MARK: A value typed over an answer

    test("a value typed over an answer is the shape's own, the formula stays under it, and it is one step") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost")))
        rig.type("50")
        expectEqual(try rig.typed(trip.total)["cost"], .number(50), "written as it is typed")
        rig.press(.return)
        expectEqual(rig.closings, [.kept])
        expect(!rig.isOpen)
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)", "the shape's own formula stays under it")
        expectEqual(try rig.line(trip.total), ["cost 50"])
        expectEqual(try rig.line(trip.each), ["cost = 12.5"], "what reads it follows")
        expectEqual(rig.editor.undoHistory.undoName, "Change Cost")
        rig.editor.undo()
        rig.settle()
        expectEqual(try rig.line(trip.total), ["cost = 2320"], "one step takes it all back")
    },
    test("a click on the struck-out answer goes back to the type's formula, in one step") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.twelve, "points")))
        rig.type("50")
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points 50 | 14"], "what the type's formula comes to stands beside it, struck out")
        rig.closings.removeAll()
        expect(rig.open(FormulaCell(board.twelve, "points", .covered)), "it answers true: no field opens")
        expect(!rig.isOpen)
        expectEqual(rig.closings, [.kept])
        rig.settle()
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 14"])
        expectEqual(rig.editor.undoHistory.undoName, "Use Formula")
    },
    test("typing a digit on an answer starts a value with it, the caret at its end") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), typed: "4"))
        expectEqual(rig.text, "4")
        expectEqual(rig.field?.selectedRange(), NSRange(location: 1, length: 0))
        rig.type("5")
        expectEqual(try rig.typed(trip.total)["cost"], .number(45))
    },
    test("$1,480, 1,480 and 8% are numbers; words stay words; a day is a day") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        for (typed, value) in [("$1,480", JSONValue.number(1480)), ("1,480", .number(1480)), ("8%", .number(0.08)), ("Dana", .string("Dana"))] {
            expect(rig.open(FormulaCell(trip.flights, "cost")))
            rig.type(typed)
            rig.press(.return)
            expectEqual(try rig.typed(trip.flights)["cost"], value, typed)
        }
        expect(rig.open(FormulaCell(trip.flights, "cost")))
        rig.type("Nov 3")
        rig.press(.return)
        guard case .string(let day)? = try rig.typed(trip.flights)["cost"] else { return expect(false, "a day") }
        expect(day.hasSuffix("-11-03"), day)
    },
    test("a typed value emptied gives way to what is under it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost")))
        rig.type("50")
        rig.press(.return)
        expect(rig.open(FormulaCell(trip.total, "cost")))
        rig.press(.delete)
        rig.press(.delete)
        expectEqual(try rig.typed(trip.total)["cost"], nil)
        rig.press(.return)
        expectEqual(try rig.line(trip.total), ["cost = 2320"])
    },
    test("Return, Escape, Tab and a press elsewhere keep what was typed; each says how the field ended") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        let expected: [(Chord?, FormulaOpeningClose)] = [(.return, .kept), (.escape, .escaped), (.tab, .tabbed(back: false)), (.backTab, .tabbed(back: true)), (nil, .left)]
        for (number, (chord, how)) in expected.enumerated() {
            expect(rig.open(FormulaCell(trip.flights, "cost")))
            rig.type("\(number + 10)")
            if let chord { rig.press(chord) } else { rig.editor.closeCard(.pressedElsewhere) }
            expectEqual(rig.closings.last, how)
            expectEqual(try rig.typed(trip.flights)["cost"], .number(Double(number + 10)), "kept")
            expect(!rig.isOpen)
        }
    },
    test("a yes or no flips at a click and a choice lists its options") {
        let rig = try WritingRig()
        defer { rig.close() }
        let kinds = rig.type("Order", [("paid", WritingRig.yesNo, nil), ("status", "{\"type\": \"string\", \"enum\": [\"new\", \"paid\", \"sent\"]}", nil)])
        let order = rig.slab("#1042", of: [kinds], values: ["paid": false, "status": "new"])
        expect(rig.open(FormulaCell(order, "paid")))
        expect(!rig.isOpen, "a flip opens no field")
        expectEqual(try rig.typed(order)["paid"], .bool(true))
        expect(rig.open(FormulaCell(order, "status")))
        expectEqual(rig.rows, ["new", "paid", "sent", "None"])
        expectEqual(rig.lit, 0)
        rig.press(.down)
        rig.press(.return)
        expectEqual(try rig.typed(order)["status"], .string("paid"))
        expect(!rig.isOpen)
    },

    // MARK: A formula

    test("a formula opens as the shape's own, worded, the caret at its end, and is written as it is typed") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        expectEqual(rig.text, "sum(incoming.cost)")
        expectEqual(rig.field?.selectedRange(), NSRange(location: 18, length: 0))
        rig.type(" + 1")
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost) + 1", "the board shows the last text that reads")
        expectEqual(try rig.line(trip.total), ["cost = 2321"], "and its answers follow as you type")
        expectEqual(rig.editor.inPlaceWriting?.answer, "2321", "what it comes to is said at the right")
        rig.press(.return)
        expectEqual(rig.editor.undoHistory.undoName, "Change Cost")
        rig.editor.undo()
        rig.settle()
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)", "typing a formula is one step")
    },
    test("a slip is kept beside the formula before it as a draft, and the board goes on with the one before") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.type(" + zzz")
        expectEqual(try rig.draft(trip.total, "cost"), "sum(incoming.cost) + zzz")
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)")
        expectEqual(try rig.line(trip.total), ["cost = 2320"])
        rig.press(.escape)
        expectEqual(try rig.draft(trip.total, "cost"), "sum(incoming.cost) + zzz", "Escape keeps what was typed: as a draft, since it doesn't read")
        expect(rig.open(FormulaCell(trip.total, "cost")), "a draft opens as it was left")
        expectEqual(rig.text, "sum(incoming.cost) + zzz")
    },
    test("a slip is said once the caret is past it or Return is pressed, never while it is being written") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.type(" + zzz")
        expectEqual(rig.rows, [], "still being written: nothing is said")
        rig.press(.return)
        expect(rig.isOpen, "Return on one that doesn't read leaves the field open")
        expectEqual(rig.rows.count, 1)
        expect(rig.rows[0].contains("zzz"), rig.rows.joined(separator: ", "))
        expectEqual(rig.closings, [])
    },
    test("Return takes a formula away when it is emptied; emptied and left, it stays as it was") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.field?.setSelectedRange(NSRange(location: 0, length: 18))
        rig.press(.delete)
        expectEqual(rig.text, "")
        rig.press(.escape)
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)", "emptied and left, it stays")
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.field?.setSelectedRange(NSRange(location: 0, length: 18))
        rig.press(.delete)
        rig.press(.return)
        expectEqual(try rig.formula(trip.total, "cost"), nil, "only Return takes it away")
    },
    test("a formula takes a typed value's place") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost")))
        rig.type("50")
        rig.press(.return)
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.type(" + 0")
        rig.press(.return)
        expectEqual(try rig.typed(trip.total)["cost"], nil)
        expectEqual(try rig.line(trip.total), ["cost = 2320"])
    },
    test("= typed first turns a value into a formula, and Delete in an empty fresh formula turns it back") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost"), typed: "="))
        expectEqual(rig.text, "")
        rig.press(.delete)
        rig.type("7")
        rig.press(.return)
        expectEqual(try rig.typed(trip.flights)["cost"], .number(7), "a value again")
        expect(rig.open(FormulaCell(trip.flights, "cost")))
        rig.type("=2 * 3")
        expectEqual(try rig.formula(trip.flights, "cost"), "2 * 3")
        expectEqual(try rig.line(trip.flights), ["cost = 6"])
    },
    test("a text that looks like a formula in a field that isn't text is one") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost")))
        rig.type("max(1, 2)")
        expectEqual(try rig.formula(trip.flights, "cost"), "max(1, 2)")
        expectEqual(try rig.line(trip.flights), ["cost = 2"])
    },
    test("a formula on a type changes every shape's answer as it is typed, in one step") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 14"])
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        expectEqual(rig.text, "sum(inside.points)")
        rig.type(" + 1")
        rig.settle()
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 15"])
        expectEqual(try rig.line(board.thirteen), ["capacity 22", "points = 9"])
        rig.press(.return)
        expectEqual(rig.giverFormula(board.sprint, "points"), "sum(inside.points) + 1")
        rig.editor.undo()
        rig.settle()
        expectEqual(rig.giverFormula(board.sprint, "points"), "sum(inside.points)")
    },
    test("a type's first formula over values already typed ends in a list: use it for all, or keep them as they are") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        let place = CGRect(x: 60, y: 340, width: 120, height: 19)
        expect(rig.editor.formulaLight?.open(FormulaOpening(FormulaCell(board.task, "points", .formula), over: place, typed: "=")) ?? false)
        rig.type("2 * 3")
        rig.press(.return)
        expectEqual(rig.rows, ["Use the formula for all 3", "Keep the 3 as they are"])
        expectEqual(rig.lit, 0)
        rig.press(.down)
        rig.press(.return)
        expect(!rig.isOpen)
        expectEqual(try rig.typed(board.login)["points"], .number(5), "kept as they are")
    },
    test("the list after a type's first formula has each shape that says something there: with a formula of its own, half a one, and through a type built on this one") {
        let rig = try WritingRig()
        defer { rig.close() }
        let task = rig.type("Task", [("points", WritingRig.number, nil)]), chore = rig.type("Chore", at: CGPoint(x: 700, y: 400), [])
        rig.editor.transact("Is a") { $0.update(chore) { $0[IsAProperty.self] = [TypeLink(task)] } }
        rig.slab("Typed", of: [task], values: ["points": 5])
        rig.slab("Worked", at: CGPoint(x: 60, y: 300), of: [task], formulas: ["points": "1 + 1"])
        rig.slab("Through", at: CGPoint(x: 60, y: 500), of: [chore], values: ["points": 8])
        rig.slab("Silent", at: CGPoint(x: 360, y: 80), of: [task])
        rig.settle()
        expect(rig.open(FormulaCell(task, "points", .formula)) || rig.editor.formulaLight?.open(FormulaOpening(FormulaCell(task, "points", .formula),
            over: CGRect(x: 700, y: 40, width: 120, height: 19))) == true)
        rig.type("2 * 3")
        rig.press(.return)
        expectEqual(rig.rows, ["Use the formula for all 3", "Keep the 3 as they are"])
        rig.press(.return)
        expectEqual(rig.editor.formulas?.shapes(over: task, "points"), [])
    },
])
