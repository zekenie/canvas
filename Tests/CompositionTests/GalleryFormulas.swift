import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Mentions
import Selection
import StickyNotes
import TestKit
import Titles
import Types

// The gallery's states for formulas on notes: the Customer board (a type that gives every customer the average of its orders), the
// rows of a type's note that say a formula (beside the name, under it, wrapped, wrong, left half written), what a note says where
// its answer is nothing or has trouble, a note wide and narrow, and the board zoomed out (what resting on an answer lights is
// `formulaFacesStates`). Added to `galleryStates` (GalleryTypesLook.swift) as `formulaStates`. The pictures are 2x, the size of the
// board's pictures: a stage of 1,092 by 844 points.

private let boardStage = CGSize(width: 1_092, height: 844)
private let typesStage = CGSize(width: 1_180, height: 664)
private let notesStage = CGSize(width: 620, height: 380)

private func formulaID(_ n: Int) -> ShapeID {
    ShapeID(UUID(uuidString: String(format: "0E5B1F%02X-0000-4000-8000-0000000000%02X", n, n))!)
}

// A type's color is its id's (`TypeColors.index`): these ids are the teal, the amber and the indigo of the board's pictures.
private let customerID = formulaID(7), orderID = formulaID(5), placedID = formulaID(1)

private let customerSchema = """
{"type": "object", "properties": {"name": {"type": "string"}, "region": {"enum": ["East", "West"]},
  "averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}}}
"""
private let orderSchema = #"{"type": "object", "properties": {"total": {"type": "number"}, "placed": {"type": "string", "format": "date"}, "paid": {"type": "boolean"}}}"#

private func bound(_ id: ShapeID) -> ArrowTerminal {
    .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))
}

/// The ids of what the Customer board has.
struct FormulaShop {
    var customers: [String: ShapeID] = [:]
    var orders: [String: ShapeID] = [:]
}

extension CanvasEditor {
    /// A type: its note, titled, with its words and schema.
    @discardableResult
    func formulaType(_ id: ShapeID, _ title: String, _ words: String, _ schema: String, at origin: CGPoint, width: CGFloat = 231) -> ShapeID {
        var note = ShapeRecord(id: id, StickyNote(frame: CGRect(origin: origin, size: CGSize(width: width, height: 40)), text: MentionText(plain: words), givenHeight: 40))
        note[TypeSchemaProperty.self] = SchemaText(schema)
        note[TitleProperty.self] = title
        let record = AnyShapeRecord(note)
        transact { $0.insert(record) }
        return record.id
    }

    /// A note of these types holding `values`, `width` wide at `origin`.
    @discardableResult
    func formulaNote(of types: [ShapeID], title: String? = nil, words: String = "", _ values: JSONObject, at origin: CGPoint, width: CGFloat = 231) -> ShapeID {
        var note = ShapeRecord(id: ShapeID(), StickyNote(frame: CGRect(origin: origin, size: CGSize(width: width, height: 40)), text: MentionText(plain: words), givenHeight: 40))
        if let title { note[TitleProperty.self] = title }
        note[IsAProperty.self] = types.map(TypeLink.init)
        if !values.isEmpty { note[FieldValuesProperty.self] = FieldValues(values) }
        let record = AnyShapeRecord(note)
        transact { $0.insert(record) }
        return record.id
    }

    /// An arrow, bound at both ends; `text` is the name of the row it gives its end.
    @discardableResult
    func formulaArrow(_ from: ShapeID, _ to: ShapeID, text: String = "", of type: ShapeID? = nil) -> ShapeID {
        var arrow = ShapeRecord(id: ShapeID(), Arrow(start: bound(from), end: bound(to), startArrowhead: false, endArrowhead: true))
        arrow.props.text = MentionText(plain: text)
        if let type { arrow[IsAProperty.self] = [TypeLink(type)] }
        let record = AnyShapeRecord(arrow)
        transact { $0.insert(record) }
        return record.id
    }
}

