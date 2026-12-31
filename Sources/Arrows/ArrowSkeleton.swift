import Adornments
import AppKit
import Canvas
import Colors
import Connections
import Geometry

/// An arrow zoomed out (`CustomSkeleton`): its body as its kept geometry has it, never worked out
/// again (`render` looks up the shapes it joins and clips its ends every frame): the arc through
/// its start, the middle of its body and its end (`ArrowSkeleton`), stroked in its color as wide
/// as its own but never under a view point, as the core's open skeletons are, with butt ends; and
/// each of its heads a filled triangle, as long as its own and swung the same way, along the arc.
/// A stroke and a fill. Its outline, selected, hovered or lit, is that arc and its heads, each a
/// closed triangle as it's filled (so an outline of a skeleton shows which way the arrow points),
/// not its kept geometry's two straight segments. A label is left off: its text would be a few
/// pixels, and the render's cut where it is would read as a gap in the arrow (a greeked bar there
/// is as dark as the canvas), so the arc runs whole through where it is.
///
/// A skeleton is this app's own: tldraw has none to match (its arrows only trade a drawn style for a
/// solid one, below 25%), so what it draws and outlines is for the app to say.
extension ArrowDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<Arrow>, in context: RenderContext) {
        guard let geometry = context.shapes.geometry(of: shape.id) else { return }
        // Faint as one, so its heads are no darker where they lie on its line.
        let isFaint = geometry.arrowDetail?.look?.isFaint == true
        if isFaint {
            context.cg.saveGState()
            context.cg.setAlpha(ArrowStyle.faintOpacity)
            context.cg.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        defer {
            if isFaint {
                context.cg.endTransparencyLayer()
                context.cg.restoreGState()
            }
        }
        let cg = context.cg, color = context.colors(of: shape)?.solid ?? ArrowStyle.color.cgColor, arrow = shape.props
        let width = max(geometry.arrowDetail?.width ?? ArrowStyle.strokeWidth, ArrowStyle.skeletonLineWidth / context.zoom)
        // Among many that lead out of the view (`ArrowCrowd`), it fades.
        let fade = context.fade(of: shape.id), raised = RaisedEnds(of: arrow, width: width, in: context)
        cg.setStrokeColor(color)
        cg.setFillColor(color)
        cg.setLineWidth(width)
        if let drawing = geometry.arrowDetail?.drawing {
            // A level arrow, or one with a look: its kept curve, heads filled, and its marks once they are long enough to see.
            let skeleton = drawing.skeleton(atZoom: context.zoom)
            if fade != nil || raised != nil {
                cg.stroke(skeleton.body, fading: fade, opacity: 1)
                for mark in skeleton.marks { cg.draw(ends: mark, fading: fade, opacity: 1) }
                cg.draw(ends: skeleton.triangles, fading: fade, beside: raised, opacity: 1, filled: true)
            } else {
                cg.addPath(skeleton.body)
                for mark in skeleton.marks { cg.addPath(mark) }
                cg.strokePath()
                if !skeleton.triangles.isEmpty {
                    cg.addPath(skeleton.triangles)
                    cg.fillPath()
                }
            }
        } else if let body = ArrowSkeleton(geometry, zoom: context.zoom) {
            let (startHead, endHead) = ArrowDefinition.heads(of: arrow, in: geometry)
            if fade != nil || raised != nil {
                cg.stroke(body.path(), fading: fade, opacity: 1)
                cg.draw(ends: body.heads(startHead: startHead, endHead: endHead, strokeWidth: ArrowStyle.strokeWidth), fading: fade, beside: raised, opacity: 1, filled: true)
            } else {
                body.add(to: cg)
                cg.strokePath()
                if startHead || endHead {
                    let both = startHead && endHead
                    if startHead { body.addHead(at: .start, strokeWidth: ArrowStyle.strokeWidth, atBothEnds: both, to: cg) }
                    if endHead { body.addHead(at: .end, strokeWidth: ArrowStyle.strokeWidth, atBothEnds: both, to: cg) }
                    cg.fillPath()
                }
            }
        } else {
            return
        }
        if let fade, let lead = geometry.labelLead { cg.setAlpha(fade.strength(at: lead.center)) }
        drawLead(of: shape, at: geometry, in: context)
    }

