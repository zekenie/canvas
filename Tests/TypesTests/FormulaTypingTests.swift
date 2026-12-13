import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import DetailPanel
import Formulas
import Foundation
import Queries
import Selection
import SwiftUI
import TestKit
import TextEditing
import Titles
import Types

// Typing values and formulas in the panel while other things happen: the box a person is in keeps its text, its place and the keyboard
// while answers land, kinds change and the selection moves; each value typed in is one step; and what is half written is as it was left.
// And what the one writer keeps for a text typed as a formula.

/// A tab beside the Types tab.
private enum OtherTab: DetailTab { static var title: String { "Other" } }

private let otherTab = Contributor(id: "other-tab") { registrar in
    registrar.forShapes(holding: IsAProperty.self) { shapes in
        shapes.details { DetailSection(in: OtherTab.self) { _ in Text("Other") } }
    }
}

@MainActor private func record(_ panel: TypePanelWindow, _ id: ShapeID) throws -> AnyShapeRecord { try require(panel.editor.document[id]) }

@MainActor private func ownNames(_ panel: TypePanelWindow, _ id: ShapeID) throws -> [String] {
    try require(panel.editor.fieldBook).own(of: try record(panel, id)).map(\.field.name)
}

/// Whether a character of a box is underlined as wrong.
@MainActor private func isMarked(_ box: NSTextView, at place: Int = 0) -> Bool {
    box.layoutManager?.temporaryAttribute(.underlineStyle, atCharacterIndex: place, effectiveRange: nil) != nil
}