@MainActor
func customerBoard(_ stage: GalleryStage, formula: String = "avg(orders.total)") throws -> FormulaShop {
    let editor = stage.editor
    var shop = FormulaShop()
    let schema = customerSchema.replacingOccurrences(of: "avg(orders.total)", with: formula)
    editor.formulaType(customerID, "Customer", "A customer has a name and a region, and the average total of its orders.", schema, at: CGPoint(x: 37, y: 85), width: 246)
    editor.formulaType(orderID, "Order", "An order has a total, the day it was placed, and whether it's paid.", orderSchema, at: CGPoint(x: 37, y: 544), width: 246)
    let placed = editor.formulaType(placedID, "Placed by", "", TypeSchemaProperty.starter, at: CGPoint(x: 52, y: 337), width: 200)
    editor.transact("Mark") { $0.update(placed) { $0[RelationshipProperty.self] = true } }
    editor.formulaArrow(orderID, placedID, text: "placed by")
    editor.formulaArrow(placedID, customerID, text: "orders")
    let customers: [(String, String, CGFloat)] = [("Acme", "West", 148), ("Globex", "East", 478), ("Initech", "West", 678)]
    for (name, region, y) in customers {
        shop.customers[name] = editor.formulaNote(of: [customerID], title: name, ["name": .string(name), "region": .string(region)], at: CGPoint(x: 389, y: y), width: 246)
    }
    let orders: [(String, Double, String, Bool, String, CGFloat)] = [
        ("#1041", 32, "2026-11-03", true, "Acme", 41), ("#1042", 65, "2026-11-20", true, "Acme", 205), ("#1043", 120, "2026-10-12", true, "Globex", 370),
        ("#1044", 80, "2026-11-28", false, "Globex", 535), ("#1045", 40, "2026-12-09", false, "Globex", 700),
    ]
    for (title, total, day, paid, who, y) in orders {
        let order = editor.formulaNote(of: [orderID], title: title, ["total": .number(total), "placed": .string(day), "paid": .bool(paid)], at: CGPoint(x: 833, y: y), width: 215)
        shop.orders[title] = order
        editor.formulaArrow(order, try require(shop.customers[who]), of: placedID)
    }
    return shop
}

/// Spins until every answer stands.
@MainActor
func settleAnswers(_ stage: GalleryStage) {
    for _ in 0..<400 {
        stage.spin(0.02)
        if stage.editor.formulas?.isBusy != true { break }
    }
    stage.spin(0.02)
}

@MainActor
private func board(_ stage: GalleryStage) throws -> FormulaShop {
    let shop = try customerBoard(stage)
    settleAnswers(stage)
    stage.editor.selection = nil
    return shop
}

extension GalleryStage {
    /// The pointer left on a value until what it was worked out from is lit.
    fileprivate func rest(on cell: FormulaCell) throws {
        let place = try require(editor.formulaPlace(of: cell), "\(cell.slot) stands nowhere"), faces = try require(editor.formulaFaces)
        hover(at: editor.camera.toView(CGPoint(x: place.midX, y: place.midY)))
        // The rest itself, what the engine says, and the fade.
        for _ in 0..<3 {
            scheduler.advance(by: .milliseconds(200))
            spinRunLoop(until: { !faces.isWorking })
        }
        expect(!(editor.formulaLight?.marks.isEmpty ?? true), "resting on \(cell.slot) lights something")
    }
}

