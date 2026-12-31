import Adornments
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Mentions
import Selection
import TestKit

// A head that comes down on a titled shape (`CoveredEnds`): clear of the title's pill, over it, or under it where there is no room.

/// A box over a titled one, `gap` between them, and an arrow down from it to the titled one, near its left side, where its title starts.
@MainActor private struct Titled {
    static let width: CGFloat = 200, stroke: CGFloat = 3.5
    let h: EditorHarness
    let above: ShapeID, below: ShapeID, arrow: ShapeID
    /// The titled box's top edge.
    let edge: CGFloat

    init(gap: CGFloat, title: String = "Reserve the items on hold", at along: CGFloat = 0.1, zoom: CGFloat = 1, _ change: (inout Arrow) -> Void = { _ in }) throws {
        h = try EditorHarness(plugins: labelPlugins())
        above = h.add(Box(CGRect(x: 80, y: 80, width: Self.width, height: 100)))
        edge = 180 + gap
        below = h.editor.addBox(title, at: CGRect(x: 80, y: edge, width: Self.width, height: 100))
        let anchor = CGPoint(x: along, y: 0.5)
        var made = Arrow(start: .bound(ArrowBinding(shapeID: above, normalizedAnchor: anchor, isPrecise: true, isExact: false)),
                         end: .bound(ArrowBinding(shapeID: below, normalizedAnchor: anchor, isPrecise: true, isExact: false)))
        change(&made)
        arrow = h.add(made)
        h.editor.camera = Camera(origin: .zero, zoom: zoom)
    }

    var kept: ArrowGeometry { get throws { try require(h.editor.arrowGeometry(of: arrow)) } }
    var drawn: ArrowGeometry { get throws { try require(h.editor.drawnArrowGeometry(of: arrow)) } }
    var title: CGRect { get throws { try require(h.editor.adornmentFrames(of: below).first).rect } }

    /// What the head at `end` covers as it is drawn, its stroke included.
    func head(at end: ArrowEnd = .end) throws -> CGRect {
        let drawn = try drawn, tip = drawn.visiblePoint(at: end)
        let head = try require(drawn.arrowheads(strokeWidth: Self.stroke).first { $0.tip == tip })
        let points = [head.wing, head.tip, head.otherWing], xs = points.map(\.x), ys = points.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!).insetBy(dx: -Self.stroke / 2, dy: -Self.stroke / 2)
    }
}

/// A head's gap: how far off what it points at its tip is.
private let headGap = ArrowGeometry.boundGap + 3.5 / 2

