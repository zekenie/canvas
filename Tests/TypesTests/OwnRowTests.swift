import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import LanguageModels
import Mentions
import Queries
import TestKit
import Titles
import Types
import Validation

// The rows of a note that holds values no type of it names: a note of no type shows its own values as a typed note's rows read, a
// formula of its own shows its answer, what is typed over a type's formula has that formula's answer struck out beside it, and the type
// says how many; the line that adds a value stands where the next row would; a note made a type has its values as fields, and values
// again when it is not one.

@MainActor private func ownRowPlugins() -> [any CanvasPlugin] {
    [QueriesPlugin(), TitleQueriesPlugin(), ValidationQueriesPlugin(), TypeQueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin(), TypeFormulaRowsPlugin()]
}

extension CanvasEditor {
    fileprivate func settleRows() {
        for _ in 0..<50 where formulas?.isBusy == true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
    }

    /// Gives a shape these values of its own, in this order, and formulas.
    fileprivate func give(_ id: ShapeID, _ values: [(String, JSONValue)] = [], formulas: [(String, String)] = [], drafts: [(String, String)] = []) throws {
        let writer = try require(fieldWriter)
        for (name, value) in values { expect(writer.addValue(HeldValue(typed: value), named: name, to: id) != nil, "\(name)") }
        for (name, text) in formulas {
            let formula = try require(self.formulas).bound(FormulaText(text, order: .labelsFirst), for: try require(self.formulas?.key(of: try require(shape(inFile: id)))))
            expect(writer.addValue(HeldValue(formula: KeptFormula(formula)), named: name, to: id) != nil, "\(name)")
        }
        for (name, text) in drafts {
            if name.isEmpty { writer.put([id: HeldValue(formula: KeptFormula(draft: text))], as: "") } else { writer.addValue(HeldValue(formula: KeptFormula(draft: text)), named: name, to: id) }
        }
        settleRows()
    }
}

@MainActor private func rows(_ editor: CanvasEditor, _ id: ShapeID) throws -> [ShownRow] { try require(editor.rowBook).rows(of: id) }

