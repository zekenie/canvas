import Adornments
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import GitHub
import Mentions
import Selection
import TestKit

/// A board with a card of #1, which merged `days` ago.
@MainActor
private func finished(days: Double = 3, in group: Bool = false) throws -> (GroupDesk, EditorHarness, ShapeID, ShapeID?) {
    let desk = GroupDesk()
    desk.there(pull("acme/shop#1") { $0.state = .merged; $0.mergedAt = .ago(days: days); $0.closedAt = .ago(days: days) })
    let board = try desk.open()
    let holder = group ? board.group(nil, CGRect(x: 100, y: 100, width: 500, height: 400)) : nil
    let card = board.pullCard("acme/shop#1", at: CGPoint(x: 120, y: 160), in: holder)
    desk.pass()
    return (desk, board, card, holder)
}

/// What `clearing(of:)` says, and that Clear Finished takes the card only when it's ready.
@MainActor
private func expectKept(_ board: EditorHarness, _ card: ShapeID, _ why: String, _ by: ShapeID?, file: StaticString = #fileID, line: UInt = #line) {
    expectEqual(board.groups.clearing(of: card), .kept(why, by), file: file, line: line)
    expectEqual(board.groups.clear(), [], file: file, line: line)
    expect(board.exists(card), "kept", file: file, line: line)
    expect(!board.editor.canPerform(.clearFinished), "nothing to clear", file: file, line: line)
}

