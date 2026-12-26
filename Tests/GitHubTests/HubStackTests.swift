@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import GitHub
import TestKit

/// A stack of GitHub's own on acme/shop: #447, #448 on it, #449 on that.
@MainActor
private func stacked(_ world: World) -> StackFacts {
    let stack = StackFacts(number: 7, id: "S_7", rows: [447, 448, 449].map { StackFacts.Row(name: name("acme/shop#\($0)"), id: "PR_shop_\($0)") })
    world.github.put([447, 448, 449].map { number in pull("acme/shop#\(number)") { $0.stack = stack } })
    return stack
}

/// A chain made by hand: each based on the branch of the one below.
@MainActor
private func chained(_ world: World) {
    world.github.put([pull("acme/shop#451") { $0.headBranch = "one" }, pull("acme/shop#452") { $0.headBranch = "two"; $0.base = "one" },
                      pull("acme/shop#453") { $0.headBranch = "three"; $0.base = "two" }, pull("acme/shop#460") { $0.headBranch = "other" }])
}

private func stack(_ text: String) -> StackName { StackName(name(text)) }

@MainActor let hubStackTests = Suite("Hub: stacks", [
    test("a stack is asked with the pull request that names it, then its rows whole, with their merge state") {
        let world = try World()
        _ = stacked(world)
        world.github.change(name("acme/shop#449")) { $0.mergeState = .blocked }
        world.open([stackCard("acme/shop#447")])
        world.pass(1)
        expectEqual(world.wholes.first, ["PR_shop_447"])
        expectEqual(Set(world.wholes.flatMap { $0 }), ["PR_shop_447", "PR_shop_448", "PR_shop_449"])
        expectEqual(world.hub.known(stack("acme/shop#447")).fresh?.rows.map(\.name.number), [447, 448, 449])
        expectEqual(world.hub.known(stack("acme/shop#449")).fresh?.number, 7)
        expectEqual(world.hub.known(name("acme/shop#449")).fresh?.mergeState, .blocked)
        expect(!world.github.calls.contains { if case .openPulls = $0 { true } else if case .stack = $0 { true } else { false } })
        world.github.forgetCalls()
        world.pass(120)
        let rows = world.ids("acme/shop#447", "acme/shop#448", "acme/shop#449")
        expectEqual(world.pulses.map { $0.sorted() }, [rows, rows])
        expect(world.wholes.isEmpty, "\(world.wholes)")
    },
    test("once the pull request a card names has left its stack, the stack is asked by its own id") {
        let world = try World()
        var facts = stacked(world)
        world.open([stackCard("acme/shop#447")])
        world.pass(1)
        facts.rows.removeFirst()
        world.github.stacks["S_7"] = facts
        world.github.change(name("acme/shop#447")) { $0.stack = nil; $0.state = .closed }
        for number in [448, 449] { world.github.change(name("acme/shop#\(number)")) { $0.stack = facts } }
        world.github.forgetCalls()
        world.pass(60)
        expect(world.github.calls.contains(.stack("S_7")), "\(world.github.calls)")
        expectEqual(world.hub.known(stack("acme/shop#447")).facts?.rows.map(\.name.number), [448, 449])
    },
    test("a chain made by hand is worked out from the open pull requests, and keeps the ones seen to merge") {
        let world = try World()
        chained(world)
        world.open([stackCard("acme/shop#452")])
        world.pass(1)
        expectEqual(world.hub.known(stack("acme/shop#452")).fresh?.rows.map(\.name.number), [451, 452, 453])
        expectEqual(world.hub.known(stack("acme/shop#452")).fresh?.number, nil)
        expect(world.github.calls.contains(.openPulls(repo("acme/shop"))))
        world.github.change(name("acme/shop#451")) { $0.state = .merged; $0.mergedAt = acmeNow; $0.mergedBy = "zed" }
        world.github.change(name("acme/shop#452")) { $0.base = "main" }
        world.pass(65)
        let rows = try require(world.hub.known(stack("acme/shop#452")).facts?.rows)
        expectEqual(rows.map(\.name.number), [451, 452, 453])
        expectEqual(rows.map(\.state), [.merged, .open, .open])
        expectEqual(rows.first?.mergedBy, "zed")
        // The one that names it merges too: it's found by the rows that are left.
        world.github.change(name("acme/shop#452")) { $0.state = .merged; $0.mergedAt = acmeNow }
        world.github.change(name("acme/shop#453")) { $0.base = "main" }
        world.pass(65)
        expectEqual(world.hub.known(stack("acme/shop#452")).facts?.rows.map(\.state), [.merged, .merged, .open])
    },
    test("a chain made by hand is asked for every five minutes, and a stack of GitHub's never is") {
        let world = try World()
        chained(world)
        world.open([stackCard("acme/shop#452")])
        world.pass(1)
        world.github.forgetCalls()
        world.pass(600)
        expectEqual(world.github.calls.filter { $0 == .openPulls(repo("acme/shop")) }.count, 2)
    },
    test("a pull request in no stack at all is a stack of one") {
        let world = try World()
        world.github.put(pull("acme/shop#431"))
        world.open([stackCard("acme/shop#431")])
        world.pass(1)
        expectEqual(world.hub.known(stack("acme/shop#431")).fresh?.rows.map(\.name.number), [431])
    },
    test("the rows count as on the board, and a stack card's face is drawn again when one of them changes") {
        let world = try World()
        _ = stacked(world)
        let board = world.open()
        let id = world.put(stackCard("acme/shop#447"), on: board)
        let other = world.put(pullCard("acme/shop#460", at: 1), on: board)
        world.github.put(pull("acme/shop#460"))
        world.pass(1)
        let gitHub = try require(board.editor.gitHub)
        expect(gitHub.hasCard(name("acme/shop#449")))
        expectEqual(gitHub.stackCard(holding: name("acme/shop#448")), id)
        expectEqual(gitHub.cards(of: name("acme/shop#448")), [])
        expectEqual(gitHub.cards(of: name("acme/shop#460")), [other])
        expect(gitHub.knowsEveryStack)
        world.github.change(name("acme/shop#449")) { $0.title = "Say so on the receipt" }
        world.pass(60)
        expectEqual(gitHub.redrawn, [id])
    },
    test("a stack whose lowest has merged stays fresh by the pulses of the rest") {
        let world = try World()
        var facts = stacked(world)
        facts.rows[0].state = .merged
        world.github.change(name("acme/shop#447")) { $0.state = .merged; $0.mergedAt = acmeNow; $0.stack = facts }
        for number in [448, 449] { world.github.change(name("acme/shop#\(number)")) { $0.stack = facts } }
        world.open([stackCard("acme/shop#447")])
        world.pass(2)
        for minute in 1...35 {
            world.pass(60)
            expect(world.hub.known(stack("acme/shop#447")).fresh != nil, "minute \(minute)")
        }
        world.github.trouble = .offline
        world.pass(120)
        expectEqual(world.hub.known(stack("acme/shop#447")).fresh, nil)
    },
    test("a stack whose others have all left it, its lowest merged, is asked for again and not called fresh as it was") {
        let world = try World()
        var facts = stacked(world)
        facts.rows[0].state = .merged
        world.github.change(name("acme/shop#447")) { $0.state = .merged; $0.mergedAt = acmeNow; $0.stack = facts }
        for number in [448, 449] { world.github.change(name("acme/shop#\(number)")) { $0.stack = facts } }
        world.open([stackCard("acme/shop#447")])
        world.pass(2)
        facts.rows.removeLast(2)
        world.github.change(name("acme/shop#447")) { $0.stack = facts }
        for number in [448, 449] { world.github.change(name("acme/shop#\(number)")) { $0.stack = nil } }
        world.pass(65)
        expectEqual(world.hub.known(stack("acme/shop#447")).fresh?.rows.map(\.name.number), [447])
    },
    test("a stack that has all merged is never old, and one with a closed row isn't while everything answers") {
        for last in [PullFacts.State.merged, .closed] {
            let world = try World()
            var facts = stacked(world)
            for index in 0..<3 { facts.rows[index].state = index < 2 ? .merged : last }
            for (index, number) in [447, 448, 449].enumerated() {
                world.github.change(name("acme/shop#\(number)")) {
                    $0.state = facts.rows[index].state
                    $0.mergedAt = $0.state == .merged ? acmeNow : nil
                    $0.stack = facts
                }
            }
            world.open([stackCard("acme/shop#447")])
            world.pass(2)
            for minute in 1...35 {
                world.pass(60)
                expect(world.hub.known(stack("acme/shop#447")).fresh != nil, "\(last), minute \(minute)")
            }
            world.clock.advance(86400)
            world.hub.visibilityChanged(false)
            if last == .merged { expect(world.hub.known(stack("acme/shop#447")).fresh != nil, "a day on") }
        }
    },
])
