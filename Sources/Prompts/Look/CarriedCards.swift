import Canvas
import CoreGraphics
import Geometry

/// Cards carried over what would take them, and where the pointer has them.
typealias Carried = (cards: [ShapeID], over: ShapeID, at: CGPoint)

/// Those cards, small by the pointer, so what they'd go on is read under them.
struct CarriedCards: ShapeRaising {
    /// What's carried as things are; nil for none.
    let carried: @MainActor @Sendable (CanvasEditor) -> Carried?
    /// How much further below, in view points, where something is said at the pointer.
    var drop: @MainActor @Sendable (CanvasEditor) -> CGFloat = { _ in 0 }

    func raised(in editor: CanvasEditor) -> [RaisedShape] {
        guard editor.session != nil, let carried = carried(editor), editor.hintedShapeID == carried.over else { return [] }
        let zoom = editor.camera.zoom, drop = drop(editor), context = editor.shapeContext
        let longest = min(PromptStyle.carriedLength / zoom, (context.frame(of: carried.over)?.width ?? .infinity) * PromptStyle.carriedShare)
        return carried.cards.enumerated().compactMap { index, card in
            guard let bounds = context.geometry(of: card)?.bounds, bounds.width > 0, bounds.height > 0 else { return nil }
            let scale = min(1, longest / max(bounds.width, bounds.height)), offset = (PromptStyle.carriedOffset + CGFloat(index) * PromptStyle.carriedStep) / zoom
            let small = CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY).concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: carried.at.x + offset, y: carried.at.y + (PromptStyle.carriedDrop + drop) / zoom + offset))
            return RaisedShape(card, through: small, settled: bounds.applying(small), risen: 0)
        }
    }

    func drawShadows(of _: [RaisedShape], in _: OverlayContext) {}
}