private let taskID = ShapeID(UUID(uuidString: "0E5B1A08-0000-4000-8000-0000000000F2")!)
private func taskText(_ field: String) -> FieldFixtures.TypeText {
    (taskID, "Task", "A task.", #"{"type": "object", "properties": {"size": {"type": "number"}, \#(field)}}"#)
}

@MainActor let formulaTypingTests = Suite("Typing values and formulas in the panel", [
    test("what is typed in a value of the shape's own stays as it is typed, whatever it is read as on the way; Return shows how it is written") {
        let (panel, id) = try plainPanel(values: ["cost": "about"])
        let box = try require(panel.boxes.first)
        panel.focus(box)
        box.selectAll(nil)
        for (typed, value) in [("1", 1 as JSONValue), ("1,", "1,"), ("1,4", "1,4"), ("1,48", "1,48"), ("1,480", 1480)] {
            panel.window.type(String(typed.last!))
            panel.window.settle()
            expectEqual(panel.boxes.first?.string, typed)
            expectEqual(held(panel, id, "cost").typed, value)
        }
        expect(panel.window.firstResponder === box)
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(panel.boxes.first?.string, "1480")
        expectEqual(panel.editor.undoHistory.undoName, "Change Cost")
        panel.editor.undo()
        expectEqual(held(panel, id, "cost").typed, "about", "all of it one step")
    },
    test("a box of the shape's own is a line tall while its text fits the width it has, and two once it doesn't") {
        let (panel, _) = try plainPanel(values: ["cost": "about"])
        let box = try require(panel.boxes.first), line = panel.height(of: box)
        panel.focus(box)
        panel.put(" mmmmmmm mmmmmmm mmmmmmm mmmmmmm mmmmmmm mmmmmmm", in: box)
        panel.window.spin { panel.height(of: box) > line }
        box.selectAll(nil)
        panel.put("iiiiii iiiiii iiiiii iiiiii iiiiii", in: box)
        panel.window.spin { panel.height(of: box) == line }
        expect(panel.window.firstResponder === box)
    },
    test("typing over an answer keeps the box and the keyboard in it as what it stood over comes beside it, and as another answer lands") {
        let (panel, id) = try sprintPanel()
        let box = panel.boxes[1], height = panel.height(of: box)
        panel.focus(box)
        panel.window.type("5")
        panel.landed()
        panel.window.type("0")
        panel.editor.fieldWriter?.set(6, at: FieldPath(field: "points"), of: id)
        panel.landed()
        expect(panel.boxes[1] === box && panel.window.firstResponder === box, "the same box, with the keyboard")
        expectEqual(box.string, "50")
        expectEqual(panel.height(of: box), height)
        expectEqual(try say(panel, id, "doubled")?.covered, "12")
    },
    test("the answer a value stands over is cut, and then left out, before the value is") {
        let (panel, id) = try sprintPanel(points: 123_456_789)
        let font = try require(panel.boxes.first?.font)
        /// Types words `width` wide over the answer: what the box has beside them, and how wide the answer is said, if it is.
        @MainActor func over(_ width: CGFloat) -> CGFloat? {
            func wide(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
            var typed = "n"
            while wide(typed + "n") <= width { typed += "n" }
            panel.editor.fieldWriter?.set(.string(typed), at: FieldPath(field: "doubled"), of: id)
            panel.landed()
            let box = panel.boxes[1], frame = panel.frame(of: box)
            expectEqual(box.string, typed)
            let held = box.textContainer.map { $0.size.width - $0.lineFragmentPadding * 2 } ?? 0
            expect(held >= wide(typed), "the value is read whole: \(wide(typed)) in \(held)")
            return panel.buttons.map { panel.frame(of: $0) }.first { $0.minX >= frame.maxX && $0.midY < frame.maxY && $0.midY > frame.minY }?.width
        }
        let whole = try require(over(30)), cut = try require(over(90))
        expect(cut < whole, "\(whole), then \(cut)")
        expect(over(112) == nil, "there is no room for it")
    },
    test("an answer lands in the box it fills, as standing text after a quiet =, while another box is typed in") {
        let (panel, _) = try sprintPanel()
        expectEqual((panel.boxes[1] as? EditingTextView)?.standing?.string, "= 8")
        expect((panel.boxes[2] as? EditingTextView)?.standing == nil, "a field no formula fills shows nothing")
        panel.focus(panel.boxes[0])
        panel.boxes[0].selectAll(nil)
        panel.window.type("7")
        panel.landed()
        expectEqual((panel.boxes[1] as? EditingTextView)?.standing?.string, "= 14")
        expectEqual(panel.boxes[0].string, "7")
        expect(panel.window.firstResponder === panel.boxes[0])
    },
    test("a formula pasted whole, = and all, is the formula; so is what an = is put before") {
        let (panel, id) = try sprintPanel()
        panel.focus(panel.boxes[1])
        panel.put("= points * 3", in: panel.boxes[1])
        expectEqual(held(panel, id, "doubled").formula?.formula?.text, "points * 3")
        panel.window.spin { panel.formulaBoxes.first.map { panel.window.firstResponder === $0 } == true }
        expectEqual(panel.formulaBoxes.map(\.string), ["points * 3"])
        expectEqual(panel.boxes[1].string, "")

        panel.focus(panel.boxes[2])
        panel.window.type("points + 1")
        expectEqual(held(panel, id, "label").typed, "points + 1")
        panel.focus(panel.boxes[2], caret: 0)
        panel.put("=", in: panel.boxes[2])
        expectEqual(held(panel, id, "label"), HeldValue(formula: KeptFormula(FormulaText("points + 1"))))
        panel.editor.undo()
        expectEqual(held(panel, id, "label").typed, "points + 1", "what was typed before it is a step of its own")
        panel.editor.undo()
        expectEqual(held(panel, id, "label"), HeldValue())
    },
    test("the = key types in a box of the panel, and begins a formula") {
        let (panel, id) = try sprintPanel()
        let walk = KeyWalk(panel.window, editor: panel.editor, settle: .runLoop)
        panel.focus(panel.boxes[1])
        walk.press(Chord("="))
        panel.window.spin { panel.formulaBoxes.first.map { panel.window.firstResponder === $0 } == true }
        for key in "points+1" { walk.press(Chord(key)) }
        expectEqual(held(panel, id, "doubled").formula?.formula?.text, "points+1")
    },
    test("an = in a value that has a formula goes to the formula, as it is") {
        let (panel, id) = try plainPanel(values: ["cost": 100], formulas: ["total": "cost * 2"])
        let step = panel.editor.undoHistory.undoName
        panel.focus(panel.boxes[1])
        panel.put("=", in: panel.boxes[1])
        panel.window.spin { panel.formulaBoxes.first.map { panel.window.firstResponder === $0 } == true }
        expectEqual(panel.formulaBoxes.map(\.string), ["cost * 2"])
        expectEqual(panel.formulaBoxes.first?.selectedRange(), NSRange(location: 8, length: 0))
        expectEqual(panel.editor.undoHistory.undoName, step, "nothing is written")
        expectEqual(held(panel, id, "total").formula, KeptFormula(FormulaText("cost * 2")))
    },
    test("a formula emptied and left puts back what there was when typing began: the formula, or the value typed there") {
        let (panel, id) = try sprintPanel()
        panel.focus(panel.boxes[1])
        panel.window.type("50")
        panel.boxes[1].setSelectedRange(NSRange(location: 0, length: 0))
        panel.put("=", in: panel.boxes[1])
        panel.window.spin { panel.formulaBoxes.first.map { panel.window.firstResponder === $0 } == true }
        let box = try require(panel.formulaBoxes.first)
        box.selectAll(nil)
        panel.window.type("points")
        expectEqual(held(panel, id, "doubled"), HeldValue(formula: KeptFormula(FormulaText("points"))))
        for _ in 0..<6 { panel.window.pressDelete() }
        panel.focus(panel.boxes[0])
        expectEqual(held(panel, id, "doubled"), HeldValue(typed: 50))
        panel.window.spin { panel.formulaBoxes.isEmpty }

        let (other, note) = try plainPanel(values: ["cost": 1], formulas: ["total": "cost * 2"])
        other.focus(try require(other.formulaBoxes.first))
        for _ in 0..<8 { other.window.pressDelete() }
        expectEqual(held(other, note, "total").formula, KeptFormula(FormulaText("cost * 2")), "with no word of it left as a draft")
        other.focus(other.boxes[0])
        expectEqual(other.formulaBoxes.map(\.string), ["cost * 2"])
    },
    test("what is wrong with a formula is marked once the caret is past it or Return is pressed, never while it is being written") {
        let (panel, _) = try plainPanel(values: ["cost": 1], formulas: ["total": "cost * 2"])
        let box = try require(panel.formulaBoxes.first)
        panel.focus(box)
        box.selectAll(nil)
        panel.window.type("csot")
        panel.window.settle()
        expect(!isMarked(box), "still writing it")
        panel.window.type(" * 2")
        panel.window.settle()
        expect(isMarked(box), "past it")
        box.selectAll(nil)
        panel.window.type("cost * csot")
        panel.window.settle()
        expect(!isMarked(box, at: 7))
        panel.window.pressReturn()
        panel.window.settle()
        expect(isMarked(box, at: 7), "done with it")
        expect(panel.window.firstResponder === box, "and it keeps the keyboard")
    },
    test("a value and its formula are steps of their own, each with its name, and an undo under the keyboard shows in the box") {
        let (panel, id) = try sprintPanel()
        let walk = KeyWalk(panel.window, editor: panel.editor, settle: .runLoop)
        panel.focus(panel.boxes[1])
        panel.window.type("50")
        panel.boxes[1].selectAll(nil)
        panel.put("=points", in: panel.boxes[1])
        panel.window.spin { panel.formulaBoxes.first.map { panel.window.firstResponder === $0 } == true }
        panel.window.type(" * 3")
        panel.landed()
        expectEqual(panel.editor.undoHistory.undoName, "Change Formula")
        panel.editor.undo()
        panel.window.settle()
        expectEqual(held(panel, id, "doubled"), HeldValue(typed: 50))
        expectEqual(panel.editor.undoHistory.undoName, "Change Doubled")
        panel.editor.redo()
        panel.window.spin { panel.formulaBoxes.map(\.string) == ["points * 3"] }
        let box = try require(panel.formulaBoxes.first)
        panel.focus(box)
        walk.press(.delete)
        walk.press(Chord("4"))
        expectEqual(box.string, "points * 4")
        panel.editor.undo()
        panel.window.settle()
        expectEqual(box.string, "points * 3", "the keyboard is still in it")
        expectEqual(held(panel, id, "doubled").formula, KeptFormula(FormulaText("points * 3")))
    },
    test("a value of the shape's own emptied in the middle keeps its place while its box has the keyboard, and typed again is back where it stood") {
        let (panel, id) = try plainPanel()
        let writer = try require(panel.editor.fieldWriter)
        for name in ["zone", "cost", "area"] { writer.addValue(HeldValue(typed: 1), named: name, to: id) }
        panel.window.spin { panel.boxes.count == 3 }
        let box = panel.boxes[1]
        panel.focus(box)
        panel.window.pressDelete()
        panel.window.settle()
        expectEqual(try ownNames(panel, id), ["zone", "area"])
        expect(panel.boxes.count == 3 && panel.boxes[1] === box && panel.window.firstResponder === box, "its row is where it was")
        panel.window.type("2")
        expectEqual(try ownNames(panel, id), ["zone", "cost", "area"])
        panel.window.pressDelete()
        panel.focus(panel.boxes[0])
        panel.window.spin { panel.boxes.count == 2 }
        expectEqual(panel.boxes.map { $0.accessibilityLabel() ?? "" }, ["zone", "area"], "left empty, it is gone")
    },
    test("the one value a note of no type has keeps its section while it is empty under the keyboard; left, the section goes") {
        let (panel, id) = try plainPanel(values: ["cost": 1])
        panel.focus(panel.boxes[0])
        panel.window.pressDelete()
        panel.window.settle()
        expectEqual(panel.boxes.count, 1)
        panel.window.makeFirstResponder(panel.canvas)
        panel.window.spin { panel.boxes.isEmpty }
        expectEqual(held(panel, id, "cost"), HeldValue())
    },
    test("Return in an emptied formula takes it away, and the keyboard is in the value's box, which an own value keeps") {
        let (panel, id) = try plainPanel(values: ["cost": 1], formulas: ["total": "cost * 2"])
        let box = try require(panel.formulaBoxes.first)
        panel.focus(box)
        box.selectAll(nil)
        panel.window.pressDelete()
        panel.window.pressReturn()
        expectEqual(held(panel, id, "total"), HeldValue())
        panel.window.spin { panel.formulaBoxes.isEmpty && panel.boxes.count == 2 && panel.window.firstResponder === panel.boxes[1] }
        panel.window.type("7")
        expectEqual(held(panel, id, "total").typed, 7)
    },
    test("a name a type gains while a value is typed under it goes on being typed, as the type's field") {
        let panel = try TypePanelWindow(scheduler: ManualScheduler(), more: formulaPanelPlugins)
        panel.editor.addFieldTypes([taskText(#""other": {"type": "string"}"#)])
        let id = panel.select(instanceRecord("", of: [taskID]))
        panel.editor.fieldWriter?.addValue(HeldValue(typed: "4"), named: "due", to: id)
        panel.landed()
        let box = try require(panel.boxes.last)
        panel.focus(box)
        panel.window.type("2")
        panel.editor.transact { $0.update(taskID) { $0[TypeSchemaProperty.self] = SchemaText(taskText(#""due": {"type": "number"}"#).schema) } }
        panel.landed()
        expectEqual(panel.boxes.count, 2)
        expect(panel.window.firstResponder === panel.boxes[1], "the keyboard is in it still")
        panel.window.type("0")
        expectEqual(held(panel, id, "due").typed, 420)
        expectEqual(panel.boxes[1].string, "420")
    },
    test("a formula left half written as the selection changes is a draft of the shape it was typed in, and no box of another's") {
        let (panel, id) = try sprintPanel()
        let other = panel.editor.addInstance("Other", of: [sprintID], at: CGPoint(x: 600, y: 400))
        panel.landed()
        panel.focus(panel.boxes[1])
        panel.put("=", in: panel.boxes[1])
        panel.window.spin { !panel.formulaBoxes.isEmpty }
        panel.window.spin { panel.window.firstResponder === panel.formulaBoxes.first }
        panel.window.type("points * (")
        panel.editor.selection = other
        panel.landed()
        expect(panel.formulaBoxes.isEmpty, "the other has none")
        expectEqual(held(panel, other, "doubled"), HeldValue())
        panel.editor.selection = id
        panel.landed()
        expectEqual(panel.formulaBoxes.map(\.string), ["points * ("])
        expectEqual(held(panel, id, "doubled").formula?.draft, "points * (")

        // Begun and nothing written: gone with the selection.
        panel.editor.fieldWriter?.put([id: HeldValue()], as: "doubled")
        panel.landed()
        panel.focus(panel.boxes[1])
        panel.put("=", in: panel.boxes[1])
        panel.window.spin { !panel.formulaBoxes.isEmpty }
        panel.editor.selection = other
        panel.landed()
        panel.editor.selection = id
        panel.landed()
        expect(panel.formulaBoxes.isEmpty)
    },
    test("a formula left half written as another tab is shown, or as the panel goes, stands as its draft, and is there when the tab is back") {
        let (panel, id) = try sprintPanel(more: [otherTab])
        let state = try require(panel.editor.detailPanel), kind = try record(panel, id).kind, types = DetailTabID.of(TypesTab.self)
        panel.focus(panel.boxes[1])
        panel.put("=points * (", in: panel.boxes[1])
        panel.window.spin { panel.window.firstResponder === panel.formulaBoxes.first }
        state.choose(.of(OtherTab.self), for: kind)
        panel.landed()
        expect(panel.boxes.isEmpty && panel.formulaBoxes.isEmpty)
        expectEqual(held(panel, id, "doubled").formula?.draft, "points * (")
        state.choose(types, for: kind)
        panel.landed()
        expectEqual(panel.formulaBoxes.map(\.string), ["points * ("])

        let box = try require(panel.formulaBoxes.first)
        panel.focus(box)
        box.selectAll(nil)
        panel.window.type("points * 7")
        panel.hosting.removeFromSuperview()
        panel.landed()
        expectEqual(held(panel, id, "doubled"), HeldValue(formula: KeptFormula(FormulaText("points * 7"))))
        expectEqual(try say(panel, id, "doubled")?.answer, .value("28"), "and goes on being worked out")
    },
    test("answers land while the panel is scrolled, which stays where it is, with the keyboard in the box typed in") {
        let formulas = Dictionary(uniqueKeysWithValues: (0..<40).map { ("total \($0)", "cost + \($0)") })
        let (panel, id) = try plainPanel(values: ["cost": 1], formulas: formulas)
        let scroll = try require(panel.hosting.descendants(NSScrollView.self).max { $0.frame.height < $1.frame.height })
        let box = try require(panel.boxes.first { $0.string == "1" })
        panel.focus(box)
        scroll.contentView.scroll(to: CGPoint(x: 0, y: 600))
        scroll.reflectScrolledClipView(scroll.contentView)
        panel.window.settle()
        let at = scroll.contentView.bounds.origin.y
        expect(at > 300, "scrolled: \(at)")
        panel.editor.fieldWriter?.set(5, at: FieldPath(field: "cost"), of: id)
        panel.landed()
        expectEqual(scroll.contentView.bounds.origin.y, at)
        expect(panel.window.firstResponder === box)
        expectEqual(box.string, "5")
        expect(panel.boxes.contains { ($0 as? EditingTextView)?.standing?.string == "= 44" })
    },
    test("the shape deleted with its formula half written takes the panel's rows with it, and comes back with the draft") {
        let (panel, id) = try sprintPanel()
        panel.focus(panel.boxes[1])
        panel.put("=points *", in: panel.boxes[1])
        panel.window.spin { panel.window.firstResponder === panel.formulaBoxes.first }
        panel.editor.transact("Delete") { $0.delete([id]) }
        panel.landed()
        expect(panel.boxes.isEmpty && panel.formulaBoxes.isEmpty)
        panel.editor.undo()
        panel.editor.selection = id
        panel.landed()
        expectEqual(panel.formulaBoxes.map(\.string), ["points *"])
    },
    test("several shapes selected show no values, and a formula half written in one of them stands") {
        let (panel, id) = try sprintPanel()
        let other = panel.editor.addInstance("Other", of: [sprintID], at: CGPoint(x: 600, y: 400))
        panel.focus(panel.boxes[1])
        panel.put("=points *", in: panel.boxes[1])
        panel.editor.selectedShapeIDs = [id, other]
        panel.landed()
        expect(panel.boxes.isEmpty && panel.formulaBoxes.isEmpty)
        expectEqual(held(panel, id, "doubled").formula?.draft, "points *")
        expectEqual(held(panel, other, "doubled"), HeldValue())
    },
    test("a type's field that becomes a formula stands under the values typed on its shapes, and is a plain field again without it") {
        let panel = try TypePanelWindow(scheduler: ManualScheduler(), more: formulaPanelPlugins)
        panel.editor.addFieldTypes([taskText(#""cost": {"type": "number"}"#)])
        let id = panel.select(instanceRecord("", of: [taskID]))
        panel.editor.fieldWriter?.set(2, at: FieldPath(field: "size"), of: id)
        panel.editor.fieldWriter?.set(9, at: FieldPath(field: "cost"), of: id)
        panel.landed()
        expect(try say(panel, id, "cost") == nil)
        let definer = try require(panel.editor.fieldDefiner)
        expect(definer.writeFormula("size * 3", ofField: "cost", in: taskID, isDone: true))
        panel.landed()
        expectEqual(try say(panel, id, "cost"), FormulaSay(covered: "6", line: FormulaSay.Line(text: "size * 3", isOwn: false)))
        expectEqual(panel.boxes.map(\.string), ["2", "9"])
        expect(definer.writeFormula("", ofField: "cost", in: taskID, isDone: true))
        panel.landed()
        expect(try say(panel, id, "cost") == nil)
        expectEqual(panel.boxes.map(\.string), ["2", "9"], "what was typed is as it was")
    },
    test("a formula that comes to another shape's group is words to type over in a value of the shape's own, and one that comes to several says so") {
        let (panel, id) = try plainPanel(values: ["cost": 1])
        let other = panel.editor.addInstance("", of: [], at: CGPoint(x: 600, y: 100))
        panel.editor.fieldWriter?.addValue(HeldValue(typed: ["city": "Oslo", "street": "Elm"]), named: "place", to: other)
        panel.editor.fieldWriter?.addValue(HeldValue(formula: KeptFormula(FormulaText("first({memo}.place)"))), named: "where", to: id)
        panel.landed()
        let said = try require(try say(panel, id, "where"))
        expect(said.isWorkedOut, "\(said)")
        expectEqual(panel.boxes.count, 2, "a box like the others, and no form")
        expect(panel.forms.isEmpty)
        expectEqual((panel.boxes[1] as? EditingTextView)?.standing?.string, "= " + (said.answerWords ?? "?"))
        panel.editor.fieldWriter?.addValue(HeldValue(formula: KeptFormula(FormulaText("{memo}.cost"))), named: "costs", to: id)
        panel.editor.fieldWriter?.addValue(HeldValue(typed: 2), named: "cost", to: other)
        panel.landed()
        expectEqual((panel.boxes[2] as? EditingTextView)?.standing?.string, "2 values")
        expectEqual(try say(panel, id, "costs")?.trouble, "2 values where one fits: sum, avg, max, first…")
    },
    test("three types of twenty fields, half of them formulas, have a row each, and forty values of its own one each") {
        let panel = try TypePanelWindow(scheduler: ManualScheduler(), more: formulaPanelPlugins)
        let types = (0..<3).map { type -> FieldFixtures.TypeText in
            let fields = (0..<20).map { $0 % 2 == 0 ? #""t\#(type)f\#($0)": {"type": "number"}"# : #""t\#(type)f\#($0)": {"type": "number", "x-canvas-formula": "t\#(type)f\#($0 - 1) * 2"}"# }
            return (ShapeID(), "Type \(type)", "", #"{"type": "object", "properties": {\#(fields.joined(separator: ", "))}}"#)
        }
        panel.editor.addFieldTypes(types)
        var note = instanceRecord("", of: types.map(\.id))
        note[FieldValuesProperty.self] = FieldValues(Dictionary(uniqueKeysWithValues: (0..<3).flatMap { type in stride(from: 0, to: 20, by: 2).map { ("t\(type)f\($0)", .number(Double($0))) } }))
        _ = panel.select(note)
        panel.landed()
        expectEqual(panel.boxes.count, 60)
        expectEqual((panel.boxes[19] as? EditingTextView)?.standing?.string, "= 36")

        let (plain, id) = try plainPanel(values: Dictionary(uniqueKeysWithValues: (0..<40).map { ("v\($0 + 10)", .number(Double($0))) }))
        expectEqual(plain.boxes.count, 40)
        plain.editor.fieldWriter?.put([id: HeldValue()], as: "v20")
        plain.landed()
        expectEqual(plain.boxes.count, 39)
    },
    test("a shape with no value and no type has no Types tab, and one of a type no formula and no value of its own touches has its fields and the line that adds one") {
        let (plain, id) = try plainPanel()
        expect(try require(plain.editor.detailPanel?.layout(for: try record(plain, id))).sections(in: .of(TypesTab.self)).isEmpty)
        let (panel, _) = try sprintPanel()
        expect(panel.addBox != nil)
        expect(panel.minuses.count <= 1, "no value of it has a minus")
    },
    test("a locked shape says its answers and formulas, takes nothing, and has no line that adds a value") {
        let (panel, id) = try plainPanel(values: ["cost": 1], formulas: ["total": "cost * 2"], freezing: true)
        panel.editor.freeze([id])
        panel.window.spin { panel.addBox == nil }
        expect((panel.boxes + panel.formulaBoxes).allSatisfy { !$0.isEditable })
        expectEqual((panel.boxes[1] as? EditingTextView)?.standing?.string, "= 2")
        expectEqual(panel.formulaBoxes.map(\.string), ["cost * 2"])
    },
    test("Tab goes through a value, its formula and the line that adds one in reading order and back the same way, each named") {
        let (panel, _) = try plainPanel(values: ["cost": 100], formulas: ["total": "cost * 2"])
        let walk = KeyWalk(panel.window, editor: panel.editor, readers: [.canvas(panel.canvas, selection: { [] })], settle: .runLoop)
        panel.focus(panel.boxes[0])
        let cycle = walk.expectCycle(inOrder: ["window/cost", "window/total, 200, worked out", "window/total, formula", "window/add value"], wraps: .closed)
        walk.expectShows(cycle.stops.filter { $0.role != nil })
    },
    test("Escape goes from a formula back to the canvas with what was typed kept") {
        let (panel, id) = try plainPanel(values: ["cost": 100], formulas: ["total": "cost * 2"])
        panel.focus(try require(panel.formulaBoxes.first))
        panel.window.type("2")
        panel.window.pressEscape()
        expect(panel.window.firstResponder === panel.canvas)
        expectEqual(held(panel, id, "total").formula?.formula?.text, "cost * 22")
    },
])

// MARK: Names

@MainActor let valueNameTests = Suite("The names of a shape's own values in the panel", [
    test("a value's name is pressed and typed over: Return gives it the name as one step, with the value, its formula and its place") {
        let (panel, id) = try plainPanel(values: ["cost": 100, "zone": 3], formulas: ["total": "cost * 2"])
        try panel.pressName(0)
        let box = try require(panel.nameBox)
        expectEqual(box.string, "cost")
        panel.window.spin { panel.window.firstResponder === box }
        box.selectAll(nil)
        panel.window.type("price")
        panel.window.pressReturn()
        panel.landed()
        expectEqual(try ownNames(panel, id), ["price", "total", "zone"])
        expectEqual(panel.editor.undoHistory.undoName, "Rename Value")
        expectEqual(held(panel, id, "total").formula?.formula?.text, "price * 2", "what reads it goes on reading it")
        expect(panel.nameBox == nil)
        expect(panel.window.firstResponder === panel.boxes[0], "the keyboard goes on to the value")
    },
    test("a name that can't be had is refused and stays to be changed; Escape leaves the value the name it had") {
        let (panel, id) = try plainPanel(values: ["cost": 100, "zone": 3])
        let before = panel.editor.document
        try panel.pressName(0)
        let box = try require(panel.nameBox)
        panel.window.spin { panel.window.firstResponder === box }
        box.selectAll(nil)
        panel.window.type("zone")
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(panel.nameBox?.string, "zone")
        expectEqual(try ownNames(panel, id), ["cost", "zone"])
        panel.window.pressEscape()
        panel.window.settle()
        expect(panel.nameBox == nil)
        expect(panel.window.firstResponder !== panel.canvas, "Escape let go of the name, and not of the panel")
        expectEqual(panel.editor.document, before)
    },
    test("a value with no name yet is given one: a number becomes a value, a formula a formula, as one step") {
        let (panel, id) = try plainPanel(values: ["cost": 100])
        let box = try require(panel.addBox)
        panel.focus(box)
        panel.put("= cost * 2", in: box)
        panel.window.pressReturn()
        expectEqual(held(panel, id, "").formula, KeptFormula(draft: "= cost * 2"), "kept as a formula: a text with no = before it is words")
        panel.window.settle()
        panel.window.type("1480")
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(held(panel, id, "").formula, KeptFormula(draft: "= cost * 2"), "there is one with no name already, which is not written over")
        expectEqual(box.string, "1480")
        try panel.pressName(1)
        let name = try require(panel.nameBox)
        panel.window.spin { panel.window.firstResponder === name }
        panel.window.type("total")
        panel.window.pressReturn()
        panel.landed()
        expectEqual(held(panel, id, "total"), HeldValue(formula: KeptFormula(FormulaText("cost * 2"))))
        expectEqual(held(panel, id, ""), HeldValue())
        expectEqual(panel.editor.undoHistory.undoName, "Add Total")
        expectEqual(try say(panel, id, "total")?.answer, .value("200"))
        panel.editor.undo()
        expectEqual(held(panel, id, "").formula, KeptFormula(draft: "= cost * 2"))

        let writer = try require(panel.editor.fieldWriter)
        writer.put([id: HeldValue(formula: KeptFormula(draft: "Nov 3, 2026"))], as: "")
        expectEqual(writer.nameValue("due", of: id), "due")
        expectEqual(held(panel, id, "due").typed, "2026-11-03")
        expect(writer.nameValue("again", of: id) == nil, "there is none without a name now")
    },
])

extension TypePanelWindow {
    /// The box a value's name is typed in.
    var nameBox: NSTextView? {
        hosting.descendants(NSTextView.self).first { $0.accessibilityLabel()?.hasPrefix("Rename ") == true || $0.accessibilityLabel() == FieldWords.nameIt }
    }

    /// The names of the shape's own values, top to bottom, each a button that lets it be typed over: what is pressed at the left of the boxes.
    private var nameButtons: [NSButton] {
        let left = boxes.map { frame(of: $0).minX }.min() ?? .infinity
        return hosting.descendants(NSButton.self).filter { $0 is NSPopUpButton == false && frame(of: $0).maxX <= left }.sorted { frame(of: $0).minY < frame(of: $1).minY }
    }

    /// Presses the name of the value in a row of its own, counted from the top.
    func pressName(_ row: Int) throws {
        window.settle()
        try require(nameButtons.dropFirst(row).first, "no name in row \(row)").performClick(nil)
        window.settle()
    }
}

// MARK: What is kept

@MainActor let formulaEntryTests = Suite("A formula as it is typed", [
    test("the line that adds a value is read by its =, its : and the space before a number, an amount or a day") {
        let (panel, id) = try plainPanel(values: ["area": 1])
        let box = try require(panel.addBox)
        for line in ["due Nov 3, 2026", "total paid $1,480", "owner: 12 Main St", "half = area / 2"] {
            panel.focus(box)
            panel.put(line, in: box)
            panel.window.pressReturn()
            panel.window.settle()
            expectEqual(box.string, "", line)
        }
        expectEqual(held(panel, id, "due").typed, "2026-11-03")
        expectEqual(held(panel, id, "totalPaid").typed, 1480)
        expectEqual(held(panel, id, "owner").typed, "12 Main St")
        expectEqual(held(panel, id, "half").formula?.formula?.text, "area / 2")
        panel.put("!!! 4", in: box)
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(box.string, "!!! 4", "a name with no letter or digit is refused")
    },
    test("the words of the formula that is kept write nothing, and a title it names goes on meaning the shape it meant") {
        let (panel, id) = try plainPanel(values: ["cost": 1])
        let one = panel.editor.addInstance("", of: [], title: "Rate", at: CGPoint(x: 600, y: 100))
        panel.editor.fieldWriter?.addValue(HeldValue(typed: 3), named: "amount", to: one)
        panel.landed()
        let writer = try require(panel.editor.fieldWriter)
        writer.writeOwnFormula(#"{"Rate"}.amount * cost"#, ofValue: "costTotal", on: id, isDone: true)
        panel.landed()
        let kept = try require(held(panel, id, "costTotal").formula)
        expectEqual(try say(panel, id, "costTotal")?.answer, .value("3"))
        // Another of the same title: the words alone would say either.
        let two = panel.editor.addInstance("", of: [], title: "Rate", at: CGPoint(x: 600, y: 400))
        panel.editor.fieldWriter?.addValue(HeldValue(typed: 5), named: "amount", to: two)
        panel.landed()
        panel.editor.undoHistory.seal()
        let step = panel.editor.undoHistory.undoName
        let words = try require(try say(panel, id, "costTotal")?.line?.text)
        writer.writeOwnFormula(words, ofValue: "costTotal", on: id, isDone: true)
        expectEqual(held(panel, id, "costTotal").formula, kept)
        expectEqual(panel.editor.undoHistory.undoName, step)
        writer.writeOwnFormula(words + " + 1", ofValue: "costTotal", on: id, isDone: true)
        panel.landed()
        expectEqual(try say(panel, id, "costTotal")?.answer, .value("4"), "the Rate it was")
    },
    test("a type's field given its first formula takes the kind it comes to, in the one step; one of another kind keeps it") {
        let editor = try fieldEditor(scheduler: ManualScheduler(), more: formulaPanelPlugins)
        editor.addFieldTypes([taskText(#""cost": {"type": "string"}, "day": {"type": "string", "format": "date"}"#)])
        let definer = try require(editor.fieldDefiner)
        definer.writeFormula("size * 3", ofField: "cost", in: taskID, isDone: false)
        expectEqual(definer.fields(of: taskID).map(\.kind), [.number, .number, .date])
        expectEqual(editor.undoHistory.undoName, "Change Formula")
        editor.undo()
        expectEqual(definer.fields(of: taskID).map(\.kind), [.number, .text, .date])
        expect(definer.formula(ofField: "cost", in: taskID) == KeptFormula())
        definer.writeFormula("size * 3", ofField: "day", in: taskID, isDone: true)
        expectEqual(definer.fields(of: taskID).map(\.kind), [.number, .text, .date])
    },
])