@MainActor let clearTests = Suite("Clear Finished", [
    test("a card that merged before today comes off in one step, and nothing of it is remembered as removed") {
        let (_, board, card, _) = try finished()
        expectEqual(board.groups.clearing(of: card), .ready)
        expect(board.editor.canPerform(.clearFinished))
        let before = board.editor.file
        expectEqual(board.groups.clear(), ["acme/shop#1"])
        expect(!board.exists(card))
        expectEqual(board.editor.undoHistory.undoName, "Clear Finished")
        expectEqual(board.editor.file[GitHubRemoved.self], [])
        board.editor.undo()
        expectEqual(board.editor.file, before)
        board.editor.redo()
        expect(!board.exists(card))
        expectEqual(board.groups.clear(), [], "nothing left")
        expect(!board.editor.canPerform(.clearFinished))
    },
    test("today starts at midnight where the person is: finished since is from tomorrow") {
        let midnight = Calendar.current.startOfDay(for: acmeNow)
        for (at, says) in [(midnight.addingTimeInterval(-1), GitHubGroups.Clearing.ready), (midnight.addingTimeInterval(1), .tomorrow)] {
            let desk = GroupDesk()
            desk.there(pull("acme/shop#1") { $0.state = .merged; $0.mergedAt = at })
            let board = try desk.open()
            let card = board.pullCard("acme/shop#1", at: .zero)
            desk.pass()
            expectEqual(board.groups.clearing(of: card), says)
            expectEqual(board.editor.canPerform(.clearFinished), says == .ready)
        }
    },
    test("an open one, one nobody knows and a closed one whose facts aren't fresh are no business of it") {
        let desk = GroupDesk()
        desk.there(pull("acme/shop#1"), pull("acme/shop#2") { $0.state = .closed; $0.closedAt = .ago(days: 3) })
        let board = try desk.open()
        let open = board.pullCard("acme/shop#1", at: .zero), closed = board.pullCard("acme/shop#2", at: CGPoint(x: 500, y: 0))
        let unknown = board.pullCard("acme/shop#3", at: CGPoint(x: 1000, y: 0))
        desk.pass()
        expectEqual(board.groups.clearing(of: open), nil)
        expectEqual(board.groups.clearing(of: unknown), nil)
        expectEqual(board.groups.clearing(of: closed), .ready)
        desk.github.trouble = .offline
        desk.pass(1300)
        expectEqual(board.groups.clearing(of: closed), nil, "said long ago")
        expectEqual(board.groups.clear(), [])
    },
    test("a stack's card goes only when every row of it has finished, and one with a heading somebody wrote stays") {
        for (merged, heading, says) in [(1, "", nil as GitHubGroups.Clearing?), (2, "", .ready), (2, "Refunds", .kept("you wrote its heading", nil))] {
            let desk = GroupDesk()
            let rows = stack(["acme/shop#1", "acme/shop#2"], merged: merged, at: .ago(days: 3))
            desk.there(pull("acme/shop#1") { $0.state = .merged; $0.mergedAt = .ago(days: 3); $0.stack = rows },
                       pull("acme/shop#2") { $0.stack = rows; if merged == 2 { $0.state = .merged; $0.mergedAt = .ago(days: 3) } })
            desk.github.stacks["S_7"] = rows
            let board = try desk.open()
            let card = board.put(StackCard(frame: CGRect(x: 0, y: 0, width: 360, height: 200), of: StackName(name("acme/shop#1")), heading: heading))
            desk.pass()
            if case .kept(let why, _)? = says { expectEqual(board.groups.clearing(of: card), .kept(why, card)) }
            else { expectEqual(board.groups.clearing(of: card), says, "\(merged) merged") }
            expectEqual(board.groups.clear(), says == .ready ? ["acme/shop#1 stack"] : [])
        }
    },
    test("a locked card stays, and so does one in a locked frame") {
        let (_, board, card, _) = try finished()
        board.editor.transact { $0.update(card) { $0[Frozen.self] = true } }
        expectKept(board, card, "it's locked", card)
        let (_, framed, held, group) = try finished(in: true)
        framed.editor.transact { $0.update(group!) { $0[Frozen.self] = true } }
        expectKept(framed, held, "it's locked", held)
    },
    test("an arrow to it or from it, a mention of it and a shape lying on it keep it") {
        do {
            let (_, board, card, _) = try finished()
            let box = board.put(Box(CGRect(x: 900, y: 100, width: 100, height: 100)))
            let arrow = board.put(Link(from: box, to: card))
            expectKept(board, card, "an arrow points to it", arrow)
            board.editor.undo()
            expectEqual(board.groups.clearing(of: card), .ready)
            expectKept(board, card, "an arrow points to it", board.put(Link(from: card, to: box)))
        }
        do {
            let (_, board, card, _) = try finished()
            let note = board.put(Jot(frame: CGRect(x: 900, y: 100, width: 200, height: 100),
                                     text: MentionText([.text("See "), .mention(card, label: "#1")])))
            expectKept(board, card, "something mentions it", note)
        }
        do {
            let (_, board, card, _) = try finished()
            let note = board.put(Box(CGRect(x: 420, y: 250, width: 100, height: 100)))
            expectKept(board, card, "something is on it", note)
        }
    },
    test("what's behind it, the frame round it and another card over it aren't on it") {
        let desk = GroupDesk()
        desk.there(pull("acme/shop#1") { $0.state = .merged; $0.mergedAt = .ago(days: 3) }, pull("acme/shop#2"))
        let board = try desk.open()
        board.put(Box(CGRect(x: 0, y: 0, width: 800, height: 600)))
        let group = board.group(nil, CGRect(x: 100, y: 100, width: 500, height: 400))
        let card = board.pullCard("acme/shop#1", at: CGPoint(x: 120, y: 160), in: group)
        board.pullCard("acme/shop#2", at: CGPoint(x: 200, y: 200), in: group)
        desk.pass()
        expectEqual(board.groups.clearing(of: card), .ready)
    },
    test("inside it, only what a drawing made and left as it drew it goes with it") {
        let (_, board, card, _) = try finished()
        board.drawing("tile in \"acme/shop#1\"")
        board.drawing("tile in \"acme/shop#1\"", as: "second")
        let inside = board.editor.contents(of: BoardID(owner: card)).shapes.map(\.id)
        expectEqual(inside.count, 2)
        expectEqual(board.groups.clearing(of: card), .ready)

        board.editor.transact("Move") { $0.update(inFile: inside[0]) { $0.box?.origin.x += 40 } }
        expectKept(board, card, "you wrote inside it", inside[0])
        board.editor.undo()
        expectEqual(board.groups.clearing(of: card), .ready)

        let mine = ShapeRecord(Box(CGRect(x: 0, y: 400, width: 100, height: 100)))
        board.editor.transact(on: BoardID(owner: card), "Add") { $0.insert(mine) }
        expectKept(board, card, "you wrote inside it", mine.id)
        // Undo shows the board it undid on.
        board.editor.undo()
        board.editor.showBoard(.root)

        let before = board.editor.file
        expectEqual(board.groups.clear(), ["acme/shop#1"])
        expectEqual(board.editor.file.record(inside[0]), nil, "what was drawn goes with it")
        board.editor.undo()
        expectEqual(board.editor.file, before)
    },
    test("an arrow from outside to a shape inside it keeps it") {
        let (_, board, card, _) = try finished()
        board.drawing("tile in \"acme/shop#1\"")
        let inside = board.editor.contents(of: BoardID(owner: card)).shapes[0].id
        let note = board.put(Jot(frame: CGRect(x: 900, y: 100, width: 200, height: 100), text: MentionText([.mention(inside, label: "One")])))
        expectKept(board, card, "something mentions it", note)
    },
    test("with a group selected it clears that group's cards alone, and it's offered in the menu only where there's something") {
        let desk = GroupDesk()
        desk.there(pull("acme/shop#1") { $0.state = .merged; $0.mergedAt = .ago(days: 3) },
                   pull("acme/shop#2") { $0.state = .merged; $0.mergedAt = .ago(days: 3) })
        let board = try desk.open()
        let group = board.group(nil, CGRect(x: 100, y: 100, width: 500, height: 400)), empty = board.group(nil, CGRect(x: 100, y: 900, width: 500, height: 200))
        let held = board.pullCard("acme/shop#1", at: CGPoint(x: 120, y: 160), in: group), loose = board.pullCard("acme/shop#2", at: CGPoint(x: 900, y: 160))
        desk.pass()
        board.editor.selectedShapeIDs = [empty]
        expect(!board.editor.canPerform(.clearFinished))
        board.editor.selectedShapeIDs = [group]
        expect(board.editor.canPerform(.clearFinished))
        board.editor.perform(.clearFinished)
        expect(!board.exists(held))
        expect(board.exists(loose))
        board.editor.undo()
        expect(board.exists(held))
        board.editor.redo()
        board.editor.selectedShapeIDs = []
        board.editor.perform(.clearFinished)
        expect(!board.exists(loose))
    },
    test("the canvas's menu and a group's have it only where there's something to clear, a card's never, and a group's has its adding") {
        let desk = GroupDesk()
        desk.there(pull("acme/shop#1") { $0.state = .merged; $0.mergedAt = .ago(days: 3) }, desk.asked("acme/shop#2"))
        desk.plate(asked: ["acme/shop#2"])
        let board = try desk.open()
        let group = board.group("reviews for zed", CGRect(x: 100, y: 100, width: 500, height: 400))
        let card = board.pullCard("acme/shop#1", at: CGPoint(x: 120, y: 160), in: group)
        desk.pass()
        // A right-click on the group's empty corner, on the card, and on empty canvas.
        @MainActor func menu(_ x: CGFloat, _ y: CGFloat) throws -> [String] {
            board.editor.selectedShapeIDs = []
            return try require(board.secondaryClick(at: CGPoint(x: x, y: y))).outline
        }
        let onGroup = try menu(105, 480), onCard = try menu(130, 170), onCanvas = try menu(900, 700)
        expect(onGroup.contains("Clear Finished"), "\(onGroup)")
        expect(onGroup.contains("Add from GitHub"), "\(onGroup)")
        expect(!onCard.contains("Clear Finished"), "\(onCard)")
        expect(onCanvas.contains("Clear Finished"), "\(onCanvas)")
        board.editor.selectedShapeIDs = [group]
        board.editor.perform(.addFromGitHub)
        expectEqual(board.members(of: group).count, 2)
        board.editor.undo()
        board.groups.clear()
        let after = try menu(900, 700)
        expect(!after.contains("Clear Finished"), "\(after)")
    },
])
