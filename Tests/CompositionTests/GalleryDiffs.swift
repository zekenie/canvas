import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import CoreGraphics
import Engineering
import Geometry
import LineRows
import Selection
import TestKit
import TextEditing
import Titles

// Changes marked: the panels of "How you mark a change" (the owner's doc "Diffs in the engineering kit"), each reached as a person or
// an agent reaches it: a sign typed, a modified line edited, a row's card, the menu, a board whose rows, cards and arrows change, and an
// API of thirty-three endpoints folded to the four that do.

private let service = #"class "RefundsService" methods: "find(id) → Refund\ncreate(order) → Refund\nrefundAll(order) → Refund""#

private let thirtyThree: String = {
    var lines: [String] = []
    for (prefix, count) in [("customers", 7), ("orders", 8), ("invoices", 6), ("products", 6), ("webhooks", 4)] {
        lines.append("/\(prefix)")
        lines += ["GET /\(prefix)", "POST /\(prefix)", "GET /\(prefix)/{id}", "PATCH /\(prefix)/{id}", "DELETE /\(prefix)/{id}", "GET /\(prefix)/{id}/events", "POST /\(prefix)/{id}/archive",
                  "POST /\(prefix)/{id}/refund-all"].prefix(count)
    }
    return #"api "billing API" server: "api.shop.dev/v1 bearer" endpoints: "\#(lines.joined(separator: "\\n"))""#
}()

extension GalleryStage {
    fileprivate func board(_ script: String, zoom: CGFloat = 1) throws {
        editor.turn(EngineeringKit.self, on: true)
        _ = try drawnInProcess(script, on: editor)
        let drawn = editor.document.shapes.compactMap(\.box).reduce(CGRect.null) { $0.union($1) }
        look(at: CGPoint(x: drawn.minX - 40, y: drawn.minY - 70), zoom: zoom)
        window.makeFirstResponder(canvas)
        window.settle()
    }

    fileprivate func card(_ title: String) throws -> AnyShapeRecord { try require(editor.document.shapes.first { $0[TitleProperty.self] == title }) }

    /// The caret on row `index` of a card, at `location` of its line.
    fileprivate func edit(_ title: String, _ index: Int, at location: Int? = nil) throws {
        let record = try card(title), part = try require(editor.registry.parts(of: record))[index].id
        expect(try require(editor.service(LineRowsService.self)).edit(part, of: record.id, at: nil))
        window.settle()
        if let location { (window.firstResponder as? NSTextView)?.setSelectedRange(NSRange(location: location, length: 0)) }
    }

    fileprivate func type(_ text: String) {
        window.type(text)
        window.settle()
    }
}

