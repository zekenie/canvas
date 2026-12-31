@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Draw
import DrawScript
import Foundation
import Geometry
import TestKit
import Topology

// Where `Surroundings.nearest(to:put:)` lands a shape made from the words of another while the keyboard stays in them (a note a
// mention makes): beside it, else the nearest clear spot in any direction, in view where there's one, in the rows and columns the
// board has, in what holds it while that has room, and off every connection's line. The notes are 260 × 200, as a new one is, and
// the view is at the origin at 100%.

/// Links as connections, each drawn from the middle of one shape to the middle of the other.
private struct LinesPlugin: CanvasPlugin {
    var id: PluginID { "lines" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.drawEdges(kind: { _ in Link.kind }, sides: { _, _ in [:] }, ends: { record, _ in
            guard let link = record.props as? Link, let from = link.from, let to = link.to else { return nil }
            return (from, to)
        }, line: DrawLinePoints(points: { record, shapes in shapes.geometry(of: record.id)?.outline ?? [] }), make: { _, _, _ throws(DrawError) in
            AnyShapeRecord(ShapeRecord(Link()))
        })
    }
}

private let note = CGSize(width: 260, height: 200)
private func at(_ x: CGFloat, _ y: CGFloat, _ size: CGSize = note) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }

@MainActor private func box(_ rect: CGRect, _ id: ShapeID = ShapeID(), in container: ShapeID? = nil) -> AnyShapeRecord {
    AnyShapeRecord(ShapeRecord(id: id, Box(rect))).copy(as: id, container: container)
}

@MainActor private func corral(_ id: ShapeID, _ rect: CGRect) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, Corral(rect))) }

@MainActor private func link(_ from: ShapeID, _ to: ShapeID) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: ShapeID(), Link(from: from, to: to))) }

@MainActor private func harness(_ records: [AnyShapeRecord], view: CGSize?) throws -> EditorHarness {
    let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), TraysPlugin(), LinksPlugin(), PilesPlugin(), FreezingPlugin(), TopologyPlugin(), DrawPlugin(), LinesPlugin()],
                              file: CanvasFile(root: CanvasDocument(shapes: records)))
    if let view { h.editor.viewportDidResize(to: view) }
    return h
}

/// Where a note lands from the shape at `target`, over the records.
@MainActor private func landed(_ records: [AnyShapeRecord], from target: CGRect, view: CGSize? = CGSize(width: 1300, height: 800)) throws -> Landing? {
    let h = try harness(records, view: view)
    let shape = try require(records.first { $0.box == target }?.id)
    return Surroundings(on: .root, moving: note, in: h.editor)?.nearest(to: shape, put: .inView(of: h.editor))
}

/// Where `count` notes made one after another from the shape at `target` land, each there for the next.
@MainActor private func run(_ count: Int, _ records: [AnyShapeRecord], from target: CGRect, view: CGSize? = CGSize(width: 1300, height: 800), in container: ShapeID? = nil) throws -> [CGRect] {
    var records = records, made: [CGRect] = []
    for _ in 0..<count {
        let rect = try require(try landed(records, from: target, view: view)).rect
        made.append(rect)
        records.append(box(rect, in: container))
    }
    return made
}

private func origins(_ points: (CGFloat, CGFloat)...) -> [CGPoint] { points.map { CGPoint(x: $0.0, y: $0.1) } }

/// Numbers in an order of their own, the same at every run.
private struct Shuffled: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 31)
    }
}

