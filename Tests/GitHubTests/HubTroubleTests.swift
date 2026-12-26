@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import GitHub
import TestKit

@MainActor
private func shown(_ world: World) -> EditorHarness {
    world.github.put(pull("acme/shop#431"))
    let board = world.open([pullCard("acme/shop#431")])
    world.pass(1)
    world.github.forgetCalls()
    return board
}

private let first = PullName("acme/shop#431")!

/// acme/shop's pull requests 1 to `count`, each on a card of one board.
@MainActor @discardableResult
private func cards(_ count: Int, on world: World) -> EditorHarness {
    world.github.put((1...count).map { pull("acme/shop#\($0)") })
    let board = world.open()
    board.editor.transact { transaction in
        for number in 1...count { transaction.insert(ShapeRecord(id: ShapeID(), pullCard("acme/shop#\(number)", at: number))) }
    }
    return board
}

/// Whether what `board` shows could all be asked now, with what's on the person's plate.
@MainActor
private func refreshedWithPlate(_ board: EditorHarness) -> Bool {
    var whole: Bool?
    Task { whole = await board.editor.gitHub?.refresh(within: .seconds(8), plate: true) }
    spinRunLoop(until: { whole != nil })
    return whole == true
}

@MainActor let hubTroubleTests = Suite("Hub: trouble, and what it asks then", [
    test("offline keeps what was known, says when it's from, and is retried after 15, 30, 60, 120 and then every 300 seconds") {
        let world = try World()
        _ = shown(world)
        world.github.trouble = .offline
        let confirmed = world.clock.now
        world.pass(61)
        guard case .facts(_, let asOf?) = world.hub.known(first) else { return expect(false, "\(world.hub.known(first))") }
        expect(asOf <= confirmed, "\(asOf)")
        expectEqual(world.hub.trouble, .offline)
        world.github.forgetCalls()
        var times: [Int] = []
        for second in 1...1200 {
            let before = world.viewerCalls
            world.pass(1)
            if world.viewerCalls > before { times.append(second) }
        }
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }
        expectEqual(Array(gaps.prefix(5)), [30, 60, 120, 300, 300], "\(times)")
        world.github.trouble = nil
        world.pass(301)
        expect(world.hub.known(first).fresh != nil, "\(world.hub.known(first))")
        expectEqual(world.hub.trouble, nil)
    },
    test("gh signed out or missing is asked again every five minutes, and as the app comes forward") {
        let world = try World()
        _ = shown(world)
        world.github.trouble = .signedOut
        world.pass(61)
        let last = world.github.pulls[first].map { var facts = $0; facts.mergeState = .unknown; return facts }
        expectEqual(world.hub.known(first), .trouble(.signedOut, last: last))
        world.github.forgetCalls()
        world.pass(900)
        expectEqual(world.viewerCalls, 3)
        world.github.trouble = nil
        world.github.forgetCalls()
        world.hub.activated()
        world.settle()
        expectEqual(world.viewerCalls, 1)
        expectEqual(world.hub.trouble, nil)
    },
    test("signed in again, the cards stop saying so at once, while the rest is still being asked") {
        for trouble in [GitHubTrouble.signedOut, .notInstalled, .limited(until: acmeNow.addingTimeInterval(100))] {
            let world = try World()
            _ = shown(world)
            world.github.trouble = trouble
            world.pass(61)
            expectEqual(world.hub.trouble, trouble)
            world.github.trouble = nil
            world.github.isSlow = { $0 != .viewer }
            world.clock.advance(400)
            world.hub.activated()
            spinRunLoop(until: { world.github.waiting > 0 })
            expectEqual(world.hub.trouble, nil, "\(trouble)")
            expect(world.hub.known(first).facts != nil && world.hub.isAsking)
            world.github.isSlow = nil
            world.github.release()
            world.settle()
        }
    },
    test("with no network from the start a card says so, and nothing is kept of it") {
        let world = try World()
        world.github.trouble = .offline
        world.open([pullCard("acme/shop#431")])
        world.pass(2)
        expectEqual(world.hub.known(first), .trouble(.offline, last: nil))
        expectEqual(world.viewerCalls, 1)
    },
    test("few requests left slows the pulse to five minutes, and nearly none waits for the hour") {
        let world = try World()
        world.github.left = GitHubAllowance(left: 800, renewsAt: acmeNow.addingTimeInterval(3600))
        _ = shown(world)
        world.pass(600)
        expectEqual(world.pulses.count, 2)

        let used = try World()
        used.github.left = GitHubAllowance(left: 100, renewsAt: acmeNow.addingTimeInterval(1200))
        _ = shown(used)
        expectEqual(used.hub.trouble, .limited(until: acmeNow.addingTimeInterval(1200)))
        used.pass(1100)
        expect(used.github.calls.isEmpty, "\(used.github.calls)")
        used.github.left = GitHubAllowance(left: 5000, renewsAt: acmeNow.addingTimeInterval(4800))
        used.pass(120)
        expectEqual(used.hub.trouble, nil)
        expect(used.viewerCalls == 1)
    },
    test("what isn't there says so, and is asked again in a quarter of an hour") {
        let world = try World()
        world.open([pullCard("acme/shop#404"), repositoryCard("acme/nothing")])
        world.pass(1)
        expectEqual(world.hub.known(name("acme/shop#404")), .trouble(.notFound, last: nil))
        expectEqual(world.hub.known(repo("acme/nothing")), .trouble(.notFound, last: nil))
        world.github.forgetCalls()
        world.pass(890)
        expect(!world.github.calls.contains(.ids([name("acme/shop#404")])))
        world.github.put(pull("acme/shop#404"))
        world.pass(20)
        expectEqual(world.hub.known(name("acme/shop#404")).fresh?.name.number, 404)
    },
    test("another account signing in drops what was known") {
        let world = try World()
        _ = shown(world)
        world.github.login = "sam"
        world.github.holds = true
        world.pass(300)
        spinRunLoop(until: { world.github.waiting > 0 })
        world.github.release()
        spinRunLoop(until: { world.github.waiting > 0 })
        expectEqual(world.hub.viewer, "sam")
        expectEqual(world.hub.known(first), .waiting)
        world.github.holds = false
        world.github.release()
        world.settle()
    },
    test("refresh answers once everything is in") {
        let world = try World()
        let board = shown(world)
        world.github.change(first) { $0.title = "Refund shipping too" }
        var whole: Bool?
        Task { whole = await board.editor.gitHub?.refresh(within: .seconds(8)) }
        spinRunLoop(until: { whole != nil })
        expectEqual(whole, true)
        expectEqual(world.hub.known(first).fresh?.title, "Refund shipping too")
    },
    test("refresh answers false once the time is up, and what lands after is kept") {
        let world = try World()
        let board = shown(world)
        world.github.change(first) { $0.title = "Refund shipping too" }
        world.github.holds = true
        var whole: Bool?
        Task { whole = await board.editor.gitHub?.refresh(within: .seconds(8)) }
        spinRunLoop(until: { world.github.waiting > 0 })
        board.scheduler.advance(by: .seconds(8))
        spinRunLoop(until: { whole != nil })
        expectEqual(whole, false)
        world.github.holds = false
        world.github.release()
        world.settle()
        expectEqual(world.hub.known(first).facts?.title, "Refund shipping too")
    },
    test("refresh is false with no network, and true for a board with nothing of GitHub's") {
        let world = try World()
        let board = shown(world)
        let empty = world.open()
        world.github.trouble = .offline
        var whole: Bool?, nothing: Bool?
        Task { whole = await board.editor.gitHub?.refresh(within: .seconds(8)) }
        Task { nothing = await empty.editor.gitHub?.refresh(within: .seconds(8)) }
        spinRunLoop(until: { whole != nil && nothing != nil })
        expectEqual(whole, false)
        expectEqual(nothing, true)
    },
    test("a person's refresh asks everything at once") {
        let world = try World()
        _ = shown(world)
        world.hub.refreshNow()
        world.settle()
        expectEqual(world.wholes, [["PR_shop_431"]])
    },
    test("what this Mac noticed: since when it has conflicts or is behind, and not where it was so at first sight") {
        let world = try World()
        world.github.put([pull("acme/shop#431", by: "zed") { $0.mergeable = .conflicting; $0.mergeState = .behind }, pull("acme/shop#432", by: "zed")])
        world.open([pullCard("acme/shop#431"), pullCard("acme/shop#432")])
        world.pass(1)
        expectEqual(world.hub.noticed(first).conflictsSince, nil)
        expectEqual(world.hub.noticed(first).behindSince, nil)
        world.pass(120)
        world.github.change(name("acme/shop#432")) { $0.mergeable = .conflicting; $0.mergeState = .behind }
        world.pass(60)
        let since = try require(world.hub.noticed(name("acme/shop#432")).conflictsSince)
        expectEqual(world.hub.noticed(name("acme/shop#432")).behindSince, since)
        world.pass(120)
        expectEqual(world.hub.noticed(name("acme/shop#432")).conflictsSince, since)
        world.github.change(name("acme/shop#432")) { $0.mergeable = .yes; $0.mergeState = .clean }
        world.pass(60)
        expectEqual(world.hub.noticed(name("acme/shop#432")).conflictsSince, nil)
        expectEqual(world.hub.noticed(name("acme/shop#432")).behindSince, nil)
    },
    test("a conflict that comes with a new commit is noticed, though GitHub says nothing of merging at first") {
        let world = try World()
        _ = shown(world)
        world.github.change(first) { $0.head = commit("aaaaaaa"); $0.mergeable = .unknown }
        world.pass(60)
        world.github.change(first) { $0.mergeable = .conflicting }
        world.pass(30)
        expect(world.hub.noticed(first).conflictsSince != nil)
    },
    test("what this Mac noticed: the checks that passed on the commit before, and those that failed on this one") {
        let world = try World()
        _ = shown(world)
        expectEqual(world.hub.noticed(first).passedBefore, [])
        world.github.change(first) { $0.head = commit("aaaaaaa"); $0.checks = Checks(with(.failed, "e2e")) }
        world.pass(60)
        var noticed = world.hub.noticed(first)
        expect(noticed.passedBefore.contains("e2e") && noticed.passedBefore.count == 24, "\(noticed.passedBefore)")
        expectEqual(noticed.failedHere, ["e2e": 9217])
        world.github.change(first) { $0.checks = Checks(passing()) }
        world.pass(60)
        noticed = world.hub.noticed(first)
        expectEqual(noticed.failedHere, ["e2e": 9217], "one that passes now passed on a later try")
        expectEqual(noticed.head, commit("aaaaaaa"))
        expectEqual(noticed.headSeenAt.map { world.clock.now.timeIntervalSince($0) > 60 && world.clock.now.timeIntervalSince($0) <= 120 }, true)
        world.github.change(first) { $0.head = commit("bbbbbbb"); $0.checks = Checks(with(.running, "e2e")) }
        world.pass(60)
        expectEqual(world.hub.noticed(first).failedHere, [:])
        expect(world.hub.noticed(first).passedBefore.contains("e2e"))
    },
    test("a change a pulse saw isn't lost when asking for the whole of it then fails") {
        let world = try World()
        _ = shown(world)
        world.github.change(first) { $0.title = "Refund shipping too" }
        world.github.fails = { if case .pulls = $0 { .tooMuch } else { nil } }
        world.pass(61)
        expectEqual(world.hub.known(first).facts?.title, "Add refunds to orders")
        world.github.fails = nil
        world.pass(400)
        expectEqual(world.hub.known(first).fresh?.title, "Refund shipping too")
    },
    test("nor when the app quits between the two") {
        let folder = temporaryFolder(), before = try World(folder: folder)
        _ = shown(before)
        before.github.change(first) { $0.title = "Refund shipping too" }
        before.github.fails = { if case .pulls = $0 { .offline } else { nil } }
        before.pass(61)
        before.hub.flush()

        let world = try World(folder: folder)
        world.github.put(pull("acme/shop#431"))
        world.github.change(first) { $0.title = "Refund shipping too" }
        world.open([pullCard("acme/shop#431")])
        world.pass(2)
        expectEqual(world.hub.known(first).fresh?.title, "Refund shipping too")
    },
    test("a plate that times out is said to be unknown, asked again each minute, and stops nothing else") {
        let world = try World()
        world.github.put([pull("acme/shop#431", by: "zed") { $0.mergeState = .behind }, pull("acme/shop#500", by: "sam")])
        world.github.plate = Plate(asked: [Plate.Entry(name: name("acme/shop#500"), id: "PR_shop_500", title: "Cache the menu", updatedAt: .ago(hours: 1))])
        world.github.fails = { $0 == .plate ? .tooMuch : nil }
        let board = world.open([pullCard("acme/shop#431")])
        board.editor.gitHub?.wantsPlate = true
        world.pass(600)
        expectEqual(world.github.calls.filter { $0 == .plate }.count, 10)
        expect(world.hub.rounds < 30, "\(world.hub.rounds) rounds")
        expectEqual(world.hub.known(first).fresh?.mergeState, .behind)
        expect(!refreshedWithPlate(board))
        world.github.fails = nil
        expect(refreshedWithPlate(board))
        expectEqual(world.hub.plate?.asked.count, 1)
    },
    test("an older plate isn't given as fresh when asking for it times out") {
        let world = try World()
        let board = shown(world)
        expect(refreshedWithPlate(board))
        world.github.fails = { $0 == .plate ? .tooMuch : nil }
        expect(!refreshedWithPlate(board))
    },
    test("whose account it is, timing out, is said on the cards and asked for less and less often") {
        let world = try World()
        world.github.put(pull("acme/shop#431"))
        world.github.fails = { $0 == .viewer ? .tooMuch : nil }
        let board = world.open([pullCard("acme/shop#431")])
        board.editor.gitHub?.wantsPlate = true
        world.pass(2)
        expectEqual(world.hub.known(first), .trouble(.server(504), last: nil))
        world.pass(598)
        expect(world.viewerCalls <= 7, "\(world.viewerCalls) calls")
        expect(world.hub.rounds <= 10, "\(world.hub.rounds) rounds")
        world.github.fails = nil
        world.pass(301)
        expectEqual(world.hub.viewer, "zed")
        expect(world.hub.known(first).fresh != nil, "\(world.hub.known(first))")
    },
    test("one pull request that always fails says so on its own card, and stops nothing else") {
        let world = try World()
        world.github.put(shop())
        world.github.put(pull("acme/shop#40"))
        world.github.fails = { if case .pulls(let ids) = $0, ids.contains("PR_shop_3") { .tooMuch } else { nil } }
        let board = cards(12, on: world)
        world.put(repositoryCard("acme/shop", at: 20), on: board)
        world.put(stackCard("acme/shop#40", at: 21), on: board)
        board.editor.gitHub?.wantsPlate = true
        world.pass(2)
        for number in 1...12 where number != 3 { expect(world.hub.known(name("acme/shop#\(number)")).fresh != nil, "#\(number)") }
        expectEqual(world.hub.known(name("acme/shop#3")), .trouble(.tooMuch, last: nil))
        expectEqual(world.hub.known(repo("acme/shop")).fresh?.id, "R_shop")
        expectEqual(world.hub.known(StackName(name("acme/shop#40"))).fresh?.rows.count, 1)
        expect(world.github.calls.contains(.plate))
        expectEqual(world.hub.trouble, nil)
        world.github.forgetCalls()
        world.pass(600)
        expectEqual(world.wholes.filter { $0.contains("PR_shop_3") }.count, 2)
        expect(world.hub.rounds < 40, "\(world.hub.rounds) rounds")
        expectEqual(world.github.calls.filter { $0 == .repositories([repo("acme/shop")]) }.count, 2)
        expect(!refreshedWithPlate(board))
        world.github.fails = nil
        expect(refreshedWithPlate(board))
        expect(world.hub.known(name("acme/shop#3")).fresh != nil)
    },
    test("one that got no answer is asked last and by itself, so a refresh of the rest doesn't wait for it") {
        let world = try World()
        let slow = name("acme/shop#3")
        world.github.put(shop())
        world.github.fails = { if case .pulls(let ids) = $0, ids.contains("PR_shop_3") { .tooMuch } else { nil } }
        let board = cards(12, on: world)
        world.put(repositoryCard("acme/shop", at: 20), on: board)
        world.pass(2)
        world.github.fails = nil
        world.github.isSlow = { if case .pulls(let ids) = $0 { ids.contains("PR_shop_3") } else { false } }
        world.github.forgetCalls()
        let asked = world.clock.now
        var whole: Bool?
        Task { whole = await board.editor.gitHub?.refresh(within: .seconds(8)) }
        spinRunLoop(until: { world.github.waiting > 0 })
        expectEqual(world.wholes.last, ["PR_shop_3"])
        expect(world.github.calls.contains(.repositories([repo("acme/shop")])), "\(world.github.calls)")
        world.clock.advance(9)
        board.scheduler.advance(by: .seconds(9))
        spinRunLoop(until: { whole != nil })
        expectEqual(whole, false, "it says it isn't all in")
        for number in 1...12 where number != 3 { expect(world.hub.isWhole(GitHubWants(pulls: [name("acme/shop#\(number)")]), since: asked), "#\(number)") }
        world.github.isSlow = nil
        world.github.release()
        world.settle()
        expect(world.hub.known(slow).fresh != nil, "\(world.hub.known(slow))")
        // Asking for another doesn't ask for it again before its time.
        world.github.fails = { if case .pulls(let ids) = $0, ids.contains("PR_shop_3") { .tooMuch } else { nil } }
        world.hub.refreshNow()
        world.settle()
        world.github.forgetCalls()
        whole = nil
        Task { whole = await world.hub.refresh(GitHubWants(pulls: [first, name("acme/shop#1")]), within: .seconds(8)) }
        spinRunLoop(until: { whole != nil })
        expect(!world.wholes.contains { $0.contains("PR_shop_3") }, "\(world.wholes)")
    },
    test("an answer under way when a refresh asks is no answer to it, though it lands in time") {
        let world = try World()
        let board = shown(world)
        world.put(repositoryCard("acme/shop", at: 1), on: board)
        world.github.isSlow = { if case .pulls = $0 { true } else { false } }
        world.github.change(first) { $0.title = "Add refunds" }
        world.clock.advance(61)
        board.scheduler.advance(by: .seconds(61))
        spinRunLoop(until: { world.github.waiting > 0 })
        world.clock.advance(2)
        let asked = world.clock.now
        var whole: Bool?, isAsked = false
        Task {
            isAsked = true
            whole = await world.hub.refresh(GitHubWants(pulls: [first]), within: .seconds(8))
        }
        spinRunLoop(until: { isAsked })
        // It lands, and the round goes on with something slow.
        world.github.isSlow = { if case .repositories = $0 { true } else { false } }
        world.hub.refreshNow()
        world.github.release()
        spinRunLoop(until: { world.hub.known(first).facts?.title == "Add refunds" && world.github.waiting > 0 })
        board.scheduler.advance(by: .seconds(9))
        spinRunLoop(until: { whole != nil })
        expectEqual(whole, false)
        expect(!world.hub.isWhole(GitHubWants(pulls: [first]), since: asked))
        world.github.isSlow = nil
        world.github.release()
        spinRunLoop(until: { world.hub.isWhole(GitHubWants(pulls: [first]), since: asked) })
        world.settle()
    },
    test("one whose id got no answer, asked for again, is had whole in the same round") {
        let world = try World()
        world.github.fails = { if case .ids(let names) = $0, names.contains(name("acme/shop#3")) { .tooMuch } else { nil } }
        let board = cards(4, on: world)
        world.pass(2)
        world.github.fails = nil
        var whole: Bool?
        Task { whole = await board.editor.gitHub?.refresh(within: .seconds(8)) }
        spinRunLoop(until: { whole != nil })
        expectEqual(whole, true)
        world.settle()
    },
    test("what's on the plate and got no answer as the network went is asked for once it's back") {
        let world = try World()
        let board = world.open([pullCard("acme/shop#431")])
        world.github.put([pull("acme/shop#431"), pull("acme/web#77")])
        world.github.plate = Plate(asked: [Plate.Entry(name: name("acme/web#77"), id: "PR_web_77", title: "Upgrade", updatedAt: acmeNow)])
        world.github.fails = { if case .pulls(let ids) = $0, ids.contains("PR_web_77") { .offline } else { nil } }
        board.editor.gitHub?.wantsPlate = true
        world.pass(2)
        expectEqual(world.hub.trouble, .offline)
        world.github.fails = nil
        world.pass(20)
        expectEqual(world.hub.trouble, nil)
        expect(world.hub.known(name("acme/web#77")).fresh != nil, "\(world.hub.known(name("acme/web#77")))")
    },
    test("a name whose id can't be had says so too, and is asked again every five minutes") {
        let world = try World()
        world.github.fails = { if case .ids(let names) = $0, names.contains(name("acme/shop#3")) { .tooMuch } else { nil } }
        cards(4, on: world)
        world.pass(2)
        expectEqual(world.hub.known(name("acme/shop#3")), .trouble(.tooMuch, last: nil))
        for number in [1, 2, 4] { expect(world.hub.known(name("acme/shop#\(number)")).fresh != nil, "#\(number)") }
        world.github.forgetCalls()
        world.pass(600)
        expectEqual(world.github.calls.filter { $0 == .ids([name("acme/shop#3")]) }.count, 2)
        expect(world.hub.rounds < 30, "\(world.hub.rounds) rounds")
        world.github.fails = nil
        world.pass(301)
        expect(world.hub.known(name("acme/shop#3")).fresh != nil)
    },
    test("a repository, a chain's open ones or a base branch that always fails says so, and stops nothing else") {
        let world = try World()
        world.github.put(shop())
        world.github.put(pull("acme/shop#431"))
        world.github.fails = {
            switch $0 {
            case .openPulls, .branch: .tooMuch
            case .repositories(let names) where names.contains(repo("acme/web")): .tooMuch
            default: nil
            }
        }
        let board = world.open([stackCard("acme/shop#431"), repositoryCard("acme/shop", at: 1), repositoryCard("acme/web", at: 2)])
        board.editor.gitHub?.watchBase("release", of: repo("acme/shop"))
        board.editor.gitHub?.wantsPlate = true
        world.pass(2)
        expectEqual(world.hub.known(repo("acme/shop")).fresh?.id, "R_shop")
        expectEqual(world.hub.known(repo("acme/web")), .trouble(.tooMuch, last: nil))
        expectEqual(world.hub.known(StackName(name("acme/shop#431"))), .trouble(.tooMuch, last: nil))
        expectEqual(world.hub.branch("release", of: repo("acme/shop")), .trouble(.tooMuch, last: nil))
        expect(world.github.calls.contains(.plate))
        world.pass(598)
        expect(world.hub.rounds < 30, "\(world.hub.rounds) rounds")
    },
    test("GitHub slow for everything stops the round after three in a row") {
        let world = try World()
        world.github.fails = { if case .pulls = $0 { .tooMuch } else { nil } }
        cards(8, on: world)
        world.pass(2)
        expectEqual(world.wholes.filter { $0.count == 1 }.count, 3)
        expect(!world.github.calls.contains { if case .pulses = $0 { true } else { false } })
        world.github.fails = nil
        world.pass(400)
        for number in 1...8 { expect(world.hub.known(name("acme/shop#\(number)")).fresh != nil, "#\(number)") }
    },
    test("a failure early in a round leaves repositories to be asked when GitHub answers again") {
        for failing in ["pulls", "repositories", "branch"] {
            let world = try World()
            world.github.put(shop())
            world.github.put(pull("acme/shop#431"))
            world.github.fails = { call in
                switch call {
                case .pulls where failing == "pulls", .repositories where failing == "repositories", .branch where failing == "branch": .offline
                default: nil
                }
            }
            let board = world.open([pullCard("acme/shop#431"), repositoryCard("acme/shop", at: 1)])
            board.editor.gitHub?.watchBase("release", of: repo("acme/shop"))
            world.github.branches["acme/shop/release"] = BranchFacts(name: "release", head: commit("1234567"), headAt: .ago(hours: 2))
            world.pass(2)
            world.github.fails = nil
            world.pass(40)
            expect(world.hub.known(repo("acme/shop")).fresh != nil, "\(failing): \(world.hub.known(repo("acme/shop")))")
            expect(world.hub.branch("release", of: repo("acme/shop")).fresh != nil, "\(failing)")
        }
    },
    test("a call that keeps failing after the account is known is retried less and less often, and what a card says stays") {
        let world = try World()
        world.github.fails = { if case .repositories = $0 { .server(500) } else { nil } }
        world.open([repositoryCard("acme/shop")])
        world.pass(2)
        var times: [Int] = []
        for second in 1...1200 {
            let before = world.viewerCalls
            world.pass(1)
            if world.viewerCalls > before { times.append(second) }
            expectEqual(world.hub.known(repo("acme/shop")), .trouble(.server(500), last: nil))
        }
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }
        expectEqual(Array(gaps.prefix(4)), [30, 60, 120, 300], "\(times)")
    },
])
