@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import TestKit

// One history for every board of a file: a step is made on the board shown, and undoing or redoing
// it from another board shows that board first.

private let unit = CGRect(x: 0, y: 0, width: 100, height: 100)

private func box(_ id: ShapeID = ShapeID(), _ frame: CGRect = unit) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, Box(frame))) }
private func pocket(_ id: ShapeID, _ frame: CGRect = unit) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, Pocket(frame))) }
private func board(_ records: AnyShapeRecord...) -> CanvasDocument { CanvasDocument(shapes: records) }

/// A root holding box A and pocket P; P's board holds box B and pocket Q; Q's holds box C.
private struct PocketTree {
    let a = ShapeID(), p = ShapeID(), b = ShapeID(), q = ShapeID(), c = ShapeID()
    var file: CanvasFile {
        CanvasFile(root: board(box(a), pocket(p, CGRect(x: 200, y: 0, width: 100, height: 100))),
                   children: [p: board(box(b), pocket(q)), q: board(box(c))])
    }
    var pBoard: BoardID { BoardID(owner: p) }
    var qBoard: BoardID { BoardID(owner: q) }
}

@MainActor private func harness(_ file: CanvasFile, _ more: [any CanvasPlugin] = []) throws -> EditorHarness {
    try EditorHarness(plugins: [FixturesPlugin(), PocketsPlugin()] + more, file: file)
}

@MainActor private func x(_ h: EditorHarness, _ id: ShapeID) -> CGFloat? { h.file.record(id)?.box?.minX }

/// A root holding box A and pocket P; P's board holds box B and pocket Q; Q's holds box C and pocket
/// R; R's holds box D: three levels of boards under P.
private struct Deep {
    let a = ShapeID(), p = ShapeID(), b = ShapeID(), q = ShapeID(), c = ShapeID(), r = ShapeID(), d = ShapeID()
    var file: CanvasFile {
        CanvasFile(root: board(box(a), pocket(p)),
                   children: [p: board(box(b), pocket(q)), q: board(box(c), pocket(r)), r: board(box(d))])
    }
    var boards: [BoardID] { [BoardID(owner: p), BoardID(owner: q), BoardID(owner: r)] }
}

/// The file, and the file as a board file's bytes: what a round trip must come back to.
@MainActor private func expectFile(_ h: EditorHarness, _ expected: CanvasFile, _ message: String,
                                   file: StaticString = #fileID, line: UInt = #line) throws {
    expectEqual(h.file, expected, message, file: file, line: line)
    let codec = BoardCodec(registry: h.editor.registry)
    expectEqual(try codec.encode(h.file), try codec.encode(expected), "\(message), as a file", file: file, line: line)
}

@MainActor private func nudge(_ h: EditorHarness, _ id: ShapeID, to x: CGFloat, key: String = "nudge") {
    h.editor.transact("Nudge", coalescing: key) { $0.update(id, as: Box.self) { $0.props.frame.origin.x = x } }
}

/// What services hear, in order, of switches and commits.
@MainActor private final class HeardLog {
    var events: [String] = []
}

private final class Hearing {
    let log: HeardLog
    init(log: HeardLog) { self.log = log }
}

extension Hearing: EditorService {
    func boardWillChange(from old: BoardID, to new: BoardID, in editor: CanvasEditor) { log.events.append("will show") }
    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) { log.events.append("did show") }
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) { log.events.append("changed \(changes.shapeIDs.count)") }
}

/// A service that, armed, moves a box as the board it's on is left, as the panel commits a number
/// being typed.
@MainActor private final class LeavingSaver {
    var armed: (id: ShapeID, x: CGFloat)?
}

extension LeavingSaver: EditorService {
    func boardWillChange(from old: BoardID, to new: BoardID, in editor: CanvasEditor) {
        guard let armed, editor.document[armed.id] != nil else { return }
        self.armed = nil
        editor.transact("Save") { $0.update(armed.id, as: Box.self) { $0.props.frame.origin.x = armed.x } }
    }
}

/// A service that writes in answer to a commit, in its step: a box moved past 100 is made 200 wide, as the step closes.
@MainActor private final class Stretcher {
    private var past: Set<ShapeID> = []
    /// The board each step was made on, as it closed.
    private(set) var boards: [BoardID?] = []

