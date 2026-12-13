@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Queries
import TestKit
import Titles
import Topology
import Types

// The values a shape has of its own, which no type of it names: their order, what each is read as, writing and renaming them and their
// formulas, who goes by which name, how their numbers are written, and what a line of them says.

/// An editor whose notes hold values and formulas of their own.
@MainActor private func ownEditor(more: [any CanvasPlugin] = []) throws -> CanvasEditor {
    try bondEditor(more: [QueriesPlugin(), TitleQueriesPlugin(), TypeQueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin()] + more)
}

extension CanvasEditor {
    /// Lets what formulas have to work out land.
    fileprivate func settle() {
        guard let scheduler = scheduler as? ManualScheduler else { return }
        scheduler.advance(by: .zero)
        guard formulas?.isBusy == true else { return }
        spinRunLoop(until: {
            scheduler.advance(by: .milliseconds(200))
            return self.formulas?.isBusy != true
        }, timeout: 5)
    }

    fileprivate func note(_ title: String, _ values: [String: JSONValue] = [:], of types: [ShapeID] = [], formulas: [String: String] = [:]) -> ShapeID {
        var record = slipRecord("", of: types)
        record[TitleProperty.self] = title
        record[FieldValuesProperty.self] = values.isEmpty ? nil : FieldValues(values)
        record[FormulasProperty.self] = formulas.isEmpty ? nil : ShapeFormulas(formulas.mapValues { KeptFormula(FormulaText($0)) })
        transact { $0.insert(record) }
        return record.id
    }

    fileprivate func record(_ id: ShapeID) throws -> AnyShapeRecord { try require(shape(inFile: id)) }

    /// The names of a shape's own values, in their order.
    fileprivate func ownNames(of id: ShapeID) throws -> [String] { try require(fieldBook).own(of: record(id)).map(\.field.name) }

    fileprivate func values(_ id: ShapeID) throws -> [String: JSONValue] { try record(id)[FieldValuesProperty.self]?.values ?? [:] }

    fileprivate func formula(_ id: ShapeID, _ key: String) throws -> FormulaText? { try record(id)[FormulasProperty.self]?[key]?.formula }

    /// What a line of a shape's values says: `cost 1480`, `= total 24`, what a type's formula would say after a bar.
    fileprivate func line(_ id: ShapeID) throws -> [String] {
        SaidValue.inALine(try require(fieldBook).said(of: record(id))).map { value in
            let words: String = switch value.words {
            case .typed(let text): text
            case .box(let on): on ? "yes" : "no"
            case .worked(let worked): "= " + (worked.spoken ?? "…")
            case .draft(let text): "= \(text) (draft)"
            case .nothing: "–"
            }
            return "\(value.name) \(words)" + (value.covered.map { " | \($0)" } ?? "")
        }
    }
}

