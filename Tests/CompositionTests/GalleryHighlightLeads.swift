import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import CoreGraphics
import Geometry
import Highlights
import Neighbors
import TestKit

// `canvas highlight` with what a thing leads to lit, and what is on other boards than the one shown: marked by what stands for it there, or led
// to by a label at the view's edge. Files `Highlight-leads-*`.

/// The made-up shop over several boards: its tables on one, and what reads and writes them on others.
private let company: [String] = [
    #"""
    subboard "Data"
    subboard "Payments" right of "Data" (gap: 200)
    subboard "Fulfilment" right of "Payments" (gap: 200)
    subboard "Support" below "Data" (gap: 200)
    subboard "Reports" right of "Support" (gap: 200)
    sticky-note "Money first" right of "Reports" (gap: 200) text: "Nothing ships before it is paid."
    """#,
    #"""
    table "orders" in "Data" columns: "id uuid pk\ncustomer_id uuid\nstatus text\ntotal_cents int"
    table "payments" in "Data" right of "orders" (gap: 200) columns: "id uuid pk\norder_id uuid\nstripe_id text\namount_cents int"
    table "refunds" in "Data" right of "payments" (gap: 200) columns: "id uuid pk\npayment_id uuid\namount_cents int\nstatus text"
    table "customers" in "Data" below "orders" (gap: 160) columns: "id uuid pk\nemail text"
    """#,
    #"""
    edge "payments".order_id -> "orders".id
    edge "refunds".payment_id -> "payments".id
    edge "orders".customer_id -> "customers".id
    """#,
    #"""
    class "Checkout" in "Payments" methods: "pay(cart)"
    class "PaymentsService" in "Payments" right of "Checkout" (gap: 240) methods: "charge(order)\nrefund(payment)"
    class "StripeHooks" in "Payments" below "PaymentsService" (gap: 160) methods: "settled(event)\nfailed(event)"
    edge "Checkout".pay -> "PaymentsService".charge channel: calls
    edge "PaymentsService".charge -> "payments" channel: writes
    edge "StripeHooks".settled -> "payments" channel: writes
    """#,
    #"""
    class "ShippingJob" in "Fulfilment" methods: "dispatch(order)"
    class "Returns" in "Fulfilment" below "ShippingJob" (gap: 160) methods: "receive(parcel)"
    edge "ShippingJob".dispatch -> "orders" channel: reads
    edge "Returns".receive -> "refunds" channel: writes
    """#,
    #"""
    class "RefundDesk" in "Support" methods: "approve(refund)\nreject(refund)"
    edge "RefundDesk".approve -> "refunds" channel: writes
    """#,
    #"""
    class "DailySales" in "Reports" methods: "run(day)"
    edge "DailySales".run -> "payments" channel: reads
    """#,
]

extension GalleryStage {
    func drawCompany() throws {
        for script in company { try run(script) }
        canvas.showsMinimap = true
        editor.setOnScreen(true)
        settlePills()
    }

    /// Until what is lit of a highlight on the board shown is.
    func settleLights() {
        scheduler.advance(by: .milliseconds(1800))
        let editor = editor
        try? awaitResult { await editor.reach?.landed() }
        scheduler.advance(by: .milliseconds(900))
    }

    /// Points a shape out with what it leads to; the view as it stands after, unless it is to be waited for.
    func lead(_ title: String, down: Int? = nil, up: Int? = nil, style: HighlightStyle = .marker, say: String? = nil, waits: Bool = true) throws {
        let editor = editor, place = PartAddress(try shape(title))
        let reach = try awaitResult { try await editor.reach?.reach(of: [place], downstream: down, upstream: up) }
        try require(editor.highlights).show(Highlight([HighlightTarget(place.shape)], style: style, words: say, reach: reach))
        if waits { settleLights() }
    }
}

private let pane = CGSize(width: 1100, height: 700)

@MainActor let galleryHighlightLeadStates: [GalleryState] = [
    GalleryState("Highlight-leads-film", "what leads to a table, moment by moment", size: pane) { stage in
        try stage.drawShop()
        try stage.center(on: "payments", zoom: 0.8)
        try stage.lead("payments", up: .max, say: "Everything that needs it", waits: false)
        var pictures: [NSBitmapImageRep] = [], labels: [String] = [], now = 0
        for moment in [300, 560, 700, 800, 900, 1700] {
            stage.scheduler.advance(by: .milliseconds(moment - now))
            let editor = stage.editor
            try awaitResult { await editor.reach?.landed() }
            stage.scheduler.advance(by: .zero)
            now = moment
            pictures.append(stage.picture())
            labels.append("\(moment) ms")
        }
        return .image(stage.montage(pictures, labels: labels, across: 2, part: CGRect(origin: .zero, size: stage.size), scale: 0.9))
    },
    GalleryState("Highlight-leads-both", "what a class uses and what uses it", size: pane) { stage in
        try stage.drawShop()
        try stage.center(on: "RefundsService", zoom: 0.8)
        try stage.lead("RefundsService", down: .max, up: .max)
        return .image(stage.picture())
    },
] + HighlightStyle.allCases.map { style in
    GalleryState("Highlight-leads-boards-\(style.rawValue)", "what leads to a table from other boards", size: pane) { stage in
        try stage.drawCompany()
        let editor = stage.editor, highlights = try require(editor.highlights)
        try stage.lead("payments", up: .max, style: style, say: "Everything that needs it")
        var pictures = [stage.picture()], labels = ["on its board"]
        for _ in 0..<2 {
            guard highlights.canGo else { break }
            labels.append("⇧H: \(highlights.labels.first?.name ?? "")")
            highlights.go()
            stage.settleLights()
            pictures.append(stage.picture())
        }
        editor.showBoard(.root)
        stage.settleLights()
        pictures.append(stage.picture())
        labels.append("the top board")
        return .image(stage.montage(pictures, labels: labels, across: 2, part: CGRect(origin: .zero, size: stage.size), scale: 0.9))
    }
}
