import Connections
import CoreGraphics
import LineRows
import TestKit

// The ends of connections at one side of a row (`RowGathering`): the order their lines leave it in, the places marked ends take
// and the columns their marks stand in, over plain values.

private func end(_ id: Int, _ zone: Int, _ key: CGFloat, mark: EndMark? = .many, order: Int? = nil) -> RowEnd {
    RowEnd(id: id, mark: mark, zone: zone, key: key, order: order ?? id)
}

@MainActor let gatheringTests = Suite("Row gatherings", [
    test("the ends leave a row up and back first (the nearest first), then on across by height, then down and back (the farthest first)") {
        let ends = [end(0, 2, -50), end(1, 1, 10), end(2, 0, 80), end(3, 2, -300), end(4, 0, 20), end(5, 1, -10)]
        expectEqual(RowGathering.ordered(ends).map(\.id), [4, 2, 5, 1, 3, 0])
    },
    test("two lines the same way between the same rows: the later one is the outer, so of two going down it leaves above the earlier") {
        let down = [RowEnd(id: 0, mark: nil, zone: 2, key: -40, order: 0), RowEnd(id: 1, mark: nil, zone: 2, key: -40, order: -1)]
        expectEqual(RowGathering.ordered(down).map(\.id), [1, 0])
        let up = [RowEnd(id: 0, mark: nil, zone: 0, key: 40, order: 0), RowEnd(id: 1, mark: nil, zone: 0, key: 40, order: 1)]
        expectEqual(RowGathering.ordered(up).map(\.id), [0, 1])
    },
    test("the columns, from the outside in, for every pattern of ups and downs at two and three: all distinct, the line that turns away first the nearest") {
        for count in [2, 3] {
            for pattern in 0..<(1 << count) {
                // Bit set: goes down. Ups first, as the order has them.
                let downs = (0..<count).map { pattern >> $0 & 1 == 1 }
                guard downs == downs.sorted(by: { !$0 && $1 }) else { continue }
                let ends = downs.enumerated().map { end($0.offset, 1, $0.element ? 10 + CGFloat($0.offset) : -100 + CGFloat($0.offset)) }
                let places = RowGathering.places(ends)
                expectEqual(places.count, count, "\(downs)")
                let columns = places.map(\.column)
                expectEqual(Set(columns).count, count, "distinct: \(downs) \(columns)")
                // A nearer column is never further in the row's order from its side than a longer one's: the ups count 0, 1, 2 down
                // from the top and the downs up from the bottom.
                for (a, b) in zip(places.indices, places.indices.dropFirst()) where !downs[a] && !downs[b] { expect(columns[a] < columns[b], "ups nest: \(downs) \(columns)") }
                for (a, b) in zip(places.indices, places.indices.dropFirst()) where downs[a] && downs[b] { expect(columns[a] > columns[b], "downs nest: \(downs) \(columns)") }
            }
        }
    },
    test("up, up, down stand in columns 0, 2, 1; one of each in 0 and 1") {
        expectEqual(RowGathering.places([end(0, 0, 10), end(1, 0, 20), end(2, 2, -10)]).map(\.column), [0, 2, 1])
        expectEqual(RowGathering.places([end(0, 0, 10), end(1, 2, -10)]).map(\.column), [0, 1])
    },
    test("four ends in two marks take two places, one for each mark; their lines turn after the last column; all of one mark take one, and fewer than two marked take none") {
        let ends = [end(0, 1, 1, mark: .many), end(1, 1, 2, mark: .zeroOrOne), end(2, 1, 3, mark: .many), end(3, 1, 4, mark: .many)]
        let places = RowGathering.places(ends)
        expectEqual(places.map(\.ends), [[0, 2, 3], [1]])
        expectEqual(places.map(\.turn), [1, 1])
        expectEqual(RowGathering.places((0..<5).map { end($0, 1, CGFloat($0)) }).count, 0, "five alike share one place: nothing to place")
        expectEqual(RowGathering.places([end(0, 1, 1), end(1, 1, 2, mark: nil)]).count, 0)
    },
    test("the same answer whatever order the ends come in") {
        let ends = [end(0, 0, 30), end(1, 1, -5), end(2, 1, 12), end(3, 2, -80)]
        let places = RowGathering.places(ends)
        for shuffled in [ends.reversed(), [ends[2], ends[0], ends[3], ends[1]]] {
            expectEqual(RowGathering.places(Array(shuffled)), places)
        }
    },
])
