import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import TestKit

// The translation taker (`registrar.translationTaker`): what Moving claims, here a fixture whose discs take what is dragged onto
// them, and put it away by deleting it. The core has no Selection here, so the drag plugin's tool starts the drags.

/// What the fixture taker heard, and how it answers.
@MainActor
final class TakerLog {
    var begun: [TranslationStart] = []
    var asked: [Pointer] = []
    var put: [ShapeID] = []
    /// Where the shapes were when they were asked to be put away.
    var origins: [CGPoint?] = []
    var takes = true
    /// What the canvas said was lit as each commit came.
    var litAtCommits: [ShapeID?] = []
}

@MainActor
final class DiscTaker: TranslationTaker {
    let log: TakerLog, ids: [ShapeID]
    init(log: TakerLog, ids: [ShapeID]) { (self.log, self.ids) = (log, ids) }

    func target(for pointer: Pointer, in editor: CanvasEditor) -> ShapeID? {
        log.asked.append(pointer)
        guard !pointer.modifiers.contains(.command) else { return nil }
        return editor.shape(at: pointer.world) { $0.kind == Disc.kind && !ids.contains($0.id) }
    }

    func put(into target: ShapeID, in editor: CanvasEditor) -> Bool {
        log.put.append(target)
        log.origins = ids.map { editor.document[$0]?.box?.origin }
        guard log.takes else { return false }
        editor.transact("Put Away") { $0.delete(Set(ids)) }
        return true
    }
}

/// Hears what is lit as each commit comes.
@MainActor
final class LitWatcher {
    let log: TakerLog
    init(log: TakerLog) { self.log = log }
}
extension LitWatcher: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) { log.litAtCommits.append(editor.dropTargetID) }
}

@MainActor func takerPlugin(_ log: TakerLog) -> Contributor {
    Contributor(id: "taker") { r in
        r.service { _ in LitWatcher(log: log) }
        r.translationTaker { _, start in
            log.begun.append(start)
            return DiscTaker(log: log, ids: start.ids)
        }
    }
}

/// A box at (0, 0), 20 across, a disc at (100, 0), 60 across, and a corral from (200, 0), 200 across.
@MainActor
struct TakerDesk {
    let log = TakerLog(), adjuster = AdjusterLog(), picks = Picks()
    let h: EditorHarness
    let box: ShapeID, disc: ShapeID, corral: ShapeID
    var origin: CGPoint? { h.editor.document[box]?.box?.origin }

    init() throws {
        h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), gridPlugin(adjuster), takerPlugin(log), dragPlugin(picks)])
        disc = h.add(Disc(CGRect(x: 100, y: 0, width: 60, height: 60)))
        corral = h.add(Corral(CGRect(x: 200, y: 0, width: 200, height: 200)))
        box = h.add(Box(CGRect(x: 0, y: 0, width: 20, height: 20)))
        h.editor.undoHistory.seal()
        log.litAtCommits = []
    }
}