@MainActor let nearestTests = Suite("The nearest spot", [
    test("in a container that keeps a strip clear along its foot, never over the strip") {
        let k = ShapeID(), edge = at(0, 0, CGSize(width: 340, height: 560)), held = box(at(40, 40), in: k)
        expectEqual(try landed([corral(k, edge), held], from: at(40, 40))?.rect, at(40, 320), "below it, with no strip")
        let tray = AnyShapeRecord(ShapeRecord(id: k, Tray(edge)))                       // its strip from 520 to 560
        let spot = try require(try landed([tray, held], from: at(40, 40))?.rect)
        expect(!spot.intersects(edge), "past its edge, with no room above the strip: \(spot)")
    },
    test("on a board with nothing else: right of it, below, left, then the corners, in the rows and columns those start; then, the view full, over it") {
        let middle = at(520, 280), view = CGRect(x: 0, y: 0, width: 1300, height: 800)
        let made = try run(8, [box(middle)], from: middle)
        expectEqual(made.map(\.origin), origins((860, 280), (520, 560), (180, 280), (860, 560), (180, 560), (520, 0), (860, 0), (180, 0)))
        expectEqual(made.map { view.insetBy(dx: 1, dy: 1).contains($0) }, [true, true, true, true, true, false, false, false])
        expectEqual(try run(3, [box(middle)], from: middle, view: nil).map(\.origin), origins((860, 280), (520, 560), (180, 280)), "and with no view")
    },
    test("in view before beside it: below where the view ends on its right (a panel open), and round the corner before out of view on its left") {
        let left = at(320, 280)
        expectEqual(try run(3, [box(left)], from: left, view: CGSize(width: 900, height: 800)).map(\.origin), origins((320, 560), (620, 560), (20, 560)))
    },
    test("with things on every side: the free corner nearest, and the next one, where `near`, which goes straight out, is out of view") {
        let typed = at(410, 290), view = CGSize(width: 1290, height: 800)
        let there = [box(typed), box(at(760, 60)), box(at(760, 330, CGSize(width: 260, height: 130))), box(at(60, 250)), box(at(410, 20)),
                     box(at(380, 560, CGSize(width: 260, height: 190)))]
        expectEqual(try run(2, there, from: typed, view: view).map(\.origin), origins((760, 560), (60, 560)))
        let h = try harness(there, view: view), shape = try require(there.first?.id)
        let surroundings = try require(Surroundings(on: .root, moving: note, in: h.editor)), put = PutBeside.inView(of: h.editor)
        expectEqual(surroundings.near(shape, put: put).map { surroundings.shows($0.rect, put: put) }, false)
    },
    test("in what holds it while there's room there, then wholly past its edge; past it at once for a frame that's full or takes nothing") {
        let middle = at(520, 280), k = ShapeID(), wide = CGRect(x: 480, y: 240, width: 700, height: 500)
        let held = try run(2, [corral(k, wide), box(middle, in: k)], from: middle, in: k)
        expectEqual(held.map(\.origin), origins((860, 280), (180, 280)))
        expectEqual(held.map(wide.contains), [true, false])
        expectEqual(try landed([corral(k, wide), box(middle, in: k)], from: middle)?.above, [k])
        // Grown past its frame's edge as it's typed in, it's still in it, and so is the new one.
        let low = CGRect(x: 480, y: 100, width: 700, height: 360)
        let grown = try require(try landed([corral(k, low), box(middle, in: k)], from: middle))
        expect(!low.contains(middle) && low.contains(grown.rect) && grown.above == [k], "\(grown)")
        let tight = CGRect(x: 480, y: 240, width: 340, height: 280)
        let past = try require(try landed([corral(k, tight), box(middle, in: k)], from: middle))
        expectEqual(past.rect.origin, CGPoint(x: 860, y: 280))
        expect(past.above.isEmpty && !past.rect.intersects(tight))
        var locked = corral(k, wide)
        locked[Frozen.self] = true
        let out = try require(try landed([locked, box(middle, in: k)], from: middle))
        expect(out.above.isEmpty && !out.rect.intersects(wide), "\(out.rect)")
    },
    test("never on a connection's line, and from a connection, whose words are typed, under the middle of it") {
        let middle = at(520, 280), far = at(1200, 280), a = ShapeID(), b = ShapeID(), view = CGSize(width: 1600, height: 800)
        expectEqual(try landed([box(middle, a), box(far, b)], from: middle, view: view)?.rect.origin, CGPoint(x: 860, y: 280), "between the two")
        expectEqual(try landed([box(middle, a), box(far, b), link(a, b)], from: middle, view: view)?.rect.origin, CGPoint(x: 520, y: 560), "not on the way from one to the other")
        let line = link(a, b), h = try harness([box(at(100, 300), a), box(at(900, 300), b), line], view: CGSize(width: 1300, height: 800))
        let surroundings = try require(Surroundings(on: .root, moving: note, in: h.editor)), drawn = try require(surroundings.box(of: line.id))
        let spot = try require(surroundings.nearest(to: line.id, put: .inView(of: h.editor))).rect
        expectEqual(spot.midX, drawn.midX)
        expectEqual(spot.minY, drawn.maxY + 80)
    },
    test("on boards at random it lies clear of everything, in view whenever any spot in it is, and about as near as any: every spot of a grid tried beside it") {
        var numbers = Shuffled(state: 7)
        for board in 0..<30 {
            let target = at(CGFloat.random(in: 60...980, using: &numbers).rounded(), CGFloat.random(in: 60...560, using: &numbers).rounded())
            var there = [target]
            for _ in 0..<60 where there.count < 3 + board % 9 {
                let size = CGSize(width: CGFloat.random(in: 80...340, using: &numbers).rounded(), height: CGFloat.random(in: 60...260, using: &numbers).rounded())
                let next = at(CGFloat.random(in: -200...1300, using: &numbers).rounded(), CGFloat.random(in: -200...800, using: &numbers).rounded(), size)
                if !there.contains(where: { $0.insetBy(dx: -20, dy: -20).intersects(next) }) { there.append(next) }
            }
            let records = there.map { box($0) }, h = try harness(records, view: CGSize(width: 1300, height: 800))
            let surroundings = try require(Surroundings(on: .root, moving: note, in: h.editor)), put = PutBeside.inView(of: h.editor)
            let spot = try require(surroundings.nearest(to: records[0].id, put: put)).rect
            func isClear(_ rect: CGRect) -> Bool {
                let kept = rect.insetBy(dx: 1e-3, dy: 1e-3)
                return !target.insetBy(dx: -80, dy: -80).intersects(kept) && !there.dropFirst().contains { $0.insetBy(dx: -40, dy: -64).intersects(kept) }
            }
            func gap(_ rect: CGRect) -> CGFloat {
                hypot(max(rect.minX - target.maxX, target.minX - rect.maxX, 0), max(rect.minY - target.maxY, target.minY - rect.maxY, 0))
            }
            expect(isClear(spot), "board \(board): \(spot)")
            var nearest: CGFloat?
            for x in stride(from: CGFloat(0), through: 1040, by: 20) {
                for y in stride(from: CGFloat(0), through: 600, by: 20) where isClear(at(x, y)) && surroundings.shows(at(x, y), put: put) {
                    nearest = min(nearest ?? .infinity, gap(at(x, y)))
                }
            }
            guard let nearest else { continue }
            expect(surroundings.shows(spot, put: put), "board \(board): \(spot) is out of view, with room in it")
            // What lining up, and lying level with it, may weigh against a spot nearer.
            expect(gap(spot) <= nearest + 2 * 40 + 120, "board \(board): \(gap(spot)) away, where \(nearest) is free")
        }
    },
    test("nowhere for what has nothing drawn, or no size") {
        let middle = at(520, 280), h = try harness([box(middle)], view: nil), shape = try require(h.editor.document.shapes.first?.id)
        expect(Surroundings(on: .root, moving: note, in: h.editor)?.nearest(to: ShapeID(), put: .inView(of: h.editor)) == nil)
        expect(Surroundings(on: .root, moving: .zero, in: h.editor)?.nearest(to: shape, put: .inView(of: h.editor)) == nil)
    },
])
