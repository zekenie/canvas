import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import CoreGraphics
import Foundation
import Mentions
import Neighbors
import Selection
import ShippedTesting
import StickyNotes
import Subboards
import TestKit
import Titles

// The whole reach on hover (Neighbors, [neighbors](.claude/rules/neighbors.md)): the cold first minute of
// the hover, the states of one track, added to `galleryStates` (GalleryTypesLook.swift) as
// `reachStates`. One board, the same in every state: an order that fans out to three, two of which meet at
// one, four hops deep, a cycle back into it, and what leads into it for ⌥.

@MainActor private struct Orders {
    let orders: ShapeID, pricing: ShapeID, billing: ShapeID
    /// What the reach lights going down: the notes by hop.
    let downstream: [Set<ShapeID>]

    init(_ stage: GalleryStage) {
        let editor = stage.editor
        func bound(_ id: ShapeID) -> ArrowTerminal {
            .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))
        }
        func note(_ title: String, _ column: Int, _ row: Double) -> ShapeID {
            editor.add(StickyNote(frame: CGRect(x: CGFloat(column) * 190, y: CGFloat(row) * 100, width: 130, height: 60), text: MentionText(stringLiteral: title)),
                       title: title)
        }
        func arrow(_ from: ShapeID, _ to: ShapeID) { editor.add(Arrow(start: bound(from), end: bound(to))) }
        // Four hops down, a fan-out of three, a diamond (Ledger), a cycle (Archive back to Orders and to Validate).
        orders = note("Orders", 2, 2)
        let intake = note("Intake", 1, 2), web = note("Web", 0, 1), mobile = note("Mobile", 0, 3), partner = note("Partner", 1, 0.4)
        let validate = note("Validate", 3, 0.5), price = note("Pricing", 3, 2), stock = note("Stock", 3, 3.5)
        let ledger = note("Ledger", 4, 1.2), warehouse = note("Warehouse", 4, 3.5)
        let reports = note("Reports", 5, 1.2), pick = note("Pick list", 5, 3.5)
        let archive = note("Archive", 6, 0.2)
        billing = note("Billing", 0, 4.5)
        pricing = price
        for (from, to) in [(web, intake), (mobile, intake), (intake, orders), (partner, orders),
                           (orders, validate), (orders, price), (orders, stock),
                           (validate, ledger), (price, ledger), (stock, warehouse),
                           (ledger, reports), (warehouse, pick), (reports, archive), (archive, orders), (archive, validate)] { arrow(from, to) }
        downstream = [[validate, price, stock], [ledger, warehouse], [reports, pick], [archive]]
        stage.look(at: CGPoint(x: -30, y: -40), zoom: 0.78)
        stage.spin(0.05)
        // The camera's rest: a frame within `Style.dimCameraRest` of a camera change leaves the dim out.
        stage.scheduler.advance(by: .milliseconds(150))
    }
}

/// How much is lit, and how much is dimmed, on the stage's board now.
@MainActor private struct Lit {
    let shapes: Int, arrows: Int, dim: Bool
    init(_ stage: GalleryStage) {
        let outlines = stage.editor.outlines
        var shapes = Set<ShapeID>()
        for group in outlines.tinted { shapes.formUnion(group.shapes) }
        let arrows = shapes.filter { stage.editor.document[$0]?.kind == Arrow.kind }
        self.shapes = shapes.count - arrows.count
        self.arrows = arrows.count
        dim = outlines.dim != nil
    }
}

private extension GalleryStage {
    /// The pointer on `id` (⌥ held with `up`), once both answers have landed: hop 1 alone, no dim.
    func hover(_ id: ShapeID, upstream: Bool = false) {
        editor.modifiersChangedInWindow(held: upstream ? .option : [])
        editor.hovered = id
        scheduler.advance(by: .zero)
        if let reach = editor.reach { _ = spinRunLoop(until: { !reach.isAsking }) }
    }

    /// Rested and the pulse run out.
    func settle() {
        scheduler.advance(by: .milliseconds(600))
        spin(0.05)
    }

    func reachPicture(_ body: (Orders) throws -> Void) throws -> GalleryOutput {
        let scene = Orders(self)
        try body(scene)
        return .image(picture())
    }
}