@MainActor let translationTakerTests = Suite("Translation taker", [
    test("over a shape that takes what's dragged it's lit, the shapes follow the pointer, and no guide and no hint shows") {
        let desk = try TakerDesk(), h = desk.h
        h.press(at: CGPoint(x: 5, y: 5))
        h.drag(to: CGPoint(x: 228, y: 33))
        expectEqual(h.editor.dropTargetID, nil)
        expectEqual(h.editor.hintedShapeID, desk.corral)
        expectEqual(desk.origin, CGPoint(x: 220, y: 28), "the adjuster's grid")
        let asked = desk.adjuster.asked.count
        h.drag(to: CGPoint(x: 133, y: 33))
        expectEqual(h.editor.dropTargetID, desk.disc)
        expectEqual(h.editor.hintedShapeID, nil)
        expectEqual(desk.origin, CGPoint(x: 128, y: 28), "the pointer's")
        expectEqual(desk.adjuster.asked.count, asked, "the adjuster isn't asked")
        let draws = desk.adjuster.draws
        _ = renderBitmap(h.editor, size: CGSize(width: 400, height: 300))
        expectEqual(desk.adjuster.draws, draws, "and draws nothing")
        h.drag(to: CGPoint(x: 228, y: 33))
        expectEqual(h.editor.dropTargetID, nil)
        expectEqual(h.editor.hintedShapeID, desk.corral)
        _ = renderBitmap(h.editor, size: CGSize(width: 400, height: 300))
        expectEqual(desk.adjuster.draws, draws + 1)
        h.release()
        expectEqual(desk.log.put, [])
    },
    test("let go over it: they go back where they were, then it takes them, in one step that undoes to the board before the drag") {
        let desk = try TakerDesk(), h = desk.h
        let before = h.editor.document
        h.press(at: CGPoint(x: 5, y: 5))
        h.drag(to: CGPoint(x: 60, y: 60))
        h.drag(to: CGPoint(x: 130, y: 30))
        h.release()
        expectEqual(desk.log.put, [desk.disc])
        expectEqual(desk.log.origins, [CGPoint(x: 0, y: 0)])
        expectEqual(h.editor.document[desk.box], nil)
        expectEqual(h.editor.dropTargetID, nil)
        expectEqual(h.editor.undoHistory.undoName, "Move")
        // Lit while its own commits are heard, so what follows a drag knows it isn't laying them down.
        expectEqual(desk.log.litAtCommits, [nil, desk.disc, desk.disc, desk.disc])
        h.editor.undo()
        expectEqual(h.editor.document, before)
        h.editor.redo()
        expectEqual(h.editor.document[desk.box], nil)
    },
    test("if it can't after all, they stay back where they were, gliding there, and the press leaves no step") {
        let desk = try TakerDesk(), h = desk.h
        desk.log.takes = false
        let before = h.editor.document, undo = h.editor.undoHistory.undoName
        h.press(at: CGPoint(x: 5, y: 5))
        h.drag(to: CGPoint(x: 130, y: 30))
        let session = try require(h.editor.session as? TranslatingSession)
        h.release()
        expect(session.endWasRefused)
        expectEqual(h.editor.document, before)
        expectEqual(h.editor.drawingOffset(of: desk.box), CGPoint(x: 125, y: 25))
        expectEqual(h.editor.undoHistory.undoName, undo)
        expectEqual(h.editor.dropTargetID, nil)
    },
    test("Escape over it puts them back, and nothing takes them") {
        let desk = try TakerDesk(), h = desk.h
        let before = h.editor.document, undo = h.editor.undoHistory.undoName
        h.press(at: CGPoint(x: 5, y: 5))
        h.drag(to: CGPoint(x: 130, y: 30))
        h.escape()
        expectEqual(h.editor.dropTargetID, nil)
        h.release()
        expectEqual(desk.log.put, [])
        expectEqual(h.editor.document, before)
        expectEqual(h.editor.undoHistory.undoName, undo)
    },
    test("a session that goes any other way takes the light with it, and so does the shape going") {
        let desk = try TakerDesk(), h = desk.h
        h.press(at: CGPoint(x: 5, y: 5))
        h.drag(to: CGPoint(x: 130, y: 30))
        h.editor.session = nil
        expectEqual(h.editor.dropTargetID, nil)
        h.release()
        h.press(at: CGPoint(x: 130, y: 30))
        h.release()
        h.editor.session = TranslatingSession(ids: [desk.box], from: CGPoint(x: 0, y: 0), in: h.editor)
        h.drag(to: CGPoint(x: 140, y: 40))
        expectEqual(h.editor.dropTargetID, desk.disc)
        h.editor.transact { $0.delete([desk.disc]) }
        expectEqual(h.editor.dropTargetID, nil)
    },
    test("held keys changing ask again where the pointer is; short of the drag threshold it isn't asked") {
        let desk = try TakerDesk(), h = desk.h
        h.editor.transact { $0.moveBox(desk.box, to: CGPoint(x: 120, y: 20)) }
        h.press(at: CGPoint(x: 125, y: 25))
        h.drag(to: CGPoint(x: 127, y: 25))
        expectEqual(desk.log.asked.count, 0)
        h.drag(to: CGPoint(x: 140, y: 30))
        expectEqual(h.editor.dropTargetID, desk.disc)
        h.hold(.command)
        expectEqual(h.editor.dropTargetID, nil)
        expectEqual(desk.log.asked.last?.modifiers, .command)
        h.release()
        expectEqual(desk.log.put, [])
        expectEqual(desk.origin, CGPoint(x: 140, y: 25), "laid down, as the adjuster has it")
    },
    test("it's made as a drag begins, given what moves; a drag that moves nothing, and a shape just placed, make none") {
        let log = TakerLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), FreezingPlugin(), takerPlugin(log)])
        let box = h.add(Box(CGRect(x: 0, y: 0, width: 20, height: 20))), frozen = h.add(Box(CGRect(x: 50, y: 0, width: 20, height: 20)))
        let disc = h.add(Disc(CGRect(x: 100, y: 0, width: 60, height: 60)))
        h.editor.freeze([frozen])
        h.editor.session = TranslatingSession(ids: [frozen, box], from: CGPoint(x: 5, y: 5), in: h.editor)
        expectEqual(log.begun.map(\.ids), [[box]])
        h.editor.session = TranslatingSession(ids: [frozen], from: CGPoint(x: 55, y: 5), in: h.editor)
        h.editor.session = nil
        expectEqual(log.begun.count, 1)
        h.editor.setTool("box")
        h.press(at: CGPoint(x: 60, y: 100))
        h.drag(to: CGPoint(x: 130, y: 30))
        expectEqual(h.editor.dropTargetID, nil)
        h.release()
        expectEqual(log.begun.count, 1)
        expectEqual(log.put, [])
        expect(h.editor.document[disc] != nil)
    },
    test("the light is over the shape and what's dragged over it, and gone with the drag") {
        let desk = try TakerDesk(), h = desk.h
        let size = CGSize(width: 300, height: 200), inside = CGPoint(x: 110, y: 40), edge = CGPoint(x: 99, y: 30)
        let plain = renderBitmap(h.editor, size: size)
        h.press(at: CGPoint(x: 5, y: 5))
        h.drag(to: CGPoint(x: 130, y: 30))
        let lit = renderBitmap(h.editor, size: size)
        expect(pixel(lit, at: inside) != pixel(plain, at: inside))
        expect(pixel(lit, at: edge) != pixel(plain, at: edge), "its outline")
        h.escape()
        let after = renderBitmap(h.editor, size: size)
        expectEqual(pixel(after, at: inside), pixel(plain, at: inside))
        expectEqual(pixel(after, at: edge), pixel(plain, at: edge))
    },
    test("two plugins can't both claim it, and the report says who does") {
        expectThrows(RegistryError.conflict(point: "TranslationTakers", key: "the translation taker", plugins: ["x", "y"])) {
            _ = try Registry(plugins: [Contributor(id: "x") { $0.translationTaker { _, _ in nil } },
                                       Contributor(id: "y") { $0.translationTaker { _, _ in nil } }])
        }
        let report = try Registry(plugins: [FixturesPlugin(), Contributor(id: "taker") { $0.translationTaker { _, _ in nil } }]).report
        expect(report.contains("taker         translation taker"), report)
    },
])

