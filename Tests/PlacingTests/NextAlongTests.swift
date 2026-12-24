@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Draw
import DrawScript
import Geometry
import TestKit
import Topology

// Where `Surroundings.landing(joinedFrom:of:meeting:)` lands a new shape an arrow from a row will come into (what ⌘L's list makes):
// in a column beside the shape, level with the row, then down the column in the order things are made, up it where that is far or out
// of sight, on one edge with what the shape is joined to there, off every line; in the frame that holds the shape while it has room,
// else past its edge, never across it.

/// A link bound at both ends joins them, as an arrow joins two shapes, and its line is drawn from the middle of one to the other's.
private enum LaneEdge {}
extension LaneEdge: EdgeType { static let id: EdgeTypeID = "lane" }

private struct LanesPlugin: CanvasPlugin {
    var id: PluginID { "lanes" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.edgeType(LaneEdge.self)
        registrar.edges(Link.self) { record, _, sink in
            guard let link = record.props as? Link, let from = link.from, let to = link.to else { return }
            sink.emit(LaneEdge.id, from: from, to: to)
        }
        registrar.drawEdges(kind: { _ in Link.kind }, sides: { _, _ in [:] }, ends: { record, _ in
            guard let link = record.props as? Link, let from = link.from, let to = link.to else { return nil }
            return (from, to)
        }, line: DrawLinePoints(points: { record, shapes in shapes.geometry(of: record.id)?.outline ?? [] }), make: { _, _, _ throws(DrawError) in
            AnyShapeRecord(ShapeRecord(Link()))
        })
    }
}

@MainActor private func box(_ rect: CGRect, _ id: ShapeID = ShapeID(), in container: ShapeID? = nil) -> AnyShapeRecord {
    AnyShapeRecord(ShapeRecord(id: id, Box(rect))).copy(as: id, container: container)
}

@MainActor private func link(_ from: ShapeID, _ to: ShapeID) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: ShapeID(), Link(from: from, to: to))) }

/// The shape the arrow leaves, and the row it leaves from.
private let near = CGRect(x: 0, y: 0, width: 400, height: 200)
private let row = CGRect(x: 0, y: 100, width: 400, height: 24)
/// The new shape, and how far down it the arrow comes in.
private let size = CGSize(width: 200, height: 60)
private let meets: CGFloat = 22
/// Its top where the arrow is level.
private let level = row.midY - meets
@MainActor private let right = near.maxX + PlacingStyle.pillReach
private let upright = LayoutProblem.verticalClearance

/// Where it lands from `row` of `near` (its id first of `records`), over the records.
@MainActor private func landed(_ records: [AnyShapeRecord], view: CGSize? = nil, meeting: CGFloat = meets, keeping: CGFloat = 0, reach: CGFloat? = nil,
                               growing: Bool = false) throws -> Landing? {
    let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), LinksPlugin(), FreezingPlugin(), TopologyPlugin(), DrawPlugin(), LanesPlugin()],
                              file: CanvasFile(root: CanvasDocument(shapes: records)))
    if let view { h.editor.viewportDidResize(to: view) }
    let shape = try require(records.first { $0.box == near }?.id)
    return Surroundings(on: .root, moving: size, in: h.editor)?.landing(joinedFrom: row, of: shape, meeting: meeting, keeping: keeping, reach: reach, growing: growing)
}