@MainActor
let formulaStates: [GalleryState] = [
    GalleryState("Formulas-customer-board", answers: "o-still", "the Customer board: the type's average order as its formula, each customer's as its answer after a quiet =, Initech's as `no orders`", size: boardStage) { stage in
        _ = try board(stage)
        return canvas(stage)
    },
    GalleryState("Formulas-type-rows", answers: "s-type", "type notes: a formula beside its name, under it, wrapped at words, and a field with none", size: typesStage) { stage in
        let editor = stage.editor
        editor.formulaType(formulaID(6), "Sprint", "", #"{"type": "object", "properties": {"capacity": {"type": "number"}, "points": {"type": "number", "x-canvas-formula": "sum(inside.points)"}}}"#, at: CGPoint(x: 40, y: 56), width: 250)
        editor.formulaType(formulaID(0), "Task", "", """
            {"type": "object", "properties": {"points": {"type": "number"}, "due": {"type": "string", "format": "date"}, "done": {"type": "boolean"},
              "status": {"type": "string", "x-canvas-formula": "if(due < today and not done, 'late', 'on time')"}}}
            """, at: CGPoint(x: 40, y: 256), width: 250)
        editor.formulaType(formulaID(13), "Bug", "", #"{"type": "object", "properties": {"severity": {"type": "number"}, "points": {"type": "number", "x-canvas-formula": "severity * 2"}, "done": {"type": "boolean"}}}"#, at: CGPoint(x: 40, y: 486), width: 250)
        settleAnswers(stage)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Formulas-sprint", answers: "d-red", "a sprint's board: the type notes with their formulas, tasks with the pointer on a late one's status and the values it read lit, bugs whose points are their severity doubled", size: typesStage) { stage in
        let editor = stage.editor
        let sprint = formulaID(6), task = formulaID(0), bug = formulaID(13)
        editor.formulaType(sprint, "Sprint", "", #"{"type": "object", "properties": {"capacity": {"type": "number"}, "points": {"type": "number", "x-canvas-formula": "sum(inside.points)"}}}"#, at: CGPoint(x: 40, y: 56), width: 250)
        editor.formulaType(task, "Task", "", """
            {"type": "object", "properties": {"points": {"type": "number"}, "due": {"type": "string", "format": "date"}, "done": {"type": "boolean"},
              "status": {"type": "string", "x-canvas-formula": "if(due < today and not done, 'late', 'on time')"}}}
            """, at: CGPoint(x: 40, y: 250), width: 250)
        editor.formulaType(bug, "Bug", "", #"{"type": "object", "properties": {"severity": {"type": "number"}, "points": {"type": "number", "x-canvas-formula": "severity * 2"}, "done": {"type": "boolean"}}}"#, at: CGPoint(x: 40, y: 480), width: 250)
        let fix = editor.formulaNote(of: [task], title: "Fix login", ["points": 5, "due": "2020-12-09", "done": false], at: CGPoint(x: 360, y: 60), width: 196)
        editor.formulaNote(of: [task], title: "CSV export", ["points": 3, "due": "2099-12-18", "done": false], at: CGPoint(x: 590, y: 60), width: 196)
        editor.formulaNote(of: [task], title: "Search", ["points": 8, "due": "2099-12-21", "done": false], at: CGPoint(x: 360, y: 280), width: 196)
        editor.formulaNote(of: [task], title: "Invites", ["points": 2, "due": "2020-12-08", "done": true], at: CGPoint(x: 590, y: 280), width: 196)
        editor.formulaNote(of: [bug], title: "Crash on save", ["severity": 3, "done": false], at: CGPoint(x: 360, y: 440), width: 196)
        editor.formulaNote(of: [bug], title: "Flicker", ["severity": 1, "done": false], at: CGPoint(x: 590, y: 440), width: 196)
        settleAnswers(stage)
        editor.selection = nil
        try stage.rest(on: FormulaCell(fix, "status"))
        return canvas(stage)
    },
    GalleryState("Formulas-type-slip", answers: "-", "a formula with a slip underlined wavy red where it is wrong, and one left half written, marked", size: notesStage) { stage in
        let editor = stage.editor
        editor.formulaType(customerID, "Customer", "", """
            {"type": "object", "properties": {"region": {"type": "string"},
              "average": {"type": "number", "x-canvas-formula": "avg(ordrs.total)"},
              "largest": {"type": "number", "x-canvas-draft": "max(orders.tot"}}}
            """, at: CGPoint(x: 40, y: 40), width: 250)
        settleAnswers(stage)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Formulas-notes-widths", answers: "-", "the Customer note wide and narrow: what wraps, and the name column cut", size: CGSize(width: 880, height: 360)) { stage in
        let editor = stage.editor
        editor.formulaType(customerID, "Customer", "", customerSchema, at: CGPoint(x: 3000, y: 3000))
        editor.formulaType(orderID, "Order", "", orderSchema, at: CGPoint(x: 3000, y: 3300))
        let placed = editor.formulaType(placedID, "Placed by", "", TypeSchemaProperty.starter, at: CGPoint(x: 3000, y: 3600), width: 200)
        editor.transact("Mark") { $0.update(placed) { $0[RelationshipProperty.self] = true } }
        editor.formulaArrow(orderID, placedID, text: "placed by")
        editor.formulaArrow(placedID, customerID, text: "orders")
        let narrow = editor.formulaNote(of: [customerID], title: "Acme", ["name": "Acme", "region": "West"], at: CGPoint(x: 40, y: 60), width: 170)
        let wide = editor.formulaNote(of: [customerID], title: "Globex", ["name": "Globex", "region": "East"], at: CGPoint(x: 260, y: 60), width: 420)
        for (customer, total) in [(narrow, 32.0), (narrow, 65), (wide, 120), (wide, 80)] {
            let order = editor.formulaNote(of: [orderID], ["total": .number(total)], at: CGPoint(x: 3400, y: 3000))
            editor.formulaArrow(order, customer, of: placedID)
        }
        settleAnswers(stage)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Formulas-trouble", answers: "-", "a formula with a slip: each customer waits for the type, its words faint; the type's formula underlined", size: boardStage) { stage in
        _ = try customerBoardWith(stage, formula: "avg(ordrs.total)")
        return canvas(stage)
    },
    GalleryState("Formulas-numbers", answers: "-", "the numbers of one field written one way: separators once any has five figures", size: notesStage) { stage in
        let editor = stage.editor
        editor.formulaType(formulaID(30), "Module", "", #"{"type": "object", "properties": {"files": {"type": "number"}, "lines": {"type": "number"}, "year": {"type": "number"}}}"#, at: CGPoint(x: 3000, y: 3000))
        editor.formulaNote(of: [formulaID(30)], title: "Types", ["files": 133, "lines": 28_649, "year": 2026], at: CGPoint(x: 40, y: 50), width: 250)
        editor.formulaNote(of: [formulaID(30)], title: "Canvas", ["files": 41, "lines": 8_146, "year": 2026], at: CGPoint(x: 330, y: 50), width: 250)
        settleAnswers(stage)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Formulas-zoomed-out", answers: "-", "the Customer board far out: a bar for each row, one for each formula however many lines it takes", size: boardStage) { stage in
        _ = try board(stage)
        stage.look(at: .zero, zoom: 0.3)
        return .image(stage.picture())
    },
]

@MainActor
private func customerBoardWith(_ stage: GalleryStage, formula: String) throws -> FormulaShop {
    let shop = try customerBoard(stage, formula: formula)
    settleAnswers(stage)
    stage.editor.selection = nil
    return shop
}
