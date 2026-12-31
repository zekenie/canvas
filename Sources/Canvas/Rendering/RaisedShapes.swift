import AppKit
import CoreGraphics
import Geometry

// Shapes raised: drawn up off the board for now, over everything on it, with nothing of them changed (`registrar.raisesShapes`). A frame
// draws the board without them, then each through a transform of its own, with what goes with it: what plugins paint on it, its outline, and
// what overlays draw on it.

/// A shape raised off the board. Whatever goes by where a shape is goes by where it lies: hits, what is bound to it, pictures of the board.
///
/// One that holds shapes comes up as the paper under them: what lies on it, and the lines that cross its edge, are drawn over it again
/// where they lie, so each line still meets its ends.
public struct RaisedShape {
    public let id: ShapeID
    /// From where it lies to where it is drawn, in world units: a scale and a move.
    public let transform: CGAffineTransform
    /// Where its bounds are drawn once it is all the way up (world units), and how much of the way it is (0 to 1): what a render that draws
    /// up to the shape's edge goes by (`RenderContext.raised(_:)`).
    public let settled: CGRect
    public let risen: CGFloat
    /// The part of it drawn up there, in world units where it lies (an arrow's words; an empty path for one without); nil for all of it. The
    /// rest of it is drawn nowhere: its plugin draws that (`ShapeRaising.drawUnder(_:in:)`). Its outline stays on the board.
    public let part: CGPath?
    /// How much of it shows. Under 1 it is drawn where it lies too, and this over that: with less motion asked for it fades in up there.
    public let opacity: CGFloat
    /// What of it is in front of its own selection, in world units where it lies, nil for nothing: a question hung off a card, to be
    /// answered. Its outlines are drawn round this, not through it, and no handle there is shown or pressed (`editor.frontOfSelection(of:)`).
    public let front: CGPath?

    public init(_ id: ShapeID, through transform: CGAffineTransform, settled: CGRect, risen: CGFloat, part: CGPath? = nil, opacity: CGFloat = 1,
                front: CGPath? = nil) {
        self.id = id
        self.transform = transform
        self.settled = settled
        self.risen = risen
        self.part = part
        self.opacity = opacity
        self.front = front
    }
}

extension CanvasEditor {
    /// What of a shape that's up is in front of its own selection (`RaisedShape.front`), in world units: for what draws or presses a mark of
    /// the selection's there, a handle, or the outline of the shape typed in.
    public func frontOfSelection(of id: ShapeID) -> CGPath? {
        registry.raisings.lazy.compactMap { raising in self.askingMarks { raising.raised(in: self) }.first { $0.id == id }?.front }.first
    }
}

/// What raises shapes off the board (`registrar.raisesShapes`).
@MainActor
public protocol ShapeRaising {
    /// The shapes up now, each once: they are drawn in paint order, one that holds shapes under every other. Asked once a frame; none, at no
    /// cost, while nothing is up. The shape being edited isn't raised, as its editing view lies on the board. What it asks of the board to say
    /// so is answered as if nothing were marked.
    func raised(in editor: CanvasEditor) -> [RaisedShape]

    /// The shadows of some of them, over the board and under every one of those, in world units, each as faint as its shape is.
    func drawShadows(of shapes: [RaisedShape], in context: OverlayContext)

    /// What lies just under one of them, over those drawn before it, in world units: the line an arrow's words are on. It is part of one
    /// picture with the shape, so it fades with it. Default: nothing.
    func drawUnder(_ shape: RaisedShape, in context: OverlayContext)
}

extension ShapeRaising {
    public func drawUnder(_ shape: RaisedShape, in context: OverlayContext) {}
}

extension PluginRegistrar {
    /// Shapes drawn up off the board for now (`ShapeRaising`). Several plugins' are drawn in plugin order.
    public mutating func raisesShapes(_ raising: any ShapeRaising) {
        contribute(raising, to: CorePoints.Raisings.self)
    }
}

