import Adornments
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import GitHub
import TestKit

/// A desk whose board has a group asking for zed's reviews, with `names` asked of zed, oldest first.
@MainActor
private func reviewing(_ names: String..., question: String = "reviews for zed") throws -> (GroupDesk, EditorHarness, ShapeID) {
    let desk = GroupDesk()
    for (index, name) in names.enumerated() { desk.there(desk.asked(name, days: Double(names.count - index))) }
    desk.plate(asked: names)
    let board = try desk.open()
    let group = board.group(question)
    desk.pass()
    return (desk, board, group)
}

/// Each step undone and redone leaves the board as it was before it and after it.
@MainActor
private func expectOneStep(_ board: EditorHarness, _ name: String, before: CanvasFile, file: StaticString = #fileID, line: UInt = #line) {
    let after = board.editor.file
    expectEqual(board.editor.undoHistory.undoName, name, file: file, line: line)
    board.editor.undo()
    expectEqual(board.editor.file, before, "undone", file: file, line: line)
    board.editor.redo()
    expectEqual(board.editor.file, after, "redone", file: file, line: line)
}

@MainActor let groupTests = Suite("Groups that know what's missing", [
    test("a group with a question for this account says what isn't on the board, the longest waiting first; nothing until it can be told") {
        let desk = GroupDesk()
        desk.there(desk.asked("acme/shop#2", days: 1), desk.asked("acme/shop#1", days: 4))
        desk.plate(asked: ["acme/shop#2", "acme/shop#1"])
        let board = try desk.open()
        desk.github.holds = true
        let group = board.group("reviews for ZED"), theirs = board.group("reviews for priya"), plain = board.group(nil)
        expectEqual(board.missing(group), nil, "nothing is known yet")
        expectEqual(chip(on: group, board), nil)
        desk.github.holds = false
        desk.github.release()
        desk.pass()
        expectEqual(board.missing(group), ["acme/shop#1", "acme/shop#2"])
        expectEqual(board.missing(theirs), nil, "another's question offers nothing here")
        expectEqual(board.missing(plain), nil)
        expectEqual(chip(on: group, board)?.text, "2 more")
        expectEqual(chip(on: group, board)?.spokenName, "Add 2 from GitHub")
        expectEqual(chip(on: theirs, board), nil)
        expectEqual(desk.hub.plate?.asked.count, 2)
    },
    test("the plate is asked for only while a group asks about this account") {
        let desk = GroupDesk()
        let board = try desk.open()
        board.group(nil)
        desk.pass()
        expectEqual(desk.github.calls, [], "a board with no question asks nothing")
        board.group("reviews for priya")
        desk.pass()
        // Whose account it is had to be asked first, and nothing is wanted once it's known.
        expectEqual(board.editor.gitHub?.wantsPlate, false)
        desk.github.forgetCalls()
        desk.pass(700)
        expectEqual(desk.github.calls.filter { $0 == .plate }.count, 0)
        let mine = board.group("mine for zed")
        desk.pass()
        expectEqual(board.editor.gitHub?.wantsPlate, true)
        expect(desk.github.calls.contains(.plate))
        board.delete(mine)
        expectEqual(board.editor.gitHub?.wantsPlate, false)
        board.editor.undo()
        expectEqual(board.editor.gitHub?.wantsPlate, true)
    },
    test("reviews are others' where it's the person's turn: asked by name, or reviewed and changed or answered since, never a team's") {
        let desk = GroupDesk()
        desk.there(desk.asked("acme/shop#1"),
                   pull("acme/shop#2") { $0.asked = [Ask(.team("acme/platform"), at: .ago(days: 1))] },
                   pull("acme/shop#3") { $0.myReview = review("zed", .commented, of: "0ld") },
                   pull("acme/shop#4") { $0.myReview = review("zed", .commented) },
                   pull("acme/shop#5", by: "zed") { $0.asked = [ask("zed")] },
                   pull("acme/shop#6") { $0.asked = [ask("zed")]; $0.state = .closed; $0.closedAt = .ago(days: 2) },
                   pull("acme/shop#7"))
        desk.plate(asked: ["acme/shop#1", "acme/shop#5", "acme/shop#6"], team: ["acme/shop#2"], reviewed: ["acme/shop#3", "acme/shop#4"])
        let board = try desk.open()
        let group = board.group("reviews for zed")
        desk.pass()
        expectEqual(board.missing(group).map(Set.init), ["acme/shop#1", "acme/shop#3"])
    },
    test("mine are the person's open ones, drafts too, and nobody else's") {
        let desk = GroupDesk()
        desk.there(pull("acme/shop#1", by: "zed") { $0.isDraft = true }, readyPull("acme/shop#2"),
                   pull("acme/shop#3", by: "zed") { $0.state = .merged; $0.mergedAt = .ago(days: 1) }, desk.asked("acme/shop#4"))
        desk.plate(asked: ["acme/shop#4"], mine: ["acme/shop#1", "acme/shop#2", "acme/shop#3"])
        let board = try desk.open()
        let group = board.group("mine for zed")
        desk.pass()
        expectEqual(board.missing(group).map(Set.init), ["acme/shop#1", "acme/shop#2"])
    },
    test("a query asks for any of the plate it means, however it's theirs, and only an open one") {
        let desk = GroupDesk()
        desk.there(pull("acme/shop#1", by: "zed") { $0.checks = Checks(with(.failed, "lint")) },
                   pull("acme/shop#2") { $0.asked = [Ask(.team("acme/platform"), at: .ago(days: 1))]; $0.checks = Checks(with(.failed, "lint")) },
                   desk.asked("acme/shop#3"),
                   pull("acme/shop#4", by: "zed") { $0.checks = Checks(with(.failed, "lint")); $0.state = .merged; $0.mergedAt = .ago(days: 1) })
        desk.plate(asked: ["acme/shop#3"], mine: ["acme/shop#1", "acme/shop#4"], team: ["acme/shop#2"])
        let board = try desk.open()
        let red = board.group("[checks=failed] for zed"), either = board.group("[checks=failed][author=zed], [number=3] for zed", CGRect(x: 700, y: 100, width: 400, height: 500))
        let theirs = board.group("[checks=failed] for priya", CGRect(x: 1200, y: 100, width: 300, height: 500))
        desk.pass()
        expectEqual(board.missing(red).map(Set.init), ["acme/shop#1", "acme/shop#2"])
        expectEqual(board.missing(either).map(Set.init), ["acme/shop#1", "acme/shop#3"])
        expectEqual(board.missing(theirs), nil, "somebody else's plate isn't this person's to see")
        expectEqual(chip(on: red, board)?.text, "2 more")
        // GitHub says something else, and the group follows.
        desk.github.change(name("acme/shop#2")) { $0.checks = Checks(passing()) }
        desk.pass(400)
        expectEqual(board.missing(red), ["acme/shop#1"])
    },
    test("a query's answer isn't lost to one whose checks GitHub cuts short, nor to one whose repository has another name now") {
        let desk = GroupDesk()
        desk.there(pull("acme/shop#1", by: "zed") { $0.checks = Checks(with(.failed, "e2e")) },
                   pull("acme/shop#2", by: "zed") { $0.checks = Checks(passing(100), isCut: true) })
        let moved = pull("acme/store#3", by: "zed") { $0.checks = Checks(with(.failed, "e2e")) }
        desk.there(moved)
        desk.plate(mine: ["acme/shop#1", "acme/shop#2"])
        desk.github.plate.mine.append(Plate.Entry(name: name("acme/old#3"), id: moved.id, title: moved.title, updatedAt: moved.createdAt))
        let board = try desk.open()
        let group = board.group("[failed~=e2e] for zed")
        desk.pass()
        expectEqual(board.missing(group).map(Set.init), ["acme/shop#1", "acme/store#3"])
    },
    test("one taken off isn't offered to a query again until something is asked of the person") {
        let desk = GroupDesk()
        desk.there(desk.asked("acme/shop#1"), pull("acme/shop#2", by: "zed"))
        desk.plate(asked: ["acme/shop#1"], mine: ["acme/shop#2"])
        let board = try desk.open()
        let group = board.group("[state=open] for zed")
        let card = board.pullCard("acme/shop#2", at: CGPoint(x: 120, y: 160), in: group)
        desk.pass()
        expectEqual(board.missing(group), ["acme/shop#1"])
        board.delete(card)
        expectEqual(board.missing(group), ["acme/shop#1"])
    },
    test("a query that can't be asked of a pull request by itself offers nothing, and says why") {
        let desk = GroupDesk()
        desk.there(desk.asked("acme/shop#1"))
        desk.plate(asked: ["acme/shop#1"])
        let board = try desk.open()
        for query in ["[chekcs=failed]", "corral pull-request", ":edge-to(*)", ":selected", "[checks="] {
            let question = try require(GroupQuestion("\(query) for zed"), query)
            expect(board.groups.refusal(of: question) != nil, query)
            let group = board.group(question.text)
            desk.pass()
            expectEqual(board.missing(group), nil, query)
            board.delete(group)
        }
        expectEqual(board.groups.refusal(of: try require(GroupQuestion("reviews for zed"))), nil)
        expectEqual(board.groups.refusal(of: try require(GroupQuestion("[checks=failed]:not([draft]) for zed"))), nil)
    },
    test("one on any board of the file, or in a stack card's rows, counts as there; a candidate nobody can find is passed over") {
        let desk = GroupDesk()
        desk.there(desk.asked("acme/shop#1"), desk.asked("acme/shop#2"), desk.asked("acme/shop#3"), desk.asked("acme/shop#4"))
        desk.github.stacks["S_7"] = stack(["acme/shop#2", "acme/shop#9"])
        desk.plate(asked: ["acme/shop#1", "acme/shop#2", "acme/shop#3", "acme/shop#4", "acme/shop#99"])
        desk.github.change(name("acme/shop#2")) { $0.stack = stack(["acme/shop#2", "acme/shop#9"]) }
        let host = ShapeID()
        let inside = ShapeRecord(PullRequestCard(frame: CGRect(x: 0, y: 0, width: 360, height: 121), pull: name("acme/shop#3")))
        let owner = ShapeRecord(id: host, PullRequestCard(frame: CGRect(x: 900, y: 900, width: 360, height: 121), pull: name("acme/shop#4")))
        let board = try desk.open(CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(owner)]),
                                             children: [host: CanvasDocument(shapes: [AnyShapeRecord(inside)])]))
        let group = board.group("reviews for zed")
        desk.pass()
        expectEqual(board.missing(group), ["acme/shop#1", "acme/shop#2"])
        board.put(StackCard(frame: CGRect(x: 900, y: 100, width: 360, height: 200), of: StackName(name("acme/shop#2"))))
        desk.pass()
        expectEqual(board.missing(group), ["acme/shop#1"])
        board.editor.undo()
        expectEqual(board.missing(group), ["acme/shop#1", "acme/shop#2"])
        board.editor.redo()
        expectEqual(board.missing(group), ["acme/shop#1"])
    },
    test("nothing is said while a stack card's rows aren't known") {
        let (desk, board, group) = try reviewing("acme/shop#1")
        desk.github.holds = true
        board.put(StackCard(frame: CGRect(x: 900, y: 100, width: 360, height: 200), of: StackName(name("acme/web#50"))))
        expectEqual(board.missing(group), nil)
        expectEqual(chip(on: group, board), nil)
    },
    test("pressing the chip adds them, one step, ten at most, and the chip says the rest") {
        let names = (1...12).map { "acme/shop#\($0)" }
        let desk = GroupDesk()
        for (index, name) in names.enumerated() { desk.there(desk.asked(name, days: Double(20 - index))) }
        desk.plate(asked: names)
        let board = try desk.open()
        let group = board.group("reviews for zed", CGRect(x: 0, y: 0, width: 420, height: 300))
        desk.pass()
        expectEqual(chip(on: group, board)?.text, "12 more")
        expectEqual(chip(on: group, board)?.spokenName, "Add 10 from GitHub")
        let before = board.editor.file
        let frame = try require(board.editor.adornmentFrames(of: group).first { $0.label.systemImage == "plus" }).rect
        board.click(at: CGPoint(x: frame.midX, y: frame.midY))
        desk.pass()
        expectEqual(board.members(of: group).map { $0.props.pull?.text }, Array(names.prefix(10)))
        expectEqual(chip(on: group, board)?.text, "2 more")
        expectOneStep(board, "Add from GitHub", before: before)
    },
    test("add fills the first hole in reading order by the cards' own spacing, and the group stays as it is") {
        let (desk, board, group) = try reviewing("acme/shop#9")
        // Three in a column, 16 apart (under each pill), the middle one gone.
        board.pullCard("acme/shop#1", at: CGPoint(x: 120, y: 160), in: group)
        board.pullCard("acme/shop#2", at: CGPoint(x: 120, y: 488), in: group)
        desk.pass()
        let before = board.editor.file, frame = board.frame(of: group)
        let added = try board.groups.add([.pull(name("acme/shop#9"))], to: group)
        expectEqual(board.frame(of: added.made[0].card).origin, CGPoint(x: 120, y: 281 + 14 + 27))
        expectEqual(board.frame(of: group), frame)
        expectOneStep(board, "Add from GitHub", before: before)
    },
    test("with no hole the card goes under, the group grows, and what's below moves as growing a frame moves it") {
        let (desk, board, group) = try reviewing("acme/shop#9")
        let small = board.group(nil, CGRect(x: 100, y: 800, width: 400, height: 150))
        board.editor.transact { $0.update(group, as: Corral.self) { $0.frame = CGRect(x: 100, y: 100, width: 400, height: 190) } }
        board.pullCard("acme/shop#1", at: CGPoint(x: 120, y: 147), in: group)
        desk.pass()
        let before = board.editor.file
        let added = try board.groups.add([.pull(name("acme/shop#9"))], to: group, byAgent: true)
        let card = board.frame(of: added.made[0].card)
        expectEqual(card.origin, CGPoint(x: 120, y: 147 + 121 + 14 + 27))
        expectEqual(board.editor.holder(of: added.made[0].card), group)
        expect(board.frame(of: group).maxY >= card.maxY + 20, "the group holds it")
        expectEqual(board.frame(of: small).minY, 800, "nothing was in the way")
        expectOneStep(board, "Add from GitHub", before: before)
    },
    test("what's there already is left where it is and reported, and adding only that is no step") {
        let (desk, board, group) = try reviewing("acme/shop#1", "acme/shop#2")
        let elsewhere = board.pullCard("acme/shop#1", at: CGPoint(x: 900, y: 100))
        let stacked = board.put(StackCard(frame: CGRect(x: 900, y: 400, width: 360, height: 200), of: StackName(name("acme/shop#2"))))
        desk.pass()
        let revision = board.editor.revision
        let added = try board.groups.add([.pull(name("acme/shop#1")), .pull(name("Acme/Shop#2")), .stack(StackName(name("acme/shop#2")))], to: group)
        expectEqual(added.made.map(\.card), [])
        expectEqual(Set(added.there.map(\.card)), [elsewhere, stacked])
        expectEqual(board.editor.revision, revision)
    },
    test("a pull request and the stack that holds it, asked for together, are one card") {
        let desk = GroupDesk()
        desk.there(pull("acme/shop#1") { $0.asked = [ask("zed")]; $0.stack = stack(["acme/shop#1", "acme/shop#2"]) })
        desk.plate(asked: ["acme/shop#1"])
        let board = try desk.open()
        let group = board.group("reviews for zed")
        desk.pass()
        let added = try board.groups.add([.pull(name("acme/shop#1")), .stack(StackName(name("acme/shop#1")))], to: group)
        expectEqual(added.made.count, 1)
        expectEqual(added.cards.map(\.card), [added.made[0].card, added.made[0].card])
    },
    test("one stack asked for by two of its rows is one card") {
        let desk = GroupDesk()
        desk.there(pull("acme/shop#1") { $0.asked = [ask("zed")]; $0.stack = stack(["acme/shop#1", "acme/shop#2"]) })
        desk.plate(asked: ["acme/shop#1"])
        let board = try desk.open()
        let group = board.group("reviews for zed")
        desk.pass()
        let added = try board.groups.add([.stack(StackName(name("acme/shop#1"))), .stack(StackName(name("acme/shop#2")))], to: group)
        expectEqual(added.made.count, 1)
        expectEqual(added.cards.map(\.card), [added.made[0].card, added.made[0].card])
    },
    test("with no group, cards go beside what's on the board, not on it") {
        let (desk, board, _) = try reviewing("acme/shop#1", "acme/shop#2")
        let shapes = board.editor.document.shapes.compactMap(\.box)
        let added = try board.groups.add([.pull(name("acme/shop#1")), .pull(name("acme/shop#2"))], to: nil)
        desk.pass()
        let made = added.made.map { board.frame(of: $0.card) }
        expect(made.allSatisfy { card in !shapes.contains { $0.intersects(card) } }, "\(made)")
        expect(!made[0].intersects(made[1]))
        expectEqual(board.editor.undoHistory.undoName, "Add from GitHub")
    },
    test("too many, a shape that holds nothing and a locked group add nothing") {
        let (_, board, group) = try reviewing("acme/shop#1")
        let box = board.put(Box(CGRect(x: 900, y: 100, width: 100, height: 100)))
        let revision = board.editor.revision
        let many = (1...11).map { GitHubGroups.Item.pull(name("acme/web#\($0)")) }
        expectThrows(GitHubGroups.Refusal.tooMany) { try board.groups.add(many, to: group) }
        expectThrows(GitHubGroups.Refusal.noGroup) { try board.groups.add([.pull(name("acme/shop#1"))], to: box) }
        board.editor.transact { $0.update(group) { $0[Frozen.self] = true } }
        board.editor.undoHistory.seal()
        expectThrows(GitHubGroups.Refusal.readOnly) { try board.groups.add([.pull(name("acme/shop#1"))], to: group) }
        let frame = try require(board.editor.adornmentFrames(of: group).first { $0.label.systemImage == "plus" }, "the chip still shows").rect
        board.click(at: CGPoint(x: frame.midX, y: frame.midY))
        expectEqual(board.members(of: group).count, 0)
        expectEqual(board.editor.revision, revision + 1, "the freezing alone")
        expect(board.editor.drawingOffset(of: group) != .zero, "it shakes")
    },
    test("the layout: a gap is the cards' own, else fourteen; an empty group takes the first card at its top left") {
        let (desk, board, group) = try reviewing("acme/shop#9", "acme/shop#8", "acme/shop#7")
        board.editor.transact { $0.update(group, as: Corral.self) { $0.frame = CGRect(x: 0, y: 0, width: 800, height: 300) } }
        desk.pass()
        let added = try board.groups.add(["acme/shop#9", "acme/shop#8", "acme/shop#7"].map { .pull(name($0)) }, to: group)
        expectEqual(added.made.map { board.frame(of: $0.card).origin },
                    [CGPoint(x: 20, y: 41), CGPoint(x: 394, y: 41), CGPoint(x: 20, y: 41 + 121 + 14 + 27)])
    },
    test("cards added together to a container that keeps a line stand first in it, in the order asked for, and nothing under it is pushed further than it grew") {
        let desk = GroupDesk()
        desk.there(desk.asked("acme/shop#1", days: 3), desk.asked("acme/shop#2", days: 2), desk.asked("acme/shop#3", days: 1))
        desk.plate(asked: ["acme/shop#1", "acme/shop#2", "acme/shop#3"])
        let board = try desk.open(), column = board.put(Ladder(at: CGPoint(x: 100, y: 100))), old = board.put(Box(CGRect(x: 900, y: 900, width: 100, height: 40)))
        board.editor.put([old], in: column)
        let foot = board.frame(of: column).maxY, below = board.put(Box(CGRect(x: 100, y: foot + 40, width: 100, height: 40)))
        desk.pass()
        let added = try board.groups.add(["acme/shop#1", "acme/shop#2", "acme/shop#3"].map { .pull(name($0)) }, to: column)
        expectEqual(board.editor.shapeContext.line(in: column)?.ids, added.made.map(\.card) + [old])
        expectEqual(board.frame(of: below).minY, board.frame(of: column).maxY + 40)
        expectEqual(board.editor.undoHistory.undoName, "Add from GitHub")
    },
    test("the question is kept to what it can be, and clearing it in the panel's step is one undo") {
        let desk = GroupDesk()
        let board = try desk.open()
        expectEqual(GroupQuestion("reviews for zed")?.text, "reviews for zed")
        expectEqual(GroupQuestion("reviews of zed"), nil)
        expectEqual(GroupQuestion("[headline*=\"for good\"] for zed"), GroupQuestion(.query("[headline*=\"for good\"]"), for: "zed"))
        expectEqual(GroupQuestion(" for zed"), nil)
        let group = board.group("mine for zed"), box = board.put(Box(CGRect(x: 0, y: 900, width: 100, height: 100)))
        board.editor.transact { $0.update(box) { $0[GroupAsks.self] = GroupQuestion("mine for zed") } }
        expectEqual(board.editor.file.record(box)?[GroupAsks.self], nil, "only what holds shapes asks")
        expectEqual(board.editor.file.record(group)?[GroupAsks.self]?.what, .mine)
    },
    test("a commit that touches no card and no group judges nothing again, however big the board is") {
        let desk = GroupDesk()
        desk.there(desk.asked("acme/shop#1"))
        desk.plate(asked: ["acme/shop#1"])
        let boxes = (0..<10_000).map { (index: Int) -> AnyShapeRecord in
            let corner = CGPoint(x: CGFloat(index % 100) * 50, y: 2000 + CGFloat(index / 100) * 50)
            return AnyShapeRecord(ShapeRecord(Box(CGRect(origin: corner, size: CGSize(width: 40, height: 40)))))
        }
        let board = try desk.open(CanvasFile(root: CanvasDocument(shapes: boxes)))
        let group = board.group("reviews for zed")
        desk.pass()
        expectEqual(board.missing(group), ["acme/shop#1"])
        let moved = boxes[0].id, judged = board.groups.judged
        let revision = board.groups.revision
        let time = threadCPUTime {
            for _ in 0..<50 {
                board.editor.transact("Move") { $0.translate([moved], by: CGPoint(x: 1, y: 0)) }
                _ = board.missing(group)
                _ = board.editor.adornmentFrames(of: group)
            }
        }
        expectEqual(board.groups.judged, judged)
        expectEqual(board.groups.revision, revision)
        expect(time < .milliseconds(100), "\(time) for fifty commits")
    },
])