@MainActor let ownRowTests = Suite("Rows of a shape's own values", [
    test("a note of no type shows the values it has in rows, in their order, and a note with none has none") {
        let editor = try bondEditor(more: ownRowPlugins()), book = try require(editor.rowBook)
        let note = editor.addSlip("Total")
        expect(book.rows(of: note).isEmpty)
        expect(book.extent(of: try require(editor.document[note])) == nil, "a plain note has no rows")
        try editor.give(note, [("cost", 1480), ("owner", "Dana"), ("paid", true)])
        let shown = try rows(editor, note)
        expectEqual(shown.map(\.name), ["cost", "owner", "paid"])
        expectEqual(shown.map(\.content), [.text("1480"), .text("Dana"), .box(true)])
        let extent = try require(book.extent(of: try require(editor.document[note])))
        expectEqual(extent.height, TypesStyle.rowsLead + 3 * TypesStyle.rowHeight, "the words' lead and a row each")
    },
    test("a long name keeps to its share beside a value of the shape's own, which runs longer than its kind's word") {
        let editor = try bondEditor(more: ownRowPlugins()), note = editor.addSlip("Shipment", width: 260)
        try editor.give(note, [("estimated delivery date at the door", "2027-12-31"), ("owner", "Maria Lopez")])
        for row in try rows(editor, note) {
            expect(row.nameRect.width <= TypesStyle.nameShare * row.rect.width + 0.01, "\(row.name): \(row.nameRect.width) of \(row.rect.width)")
            expectClose(row.valueRect.width, (1 - TypesStyle.nameShare) * row.rect.width - TypesStyle.nameGap, within: 0.1)
        }
    },
    test("notes whose own values have the same names and kinds share the rows made for them, and a board of names of their own keeps a bounded few") {
        let editor = try bondEditor(more: ownRowPlugins()), book = try require(editor.rowBook)
        var notes: [ShapeID] = []
        for i in 0..<60 {
            let note = editor.addSlip("", at: CGPoint(x: 40, y: 40 + 60 * Double(i)))
            try editor.give(note, [("cost", .number(Double(i)))])
            notes.append(note)
        }
        let before = book.templatesMade
        for note in notes { _ = try rows(editor, note) }
        expectEqual(book.templatesMade - before, 1, "one template for sixty notes")
        for i in 0..<(612) {
            let note = editor.addSlip("", at: CGPoint(x: 600, y: 40))
            try editor.give(note, [("name\(i)", 1)])
            _ = try rows(editor, note)
        }
        expect(book.templatesKept <= 513, "\(book.templatesKept) templates")
    },
    test("a note of a type has the rows its type gives it and then its own, before its relation rows, and an own value past nine folds as typed ones do") {
        let editor = try bondEditor(more: ownRowPlugins())
        let type = editor.addSlipType(#"{"type": "object", "properties": {"name": {"type": "string"}, "region": {"type": "string"}}}"#, title: "Customer")
        let note = editor.addSlip("", of: [type])
        expect(try require(editor.fieldWriter).put([note: HeldValue(typed: "Acme")], as: "name"))
        try editor.give(note, [("nickname", "A"), ("notes", "x")])
        expectEqual(try rows(editor, note).map(\.name), ["name", "region", "nickname", "notes"])
        let many = editor.addSlip("", at: CGPoint(x: 600, y: 40))
        try editor.give(many, (1...11).map { ("v\($0)", .number(Double($0))) })
        let shown = try rows(editor, many)
        expectEqual(shown.count, 9, "eight rows and the fold")
        expectEqual(shown.last?.name, "+3 more")
    },
    test("a formula of a note's own shows its answer after a quiet =, on a note of no type and on a field its type has no formula for; a draft says what is left, and a value with no name says so") {
        let editor = try bondEditor(more: ownRowPlugins())
        let note = editor.addSlip("")
        try editor.give(note, [("nights", 3)], formulas: [("hours", "nights * 24")], drafts: [("later", "nights +"), ("", "180")])
        let shown = try rows(editor, note)
        expectEqual(shown.map(\.name), ["nights", "hours", "later", "name"])
        expectEqual(shown[0].content, .text("3"))
        expectEqual(shown[1].content, .worked(.value("72")))
        guard case .draft(let text, let equals, let wrong) = shown[2].content else { throw RequireFailed() }
        expectEqual(text, "nights +")
        expect(equals && wrong != nil, "a formula that does not read is marked")
        expectEqual(shown[3].content, .draft("180", equals: false, wrong: nil))
        expectEqual(shown[3].name, "name")
        // On a field the type gives, a formula of the note's own fills it where its type has none.
        let type = editor.addSlipType(#"{"type": "object", "properties": {"total": {"type": "number"}}}"#, title: "Sum", at: CGPoint(x: 400, y: 40))
        let typed = editor.addSlip("", of: [type], at: CGPoint(x: 400, y: 400))
        let formula = try require(editor.formulas).bound(FormulaText("6 * 7", order: .labelsFirst), for: try require(editor.formulas?.key(of: try require(editor.shape(inFile: typed)))))
        expect(try require(editor.fieldWriter).setFormula(formula, of: typed, "total"))
        editor.settleRows()
        expectEqual(try rows(editor, typed).first?.content, .worked(.value("42")))
    },
    test("a value typed over a type's formula shows what the formula comes to, struck out; the type says how many are typed over and its row takes the room") {
        let editor = try bondEditor(more: ownRowPlugins())
        let customer = editor.addSlipType(#"{"type": "object", "properties": {"averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}}}"#, title: "Customer", width: 340)
        let order = editor.addSlipType(#"{"type": "object", "properties": {"total": {"type": "number"}}}"#, title: "Order", at: CGPoint(x: 400, y: 40))
        let placed = editor.addRelationshipType("Placed by", at: CGPoint(x: 800, y: 40))
        editor.addBond(order, placed, name: "placed by")
        editor.addBond(placed, customer, name: "orders")
        let acme = editor.addSlip("", of: [customer], at: CGPoint(x: 40, y: 400)), globex = editor.addSlip("", of: [customer], at: CGPoint(x: 40, y: 700))
        for (total, who) in [(32.0, acme), (65, acme), (120, globex), (80, globex)] {
            let note = editor.addSlip("", of: [order], at: CGPoint(x: 400, y: 400 + 60 * total))
            editor.transact { $0.update(note) { $0[FieldValuesProperty.self] = FieldValues(["total": .number(total)]) } }
            editor.addBond(note, who, of: [placed])
        }
        editor.settleRows()
        let book = try require(editor.rowBook)
        expectEqual(book.rows(of: acme).first?.covered, nil)
        let before = try require(book.extent(of: try require(editor.document[customer])))
        expectEqual(before.formulas.first?.typedOver, 0)
        try require(editor.fieldWriter).put([acme: HeldValue(typed: 65)], as: "averageOrder")
        editor.settleRows()
        var row = try require(book.rows(of: acme).first)
        expectEqual(row.content, .text("65"))
        expectEqual(row.covered, "48.5")
        expectEqual(try require(book.extent(of: try require(editor.document[customer]))).formulas.first?.typedOver, 1)
        try require(editor.fieldWriter).put([globex: HeldValue(typed: 90)], as: "averageOrder")
        editor.settleRows()
        row = try require(book.rows(of: globex).first)
        expectEqual(row.covered, "100")
        expectEqual(try require(book.extent(of: try require(editor.document[customer]))).formulas.first?.typedOver, 2)
        // The room it takes: the extent and what is drawn at any width.
        let block = try require(book.rowsRect(of: customer))
        expectEqual(block.height, try require(book.extent(of: try require(editor.document[customer]))).height(at: block.width))
        // What stands over is struck out where it was.
        try require(editor.fieldWriter).useFormula(ofTypeFor: "averageOrder", on: [acme])
        editor.settleRows()
        expectEqual(try require(book.rows(of: acme).first).content, .worked(.value("48.5")))
        expectEqual(try require(book.extent(of: try require(editor.document[customer]))).formulas.first?.typedOver, 1)
    },
    test("every value, name, struck-out answer and count stands somewhere, and the next value where the next row would; none stands on a skeleton") {
        let editor = try bondEditor(more: ownRowPlugins())
        let note = editor.addSlip("Total", at: CGPoint(x: 40, y: 40), width: 260)
        let bare = try require(editor.formulaPlaces(of: try require(editor.document[note])).first)
        expectEqual(bare.content, .new)
        expectEqual(bare.slot, "")
        try editor.give(note, [("cost", 1480)], formulas: [("tax", "cost / 10")])
        let places = editor.formulaPlaces(of: try require(editor.document[note]))
        expectEqual(places.map { "\($0.slot) \($0.content)" }, ["cost value", "cost name", "tax value", "tax name", " new"])
        let rows = try require(editor.rowBook).rows(of: note)
        for (row, key) in zip(rows, ["cost", "tax"]) {
            let value = try require(places.first { $0.slot == key && $0.content == .value })
            expect(abs(value.rect.midY - row.rect.midY) < 0.5)
            expectEqual(value.rect.height, 19)
        }
        let block = try require(editor.rowBook?.rowsRect(of: note))
        let new = try require(places.first { $0.content == .new })
        // A slip is no taller than its rows: the line has no room under them, and stands 16 high by its foot, the words clear of the edge.
        expectEqual(new.rect, CGRect(x: block.minX - 4, y: block.maxY - 17.5, width: block.width + 8, height: 16), "round its words, as every place is")
        expect(new.rule == nil)
    },
    test("a note made a type has its own values as fields, in order and of the kind each is, its formulas in the schema; Remove Type turns them back; each is one step") {
        let editor = try bondEditor(more: ownRowPlugins())
        let note = editor.addSlip("")
        try editor.give(note, [("nights", 3), ("who", "Dana"), ("when", "2026-03-03"), ("done", true)], formulas: [("hours", "nights * 24")], drafts: [("later", "nights +")])
        editor.makeType(note)
        expectEqual(editor.undoHistory.undoName, "Make Type")
        let book = try require(editor.fieldBook)
        let fields = book.fields(types: [note]).fields
        expectEqual(fields.map(\.field.name), ["nights", "who", "when", "done", "hours", "later"])
        expectEqual(fields.map { book.kind(of: $0).typeLabel(memberCount: 0) }, ["Number", "Text", "Date", "Yes or no", "Number", "Text"])
        expectEqual(fields[4].field.formula?.text, "nights * 24")
        expectEqual(fields[5].field.draft, "nights +")
        expect(try require(editor.shape(inFile: note))[FieldValuesProperty.self]?["nights"] == 3, "the record keeps what it held")
        editor.removeType(note)
        expectEqual(editor.undoHistory.undoName, "Remove Type")
        let record = try require(editor.shape(inFile: note))
        expectEqual(book.own(of: record).map(\.field.name), ["nights", "who", "when", "done", "hours", "later"])
        expectEqual(record[FormulasProperty.self]?["hours"]?.formula?.text, "nights * 24")
        expectEqual(record[FormulasProperty.self]?["later"]?.draft, "nights +")
        editor.undo()
        expect(try require(editor.shape(inFile: note))[TypeSchemaProperty.self] != nil, "undone whole")
        editor.undo()
        expect(try require(editor.shape(inFile: note))[TypeSchemaProperty.self] == nil)
        expectEqual(book.own(of: try require(editor.shape(inFile: note))).count, 6)
    },
    test("a note with no title and no words is called by its values with their names") {
        let editor = try bondEditor(more: ownRowPlugins())
        let note = editor.addSlip("")
        try editor.give(note, [("cost", 1480), ("isPaid", true), ("leavesOn", "2026-11-03")])
        let record = try require(editor.shape(inFile: note))
        expectEqual(FieldValues.name(of: try require(record.typed(as: RowSlip.self))), "cost 1480 · is paid · leaves on \(FieldText.shown("2026-11-03", as: .date))",
                    "each as its row says it")
    },
    test("a formula of a note's own over its type's shows its answer with the type's struck out after it, clear of the value") {
        let editor = try bondEditor(more: ownRowPlugins())
        let type = editor.addSlipType(#"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "21 * 2"}}}"#, title: "Sum")
        let note = editor.addSlip("", of: [type], at: CGPoint(x: 400, y: 400))
        editor.settleRows()
        expect(try require(editor.fieldWriter).setFormula(FormulaText("5 * 13", order: .labelsFirst), of: note, "total"))
        editor.settleRows()
        let row = try require(try rows(editor, note).first)
        expectEqual(row.content, .worked(.value("65")))
        expectEqual(row.covered, "42")
        let places = editor.formulaPlaces(of: try require(editor.document[note])), value = try require(places.first { $0.content == .value }).rect
        expectEqual(try require(places.first { $0.content == .covered }).rect.minX - value.maxX, 8, "eight between the boxes of the two")
        expectEqual(try require(editor.rowBook?.extent(of: try require(editor.document[type]))).formulas.first?.typedOver, 1)
        // A draft works nothing out: the type's answer shows, and nothing is struck out.
        try require(editor.fieldWriter).put([note: HeldValue(formula: KeptFormula(draft: "5 *"))], as: "total")
        editor.settleRows()
        expectEqual(try rows(editor, note).first?.content, .worked(.value("42")))
        expectEqual(try rows(editor, note).first?.covered, nil)
    },
    test("a struck-out answer gives way to the value at any width: whole, cut, then gone, the value never cut for it") {
        let editor = try bondEditor(more: ownRowPlugins())
        let type = editor.addSlipType(#"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "123456789"}}}"#, title: "Sum")
        let note = editor.addSlip("", of: [type], at: CGPoint(x: 400, y: 400))
        try require(editor.fieldWriter).put([note: HeldValue(typed: 98765)], as: "total")
        editor.settleRows()
        var widths: [CGFloat] = [], value: CGFloat?
        for width in stride(from: 400.0, through: 90, by: -10) {
            editor.transact { $0.update(note, as: RowSlip.self) { $0.props.frame.size.width = width } }
            let row = try require(try rows(editor, note).first), places = editor.formulaPlaces(of: try require(editor.document[note]))
            let shown = try require(places.first { $0.content == .value }).rect
            if row.valueRect.width >= 60 { expectEqual(shown.width, value ?? shown.width, "\(width)"); value = shown.width }
            guard let covered = places.first(where: { $0.content == .covered })?.rect else { widths.append(0); continue }
            expect(covered.maxX - 4 <= row.valueRect.maxX + 0.01, "\(width): inside the column")
            expectEqual(covered.minX - shown.maxX, 8, "\(width)")
            widths.append(covered.width)
        }
        expectEqual(widths, widths.sorted(by: >), "never wider on a narrower note")
        expect(Set(widths).count > 3 && widths.last == 0 && widths.first == widths[1], "\(widths)")
    },
    test("a struck-out answer that is lit is drawn in its box") {
        let editor = try bondEditor(more: ownRowPlugins())
        let type = editor.addSlipType(#"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "21 * 2"}}}"#, title: "Sum")
        let note = editor.addSlip("", of: [type], at: CGPoint(x: 40, y: 400))
        try require(editor.fieldWriter).put([note: HeldValue(typed: 7)], as: "total")
        editor.settleRows()
        let size = CGSize(width: 800, height: 600), before = renderBitmap(editor, size: size)
        let box = try require(editor.formulaPlaces(of: try require(editor.document[note])).first { $0.content == .covered }).rect
        try require(editor.formulaLight).marks = [FormulaCell(note, "total", .covered): FormulaMark(.read)]
        let lit = renderBitmap(editor, size: size)
        let corner = (x: Int(box.minX) + 2, y: Int(box.midY))
        expect(before.colorAt(x: corner.x, y: corner.y) != lit.colorAt(x: corner.x, y: corner.y), "filled round the words")
    },
    test("how many are typed over is right after an undo and a redo, a copy, a delete and the type gone and back, as asked of the whole file again") {
        let editor = try bondEditor(more: ownRowPlugins())
        let type = editor.addSlipType(#"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "21 * 2"}}}"#, title: "Sum", width: 420)
        let notes = (0..<4).map { editor.addSlip("", of: [type], at: CGPoint(x: 40, y: 300 + 100 * Double($0))) }
        editor.settleRows()
        @MainActor func said() -> Int? { editor.document[type].flatMap { editor.rowBook?.extent(of: $0) }?.formulas.first?.typedOver }
        @MainActor func check(_ count: Int, _ what: String) {
            editor.settleRows()
            expectEqual(said(), count, what)
            expectEqual(editor.formulas?.shapes(over: type, "total").count, count, what)
        }
        check(0, "none yet")
        let writer = try require(editor.fieldWriter)
        writer.put([notes[0]: HeldValue(typed: 7)], as: "total")
        check(1, "typed")
        writer.put([notes[1]: HeldValue(formula: KeptFormula(FormulaText("1 + 1", order: .labelsFirst)))], as: "total")
        check(2, "a formula of its own")
        editor.undo()
        check(1, "undone")
        editor.redo()
        check(2, "redone")
        var copy = try require(editor.document[notes[0]]).typed(as: RowSlip.self).map { ShapeRecord(id: ShapeID(), $0.props) }
        copy?[IsAProperty.self] = [TypeLink(type)]
        copy?[FieldValuesProperty.self] = FieldValues(["total": 9])
        let made = AnyShapeRecord(try require(copy))
        editor.transact { $0.insert(made) }
        check(3, "a copy")
        editor.transact { $0.delete([notes[0]]) }
        check(2, "deleted")
        editor.undo()
        check(3, "back")
        editor.removeTypeLink(type, from: notes[1])
        check(2, "not one any more")
        editor.undo()
        let record = try require(editor.document[type])
        editor.transact { $0.delete([type]) }
        editor.settleRows()
        expectEqual(editor.formulas?.shapes(over: type, "total").count, 0)
        editor.undo()
        expect(editor.document[record.id] != nil)
        check(3, "the type back")
    },
    test("a name a type gives takes the value from the note's own, in its type's row and kind, and back where it stood once the type is gone, undone and redone") {
        let editor = try bondEditor(more: ownRowPlugins())
        let note = editor.addSlip("")
        try editor.give(note, [("nights", 3), ("cost", 1480), ("owner", "Dana")])
        let type = editor.addSlipType(#"{"type": "object", "properties": {"region": {"type": "string"}, "cost": {"type": "string"}}}"#, title: "Stay", at: CGPoint(x: 500, y: 40))
        let own = ["nights", "cost", "owner"], given = ["region", "cost", "nights", "owner"]
        @MainActor func names() throws -> [String] { try rows(editor, note).map(\.name) }
        expectEqual(try names(), own)
        editor.addTypeLink(type, to: note)
        expectEqual(try names(), given)
        expectEqual(try rows(editor, note)[1].content, .text("1480"), "shown as it is, whatever the kind")
        expectEqual(try rows(editor, note).filter { $0.name == "cost" }.count, 1)
        editor.removeTypeLink(type, from: note)
        expectEqual(try names(), own)
        for _ in 0..<2 {
            editor.undo()
            expectEqual(try names(), given)
            editor.undo()
            expectEqual(try names(), own)
            editor.redo()
            expectEqual(try names(), given)
            editor.redo()
            expectEqual(try names(), own)
        }
    },
    test("Remove Type on a type with twenty notes keeps what was typed on each in rows of its own, and the type's answers go") {
        let editor = try bondEditor(more: ownRowPlugins())
        let type = editor.addSlipType(#"{"type": "object", "properties": {"cost": {"type": "number"}, "double": {"type": "number", "x-canvas-formula": "cost * 2"}}}"#, title: "Item")
        let notes = (0..<20).map { editor.addSlip("", of: [type], at: CGPoint(x: 40 + 340 * Double($0 % 5), y: 300 + 120 * Double($0 / 5))) }
        try require(editor.fieldWriter).put(Dictionary(uniqueKeysWithValues: notes.enumerated().map { ($1, HeldValue(typed: .number(Double($0)))) }), as: "cost")
        editor.settleRows()
        expectEqual(try rows(editor, notes[3]).map(\.content), [.text("3"), .worked(.value("6"))])
        editor.removeType(type)
        editor.settleRows()
        for (index, note) in notes.enumerated() { expectEqual(try rows(editor, note).map(\.content), [.text("\(index)")], "of a type that is not one now") }
        // Taken off each, what was typed stays and the answers go.
        editor.undo()
        editor.settleRows()
        editor.removeTypeLink(type, from: notes)
        editor.settleRows()
        for (index, note) in notes.enumerated() { expectEqual(try rows(editor, note).map(\.content), [.text("\(index)")]) }
        editor.undo()
        editor.settleRows()
        expectEqual(try rows(editor, notes[3]).map(\.content), [.text("3"), .worked(.value("6"))])
    },
    test("a note made a type keeps a draft and a list as fields; a value with no name waits for one and is back when it is no type") {
        let editor = try bondEditor(more: ownRowPlugins())
        let note = editor.addSlip("")
        // Nobody can name a value `title`, which every shape has of its own; a board drawn by an agent may hold one.
        expectEqual(editor.fieldWriter?.addValue(HeldValue(typed: "Lisbon"), named: "title", to: note), nil)
        try require(editor.fieldWriter).put([note: HeldValue(typed: "Lisbon")], as: "title")
        try editor.give(note, [("tags", ["a", "b"]), ("at", ["lat": 1])], drafts: [("later", "nights +"), ("", "180")])
        editor.makeType(note)
        let book = try require(editor.fieldBook)
        expectEqual(book.fields(types: [note]).fields.map(\.field.name), ["title", "tags", "at", "later"])
        expectEqual(book.kind(of: book.fields(types: [note]).fields[1]).typeLabel(memberCount: 0), "List of Text")
        expectEqual(try rows(editor, note).map(\.name), ["title", "tags", "at", "later"])
        editor.removeType(note)
        expectEqual(try rows(editor, note).map(\.name), ["title", "tags", "at", "later", "name"])
        expectEqual(try rows(editor, note).last?.content, .draft("180", equals: false, wrong: nil))
    },
    test("a note made a relationship type has its own values as fields too") {
        let editor = try bondEditor(more: ownRowPlugins())
        let note = editor.addSlip("")
        try editor.give(note, [("since", "2026-03-03"), ("share", 50)])
        editor.makeRelationshipType(note)
        expectEqual(try require(editor.fieldBook).fields(types: [note]).fields.map(\.field.name), ["since", "share"])
    },
    test("a note whose words are a schema, made a type with values of its own, has the fields of both, and its words are written from them; plain words ask nothing") {
        let b = try SyncBench(more: [FormulasPlugin(), TypeFormulasPlugin()])
        let id = b.editor.add(memo(#"{"type": "object", "properties": {"email": {"type": "string"}}}"#, at: .zero))
        b.editor.fieldWriter?.addValue(HeldValue(typed: 1480), named: "cost", to: id)
        b.editor.makeType(id)
        expectEqual(b.editor.fieldBook?.fields(types: [id]).fields.map(\.field.name), ["email", "cost"])
        let schema = b.schema(id)
        b.sync(id, answer: "A contact: an email and a cost.")
        expectEqual(b.model.requests.count, 1)
        expectEqual(b.model.lastRequest?.system, SchemaPrompts.system(.toPrompt), "the words are written from the schema")
        expectEqual(b.words(id), "A contact: an email and a cost.")
        expectEqual(b.schema(id), schema)
        let plain = b.editor.add(memo("Two weeks in Portugal", at: CGPoint(x: 400, y: 0)))
        b.editor.fieldWriter?.addValue(HeldValue(typed: 1480), named: "cost", to: plain)
        b.editor.makeType(plain)
        b.sync.commit(plain)
        b.scheduler.advance(by: .seconds(5))
        b.settle()
        expectEqual(b.model.requests.count, 1)
        expectEqual(b.status(plain), .idle)
        expectEqual(b.editor.fieldBook?.fields(types: [plain]).fields.map(\.field.name), ["cost"])
    },
    test("a note that can't change has no place for the next value") {
        let editor = try bondEditor(more: ownRowPlugins() + [FreezingPlugin(log: RefusalLog())])
        let note = editor.addSlip("Total")
        expectEqual(editor.formulaPlaces(of: try require(editor.document[note])).map(\.content), [.new])
        editor.freeze([note])
        expectEqual(editor.formulaPlaces(of: try require(editor.document[note])).map(\.content), [])
    },
    test("how many are typed over stays beside the name while the type's formula is written under it, and gives way to a field on the name's line") {
        let editor = try bondEditor(more: ownRowPlugins())
        let type = editor.addSlipType(#"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "21 * 2"}}}"#, title: "Sum", width: 420)
        let note = editor.addSlip("", of: [type], at: CGPoint(x: 600, y: 400))
        try require(editor.fieldWriter).put([note: HeldValue(typed: 7)], as: "total")
        editor.settleRows()
        @MainActor func contents() throws -> [FormulaCell.Content] { editor.formulaPlaces(of: try require(editor.document[type])).map(\.content) }
        let light = try require(editor.formulaLight)
        expectEqual(try contents(), [.overs, .formula, .new])
        light.writing = FormulaWriting(FormulaCell(type, "total", .formula), height: 60)
        expectEqual(try contents(), [.overs, .formula, .field, .new], "while a formula is written each field's row is a place a name may be pointed at")
        light.writing = FormulaWriting(FormulaCell(type, "total", .formula), height: 24)
        expectEqual(try contents(), [.formula, .field, .new])
        light.writing = nil
        expectEqual(try contents(), [.overs, .formula, .new])
    },
    test("ten thousand values of their own, each with a name of its own, keep a bounded few templates, however much of the board was seen") {
        let editor = try bondEditor(more: ownRowPlugins())
        let records = (0..<10_000).map { index -> AnyShapeRecord in
            var record = ShapeRecord(id: ShapeID(), RowSlip(frame: CGRect(x: Double(index % 100) * 260, y: Double(index / 100) * 100, width: 240, height: 60), text: ""))
            record[FieldValuesProperty.self] = FieldValues(["name\(index)": .number(Double(index))])
            return AnyShapeRecord(record)
        }
        editor.transact { transaction in records.forEach { transaction.insert($0) } }
        let book = try require(editor.rowBook)
        var most = 0
        for record in records {
            expectEqual(book.rows(of: record.id).count, 1)
            most = max(most, book.templatesKept)
        }
        expect(most <= 513, "\(most)")
    },
])
