import CoreGraphics
import Foundation

// Where the pen goes: round a card and its name, across a row, along an arrow. Pure, in view points, y down, from the thing's own corner.

/// A card to be circled, as it is on screen.
struct LoopedBox: Hashable {
    var size: CGSize
    /// How far its name stands above it, and how wide that is; zero for one with no name over it.
    var nameHeight: CGFloat = 0
    var nameWidth: CGFloat = 0
    /// How round each corner is: top right, top left (the name's, where it has one), bottom left, bottom right.
    var round: [CGFloat] = [0, 0, 0, 0]
    /// The room each way (top, right, bottom, left) before the next thing.
    var rooms: [CGFloat] = [999, 999, 999, 999]
}

extension PenLine {
    /// Once round a card and its name and a little more, the way a right hand goes: from the top, over to the left, down, round, and back on
    /// to its own start.
    ///
    /// No jitter anywhere: what makes it a hand's is that it leans, so no side runs along the card's; that each corner is only as square as
    /// what it has to clear, tight at three and loose at the top right, where nothing stands beside a name; and that the next shape's
    /// starts, leans and closes a little differently (`seed`). A hand squeezes between neighbors too: `box.rooms`. `k` is the pen's size.
    static func loop(round box: LoopedBox, _ tip: PenTip, scale k: CGFloat, seed: String) -> PenLine {
        var random = SeededNumbers(seed)
        let thick = [tip.half(0, 1), tip.half(1, 0), tip.half(0, 1), tip.half(1, 0)]
        let w = box.size.width, h = box.size.height, name = box.nameHeight
        let wide = max(w, box.nameWidth), tall = h + name, mx = wide / 2, my = (h - name) / 2
        let out = mix(MarkerStyle.reach.lowerBound, MarkerStyle.reach.upperBound, min(max((sqrt(wide * tall) - 240) / 100, 0), 1)) * k
        // How far out the ink's middle goes on each side: 3 off the next thing, or, where the ink then couldn't stay off its own card, half
        // way between the two.
        let want = box.rooms.enumerated().map { i, room in
            max(min(out * random.next(0.92, 1), max(room - 3 * k, room / 2 + thick[i])) - thick[i], thick[i] + 1)
        }
        var far = want
        let least = zip(want, thick).map { $0 - $1 }.min() ?? 0
        let gaps = box.round.map { _ in min(random.next(2, 4) * k, least * 0.6) }
        let lean = min(out * random.next(0.12, 0.36), least - (gaps.max() ?? 0)) / max(wide, tall)
        func turned(_ x: CGFloat, _ y: CGFloat, _ by: CGFloat) -> CGPoint {
            CGPoint(x: mx + (x - mx) * cos(by) + (y - my) * sin(by), y: my - (x - mx) * sin(by) + (y - my) * cos(by))
        }
        let corners = [(wide, 0, 0), (box.nameWidth, -name, 1), (0, -name, 1), (0, h, 2), (wide, h, 3)].map { x, y, i in
            (at: turned(x, y, -lean), round: box.round[i])
        }
        // Four quarters, each about a middle of its own: an ellipse where the corner lets it be one, and squarer until the ink is `gap` clear
        // of it where it doesn't.
        func quarter(_ cx: CGFloat, _ cy: CGFloat, _ x: CGFloat, _ y: CGFloat, _ gap: CGFloat) -> [CGPoint] {
            let sx: CGFloat = x > cx ? 1 : -1, sy: CGFloat = y > cy ? 1 : -1, a = abs(x - cx), b = abs(y - cy)
            var n: CGFloat = 2
            for corner in corners {
                let off = (tip.half(sx, sy) + gap - 0.414 * corner.round) / 2.squareRoot()
                let u = ((corner.at.x - cx) * sx + off) / a, v = ((corner.at.y - cy) * sy + off) / b
                guard u > 0, v > 0 else { continue }
                var high: CGFloat = 40
                for _ in 0..<30 {
                    let middle = (n + high) / 2
                    if pow(u, middle) + pow(v, middle) > 1 { n = middle } else { high = middle }
                }
            }
            return (0..<90).map { i in
                let t = CGFloat(i) / 360 * 2 * .pi
                return CGPoint(x: cx + sx * a * pow(cos(t), 2 / n), y: cy + sy * b * pow(sin(t), 2 / n))
            }
        }
        func back(_ points: [CGPoint]) -> [CGPoint] { points.dropFirst().reversed() }
        let top = wide * random.next(0.36, 0.5), bottom = wide * random.next(0.46, 0.6)
        let left = mix(-name, h, random.next(0.46, 0.6)), right = mix(-name, h, random.next(0.5, 0.64)), from = wide * random.next(0.58, 0.8)
        // It laps its start by about 4% of the way, and closes a little above it.
        let steps = 600, lap = Int((CGFloat(steps) * random.next(0.036, 0.046)).rounded()), up = min(MarkerStyle.joinRise * 2 * thick[0], least * 0.25)
        var path: [CGPoint] = []
        // Leaning, and closing above its start, take it further out: drawn in until they don't.
        for _ in 0..<4 {
            let t = -name - far[0], r = wide + far[1], b = h + far[2], l = -far[3]
            var once = quarter(top, right, r, t, gaps[0]) + [CGPoint(x: top, y: t)]
            once += back(quarter(top, left, l, t, gaps[1])) + [CGPoint(x: l, y: left)]
            once += quarter(bottom, left, l, b, gaps[2]).dropFirst() + [CGPoint(x: bottom, y: b)]
            once += back(quarter(bottom, right, r, b, gaps[3])) + [CGPoint(x: r, y: right)]
            once = Array(evenly(once.map { turned($0.x, $0.y, lean) }, count: steps).points.prefix(steps))
            // On the top, a third of the way in from the right or so.
            var start = Int((CGFloat(steps) * 0.2).rounded())
            for (j, point) in once.enumerated() where point.y < my && abs(point.x - from) < abs(once[start].x - from) { start = j }
            path = (0...(steps + lap)).map { j in
                func at(_ d: Int) -> CGPoint { once[(start + j + steps + d) % steps] }
                let q = at(0), a = at(-2), b = at(2), l = max(hypot(b.x - a.x, b.y - a.y), 1e-9)
                let by = up * settled(1 - CGFloat(steps + lap - j) / (1.6 * CGFloat(lap)))
                return CGPoint(x: q.x - (b.y - a.y) / l * by, y: q.y + (b.x - a.x) / l * by)
            }
            let reached = path.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
            for (j, got) in [-name - reached.minY, reached.maxX - wide, reached.maxY - h, -reached.minX].enumerated() { far[j] += want[j] - got }
        }
        let count = 280, last = CGFloat(count) * CGFloat(lap) / CGFloat(steps + lap)
        return PenLine(path, count: count) { i in 1 - MarkerStyle.joinLift * pow(min(max(1 - CGFloat(count - i) / last, 0), 1), 1.5) }
    }

