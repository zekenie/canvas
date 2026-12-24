import AppKit
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import CoreGraphics
import Draw
import Engineering
import Geometry
import LineRows
import TestKit
import TextEditing
import Titles
import Types

// The engineering kit's types: at rest among the cards that name them, some of it marked as a change; its first minute (a new one, a field
// typed with what its type may be); a type a method names that is not there yet; a field's card; and zoomed out.

private let typeStage = CGSize(width: 1160, height: 620)

private let desk = #"""
    class "OrderDesk" methods: "place(order: Order, options: PlaceOptions) → Receipt\nrefund(receipt: Receipt)\nrecent() → Receipt[]"
    data-type "PlaceOptions" below "OrderDesk" (gap: 90) left level with "OrderDesk" fields: "copies? number ≤ 9 = 2\nwrapping? object\n.paper \"plain\" | \"fancy\"\n.price number ≥ 1 = 5\ngift? boolean = false"
    data-type "Receipt" right of "PlaceOptions" (gap: 60) top level with "PlaceOptions" fields: "// What a customer is given for an order\nid uuid\norder Order\nseller string\nlines string[]\ntaxes? Record<string, number>\npaidAt Date"
    table "receipts" right of "OrderDesk" (gap: 200) top level with "OrderDesk" columns: "id uuid pk\norder_id uuid\nseller text\npaid_at timestamptz"
    data-type "Order" right of "Receipt" (gap: 60) top level with "Receipt" fields: "id uuid\ntotal number ≥ 0\nstatus \"open\" | \"paid\" | \"sent\""
    edge "OrderDesk".place -> "receipts" channel: writes
    edge "OrderDesk".recent -> "receipts" channel: reads
    """#

extension GalleryStage {
    fileprivate func types(_ script: String) throws {
        editor.turn(EngineeringKit.self, on: true)
        if !script.isEmpty { _ = try drawnInProcess(script, on: editor) }
        let drawn = editor.document.shapes.compactMap(\.box).reduce(CGRect.null) { $0.union($1) }
        if !drawn.isNull { look(at: CGPoint(x: drawn.minX - 40, y: drawn.minY - 70)) }
        window.makeFirstResponder(canvas)
        window.settle()
    }

    fileprivate func edit(_ title: String, _ row: String) throws {
        let record = try require(editor.document.shapes.first { $0[TitleProperty.self] == title })
        let part = try require(editor.registry.parts(of: record)?.first { $0.name == row }?.id)
        expect(try require(editor.service(LineRowsService.self)).edit(part, of: record.id, at: nil))
        window.settle()
    }

    fileprivate func pictureWithOffers() throws -> NSBitmapImageRep {
        let field = try require(canvas.descendants(LineRowsView.self).first?.field)
        return try pictureWithList(listRows(in: field.caretListWindow), below: field.convert(field.bounds, to: nil))
    }
}

@MainActor let typeCardStates: [GalleryState] = [
    GalleryState("TypeCard1-rest", answers: "the owner's board", "types among the cards that name them", size: typeStage) { stage in
        try stage.types(desk)
        return .image(stage.picture())
    },
    GalleryState("TypeCard2-change", answers: "the owner's board", "a change said on them: one added whole, and rows that come, go and change", size: typeStage) { stage in
        try stage.types(desk)
        _ = try drawnInProcess(#"""
            data-type "Receipt" diff: added
            class "OrderDesk" methods: "+ refund(receipt: Receipt)\n+ recent() → Receipt[]"
            data-type "Order" fields: "- total number ≥ 0\n+ price Money\n~ status \"open\" | \"paid\" | \"sent\" | \"lost\""
            """#, on: stage.editor)
        return .image(stage.picture())
    },
    GalleryState("TypeCard3-new", answers: "first minute", "/type Order: its first line, waiting", size: CGSize(width: 520, height: 260)) { stage in
        try stage.types("")
        stage.window.press(Chord("/"))
        stage.window.type("type Order")
        stage.window.pressReturn()
        stage.window.settle()
        return .image(stage.picture())
    },
    GalleryState("TypeCard4-typed", answers: "first minute", "a field typed: what its type may be", size: CGSize(width: 520, height: 420)) { stage in
        try stage.types(#"data-type "Order" fields: "id uuid\naddress object\n.city string\ntotal number ≥ 0 = 0""#)
        try stage.edit("Order", "total")
        stage.window.pressReturn()
        stage.window.type("status s")
        stage.window.settle()
        return .image(try stage.pictureWithOffers())
    },
    GalleryState("TypeCard5-new-from-method", answers: "first minute", "a name no type has yet, in a method", size: CGSize(width: 640, height: 300)) { stage in
        try stage.types(#"class "RefundsService" methods: "find(id)\ncreate""#)
        try stage.edit("RefundsService", "create")
        stage.window.type("(order: NewRefund")
        stage.window.settle()
        return .image(try stage.pictureWithOffers())
    },
    GalleryState("TypeCard6-far", answers: "the owner's board", "zoomed out", size: CGSize(width: 520, height: 260)) { stage in
        try stage.types(desk)
        return .image(stage.render(at: CGPoint(x: stage.editor.shapeBounds.minX - 60, y: stage.editor.shapeBounds.minY - 120), zoom: 0.3))
    },
]
