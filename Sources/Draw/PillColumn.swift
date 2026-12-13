import Canvas
import CoreGraphics
import DrawScript
import Geometry

// Where the pills one shape's arrows reach go together: a column on one side of the shape, in the order of the rows its arrows
// leave, so no arrow crosses another or runs over another's pill. Worked out from boxes alone, beside `Surroundings`' landing of
// one pill; Draw's run asks it (`Drawing.landPills`).

/// A pill of a column: its size, and where each of its arrows leaves the shape the column is beside.
public struct ColumnPill: Equatable {
    /// One of its arrows: the row it leaves, or the shape's own bounds for one from the shape as a whole, and the size of the label
    /// it carries (a channel's pill, its words on one line).
    public struct Arrow: Equatable {
        public var from: CGRect
        public var isRow: Bool
        public var label: CGSize?

        public init(from: CGRect, isRow: Bool = true, label: CGSize? = nil) {
            self.from = from
            self.isRow = isRow
            self.label = label
        }
    }

    public var size: CGSize
    public var arrows: [Arrow]
    /// Whether more arrows are to run into it (`share:`): it goes as far out as those of several rows need.
    public var isShared: Bool

    /// For one that shows what it stands for whole, a card: how far down its side arrows begin to come in, each at a place of its own
    /// (under the pill over its top edge); nil for a pill, whose arrows all end at the middle of its side.
    public var sideTop: CGFloat?

    public init(size: CGSize, arrows: [Arrow], sideTop: CGFloat? = nil, isShared: Bool = false) {
        self.size = size
        self.arrows = arrows
        self.sideTop = sideTop
        self.isShared = isShared
    }

    /// Where it would be level with what it is joined from: the middle of its rows' middles.
    var ideal: CGFloat { arrows.isEmpty ? 0 : arrows.map(\.from.midY).reduce(0, +) / CGFloat(arrows.count) }
    /// Where its middle would be for its lines to run level: a card's side is lower than its frame.
    var level: CGFloat { ideal - (arrows.count > 1 ? (sideTop ?? 0) / 2 : 0) }
    /// Whether its arrows' labels sit at their rows: where several rows' arrows run into one pill (a fan at the pill's end).
    var labelsAtRows: Bool { Set(arrows.map(\.from.midY)).count > 1 }

    /// How far out it goes: far enough that its arrows' labels show with their lines either side of them, and, where those sit at
    /// the rows, one after another, that the lines turn and join past them.
    @MainActor
    public var reach: CGFloat {
        guard labelsAtRows || isShared else { return PlacingStyle.reach(forLabel: arrows.compactMap { $0.label?.width }.max() ?? 0) }
        let rows = Dictionary(grouping: arrows, by: \.from.midY).values.map { row -> CGFloat in
            let widths = row.compactMap { $0.label?.width }
            guard labelsAtRows else { return widths.max() ?? 0 }
            return widths.reduce(0, +) + CGFloat(max(widths.count - 1, 0)) * PlacingStyle.labelSpacing / 2
        }
        guard let widest = rows.max(), widest > 0 else { return PlacingStyle.pillReach }
        let turned = min(widest, PlacingStyle.widestLabel) + 2 * PlacingStyle.labelEndRoom + PlacingStyle.labelTurnRoom
        // One to be shared has room for a second label at a row too: an endpoint that comes to read and write it.
        let paired = isShared ? min(2 * widest, PlacingStyle.widestLabel) + PlacingStyle.labelSpacing / 2 + PlacingStyle.labelEndRoom + PlacingStyle.labelTurnRoom : 0
        return max(PlacingStyle.pillReach, turned, paired)
    }