@MainActor let reachStates: [GalleryState] = [
    GalleryState("reach-1-hover", "Orders hovered, the pointer not yet at rest: its three next steps ringed at full strength, the board not dimmed", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in
            stage.hover(scene.orders)
            let lit = Lit(stage)
            expect(lit.shapes == 3 && !lit.dim, "hop 1 only, no dim: \(lit)")
        }
    },
    GalleryState("reach-2-rested", "Orders at rest: everything downstream ringed, each ring thinner and fainter by its hop, the rest of the board dimmed, the arrows it travels lit", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in
            stage.hover(scene.orders)
            stage.settle()
            let lit = Lit(stage)
            expect(lit.shapes == 8 && lit.dim, "the eight downstream, the board dimmed: \(lit)")
        }
    },
    GalleryState("reach-3-upstream", "Orders at rest with ⌥ held: what leads into it, ringed in the upstream color: Intake, Partner and Archive (the cycle's way back) at full strength, then Web, Mobile, Reports and on, each fainter", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in
            stage.hover(scene.orders, upstream: true)
            stage.settle()
            let lit = Lit(stage)
            expect(lit.shapes >= 4 && lit.dim, "the upstream four or more, dimmed: \(lit)")
        }
    },
    GalleryState("reach-4-pulse-0ms", "the pulse as the pointer comes to rest, 0 ms: hop 1 and nothing past it", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in stage.pulse(scene, after: 0) }
    },
    GalleryState("reach-4-pulse-80ms", "the pulse at 80 ms: the second hop arriving", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in stage.pulse(scene, after: 80) }
    },
    GalleryState("reach-4-pulse-160ms", "the pulse at 160 ms: the third hop arriving", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in stage.pulse(scene, after: 160) }
    },
    GalleryState("reach-4-pulse-240ms", "the pulse at 240 ms: hops 4 and on arriving together, each at its own strength, settled", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in stage.pulse(scene, after: 240) }
    },
    GalleryState("reach-5-sweep", "the pointer moved from Orders to Pricing: the dim kept, only Pricing's next step ringed until it rests", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in
            stage.hover(scene.orders)
            stage.settle()
            stage.hover(scene.pricing)
            let lit = Lit(stage)
            expect(lit.shapes == 1 && lit.dim, "Pricing's hop 1 alone under the kept dim: \(lit)")
        }
    },
    GalleryState("reach-6-pinned", "Orders pinned with X, the pointer on Billing: Orders ringed in the accent, its lights as they were, Billing outlined faintly and lit no way of its own", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in
            stage.pin(scene.orders)
            stage.hover(scene.billing)
            stage.settle()
            let lit = Lit(stage)
            expect(lit.shapes == 9 && lit.dim, "the eight downstream and Orders: \(lit)")
            expect(stage.editor.pin?.mark == nil, "in view, no way back to say")
        }
    },
    GalleryState("reach-7-pinned-away", "Orders pinned and the board panned to the far end of what it reaches: the way back, a pill at the left edge with a pin, its name and an arrow to it, and Orders in the accent on the minimap among what it lights", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in
            stage.canvas.showsMinimap = true
            stage.pin(scene.orders)
            stage.look(at: CGPoint(x: 640, y: -180), zoom: 1)
            stage.settle()
            expect(stage.editor.pin?.mark?.angle != nil, "a pill, with the way")
        }
    },
    GalleryState("reach-8-pinned-far-board", "Orders pinned and a subboard opened: the pill at the bottom says the board it's on, with no way to point, and nothing here is lit or dimmed", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in
            let plans = stage.editor.add(Subboard(frame: CGRect(x: 0, y: 700, width: 240, height: 160)), title: "Plans")
            stage.pin(scene.orders)
            expect(stage.editor.showBoard(BoardID(owner: plans)), "the subboard's board")
            stage.editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 120), text: "Plans"), title: "First")
            stage.spin(0.05)
            stage.settle()
            expect(stage.editor.pin?.mark?.angle == nil && stage.editor.pin?.mark != nil, "a pill, with no way")
        }
    },
    GalleryState("reach-9-pinned-by-reference", "Orders pinned and a subboard opened whose note points at references: Orders' ringed in the accent, Pricing's and the fainter Ledger's lit as they are on their own board, Billing's and the note dimmed", size: CGSize(width: 1_080, height: 560)) { stage in
        try stage.reachPicture { scene in
            stage.canvas.showsMinimap = true
            let plans = stage.editor.add(Subboard(frame: CGRect(x: 0, y: 700, width: 240, height: 160)), title: "Plans")
            stage.pin(scene.orders)
            try stage.show(BoardID(owner: plans))
            try stage.run(#"sticky-note "Launch plan""#)
            for title in ["Orders", "Pricing", "Ledger", "Billing"] { try stage.run(#"edge "Launch plan" -> "\#(title)""#) }
            stage.editor.selectedShapeIDs = []
            try stage.look(at: "Launch plan", inset: CGPoint(x: 260, y: 200))
            stage.spin(0.05)
            stage.scheduler.advance(by: .milliseconds(200))
            stage.settle()
            let lit = Lit(stage)
            expect(lit.shapes == 3 && lit.dim, "Orders' reference, Pricing's and Ledger's: \(lit)")
        }
    },
]

private extension GalleryStage {
    /// `id` hovered and rested, then X, and the pointer off it.
    func pin(_ id: ShapeID) {
        hover(id)
        settle()
        editor.pin?.press()
        editor.hovered = nil
        settle()
    }

    /// Orders hovered and rested, `ms` into the pulse.
    func pulse(_ scene: Orders, after ms: Int) {
        hover(scene.orders)
        scheduler.advance(by: .milliseconds(150))
        spin(0.05)
        scheduler.advance(by: .milliseconds(ms))
    }
}
