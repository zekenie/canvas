@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import TestKit

// Cards something outside the file keeps (a calendar's meetings), which the core knows by two things: a read-only rule that holds
// the shape and leaves the board it owns open (`readOnlyShapes(leavingBoardsOpen:)`), and commits from outside the file
// (`fromOutside(_:)`), which write such shapes, are no undo step and no edit, and are taken into the steps there are.

private let unit = CGRect(x: 0, y: 0, width: 100, height: 100)

private func box(_ id: ShapeID = ShapeID(), _ frame: CGRect = unit) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, Box(frame))) }
private func board(_ records: AnyShapeRecord...) -> CanvasDocument { CanvasDocument(shapes: records) }
/// A pocket the outside keeps (`Kept`), with a board of its own.
private func kept(_ id: ShapeID, _ frame: CGRect = unit, frozen: Bool = false) -> AnyShapeRecord {
    var record = AnyShapeRecord(ShapeRecord(id: id, Pocket(frame)))
    record[Kept.self] = true
    if frozen { record[Frozen.self] = true }
    return record
}

/// A flag that says the outside keeps the shape: held itself, its board open.
private enum Kept {}
extension Kept: ShapeProperty {
    static let key: PropertyKey = "kept"
    static var defaultValue: Bool? { nil }
}

@MainActor private let keeping = Contributor(id: "keeping") { r in
    r.declare(Kept.self)
    r.optInEveryShape(to: Kept.self)
    r.readOnlyShapes(leavingBoardsOpen: true) { $0[Kept.self] == true }
}

/// A root with a kept pocket M (a meeting) and a box A; M's board has a box N (a note) and an ordinary pocket P; P's has a box C.
private struct Day {
    let m = ShapeID(), a = ShapeID(), n = ShapeID(), p = ShapeID(), c = ShapeID()
    var mBoard: BoardID { BoardID(owner: m) }
    var pBoard: BoardID { BoardID(owner: p) }
    /// `far`: another pocket, on the root, with nothing on its board.
    func file(frozen: Bool = false, far: ShapeID? = nil) -> CanvasFile {
        let more = far.map { [AnyShapeRecord(ShapeRecord(id: $0, Pocket(unit.offsetBy(dx: 900, dy: 0))))] } ?? []
        return CanvasFile(root: CanvasDocument(shapes: [kept(m, frozen: frozen), box(a, unit.offsetBy(dx: 300, dy: 0))] + more),
                   children: [m: board(box(n), AnyShapeRecord(ShapeRecord(id: p, Pocket(unit.offsetBy(dx: 200, dy: 0))))), p: board(box(c))])
    }
}

@MainActor private func harness(_ file: CanvasFile, _ refusals: RefusalLog = RefusalLog(), _ more: [any CanvasPlugin] = []) throws -> EditorHarness {
    try EditorHarness(plugins: [FixturesPlugin(), PocketsPlugin(), LinksPlugin(), FreezingPlugin(log: refusals), keeping] + more, file: file)
}

@MainActor private func x(_ h: EditorHarness, _ id: ShapeID) -> CGFloat? { h.file.record(id)?.box?.minX }

/// Puts a shape at an x, on whichever board it is.
@MainActor private func place(_ h: EditorHarness, _ id: ShapeID, at x: CGFloat) {
    h.editor.transact(on: h.file.board(containing: id)!, "Move") { $0.update(id) { $0.box?.origin.x = x } }
}

@MainActor private func note(_ h: EditorHarness, _ id: ShapeID = ShapeID(), on board: BoardID = .root, at x: CGFloat = 500) -> ShapeID {
    h.editor.transact(on: board, "Add Note") { $0.insert(box(id, unit.offsetBy(dx: x, dy: 0))) }
    return id
}

/// A root with two kept days and somebody's own pocket; Monday has a card X that is somebody's to move (a meeting off the calendar), whose
/// board has a kept box (what the calendar says) and a note.
private struct Week {
    enum Day: CaseIterable { case monday, wednesday }
    static let monday = Day.monday, wednesday = Day.wednesday
    let days = [Day.monday: ShapeID(), .wednesday: ShapeID()]
    let other = ShapeID(), x = ShapeID(), details = ShapeID(), note = ShapeID()
    var xBoard: BoardID { BoardID(owner: x) }
    var elsewhere: BoardID { BoardID(owner: other) }
    func day(_ day: Day) -> BoardID { BoardID(owner: days[day]!) }
    func file(empty: ShapeID? = nil) -> CanvasFile {
        func pocket(_ id: ShapeID, _ x: CGFloat) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, Pocket(unit.offsetBy(dx: x, dy: 0)))) }
        return CanvasFile(root: CanvasDocument(shapes: [kept(days[.monday]!), kept(days[.wednesday]!, unit.offsetBy(dx: 200, dy: 0)), pocket(other, 400)] + (empty.map { [pocket($0, 600)] } ?? [])),
                          children: [days[.monday]!: board(pocket(x, 0)), x: board(kept(details), box(note, unit.offsetBy(dx: 0, dy: 200)))])
    }
    @MainActor func show(_ board: BoardID, in h: EditorHarness) { expect(h.editor.showBoard(board)) }
}

