import Canvas
import CoreGraphics
import DrawScript
import Geometry

// The clear spot nearest a shape, in any direction: where a shape made from the words of another goes while the keyboard stays in
// those words (a note a mention makes, Mentions'). `near` (Surroundings.swift) tries the four sides alone, each pushed straight out
// past what is in its way, so with things all round the shape it lands far off, or out of view, while a spot round the corner is
// free. This looks at every spot that lies against something: the shape, a thing near it, the edge of the view or of what holds it.

extension Surroundings {
    /// The clear spot nearest `target`, in any direction, in view (`put`: as the view is, never panned to) where one is: draw's
    /// normal gap from `target`, clear of everything else by draw's clearances and the room a kind keeps below it, and off every
    /// connection's line. For a connection, whose words are what's being typed, it is the spot nearest its label.
    ///
    /// Nearest is how far it is from `target`, a little more for each step it is slid along `target`'s side (a spot level with it
    /// reads as beside it), and more for an edge that lines up with nothing there, so what's made one after another stands in the
    /// rows and columns the board has. Of spots alike, right, then below, left and above, as a board is read.
    ///
    /// What holds `target` (a frame) holds the spot too while it has room in view, in from its edges as far as `target` is; failing
    /// that, the spot is wholly past its edge, never across it, and past the edge at once of one that takes nothing (a locked
    /// frame). With no clear spot in view, the nearest out of it, which the caller brings into view. Nil for a target with nothing
    /// drawn to be near.
    public func nearest(to target: ShapeID, put: PutBeside) -> Landing? {
        guard let at = box(of: target), size.width > 0, size.height > 0 else { return nil }
        var spots = NearestSpots(self, near: target, at: at, below: keeps(target), put: put)
        return spots.nearest() ?? near(target, put: put)
    }

    /// What of a shape another is put near: its box, or, for a connection, its label's. Nil for one with nothing drawn.
    public func box(of shape: ShapeID) -> CGRect? {
        reading.shapes.geometry(of: shape).map { $0.isClosed ? $0.bounds : $0.label ?? $0.bounds }.flatMap { $0.isNull || !$0.isFinite ? nil : $0 }
    }
}

extension PlacingStyle {
    // The nearest spot (`Surroundings.nearest(to:put:)`), world units.

    /// What a spot slid along the shape's side weighs for each unit it is slid, against a unit further from the shape: one round
    /// the corner reads as farther than one level with the shape and as near.
    static let slideWeight: CGFloat = 0.25
    /// What a spot weighs for its left edge, and for its top, lining up with nothing there: a gap's half, so a new shape takes its
    /// place in a row or a column a little farther on rather than stand just out of it.
    static let unalignedWeight: CGFloat = GapName.normal.value / 2
    /// How far out spots are looked for at first, and how many times that is doubled while none is found.
    static let firstReach: CGFloat = 400
    static let reachSteps = 6
    /// The most shapes a wider look takes in: a board so full of them that near the shape there's nowhere has no near spot to find.
    static let mostLookedAt = 400
    /// A line is kept clear of a piece at a time, each this long at most: a slanting line's box is mostly not the line.
    static let linePiece: CGFloat = 60
}

/// The look for the nearest clear spot, over what is round the target: a reach at a time, each read once.
@MainActor
private struct NearestSpots {
    /// What holds the target, its shape and its room: as far in from its edges as the target is itself, none in one that takes nothing.
    private struct Holder {
        let id: Int
        let shape: ShapeID
        let rect: CGRect
        let room: CGRect?
    }

    /// What is in the way of a spot up to `reach` from the target.
    private struct Round {
        let reach: CGFloat
        let obstacles: [LayoutProblem.Obstacle]
        /// The connections' lines and their labels, in pieces.
        let lines: [CGRect]
    }

    private let surroundings: Surroundings
    private let target: CGRect
    private let own: Int?
    /// The gap under the target: draw's normal, or the room its kind keeps below it as it grows.
    private let below: CGFloat
    private let put: PutBeside
    private let view: ClearView?
    private let holders: [Holder]
    private var rounds: [Round] = []