    /// The pill that leads its label, which Adornments draws only in full: a capsule of its size, tinted as it is, no letters.
    private func drawLead(of shape: ShapeRecord<Arrow>, at geometry: ShapeGeometry, in context: RenderContext) {
        let cg = context.cg
        if let lead = geometry.labelLead, let tint = context.shapes.layoutInput(AdornmentLead.faces, of: shape)?.tint {
            let capsule = CGPath(roundedRect: lead, cornerWidth: min(lead.width, lead.height) / 2, cornerHeight: min(lead.width, lead.height) / 2, transform: nil)
            cg.addPath(capsule)
            cg.setFillColor(tint.color.withAlphaComponent(ArrowStyle.skeletonCapsuleFill).cgColor)
            cg.fillPath()
            cg.addPath(capsule)
            cg.setStrokeColor(tint.color.withAlphaComponent(ArrowStyle.skeletonCapsuleLine).cgColor)
            cg.setLineWidth(max(ArrowStyle.skeletonLineWidth, 1 / context.zoom))
            cg.strokePath()
        }
    }
}

extension ArrowDefinition: CustomSkeletonOutline {
    func skeletonIndicatorPath(of shape: ShapeRecord<Arrow>, in context: ShapeContext) -> CGPath? {
        guard let geometry = context.geometry(of: shape.id) else { return nil }
        if let drawing = geometry.arrowDetail?.drawing {
            // What the skeleton draws: the kept curve, its heads closed, and its marks while they show.
            let skeleton = drawing.skeleton(atZoom: context.zoom)
            let path = CGMutablePath()
            path.addPath(skeleton.body)
            path.addPath(skeleton.triangles)
            for mark in skeleton.marks { path.addPath(mark) }
            return path
        }
        guard let body = ArrowSkeleton(geometry, zoom: context.zoom) else { return nil }
        let (startHead, endHead) = Self.heads(of: shape.props, in: geometry)
        return body.outline(startHead: startHead, endHead: endHead, strokeWidth: ArrowStyle.strokeWidth)
    }
}

extension ArrowDefinition {
    /// The body a level arrow's or a looked arrow's skeleton draws at `zoom` (`ArrowDrawing.skeleton(atZoom:)`).
    static func skeletonBody(of drawing: ArrowDrawing, atZoom zoom: CGFloat) -> CGPath { drawing.skeleton(atZoom: zoom).body }

    /// The heads a skeleton draws: the arrow's, but for an end of a relationship type's none at its pill (`EndLine`).
    static func heads(of arrow: Arrow, in geometry: ShapeGeometry) -> (start: Bool, end: Bool) {
        guard let line = geometry.arrowDetail?.line else { return (arrow.startArrowhead, arrow.endArrowhead) }
        return (line.hasHead(at: .start, of: arrow), line.hasHead(at: .end, of: arrow))
    }
}

extension ArrowStyle {
    /// The narrowest a skeleton's body is, in view points: the core's open skeletons' line.
    static let skeletonLineWidth: CGFloat = 1
    /// A relationship's pill zoomed out is a capsule in its type's color: how strongly its fill and its line show.
    static let skeletonCapsuleFill: CGFloat = 0.4
    static let skeletonCapsuleLine: CGFloat = 0.8
}

/// An arrow's visible body as its kept geometry has it (`ShapeGeometry.outline`: where it starts,
/// the middle of its body, where it ends; all on the arc `ArrowGeometry` works out, or its line):
/// the circle through the three, or the line from its start to its end where the middle is as
/// good as on it, less than `straightness` view points off, where an arc would draw the same and
/// its circle is too big to work out well. Nothing but arithmetic on the three points.
struct ArrowSkeleton {
    /// How far off the line from the start to the end the middle may be for a straight body, in
    /// view points.
    static let straightness: CGFloat = 0.25

    let start: CGPoint
    let end: CGPoint
    /// Nil for a straight body.
    let arc: Arc?