/// Somebody at work on a file while something outside it keeps cards in it, from a seed.
@MainActor private struct Life {
    let h: EditorHarness
    var random: Random
    /// How many steps are undone and not redone.
    var redone = 0
    /// The cards the outside brings, on and off, under ids of its own.
    let cards = (0..<3).map { _ in ShapeID() }

    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    init(seed: UInt64, h: EditorHarness) { (self.h, random) = (h, Random(state: seed)) }

    private mutating func chance(_ n: Int) -> Bool { Int.random(in: 0..<n, using: &random) == 0 }
    private var showable: [BoardID] { h.file.showableBoards(boardOwningKinds: [Pocket.kind]) + h.file.everyBoard.flatMap { h.file[$0].shapes.filter { $0.kind == Pocket.kind && h.file[BoardID(owner: $0.id)].shapes.isEmpty }.map { BoardID(owner: $0.id) } } }
    private mutating func aBoard() -> BoardID { showable.sorted { $0.description < $1.description }.randomElement(using: &random)! }
    private mutating func aShape(on board: BoardID) -> ShapeID? { h.file[board].shapes.map(\.id).randomElement(using: &random) }
    private mutating func aFrame() -> CGRect { unit.offsetBy(dx: CGFloat(Int.random(in: 0..<20, using: &random) * 50), dy: CGFloat(Int.random(in: 0..<20, using: &random) * 50)) }

    mutating func step() {
        switch Int.random(in: 0..<12, using: &random) {
        case 0, 1: outside()
        case 2: if h.editor.undo() != nil { redone += 1 }
        case 3: if h.editor.redo() != nil { redone -= 1 }
        case 4: _ = h.editor.showBoard(aBoard())
        default: somebody()
        }
    }

    private mutating func somebody() {
        let there = chance(4) ? aBoard() : h.editor.board, to = aBoard(), id = aShape(on: there), other = aShape(on: there), frame = aFrame(), new = ShapeID()
        let what = Int.random(in: 0..<7, using: &random), key = chance(3) ? "field" : nil
        func change(_ transaction: inout Transaction) {
            switch what {
            case 0: transaction.insert(box(new, frame))
            case 1: transaction.insert(AnyShapeRecord(ShapeRecord(id: new, Pocket(frame))))
            case 2: if let id { transaction.delete([id]) }
            case 3, 4: if let id, to != there, h.file.path(to: to)?.contains(BoardID(owner: id)) == false { transaction.move([id], to: to) }
            case 5: if let id, let other, id != other, h.file.record(id)?.kind != Link.kind, h.file.record(other)?.kind != Link.kind {
                transaction.insert(AnyShapeRecord(ShapeRecord(id: new, Link(from: id, to: other))))
            }
            default: if let id { transaction.update(id) { $0.box?.origin = frame.origin } }
            }
        }
        let undone = h.editor.canRedo
        if there == h.editor.board { h.editor.transact("Do", coalescing: what > 5 ? key : nil) { change(&$0) } } else { h.editor.transact(on: there, "Do") { change(&$0) } }
        if undone, !h.editor.canRedo { redone = 0 }
    }

    private mutating func outside() {
        guard h.editor.canTakeFromOutside else { return }
        let card = cards.randomElement(using: &random)!, days = h.file[.root].shapes.filter { $0[Kept.self] == true }.map { BoardID(owner: $0.id) }
        let day = days.randomElement(using: &random)!, frame = aFrame(), isKept = !chance(3), details = ShapeID(), what = Int.random(in: 0..<3, using: &random)
        let boardOfCard = BoardID(owner: card), used = h.editor.undoHistory.needsBoard(of: card) || h.editor.boardPath.contains(boardOfCard)
        h.editor.fromOutside {
            guard let held = h.file.board(containing: card) else {
                h.editor.transact(on: day) { $0.insert(kept(card, frame)) }
                if h.file[boardOfCard].shapes.isEmpty { h.editor.transact(on: boardOfCard) { $0.insert(kept(details)) } }
                return
            }
            switch what {
            case 0 where held != day: h.editor.transact(on: held) { $0.move([card], to: day) }
            case 1 where !used: h.editor.transact(on: held) { $0.delete([card]) }
            default: h.editor.transact(on: held) { $0.update(card) { record in
                record.box?.origin = frame.origin
                record[Kept.self] = isKept ? true : nil
            } }
            }
        }
    }

