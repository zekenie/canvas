import AppKit
import Canvas
import Colors
import Geometry

/// An arrow with an end at a row is painted beneath the cards (`paintsBelowAnchor`), so a card it passes between its ends covers
/// it: drawn whole, the line would strike through the card's words (UX walk 2 structure 35 to 37), and hidden, its ends left
/// showing read as a key that ends at whatever row it disappears beside (UX walk 3 structure-1, paste-1: "customers.id → orders.id",
/// a key there is not). So the stretch a card covers is drawn again over it, faint: the whole of it, from where the line goes
/// under the card to where it comes out, one stroke that joins the line at both edges and reads as the line passing under (UX
/// walk 4 structure-1: left out of each row's two ends, where the words are, it was a short dash floating mid-card), quieter,
/// at `underCardWordsOpacity`, through the two ends of a row written as rows, where its name and its type are, so it never strikes
/// them as it does the gaps and the rest of the row (review U12-E10). A gray a
/// little darker than half way between black and white, at `underCardOpacity`, reads on a light card, a dark one and a gray one
/// in either appearance (the line's own ink, near white in the dark, was lost on the kit's paper, which stays light); an arrow
/// with a color of its own
/// keeps its color. Only the stretches under closed shapes painted above it that it isn't bound to, at its own width; its
/// marks and heads are at its ends, outside the cards. Where many a program put `behind` the cards pass under them (`ArrowCrowd.thinning`,
/// 20 to 60 in view), the strokes go, by degrees, and only a marked one keeps its own. Asked of the keys in view alone (`shapesPaintedBelowAnchor`: none, at no
/// cost, on a board with none), each against the cards in view that are painted above it, listed once a frame.
///
/// A departure of the kit's level curves from tldraw (whose arrows paint on top, checked at v5.0.1); a plain arrow is above its
/// shapes, or, `behind`, under every card with nothing of it over them, and is never drawn here, so the parity goldens never see it. Rejected: routing the middle through the gap between
/// cards, which would make an arrow's geometry read every shape between its ends, laid out again whenever any of them moved.
struct ArrowUnderCardsOverlay: CanvasOverlay {
    var space: OverlaySpace { .world }
    var followsRaisedShapes: Bool { true }