    /// Nil for a geometry that isn't an arrow's three points.
    init?(_ geometry: ShapeGeometry, zoom: CGFloat) {
        let points = geometry.outline
        guard points.count == 3 else { return nil }
        start = points[0]
        end = points[2]
        let middle = points[1], chord = end - start, length = chord.length
        let off = length > 0 ? abs(chord.cross(middle - start)) / length : middle.distance(to: start)
        arc = off * zoom < Self.straightness ? nil : Arc(from: start, through: middle, to: end)
    }

    /// The body's length, along the arc.
    var length: CGFloat { arc?.length ?? start.distance(to: end) }

    /// The body, added to the context's path.
    func add(to cg: CGContext) {
        cg.move(to: start)
        if let arc {
            // An arc's sweep turns the angle up when it's positive, as the context's
            // counterclockwise does, in its own coordinates, flipped or not.
            cg.addArc(center: arc.center, radius: arc.radius, startAngle: arc.startAngle, endAngle: arc.startAngle + arc.sweep,
                      clockwise: arc.sweep < 0)
        } else {
            cg.addLine(to: end)
        }
    }

    /// The arrow's outline while skeletons are drawn: the body, and each head it has as the
    /// closed triangle it's filled as (`addHead`), so the outline shows which way it points.
    func outline(startHead: Bool, endHead: Bool, strokeWidth: CGFloat) -> CGPath {
        let path = path()
        path.addPath(heads(startHead: startHead, endHead: endHead, strokeWidth: strokeWidth))
        return path
    }

    /// The body as a path.
    func path() -> CGMutablePath {
        let path = CGMutablePath()
        path.move(to: start)
        if let arc {
            path.addRelativeArc(center: arc.center, radius: arc.radius, startAngle: arc.startAngle, delta: arc.sweep)
        } else {
            path.addLine(to: end)
        }
        return path
    }

    /// The heads it has, each the closed triangle it's filled as.
    func heads(startHead: Bool, endHead: Bool, strokeWidth: CGFloat) -> CGPath {
        let path = CGMutablePath()
        if startHead { addHead(at: .start, strokeWidth: strokeWidth, atBothEnds: startHead && endHead, to: path) }
        if endHead { addHead(at: .end, strokeWidth: strokeWidth, atBothEnds: startHead && endHead, to: path) }
        return path
    }

    /// The three points of a head at `end`, in the order it's drawn: a wing, the tip, where the body
    /// ends, and the other wing, the render's (`ArrowGeometry.arrowheadsPath`), each swung 30° off
    /// the body from the point a head's length (`ArrowStyle.headLength`) back along it, measured as a chord on an arc.
    private func head(at end: ArrowEnd, strokeWidth: CGFloat, atBothEnds: Bool) -> (wing: CGPoint, tip: CGPoint, otherWing: CGPoint) {
        let tip = end == .start ? start : self.end
        let length = ArrowStyle.headLength(on: self.length, width: strokeWidth, atBothEnds: atBothEnds)
        let base: CGPoint
        if let arc {
            let step = 2 * asin(min(1, length / (2 * arc.radius))) / abs(arc.sweep)
            base = arc.point(at: end == .start ? step : 1 - step)
        } else {
            base = tip.moved(toward: end == .start ? self.end : start, by: length)
        }
        return (base.rotated(around: tip, by: .pi / 6), tip, base.rotated(around: tip, by: -.pi / 6))
    }

    /// A head at `end`, added to the context's path, closed: a triangle from the tip to the wings.
    func addHead(at end: ArrowEnd, strokeWidth: CGFloat, atBothEnds: Bool, to cg: CGContext) {
        let head = head(at: end, strokeWidth: strokeWidth, atBothEnds: atBothEnds)
        cg.move(to: head.wing)
        cg.addLine(to: head.tip)
        cg.addLine(to: head.otherWing)
        cg.closePath()
    }

    /// The same head as a closed subpath of `path`.
    private func addHead(at end: ArrowEnd, strokeWidth: CGFloat, atBothEnds: Bool, to path: CGMutablePath) {
        let head = head(at: end, strokeWidth: strokeWidth, atBothEnds: atBothEnds)
        path.move(to: head.wing)
        path.addLine(to: head.tip)
        path.addLine(to: head.otherWing)
        path.closeSubpath()
    }
}
