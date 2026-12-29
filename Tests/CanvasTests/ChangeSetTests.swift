@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import CoreGraphics
import TestKit

/// Every change set the editor hands services, a switch's as a commit's.
@MainActor final class ChangeLog {
    var changes: [ChangeSet] = []
}

final class ChangeRecorder {
    let log: ChangeLog
    init(log: ChangeLog) { self.log = log }
}

extension ChangeRecorder: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) { log.changes.append(changes) }
    /// Another board shown, as a commit: every shape of one board taken away, every shape of the other brought.
    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) { documentDidChange(change.changes, in: editor) }
}

@MainActor func recordingChanges(_ log: ChangeLog) -> Contributor {
    Contributor(id: "changes") { r in r.service { _ in ChangeRecorder(log: log) } }
}

@MainActor let changeSetTests = Suite("Change sets", [
    test("each commit names the shapes it added, changed and removed, and whether the stack changed") {
        let log = ChangeLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), recordingChanges(log)])
        let a = ShapeRecord(Box(CGRect(x: 0, y: 0, width: 10, height: 10))), b = ShapeRecord(Box(.zero))
        h.editor.transact { $0.insert(a); $0.insert(b) }
        h.editor.transact { $0.update(a.id, as: Box.self) { $0.frame.origin.x = 5 } }
        h.editor.transact { $0.bringToFront(a.id) }
        h.editor.transact { $0.delete([b.id]) }
        expectEqual(log.changes.map(\.added), [[a.id, b.id], [], [], []])
        expectEqual(log.changes.map(\.changed), [[], [a.id], [a.id], []])
        expectEqual(log.changes.map(\.removed), [[], [], [], [b.id]])
        expectEqual(log.changes.map(\.reordered), [true, false, true, true])
        expectEqual(log.changes.map(\.replacedDocument), [false, false, false, false], "edits, not a replacement")
        expectEqual(log.changes.map(\.restoredStep), [false, false, false, false], "nor a step undone or redone")
    },
    test("in one transaction, a shape added stays added however it changes, and one added and deleted isn't named") {
        let log = ChangeLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), recordingChanges(log)])
        let a = h.add(Box(.zero))
        let b = ShapeRecord(Box(.zero)), c = ShapeRecord(Box(.zero))
        h.editor.transact { tx in
            tx.insert(b)
            tx.update(b.id, as: Box.self) { $0.frame.size.width = 5 }
            tx.bringToFront(a)
            tx.insert(c)
            tx.delete([c.id])
        }
        expectEqual(log.changes.last?.added, [b.id])
        expectEqual(log.changes.last?.changed, [a])
        expectEqual(log.changes.last?.removed, [])
        h.editor.transact { tx in
            tx.update(a, as: Box.self) { $0.frame.size.width = 5 }
            tx.delete([a])
        }
        expectEqual(log.changes.last?.changed, [], "a shape changed and then removed is only removed")
        expectEqual(log.changes.last?.removed, [a])
    },
    test("a commit names the shapes it only moved: translated, and changed no other way, before or after") {
        let log = ChangeLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), recordingChanges(log)])
        let a = h.add(Box(CGRect(x: 0, y: 0, width: 10, height: 10)))
        let b = h.add(Box(CGRect(x: 20, y: 0, width: 10, height: 10)))
        let c = h.add(Box(CGRect(x: 40, y: 0, width: 10, height: 10)))
        h.editor.transact { tx in
            tx.translate([a, b], by: CGPoint(x: 5, y: 0))
            tx.translate([a], by: CGPoint(x: 5, y: 0))
        }
        expectEqual(log.changes.last?.moved, [a, b])
        h.editor.transact { tx in
            tx.update(c, as: Box.self) { $0.frame.size.width = 5 }
            tx.translate([a, b, c], by: CGPoint(x: 1, y: 1))
            tx.bringToFront(b)
        }
        expectEqual(log.changes.last?.changed, [a, b, c])
        expectEqual(log.changes.last?.moved, [a], "c changed before it moved, b restacked after")
        h.editor.transact { tx in
            tx.translate([a, b], by: CGPoint(x: 1, y: 1))
            tx.update(a, as: Box.self) { $0.frame.size.height = 5 }
            tx.delete([b])
        }
        expectEqual(log.changes.last?.moved, [])
        let commits = log.changes.count
        h.editor.transact { $0.translate([a, c], by: .zero) }
        expectEqual(log.changes.count, commits, "moving nowhere commits nothing")
        let inserted = ShapeRecord(Box(.zero))
        h.editor.transact { tx in
            tx.insert(inserted)
            tx.translate([inserted.id], by: CGPoint(x: 3, y: 3))
        }
        expectEqual(log.changes.last?.moved, [], "an added shape is added")
        h.editor.replaceDocument(with: CanvasDocument())
        expectEqual(log.changes.last?.moved, [], "a replaced document says nothing moved")
    },
    test("undoing and redoing a move names the shapes it only moved, as the move did; a step that changed them otherwise doesn't") {
        let log = ChangeLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), recordingChanges(log)])
        let a = h.add(Box(CGRect(x: 0, y: 0, width: 10, height: 10)))
        let b = h.add(Box(CGRect(x: 20, y: 0, width: 10, height: 10)))
        h.editor.transact("Move") { $0.translate([a, b], by: CGPoint(x: 5, y: 5)) }
        expectEqual(log.changes.last?.moved, [a, b])
        h.editor.undo()
        expectEqual(log.changes.last?.changed, [a, b])
        expectEqual(log.changes.last?.moved, [a, b], "undone, they only moved back")
        h.editor.redo()
        expectEqual(log.changes.last?.moved, [a, b], "redone, they only moved again")
        h.editor.transact("Nudge and Widen") { tx in
            tx.translate([a, b], by: CGPoint(x: 1, y: 0))
            tx.update(b, as: Box.self) { $0.frame.size.width = 5 }
        }
        h.editor.undo()
        expectEqual(log.changes.last?.moved, [a], "b was widened too")
        h.editor.transact("Nudge and Restack") { tx in
            tx.translate([a], by: CGPoint(x: 1, y: 0))
            tx.bringToFront(a)
        }
        h.editor.undo()
        expectEqual(log.changes.last?.moved, [], "a went back in the stack too")
    },
    test("a drag names the shapes it moves as only moved, every event; Escape, putting them back, doesn't") {
        let log = ChangeLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), recordingChanges(log)])
        let a = h.add(Box(CGRect(x: 0, y: 0, width: 10, height: 10)))
        let b = h.add(Box(CGRect(x: 20, y: 0, width: 10, height: 10)))
        h.move(to: CGPoint(x: 5, y: 5))
        h.editor.session = TranslatingSession(ids: [a, b], from: CGPoint(x: 5, y: 5), in: h.editor)
        h.drag(to: CGPoint(x: 15, y: 5))
        h.drag(to: CGPoint(x: 25, y: 9))
        expectEqual(log.changes.suffix(2).map(\.moved), [[a, b], [a, b]])
        expectEqual(h.editor.document[b]?.box?.origin, CGPoint(x: 40, y: 4))
        h.escape()
        expectEqual(log.changes.last?.changed, [a, b])
        expectEqual(log.changes.last?.moved, [], "put back as they were: any change")
    },
    test("replacing the document names what differs from the one it replaces") {
        let log = ChangeLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), recordingChanges(log)])
        let a = h.add(Box(.zero)), b = h.add(Box(.zero)), c = h.add(Box(.zero))
        let before = h.editor.document
        let d = ShapeRecord(Box(.zero))
        h.editor.transact { tx in
            tx.update(b, as: Box.self) { $0.frame.origin.x = 20 }
            tx.delete([c])
            tx.insert(d)
        }
        let after = h.editor.document
        h.editor.replaceDocument(with: before)
        h.editor.replaceDocument(with: after)
        expectEqual(log.changes.last?.added, [d.id])
        expectEqual(log.changes.last?.changed, [b])
        expectEqual(log.changes.last?.removed, [c])
        expectEqual(log.changes.last?.reordered, true)
        expectEqual(log.changes.last?.shapeIDs.contains(a), false)
        expectEqual(log.changes.suffix(2).map(\.replacedDocument), [true, true], "a replacement says so, so a sync can tell it from an edit")
    },
    test("a commit says which board it found each shape on, wherever that was: moved, deleted with its owner's board, put back, on a board not shown") {
        let log = ChangeLog()
        let p = ShapeID(), q = ShapeID(), a = ShapeID(), b = ShapeID(), pBoard = BoardID(owner: p), qBoard = BoardID(owner: q)
        func shape(_ id: ShapeID, _ props: some ShapeProps) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, props)) }
        let box = Box(CGRect(x: 0, y: 0, width: 10, height: 10)), pocket = Pocket(CGRect(x: 100, y: 0, width: 100, height: 100))
        let h = try EditorHarness(plugins: [FixturesPlugin(), PocketsPlugin(), recordingChanges(log)],
                                  file: CanvasFile(root: CanvasDocument(shapes: [shape(p, pocket), shape(a, box)]),
                                                   children: [p: CanvasDocument(shapes: [shape(q, pocket)]), q: CanvasDocument(shapes: [shape(b, box)])]))
        @MainActor func found(_ id: ShapeID) -> BoardID? { log.changes.last?.board(before: id) }

        h.editor.transact("Move") { _ = $0.move([a], to: qBoard) }
        expectEqual(h.file.board(containing: a), qBoard)
        expectEqual(found(a), .root, "moved off the board shown")
        expectEqual(found(b), qBoard, "and one that was on the board it went to already")
        h.editor.undo()
        expectEqual(found(a), qBoard, "put back from where it went")
        h.editor.redo()
        expectEqual(found(a), .root)

        h.editor.transact(on: qBoard, "Recolor") { $0.update(b, as: Box.self) { $0.frame.size.width = 20 } }
        expectEqual(found(b), qBoard, "changed on a board that isn't shown")
        h.editor.transact("Delete") { $0.delete([p]) }
        expectEqual([p, q, a, b].map(found), [.root, pBoard, qBoard, qBoard], "deleted, with every board under it")
        h.editor.undo()
        expectEqual([p, q, a, b].map(found), [nil, nil, nil, nil], "brought back: they were on none")

        let new = h.add(box)
        expectEqual(found(new), nil, "one it drew")
        h.editor.replaceFile(with: CanvasFile(root: CanvasDocument(shapes: [shape(b, box)])))
        expectEqual([p, b, new].map(found), [.root, qBoard, .root], "another file put in place: as the file before it had them")
        expectEqual(ChangeSet(elsewhere: [a]).board(before: a), nil, "no commit's")
    },
    test("how far a container's edge nudges shapes, and what grew pushes them, is said apart from where they were put") {
        let log = ChangeLog()
        let h = try EditorHarness(plugins: [FixturesPlugin(), CorralsPlugin(), PilesPlugin(), recordingChanges(log)])
        let inside = h.add(Box(CGRect(x: 0, y: 90, width: 50, height: 50))), far = h.add(Box(CGRect(x: 2000, y: 0, width: 50, height: 50)))
        let pen = h.add(Corral(CGRect(x: 1000, y: 100, width: 400, height: 300)))
        log.changes = []
        h.editor.transact { $0.update(pen, as: Corral.self) { $0.frame.origin.x = -100 }; _ = $0.settle([pen]) }
        expectEqual(log.changes.last?.changed, [pen, inside])
        expectEqual(log.changes.last?.displaced.keys.sorted { $0.description < $1.description }, [inside])
        let nudged = try require(log.changes.last?.displaced[inside]), at = try require(h.editor.document[inside]?.box?.origin)
        expectEqual(at - nudged, CGPoint(x: 0, y: 90), "where it was")
        h.editor.transact { $0.translate([far], by: CGPoint(x: 10, y: 0)) }
        expectEqual(log.changes.last?.displaced, [:])
        h.editor.transact { $0.moveBox(far, to: CGPoint(x: -120, y: 200)); _ = $0.settle([far]) }
        let settled = try require(log.changes.last?.displaced[far]), rests = try require(h.editor.document[far]?.box?.origin)
        expect(settled != .zero, "put down across the edge")
        expectEqual(rests - settled, CGPoint(x: -120, y: 200), "where it was put")
        h.editor.transact { $0.arrange([far: CGPoint(x: 2500, y: 0), inside: at], on: $0.board) }
        expectEqual(h.editor.document[far]?.box?.origin, CGPoint(x: 2500, y: 0))
        expectEqual(log.changes.last?.displaced, [far: CGPoint(x: 2500, y: 0) - rests], "laid out by a plugin; what is there already isn't moved")

        let pile = h.add(Pile(CGRect(x: 3000, y: 0, width: 100, height: 20), layers: 2)), below = h.add(Box(CGRect(x: 3000, y: 50, width: 100, height: 50)))
        h.editor.transact { $0.update(pile, as: Pile.self) { $0.props.layers = 3 } }
        expectEqual(Array(try require(log.changes.last?.displaced).keys), [below])
        h.editor.undo()
        expectEqual(log.changes.last?.displaced, [:], "put back, by nobody")
    },
])