    private static let gap = GapName.normal.value
    private static let across = LayoutProblem.horizontalClearance, upright = LayoutProblem.verticalClearance

    init(_ surroundings: Surroundings, near shape: ShapeID, at target: CGRect, below: CGFloat, put: PutBeside) {
        self.surroundings = surroundings
        self.target = target
        let own = surroundings.obstacle(shape)
        self.own = own
        self.below = max(below, Self.gap)
        self.put = put
        let reading = surroundings.reading, shapes = reading.document.shapes, registry = reading.shapes.registry
        view = reading.view.map { put.clear(of: $0, covered: reading.covered) }
        // What it is in, though it may have grown past the edge since (a note typed in), and what it lies within (a connection's label,
        // which is in nothing).
        var within: Set<ShapeID> = [], up = reading.shapes.container(of: shape)
        while let holder = up, within.insert(holder).inserted { up = reading.shapes.container(of: holder) }
        holders = surroundings.grid.obstacles(in: target).filter {
            $0.id != own && shapes.indices.contains($0.id) && registry.isContainer(shapes[$0.id]) && (within.contains(shapes[$0.id].id) || $0.rect.contains(target))
        }.sorted { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }.map { holder in
            let rect = holder.rect, inner = registry.contentRoom(of: shapes[holder.id]) ?? rect
            let margin = min(target.minX - inner.minX, target.minY - inner.minY, inner.maxX - target.maxX, inner.maxY - target.maxY)
            let inset = min(Self.across, max(Surroundings.leastInset, margin)), room = inner.insetBy(dx: inset, dy: inset)
            return Holder(id: holder.id, shape: shapes[holder.id].id, rect: rect, room: room.isNull || !holder.isRegion || reading.isReadOnly(shapes[holder.id]) ? nil : room)
        }
    }

    /// The nearest clear spot: in view before out of it, and then in what holds the target, the innermost first, before past its edge.
    mutating func nearest() -> Landing? {
        for isSeen in view == nil ? [false] : [true, false] {
            for level in 0...holders.count where level == holders.count || holders[level].room != nil {
                guard let rect = spot(in: level, isSeen: isSeen) else { continue }
                return Landing(board: surroundings.reading.board, rect: rect, above: holders[level...].reversed().map(\.shape))
            }
        }
        return nil
    }

    /// The nearest clear spot in the room of the holder at `level`, past the edges of those inside it (past every holder's, for a
    /// level past the last), in view or anywhere; nil where there is none as far out as is looked.
    private mutating func spot(in level: Int, isSeen: Bool) -> CGRect? {
        // Where every such spot is: once that has been looked through, a wider look finds no more.
        let room = level < holders.count ? holders[level].room : nil
        let everywhere = isSeen ? view.map { view in room.map(view.rect.intersection) ?? view.rect } : room
        var best: (rect: CGRect, weight: CGFloat)?
        for step in 0..<PlacingStyle.reachSteps {
            guard let round = round(step) else { break }
            best = nearest(in: round, level: level, isSeen: isSeen)
            // Nothing further out than the reach weighs less than this one.
            if let best, best.weight <= round.reach { break }
            if let everywhere, target.insetBy(dx: -round.reach, dy: -round.reach).contains(everywhere) { break }
        }
        return best?.rect
    }

    /// What is round the target as far out as `step` looks; nil where that is more than is worth looking through.
    private mutating func round(_ step: Int) -> Round? {
        while rounds.count <= step {
            let reach = PlacingStyle.firstReach * CGFloat(1 << rounds.count), size = surroundings.size
            // A spot's own size past the reach, and what keeps more than a clearance clear of it (a table, below it).
            let area = target.insetBy(dx: -(reach + size.width + 2 * Self.gap), dy: -(reach + size.height + 2 * Self.gap))
            let obstacles = surroundings.grid.obstacles(in: area).filter { $0.id != own }
            guard rounds.isEmpty || obstacles.count <= PlacingStyle.mostLookedAt else { return nil }
            rounds.append(Round(reach: reach, obstacles: obstacles, lines: surroundings.lines(through: area).flatMap(Self.pieces)))
        }
        return rounds[step]
    }

