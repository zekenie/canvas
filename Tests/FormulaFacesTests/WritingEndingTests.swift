import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Geometry
import TestKit
import TextEditing
import Types

// Whatever ends the field, what was typed in it is kept, as one step with its name that an undo takes back and a redo brings again.

/// What ends a field, and how it says it ended.
@MainActor
private struct Ending {
    let name: String
    let how: FormulaOpeningClose
    let end: (WritingRig) throws -> Void

    static let all = [
        Ending(name: "Return", how: .kept) { $0.press(.return) },
        Ending(name: "Escape", how: .escaped) { $0.press(.escape) },
        Ending(name: "Tab", how: .tabbed(back: false)) { $0.press(.tab) },
        Ending(name: "⇧Tab", how: .tabbed(back: true)) { $0.press(.backTab) },
        Ending(name: "a click on the canvas", how: .left) { $0.h.click(at: CGPoint(x: 1190, y: 790)) },
        Ending(name: "a press in the window off the canvas", how: .left) { $0.editor.closeCard(.pressedElsewhere) },
        Ending(name: "a shape edited", how: .left) { $0.editor.closeCard(.editing) },
        Ending(name: "the shape drawn as a skeleton", how: .left) { rig in
            rig.editor.camera = Camera(origin: .zero, zoom: 0.1)
            rig.settle()
        },
        Ending(name: "another card", how: .left) { rig in
            expect(rig.editor.showCard(CanvasCard(id: "another", anchor: CGRect(x: 0, y: 0, width: 10, height: 10), view: NSView(), showsZoomedOut: true, size: { _ in .zero })))
            rig.editor.closeCard()
        },
    ]
}

