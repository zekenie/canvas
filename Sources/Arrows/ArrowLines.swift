import Canvas
import CoreGraphics
import Geometry

// How the lines that stand for several arrows run (`ArrowLevels`): the side of each box a line leaves and arrives by, where along it,
// and its curve. Arithmetic on the boxes and the zoom alone, so a line runs the same way from any arrow's point of view, and is laid
// again only when its boxes, what shares a side with it or the zoom changes.

/// Two things with arrows between them, whichever way those go: what a line is known by.
struct ArrowPair: Hashable {
    let a: ShapeID
    let b: ShapeID

    static func == (one: ArrowPair, other: ArrowPair) -> Bool {
        one.a == other.a && one.b == other.b || one.a == other.b && one.b == other.a
    }
    func hash(into hasher: inout Hasher) { hasher.combine(a.hashValue ^ b.hashValue) }
}

/// Which of two lines is over the other: the heavier, and of two as heavy the one whose first arrow is.
struct ArrowLineOrder: Comparable {
    let count: Int
    let first: StackingKey

    static func < (a: ArrowLineOrder, b: ArrowLineOrder) -> Bool { (a.count, a.first) < (b.count, b.first) }
}

/// A line to lay: from the box most of its arrows leave to the one they arrive at.
struct ArrowLineRun {
    struct End {
        let shape: ShapeID
        let box: CGRect
        /// Whether some of its arrows have a head here.
        let isHeaded: Bool
    }

    let from: End
    let to: End
    let order: ArrowLineOrder
    /// Between two containers that hold containers, a line is straight: over a grid of them, curves cross and can't be followed.
    let isStraight: Bool

    /// How wide it is drawn, in view points.
    var width: CGFloat { ArrowStyle.lineWidth(of: order.count) }

    /// The one of its boxes that is in the other, for a container and something it holds; nil for two apart.
    var inner: CGRect? { from.box.contains(to.box) ? to.box : to.box.contains(from.box) ? from.box : nil }
}

/// A line as it is laid, in world units.
struct ArrowLineWay: Equatable {
    /// Its ends, on the edges of its two boxes.
    let tail: CGPoint
    let tip: CGPoint
    /// Its line, from the back of a head it has at either end.
    let line: Cubic
    /// The heads it has at either end, each a triangle, its point first.
    let tailHead: [CGPoint]?
    let tipHead: [CGPoint]?
    let width: CGFloat
    /// What it is drawn within.
    let bounds: CGRect

    /// One not laid yet.
    static let unlaid = ArrowLineWay(tail: .zero, tip: .zero, line: Cubic(.zero, .zero, .zero, .zero), tailHead: nil, tipHead: nil, width: 0, bounds: .null)

    /// The whole of it: what outlines it, and what is hit.
    var path: CGPath {
        let path = CGMutablePath()
        path.move(to: tail)
        path.addLine(to: line.start)
        line.add(to: path, continuing: true)
        path.addLine(to: tip)
        return path
    }

    /// Its way as points, from its tail to its tip.
    var outline: [CGPoint] { [tail] + line.flattened() + [tip] }

    /// How far a point is from it.
    func distance(to point: CGPoint) -> CGFloat {
        min(line.distance(to: point), distanceToSegment(from: point, tail, line.start), distanceToSegment(from: point, line.end, tip))
    }

    /// Whether some of it is in a rect.
    func meets(_ rect: CGRect) -> Bool {
        guard bounds.touches(rect) else { return false }
        return openLine(outline, crosses: rect)
    }

    /// A stretch of its line, and the heads at the ends that are its own.
    struct Part {
        /// The box it is in: the first that holds it, nil for none.
        let box: Int?
        let path: CGPath
        var heads: [[CGPoint]] = []
    }

