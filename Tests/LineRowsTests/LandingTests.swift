import Canvas
import Connections
import CoreGraphics
import Geometry
import LineRows
import TestKit

// Where lines from rows come in down a side (`RowLandings`), and the two ways of keeping places apart it is worked out with (`Spacing`).

private let bounds = CGRect(x: 0, y: 0, width: 200, height: 160)

private func downs(_ landings: [ConnectionBundle.Landing]?) -> [CGFloat]? {
    landings?.compactMap { if case .down(let y) = $0 { y } else { nil } }
}

@MainActor let landingTests = Suite("Row landings", [
    test("places keep apart and in order, about where they're wanted, inside the range; none where it can't hold them") {
        expectEqual(Spacing.places(for: [10, 100], apart: [24]), [10, 100], "apart already: as wanted")
        expectEqual(Spacing.places(for: [50, 50, 50], apart: [24, 24]), [26, 50, 74], "spread about the place all want")
        expectEqual(Spacing.places(for: [50, 40], apart: [20]), [35, 55], "wanted out of order: in order, between the two")
        expectEqual(Spacing.places(for: [-100, -90, 80], apart: [24, 24], within: 0...100), [0, 24, 80])
        expectEqual(Spacing.places(for: [50, 50, 50], apart: [24, 24], weights: [1, 1, 1000])?.map { $0.rounded() }, [2, 26, 50], "the one that weighs more has its place, the others make way")
        expectEqual(Spacing.places(for: [0, 0], apart: [24], within: 0...20), nil)
        expectEqual(Spacing.places(for: [], apart: []), [])
    },
    test("among given places, the nearest that keep their order and stay apart") {
        let rows: [CGFloat] = [20, 44, 68, 92]
        expectEqual(Spacing.places(for: [40, 45, 46], among: rows, apart: 16), [0, 1, 2])
        expectEqual(Spacing.places(for: [300, 324], among: rows, apart: 16), [2, 3])
        expectEqual(Spacing.places(for: [44, 44], among: [40, 44, 48, 70], apart: 16), [1, 3], "no two nearer than that")
        expectEqual(Spacing.places(for: [0, 0, 0], among: [1, 2, 3], apart: 16), nil)
    },
    test("at a shape with rows, a row each clear of those other lines end at; where it has too few, down its side, as clear of them") {
        let rows = (0..<5).map { (row: PartID(), y: 20 + 24 * CGFloat($0)) }
        expectEqual(RowLandings.landings([44, 68, 92], on: bounds, rows: rows, taken: []), [.row(rows[1].row), .row(rows[2].row), .row(rows[3].row)])
        expectEqual(RowLandings.landings([44, 68], on: bounds, rows: rows, taken: [68]), [.row(rows[1].row), .row(rows[3].row)], "a key's row left to it")
        expectEqual(downs(RowLandings.landings([0, 0, 0], on: bounds, rows: Array(rows.prefix(2)), taken: [])), [14, 38, 62])
        expectEqual(downs(RowLandings.landings([0, 0, 0], on: bounds, rows: Array(rows.prefix(2)), taken: [44])), [14, 62, 86], "past the key's")
    },
    test("down a side with no rows: a row apart, nearer where it is short, at one place where it is too short for two; one line alone has none") {
        expectEqual(downs(RowLandings.landings([80, 80], on: bounds, rows: [], taken: [])), [68, 92])
        expectEqual(downs(RowLandings.landings([0, 0, 0], on: CGRect(x: 0, y: 0, width: 200, height: 68), rows: [], taken: [])), [14, 34, 54])
        expectEqual(RowLandings.landings([0, 0], on: CGRect(x: 0, y: 0, width: 200, height: 32), rows: [], taken: []), nil, "a pill")
        expectEqual(RowLandings.landings([80], on: bounds, rows: [], taken: []), nil)
    },
])
