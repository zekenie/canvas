import Canvas
import Connections
import CoreGraphics
import Geometry

// Where connections from rows come in at a shape they end at as a whole: a place each down its side, in the order their lines
// come (`RowGathering`), as near level with their rows as the side reaches. Pure; `RowBundles` gathers them for each such shape.
public enum RowLandings {
    /// From one place to the next where there are no rows to come in at: a row of the kit's.
    public static let apart: CGFloat = 24
    /// The least two places are apart, whatever the side holds: two heads told apart.
    public static let least: CGFloat = 16
    /// How far in from either end of a side a place is.
    public static let corner: CGFloat = 14
    /// How finely a side with lines' ends on it already is looked along.
    static let grain: CGFloat = 4

    /// A place for each of `wanted` (the rows they come from, in the order they come in) on the side, from `top` down, of a shape `bounds` in size:
    /// at the rows it draws (`rows`, top to bottom) clear of those other lines end at (`taken`), or where it draws too few, anywhere
    /// down the side as clear of them. Nil for one line, and for a side too short: they come in at one place.
    public static func landings(_ wanted: [CGFloat], on bounds: CGRect, from top: CGFloat? = nil, rows: [(row: PartID, y: CGFloat)], taken: [CGFloat]) -> [ConnectionBundle.Landing]? {
        guard wanted.count > 1 else { return nil }
        let free = rows.filter { row in taken.allSatisfy { abs($0 - row.y) >= least } }
        if let found = Spacing.places(for: wanted, among: free.map(\.y), apart: least) { return found.map { .row(free[$0].row) } }
        let (top, bottom) = ((top ?? bounds.minY) + corner, bounds.maxY - corner)
        if taken.isEmpty {
            let step = min(apart, (bottom - top) / CGFloat(wanted.count - 1))
            guard step >= least else { return nil }
            return Spacing.places(for: wanted, apart: Array(repeating: step, count: wanted.count - 1), within: top...bottom)?.map { .down($0 - bounds.minY) }
        }
        let clear = stride(from: top, through: bottom, by: grain).filter { y in taken.allSatisfy { abs($0 - y) >= least } }
        for step in stride(from: apart, through: least, by: -grain) {
            if let found = Spacing.places(for: wanted, among: clear, apart: step) { return found.map { .down(clear[$0] - bounds.minY) } }
        }
        return nil
    }
}
