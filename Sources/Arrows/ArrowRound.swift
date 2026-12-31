import Canvas
import CoreGraphics
import Geometry
import Topology

/// A new arrow that would run over another shape bends round it. tldraw starts every arrow straight (`ArrowShapeUtil`'s `bend: 0`,
/// checked at v5.5.2) and leaves it over whatever is between its ends, where it reads as two arrows that stop at the shape in the
/// middle: a deliberate departure. The bend is worked out once, as the arrow is made (a port's drag, which shows it, ⌘L, a
/// relationship), and stored as the arrow's own, tldraw's property: geometry stays a pure function of the arrow, a person bends it
/// again as any other, and nothing moved later bends it. `canvas draw` makes its arrows without it (`ConnectionRequest.goesRound`):
/// it lays them out before their shapes are placed, and sends one that would cross something through a pill.
extension ArrowStyle {
    /// How far a bent line keeps from the shapes it goes round, in world units: the first of these it can.
    static let roundClearances: [CGFloat] = [24, 12, 4]
    /// How far into a shape a line may cut and still count as beside it, in world units.
    static let roundGraze: CGFloat = 2
    /// How far apart the bends tried are, in world units.
    static let roundStep: CGFloat = 12
    /// The farthest one bows: a half circle over its ends, and never more than this, in world units.
    static let roundMost: CGFloat = 420
    /// How near in size two bends are for the side to be the one an arrow takes by its direction, in world units.
    static let roundTie: CGFloat = 24
    /// How far apart two arrows of one pair are at their middles, in world units.
    static let roundApart: CGFloat = 26
}

extension ArrowConnections {
    /// The bend a new arrow takes: apart from the arrows `beside` that join its pair already (`pairBend`), and round what is in its
    /// way (`goesRound`). `arrow` is as it is made, straight.
    static func bend(ofNew arrow: Arrow, id: ShapeID, beside: [ShapeID], goesRound: Bool, in shapes: ShapeContext) -> CGFloat {
        let bend = pairBend(of: arrow, beside: beside, in: shapes.document)
        guard goesRound else { return bend }
        return Round(arrow: arrow, id: id, beside: beside, shapes: shapes)?.bend(from: bend) ?? bend
    }

    /// The shapes a shape is in, outward.
    static func holders(of id: ShapeID, in shapes: ShapeContext) -> Set<ShapeID> {
        var held: Set<ShapeID> = [], next = shapes.shape(id)?.container
        while let holder = next, held.insert(holder).inserted { next = shapes.shape(holder)?.container }
        return held
    }

    /// A new arrow among the shapes it may have to go round.
    @MainActor
    private struct Round {
        let arrow: Arrow
        let shapes: ShapeContext
        let connectables: Connectables
        let id: ShapeID
        let ends: (from: ShapeID, to: ShapeID)
        /// The middles of the arrows that join its pair already.
        let taken: [CGPoint]
        /// Between the points its ends aim at.
        let chord: (from: CGPoint, to: CGPoint)

        /// Nil for one that goes round nothing: not bound to two shapes as wholes. One at a row passes beneath the cards between its
        /// ends, where it is drawn faint (`ArrowUnderCardsOverlay`).
        init?(arrow: Arrow, id: ShapeID, beside: [ShapeID], shapes: ShapeContext) {
            guard let start = arrow.start.binding, let end = arrow.end.binding, start.shapeID != end.shapeID, start.part == nil, end.part == nil else { return nil }
            (self.arrow, self.id, self.shapes, ends) = (arrow, id, shapes, (start.shapeID, end.shapeID))
            connectables = Connectables(shapes: shapes)
            // Nor one to a shape that keeps places for its lines (`ShapeGeometry.entriesFrom`): where it comes in is known only once it's there,
            // and a bend worked out before would loop it.
            guard connectables[start.shapeID]?.entriesFrom == nil, connectables[end.shapeID]?.entriesFrom == nil else { return nil }
            taken = beside.compactMap { other in
                shapes.shape(other)?.typed(as: Arrow.self).map { ArrowDefinition().arrowGeometry(of: $0, in: shapes).middle }
            }
            let straight = Self.geometry(arrow, bend: 0, connectables)
            chord = (straight.handlePoint(at: .start), straight.handlePoint(at: .end))
        }

