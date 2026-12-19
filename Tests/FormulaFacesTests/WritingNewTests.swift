import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import TestKit
import TextEditing
import Types

// The next value of a shape, and the next field of a type: a line typed as it will read.

@MainActor let writingNewTests = Suite("The next value", [
    test("the name first, then the value: Return adds it and the field goes on to the next line") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Venue")
        expect(rig.open(FormulaCell(shape, "", .new)))
        expectEqual(rig.texts, ["", ""], "a name and a value, empty")
        rig.type("cost")
        rig.press(.return)
        expectEqual(rig.texts[0], "cost", "Return in the name goes to the value")
        rig.type("1480")
        rig.press(.return)
        expectEqual(try rig.typed(shape), ["cost": .number(1480)])
        expectEqual(rig.editor.undoHistory.undoName, "Add Cost")
        expect(rig.isOpen, "typing goes on on the next line")
        expectEqual(rig.texts, ["", ""])
        rig.press(.return)
        expect(!rig.isOpen, "Return on a line with nothing typed closes it")
        expectEqual(rig.editor.undoHistory.undoName, "Add Cost", "and changes nothing")
    },
    test("it reads on to the value at a space before a number, at = and at :") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Venue")
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("cost 1480")
        expectEqual(rig.texts, ["cost", "1480"], "the name is moved aside as the value begins")
        rig.press(.return)
        rig.type("owner: Dana")
        expectEqual(rig.texts, ["owner", "Dana"])
        rig.press(.return)
        rig.type("nights = 3 * 2")
        expectEqual(rig.texts, ["nights", "3 * 2"])
        rig.press(.return)
        expectEqual(try rig.typed(shape), ["cost": .number(1480), "owner": .string("Dana")])
        expectEqual(try rig.formula(shape, "nights"), "3 * 2")
        expectEqual(try rig.line(shape), ["cost 1480", "owner Dana", "nights = 6"], "in the order they were given")
    },
    test("where there is a likely name it is filled in and the keyboard is in the value: a column of costs is numbers and Return") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.insurance, "", .new)))
        expectEqual(rig.texts, ["cost", ""], "the name most shapes of the board go by")
        expectEqual(rig.text, "", "the keyboard is in the value")
        rig.type("180")
        rig.press(.return)
        expectEqual(try rig.typed(trip.insurance), ["cost": .number(180)])
        rig.press(.escape)
        rig.settle()
        expectEqual(try rig.line(trip.total), ["cost = 2500"], "what points at it follows")
    },
    test("a name only offered gives way to one that is typed in the value, and a day typed there is a day") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.insurance, "", .new)))
        rig.type("nights 3")
        expectEqual(rig.texts, ["nights", "3"])
        rig.press(.return)
        rig.press(.escape)
        let other = rig.slab("Hotel 2", at: CGPoint(x: 300, y: 600))
        expect(rig.open(FormulaCell(other, "", .new)))
        expectEqual(rig.texts[0], "nights", "the name last given on the board")
        rig.type("Nov 3")
        expectEqual(rig.texts, ["nights", "Nov 3"], "a day, not a name and a number")
        rig.press(.return)
        guard case .string(let day)? = try rig.typed(other)["nights"] else { return expect(false, "a day") }
        expect(day.hasSuffix("-11-03"), day)
        rig.press(.escape)
        let last = rig.slab("Hotel 3", at: CGPoint(x: 300, y: 800))
        expect(rig.open(FormulaCell(last, "", .new)))
        expectEqual(rig.texts, ["nights", ""])
        rig.type("owner: Dana")
        expectEqual(rig.texts, ["owner", "Dana"], "the name typed leaves the value, with what ends it")
        rig.press(.return)
        expectEqual(try rig.typed(last), ["owner": .string("Dana")])
    },
    test("started with =, the keyboard is in the formula, and the name it reads is offered unless another is typed") {
        let rig = try WritingRig()
        defer { rig.close() }
        let hours = rig.slab("Plan", values: ["hours": 5, "rate": 2])
        let more = rig.slab("Prep", at: CGPoint(x: 60, y: 300), values: ["hours": 7, "rate": 3])
        let again = rig.slab("Extra", at: CGPoint(x: 60, y: 520), values: ["hours": 1])
        let sum = rig.slab("Sum", at: CGPoint(x: 420, y: 300))
        for from in [hours, more, again] { rig.wire(from, sum) }
        rig.settle()
        expect(rig.open(FormulaCell(sum, "", .new), typed: "="))
        expectEqual(rig.texts, ["hours", ""], "the likely name is already beside it")
        rig.type("sum(incoming.rate)")
        expectEqual(rig.texts, ["rate", "sum(incoming.rate)"], "= sum(incoming.rate) is rate unless another is typed")
        rig.press(.return)
        rig.settle()
        expectEqual(try rig.formula(sum, "rate"), "sum(incoming.rate)")
        expectEqual(try rig.line(sum), ["rate = 5"])
    },
    test("a formula typed with its name is a formula; a number alone typed after = is a value") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Plan")
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("cost = 3 * 140")
        rig.press(.return)
        rig.type("fee = 25")
        rig.press(.return)
        expectEqual(try rig.formula(shape, "cost"), "3 * 140")
        expectEqual(try rig.typed(shape)["fee"], .number(25))
    },
    test("a name that can't be had is said under the field and the field stays open") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Venue", values: ["cost": 1480])
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("cost 5")
        rig.press(.return)
        expect(rig.isOpen)
        expectEqual(rig.rows, ["It has a cost already."])
        expectEqual(try rig.typed(shape), ["cost": .number(1480)])
        let other = rig.slab("Visit", at: CGPoint(x: 400, y: 80))
        expect(rig.open(FormulaCell(other, "", .new)))
        rig.type("today 5")
        expectEqual(rig.rows, ["“today” is a word formulas use."])
    },
    test("a value left with no name is kept as a nameless draft, and opens again as it was left") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Plan")
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("180")
        expectEqual(rig.texts, ["", "180"], "a number typed where the name goes is the value")
        rig.press(.escape)
        expectEqual(try rig.draft(shape, ""), "180")
        expect(rig.open(FormulaCell(shape, "", .new)))
        expectEqual(rig.texts, ["", "180"])
        rig.press(.return)
        expect(rig.isOpen, "a name is wanted: Return asks for it")
        rig.type("cost")
        rig.press(.return)
        expectEqual(try rig.typed(shape), ["cost": .number(180)])
        expectEqual(try rig.draft(shape, ""), nil, "the draft is gone once it has a name")
    },
    test("Return in the name goes to the value; Backspace in an empty value and ⇧Tab go back to the name, all of it selected") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Plan")
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("cost")
        rig.press(.tab)
        expect(rig.window.firstResponder === rig.card?.view.descendants(EditingTextView.self).last)
        rig.press(.delete)
        expect(rig.window.firstResponder === rig.card?.view.descendants(EditingTextView.self).first)
        expectEqual((rig.field)?.selectedRange().length, 4)
        rig.press(.tab)
        rig.press(.backTab)
        expect(rig.window.firstResponder === rig.card?.view.descendants(EditingTextView.self).first)
    },
    test("Escape and a press elsewhere keep what was typed") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Plan")
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("cost 5")
        rig.press(.escape)
        expectEqual(try rig.typed(shape), ["cost": .number(5)])
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("tax 1")
        rig.editor.closeCard(.pressedElsewhere)
        expectEqual(try rig.typed(shape), ["cost": .number(5), "tax": .number(1)])
        expectEqual(rig.closings.last, .left)
    },
    test("it is one line of a field with no room under the shape's words: the note's width less 22 where it fits") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Plan", size: CGSize(width: 300, height: 120))
        expect(rig.open(FormulaCell(shape, "", .new)))
        let size = try require(rig.card).size(CGSize(width: 1000, height: 1000))
        expectEqual(size.width, 278)
        expectEqual(size.height, 24)
    },

    // MARK: On a type

    test("on a type: the name, then the kind, listed as typed") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.task, "", .new)))
        rig.type("estimate")
        rig.press(.return)
        expectEqual(rig.rows, ["Text", "Number", "Date", "Yes or no", "Choice", "= | formula"])
        rig.type("n")
        expectEqual(rig.rows, ["Number"])
        rig.press(.return)
        expect(rig.isOpen, "the field goes on to the next line")
        let fields = try require(rig.editor.fieldDefiner).fields(of: board.task)
        expectEqual(fields.map(\.key), ["points", "due", "estimate"])
        expectEqual(rig.editor.undoHistory.undoName, "Add Estimate")
        expect(try rig.line(board.login).contains("estimate") == false, "no value yet, so no line says it")
    },
    test("on a type: `=` typed where the kind goes is a formula, with no list of kinds over it, and Return adds it as that") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "", .new)))
        rig.type("left")
        rig.press(.return)
        expectEqual(rig.rows.count, 6)
        rig.type("=capacity - points")
        expectEqual(rig.rows, [])
        rig.press(.return)
        expectEqual(rig.giverFormula(board.sprint, "left"), "capacity - points")
        rig.press(.escape)
        expectEqual(rig.editor.undoHistory.undoName, "Add Left")
    },
    test("a kind mistyped is no kind: the one it is near is first of them all, and none is lit, so Return makes no field of another kind") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.task, "", .new)))
        rig.type("size")
        rig.press(.return)
        for (typed, near) in [("enum", "Number"), ("dtae", "Date"), ("nubmer", "Number")] {
            rig.type(typed)
            expect(rig.rows.first?.contains("isn’t a kind of value") == true, typed)
            expectEqual(rig.rows.dropFirst().first, near, typed)
            expectEqual(rig.rows.count, 6, "every kind is there to pick: \(rig.rows)")
            expectEqual(rig.lit, nil, typed)
            rig.press(.return)
            expectEqual(try require(rig.editor.fieldDefiner).fields(of: board.task).contains { $0.key == "size" }, false, typed)
            if typed != "nubmer" { for _ in typed { rig.press(.delete) } }
        }
        rig.press(.down)
        rig.press(.return)
        let fields = try require(rig.editor.fieldDefiner).fields(of: board.task)
        expectEqual(fields.last?.key, "size")
        expectEqual(fields.last?.kind, .number)
        rig.press(.escape)
    },
    test("a kind that isn't one is said, and a list of words is a choice") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.task, "", .new)))
        rig.type("size")
        rig.press(.return)
        rig.type("zebra")
        expect(rig.rows.first?.contains("isn’t a kind of value") == true, rig.rows.joined(separator: ", "))
        rig.press(.delete)
        rig.press(.delete)
        rig.press(.delete)
        rig.press(.delete)
        rig.press(.delete)
        rig.type("small, large")
        rig.press(.return)
        let fields = try require(rig.editor.fieldDefiner).fields(of: board.task)
        expectEqual(fields.last?.key, "size")
        expectEqual(fields.last?.options, ["small", "large"])
    },
    test("on a type, a name left alone is a text field: nothing typed is lost") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.task, "", .new)))
        rig.type("owner")
        rig.press(.escape)
        let fields = try require(rig.editor.fieldDefiner).fields(of: board.task)
        expectEqual(fields.last?.key, "owner")
    },
    test("on a type, = takes a formula for the field, whose kind is what it comes to") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "", .new)))
        rig.type("left")
        rig.press(.return)
        rig.type("=")
        rig.type("capacity - points")
        rig.press(.return)
        rig.settle()
        expectEqual(rig.giverFormula(board.sprint, "left"), "capacity - points")
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 14", "left = 8"])
    },
])