@MainActor let ownValueTests = Suite("Values of a shape's own", [
    // MARK: Order

    test("they stand in the order they were given; one taken away leaves it, and one renamed keeps its place") {
        let editor = try ownEditor(), venue = editor.note("Venue"), writer = try require(editor.fieldWriter)
        expectEqual(writer.addValue(HeldValue(typed: 1480), named: "cost", to: venue), "cost")
        expectEqual(editor.undoHistory.undoName, "Add Cost")
        expect(try editor.record(venue)[FieldOrderProperty.self] == nil, "one value alone stands in no order")
        expectEqual(writer.addValue(HeldValue(typed: "Dana"), named: "Booked by", to: venue), "bookedBy")
        expectEqual(writer.addValue(HeldValue(typed: true), named: "area", to: venue), "area")
        expectEqual(try editor.ownNames(of: venue), ["cost", "bookedBy", "area"])
        expectEqual(writer.renameValue("cost", to: "unit price", of: venue), "unitPrice")
        expectEqual(editor.undoHistory.undoName, "Rename Value")
        expectEqual(try editor.ownNames(of: venue), ["unitPrice", "bookedBy", "area"])
        expect(writer.put([venue: HeldValue()], as: "bookedBy"))
        expectEqual(try editor.ownNames(of: venue), ["unitPrice", "area"])
        expectEqual(try editor.record(venue)[FieldOrderProperty.self], ["unitPrice", "area"])
        for _ in 0..<5 { editor.undo() }
        expect(try editor.record(venue)[FieldValuesProperty.self] == nil && editor.record(venue)[FieldOrderProperty.self] == nil)
    },
    test("ones no order has, an agent's, come after the others by name, and a value with no name yet comes last") {
        let editor = try ownEditor(), venue = editor.note("Venue", ["zone": 1, "area": 2, "cost": 3])
        expectEqual(try editor.ownNames(of: venue), ["area", "cost", "zone"])
        let writer = try require(editor.fieldWriter)
        writer.addValue(HeldValue(typed: 4), named: "beds", to: venue)
        expectEqual(try editor.ownNames(of: venue), ["area", "cost", "zone", "beds"], "what was shown stays where it was")
        writer.put([venue: HeldValue(formula: KeptFormula(draft: "180"))], as: "")
        expectEqual(try editor.ownNames(of: venue), ["area", "cost", "zone", "beds", ""])
        writer.put([venue: HeldValue(typed: 180, formula: KeptFormula(FormulaText("1 + 1"), draft: "180"))], as: "")
        expectEqual(try editor.record(venue)[FormulasProperty.self]?[""], KeptFormula(draft: "180"), "nothing but a draft is kept under no name")
        expectEqual(try editor.values(venue).keys.contains(""), false)
    },
    test("a name a type gives is no value of the shape's own while it does, and is back where it was once the type is taken away") {
        let editor = try ownEditor(), venue = editor.note("Venue"), writer = try require(editor.fieldWriter)
        for (name, value) in [("zone", 1.0), ("cost", 2), ("area", 3)] { writer.addValue(HeldValue(typed: .number(value)), named: name, to: venue) }
        let purchase = editor.addSlipType(#"{"properties": {"cost": {"type": "number", "title": "Price"}}}"#, title: "Purchase")
        editor.addTypeLink(purchase, to: venue)
        expectEqual(try editor.ownNames(of: venue), ["zone", "area"])
        let all = try require(editor.fieldBook).all(of: editor.record(venue))
        expectEqual(all.map(\.field.name), ["cost", "zone", "area"])
        expectEqual(all.map(\.isOwn), [false, true, true])
        expectEqual(all.map { FieldName.words(of: $0.field) }, ["Price", "zone", "area"])
        writer.addValue(HeldValue(typed: 4), named: "beds", to: venue)
        editor.removeTypeLink(purchase, from: venue)
        expectEqual(try editor.ownNames(of: venue), ["zone", "cost", "area", "beds"])
        expectEqual(try require(editor.fieldBook).own(of: editor.record(purchase)).count, 0, "a type's own note has none")
    },
    test("values typed under a type's fields stay when the type is taken away, after the shape's own, in the order their rows had") {
        let editor = try ownEditor(), writer = try require(editor.fieldWriter)
        let order = editor.addSlipType(#"{"properties": {"total": {"type": "number"}, "paid": {"type": "boolean"}, "city": {"type": "string"}}}"#, title: "Order")
        let one = editor.note("One", ["city": "Leeds", "total": 32], of: [order]), two = editor.note("Two", ["city": "York", "paid": true, "total": 1], of: [order])
        writer.addValue(HeldValue(typed: 1), named: "zone", to: two)
        editor.removeTypeLink(order, from: [one, two])
        expectEqual(try editor.ownNames(of: one), ["total", "city"])
        expectEqual(try editor.ownNames(of: two), ["zone", "total", "paid", "city"])
        editor.undo()
        expectEqual(try editor.ownNames(of: two), ["zone"])
    },
    test("each is read as what it is: a number, a day, yes or no, words, a list, and a formula's as what it comes to") {
        let editor = try ownEditor()
        let id = editor.note("Venue", ["a": 12, "b": "2026-12-12", "c": true, "d": "Dana", "e": ["x", "y"], "f": ["deep": 1]], formulas: ["g": "a + 1", "h": "a > 3", "i": "{"])
        editor.settle()
        let book = try require(editor.fieldBook)
        expectEqual(try book.own(of: editor.record(id)).map { book.kind(of: $0) },
                    [.plain(.number(integer: false)), .plain(.date), .plain(.yesNo), .plain(.text), .list(of: .text), .other, .plain(.number(integer: false)), .plain(.yesNo), .plain(.text)])
    },

    // MARK: Writing

    test("a formula of one shape's takes the place of what is typed, kept as what it names, in one step; taken away, what is typed stays") {
        let editor = try ownEditor(), writer = try require(editor.fieldWriter)
        let budget = editor.note("Budget", ["limit": 4000, "total spend": 1]), venue = editor.note("Venue", ["cost": 1480])
        expect(writer.setFormula(FormulaText(#"{"Budget"}.limit / 2"#, order: .labelsFirst), of: venue, "cost"))
        expectEqual(editor.undoHistory.undoName, "Change Formula")
        expectEqual(try editor.formula(venue, "cost"), FormulaText(#"{"Budget"}.limit / 2"#, names: ["Budget": budget]))
        expectEqual(try editor.values(venue), [:])
        editor.settle()
        expectEqual(editor.formulas?.answer(of: venue, "cost")?.value, .number(2000))
        editor.undo()
        expectEqual(try editor.values(venue), ["cost": 1480], "one step")
        expect(try editor.formula(venue, "cost") == nil)
        editor.redo()
        writer.put([venue: HeldValue(typed: 9, formula: try require(editor.record(venue)[FormulasProperty.self]?["cost"]))], as: "cost")
        expect(writer.setFormula(nil, of: venue, "cost"))
        expectEqual(try editor.values(venue), ["cost": 9])
        expect(try editor.record(venue)[FormulasProperty.self] == nil)
    },
    test("a formula of its own, written by anybody, ends its step bound to the shapes it names, and follows them") {
        let editor = try ownEditor(), budget = editor.note("Budget", ["limit": 4000])
        let venue = editor.note("Venue", formulas: ["cost": #"{"Budget"}.limit"#, "later": #"{"Plan"}.cost"#])
        expectEqual(try editor.formula(venue, "cost")?.names, ["Budget": budget])
        expectEqual(try editor.formula(venue, "later")?.names, [:], "there is no such shape yet")
        editor.settle()
        editor.transact("Rename") { $0.update(budget) { $0[TitleProperty.self] = "Our budget" } }
        editor.settle()
        expectEqual(editor.formulas?.answer(of: venue, "cost")?.value, .number(4000))
        let plan = editor.note("Plan", ["cost": 7])
        expectEqual(try editor.formula(venue, "later")?.names, ["Plan": plan], "the step that titles one gives the formula what it was wrong for want of")
    },
    test("what a type's formula comes to is under what one shape says of its own, and is back once that is taken away") {
        let editor = try ownEditor(), writer = try require(editor.fieldWriter)
        let order = editor.addSlipType(#"{"properties": {"total": {"type": "number"}, "half": {"type": "number", "x-canvas-formula": "total / 2"}}}"#, title: "Order")
        let one = editor.note("One", ["total": 32], of: [order]), two = editor.note("Two", ["total": 64], of: [order])
        editor.settle()
        expectEqual(try editor.line(one), ["half = 16", "total 32"])
        writer.put([one: HeldValue(typed: 20), two: HeldValue(formula: KeptFormula(FormulaText("total / 4")))], as: "half")
        editor.settle()
        expectEqual(try editor.line(one), ["half 20 | 16", "total 32"])
        expectEqual(try editor.line(two), ["half = 16 | 32", "total 64"])
        expectEqual(try editor.line(order), [], "a type's own note has no values")
        expect(writer.useFormula(ofTypeFor: "half", on: [one, two]))
        expectEqual(editor.undoHistory.undoName, "Use Formula")
        editor.settle()
        expectEqual(try [editor.line(one)[0], editor.line(two)[0]], ["half = 16", "half = 32"])
        editor.undo()
        editor.settle()
        expectEqual(try editor.line(one)[0], "half 20 | 16")
    },
    test("a locked shape is asked and shaken, and changes nothing") {
        let log = RefusalLog(), editor = try ownEditor(more: [FreezingPlugin(log: log)])
        let venue = editor.note("Venue", ["cost": 1480]), writer = try require(editor.fieldWriter)
        editor.freeze([venue])
        let before = editor.document
        expect(!writer.put([venue: HeldValue(typed: 1)], as: "cost"))
        expect(writer.addValue(HeldValue(typed: 1), named: "beds", to: venue) == nil)
        expect(writer.renameValue("cost", to: "price", of: venue) == nil)
        expectEqual(editor.document, before)
        expectEqual(log.refusals.filter { $0.contains(venue) }.count, 3)
    },

    // MARK: Names

    test("a name it has already, however it is written, and a word of formulas are refused in the app's words") {
        let editor = try ownEditor(), order = editor.addSlipType(#"{"properties": {"unitPrice": {"type": "number", "title": "Price each"}}}"#, title: "Order")
        let id = editor.note("One", ["cost": 1, "average": 2, "unpaid": 3], of: [order]), book = try require(editor.fieldBook), record = try editor.record(id)
        expectEqual(book.problem(withName: "cost", on: record), "It has a cost already.")
        expectEqual(book.problem(withName: "average", on: record), "It has an average already.")
        expectEqual(book.problem(withName: "unpaid", on: record), "It has an unpaid already.")
        expectEqual(book.problem(withName: "Cost ", on: record), "It has a Cost already.")
        expectEqual(book.problem(withName: "Unit price", on: record), "It has a Unit price already.", "by its key")
        expectEqual(book.problem(withName: "price each", on: record), "It has a price each already.", "by its label")
        expectEqual(book.problem(withName: "today", on: record), "“today” is a word formulas use.")
        expect(book.problem(withName: "cost", on: record, besides: "cost") == nil, "its own name is free to it")
        expect(book.problem(withName: "owner", on: record) == nil)
        let writer = try require(editor.fieldWriter)
        expect(writer.addValue(HeldValue(typed: 1), named: "cost", to: id) == nil)
        expect(writer.renameValue("cost", to: "unit price", of: id) == nil)
        expect(writer.renameValue("unitPrice", to: "price", of: id) == nil, "a type's is changed at the type")
        expectEqual(writer.addValue(HeldValue(typed: 1), named: "owner's age", to: id), "ownersAge")
    },
    test("renamed on one shape, every formula that reads it off that shape follows; what reads it off a list goes on reading the others'") {
        let editor = try ownEditor(), writer = try require(editor.fieldWriter)
        let venue = editor.note("Venue", ["cost": 3]), band = editor.note("Band", ["cost": 4])
        let total = editor.note("Total", formulas: ["sum": "sum(incoming.cost)", "half": #"{"Venue"}.cost / 2"#])
        editor.transact { $0.update(venue) { $0[FormulasProperty.self] = ShapeFormulas(["tip": KeptFormula(FormulaText("cost / 10"))]) } }
        editor.addBond(venue, total)
        editor.addBond(band, total)
        editor.settle()
        expectEqual(writer.renameValue("cost", to: "price", of: venue), "price")
        editor.settle()
        expectEqual(try editor.formula(venue, "tip")?.text, "price / 10")
        expectEqual(try editor.formula(total, "half")?.text, #"{"Venue"}.price / 2"#)
        expectEqual(try editor.formula(total, "sum")?.text, "sum(incoming.cost)")
        expectEqual(editor.formulas?.answer(of: total, "sum")?.value, .number(4))
        expectEqual(writer.renameValue("cost", to: "price", onAll: [venue, band]), "price")
        editor.settle()
        expectEqual(try editor.values(band), ["price": 4])
        expectEqual(try editor.formula(total, "sum")?.text, "sum(incoming.price)")
        expectEqual(editor.formulas?.answer(of: total, "sum")?.value, .number(7))
        editor.undo()
        expectEqual(try editor.formula(total, "sum")?.text, "sum(incoming.cost)")
        expectEqual(try editor.values(band), ["cost": 4])
    },
    test("renamed on all, a type's formula that reads it follows too, and one that reads a type's value called so is left") {
        let editor = try ownEditor(), writer = try require(editor.fieldWriter)
        let trip = editor.addSlipType(#"{"properties": {"spent": {"type": "number", "x-canvas-formula": "sum(incoming.cost)"}}}"#, title: "Trip")
        let lisbon = editor.note("Lisbon", of: [trip]), flight = editor.note("Flight", ["cost": 180])
        editor.addBond(flight, lisbon)
        writer.renameValue("cost", to: "fare", onAll: [flight])
        expectEqual(editor.fieldDefiner?.formula(ofField: "spent", in: trip).formula?.text, "sum(incoming.fare)")
        let order = editor.addSlipType(#"{"properties": {"fare": {"type": "number"}}}"#, title: "Order")
        writer.renameValue("fare", to: "cost", onAll: [flight])
        expectEqual(editor.fieldDefiner?.formula(ofField: "spent", in: trip).formula?.text, "sum(incoming.fare)", "an Order has one, which it may be reading")
        expect(editor.types?.isType(order) == true)
    },
    test("the likely name is what the shapes that point at it use, else the one last given, else the one most of the board go by, and never one it has") {
        let editor = try ownEditor(), writer = try require(editor.fieldWriter), names = try require(editor.ownNames)
        let venue = editor.note("Venue", ["cost": 3]), band = editor.note("Band", ["cost": 4, "hours": 5]), food = editor.note("Food", ["guests": 80]), total = editor.note("Total")
        expectEqual(names.shapes(with: "cost"), [venue, band])
        expectEqual(names.likely(for: total), "guests", "the last one given")
        editor.addBond(venue, total)
        editor.addBond(band, total)
        expectEqual(names.likely(for: total), "cost")
        expectEqual(names.likely(for: venue), "guests")
        writer.addValue(HeldValue(typed: 1), named: "guests", to: venue)
        expectEqual(names.likely(for: venue), "hours", "it has both the others")
        editor.transact { $0.delete([food, band]) }
        expectEqual(names.shapes(with: "hours"), [])
        expectEqual(names.shapes(with: "guests"), [venue])
        editor.undo()
        expectEqual(names.shapes(with: "hours"), [band])
        let purchase = editor.addSlipType(#"{"properties": {"cost": {"type": "number"}}}"#, title: "Purchase")
        editor.addTypeLink(purchase, to: band)
        expectEqual(names.shapes(with: "cost"), [venue], "a type gives it now")
    },

    // MARK: Numbers, and a line of them

    test("the numbers of one name are written alike on every shape that has it of its own, and a type's field of that name is another's") {
        let editor = try ownEditor(), writer = try require(editor.fieldWriter)
        let app = editor.note("App", ["lines": 8146]), types = editor.note("Types", ["lines": 512])
        let file = editor.addSlipType(#"{"properties": {"lines": {"type": "number"}}}"#, title: "File"), one = editor.note("One", ["lines": 4096], of: [file])
        expectEqual(try [app, types, one].map { try editor.line($0) }, [["lines 8146"], ["lines 512"], ["lines 4096"]])
        writer.put([types: HeldValue(typed: 28649)], as: "lines")
        expectEqual(try [app, types, one].map { try editor.line($0) }, [["lines 8,146"], ["lines 28,649"], ["lines 4096"]])
        writer.put([types: HeldValue(typed: 2)], as: "lines")
        expectEqual(try editor.line(app), ["lines 8146"])
    },
    test("a line says what is worked out first, then what is typed, and leaves out what has nothing in it; what trouble it has is said") {
        let editor = try ownEditor()
        let id = editor.note("Sprint 12", ["capacity": 22, "note": "", "late": false, "done": true], formulas: ["points": "capacity + 2", "wrong": "flights + 1"])
        let writer = try require(editor.fieldWriter)
        writer.put([id: HeldValue(formula: KeptFormula(draft: "sum("))], as: "open")
        editor.settle()
        expectEqual(try editor.line(id).map { $0.hasPrefix("wrong = Nothing is called “flights”") ? "wrong = …" : $0 },
                    ["points = 24", "wrong = …", "open = sum( (draft)", "capacity 22", "done yes"], "the value put there last is after the others")
    },
])