    /// Left to right with a breath of an arc.
    static func swipe(from a: CGPoint, to b: CGPoint, arc: CGFloat = 1) -> PenLine {
        PenLine((0...60).map { i in
            let u = CGFloat(i) / 60
            return CGPoint(x: mix(a.x, b.x, u), y: mix(a.y, b.y, u) - arc * 4 * u * (1 - u))
        }, count: 80, floor: 0.9)
    }

    /// Along a line from its tail to its head and `past` both, a hand following it nearly: from a little on one side of it to a little on
    /// the other, `drift` at most.
    static func along(_ line: [CGPoint], past: CGFloat, drift: CGFloat) -> PenLine? {
        guard line.count > 1 else { return nil }
        let first = line[0], second = line[1], last = line[line.count - 1], before = line[line.count - 2]
        func beyond(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            let l = max(hypot(b.x - a.x, b.y - a.y), 1e-9)
            return CGPoint(x: b.x + (b.x - a.x) / l * past, y: b.y + (b.y - a.y) / l * past)
        }
        let whole = [beyond(second, first)] + line + [beyond(before, last)]
        let length = evenly(whole, count: 1).length, count = min(max(Int((length / 3).rounded()), 80), 320), even = evenly(whole, count: count).points
        let off = even.indices.map { i in
            let a = even[max(0, i - 3)], b = even[min(count, i + 3)], l = max(hypot(b.x - a.x, b.y - a.y), 1e-9), u = CGFloat(i) / CGFloat(count)
            let by = (mix(-1, 1, u) - 3.6 * u * (1 - u)) * drift
            return CGPoint(x: even[i].x - (b.y - a.y) / l * by, y: even[i].y + (b.x - a.x) / l * by)
        }
        return PenLine(even: off, length: length, floor: 0.7)
    }
}
