import AppKit
import Canvas
import CoreGraphics
import Selection

/// Ink on what shapes lie on.
struct HighlightFloor: CanvasOverlay {
    var space: OverlaySpace { .floor }

    func draw(in context: OverlayContext) {
        for scene in context.editor.highlights?.scenes() ?? [] { scene.shown.look.drawOnFloor(scene, in: context) }
    }
}

/// Ink on the shapes themselves.
struct HighlightPaint {}
extension HighlightPaint: ShapePaint {
    func painted(in editor: CanvasEditor) -> Set<ShapeID> {
        guard let highlights = editor.highlights, highlights.isShowing else { return [] }
        return highlights.lastScenes.reduce(into: []) { $0.formUnion($1.shown.look.painted($1)) }
    }

    func paint(_ id: ShapeID, in context: OverlayContext) {
        for scene in context.editor.highlights?.scenes() ?? [] { scene.shown.look.paint(id, scene, in: context) }
    }
}

/// What is held up off the board.
struct HighlightRaising {}
extension HighlightRaising: ShapeRaising {
    /// The scenes of what holds something up, with what each holds.
    @MainActor
    private func held(in editor: CanvasEditor) -> [(look: any RaisingLook, scene: HighlightScene, things: [Lifted])] {
        guard let highlights = editor.highlights, highlights.isShowing else { return [] }
        return highlights.scenes().compactMap { scene in (scene.shown.look as? any RaisingLook).map { ($0, scene, $0.things(scene)) } }
    }

    func raised(in editor: CanvasEditor) -> [RaisedShape] { held(in: editor).flatMap { $0.look.lifting.raised($0.things) } }

    func drawShadows(of shapes: [RaisedShape], in context: OverlayContext) {
        let ids = Set(shapes.lazy.map(\.id))
        for held in held(in: context.editor) { held.look.lifting.drawShadows(of: held.things.filter { ids.contains($0.id) }, held.scene, in: context) }
    }

    func drawUnder(_ shape: RaisedShape, in context: OverlayContext) {
        for held in held(in: context.editor) {
            if let thing = held.things.first(where: { $0.id == shape.id }) { return held.look.lifting.drawUnder(thing, held.scene, in: context) }
        }
    }
}

/// Over the board, in view points: the view left as it slides away, the words, and the labels at the view's edge.
struct HighlightOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        guard let highlights = context.editor.highlights, highlights.isShowing else { return }
        let scenes = highlights.scenes(), now = context.editor.scheduler.now
        for scene in scenes { scene.shown.travel?.draw(at: now, in: context.cg) }
        for scene in scenes { scene.shown.look.drawOver(scene, in: context.cg) }
        guard let last = scenes.last else { return }
        for label in highlights.labels(of: last.shown) {
            let button = AnyHashable(HighlightButton(goal: label.goal))
            context.cg.saveGState()
            label.look.draw(last, context.editor.pressedButton == button ? .pressed : context.editor.hoveredButton == button ? .hovered : .none, context.cg)
            context.cg.restoreGState()
        }
    }
}

struct HighlightMinimap {}
extension HighlightMinimap: MinimapOverlay {
    func draw(in context: MinimapContext) {
        for scene in context.editor.highlights?.scenes() ?? [] { scene.shown.look.draw(scene, in: context) }
    }
}
