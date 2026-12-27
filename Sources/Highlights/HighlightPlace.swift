import Canvas
import CoreGraphics
import Find
import Geometry
import Neighbors
import Selection
import Titles

/// Where a target is drawn on the board shown: itself, or what stands for it there.
struct HighlightPlace {
    enum Form {
        /// A card, or a region that holds shapes.
        case card
        case row
        /// Words, a rect a line.
        case words([CGRect])
        /// A line from one place to another, and how it is drawn.
        case line(ShapeStrokes)
    }

    /// The shape drawn there.
    let shape: ShapeID
    let form: Form
    /// The thing itself, and the whole shape it is on: world units.
    let thing: CGRect
    let card: CGRect
    /// The same in view points.
    let view: CGRect
    let cardView: CGRect
    /// Whether enough of it shows to be seen where the view is.
    let isInView: Bool
    /// Whether the words are of the name it has over it.
    let isName: Bool

    /// What of a card is meant where that isn't all of it: its row, or words on its face, a rect a line (world units). Its name is all of it.
    var bands: [CGRect]? {
        switch form {
        case .row: [thing]
        case .words(let lines): isName ? nil : lines
        case .card, .line: nil
        }
    }
}

extension CanvasEditor {
    /// Where a target on the board shown is, now, or `standIn`, which stands for it there (`HighlightStandIns`); nil where neither is.
    func place(of target: HighlightTarget, standIn: HighlightTarget? = nil) -> HighlightPlace? {
        let context = shapeContext, target = standIn ?? target
        var shape = target.shape
        // One drawn as part of another (an arrow of a bundle) is where that is.
        if context.geometry(of: shape)?.isHidden == true { shape = shapesDrawnByOthers[shape] ?? shape }
        guard let record = document[shape], let geometry = context.geometry(of: shape), !geometry.bounds.isNull, geometry.bounds.isFinite else { return nil }
        var form = HighlightPlace.Form.card, thing = geometry.bounds, isName = false
        switch target.part {
        case .row(let row)?:
            if let frame = geometry.parts.frame(row) { (form, thing) = (.row, frame.whole) }
        case .words(let words)?:
            let lines = rects(of: words).filter { !$0.isEmpty }
            if !lines.isEmpty {
                (form, thing) = (.words(lines), lines.reduce(CGRect.null) { $0.union($1) })
                isName = titleRect(of: shape).map { name in lines.allSatisfy { name.contains($0.center) } } ?? false
            }
        case nil:
            if !geometry.isClosed, let strokes = registry.strokes(of: record, in: context) { form = .line(strokes) }
        }
        let view = camera.toView(thing)
        return HighlightPlace(shape: shape, form: form, thing: thing, card: geometry.bounds, view: view, cardView: camera.toView(geometry.bounds),
                              isInView: EdgeLayout.isIn(view, clearView.rect), isName: isName)
    }

    /// A shape's name, where it stands over it now, or once the view is at `zoom`, in world units; nil for one with none there.
    func nameRect(over id: ShapeID, _ bounds: CGRect, atZoom zoom: CGFloat? = nil) -> CGRect? {
        guard let name = titleRect(of: id, atZoom: zoom ?? camera.zoom), name.minY < bounds.minY else { return nil }
        return name
    }

    /// How far a shape's name stands above it and how wide it is from its left edge, in view points; zero for one with no name over it.
    func nameOver(_ id: ShapeID, _ bounds: CGRect, atZoom zoom: CGFloat? = nil) -> CGSize {
        let zoom = zoom ?? camera.zoom
        return nameRect(over: id, bounds, atZoom: zoom).map { CGSize(width: max(0, $0.maxX - bounds.minX) * zoom, height: (bounds.minY - $0.minY) * zoom) } ?? .zero
    }
}