extension Registry {
    var raisings: [any ShapeRaising] { contributions(to: CorePoints.Raisings.self).map(\.value) }
}

extension RenderContext {
    /// How a shape this one ends at is raised off the board this frame, for what a render draws up to its edge (an arrow's head, which its
    /// edge would cut across): nil for one that lies on it, and for one that holds shapes, over which its lines are drawn again whole.
    public func raised(_ id: ShapeID) -> RaisedShape? { raisedShapes[id] }
}

/// What's dragged into a shape painted over it (`editor.carriedOverHint`), drawn over that one: whole over a container, which it goes on
/// lying in, and half over any other, whose lit part shows through it.
private struct CarriedOverHint: ShapeRaising {
    func raised(in editor: CanvasEditor) -> [RaisedShape] {
        guard let hint = editor.hintedShapeID, !editor.carriedOverHint.isEmpty, let over = editor.document[hint] else { return [] }
        let view = editor.camera.toWorld(CGRect(origin: .zero, size: editor.viewportSize)), context = editor.shapeContext
        let opacity = editor.registry.isContainer(over) ? 1 : Style.carriedOpacity
        return editor.carriedOverHint.compactMap { id in
            guard let bounds = context.geometry(of: id)?.bounds, bounds.intersects(view) else { return nil }
            return RaisedShape(id, through: .identity, settled: bounds, risen: 0, opacity: opacity)
        }
    }

    func drawShadows(of _: [RaisedShape], in _: OverlayContext) {}
}

/// Which shapes a part of a frame is for: the board's, less those raised off it; or some of them alone, one that is up or what lies on it.
struct FramePass {
    /// Those it is for, back to front; nil for the board.
    let only: [AnyShapeRecord]?
    private let members: Set<ShapeID>
    /// Those not drawn on the board, and of them the ones whose outline goes with them.
    private let away: Set<ShapeID>
    private let outlinedAway: Set<ShapeID>

    /// The board, less what is raised off it.
    init(boardWithout raised: [RaisedShape]) {
        only = nil
        members = []
        away = Set(raised.lazy.filter { $0.opacity >= 1 }.map(\.id))
        outlinedAway = Set(raised.lazy.filter { $0.opacity >= 1 && $0.part == nil }.map(\.id))
    }

    init(only shapes: [AnyShapeRecord]) {
        only = shapes
        members = Set(shapes.lazy.map(\.id))
        (away, outlinedAway) = ([], [])
    }

    func draws(_ id: ShapeID) -> Bool { only == nil ? !away.contains(id) : members.contains(id) }
    func outlines(_ id: ShapeID) -> Bool { only == nil ? !outlinedAway.contains(id) : members.contains(id) }
}

extension OverlayContext {
    /// The shapes in a world rect that what is drawn now is for, back to front: what an overlay that decorates shapes goes through. They are
    /// the board's there (`editor.paintOrder(in:)`, which is for asking what is on it) but while one is raised off it
    /// (`registrar.raisesShapes`): that one isn't among the board's, and is the only one as what goes with it is drawn.
    public func paintOrder(in rect: CGRect) -> [AnyShapeRecord] {
        guard let pass else { return editor.paintOrder(in: rect) }
        guard let only = pass.only else { return editor.paintOrder(in: rect).filter { pass.draws($0.id) } }
        return only.filter { shapes.geometry(of: $0.id)?.isHidden != true }
    }

    /// Whether what is drawn now is for a shape: what an overlay that draws for one it knows of (the one hovered) asks first.
    public func draws(_ id: ShapeID) -> Bool { pass?.draws(id) ?? true }

    /// Whether what is drawn now is for the board, rather than for a shape raised off it: for what an overlay draws once a frame, on none.
    public var isForBoard: Bool { pass?.only == nil }

