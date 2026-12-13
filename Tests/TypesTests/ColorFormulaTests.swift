import Adornments
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Colors
import CoreGraphics
import Formulas
import Foundation
import Palette
import Queries
import Selection
import TestKit
import Titles
import Types
import Validation

// A color that is a formula, on a type and on one shape: how a type says it (`"$color": {"const": "blue", "x-canvas-formula": …}`), what
// the engine's answer is to the book of colors, which of a shape's colors wins, and what a file's colors do to an answer.

private let taskSchema = """
{"type": "object", "properties": {"due": {"type": "string", "format": "date"}, "done": {"type": "boolean"},
  "$color": {"const": "blue", "x-canvas-formula": "if(due < today and not done, 'red')"}}}
"""

/// Tasks of a type that turns the late ones red and gives the others the blue the type says, and a plain slip, on the day of the tests.
@MainActor private struct Sprint {
    let editor: CanvasEditor
    let scheduler = ManualScheduler()
    let task: ShapeID
    let late: ShapeID, early: ShapeID, done: ShapeID

    init(schema: String = taskSchema) throws {
        var plugins = typePlugins()
        plugins += [ColorsPlugin(), ColorValidationPlugin(), RowSlipsPlugin(), Contributor(id: "slip-colors") { $0.colorable(RowSlip.self) }, QueriesPlugin(), TitleQueriesPlugin(),
                    TypeQueriesPlugin(), FormulasPlugin(today: { FormulaDay(iso: "2026-12-12") ?? FormulaDay(number: 0) }), ColorFormulasPlugin(), TypeFormulasPlugin(), TypeFormulaElsewherePlugin(),
                    TypeColorsPlugin()]
        editor = CanvasEditor(registry: try Registry(plugins: plugins), scheduler: scheduler)
        editor.viewportDidResize(to: CGSize(width: 1200, height: 900))
        task = editor.addSlipType(schema, title: "Task", at: CGPoint(x: 40, y: 40))
        late = editor.addSlip("late", of: [task], at: CGPoint(x: 40, y: 400))
        early = editor.addSlip("early", of: [task], at: CGPoint(x: 400, y: 400))
        done = editor.addSlip("done", of: [task], at: CGPoint(x: 800, y: 400))
        hold(["due": "2026-12-09", "done": false], on: late)
        hold(["due": "2026-12-18", "done": false], on: early)
        hold(["due": "2026-12-08", "done": true], on: done)
        settle()
    }

    func hold(_ values: JSONObject, on id: ShapeID) { editor.transact { $0.update(id) { $0[FieldValuesProperty.self] = FieldValues(values) } } }

    func settle() {
        scheduler.advance(by: .zero)
        guard editor.formulas?.isBusy == true else { return }
        _ = spinRunLoop(until: {
            scheduler.advance(by: .milliseconds(200))
            return editor.formulas?.isBusy != true
        }, timeout: 5)
    }

    /// The color the shape is drawn in.
    func color(_ id: ShapeID) throws -> ShapeColor? {
        try require(editor.colors).color(of: try require(editor.shape(inFile: id)))
    }

    func schema(_ id: ShapeID) throws -> String { try require(editor.shape(inFile: id)?[TypeSchemaProperty.self]?.text) }

    /// The color a shape's dot says, and whose formula it is.
    func given(_ id: ShapeID) throws -> (color: ShapeColor, source: FormulaSource)? {
        try require(editor.colors).colorByFormula(of: try require(editor.shape(inFile: id)))
    }

    func answer(_ id: ShapeID) -> FormulaAnswer? { editor.formulas?.answer(of: id, "$color") }
}