    /// Every board is under the root, by shapes that are there; and nothing is bound across boards.
    func expectWhole(_ when: String) throws {
        let file = h.file
        for board in file.everyBoard {
            guard file.path(to: board) != nil else { throw Lost(what: "\(board) is under nothing, \(when)") }
            for record in file[board].shapes {
                guard file.board(containing: record.id) == board else { throw Lost(what: "\(record.id) is on \(board) and elsewhere, \(when)") }
                guard let link = record.typed(as: Link.self)?.props else { continue }
                for end in [link.from, link.to].compactMap({ $0 }) where file[board][end] == nil { throw Lost(what: "a link on \(board) is bound to \(end), not there, \(when)") }
            }
        }
    }

    struct Lost: Error, CustomStringConvertible {
        let what: String
        var description: String { what }
    }
}

@MainActor let fromOutsideTests = Suite("Cards kept from outside the file", [
    test("a rule that leaves boards open holds the shape itself, and nothing on its board, at any depth") {
        let day = Day(), log = RefusalLog(), h = try harness(day.file(), log)
        expect(h.editor.isReadOnly(inFile: day.m))
        expect(!h.editor.isReadOnly(board: day.mBoard) && !h.editor.isReadOnly(board: day.pBoard))
        expect(!h.editor.isReadOnly(inFile: day.n) && !h.editor.isReadOnly(inFile: day.c))
        place(h, day.m, at: 40)
        expectEqual(x(h, day.m), 0)
        expectEqual(log.refusals, [[day.m]])
        h.editor.transact { $0.delete([day.m]) }
        expect(h.file.record(day.m) != nil, "nor deleted")
        expect(!h.editor.canUndo, "a refused change is no step")
        place(h, day.n, at: 40)
        place(h, day.c, at: 40)
        expectEqual([x(h, day.n), x(h, day.c)], [40, 40])
        expect(h.editor.showBoard(day.mBoard))
        expect(!h.editor.isBoardReadOnly)
        h.editor.transact { $0.insert(box()) }
        expectEqual(h.editor.document.shapes.count, 3)
    },

    test("things move onto and off an open board, and one that is locked as well is closed") {
        let day = Day(), h = try harness(day.file())
        h.editor.transact("Put In") { $0.move([day.a], to: day.mBoard) }
        expectEqual(h.file.board(containing: day.a), day.mBoard)
        let locked = try harness(day.file(frozen: true))
        expect(locked.editor.isReadOnly(board: day.mBoard), "a locked card is held whole")
        locked.editor.transact("Put In") { $0.move([day.a], to: day.mBoard) }
        expectEqual(locked.file.board(containing: day.a), .root)
    },

    test("a shape is deleted over a kept card on its board, and not over a locked one") {
        let outer = ShapeID(), day = Day()
        func file(frozen: Bool) -> CanvasFile {
            CanvasFile(root: board(AnyShapeRecord(ShapeRecord(id: outer, Pocket(unit)))), children: [outer: board(kept(day.m, frozen: frozen)), day.m: board(box(day.n))])
        }
        let h = try harness(file(frozen: false))
        h.editor.transact { $0.delete([outer]) }
        expect(h.file[.root].shapes.isEmpty)
        let locked = try harness(file(frozen: true))
        locked.editor.transact { $0.delete([outer]) }
        expect(locked.file.record(outer) != nil)
    },

    test("what comes from outside writes a kept card, is no step and no edit, and leaves a locked one") {
        let day = Day(), log = RefusalLog(), h = try harness(day.file(), log)
        var events: [UndoEvent] = []
        h.editor.undoHistory.didChange = { events.append($0) }
        h.editor.fromOutside { place(h, day.m, at: 40) }
        expectEqual(x(h, day.m), 40)
        expect(!h.editor.canUndo && events.isEmpty)
        expect(log.refusals.isEmpty)
        let locked = try harness(day.file(frozen: true), log)
        locked.editor.fromOutside { place(locked, day.m, at: 40) }
        expectEqual(x(locked, day.m), 0)
        expectEqual(log.refusals, [[day.m]])
        locked.editor.fromOutside { place(locked, day.n, at: 40) }
        expectEqual(x(locked, day.n), 0, "nor what is on its board")
    },

    test("one worth saving says so once, and only where it wrote something") {
        let day = Day(), h = try harness(day.file())
        var events: [UndoEvent] = []
        h.editor.undoHistory.didChange = { events.append($0) }
        h.editor.fromOutside(worthSaving: true) {}
        expectEqual(events, [])
        h.editor.fromOutside(worthSaving: true) {
            place(h, day.m, at: 40)
            place(h, day.n, at: 40)
        }
        expectEqual(events, [.cameFromOutside])
        expect(!h.editor.canUndo)
    },

    test("what joins the newest step after a commit from outside leaves what that wrote, when the step is undone") {
        let h = try harness(Day().file()), a = ShapeID(), b = ShapeID()
        h.editor.transact { $0.insert(box(a)); $0.insert(box(b)) }
        h.editor.transact("Move") { $0.update(a) { $0.box?.origin.x = 40 } }
        h.editor.fromOutside { h.editor.transact { $0.update(a) { $0.box?.size.width = 77 } } }
        expect(h.editor.undoHistory.joiningNewest { h.editor.byItself { h.editor.transact { $0.update(b) { $0.box?.origin.x = 40 } } } })
        h.editor.undo()
        expectEqual([x(h, a), x(h, b)], [0, 0])
        expectEqual(h.file.record(a)?.box?.width, 77)
    },

    test("the way back from a board follows its owner to another board") {
        let day = Day(), other = ShapeID(), h = try harness(day.file(far: other))
        expect(h.editor.showBoard(day.pBoard))
        h.editor.fromOutside { h.editor.transact { transaction in expect(transaction.move([day.m], from: .root, to: BoardID(owner: other))) } }
        expectEqual(h.editor.board, day.pBoard)
        expectEqual(h.editor.boardPath, [.root, BoardID(owner: other), day.mBoard, day.pBoard])
        h.editor.fromOutside { h.editor.transact { transaction in expect(transaction.move([day.m], from: BoardID(owner: other), to: .root)) } }
        expectEqual(h.editor.boardPath, [.root, day.mBoard, day.pBoard])
    },

    test("its commits say so, on the board shown and on another, and an ordinary one doesn't") {
        let heard = Heard(), day = Day()
        let h = try harness(day.file(), RefusalLog(), [Contributor(id: "hearing") { r in r.service { _ in Hearing(heard: heard) } }])
        h.editor.fromOutside {
            place(h, day.m, at: 40)
            h.editor.transact(on: day.mBoard) { $0.update(day.n) { $0.box?.origin.x = 5 } }
        }
        _ = note(h)
        expectEqual(heard.outside, [true, true, false])
    },

    test("undo and redo take back and do again only what was done, over what came meanwhile") {
        let day = Day(), h = try harness(day.file())
        let written = note(h)
        place(h, day.a, at: 350)
        h.editor.undo()
        // The meeting moves while there is a step to undo and one to redo.
        h.editor.fromOutside { place(h, day.m, at: 40) }
        expect(h.editor.canUndo && h.editor.canRedo)
        h.editor.redo()
        expectEqual([x(h, day.a), x(h, day.m)], [350, 40])
        h.editor.undo()
        h.editor.undo()
        expectEqual([x(h, day.a), x(h, day.m), x(h, written)], [300, 40, nil])
        h.editor.redo()
        h.editor.redo()
        expectEqual([x(h, day.a), x(h, day.m), x(h, written)], [350, 40, 500])
    },

    test("a step that reached another board whole holds what came there from outside on both sides") {
        let day = Day(), other = ShapeID(), h = try harness(day.file())
        // Taken onto the meeting's board, whole in the step; then a card comes there, and one there moves.
        h.editor.transact("Put In") { $0.move([day.a], to: day.mBoard) }
        h.editor.fromOutside {
            h.editor.transact(on: day.mBoard) { transaction in
                transaction.insert(kept(other, unit.offsetBy(dx: 0, dy: 300)))
                transaction.update(day.n) { $0.box?.origin.y = 700 }
            }
        }
        h.editor.undo()
        expectEqual(h.file.board(containing: day.a), .root)
        expectEqual(h.file.board(containing: other), day.mBoard)
        expectEqual(h.file.record(day.n)?.box?.minY, 700)
        h.editor.redo()
        expectEqual(h.file.board(containing: day.a), day.mBoard)
        expectEqual(h.file.board(containing: other), day.mBoard)
        expectEqual(h.file.record(day.n)?.box?.minY, 700)
    },

    test("a card that goes, or changes boards, takes nothing of a step's along: what was bound to it lets go, in the steps too") {
        let far = ShapeID(), day = Day()
        let h = try harness(day.file(far: far))
        let link = ShapeID()
        h.editor.transact("Link") { $0.insert(AnyShapeRecord(ShapeRecord(id: link, Link(from: day.a, to: day.m)))) }
        h.editor.transact("Delete Link") { $0.delete([link]) }
        h.editor.fromOutside { h.editor.transact { $0.move([day.m], to: BoardID(owner: far)) } }
        expectEqual(h.file.board(containing: day.m), BoardID(owner: far))
        expectEqual(h.file.board(containing: day.n), day.mBoard, "its board goes with it")
        h.editor.undo()
        expectEqual(h.file.record(link)?.typed(as: Link.self)?.props, Link(from: day.a, to: nil), "put back let go of the card that left")
        h.editor.undo()
        expect(h.file.record(link) == nil)
        h.editor.redo()
        expectEqual(h.file.record(link)?.typed(as: Link.self)?.props, Link(from: day.a, to: nil))
    },

    test("a link that goes along with its card lets go, in the steps too, of what was at its other end and stays") {
        let far = ShapeID(), day = Day(), link = ShapeID()
        @MainActor func bound(_ h: EditorHarness) -> Link? { h.file.record(link)?.typed(as: Link.self)?.props }
        // A was deleted, so the link was to the card alone as it went.
        let deleted = try harness(day.file(far: far))
        deleted.editor.transact("Link") { $0.insert(AnyShapeRecord(ShapeRecord(id: link, Link(from: day.a, to: day.m)))) }
        deleted.editor.transact("Delete") { $0.delete([day.a]) }
        deleted.editor.fromOutside { deleted.editor.transact { $0.move([day.m], to: BoardID(owner: far)) } }
        expectEqual(deleted.file.board(containing: link), BoardID(owner: far))
        deleted.editor.undo()
        expectEqual(deleted.file.board(containing: day.a), .root)
        expectEqual(bound(deleted), Link(from: nil, to: day.m))
        deleted.editor.redo()
        expectEqual(bound(deleted), Link(from: nil, to: day.m))
        // It was drawn on to A, and that undone.
        let undone = try harness(day.file(far: far))
        undone.editor.transact("Link") { $0.insert(AnyShapeRecord(ShapeRecord(id: link, Link(from: nil, to: day.m)))) }
        undone.editor.transact("Bind") { $0.update(link) { $0.modify(as: Link.self) { $0.props.from = day.a } } }
        undone.editor.undo()
        undone.editor.fromOutside { undone.editor.transact { $0.move([day.m], to: BoardID(owner: far)) } }
        undone.editor.redo()
        expectEqual(bound(undone), Link(from: nil, to: day.m))
        expectEqual(undone.file.board(containing: link), BoardID(owner: far))
    },
    test("a link drawn to a card that then moves off is still what its step made") {
        let far = ShapeID(), day = Day()
        let h = try harness(day.file(far: far))
        let link = ShapeID()
        h.editor.transact("Link") { $0.insert(AnyShapeRecord(ShapeRecord(id: link, Link(from: day.a, to: day.m)))) }
        h.editor.fromOutside { h.editor.transact { $0.move([day.m], to: BoardID(owner: far)) } }
        expectEqual(h.file.record(link)?.typed(as: Link.self)?.props, Link(from: day.a, to: nil))
        h.editor.undo()
        expect(h.file.record(link) == nil, "undoing takes the link away")
        h.editor.redo()
        expectEqual(h.file.record(link)?.typed(as: Link.self)?.props, Link(from: day.a, to: nil))
    },

    test("a card whose board a step was made on, or reached, isn't taken out from under it") {
        let day = Day(), h = try harness(day.file())
        expect(!h.editor.undoHistory.needsBoard(of: day.m))
        _ = note(h, on: day.mBoard)
        expect(h.editor.undoHistory.needsBoard(of: day.m))
        h.editor.fromOutside { h.editor.transact { $0.delete([day.m]) } }
        expect(h.file.record(day.m) != nil)
        h.editor.undo()
        expect(h.editor.undoHistory.needsBoard(of: day.m), "it could be done again")
        let bare = try harness(day.file())
        bare.editor.fromOutside { bare.editor.transact { $0.delete([day.m]) } }
        expect(bare.file.record(day.m) == nil && bare.file.record(day.c) == nil)
        expect(!bare.editor.canUndo)
    },

    test("it waits for a press, an action and a held key, and what it finishes with is from outside too") {
        let day = Day(), h = try harness(day.file())
        expect(h.editor.canTakeFromOutside)
        h.editor.undoHistory.group("Several") { expect(!h.editor.canTakeFromOutside) }
        h.editor.transact { _ in expect(!h.editor.canTakeFromOutside) }
        var finished = 0
        h.editor.fromOutside {
            place(h, day.m, at: 40)
            expect(h.editor.undoHistory.finishing("after") {
                finished += 1
                place(h, day.m, at: 60)
            })
            expectEqual(finished, 0)
        }
        expectEqual(finished, 1)
        expectEqual(x(h, day.m), 60)
        expect(!h.editor.canUndo)
    },

    test("typing under way keeps its step, and what came meanwhile stays as the typing is undone") {
        let day = Day(), h = try harness(day.file())
        let key = "field"
        h.editor.transact("Edit", coalescing: key) { $0.update(day.a) { $0.box?.origin.x = 310 } }
        h.editor.fromOutside { place(h, day.m, at: 40) }
        h.editor.transact("Edit", coalescing: key) { $0.update(day.a) { $0.box?.origin.x = 320 } }
        h.editor.undo()
        expectEqual([x(h, day.a), x(h, day.m)], [300, 40])
        expect(!h.editor.canUndo, "one step")
    },

    test("a shape of somebody's that the outside moves along keeps what was done to it: undo and redo still take it back and do it again") {
        let day = Day(), h = try harness(day.file())
        // Two moves of A, then the outside sets it further along, as a card in a slot goes over for a meeting that moved.
        place(h, day.a, at: 310)
        place(h, day.a, at: 320)
        h.editor.fromOutside { place(h, day.a, at: 330) }
        h.editor.undo()
        expectEqual(x(h, day.a), 310)
        h.editor.undo()
        expectEqual(x(h, day.a), 300)
        h.editor.redo()
        h.editor.redo()
        expectEqual(x(h, day.a), 330, "where it was done, it is where the outside has it")
        // What the step didn't change is the outside's on both sides.
        h.editor.transact("Lower") { $0.update(day.a) { $0.box?.origin.y = 50 } }
        h.editor.fromOutside { place(h, day.a, at: 340) }
        h.editor.undo()
        expectEqual([x(h, day.a), h.file.record(day.a)?.box?.minY], [340, 0])
        h.editor.redo()
        expectEqual([x(h, day.a), h.file.record(day.a)?.box?.minY], [340, 50])
    },

    test("a step the outside left nothing of goes") {
        let day = Day(), h = try harness(day.file())
        place(h, day.a, at: 350)
        h.editor.fromOutside { place(h, day.a, at: 300) }
        expect(!h.editor.canUndo && !h.editor.canRedo)
    },

    test("a card that goes to another board with the board shown under it takes the path along") {
        let far = ShapeID(), day = Day(), h = try harness(day.file(far: far))
        expect(h.editor.showBoard(day.mBoard) && h.editor.showBoard(day.pBoard))
        h.editor.fromOutside { h.editor.transact(on: .root) { $0.move([day.m], to: BoardID(owner: far)) } }
        expectEqual(h.file.board(containing: day.m), BoardID(owner: far))
        expectEqual(h.editor.boardPath, [.root, BoardID(owner: far), day.mBoard, day.pBoard])
    },

    test("a card isn't taken out from under a step made on a board under its own") {
        let day = Day(), h = try harness(day.file())
        _ = note(h, on: day.pBoard)
        expect(h.editor.undoHistory.needsBoard(of: day.m))
    },

    test("a state kept to put back takes in what came from outside, so putting it back leaves the cards where the outside has them") {
        let day = Day(), far = ShapeID(), new = ShapeID(), held = KeptState()
        let h = try harness(day.file(far: far), RefusalLog(), [Contributor(id: "keeper") { r in r.service { _ in Keeper(kept: held) } }])
        held.state = h.editor.fileState()
        place(h, day.a, at: 350)
        let mine = ShapeID()
        h.editor.transact { $0.insert(box(mine, unit.offsetBy(dx: 600, dy: 0))) }
        h.editor.fromOutside {
            place(h, mine, at: 620)
            h.editor.transact { $0.move([day.m], to: BoardID(owner: far)) }
            h.editor.transact { $0.insert(kept(new, unit.offsetBy(dx: 0, dy: 300))) }
        }
        expect(h.editor.restore(try require(held.state), named: "Back"))
        expectEqual(x(h, day.a), 300, "what somebody did is taken back")
        expectEqual(h.file.board(containing: day.m), BoardID(owner: far))
        expectEqual(h.file.board(containing: day.n), day.mBoard)
        expect(h.file.record(new) != nil, "a card the outside made stays")
        expect(h.file.record(mine) == nil, "one somebody made since is taken back, moved along or not")
        // One it takes out of the file, with its board, stays out.
        let bare = try harness(day.file(), RefusalLog(), [Contributor(id: "keeper") { r in r.service { _ in Keeper(kept: held) } }])
        held.state = bare.editor.fileState()
        place(bare, day.a, at: 350)
        bare.editor.fromOutside { bare.editor.transact { $0.delete([day.m]) } }
        expect(bare.editor.restore(try require(held.state), named: "Back"))
        expect(bare.file.record(day.m) == nil && bare.file.record(day.n) == nil && bare.file.record(day.c) == nil)
        expectEqual(x(bare, day.a), 300)
    },

    test("a card somebody took away that the outside brings back, there or on another day, is there whatever is undone, and its board's notes come and go") {
        for day in [Week.monday, Week.wednesday] {
            let week = Week(), h = try harness(week.file())
            week.show(week.day(.monday), in: h)
            h.editor.transact("Delete") { $0.delete([week.x]) }
            expect(h.file.record(week.x) == nil && h.file.record(week.note) == nil)
            h.editor.fromOutside {
                h.editor.transact(on: week.day(day)) { $0.insert(kept(week.x)) }
                h.editor.transact(on: week.xBoard) { $0.insert(kept(week.details)) }
            }
            h.editor.undo()
            expectEqual(h.file.board(containing: week.x), week.day(day))
            expectEqual(Set(h.file[week.xBoard].shapes.map(\.id)), [week.details, week.note], "the note is back on it")
            h.editor.redo()
            expectEqual(h.file.board(containing: week.x), week.day(day), "the outside's to take away now")
            expectEqual(h.file[week.xBoard].shapes.map(\.id), [week.details])
        }
    },

    test("a card somebody moved that the outside then takes to a day is there whichever way the move goes, done or undone") {
        for isUndone in [false, true] {
            let week = Week(), h = try harness(week.file())
            week.show(week.day(.monday), in: h)
            h.editor.transact("Move") { $0.move([week.x], to: week.elsewhere) }
            expectEqual(h.file.board(containing: week.x), week.elsewhere)
            if isUndone { h.editor.undo() }
            let from = try require(h.file.board(containing: week.x))
            h.editor.fromOutside { h.editor.transact(on: from) { $0.move([week.x], to: week.day(.wednesday)) } }
            for _ in 0..<2 {
                h.editor.undo()
                expectEqual(h.file.board(containing: week.x), week.day(.wednesday))
                h.editor.redo()
                expectEqual(h.file.board(containing: week.x), week.day(.wednesday))
            }
            expect(h.file.record(week.note) != nil)
        }
    },

    test("a card whose deletion was undone, then taken to another day by the outside, is deleted there with its board as the deletion is done again") {
        let week = Week(), h = try harness(week.file())
        week.show(week.day(.monday), in: h)
        h.editor.transact("Delete") { $0.delete([week.x]) }
        h.editor.undo()
        h.editor.fromOutside { h.editor.transact(on: week.day(.monday)) { $0.move([week.x], to: week.day(.wednesday)) } }
        h.editor.redo()
        expect(h.file.record(week.x) == nil && h.file.record(week.note) == nil, "gone, and nothing of it left without it")
        h.editor.undo()
        expectEqual(h.file.board(containing: week.x), week.day(.wednesday))
        expectEqual(h.file.board(containing: week.note), week.xBoard)
    },

    test("what the outside writes of a card on a board somebody made for it since goes with the card, not to where that board isn't") {
        let week = Week(), h = try harness(week.file()), made = ShapeID()
        week.show(week.day(.monday), in: h)
        h.editor.transact("Add") { $0.insert(AnyShapeRecord(ShapeRecord(id: made, Pocket(unit.offsetBy(dx: 700, dy: 0))))) }
        h.editor.transact("Move") { $0.move([week.x], to: BoardID(owner: made)) }
        h.editor.fromOutside { place(h, week.x, at: 77) }
        h.editor.undo()
        expectEqual(h.file.board(containing: week.x), week.day(.monday))
        h.editor.undo()
        expect(h.file.record(made) == nil)
        expectEqual(h.file.board(containing: week.x), week.day(.monday))
        h.editor.redo()
        h.editor.redo()
        expectEqual(h.file.board(containing: week.x), BoardID(owner: made))
        expectEqual(x(h, week.x), 77)
    },

    test("a card isn't taken out from under a step made on its board that is undone, with nothing there now") {
        let week = Week(), empty = ShapeID(), h = try harness(week.file(empty: empty))
        let written = note(h, on: BoardID(owner: empty))
        h.editor.undo()
        expect(h.file[BoardID(owner: empty)].shapes.isEmpty)
        expect(h.editor.showBoard(.root))
        h.editor.fromOutside { h.editor.transact { $0.delete([empty]) } }
        expect(h.file.record(empty) != nil)
        h.editor.redo()
        expect(h.file.record(written) != nil)
    },

    test("whatever somebody does and the outside does, in any order, every step undoes and redoes, over whole files") {
        for seed in 0..<UInt64(250) {
            var life = Life(seed: seed, h: try harness(Week().file()))
            for _ in 0..<40 { life.step() }
            try life.expectWhole("seed \(seed)")
            // All the way back and on again ends where it began, with the outside's cards where the outside has them all along.
            let end = life.h.file
            var undone = 0
            while life.h.editor.undo() != nil {
                undone += 1
                try life.expectWhole("seed \(seed), \(undone) undone")
            }
            while life.h.editor.canRedo {
                life.h.editor.redo()
                undone -= 1
                try life.expectWhole("seed \(seed), \(undone) left undone")
            }
            if life.redone == 0 { expect(life.h.file == end, "seed \(seed) ends where it began") }
        }
    },

    test("a new file's start is no edit") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), PocketsPlugin(), WorkshopPlugin(), keeping], file: CanvasFile())
        let id = ShapeID()
        h.editor.start(NewFile(name: "Mon 28 Dec", kits: [Workshop.id]) { $0.insert(kept(id)) })
        expect(h.file.record(id) != nil && h.editor.isOn(Workshop.self))
        expect(!h.editor.canUndo)
    },
])