        private static func geometry(_ arrow: Arrow, bend: CGFloat, _ connectables: Connectables) -> ArrowGeometry {
            var arrow = arrow
            arrow.bend = bend
            return ArrowGeometry(arrow: arrow, strokeWidth: ArrowStyle.strokeWidth) { connectables[$0] }
        }

        /// A bend that goes round, and its line.
        private struct Way {
            let bend: CGFloat
            let points: [CGPoint]
        }

        /// The bend that goes round what is in the way of the arrow bent by `first`: the least on each side that keeps clear, the
        /// farthest clearance either can keep first; of the two, the one that crosses fewer lines, then the one that stays in the
        /// container both ends are in, then the smaller, then the one to the left of the way the arrow runs (so one that runs on to
        /// the right goes over, and one that comes back goes under). Nil for nothing in the way, and where no bend clears it.
        func bend(from first: CGFloat) -> CGFloat? {
            let length = chord.from.distance(to: chord.to), most = min(length / 2, ArrowStyle.roundMost)
            guard length.isFinite, most > ArrowStyle.roundStep else { return nil }
            let straight = Self.geometry(arrow, bend: first, connectables).bodyPoints()
            guard !obstacles(in: CGRect(enclosing: straight).insetBy(dx: -1, dy: -1)).filter({ passes(straight, over: $0) }).isEmpty else { return nil }
            let area = CGRect(enclosing: [chord.from, chord.to]).insetBy(dx: -most, dy: -most)
            let rects = obstacles(in: area).compactMap { shapes.solidBounds(of: $0) }
            // The least bend on each side at each clearance.
            var found: [[CGFloat: Way]] = ArrowStyle.roundClearances.map { _ in [:] }
            for side in [-1, 1] as [CGFloat] {
                for step in 1...Int(most / ArrowStyle.roundStep) where found[0][side] == nil {
                    var bend = CGFloat(step) * ArrowStyle.roundStep
                    // Never a whole number of a pair's steps, which would hold a slot of the pair (`freeSlot`).
                    if (bend / ArrowStyle.pairBend).rounded() == bend / ArrowStyle.pairBend { bend += 1 }
                    let geometry = Self.geometry(arrow, bend: side * bend, connectables)
                    guard !taken.contains(where: { $0.distance(to: geometry.middle) < ArrowStyle.roundApart }) else { continue }
                    let points = geometry.bodyPoints()
                    guard let kept = clearance(of: points, from: rects) else { continue }
                    for level in kept..<found.count where found[level][side] == nil { found[level][side] = Way(bend: side * bend, points: points) }
                }
            }
            guard let ways = found.first(where: { !$0.isEmpty }) else { return nil }
            guard let left = ways[-1], let right = ways[1] else { return ways.values.first?.bend }
            let lines = lines(through: area), holder = sharedHolder().flatMap { shapes.geometry(of: $0)?.bounds }
            func rank(_ way: Way) -> (crossed: Int, leaves: Int) {
                (lines.count { Self.cross(way.points, $0) }, holder.map { holder in way.points.allSatisfy(holder.contains) ? 0 : 1 } ?? 0)
            }
            let (a, b) = (rank(left), rank(right))
            if a != b { return a < b ? left.bend : right.bend }
            return abs(right.bend) + ArrowStyle.roundTie < abs(left.bend) ? right.bend : left.bend
        }

        // MARK: What is in the way

