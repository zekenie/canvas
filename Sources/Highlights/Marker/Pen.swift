import CoreGraphics
import Foundation

// A highlighter's flat tip and the ink it leaves: where a hand goes, how fast, and what the tip's edges sweep. Pure, in view points, y down.

/// A flat tip with rounded corners, held at one angle and never turned, so a line is thin one way and thick the other: thick and thin come
/// from the tip, not from a wobble.
struct PenTip: Hashable {
    var long: CGFloat
    var short: CGFloat
    var round: CGFloat
    /// Radians, clockwise from the right.
    var held: CGFloat
    /// How much wider the line is where the hand is slowest.
    var slow: CGFloat

    func scaled(_ k: CGFloat) -> PenTip { PenTip(long: long * k, short: short * k, round: round * k, held: held, slow: slow) }

    func slimmer(by inset: CGFloat) -> PenTip {
        PenTip(long: max(long - inset * 2, 0.4), short: max(short - inset * 2, 0.4), round: max(round - inset, 0.2), held: held, slow: slow)
    }

    /// The point of the tip, `k` times its size, furthest in the direction `(x, y)`.
    func furthest(_ k: CGFloat, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
        let c = cos(held), s = sin(held), a = x * c + y * s, b = -x * s + y * c
        let l = long * k / 2, h = short * k / 2, r = min(round * k, l, h)
        let u = sign(a) * (l - r) + a * r, v = sign(b) * (h - r) + b * r
        return CGPoint(x: u * c - v * s, y: u * s + v * c)
    }

    /// From the middle of a line drawn with it to the ink's edge in a direction, where the hand is as slow as it gets.
    func half(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        let l = hypot(x, y), p = furthest(1.1, x / l, y / l)
        return (p.x * x + p.y * y) / l
    }
}

/// The same numbers every time for the same words: a shape's loop is its own, and never changes from frame to frame.
struct SeededNumbers {
    private var state: UInt32 = 2_166_136_261

    init(_ seed: String) {
        for unit in seed.utf16 { state = (state ^ UInt32(unit)) &* 16_777_619 }
    }

    mutating func next(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
        state = (state ^ (state >> 15)) &* 2_246_822_507
        state = (state ^ (state >> 13)) &* 3_266_489_909
        state ^= state >> 16
        return low + (high - low) * CGFloat(state) / 4_294_967_296
    }
}

/// The way a pen goes, at even steps, with how fast it is at each: a hand slows where its line turns (its speed the cube root of the turn's
/// radius, the two-thirds power law of drawing), presses down for a tenth of the way, and is still going as it lifts, so the end flies off.
struct PenLine {
    struct Point {
        var at: CGPoint
        /// Which way the pen is going, radians.
        var way: CGFloat = 0
        /// Its speed, 1 its fastest.
        var speed: CGFloat = 1
        /// When it is here, 0 to 1 of the time it takes.
        var time: CGFloat = 0
        /// How hard it presses: 1, less where it lifts off.
        var press: CGFloat = 1
    }

    private(set) var points: [Point]
    let length: CGFloat
    /// What the middle of the ink covers.
    let bounds: CGRect

    /// `line` at `count` even steps, timed; `floor` is the slowest a bend makes the hand, and `press` how hard it presses at each step.
    init(_ line: [CGPoint], count: Int, floor: CGFloat = 0.42, press: (Int) -> CGFloat = { _ in 1 }) {
        let (even, length) = Self.evenly(line, count: count)
        self.init(even: even, length: length, floor: floor, press: press)
    }

    init(even: [CGPoint], length: CGFloat, floor: CGFloat, press: (Int) -> CGFloat = { _ in 1 }) {
        self.length = length
        bounds = even.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        var points = even.enumerated().map { Point(at: $1, press: press($0)) }
        let last = points.count - 1
        guard last > 0 else {
            self.points = points
            return
        }
        for i in points.indices {
            let a = even[max(0, i - 1)], b = even[min(last, i + 1)]
            points[i].way = atan2(b.y - a.y, b.x - a.x)
        }
        let radii = points.indices.map { i in
            let a = max(0, i - 4), b = min(last, i + 4)
            return hypot(even[b].x - even[a].x, even[b].y - even[a].y) / max(abs(turn(points[a].way, points[b].way)), 0.02)
        }
        let widest = max(radii.max() ?? 1, .leastNormalMagnitude)
        var speed = radii.map { max(cbrt($0 / widest), floor) }
        for _ in 0..<3 {
            speed = speed.indices.map { i in
                let near = max(0, i - 7)...min(last, i + 7)
                return near.reduce(0) { $0 + speed[$1] } / CGFloat(near.count)
            }
        }
        var time: CGFloat = 0
        for i in points.indices {
            let u = CGFloat(i) / CGFloat(last)
            points[i].speed = speed[i] * mix(0.35, 1, settled(u / 0.1)) * mix(1, 0.85, settled((u - 0.88) / 0.12))
            if i > 0 { time += 2 / (points[i].speed + points[i - 1].speed) }
            points[i].time = time
        }
        for i in points.indices { points[i].time /= time }
        self.points = points
    }