@MainActor let nextAlongTests = Suite("The next thing along, landed", [
    test("nothing there: right of the shape, a reach out, the arrow level with the row") {
        expectEqual(try landed([box(near)])?.rect, CGRect(x: right, y: level, width: 200, height: 60))
    },
    test("the second and the third go down the column in the order they're made, each clear of the one over it by what that and the new one keep") {
        let first = CGRect(x: right, y: level, width: 200, height: 60)
        let second = try require(try landed([box(near), box(first)])).rect
        expectEqual(second.origin, CGPoint(x: right, y: first.maxY + upright), "never above it, nearer as that is")
        let third = try require(try landed([box(near), box(first), box(second)])).rect
        expectEqual(third.origin, CGPoint(x: right, y: second.maxY + upright))
        // Between two with room for it, there.
        let far = CGRect(x: right, y: first.maxY + upright * 2 + 60, width: 200, height: 60)
        expectEqual(try landed([box(near), box(first), box(far)])?.rect.minY, first.maxY + upright)
        // With a pixel less, past both.
        expectEqual(try landed([box(near), box(first), box(far.offsetBy(dx: 0, dy: -1))])?.rect.minY, far.maxY - 1 + upright)
    },
    test("up the column where down it is far, or out of sight of the row") {
        let wall = CGRect(x: right, y: level - 40, width: 200, height: 1000)
        expectEqual(try landed([box(near), box(wall)])?.rect.maxY, wall.minY - upright, "above a wall a thousand deep")
        let low = CGRect(x: right, y: level, width: 200, height: 300)
        expectEqual(try landed([box(near), box(low)])?.rect.minY, low.maxY + upright)
        expectEqual(try landed([box(near), box(low)], view: CGSize(width: 1200, height: 400))?.rect.maxY, low.minY - upright, "below would not show with the row in a low window")
    },
    test("on one edge with what the shape is joined to on that side, the nearest of it; one it isn't joined to has no say") {
        let a = ShapeID(), b = ShapeID(), c = ShapeID()
        let joined = CGRect(x: 560, y: level, width: 200, height: 60), other = CGRect(x: 540, y: -400, width: 200, height: 60)
        expectEqual(try landed([box(near, a), box(joined, b), box(other, c), link(a, b)])?.rect.origin, CGPoint(x: 560, y: joined.maxY + upright))
        expectEqual(try landed([box(near, a), box(joined, b), box(other, c)])?.rect.minX, right)
    },
    test("left of it, on one edge by the right, where the right is full for far") {
        let wall = box(CGRect(x: 420, y: -3000, width: 3000, height: 6000))
        expectEqual(try landed([box(near), wall])?.rect, CGRect(x: -PlacingStyle.pillReach - 200, y: level, width: 200, height: 60))
        let a = ShapeID(), b = ShapeID(), caller = CGRect(x: -500, y: level, width: 250, height: 60)
        expectEqual(try landed([box(near, a), wall, box(caller, b), link(b, a)])?.rect.origin, CGPoint(x: caller.maxX - 200, y: caller.maxY + upright))
    },
    test("never where the line to it runs over another shape") {
        // A post between the shape and its column, level with the row: the column is clear there, the way to it isn't.
        let post = CGRect(x: 430, y: 90, width: 30, height: 60)
        let landing = try require(try landed([box(near), box(post)])).rect
        expect(landing.minX < 0, "nothing down this column to stand by, so left of the shape: \(landing)")
        let first = CGRect(x: right, y: level, width: 200, height: 60)
        let over = try require(try landed([box(near), box(post), box(first)])).rect
        expectEqual(over.origin, CGPoint(x: right, y: first.minY - upright - 60), "over the first: the line to a place under it runs over the post")
        expectEqual(try landed([box(near), box(post.insetBy(dx: 0, dy: 15)), box(first)])?.rect.minY, first.maxY + upright, "a shorter post: under it")
    },
    test("in the frame that holds the shape where its column fits there, raised over it; wholly past its edge where it doesn't") {
        let k = ShapeID()
        func corral(_ rect: CGRect) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: k, Corral(rect))) }
        let wide = try require(try landed([corral(CGRect(x: -100, y: -100, width: 1000, height: 600)), box(near, in: k)]))
        expectEqual(wide.rect.origin, CGPoint(x: right, y: level))
        expectEqual(wide.above, [k])
        let narrow = CGRect(x: -100, y: -100, width: 700, height: 600)
        let past = try require(try landed([corral(narrow), box(near, in: k)]))
        expectEqual(past.rect.origin, CGPoint(x: narrow.maxX + 2 * LayoutProblem.horizontalClearance, y: level))
        expectEqual(past.above, [])
        // Short as well as wide enough: never out of its bottom edge.
        let first = CGRect(x: right, y: level, width: 200, height: 60), low = CGRect(x: -100, y: -300, width: 1000, height: 580)
        let up = try require(try landed([corral(low), box(near, in: k), box(first, in: k)]))
        expect(low.contains(up.rect) || !low.intersects(up.rect), "\(up.rect)")
    },
    test("in a frame with room, however the row stands to its edges: as far in as the shape is, pushed off level by no more than that takes") {
        let k = ShapeID()
        func corral(_ rect: CGRect) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: k, Corral(rect))) }
        // A frame made round the shape, 32 out, then widened: one whose top is the shape's own is level in it.
        let made = corral(CGRect(x: -32, y: -32, width: 1200, height: 500))
        expectEqual(try landed([made, box(near, in: k)], meeting: row.midY)?.rect.origin, CGPoint(x: right, y: 0))
        // A row so far down the new shape that it would stand higher than that is as high as it may be.
        expectEqual(try landed([made, box(near, in: k)], meeting: row.midY + 30)?.rect.origin, CGPoint(x: right, y: 0))
        // A shape against the edge is no reason to be: 16 in.
        expectEqual(try landed([corral(CGRect(x: -100, y: 0, width: 1200, height: 500)), box(near, in: k)], meeting: row.midY)?.rect.minY, 16)
        // One 400 in is no reason to be that far: 40.
        expectEqual(try landed([corral(CGRect(x: -400, y: -400, width: 1500, height: 1500)), box(near, in: k)], meeting: 1000)?.rect.minY, -360)
    },
    test("what a row goes on to stays in its frame while the column right of it has a place there, however far down; then past its edge before back on the left") {
        let k = ShapeID(), frame = CGRect(x: -40, y: -40, width: 940, height: 900)
        var there = [AnyShapeRecord(ShapeRecord(id: k, Corral(frame))), box(near, in: k)]
        for count in 1...5 {
            let rect = try require(try landed(there, view: CGSize(width: 1600, height: 1000))).rect
            expect(frame.contains(rect), "\(count): \(rect)")
            there.append(box(rect, in: k))
        }
        // Room on its left alone: on past the edge, as the request reads, and back only where that is full.
        let left = AnyShapeRecord(ShapeRecord(id: k, Corral(CGRect(x: -500, y: -40, width: 940, height: 300))))
        expectEqual(try landed([left, box(near, in: k)])?.rect.origin, CGPoint(x: 440 + 2 * LayoutProblem.horizontalClearance, y: level))
        let wall = box(CGRect(x: 460, y: -3000, width: 3000, height: 6000))
        expectEqual(try landed([left, box(near, in: k), wall])?.rect.maxX, -PlacingStyle.pillReach)
        // A frame that takes nothing: out of it at once, whatever room it has.
        var locked = AnyShapeRecord(ShapeRecord(id: k, Corral(frame)))
        locked[Frozen.self] = true
        expectEqual(try landed([locked, box(near, in: k)])?.rect.origin, CGPoint(x: frame.maxX + 2 * LayoutProblem.horizontalClearance, y: level))
    },
    test("in what grows for it: never past the edge, level on the right, or down that column where growing right would come over something; with a reach of its own") {
        let k = ShapeID(), outer = ShapeID()
        func corral(_ rect: CGRect, _ id: ShapeID, in container: ShapeID? = nil) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, Corral(rect))).copy(as: id, container: container) }
        let tight = corral(CGRect(x: -40, y: -40, width: 480, height: 280), k), a = box(near, in: k)
        let grown = try require(try landed([tight, a], growing: true))
        expectEqual(grown.rect.origin, CGPoint(x: right, y: level))
        expectEqual(grown.above, [k], "in it, once it has grown")
        expectEqual(try landed([tight, a], reach: 170, growing: true)?.rect.minX, near.maxX + 170)
        // The column is taken in it: down it, out of the bottom it has now.
        let first = CGRect(x: right, y: level, width: 200, height: 60), row = corral(CGRect(x: -40, y: -40, width: 800, height: 280), k)
        expectEqual(try landed([row, a, box(first, in: k)], growing: true)?.rect.origin, CGPoint(x: right, y: first.maxY + upright))
        // One in another that's open grows with it; in one that takes nothing, neither does, and it goes past the edge as ever.
        let around = corral(CGRect(x: -80, y: -80, width: 560, height: 360), outer)
        expectEqual(try landed([around, corral(CGRect(x: -40, y: -40, width: 480, height: 280), k, in: outer), a], growing: true)?.rect.origin, CGPoint(x: right, y: level))
        var locked = around
        locked[Frozen.self] = true
        expect(try require(try landed([locked, corral(CGRect(x: -40, y: -40, width: 480, height: 280), k, in: outer), a], growing: true)).rect.minX >= 480)
    },
    test("nowhere, for the caller to say, where what's beside it fills the view: never at its far end, out of sight") {
        let k = ShapeID(), next = ShapeID()
        func lane(_ id: ShapeID, _ x: CGFloat) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, Corral(CGRect(x: x, y: -1000, width: 500, height: 2000)))) }
        let lanes = [lane(k, -50), lane(next, 530), lane(ShapeID(), -630), box(near, in: k)]
        expect(try landed(lanes, view: CGSize(width: 1400, height: 900)) == nil)
        expect(try landed(lanes) != nil, "with no view to be out of, at the end of the lane")
    },
    test("never on a connection's line, whose end it would seem to be: under it, or under what it goes to where that is near") {
        let a = ShapeID(), b = ShapeID()
        // The row goes on already to a shape 500 to the right, level with it: the new one isn't put on the way there.
        let far = CGRect(x: 900, y: level, width: 200, height: 60)
        let rect = try require(try landed([box(near, a), box(far, b), link(a, b)])).rect
        expectEqual(rect.minX, right)
        // The line, from the middle of one to the middle of the other, is some way over it: 27 of a title's pill and more.
        let line = 100 + 20 * (rect.maxX - 200) / 800
        expect(rect.minY > line + 30 && rect.minY < line + 50, "\(rect) under \(line)")
        // To one 400 to the right, which the new one stands in a column with.
        let nearer = CGRect(x: 800, y: level, width: 200, height: 60)
        expectEqual(try landed([box(near, a), box(nearer, b), link(a, b)])?.rect.origin, CGPoint(x: 800, y: nearer.maxY + upright))
        // A line between two others through the column, steep: past its end.
        let c = ShapeID(), d = ShapeID()
        let through = [box(CGRect(x: right + 60, y: -700, width: 60, height: 60), c), box(CGRect(x: right + 60, y: 900, width: 60, height: 60), d), link(c, d)]
        let past = try require(try landed([box(near)] + through)).rect
        expect(past.maxX < 0, "a column with a line down it has no place by the row: \(past)")
    },
    test("a kind that keeps room under it keeps it from what is below; with no size to land, nowhere") {
        let below = CGRect(x: right, y: level + 60 + upright, width: 200, height: 60)
        expectEqual(try landed([box(near), box(below)])?.rect.minY, level, "draw's clearance")
        expectEqual(try landed([box(near), box(below)], keeping: upright + 1)?.rect.minY, below.maxY + upright, "a point short of the room it keeps")
        let a = ShapeID(), h = try EditorHarness(plugins: [FixturesPlugin()], file: CanvasFile(root: CanvasDocument(shapes: [box(near, a)])))
        expect(Surroundings(on: .root, moving: .zero, in: h.editor)?.landing(joinedFrom: row, of: a, meeting: 0) == nil)
        expect(Surroundings(on: .root, moving: size, in: h.editor)?.landing(joinedFrom: .null, of: a, meeting: 0) == nil)
        expect(Surroundings(on: .root, moving: size, in: h.editor)?.landing(joinedFrom: row, of: ShapeID(), meeting: 0) == nil)
    },
])