// The translation maker (`registrar.translationMaker`): what Scheduling claims, here a fixture that puts what is let go past
// x 90 away, as made into something, and draws while it would.

@MainActor
final class MakerLog {
    var asked = 0, made: [[ShapeID]] = [], origins: [CGPoint?] = [], draws = 0, makes = true
}

@MainActor
private final class FarMaker: TranslationMaker {
    let log: MakerLog, ids: [ShapeID]
    init(log: MakerLog, ids: [ShapeID]) { (self.log, self.ids) = (log, ids) }

    func makes(for pointer: Pointer, in editor: CanvasEditor) -> Bool {
        log.asked += 1
        return pointer.world.x > 90 && !pointer.modifiers.contains(.command)
    }

    func make(in editor: CanvasEditor) -> Bool {
        log.made.append(ids)
        log.origins = ids.map { editor.document[$0]?.box?.origin }
        guard log.makes else { return false }
        editor.transact("Make") { $0.delete(Set(ids)) }
        return true
    }

    func draw(in context: OverlayContext) { log.draws += 1 }
}

@MainActor let translationMakerTests = Suite("Translation maker", [
    test("Where nothing takes what's dragged it's asked, and while it would make something nothing says where they'd be laid down") {
        let log = MakerLog(), taker = TakerLog(), adjuster = AdjusterLog(), picks = Picks()
        let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), gridPlugin(adjuster), takerPlugin(taker), dragPlugin(picks),
                                            Contributor(id: "maker") { $0.translationMaker { _, start in FarMaker(log: log, ids: start.ids) } }])
        let disc = h.add(Disc(CGRect(x: 100, y: 0, width: 60, height: 60)))
        _ = h.add(Corral(CGRect(x: 200, y: 0, width: 200, height: 200)))
        let box = h.add(Box(CGRect(x: 0, y: 0, width: 20, height: 20)))
        h.editor.undoHistory.seal()
        let before = h.editor.document
        h.press(at: CGPoint(x: 5, y: 5))
        h.drag(to: CGPoint(x: 7, y: 5))
        expectEqual(log.asked, 0, "short of the threshold")
        h.drag(to: CGPoint(x: 133, y: 33))
        expectEqual(h.editor.dropTargetID, disc)
        expect(!h.editor.makesOnDrop)
        expectEqual(log.asked, 0, "the disc takes it")
        h.drag(to: CGPoint(x: 253, y: 33))
        expect(h.editor.makesOnDrop)
        expectEqual(h.editor.hintedShapeID, nil, "though a corral is there")
        expectEqual(h.editor.document[box]?.box?.origin, CGPoint(x: 248, y: 28), "the pointer's")
        let draws = adjuster.draws
        _ = renderBitmap(h.editor, size: CGSize(width: 400, height: 300))
        expectEqual(adjuster.draws, draws)
        expectEqual(log.draws, 1)
        h.hold(.command)
        expect(!h.editor.makesOnDrop)
        h.hold([])
        h.wait(400)
        expect(h.editor.makesOnDrop)
        h.release()
        expect(!h.editor.makesOnDrop)
        expectEqual(log.made, [[box]])
        expectEqual(log.origins, [CGPoint(x: 0, y: 0)])
        expectEqual(taker.put, [])
        h.editor.undo()
        expectEqual(h.editor.document, before, "one step")

        log.makes = false
        h.press(at: CGPoint(x: 5, y: 5))
        h.drag(to: CGPoint(x: 253, y: 33))
        h.release()
        expectEqual(h.editor.document, before)
        expectEqual(h.editor.drawingOffset(of: box), CGPoint(x: 248, y: 28), "back, gliding")
        h.press(at: CGPoint(x: 5, y: 5))
        h.drag(to: CGPoint(x: 253, y: 33))
        h.escape()
        expect(!h.editor.makesOnDrop)
        h.release()
        expectEqual(log.made.count, 2)
    },
    test("two plugins can't both claim it, and the report says who does") {
        expectThrows(RegistryError.conflict(point: "TranslationMakers", key: "the translation maker", plugins: ["x", "y"])) {
            _ = try Registry(plugins: [Contributor(id: "x") { $0.translationMaker { _, _ in nil } },
                                       Contributor(id: "y") { $0.translationMaker { _, _ in nil } }])
        }
        let report = try Registry(plugins: [FixturesPlugin(), Contributor(id: "maker") { $0.translationMaker { _, _ in nil } }]).report
        expect(report.contains("translation maker"), report)
    },
])
