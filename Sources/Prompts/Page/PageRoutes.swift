import CoreGraphics
import Geometry

/// The way a page's arrow goes to a file: level from the line that names it, up or down at a column between the two cards, and level again into
/// the file. A page's arrows to one file share its column and its head, so an upright is one file's and a level run out of the page is one
/// line's: lines that join go to the same file from there, and those that cross only cross.
public nonisolated struct PageRoute: Equatable {
    /// Its head: how long, and half as wide as.
    private static let length: CGFloat = 8, half: CGFloat = 3.5
    /// How far short of a card its head stops, as far as a drawn arrow's does: what a selected card has round it is between, down to 50%.
    public static let clear: CGFloat = 10
    /// The least room it leaves there, where two cards nearly touch, and what's level behind its head.
    private static let least: CGFloat = 2, run: CGFloat = 2
    /// How wide a turn is at the most, and at the least where many are side by side.
    private static let turn: CGFloat = 12, tightest: CGFloat = 5
    /// How far apart two columns are at the most, and how much of the room between the cards they take.
    private static let apart: CGFloat = 12, share: CGFloat = 0.76
    /// Of two cards one over the other: how far out it goes round them, inside the room a skill has at its edge, and its head's room there.
    private static let loop: CGFloat = 21, loopClear: CGFloat = 7
    /// How near it comes to a card it goes round.
    private static let around: CGFloat = 5

    public let start: CGPoint
    /// Its head's tip, and the way it points: 1 to the right, -1 to the left.
    public let end: CGPoint
    public let way: CGFloat
    /// Up to the head's back.
    let line: CGPath
    /// The line walked, to be pressed and to know what's in its way.
    public let points: [CGPoint]

    /// The box of its head.
    public var head: CGRect { CGRect(x: way > 0 ? end.x - Self.length : end.x, y: end.y - Self.half, width: Self.length, height: Self.half * 2) }

    /// The head: a solid point, as an open one is a card's own mark for opening.
    var tip: CGPath {
        let path = CGMutablePath(), back = end.x - way * Self.length
        path.addLines(between: [end, CGPoint(x: back, y: end.y - Self.half), CGPoint(x: back, y: end.y + Self.half)])
        path.closeSubpath()
        return path
    }

    var bounds: CGRect { line.boundingBoxOfPath.union(head).insetBy(dx: -2, dy: -2) }

    /// How far a point is from it.
    func distance(to point: CGPoint) -> CGFloat {
        var nearest = CGFloat.greatestFiniteMagnitude
        for (from, to) in zip(points, points.dropFirst()) {
            let along = CGVector(dx: to.x - from.x, dy: to.y - from.y), length = along.dx * along.dx + along.dy * along.dy
            let t = length > 0 ? min(1, max(0, ((point.x - from.x) * along.dx + (point.y - from.y) * along.dy) / length)) : 0
            nearest = min(nearest, hypot(point.x - from.x - along.dx * t, point.y - from.y - along.dy * t))
        }
        return nearest
    }

    // MARK: Finding them

    /// A file's card: where it is, the height its arrows come in at, and the room that's its own, its name over it included.
    public struct Card {
        let frame: CGRect
        let entry: CGFloat
        let room: CGRect

        public init(frame: CGRect, entry: CGFloat, room: CGRect) { (self.frame, self.entry, self.room) = (frame, entry, room) }
    }

    /// One of a page's arrows: the height of its line, and which of the cards it goes to.
    public struct Ask {
        let y: CGFloat
        let target: Int

        public init(y: CGFloat, target: Int) { (self.y, self.target) = (y, target) }
    }

    /// The routes of a page's arrows, one for each of `asks`, to `cards`, round them and `others`: the rest of the skill's.
    public static func between(_ page: CGRect, asks: [Ask], to cards: [Card], round others: [CGRect]) -> [PageRoute] {
        var routes = [PageRoute?](repeating: nil, count: asks.count)
        for side in Side.allCases {
            let ours = asks.indices.filter { Side(of: cards[asks[$0].target].frame, from: page) == side }
            guard !ours.isEmpty else { continue }
            let files = Set(ours.map { asks[$0].target }).sorted { (cards[$0].entry, cards[$0].frame.minX) < (cards[$1].entry, cards[$1].frame.minX) }
            let columns = side.columns(for: ordered(files, asks: ours.map { asks[$0] }, cards), from: page, to: cards)
            for index in ours {
                let ask = asks[index], tip = side.tip(at: cards[ask.target], from: page)
                let straight = Course(columns: [columns.at[ask.target]!], levels: [], turn: columns.turn)
                let blocked = (others + cards.indices.filter { $0 != ask.target }.map { cards[$0].room }).map { $0.insetBy(dx: -around, dy: -around) }
                func route(_ course: Course) -> PageRoute { PageRoute(from: CGPoint(x: side.edge(of: page), y: ask.y), to: tip, way: side == .round ? -1 : side.way, by: course) }
                let direct = route(straight)
                guard side != .round, !direct.isClear(of: blocked) else { routes[index] = direct; continue }
                routes[index] = side.detours(from: page, y: ask.y, to: tip, blocked: blocked).lazy.map(route).first { $0.isClear(of: blocked) } ?? direct
            }
        }
        return routes.map { $0! }
    }

    /// Where it goes up or down, and at what heights it's level between two such places.
    private struct Course {
        let columns: [CGFloat]
        let levels: [CGFloat]
        let turn: CGFloat
    }

    /// Which side of its page a file is, which is the side its arrows leave by.
    private enum Side: CaseIterable {
        case right, left
        /// One over the other: out of the right side and back in at it.
        case round

        init(of card: CGRect, from page: CGRect) { self = card.minX >= page.maxX - 1 ? .right : card.maxX <= page.minX + 1 ? .left : .round }

        var way: CGFloat { self == .left ? -1 : 1 }
        func edge(of page: CGRect) -> CGFloat { self == .left ? page.minX : page.maxX }

        func tip(at card: Card, from page: CGRect) -> CGPoint {
            guard self != .round else { return CGPoint(x: card.frame.maxX + loopClear, y: card.entry) }
            let edge = self == .right ? card.frame.minX : card.frame.maxX, gap = abs(edge - self.edge(of: page))
            return CGPoint(x: edge - way * min(clear, max(least, gap - length - run - tightest * 2)), y: card.entry)
        }

        /// Each file's column, the first the nearest to the page, and how wide the turns onto them are.
        func columns(for files: [Int], from page: CGRect, to cards: [Card]) -> (at: [Int: CGFloat], turn: CGFloat) {
            let from = edge(of: page), many = CGFloat(files.count - 1)
            guard self != .round else {
                let out = max(page.maxX, files.map { cards[$0].frame.maxX }.max() ?? page.maxX) + loop
                return (Dictionary(uniqueKeysWithValues: files.enumerated().map { ($1, out - CGFloat($0) * min(3, 6 / max(1, many))) }), turn)
            }
            // Between the page and the nearest of them, short of its head.
            let room = max(2, (files.map { abs(tip(at: cards[$0], from: page).x - from) }.min() ?? 0) - length - run)
            let apart = many > 0 ? min(PageRoute.apart, room * share / many) : 0, first = (room - apart * many) / 2
            return (Dictionary(uniqueKeysWithValues: files.enumerated().map { ($1, from + way * (first + CGFloat($0) * apart)) }),
                    min(turn, first, many > 0 ? max(tightest, apart) : turn))
        }

        /// The ways round what's between the page and a file, the shortest first: up or down only by the file, only by the page, and by both with
        /// a level run over or under what's in the way.
        func detours(from page: CGRect, y: CGFloat, to tip: CGPoint, blocked: [CGRect]) -> [Course] {
            let from = edge(of: page), back = tip.x - way * (length + run), low = min(from, back), high = max(from, back)
            let between = blocked.filter { $0.maxX > low && $0.minX < high && ($0.minX > page.maxX || $0.maxX < page.minX) }
            guard let near = between.map({ way > 0 ? $0.minX : $0.maxX }).min(by: { abs($0 - from) < abs($1 - from) }),
                  let far = between.map({ way > 0 ? $0.maxX : $0.minX }).min(by: { abs($0 - back) < abs($1 - back) }) else { return [] }
            let first = (from + near) / 2, last = (far + back) / 2, turn = min(PageRoute.turn, abs(near - from) / 2, abs(back - far) / 2)
            guard turn > 1 else { return [] }
            func climb(_ level: CGFloat) -> CGFloat { abs(level - y) + abs(level - tip.y) }
            let levels: [CGFloat] = between.flatMap { [$0.minY, $0.maxY] }.sorted { climb($0) < climb($1) }
            let once = [last, first].map { Course(columns: [$0], levels: [], turn: turn) }
            return once + levels.map { Course(columns: [first, last], levels: [$0], turn: turn) }
        }
    }

    /// The files in the order of their columns from the page: the one in which the fewest lines cross, found by trading neighbors.
    private static func ordered(_ files: [Int], asks: [Ask], _ cards: [Card]) -> [Int] {
        guard files.count > 1 else { return files }
        let lines = Dictionary(grouping: asks, by: \.target).mapValues { $0.map(\.y) }
        func passes(_ file: Int, _ y: CGFloat) -> Bool {
            let ends = lines[file]! + [cards[file].entry]
            return y > ends.min()! && y < ends.max()!
        }
        /// With `a`'s column nearer the page than `b`'s: `a`'s way in crosses `b`'s column, and `b`'s lines cross `a`'s.
        func crossings(_ a: Int, _ b: Int) -> Int { (passes(b, cards[a].entry) ? 1 : 0) + lines[b]!.count { passes(a, $0) && !lines[a]!.contains($0) } }
        var order = files, isSettled = false, rounds = files.count
        while !isSettled, rounds > 0 {
            isSettled = true
            rounds -= 1
            for at in 1..<order.count where crossings(order[at], order[at - 1]) < crossings(order[at - 1], order[at]) {
                order.swapAt(at - 1, at)
                isSettled = false
            }
        }
        return order
    }

    // MARK: Drawing one

    private init(from start: CGPoint, to tip: CGPoint, way: CGFloat, by course: Course) {
        let back = CGPoint(x: tip.x - way * Self.length, y: tip.y)
        var walk = Walk(from: start)
        for (at, column) in course.columns.enumerated() {
            let y = walk.points.last!.y, next = at < course.levels.count ? course.levels[at] : back.y
            let before = at > 0 ? (course.columns[at - 1] + column) / 2 : start.x, after = at + 1 < course.columns.count ? (column + course.columns[at + 1]) / 2 : back.x
            walk.step(at: column, from: y, to: next, turning: min(course.turn, abs(column - before)), then: min(course.turn, abs(after - column)),
                      out: before < column ? 1 : -1, on: after > column ? 1 : -1)
        }
        walk.line(to: back)
        (self.start, self.end, self.way, self.line, self.points) = (start, tip, way, walk.path, walk.points + [tip])
    }

    /// Whether it's in none of `cards`. What isn't level or upright of it is a turn's few points, near enough to be judged by their boxes.
    private func isClear(of cards: [CGRect]) -> Bool {
        let (xs, ys) = (points.map(\.x), points.map(\.y))
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -1, dy: -1)
        let near = cards.filter { $0.intersects(box) }
        return near.isEmpty || zip(points, points.dropFirst()).allSatisfy { from, to in
            let (left, right, top, bottom) = (min(from.x, to.x), max(from.x, to.x), min(from.y, to.y), max(from.y, to.y))
            return !near.contains { $0.minX < right && left < $0.maxX && $0.minY < bottom && top < $0.maxY }
        }
    }

    /// A path as it's made, and the points it goes by.
    private struct Walk {
        /// How long a quarter circle's handles are, of its radius.
        private static let quarter: CGFloat = 0.5523
        private(set) var points: [CGPoint]
        private let made = CGMutablePath()
        var path: CGPath { made.copy()! }

        init(from start: CGPoint) {
            points = [start]
            made.move(to: start)
        }

        mutating func line(to point: CGPoint) {
            guard point != points.last else { return }
            points.append(point)
            made.addLine(to: point)
        }

        /// From level to level by a column: a quarter turn onto it and one off it, or an S across it where it's no higher than they are.
        mutating func step(at column: CGFloat, from y: CGFloat, to next: CGFloat, turning first: CGFloat, then second: CGFloat, out: CGFloat, on: CGFloat) {
            let rise = abs(next - y), up: CGFloat = next < y ? -1 : 1
            guard rise > 0.5 else { return }
            let wide = min(first, second)
            guard out != on || rise >= wide * 2 else {
                let steep = rise / (wide * 2), lean = steep * .pi / 2, reach = wide * (0.25 + 0.3 * steep), handle = wide * (0.5 + 0.05 * steep)
                let middle = CGPoint(x: column, y: (y + next) / 2), along = CGVector(dx: cos(lean) * reach * out, dy: sin(lean) * reach * up)
                line(to: CGPoint(x: column - out * wide, y: y))
                curve(CGPoint(x: column - out * (wide - handle), y: y), CGPoint(x: middle.x - along.dx, y: middle.y - along.dy), to: middle)
                curve(CGPoint(x: middle.x + along.dx, y: middle.y + along.dy), CGPoint(x: column + out * (wide - handle), y: next), to: CGPoint(x: column + out * wide, y: next))
                return
            }
            let onto = min(first, rise / 2), off = min(second, rise / 2), left = 1 - Self.quarter
            line(to: CGPoint(x: column - out * onto, y: y))
            curve(CGPoint(x: column - out * onto * left, y: y), CGPoint(x: column, y: y + up * onto * left), to: CGPoint(x: column, y: y + up * onto))
            line(to: CGPoint(x: column, y: next - up * off))
            curve(CGPoint(x: column, y: next - up * off * left), CGPoint(x: column + on * off * left, y: next), to: CGPoint(x: column + on * off, y: next))
        }

        private mutating func curve(_ first: CGPoint, _ second: CGPoint, to end: CGPoint) {
            let start = points.last!, steps = 8
            made.addCurve(to: end, control1: first, control2: second)
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps), u = 1 - t
                func mix(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat { u * u * u * a + 3 * u * u * t * b + 3 * u * t * t * c + t * t * t * d }
                points.append(CGPoint(x: mix(start.x, first.x, second.x, end.x), y: mix(start.y, first.y, second.y, end.y)))
            }
        }
    }
}