@MainActor let colorFormulaTests = Suite("A color that is a formula", [
    test("a type's formula colors the shapes it gives a color, and the others are the color the type says") {
        let sprint = try Sprint()
        expectEqual(try sprint.color(sprint.late), .named("red"))
        expectEqual(try sprint.color(sprint.early), .named("blue"), "a formula that comes to nothing gives way to the type's color")
        expectEqual(try sprint.color(sprint.done), .named("blue"))
        expectEqual(try require(sprint.editor.document[sprint.late]).ownColor, nil, "nothing was written to the shape")
        expectEqual(sprint.answer(sprint.late)?.value, .text("red"))
    },
    test("the chip of the type whose formula gives the color has a dot of it, which stands somewhere, and a shape that holds a color of its own has none") {
        let sprint = try Sprint()
        let cell = FormulaCell(sprint.late, "$color")
        let frames = sprint.editor.adornmentFrames(of: sprint.late)
        let chip = try require(frames.first { $0.adornment == .of(TypeChips.self) }, "a chip")
        expect(chip.parts.contains { $0.id.base.base as? FormulaCell == cell }, "the chip says the color")
        expect(sprint.editor.formulaPlace(of: cell) != nil, "its place")
        expect(sprint.editor.formulaPlace(of: FormulaCell(sprint.early, "$color")) == nil, "a formula that comes to nothing gives no dot")
        // It is a part of its shape for the keys, spoken with its color.
        let part = try require(sprint.editor.shapeParts(of: sprint.late).first { $0.id == AnyHashable(cell) }, "a part")
        expectEqual(part.title, "red by its formula")
        sprint.editor.setColor(.named("green"), of: [sprint.late])
        sprint.settle()
        expect(sprint.editor.formulaPlace(of: cell) == nil, "a color of its own stands over the formula")
        expect(sprint.editor.shapeParts(of: sprint.late).first { $0.id == AnyHashable(cell) } == nil, "and so has no part")
    },
    test("the shape's own color, then its own formula, then its type's formula, then its type's color") {
        let sprint = try Sprint()
        // Its own color comes first.
        sprint.editor.setColor(.named("green"), of: [sprint.late])
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("green"))
        sprint.editor.setColor(nil, of: [sprint.late])
        // Its own formula comes before its type's.
        let written = try require(sprint.editor.fieldWriter).setFormula(FormulaText("'orange'"), of: sprint.early, "$color")
        expect(written, "the shape's own formula is written")
        sprint.settle()
        expectEqual(try sprint.color(sprint.early), .named("orange"))
        expectEqual(try sprint.color(sprint.late), .named("red"))
        // One that comes to nothing gives way to its type's.
        _ = sprint.editor.fieldWriter?.setFormula(FormulaText("if(done, 'orange')"), of: sprint.late, "$color")
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("red"), "its own formula is blank, the type's is red")
        _ = sprint.editor.fieldWriter?.setFormula(FormulaText("if(done, 'orange')"), of: sprint.early, "$color")
        sprint.settle()
        expectEqual(try sprint.color(sprint.early), .named("blue"), "both blank: the type's color")
    },
    test("an answer that moves recolors its shape, and undo brings the color back") {
        let sprint = try Sprint()
        sprint.hold(["due": "2026-12-09", "done": true], on: sprint.late)
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("blue"))
        sprint.editor.undo()
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("red"))
    },
    test("an answer that is no color of the file is a problem with the likeliest name as its hint, and the shape is the next color") {
        let sprint = try Sprint(schema: taskSchema.replacingOccurrences(of: "'red'", with: "'rd'"))
        let problem = try require(sprint.answer(sprint.late)?.problem)
        expectEqual(problem.message, "“rd” is no color here.")
        expectEqual(problem.hint, "red")
        expectEqual(try sprint.color(sprint.late), .named("blue"))
        // A hex value is a color.
        let hex = try Sprint(schema: taskSchema.replacingOccurrences(of: "'red'", with: "'#4465E9'"))
        expectEqual(try hex.color(hex.late), .value(RGB(hex: 0x4465E9)))
    },
    test("an answer of empty or blank text is no color, as a blank is: no problem, no warning, and the next color shows") {
        let sprint = try Sprint(schema: taskSchema.replacingOccurrences(of: "'red')", with: "'red', '')"))
        @MainActor func said(_ id: ShapeID) -> [String] { sprint.editor.issues(id).map(\.message).filter { $0.hasPrefix("Color") || $0.contains("no color") } }
        expectEqual(try sprint.color(sprint.late), .named("red"))
        expectEqual(try sprint.color(sprint.early), .named("blue"))
        expect(sprint.answer(sprint.early)?.problem == nil, "\(String(describing: sprint.answer(sprint.early)?.problem))")
        expectEqual(said(sprint.early), [])
        expectEqual(said(sprint.task), [])
        let blank = try Sprint(schema: taskSchema.replacingOccurrences(of: "'red')", with: "'red', '  ')"))
        expect(blank.answer(blank.early)?.problem == nil)
        expectEqual(try blank.color(blank.early), .named("blue"))
    },
    test("a color of the file that is renamed or removed is said where it is named, and nothing is rewritten") {
        let sprint = try Sprint(schema: taskSchema.replacingOccurrences(of: "'red'", with: "'Brand'"))
        expectEqual(sprint.answer(sprint.late)?.problem?.message, "“Brand” is no color here.")
        _ = sprint.editor.defineColor(named: "Brand", value: RGB(hex: 0x12AB34))
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("Brand"))
        expectEqual(sprint.answer(sprint.late)?.value, .text("Brand"))
        let schema = try require(sprint.editor.document[sprint.task]?[TypeSchemaProperty.self]?.text)
        _ = sprint.editor.renameColor("Brand", to: "House")
        sprint.settle()
        expectEqual(sprint.answer(sprint.late)?.problem?.message, "“Brand” is no color here.")
        expectEqual(try sprint.color(sprint.late), .named("blue"))
        expectEqual(sprint.editor.document[sprint.task]?[TypeSchemaProperty.self]?.text, schema, "the type's text is as it was")
    },
    test("a formula alone is a type's `$color` and no color; the type's color taken away leaves the formula") {
        let formulaOnly = #"{"properties": {"$color": {"x-canvas-formula": "'red'"}}}"#
        expectEqual(TypeColorDirective.reading(of: formulaOnly), TypeColorDirective.Reading.none)
        expectEqual(TypeColorDirective.reading(of: #"{"properties": {"$color": {}}}"#), TypeColorDirective.Reading.none)
        expectEqual(TypeColorDirective.text(taskSchema, saying: nil), taskSchema.replacingOccurrences(of: #""const": "blue", "#, with: ""))
        expectEqual(TypeColorDirective.text(formulaOnly, saying: .blue), #"{"properties": {"$color": {"x-canvas-formula": "'red'", "const": "blue"}}}"#)
        let sprint = try Sprint()
        sprint.editor.setColor(nil, of: [sprint.task])
        sprint.settle()
        let text = try require(sprint.editor.document[sprint.task]?[TypeSchemaProperty.self]?.text)
        expect(text.contains("x-canvas-formula"), text)
        expect(!text.contains("\"const\""), text)
        expectEqual(try sprint.color(sprint.late), .named("red"))
        expectEqual(try sprint.color(sprint.early), TypeColors.name(of: sprint.task), "with no color of its own: the one its id says")
        sprint.editor.setColor(.named("teal"), of: [sprint.task])
        sprint.settle()
        expect(try require(sprint.editor.document[sprint.task]?[TypeSchemaProperty.self]?.text).contains("x-canvas-formula"), "the color goes in beside the formula")
        expectEqual(try sprint.color(sprint.late), .named("red"))
        expectEqual(try sprint.color(sprint.early), .named("teal"))
    },
    test("the type's definer writes and reads the formula of its color, and takes it away; a type built on another takes each of the two by itself") {
        let sprint = try Sprint(schema: #"{"properties": {"due": {"type": "string", "format": "date"}, "done": {"type": "boolean"}, "$color": {"const": "blue"}}}"#)
        expectEqual(try sprint.color(sprint.late), .named("blue"))
        let definer = try require(sprint.editor.fieldDefiner)
        expect(definer.setFormula(KeptFormula(FormulaText("if(due < today and not done, 'red')")), ofField: "$color", in: sprint.task))
        sprint.settle()
        expectEqual(definer.formula(ofField: "$color", in: sprint.task).formula?.text, "if(due < today and not done, 'red')")
        expectEqual(try sprint.color(sprint.late), .named("red"))
        // A type built on it, with a color of its own, takes the formula.
        let sub = sprint.editor.addSlipType(#"{"properties": {"$color": {"const": "green"}}}"#, title: "Chore", at: CGPoint(x: 40, y: 800))
        sprint.editor.addTypeLink(sprint.task, to: sub)
        let chore = sprint.editor.addSlip("chore", of: [sub], at: CGPoint(x: 400, y: 800))
        sprint.hold(["due": "2026-12-09", "done": false], on: chore)
        sprint.settle()
        expectEqual(try sprint.color(chore), .named("red"), "the formula of the type it is built on")
        sprint.hold(["due": "2026-12-19", "done": false], on: chore)
        sprint.settle()
        expectEqual(try sprint.color(chore), .named("green"), "its own type's color, where the formula gives none")
        // Taken away.
        expect(definer.setFormula(KeptFormula(), ofField: "$color", in: sprint.task))
        sprint.settle()
        expectEqual(sprint.editor.document[sprint.task]?[TypeSchemaProperty.self]?.text.contains("x-canvas-formula"), false)
        expectEqual(try sprint.color(sprint.late), .named("blue"))
    },
    test("a shape that holds a color the file lacks is drawn in what a formula gives it, as it is with no color, and its dot says so") {
        let sprint = try Sprint()
        sprint.editor.setColor(.named("Brand"), of: [sprint.late, sprint.early])
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("red"), "the next of its colors: its type's formula")
        expectEqual(try sprint.given(sprint.late)?.color, .named("red"))
        expect(sprint.editor.formulaPlace(of: FormulaCell(sprint.late, "$color")) != nil, "a dot")
        expectEqual(try sprint.color(sprint.early), .named("blue"), "whose formula comes to nothing")
        // What the formula comes to moves under the color it holds.
        sprint.hold(["due": "2026-12-09", "done": true], on: sprint.late)
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("blue"))
        sprint.editor.undo()
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("red"))
        expect(sprint.editor.formulaPlace(of: FormulaCell(sprint.late, "$color")) != nil)
        _ = sprint.editor.defineColor(named: "Brand", value: RGB(hex: 0x12AB34))
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("Brand"), "the file has it now")
        expect(try sprint.given(sprint.late) == nil, "no formula gives the color it is drawn in")
        expect(sprint.editor.formulaPlace(of: FormulaCell(sprint.late, "$color")) == nil, "nor a dot")
        _ = sprint.editor.renameColor("Brand", to: "House")
        sprint.editor.setColor(.named("Brand"), of: [sprint.late])
        sprint.settle()
        expect(sprint.editor.formulaPlace(of: FormulaCell(sprint.late, "$color")) != nil)
        sprint.editor.undo()
        sprint.editor.undo()
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("Brand"))
        expect(sprint.editor.formulaPlace(of: FormulaCell(sprint.late, "$color")) == nil)
        sprint.editor.setColor(nil, of: [sprint.late])
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("red"))
    },
    test("the dot goes as the file gains the color its shape holds, where its type says no color, and comes as the file loses it") {
        let sprint = try Sprint(schema: taskSchema.replacingOccurrences(of: #""const": "blue", "#, with: ""))
        let cell = FormulaCell(sprint.late, "$color")
        sprint.editor.setColor(.named("Brand"), of: [sprint.late])
        sprint.settle()
        expect(sprint.editor.formulaPlace(of: cell) != nil)
        _ = sprint.editor.defineColor(named: "Brand", value: RGB(hex: 0x12AB34))
        sprint.settle()
        expect(sprint.editor.formulaPlace(of: cell) == nil)
        sprint.editor.undo()
        sprint.settle()
        expect(sprint.editor.formulaPlace(of: cell) != nil)
    },
    test("a shape that is deleted and brought back is the color its formula gives it") {
        let sprint = try Sprint()
        sprint.editor.deleteShapes([sprint.late])
        sprint.settle()
        sprint.editor.undo()
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("red"))
        expectEqual(try sprint.given(sprint.late)?.color, .named("red"))
    },
    test("a type whose formula names a color the file hasn't says so on its own note, when the color goes and comes too, and a type built on it says nothing") {
        let sprint = try Sprint(schema: taskSchema.replacingOccurrences(of: "'red')", with: "'Brand', if(done, 'nope', 'RED'))"))
        @MainActor func said(_ id: ShapeID) -> [String] { sprint.editor.issues(id).map(\.message).filter { $0.hasPrefix("Color") } }
        expectEqual(said(sprint.task), ["Color “Brand” isn’t in this file.", "Color “nope” isn’t in this file."])
        _ = sprint.editor.defineColor(named: "Brand", value: RGB(hex: 0x12AB34))
        sprint.settle()
        expectEqual(said(sprint.task), ["Color “nope” isn’t in this file."])
        let sub = sprint.editor.addSlipType("{}", title: "Chore", at: CGPoint(x: 40, y: 800))
        sprint.editor.addTypeLink(sprint.task, to: sub)
        _ = sprint.editor.renameColor("Brand", to: "House")
        sprint.settle()
        expectEqual(said(sprint.task), ["Color “Brand” isn’t in this file.", "Color “nope” isn’t in this file."])
        expectEqual(said(sub), [])
        // Words that are no color of the formula's are none of its business.
        expectEqual(try require(sprint.editor.colors).lackingColors(in: "if(status = 'late', 'red', first('teal', 'Brand'))"), ["Brand"])
    },
    test("a color cleared takes away a `$color` that says nothing else, whatever it is, and each of two") {
        func cleared(_ member: String) -> String? { TypeColorDirective.text(#"{"properties": {"a": {}, \#(member)}}"#, saying: nil) }
        expectEqual(cleared(#""$color": {"const": "blue"}"#), #"{"properties": {"a": {}}}"#)
        expectEqual(cleared(#""$color": "blue""#), #"{"properties": {"a": {}}}"#)
        expectEqual(cleared(#""$color": {}"#), #"{"properties": {"a": {}}}"#)
        expectEqual(cleared(#""$color": {"const": "red"}, "$color": {"const": "blue", "x-canvas-formula": "'red'"}"#),
                    #"{"properties": {"a": {}, "$color": {"x-canvas-formula": "'red'"}}}"#)
    },
    test("a shape made a type takes its color's formula along to the type, beside the color it holds, and Remove Type brings it back; undo takes each back") {
        let sprint = try Sprint()
        let plain = sprint.editor.addSlip("plain", at: CGPoint(x: 40, y: 1_200))
        sprint.hold(["cost": 40], on: plain)
        expect(try require(sprint.editor.fieldWriter).setFormula(FormulaText("if(cost > 30, 'red')"), of: plain, "$color"))
        sprint.settle()
        expectEqual(try sprint.color(plain), .named("red"))
        let before = try require(sprint.editor.shape(inFile: plain))
        sprint.editor.makeType(plain)
        sprint.settle()
        let text = try sprint.schema(plain)
        expect(text.contains(#""$color""#) && text.contains("if(cost > 30, 'red')"), text)
        expectEqual(try require(sprint.editor.colors).color(of: try require(sprint.editor.shape(inFile: plain))), TypeColors.name(of: plain), "a type is the color it says, and works nothing out for itself")
        let of = sprint.editor.addSlip("one", of: [plain], at: CGPoint(x: 400, y: 1_200))
        sprint.hold(["cost": 31], on: of)
        sprint.settle()
        expectEqual(try sprint.color(of), .named("red"), "it colors the shapes of the type")
        sprint.editor.undo()
        sprint.editor.undo()
        sprint.editor.removeType(plain)
        sprint.settle()
        expectEqual(sprint.editor.shape(inFile: plain)?[FormulasProperty.self]?["$color"]?.formula?.text, "if(cost > 30, 'red')")
        expectEqual(sprint.editor.shape(inFile: plain)?[TypeSchemaProperty.self], nil)
        sprint.editor.undo()
        expectEqual(try sprint.schema(plain), text)
        sprint.editor.undo()
        sprint.settle()
        let after = try require(sprint.editor.shape(inFile: plain))
        expectEqual(after[FormulasProperty.self], before[FormulasProperty.self])
        expectEqual(after[TypeSchemaProperty.self], nil)
    },
    test("a formula takes the place of a color set by hand, and a color set by hand stands over a formula, which waits there; one step each, called what they are") {
        let sprint = try Sprint(), editor = sprint.editor, writer = try require(editor.fieldWriter)
        editor.setColor(.named("green"), of: [sprint.early])
        expect(writer.setFormula(FormulaText("'orange'"), of: sprint.early, "$color"))
        sprint.settle()
        expectEqual(editor.shape(inFile: sprint.early)?.ownColor, nil)
        expectEqual(editor.undoHistory.undoName, "Change Formula")
        expectEqual(try sprint.color(sprint.early), .named("orange"))
        editor.undo()
        sprint.settle()
        expectEqual(editor.shape(inFile: sprint.early)?.ownColor, .named("green"), "the one step took the color and gave the formula")
        editor.redo()
        sprint.settle()
        expectEqual(try sprint.color(sprint.early), .named("orange"))
        editor.setColor(.named("teal"), of: [sprint.early])
        sprint.settle()
        expectEqual(try sprint.color(sprint.early), .named("teal"))
        expectEqual(writer.held("$color", of: sprint.early).formula?.formula?.text, "'orange'", "it waits under the color")
        expectEqual(writer.held("$color", of: sprint.early).typed, .string("teal"))
        editor.setColor(nil, of: [sprint.early])
        sprint.settle()
        expectEqual(try sprint.color(sprint.early), .named("orange"))
    },
    test("a formula for the color that reads the color it fills is a loop, on one shape and through two, and the shapes are the next of their colors") {
        let sprint = try Sprint(), writer = try require(sprint.editor.fieldWriter)
        expect(writer.setFormula(FormulaText("if(color = 'red', 'blue', 'red')"), of: sprint.done, "$color"))
        sprint.settle()
        expect(sprint.answer(sprint.done)?.problem != nil, "a loop is said")
        expectEqual(try sprint.color(sprint.done), .named("blue"), "its type's")
        expectEqual(try sprint.given(sprint.done)?.color, nil)
    },
    test("a formula reads the color its shape is drawn in, as a query does: the canonical name, whatever case the formula writes") {
        let sprint = try Sprint(schema: taskSchema.replacingOccurrences(of: "'red'", with: "'Red'"))
        sprint.hold(["due": "2026-12-09", "done": false], on: sprint.late)
        expect(try require(sprint.editor.fieldWriter).setFormula(FormulaText("color"), of: sprint.late, "tone"))
        sprint.settle()
        expectEqual(try sprint.color(sprint.late), .named("red"))
        expectEqual(sprint.editor.formulas?.answer(of: sprint.late, "tone")?.value, .text("red"))
        expect(try require(sprint.editor.fieldWriter).setFormula(FormulaText("if(color = 'red', 'yes', 'no')"), of: sprint.late, "tone"))
        sprint.settle()
        expectEqual(sprint.editor.formulas?.answer(of: sprint.late, "tone")?.value, .text("yes"))
    },
])
