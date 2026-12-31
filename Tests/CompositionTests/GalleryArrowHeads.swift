import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import References
import Selection
import StickyNotes
import TestKit

// Arrows that come down onto a shape from above: a note under its title's pill, and a reference expanded into its card, whose own
// pill is on its top edge. Files `Head-*`, one a zoom; `arrowHeadsShippedTests` holds each head of the board to being seen.

/// The arrows of `headsBoard`, each by the titles of the note it leaves and the shape it comes down on.
let headsBoardArrows = [("Cart", "Checkout and pay"), ("Order", "Checkout and pay"), ("Confirm", "Pricing rules"), ("Stock", "Reserve the items"),
                        ("Ship", "Label and hand over"), ("Return", "Refund rules")]

/// On Here: a note over a note, one over a note further along (the arrow slants), one with a note close under it, and two over references
/// to notes on Far, expanded, the second close under its note.
@MainActor func headsBoard(_ stage: GalleryStage) throws {
    try stage.run("""
    subboard "Far" size: 200x100
    subboard "Here" right of "Far" size: 200x100
    """)
    try stage.run(#"""
    sticky-note "Pricing rules" in "Far" text: "Free shipping over $50. Coupons don't stack." size: 200x120
    sticky-note "Refund rules" below "Pricing rules" text: "Thirty days, in full." size: 200x120
    """#)
    try stage.show(try stage.board(of: "Here"))
    try stage.run(#"""
    sticky-note "Cart" text: "What is in it" size: 200x100
    sticky-note "Checkout and pay" below "Cart" (gap: 120) text: "Takes the money" size: 200x100
    sticky-note "Order" right of "Cart" (gap: 80) text: "What was asked for" size: 200x100
    sticky-note "Confirm" right of "Order" (gap: 200) text: "Receipt and email" size: 200x100
    sticky-note "Stock" right of "Confirm" (gap: 80) text: "What is left" size: 200x100
    sticky-note "Reserve the items" below "Stock" (gap: tight) text: "Held for an hour" size: 200x100
    sticky-note "Ship" right of "Stock" (gap: 80) text: "What goes out" size: 200x100
    sticky-note "Label and hand over" below "Ship" (gap: 120) text: "Before six" size: 200x100
    sticky-note "Return" right of "Ship" (gap: 80) text: "What comes back" size: 200x100
    edge "Cart" -> "Checkout and pay"
    edge "Order" -> "Checkout and pay"
    edge "Stock" -> "Reserve the items"
    edge "Ship" -> "Label and hand over"
    """#)
    // Once they are on the board shown, so the edges out of it go by pills there.
    try stage.run(#"""
    edge "Confirm" -> "Pricing rules" via: reference
    edge "Return" -> "Refund rules" via: reference
    """#)
    try stage.expand(["Pricing rules", "Refund rules"])
    let editor = stage.editor
    /// Moves a shape to `gap` under the note called `title`, `along` from its left side.
    func place(_ id: ShapeID, under title: String, gap: CGFloat, along: CGFloat = 0) throws {
        let over = try require(editor.shapeContext.frame(of: try stage.shape(title)))
        let from = try require(editor.shapeContext.frame(of: id))
        editor.transact("Place") { $0.translate([id], by: CGPoint(x: over.minX + along - from.minX, y: over.maxY + gap - from.minY)) }
    }
    try place(try stage.pill(for: "Pricing rules"), under: "Confirm", gap: 120, along: 10)
    try place(try stage.pill(for: "Refund rules"), under: "Return", gap: 40, along: 10)
    // As close as a person puts them: draw makes room for the title.
    try place(try stage.shape("Label and hand over"), under: "Ship", gap: 40)
    stage.settlePills()
    editor.selection = nil
}

@MainActor let arrowHeadStates: [GalleryState] = [CGFloat(1), 0.6, 0.35, 0.25].map { zoom in
    GalleryState("Head-\(Int(zoom * 100))", "arrows down onto notes and onto expanded references at \(Int(zoom * 100))%",
                 size: CGSize(width: 1880 * max(zoom, 0.35), height: 460 * max(zoom, 0.35))) { stage in
        try headsBoard(stage)
        let cart = try require(stage.editor.shapeContext.frame(of: try stage.shape("Cart")))
        return .image(stage.render(at: CGPoint(x: cart.minX - 40, y: cart.minY - 50), zoom: zoom))
    }
}
