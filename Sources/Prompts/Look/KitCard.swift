import Canvas
import CoreGraphics

/// A card of the kit's, a file or a prompt: as wide as it's made and as tall as what it holds. Only its width is given by hand, what's
/// below it moves down as it grows, and its arrows go with it.
protocol PromptKitCard: LaidOutBox, CustomSizing, MakesRoomAsItGrows, TakesBoundShapes {}

extension PromptKitCard {
    var roomKeptBelow: CGFloat { PromptStyle.roomKeptBelow }

    func size(_ shape: inout ShapeRecord<Props>, to frame: CGRect, giving axes: SizeAxes, in context: ShapeContext) {
        shape.props.frame.origin = frame.origin
        if axes.contains(.width) { shape.props.frame.size.width = frame.width }
    }

    func resizedAxes(of shape: ShapeRecord<Props>) -> SizeAxes { .width }
}

extension CanvasEditor {
    /// Where a card put down by another goes: at `spot`, or as far under it as is clear of what's there with the row of titles over each of them;
    /// what `card`, the other, is in is round both. `passing` is one on its way there.
    func clearSpot(_ spot: CGRect, around card: CGRect, passing: ShapeID? = nil) -> CGRect {
        let kept = PromptStyle.roomKeptBelow
        var spot = spot
        while let lowest = paintOrder(in: spot.insetBy(dx: 0, dy: -kept)).compactMap({ record -> CGFloat? in
            guard record.box != nil, record.id != passing, let frame = shapeContext.frame(of: record), !frame.contains(card),
                  frame.maxX > spot.minX, frame.minX < spot.maxX, frame.maxY > spot.minY - kept, frame.minY < spot.maxY + kept else { return nil }
            return frame.maxY
        }).max() {
            spot.origin.y = lowest + kept
        }
        return spot
    }
}