    /// Points an even step apart along a line, and how long it is.
    static func evenly(_ line: [CGPoint], count: Int) -> (points: [CGPoint], length: CGFloat) {
        var run: [CGFloat] = [0]
        for i in line.indices.dropFirst() { run.append(run[i - 1] + hypot(line[i].x - line[i - 1].x, line[i].y - line[i - 1].y)) }
        guard let length = run.last, line.count > 1, count > 0 else { return (line, 0) }
        var points: [CGPoint] = [], j = 1
        points.reserveCapacity(count + 1)
        for i in 0...count {
            let d = length * CGFloat(i) / CGFloat(count)
            while j < run.count - 1, run[j] < d { j += 1 }
            let p = (d - run[j - 1]) / max(run[j] - run[j - 1], 1e-9)
            points.append(CGPoint(x: mix(line[j - 1].x, line[j].x, p), y: mix(line[j - 1].y, line[j].y, p)))
        }
        return (points, length)
    }

    /// How far along (0 to 1) the pen is at `time` (0 to 1).
    func reached(at time: CGFloat) -> CGFloat {
        guard time > 0, points.count > 1 else { return time > 0 ? 1 : 0 }
        guard time < 1 else { return 1 }
        // The first point it isn't yet past.
        var low = 1, high = points.count - 1
        while low < high {
            let middle = (low + high) / 2
            if points[middle].time < time { low = middle + 1 } else { high = middle }
        }
        let a = points[low - 1].time, b = points[low].time
        return (CGFloat(low - 1) + (time - a) / max(b - a, 1e-9)) / CGFloat(points.count - 1)
    }

    /// The outline of the ink from `start` to `end` of the way: what the tip's edges sweep, and the tip itself at each end, so the ends are
    /// cut as a flat tip cuts them. Filled by winding.
    func swept(_ tip: PenTip, from start: CGFloat = 0, to end: CGFloat = 1) -> CGPath {
        let path = CGMutablePath(), last = points.count - 1
        guard end > start, last > 0 else { return path }
        var list = [point(at: start)]
        var i = Int((start * CGFloat(last)).rounded(.down)) + 1
        while i <= last, CGFloat(i) / CGFloat(last) < end {
            list.append(points[i])
            i += 1
        }
        list.append(point(at: end))
        func size(_ point: Point) -> CGFloat { (1 + tip.slow * (1 - point.speed)) * point.press }
        func side(_ way: CGFloat) -> [CGPoint] {
            list.map { point in
                let off = tip.furthest(size(point), -sin(point.way) * way, cos(point.way) * way)
                return CGPoint(x: point.at.x + off.x, y: point.at.y + off.y)
            }
        }
        path.addLines(between: side(1) + side(-1).reversed())
        path.closeSubpath()
        for point in [list[0], list[list.count - 1]] {
            path.addLines(between: (0...40).map { step in
                let angle = -CGFloat(step) / 40 * 2 * .pi, off = tip.furthest(size(point), cos(angle), sin(angle))
                return CGPoint(x: point.at.x + off.x, y: point.at.y + off.y)
            })
            path.closeSubpath()
        }
        return path
    }

    private func point(at u: CGFloat) -> Point {
        let last = points.count - 1, f = min(max(u, 0), 1) * CGFloat(last), i = min(Int(f), last - 1), q = f - CGFloat(i)
        let a = points[i], b = points[i + 1]
        return Point(at: CGPoint(x: mix(a.at.x, b.at.x, q), y: mix(a.at.y, b.at.y, q)), way: a.way + turn(a.way, b.way) * q,
                     speed: mix(a.speed, b.speed, q), time: mix(a.time, b.time, q), press: mix(a.press, b.press, q))
    }
}

/// From `a` to `b`, `p` of the way.
func mix(_ a: CGFloat, _ b: CGFloat, _ p: CGFloat) -> CGFloat { a + (b - a) * p }

/// Slow off, slow in: a minimum-jerk step, 0 before 0 and 1 after 1.
func settled(_ p: CGFloat) -> CGFloat {
    let p = min(max(p, 0), 1)
    return p * p * p * (p * (p * 6 - 15) + 10)
}

private func sign(_ value: CGFloat) -> CGFloat { value > 0 ? 1 : value < 0 ? -1 : 0 }

/// The turn from one way to another, the short way round, radians.
func turn(_ a: CGFloat, _ b: CGFloat) -> CGFloat { atan2(sin(b - a), cos(b - a)) }
