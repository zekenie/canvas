import Canvas
import CoreGraphics

/// Where a pill (`EdgePill`) goes at the view's edge for a shape that is out of it, in view points. Pure.
public enum EdgeLayout {
    /// Whether enough of a shape shows in the view to be told there (`EdgeStyle.leastShown`).
    public static func isIn(_ shape: CGRect, _ view: CGRect) -> Bool {
        let least = EdgeStyle.leastShown
        return shape.maxX >= view.minX + least && shape.minX <= view.maxX - least && shape.maxY >= view.minY + least && shape.minY <= view.maxY - least
    }

    /// Where a pill of `size` goes for `shape`, which isn't in the view: at the edge it's past, level with it, clear of `occupied`, which it
    /// joins; and the way from the middle of the view to it, in radians, clockwise from the right. For one on another board (nil) there is no
    /// way to it from here: along the bottom, in the middle. One with no room left lies where it would have been.
    public static func place(_ size: CGSize, for shape: CGRect?, in rect: CGRect, clearOf occupied: inout [CGRect]) -> (rect: CGRect, angle: CGFloat?) {
        let inner = rect.insetBy(dx: EdgeStyle.inset, dy: EdgeStyle.inset), least = EdgeStyle.leastShown
        guard let shape else { return (settle(low(size, in: rect), sideways: true, in: inner, clearOf: &occupied), nil) }
        func within(_ low: CGFloat, _ high: CGFloat, _ value: CGFloat) -> CGFloat { max(low, min(high, value)) }
        let at = CGRect(x: within(inner.minX, inner.maxX - size.width, shape.midX - size.width / 2),
                        y: within(inner.minY, inner.maxY - size.height, shape.midY - size.height / 2), width: size.width, height: size.height)
        // Past a side, it moves up and down it; past the top or the bottom alone, along it.
        let sideways = shape.maxX >= rect.minX + least && shape.minX <= rect.maxX - least
        return (settle(at, sideways: sideways, in: inner, clearOf: &occupied), atan2(shape.midY - rect.midY, shape.midX - rect.midX))
    }

    /// Where pills of `sizes` go for shapes on other boards, to be read in order: side by side along the bottom, in the middle, clear of
    /// `occupied`. As many of them as there is room for, and the first even where there is none.
    public static func row(_ sizes: [CGSize], in rect: CGRect, clearOf occupied: [CGRect]) -> [CGRect] {
        let inner = rect.insetBy(dx: EdgeStyle.inset, dy: EdgeStyle.inset), gap = EdgeStyle.gap
        for count in sizes.indices.reversed().map({ $0 + 1 }) {
            let sizes = sizes.prefix(count), size = CGSize(width: sizes.reduce(-gap) { $0 + $1.width + gap }, height: sizes.map(\.height).max() ?? 0)
            let middle = low(size, in: rect)
            guard let row = clear(middle, sideways: true, in: inner, of: occupied) ?? (count == 1 ? middle : nil) else { continue }
            var x = row.minX
            return sizes.map { size in
                defer { x += size.width + gap }
                return CGRect(x: x, y: row.maxY - size.height, width: size.width, height: size.height)
            }
        }
        return []
    }

    /// Along the bottom of `rect`, in the middle.
    private static func low(_ size: CGSize, in rect: CGRect) -> CGRect {
        CGRect(x: rect.midX - size.width / 2, y: rect.maxY - EdgeStyle.inset - size.height, width: size.width, height: size.height)
    }

    /// `rect` moved along its edge by as little as clears `occupied`, which it joins; where it is if nowhere along it does.
    static func settle(_ rect: CGRect, sideways: Bool, in inner: CGRect, clearOf occupied: inout [CGRect]) -> CGRect {
        let settled = clear(rect, sideways: sideways, in: inner, of: occupied) ?? rect
        occupied.append(settled)
        return settled
    }

    private static func clear(_ rect: CGRect, sideways: Bool, in inner: CGRect, of occupied: [CGRect]) -> CGRect? {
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
        return candidates.filter(isClear).min { moved($0) < moved($1) }
    }
}
