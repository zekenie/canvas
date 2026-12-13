import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Locking
import Mentions
import Selection
import StickyNotes
import TestKit
import Titles
import Types

// What the panel and the cards say of formulas: the states of one track, added to `galleryStates` (GalleryTypesLook.swift) as
// `panelFormulaStates`, files `PanelFormulas-*`. The Customer board's Acme and Initech (the answer of a type's formula, typed over, a
// formula of a shape's own, one with a slip), and a note of no type with values of its own, in the panel and in the card of a
// shape's values.

private let panelSize = CGSize(width: 320, height: 420)
private let cardStage = CGSize(width: 640, height: 400)

@MainActor
private func acme(_ stage: GalleryStage) throws -> ShapeID {
    let shop = try customerBoard(stage)
    settleAnswers(stage)
    return try require(shop.customers["Acme"])
}

/// A note of no type with two values and a formula of its own, away from the board's types.
@MainActor
private func trip(_ stage: GalleryStage) throws -> ShapeID {
    let editor = stage.editor
    let note = editor.add(StickyNote(frame: CGRect(x: 40, y: 50, width: 300, height: 120), text: MentionText(plain: "Berlin to Prague")), title: "Trip")
    let writer = try require(editor.fieldWriter)
    writer.addValue(HeldValue(typed: 1480), named: "cost", to: note)
    writer.addValue(HeldValue(typed: "Dana"), named: "booked by", to: note)
    writer.addValue(HeldValue(formula: KeptFormula(FormulaText("cost * 2"))), named: "total", to: note)
    settleAnswers(stage)
    return note
}

/// A note of a type with a formula of each kind.
@MainActor
private func sprint(_ stage: GalleryStage) throws -> ShapeID {
    let type = ShapeID()
    stage.editor.addTypeNote("""
    {"type": "object", "properties": {
      "points": {"type": "number"},
      "doubled": {"type": "number", "x-canvas-formula": "points * 2"},
      "starts": {"type": "string", "format": "date"},
      "ends": {"type": "string", "format": "date", "x-canvas-formula": "starts + 14"},
      "isLarge": {"type": "boolean", "x-canvas-formula": "points > 3"},
      "size": {"enum": ["small", "large"], "x-canvas-formula": "if(points > 3, \\\"large\\\", \\\"small\\\")"},
      "says": {"type": "string", "x-canvas-formula": "if(points > 3, \\\"Two weeks of it\\\", \\\"A week of it\\\")"},
      "label": {"type": "string"}}}
    """, text: MentionText(plain: "A sprint"), title: "Sprint", frame: CGRect(x: 400, y: 40, width: 200, height: 160), id: type)
    let note = stage.addInstance("Sprint 12", of: [type]), writer = try require(stage.editor.fieldWriter)
    writer.set(4, at: FieldPath(field: "points"), of: note)
    writer.set("2026-11-03", at: FieldPath(field: "starts"), of: note)
    settleAnswers(stage)
    return note
}

/// The card of a shape's values, hung from the top of its note.
@MainActor
private func openCard(_ stage: GalleryStage, of shape: ShapeID) throws {
    let frame = try require(stage.editor.frame(inFile: shape))
    let request = FieldCardRequest(shape: shape, target: .shape, mode: .values, isReadOnly: false, rowRect: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: 24),
                                   closed: {}, tabbedOut: { _ in })
    guard stage.editor.fieldCards?.open(request) == true else { throw GalleryFailure("the card of the shape's values opens") }
}

