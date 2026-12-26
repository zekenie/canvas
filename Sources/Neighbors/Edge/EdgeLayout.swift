import Canvas
import CoreGraphics

/// Where a pill goes at the view's edge for a shape that is out of it, in view points. Pure.
enum EdgeLayout {
    /// Whether enough of a shape shows in the view to be told there (`EdgeStyle.leastShown`).
    static func isIn(_ shape: CGRect, _ view: CGRect) -> Bool {
        let least = EdgeStyle.leastShown
        return shape.maxX >= view.minX + least && shape.minX <= view.maxX - least && shape.maxY >= view.minY + least && shape.minY <= view.maxY - least
    }

    /// Where a pill of `size` goes for `shape`, which isn't in the view: at the edge it's past, level with it, clear of `occupied`, which it
    /// joins; and the way from the middle of the view to it, in radians, clockwise from the right. For one on another board (nil) there is no
    /// way to it from here: along the bottom, in the middle. One with no room left lies where it would have been.
    static func place(_ size: CGSize, for shape: CGRect?, in rect: CGRect, clearOf occupied: inout [CGRect]) -> (rect: CGRect, angle: CGFloat?) {
        let inner = rect.insetBy(dx: EdgeStyle.inset, dy: EdgeStyle.inset), least = EdgeStyle.leastShown
        guard let shape else {
            let at = CGRect(x: rect.midX - size.width / 2, y: inner.maxY - size.height, width: size.width, height: size.height)
            return (settle(at, sideways: true, in: inner, clearOf: &occupied), nil)
        }
        func within(_ low: CGFloat, _ high: CGFloat, _ value: CGFloat) -> CGFloat { max(low, min(high, value)) }
        let at = CGRect(x: within(inner.minX, inner.maxX - size.width, shape.midX - size.width / 2),
                        y: within(inner.minY, inner.maxY - size.height, shape.midY - size.height / 2), width: size.width, height: size.height)
        // Past a side, it moves up and down it; past the top or the bottom alone, along it.
        let sideways = shape.maxX >= rect.minX + least && shape.minX <= rect.maxX - least
        return (settle(at, sideways: sideways, in: inner, clearOf: &occupied), atan2(shape.midY - rect.midY, shape.midX - rect.midX))
    }

    /// `rect` moved along its edge by as little as clears `occupied`, which it joins.
    static func settle(_ rect: CGRect, sideways: Bool, in inner: CGRect, clearOf occupied: inout [CGRect]) -> CGRect {
        let gap = EdgeStyle.gap
        func isClear(_ candidate: CGRect) -> Bool {
            inner.insetBy(dx: -0.5, dy: -0.5).contains(candidate) && !occupied.contains { $0.insetBy(dx: -gap + 0.5, dy: -gap + 0.5).intersects(candidate) }
        }
        // Where it is, or just past one side or the other of something in the way.
        var candidates = [rect]
        for other in occupied {
            for past in sideways ? [other.maxX + gap - rect.minX, other.minX - gap - rect.maxX] : [other.maxY + gap - rect.minY, other.minY - gap - rect.maxY] {
                candidates.append(rect.offsetBy(dx: sideways ? past : 0, dy: sideways ? 0 : past))
            }
        }
        func moved(_ candidate: CGRect) -> CGFloat { abs(candidate.minX - rect.minX) + abs(candidate.minY - rect.minY) }
        let settled = candidates.filter(isClear).min { moved($0) < moved($1) } ?? rect
        occupied.append(settled)
        return settled
    }
}