    fileprivate func stretch(in editor: CanvasEditor) {
        let past = past
        self.past = []
        boards.append(editor.undoHistory.openBoard)
        editor.transact(on: editor.undoHistory.openBoard ?? editor.board) { transaction in
            for id in past { transaction.update(inFile: id, as: Box.self) { $0.props.frame.size.width = 200 } }
        }
    }
}

extension Stretcher: EditorService {
    func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !changes.restoredStep else { return }
        past.formUnion(changes.changed.union(changes.elsewhere).filter { id in
            editor.file.record(id)?.box.map { $0.minX >= 100 && $0.width != 200 } ?? false
        })
        if !past.isEmpty { editor.undoHistory.finishing("stretch") { [weak self] in self?.stretch(in: editor) } }
    }
}

/// What asks to finish a step again whenever it has.
@MainActor private final class Echo {
    var count = 0

    func ask(_ editor: CanvasEditor, _ id: ShapeID) {
        editor.undoHistory.finishing("echo") { [weak self, weak editor] in
            guard let self, let editor else { return }
            count += 1
            editor.transact { $0.update(id, as: Box.self) { $0.props.frame.origin.y += 1 } }
            ask(editor, id)
        }
    }
}

@MainActor private func width(_ h: EditorHarness, _ id: ShapeID) -> CGFloat? { h.file.record(id)?.box?.width }

