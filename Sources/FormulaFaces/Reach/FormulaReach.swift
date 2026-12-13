import Canvas
import CoreGraphics
import Formulas

/// What an answer came from, as the board lights it: the shapes, the values and the arrows its formula read, each with how strongly,
/// and what it turned away or found nothing in. Pure data: made from the engine's workings (`ReachWalk`) and read by whatever draws,
/// counts or says it, so no face works the answer out again.
public struct FormulaReach: Equatable, Sendable {
    /// A shape lit, from 0 to 1.
    public struct Shape: Equatable, Sendable {
        public var strength: CGFloat
        /// Turned away by a test, or with nothing to give: lit faint.
        public var isLeftOut: Bool
        /// Left out with no arrow that led there (it was inside a place): its own outline says so.
        public var isApart: Bool

        public init(strength: CGFloat, isLeftOut: Bool = false, isApart: Bool = false) {
            self.strength = strength
            self.isLeftOut = isLeftOut
            self.isApart = isApart
        }
    }

    /// An arrow that led to what was read, or to what was left out; a loop's arrow is red.
    public struct Arrow: Equatable, Sendable {
        public var strength: CGFloat
        public var isLeftOut: Bool
        public var isLoop: Bool

        public init(strength: CGFloat, isLeftOut: Bool = false, isLoop: Bool = false) {
            self.strength = strength
            self.isLeftOut = isLeftOut
            self.isLoop = isLoop
        }
    }

    public var shapes: [ShapeID: Shape] = [:]
    /// The values lit: the answer, what was read, what was left out. A shape's title is the cell `$title`.
    public var cells: [FormulaCell: FormulaMark] = [:]
    public var arrows: [ShapeID: Arrow] = [:]
    /// How many values the answer's own formula read.
    public var readCount = 0

    public init() {}

    /// Whether a value is lit as read, of the answer or of what it was read from.
    public func isRead(_ cell: FormulaCell) -> Bool { cells[cell]?.part == .read }

    // MARK: Raising

    /// Lights a shape: read anywhere wins over left out, the strongest wins.
    mutating func raise(_ shape: ShapeID, _ value: Shape, asked: Bool = false) {
        if let kept = shapes[shape], !Self.replaces(kept: (kept.isLeftOut, kept.strength), with: (value.isLeftOut, value.strength), asked: asked) { return }
        shapes[shape] = value
    }

    mutating func raise(arrow: ShapeID, _ value: Arrow, asked: Bool = false) {
        if let kept = arrows[arrow], !Self.replaces(kept: (kept.isLeftOut, kept.strength), with: (value.isLeftOut, value.strength), asked: asked) { return }
        arrows[arrow] = value
    }

    mutating func raise(_ cell: FormulaCell, _ value: FormulaMark, asked: Bool = false) {
        if let kept = cells[cell] {
            let (away, awayNow) = (kept.part == .left, value.part == .left)
            guard Self.replaces(kept: (away, kept.strength), with: (awayNow, value.strength), asked: asked) else { return }
            // What is the answer stays so.
            cells[cell] = kept.part == .answer ? FormulaMark(.answer, strength: value.strength) : value
        } else {
            cells[cell] = value
        }
    }

    /// Whether a lit thing is replaced by a new one: one read wins over one left out, asked about the left-out ones' own story
    /// (when one name is asked about, what it left out shows) and else the stronger of two of a kind.
    private static func replaces(kept: (isAway: Bool, strength: CGFloat), with value: (isAway: Bool, strength: CGFloat), asked: Bool) -> Bool {
        kept.isAway != value.isAway ? asked || kept.isAway : kept.strength < value.strength
    }
}