    /// The nearest clear spot among those that lie against something there, as far out as `round` reaches, and what it weighs.
    private func nearest(in round: Round, level: Int, isSeen: Bool) -> (rect: CGRect, weight: CGFloat)? {
        let width = surroundings.size.width, height = surroundings.size.height
        let shapes = surroundings.reading.document.shapes
        let room = level < holders.count ? holders[level].room : nil
        let holding = Set(holders[level...].map(\.id)), past = Set(holders[..<level].map(\.id))
        let obstacles = round.obstacles.filter { !holding.contains($0.id) }
        func keeps(_ obstacle: LayoutProblem.Obstacle) -> CGFloat {
            max(Self.upright, shapes.indices.contains(obstacle.id) ? surroundings.keeps(shapes[obstacle.id].id) : 0)
        }
        // Where its left edge and its top may be: level with the target or a gap from it, level with a thing there or clear of it,
        // and against the edges it must stay in.
        var lefts: Set<CGFloat> = [target.minX, target.midX - width / 2, target.maxX - width, target.maxX + Self.gap, target.minX - Self.gap - width]
        var tops: Set<CGFloat> = [target.minY, target.maxY - height, target.maxY + below, target.minY - Self.gap - height]
        var rows: Set<CGFloat> = [target.minY], columns: Set<CGFloat> = [target.minX]
        for obstacle in obstacles {
            let rect = obstacle.rect
            lefts.formUnion([rect.minX, rect.maxX + Self.across, rect.minX - Self.across - width])
            tops.formUnion([rect.minY, rect.maxY + keeps(obstacle), rect.minY - Self.upright - height])
            guard !past.contains(obstacle.id) else { continue }
            columns.insert(rect.minX)
            rows.insert(rect.minY)
        }
        for rect in [view?.rect, room].compactMap({ $0 }) {
            lefts.formUnion([rect.minX, rect.maxX - width])
            tops.formUnion([rect.minY, rect.minY + put.above, rect.maxY - height])
        }
        for corner in view?.covered ?? [] {
            lefts.formUnion([corner.maxX, corner.minX - width])
            tops.formUnion([corner.maxY + put.above, corner.minY - height])
        }
        let reach = target.insetBy(dx: -round.reach, dy: -round.reach)
        var places = Places(lefts: lefts.filter { $0 <= reach.maxX && $0 + width >= reach.minX }, tops: tops.filter { $0 <= reach.maxY && $0 + height >= reach.minY })
        places.take(left: target.minX - Self.gap - width, target.maxX + Self.gap, top: target.minY - Self.gap - height, target.maxY + below)
        for obstacle in obstacles {
            let rect = obstacle.rect
            places.take(left: rect.minX - Self.across - width, rect.maxX + Self.across, top: rect.minY - Self.upright - height, rect.maxY + keeps(obstacle))
        }
        for piece in round.lines {
            places.take(left: piece.minX - Surroundings.lineRoom - width, piece.maxX + Surroundings.lineRoom,
                        top: piece.minY - Surroundings.lineRoom - height, piece.maxY + Surroundings.lineRoom)
        }
        var best: (rect: CGRect, weight: CGFloat)?
        let unaligned = PlacingStyle.unalignedWeight
        places.forEachFree { left, top in
            let rect = CGRect(x: left, y: top, width: width, height: height)
            let weight = weight(rect) + (columns.contains(left) ? 0 : unaligned) + (rows.contains(top) ? 0 : unaligned)
            if let best, best.weight <= weight { return }
            if let room, !room.contains(rect) { return }
            if isSeen, let view, !put.shows(rect, in: view) { return }
            best = (rect, weight)
        }
        return best
    }

