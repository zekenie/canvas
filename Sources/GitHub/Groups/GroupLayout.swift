import CoreGraphics

/// Where a card goes in a group: the first hole that holds it with its pill, by the spacing the cards there have, else under them.
enum GroupLayout {
    /// The room over a card for the pill that names it.
    static let pillRow: CGFloat = 27
    /// Between cards, where the group has no two to go by.
    static let gap: CGFloat = 14
    /// From the group's sides to what it holds, where it has no card to go by, and to what it grows for.
    static let inset: CGFloat = 20
    /// The least a hole leaves to the group's right and bottom edges.
    static let margin: CGFloat = 8

    struct Member {
        var box: CGRect
        var isCard: Bool
        /// What it covers, with a card's pill.
        var covered: CGRect { isCard ? GroupLayout.withPill(box) : box }
    }

    static func withPill(_ box: CGRect) -> CGRect { CGRect(x: box.minX, y: box.minY - pillRow, width: box.width, height: box.height + pillRow) }

    /// A place for a card of `size` in `frame`: `isHole` when it's inside the frame as it is.
    static func place(_ size: CGSize, in frame: CGRect, among members: [Member]) -> (box: CGRect, isHole: Bool) {
        let cards = members.filter(\.isCard).map(\.box)
        let gap = spacing(of: cards)
        let top = frame.minY + pillRow + gap
        // The columns the cards there make, and one more where the frame has the width for it.
        var columns: [CGFloat] = []
        for x in cards.map({ max($0.minX, frame.minX) }).sorted() where columns.last.map({ x - $0 > 1 }) ?? true { columns.append(x) }
        if columns.isEmpty { columns = [frame.minX + inset] }
        let next = (cards.map(\.maxX).max() ?? frame.minX + inset + size.width) + gap
        if next + size.width <= frame.maxX - margin { columns.append(next) }

        let rows = ([top] + cards.map(\.minY) + members.map { $0.covered.maxY + gap + pillRow }).filter { $0 >= frame.minY + pillRow }.sorted()
        for y in rows {
            for x in columns {
                let box = CGRect(origin: CGPoint(x: x, y: y), size: size)
                guard box.maxX <= frame.maxX - margin, box.maxY <= frame.maxY - margin else { continue }
                // Half a point short of the gap, so what stands exactly a gap off is clear.
                let room = withPill(box).insetBy(dx: 0.5 - gap, dy: 0.5 - gap)
                if !members.contains(where: { $0.covered.intersects(room) }) { return (box, true) }
            }
        }
        // Under the shortest column.
        let under = columns.map { x in
            let bottom = members.filter { $0.box.minX < x + size.width && $0.box.maxX > x }.map(\.covered.maxY).max()
            return CGPoint(x: x, y: bottom.map { max($0 + gap + pillRow, top) } ?? top)
        }
        let spot = under.min { ($0.y, $0.x) < ($1.y, $1.x) } ?? CGPoint(x: frame.minX + inset, y: top)
        return (CGRect(origin: spot, size: size), false)
    }

    /// The median of the gaps between each card and the next one under it, and the next one right of it. A space that would hold a card is a hole,
    /// and says nothing of the spacing.
    static func spacing(of cards: [CGRect]) -> CGFloat {
        var gaps: [CGFloat] = []
        for card in cards {
            let below = cards.filter { $0.minY > card.minY && $0.minX < card.maxX && $0.maxX > card.minX }.map { $0.minY - pillRow - card.maxY }.min()
            let beside = cards.filter { $0.minX > card.minX && $0.minY < card.maxY && $0.maxY > card.minY }.map { $0.minX - card.maxX }.min()
            if let below, below >= 0, below < card.height + pillRow { gaps.append(below) }
            if let beside, beside >= 0, beside < card.width { gaps.append(beside) }
        }
        return gaps.isEmpty ? gap : gaps.sorted()[gaps.count / 2]
    }

    /// Cards with no group, as one block: a column, or rows of three past four. Each box is measured from the block's corner.
    @MainActor
    static func block(_ sizes: [CGSize]) -> (size: CGSize, boxes: [CGRect]) {
        let across = sizes.count > CardPaste.mostInColumn ? CardPaste.across : 1
        let width = sizes.map(\.width).max() ?? 0
        var boxes: [CGRect] = [], y: CGFloat = 0
        for start in stride(from: 0, to: sizes.count, by: across) {
            let row = sizes[start..<min(start + across, sizes.count)]
            y += pillRow
            for (column, size) in row.enumerated() { boxes.append(CGRect(origin: CGPoint(x: CGFloat(column) * (width + gap), y: y), size: size)) }
            y += (row.map(\.height).max() ?? 0) + gap
        }
        return (CGSize(width: boxes.map(\.maxX).max() ?? 0, height: max(0, y - gap)), boxes)
    }
}
