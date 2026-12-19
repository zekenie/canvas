import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Foundation
import Formulas
import Mentions
import Selection
import StickyNotes
import TestKit
import Titles
import Types

// The gallery's states for a note's rows of values it has of its own: a note of no type with its values and a formula or two (the trip),
// a draft and a value with no name yet, a plain note that says nothing of one, the line that adds the next after a value, what is typed over a type's formula with the answer
// struck out beside it and the type saying how many, a type's rows beside a sprint's and bugs' notes, and a note made a type. Added to
// `galleryStates` (GalleryTypesLook.swift) as `ownValueStates`.

private let tripStage = CGSize(width: 1_000, height: 440)
private let noteStage = CGSize(width: 330, height: 230)

private func ownID(_ n: Int) -> ShapeID {
    ShapeID(UUID(uuidString: String(format: "0E5B2A%02X-0000-4000-8000-0000000000%02X", n, n))!)
}

private let ownCustomer = ownID(7), ownOrder = ownID(5), ownPlaced = ownID(1)

extension CanvasEditor {
    /// A note of no type saying `words`, `width` wide at `origin`.
    @discardableResult
    fileprivate func plainNote(_ words: String, at origin: CGPoint, width: CGFloat = 210, height: CGFloat = 130) -> ShapeID {
        let note = ShapeRecord(id: ShapeID(), StickyNote(frame: CGRect(origin: origin, size: CGSize(width: width, height: height)), text: MentionText(plain: words), givenHeight: height))
        let record = AnyShapeRecord(note)
        transact { $0.insert(record) }
        return record.id
    }

    /// Gives a shape values of its own, formulas and drafts, in this order; a draft with no name has `""`.
    fileprivate func hold(_ id: ShapeID, _ values: [(String, JSONValue)] = [], formulas texts: [(String, String)] = [], drafts: [(String, String)] = []) throws {
        let writer = try require(fieldWriter)
        for (name, value) in values { writer.addValue(HeldValue(typed: value), named: name, to: id) }
        for (name, text) in texts {
            let key = try require(formulas).key(of: try require(shape(inFile: id)))
            let bound = try require(formulas).bound(FormulaText(text, order: .labelsFirst), for: key)
            writer.addValue(HeldValue(formula: KeptFormula(bound)), named: name, to: id)
        }
        for (name, text) in drafts {
            if name.isEmpty { writer.put([id: HeldValue(formula: KeptFormula(draft: text))], as: "") } else { writer.addValue(HeldValue(formula: KeptFormula(draft: text)), named: name, to: id) }
        }
    }
}

@MainActor
private func settleOwn(_ stage: GalleryStage) {
    for _ in 0..<400 {
        stage.spin(0.02)
        if stage.editor.formulas?.isBusy != true { break }
    }
    stage.spin(0.02)
}

/// The trip: what each costs, their total and the share of each of four.
@MainActor
private func trip(_ stage: GalleryStage) throws -> (total: ShapeID, each: ShapeID, insurance: ShapeID) {
    let editor = stage.editor
    var spent: [ShapeID] = []
    for (place, (name, cost)) in [("Flights", 1480.0), ("Hotel", 420), ("Food", 240), ("Insurance", 180)].enumerated() {
        let note = editor.plainNote(name, at: CGPoint(x: 40, y: 20 + 100 * CGFloat(place)), width: 200, height: 90)
        try editor.hold(note, [("cost", .number(cost))])
        spent.append(note)
    }
    let total = editor.plainNote("Total", at: CGPoint(x: 360, y: 110), width: 250, height: 120)
    let each = editor.plainNote("Each of us", at: CGPoint(x: 720, y: 110), width: 250, height: 120)
    for note in spent { editor.formulaArrow(note, total) }
    editor.formulaArrow(total, each)
    try editor.hold(total, formulas: [("cost", "sum(incoming.cost)"), ("tax", "cost / 5")])
    try editor.hold(each, formulas: [("cost", "incoming.cost / 4")])
    settleOwn(stage)
    editor.selection = nil
    return (total, each, try require(spent.last))
}