    /// Its line in stretches, from its tail to its tip, each in one of `boxes` or in none.
    func parted(by boxes: [CGRect]) -> [Part] {
        func box(at t: CGFloat) -> Int? {
            let point = line.point(at: t)
            return boxes.firstIndex { $0.contains(point) }
        }
        var parts: [Part] = [], from: CGFloat = 0, within = boxes.isEmpty ? nil : box(at: 0)
        func add(to t: CGFloat) {
            parts.append(Part(box: within, path: line.trimmed(from: from, to: t).cgPath))
            from = t
        }
        for step in 1...Cubic.segments where !boxes.isEmpty {
            let t = CGFloat(step) / CGFloat(Cubic.segments)
            // Where it leaves one for the next, by halving: a small one between two steps is found on the way.
            while box(at: t) != within {
                var low = max(from, t - 1 / CGFloat(Cubic.segments)), high = t
                for _ in 0..<8 {
                    let middle = (low + high) / 2
                    if box(at: middle) == within { low = middle } else { high = middle }
                }
                add(to: high)
                within = box(at: high)
            }
        }
        add(to: 1)
        if let tailHead { parts[0].heads.append(tailHead) }
        if let tipHead { parts[parts.count - 1].heads.append(tipHead) }
        return parts
    }
}

/// Lines laid at one zoom, all together: those that meet one side of a box share it, in the order of what each leads to. Laying one
/// again moves those it shares a side with, and no other.
struct ArrowLineLayout {
    /// A side of a box a line leaves or arrives by.
    private enum Side: CaseIterable {
        case left, right, top, bottom

        /// The way out of it.
        var out: CGPoint {
            switch self {
            case .left: CGPoint(x: -1, y: 0)
            case .right: CGPoint(x: 1, y: 0)
            case .top: CGPoint(x: 0, y: -1)
            case .bottom: CGPoint(x: 0, y: 1)
            }
        }

        var isUpright: Bool { self == .left || self == .right }

        /// The point of it on `box`, as far along the side as `along` is.
        func point(on box: CGRect, at along: CGFloat) -> CGPoint {
            switch self {
            case .left: CGPoint(x: box.minX, y: along)
            case .right: CGPoint(x: box.maxX, y: along)
            case .top: CGPoint(x: along, y: box.minY)
            case .bottom: CGPoint(x: along, y: box.maxY)
            }
        }
    }

    private struct Place: Hashable {
        let shape: ShapeID
        let side: Side
    }

    /// A line's end on a side.
    private struct Stop {
        let line: ArrowPair
        let isTail: Bool
        /// Where along the side what it leads to is.
        let toward: CGFloat
        /// How much of the side it asks for: its width, and a gap.
        let room: CGFloat
        let order: ArrowLineOrder
    }

    private struct Laid {
        let run: ArrowLineRun
        let from: Side
        let to: Side
        var tail = CGPoint.zero
        var tip = CGPoint.zero
    }

    let zoom: CGFloat
    private var laid: [ArrowPair: Laid] = [:]
    private var stops: [Place: [Stop]] = [:]

    init(zoom: CGFloat) { self.zoom = zoom }

    /// The lines that meet a shape's box.
    func lines(at shape: ShapeID) -> [ArrowPair] {
        Side.allCases.flatMap { side in stops[Place(shape: shape, side: side)]?.map(\.line) ?? [] }
    }

    /// Lays each of these lines as its run is now, nil for one that is no more, and gives how they run, with those they move.
    mutating func lay(_ runs: [(line: ArrowPair, run: ArrowLineRun?)]) -> [(line: ArrowPair, way: ArrowLineWay)] {
        var shared: Set<Place> = [], moved: Set<ArrowPair> = []
        for (line, run) in runs {
            if let was = laid.removeValue(forKey: line) {
                for place in [Place(shape: was.run.from.shape, side: was.from), Place(shape: was.run.to.shape, side: was.to)] {
                    stops[place]?.removeAll { $0.line == line }
                    shared.insert(place)
                }
            }
            guard let run else { continue }
            let (from, to) = sides(of: run), room = (run.width + ArrowStyle.lineRoom) / zoom
            // Each end where the other's box is, or, with one box in the other, both where the inner is.
            for (shape, side, isTail, other) in [(run.from.shape, from, true, run.to.box), (run.to.shape, to, false, run.from.box)] {
                let place = Place(shape: shape, side: side), box = run.inner ?? other
                stops[place, default: []].append(Stop(line: line, isTail: isTail, toward: side.isUpright ? box.midY : box.midX, room: room, order: run.order))
                shared.insert(place)
            }
            laid[line] = Laid(run: run, from: from, to: to)
            moved.insert(line)
        }
        for place in shared {
            for (line, isTail, point) in share(place) {
                guard let now = laid[line], (isTail ? now.tail : now.tip) != point else { continue }
                if isTail { laid[line]?.tail = point } else { laid[line]?.tip = point }
                moved.insert(line)
            }
        }
        return moved.compactMap { line in laid[line].map { (line, way(of: $0)) } }
    }

