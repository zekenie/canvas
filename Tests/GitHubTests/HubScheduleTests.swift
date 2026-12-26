@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import GitHub
import TestKit

/// A board showing one pull request of acme's that's there.
@MainActor @discardableResult
private func shown(_ world: World, seen: Bool = true, _ change: (inout PullFacts) -> Void = { _ in }) -> EditorHarness {
    world.github.put(pull("acme/shop#431") { change(&$0) })
    let board = world.open([pullCard("acme/shop#431")], seen: seen)
    world.pass(1)
    return board
}

@MainActor let hubScheduleTests = Suite("Hub: what's asked when", [
    test("nothing is asked, scheduled or written with no board, or for a file without the kit's cards") {
        let folder = temporaryFolder(), world = try World(folder: folder)
        let board = world.open()
        board.add(Box(frame()))
        world.pass(600)
        expect(world.github.calls.isEmpty)
        expectEqual(board.scheduler.pendingCount, 0)
        expect(!FileManager.default.fileExists(atPath: folder.path))
    },
    test("a picture of a board, and a rehearsal of one, ask nothing and read no file") {
        let folder = temporaryFolder(), world = try World(folder: folder)
        world.github.put(pull("acme/shop#431"))
        let file = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: ShapeID(), pullCard("acme/shop#431")))]))
        let picture = CanvasEditor(registry: world.registry, file: file, scheduler: StoppedScheduler())
        let record = try require(picture.document.shapes.first)
        expectEqual(picture.gitHub?.face(of: record)?.isWaiting, true)
        _ = BoardPicture(file: file, registry: world.registry)
        world.settle()
        expect(world.github.calls.isEmpty)

        let board = world.open([pullCard("acme/shop#431")])
        world.pass(1)
        world.github.forgetCalls()
        let rehearsal = board.editor.rehearsal()
        expectEqual(rehearsal.gitHub?.face(of: record)?.title, "Add refunds to orders")
        world.settle()
        expect(world.github.calls.isEmpty)
    },
    test("a card shown is asked for half a second later: whose account, its id, its facts and its pulse") {
        let world = try World()
        world.github.put(pull("acme/shop#431"))
        world.open([pullCard("acme/shop#431")])
        world.pass(0.4)
        expect(world.github.calls.isEmpty)
        expectEqual(world.hub.known(name("acme/shop#431")), .waiting)
        world.pass(0.1)
        expectEqual(world.github.calls, [.viewer, .ids([name("acme/shop#431")]), .pulls(["PR_shop_431"]), .pulses(["PR_shop_431"])])
        expectEqual(world.hub.viewer, "zed")
        expectEqual(world.hub.known(name("ACME/shop#431")).fresh?.title, "Add refunds to orders")
    },
    test("two boards share one asking, and it goes on until the last is gone") {
        let world = try World()
        // Held by nothing else, so closing one lets its editor go, as closing a window does.
        var first: EditorHarness? = shown(world)
        world.github.forgetCalls()
        var second: EditorHarness? = world.open([pullCard("acme/shop#431")])
        world.pass(1)
        expect(world.github.calls.isEmpty, "\(world.github.calls)")
        world.pass(120)
        expectEqual(world.pulses.count, 2)
        world.close(first!)
        first = nil
        world.github.forgetCalls()
        world.pass(120)
        expectEqual(world.pulses.count, 2)
        expect(second!.scheduler.pendingCount > 0)
        world.close(second!)
        second = nil
        world.github.forgetCalls()
        world.clock.advance(3600)
        world.settle()
        expect(world.github.calls.isEmpty)
    },
    test("a board's card taken away leaves nothing to ask and nothing scheduled") {
        let world = try World()
        let board = shown(world)
        let ids = Set(board.editor.document.shapes.map(\.id))
        board.editor.transact { $0.delete(ids) }
        world.github.forgetCalls()
        world.pass(1200)
        expect(world.github.calls.isEmpty)
        expectEqual(board.scheduler.pendingCount, 0)
    },
    test("a pulse goes every minute while a window is seen, and every five while none is") {
        let world = try World()
        shown(world)
        world.github.forgetCalls()
        world.pass(600)
        expectEqual(world.pulses.count, 10)

        let unseen = try World()
        shown(unseen, seen: false)
        unseen.github.forgetCalls()
        unseen.pass(600)
        expectEqual(unseen.pulses.count, 2)
        unseen.hub.visibilityChanged(true)

        let hidden = try World()
        shown(hidden)
        hidden.hub.visibilityChanged(false)
        hidden.github.forgetCalls()
        hidden.pass(600)
        expectEqual(hidden.pulses.count, 2)
    },
    test("whole facts are asked only for what moved, and for all every quarter hour") {
        let world = try World()
        world.github.put([pull("acme/shop#431"), pull("acme/shop#432")])
        world.open([pullCard("acme/shop#431"), pullCard("acme/shop#432")])
        world.pass(1)
        world.github.forgetCalls()
        world.pass(120)
        expect(world.wholes.isEmpty)
        world.github.change(name("acme/shop#432")) { $0.title = "Refund shipping too" }
        world.pass(60)
        expectEqual(world.wholes, [["PR_shop_432"]])
        expectEqual(world.hub.known(name("acme/shop#432")).fresh?.title, "Refund shipping too")
        world.github.forgetCalls()
        world.pass(900)
        expectEqual(Set(world.wholes.flatMap { $0 }), ["PR_shop_431", "PR_shop_432"])
        expect(!world.github.calls.contains { if case .ids = $0 { true } else { false } }, "a name becomes an id once")
    },
    test("one whose checks run is asked every 20 seconds for five minutes") {
        let world = try World()
        shown(world) { $0.checks = Checks(with(.running, "e2e"), startedAt: .ago(minutes: 1)) }
        world.github.forgetCalls()
        world.pass(120)
        expectEqual(world.pulses.count, 6)
        world.pass(180)
        world.github.forgetCalls()
        world.pass(180)
        expectEqual(world.pulses.count, 3)
    },
    test("a merged one is never asked again; a closed one is, at the quarter hour") {
        let world = try World()
        world.github.put([pull("acme/shop#431") { $0.state = .merged; $0.mergedAt = acmeNow },
                          pull("acme/shop#432") { $0.state = .closed; $0.closedAt = acmeNow }])
        world.open([pullCard("acme/shop#431"), pullCard("acme/shop#432")])
        world.pass(1)
        world.github.forgetCalls()
        world.pass(1000)
        expect(world.pulses.isEmpty)
        expectEqual(world.wholes, [["PR_shop_432"]])
        expect(world.hub.known(name("acme/shop#431")).fresh != nil)
    },
    test("GitHub working out whether it merges keeps what it last said, and is asked again at 2, 6 and 15 seconds") {
        let world = try World()
        shown(world) { $0.mergeable = .conflicting }
        world.github.change(name("acme/shop#431")) { $0.mergeable = .unknown }
        world.github.forgetCalls()
        world.pass(60)
        expectEqual(world.wholes.count, 1)
        expectEqual(world.hub.known(name("acme/shop#431")).facts?.mergeable, .conflicting)
        // The pulse that found it went at most a second before now.
        var asked: [Int] = []
        for second in 1...30 {
            world.github.forgetCalls()
            world.pass(1)
            if !world.wholes.isEmpty { asked.append(second) }
        }
        expectEqual(asked.count, 3, "\(asked)")
        expectEqual(asked.map { $0 - asked[0] }, [0, 4, 13])
        expectEqual(world.hub.known(name("acme/shop#431")).facts?.mergeable, .conflicting)
    },
    test("a yes about merging isn't kept while GitHub works it out, and a new commit keeps nothing") {
        let world = try World()
        shown(world) { $0.author = Person("zed"); $0.mergeState = .clean }
        expectEqual(world.hub.known(name("acme/shop#431")).facts?.mergeState, .clean)
        world.github.change(name("acme/shop#431")) { $0.mergeState = .unknown }
        world.pass(60)
        expectEqual(world.hub.known(name("acme/shop#431")).facts?.mergeState, .unknown)
        world.github.change(name("acme/shop#431")) { $0.head = commit("aaaaaaa"); $0.mergeable = .unknown }
        world.pass(60)
        expectEqual(world.hub.known(name("acme/shop#431")).facts?.mergeable, .unknown)
    },
    test("merge state is asked of the viewer's own") {
        let world = try World()
        world.github.put([pull("acme/shop#431", by: "zed") { $0.mergeState = .behind }, pull("acme/shop#432") { $0.mergeState = .behind }])
        world.open([pullCard("acme/shop#431"), pullCard("acme/shop#432")])
        world.pass(1)
        expectEqual(world.hub.known(name("acme/shop#431")).facts?.mergeState, .behind)
        expectEqual(world.hub.known(name("acme/shop#432")).facts?.mergeState, .unknown)
        world.github.forgetCalls()
        world.pass(120)
        expect(world.wholes.isEmpty, "the same question each time gets the same pulse")
    },
    test("forty-five go in two pulses and five lots of whole facts, ten at a time") {
        let world = try World()
        world.github.put((1...45).map { pull("acme/shop#\($0)") })
        let board = world.open()
        board.editor.transact { transaction in
            for number in 1...45 { transaction.insert(ShapeRecord(id: ShapeID(), pullCard("acme/shop#\(number)", at: number))) }
        }
        world.pass(1)
        expectEqual(world.wholes.map(\.count).sorted(), [5, 10, 10, 10, 10])
        expectEqual(world.pulses.map(\.count).sorted(), [5, 40])
    },
    test("a lot that was too much is halved until it goes") {
        let world = try World()
        world.github.put((1...8).map { pull("acme/shop#\($0)") })
        world.github.mostAtOnce = 3
        let board = world.open()
        board.editor.transact { transaction in
            for number in 1...8 { transaction.insert(ShapeRecord(id: ShapeID(), pullCard("acme/shop#\(number)", at: number))) }
        }
        world.pass(1)
        for number in 1...8 { expect(world.hub.known(name("acme/shop#\(number)")).fresh != nil, "#\(number)") }
        expect(world.hub.trouble == nil)
        expectEqual(Set(world.wholes.map(\.count)), [8, 4, 2])
    },
    test("the plate is asked only while something wants it, every five minutes, and whole facts only for what moved on it") {
        let world = try World()
        world.github.put([pull("acme/shop#431"), pull("acme/shop#500", by: "sam")])
        world.github.plate = Plate(asked: [Plate.Entry(name: name("acme/shop#500"), id: "PR_shop_500", title: "Cache the menu", updatedAt: .ago(hours: 1))])
        let board = world.open([pullCard("acme/shop#431")])
        world.pass(400)
        expect(!world.github.calls.contains(.plate))
        world.github.forgetCalls()
        board.editor.gitHub?.wantsPlate = true
        world.pass(1)
        expectEqual(world.github.calls.filter { $0 == .plate }.count, 1)
        expectEqual(world.wholes, [["PR_shop_500"]])
        expectEqual(world.hub.plate?.asked.first?.title, "Cache the menu")
        world.github.forgetCalls()
        world.pass(600)
        expectEqual(world.github.calls.filter { $0 == .plate }.count, 2)
        expect(!world.wholes.contains { $0.contains("PR_shop_500") })
        world.github.plate.asked[0].updatedAt = acmeNow
        world.github.forgetCalls()
        world.pass(300)
        expect(world.wholes.contains(["PR_shop_500"]), "\(world.wholes)")
        board.editor.gitHub?.wantsPlate = false
        world.github.forgetCalls()
        world.pass(600)
        expect(!world.github.calls.contains(.plate))
    },
    test("a repository is asked every five minutes") {
        let world = try World()
        world.github.put(RepoFacts(name: repo("acme/shop"), id: "R_shop", main: BranchFacts(head: commit("6b0a3f1"), headAt: .ago(hours: 1))))
        world.open([repositoryCard("acme/shop")])
        world.pass(1)
        expectEqual(world.hub.known(repo("acme/shop")).fresh?.id, "R_shop")
        expectEqual(world.hub.branch("main", of: repo("acme/shop")).fresh?.head, commit("6b0a3f1"))
        world.github.forgetCalls()
        world.pass(600)
        expectEqual(world.github.calls.filter { $0 == .repositories([repo("acme/shop")]) }.count, 2)
    },
    test("a base branch's checks are asked only once a board watches it") {
        let world = try World()
        world.github.branches["acme/shop/release"] = BranchFacts(name: "release", head: commit("1234567"), headAt: .ago(hours: 2))
        let board = shown(world)
        world.pass(400)
        expect(!world.github.calls.contains(.branch("release", repo("acme/shop"))))
        board.editor.gitHub?.watchBase("release", of: repo("acme/shop"))
        world.pass(1)
        expectEqual(world.hub.branch("release", of: repo("acme/shop")).fresh?.head, commit("1234567"))
        world.github.forgetCalls()
        world.pass(300)
        expectEqual(world.github.calls.filter { $0 == .branch("release", repo("acme/shop")) }.count, 1)
    },
    test("coming forward looks again at what's older than a few seconds, and waking after a moment") {
        let world = try World()
        shown(world, seen: false)
        world.pass(10)
        world.github.forgetCalls()
        world.hub.activated()
        world.pass(1)
        expect(world.pulses.isEmpty)
        world.pass(10)
        world.hub.activated()
        world.settle()
        expectEqual(world.pulses.count, 1)
        world.github.forgetCalls()
        world.hub.woke()
        world.pass(1.5)
        expect(world.pulses.isEmpty)
        world.pass(1)
        expectEqual(world.pulses.count, 1)
    },
    test("a pull request on the plate alone is pulsed when the plate is asked, as its checks move nothing GitHub dates") {
        let world = try World()
        world.github.put(pull("acme/shop#500", by: "zed") { $0.checks = Checks(with(.running, "e2e")) })
        world.github.plate = Plate(mine: [Plate.Entry(name: name("acme/shop#500"), id: "PR_shop_500", title: "Cache the menu", updatedAt: .ago(hours: 1))])
        let board = world.open()
        board.editor.gitHub?.wantsPlate = true
        world.pass(2)
        world.github.change(name("acme/shop#500")) { $0.checks = Checks(with(.failed, "e2e")) }
        var whole: Bool?
        Task { whole = await board.editor.gitHub?.refresh(within: .seconds(8), plate: true) }
        spinRunLoop(until: { whole != nil })
        expectEqual(whole, true)
        expectEqual(world.hub.known(name("acme/shop#500")).fresh?.checks.failed.map(\.name), ["e2e"])
        world.github.change(name("acme/shop#500")) { $0.checks = Checks(passing()) }
        world.pass(301)
        expectEqual(world.hub.known(name("acme/shop#500")).fresh?.checks.failed.map(\.name), [])
    },
    test("a closed one is never called old while everything answers") {
        let world = try World()
        world.github.put(pull("acme/shop#432") { $0.state = .closed; $0.closedAt = acmeNow })
        world.open([pullCard("acme/shop#432")])
        world.pass(2)
        for minute in 1...35 {
            world.pass(60)
            expect(world.hub.known(name("acme/shop#432")).fresh != nil, "minute \(minute)")
        }
    },
])
