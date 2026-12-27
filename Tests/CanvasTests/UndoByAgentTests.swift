@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import TestKit

// What undo and redo say of the step they took back or put back (its name, its board, whether an agent made it), and an
// undo or a redo an agent asked for: its commit is an agent's (`ChangeSet.byAgent`).

@MainActor let undoByAgentTests = Suite("undo and redo, by and of agents", [
    test("an undo and a redo say the step, the board it was made on and whether an agent made it; none to undo says nil") {
        let editor = CanvasEditor(registry: try Registry(plugins: [FixturesPlugin()]))
        let box = ShapeRecord(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        expect(editor.undo() == nil, "nothing to undo")
        editor.transact("Draw") { tx in
            tx.byAgent = true
            tx.insert(box)
        }
        editor.transact("Move") { $0.update(box.id, as: Box.self) { $0.frame.origin.x = 10 } }
        expectEqual(editor.undo(), UndoStep(name: "Move", board: .root, byAgent: false))
        expectEqual(editor.undo(), UndoStep(name: "Draw", board: .root, byAgent: true))
        expect(editor.undo() == nil)
        expectEqual(editor.redo(), UndoStep(name: "Draw", board: .root, byAgent: true))
        expectEqual(editor.redo(), UndoStep(name: "Move", board: .root, byAgent: false))
        expect(editor.redo() == nil, "nothing to redo")
    },
    test("a step with any commit of a person's in it isn't an agent's") {
        let editor = CanvasEditor(registry: try Registry(plugins: [FixturesPlugin()]))
        let box = ShapeRecord(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        editor.undoHistory.group("Both") {
            editor.transact { tx in
                tx.byAgent = true
                tx.insert(box)
            }
            editor.transact { $0.update(box.id, as: Box.self) { $0.frame.origin.x = 10 } }
        }
        expectEqual(editor.undo()?.byAgent, false)
    },
    test("an agent's step on a board that isn't shown is an agent's, and undoing it shows that board") {
        let pocket = ShapeID(), inner = ShapeID()
        let file = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: pocket, Pocket(CGRect(x: 0, y: 0, width: 100, height: 100))))]),
                              children: [pocket: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: inner, Box(CGRect(x: 10, y: 10, width: 40, height: 40))))])])
        let editor = CanvasEditor(registry: try Registry(plugins: [FixturesPlugin(), PocketsPlugin()]), file: file)
        editor.transact(on: BoardID(owner: pocket), "Draw") { tx in
            tx.byAgent = true
            tx.update(inner, as: Box.self) { $0.frame.origin.x = 30 }
        }
        expectEqual(editor.undo(), UndoStep(name: "Draw", board: BoardID(owner: pocket), byAgent: true))
        expectEqual(editor.board, BoardID(owner: pocket))
    },
    test("an undo or a redo an agent asks for commits as an agent's; the person's doesn't") {
        let log = ChangeLog()
        let editor = CanvasEditor(registry: try Registry(plugins: [FixturesPlugin(), recordingChanges(log)]))
        editor.transact("Add") { $0.insert(ShapeRecord(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))) }
        log.changes = []
        editor.undo(byAgent: true)
        editor.redo(byAgent: true)
        editor.undo()
        editor.redo()
        expectEqual(log.changes.map(\.byAgent), [true, true, false, false])
        expectEqual(log.changes.map(\.restoredStep), [true, true, true, true], "each puts a step's records back")
        expectEqual(log.changes.map(\.restoredAgentStep), [false, false, false, false], "the step was the person's")
        editor.transact("Draw") { tx in
            tx.byAgent = true
            tx.insert(ShapeRecord(Box(CGRect(x: 100, y: 0, width: 40, height: 40))))
        }
        log.changes = []
        editor.undo()
        editor.redo()
        expectEqual(log.changes.map(\.restoredAgentStep), [true, true], "an agent's step, whoever undoes or redoes it")
    },
    test("what the app writes by itself says so, on a board that isn't shown too, and so does what its step finishes with; nothing after it does") {
        let log = ChangeLog(), pocket = ShapeID(), inner = ShapeRecord(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        let file = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: pocket, Pocket(CGRect(x: 0, y: 0, width: 80, height: 40))))]),
                              children: [pocket: CanvasDocument(shapes: [AnyShapeRecord(inner)])])
        let editor = CanvasEditor(registry: try Registry(plugins: [FixturesPlugin(), PocketsPlugin(), recordingChanges(log)]), file: file)
        @MainActor func add() { editor.transact("Add") { $0.insert(ShapeRecord(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))) } }
        editor.undoHistory.group("Answer") {
            editor.byItself {
                add()
                editor.undoHistory.finishing("after") { add() }
            }
        }
        expectEqual(log.changes.map(\.byItself), [true, true])
        editor.byItself { _ = editor.transact(on: BoardID(owner: pocket), "Answer") { $0.update(inner.id, as: Box.self) { $0.frame.origin.x = 30 } } }
        add()
        expectEqual(log.changes.map(\.byItself), [true, true, true, false])
        expectEqual(log.changes.map(\.byAgent), [false, false, false, false])
        expectEqual(editor.undoHistory.canUndo, true)
    },
])
