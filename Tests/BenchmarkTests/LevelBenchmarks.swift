import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Engineering
import Foundation
import Frames
import Geometry
import LanguageModels
import Locking
import Selection
import ShippedTesting
import TestKit

// Arrows drawn for the distance they are seen from (`ArrowLevels`): thirty databases of ten tables, a frame each, with 1,500 keys
// between their columns, two in three from one database to another, all behind the cards, as canvas-digest draws them. Seen from afar
// the databases are closed and the keys are lines; close up a crowd of them leads out of the view. What a frame costs panned, pinched,
// with the pointer on a line and with one table dragged, and what a commit does, which redoes only the lines it has to do with.

extension Budget {
    /// Zoomed out, a frame of a board of 1,500 arrows: panned, with the pointer on a line, and with a table of it dragged, the drag event's
    /// commit included. 9 to 12 ms (release, 2026-12-24, load average 16 to 21).
    static let levelFrame = frame
    /// The same board at 100%, some 360 of its arrows in view, counted each frame and fading: two frames, for 19 to 26 ms that day.
    static let crowdFrame = frame * 2
    /// What a chip on each of those arrows adds to it, a layer no bigger than the chip for each that fades.
    static let crowdChips = 16.0
    /// What a zoom that closes or opens frames adds to its frame, every arrow asked which line it is of and the lines laid: 2 to 3.5 ms that day.
    static let levelRegroup = 6.0
    /// What a commit leaves to be worked out of the lines, all of it seen from afar: an empty frame added beside them, and a table with
    /// ten keys made wider.
    static let levelCommit = 1.0
}

/// Thirty frames of ten tables in a grid, and `keys` arrows from a column of one table to a column of another.
@MainActor private func databases(keys: Int) -> (document: CanvasDocument, frames: [ShapeID], tables: [ShapeID], arrows: [ShapeID]) {
    var shapes: [AnyShapeRecord] = [], frames: [ShapeID] = [], tables: [ShapeRecord<DatabaseTable>] = []
    let height = KitStyle.height(rows: 12)
    for index in 0..<30 {
        let origin = CGPoint(x: CGFloat(index % 6) * 2000, y: CGFloat(index / 6) * 1200)
        let frame = ShapeRecord(Frame(frame: CGRect(x: origin.x, y: origin.y, width: 1700, height: 960)))
        frames.append(frame.id)
        shapes.append(AnyShapeRecord(frame))
        for at in 0..<10 {
            let columns = (0..<12).map { Column(name: "column_\($0)", type: "text", primaryKey: $0 == 0) }
            let table = ShapeRecord(DatabaseTable(frame: CGRect(x: origin.x + 60 + CGFloat(at % 5) * 330, y: origin.y + 60 + CGFloat(at / 5) * 450, width: 240, height: height),
                                                  columns: columns))
            tables.append(table)
            shapes.append(AnyShapeRecord(table))
        }
    }
    func end(_ table: ShapeRecord<DatabaseTable>, _ column: Int, isStart: Bool) -> ArrowTerminal {
        .bound(ArrowBinding(shapeID: table.id, normalizedAnchor: CGPoint(x: isStart ? 1 : 0, y: 0.5), isPrecise: true, isExact: true, part: table.props.columns[column].id))
    }
    var arrows: [ShapeID] = []
    for key in 0..<keys {
        let from = key * 7 % tables.count, home = from / 10 * 10
        // One in three stays in its database.
        let to = key % 3 == 0 ? home + (from + 1 + key % 8) % 10 : (from + 10 + key * 13 % 280) % tables.count
        let arrow = ShapeRecord(Arrow(start: end(tables[from], key % 12, isStart: true), end: end(tables[to], key / 12 % 12, isStart: false), behind: true))
        arrows.append(arrow.id)
        shapes.append(AnyShapeRecord(arrow))
    }
    return (CanvasDocument(shapes: shapes), frames, tables.map(\.id), arrows)
}