    /// How far a spot is from the target, as it is looked for: the gap between the two, a little for how far it is slid along the
    /// target's side, and, of spots alike, which way it is.
    private func weight(_ rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - target.maxX, target.minX - rect.maxX, 0), dy = max(rect.minY - target.maxY, target.minY - rect.maxY, 0)
        let down = abs(rect.minY - target.minY), along = min(abs(rect.minX - target.minX), abs(rect.midX - target.midX))
        let slid = dy == 0 ? down : dx == 0 ? along : min(down, along)
        let way: CGFloat = (dy > 0 ? 1 : 0) + (rect.maxX <= target.minX ? 2 : 0) + (rect.maxY <= target.minY ? 3 : 0)
        return hypot(dx, dy) + PlacingStyle.slideWeight * slid + way
    }

    /// A line of points as the boxes of its pieces.
    private static func pieces(of line: [CGPoint]) -> [CGRect] {
        zip(line, line.dropFirst()).flatMap { a, b -> [CGRect] in
            let count = max(1, Int((hypot(b.x - a.x, b.y - a.y) / PlacingStyle.linePiece).rounded(.up)))
            return (0..<count).map { index in
                let from = CGFloat(index) / CGFloat(count), to = CGFloat(index + 1) / CGFloat(count)
                let start = CGPoint(x: a.x + (b.x - a.x) * from, y: a.y + (b.y - a.y) * from), end = CGPoint(x: a.x + (b.x - a.x) * to, y: a.y + (b.y - a.y) * to)
                return CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
            }
        }
    }
}

/// The places a box may go, each of some left edges by each of some tops, and which of them something takes: a thing in the way
/// takes a rectangle of them, marked at its corners and summed once (a difference array, as the solver's `Spots`), so a look costs
/// the things and the places, never each place against each thing.
private struct Places {
    private let lefts: [CGFloat], tops: [CGFloat]
    /// A row of marks for each top, one more each way than there are places, for the far corners of a rectangle that reaches the last.
    private var marks: [Int32]

    /// Two edges as near as this touch: what arithmetic in another order leaves over, world units.
    private static let slack: CGFloat = 1e-6

    init(lefts: some Sequence<CGFloat>, tops: some Sequence<CGFloat>) {
        self.lefts = lefts.sorted()
        self.tops = tops.sorted()
        marks = Array(repeating: 0, count: (self.lefts.count + 1) * (self.tops.count + 1))
    }

    /// Takes the places whose left edge is between two and whose top is between two, neither end taken.
    mutating func take(left: CGFloat, _ right: CGFloat, top: CGFloat, _ bottom: CGFloat) {
        let across = Self.between(left, right, in: lefts), down = Self.between(top, bottom, in: tops)
        guard !across.isEmpty, !down.isEmpty else { return }
        let row = lefts.count + 1
        marks[down.lowerBound * row + across.lowerBound] += 1
        marks[down.lowerBound * row + across.upperBound] -= 1
        marks[down.upperBound * row + across.lowerBound] -= 1
        marks[down.upperBound * row + across.upperBound] += 1
    }

    /// Each place nothing takes: top by top, its left edges in order.
    func forEachFree(_ body: (_ left: CGFloat, _ top: CGFloat) -> Void) {
        let row = lefts.count + 1
        var over = [Int32](repeating: 0, count: row)
        for (j, top) in tops.enumerated() {
            var along: Int32 = 0
            for (i, left) in lefts.enumerated() {
                along += marks[j * row + i]
                over[i] += along
                if over[i] == 0 { body(left, top) }
            }
        }
    }

    /// The indexes of the values strictly between two.
    private static func between(_ low: CGFloat, _ high: CGFloat, in values: [CGFloat]) -> Range<Int> {
        func first(where isPast: (CGFloat) -> Bool) -> Int {
            var from = 0, to = values.count
            while from < to {
                let middle = (from + to) / 2
                if isPast(values[middle]) { to = middle } else { from = middle + 1 }
            }
            return from
        }
        let start = first { $0 > low + slack }
        return start..<max(start, first { $0 >= high - slack })
    }
}
