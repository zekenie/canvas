import AppKit
import Canvas
import Palette

/// The numbers over the board (`HopState.marks`), the same size at every zoom: a badge at a shape's corner, or, at the view's edge, a pill.
struct HopOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        for mark in context.editor.hops?.marks ?? [] { draw(mark, context.cg) }
    }

    private func draw(_ mark: HopMark, _ cg: CGContext) {
        let fill = mark.hop.color
        let ink: RGB = RGB(fill.cgColor).map { RGB.white.contrast(with: $0) >= RGB.black.contrast(with: $0) * HopStyle.whiteFavored } == true ? .white : .black
        guard !mark.isDocked else {
            return Self.pill(of: mark.hop).draw(in: mark.rect, angle: mark.angle, look: EdgePill.Look(fill: fill, ink: NSColor(ink)), cg)
        }
        EdgePill.drawGround(mark.rect, fill: fill, cg)
        EdgePill.draw(mark.hop.number, at: CGPoint(x: mark.rect.midX, y: mark.rect.midY), centered: true, NSColor(ink))
    }

    private static func pill(of hop: Hop) -> EdgePill { EdgePill(lead: .number(hop.number), name: hop.name, hasWay: !hop.isElsewhere) }

    /// The pill's size, one on another board's with no way to show.
    static func dockSize(of hop: Hop) -> CGSize { pill(of: hop).size }
}
