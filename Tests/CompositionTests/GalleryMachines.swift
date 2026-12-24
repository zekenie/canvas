import AppKit
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import Connections
import CoreGraphics
import Engineering
import Selection
import TestKit
import TextEditing
import Titles

// State machines: an order's life drawn as states, its start, its moves and its ends; the same from a table's status by Create States; ⌘L
// naming the next one; one being typed; what is to change, marked; and zoomed out.

private let machineStage = CGSize(width: 1240, height: 510)

private let service = #"class "RefundsService" size: 300x methods: "create(order, amount) → Refund""#

private let life = #"""
    frame "Life of an order" below "RefundsService" (gap: normal) size: 1140x380
    state "pending" inside "Life of an order" top-left (gap: 72) start: true text: "No money yet"
    state "paid" in "Life of an order" right of "pending" (gap: wide) text: "Card charged"
    state "shipped" in "Life of an order" right of "paid" (gap: wide) text: "With the courier"
    state "delivered" in "Life of an order" right of "shipped" (gap: wide)
    state "refunded" in "Life of an order" below "paid" (gap: 100)
    edge "pending" -> "paid" text: "card clears"
    edge "paid" -> "shipped" text: "leaves us"
    edge "shipped" -> "delivered" text: "signed for"
    edge "paid" -> "refunded" text: "@[\"RefundsService\".create]"
    """#

extension GalleryStage {
    /// `scripts` drawn, each on what the one before left, the kit on, looked at from a little over the top left of the frame, or of it all.
    fileprivate func machine(_ scripts: String..., zoom: CGFloat = 1) throws {
        editor.turn(EngineeringKit.self, on: true)
        for script in scripts { _ = try drawnInProcess(script, on: editor) }
        show(zoom: zoom)
    }

    fileprivate func show(zoom: CGFloat = 1) {
        let shapes = editor.document.shapes
        let drawn = (shapes.first { $0.kind == "frame" }.map { [$0] } ?? Array(shapes)).compactMap(\.box).reduce(CGRect.null) { $0.union($1) }
        look(at: CGPoint(x: drawn.minX - 50 / zoom, y: drawn.minY - 70 / zoom), zoom: zoom)
        window.makeFirstResponder(canvas)
        window.settle()
    }

    fileprivate func state(_ title: String) throws -> ShapeID { try require(editor.document.shapes.first { $0[TitleProperty.self] == title }).id }
}

@MainActor let machineStates: [GalleryState] = [
    GalleryState("Machine1-life", answers: "the owner's ask", "an order's life: its start, its moves, one made by a method, and its two ends", size: machineStage) { stage in
        try stage.machine(service, life)
        return .image(stage.picture())
    },
    GalleryState("Machine2-from-a-column", answers: "Create States", "a table's status made states in a frame beside it, nothing joined yet", size: CGSize(width: 1300, height: 420)) { stage in
        try stage.machine(#"table "orders" columns: "id uuid pk\nstatus order_status default 'pending'\ntotal_cents int\ncheck (status in ('pending', 'paid', 'shipped', 'void'))""#)
        stage.editor.createStates(of: [try stage.state("orders")])
        stage.editor.selectedShapeIDs = []
        let table = try require(stage.editor.document[try stage.state("orders")]?.box)
        stage.look(at: CGPoint(x: table.minX - 40, y: table.minY - 90))
        return .image(stage.picture())
    },
    GalleryState("Machine3-next", answers: "⌘L", "paid selected and shipped typed: the next state, first", size: machineStage) { stage in
        try stage.machine(#"state "pending" start: true\nstate "paid" right of "pending" (gap: wide)\nedge "pending" -> "paid""#.replacingOccurrences(of: "\\n", with: "\n"))
        stage.editor.selectedShapeIDs = [try stage.state("paid")]
        stage.window.press(Chord("l", .command))
        stage.window.type("shipped")
        stage.window.settle()
        let field = try require(stage.editor.connectPicker?.field)
        return .image(try stage.pictureWithList(stage.listRows(in: field.caretListWindow), below: field.convert(field.bounds, to: nil)))
    },
    GalleryState("Machine4-typed", answers: "edited", "a state typed in, the caret in its words", size: machineStage) { stage in
        try stage.machine(service, life)
        let paid = try stage.state("paid")
        stage.editor.selectedShapeIDs = [paid]
        stage.editor.beginEditing(paid)
        stage.window.settle()
        return .image(stage.picture())
    },
    GalleryState("Machine5-marked", answers: "changes marked", "a state to be added with its moves, one to go, one modified, and an end selected", size: machineStage) { stage in
        try stage.machine(service, life, #"""
            state "packed" in "Life of an order" below "shipped" (gap: 100) diff: added
            state "refunded" diff: removed
            state "shipped" diff: modified
            edge "shipped" -> "packed"
            """#)
        stage.editor.selectedShapeIDs = [try stage.state("delivered")]
        return .image(stage.picture())
    },
    GalleryState("Machine6-zoomed-out", answers: "zoomed out", "at 30%, skeletons", size: CGSize(width: 500, height: 260)) { stage in
        try stage.machine(service, life, zoom: 0.3)
        return .image(stage.picture())
    },
]