/// What a board is besides its shapes.
@MainActor let boardAreaTests = Suite("What a board's floor takes up", [
    test("a first visit, Zoom to Fit and a picture show what a plugin draws on a floor, with the shapes and with none") {
        let hours = CGRect(x: 0, y: 0, width: 600, height: 400), pocket = ShapeID()
        let file = CanvasFile(root: board(AnyShapeRecord(ShapeRecord(id: pocket, Pocket(unit)))), children: [:])
        let h = try EditorHarness(plugins: [FixturesPlugin(), PocketsPlugin(), Contributor(id: "hours") { r in
            r.boardArea { board, _ in board.isRoot ? nil : hours }
        }], file: file)
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        expectEqual(h.editor.boardBounds, h.editor.shapeBounds)
        expect(h.editor.showBoard(BoardID(owner: pocket)))
        expectEqual(h.editor.boardBounds, hours)
        expectEqual(h.editor.camera.toWorld(CGPoint(x: 500, y: 400)), CGPoint(x: 300, y: 200), "its hours in the middle, with no shape there")
        h.editor.camera.pan(by: CGSize(width: 900, height: 900))
        h.editor.perform(.zoomToFit)
        h.wait(1000)
        expectEqual(h.editor.camera.toWorld(CGPoint(x: 500, y: 400)), CGPoint(x: 300, y: 200))
        h.editor.transact { $0.insert(box(ShapeID(), CGRect(x: 1000, y: 0, width: 200, height: 100))) }
        expectEqual(h.editor.boardBounds, CGRect(x: 0, y: 0, width: 1200, height: 400))
        let picture = BoardPicture(file: h.file, registry: h.editor.registry, board: BoardID(owner: pocket))
        expect(!picture.isEmpty)
    },
    test("the board a file opens on is fitted into the view as the view gets its size and its chrome, until somebody moves it") {
        let hours = CGRect(x: 0, y: 600, width: 600, height: 400)
        @MainActor func opened() throws -> EditorHarness {
            try EditorHarness(plugins: [FixturesPlugin(), Contributor(id: "hours") { r in r.boardArea { _, _ in hours } }], file: CanvasFile())
        }
        let h = try opened()
        h.editor.fitOnArrival()
        h.editor.viewportDidResize(to: .zero)
        expectEqual(h.editor.camera, Camera())
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        expectEqual(h.editor.camera.toWorld(CGPoint(x: 500, y: 400)), CGPoint(x: 300, y: 800))
        expectEqual(h.editor.camera.zoom, 1, "no closer than 100%")
        h.wait(100)
        h.editor.coveredEdges = CoveredEdges(top: 52, left: 600)
        expect(h.editor.camera.toWorld(h.editor.unobscuredViewport).contains(hours) && h.editor.isArriving, "at once: \(h.editor.camera)")
        h.editor.coveredEdges = CoveredEdges(top: 52)
        expectEqual(h.editor.camera.zoom, 1, "and closer again as there is more room")
        h.editor.camera.pan(by: CGSize(width: 0, height: 500))
        let moved = h.editor.camera
        h.editor.viewportDidResize(to: CGSize(width: 700, height: 500))
        expectEqual(h.editor.camera, moved)
        expect(!h.editor.isArriving)
        // A window begins as small as can be, and grows.
        let grown = try opened()
        grown.editor.fitOnArrival()
        for size in [CGSize(width: 40, height: 30), CGSize(width: 1000, height: 800)] { grown.editor.viewportDidResize(to: size) }
        expectEqual(grown.editor.camera.zoom, 1)
        expectEqual(grown.editor.camera.toWorld(CGPoint(x: 500, y: 400)), CGPoint(x: 300, y: 800))
        let plain = try opened()
        plain.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        expectEqual(plain.editor.camera, Camera(), "a host that doesn't ask for it gets a board where boards start")
    },
])

/// Whether each commit heard came from outside.
@MainActor private final class Heard {
    var outside: [Bool] = []
}

private final class Hearing {
    let heard: Heard
    init(heard: Heard) { self.heard = heard }
}

extension Hearing: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) { heard.outside.append(changes.fromOutside) }
}

/// What keeps a state of the file to put back, as Checkpoints keeps one.
@MainActor private final class KeptState {
    var state: FileState?
}

private final class Keeper {
    let kept: KeptState
    init(kept: KeptState) { self.kept = kept }
}

extension Keeper: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard changes.fromOutside, let state = kept.state else { return }
        kept.state = editor.takingIn(changes, into: state)
    }
}
