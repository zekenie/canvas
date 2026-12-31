import Adornments
import Canvas
import CoreGraphics
import Geometry

/// A head that comes down onto a shape from above, where the shape's title stands over its top edge: the pill is drawn over the whole canvas
/// (Adornments'), so the head was under it, and an arrow into a titled note was a plain line. So the arrow ends at the pill, a head's gap off
/// it, as it ends at a reference's pill, which is its shape's edge; and where there is no room over the pill for a head and a stretch of line
/// (cards close together, or zoomed out, as a pill keeps its size on screen), the line goes behind it and the head is just under it, over the shape.
///
/// How it is drawn at this zoom alone, in full: the kept geometry, which is in world units and reads no camera, ends at the shape's edge as
/// ever, and so does what is worked out from it (its label's place, its bend). Zoomed out, titles are on their shapes and cover no head.
///
/// A deviation from tldraw, which leaves a frame's heading out of where an arrow ends (`includeLabels: false`, v5.0.1) and paints the arrow over
/// it: here that would strike the title's words out.
struct CoveredEnds {
    let geometry: ArrowGeometry
    let end: ArrowEnd
    let width: CGFloat

    /// The arrow with its end clear of `over`, what stands over the top edge (`edge`) of the shape it ends at, all in world units; nil where none of
    /// it covers the head, or the line on its way to it. `label`: where the arrow's own words cut its line, which its head stays out of.
    func cleared(of over: [CGRect], edge: CGFloat, label: CGRect?) -> ArrowGeometry? {
        let head = head(of: geometry)
        let covering = over.filter { $0.intersects(head) || geometry.crosses($0.polygon) }
        guard !covering.isEmpty, geometry.inward(at: end).y < 0 else { return nil }
        // Over them, where the line first comes within a head's gap of one.
        let gap = ArrowGeometry.boundGap + width / 2, far = geometry.visiblePoint(at: end.opposite)
        let near = covering.map { $0.insetBy(dx: -gap, dy: -gap) }
        let stop = near.contains { $0.contains(far) } ? 0 : near.flatMap { geometry.lengths(toward: end, crossing: $0.polygon) }.min() ?? geometry.bodyLength
        let words = label.flatMap { geometry.lengths(toward: end, crossing: $0.polygon).last } ?? 0
        if stop - words >= width * ArrowStyle.clearedStrokes { return geometry.drawn(back: geometry.bodyLength - stop, at: end) }
        // Under them, as near the shape as keeps its point off it.
        let under = covering.map(\.maxY).max() ?? edge, tip = geometry.visiblePoint(at: end)
        let down = min(under - head.minY, edge - width / 2 - tip.y)
        guard under < edge, down > 0 else { return nil }
        return geometry.drawn(back: down / geometry.inward(at: end).y, at: end)
    }

    /// What the head at the end covers, its stroke included.
    private func head(of geometry: ArrowGeometry) -> CGRect {
        let tip = geometry.visiblePoint(at: end)
        guard let head = geometry.arrowheads(strokeWidth: width).first(where: { $0.tip == tip }) else { return .null }
        return [head.wing, head.otherWing].reduce(CGRect(origin: tip, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            .insetBy(dx: -width / 2, dy: -width / 2)
    }
}

extension ArrowStyle {
    /// The least of a line, in its widths, that is drawn over a title its arrow comes down on, a head and as much again of line: with less room, the
    /// head is under the title.
    nonisolated static let clearedStrokes: CGFloat = 4
}

extension ArrowDefinition {
    /// The arrow as it is drawn in full at this zoom where that isn't as its kept geometry has it: a head clear of the title it comes down on
    /// (`CoveredEnds`). Nil for any other, as nearly every one, after a look at where its ends are; and where shapes are drawn as skeletons.
    func cleared(_ shape: ShapeRecord<Arrow>, in shapes: ShapeContext) -> ArrowGeometry? {
        guard let kept = shapes.geometry(of: shape.id), kept.outline.count == 3, !kept.isHidden else { return nil }
        let detail = kept.arrowDetail, arrow = detail?.drawn(shape.props) ?? shape.props
        var drawn: ArrowGeometry?
        for end in [ArrowEnd.start, .end] where end == .start ? arrow.startArrowhead : arrow.endArrowhead {
            guard let binding = arrow[end].binding, !binding.isExact, let bounds = shapes.geometry(of: binding.shapeID)?.bounds,
                  kept.outline[end == .start ? 0 : 2].y < bounds.minY,
                  shapes.service(ArrowTargeting.self)?.editor.drawsSkeletons == false else { continue }
            let over = shapes.adornmentFrames(of: binding.shapeID).map(\.rect)
            guard !over.isEmpty else { continue }
            let ends = CoveredEnds(geometry: drawn ?? arrowGeometry(shape.props, detail: detail, in: shapes), end: end, width: detail?.width ?? ArrowStyle.strokeWidth)
            drawn = ends.cleared(of: over, edge: bounds.minY, label: kept.label) ?? drawn
        }
        return drawn
    }

    /// The arrow as it is drawn at this zoom: `cleared(_:in:)`, else as its kept geometry has it.
    func drawnGeometry(of shape: ShapeRecord<Arrow>, in shapes: ShapeContext) -> ArrowGeometry {
        cleared(shape, in: shapes) ?? arrowGeometry(of: shape, in: shapes)
    }

    /// What a frame draws of an arrow drawn level or with a look (`ArrowDetail.drawing`), as `cleared` has it; nil for a plain arrow.
    func drawing(of kept: ShapeGeometry?, cleared: ArrowGeometry?) -> ArrowDrawing? {
        guard let detail = kept?.arrowDetail, let drawing = detail.drawing else { return nil }
        return cleared.map { ArrowDrawing($0, detail: detail) } ?? drawing
    }
}

extension CanvasEditor {
    /// An arrow's geometry as it is drawn at the zoom now, its heads clear of the titles they come down on; for tests and tools.
    public func drawnArrowGeometry(of id: ShapeID) -> ArrowGeometry? {
        guard let arrow = document[id]?.typed(as: Arrow.self) else { return nil }
        return ArrowDefinition().drawnGeometry(of: arrow, in: shapeContext)
    }
}