    /// Where each line that meets a side does: in the middle of what they lead to, a wider one with more of the side, clear of the corners.
    private mutating func share(_ place: Place) -> [(line: ArrowPair, isTail: Bool, point: CGPoint)] {
        let stops = (stops[place] ?? []).sorted { ($0.toward, $0.order) < ($1.toward, $1.order) }
        guard let first = stops.first, let run = laid[first.line]?.run else {
            self.stops[place] = nil
            return []
        }
        let box = first.isTail ? run.from.box : run.to.box
        let start = place.side.isUpright ? box.minY : box.minX, length = place.side.isUpright ? box.height : box.width
        let corner = length * ArrowStyle.lineCorner, usable = length - corner * 2
        let asked = stops.reduce(0) { $0 + $1.room }, given = min(usable, asked * ArrowStyle.lineSpread)
        let middle = stops.reduce(0) { $0 + $1.toward * $1.room } / asked
        var at = min(max(middle - given / 2, start + corner), start + length - corner - given)
        return stops.map { stop in
            let share = stop.room / asked * given
            defer { at += share }
            return (stop.line, stop.isTail, place.side.point(on: box, at: at + share / 2))
        }
    }

    /// The sides a line takes: from one to the other where its boxes stand well apart from left to right, or further apart so than up
    /// and down; out of one side and back into the same, round what stands between them, where one is well above the other; else down
    /// or up. With one box in the other, the side of both they are nearest on.
    private func sides(of run: ArrowLineRun) -> (from: Side, to: Side) {
        let a = run.from.box, b = run.to.box, gap = ArrowStyle.lineGap / zoom
        if run.inner != nil {
            let apart: [(side: Side, by: CGFloat)] = [(.left, a.minX - b.minX), (.right, a.maxX - b.maxX), (.top, a.minY - b.minY), (.bottom, a.maxY - b.maxY)]
            let side = apart.min { abs($0.by) < abs($1.by) }?.side ?? .left
            return (side, side)
        }
        let across = max(b.minX - a.maxX, a.minX - b.maxX), down = max(b.minY - a.maxY, a.minY - b.maxY)
        if across >= gap || across >= gap / 2 && across > down { return a.midX <= b.midX ? (.right, .left) : (.left, .right) }
        if !run.isStraight, down > gap {
            // The side their edges are nearer to being in line on.
            let side: Side = abs(a.minX - b.minX) <= abs(a.maxX - b.maxX) ? .left : .right
            return (side, side)
        }
        return a.midY <= b.midY ? (.bottom, .top) : (.top, .bottom)
    }