@MainActor let panelFormulaStates: [GalleryState] = [
    GalleryState("PanelFormulas-answer", "Acme's Types tab: the Customer row, then Fields: name, region and `average order`, worked out, a quiet `=` and 48.5 in the box, its formula under it, `avg(orders.total)`") { stage in
        .image(try stage.panelPicture(of: try acme(stage), size: panelSize))
    },
    GalleryState("PanelFormulas-nothing", "Initech has no orders: `average order` says `= no orders`, quiet") { stage in
        let shop = try customerBoard(stage)
        settleAnswers(stage)
        return .image(try stage.panelPicture(of: try require(shop.customers["Initech"]), size: panelSize))
    },
    GalleryState("PanelFormulas-typed-over", "Acme's average order typed over with 50: the 50 in the box, what the type said, 48.5, struck out after it, the type's formula still under it") { stage in
        let id = try acme(stage)
        try require(stage.editor.fieldWriter).set(50, at: FieldPath(field: "averageOrder"), of: id)
        settleAnswers(stage)
        return .image(try stage.panelPicture(of: id, size: panelSize))
    },
    GalleryState("PanelFormulas-own", "a formula of Acme's own, `max(orders.total)`: the answer 65 in the box and the formula in a box of its own under it, for this shape alone") { stage in
        let id = try acme(stage)
        try require(stage.editor.fieldWriter).writeOwnFormula("max(orders.total)", ofValue: "averageOrder", on: id, isDone: false)
        settleAnswers(stage)
        return .image(try stage.panelPicture(of: id, size: panelSize))
    },
    GalleryState("PanelFormulas-slip", "an own formula that doesn't read, `max(ordrs.total)`: kept as a draft, the name nothing is called underlined, what is wrong said under it, and the answer of the type's formula goes on") { stage in
        let id = try acme(stage)
        try require(stage.editor.fieldWriter).writeOwnFormula("max(ordrs.total)", ofValue: "averageOrder", on: id, isDone: false)
        settleAnswers(stage)
        return .image(try stage.panelPicture(of: id, size: panelSize))
    },
    GalleryState("PanelFormulas-no-type", "a note of no type with values of its own: the Fields section, `cost`, `booked by`, `total` worked out with its formula under it, a minus after each, and `add value` last") { stage in
        .image(try stage.panelPicture(of: try trip(stage), size: CGSize(width: 320, height: 330)))
    },
    GalleryState("PanelFormulas-card-no-type", "the card of the same note's values: a line each, the answer after a quiet `=`, the formula on a line under it, and `add value` last", size: cardStage) { stage in
        let note = try trip(stage)
        try openCard(stage, of: note)
        return .image(stage.render(at: .zero))
    },
    GalleryState("PanelFormulas-card-typed-over", "the card of Acme's values with the average order typed over: 50, the 48.5 struck out after it, the type's formula under it", size: cardStage) { stage in
        let id = try acme(stage)
        try require(stage.editor.fieldWriter).set(50, at: FieldPath(field: "averageOrder"), of: id)
        settleAnswers(stage)
        try openCard(stage, of: id)
        return .image(stage.render(at: CGPoint(x: 280, y: 60)))
    },
    GalleryState("PanelFormulas-kinds", "formulas that fill each kind of value of a Sprint: a number, a day, a yes or no, a choice, words; beside them values that are typed") { stage in
        .image(try stage.panelPicture(of: try sprint(stage), size: CGSize(width: 320, height: 640)))
    },
    GalleryState("PanelFormulas-kinds-narrow", "the same with each typed over, in the panel at its narrowest: no value cut for the answer it stands over") { stage in
        let id = try sprint(stage), writer = try require(stage.editor.fieldWriter)
        for (key, value) in [("doubled", 1_250_000 as JSONValue), ("ends", "2026-12-01"), ("isLarge", false), ("size", "small"), ("says", "Not as it was planned")] {
            writer.set(value, at: FieldPath(field: key), of: id)
        }
        settleAnswers(stage)
        return .image(try stage.panelPicture(of: id, size: CGSize(width: 248, height: 720)))
    },
    GalleryState("PanelFormulas-no-type-narrow", "the note of no type at the panel's narrowest, with a long name, a long formula, one with a slip and a value with no name yet") { stage in
        let id = try trip(stage), writer = try require(stage.editor.fieldWriter)
        writer.addValue(HeldValue(typed: "The night train, with a sleeper for two"), named: "way of getting there", to: id)
        writer.writeOwnFormula("if(cost > 1000, round(cost * 1.21 / 2), cost)", ofValue: "each", on: id, isDone: true)
        writer.writeOwnFormula("csot / 3", ofValue: "third", on: id, isDone: true)
        writer.put([id: HeldValue(formula: KeptFormula(draft: "cost / 4"))], as: "")
        settleAnswers(stage)
        return .image(try stage.panelPicture(of: id, size: CGSize(width: 248, height: 640)))
    },
    GalleryState("PanelFormulas-locked", "the note of no type locked: its answers and formulas dim, no minus to press, no line that adds a value") { stage in
        let id = try trip(stage)
        stage.editor.transact("Lock") { $0.update(id) { $0[LockedProperty.self] = true } }
        settleAnswers(stage)
        return .image(try stage.panelPicture(of: id, size: CGSize(width: 320, height: 330)))
    },
    GalleryState("PanelFormulas-no-type-card-slip", "the card of the note of no type with a formula with a slip: the name waved, what is wrong in words under it", size: cardStage) { stage in
        let id = try trip(stage)
        try require(stage.editor.fieldWriter).writeOwnFormula("csot / 3", ofValue: "third", on: id, isDone: true)
        settleAnswers(stage)
        try openCard(stage, of: id)
        return .image(stage.render(at: .zero))
    },
    GalleryState("PanelFormulas-plain", "Globex' Customer fields with no formula in them and no value of its own: as they are, and `add value` last") { stage in
        let id = ShapeID()
        stage.editor.addTypeNote(#"{"type": "object", "properties": {"name": {"type": "string"}, "region": {"type": "string"}, "seats": {"type": "number"}}}"#,
                                 text: MentionText(plain: "A customer"), title: "Customer", frame: CGRect(x: 400, y: 40, width: 200, height: 120), id: id)
        let note = stage.addInstance("Globex", of: [id])
        stage.editor.fieldWriter?.set("Globex", at: FieldPath(field: "name"), of: note)
        settleAnswers(stage)
        return .image(try stage.panelPicture(of: note, size: panelSize))
    },
]
