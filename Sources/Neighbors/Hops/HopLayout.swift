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
        let rect = view.rect
        var badges: [CGRect] = []
        let placed = items.map { item -> HopMark? in
            guard let shape = item.shape, EdgeLayout.isIn(shape, rect) else { return nil }
            let half = HopStyle.badge / 2
            let center = CGPoint(x: max(rect.minX + HopStyle.badgeInset, shape.minX - HopStyle.badgeOut), y: max(rect.minY + HopStyle.badgeInset, shape.minY))
            var badge = CGRect(x: center.x - half, y: center.y - half, width: HopStyle.badge, height: HopStyle.badge)
            // Under a corner the host covers: along the shape's own top or side to where it shows; for a shape all under it, just over it.
            if let cover = view.covered.first(where: badge.intersects) {
                let right = badge.offsetBy(dx: cover.maxX + EdgeStyle.gap - badge.minX, dy: 0)
                let down = badge.offsetBy(dx: 0, dy: cover.maxY + EdgeStyle.gap - badge.minY)
                let onShape = [right, down].filter { $0.midX <= min(shape.maxX, rect.maxX) && $0.midY <= min(shape.maxY, rect.maxY) }
                var covered = view.covered
                badge = onShape.min { $0.minX + $0.minY < $1.minX + $1.minY } ?? EdgeLayout.settle(badge, sideways: false, in: rect, clearOf: &covered)
            }
            badges.append(badge)
            return HopMark(hop: item.hop, rect: badge, isDocked: false, angle: nil)
        }
        var occupied = view.covered + badges
        return zip(items, placed).map { item, badge in
            if let badge { return badge }
            let (dock, angle) = EdgeLayout.place(item.dock, for: item.shape, in: rect, clearOf: &occupied)
            return HopMark(hop: item.hop, rect: dock, isDocked: true, angle: angle)
        }
    }
}
