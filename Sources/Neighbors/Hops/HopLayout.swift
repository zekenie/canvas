import Canvas
import CoreGraphics

/// A number as it's drawn over the board.
public struct HopMark: Equatable, Sendable {
    public let hop: Hop
    /// In view points: the badge's, or the pill's.
    public internal(set) var rect: CGRect
    /// Whether it's a pill with its name at the view's edge, its shape being out of view or on another board.
    public let isDocked: Bool
    /// The way from the middle of the view to a docked shape, in radians, clockwise from the right; nil for one with no way to it here.
    public let angle: CGFloat?
}

/// Where the numbers are drawn, in view points: each at its shape's corner, or, for a shape out of view or on another board, at the
/// view's edge in a pill with its name. Pure.
enum HopLayout {
    struct Item {
        var hop: Hop
        /// Where the shape is in the view; nil for one on another board.
        var shape: CGRect?
        /// How big its pill is at the edge.
        var dock: CGSize
    }

    /// A mark for each of `items`, in order. The badges are placed first, clear of the view's covered corners; the pills keep clear of
    /// those, the badges and one another, moved along their edge. One with no room left lies where it would have been.
    static func marks(_ items: [Item], in view: ClearView) -> [HopMark] {
        let rect = view.rect, inner = rect.insetBy(dx: HopStyle.dockInset, dy: HopStyle.dockInset), least = HopStyle.leastShown
        func isIn(_ shape: CGRect) -> Bool {
            shape.maxX >= rect.minX + least && shape.minX <= rect.maxX - least && shape.maxY >= rect.minY + least && shape.minY <= rect.maxY - least
        }
        var badges: [CGRect] = []
        let placed = items.map { item -> HopMark? in
            guard let shape = item.shape, isIn(shape) else { return nil }
            let half = HopStyle.badge / 2
            let center = CGPoint(x: max(rect.minX + HopStyle.badgeInset, shape.minX - HopStyle.badgeOut), y: max(rect.minY + HopStyle.badgeInset, shape.minY))
            var badge = CGRect(x: center.x - half, y: center.y - half, width: HopStyle.badge, height: HopStyle.badge)
            // Under a corner the host covers: along the shape's own top or side to where it shows; for a shape all under it, just over it.
            if let cover = view.covered.first(where: badge.intersects) {
                let right = badge.offsetBy(dx: cover.maxX + HopStyle.dockGap - badge.minX, dy: 0)
                let down = badge.offsetBy(dx: 0, dy: cover.maxY + HopStyle.dockGap - badge.minY)
                let onShape = [right, down].filter { $0.midX <= min(shape.maxX, rect.maxX) && $0.midY <= min(shape.maxY, rect.maxY) }
                var covered = view.covered
                badge = onShape.min { $0.minX + $0.minY < $1.minX + $1.minY } ?? settle(badge, sideways: false, in: rect, clearOf: &covered)
            }
            badges.append(badge)
            return HopMark(hop: item.hop, rect: badge, isDocked: false, angle: nil)
        }
        var occupied = view.covered + badges
        return zip(items, placed).map { item, badge in
            if let badge { return badge }
            let size = item.dock
            guard let shape = item.shape else {
                // On another board there is no way to it from here: along the bottom, in the middle.
                let at = CGRect(x: rect.midX - size.width / 2, y: inner.maxY - size.height, width: size.width, height: size.height)
                return HopMark(hop: item.hop, rect: settle(at, sideways: true, in: inner, clearOf: &occupied), isDocked: true, angle: nil)
            }
            func within(_ low: CGFloat, _ high: CGFloat, _ value: CGFloat) -> CGFloat { max(low, min(high, value)) }
            let at = CGRect(x: within(inner.minX, inner.maxX - size.width, shape.midX - size.width / 2),
                            y: within(inner.minY, inner.maxY - size.height, shape.midY - size.height / 2), width: size.width, height: size.height)
            // Past a side, it moves up and down it; past the top or the bottom alone, along it.
            let sideways = shape.maxX >= rect.minX + least && shape.minX <= rect.maxX - least
            return HopMark(hop: item.hop, rect: settle(at, sideways: sideways, in: inner, clearOf: &occupied), isDocked: true,
                           angle: atan2(shape.midY - rect.midY, shape.midX - rect.midX))
        }
    }

    /// `rect` moved along its edge by as little as clears `occupied`, which it joins.
    private static func settle(_ rect: CGRect, sideways: Bool, in inner: CGRect, clearOf occupied: inout [CGRect]) -> CGRect {
        let gap = HopStyle.dockGap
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