/// The Customer board with Acme and Globex saying something of their own over what the type's formula says.
@MainActor
private func customers(_ stage: GalleryStage, typeOver: Bool) throws {
    let editor = stage.editor
    let schema = #"{"type": "object", "properties": {"name": {"type": "string"}, "region": {"enum": ["East", "West"]}, "averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}}}"#
    editor.formulaType(ownCustomer, "Customer", "A customer has a name and a region, and the average total of its orders.", schema, at: CGPoint(x: 37, y: 85), width: 246)
    editor.formulaType(ownOrder, "Order", "An order has a total, the day it was placed, and whether it's paid.",
                       #"{"type": "object", "properties": {"total": {"type": "number"}, "placed": {"type": "string", "format": "date"}, "paid": {"type": "boolean"}}}"#,
                       at: CGPoint(x: 37, y: 544), width: 246)
    let placed = editor.formulaType(ownPlaced, "Placed by", "", TypeSchemaProperty.starter, at: CGPoint(x: 52, y: 337), width: 200)
    editor.transact("Mark") { $0.update(placed) { $0[RelationshipProperty.self] = true } }
    editor.formulaArrow(ownOrder, ownPlaced, text: "placed by")
    editor.formulaArrow(ownPlaced, ownCustomer, text: "orders")
    var customers: [String: ShapeID] = [:]
    for (name, region, y) in [("Acme", "West", 148.0), ("Globex", "East", 478), ("Initech", "West", 678)] {
        customers[name] = editor.formulaNote(of: [ownCustomer], title: name, ["name": .string(name), "region": .string(region)], at: CGPoint(x: 389, y: y), width: 246)
    }
    let orders: [(String, Double, String, Bool, String, CGFloat)] = [
        ("#1041", 32, "2026-11-03", true, "Acme", 41), ("#1042", 65, "2026-11-20", true, "Acme", 205), ("#1043", 110, "2026-10-12", true, "Globex", 370),
        ("#1044", 70, "2026-11-28", false, "Globex", 535), ("#1045", 60, "2026-12-09", false, "Globex", 700),
    ]
    for (title, total, day, paid, who, y) in orders {
        let order = editor.formulaNote(of: [ownOrder], title: title, ["total": .number(total), "placed": .string(day), "paid": .bool(paid)], at: CGPoint(x: 833, y: y), width: 215)
        editor.formulaArrow(order, try require(customers[who]), of: ownPlaced)
    }
    settleOwn(stage)
    if typeOver {
        let writer = try require(editor.fieldWriter), acme = try require(customers["Acme"])
        writer.setFormula(writer.bound(FormulaText("max(orders.total)", order: .labelsFirst), on: acme), of: acme, "averageOrder")
        writer.put([try require(customers["Globex"]): HeldValue(typed: 90)], as: "averageOrder")
        settleOwn(stage)
    }
    editor.selection = nil
}

/// A note of a type with a formula, with a number typed over it: the note in the picture, or the type, and the other out of it.
@MainActor
private func overNote(_ stage: GalleryStage, showingType: Bool = false) throws -> ShapeID {
    let editor = stage.editor
    let schema = #"{"type": "object", "properties": {"hours": {"type": "number"}, "total": {"type": "number", "x-canvas-formula": "hours * 24"}}}"#
    editor.formulaType(ownCustomer, "Stay", "A stay has hours and what it comes to.", schema, at: CGPoint(x: showingType ? 60 : 900, y: 40), width: 246)
    let note = editor.formulaNote(of: [ownCustomer], title: nil, ["hours": 3], at: CGPoint(x: showingType ? 900 : 60, y: 40), width: 210)
    settleOwn(stage)
    try require(editor.fieldWriter).put([note: HeldValue(typed: 90)], as: "total")
    settleOwn(stage)
    return note
}

/// Tab, so many times.
@MainActor
private func walk(_ stage: GalleryStage, _ times: Int) throws {
    for _ in 0..<times { stage.window.press(.tab) }
    stage.spin(0.02)
}

