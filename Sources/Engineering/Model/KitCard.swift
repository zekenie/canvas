import Canvas
import CoreGraphics
import Titles

// What the kit's kinds that are drawn as a card on its paper share, said once. A card is a box on the kit's paper whose width is its
// own (a resize by hand, `size:`) and whose height is what it holds, laid out from it and kept in step with it wherever it is made
// from properties (`DerivedProps`): a table, an API, a class, an endpoint standing alone. A database is a region, not a card. What
// a card does with its rows is each kind's own (the table settles its rules before its height is worked out), so `derive`,
// `laidOutSize` and the draw stay with the kind; these are the parts that were the same in each.

/// A kind drawn as a card on the kit's paper: a box as wide as its frame stores and as tall as it holds, outlined as the paper is,
/// resized by its corners alone (no handle at a side's middle: its height isn't given by hand), and taking what is bound to it along
/// (the core's `TakesBoundShapes`): deleting one deletes the arrows bound to it ("Delete API and 3 Arrows"), taking a row out the
/// arrows at it ("Delete Endpoint and 3 Arrows"), and a copy of several takes the arrows among them; a pill for one on another board
/// keeps its arrow, dashed. Conform in an extension; the kind writes `derive` and `laidOutSize`, which are its height.
@MainActor
protocol KitCard: CustomSizing, DerivedProps, LaidOutBox, TakesBoundShapes {}

extension KitCard {
    /// Given a frame (a resize, `size:`), it takes its place and its width; its height stays what it holds.
    func size(_ shape: inout ShapeRecord<Props>, to frame: CGRect, giving axes: SizeAxes, in context: ShapeContext) {
        shape.props.frame.origin = frame.origin
        if axes.contains(.width) { shape.props.frame.size.width = frame.width }
        derive(&shape.props)
    }

    /// Its height is its rows': only its width is given by hand, so it is resized by its corners (no handle on a row's end).
    func resizedAxes(of shape: ShapeRecord<Props>) -> SizeAxes { .width }

    func indicatorPath(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGPath {
        KitStyle.paperPath(context.frame(of: shape))
    }
}

/// A card whose rows are typed in the line editor, and that makes room as they grow: a table, an API and a class. Edited, its name is
/// typed in its pill above its paper (the editing frame takes in the pill's row), and its rows are typed in the line editor, which
/// reads and writes the board shown only, so it isn't edited where a mirror shows it. The kind writes `makeEditingView` and the step's name.
@MainActor
protocol KitRowsCard: KitCard, Editable, MakesRoomAsItGrows {}

extension KitRowsCard {
    func editingFrame(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGRect? {
        TitleField.editingFrame(around: context.frame(of: shape), zoom: context.zoom)
    }

    var editsThroughStandIn: Bool { false }

    /// A push from its growth leaves the room the kit keeps below and beside its rows (`KitStyle`).
    var roomKeptBelow: CGFloat { KitStyle.roomKeptBelow }
    var roomKeptBeside: CGFloat { KitStyle.roomKeptBeside }
}