@MainActor let levelBenchmarks = Suite("Level benchmarks", [
    test("levelFrame, crowdFrame, levelRegroup, levelCommit: 1,500 arrows seen from afar as lines and close up as a crowd, panned, zoomed, a table dragged, and edited") {
        let viewport = CGSize(width: 1200, height: 800)
        let context = try bitmapContext(viewport)
        let board = databases(keys: 1500), registry = try ShippedPlugins.registry(model: ScriptedLanguageModel())
        let h = EditorHarness { CanvasEditor(registry: registry, document: board.document, scheduler: $0) }
        let editor = h.editor
        editor.transact { for (index, frame) in board.frames.enumerated() { $0.setContainer(Array(board.tables[index * 10..<index * 10 + 10]), to: frame) } }
        editor.viewportDidResize(to: viewport)
        let bounds = editor.shapeBounds
        @MainActor func drawn() { draw(editor, into: context, size: viewport) }
        @MainActor func panned(_ runs: Int = 21) -> Double {
            median(runs: runs, onThread: true) {
                editor.camera.origin.x += 1
                drawn()
            }
        }
        /// The arrows drawn as themselves, and the lines.
        @MainActor func shown() -> (arrows: Int, lines: Int) {
            let view = editor.camera.toWorld(CGRect(origin: .zero, size: viewport))
            return (editor.paintOrder(in: view).count { $0.kind == Arrow.kind }, editor.mergedShapes(in: view).count)
        }

        // From afar.
        editor.camera = camera(centering: bounds, at: 0.2, in: viewport)
        let first = threadCPUTime { drawn() }.milliseconds, far = panned(), farShown = shown()
        expect(farShown.lines > 100 && farShown.arrows == 0, "closed: \(farShown)")
        // The pointer on a line.
        let line = try require(editor.mergedShapes(in: editor.camera.toWorld(CGRect(origin: .zero, size: viewport))).last)
        let onLine = try require([0.3, 0.4, 0.5, 0.6].lazy.map { line.path.point(at: $0) }.first { editor.mergedShapes(at: $0)?.shapes == line.shapes && editor.shape(at: $0) == nil })
        var step = 0
        let hovered = median(runs: 21, onThread: true) {
            step += 1
            h.move(to: h.view(onLine + CGPoint(x: CGFloat(step % 3), y: 0)))
            drawn()
        }
        expectEqual(editor.hoveredShapes.count, line.shapes.count, "every arrow of it")
        // One table dragged, its arrows drawn as themselves.
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        @MainActor func away(_ table: ShapeID) -> CGFloat { editor.document[table]?.box?.center.distance(to: middle) ?? .infinity }
        let table = try require(board.tables.min { away($0) < away($1) }), at = try require(editor.document[table]?.box).center
        h.move(to: h.view(at))
        h.press(at: h.view(at))
        for _ in 0..<4 { step += 1; h.drag(to: h.view(at) + CGPoint(x: CGFloat(step), y: 0)) }
        let input = median(runs: 21, onThread: true) {
            step += 1
            h.drag(to: h.view(at) + CGPoint(x: CGFloat(step), y: CGFloat(step % 5)))
        }
        let dragged = median(runs: 21, onThread: true) {
            step += 1
            h.drag(to: h.view(at) + CGPoint(x: CGFloat(step), y: CGFloat(step % 5)))
            drawn()
        }
        expect((editor.document[table]?.box?.midX ?? 0) > at.x, "it moved")
        editor.cancel()
        h.release()
        // Zoomed across where frames open and close: what working the lines out again adds.
        var regroup = 0.0
        for (one, other) in [(0.34, 0.32), (0.3, 0.2)] as [(CGFloat, CGFloat)] {
            editor.camera = camera(centering: bounds, at: one, in: viewport)
            drawn()
            let zoomed = median(runs: 11, onThread: true) {
                editor.camera = camera(centering: bounds, at: editor.camera.zoom == one ? other : one, in: viewport)
                _ = shown()
            }
            regroup = max(regroup, zoomed)
        }
        // From further still, all of it in view: the lines asked for after a commit, which itself is others' to hold. The pointer is off the
        // canvas, where what is under it would be asked for in the commit.
        editor.camera = camera(centering: bounds, at: 0.05, in: viewport)
        editor.pointerExited()
        drawn()
        @MainActor func after(_ commit: (Int) -> Void) -> Double {
            let times = (1...21).map { run in
                commit(run)
                return threadCPUTime { _ = editor.isLeftOut(board.arrows[0]) }.milliseconds
            }
            return times.sorted()[10]
        }
        let added = after { run in
            let beside = ShapeRecord(Frame(frame: CGRect(x: bounds.minX + CGFloat(run) * 20, y: bounds.maxY + 40, width: 10, height: 10)))
            editor.transact { $0.insert(beside) }
        }
        let widened = after { run in
            editor.transact { $0.update(table, as: DatabaseTable.self) { $0.props.frame.size.width = 240 + CGFloat(run % 2) * 20 } }
        }

        // Close up, on the middle of the board.
        editor.camera = camera(centering: bounds, at: 1, in: viewport)
        drawn()
        let near = panned(), nearShown = shown()
        expectEqual(nearShown.lines, 0)
        // At 36% every arrow in view is itself, fading.
        editor.camera = camera(centering: bounds, at: 0.36, in: viewport)
        drawn()
        let open = panned(11), openShown = shown()
        // At 100% again, with a chip on each arrow, as faint as it is there.
        editor.transact { for arrow in board.arrows { $0.update(arrow) { $0[LockedProperty.self] = true } } }
        editor.camera = camera(centering: bounds, at: 1, in: viewport)
        drawn()
        let chips = panned() - near

        report(String(format: "1,500 arrows behind 300 tables in 30 frames, at 20%%: the first frame %.1f ms, then %.1f (%d lines), on a line %.1f, one table dragged %.1f (the event %.2f) (budget %.0f); zoomed %.2f (budget %.0f)",
                      first, far, farShown.lines, hovered, dragged, input, Budget.levelFrame, regroup, Budget.levelRegroup))
        report(String(format: "1,500 arrows, at 5%%: after an empty frame is added %.3f ms, after a table with keys is made wider %.3f (budget %.0f)", added, widened, Budget.levelCommit))
        report(String(format: "1,500 arrows, at 100%%: a frame %.1f ms (%d arrows drawn; budget %.0f), %.1f more with a chip on each (budget %.0f); at 36%% %.1f (%d)",
                      near, nearShown.arrows, Budget.crowdFrame, chips, Budget.crowdChips, open, openShown.arrows))
        if holdsToBudgets {
            expect(far < Budget.levelFrame, "a frame of 1,500 arrows from afar took \(far) ms")
            expect(hovered < Budget.levelFrame, "with the pointer on a line it took \(hovered) ms")
            expect(dragged < Budget.levelFrame, "with one table dragged it took \(dragged) ms")
            expect(regroup < Budget.levelRegroup, "a zoom that closes frames took \(regroup) ms")
            expect(added < Budget.levelCommit, "the lines after an empty frame was added beside them took \(added) ms")
            expect(widened < Budget.levelCommit, "the lines after a table with keys was made wider took \(widened) ms")
            expect(near < Budget.crowdFrame, "a frame of 1,500 arrows close up took \(near) ms")
            expect(chips < Budget.crowdChips, "a chip on each arrow in view added \(chips) ms to it")
        }
    },
])

private extension CGPath {
    /// The point `share` of the way between a line's ends, on it, for a path of one curve or straight pieces: a benchmark's, near enough.
    func point(at share: CGFloat) -> CGPoint {
        var points: [CGPoint] = []
        applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: points.append(element.pointee.points[0])
            case .addCurveToPoint:
                let from = points[points.count - 1], (one, two, to) = (element.pointee.points[0], element.pointee.points[1], element.pointee.points[2])
                for step in 1...24 {
                    let t = CGFloat(step) / 24, u = 1 - t
                    points.append(CGPoint(x: u * u * u * from.x + 3 * u * u * t * one.x + 3 * u * t * t * two.x + t * t * t * to.x,
                                          y: u * u * u * from.y + 3 * u * u * t * one.y + 3 * u * t * t * two.y + t * t * t * to.y))
                }
            default: break
            }
        }
        return points[min(points.count - 1, Int(share * CGFloat(points.count)))]
    }
}