@MainActor let diffStates: [GalleryState] = [
    GalleryState("Diff1-sign-typed", answers: "p1", "a method added by the sign its line starts with", size: CGSize(width: 520, height: 260)) { stage in
        try stage.board(service)
        try stage.edit("RefundsService", 0)
        stage.window.press(.return)
        stage.window.settle()
        stage.type("+ list(order) → Refund[]")
        stage.window.press(.escape)
        return .image(stage.picture())
    },
    GalleryState("Diff1-sign-being-typed", answers: "p1", "the same line before it's written", size: CGSize(width: 520, height: 260)) { stage in
        try stage.board(service)
        try stage.edit("RefundsService", 0)
        stage.window.press(.return)
        stage.window.settle()
        stage.type("- list(order) → Refund[]")
        return .image(stage.picture())
    },
    GalleryState("Diff2-line-changed", answers: "p2", "a modified method's line with the caret in it, what it said kept under it", size: CGSize(width: 520, height: 260)) { stage in
        try stage.board(service)
        try stage.edit("RefundsService", 1, at: 0)
        stage.type("~ ")
        (stage.window.firstResponder as? NSTextView)?.setSelectedRange(NSRange(location: 14, length: 0))
        stage.type(", amount, reason")
        stage.window.press(.down)
        stage.window.press(.up)
        stage.window.settle()
        return .image(stage.picture())
    },
    GalleryState("Diff3-card", "a modified method's card: its mark, and what it was", size: CGSize(width: 520, height: 420)) { stage in
        try stage.board(#"class "RefundsService" methods: "find(id) → Refund\n- create(order) → Refund\n+ create(order, reason) → Refund\nrefundAll(order)""#)
        try stage.edit("RefundsService", 1)
        stage.window.press(Chord(Key.down, .command))
        stage.window.settle()
        return .image(stage.picture())
    },
    GalleryState("Diff4-menu", answers: "p3", "the menu of a method selected", isText: true) { stage in
        try stage.board(service)
        let record = try stage.card("RefundsService"), row = try require(stage.editor.registry.parts(of: record))[2].id
        stage.editor.selectedShapeIDs = [record.id]
        stage.editor.selectItems([AnyHashable(row)], of: record.id)
        return .text(try require(stage.editor.menuForSelection(omitting: [])).outline.joined(separator: "\n"))
    },
    GalleryState("Diff5-board", answers: "the first picture", "a refunds change on a board: rows, cards and the arrows at them", size: CGSize(width: 1560, height: 760)) { stage in
        try stage.board(#"""
            api "orders API" server: "api.shop.dev/v1 bearer" endpoints: "/orders\nGET /orders/{id} → 200 Order\n+ GET /orders/{id}/refunds → 200 Refund\n- POST /orders/{id}/refunds → 201 Refund\n+ POST /orders/{id}/refunds (NewRefund) → 201 Refund\n- POST /orders/{id}/refund-all → 200"
            class "RefundsService" right of "orders API" (gap: 190) methods: "find(id) → Refund\n+ list(order) → Refund[]\n- create(order) → Refund\n+ create(order, amount, reason) → Refund\n- refundAll(order) → Refund"
            class "RefundPolicy" right of "RefundsService" (gap: 230) above "PaymentsGateway" (gap: 70) diff: added methods: "check(order, amount) → Decision\nlimit(order) → cents"
            class "PaymentsGateway" right of "RefundsService" (gap: 230) methods: "charge(card, cents) → Charge\nrefund(charge, cents)"
            table "refunds" below "PaymentsGateway" (gap: 70) columns: "id uuid pk\norder_id uuid\n+ amount_cents int\n+ reason text null\n- status text\n+ status refund_status\n- full boolean\ncreated_at timestamptz" rules: "+ check (amount_cents > 0)"
            class "LegacyRefunds" below "RefundsService" (gap: 170) diff: removed methods: "run()"
            edge "orders API"."GET /orders/{id}/refunds" -> "RefundsService".list
            edge "orders API"."POST /orders/{id}/refunds" -> "RefundsService".create
            edge "orders API"."POST /orders/{id}/refund-all" -> "RefundsService".refundAll
            edge "RefundsService".create -> "PaymentsGateway".refund
            edge "RefundsService".create -> "RefundPolicy".check
            edge "RefundsService".create -> "refunds" channel: writes
            edge "RefundsService".list -> "refunds" channel: reads
            edge "RefundsService".refundAll -> "refunds" channel: writes
            """#)
        return .image(stage.picture())
    },
    GalleryState("Diff6-folded", answers: "p5", "⌃⌘↑ on thirty-three endpoints: the four that change, each under its prefix", size: CGSize(width: 620, height: 420)) { stage in
        try stage.board(thirtyThree)
        _ = try drawnInProcess(#"api "billing API" endpoints: "+ GET /orders/{id}/refunds\n~ POST /orders/{id}/archive (Reason) → 200\n- POST /orders/{id}/refund-all\n+ POST /webhooks/{id}/ping""#, on: stage.editor)
        stage.editor.rowFolds?.fold([try stage.card("billing API").id])
        stage.window.settle()
        return .image(stage.picture())
    },
]