    func draw(in overlay: OverlayContext) {
        let editor = overlay.editor, shapes = overlay.shapes, cg = overlay.cg
        let arrowKind = Arrow.kind
        let keys = editor.shapesPaintedBelowAnchor(in: overlay.visibleRect).filter { overlay.draws($0.id) }
        guard !keys.isEmpty else { return }
        // The closed shapes in view, what may cover a key, each with its place in the paint order; and the arrows' places there.
        var cards: [(place: Int, id: ShapeID, shape: ShapeGeometry)] = [], places: [ShapeID: Int] = [:]
        for (place, record) in overlay.paintOrder(in: overlay.visibleRect).enumerated() {
            if record.kind == arrowKind {
                places[record.id] = place
            } else if let shape = shapes.geometry(of: record.id), shape.isClosed, !shape.isHidden, shape.outline.count > 2 {
                cards.append((place, record.id, shape))
            }
        }
        // What each key passes under: the cards painted above it that its line's bounds meet, but the ones it's bound to.
        var passing: [(arrow: ShapeRecord<Arrow>, geometry: ShapeGeometry, drawing: ArrowDrawing, under: [(id: ShapeID, shape: ShapeGeometry)])] = []
        var behind = 0
        for record in keys where record.kind == arrowKind {
            guard let arrow = record.typed(as: Arrow.self), arrow.props.start.binding?.part != nil || arrow.props.end.binding?.part != nil,
                  let place = places[record.id], let geometry = shapes.geometry(of: record.id), !geometry.isHidden,
                  let drawing = geometry.arrowDetail?.drawing else { continue }
            let ends = Set([arrow.props.start.binding?.shapeID, arrow.props.end.binding?.shapeID].compactMap { $0 })
            let bounds = drawing.whole.boundingBoxOfPath
            let under = cards.lazy.filter { $0.place > place && $0.shape.bounds.intersects(bounds) && !ends.contains($0.id) }.map { ($0.id, $0.shape) }
            guard !under.isEmpty else { continue }
            passing.append((arrow, geometry, drawing, Array(under)))
            if arrow.props.behind { behind += 1 }
        }
        // A program's board may have hundreds of them, and so many strokes over the cards are what `behind` is asked for to be rid of.
        let behindStrength = 1 - ArrowCrowd.thinning(of: CGFloat(behind))
        for (arrow, geometry, drawing, under) in passing {
            let strength = arrow.props.behind && !editor.isMarked(arrow.id) ? behindStrength : 1
            guard strength > 0 else { continue }
            let bounds = drawing.whole.boundingBoxOfPath
            let covers = CGMutablePath(), words = CGMutablePath()
            for (card, shape) in under {
                let offset = overlay.worldDrawingOffset(of: card)
                let move = CGAffineTransform(translationX: offset.x, y: offset.y)
                covers.addLines(between: shape.outline, transform: move)
                covers.closeSubpath()
                // Where its rows' words are written: each row's two ends, drawn quieter.
                for part in shape.parts.shownFrames where part.whole.intersects(bounds) {
                    let rect = part.whole, left = rect.width * ArrowStyle.underCardWordsLeft, right = rect.width * ArrowStyle.underCardWordsRight
                    words.addRect(CGRect(x: rect.minX, y: rect.minY, width: left, height: rect.height).applying(move))
                    words.addRect(CGRect(x: rect.maxX - right, y: rect.minY, width: right, height: rect.height).applying(move))
                }
            }
            let skeleton = overlay.drawsSkeleton(of: arrow.id)
            let width = skeleton ? max(geometry.arrowDetail?.width ?? ArrowStyle.strokeWidth, ArrowStyle.skeletonLineWidth / overlay.zoom)
                                 : geometry.arrowDetail?.width ?? ArrowStyle.strokeWidth
            let body = skeleton ? ArrowDefinition.skeletonBody(of: drawing, atZoom: overlay.zoom) : drawing.body
            let offset = overlay.worldDrawingOffset(of: arrow.id)
            let color = editor.service(ColorBook.self)?.colors(of: arrow)?.solid ?? ArrowStyle.underCardColor.cgColor
            let fade = editor.service(ArrowLevels.self)?.fade(of: arrow.id)
            let around = bounds.insetBy(dx: -width * 4 - abs(offset.x), dy: -width * 4 - abs(offset.y)).union(covers.boundingBoxOfPath)
            // The stretch in the world, where the covering shapes are drawn: first outside the words, then inside them, quieter.
            for (opacity, inWords) in [(ArrowStyle.underCardOpacity, false), (ArrowStyle.underCardWordsOpacity, true)] {
                if inWords && words.isEmpty { continue }
                cg.saveGState()
                cg.addPath(covers)
                cg.clip()
                if !words.isEmpty {
                    if inWords {
                        cg.addPath(words)
                        cg.clip()
                    } else {
                        cg.addRect(around)
                        cg.addPath(words)
                        cg.clip(using: .evenOdd)
                    }
                }
                // Then the line as it is drawn, moved by its own offset (while it glides or shakes), and its label's cut as the render
                // leaves it, in the same space (review U9-C7).
                cg.translateBy(x: offset.x, y: offset.y)
                if !skeleton, let label = geometry.label {
                    cg.addRect(bounds.union(label).insetBy(dx: -width * 4, dy: -width * 4))
                    cg.addPath(ArrowLabels.cut(label))
                    cg.clip(using: .evenOdd)
                }
                cg.setStrokeColor(color)
                cg.setLineWidth(width)
                cg.setLineCap(.butt)
                cg.setLineJoin(.round)
                cg.stroke(body, fading: fade, opacity: strength * opacity * overlay.dimmedOpacity(of: arrow.id))
                cg.restoreGState()
            }
        }
    }
}

extension ArrowStyle {
    /// The stretch of a key a card covers, drawn over the card: in this gray (an arrow with no color of its own), the same in both
    /// appearances, at this opacity, so it reads on the kit's light paper and on a dark card alike as a line passing under.
    static let underCardColor = NSColor(white: 0.42, alpha: 1)
    static let underCardOpacity: CGFloat = 0.55
    /// The same through a row's words (its two ends), where it would strike through a name or a type.
    static let underCardWordsOpacity: CGFloat = 0.28
    /// The shares of a row, from its left and from its right, where its words are written (a name and a type).
    static let underCardWordsLeft: CGFloat = 0.4
    static let underCardWordsRight: CGFloat = 0.4
}