@MainActor let undoAcrossBoardsTests = Suite("Undo across boards", [
    test("what a service writes in answer to a commit, as its step closes, is in that step: a commit of its own, a run of them, and one on a board that isn't shown, made there") {
        let tree = PocketTree()
        let h = try harness(tree.file, [Contributor(id: "stretcher") { $0.service { _ in Stretcher() } }])
        let stretcher = try require(h.editor.service(Stretcher.self))
        h.editor.transact("Nudge") { $0.update(tree.a, as: Box.self) { $0.props.frame.origin.x = 100 } }
        expectEqual(width(h, tree.a), 200)
        let alone = h.file
        h.editor.undo()
        try expectFile(h, tree.file, "undone whole")
        h.editor.redo()
        try expectFile(h, alone, "redone whole")
        h.editor.undo()

        nudge(h, tree.a, to: 100)
        nudge(h, tree.a, to: 110)
        expectEqual(width(h, tree.a), 100, "not while the run goes on")
        h.editor.undoHistory.seal()
        expectEqual(width(h, tree.a), 200)
        h.editor.undo()
        try expectFile(h, tree.file, "the run and what followed")

        // On P's board, with the root shown and a run open on it, which stays open.
        nudge(h, tree.a, to: 10)
        h.editor.transact(on: tree.pBoard, "Elsewhere") { $0.update(tree.b, as: Box.self) { $0.props.frame.origin.x = 100 } }
        expectEqual(width(h, tree.b), 200)
        nudge(h, tree.a, to: 20)
        let both = h.file
        expectEqual(h.editor.board, .root)
        h.editor.undo()
        expectEqual(x(h, tree.a), 0, "the root's run, whole")
        h.editor.undo()
        expectEqual(h.editor.board, tree.pBoard)
        try expectFile(h, tree.file, "the other board's step, whole")
        expect(!h.editor.canUndo)
        h.editor.redo()
        h.editor.redo()
        try expectFile(h, both, "both again")
        expectEqual(stretcher.boards, [.root, .root, tree.pBoard])
        expectEqual(h.editor.undoHistory.openBoard, nil)
    },
    test("what follows from the newest step later goes into it; never a step of its own, and never at the cost of a redo") {
        let tree = PocketTree()
        let h = try harness(tree.file, []), history = h.editor.undoHistory
        @MainActor func follow(_ x: CGFloat) -> Bool {
            history.joiningNewest { h.editor.byItself { h.editor.transact { $0.update(tree.a, as: Box.self) { $0.props.frame.origin.x = x } } } }
        }
        expect(!follow(1), "nothing to go into")
        h.editor.transact("Taller") { $0.update(tree.a, as: Box.self) { $0.props.frame.size.height += 30 } }
        expect(follow(40) && follow(50))
        let after = h.editor.file
        expectEqual(history.undoName, "Taller")
        h.editor.undo()
        try expectFile(h, tree.file, "both in one step")
        expect(!h.editor.canUndo)
        expect(!follow(60) && h.editor.canRedo, "with something to redo")
        h.editor.redo()
        try expectFile(h, after, "and both again")
        expect(!follow(60), "done again, it was all there")
        h.editor.transact { $0.update(tree.a, as: Box.self) { $0.props.frame.size.height += 1 } }
        history.group("Group") { expect(!follow(60), "in an action") }
        history.breakStep()
        expect(!follow(60), "saved")
        let saved = h.file
        nudge(h, tree.a, to: 10)
        expect(follow(70), "a run goes on")
        nudge(h, tree.a, to: 20)
        expect(follow(80))
        h.editor.undo()
        try expectFile(h, saved, "with what followed it, in its one step")
    },
    test("what follows from a step goes into it while it's the newest, and else is a step of its own, so undoing what was done since keeps it") {
        let tree = PocketTree()
        let h = try harness(tree.file, []), history = h.editor.undoHistory
        @MainActor func follow(_ mark: Int?, _ x: CGFloat) -> Int? {
            history.follow(mark, as: "Later") { h.editor.byItself { h.editor.transact { $0.update(tree.a, as: Box.self) { $0.props.frame.origin.x = x } } } }
        }
        h.editor.transact("Taller") { $0.update(tree.a, as: Box.self) { $0.props.frame.size.height += 30 } }
        let mark = history.stepMark
        expectEqual(follow(mark, 40), mark)
        expectEqual(history.undoName, "Taller")
        h.editor.transact("Else") { $0.insert(box(ShapeID())) }
        let own = follow(mark, 50)
        expect(own != nil && own != mark)
        expectEqual(history.undoName, "Later")
        expectEqual(follow(own, 60), own, "and more of it goes on with that one")
        h.editor.undo()
        expectEqual(x(h, tree.a), 40, "what was done since is kept")
        expectEqual(history.undoName, "Else")
        expectEqual(follow(mark, 70), nil, "with something to redo")
    },
    test("under a step somebody has under way what follows goes beneath it, into the step it follows where that's next") {
        let tree = PocketTree()
        let h = try harness(tree.file, [CardsPlugin()]), history = h.editor.undoHistory, card = ShapeID()
        h.editor.transact { $0.insert(ShapeRecord(id: card, Card(CGRect(x: 0, y: 300, width: 100, height: 60)))) }
        history.breakStep()
        let start = h.file
        h.editor.transact("Taller") { $0.update(tree.a, as: Box.self) { $0.props.frame.size.height += 30 } }
        let mark = history.stepMark, taller = h.file
        expect(h.editor.beginEditing(card))
        let field = try require(h.editor.makeEditingView()?.view as? CardField)
        field.context.update { $0.text = "a" }
        expectEqual(history.shapesUnderWay, [card])
        expectEqual(history.follow(mark, as: "Later") { h.editor.byItself { h.editor.transact { $0.update(tree.a, as: Box.self) { $0.props.frame.origin.x = 40 } } } }, mark)
        field.context.update { $0.text = "ab" }
        h.editor.endEditing()
        h.editor.undo()
        expectEqual(x(h, tree.a), 40, "the typing alone is undone")
        expect(h.file.record(card) == taller.record(card), "all of it, as one step")
        h.editor.undo()
        try expectFile(h, start, "the step, and what followed it")
    },
    test("while a shape is edited what follows goes into the editing's step, which goes on after, or into one that closed since") {
        let tree = PocketTree()
        let h = try harness(tree.file, [CardsPlugin()]), history = h.editor.undoHistory, card = ShapeID()
        h.editor.transact { $0.insert(ShapeRecord(id: card, Card(CGRect(x: 0, y: 300, width: 100, height: 60)))) }
        history.breakStep()
        let start = h.file
        @MainActor func follow(_ x: CGFloat) -> Bool {
            history.joiningNewest { h.editor.byItself { h.editor.transact { $0.update(tree.a, as: Box.self) { $0.props.frame.origin.x = x } } } }
        }
        expect(h.editor.beginEditing(card))
        expect(!follow(10), "nothing typed yet")
        let field = try require(h.editor.makeEditingView()?.view as? CardField)
        field.context.update { $0.text = "a" }
        expect(follow(20))
        field.context.update { $0.text = "ab" }
        expect(follow(30))
        let typed = h.file
        history.group("Named") { h.editor.transact { $0.update(tree.a, as: Box.self) { $0.props.frame.size.height += 30 } } }
        expect(follow(40), "and into what closed it")
        h.editor.endEditing()
        let named = h.file
        h.editor.undo()
        try expectFile(h, typed, "what was named, with what followed it")
        h.editor.undo()
        try expectFile(h, start, "the typing in one step, with what followed it")
        h.editor.redo()
        h.editor.redo()
        try expectFile(h, named, "and all of it again")
    },
    test("a sealed run goes on when it is resumed, in its one step, with what finishes it; not once anything else was committed, undone or saved, nor in an action") {
        let tree = PocketTree()
        let h = try harness(tree.file, [Contributor(id: "stretcher") { $0.service { _ in Stretcher() } }])
        let history = h.editor.undoHistory
        nudge(h, tree.a, to: 10)
        history.seal()
        history.group("Look") {}
        expect(!history.resume("other"))
        expect(history.resume("nudge") && history.resume("nudge"), "also while it is open")
        nudge(h, tree.a, to: 100)
        history.seal()
        expectEqual(width(h, tree.a), 200)
        expect(history.resume("nudge"), "after what finished it, too")
        nudge(h, tree.a, to: 120)
        h.editor.undo()
        try expectFile(h, tree.file, "one step")
        expect(!h.editor.canUndo)
        expect(!history.resume("nudge"), "undone")
        h.editor.redo()
        expectEqual(x(h, tree.a), 120)
        expect(!history.resume("nudge"))

        for (what, happens) in [("committed", { h.editor.transact { $0.update(tree.a, as: Box.self) { $0.props.frame.origin.y += 1 } } }),
                                ("committed on another board", { h.editor.transact(on: tree.pBoard) { $0.update(tree.b, as: Box.self) { $0.props.frame.origin.y += 1 } } }),
                                ("undone and done again", { h.editor.undo(); h.editor.redo() }), ("saved", { history.breakStep() })] as [(String, () -> Void)] {
            nudge(h, tree.a, to: try require(x(h, tree.a)) + 1)
            history.seal()
            happens()
            expect(!history.resume("nudge"), what)
        }
        nudge(h, tree.a, to: 5)
        history.seal()
        history.group("Group") { expect(!history.resume("nudge"), "an action's commits are its own") }
    },
    test("a group goes on with the last one under its key while nothing has been done since: what takes it back leaves no step; with anything done since, a step of its own") {
        let tree = PocketTree()
        let h = try harness(tree.file, [])
        let history = h.editor.undoHistory
        @MainActor func move(to x: CGFloat) { h.editor.transact("Move") { $0.update(tree.a, as: Box.self) { $0.props.frame.origin.x = x } } }
        @MainActor func put(_ x: CGFloat, key: String = "put", named name: String = "Put") { history.group(name, goingOnWith: key) { move(to: x) } }
        move(to: 5)
        let before = h.file
        put(10)
        expectEqual(history.undoName, "Put")
        history.seal()
        history.group("Look") {}
        put(5)
        try expectFile(h, before, "taken back")
        expectEqual(history.undoName, "Move", "the two came to nothing")
        put(10)
        put(20)
        h.editor.undo()
        try expectFile(h, before, "one step")
        h.editor.redo()
        expectEqual(x(h, tree.a), 20)
        // Undone and done again, saved, anything else committed, another key, or inside an action: a step of its own.
        for (what, happens) in [("undone and done again", { h.editor.undo(); h.editor.redo() }), ("saved", { history.breakStep() }), ("committed", { move(to: 30) }),
                                ("another group", { put(40, key: "other") }), ("a run", { nudge(h, tree.a, to: 50); history.seal() })] as [(String, () -> Void)] {
            put(60)
            let made = h.file
            happens()
            let since = h.file
            put(5)
            h.editor.undo()
            try expectFile(h, since, what)
            if since != made { h.editor.undo() }
            try expectFile(h, made, what)
        }
        // Taken back to nothing, and then a step on another board: a group under the key is a step of its own, the other board's still there.
        move(to: 3)
        put(60)
        put(3)
        h.editor.transact(on: tree.pBoard, "Elsewhere") { $0.update(tree.b, as: Box.self) { $0.props.frame.origin.x = 100 } }
        let elsewhere = h.file
        put(60)
        h.editor.undo()
        try expectFile(h, elsewhere, "only its own")
        h.editor.undo()
        expectEqual(h.editor.board, tree.pBoard)
        expect(x(h, tree.b) != 100, "and the other board's is undone after it")
        h.editor.redo()
        h.editor.showBoard(.root)
        put(60)
        history.group("Outer") { put(70) }
        expectEqual(history.undoName, "Outer")
        h.editor.undo()
        expectEqual(x(h, tree.a), 60)
        expect(!history.resume("put"), "and no run")
    },
    test("what a step finishes with may ask for more as it commits, which is in the step too; two that answer each other without end stop, and the step closes") {
        let tree = PocketTree()
        let h = try harness(tree.file, [Contributor(id: "stretcher") { $0.service { _ in Stretcher() } }])
        let stretcher = try require(h.editor.service(Stretcher.self))
        h.editor.undoHistory.group("Push") {
            nudge(h, tree.a, to: 50)
            h.editor.undoHistory.finishing("push on") { [weak editor = h.editor] in
                editor?.transact { $0.update(tree.a, as: Box.self) { $0.props.frame.origin.x = 100 } }
            }
        }
        expectEqual(width(h, tree.a), 200)
        expectEqual(stretcher.boards, [.root])
        h.editor.undo()
        try expectFile(h, tree.file, "one step")

        let answers = Echo()
        for board in [BoardID.root, tree.pBoard] {
            answers.count = 0
            h.editor.transact(on: board) { $0.update(inFile: tree.b, as: Box.self) { $0.props.frame.origin.y += 1 } }
            h.editor.undoHistory.group {
                h.editor.transact { $0.update(tree.a, as: Box.self) { $0.props.frame.origin.y += 1 } }
                answers.ask(h.editor, tree.a)
            }
            expect(answers.count < 10)
            expectEqual(h.editor.undoHistory.openBoard, nil)
        }
    },
    test("a step open on the board shown that reached another finishes before a transaction on that one reads it, so neither writes over the other") {
        let tree = PocketTree()
        let h = try harness(tree.file, [Contributor(id: "stretcher") { $0.service { _ in Stretcher() } }])
        h.editor.transact("Far", coalescing: "far") { $0.update(inFile: tree.b, as: Box.self) { $0.props.frame.origin.x = 100 } }
        expectEqual(width(h, tree.b), 100)
        h.editor.transact(on: tree.pBoard, "Elsewhere") { transaction in
            expectEqual(transaction.document[tree.b]?.box?.width, 200)
            transaction.update(tree.b, as: Box.self) { $0.props.frame.origin.y = 50 }
        }
        expectEqual(h.file.record(tree.b)?.box, CGRect(x: 100, y: 50, width: 200, height: 100))
        h.editor.undo()
        expectEqual(h.file.record(tree.b)?.box, CGRect(x: 100, y: 0, width: 200, height: 100))
        h.editor.undo()
        try expectFile(h, tree.file, "both undone")
    },
    test("undoing a step made on the root, from a board inside it, shows the root first; redoing it from another board does too") {
        let tree = PocketTree()
        let h = try harness(tree.file)
        nudge(h, tree.a, to: 10)
        expect(h.enter(tree.p) && h.enter(tree.q))
        expect(h.editor.canUndo, "the root's step is undone from Q")
        expectEqual(h.editor.undoHistory.undoName, "Nudge")
        let revision = h.editor.revision
        h.editor.undo()
        expectEqual(h.editor.board, .root, "the step's board is shown")
        expectEqual(h.editor.boardPath, [.root])
        expectEqual(x(h, tree.a), 0)
        expect(h.editor.revision > revision)
        expect(!h.editor.canUndo)

        expect(h.enter(tree.p))
        expect(h.editor.canRedo)
        expectEqual(h.editor.undoHistory.redoName, "Nudge")
        h.editor.redo()
        expectEqual(h.editor.board, .root)
        expectEqual(x(h, tree.a), 10)
        expect(!h.editor.canRedo)
        expectEqual(x(h, tree.b), 0, "the board left is as it was")
    },
    test("a switch closes the step under way: an edit on the root, one on P under the same key, and two undos") {
        let tree = PocketTree()
        let h = try harness(tree.file)
        nudge(h, tree.a, to: 10)
        nudge(h, tree.a, to: 20)
        expect(h.enter(tree.p))
        nudge(h, tree.b, to: 30)
        nudge(h, tree.b, to: 40)
        h.editor.undo()
        expectEqual(h.editor.board, tree.pBoard, "P's step is on P: nothing to show")
        expectEqual(x(h, tree.b), 0, "P's run is one step")
        expectEqual(x(h, tree.a), 20, "the root's is another")
        h.editor.undo()
        expectEqual(h.editor.board, .root)
        expectEqual(x(h, tree.a), 0)
        expect(!h.editor.canUndo)

        h.editor.redo()
        expectEqual(h.editor.board, .root)
        expectEqual(x(h, tree.a), 20)
        h.editor.redo()
        expectEqual(h.editor.board, tree.pBoard, "shown for its step")
        expectEqual(x(h, tree.b), 40)
        expect(!h.editor.canRedo)
    },
    test("services hear the switch, then the step; the board shown keeps the camera it was left with") {
        let tree = PocketTree(), log = HeardLog()
        let h = try harness(tree.file, [Contributor(id: "hearing") { r in r.service { _ in Hearing(log: log) } }])
        h.editor.camera = Camera(origin: CGPoint(x: 5, y: 5), zoom: 2)
        nudge(h, tree.a, to: 10)
        expect(h.enter(tree.p))
        h.editor.camera = Camera(origin: CGPoint(x: 70, y: 70), zoom: 1)
        log.events = []
        h.editor.undo()
        expectEqual(log.events, ["will show", "did show", "changed 1"])
        expectEqual(h.editor.camera, Camera(origin: CGPoint(x: 5, y: 5), zoom: 2), "the root's camera, as it was left")
    },
    test("what a board commits as it's left is a step of its own, on it: an undo from there stops at showing the step's board") {
        let tree = PocketTree(), saver = LeavingSaver()
        let h = try harness(tree.file, [Contributor(id: "saver") { r in r.service { _ in saver } }])
        nudge(h, tree.a, to: 10)
        expect(h.enter(tree.p))
        saver.armed = (tree.b, 55)
        h.editor.undo()
        expectEqual(h.editor.board, .root, "shown")
        expectEqual(x(h, tree.a), 10, "but the newest step is now P's save")
        expectEqual(x(h, tree.b), 55)
        expectEqual(h.editor.undoHistory.undoName, "Save")
        h.editor.undo()
        expectEqual(h.editor.board, tree.pBoard)
        expectEqual(x(h, tree.b), 0)
        h.editor.undo()
        expectEqual(h.editor.board, .root)
        expectEqual(x(h, tree.a), 0)
    },
    test("what a board commits as it's left is an edit like any other: a redo from there shows the step's board, and has nothing left to redo") {
        let tree = PocketTree(), saver = LeavingSaver()
        let h = try harness(tree.file, [Contributor(id: "saver") { r in r.service { _ in saver } }])
        nudge(h, tree.a, to: 10, key: "first")
        nudge(h, tree.a, to: 20, key: "second")
        h.editor.undo()
        h.editor.undo()
        expect(h.enter(tree.p))
        saver.armed = (tree.b, 55)
        expect(h.editor.canRedo)
        h.editor.redo()
        expectEqual(h.editor.board, .root, "shown")
        expectEqual(x(h, tree.a), 0, "nothing redone")
        expectEqual(x(h, tree.b), 55, "P's save is the newest step")
        expect(!h.editor.canRedo, "which, as any edit, leaves nothing to redo")
        expectEqual(h.editor.undoHistory.undoName, "Save")
        h.editor.undo()
        expectEqual(h.editor.board, tree.pBoard)
        expectEqual(x(h, tree.b), 0)
    },
    test("while a press runs, no board is shown for a step, so there's nothing to undo or redo") {
        let tree = PocketTree()
        let h = try harness(tree.file)
        nudge(h, tree.a, to: 10)
        expect(h.enter(tree.p))
        h.editor.session = TranslatingSession(ids: [tree.b], from: .zero, in: h.editor)
        expect(!h.editor.canUndo)
        h.editor.undo()
        expectEqual(h.editor.board, tree.pBoard, "nothing shown")
        expectEqual(x(h, tree.a), 10, "nothing undone")
        h.editor.session = nil
        h.editor.undo()
        expectEqual(h.editor.board, .root)
        expectEqual(x(h, tree.a), 0)
    },
    test("putting a file in place forgets every board's steps") {
        let tree = PocketTree()
        let h = try harness(tree.file)
        nudge(h, tree.a, to: 10)
        expect(h.enter(tree.p))
        nudge(h, tree.b, to: 10)
        h.editor.undo()
        h.editor.replaceFile(with: h.file)
        expect(!h.editor.canUndo && !h.editor.canRedo)
        expectEqual(h.editor.board, tree.pBoard, "the board shown stays")
        h.editor.showBoard(.root)
        expect(!h.editor.canUndo, "the root's too")
    },
    test("undoing the deletion of a shape with three levels of boards under it puts every board back, every id; redo takes them again") {
        let deep = Deep()
        let h = try harness(deep.file)
        let before = h.file
        let revisions = deep.boards.map { h.file.revision(of: $0) }
        h.editor.transact("Delete") { $0.delete([deep.p]) }
        let after = h.file
        expectEqual(after.children, [:])
        h.editor.undo()
        expectEqual(h.editor.board, .root)
        try expectFile(h, before, "the file as it was, with one step")
        for id in [deep.b, deep.q, deep.c, deep.r, deep.d] { expect(h.file.board(containing: id) != nil) }
        expectEqual(h.file.board(containing: deep.d), BoardID(owner: deep.r))
        for (board, old) in zip(deep.boards, revisions) { expect(h.file.revision(of: board) > old, "\(board) has a revision it never had") }
        expect(!h.editor.canUndo)
        expect(h.enter(deep.p) && h.enter(deep.q) && h.enter(deep.r), "every board can be shown again")
        expectEqual(h.editor.document.shapes.map(\.id), [deep.d])

        h.editor.redo()
        expectEqual(h.editor.board, .root, "shown for the step")
        try expectFile(h, after, "the boards taken again")
        for id in [deep.b, deep.q, deep.c, deep.r, deep.d] { expectEqual(h.file.board(containing: id), nil) }
        h.editor.undo()
        try expectFile(h, before, "and back once more")
    },
    test("undoing the deletion of a pocket on a board three levels down puts its board back, from the root") {
        let deep = Deep()
        let h = try harness(deep.file)
        let before = h.file
        expect(h.enter(deep.p) && h.enter(deep.q))
        h.editor.transact("Delete") { $0.delete([deep.r]) }
        expectEqual(h.file.children[deep.r], nil)
        h.editor.showBoard(.root)
        h.editor.undo()
        expectEqual(h.editor.board, BoardID(owner: deep.q))
        expectEqual(h.editor.boardPath, [.root, BoardID(owner: deep.p), BoardID(owner: deep.q)])
        try expectFile(h, before, "R and its board")
    },
    test("undoing a shape put in with its boards (a paste) takes the boards out; redo brings them back, the same ids") {
        let tree = PocketTree()
        let h = try harness(tree.file)
        let before = h.file
        let n = ShapeID(), inside = ShapeID(), m = ShapeID(), deeper = ShapeID()
        h.editor.transact("Paste") {
            $0.insert(pocket(n, CGRect(x: 500, y: 0, width: 100, height: 100)),
                      contents: [n: board(box(inside), pocket(m)), m: board(box(deeper))])
        }
        let after = h.file
        expectEqual(h.file.board(containing: deeper), BoardID(owner: m))
        expect(h.enter(tree.p))
        h.editor.undo()
        expectEqual(h.editor.board, .root)
        try expectFile(h, before, "no pocket, and no board left without its owner")
        for id in [n, inside, m, deeper] { expectEqual(h.file.board(containing: id), nil) }
        h.editor.redo()
        try expectFile(h, after, "the pocket, and its boards")
        expectEqual(h.file.board(containing: deeper), BoardID(owner: m))
        expect(h.enter(n) && h.enter(m))
        expectEqual(h.editor.document.shapes.map(\.id), [deeper])
    },
    test("undoing a paste forgets the camera its boards were left with: redone, a board is shown as on a first visit") {
        let tree = PocketTree()
        let h = try harness(tree.file)
        h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
        let n = ShapeID()
        h.editor.transact("Paste") {
            $0.insert(pocket(n, CGRect(x: 500, y: 0, width: 100, height: 100)),
                      contents: [n: board(box(ShapeID(), CGRect(x: 40, y: 40, width: 300, height: 200)))])
        }
        expect(h.enter(n))
        let firstVisit = h.editor.camera
        h.editor.camera = Camera(origin: CGPoint(x: -250, y: 120), zoom: 3)
        h.editor.showBoard(.root)
        expectEqual(h.editor.boardCameras[BoardID(owner: n)], Camera(origin: CGPoint(x: -250, y: 120), zoom: 3))
        h.editor.undo()
        expectEqual(h.editor.boardCameras[BoardID(owner: n)], nil, "gone with its board")
        h.editor.redo()
        expect(h.enter(n))
        expectEqual(h.editor.camera, firstVisit, "fitted, not the camera it was left with before the undo")
    },
    test("a shape one transaction takes off its board and puts in with another's board goes back, and comes again") {
        let tree = PocketTree()
        let h = try harness(tree.file)
        let before = h.file
        let n = ShapeID()
        h.editor.transact("Pocket It") { tx in
            let a = tx.document[tree.a]!
            tx.delete([tree.a])
            tx.insert(pocket(n, CGRect(x: 500, y: 0, width: 100, height: 100)), contents: [n: board(a)])
        }
        let after = h.file
        expectEqual(h.file.board(containing: tree.a), BoardID(owner: n))
        h.editor.undo()
        try expectFile(h, before, "A back on the root")
        expectEqual(h.file.board(containing: tree.a), .root)
        h.editor.redo()
        try expectFile(h, after, "A in the new pocket")
    },
    test("a step that changes a board gives it a new revision: what was kept of it isn't taken back, what wasn't changed is") {
        let deep = Deep()
        let h = try harness(deep.file)
        let pBoard = BoardID(owner: deep.p)
        expect(h.enter(deep.p))
        let kept = h.editor.damageMark
        h.editor.showBoard(.root)
        expect(h.enter(deep.p))
        expect(h.editor.isCurrent(kept), "unchanged: P's index is taken back")
        h.editor.showBoard(.root)
        var stash = BoardStash<String>()
        stash.keep("P as it was", for: pBoard, in: h.editor)
        let revision = h.file.revision(of: pBoard), rootRevision = h.file.revision(of: .root)

        h.editor.transact("Delete") { $0.delete([deep.p]) }
        h.editor.undo()
        expect(h.file.revision(of: pBoard) > revision, "put back: a new revision")
        expect(h.file.revision(of: .root) > rootRevision, "the board shown too")
        expectEqual(stash.take(for: pBoard, in: h.editor), nil, "what was kept of P isn't taken for it")
        expect(h.enter(deep.p))
        expect(!h.editor.isCurrent(kept), "P's index is worked out afresh")
        expectEqual(h.editor.document.shapes.map(\.id), [deep.b, deep.q])
        expectEqual(h.editor.shape(at: CGPoint(x: 50, y: 50)), deep.q, "and hit testing finds its shapes")

        let now = h.file.revision(of: pBoard), qRevision = h.file.revision(of: BoardID(owner: deep.q))
        h.editor.showBoard(.root)
        h.editor.redo()
        expect(h.file.revision(of: pBoard) > now)
        h.editor.undo()
        expect(h.file.revision(of: BoardID(owner: deep.q)) > qRevision, "every board it reached")
    },
    test("an action's commits on one board that isn't shown, one after another, are one step there") {
        let tree = PocketTree()
        let h = try harness(tree.file)
        var heard: [UndoEvent] = []
        h.editor.undoHistory.didChange = { heard.append($0) }
        @MainActor func move(_ id: ShapeID, to x: CGFloat, on board: BoardID) {
            h.editor.transact(on: board, "Move") { $0.update(id, as: Box.self) { $0.props.frame.origin.x = x } }
        }
        let before = h.file
        h.editor.undoHistory.group("Place") {
            move(tree.b, to: 10, on: tree.pBoard)
            move(tree.b, to: 20, on: tree.pBoard)
        }
        let after = h.file
        expectEqual(heard, [.began, .closed, .closed])
        h.editor.undo()
        try expectFile(h, before, "one undo takes back both")
        expect(!h.editor.canUndo)
        h.editor.redo()
        try expectFile(h, after, "one redo puts both back")
        h.editor.showBoard(.root)

        h.editor.undoHistory.group("Place") {
            move(tree.b, to: 30, on: tree.pBoard)
            move(tree.c, to: 30, on: tree.qBoard)
            move(tree.b, to: 40, on: tree.pBoard)
        }
        h.editor.undo()
        expectEqual([x(h, tree.b), x(h, tree.c)], [30, 30], "another board's between them: a step each")
        h.editor.undo()
        h.editor.undo()
        try expectFile(h, after, "and each comes back as it was")
        h.editor.showBoard(.root)

        move(tree.b, to: 50, on: tree.pBoard)
        move(tree.b, to: 60, on: tree.pBoard)
        h.editor.undo()
        expectEqual(x(h, tree.b), 50, "with no action under way, a step each")
        h.editor.undo()
        h.editor.showBoard(.root)

        heard = []
        h.editor.undoHistory.group("Place") {
            move(tree.b, to: 70, on: tree.pBoard)
            move(tree.b, to: 20, on: tree.pBoard)
        }
        expectEqual(heard, [.began, .closed, .discarded], "and one that comes to nothing is none")
        try expectFile(h, after, "as it was")
    },
])
