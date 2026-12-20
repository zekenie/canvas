@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import TestKit

// A state of an editor's file kept to put back (`fileState()`), what putting it back would do (`changes(restoring:)`), and
// putting it back as one step (`restore`).

@MainActor let fileStateTests = Suite("a state of the file, put back", [
    test("what changed since on every board and in the file's values goes back in one commit and one step, an agent's; undo takes it back") {
        let log = ChangeLog()
        let (editor, box, pocket, inner) = try twoBoards(log)
        let state = editor.fileState()
        let added = ShapeRecord(Box(CGRect(x: 300, y: 0, width: 40, height: 40)))
        editor.transact("One") { tx in
            tx.insert(added)
            tx.update(box, as: Box.self) { $0.frame.origin.x = 7 }
            tx.setFileValue(Letterhead.self, to: "Acme")
        }
        editor.transact(on: BoardID(owner: pocket), "Two") { $0.delete([inner]) }
        let changed = editor.file
        expect(!editor.isAt(state), "the file moved on")
        let would = try require(editor.changes(restoring: state))
        expectEqual(would.removed, [added.id])
        expectEqual(would.changed, [box])
        expectEqual(would.elsewhere, [inner], "the shape on the other board, which comes back")
        expectEqual(would.fileValues, [Letterhead.key])
        log.changes = []
        expect(editor.restore(state, named: "Rewind"), "put back")
        expect(editor.isAt(state))
        expectEqual(editor.file[Letterhead.self], "")
        expectEqual(log.changes.count, 1, "one commit")
        expectEqual(log.changes.first?.byAgent, true, "an agent's, unless said")
        expectEqual(log.changes.first?.restoredStep, false, "no step undone or redone")
        expectEqual(editor.undoHistory.undoName, "Rewind")
        editor.undo()
        expectEqual(editor.file, changed, "one undo takes the whole of it back")
        editor.redo()
        expect(editor.isAt(state))
    },
    test("a state as the file is now puts back nothing: no commit, no step") {
        let log = ChangeLog()
        let (editor, _, _, _) = try twoBoards(log)
        let state = editor.fileState()
        log.changes = []
        expect(editor.restore(state, named: "Rewind"))
        expect(log.changes.isEmpty)
        expect(!editor.canUndo)
        expectEqual(editor.changes(restoring: state)?.shapeIDs, [])
    },
    test("a person's restore commits as theirs") {
        let log = ChangeLog()
        let (editor, box, _, _) = try twoBoards(log)
        let state = editor.fileState()
        editor.transact { $0.update(box, as: Box.self) { $0.frame.origin.x = 7 } }
        log.changes = []
        expect(editor.restore(state, named: "Revert", byAgent: false))
        expectEqual(log.changes.first?.byAgent, false)
    },
    test("another editor's state is neither put back nor worked out") {
        let log = ChangeLog()
        let (editor, box, _, _) = try twoBoards(log)
        let other = CanvasEditor(registry: editor.registry)
        let theirs = other.fileState()
        expect(!editor.restore(theirs, named: "Rewind"))
        expect(editor.changes(restoring: theirs) == nil)
        expect(!editor.isAt(theirs))
        expect(editor.file.record(box) != nil, "nothing changed")
    },
    test("a state without the board shown puts it back from the deepest board on the way down that it has") {
        let log = ChangeLog()
        let (editor, _, _, _) = try twoBoards(log)
        let state = editor.fileState()
        let made = ShapeRecord(Pocket(CGRect(x: 400, y: 0, width: 100, height: 100)))
        let held = ShapeRecord(Box(CGRect(x: 5, y: 5, width: 10, height: 10)))
        editor.transact { $0.insert(AnyShapeRecord(made), contents: [made.id: CanvasDocument(shapes: [AnyShapeRecord(held)])]) }
        expect(editor.showBoard(BoardID(owner: made.id)))
        expectEqual(editor.changes(restoring: state)?.removed, [made.id], "worked out on the root, where the pocket goes")
        expect(editor.restore(state, named: "Rewind"))
        expectEqual(editor.board, .root)
        expect(editor.isAt(state))
        expect(editor.file.record(held.id) == nil, "its board went with it")
        editor.undo()
        expect(editor.file.record(held.id) != nil, "and comes back with the undo")
    },
    test("a press keeps it from showing another board, and nothing is put back") {
        let log = ChangeLog()
        let (editor, _, _, _) = try twoBoards(log)
        let state = editor.fileState()
        let made = ShapeRecord(Pocket(CGRect(x: 400, y: 0, width: 100, height: 100)))
        editor.transact { $0.insert(AnyShapeRecord(made), contents: [made.id: CanvasDocument()]) }
        expect(editor.showBoard(BoardID(owner: made.id)))
        let now = editor.file
        editor.session = IdleSession()
        defer { editor.session = nil }
        expect(!editor.restore(state, named: "Rewind"))
        expectEqual(editor.file, now)
    },
])

/// An editor on the root of a file with a box and a pocket whose board holds a box, the commits services hear logged.
@MainActor private func twoBoards(_ log: ChangeLog) throws -> (editor: CanvasEditor, box: ShapeID, pocket: ShapeID, inner: ShapeID) {
    let box = ShapeID(), pocket = ShapeID(), inner = ShapeID()
    let file = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: box, Box(CGRect(x: 0, y: 0, width: 40, height: 40)))),
                                                        AnyShapeRecord(ShapeRecord(id: pocket, Pocket(CGRect(x: 100, y: 0, width: 100, height: 100))))]),
                          children: [pocket: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: inner, Box(CGRect(x: 10, y: 10, width: 40, height: 40))))])])
    let editor = CanvasEditor(registry: try Registry(plugins: [FixturesPlugin(), PocketsPlugin(), LetterheadPlugin(), recordingChanges(log)]), file: file)
    return (editor, box, pocket, inner)
}