    /// This context, for some of its shapes alone.
    func only(_ records: [AnyShapeRecord]) -> OverlayContext {
        var context = OverlayContext(cg: cg, editor: editor, shapes: shapes, visibleRect: visibleRect, drawsSkeletons: drawsSkeletons,
                                     tintedRings: tintedRings, dim: dim, leftOut: leftOut, pendingShapes: [], pendingContext: shapes)
        context.pass = FramePass(only: records)
        return context
    }
}

/// The shapes a frame draws up off the board, by what raises them.
@MainActor
struct RaisedShapes {
    private let raisings: [(raising: any ShapeRaising, shapes: [RaisedShape])]

    init(_ editor: CanvasEditor) {
        let document = editor.document, editing = editor.editingShapeID
        var known: Set<ShapeID> = []
        let raising: [any ShapeRaising] = editor.registry.raisings + [CarriedOverHint()]
        raisings = raising.compactMap { raising in
            let shapes = editor.askingMarks { raising.raised(in: editor) }.filter { $0.id != editing && $0.opacity > 0 && document[$0.id]?.isOpaque == false && known.insert($0.id).inserted }
            return shapes.isEmpty ? nil : (raising, shapes)
        }
    }

    var isEmpty: Bool { raisings.isEmpty }
    var all: [RaisedShape] { raisings.flatMap(\.shapes) }

    /// What the renders of the frame are told is up (`RenderContext.raised(_:)`).
    func ends(in editor: CanvasEditor) -> [ShapeID: RaisedShape] {
        var ends: [ShapeID: RaisedShape] = [:]
        for shape in all where shape.part == nil && editor.document[shape.id].map(editor.registry.isContainer) == false { ends[shape.id] = shape }
        return ends
    }

    /// Draws them over the board, in world units: first each that holds shapes, its shadow, its paper and what lies on it; then every other's
    /// shadow, and then each of those.
    func draw(with frame: Frame, in editor: CanvasEditor) {
        let context = frame.overlayContext, cg = context.cg, registry = editor.registry
        for (raising, shapes) in raisings {
            let order = Dictionary(uniqueKeysWithValues: shapes.map { ($0.id, $0) })
            let sorted = editor.inPaintOrder(shapes.map(\.id)).compactMap { record in order[record.id].map { (record: record, shape: $0) } }
            let holders = sorted.filter { registry.isContainer($0.record) }, others = sorted.filter { !registry.isContainer($0.record) }
            func isolated(_ draw: () -> Void) {
                cg.saveGState()
                cg.beginPath()
                draw()
                cg.beginPath()
                cg.restoreGState()
            }
            for holder in holders {
                isolated { raising.drawShadows(of: [holder.shape], in: context) }
                layer(holder.shape, in: cg) { draw(holder.shape, holder.record, with: frame, in: editor) }
                drawWhatLies(on: holder.shape, holder.record, but: Set(order.keys), with: frame, in: editor)
            }
            guard !others.isEmpty else { continue }
            isolated { raising.drawShadows(of: others.map(\.shape), in: context) }
            for other in others {
                layer(other.shape, in: cg) {
                    isolated { raising.drawUnder(other.shape, in: context) }
                    draw(other.shape, other.record, with: frame, in: editor)
                }
            }
        }
    }

    /// Draws one, with what goes with it.
    private func draw(_ shape: RaisedShape, _ record: AnyShapeRecord, with frame: Frame, in editor: CanvasEditor) {
        guard shape.part?.isEmpty != true else { return }
        let context = frame.overlayContext.only([record]), cg = context.cg
        cg.concatenate(shape.transform)
        if let part = shape.part {
            cg.addPath(part)
            cg.clip()
        }
        frame.drawShape(record, context)
        if shape.part == nil {
            cg.saveGState()
            if let front = shape.front { cg.clip(outside: front) }
            frame.drawOutlines(context.pass)
            cg.restoreGState()
        }
        drawOverlays(with: context)
    }