        /// The shapes in `area` a line may have to go round: with an inside, but the two ends, what holds them, what they hold, what
        /// lies over or under either, and arrows.
        private func obstacles(in area: CGRect) -> [ShapeID] {
            let holding = holders(of: ends.from, in: shapes).union(holders(of: ends.to, in: shapes))
            let own = [ends.from, ends.to].compactMap { shapes.solidBounds(of: $0) }
            return shapes.shapes(touching: area).compactMap { record in
                guard record.id != id, record.id != ends.from, record.id != ends.to, record.kind != Arrow.kind, !holding.contains(record.id),
                      let bounds = shapes.solidBounds(of: record.id), bounds.intersects(area), shapes.geometry(of: record.id)?.isHidden != true,
                      !own.contains(where: { $0.insetBy(dx: ArrowStyle.roundGraze, dy: ArrowStyle.roundGraze).intersects(bounds) }),
                      holders(of: record.id, in: shapes).isDisjoint(with: [ends.from, ends.to]) else { return nil }
                return record.id
            }
        }

        /// The innermost shape both ends are in.
        private func sharedHolder() -> ShapeID? {
            let far = holders(of: ends.to, in: shapes)
            var next = shapes.shape(ends.from)?.container, seen: Set<ShapeID> = []
            while let holder = next, seen.insert(holder).inserted {
                if far.contains(holder) { return holder }
                next = shapes.shape(holder)?.container
            }
            return nil
        }

        /// Whether a line runs through a shape, by its outline: past the corner of a round one is not over it.
        private func passes(_ line: [CGPoint], over shape: ShapeID) -> Bool {
            guard let geometry = shapes.geometry(of: shape), Self.touches(line, geometry.bounds.insetBy(dx: ArrowStyle.roundGraze, dy: ArrowStyle.roundGraze)) else { return false }
            return zip(line, line.dropFirst()).contains { !intersections(ofSegmentFrom: $0, to: $1, withPolygon: geometry.outline).isEmpty }
        }

        /// The place in `roundClearances` of the farthest a line keeps from every one of `rects`; nil for one nearer than the last.
        private func clearance(of line: [CGPoint], from rects: [CGRect]) -> Int? {
            let along = CGRect(enclosing: line), clearances = ArrowStyle.roundClearances
            var level = 0
            for rect in rects {
                while Self.touches(line, within: along, rect.insetBy(dx: -clearances[level], dy: -clearances[level])) {
                    level += 1
                    guard level < clearances.count else { return nil }
                }
            }
            return level
        }

        private static func touches(_ line: [CGPoint], within along: CGRect? = nil, _ rect: CGRect) -> Bool {
            if let along, !along.insetBy(dx: -1, dy: -1).intersects(rect) { return false }
            return zip(line, line.dropFirst()).contains { segment(from: $0, to: $1, crosses: rect) }
        }

        // MARK: The lines it may cross

        /// The other arrows' lines that may come through `area`. Asked of the boxes of an arrow's ends before its line is worked out.
        private func lines(through area: CGRect) -> [[CGPoint]] {
            shapes.shapes(touching: area).compactMap { record in
                guard record.id != id, let arrow = record.typed(as: Arrow.self) else { return nil }
                let bound = [arrow.props.start, arrow.props.end].compactMap { $0.binding.flatMap { shapes.shape($0.shapeID)?.box } }
                if bound.count == 2 {
                    let both = bound[0].union(bound[1]), reach = max(both.width, both.height)
                    guard both.insetBy(dx: -reach, dy: -reach).intersects(area) else { return nil }
                }
                guard shapes.geometry(of: record.id)?.isHidden != true else { return nil }
                return ArrowDefinition().arrowGeometry(of: arrow, in: shapes).bodyPoints()
            }
        }

        private static func cross(_ a: [CGPoint], _ b: [CGPoint]) -> Bool {
            guard CGRect(enclosing: a).insetBy(dx: -1, dy: -1).intersects(CGRect(enclosing: b).insetBy(dx: -1, dy: -1)) else { return false }
            return zip(a, a.dropFirst()).contains { from, to in
                zip(b, b.dropFirst()).contains { start, end in
                    let r = to - from, s = end - start, denominator = r.cross(s)
                    guard abs(denominator) > 1e-9 else { return false }
                    let t = (start - from).cross(s) / denominator, u = (start - from).cross(r) / denominator
                    return (0...1).contains(t) && (0...1).contains(u)
                }
            }
        }
    }
}
