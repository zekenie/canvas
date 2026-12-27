import Canvas
import CoreGraphics

/// The cards an arrow ends at that are up off the board for now (`RenderContext.raised(_:)`). A card up there is bigger, and lies over the
/// arrow's end: a head wholly under it looks like depth, and one half under, as where the arrow comes in at an angle, like a mistake. So such
/// a head fades as the card comes up, and the line goes in under it.
struct RaisedEnds {
    private let cards: [RaisedShape]
    private let width: CGFloat
    private let zoom: CGFloat

    /// Nil where neither end is at one, as nearly always.
    @MainActor init?(of arrow: Arrow, width: CGFloat, in context: RenderContext) {
        let cards = [arrow.start, arrow.end].compactMap { $0.binding.flatMap { context.raised($0.shapeID) } }
        guard !cards.isEmpty else { return nil }
        self.cards = cards
        self.width = width
        zoom = context.zoom
    }

    /// How much of a head shows: all of it, unless a card's edge would cut it once the card is all the way up.
    func shows(_ head: CGPath) -> CGFloat {
        let box = head.boundingBoxOfPath.insetBy(dx: -width / 2, dy: -width / 2)
        return cards.reduce(1) { shows, card in
            let edge = card.settled
            let under = min(box.maxX - edge.minX, edge.maxX - box.minX, box.maxY - edge.minY, edge.maxY - box.minY)
            let out = max(edge.minX - box.minX, box.maxX - edge.maxX, edge.minY - box.minY, box.maxY - edge.maxY)
            guard under > ArrowStyle.headUnder, out * zoom > ArrowStyle.headOut else { return shows }
            return min(shows, 1 - min(card.risen, 1) * card.opacity)
        }
    }
}

extension ArrowStyle {
    /// A head is cut by a raised card's edge where more than this of it is under the card (world units: less, and it only touches the edge)
    /// and more than this is out from under it (view points).
    nonisolated static let headUnder: CGFloat = 4
    nonisolated static let headOut: CGFloat = 0.5
}
