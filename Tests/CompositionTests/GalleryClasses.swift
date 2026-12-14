import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import Connections
import CoreGraphics
import Draw
import Engineering
import Geometry
import LineRows
import Neighbors
import Selection
import TestKit
import TextEditing
import Titles

// Classes: a request written down its length, the states of the storyboards C1 to C3, each reached as a person reaches it: the
// line a class's method is, ⌘L's list naming what isn't there, what its Return makes and where, a drag let go on empty board, the
// request they come to, and one request followed among others by resting on its endpoint.

private let classStage = CGSize(width: 1160, height: 520)

/// The start of every state: an API of two endpoints, and more.
private let ordersAPI = #"""
    api "orders API" server: "api.shop.dev bearer" endpoints: "GET /orders/{id} → Order\nPOST /orders/{id}/refunds\nPOST /orders/{id}/cancel"
    """#

extension GalleryStage {
    /// `script` drawn, the kit on, the board looked at from a little over its top left.
    fileprivate func kit(_ script: String) throws {
        editor.turn(EngineeringKit.self, on: true)
        _ = try drawnInProcess(script, on: editor)
        let drawn = editor.document.shapes.compactMap(\.box).reduce(CGRect.null) { $0.union($1) }
        look(at: CGPoint(x: drawn.minX - 40, y: drawn.minY - 90))
        window.makeFirstResponder(canvas)
        window.settle()
    }

    fileprivate func record(_ title: String) throws -> AnyShapeRecord { try require(editor.document.shapes.first { $0[TitleProperty.self] == title }) }

    /// The caret at the end of a row's line.
    fileprivate func edit(_ title: String, _ row: String) throws {
        let record = try record(title)
        let part = try require(editor.registry.parts(of: record)?.first { $0.name == row }?.id)
        expect(try require(editor.service(LineRowsService.self)).edit(part, of: record.id, at: nil))
        window.settle()
    }

    /// ⌘L, and `words` typed.
    fileprivate func name(_ words: String) {
        window.press(Chord("l", .command))
        window.type(words)
        window.settle()
    }

    fileprivate func pictureWithPicker() throws -> NSBitmapImageRep {
        let field = try require(editor.connectPicker?.field)
        return try pictureWithList(listRows(in: field.caretListWindow), below: field.convert(field.bounds, to: nil))
    }
}

@MainActor let classStates: [GalleryState] = [
    GalleryState("Class1-typed", answers: "C1", "a class's methods typed, the caret on one, its return offered", size: classStage) { stage in
        try stage.kit(ordersAPI + "\n" + #"class "RefundsService" right of "orders API" (gap: 160) methods: "create(order, amount) → Refund\ncancel(refund)""#)
        try stage.edit("RefundsService", "cancel")
        return .image(stage.picture())
    },
    GalleryState("Class2-nothing-typed", answers: "C2", "⌘L on an endpoint with nothing typed: what could be made, after what's there", size: classStage) { stage in
        try stage.kit(ordersAPI)
        try stage.edit("orders API", "POST /orders/{id}/refunds")
        stage.name("")
        return .image(try stage.pictureWithPicker())
    },
    GalleryState("Class2-named", answers: "C2 p1", "RefundsService.create typed: nothing has that name yet", size: classStage) { stage in
        try stage.kit(ordersAPI)
        try stage.edit("orders API", "POST /orders/{id}/refunds")
        stage.name("RefundsService.create")
        return .image(try stage.pictureWithPicker())
    },
    GalleryState("Class2-made", answers: "C2 p2", "Return: the class, its method and the call, the caret on the method", size: classStage) { stage in
        try stage.kit(ordersAPI)
        try stage.edit("orders API", "POST /orders/{id}/refunds")
        stage.name("RefundsService.create")
        stage.window.pressReturn()
        stage.window.settle()
        return .image(stage.picture())
    },
    GalleryState("Class2-beside-what-is-there", answers: "C2 p4", "refunds typed on a method: an endpoint has the word, then what could be made", size: classStage) { stage in
        try stage.kit(ordersAPI + "\n" + #"class "RefundsService" right of "orders API" (gap: 160) methods: "create(order, amount) → Refund""#)
        try stage.edit("RefundsService", "create")
        stage.name("refunds")
        return .image(try stage.pictureWithPicker())
    },
    GalleryState("Class3-let-go", answers: "C3 p2", "a drag from a method's dot let go on empty board: the arrow still drawn, the list under its head", size: classStage) { stage in
        try stage.kit(ordersAPI + "\n" + #"class "RefundsService" right of "orders API" (gap: 160) methods: "create(order, amount) → Refund\ncancel(refund)""#)
        let service = try stage.record("RefundsService")
        let row = try require(stage.editor.shapeContext.geometry(of: service.id)?.parts.frames.first?.rect)
        stage.dragDot(of: row, to: CGPoint(x: row.maxX + 130, y: row.midY + 170))
        stage.window.type("SendReceiptJob.perform")
        stage.window.settle()
        return .image(try stage.pictureWithPicker())
    },
    GalleryState("Class4-chain", answers: "C2", "the request down to its tables, made by naming each", size: CGSize(width: 1500, height: 520)) { stage in
        try stage.kit(ordersAPI)
        try stage.chain()
        let api = try require(stage.record("orders API").box)
        return .image(stage.render(at: CGPoint(x: api.minX - 40, y: api.minY - 90)))
    },
    GalleryState("Class5-followed", answers: "the owner's question", "the pointer on one endpoint: its request, method to method, and nothing else its classes do", size: CGSize(width: 1830, height: 480)) { stage in
        try stage.kit(#"""
            api "orders API" server: "api.shop.dev bearer" endpoints: "GET /orders/{id} → Order\nPOST /orders/{id}/refunds\nPOST /orders/{id}/cancel"
            class "RefundsService" right of "orders API" (gap: 110) methods: "create(order, amount) → Refund\nfind(id) → Refund\ncancel(refund)"
            class "PaymentsGateway" right of "RefundsService" (gap: 120) methods: "refund(charge, cents)\nverify(payload, signature)"
            api "Stripe API" right of "PaymentsGateway" (gap: 110) server: "api.stripe.com bearer" endpoints: "POST /v1/refunds\nPOST /v1/webhook_endpoints"
            table "refunds" below "PaymentsGateway" (gap: 80) columns: "id uuid pk\norder_id uuid\namount_cents int"
            table "orders" below "RefundsService" (gap: 130) columns: "id uuid pk\nstatus text"
            edge "refunds".order_id -> "orders".id
            edge "orders API"."POST /orders/{id}/refunds" -> "RefundsService".create via: none
            edge "orders API"."GET /orders/{id}" -> "orders" channel: reads via: none
            edge "orders API"."POST /orders/{id}/cancel" -> "RefundsService".cancel via: none
            edge "RefundsService".create -> "PaymentsGateway".refund via: none
            edge "RefundsService".create -> "refunds" channel: writes via: none
            edge "PaymentsGateway".refund -> "Stripe API"."POST /v1/refunds" via: none
            edge "PaymentsGateway".verify -> "Stripe API"."POST /v1/webhook_endpoints" via: none
            """#)
        let api = try stage.record("orders API")
        let row = try require(stage.editor.registry.parts(of: api)?.first { $0.name == "POST /orders/{id}/refunds" }?.id)
        stage.hover(at: stage.viewPoint(try require(stage.editor.shapeContext.geometry(of: api.id)?.parts.frame(row)).rect.center))
        stage.spin()
        spinRunLoop(until: { stage.editor.reach?.isAsking == false })
        stage.scheduler.advance(by: .milliseconds(400))
        stage.spin()
        return .image(stage.picture())
    },
]

extension GalleryStage {
    /// From the endpoint: RefundsService.create, PaymentsGateway.refund, refunds written, a receipt job.
    fileprivate func chain() throws {
        canvas.menuPresenter = { menu, _, _ in menu.performActionForItem(at: 0) }
        try edit("orders API", "POST /orders/{id}/refunds")
        name("RefundsService.create")
        window.pressReturn()
        window.settle()
        window.type("(order, amount) -> Refund")
        name("PaymentsGateway.refund")
        window.pressReturn()
        window.settle()
        window.type("(charge)")
        for next in ["refunds", "SendReceiptJob.perform"] {
            try edit("RefundsService", "create")
            name(next)
            let rows = editor.connectPicker?.picker?.list.rows.compactMap(\.item) ?? []
            for _ in 0..<(rows.firstIndex(where: \.isAction) ?? 0) { window.press(Chord.down) }
            window.pressReturn()
            window.settle()
            spin(0.1)
        }
        editor.endEditing()
        editor.selectedShapeIDs = []
        spin(0.4)
    }

    /// The pointer onto a row, out to its right dot, and dragged from there to `point` and let go, world points.
    fileprivate func dragDot(of row: CGRect, to point: CGPoint) {
        var time: TimeInterval = 10
        func event(_ point: CGPoint, clicks: Int = 1) -> PointerEvent {
            time += 0.016
            return PointerEvent(location: editor.camera.toView(point), timestamp: time, clickCount: clicks)
        }
        let dot = CGPoint(x: row.maxX + 12 / editor.camera.zoom, y: row.midY)
        editor.pointerMoved(event(CGPoint(x: row.midX, y: row.midY), clicks: 0))
        editor.pointerMoved(event(dot, clicks: 0))
        editor.pointerDown(event(dot))
        for step in 1...8 {
            let t = CGFloat(step) / 8
            editor.pointerDragged(event(CGPoint(x: dot.x + (point.x - dot.x) * t, y: dot.y + (point.y - dot.y) * t)))
        }
        editor.pointerUp(event(point))
        window.settle()
    }
}
