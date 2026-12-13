import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Geometry
import Mentions
import Queries
import Selection
import TestKit
import Titles
import Types
import Validation

// What a note's rows say of formulas: on a type's note the formula where its kind would stand, taking the room its words need at
// the width the note has; on a note of the type the answer, a quiet `=` and the value as a typed one would read, nothing where
// the answer is nothing, a few words where there is trouble; what lands redraws the notes it moved and only those; every value
// stands where it is drawn; the numbers of a field are written one way.

@MainActor private func formulaPlugins() -> [any CanvasPlugin] {
    [QueriesPlugin(), TitleQueriesPlugin(), ValidationQueriesPlugin(), TypeQueriesPlugin(), FormulasPlugin(), TypeFormulasPlugin(), TypeFormulaRowsPlugin()]
}

/// Customers and the orders each placed: a customer's average order is its orders' average total.
@MainActor
private struct Shop {
    let editor: CanvasEditor
    let customer: ShapeID, order: ShapeID, placed: ShapeID
    let acme: ShapeID, globex: ShapeID, initech: ShapeID
    let orders: [ShapeID]
    var book: RowBook { editor.rowBook! }

    init(formula: String = "avg(orders.total)", width: CGFloat = 320) throws {
        let editor = try bondEditor(more: formulaPlugins())
        let customer = editor.addSlipType("""
            {"type": "object", "properties": {"name": {"type": "string"}, "averageOrder": {"type": "number", "x-canvas-formula": "\(formula)"}}}
            """, title: "Customer", at: CGPoint(x: 40, y: 40), width: width)
        let order = editor.addSlipType(#"{"type": "object", "properties": {"total": {"type": "number"}}}"#, title: "Order", at: CGPoint(x: 40, y: 400), width: width)
        let placed = editor.addRelationshipType("Placed by", at: CGPoint(x: 600, y: 40))
        editor.addBond(order, placed, name: "placed by")
        editor.addBond(placed, customer, name: "orders")
        @MainActor func make(_ name: String, at y: CGFloat) -> ShapeID {
            let id = editor.addSlip("", of: [customer], at: CGPoint(x: 700, y: y), width: width)
            editor.transact { $0.update(id) { $0[FieldValuesProperty.self] = FieldValues(["name": .string(name)]) } }
            return id
        }
        let acme = make("Acme", at: 40), globex = make("Globex", at: 400), initech = make("Initech", at: 760)
        var orders: [ShapeID] = []
        for (total, who) in [(32.0, acme), (65, acme), (120, globex), (80, globex), (40, globex)] {
            let note = editor.addSlip("", of: [order], at: CGPoint(x: 1100, y: 40 + 150 * CGFloat(orders.count)), width: width)
            editor.transact { $0.update(note) { $0[FieldValuesProperty.self] = FieldValues(["total": .number(total)]) } }
            editor.addBond(note, who, of: [placed])
            orders.append(note)
        }
        (self.editor, self.customer, self.order, self.placed, self.acme, self.globex, self.initech, self.orders) = (editor, customer, order, placed, acme, globex, initech, orders)
        settle()
    }

    /// Until every answer stands.
    func settle() {
        for _ in 0..<50 where editor.formulas?.isBusy == true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
    }

    func content(_ id: ShapeID, _ name: String) throws -> ShownRow.Content {
        try require(book.rows(of: id).first { $0.name == name }, "a row \(name)").content
    }

    func set(_ id: ShapeID, _ values: JSONObject) {
        editor.transact { $0.update(id) { $0[FieldValuesProperty.self] = FieldValues(values) } }
        settle()
    }
}

/// A type whose fields a formula fills, each of a kind, and a note of it.
@MainActor
private func probe(_ fields: String, plugins more: [any CanvasPlugin]? = nil) throws -> (editor: CanvasEditor, note: ShapeID, type: ShapeID) {
    let editor = try bondEditor(more: more ?? formulaPlugins())
    let type = editor.addSlipType(#"{"type": "object", "properties": {\#(fields)}}"#, title: "Probe")
    let note = editor.addSlip("", of: [type])
    for _ in 0..<50 where editor.formulas?.isBusy == true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
    return (editor, note, type)
}

@MainActor private func rowContent(_ book: RowBook, _ id: ShapeID, _ name: String) throws -> ShownRow.Content {
    try require(book.rows(of: id).first { $0.name == name }, "a row \(name)").content
}

/// Where a place drawn on a board of a size, and what hangs under it, is red: how far across each such pixel is.
@MainActor
private func reds(_ editor: CanvasEditor, in place: CGRect, of size: CGSize) -> [CGFloat] {
    let rep = renderBitmap(editor, size: size)
    var found: [CGFloat] = [], pixel = [Int](repeating: 0, count: 4)
    for y in Int(place.minY)..<Int(place.maxY + 4) {
        for x in Int(place.minX)..<Int(place.maxX) {
            rep.getPixel(&pixel, atX: x, y: y)
            if pixel[0] > 150, pixel[1] < 110, pixel[2] < 110 { found.append(CGFloat(x)) }
        }
    }
    return found
}

/// The darkest part of a pixel, 0 to 255: ink on white is far under what white and the washes of an outline are.
@MainActor
private func inkRows(_ rep: NSBitmapImageRep, in rect: CGRect) -> [Int] {
    var rows: [Int] = []
    var pixel = [Int](repeating: 0, count: 4)
    for y in Int(rect.minY)..<Int(rect.maxY) {
        for x in Int(rect.minX)..<Int(rect.maxX) {
            rep.getPixel(&pixel, atX: x, y: y)
            if pixel[3] > 0, pixel[0] < 200 || pixel[1] < 200 || pixel[2] < 200 { rows.append(y); break }
        }
    }
    return rows
}

@MainActor private func ink(_ rep: NSBitmapImageRep, in rect: CGRect) -> Int {
    var count = 0
    var pixel = [Int](repeating: 0, count: 4)
    for y in Int(rect.minY.rounded(.down))..<Int(rect.maxY.rounded(.up)) {
        for x in Int(rect.minX.rounded(.down))..<Int(rect.maxX.rounded(.up)) {
            rep.getPixel(&pixel, atX: x, y: y)
            if pixel[0] < 200 || pixel[1] < 200 || pixel[2] < 200 { count += 1 }
        }
    }
    return count
}

@MainActor let rowFormulaTests = Suite("Formulas in rows", [
    test("a type with a formula, and its notes alike, keep a long name to its share: an answer runs longer than a kind's word") {
        let made = try probe(#""what it all comes to with tax": {"type": "number", "x-canvas-formula": "1204500 * 1.5"}, "amount in minor units, as paid": {"type": "integer"}"#)
        for id in [made.type, made.note] {
            for row in try require(made.editor.rowBook).rows(of: id) {
                expect(row.nameRect.width <= TypesStyle.nameShare * row.rect.width + 0.01, "\(row.name): \(row.nameRect.width) of \(row.rect.width)")
            }
        }
        let bare = try probe(#""amount in minor units, as paid": {"type": "integer"}"#)
        for id in [bare.type, bare.note] {
            let row = try require(bare.editor.rowBook?.rows(of: id).first)
            expect(row.nameRect.width > TypesStyle.nameShare * row.rect.width, "past it where nothing is worked out: \(row.nameRect.width)")
        }
    },
    test("a note of a type whose field a formula fills says the answer, `no orders` where there is none, and what is typed where a value is typed") {
        let s = try Shop()
        expectEqual(try s.content(s.acme, "average order"), .worked(.value("48.5")))
        expectEqual(try s.content(s.globex, "average order"), .worked(.value("80")))
        expectEqual(try s.content(s.initech, "average order"), .worked(.nothing("no orders")))
        s.set(s.acme, ["name": "Acme", "averageOrder": 77])
        expectEqual(try s.content(s.acme, "average order"), .text("77"), "a value typed where a formula gives one shows as typed")
        expectEqual(try s.content(s.globex, "average order"), .worked(.value("80")))
    },
    test("an answer reads as a typed value of its field would: a day as the row shows one, a choice by its label, yes or no as the box, a number as its field writes them") {
        let p = try probe("""
            "day": {"type": "string", "format": "date", "x-canvas-formula": "2026-03-03"}, "flag": {"type": "boolean", "x-canvas-formula": "1 < 2"},
            "side": {"enum": ["East", "West"], "x-canvas-formula": "'East'"}, "words": {"type": "string", "x-canvas-formula": "'a' & 'b'"},
            "big": {"type": "number", "x-canvas-formula": "12345"}, "small": {"type": "number", "x-canvas-formula": "8146"}
            """)
        let book = try require(p.editor.rowBook)
        let rows = Dictionary(uniqueKeysWithValues: book.rows(of: p.note).map { ($0.name, $0.content) })
        expectEqual(rows["day"], .worked(.value("Mar 3, 2026")))
        expectEqual(rows["flag"], .worked(.box(true)))
        expectEqual(rows["side"], .worked(.value("East")))
        expectEqual(rows["words"], .worked(.value("ab")))
        expectEqual(rows["big"], .worked(.value("12,345")))
        expectEqual(rows["small"], .worked(.value("8146")), "no figure of its field has five digits")
    },
    test("nothing shows but the name until the first answer has come") {
        let p = try probe(#""total": {"type": "number", "x-canvas-formula": "1 + 1"}"#, plugins: [])
        let row = try require(p.editor.rowBook?.rows(of: p.note).first { $0.name == "total" })
        expectEqual(row.content, .worked(.coming))
        expectEqual(row.worked?.spoken, nil)
    },
    test("a formula with a slip says so on every note of the type, a few words, faint where the note only waits; the type has the slip") {
        let s = try Shop(formula: "avg(ordrs.total)")
        guard case .worked(.trouble(let short, let message, let waits)) = try s.content(s.acme, "average order") else { throw RequireFailed() }
        expect(waits, "the note waits for its type")
        expect(short.hasPrefix("waits for"), short)
        expect(!message.isEmpty)
        expect(s.editor.formulas?.problem(ofGiver: s.customer, "averageOrder") != nil, "the slip is the type's")
    },
    test("an answer that lands draws again the notes whose values moved and no other: the rows of the others are the ones kept") {
        let s = try Shop()
        let notes = [s.acme, s.globex, s.initech] + s.orders
        for note in notes { _ = s.book.rows(of: note) }
        let before = s.book.rowsShown
        s.set(s.orders[0], ["total": 36])
        for note in notes { _ = s.book.rows(of: note) }
        // The order whose total was typed, and Acme, whose average is another: Globex's and Initech's are what they were.
        expectEqual(s.book.rowsShown - before, 2)
        expectEqual(try s.content(s.acme, "average order"), .worked(.value("50.5")))
    },
    test("the numbers of one field are written one way: once any shape has five figures all have separators, and a field none is long in has none") {
        let p = try probe(#""files": {"type": "number"}, "lines": {"type": "number"}, "year": {"type": "number"}"#)
        let type = p.type, editor = p.editor
        let a = p.note, b = editor.addSlip("", of: [type], at: CGPoint(x: 40, y: 800))
        @MainActor func set(_ id: ShapeID, _ lines: Double) {
            editor.transact { $0.update(id) { $0[FieldValuesProperty.self] = FieldValues(["files": 133, "lines": .number(lines), "year": 2026]) } }
        }
        let book = try require(editor.rowBook)
        @MainActor func shown(_ id: ShapeID, _ name: String) throws -> ShownRow.Content { try rowContent(book, id, name) }
        set(a, 28_649)
        set(b, 8_146)
        expectEqual(try shown(a, "lines"), .text("28,649"))
        expectEqual(try shown(b, "lines"), .text("8,146"), "beside a number with five figures")
        expectEqual(try shown(a, "files"), .text("133"))
        expectEqual(try shown(a, "year"), .text("2026"), "a year stays a year: no number of its field is long")
        let read = try require(editor.fieldNumbers).shapesRead
        set(a, 9)
        expectEqual(try require(editor.fieldNumbers).shapesRead - read, 1, "a commit reads the shapes it changed")
        expectEqual(try shown(b, "lines"), .text("8146"), "none is long: none has separators, the other shape's drawn again")
        expectEqual(try shown(a, "lines"), .text("9"))
    },
    test("a shape given a type, or that loses it, brings its long number into the type's field or takes it out: the numbers of the others are written again, and by undo") {
        let p = try probe(#""lines": {"type": "number"}"#)
        let (editor, note, type) = p
        editor.transact { $0.update(note) { $0[FieldValuesProperty.self] = FieldValues(["lines": 8_146]) } }
        let long = editor.addSlip("", at: CGPoint(x: 40, y: 800))
        editor.transact { $0.update(long) { $0[FieldValuesProperty.self] = FieldValues(["lines": 28_649]) } }
        let book = try require(editor.rowBook)
        @MainActor func give(_ types: [ShapeID]) { editor.transact { $0.update(long) { $0[IsAProperty.self] = types.isEmpty ? nil : types.map(TypeLink.init) } } }
        expectEqual(try rowContent(book, note, "lines"), .text("8146"), "none of the type's is long: the other has its number to itself")
        let read = try require(editor.fieldNumbers).shapesRead
        give([type])
        expectEqual(try rowContent(book, note, "lines"), .text("8,146"), "it is of the type now")
        expectEqual(try require(editor.fieldNumbers).shapesRead - read, 1, "and only the shape the commit changed was read")
        give([])
        expectEqual(try rowContent(book, note, "lines"), .text("8146"), "and no longer")
        editor.undo()
        expectEqual(try rowContent(book, note, "lines"), .text("8,146"), "undone")
        editor.undo()
        expectEqual(try rowContent(book, note, "lines"), .text("8146"))
    },
    test("a shape a formula names by its title is worded again as it is renamed: the type's row says the new name") {
        let s = try Shop()
        s.editor.transact("Title") { $0.update(s.globex) { $0[TitleProperty.self] = "Globex" } }
        let names = FormulaNamesKey([s.customer])
        let bound = try require(s.editor.formulas).bound(FormulaText(#"count({"Globex"}) + avg(orders.total)"#, order: .labelsFirst), for: names)
        expect(try require(s.editor.fieldDefiner).setFormula(KeptFormula(bound), ofField: "averageOrder", in: s.customer))
        s.settle()
        guard case .formula(let before, _) = try s.content(s.customer, "average order") else { throw RequireFailed() }
        expectEqual(before.text, #"count({"Globex"}) + avg(orders.total)"#)
        s.editor.transact("Rename") { $0.update(s.globex) { $0[TitleProperty.self] = "Globex International" } }
        guard case .formula(let after, _) = try s.content(s.customer, "average order") else { throw RequireFailed() }
        expect(after.text.contains("Globex International"), after.text)
    },
    test("a label given to a field a formula reads rewords the formula, and the note is as tall as the new words need at its width") {
        let s = try Shop(formula: "avg(orders.total) + avg(orders.total) + avg(orders.total)", width: 340)
        let writer = try require(s.editor.fieldDefiner)
        let book = s.book
        @MainActor func check(_ note: String) throws {
            let extent = try require(book.extent(of: try require(s.editor.document[s.customer])))
            let block = try require(book.rowsRect(of: s.customer))
            expectEqual(block.height, extent.height(at: block.width), note)
        }
        try check("before")
        expect(writer.renameField("total", to: "Total of everything the customer bought on this order", in: s.order))
        s.settle()
        try check("after")
        guard case .formula(let words, _) = try s.content(s.customer, "average order") else { throw RequireFailed() }
        expect(words.text.contains("Total of everything"), words.text)
    },
    test("a type of twenty fields, half of them formulas, folds what it hides: the extent counts the formulas that show, and is what is drawn, at any width") {
        var fields: [String] = []
        for i in 1...20 {
            fields.append(i % 2 == 0 ? #""f\#(i)": {"type": "number", "x-canvas-formula": "\#(i) * 1000 + sum({:is-a('Probe')}.f1) + 7"}"# : #""f\#(i)": {"type": "number"}"#)
        }
        for width: CGFloat in [200, 300, 480] {
            let editor = try bondEditor(more: formulaPlugins())
            let book = try require(editor.rowBook)
            let type = editor.addSlipType(#"{"type": "object", "properties": {\#(fields.joined(separator: ", "))}}"#, title: "Probe", at: CGPoint(x: 20, y: 20), width: width + 32)
            let block = try require(book.rowsRect(of: type))
            let extent = try require(book.extent(of: try require(editor.document[type])))
            expectEqual(block.height, extent.height(at: block.width), "at \(width)")
            let rows = book.rows(of: type)
            expectEqual(rows.count, 9, "eight rows and the fold")
            let said = rows.filter { if case .formula = $0.content { true } else { false } }.count
            expectEqual(extent.formulas.count, said, "the formulas the rows say are the formulas the extent counts")
            expect(said > 0)
            let rep = renderBitmap(editor, size: CGSize(width: 800, height: 1600))
            let drawn = inkRows(rep, in: CGRect(x: block.minX, y: block.minY + 1, width: block.width, height: block.height + 40))
            let low = try require(drawn.last, "ink at \(width)")
            expect(CGFloat(low) < block.maxY && CGFloat(low) > block.maxY - 24, "at \(width): ink ends at \(low), the rows at \(block.maxY)")
        }
    },
    test("a type built on a type folds the parent's rows, formulas among them; the room asked for in the transaction that changes a type is the room it takes after") {
        let editor = try bondEditor(more: formulaPlugins())
        var fields: [String] = []
        for i in 1...12 { fields.append(i % 2 == 0 ? #""p\#(i)": {"type": "number", "x-canvas-formula": "\#(i) + 1"}"# : #""p\#(i)": {"type": "number"}"#) }
        let parent = editor.addSlipType(#"{"type": "object", "properties": {\#(fields.joined(separator: ", "))}}"#, title: "Parent", at: CGPoint(x: 20, y: 20))
        let child = editor.addSlipType(#"{"type": "object", "properties": {"own": {"type": "number", "x-canvas-formula": "avg(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)"}}}"#, title: "Child", at: CGPoint(x: 400, y: 20))
        editor.addTypeLink(parent, to: child)
        let note = editor.addSlip("", of: [child], at: CGPoint(x: 800, y: 20))
        for _ in 0..<50 where editor.formulas?.isBusy == true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        let book = try require(editor.rowBook)
        var extent = try require(book.extent(of: try require(editor.document[child])))
        expectEqual(extent.formulas.map(\.name), ["own"], "the parent's rows are folded away")
        expectEqual(try rowContent(book, note, "own"), .worked(.value("5.5")))
        var asked: RowsExtent?
        let longer = #"{"type": "object", "properties": {"own": {"type": "number", "x-canvas-formula": "avg(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)"}, "second": {"type": "number", "x-canvas-formula": "sum(1, 2, 3, 4, 5, 6, 7, 8, 9, 10) + sum(1, 2, 3, 4, 5, 6, 7, 8, 9, 10) + sum(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)"}}}"#
        editor.transact("Probe") { transaction in
            transaction.update(child) { $0[TypeSchemaProperty.self] = SchemaText(longer) }
            asked = transaction.shapes.shape(child).flatMap { transaction.shapes.layoutInput(TypeRows.extent, of: $0) }
        }
        extent = try require(book.extent(of: try require(editor.document[child])))
        let inside = try require(asked)
        expectEqual(inside.formulas, extent.formulas, "the formulas the transaction counted")
        expectEqual(inside.height(at: 268), extent.height(at: 268))
        expectEqual(extent.formulas.map(\.name), ["own", "second"])
    },
    test("the numbers of a field are written one way on every board of the file: a shape on another board that crosses five figures turns the shapes on this one, and back, and undo too") {
        let pocket = AnyShapeRecord(ShapeRecord(id: ShapeID(), Pocket(CGRect(x: 0, y: 1200, width: 100, height: 100))))
        let editor = try bondEditor(file: CanvasFile(root: CanvasDocument(shapes: [pocket]), children: [pocket.id: CanvasDocument()]), more: formulaPlugins())
        let type = editor.addSlipType(#"{"type": "object", "properties": {"lines": {"type": "number"}}}"#, title: "Module")
        let here = editor.addSlip("", of: [type])
        editor.transact { $0.update(here) { $0[FieldValuesProperty.self] = FieldValues(["lines": 8_146]) } }
        let book = try require(editor.rowBook)
        expectEqual(try rowContent(book, here, "lines"), .text("8146"))
        let there = slipRecord("", of: [type])
        editor.transact(on: BoardID(owner: pocket.id), "Add") { $0.insert(there) }
        editor.transact(on: BoardID(owner: pocket.id), "Type") { $0.update(there.id) { $0[FieldValuesProperty.self] = FieldValues(["lines": 28_649]) } }
        expectEqual(try rowContent(book, here, "lines"), .text("8,146"), "a long one on another board")
        editor.transact(on: BoardID(owner: pocket.id), "Type") { $0.update(there.id) { $0[FieldValuesProperty.self] = FieldValues(["lines": 12]) } }
        expectEqual(try rowContent(book, here, "lines"), .text("8146"), "and it is short again")
        editor.undo()
        expectEqual(try rowContent(book, here, "lines"), .text("8,146"), "undone")
        editor.redo()
        expectEqual(try rowContent(book, here, "lines"), .text("8146"), "redone")
        editor.transact(on: BoardID(owner: pocket.id), "Delete") { $0.delete([there.id]) }
        expectEqual(try rowContent(book, here, "lines"), .text("8146"))
        editor.undo()
        editor.undo()
        expectEqual(try rowContent(book, here, "lines"), .text("8,146"), "back before the shape was made short")
    },
    test("answers landing on four hundred notes draw again the notes whose answers moved and no other") {
        let editor = try bondEditor(more: formulaPlugins())
        let customer = editor.addSlipType(#"{"type": "object", "properties": {"averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}}}"#, title: "Customer")
        let order = editor.addSlipType(#"{"type": "object", "properties": {"total": {"type": "number"}}}"#, title: "Order", at: CGPoint(x: 400, y: 40))
        let placed = editor.addRelationshipType("Placed by", at: CGPoint(x: 800, y: 40))
        editor.addBond(order, placed, name: "placed by")
        editor.addBond(placed, customer, name: "orders")
        var customers: [ShapeID] = [], orders: [ShapeID] = []
        var records: [AnyShapeRecord] = []
        for i in 0..<400 {
            let c = slipRecord("", of: [customer], at: CGPoint(x: 40, y: 400 + 60 * Double(i)))
            var o = slipRecord("", of: [order], at: CGPoint(x: 400, y: 400 + 60 * Double(i)))
            o[FieldValuesProperty.self] = FieldValues(["total": .number(Double(10 + i))])
            var bond = AnyShapeRecord(ShapeRecord(id: ShapeID(), Bond(from: o.id, to: c.id, text: MentionText(plain: ""))))
            bond[IsAProperty.self] = [TypeLink(placed)]
            customers.append(c.id)
            orders.append(o.id)
            records += [c, o, bond]
        }
        editor.transact("Fill") { transaction in records.forEach { transaction.insert($0) } }
        for _ in 0..<400 where editor.formulas?.isBusy == true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        let book = try require(editor.rowBook)
        for id in customers + orders { _ = book.rows(of: id) }
        expectEqual(try rowContent(book, customers[7], "average order"), .worked(.value("17")))
        let before = book.rowsShown
        editor.transact { $0.update(orders[7]) { $0[FieldValuesProperty.self] = FieldValues(["total": 100]) } }
        for _ in 0..<50 where editor.formulas?.isBusy == true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        for id in customers + orders { _ = book.rows(of: id) }
        expectEqual(book.rowsShown - before, 2, "the order typed in and its customer")
        expectEqual(try rowContent(book, customers[7], "average order"), .worked(.value("100")))
    },
    test("a slip that only shows on a note is underlined where the type's formula says it, in the words its row says, and said by those") {
        let schema = #"{"type": "object", "properties": {"averageOrderOfTheYear": {"type": "number"}, "above": {"type": "number", "x-canvas-formula": "count(orders[total > averageOrderOfTheYear])"}}}"#
        let s = try Shop(width: 560), cell = FormulaCell(s.customer, "above", .formula)
        s.editor.transact("Formula") { $0.update(s.customer) { $0[TypeSchemaProperty.self] = SchemaText(schema) } }
        s.settle()
        expect(s.editor.formulas?.problem(with: FormulaText("count(orders[total > averageOrderOfTheYear])"), for: FormulaNamesKey([s.customer])) == nil, "its names alone are right")
        let part = try require(s.editor.shapeParts(of: s.customer).first { $0.id == AnyHashable(cell) })
        expectEqual(part.title, "above, worked out: count(orders[total > average order of the year]), An Order has no “average order of the year”; “me.average order of the year”?")
        // `= count(orders[total > average order of the year])`: the name is from 23 to 48 of 50 characters.
        let place = try require(s.editor.formulaPlace(of: cell)), red = reds(s.editor, in: place, of: CGSize(width: 700, height: 400))
        let from = (try require(red.min()) - place.minX) / place.width, to = (try require(red.max()) - place.minX) / place.width
        expect(abs(from - 23 / 50) < 0.05 && abs(to - 48 / 50) < 0.04, "from \(from) to \(to)")
    },
    test("a formula left half written is underlined while a name it uses is nothing, and the line goes when a field of that name is made") {
        let editor = try bondEditor(more: formulaPlugins())
        let type = editor.addSlipType(#"{"type": "object", "properties": {"a": {"type": "number", "x-canvas-draft": "later + 1"}}}"#, title: "Probe", at: CGPoint(x: 20, y: 20))
        @MainActor func red(_ cell: FormulaCell) throws -> Int {
            reds(editor, in: try require(editor.formulaPlace(of: cell)), of: CGSize(width: 500, height: 300)).count
        }
        let cell = FormulaCell(type, "a", .formula)
        let wrong = try red(cell)
        expect(wrong > 5, "underlined while nothing is called later")
        editor.transact("Add") { $0.update(type) { $0[TypeSchemaProperty.self] = SchemaText(#"{"type": "object", "properties": {"later": {"type": "number"}, "a": {"type": "number", "x-canvas-draft": "later + 1"}}}"#) } }
        let right = try red(cell)
        expect(right > 0 && right < wrong, "only the draft's `=` is marked: \(right) of \(wrong)")
    },
    test("a formula of one unbroken word far wider than the note breaks inside the word, at every width") {
        let word = String(repeating: "a", count: 300)
        for width: CGFloat in [60, 150, 320] {
            let editor = try bondEditor(more: formulaPlugins())
            let book = try require(editor.rowBook)
            let type = editor.addSlipType(#"{"type": "object", "properties": {"\#(word)": {"type": "number", "x-canvas-draft": "\#(word) + 1"}, "b": {"type": "number", "x-canvas-formula": "\#(word)"}}}"#,
                                          title: "Long", at: CGPoint(x: 20, y: 20), width: width + 32)
            let block = try require(book.rowsRect(of: type))
            let extent = try require(book.extent(of: try require(editor.document[type])))
            expectEqual(block.height, extent.height(at: block.width), "at \(width)")
            expect(block.height > 4 * TypesStyle.rowHeight, "wrapped: \(block.height)")
            let rep = renderBitmap(editor, size: CGSize(width: 500, height: 3000))
            let low = try require(inkRows(rep, in: CGRect(x: block.minX, y: block.minY + 1, width: block.width, height: block.height + 40)).last)
            expect(CGFloat(low) < block.maxY && CGFloat(low) > block.maxY - 24, "at \(width): ink ends at \(low), the rows at \(block.maxY)")
        }
    },
    test("a type deleted takes its answers from its notes, and undo brings them back") {
        let s = try Shop()
        expectEqual(try s.content(s.acme, "average order"), .worked(.value("48.5")))
        s.editor.transact("Delete") { $0.delete([s.customer]) }
        s.settle()
        expect(s.book.rows(of: s.acme).allSatisfy { if case .worked = $0.content { false } else { true } }, "no answer without the type")
        s.editor.undo()
        s.settle()
        expectEqual(try s.content(s.acme, "average order"), .worked(.value("48.5")))
        expectEqual(try s.content(s.globex, "average order"), .worked(.value("80")))
    },
    test("the numbers worked out are written one way too: the field turns as an answer crosses five figures and as it comes back") {
        let p = try probe(#""k": {"type": "number"}, "n": {"type": "number", "x-canvas-formula": "k * 1000"}"#)
        let editor = p.editor, book = try require(editor.rowBook)
        let other = editor.addSlip("", of: [p.type], at: CGPoint(x: 40, y: 800))
        @MainActor func set(_ id: ShapeID, _ k: Double) {
            editor.transact { $0.update(id) { $0[FieldValuesProperty.self] = FieldValues(["k": .number(k)]) } }
            for _ in 0..<50 where editor.formulas?.isBusy == true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        }
        set(p.note, 3)
        set(other, 3)
        expectEqual(try rowContent(book, p.note, "n"), .worked(.value("3000")))
        set(other, 12)
        expectEqual(try rowContent(book, other, "n"), .worked(.value("12,000")))
        expectEqual(try rowContent(book, p.note, "n"), .worked(.value("3,000")), "the other note's answer is written as this one's is")
        set(other, 4)
        expectEqual(try rowContent(book, p.note, "n"), .worked(.value("3000")))
        editor.undo()
        for _ in 0..<50 where editor.formulas?.isBusy == true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        expectEqual(try rowContent(book, p.note, "n"), .worked(.value("3,000")), "undone")
    },
    test("a type's note says its formulas: its row is the formula, the extent keeps them, and a field none fills says its kind") {
        let s = try Shop()
        let rows = s.book.rows(of: s.customer)
        guard case .formula(let words, let isDraft) = try require(rows.first { $0.name == "average order" }).content else { throw RequireFailed() }
        expectEqual(words, FormulaRowWords(name: "average order", text: "avg(orders.total)"))
        expect(!isDraft)
        guard case .kind = try require(rows.first { $0.name == "name" }).content else { throw RequireFailed() }
        let extent = try require(s.book.extent(of: try require(s.editor.document[s.customer])))
        expectEqual(extent.formulas, [words])
    },
    test("a formula stands beside its name when both fit with room between, else under it in lines at words, and the extent says how tall at any width") {
        let p = try probe(#"""
            "points": {"type": "number", "x-canvas-formula": "sum(inside.points)"},
            "status": {"type": "string", "x-canvas-formula": "if(due < today and not done, 'late', 'on time')"}
            """#)
        let book = try require(p.editor.rowBook)
        let extent = try require(book.extent(of: try require(p.editor.document[p.type])))
        expectEqual(extent.formulas.map(\.name), ["points", "status"])
        var last = CGFloat.infinity
        // A height that falls as the width grows: a formula under its name takes fewer lines, and beside it none.
        for width in stride(from: 90.0, through: 700.0, by: 7.0) {
            let height = extent.height(at: width)
            expect(height >= extent.height && height <= last + 0.001, "at \(width): \(height) after \(last)")
            last = height
        }
        expectEqual(extent.height(at: 700), extent.height, "wide enough: both beside their names")
        expect(extent.height(at: 150) > extent.height + 3 * 19 - 1, "narrow: under the names, wrapped")
    },
    test("what the extent says is what is drawn: the lowest ink of a type's rows is in the last row, at every width") {
        for width: CGFloat in [180, 240, 320, 480, 640] {
            // The type's note, wide as asked, alone in view.
            let editor = try bondEditor(more: formulaPlugins())
            let book = try require(editor.rowBook)
            let wide = editor.addSlipType(#"{"properties": {"points": {"type": "number", "x-canvas-formula": "sum(inside.points)"}, "status": {"type": "string", "x-canvas-formula": "if(due < today and not done, 'late', 'on time')"}}}"#,
                                          title: "Wide", at: CGPoint(x: 20, y: 20), width: width + 32)
            let block = try require(book.rowsRect(of: wide))
            let rep = renderBitmap(editor, size: CGSize(width: 800, height: 600))
            let drawn = inkRows(rep, in: CGRect(x: block.minX, y: block.minY + 1, width: block.width, height: block.height + 40))
            let low = try require(drawn.last, "ink at \(width)")
            expect(CGFloat(low) < block.maxY && CGFloat(low) > block.maxY - 24, "at \(width): ink ends at \(low), the rows at \(block.maxY)")
            let extent = try require(book.extent(of: try require(editor.document[wide])))
            expectEqual(block.height, extent.height(at: block.width), "the block is as tall as the extent says at its width")
        }
    },
    test("every value stands where it is drawn: the pixels in a place hold the words, and none stand past it") {
        let s = try Shop()
        let editor = s.editor
        let rep = renderBitmap(editor, size: CGSize(width: 1600, height: 1100))
        let record = try require(editor.document[s.acme])
        let places = editor.formulaPlaces(of: record).filter { $0.content == .value }
        expectEqual(places.map(\.slot), ["name", "averageOrder"])
        for place in places {
            expect(ink(rep, in: place.rect) > 20, "words in the place of \(place.slot)")
            // Past it, to the right and in its row, the paper.
            let past = CGRect(x: place.rect.maxX + 2, y: place.rect.minY + 3, width: 40, height: 13)
            expectEqual(ink(rep, in: past), 0, "nothing past the place of \(place.slot)")
            expectEqual(place.rect.height, 19)
        }
        let acme = try require(s.book.rows(of: s.acme).first { $0.name == "average order" })
        expect(abs(places[1].rect.midY - acme.rect.midY) < 0.5, "centered in its row")
        expectEqual(editor.formulaPlace(of: FormulaCell(s.acme, "averageOrder")), places[1].rect)
        // A type's own note: the formula is a place of its own.
        let formula = try require(editor.formulaPlace(of: FormulaCell(s.customer, "averageOrder", .formula)))
        expect(ink(rep, in: formula) > 20, "words in the place of the formula")
        // A skeleton shows no values.
        editor.camera = Camera(origin: .zero, zoom: 0.2)
        expect(editor.formulaPlaces(of: record).isEmpty)
    },
    test("a value that is lit is drawn in its look: the answer in a filled box with white words, what was read in an outline") {
        let s = try Shop()
        let editor = s.editor
        let answer = FormulaCell(s.acme, "averageOrder"), read = FormulaCell(s.acme, "name")
        let plain = renderBitmap(editor, size: CGSize(width: 1600, height: 1100))
        editor.formulaLight?.marks = [answer: FormulaMark(.answer), read: FormulaMark(.read)]
        let lit = renderBitmap(editor, size: CGSize(width: 1600, height: 1100))
        let place = try require(editor.formulaPlace(of: answer)), outline = try require(editor.formulaPlace(of: read))
        var pixel = [Int](repeating: 0, count: 4)
        lit.getPixel(&pixel, atX: Int(place.minX) + 2, y: Int(place.midY))
        expect(pixel[0] > 100 && pixel[0] < 170 && pixel[1] < 60 && pixel[2] > 130, "the box is the purple: \(pixel)")
        var found = false
        for x in Int(outline.minX) - 2...Int(outline.minX) + 1 {
            lit.getPixel(&pixel, atX: x, y: Int(outline.midY))
            if pixel[0] > 100 && pixel[1] < 120 && pixel[2] > 130 { found = true }
        }
        expect(found, "a read value has a line of the purple round it")
        expect(changedPixels(plain, lit, in: place.insetBy(dx: -4, dy: -4)) > 100)
        editor.formulaLight?.marks = [:]
        expectEqual(changedPixels(plain, renderBitmap(editor, size: CGSize(width: 1600, height: 1100)), in: place.insetBy(dx: -4, dy: -4)), 0, "put back")
    },
    test("a field's answer is the field's: the book says what the row would, and nothing before an answer has come") {
        let s = try Shop()
        let book = try require(s.editor.fieldBook)
        let field = try require(book.fields(types: [s.customer]).fields.first { $0.field.name == "averageOrder" })
        expectEqual(book.worked(of: s.acme, field: field), .value("48.5"))
        expectEqual(book.worked(of: s.initech, field: field), .nothing("no orders"))
        expectEqual(book.worked(of: s.customer, field: field), nil, "a type's own note has none")
    },
])
