import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import SlashCommands
import TestKit
import Types

// `/value`: a value said in the command's line is added at once, and anything less opens the line it would stand on, what was typed on it.

extension WritingRig {
    /// Runs `/value` with what is typed after it, as a line for the shape; false where the shape doesn't offer it.
    fileprivate func say(_ words: String, on shape: ShapeID) throws -> Bool {
        let ran = try require(editor.slashCommands).run("value", on: shape, with: SlashArguments([.text(words)]))
        window.settle()
        settle()
        return ran
    }
}

@MainActor let writingCommandTests = Suite("/value", [
    test("a name and a value are added at once, in one step, read as the line reads them: a number, words after a colon, a day, a formula") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Venue")
        for (words, said) in [("cost 1480", "cost 1480"), ("owner: Dana", "owner Dana"), ("nights = 3 * 2", "nights = 6"), ("rooms = 2", "rooms 2")] {
            let before = try rig.line(shape)
            expect(try rig.say(words, on: shape), words)
            expect(!rig.isOpen, "\(words): nothing more to ask")
            expectEqual(try rig.line(shape).last, said)
            expectEqual(rig.editor.undoHistory.undoName, "Add Value")
            rig.editor.undo()
            rig.settle()
            expectEqual(try rig.line(shape), before, "\(words): one step")
            rig.editor.redo()
            rig.settle()
            expectEqual(try rig.line(shape).last, said)
        }
        expectEqual(try rig.formula(shape, "nights"), "3 * 2")
    },
    test("with nothing after it the line opens where the next value goes, with the likely name, and goes on to the next as from its menu") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(try rig.say("", on: trip.insurance))
        expect(rig.isOpen)
        expectEqual(rig.texts, ["cost", ""], "the likely name is filled in")
        rig.type("180")
        rig.press(.return)
        expectEqual(try rig.line(trip.insurance), ["cost 180"])
        expect(rig.isOpen, "on to the next")
        rig.press(.escape)
        expect(!rig.isOpen)
    },
    test("what can't be added as it stands loses nothing: the line opens with it, and says why") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        // A name the shape has already.
        expect(try rig.say("cost 99", on: trip.flights))
        expect(rig.isOpen)
        expectEqual(rig.texts, ["cost", "99"])
        expectEqual(try rig.line(trip.flights), ["cost 1480"], "what it has stays")
        rig.editor.closeCard()
        rig.settle()
        rig.editor.undo()
        rig.settle()
        // A formula with a slip in it.
        expect(try rig.say("tax = cost /", on: trip.food))
        expect(rig.isOpen)
        expectEqual(rig.texts, ["tax", "cost /"])
        rig.type(" 5")
        rig.press(.return)
        rig.press(.escape)
        rig.settle()
        expectEqual(try rig.line(trip.food), ["cost 420", "tax = 84"])
        // A name that waits for its value.
        expect(try rig.say("owner", on: trip.hotel))
        expect(rig.isOpen)
        expectEqual(rig.texts, ["owner", ""])
        rig.type("Dana")
        expectEqual(rig.texts, ["owner", "Dana"])
        rig.press(.return)
        rig.press(.escape)
        expectEqual(try rig.line(trip.hotel), ["cost = 420", "owner Dana"])
    },
    test("a name alone is the name, whatever name others have; a formula with no name is all there; and neither is run together with what was left unnamed") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip(), shape = trip.insurance
        expect(try rig.say("owner", on: shape))
        expectEqual(rig.texts, ["owner", ""], "no likely name in its place")
        rig.type("Dana")
        rig.press(.return)
        rig.press(.escape)
        expectEqual(try rig.line(shape), ["owner Dana"])
        expect(try rig.say("= 3 * 60", on: shape))
        expectEqual(rig.texts, ["cost", "3 * 60"])
        rig.press(.return)
        rig.press(.escape)
        rig.settle()
        expectEqual(try rig.line(shape), ["owner Dana", "cost = 180"])
        // Left with no name.
        let other = rig.slab("Venue", at: CGPoint(x: 900, y: 400))
        expectEqual(rig.editor.fieldWriter?.addValue(NewValueLine.read("3"), to: other), .done)
        rig.settle()
        expect(try rig.say("99", on: other))
        expectEqual(rig.texts.last, "99")
        rig.press(.escape)
        expect(try rig.say("seats", on: other))
        expectEqual(rig.texts, ["seats", ""])
        rig.press(.escape)
        expectEqual(rig.editor.shape(inFile: other)?[FormulasProperty.self]?[""]?.draft, "3", "what was left is still there")
    },
    test("it is offered for one shape that can hold values: not on a type, which holds fields, nor on several; and found as `add value` and as a formula") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints(), plain = rig.slab("Venue", at: CGPoint(x: 900, y: 400)), state = try require(rig.editor.slashCommands)
        @MainActor func offers(_ ids: [ShapeID]) -> Bool { state.commands(for: .selection(ids)).contains { $0.name == "value" } }
        expect(offers([plain]))
        expect(offers([board.login]), "one of a type is given others besides")
        expect(offers([board.twelve]), "a region")
        expect(!offers([board.task]), "a type")
        expect(!offers([plain, board.login]), "one shape's")
        for words in ["value", "add-value", "formula"] {
            expectEqual(state.command(named: words, for: .selection([plain]))?.name, "value", words)
        }
    },
    test("a shape that can't show the line shakes, and nothing is written") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shape = rig.slab("Venue")
        rig.h.zoom(to: 0.1)
        expect(rig.editor.drawsSkeleton(of: shape))
        expect(try rig.say("cost 1480", on: shape), "a whole line needs no place to be written")
        expectEqual(try rig.line(shape), ["cost 1480"])
        expect(try rig.say("", on: shape))
        expect(!rig.isOpen)
        expectEqual(try rig.line(shape), ["cost 1480"])
    },
])