@MainActor
let ownValueStates: [GalleryState] = [
    GalleryState("Own-trip", answers: "c-n-two", "the trip, notes of no type: what each costs, the total as its cost and its tax worked out, and each one's share", size: tripStage) { stage in
        _ = try trip(stage)
        return canvas(stage)
    },
    GalleryState("Own-note", answers: "where (a note)", "a note of no type with one value worked out: a quiet = and the answer, under its words", size: noteStage) { stage in
        let editor = stage.editor
        let total = editor.plainNote("Total", at: CGPoint(x: 60, y: 40), width: 210)
        try editor.hold(total, formulas: [("cost", "1480 + 780")])
        settleOwn(stage)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Own-plain", answers: "-", "a note with no values, selected, the pointer on it: nothing is said of one", size: noteStage) { stage in
        let note = stage.editor.plainNote("Insurance", at: CGPoint(x: 60, y: 40), width: 210)
        stage.editor.selection = note
        _ = canvas(stage)
        stage.hover(at: stage.viewPoint(CGPoint(x: 110, y: 100)))
        return .image(stage.picture())
    },
    GalleryState("Own-plain-edited", answers: "-", "the same being edited: its words, and nothing under them", size: noteStage) { stage in
        let note = stage.editor.plainNote("Insurance", at: CGPoint(x: 60, y: 40), width: 210)
        _ = try stage.edit(note)
        return canvas(stage)
    },
    GalleryState("Own-plus", answers: "new-row (add value)", "the pointer on the value a note has: the line that adds the next stands under it, faint", size: noteStage) { stage in
        let note = stage.editor.plainNote("Insurance", at: CGPoint(x: 60, y: 40), width: 210)
        try stage.editor.hold(note, [("cost", 180)])
        stage.editor.selection = nil
        _ = canvas(stage)
        let value = try require(stage.editor.formulaPlace(of: FormulaCell(note, "cost")))
        stage.hover(at: stage.viewPoint(CGPoint(x: value.midX, y: value.midY)))
        return .image(stage.picture())
    },
    GalleryState("Own-plus-focus", answers: "new-row (add value)", "the same being edited, with the keyboard on the line that adds a value", size: noteStage) { stage in
        let note = stage.editor.plainNote("Insurance", at: CGPoint(x: 60, y: 40), width: 210)
        try stage.editor.hold(note, [("cost", 180)])
        _ = try stage.edit(note)
        try walk(stage, 3)
        return canvas(stage)
    },
    GalleryState("Own-name-focus", answers: "-", "a note being edited with the keyboard on a value's name, and the line that adds one under its rows", size: noteStage) { stage in
        let note = stage.editor.plainNote("Insurance", at: CGPoint(x: 60, y: 40), width: 210)
        try stage.editor.hold(note, [("cost", 180), ("nights", 3)])
        _ = try stage.edit(note)
        try walk(stage, 1)
        return canvas(stage)
    },
    GalleryState("Own-typing", answers: "-", "a value being typed in its field", size: noteStage) { stage in
        let note = stage.editor.plainNote("Insurance", at: CGPoint(x: 60, y: 40), width: 210)
        try stage.editor.hold(note, [("cost", 180), ("nights", 3)])
        _ = try stage.edit(note)
        try walk(stage, 2)
        return canvas(stage)
    },
    GalleryState("Own-empty", answers: "-", "a note with nothing in it, edited: blank, as it is put down", size: noteStage) { stage in
        let note = stage.editor.plainNote("", at: CGPoint(x: 60, y: 40), width: 210)
        _ = try stage.edit(note)
        return canvas(stage)
    },
    GalleryState("Own-covered-typing", answers: "-", "a value typed over a type's formula, its field open: what the formula comes to stays, struck out, clear of the field", size: noteStage) { stage in
        let note = try overNote(stage)
        _ = try stage.edit(note)
        try walk(stage, 2)
        return canvas(stage)
    },
    GalleryState("Own-covered-focus", answers: "-", "the same with the keyboard on the struck-out answer", size: noteStage) { stage in
        let note = try overNote(stage)
        _ = try stage.edit(note)
        try walk(stage, 3)
        return canvas(stage)
    },
    GalleryState("Own-type-edited", answers: "-", "a type being edited: the keyboard on how many are typed over, and the line that adds a field", size: CGSize(width: 400, height: 260)) { stage in
        _ = try overNote(stage, showingType: true)
        _ = try stage.edit(ownCustomer)
        try walk(stage, 1)
        return canvas(stage)
    },
    GalleryState("Own-type-written", answers: "-", "the room a type's row has for a field of three lines open over its formula", size: CGSize(width: 400, height: 300)) { stage in
        _ = try overNote(stage, showingType: true)
        stage.editor.formulaLight?.writing = FormulaWriting(FormulaCell(ownCustomer, "total", .formula), height: 60)
        stage.editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Own-left", answers: "c-n-left", "a value with no name yet: `name` in amber, dotted, and what was typed after it", size: noteStage) { stage in
        let editor = stage.editor
        let note = editor.plainNote("Insurance", at: CGPoint(x: 60, y: 40), width: 210)
        try editor.hold(note, drafts: [("", "180")])
        settleOwn(stage)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Own-draft", answers: "-", "a formula left half written, its = marked and what is wrong underlined, under a value and a worked-out one", size: noteStage) { stage in
        let editor = stage.editor
        let note = editor.plainNote("Rooms", at: CGPoint(x: 60, y: 40), width: 210)
        try editor.hold(note, [("nights", 3)], formulas: [("hours", "nights * 24")], drafts: [("later", "nights +")])
        settleOwn(stage)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Own-over", answers: "d-own", "the Customer board: Acme has a formula of its own and Globex a number typed, each with what the type's formula comes to struck out beside it, and the type says 2 typed over", size: CGSize(width: 1_092, height: 844)) { stage in
        try customers(stage, typeOver: true)
        return canvas(stage)
    },
    GalleryState("Own-over-none", answers: "d-own (before)", "the same board before anything is typed over: no count, no struck-out answer", size: CGSize(width: 1_092, height: 844)) { stage in
        try customers(stage, typeOver: false)
        return canvas(stage)
    },
    GalleryState("Own-made-type", answers: "-", "the Insurance note made a type: its values are fields, the cost a Number and the tax a formula", size: noteStage) { stage in
        let editor = stage.editor
        let note = editor.plainNote("Insurance", at: CGPoint(x: 60, y: 40), width: 210)
        try editor.hold(note, [("cost", 180)], formulas: [("tax", "cost / 5")])
        editor.makeType(note)
        settleOwn(stage)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Own-many", answers: "-", "eleven values: eight rows and the fold that holds the rest", size: CGSize(width: 330, height: 480)) { stage in
        let editor = stage.editor
        let note = editor.plainNote("Many", at: CGPoint(x: 60, y: 20), width: 210, height: 130)
        try editor.hold(note, (1...11).map { ("value\($0)", .number(Double($0))) })
        settleOwn(stage)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Own-zoomed-out", answers: "-", "the trip far out: a bar for each row", size: tripStage) { stage in
        _ = try trip(stage)
        stage.look(at: .zero, zoom: 0.3)
        return .image(stage.picture())
    },
]