    /// How far out a column of `pills` goes: as its widest needs, half as far again as its outermost lines climb, so those pass the next ones' labels, and,
    /// where rows run into several of them, past all the labels each such row has one after another.
    @MainActor
    static func reach(of pills: [ColumnPill], middles: [CGFloat]) -> CGFloat {
        let climb = zip(pills, middles).map { abs($0.level - $1) }.max() ?? 0
        let atRows = pills.filter(\.labelsAtRows).flatMap(\.arrows)
        let stacked = Dictionary(grouping: atRows, by: \.from.midY).values.map { $0.compactMap { $0.label.map { $0.width + PlacingStyle.labelSpacing / 2 } }.reduce(0, +) }.max() ?? 0
        let past = stacked > 0 ? stacked + PlacingStyle.labelEndRoom + PlacingStyle.labelTurnRoom : 0
        return max(pills.map(\.reach).max() ?? PlacingStyle.pillReach, min(1.5 * climb, PlacingStyle.widestReach), past)
    }

    /// How many of its arrows cross one of `other`'s in one column: each pair whose rows are the other way round from the pills.
    func crossings(with other: ColumnPill) -> Int {
        let (above, below) = ideal <= other.ideal ? (self, other) : (other, self)
        return above.arrows.map { arrow in below.arrows.filter { $0.from.midY < arrow.from.midY - 0.5 }.count }.reduce(0, +)
    }

    /// Where its arrows' labels lie, along the lines `paths` they take on `side` of their shape: halfway, those of one row bowed apart
    /// and counted as one box; at the rows, one after another, where several rows' arrows run into it.
    @MainActor
    func labels(along paths: [[CGPoint]], _ side: Direction) -> [CGRect] {
        var out: [CGFloat: CGFloat] = [:], found: [CGRect] = []
        for (arrow, path) in zip(arrows, paths) {
            guard let size = arrow.label, let from = path.first, let to = path.last else { continue }
            if labelsAtRows {
                let start = out[arrow.from.midY] ?? PlacingStyle.labelEndRoom / 2
                out[arrow.from.midY] = start + size.width + PlacingStyle.labelSpacing / 2
                found.append(CGRect(x: side == .right ? from.x + start : from.x - start - size.width, y: from.y - size.height / 2, width: size.width, height: size.height))
            } else if found.isEmpty {
                let height = labelHeight ?? size.height
                found.append(CGRect(x: (from.x + to.x - size.width) / 2, y: (from.y + to.y - height) / 2, width: size.width, height: height))
            }
        }
        return found
    }

    /// How tall its arrows' labels are together, halfway along: those of several arrows from one row a bow apart.
    @MainActor
    var labelHeight: CGFloat? {
        let heights = arrows.compactMap { $0.label?.height }
        return heights.max().map { $0 + CGFloat(heights.count - 1) * PlacingStyle.labelBow }
    }
}

/// Where a column landed: each pill's rect, in the order they were asked for, what holds the shape that they sit on, back to
/// front, and whether that is in the frame asked for.
public struct ColumnLanding: Equatable {
    public var rects: [CGRect]
    public var above: [[ShapeID]]
    public var isInside: Bool
    /// How much its arrows, pills and labels run over of the lines and labels given: 0 for none.
    public var cost = 0
}

extension PlacingStyle {
    /// The least of its line that shows either side of the label on an arrow to a pill: a channel's pill has it at `pillReach`.
    public static let leastLabelRoom: CGFloat = 24
    /// The widest label a pill's reach is drawn out for, its words on one line; longer, they wrap.
    public static let widestLabel: CGFloat = 240
    /// How far out a column stands at most for how far up and down its lines climb.
    public static let widestReach: CGFloat = 300
    /// Past the labels at their rows, what the lines of several rows take to turn and join at the pill they run into.
    public static let labelTurnRoom: CGFloat = 40
    /// How far apart the labels of two arrows from one row to one pill lie, their lines bowed (Arrows' slots).
    public static let labelBow: CGFloat = 30
    /// In from the edges of the frame a column is kept in.
    public static let columnInset: CGFloat = 16

    /// From one arrow's place down a card's side to the next, the least that can be, and how far in from its ends they are (as LineRows lands them).
    static let landingStep: (wanted: CGFloat, least: CGFloat, corner: CGFloat) = (24, 16, 14)

