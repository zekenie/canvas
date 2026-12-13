import Connections
import CoreGraphics

// The ends of connections at one side of one row, whichever shapes they come from, put in the order their lines leave it in
// (`RowGathering.ordered`) and, for marked ends, given a place and a column of their own (`RowGathering.places`): pure values,
// worked out by `RowBundles` for each side of a row that holds more than one end.

/// One end of a connection at a row's side: `id` is the caller's own (an index into its list of ends).
public struct RowEnd: Hashable, Sendable {
    public let id: Int
    /// The mark it is drawn with (a key's bars, a crow's foot, a circle); nil for an end that has none.
    public let mark: EndMark?
    /// Where its line goes from the row: 0 up and back to this side, 1 on to a shape beside, 2 down and back.
    public let zone: Int
    /// Within a zone, the order from the top: how far its other end is above the row for zone 0 (nearest first), how far below for
    /// zone 2 (farthest first), and the other end's height less the row's across.
    public let key: CGFloat
    /// The board's order, turned round in zone 2: of two lines going the same way the later is the outer, so it leaves above the
    /// earlier going down and below it going up, and the two never cross. Two that share both ends, as they bow apart.
    public let order: Int

    public init(id: Int, mark: EndMark?, zone: Int, key: CGFloat, order: Int) {
        self.id = id
        self.mark = mark
        self.zone = zone
        self.key = key
        self.order = order
    }
}

/// What is at one place along a row's side: the ends there, which column their mark stands in, and the column their line turns after.
public struct RowEndsPlace: Hashable, Sendable {
    public let ends: [Int]
    public let column: Int
    public let turn: Int
}

public enum RowGathering {
    /// The ends in the order their lines leave the row in, top to bottom: those that go up and come back to this side, the nearest
    /// first; those that run on to a shape beside, by their other end's height; those that go down and come back, the farthest first.
    public static func ordered(_ ends: [RowEnd]) -> [RowEnd] {
        ends.sorted { ($0.zone, $0.key, $0.order, $0.id) < ($1.zone, $1.key, $1.order, $1.id) }
    }

    /// The places the marked ends take, top to bottom, none where fewer than two are marked: one each up to `Fan.mostPlaces`, else
    /// one for each mark, in the order first met, the ends of one mark running level side by side past its marks before they fork.
    /// Columns are given from the outside in: the line that turns away first has the nearest mark, so it never crosses a neighbor's
    /// longer stub.
    public static func places(_ ends: [RowEnd]) -> [RowEndsPlace] {
        let marked = ordered(ends).filter { $0.mark != nil }
        guard marked.count > 1 else { return [] }
        var groups: [[RowEnd]] = marked.map { [$0] }
        if groups.count > ConnectionBundle.Fan.mostPlaces {
            var byMark: [(EndMark, [RowEnd])] = []
            for end in marked {
                guard let mark = end.mark else { continue }
                if let at = byMark.firstIndex(where: { $0.0 == mark }) { byMark[at].1.append(end) } else { byMark.append((mark, [end])) }
            }
            groups = byMark.map(\.1)
        }
        guard groups.count > 1 else { return [] }
        func goesUp(_ group: [RowEnd]) -> Bool {
            group.reduce(0) { $0 + ($1.zone == 1 ? ($1.key < 0 ? -1 : 1) : $1.zone == 0 ? -1 : 1) } < 0
        }
        let up = groups.prefix(while: goesUp).count
        var columns = Array(repeating: 0, count: groups.count)
        var top = 0, bottom = groups.count - 1, takeTop = true
        for column in groups.indices {
            let canTop = top < up && top <= bottom, canBottom = bottom >= up && bottom >= top
            if canTop, takeTop || !canBottom {
                columns[top] = column
                top += 1
                takeTop = false
            } else {
                columns[bottom] = column
                bottom -= 1
                takeTop = true
            }
        }
        let shared = groups.count < marked.count
        return groups.indices.map { RowEndsPlace(ends: groups[$0].map(\.id), column: columns[$0], turn: shared ? groups.count - 1 : columns[$0]) }
    }
}
