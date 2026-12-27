import CoreGraphics

/// What a plugin paints on shapes as part of how they look for now, with nothing of them changed (`registrar.shapePaint`): ink over
/// one of a card's rows, a card's paper lighter. It is drawn where the shape is painted, just after it, so it lies over the shape's
/// own words and under whatever the board paints over the shape (a card that lies on it, an arrow), which what an overlay draws, after
/// every shape, can't. A shape painted on is marked (`editor.isMarked`), so it is drawn as itself.
@MainActor
public protocol ShapePaint {
    /// The shapes it paints on now. Asked once a frame, and of each shape a plugin leaves out: what a service keeps. What it asks of the board
    /// to say so is answered as if nothing were marked.
    func painted(in editor: CanvasEditor) -> Set<ShapeID>

    /// Paints on one of them, in world units, with a fresh graphics state; a shape drawn away from where it is (`setDrawingOffset`) is
    /// painted on there, and so is one raised off the board (`registrar.raisesShapes`), which the context tells from one that lies on it
    /// (`OverlayContext.isForBoard`).
    func paint(_ id: ShapeID, in context: OverlayContext)
}

/// How a shape drawn as a line (`StrokedShape`) is drawn, in world units: for what goes along it, or draws it again.
public struct ShapeStrokes {
    /// How wide everything here is stroked, its ends and corners round.
    public let width: CGFloat
    /// What is stroked: the line, less where its words are, and what it is drawn with at its ends.
    public let path: CGPath
    /// The line alone, from its start to its end, whole under its words.
    public let line: CGPath
    /// What it is drawn with at its ends (an arrow's heads), each a subpath; empty for none.
    public let ends: CGPath
}

extension PluginRegistrar {
    /// Something painted on shapes, where each is painted (`ShapePaint`). Several plugins' are drawn in plugin order.
    public mutating func shapePaint(_ paint: any ShapePaint) {
        contribute(paint, to: CorePoints.ShapePaints.self)
    }
}

extension Registry {
    /// How a shape drawn as a line is drawn; nil for any other shape, one kept aside, or one of a kind no plugin defines.
    public func strokes(of shape: AnyShapeRecord, in context: ShapeContext) -> ShapeStrokes? {
        shape.isOpaque ? nil : strokedShapes[shape.kind]?.erasedStrokes(of: shape, in: context)
    }

    var shapePaints: [any ShapePaint] { contributions(to: CorePoints.ShapePaints.self).map(\.value) }
}

/// What is painted on which shapes in one frame.
@MainActor
struct PaintedShapes {
    private let paints: [(paint: any ShapePaint, shapes: Set<ShapeID>)]

    init(_ editor: CanvasEditor) {
        paints = editor.registry.shapePaints.compactMap { paint in
            let shapes = editor.askingMarks { paint.painted(in: editor) }
            return shapes.isEmpty ? nil : (paint, shapes)
        }
    }

    var isEmpty: Bool { paints.isEmpty }

    /// What is painted on a shape, first to last: none for most.
    func paints(on id: ShapeID) -> [any ShapePaint] {
        paints.isEmpty ? [] : paints.lazy.filter { $0.shapes.contains(id) }.map(\.paint)
    }
}
