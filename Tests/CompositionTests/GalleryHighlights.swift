import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import CoreGraphics
import Find
import Foundation
import Geometry
import Highlights
import Selection
import TestKit
import Titles
import Topology

// `canvas highlight` as it looks, moment by moment, on a made-up shop: what each style draws round a card, over a row, over words, along an
// arrow, and at the view's edge. Files `Highlight-*`; a film is one picture of several moments, left to right.

/// What the shop's region holds.
private let fulfilment: Set<String> = ["ShippingJob", "shipments", "Courier", "Warehouse"]

/// A made-up shop: its clients, APIs, classes and tables, and a region, each at its place.
private let shop: [(statement: String, at: CGRect)] = [
    (#"sticky-note "Web shop" text: "Browse, buy, and see your orders""#, CGRect(x: -855, y: -115, width: 200, height: 120)),
    (#"sticky-note "Mobile app" text: "The same, on a phone""#, CGRect(x: -855, y: 65, width: 200, height: 120)),
    (#"sticky-note "Support desk" color: green text: "Where refunds are asked for and approved""#, CGRect(x: -855, y: 605, width: 200, height: 120)),
    (#"api "Shop API" server: "api.shop.dev bearer" endpoints: "GET /products\nPOST /orders\nGET /orders/{id}\nPOST /orders/{id}/cancel\nPOST /refunds""#, CGRect(x: -485, y: -115, width: 420, height: 174)),
    (#"api "Admin API" server: "admin.shop.dev bearer" endpoints: "GET /refunds\nPOST /refunds/{id}/approve\nPATCH /products/{id}""#, CGRect(x: -485, y: 309, width: 420, height: 126)),
    (#"api "Stripe hooks" server: "hooks.shop.dev" endpoints: "POST /stripe""#, CGRect(x: -485, y: 635, width: 420, height: 78)),
    (#"class "CatalogService" methods: "list(filter)\nupdate(product)""#, CGRect(x: 155, y: -115, width: 260, height: 78)),
    (#"class "OrdersService" methods: "place(cart)\nget(order)\ncancel(order)""#, CGRect(x: 155, y: 53, width: 260, height: 102)),
    (#"class "RefundsService" methods: "create(order, amount)\napprove(refund)\nsettle(refund)""#, CGRect(x: 155, y: 245, width: 260, height: 102)),
    (#"class "PaymentsService" methods: "charge(order)\nrefund(payment)""#, CGRect(x: 155, y: 437, width: 260, height: 78)),
    (#"class "StockService" methods: "reserve(order)\nrelease(order)""#, CGRect(x: 155, y: 605, width: 260, height: 78)),
    (#"table "products" columns: "id uuid pk\ntitle text\nprice_cents int\nstock int""#, CGRect(x: 675, y: -115, width: 260, height: 116)),
    (#"table "orders" columns: "id uuid pk\ncustomer_id uuid\nstatus text\ntotal_cents int\nplaced_at timestamptz""#, CGRect(x: 675, y: 91, width: 260, height: 140)),
    (#"table "refunds" columns: "id uuid pk\npayment_id uuid\namount_cents int\nstatus text\napproved_by text?""#, CGRect(x: 675, y: 321, width: 260, height: 140)),
    (#"table "payments" columns: "id uuid pk\norder_id uuid\nstripe_id text\namount_cents int""#, CGRect(x: 675, y: 551, width: 260, height: 116)),
    (#"table "customers" columns: "id uuid pk\nemail text\nname text""#, CGRect(x: 1135, y: -115, width: 260, height: 92)),
    (#"table "order_lines" columns: "id uuid pk\norder_id uuid\nproduct_id uuid\nquantity int""#, CGRect(x: 1135, y: 77, width: 260, height: 116)),
    (#"class "NotifyJob" methods: "orderPlaced(order)\nrefundSettled(refund)""#, CGRect(x: 1135, y: 303, width: 260, height: 78)),
    (#"api "Stripe" server: "api.stripe.com" endpoints: "POST /v1/charges\nPOST /v1/refunds""#, CGRect(x: 155, y: 813, width: 420, height: 102)),
    (#"api "Mailer" server: "api.mail.dev" endpoints: "POST /send""#, CGRect(x: 1595, y: 303, width: 420, height: 78)),
    (#"frame "Fulfilment""#, CGRect(x: 1095, y: 471, width: 960, height: 430)),
    (#"class "ShippingJob" methods: "dispatch(order)\ntrack(shipment)""#, CGRect(x: 1135, y: 511, width: 260, height: 78)),
    (#"table "shipments" columns: "id uuid pk\norder_id uuid\ntracking text""#, CGRect(x: 1135, y: 689, width: 260, height: 92)),
    (#"api "Courier" server: "api.courier.dev" endpoints: "POST /shipments\nGET /shipments/{id}""#, CGRect(x: 1595, y: 511, width: 420, height: 102)),
    (#"subboard "Warehouse""#, CGRect(x: 1675, y: 655, width: 240, height: 160)),
    (#"sticky-note "Partial refunds" color: yellow text: "A refund may be for part of an order, within 30 days of delivery. More than one is fine, as long as they add up to no more than was paid.""#, CGRect(x: 1595, y: -115, width: 240, height: 150)),
    (#"sticky-note "Restock first" color: pink text: "Stock goes back when the parcel is scanned in, not when the refund is approved.""#, CGRect(x: 1595, y: 95, width: 240, height: 130)),
]

private let shopEdges = #"""
edge "Web shop" -> "Shop API"."GET /products" channel: calls
edge "Mobile app" -> "Shop API"."POST /orders" channel: calls
edge "Support desk" -> "Admin API"."GET /refunds" channel: calls
edge "Shop API"."GET /products" -> "CatalogService".list channel: calls
edge "Shop API"."POST /orders" -> "OrdersService".place channel: calls
edge "Shop API"."GET /orders/{id}" -> "OrdersService".get channel: calls
edge "Shop API"."POST /orders/{id}/cancel" -> "OrdersService".cancel channel: calls
edge "Shop API"."POST /refunds" -> "RefundsService".create channel: calls
edge "Admin API"."POST /refunds/{id}/approve" -> "RefundsService".approve channel: calls
edge "Admin API"."PATCH /products/{id}" -> "CatalogService".update channel: calls
edge "Stripe hooks"."POST /stripe" -> "RefundsService".settle channel: calls
edge "CatalogService".list -> "products" channel: reads
edge "CatalogService".update -> "products" channel: writes
edge "OrdersService".place -> "orders" channel: writes
edge "OrdersService".get -> "orders" channel: reads
edge "OrdersService".cancel -> "RefundsService".create channel: calls
edge "RefundsService".create -> "refunds" channel: writes
edge "RefundsService".approve -> "PaymentsService".refund channel: calls
edge "RefundsService".settle -> "refunds" channel: writes
edge "PaymentsService".charge -> "payments" channel: writes
edge "PaymentsService".refund -> "Stripe"."POST /v1/refunds" channel: calls
edge "StockService".reserve -> "products" channel: writes
edge "order_lines".product_id -> "products".id
edge "orders".customer_id -> "customers".id
edge "order_lines".order_id -> "orders".id
edge "payments".order_id -> "orders".id
edge "refunds".payment_id -> "payments".id
edge "NotifyJob".refundSettled -> "Mailer"."POST /send" channel: calls
edge "shipments".order_id -> "orders".id
edge "ShippingJob".dispatch -> "Courier"."POST /shipments" channel: calls
edge "ShippingJob".dispatch -> "shipments" channel: writes
"""#

extension GalleryStage {
    /// The shop, drawn as an agent draws it, each thing where it belongs.
    func drawShop() throws {
        // One a line below the last: a script says where things are by each other.
        var script = "", last: String?
        for (statement, _) in shop {
            let title = statement.split(separator: "\"")[1]
            script += statement + (last.map { " below \"\($0)\" (gap: 400)" } ?? "") + "\n"
            last = String(title)
        }
        try run(script)
        let places = Dictionary(uniqueKeysWithValues: shop.map { (String($0.statement.split(separator: "\"")[1]), $0.at) })
        let titled = editor.document.shapes.compactMap { record in record[TitleProperty.self].map { (record.id, $0) } }
        editor.transact("Place") { transaction in
            for (id, title) in titled { if let place = places[title] { transaction.update(id) { $0.box = place } } }
            let region = titled.first { $0.1 == "Fulfilment" }?.0
            for (id, title) in titled where fulfilment.contains(title) { transaction.setContainer(id, to: region) }
        }
        try run(shopEdges)
        canvas.showsMinimap = true
        editor.setOnScreen(true)
        settlePills()
    }

    /// The camera so `title` is in the middle.
    func center(on title: String, zoom: CGFloat = 1) throws {
        let box = try require(editor.file.record(try shape(title))?.box)
        look(at: CGPoint(x: box.midX - size.width / 2 / zoom, y: box.midY - size.height / 2 / zoom), zoom: zoom)
    }

    /// The arrow from one shape to another, by the channel it is on.
    func arrow(_ from: String, _ to: String) throws -> HighlightTarget {
        let (a, b) = (try shape(from), try shape(to))
        let edge = try require(editor.topology?.edges(of: a).first { [$0.source, $0.target] == [a, b] }, "no arrow from \(from) to \(to)")
        return HighlightTarget(edge.carrier)
    }

    func words(_ said: String, on title: String) throws -> HighlightTarget {
        HighlightTarget(try shape(title), .words(try require(editor.findWords(said, on: try shape(title)), "\(title) doesn't say \(said)")))
    }

    func point(at targets: [HighlightTarget], style: HighlightStyle = .marker, say: String? = nil) throws {
        try require(editor.highlights).show(Highlight(targets, style: style, words: say))
    }

    /// The view as it stands `after` this long.
    func still(after: Int = 1800) -> GalleryOutput {
        scheduler.advance(by: .milliseconds(after))
        return .image(picture())
    }

    /// Several moments of what `body` begins, `since` it began in milliseconds, as one picture: `across` in a row, each `part` of the view.
    func film(_ moments: [Int], across: Int = 3, part: CGRect? = nil, scale: CGFloat = 1, _ body: () throws -> Void) throws -> NSBitmapImageRep {
        try body()
        var now = 0, pictures: [NSBitmapImageRep] = []
        for moment in moments {
            scheduler.advance(by: .milliseconds(moment - now))
            now = moment
            pictures.append(picture())
        }
        return montage(pictures, labels: moments.map { "\($0) ms" }, across: across, part: part ?? CGRect(origin: .zero, size: size), scale: scale)
    }

    /// Pictures of the view side by side, each with its label.
    func montage(_ pictures: [NSBitmapImageRep], labels: [String], across: Int, part: CGRect, scale: CGFloat) -> NSBitmapImageRep {
        let gap: CGFloat = 8, cell = CGSize(width: part.width * scale, height: part.height * scale), down = (pictures.count + across - 1) / across
        let whole = CGSize(width: CGFloat(across) * (cell.width + gap) + gap, height: CGFloat(down) * (cell.height + gap) + gap)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(whole.width), pixelsHigh: Int(whole.height), bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        guard let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return rep }
        let cg = graphics.cgContext
        cg.interpolationQuality = .high
        cg.setFillColor(NSColor.gray.cgColor)
        cg.fill(CGRect(origin: .zero, size: whole))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        for (index, picture) in pictures.enumerated() {
            let at = CGRect(x: gap + CGFloat(index % across) * (cell.width + gap), y: whole.height - CGFloat(index / across + 1) * (cell.height + gap), width: cell.width, height: cell.height)
            let pixels = CGRect(x: part.minX * 2, y: part.minY * 2, width: part.width * 2, height: part.height * 2)
            if let image = picture.cgImage?.cropping(to: pixels) { cg.draw(image, in: at) }
            (labels[index] as NSString).draw(at: CGPoint(x: at.minX + 6, y: at.maxY - 18), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white, .backgroundColor: NSColor.darkGray])
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    func highlight(_ titles: String..., style: HighlightStyle = .marker, say: String? = nil) throws {
        try require(editor.highlights).show(Highlight(titles.map { HighlightTarget(try shape($0)) }, style: style, words: say))
    }

    /// The row called `name` of the shape called `title`.
    func row(_ name: String, of title: String) throws -> HighlightTarget {
        let id = try shape(title), record = try require(editor.file.record(id))
        return HighlightTarget(id, .row(try require(editor.registry.parts(of: record)?.first { $0.name.hasPrefix(name) }?.id, "\(title) has no \(name)")))
    }
}

private let pane = CGSize(width: 1100, height: 700)

/// The same things pointed at in each style: every kind of thing one can be, close and far out, one and several.
@MainActor private func highlightStates(_ style: HighlightStyle, film: [Int], going: [Int]) -> [GalleryState] {
    func state(_ name: String, _ title: String, _ body: @escaping @MainActor (GalleryStage) throws -> GalleryOutput) -> GalleryState {
        GalleryState("Highlight-\(style.rawValue)-\(name)", title, size: pane) { stage in
            try stage.drawShop()
            return try body(stage)
        }
    }
    return [
        state("film", "a table far from the view, moment by moment") { stage in
            stage.look(at: CGPoint(x: -500, y: -150), zoom: 1)
            return .image(try stage.film(film, across: 3, scale: 0.6) { try stage.highlight("shipments", style: style, say: "Written by ShippingJob") })
        },
        state("goes", "going") { stage in
            try stage.center(on: "orders")
            try stage.highlight("orders", style: style, say: "Every order, one row each")
            stage.scheduler.advance(by: .milliseconds(1800))
            return .image(try stage.film(going, across: 3, part: CGRect(x: 300, y: 150, width: 500, height: 400), scale: 1) { stage.editor.highlights?.dismiss() })
        },
        state("card", "a card in view") { stage in
            try stage.center(on: "RefundsService")
            try stage.highlight("RefundsService", style: style, say: "Everything about money going back")
            return stage.still()
        },
        state("row", "a row") { stage in
            try stage.center(on: "RefundsService")
            try stage.point(at: [try stage.row("settle", of: "RefundsService")], style: style, say: "Runs when Stripe calls back")
            return stage.still()
        },
        state("words", "words of a note") { stage in
            try stage.center(on: "Partial refunds", zoom: 1.4)
            try stage.point(at: [try stage.words("no more than was paid", on: "Partial refunds")], style: style, say: "The one rule on amounts")
            return stage.still()
        },
        state("several", "several things at once") { stage in
            stage.look(at: CGPoint(x: -500, y: -150), zoom: 1)
            return .image(try stage.film([400, 700, 800, 900, 1000, 1800], across: 2, scale: 0.9) {
                try stage.highlight("refunds", "payments", "orders", "Partial refunds", style: style, say: "The four that change")
            })
        },
        state("far", "a card far out") { stage in
            try stage.center(on: "refunds")
            try stage.highlight("refunds", style: style, say: "Here")
            stage.scheduler.advance(by: .milliseconds(1800))
            // The person zooms out with it still there.
            stage.look(at: CGPoint(x: -950, y: -350), zoom: 0.33)
            return stage.still()
        },
        state("frame", "a region and a subboard") { stage in
            stage.look(at: CGPoint(x: 1000, y: 400), zoom: 1)
            try stage.highlight("Fulfilment", "Warehouse", style: style)
            return stage.still()
        },
        state("arrow", "arrows") { stage in
            stage.look(at: CGPoint(x: 100, y: 0), zoom: 1)
            try stage.point(at: [try stage.arrow("PaymentsService", "payments"), try stage.arrow("orders", "customers"), try stage.arrow("shipments", "orders")],
                            style: style, say: "These three have to change")
            return stage.still()
        },
        state("elsewhere", "one in the view and three out of it") { stage in
            try stage.center(on: "RefundsService")
            try stage.highlight("RefundsService", "Restock first", "Support desk", "Stripe", style: style, say: "What a refund touches")
            return stage.still()
        },
        state("steps", "three asked for one after another") { stage in
            try stage.center(on: "RefundsService")
            return .image(try stage.film([1900, 2020, 2100, 2180, 2260, 2400, 3860, 3960, 4060, 4160, 4300, 4420, 4540, 4700, 5800], across: 3, scale: 0.6) {
                try stage.highlight("OrdersService", style: style, say: "An order is cancelled here")
                try stage.point(at: [try stage.row("create", of: "RefundsService")], style: style, say: "Which asks for a refund")
                try stage.highlight("Restock first", style: style, say: "And this is what they forget")
            })
        },
        state("inside", "a thing on another board, and one there that is on this one") { stage in
            try stage.run(#"""
            class "PickList" in "Warehouse" methods: "add(line)\nclose()"
            table "bins" in "Warehouse" right of "PickList" columns: "id uuid pk\nsku text"
            """#)
            try stage.center(on: "Warehouse")
            try stage.highlight("Warehouse", "PickList", style: style, say: "Two of them")
            let here = stage.still()
            guard case .image(let first) = here else { return here }
            try stage.highlight("PickList", "refunds", style: style, say: "Picked in this order")
            stage.scheduler.advance(by: .milliseconds(1800))
            return .image(stage.montage([first, stage.picture()], labels: ["on the board", "inside"], across: 2, part: CGRect(origin: .zero, size: stage.size), scale: 0.9))
        },
        state("selected", "a card that is selected") { stage in
            try stage.center(on: "refunds")
            stage.editor.selection = try stage.shape("refunds")
            try stage.point(at: [try stage.row("status", of: "refunds")], style: style, say: "pending, approved or settled")
            return stage.still()
        },
    ]
}

@MainActor let galleryHighlightStates: [GalleryState] = highlightStates(.marker, film: [0, 200, 400, 480, 520, 560, 600, 640, 680, 760, 900, 1600], going: [0, 60, 110, 160, 210, 270])
    + highlightStates(.pointer, film: [60, 180, 300, 420, 520, 560, 600, 680, 760, 860, 1000, 1600], going: [0, 60, 110, 160, 210, 270])
    + highlightStates(.lift, film: [0, 200, 400, 480, 520, 560, 600, 680, 760, 860, 1000, 1600], going: [0, 40, 80, 130, 190, 270])
