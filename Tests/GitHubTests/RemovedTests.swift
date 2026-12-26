import Adornments
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import GitHub
import Clipboard
import Selection
import TestKit

/// A group asking for zed's reviews with #1's card in it, its facts in.
@MainActor
private func reviewing(_ desk: GroupDesk = GroupDesk(), _ change: (inout PullFacts) -> Void = { _ in }) throws -> (GroupDesk, EditorHarness, ShapeID, ShapeID) {
    var one = desk.asked("acme/shop#1", days: 2)
    change(&one)
    desk.there(one)
    desk.plate(asked: ["acme/shop#1"])
    let board = try desk.open()
    let group = board.group("reviews for zed")
    let card = board.pullCard("acme/shop#1", at: CGPoint(x: 120, y: 160), in: group)
    desk.pass()
    return (desk, board, group, card)
}

@MainActor let removedTests = Suite("What was taken off a board", [
    test("deleting a card remembers it by GitHub's id in the same step, so undo forgets and no group offers it again") {
        let (desk, board, group, card) = try reviewing()
        let before = board.editor.file
        board.delete(card)
        expectEqual(board.editor.file[GitHubRemoved.self].map(\.id), ["PR_shop_1"])
        expectEqual(board.editor.file[GitHubRemoved.self].map(\.name), ["acme/shop#1"])
        expectEqual(board.editor.file[GitHubRemoved.self].map(\.at), [desk.clock.now])
        expectEqual(board.removedNames, ["acme/shop#1"])
        expectEqual(board.missing(group), [])
        board.editor.undo()
        expectEqual(board.editor.file, before)
        expectEqual(board.removedNames, [])
        board.editor.redo()
        expectEqual(board.removedNames, ["acme/shop#1"])
        expectEqual(board.missing(group), [])
    },
    test("a cut card is remembered, and a card that's on the board is never held as removed") {
        let (desk, board, group, card) = try reviewing()
        board.editor.selectedShapeIDs = [card]
        board.editor.perform(.cut)
        expectEqual(board.removedNames, ["acme/shop#1"])
        board.editor.undoHistory.seal()
        board.editor.perform(.paste)
        desk.pass()
        expectEqual(board.removedNames, [])
        expectEqual(board.missing(group), [])
        board.editor.undo()
        expectEqual(board.removedNames, ["acme/shop#1"])
    },
    test("one that merged or closed isn't remembered; one never fetched is, by its name") {
        for state in [PullFacts.State.merged, .closed] {
            let (_, board, _, card) = try reviewing { $0.state = state; $0.mergedAt = .ago(days: 1); $0.closedAt = .ago(days: 1) }
            board.delete(card)
            expectEqual(board.editor.file[GitHubRemoved.self], [], "\(state)")
        }
        let desk = GroupDesk()
        let board = try desk.open()
        desk.github.trouble = .offline
        let card = board.pullCard("acme/shop#5", at: CGPoint(x: 0, y: 0))
        desk.pass()
        board.delete(card)
        expectEqual(board.editor.file[GitHubRemoved.self].map(\.id), [""])
        expectEqual(board.removedNames, ["acme/shop#5"])
    },
    test("deleting a shape with a board remembers the cards on it and under it; deleting a group leaves its cards") {
        let desk = GroupDesk()
        desk.there(desk.asked("acme/shop#1"), desk.asked("acme/shop#2"), desk.asked("acme/shop#3"))
        let top = ShapeID(), middle = ShapeID()
        func card(_ id: ShapeID, _ text: String) -> AnyShapeRecord {
            AnyShapeRecord(ShapeRecord(id: id, PullRequestCard(frame: CGRect(x: 0, y: 0, width: 360, height: 121), pull: name(text))))
        }
        let board = try desk.open(CanvasFile(root: CanvasDocument(shapes: [card(top, "acme/shop#1")]),
                                             children: [top: CanvasDocument(shapes: [card(middle, "acme/shop#2")]),
                                                        middle: CanvasDocument(shapes: [card(ShapeID(), "acme/shop#3")])]))
        let group = board.group(nil, CGRect(x: 600, y: 600, width: 400, height: 300))
        desk.pass()
        board.delete(top)
        expectEqual(Set(board.removedNames), ["acme/shop#1", "acme/shop#2", "acme/shop#3"])
        board.editor.undo()
        expectEqual(board.removedNames, [])

        let held = board.pullCard("acme/shop#1", at: CGPoint(x: 620, y: 660), in: group)
        board.delete(group)
        expect(board.exists(held))
        expectEqual(board.removedNames, [])
    },
    test("offered again after a new request naming the person, not after a comment or an older request") {
        let (desk, board, group, card) = try reviewing()
        board.delete(card)
        desk.pass(400)
        expectEqual(board.missing(group), [])
        desk.github.change(name("acme/shop#1")) { $0.remarks = [remark("priya", at: desk.clock.now)]; $0.askedBefore = [ask("zed", at: .ago(days: 1))] }
        desk.pass(400)
        expectEqual(board.missing(group), [])
        desk.github.change(name("acme/shop#1")) { $0.asked = [ask("zed", at: desk.clock.now)] }
        desk.plate(asked: ["acme/shop#1"])
        desk.github.plate.asked[0].updatedAt = desk.clock.now
        desk.pass(400)
        expectEqual(board.missing(group), ["acme/shop#1"])
    },
    test("one of the person's own is offered again after changes are asked for") {
        let desk = GroupDesk()
        desk.there(pull("acme/shop#1", by: "zed"))
        desk.plate(mine: ["acme/shop#1"])
        let board = try desk.open()
        let group = board.group("mine for zed")
        let card = board.pullCard("acme/shop#1", at: CGPoint(x: 120, y: 160), in: group)
        desk.pass()
        board.delete(card)
        desk.pass(400)
        expectEqual(board.missing(group), [])
        desk.github.change(name("acme/shop#1")) { $0.reviews = [review("priya", .changesRequested, at: desk.clock.now)]; $0.title = "Changed" }
        desk.github.plate.mine[0].updatedAt = desk.clock.now
        desk.pass(400)
        expectEqual(board.missing(group), ["acme/shop#1"])
    },
    test("adding it by name forgets that it was removed, in the add's step") {
        let (_, board, group, card) = try reviewing()
        board.delete(card)
        let before = board.editor.file
        _ = try board.groups.add([.pull(name("acme/shop#1"))], to: group)
        expectEqual(board.editor.file[GitHubRemoved.self], [])
        board.editor.undo()
        expectEqual(board.editor.file, before)
        expectEqual(board.removedNames, ["acme/shop#1"])
        board.editor.redo()
        expectEqual(board.removedNames, [])
    },
    test("what has finished since is dropped at the next write") {
        let (desk, board, _, card) = try reviewing()
        let other = board.pullCard("acme/shop#2", at: CGPoint(x: 700, y: 160))
        desk.there(desk.asked("acme/shop#2"))
        desk.pass()
        board.delete(card)
        desk.github.change(name("acme/shop#1")) { $0.state = .merged; $0.mergedAt = desk.clock.now }
        // Shown again for its facts to be asked, then taken off with another.
        board.editor.undo()
        desk.pass(700)
        board.editor.redo()
        expectEqual(board.editor.file[GitHubRemoved.self].map(\.name), ["acme/shop#1"])
        board.delete(other)
        expectEqual(board.editor.file[GitHubRemoved.self].map(\.name), ["acme/shop#2"])
    },
])