    /// How far from the shape a pill is put down whose arrows carry labels as wide as `label`: `pillReach`, or where that leaves too
    /// little of the line, far enough that its words don't wrap.
    public static func reach(forLabel label: CGFloat) -> CGFloat {
        label + 2 * leastLabelRoom <= pillReach ? pillReach : min(label, widestLabel) + 2 * labelEndRoom
    }
}

extension Surroundings {
    /// The pills of one shape, `near`, landed as a column beside it: on the first of `sides` (right and left), a reach out, else on the
    /// next, else farther out, where the pills and their arrows are clear of what is on the board and of `avoiding`. Each is level with
    /// the row its arrow leaves, as near as the others' room leaves it, in the rows' order: lines from one side of the shape to one
    /// edge of the column, in one order at both ends, cross neither each other nor a pill. Of the spots that are clear, the one whose
    /// arrows, pills and labels run over the fewest of `lines` (the other arrows there) and `labels`.
    ///
    /// `standing` are the pills an earlier run left beside `near`: where they stand in a column on the side tried, the new ones take
    /// the free places in it, in row order, and none of those moves; no such place, and the side is passed over at that reach.
    ///
    /// `frame` is the frame `near` is in: the column goes in it where it fits (`PlacingStyle.columnInset` in), else wholly outside
    /// it; nil for none, or for one nothing can be put in. Nil where nowhere is clear.
    ///
    /// `under` are lines only a pill itself is kept off; `shifted`, a column of its own that far below where it is level with its rows.
    public func landing(ofColumn pills: [ColumnPill], beside near: ShapeID, bounds: CGRect, sides: [Direction] = [.right, .left], frame: CGRect? = nil,
                        mayEnter: Bool = true, standing: [(rect: CGRect, pill: ColumnPill)] = [], avoiding: [CGRect] = [], lines: [[CGPoint]] = [],
                        under: [[CGPoint]] = [], labels: [CGRect] = [], shifted: CGFloat = 0) -> ColumnLanding? {
        guard !pills.isEmpty, bounds.isFinite, !bounds.isNull, pills.allSatisfy({ $0.size.width.isFinite && $0.size.height.isFinite && $0.ideal.isFinite }) else { return nil }
        let own = obstacle(near)
        func holds(_ rect: CGRect) -> Bool { rect.contains(bounds) && rect != bounds }
        let standingRects = standing.map(\.rect)
        let finite = avoiding.filter(\.isFinite)
        let planned = finite.filter { !holds($0) }, regions = finite.filter(holds)
        let reach = ColumnPill.reach(of: pills, middles: Self.middles(of: pills, among: []) ?? [])

        struct Candidate { let rects: [CGRect]; let cost: Int }
        /// The column at `x` (the edge of it that faces `near`), or nil where it isn't clear.
        func candidate(_ side: Direction, at x: CGFloat, joining: [(rect: CGRect, pill: ColumnPill)], inside: Bool) -> Candidate? {
            guard let middles = Self.middles(of: pills, among: joining) else { return nil }
            var rects = zip(pills, middles).map { pill, middle in
                CGRect(x: side == .right ? x : x - pill.size.width, y: middle + shifted - pill.size.height / 2, width: pill.size.width, height: pill.size.height)
            }
            // A card level with its rows may be over the frame's top or bottom: as much lower or higher as holds it.
            if inside, joining.isEmpty, pills.contains(where: { $0.sideTop != nil }), let room = frame?.insetBy(dx: PlacingStyle.columnInset, dy: PlacingStyle.columnInset) {
                let all = rects.reduce(CGRect.null) { $0.union($1) }
                if all.height <= room.height { rects = rects.map { $0.offsetBy(dx: 0, dy: max(room.minY, min(all.minY, room.maxY - all.height)) - all.minY) } }
            }
            var cost = 0, theirLabels = labels
            for (pill, rect) in zip(pills, rects) {
                // Room above what is below it for that one's title; a pill has none itself.
                let wanted = CGRect(x: rect.minX - LayoutProblem.horizontalClearance, y: rect.minY - LayoutProblem.impliedListStep,
                                    width: rect.width + 2 * LayoutProblem.horizontalClearance,
                                    height: rect.height + LayoutProblem.impliedListStep + LayoutProblem.verticalClearance)
                for obstacle in grid.obstacles(in: wanted) where obstacle.id != own {
                    if holds(obstacle.rect) {
                        if obstacle.rect.intersects(rect), !obstacle.rect.contains(rect) { return nil }
                    } else if obstacle.rect.intersects(standingRects.contains(obstacle.rect) ? rect.insetBy(dx: 0, dy: 1 - LayoutProblem.impliedListStep) : wanted) {
                        return nil
                    }
                }
                guard !planned.contains(where: { $0.intersects(wanted) }), !regions.contains(where: { $0.intersects(rect) && !$0.contains(rect) }) else { return nil }
                if let frame {
                    guard inside ? frame.insetBy(dx: PlacingStyle.columnInset, dy: PlacingStyle.columnInset).contains(rect) : !frame.intersects(rect) else { return nil }
                }
                cost += 4 * (lines + under).filter { Self.touches($0, rect) }.count + 4 * labels.filter { $0.intersects(rect) }.count
                let paths = Self.paths(of: pill, from: bounds, to: rect, side)
                for path in paths {
                    let box = path.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }.insetBy(dx: -1, dy: -1)
                    func crosses(_ other: CGRect) -> Bool { other != rect && other.intersects(box) && Self.touches(path, other) }
                    guard !grid.obstacles(in: box).contains(where: { $0.id != own && !holds($0.rect) && crosses($0.rect) }), !planned.contains(where: crosses),
                          !rects.contains(where: crosses) else { return nil }
                    cost += 3 * labels.filter(crosses).count + lines.filter { Self.meets(path, $0) }.count
                }
                for label in pill.labels(along: paths, side) {
                    cost += 4 * theirLabels.filter { $0.intersects(label) }.count + 2 * lines.filter { Self.touches($0, label) }.count
                    theirLabels.append(label)
                }
            }
            return Candidate(rects: rects, cost: cost)
        }
        /// How far out the column starts on `side` outside the frame, past its edge.
        func past(_ side: Direction) -> CGFloat {
            guard let frame else { return 0 }
            return (side == .right ? frame.maxX - bounds.maxX : bounds.minX - frame.minX) + LayoutProblem.horizontalClearance
        }
        for inside in frame == nil ? [false] : mayEnter ? [true, false] : [false] {
            // Outside a frame, its nearer edge before the side asked for where that one is a reach farther off.
            var sides = sides.filter { $0 == .right || $0 == .left }
            if frame != nil, !inside, sides.count == 2, past(sides[0]) > past(sides[1]) + reach { sides.reverse() }
            var best: Candidate?
            search: for step in 1...PlacingStyle.pillSteps {
                for side in sides {
                    let edge = side == .right ? bounds.maxX : bounds.minX, way: CGFloat = side == .right ? 1 : -1
                    func facing(_ rect: CGRect) -> CGFloat { side == .right ? rect.minX : rect.maxX }
                    var x = edge + way * (max(reach, inside || frame == nil ? 0 : past(side)) + CGFloat(step - 1) * PlacingStyle.pillReach)
                    var joining: [(rect: CGRect, pill: ColumnPill)] = []
                    if step == 1, shifted == 0 {
                        // The column standing on this side, the nearest where there are several, if its reach holds the new arrows' labels.
                        let there = standing.filter { (facing($0.rect) - edge) * way > 0 }
                        if let first = there.map({ (facing($0.rect) - edge) * way }).min(), first >= reach - PlacingStyle.leastLabelRoom {
                            x = edge + way * first
                            joining = there.filter { abs(facing($0.rect) - x) < 1 }
                        }
                    }
                    guard let found = candidate(side, at: x, joining: joining, inside: inside) else { continue }
                    if found.cost < best?.cost ?? .max { best = found }
                    if found.cost == 0 { break search }
                }
            }
            guard let best else { continue }
            let shapes = reading.document.shapes
            let above = best.rects.map { rect in
                grid.obstacles(in: rect).filter { $0.id != own && holds($0.rect) && shapes.indices.contains($0.id) }.sorted { $0.id < $1.id }.map { shapes[$0.id].id }
            }
            return ColumnLanding(rects: best.rects, above: above, isInside: inside, cost: best.cost)
        }
        return nil
    }

    /// How far apart the middles of two pills of a column are at least, `a` over `b`: the pills a step apart, and the labels halfway
    /// along their arrows `PlacingStyle.labelSpacing` apart.
    private static func apart(_ a: ColumnPill, _ b: ColumnPill) -> CGFloat {
        var least = (a.size.height + b.size.height) / 2 + LayoutProblem.impliedListStep
        guard !a.labelsAtRows, !b.labelsAtRows, let above = a.arrows.first, let below = b.arrows.first,
              let mine = a.labelHeight, let theirs = b.labelHeight else { return least }
        // Halfway along, so half as far apart as the pills and their rows are together.
        least = max(least, 2 * ((mine + theirs) / 2 + PlacingStyle.labelSpacing) - (below.from.midY - above.from.midY))
        return least
    }

    /// The middles of the pills of a column, each as near level with its rows as their room allows, in the rows' order (those of one
    /// row in the order given); among `standing`, which keep their places, each new one in the free place nearest its rows. Nil where
    /// one has none between those its rows put it between.
    static func middles(of pills: [ColumnPill], among standing: [(rect: CGRect, pill: ColumnPill)]) -> [CGFloat]? {
        let order = pills.indices.sorted { (pills[$0].ideal, $0) < (pills[$1].ideal, $1) }
        var middles = Array(repeating: CGFloat(0), count: pills.count)
        guard standing.isEmpty else {
            var column = standing.map { (middle: $0.rect.midY, pill: $0.pill) }
            for index in order {
                let pill = pills[index], ideal = pill.ideal
                var low = -CGFloat.infinity, high = CGFloat.infinity
                for member in column {
                    if member.pill.ideal < ideal - 0.5 { low = max(low, member.middle + apart(member.pill, pill)) }
                    if member.pill.ideal > ideal + 0.5 { high = min(high, member.middle - apart(pill, member.pill)) }
                }
                // Level with its rows, against either end of its room, or beside one of those of its own row.
                let same = column.filter { abs($0.pill.ideal - ideal) <= 0.5 }
                let spots = [min(max(pill.level, low), high)] + same.flatMap { [$0.middle + apart($0.pill, pill), $0.middle - apart(pill, $0.pill)] }
                let free = spots.filter { spot in
                    spot >= low - 1e-6 && spot <= high + 1e-6 && same.allSatisfy { spot >= $0.middle ? spot - $0.middle >= apart($0.pill, pill) - 1e-6 : $0.middle - spot >= apart(pill, $0.pill) - 1e-6 }
                }
                guard let nearest = free.min(by: { abs($0 - pill.level) < abs($1 - pill.level) - 1e-6 }) else { return nil }
                middles[index] = nearest
                column.append((nearest, pill))
            }
            return middles
        }
        // Runs of pills nearer than they may be, each about the middle of what its members ask: the least they move in all. Where one is
        // a card, the one most arrows go into is level, and the others make way over and under it.
        let most = pills.contains { $0.sideTop != nil } ? pills.map(\.arrows.count).max() ?? 0 : 0
        var offsets: [CGFloat] = [], runs: [(sum: CGFloat, weight: CGFloat, count: Int)] = []
        for (place, index) in order.enumerated() {
            offsets.append(place == 0 ? 0 : offsets[place - 1] + apart(pills[order[place - 1]], pills[index]))
            let weight: CGFloat = most > 1 && pills[index].arrows.count == most ? 1000 : 1
            runs.append((weight * (pills[index].level - offsets[place]), weight, 1))
            while runs.count > 1, let last = runs.last, case let before = runs[runs.count - 2], last.sum / last.weight < before.sum / before.weight {
                runs.removeLast(2)
                runs.append((before.sum + last.sum, before.weight + last.weight, before.count + last.count))
            }
        }
        var place = 0
        for run in runs {
            for _ in 0..<run.count {
                middles[order[place]] = run.sum / run.weight + offsets[place]
                place += 1
            }
        }
        return middles
    }

    /// The lines the arrows of a pill at `rect` take (`path(of:…)`): into a card, each to a place of its own down its side, as near level
    /// with its row as they leave room.
    static func paths(of pill: ColumnPill, from bounds: CGRect, to rect: CGRect, _ side: Direction) -> [[CGPoint]] {
        let rows = pill.arrows.indices.filter { pill.arrows[$0].isRow }.sorted { (pill.arrows[$0].from.midY, $0) < (pill.arrows[$1].from.midY, $1) }
        var ends: [Int: CGFloat] = [:]
        if let top = pill.sideTop, rows.count > 1 {
            let landing = PlacingStyle.landingStep, side = (top: rect.minY + top + landing.corner, bottom: rect.maxY - landing.corner)
            let step = min(landing.wanted, (side.bottom - side.top) / CGFloat(rows.count - 1))
            if step >= landing.least,
               let places = Spacing.places(for: rows.map { pill.arrows[$0].from.midY }, apart: Array(repeating: step, count: rows.count - 1), within: side.top...side.bottom) {
                ends = Dictionary(uniqueKeysWithValues: zip(rows, places))
            }
        }
        return pill.arrows.indices.map { path(of: pill.arrows[$0], from: bounds, to: rect, at: ends[$0], side) }
    }

    /// The line an arrow from `bounds` to a pill at `rect` on `side` of it takes, as points: from a row, level out of its end and level
    /// into the middle of the pill's near side, or `at` a height of it; from the shape as a whole, straight between the middles, to the pill's edge.
    static func path(of arrow: ColumnPill.Arrow, from bounds: CGRect, to rect: CGRect, at height: CGFloat? = nil, _ side: Direction) -> [CGPoint] {
        let near = side == .right ? rect.minX : rect.maxX
        guard arrow.isRow else {
            let middle = CGPoint(x: bounds.midX, y: bounds.midY), end = CGPoint(x: rect.midX, y: rect.midY)
            func at(_ x: CGFloat) -> CGPoint { CGPoint(x: x, y: end.x == middle.x ? end.y : middle.y + (end.y - middle.y) * (x - middle.x) / (end.x - middle.x)) }
            return [at(side == .right ? bounds.maxX : bounds.minX), at(near)]
        }
        return level(from: CGPoint(x: side == .right ? arrow.from.maxX : arrow.from.minX, y: arrow.from.midY), to: CGPoint(x: near, y: height ?? rect.midY))
    }

    /// A line level at both ends, as points.
    static func level(from: CGPoint, to: CGPoint) -> [CGPoint] {
        guard abs(to.y - from.y) > 1 else { return [from, to] }
        let half = (to.x - from.x) / 2
        let curve = Cubic(from, CGPoint(x: from.x + half, y: from.y), CGPoint(x: to.x - half, y: to.y), to)
        return (0...8).map { curve.point(at: CGFloat($0) / 8) }
    }

    /// Whether a line of points passes through `rect`.
    static func touches(_ line: [CGPoint], _ rect: CGRect) -> Bool { zip(line, line.dropFirst()).contains { crosses($0, $1, rect) } }

    /// Whether two lines of points cross.
    static func meets(_ a: [CGPoint], _ b: [CGPoint]) -> Bool {
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
        return zip(a, a.dropFirst()).contains { p, q in
            zip(b, b.dropFirst()).contains { r, s in side(p, q, r) * side(p, q, s) < 0 && side(r, s, p) * side(r, s, q) < 0 }
        }
    }
}
