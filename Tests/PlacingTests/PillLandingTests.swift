@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Draw
import DrawScript
import TestKit

// Where `Surroundings.landing(of:joinedFrom:of:)` lands a pill an arrow from a row reaches (connect 24, wave 8): below the shape,
// under the row's left end, then right of it and left of it level with the row, each where the straight line from the row to
// the pill crosses nothing and the pill is clear of what's there; nil where nowhere is.

@MainActor private func harness(_ records: AnyShapeRecord...) throws -> EditorHarness {
    try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin()], file: CanvasFile(root: CanvasDocument(shapes: records)))
}

@MainActor private func box(_ id: ShapeID, _ rect: CGRect, in container: ShapeID? = nil) -> AnyShapeRecord {
    AnyShapeRecord(ShapeRecord(id: id, Box(rect))).copy(as: id, container: container)
}

@MainActor private func corral(_ id: ShapeID, _ frame: CGRect) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, Corral(frame))) }

private let pill = CGSize(width: 200, height: 40)
/// The shape the arrow leaves, and the row it leaves from: its second line.
private let near = CGRect(x: 0, y: 0, width: 400, height: 200)
private let row = CGRect(x: 0, y: 100, width: 400, height: 24)
@MainActor private let reach = PlacingStyle.pillReach

@MainActor let pillLandingTests = Suite("A far pill landed by its line", [
    test("nothing round it: below the shape, wholly left of the row's left end where rows are under it (E4 panel 4), a reach down") {
        let a = ShapeID()
        let h = try harness(box(a, near))
        let landing = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: row, of: a))
        expectEqual(landing.rect, CGRect(x: -200, y: 200 + reach, width: 200, height: 40), "straight down would run along the shape's own side")
    },
    test("the shape's last row: below, under the row's left end, the line straight down") {
        let a = ShapeID()
        let h = try harness(box(a, near))
        let last = CGRect(x: 0, y: 176, width: 400, height: 24)
        let landing = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: last, of: a))
        expectEqual(landing.rect, CGRect(x: -100, y: 200 + reach, width: 200, height: 40))
    },
    test("a shape below: right of it, level with the row, the pill's middle at the row's middle") {
        let a = ShapeID(), below = ShapeID()
        let h = try harness(box(a, near), box(below, CGRect(x: -800, y: 260, width: 2000, height: 1000)))
        let landing = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: row, of: a))
        expectEqual(landing.rect, CGRect(x: 400 + reach, y: 92, width: 200, height: 40))
        expectEqual(landing.rect.midY, row.midY)
    },
    test("below taken and a shape on the row's line to the right (connect 24: refunds): left of it, level, never through the shape") {
        let a = ShapeID(), below = ShapeID(), right = ShapeID()
        let h = try harness(box(a, near), box(below, CGRect(x: -800, y: 260, width: 2000, height: 1000)),
                            box(right, CGRect(x: 480, y: 60, width: 100, height: 100)))
        let landing = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: row, of: a))
        expectEqual(landing.rect, CGRect(x: -reach - 200, y: 92, width: 200, height: 40))
    },
    test("the frame the shape is in is no obstacle: the pill lands in it, raised above it") {
        let k = ShapeID(), a = ShapeID()
        let h = try harness(corral(k, CGRect(x: -1000, y: -1000, width: 3000, height: 3000)), box(a, near, in: k))
        let landing = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: row, of: a))
        expectEqual(landing.rect, CGRect(x: -200, y: 200 + reach, width: 200, height: 40))
        expectEqual(landing.above, [k])
    },
    test("a frame's bottom edge within the first reach below: never a pill across the edge, wholly in the frame or wholly out of it") {
        let k = ShapeID(), a = ShapeID()
        let edge = CGRect(x: -1000, y: -1000, width: 3000, height: 1000 + 200 + reach + 20)
        let h = try harness(corral(k, edge), box(a, near, in: k))
        let landing = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: row, of: a))
        expect(edge.contains(landing.rect) || !edge.intersects(landing.rect), "not across the edge: \(landing.rect) \(edge)")
        expectEqual(landing.above, edge.contains(landing.rect) ? [k] : [], "raised above the frame only where it sits on it")
    },
    test("below, slid in under the shape, would cut across the rows under the row (a tall shape, a top row): taken only where the row is the last, else the pill goes level with the row") {
        let a = ShapeID(), left = ShapeID(), right = ShapeID()
        let top = CGRect(x: 0, y: 0, width: 400, height: 24)
        let h = try harness(box(a, CGRect(x: 0, y: 0, width: 400, height: 600)), box(left, CGRect(x: -300, y: 700, width: 240, height: 2000)),
                            box(right, CGRect(x: 250, y: 700, width: 800, height: 2000)))
        let landing = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: top, of: a))
        expectEqual(landing.rect, CGRect(x: 400 + reach, y: top.midY - 20, width: 200, height: 40), "right of it, level with the row")
        // The row is the shape's last: the line under the shape cuts nothing, and the slide in is taken.
        let last = CGRect(x: 0, y: 576, width: 400, height: 24)
        let under = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: last, of: a))
        expect(under.rect.minY >= 600, "below the shape: \(under.rect)")
    },
    test("a line between rows (a key, level): level with the row first, left of the shape, then right (T3 panel 4, T6 panel 3)") {
        let a = ShapeID(), left = ShapeID()
        let h = try harness(box(a, near))
        let landing = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: row, of: a, level: true))
        expectEqual(landing.rect, CGRect(x: -reach - 200, y: 92, width: 200, height: 40), "left, the line leaving the row's side straight")
        let walled = try harness(box(a, near), box(left, CGRect(x: -180, y: 60, width: 100, height: 100)))
        let right = try require(Surroundings(on: .root, moving: pill, in: walled.editor)?.landing(of: pill, joinedFrom: row, of: a, level: true))
        expectEqual(right.rect, CGRect(x: 400 + reach, y: 92, width: 200, height: 40), "a shape on the line to the left: right, level")
    },
    test("a key with both sides of its row taken: below, slid out past the row's end by the mark's room, never under the end") {
        let a = ShapeID(), right = ShapeID(), left = ShapeID()
        let h = try harness(box(a, near), box(right, CGRect(x: 480, y: 60, width: 100, height: 100)), box(left, CGRect(x: -180, y: 60, width: 100, height: 100)))
        let landing = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: row, of: a, level: true))
        expect(landing.rect.minY >= near.maxY, "below the shape: \(landing.rect)")
        expect(landing.rect.maxX <= row.minX - PlacingStyle.markRoom || landing.rect.minX >= row.maxX + PlacingStyle.markRoom,
               "out past the end by the mark's room: \(landing.rect)")
        // The last row too, where an endpoint's pill would go straight under its end.
        let last = CGRect(x: 0, y: 176, width: 400, height: 24)
        let under = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: last, of: a, level: true))
        expect(under.rect.maxX <= last.minX - PlacingStyle.markRoom || under.rect.minX >= last.maxX + PlacingStyle.markRoom, "\(under.rect)")
    },
    test("a pill there already joins clean where its line from the row crosses no shape, the shape and the pill itself aside") {
        let a = ShapeID(), other = ShapeID(), standIn = ShapeID()
        let far = CGRect(x: -300, y: 500, width: 200, height: 40)
        let h = try harness(box(a, near), box(other, CGRect(x: 300, y: 300, width: 300, height: 120)), box(standIn, far))
        let surroundings = try require(Surroundings(on: .root, moving: pill, in: h.editor))
        expect(surroundings.joinsClean(row, of: a, to: far, standIn: standIn), "from the row's left end down and out to it: clear")
        let across = CGRect(x: 700, y: 500, width: 200, height: 40)
        expect(!surroundings.joinsClean(row, of: a, to: across), "from its right end, through the other shape")
        expect(!surroundings.joinsClean(row, of: a, to: far, avoiding: [CGRect(x: -250, y: 300, width: 200, height: 50)]), "through a box planned")
    },
    test("a pill there already is not joined clean where its line leaves the shape as a landed one never does: straight down its side, in across its rows, or for a key straight under the row's end") {
        let a = ShapeID()
        let h = try harness(box(a, near))
        let surroundings = try require(Surroundings(on: .root, moving: pill, in: h.editor))
        // Under the row's left end, the line straight down the shape's own side past the rows below the row.
        expect(!surroundings.joinsClean(row, of: a, to: CGRect(x: 0, y: 500, width: 200, height: 40)), "down the side")
        // Under the shape short of its edge: the line cuts across the rows under the row.
        expect(!surroundings.joinsClean(row, of: a, to: CGRect(x: 100, y: 500, width: 200, height: 40)), "in across the rows")
        // The shape's last row: straight under its end is a landed pill's way for an endpoint, but a key leaves its end level.
        let last = CGRect(x: 0, y: 176, width: 400, height: 24)
        let under = CGRect(x: -100, y: 500, width: 200, height: 40)
        expect(surroundings.joinsClean(last, of: a, to: under), "straight down from the last row's end, for an endpoint's call")
        expect(!surroundings.joinsClean(last, of: a, to: under, level: true), "never for a key")
        expect(surroundings.joinsClean(last, of: a, to: CGRect(x: -400, y: 500, width: 200, height: 40), level: true), "slid out past the mark's room: clean")
        expect(surroundings.joinsClean(row, of: a, to: CGRect(x: -400, y: 92, width: 200, height: 40), level: true), "level with the row: clean")
    },
    test("the labels the arrows at the shape carry: a line that would run under one is passed over, a pill whose line does is not joined clean") {
        let a = ShapeID()
        let h = try harness(box(a, near))
        let surroundings = try require(Surroundings(on: .root, moving: pill, in: h.editor))
        // A channel's pill on another arrow, in the way of the line left level with the row.
        let label = CGRect(x: -200, y: 100, width: 100, height: 24)
        let landing = try require(surroundings.landing(of: pill, joinedFrom: row, of: a, level: true, labels: [label]))
        expect(landing.rect != CGRect(x: -reach - 200, y: 92, width: 200, height: 40), "not left: \(landing.rect)")
        expectEqual(landing.rect.minX, 400 + reach, "right of the shape, level")
        expect(!surroundings.joinsClean(row, of: a, to: CGRect(x: -400, y: 92, width: 200, height: 40), labels: [label]), "a pill at the end of that line")
        expect(surroundings.joinsClean(row, of: a, to: CGRect(x: -400, y: 92, width: 200, height: 40), labels: [label.offsetBy(dx: 0, dy: 200)]), "a label off it")
    },
    test("a box planned that holds the shape (the frame it moves with) is a region the pill sits on, and a move's pill is landed where the move leaves the shape, in view or not") {
        let a = ShapeID()
        let h = try harness(box(a, near))
        let surroundings = try require(Surroundings(on: .root, moving: pill, in: h.editor))
        let frame = CGRect(x: -600, y: -100, width: 1600, height: 500)
        let landing = try require(surroundings.landing(of: pill, joinedFrom: row, of: a, avoiding: [frame, near], level: true))
        expectEqual(landing.rect, CGRect(x: -reach - 200, y: 92, width: 200, height: 40), "level left, on the frame")
        // A frame that the spot would straddle is still refused.
        let narrow = CGRect(x: -300, y: -100, width: 1000, height: 500)
        let right = try require(surroundings.landing(of: pill, joinedFrom: row, of: a, avoiding: [narrow], level: true))
        expect(!right.rect.intersects(narrow) || narrow.contains(right.rect), "never across the frame's edge: \(right.rect)")
        expect(right.rect.minX != -reach - 200, "the first left spot straddles it: \(right.rect)")
        // Out of the view, a move's pill still lands level.
        let far = CGRect(x: 100_000, y: 100_000, width: 400, height: 200), farRow = CGRect(x: 100_000, y: 100_100, width: 400, height: 24)
        let h2 = try harness(box(a, far))
        let outside = try require(Surroundings(on: .root, moving: pill, in: h2.editor))
        expectEqual(try require(outside.landing(of: pill, joinedFrom: farRow, of: a, level: true, inView: false)).rect.midY, farRow.midY, "a move's pill, level")
    },
    test("walled in on every side: nil, for the caller to land it as draw does") {
        let a = ShapeID(), below = ShapeID(), right = ShapeID(), left = ShapeID()
        let h = try harness(box(a, near), box(below, CGRect(x: -800, y: 260, width: 2000, height: 1000)),
                            box(right, CGRect(x: 480, y: 60, width: 100, height: 100)), box(left, CGRect(x: -180, y: 60, width: 100, height: 100)))
        expect(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(of: pill, joinedFrom: row, of: a) == nil)
    },
])

