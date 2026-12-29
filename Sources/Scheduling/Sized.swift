import Canvas
import CoreGraphics

/// A schedulable kind's size: as long as its slot while it has one, so it lies among a day's meetings, and its own without. Its edges give
/// the slot, a quarter hour at a time, and nothing else: how wide it is is the lane's. Conform in an extension, saying only
/// `unscheduledSize`.
public protocol SlotSized: LaidOutBox, CustomSizing {
    /// How big it is with no time.
    func unscheduledSize(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGSize
}

extension SlotSized {
    public func laidOutSize(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGSize {
        shape[SlotProperty.self].map(HourScale.size) ?? unscheduledSize(of: shape, in: context)
    }

    public func isResizable(_ shape: ShapeRecord<Props>, in context: ShapeContext) -> Bool { shape[SlotProperty.self] != nil }

    public func resizedAxes(of shape: ShapeRecord<Props>) -> SizeAxes { .height }

    /// The times `frame`'s top and foot are nearest, a quarter hour at least; where the box is follows its start. With no time it takes `frame`
    /// as a box does, where its size is its own to give: a kind that works its size out (a pull request's) keeps it.
    public func size(_ shape: inout ShapeRecord<Props>, to frame: CGRect, giving: SizeAxes, in context: ShapeContext) {
        guard let slot = shape[SlotProperty.self] else {
            var sized = shape
            sized.frame = frame
            if unscheduledSize(of: sized, in: context) == frame.size { shape = sized }
            return
        }
        guard giving.contains(.height) else { return }
        let was = CGRect(origin: shape.frame.origin, size: HourScale.size(of: slot))
        func steps(_ distance: CGFloat) -> Int { Int((distance / HourScale.height(ofMinutes: Slot.step)).rounded()) * Slot.step }
        let top = steps(frame.minY - was.minY), foot = steps(frame.maxY - was.maxY)
        guard top != 0 || foot != 0 else { return }
        let start = min(max(slot.start + top, 0), top != 0 ? slot.end - Slot.step : Slot.day - Slot.step)
        let end = min(max(slot.end + foot, start + Slot.step), Slot.day)
        shape[SlotProperty.self] = Slot(start: start, end: end)
        shape.frame.origin.y += HourScale.height(ofMinutes: start - slot.start)
    }
}
