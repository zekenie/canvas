import CoreGraphics
import Foundation
import Prompts
import TestKit

private let page = CGRect(x: 0, y: 0, width: 420, height: 400)

/// A card of one line's height beside the page, 72 away as new files are put, its arrows in at its middle.
private func card(_ y: CGFloat, x: CGFloat = 492) -> CGRect { CGRect(x: x, y: y, width: 280, height: 36) }

private func routes(_ asks: [(y: CGFloat, target: Int)], to cards: [CGRect], round others: [CGRect] = []) -> [PageRoute] {
    PageRoute.between(page, asks: asks.map { PageRoute.Ask(y: $0.y, target: $0.target) }, to: cards.map { PageRoute.Card(frame: $0, entry: $0.midY, room: $0) }, round: others)
}

private extension PageRoute {
    /// Its straight pieces, but for those a turn is made of.
    var runs: [(from: CGPoint, to: CGPoint)] { zip(points, points.dropFirst()).filter { $0.x == $1.x || $0.y == $1.y }.map { (from: $0, to: $1) } }
    /// Where it goes up or down.
    var columns: [CGFloat] { runs.filter { $0.from.x == $0.to.x && abs($0.from.y - $0.to.y) > 1 }.map(\.from.x) }

    /// How many times it crosses another.
    func crossings(_ other: PageRoute) -> Int {
        func side(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        return runs.reduce(0) { count, a in
            count + other.runs.count { b in side(a.from, a.to, b.from) * side(a.from, a.to, b.to) < 0 && side(b.from, b.to, a.from) * side(b.from, b.to, a.to) < 0 }
        }
    }

    func isClear(of rect: CGRect) -> Bool { points.allSatisfy { !rect.contains($0) } && !runs.contains { rect.intersects(CGRect(x: min($0.from.x, $0.to.x), y: min($0.from.y, $0.to.y), width: abs($0.from.x - $0.to.x), height: abs($0.from.y - $0.to.y))) } }
}

@MainActor let pageRouteTests = Suite("The ways of a page's arrows", [
    test("an arrow leaves level with its line and comes in level at the file's first line, its head short of the card") {
        let there = card(20), route = routes([(300, 0)], to: [there])[0]
        expectEqual(route.start, CGPoint(x: page.maxX, y: 300))
        expectEqual(route.end, CGPoint(x: there.minX - PageRoute.clear, y: there.midY))
        expectEqual(route.head.maxX, route.end.x)
        // The last run of all is the head's own.
        let last = try require(route.runs.dropLast().last)
        expect(last.from.y == last.to.y && last.from.x < route.head.minX, "level behind its head: \(last)")
        expectEqual(route.columns.count, 1)
    },
    test("a file on the left has its arrow from the page's left side, its head as far from the card") {
        let there = card(20, x: -72 - 280), route = routes([(300, 0)], to: [there])[0]
        expectEqual(route.start.x, page.minX)
        expectEqual(route.end, CGPoint(x: there.maxX + PageRoute.clear, y: there.midY))
        expectEqual(route.way, -1)
        expectEqual(route.head.minX, route.end.x)
        expect(route.points.allSatisfy { $0.x <= page.minX })
    },
    test("one file has one column, whichever lines go to it, and two files have two") {
        let found = routes([(100, 0), (200, 0), (300, 0), (300, 1)], to: [card(0), card(60)])
        let columns = found.map(\.columns)
        expect(columns.allSatisfy { $0.count == 1 }, "\(columns)")
        expectEqual(Set(columns[0] + columns[1] + columns[2]).count, 1)
        expect(columns[3] != columns[0])
        expect(found[0..<3].allSatisfy { $0.end == found[0].end })
    },
    test("columns are in the order that crosses the fewest: none, where each line's file is in its order") {
        for (lines, cards) in [([200, 240, 280], [card(0), card(48), card(96)]), ([20, 60, 100], [card(200), card(248), card(296)]), ([100, 140, 180], [card(0), card(140), card(320)])] as [([CGFloat], [CGRect])] {
            let found = routes(lines.enumerated().map { ($1, $0) }, to: cards)
            for (at, route) in found.enumerated() { for other in found[(at + 1)...] { expectEqual(route.crossings(other), 0, "\(lines)") } }
        }
    },
    test("a card in the way is gone round, its name too, and the arrow still comes in at its file") {
        let between = CGRect(x: 492, y: 0, width: 420, height: 120), far = card(20, x: 1000)
        for y: CGFloat in [60, 110, 300] {
            let direct = routes([(y, 0)], to: [far])[0], route = routes([(y, 0)], to: [far], round: [between])[0]
            expectEqual(route.end, direct.end)
            expect(route.isClear(of: between), "from \(y): \(route.points)")
            expect(!direct.isClear(of: between), "it was in the way from \(y)")
        }
    },
    test("two cards one over the other: out of the right side and back in at it, inside the room at the skill's edge") {
        let under = CGRect(x: 0, y: 440, width: 420, height: 60)
        let route = routes([(300, 0)], to: [under])[0]
        expectEqual(route.start.x, page.maxX)
        expectEqual(route.way, -1)
        expect(route.end.x > under.maxX && route.end.y == under.midY)
        expect(route.points.allSatisfy { $0.x >= page.maxX && $0.x < page.maxX + SkillSpace.inset })
    },
    test("between cards that nearly touch the head still touches neither") {
        for gap: CGFloat in [24, 32, 40] {
            let there = card(20, x: page.maxX + gap), route = routes([(300, 0)], to: [there])[0]
            expect(route.head.maxX < there.minX && route.head.minX > page.maxX, "\(gap): \(route.head)")
            expect(route.columns.allSatisfy { $0 > page.maxX && $0 < route.head.minX }, "\(gap): \(route.columns)")
        }
    },
    test("a line level with its file goes straight, and one a little off bends without going back") {
        expectEqual(routes([(38, 0)], to: [card(20)])[0].columns, [])
        let bent = routes([(46, 0)], to: [card(20)])[0]
        expect(zip(bent.points, bent.points.dropFirst()).allSatisfy { $0.x <= $1.x && $0.y >= $1.y }, "\(bent.points)")
    },
])