/// A pill of a column, whose arrow leaves row `index` of `near`, 24 tall each from 40 down.
private func joined(_ index: Int, label: CGSize? = nil) -> ColumnPill {
    ColumnPill(size: CGSize(width: 100, height: 40), arrows: [.init(from: rows(index), label: label)])
}
private func rows(_ index: Int) -> CGRect { CGRect(x: 0, y: 40 + 24 * CGFloat(index), width: 400, height: 24) }

@MainActor let pillColumnTests = Suite("Pills of one shape landed as a column", [
    test("in the rows' order whatever order they are asked for in, a reach out, about the rows' middle") {
        let a = ShapeID()
        let h = try harness(box(a, near))
        let found = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(ofColumn: [joined(2), joined(0), joined(1)], beside: a, bounds: near))
        expectEqual(found.rects.map(\.midY), [rows(1).midY + 56, rows(1).midY - 56, rows(1).midY], "a step apart")
        expectEqual(Set(found.rects.map(\.minX)), [400 + reach])
    },
    test("each stands level with its own row where there is room for all to") {
        let a = ShapeID()
        let h = try harness(box(a, CGRect(x: 0, y: 0, width: 400, height: 400)))
        let found = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(ofColumn: [joined(0), joined(6)], beside: a, bounds: CGRect(x: 0, y: 0, width: 400, height: 400)))
        expectEqual(found.rects.map(\.midY), [rows(0).midY, rows(6).midY])
    },
    test("joins the ones standing: those stay where they are, and a new one takes the free place its row puts it in, above, between or below") {
        let a = ShapeID(), first = ShapeID(), last = ShapeID()
        let standing = [(first, rows(0).midY - 80, 0), (last, rows(3).midY + 40, 3)].map { id, middle, row in
            (id, CGRect(x: 400 + reach, y: middle - 20, width: 100, height: 40), row)
        }
        let h = try harness(box(a, near), box(first, standing[0].1), box(last, standing[1].1))
        let surroundings = try require(Surroundings(on: .root, moving: pill, in: h.editor))
        let found = try require(surroundings.landing(ofColumn: [joined(1), joined(4)], beside: a, bounds: near, standing: standing.map { ($0.1, joined($0.2)) }))
        expectEqual(found.rects.map(\.minX), [400 + reach, 400 + reach], "in the column there")
        expect(found.rects[0].minY >= standing[0].1.maxY + 16 && found.rects[0].maxY <= standing[1].1.minY - 16, "between them: \(found.rects)")
        expect(found.rects[1].minY >= standing[1].1.maxY + 16, "below the last: \(found.rects)")
    },
    test("one whose arrows need it farther out than a pill level with one of its rows lands beyond that pill, in the rows' order, only where it has no spot by itself on either side") {
        let a = ShapeID(), wall = ShapeID(), there = ShapeID()
        let standing = CGRect(x: 400 + reach, y: rows(0).midY - 20, width: 100, height: 40)
        var card = joined(0, label: CGSize(width: 60, height: 20))
        card.arrows.append(.init(from: rows(2), label: CGSize(width: 60, height: 20)))
        card.size = CGSize(width: 200, height: 120)
        for walled in [false, true] {
            let left = box(wall, CGRect(x: -1200, y: walled ? -1000 : 5000, width: 1100, height: 2000))
            let h = try harness(box(a, near), box(there, standing), left)
            let found = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(ofColumn: [card], beside: a, bounds: near, standing: [(standing, joined(0))]))
            guard walled else {
                expect(found.rects[0].maxX < near.minX, "the other side is free: \(found.rects)")
                continue
            }
            expect(found.rects[0].minX >= near.maxX + card.reach && card.reach > reach + PlacingStyle.leastLabelRoom, "as far out as its labels need: \(found.rects)")
            expect(found.rects[0].minY >= standing.maxY + 16, "below the pill of its first row: \(found.rects)")
        }
    },
    test("on the side asked for first, else on the other; in the frame where it fits, else wholly outside; nowhere, nil") {
        let a = ShapeID(), wall = ShapeID(), k = ShapeID()
        let h = try harness(box(a, near), box(wall, CGRect(x: 450, y: -2000, width: 2000, height: 4000)))
        let surroundings = try require(Surroundings(on: .root, moving: pill, in: h.editor))
        expectEqual(surroundings.landing(ofColumn: [joined(0)], beside: a, bounds: near)?.rects.first?.maxX, -reach, "right of it is taken")
        expect(surroundings.landing(ofColumn: [joined(0)], beside: a, bounds: near, sides: [.right]) == nil)
        for (frame, inside) in [(CGRect(x: -40, y: -40, width: 900, height: 500), true), (CGRect(x: -40, y: -40, width: 500, height: 500), false)] {
            let h = try harness(corral(k, frame), box(a, near, in: k))
            let found = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(ofColumn: [joined(0), joined(1)], beside: a, bounds: near, frame: frame))
            expectEqual(found.isInside, inside)
            expect(found.rects.allSatisfy { inside ? frame.contains($0) : !frame.intersects($0) }, "\(found.rects) \(frame)")
            expectEqual(found.above, Array(repeating: inside ? [k] : [], count: 2))
        }
    },
    test("as far out as its widest label needs its words on one line, and apart enough for the labels halfway along to read apart") {
        let a = ShapeID()
        let h = try harness(box(a, near))
        let label = CGSize(width: 150, height: 60)
        let found = try require(Surroundings(on: .root, moving: pill, in: h.editor)?.landing(ofColumn: [joined(0, label: label), joined(1, label: label)], beside: a, bounds: near))
        expect(found.rects[0].minX - near.maxX >= 150 + 2 * PlacingStyle.leastLabelRoom, "\(found.rects)")
        let middles = zip([0, 1], found.rects).map { (rows($0).midY + $1.midY) / 2 }
        expect(middles[1] - middles[0] >= 60, "the labels: \(middles)")
    },
])