@MainActor let writingEndingTests = Suite("However the field closes", [
    test("a value typed over an answer is kept by every one of them, one step that undoes and redoes") {
        for ending in Ending.all {
            let rig = try WritingRig()
            defer { rig.close() }
            let trip = rig.trip()
            expect(rig.open(FormulaCell(trip.total, "cost")))
            rig.type("50")
            try ending.end(rig)
            expect(!rig.isOpen, ending.name)
            expectEqual(rig.closings, [ending.how], ending.name)
            expectEqual(try rig.typed(trip.total)["cost"], .number(50), ending.name)
            expectEqual(rig.editor.undoHistory.undoName, "Change Cost", ending.name)
            rig.editor.undo()
            expectEqual(try rig.typed(trip.total)["cost"], nil, ending.name)
            rig.editor.redo()
            expectEqual(try rig.typed(trip.total)["cost"], .number(50), ending.name)
        }
    },
    test("a formula that reads is the formula, and one half written a draft beside the one before, by every one of them but Return") {
        for ending in Ending.all where ending.how != .kept {
            for (typed, formula, draft) in [(" + 1", "sum(incoming.cost) + 1", nil), (" + (", "sum(incoming.cost)", "sum(incoming.cost) + (")] as [(String, String, String?)] {
                let rig = try WritingRig()
                defer { rig.close() }
                let trip = rig.trip()
                expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
                rig.type(typed)
                try ending.end(rig)
                expectEqual(try rig.formula(trip.total, "cost"), formula, ending.name)
                expectEqual(try rig.draft(trip.total, "cost"), draft, ending.name)
                rig.editor.undo()
                expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)", ending.name)
                expectEqual(try rig.draft(trip.total, "cost"), nil, ending.name)
                rig.editor.redo()
                expectEqual(try rig.draft(trip.total, "cost"), draft, ending.name)
            }
        }
    },
    test("the next value is added by every one of them, and one with no name it can have is kept under none") {
        for ending in Ending.all where ending.how != .tabbed(back: true) {
            for (line, key, isDraft) in [("rate 5", "rate", false), ("7", "", true), ("today 7", "", true), ("=3 * ", "", true)] {
                let rig = try WritingRig()
                defer { rig.close() }
                let shape = rig.slab("Plan")
                rig.settle()
                expect(rig.open(FormulaCell(shape, "", .new)))
                rig.type(line)
                if isDraft, ending.how == .kept { continue }
                try ending.end(rig)
                let why = "\(line), \(ending.name)"
                if isDraft {
                    expectEqual(try rig.draft(shape, ""), line == "=3 * " ? "= 3 *" : "7", why)
                } else {
                    expectEqual(try rig.typed(shape)[key], .number(5), why)
                }
                expectEqual(rig.editor.undoHistory.undoName, isDraft ? "Add Value" : "Add Rate", why)
                rig.editor.closeCard()
                rig.editor.undo()
                expect(try rig.line(shape).isEmpty, why)
                rig.editor.redo()
                expect(try !rig.line(shape).isEmpty, why)
            }
        }
    },
    test("a name is changed by every one of them but Escape, which leaves it as it was") {
        for ending in Ending.all {
            let rig = try WritingRig()
            defer { rig.close() }
            let shape = rig.slab("Plan", values: ["rate": 5])
            rig.settle()
            expect(rig.open(FormulaCell(shape, "rate", .name)))
            rig.type("fee")
            try ending.end(rig)
            let isLeft = ending.how == .escaped
            expectEqual(try rig.typed(shape), [isLeft ? "rate" : "fee": .number(5)], ending.name)
            guard !isLeft else { continue }
            expectEqual(rig.editor.undoHistory.undoName, "Rename Value", ending.name)
            rig.editor.undo()
            expectEqual(try rig.typed(shape), ["rate": .number(5)], ending.name)
            rig.editor.redo()
            expectEqual(try rig.typed(shape), ["fee": .number(5)], ending.name)
        }
    },
    test("the next field of a type is added by every one of them, of the kind said so far or Text") {
        for ending in Ending.all where ending.how != .tabbed(back: true) && ending.how != .kept {
            for (typed, kind) in [("", DefinedKind.text), ("number", .number)] {
                let rig = try WritingRig()
                defer { rig.close() }
                let type = rig.type("Order", [("paid", WritingRig.yesNo, nil)])
                expect(rig.open(FormulaCell(type, "", .new)))
                rig.type("size")
                if !typed.isEmpty || ending.how == .tabbed(back: false) {
                    rig.press(.return)
                    rig.type(typed)
                }
                try ending.end(rig)
                if ending.how == .tabbed(back: false) { rig.press(.escape) }
                let field = try require(rig.editor.fieldDefiner).fields(of: type).last
                expectEqual(field?.key, "size", ending.name)
                expectEqual(field?.kind, kind, ending.name)
                expectEqual(rig.editor.undoHistory.undoName, "Add Size", ending.name)
                rig.editor.undo()
                expectEqual(try require(rig.editor.fieldDefiner).fields(of: type).map(\.key), ["paid"], ending.name)
            }
        }
    },
    test("a press on another value, and on the next value, takes in what was typed in the one before it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.insurance, "", .new)))
        rig.type("180")
        try rig.click(FormulaCell(trip.total, "cost"))
        expectEqual(try rig.typed(trip.insurance)["cost"], .number(180))
        expectEqual(rig.editor.inPlaceWriting?.cell, FormulaCell(trip.total, "cost"))
        expectEqual(rig.text, "2500", "what it says now, with the one just taken in")
        rig.type("9")
        rig.hover(trip.flights)
        try rig.click(FormulaCell(trip.flights, "", .new))
        expectEqual(try rig.typed(trip.total)["cost"], .number(9))
        expectEqual(rig.closings, [.left], "the first hears it, and the one a press opened has nobody to tell")
    },
    test("undo from the menu takes back what was typed, all of it, and redo brings it again; what was not in the file yet too") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.type(" + 1")
        rig.editor.undo()
        expect(!rig.isOpen)
        expectEqual(rig.closings, [.left])
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost)")
        rig.editor.redo()
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost) + 1")
        expect(rig.open(FormulaCell(trip.insurance, "", .new)))
        rig.type("180")
        rig.editor.undo()
        expectEqual(try rig.typed(trip.insurance), [:])
        expectEqual(try rig.formula(trip.total, "cost"), "sum(incoming.cost) + 1", "and nothing before it")
        rig.editor.redo()
        expectEqual(try rig.typed(trip.insurance), ["cost": .number(180)])
    },
    test("a list closed with a row lit leaves nothing it tried, and no step") {
        for ending in Ending.all where ending.how != .kept {
            let rig = try WritingRig()
            defer { rig.close() }
            let board = rig.sprints()
            expect(rig.open(FormulaCell(board.twelve, "points")))
            rig.type("50")
            rig.press(.return)
            rig.closings = []
            expect(rig.open(FormulaCell(board.sprint, "points", .overs)))
            expectEqual(try rig.typed(board.twelve)["points"], nil, "the lit one is tried on the board")
            expectEqual(rig.editor.formulaLight?.marks[FormulaCell(board.twelve, "points")], FormulaMark(.read), "and ringed there")
            try ending.end(rig)
            expect(!rig.isOpen, ending.name)
            expectEqual(try rig.typed(board.twelve)["points"], .number(50), ending.name)
            expectEqual(rig.editor.undoHistory.undoName, "Change Points", ending.name)
            expectEqual(rig.editor.formulaLight?.marks.isEmpty, true, ending.name)
            expectEqual(rig.closings, [ending.how], ending.name)
        }
    },
    test("undo with a row lit takes back what was done before the list, and not what it tried") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.twelve, "points")))
        rig.type("50")
        rig.press(.return)
        expect(rig.open(FormulaCell(board.sprint, "points", .overs)))
        rig.editor.undo()
        rig.settle()
        expect(!rig.isOpen)
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points = 14"])
        rig.editor.redo()
        rig.settle()
        expectEqual(try rig.line(board.twelve), ["capacity 22", "points 50 | 14"])
    },
    test("the window losing the keyboard changes nothing: the field is there as the window has it again") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost")))
        rig.type("5")
        rig.window.resignKey()
        rig.settle()
        expect(rig.isOpen)
        rig.window.becomeKey()
        rig.type("0")
        rig.press(.return)
        expectEqual(try rig.typed(trip.total)["cost"], .number(50))
    },
    test("the list of a first formula is one step with nothing but its own change, and the opening is told once") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        for rows in [0, 1] {
            rig.closings = []
            let before = rig.editor.file
            expect(rig.open(FormulaCell(board.task, "points"), part: .value) == false, "a type has no value of its own")
            let opening = FormulaOpening(FormulaCell(board.task, "points", .formula), over: CGRect(x: 60, y: 340, width: 120, height: 19), typed: "=", closed: { rig.closings.append($0) })
            expect(rig.editor.formulaLight?.open(opening) ?? false)
            rig.type("2 * 3")
            rig.press(.return)
            expectEqual(rig.closings, [], "the list is still open")
            if rows == 1 { rig.press(.down) }
            rig.press(.return)
            expectEqual(rig.closings, [.kept])
            expectEqual(try rig.typed(board.login)["points"], rows == 0 ? nil : .number(5))
            if rows == 0 {
                expectEqual(rig.editor.undoHistory.undoName, "Use Formula")
                rig.editor.undo()
                expectEqual(try rig.typed(board.login)["points"], .number(5))
            }
            expectEqual(rig.editor.undoHistory.undoName, "Change Points")
            rig.editor.undo()
            expect(rig.editor.file == before, "nothing else changed")
        }
    },
    test("a press from one half-typed value onto another is two steps: each Undo takes back its own") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        try rig.click(FormulaCell(trip.flights, "cost"))
        rig.type("99")
        try rig.click(FormulaCell(trip.food, "cost"))
        rig.type("50")
        rig.press(.return)
        expectEqual(try rig.line(trip.flights), ["cost 99"])
        expectEqual(try rig.line(trip.food), ["cost 50"])
        rig.editor.undo()
        expectEqual(try rig.line(trip.flights), ["cost 99"], "the first is a step of its own")
        expectEqual(try rig.line(trip.food), ["cost 420"])
        rig.editor.undo()
        expectEqual(try rig.line(trip.flights), ["cost 1480"])
    },
])
