import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Engineering
import Foundation
import Geometry
import LanguageModels
import LineRows
import Neighbors
import Palette
import Queries
import Selection
import ShippedTesting
import TestKit
import Titles

// One request followed from row to row, shipped: a shop's API whose POST /refunds calls Stripe's POST /v1/refunds and writes the
// refunds table, whose column keys to orders; another of its endpoints reads orders; and a note calls POST /refunds. Hovering a row
// lights its own chain and marks the rows it comes in at; the API's server line, which is the API as a whole, every row's; and the
// key is followed from refunds hovered, never from the request that writes it.

private let script = #"""
    api "Shop API" server: "api.shop.dev/v1 bearer" endpoints: "GET /orders\nPOST /refunds\nGET /health"
    api "Stripe" right of "Shop API" (gap: 200) server: "api.stripe.com bearer" endpoints: "POST /v1/charges\nPOST /v1/refunds"
    table "orders" below "Stripe" (gap: 120) columns: "id uuid pk\ntotal_cents int"
    table "refunds" below "orders" (gap: 120) columns: "id uuid pk\norder_id uuid → orders.id"
    sticky-note "Refund page" left of "Shop API" (gap: 200)
    edge "Shop API"."POST /refunds" -> "Stripe"."POST /v1/refunds" channel: calls
    edge "Shop API"."POST /refunds" -> "refunds" channel: writes
    edge "Shop API"."GET /orders" -> "orders" channel: reads
    edge "Refund page" -> "Shop API"."POST /refunds" channel: calls
    """#

/// What a hover shows, by names: each shape ringed and each arrow lit ("Shop API → refunds"), with its strength, and each row marked.
private struct Path: Equatable, CustomStringConvertible {
    var shapes: [String: Double]
    var arrows: [String: Double]
    var rows: [String: Double]

    init(_ shapes: [String: Double] = [:], arrows: [String: Double] = [:], rows: [String: Double] = [:]) {
        self.shapes = shapes
        self.arrows = arrows
        self.rows = rows
    }

    var description: String { "shapes \(shapes), arrows \(arrows), rows \(rows)" }
}

/// The request's board in the shipped editor at 100%, all of it in view, its reach settled at once when the pointer has rested.
@MainActor private final class RequestBoard {
    let h: EditorHarness
    private let pasteboard = NSPasteboard.withUniqueName()
    var editor: CanvasEditor { h.editor }

    init(_ script: String = script) throws {
        let pasteboard = pasteboard
        h = try EditorHarness { scheduler in
            CanvasEditor(registry: try ShippedPlugins.registry(pasteboard: pasteboard, model: ScriptedLanguageModel(), reach: ReachSettings(reducesMotion: { true })),
                         document: CanvasDocument(), scheduler: scheduler)
        }
        _ = try drawnInProcess(script, on: h.editor)
        h.editor.viewportDidResize(to: CGSize(width: 3000, height: 2000))
        h.editor.camera = Camera(origin: CGPoint(x: h.editor.shapeBounds.minX - 50, y: h.editor.shapeBounds.minY - 50), zoom: 1)
        h.editor.selectedShapeIDs = []
    }

    isolated deinit { pasteboard.releaseGlobally() }

    func shape(_ title: String) throws -> AnyShapeRecord { try require(editor.document.shapes.first { editor.registry.title(of: $0) == title }, title) }

    func name(_ id: ShapeID) -> String { editor.document[id].flatMap { editor.registry.title(of: $0) } ?? "?" }

    /// An arrow by the shapes it joins ("Shop API → refunds"); nil for any other shape.
    func ends(_ record: AnyShapeRecord) -> String? {
        record.typed(as: Arrow.self).map { arrow in
            [arrow.props.start, arrow.props.end].map { $0.binding.map { name($0.shapeID) } ?? "?" }.joined(separator: " → ")
        }
    }

    func part(_ name: String, of title: String) throws -> PartAddress {
        let record = try shape(title)
        return PartAddress(record.id, part: try require(editor.registry.parts(of: record)?.first { $0.name == name }, name).id)
    }

    /// Where a row is on screen; with none named, the line that is the shape as a whole (an API's server), else the shape's middle (a
    /// table's is on a column, which is read with it).
    func point(_ title: String, _ row: String?) throws -> CGPoint {
        let geometry = try require(editor.shapeContext.geometry(of: try shape(title).id))
        let rect = if let row { try require(geometry.parts.frame(try require(try part(row, of: title).part))).rect } else { geometry.line ?? geometry.bounds }
        return editor.camera.toView(CGPoint(x: rect.midX, y: rect.midY))
    }

    /// The pointer moved onto a row (or the shape as a whole) and at rest there, and what shows.
    func hover(_ title: String, _ row: String? = nil) throws -> Path {
        h.move(to: try point(title, row))
        return rest()
    }

    func rest() -> Path {
        h.wait(0)
        spinRunLoop(until: { editor.reach?.isAsking == false })
        h.wait(150)
        return shown
    }

    /// What the canvas outlines in the lights' colors.
    var shown: Path {
        var path = Path()
        for group in editor.outlines.tinted {
            let strength = Double((((group.width ?? 2) - 1) / 2.5 * 40).rounded() / 40)
            for id in group.shapes {
                if let arrow = editor.document[id].flatMap(ends) {
                    path.arrows[arrow] = strength
                } else {
                    path.shapes[name(id)] = strength
                }
            }
            // A row's is in how opaque its color is on its shape's paper: half at none, all of it at 1.
            let alpha = NSColor.resolved(in: NSAppearance(named: .aqua)!) { group.color }.alphaComponent
            for row in group.parts {
                let part = editor.document[row.shape].flatMap { record in editor.registry.parts(of: record)?.first { $0.id == row.part } }
                path.rows["\(name(row.shape)) \(part?.name ?? "?")"] = Double(((alpha * 2 - 1) * 40).rounded() / 40)
            }
        }
        return path
    }
}

@MainActor let requestPathShippedTests = Suite("One request, row to row, shipped", [
    test("hovering an endpoint lights its own chain and marks the row it calls; another endpoint, its own; and the server line, the whole API's") {
        let board = try RequestBoard()
        let refund = try board.hover("Shop API", "POST /refunds")
        expectEqual(board.editor.reach?.subject, try board.part("POST /refunds", of: "Shop API"))
        expectEqual(refund, Path(["Stripe": 1, "refunds": 1], arrows: ["Shop API → Stripe": 1, "Shop API → refunds": 1], rows: ["Stripe POST /v1/refunds": 1]),
                    "not orders, which refunds keys to and another endpoint reads")
        expect(board.editor.reach?.dims == true)
        expectEqual(board.editor.outlines.dim?.focus[try board.shape("orders").id], nil, "orders recedes")
        expectEqual(try board.hover("Shop API", "GET /orders"), Path(["orders": 1], arrows: ["Shop API → orders": 1]))
        expectEqual(try board.hover("Shop API", "GET /health"), Path(), "an endpoint that does nothing yet")
        expectEqual(try board.hover("Shop API"), Path(["Stripe": 1, "refunds": 1, "orders": 1],
                                                      arrows: ["Shop API → Stripe": 1, "Shop API → refunds": 1, "Shop API → orders": 1],
                                                      rows: ["Stripe POST /v1/refunds": 1]))
        expectEqual(board.editor.reach?.subject, PartAddress(try board.shape("Shop API").id))
    },
    test("hovering what calls the endpoint goes on from that endpoint alone; and refunds hovered goes on to orders by its key") {
        let board = try RequestBoard()
        expectEqual(try board.hover("Refund page"), Path(["Shop API": 1, "Stripe": 0.3, "refunds": 0.3],
                                                         arrows: ["Refund page → Shop API": 1, "Shop API → Stripe": 0.3, "Shop API → refunds": 0.3],
                                                         rows: ["Shop API POST /refunds": 1, "Stripe POST /v1/refunds": 0.3]))
        expectEqual(try board.hover("refunds"), Path(["orders": 1], arrows: ["refunds → orders": 1]))
        expectEqual(try board.hover("refunds", "order_id"), Path(["orders": 1], arrows: ["refunds → orders": 1]), "a column is its table")
        expectEqual(board.editor.hoveredRow, nil)
        expectEqual(try board.hover("orders"), Path())
        // An arrow leads to the row it ends at, and on from there.
        let call = try require(board.editor.document.shapes.first { board.ends($0) == "Refund page → Shop API" })
        board.editor.hovered = call.id
        expectEqual(board.rest(), Path(["Shop API": 1, "Stripe": 0.3, "refunds": 0.3], arrows: ["Shop API → Stripe": 0.3, "Shop API → refunds": 0.3],
                                       rows: ["Shop API POST /refunds": 1, "Stripe POST /v1/refunds": 0.3]))
    },
    test("⌥ the same of what comes in: who calls a row, what writes a table and who asks for that, and what reads orders or keys to it") {
        let board = try RequestBoard()
        board.h.hold(.option)
        expectEqual(try board.hover("Stripe", "POST /v1/refunds"), Path(["Shop API": 1, "Refund page": 0.6],
                                                                        arrows: ["Shop API → Stripe": 1, "Refund page → Shop API": 0.6], rows: ["Shop API POST /refunds": 1]))
        expectEqual(try board.hover("Stripe", "POST /v1/charges"), Path(), "nothing calls it")
        expectEqual(try board.hover("Stripe"), try board.hover("Stripe", "POST /v1/refunds"), "all that calls Stripe calls that")
        expectEqual(try board.hover("Shop API", "POST /refunds"), Path(["Refund page": 1], arrows: ["Refund page → Shop API": 1]))
        expectEqual(try board.hover("Shop API", "GET /orders"), Path())
        expectEqual(try board.hover("Shop API", "GET /health"), Path())
        expectEqual(try board.hover("Shop API"), Path(["Refund page": 1], arrows: ["Refund page → Shop API": 1]), "whatever calls any of its endpoints")
        expectEqual(try board.hover("refunds"), Path(["Shop API": 1, "Refund page": 0.6], arrows: ["Shop API → refunds": 1, "Refund page → Shop API": 0.6],
                                                     rows: ["Shop API POST /refunds": 1]))
        expectEqual(try board.hover("orders"), Path(["refunds": 1, "Shop API": 1, "Refund page": 0.35],
                                                    arrows: ["refunds → orders": 1, "Shop API → orders": 1, "Shop API → refunds": 0.6, "Refund page → Shop API": 0.35],
                                                    rows: ["Shop API GET /orders": 1, "Shop API POST /refunds": 0.6]))
    },
    test("X keeps an endpoint's chain lit while the board is looked over, and by the keys an endpoint selected is pinned as its row; the pill away from it is named by it, and ⇧X selects the row again") {
        let board = try RequestBoard()
        let h = board.h, editor = board.editor, pin = try require(editor.pin), refund = try board.part("POST /refunds", of: "Shop API")
        let lit = try board.hover("Shop API", "POST /refunds")
        expect(h.key("x"))
        expectEqual(pin.pinned, refund)
        // What's shown besides the pin's own ring and row.
        @MainActor func shown() -> Path {
            var path = board.shown
            path.shapes["Shop API"] = nil
            path.rows["Shop API POST /refunds"] = nil
            return path
        }
        expectEqual(shown(), lit)
        _ = try board.hover("Shop API", "GET /orders")
        expectEqual(shown(), lit, "another row of the same API lights nothing of its own")
        _ = try board.hover("orders")
        expectEqual(shown(), lit)
        h.escape()
        expectEqual(pin.pinned, nil)
        h.wait(400)

        h.move(to: CGPoint(x: 2990, y: 1990))
        h.wait(400)
        editor.selectedShapeIDs = [refund.shape]
        editor.selectItems([AnyHashable(try require(refund.part))], of: refund.shape)
        expect(h.key("x"))
        _ = board.rest()
        expectEqual(pin.pinned, refund)
        expectEqual(shown(), lit)
        editor.selectedShapeIDs = []
        editor.camera.origin.x += 1500
        let mark = try require(pin.mark)
        expectEqual(mark.name, try require(editor.accessibleName(of: refund)))
        expect(mark.name.contains("POST /refunds"), mark.name)
        h.hold(.shift)
        expect(h.key("x"))
        h.hold([])
        h.wait(600)
        expectEqual(editor.selectedItems?.ids, [AnyHashable(try require(refund.part))])
        expectEqual(pin.mark, nil)
        h.escape()
        expectEqual(editor.selectedItems, nil, "the row first")
        expectEqual(pin.pinned, refund)
        h.escape()
        expectEqual(pin.pinned, nil)
        expectEqual(editor.selectedShapeIDs, [refund.shape])
    },
    test("the words follow a request as the hover does") {
        let board = try RequestBoard()
        let queries = try require(board.editor.queries)
        @MainActor func matched(_ text: String) throws -> Set<String> {
            let answer = try awaitResult { await queries.matches([QueryMatchRequest(text)]) }
            return Set(try answer[0].get().ids.map { board.name($0) })
        }
        let refund = try board.part("POST /refunds", of: "Shop API")
        let row = "#\(refund.shape)::part(\(try require(refund.part)))"
        expectEqual(try matched(":downstream-of(\(row), arrow)"), ["Stripe", "refunds"])
        expectEqual(try matched(#":downstream-of("Shop API", arrow)"#), ["Stripe", "refunds", "orders"])
        expectEqual(try matched(#":downstream-of("Refund page", arrow)"#), ["Shop API", "Stripe", "refunds"])
        expectEqual(try matched(#":downstream-of("refunds", arrow)"#), ["orders"])
        expectEqual(try matched(":upstream-of(\(row), arrow)"), ["Refund page"])
    },
    test("through classes, from method to method: the endpoint's request alone, not what else a class it goes through does; a class called as a whole goes on by all its methods; and the words the same") {
        let board = try RequestBoard(#"""
            api "orders API" endpoints: "GET /orders/{id}\nPOST /orders/{id}/refunds"
            class "RefundsService" right of "orders API" (gap: 200) methods: "create(order)\nfind(id)"
            class "PaymentsGateway" right of "RefundsService" (gap: 200) methods: "refund(charge)\nverify(payload)"
            class "Audit" below "PaymentsGateway" (gap: 90) methods: "record(event)"
            api "Stripe API" right of "PaymentsGateway" (gap: 200) endpoints: "POST /v1/refunds\nPOST /v1/webhooks"
            table "refunds" below "Stripe API" (gap: 90) columns: "id uuid pk\norder_id uuid"
            table "orders" below "refunds" (gap: 90) columns: "id uuid pk"
            edge "refunds".order_id -> "orders".id
            edge "orders API"."POST /orders/{id}/refunds" -> "RefundsService".create via: none
            edge "orders API"."GET /orders/{id}" -> "RefundsService".find via: none
            edge "RefundsService".create -> "PaymentsGateway".refund via: none
            edge "RefundsService".create -> "refunds" channel: writes via: none
            edge "RefundsService".create -> "Audit" via: none
            edge "RefundsService".find -> "orders" channel: reads via: none
            edge "PaymentsGateway".refund -> "Stripe API"."POST /v1/refunds" via: none
            edge "PaymentsGateway".verify -> "Stripe API"."POST /v1/webhooks" via: none
            edge "Audit".record -> "orders" channel: reads via: none
            """#)
        // The refund: its service's one method, what that calls, and the table, whose key to orders isn't the request's. The audit is
        // called as a whole, so its method's read of orders is.
        let refund = try board.hover("orders API", "POST /orders/{id}/refunds")
        expectEqual(Set(refund.shapes.keys), ["RefundsService", "PaymentsGateway", "refunds", "Audit", "Stripe API", "orders"])
        expectEqual(refund.rows.keys.sorted(), ["PaymentsGateway refund", "RefundsService create", "Stripe API POST /v1/refunds"])
        expect(refund.arrows["refunds → orders"] == nil && refund.arrows["Audit → orders"] != nil, "\(refund)")
        expect(refund.shapes["RefundsService"]! > refund.shapes["PaymentsGateway"]! && refund.shapes["PaymentsGateway"]! > refund.shapes["Stripe API"]!, "each step fainter: \(refund)")
        // The read beside it: two shapes.
        expectEqual(try board.hover("orders API", "GET /orders/{id}").shapes.keys.sorted(), ["RefundsService", "orders"])
        // From a method in the middle, on from there; and back up it.
        expectEqual(try board.hover("PaymentsGateway", "refund").shapes.keys.sorted(), ["Stripe API"])
        board.h.hold(.option)
        expectEqual(Set(try board.hover("PaymentsGateway", "refund").rows.keys), ["RefundsService create", "orders API POST /orders/{id}/refunds"])
        expectEqual(try board.hover("PaymentsGateway", "verify").shapes, [:])
        board.h.hold([])
        // As a whole, at its strip: all its methods do.
        expectEqual(try board.hover("PaymentsGateway").rows.keys.sorted(), ["Stripe API POST /v1/refunds", "Stripe API POST /v1/webhooks"])
        let queries = try require(board.editor.queries), row = try board.part("POST /orders/{id}/refunds", of: "orders API")
        let answer = try awaitResult { await queries.matches([QueryMatchRequest(":downstream-of(#\(row.shape)::part(\(try require(row.part))), arrow)")]) }
        expectEqual(Set(try answer[0].get().ids.map { board.name($0) }), Set(refund.shapes.keys))
    },
    test("zoomed out to skeletons an API is hovered as a whole; a path prefix closed over the row under a still pointer too, and an endpoint on its own is its row anywhere") {
        let board = try RequestBoard(#"""
            api "Shop API" server: "api.shop.dev/v1 bearer" endpoints: "/orders\nGET /orders\nPOST /orders\n/refunds\nPOST /refunds"
            table "refunds" right of "Shop API" (gap: 200) columns: "id uuid pk"
            table "orders" below "refunds" (gap: 120) columns: "id uuid pk"
            edge "Shop API"."POST /refunds" -> "refunds" channel: writes
            edge "Shop API"."GET /orders" -> "orders" channel: reads
            """#)
        let editor = board.editor, api = try board.shape("Shop API").id, row = try board.part("GET /orders", of: "Shop API")
        expectEqual(try board.hover("Shop API", "GET /orders"), Path(["orders": 1], arrows: ["Shop API → orders": 1]))
        expectEqual(editor.hoveredRow, row)
        expectEqual(try board.hover("Shop API", "/orders").shapes, ["orders": 1, "refunds": 1], "a prefix heads its endpoints: the whole API")
        // Closed with the pointer where its first endpoint was: the next prefix is there now.
        _ = try board.hover("Shop API", "GET /orders")
        let header = try require(try board.part("/orders", of: "Shop API").part)
        try require(editor.rowFolds).setClosed(true, header: header, of: api)
        expectEqual(editor.hoveredRow, nil)
        expectEqual(board.rest().shapes, ["orders": 1, "refunds": 1])
        editor.rowFolds?.setClosed(false, header: header, of: api)
        expectEqual(editor.hoveredRow, row)
        _ = board.rest()
        // At 30% there is no row to aim at.
        let spot = editor.camera.toWorld(try board.point("Shop API", "GET /orders"))
        editor.camera = Camera(origin: CGPoint(x: editor.shapeBounds.minX - 50, y: editor.shapeBounds.minY - 50), zoom: 0.3)
        board.h.move(to: editor.camera.toView(spot))
        expectEqual(board.rest().shapes, ["orders": 1, "refunds": 1])
        expectEqual(editor.reach?.subject, PartAddress(api))
        expectEqual(board.shown.rows, [:])

        // One endpoint, a shape of its own, calling the API's refund.
        editor.add(StandaloneEndpoint(frame: CGRect(x: 0, y: 900, width: 420, height: 44), endpoint: Endpoint(method: "POST", path: "/checkout", name: "Checkout")))
        _ = try drawnInProcess(#"edge "Checkout"."POST /checkout" -> "Shop API"."POST /refunds" channel: calls"#, on: editor)
        editor.camera = Camera(origin: CGPoint(x: editor.shapeBounds.minX - 50, y: editor.shapeBounds.minY - 50), zoom: 1)
        expectEqual(try board.hover("Checkout"), Path(["Shop API": 1, "refunds": 0.6], arrows: ["Checkout → Shop API": 1, "Shop API → refunds": 0.6],
                                                      rows: ["Shop API POST /refunds": 1]))
        expectEqual(editor.hoveredRow, nil, "all of it is its row")
    },
    test("a request through rows closed prefixes hide is lit along the one line drawn for them, both ways; that line hovered follows every request it stands for; and opened under the pointer, each its own") {
        let board = try RequestBoard(#"""
            sticky-note "Refund page"
            api "Shop API" right of "Refund page" (gap: 200) endpoints: "GET /health\n/refunds\nPOST /refunds\nPATCH /refunds/{id}"
            api "Stripe" right of "Shop API" (gap: 240) endpoints: "GET /v1/balance\n/v1/refunds\nPOST /v1/refunds\nPATCH /v1/refunds/{id}"
            table "charges" right of "Stripe" (gap: 240) columns: "id uuid pk"
            table "changes" below "charges" (gap: 120) columns: "id uuid pk"
            edge "Refund page" -> "Shop API"."PATCH /refunds/{id}" channel: calls
            edge "Shop API"."POST /refunds" -> "Stripe"."POST /v1/refunds" channel: calls
            edge "Shop API"."PATCH /refunds/{id}" -> "Stripe"."PATCH /v1/refunds/{id}" channel: calls
            edge "Stripe"."POST /v1/refunds" -> "charges" channel: writes
            edge "Stripe"."PATCH /v1/refunds/{id}" -> "changes" channel: writes
            """#)
        let editor = board.editor, shop = try board.shape("Shop API").id, stripe = try board.shape("Stripe").id
        let refunds = [try board.part("POST /refunds", of: "Shop API").part, try board.part("PATCH /refunds/{id}", of: "Shop API").part]
        let arrows = editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }
        let post = try require(arrows.first { $0.props.start.binding?.part == refunds[0] }).id
        let patch = try require(arrows.first { $0.props.start.binding?.part == refunds[1] }).id
        @MainActor func litCalls() -> Set<ShapeID> { Set(editor.outlines.tinted.flatMap(\.shapes)).intersection([post, patch]) }
        _ = try board.hover("Refund page")
        expectEqual(litCalls(), [patch], "each its own line")
        let folds = try require(editor.rowFolds)
        let heads = [(shop, try require(try board.part("/refunds", of: "Shop API").part)), (stripe, try require(try board.part("/v1/refunds", of: "Stripe").part))]
        @MainActor func close(_ isClosed: Bool) { for (shape, header) in heads { folds.setClosed(isClosed, header: header, of: shape) } }
        close(true)
        let lead = try require([post, patch].first { editor.shapeContext.geometry(of: $0)?.isHidden == false })
        expect([post, patch].contains { editor.shapeContext.geometry(of: $0)?.isHidden == true }, "the two are one line")
        expectEqual(editor.shapesDrawnByOthers, [lead == post ? patch : post: lead])
        // The pointer hasn't moved: asked again, a moment after, as the lines are drawn otherwise.
        _ = board.rest()
        expectEqual(board.rest().shapes.keys.sorted(), ["Shop API", "Stripe", "changes"], "its own request, not the other the line stands for")
        expectEqual(litCalls(), [lead])
        expect(editor.outlines.dim?.focus[lead] != nil, "nor does the line recede")
        board.h.hold(.option)
        expectEqual(try board.hover("changes").shapes.keys.sorted(), ["Refund page", "Shop API", "Stripe"])
        expectEqual(litCalls(), [lead])
        board.h.hold([])
        editor.hovered = lead
        expectEqual(board.rest().shapes.keys.sorted(), ["Stripe", "changes", "charges"], "both requests")
        // Opened, what the pointer is on is one call.
        close(false)
        _ = board.rest()
        expectEqual(board.rest().shapes.keys.sorted(), lead == post ? ["Stripe", "charges"] : ["Stripe", "changes"])
        _ = try board.hover("Refund page")
        expectEqual(litCalls(), [patch])
        expectEqual(editor.shapesDrawnByOthers, [:])
    },
    // Which rows stand alone is said twice: on the main actor by the kind (`PartName.standsAlone`), for the pointer, the pickers and
    // the pills, and off it for queries and the reach (`registrar.queryPartNames`' `standAlone`).
    test("every shipped kind with rows says which stand alone alike on the main actor and for queries") {
        let registry = try ShippedPlugins.registry(model: ScriptedLanguageModel()), vocabulary = QueryVocabulary(registry: registry)
        var alone: [ShapeKind: Set<Bool>] = [:]
        for kind in registry.partedKinds {
            let shape = try require(try exampleShapes(of: kind, in: registry).first)
            let parts = try require(registry.parts(of: shape))
            expect(!parts.isEmpty, "\(kind)'s example has rows")
            if kind != StandaloneEndpoint.kind { expectEqual(vocabulary.standsAlone(part: PartID(), of: shape) ?? false, false, "\(kind): a row it hasn't") }
            for part in parts {
                expectEqual(vocabulary.standsAlone(part: part.id, of: shape) ?? false, part.standsAlone, "\(kind): \(part.name)")
                alone[kind, default: []].insert(part.standsAlone)
            }
        }
        expectEqual(alone[API.kind], [true, false], "endpoints do, and the prefixes over them don't")
        expectEqual(alone[StandaloneEndpoint.kind], [true])
        expectEqual(alone[CodeClass.kind], [true], "every method does")
        expectEqual(alone[DatabaseTable.kind], [false])
    },
])