    /// A line between two stops: level as it leaves and arrives by left and right sides, straight by the top and the bottom, and from a
    /// box to one in it.
    private func way(of laid: Laid) -> ArrowLineWay {
        let run = laid.run, (tail, tailSide, tip, tipSide) = (laid.tail, laid.from, laid.tip, laid.to)
        let width = run.width / zoom, span = tail.distance(to: tip), isCurved = tailSide.isUpright && !run.isStraight && run.inner == nil
        let share = run.from.isHeaded && run.to.isHeaded ? ArrowStyle.lineHeadsShare : ArrowStyle.lineHeadShare
        let head = min(ArrowStyle.lineHead / zoom + width * ArrowStyle.lineHeadPerWidth, span * share)
        let straight = (tip - tail).normalized
        func back(of end: CGPoint, isHeaded: Bool, along way: CGPoint) -> (neck: CGPoint, triangle: [CGPoint]?) {
            guard isHeaded else { return (end, nil) }
            let neck = end + way * head, across = way.perpendicular * (head / 2)
            return (neck, [end, neck + across, neck - across])
        }
        let (from, tailHead) = back(of: tail, isHeaded: run.from.isHeaded, along: isCurved ? tailSide.out : straight)
        let (to, tipHead) = back(of: tip, isHeaded: run.to.isHeaded, along: isCurved ? tipSide.out : straight * -1)
        let line: Cubic
        if !isCurved {
            line = CubicChain.line(from: from, to: to)
        } else if tailSide == tipSide {
            // Out of a side and back: as far out past the outer of the two as the way down asks for, within limits.
            let reach = min(max(abs(to.y - from.y) * ArrowStyle.lineReturnReach, ArrowStyle.lineReturnLeast / zoom), ArrowStyle.lineReturnMost / zoom)
            let edge = (tailSide == .left ? min(from.x, to.x) : max(from.x, to.x)) + tailSide.out.x * reach
            line = Cubic(from, CGPoint(x: edge, y: from.y), CGPoint(x: edge, y: to.y), to)
        } else {
            let reach = max(abs(to.x - from.x) / 2, ArrowStyle.lineReach / zoom)
            line = Cubic(from, from + tailSide.out * reach, to + tipSide.out * reach, to)
        }
        let ends = CGRect(enclosing: [tail, tip] + (tailHead ?? []) + (tipHead ?? []))
        return ArrowLineWay(tail: tail, tip: tip, line: line, tailHead: tailHead, tipHead: tipHead, width: width,
                            bounds: line.bounds.union(ends).insetBy(dx: -width / 2, dy: -width / 2))
    }
}

/// Whether an open line through the points has some of itself in a rect.
func openLine(_ points: [CGPoint], crosses rect: CGRect) -> Bool {
    if points.contains(where: rect.contains) { return true }
    let polygon = rect.polygon
    return zip(points, points.dropFirst()).contains { a, b in
        // Most pieces are to one side of the rect.
        max(a.x, b.x) >= rect.minX && min(a.x, b.x) <= rect.maxX && max(a.y, b.y) >= rect.minY && min(a.y, b.y) <= rect.maxY
            && !intersections(ofSegmentFrom: a, to: b, withPolygon: polygon).isEmpty
    }
}

extension ArrowStyle {
    // The lines that stand for several arrows seen from afar, in view points unless noted: as wide as `lineWidth` for one arrow and
    // `lineWidthPerDoubling` more each time there are twice as many, up to `lineWidest`.
    nonisolated static let lineWidth: CGFloat = 0.8
    nonisolated static let lineWidthPerDoubling: CGFloat = 0.55
    nonisolated static let lineWidest: CGFloat = 6
    nonisolated static func lineWidth(of count: Int) -> CGFloat { min(lineWidest, lineWidth + lineWidthPerDoubling * log2(CGFloat(max(count, 1)))) }
    /// How far apart two boxes stand for a line to leave one's side for the other's.
    nonisolated static let lineGap: CGFloat = 24
    /// What a line asks of a side beside its width, and how much more than they ask the lines sharing a side are given, where it has it.
    nonisolated static let lineRoom: CGFloat = 3
    nonisolated static let lineSpread: CGFloat = 2.5
    /// The share of a side, at either end, no line meets it in.
    nonisolated static let lineCorner: CGFloat = 0.1
    /// A head is this long and `lineHeadPerWidth` times the line's width more, never over `lineHeadShare` of the way (`lineHeadsShare` where
    /// both ends have one), and as wide as it is long.
    nonisolated static let lineHead: CGFloat = 4
    nonisolated static let lineHeadPerWidth: CGFloat = 1.6
    nonisolated static let lineHeadShare: CGFloat = 0.45
    nonisolated static let lineHeadsShare: CGFloat = 0.3
    /// How far a line goes level before it turns, at the least; half the way across where that is more.
    nonisolated static let lineReach: CGFloat = 20
    /// One that comes back to the side it leaves by stands out by this share of the way down, no less and no more than these.
    nonisolated static let lineReturnReach: CGFloat = 0.15
    nonisolated static let lineReturnLeast: CGFloat = 16
    nonisolated static let lineReturnMost: CGFloat = 60
}
