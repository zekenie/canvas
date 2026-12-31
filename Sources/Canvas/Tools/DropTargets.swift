import CoreGraphics

// Shapes dragged over a part of another shape that takes them instead of being moved: a plugin says so
// (`registrar.dropTarget`), and `TranslatingSession` lights it and, on the release, does it.

/// What would take the shapes a drag holds, were they let go now (`PluginRegistrar.dropTarget`).
@MainActor
public struct DropTarget {
    /// The shape that takes them, lit as the hint, with a part of it (`editor.hintedPart`); not one being dragged.
    public var shape: ShapeID
    public var part: PartID?
    /// What the drag's undo step is called, then.
    public var step: String
    /// Takes them: run once they're back where the drag began, in a transaction of the drag's step. It may write the shape,
    /// and may delete them.
    public var take: @MainActor (inout Transaction) -> Void

    /// Why `shape` won't have what's over it: nothing takes it, `shape` isn't lit, and let go there it goes back and shakes.
    public private(set) var refusal: String?

    /// What's let go over `shape` that it won't have, `why` heard.
    public static func refusing(_ shape: ShapeID, saying why: String) -> DropTarget {
        var target = DropTarget(shape, step: "") { _ in }
        target.refusal = why
        return target
    }

    public init(_ shape: ShapeID, part: PartID? = nil, step: String, take: @escaping @MainActor (inout Transaction) -> Void) {
        self.shape = shape
        self.part = part
        self.step = step
        self.take = take
    }
}

extension PluginRegistrar {
    /// Shapes dragged over a part of another shape that would take them rather than move there: `target` says what would
    /// take `ids` (what's dropped: not what a container among them carries, nor a read-only one left behind) with the
    /// pointer where it is, or nil to leave the drag a move. Asked at every event of a drag past the threshold and again at
    /// its release, so it's cheap and changes nothing: on a board with nothing it takes for, it asks neither `shape(at:)` nor
    /// `paintOrder(in:)`, which work out what the drag has moved as they're asked, in the input event. The first plugin's
    /// that answers is the one, in plugin order, before any container is hinted. Not asked of a drag of shapes just put down or copied. A kit switches it.
    ///
    /// Let go there, what was dragged goes back where it was, and `take` runs: the drag's one undo step. A shape that can't
    /// change takes nothing, as a read-only container doesn't: it isn't lit, what's let go on it goes back, the press
    /// leaving no step, and it shakes.
    public mutating func dropTarget(_ target: @escaping @MainActor (CanvasEditor, _ ids: [ShapeID], Pointer) -> DropTarget?) {
        contribute(target, to: CorePoints.DropTargets.self)
    }
}

extension CorePoints {
    enum DropTargets: ExtensionPoint, KitSwitched {
        typealias Contribution = @MainActor (CanvasEditor, [ShapeID], Pointer) -> DropTarget?
        static var owner: PluginID { .core }
    }
}