    /// Draws what lies on one that holds shapes, over its paper and cut to that: what is painted after it on its ground, and every line there
    /// that reaches it, where they lie, with what goes with them.
    private func drawWhatLies(on holder: RaisedShape, _ record: AnyShapeRecord, but raised: Set<ShapeID>, with frame: Frame, in editor: CanvasEditor) {
        let cg = frame.overlayContext.cg, shapes = frame.overlayContext.shapes
        guard let ground = shapes.geometry(of: holder.id)?.bounds, let edge = editor.registry.indicatorPath(of: record, in: shapes) else { return }
        var transform = holder.transform
        let paper = edge.copy(using: &transform) ?? edge
        let there = editor.paintOrder(in: paper.boundingBoxOfPath.union(ground))
        guard let place = there.firstIndex(where: { $0.id == holder.id }) else { return }
        let lying = there[(place + 1)...].filter { record in
            guard !raised.contains(record.id), let geometry = shapes.geometry(of: record.id) else { return false }
            return !geometry.isClosed || geometry.bounds.intersects(ground)
        }
        let context = frame.overlayContext.only(Array(lying))
        layer(holder, in: cg) {
            cg.addPath(paper)
            cg.clip()
            frame.drawFloor?(holder.id, 1)
            for record in lying {
                frame.paint(record)
                if editor.registry.isContainer(record) { frame.drawFloor?(record.id, 1) }
            }
            frame.drawOutlines(context.pass)
            drawOverlays(with: context)
        }
    }

    /// Draws, in view points, what an overlay draws there on each of them.
    func draw(_ overlay: any CanvasOverlay, with context: OverlayContext) {
        guard overlay.followsRaisedShapes else { return }
        let cg = context.cg, camera = context.editor.camera
        let toView = CGAffineTransform(translationX: -camera.origin.x, y: -camera.origin.y).concatenating(CGAffineTransform(scaleX: camera.zoom, y: camera.zoom))
        for shape in all where shape.part == nil {
            guard let record = context.editor.document[shape.id] else { continue }
            layer(shape, in: cg) {
                cg.concatenate(toView.inverted().concatenating(shape.transform).concatenating(toView))
                overlay.draw(in: context.only([record]))
            }
        }
    }

    private func drawOverlays(with context: OverlayContext) {
        for overlay in context.editor.registry.overlays where overlay.space == .world && overlay.followsRaisedShapes {
            context.cg.saveGState()
            context.cg.beginPath()
            overlay.draw(in: context)
            context.cg.beginPath()
            context.cg.restoreGState()
        }
    }

    /// Draws with a fresh graphics state, as faint as the shape is.
    private func layer(_ shape: RaisedShape, in cg: CGContext, _ draw: () -> Void) {
        cg.saveGState()
        cg.beginPath()
        if shape.opacity < 1 {
            cg.setAlpha(shape.opacity)
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        draw()
        if shape.opacity < 1 { cg.endTransparencyLayer() }
        cg.beginPath()
        cg.restoreGState()
    }

    /// How the frame under way draws what they are drawn with.
    struct Frame {
        let overlayContext: OverlayContext
        /// A shape, with what is painted on it, as what that is painted in says it is up.
        let drawShape: (AnyShapeRecord, OverlayContext) -> Void
        /// The same as the board has it: its light under it where it is painted under others.
        let paint: (AnyShapeRecord) -> Void
        /// What lies on the ground of a shape that holds shapes.
        let drawFloor: ((ShapeID?, CGFloat) -> Void)?
        /// The outlines of the shapes a part of the frame is for.
        let drawOutlines: (FramePass?) -> Void
    }
}

extension CGContext {
    /// Clips to everywhere but inside `path`.
    public func clip(outside path: CGPath) {
        beginPath()
        addRect(boundingBoxOfClipPath.insetBy(dx: -1, dy: -1))
        addPath(path)
        clip(using: .evenOdd)
    }
}