@MainActor let coveredEndTests = Suite("Arrows down onto a title", [
    test("a head coming down on a title is drawn a head's gap over it, at every zoom it stands there, and the kept geometry ends at the shape") {
        for zoom: CGFloat in [2, 1, 0.6, 0.35] {
            let board = try Titled(gap: 120, zoom: zoom), title = try board.title
            expectClose(try board.kept.end, CGPoint(x: 100, y: board.edge - headGap))
            expectClose(try board.drawn.end, CGPoint(x: 100, y: title.minY - headGap))
            expectClose(try board.drawn.start, try board.kept.start)
            expect(!(try board.head()).intersects(title), "at \(zoom): the head is clear of the title")
        }
    },
    test("a bent arrow's head is clear of it too, on the same curve") {
        for zoom: CGFloat in [2, 1, 0.6] {
            for bend: CGFloat in [30, -30] {
                let board = try Titled(gap: 160, at: 0.25, zoom: zoom) { $0.bend = bend }, title = try board.title
                guard case .curved(let arc, _, _) = try board.kept.path else { return expect(false, "an arc") }
                expectClose((try board.drawn.end).distance(to: arc.center), arc.radius, within: 1e-6)
                expect(!(try board.head()).intersects(title), "at \(zoom), \(bend): clear of it")
                expect((try board.drawn.end).y < title.minY, "at \(zoom), \(bend): over it")
                expectClose(try board.drawn.middle, try board.kept.middle)
            }
        }
    },
    test("with no room over the title for a head and some line, the head is under the title, its point off the shape") {
        for (gap, zoom) in [(40, 1), (40, 0.6), (30, 0.6), (70, 0.35)] as [(CGFloat, CGFloat)] {
            let board = try Titled(gap: gap, zoom: zoom), title = try board.title, head = try board.head()
            expect(head.maxY <= board.edge + 0.001, "\(gap) at \(zoom): off the shape, \(head) \(board.edge)")
            let seen = head.maxY - max(head.minY, title.maxY)
            expect(seen >= min(head.height, 8), "\(gap) at \(zoom): \(seen) of its \(head.height) is out from under the title")
        }
    },
    test("an arrow whose head no title covers is drawn as it is kept") {
        // Zoomed in till the title, one size on screen, is short of the head; beside the title; with no title; with no head; pointing into
        // the shape (exact); zoomed out, where the title is on the shape.
        let boards = try [
            Titled(gap: 120, zoom: 3),
            Titled(gap: 120, title: "Pay", at: 0.8),
            Titled(gap: 120, title: ""),
            Titled(gap: 120) { $0.endArrowhead = false },
            Titled(gap: 120) { $0.end = .bound(ArrowBinding(shapeID: $0.end.binding!.shapeID, normalizedAnchor: CGPoint(x: 0.1, y: 0.5), isPrecise: true, isExact: true)) },
            Titled(gap: 120, zoom: 0.3),
        ]
        for board in boards { expectClose(try board.drawn.end, try board.kept.end) }
        // From below, and out of the titled shape's top with its head at the other end.
        let up = try Titled(gap: 120) { ($0.start, $0.end) = ($0.end, $0.start) }
        expectClose(try up.drawn.end, try up.kept.end)
        expectClose(try up.drawn.start, try up.kept.start)
    },
    test("a head at its start is cleared as one at its end is, and with one at each end both can be seen") {
        let board = try Titled(gap: 120) { ($0.start, $0.end, $0.startArrowhead) = ($0.end, $0.start, true) }
        expectClose(try board.drawn.start.y, try board.title.minY - headGap)
        expectClose(try board.drawn.end, try board.kept.end)
        expect(!(try board.head(at: .start)).intersects(try board.title))
    },
    test("a head stays out of its arrow's own words: over the title with room between them, else under it") {
        for (gap, isOver) in [(200, true), (90, false)] as [(CGFloat, Bool)] {
            let board = try Titled(gap: gap) { $0.text = "asks for" }, head = try board.head(), words = try require(board.h.editor.shapeContext.geometry(of: board.arrow)?.label)
            expect(!head.intersects(words), "\(gap): \(head) \(words)")
            expectEqual(head.maxY < (try board.title).minY, isOver, "\(gap)")
        }
    },
    test("its line is cut where its words are, while they are typed too, not at the middle of what is drawn of it") {
        let board = try Titled(gap: 200) { $0.text = "asks for" }, editor = board.h.editor
        let words = try require(editor.shapeContext.geometry(of: board.arrow)?.label)
        expect(try board.kept.end.y - board.drawn.end.y > 20)
        editor.selection = board.arrow
        expect(editor.beginEditing(board.arrow))
        let picture = renderBitmap(editor, size: CGSize(width: 320, height: 500), scale: 2)
        for y in [words.minY + 2, words.maxY - 2] { expect(pixel(picture, at: CGPoint(x: 100, y: y), scale: 2)[0] > 200, "no line through the words at \(y), \(words)") }
        for y in [words.minY - 12, words.maxY + 12] { expect(pixel(picture, at: CGPoint(x: 100, y: y), scale: 2)[0] < 100, "the line on either side of them at \(y)") }
    },
    test("it is clicked where it is drawn, not under the title") {
        let board = try Titled(gap: 160, zoom: 0.5), tip = try board.drawn.end, kept = try board.kept.end
        expect(kept.y - tip.y > 40, "\(tip) \(kept)")
        expectEqual(board.h.editor.shape(at: CGPoint(x: tip.x, y: tip.y - 1)), board.arrow)
        expectEqual(board.h.editor.shape(at: kept), nil)
    },
    test("a head under the title is clicked to its point, past where the arrow is kept to end") {
        let board = try Titled(gap: 40), tip = try board.drawn.end
        expect(tip.y - (try board.kept.end.y) > 5, "\(tip)")
        expectEqual(board.h.editor.shape(at: tip), board.arrow)
    },
    test("a head is half of a short line, a third with one at each end, up to three strokes: never a nub hardly wider than its line") {
        for (gap, bothEnds, length) in [(24, false, 6.125), (40, false, 10.5), (120, false, 10.5), (40, true, 5.5), (60, true, 10.5)] as [(CGFloat, Bool, CGFloat)] {
            let board = try Titled(gap: gap, title: "") { $0.startArrowhead = bothEnds }
            let head = try require(try board.kept.arrowheads(strokeWidth: Titled.stroke).last)
            expectClose(head.tip.distance(to: head.wing), length, within: 0.01)
        }
    },
])
