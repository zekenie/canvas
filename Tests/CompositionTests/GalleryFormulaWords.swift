import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import DetailPanel
import Foundation
import LanguageModels
import Mentions
import Selection
import StickyNotes
import TestKit
import Types

// A type's words that ask for a value worked out, and the field with its formula the model writes for them: the states of one
// track, added to `galleryStates` (GalleryTypesLook.swift) as `formulaWordsStates`. The board is the Customer board's types: Order,
// Placed by (a relationship type) and Customer, whose row of orders is `orders`. The model is the stage's scripted one.

private let formulaWordsStage = CGSize(width: 1_000, height: 420)
private let customerFields = #"{"type": "object", "properties": {"name": {"type": "string"}, "region": {"type": "string", "enum": ["East", "West"]}}}"#
private let customerWithFormula = #"""
{
  "type": "object",
  "properties": {
    "name": {"type": "string"},
    "region": {"type": "string", "enum": ["East", "West"]},
    "averageOrder": {"title": "average order", "type": "number", "x-canvas-formula": "avg(orders.total)"}
  }
}
"""#
private let orderFields = #"{"type": "object", "properties": {"total": {"type": "number"}, "placed": {"type": "string", "format": "date"}, "paid": {"type": "boolean"}}}"#

/// The Order, Placed by and Customer types in a line, the arrows between them, the customer's row of orders named `orders`.
@MainActor
private func customerBoard(_ stage: GalleryStage, words: String) -> ShapeID {
    let editor = stage.editor
    let order = editor.addTypeNote(orderFields, text: MentionText(plain: "An order: its total, the day it was placed and whether it is paid"), title: "Order",
                                   frame: CGRect(x: 40, y: 50, width: 260, height: 200))
    let placedBy = editor.addTypeNote(TypeSchemaProperty.starter, title: "Placed by", frame: CGRect(x: 340, y: 50, width: 160, height: 120))
    editor.transact("Mark") { $0.update(placedBy) { $0[RelationshipProperty.self] = true } }
    let customer = editor.addTypeNote(customerFields, text: MentionText(plain: words), title: "Customer", frame: CGRect(x: 540, y: 50, width: 340, height: 220))
    editor.galleryArrow(order, placedBy)
    let orders = editor.galleryArrow(placedBy, customer)
    editor.transact("Name") { $0.update(orders, as: Arrow.self) { $0.props.text = MentionText(plain: "orders") } }
    editor.selection = nil
    stage.look(at: .zero)
    return customer
}

/// Words the person wrote, committed, and the model's answer landed.
@MainActor
private func writeWords(_ stage: GalleryStage, _ customer: ShapeID, _ words: String, answer: String) {
    stage.model.queue(answer)
    stage.editor.transact("Words") { $0.update(customer, as: StickyNote.self) { $0.props.text = MentionText(plain: words) } }
    stage.editor.typeSync?.commit(customer)
    spinRunLoop(until: {
        guard let sync = stage.editor.typeSync else { return true }
        if case .updating = sync.status(of: customer) { return false }
        return !sync.isWaiting(customer)
    })
    stage.spin(0.1)
}

private let askedWords = "A customer: its name, its region, and the average total of its orders"

@MainActor
let formulaWordsStates: [GalleryState] = [
    GalleryState("FormulaWords-p1-words", "the Customer type's words, which ask for the average total of its orders: the board's three types, the row `orders` between them, the type's fields name and region",
                 size: formulaWordsStage) { stage in
        let customer = customerBoard(stage, words: "A customer: its name and region")
        stage.editor.transact("Words") { $0.update(customer, as: StickyNote.self) { $0.props.text = MentionText(plain: askedWords) } }
        return .image(stage.render(at: .zero))
    },
    GalleryState("FormulaWords-p2-written", "the answer landed: the Customer type's Schema tab holds `averageOrder`, a number whose `x-canvas-formula` is `avg(orders.total)`, with name and region before it and the names the formula means kept aside in `$formulas`",
                 size: formulaWordsStage) { stage in
        let customer = customerBoard(stage, words: "A customer: its name and region")
        writeWords(stage, customer, askedWords, answer: customerWithFormula)
        guard stage.editor.schemaText(customer)?.contains("\"x-canvas-formula\": \"avg(orders.total)\"") == true else { throw GalleryFailure("the field has its formula") }
        return .image(try stage.panelPicture(of: customer, tab: .of(TypeSchemaTab.self), size: CGSize(width: 900, height: 300)))
    },
]
