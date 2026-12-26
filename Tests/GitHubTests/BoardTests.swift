@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import GitHub
import TestKit

/// A file with one card of acme/shop#431, saved before anything was known of it.
@MainActor
private func saved(_ world: World) -> (file: CanvasFile, card: ShapeID) {
    let card = ShapeID()
    let records = [AnyShapeRecord(ShapeRecord(id: card, pullCard("acme/shop#431"))), AnyShapeRecord(ShapeRecord(id: ShapeID(), Box(frame(5))))]
    world.github.put(pull("acme/shop#431"))
    return (CanvasFile(root: CanvasDocument(shapes: records)), card)
}

@MainActor private func headline(_ board: EditorHarness, _ card: ShapeID) -> String? {
    board.editor.file.record(card)?.typed(as: PullRequestCard.self)?.props.headline
}

@MainActor private func box(_ board: EditorHarness) -> ShapeID { board.editor.document.shapes.first { $0.kind == Box.kind }!.id }

@MainActor let boardTests = Suite("Board: each editor's reading", [
    test("a card's face is what's known of it, and only the cards that show a changed fact are drawn again") {
        let world = try World()
        world.github.put([pull("acme/shop#431"), pull("acme/shop#432")])
        let board = world.open()
        let first = world.put(pullCard("acme/shop#431", headline: "Refunds"), on: board)
        world.put(pullCard("acme/shop#432", at: 1), on: board)
        let gitHub = try require(board.editor.gitHub)
        let record = { try require(board.editor.file.record(first)) }
        expectEqual(gitHub.face(of: try record())?.title, "Refunds")
        expectEqual(gitHub.face(of: try record())?.isWaiting, true)
        let revision = board.editor.revision
        world.pass(1)
        expectEqual(gitHub.face(of: try record())?.title, "Add refunds to orders")
        world.github.change(name("acme/shop#431")) { $0.title = "Refund shipping too" }
        world.pass(60)
        expectEqual(gitHub.redrawn, [first])
        expectEqual(gitHub.face(of: try record())?.title, "Refund shipping too")
        expectEqual(board.editor.revision, revision, "no fact writes the file")
        expectEqual(gitHub.face(of: AnyShapeRecord(ShapeRecord(id: ShapeID(), Box(frame())))), nil)
    },
    test("opening a file never dirties it, and the next change writes the headline into its own step") {
        let world = try World()
        let (file, card) = saved(world)
        let board = world.open(file)
        world.pass(120)
        expectEqual(headline(board, card), "")
        expectEqual(board.editor.revision, 0)
        expect(!board.editor.canUndo)

        let moved = box(board)
        board.editor.transact("Move") { $0.translate([moved], by: CGPoint(x: 10, y: 0)) }
        expectEqual(headline(board, card), "Add refunds to orders")
        board.editor.undo()
        expectEqual(headline(board, card), "", "one step")
        expect(!board.editor.canUndo)
        board.editor.redo()
        expectEqual(headline(board, card), "Add refunds to orders")
    },
    test("an undo writes nothing, and the next change after it writes it again") {
        let world = try World()
        let (file, card) = saved(world)
        let board = world.open(file)
        world.pass(2)
        let moved = box(board)
        board.editor.transact("Move") { $0.translate([moved], by: CGPoint(x: 10, y: 0)) }
        board.editor.undo()
        expectEqual(headline(board, card), "")
        expect(!board.editor.canUndo)
        board.editor.transact("Move") { $0.translate([moved], by: CGPoint(x: 20, y: 0)) }
        expectEqual(headline(board, card), "Add refunds to orders")
    },
    test("a drag writes it once, as it's let go") {
        let world = try World()
        let (file, card) = saved(world)
        let board = world.open(file)
        world.pass(2)
        let moved = box(board)
        board.editor.undoHistory.group("Move") {
            for step in 1...3 {
                board.editor.transact { $0.translate([moved], by: CGPoint(x: CGFloat(step), y: 0)) }
                expectEqual(headline(board, card), "")
            }
        }
        expectEqual(headline(board, card), "Add refunds to orders")
    },
    test("an agent's change stays the agent's with the headline in it") {
        let world = try World()
        let (file, _) = saved(world)
        let board = world.open(file)
        world.pass(2)
        let moved = box(board)
        board.editor.transact("Draw") { transaction in
            transaction.byAgent = true
            transaction.translate([moved], by: CGPoint(x: 10, y: 0))
        }
        expectEqual(board.editor.undo()?.byAgent, true)
    },
    test("a locked card keeps what it has, and isn't shaken for it") {
        let log = RefusalLog()
        let world = try World(plugins: [FreezingPlugin(log: log)])
        let (file, card) = saved(world)
        let board = world.open(file)
        world.pass(2)
        board.editor.freeze([card])
        let moved = box(board)
        board.editor.transact("Move") { $0.translate([moved], by: CGPoint(x: 10, y: 0)) }
        expectEqual(headline(board, card), "")
        expect(log.refusals.isEmpty, "\(log.refusals)")
    },
    test("cards on every board of the file are asked for, and found by name, the board shown first in the file's order") {
        let world = try World()
        world.github.put([pull("acme/shop#431"), pull("acme/shop#432")])
        let board = world.open()
        let pocket = board.add(Pocket(frame(3)))
        let here = world.put(pullCard("acme/shop#431"), on: board)
        board.enter(pocket)
        let inside = world.put(pullCard("acme/shop#431", at: 1), on: board)
        let other = world.put(pullCard("acme/shop#432", at: 2), on: board)
        let gitHub = try require(board.editor.gitHub)
        world.pass(1)
        expectEqual(gitHub.cards(of: name("ACME/shop#431")), [here, inside])
        expectEqual(gitHub.cards(of: name("acme/shop#432")), [other])
        expect(gitHub.hasCard(name("acme/shop#432")) && !gitHub.hasCard(name("acme/shop#433")))
        expectEqual(gitHub.wants.pulls, [name("acme/shop#431"), name("acme/shop#432")])

        board.editor.showBoard(.root)
        board.editor.transact { $0.delete([pocket]) }
        expectEqual(gitHub.cards(of: name("acme/shop#431")), [here])
        expect(!gitHub.hasCard(name("acme/shop#432")))
        world.github.forgetCalls()
        world.pass(60)
        expectEqual(world.pulses, [["PR_shop_431"]])
        board.editor.undo()
        expectEqual(gitHub.cards(of: name("acme/shop#431")), [here, inside])
    },
    test("a card renamed asks for its new name, and one not yet named asks for nothing") {
        let world = try World()
        world.github.put([pull("acme/shop#431"), pull("acme/shop#432")])
        let board = world.open()
        let card = board.add(PullRequestCard(frame: frame()))
        world.pass(5)
        expect(world.github.calls.isEmpty)
        expectEqual(board.editor.gitHub?.face(of: try require(board.editor.file.record(card))), nil)
        board.editor.transact { $0.update(card) { $0.modify(as: PullRequestCard.self) { $0.props.pull = name("acme/shop#431") } } }
        world.pass(1)
        board.editor.transact { $0.update(card) { $0.modify(as: PullRequestCard.self) { $0.props.pull = name("acme/shop#432") } } }
        world.pass(1)
        expectEqual(board.editor.gitHub?.wants.pulls, [name("acme/shop#432")])
        expectEqual(board.editor.gitHub?.face(of: try require(board.editor.file.record(card)))?.title, "Add refunds to orders")
    },
    test("what a line names is asked for too") {
        let world = try World()
        world.github.put([pull("acme/shop#431"), pull("acme/shop#440")])
        var card = pullCard("acme/shop#431")
        card.says = "#440 already used migration 0142"
        card.saysAbout = "431@9c1d2ef 440@9c1d2ef"
        let board = world.open([card])
        world.pass(1)
        expectEqual(board.editor.gitHub?.wants.pulls, [name("acme/shop#431"), name("acme/shop#440")])
        expect(world.hub.known(name("acme/shop#440")).fresh != nil)
    },
    test("a line naming a main branch asks for the repository, card of it or not, and goes when main moves") {
        let world = try World()
        world.github.put(shop())
        world.github.put([pull("acme/shop#431"), pull("acme/shop#440")])
        let onPull = PullRequestCard(frame: frame(), pull: name("acme/shop#431"), says: "main has 0142 already", saysAbout: "431@9c1d2ef main@6b0a3f1")
        let onStack = StackCard(frame: frame(1), of: StackName(name("acme/shop#440")), says: "main has 0142 already", saysAbout: "440@9c1d2ef main@6b0a3f1")
        let board = world.open()
        let ids = [world.put(onPull, on: board), world.put(onStack, on: board)]
        let gitHub = try require(board.editor.gitHub)
        @MainActor func said() throws -> [String?] { try ids.map { id in gitHub.face(of: try require(board.editor.file.record(id)))?.says } }
        world.pass(2)
        expectEqual(gitHub.wants.repositories, [repo("acme/shop")])
        expectEqual(try said(), ["main has 0142 already", "main has 0142 already"])
        expectEqual(gitHub.cards(of: repo("acme/shop")), [])
        world.github.put(shop { $0.main.head = commit("1234567") })
        world.pass(300)
        expectEqual(gitHub.redrawn, Set(ids))
        expectEqual(try said(), [nil, nil])
    },
    test("the file put in place again is read whole") {
        let world = try World()
        let (file, card) = saved(world)
        let board = world.open(file)
        world.pass(1)
        board.editor.replaceFile(with: CanvasFile())
        expectEqual(board.editor.gitHub?.cards(of: name("acme/shop#431")), [])
        board.editor.replaceFile(with: file)
        expectEqual(board.editor.gitHub?.cards(of: name("acme/shop#431")), [card])
    },
    test("a commit on a board of 10,000 shapes costs what it changed, not what's there") {
        let world = try World()
        world.github.put((1...50).map { pull("acme/shop#\($0)") })
        var records = (0..<10_000).map { AnyShapeRecord(ShapeRecord(id: ShapeID(), Box(frame($0)))) }
        records += (1...50).map { AnyShapeRecord(ShapeRecord(id: ShapeID(), pullCard("acme/shop#\($0)", headline: "Add refunds to orders", at: 10_000 + $0))) }
        let board = world.open(CanvasFile(root: CanvasDocument(shapes: records)))
        world.pass(2)
        let moved = records[0].id
        board.editor.transact { $0.translate([moved], by: CGPoint(x: 1, y: 0)) }
        let spent = threadCPUTime {
            for _ in 0..<100 { board.editor.transact { $0.translate([moved], by: CGPoint(x: 1, y: 0)) } }
        }
        expect(spent < .milliseconds(200), "\(spent) for 100 commits")
    },
])
