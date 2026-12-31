@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import TestKit

// File values Undo leaves alone (`FileProperty.isUndone`, CanvasTesting's `Postmark`): written as any file value is, but
// no step's, so undo, redo, restores and checkpoints leave them, and they're saved all the same.

private func box(_ id: ShapeID, x: CGFloat = 0) -> AnyShapeRecord {
    AnyShapeRecord(ShapeRecord(id: id, Box(CGRect(x: x, y: 0, width: 40, height: 40))))
}

@MainActor private final class Events {
    var events: [UndoEvent] = []
}

@MainActor private func harness(_ file: CanvasFile = CanvasFile()) throws -> (EditorHarness, Events) {
    let h = try EditorHarness(plugins: [FixturesPlugin(), PocketsPlugin(), LetterheadPlugin(), PostmarkPlugin()], file: file)
    let events = Events()
    h.editor.undoHistory.didChange = { events.events.append($0) }
    return (h, events)
}

@MainActor private func stamp(_ h: EditorHarness, _ value: String) {
    h.editor.transact("Stamp") { $0.setFileValue(Postmark.self, to: value) }
}

@MainActor private func stamped(_ h: EditorHarness) -> String { h.editor.file[Postmark.self] }

@MainActor let outsideUndoTests = Suite("File values outside undo", [
    test("writing one opens no step, keeps what there is to redo, and is said to the host and saved") {
        let (h, events) = try harness()
        let id = h.editor.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        h.editor.undo()
        events.events = []
        stamp(h, "one")
        expectEqual(events.events, [.keptOutside])
        expect(!h.editor.canUndo)
        expect(h.editor.canRedo)
        h.editor.redo()
        expect(h.editor.document[id] != nil)
        expectEqual(stamped(h), "one")
        h.editor.undo()
        expectEqual(stamped(h), "one")
        let codec = BoardCodec(registry: h.editor.registry)
        expectEqual(try codec.decode(codec.encode(h.editor.file)).file[Postmark.self], "one")
    },
    test("set with other changes, those are a step and it is none of it") {
        let (h, events) = try harness()
        let id = ShapeID()
        h.editor.transact("Add") { transaction in
            transaction.insert(box(id))
            transaction.setFileValue(Postmark.self, to: "with a box")
            transaction.setFileValue(Letterhead.self, to: "Acme")
        }
        expect(events.events.contains(.keptOutside))
        h.editor.undo()
        expectEqual(h.editor.document[id], nil)
        expectEqual(h.editor.file[Letterhead.self], "")
        expectEqual(stamped(h), "with a box")
        stamp(h, "since")
        h.editor.redo()
        expectEqual(h.editor.file[Letterhead.self], "Acme")
        expectEqual(stamped(h), "since")
    },
    test("written between the commits of a run under one key, the run stays one step") {
        let (h, _) = try harness()
        let id = h.editor.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        h.editor.transact("Nudge", coalescing: "nudge") { $0.moveBox(id, to: CGPoint(x: 1, y: 0)) }
        stamp(h, "meanwhile")
        h.editor.transact("Nudge", coalescing: "nudge") { $0.moveBox(id, to: CGPoint(x: 2, y: 0)) }
        h.editor.undo()
        expectEqual(h.editor.document[id]?.box?.origin, .zero)
        expectEqual(stamped(h), "meanwhile")
    },
    test("written from a board that isn't shown, it is no step there either") {
        let pocket = ShapeID()
        let file = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: pocket, Pocket(CGRect(x: 0, y: 0, width: 100, height: 100))))]),
                              children: [pocket: CanvasDocument(shapes: [box(ShapeID())])])
        let (h, events) = try harness(file)
        h.editor.transact(on: BoardID(owner: pocket)) { $0.setFileValue(Postmark.self, to: "far") }
        expectEqual(stamped(h), "far")
        expectEqual(events.events, [.keptOutside])
        expect(!h.editor.canUndo)
    },
    test("a restore leaves it as it is, and a file that differs in it alone is at the state") {
        let (h, _) = try harness()
        let state = h.editor.fileState()
        stamp(h, "later")
        expect(h.editor.isAt(state))
        expectEqual(h.editor.changes(restoring: state)?.fileValues, [])
        expect(h.editor.restore(state, named: "Rewind"))
        expect(!h.editor.canUndo)
        let id = h.editor.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        expect(h.editor.restore(state, named: "Rewind"))
        expectEqual(h.editor.document[id], nil)
        expectEqual(stamped(h), "later")
    },
    test("a rehearsal is taken in though one was written meanwhile, which stays") {
        let (h, _) = try harness()
        let copy = h.editor.rehearsal()
        let id = copy.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        stamp(h, "meanwhile")
        expect(h.editor.adopt(copy, named: "Draw"))
        expect(h.editor.document[id] != nil)
        expectEqual(stamped(h), "meanwhile")
        h.editor.undo()
        expectEqual(stamped(h), "meanwhile")
    },
    test("what a rehearsal wrote of one is taken in, and is no step's") {
        let (h, events) = try harness()
        let copy = h.editor.rehearsal()
        copy.transact { $0.setFileValue(Postmark.self, to: "rehearsed") }
        expect(h.editor.adopt(copy, named: "Draw"))
        expectEqual(stamped(h), "rehearsed")
        expectEqual(events.events, [.keptOutside])
        expect(!h.editor.canUndo)
    },
])
