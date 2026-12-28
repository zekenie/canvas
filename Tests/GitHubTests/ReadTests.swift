import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Foundation
import GitHub
import Selection
import TestKit

private let odd = "Fix \"quotes\"\nand $(rm -rf ~) `id`; --at \\n"

@MainActor let readTests = Suite("canvas github, the read", [
    test("a card of yours says what it shows, its checks and reviews, the token for a line, and why it may not be landed") {
        let a = try Agents()
        a.github.put(readyPull { pull in
            pull.asked = [ask("lena")]
            pull.asked.append(Ask(.team("acme/platform"), at: .ago(days: 1)))
        })
        let id = a.card("acme/shop#458")
        let read = try a.read()
        expectEqual(read["viewer"], "zed")
        expectEqual(read["asOf"], "2026-12-09T13:20:00Z")
        expectEqual(read["stale"], false)
        expectEqual(read["trouble"], nil)
        expectEqual(read["mayRerun"], ["acme/shop": "never asked"])
        let card = try require(read["cards"]?.arrayValue?.first)
        expectEqual(card["id"]?.stringValue, Agents.id(id))
        expectEqual(card["kind"], "pull-request")
        expectEqual(card["name"], "acme/shop#458")
        expectEqual(card["title"], "Show stock on the cart page")
        expectEqual(card["author"], "zed")
        expectEqual(card["turn"], "theirs")
        expectEqual(card["line"], "Waiting on acme/platform")
        expectEqual(card["since"], "1 day")
        expectEqual(card["state"], "open")
        expectEqual(card["head"]?.stringValue, commit("9c1d2ef"))
        expectEqual(card["base"], "main")
        expectEqual(card["checks"], ["passed": 24, "running": 0])
        expectEqual(card["reviews"], ["priya: approved"])
        expectEqual(card["waitingOn"], ["lena", "acme/platform"])
        expectEqual(card["about"], "458@9c1d2ef")
        expectEqual(card["selected"], nil)
        expectEqual(card["conflicts"], nil)
        expectEqual(card["land"], ["no": ["not allowed yet", "#458 waiting on lena", "#458 waiting on acme/platform"]])
    },
    test("a failed job has its ids and whether it may be run again; comments are ids, an outsider's marked") {
        let a = try Agents()
        a.github.put(readyPull { pull in
            pull.checks = Checks(with(.failed, "e2e"))
            pull.remarks = [remark("sam", at: .ago(hours: 2), id: 5501), remark("drive-by", at: .ago(hours: 1), id: 5502, member: false)]
            pull.threads = [thread(remark("maya", at: .ago(minutes: 30), id: 5503))]
            pull.reviews = [review("lena", .changesRequested, onLines: 0, id: 7002)]
        })
        let id = a.card("acme/shop#458", drawn: "0123abc")
        let card = try a.shown(id)
        expectEqual(card["checks"]?["failed"], [["name": "e2e", "job": 9217, "run": 921, "attempt": 1, "rerun": ["no": "never asked"]]])
        expectEqual(card["asks"], [["by": "sam", "comment": 5501], ["by": "lena", "review": 7002], ["by": "drive-by", "comment": 5502, "outsider": true],
                                   ["by": "maya", "comment": 5503, "onLine": true]])
        expectEqual(card["drawing"], ["at": "0123abc", "behind": true])
        expectEqual(card["about"], "458@9c1d2ef;9217")
    },
    test("a title, a check's name and a login full of quotes, newlines and $() are plain strings in the JSON") {
        let a = try Agents()
        a.github.put(pull("acme/shop#431", odd, by: odd) { $0.checks = Checks([Check(odd, .failed, job: 1, run: 2, event: "pull_request", attempt: 1)]) })
        let id = a.card("acme/shop#431")
        let card = try a.shown(id)
        expectEqual(card["title"]?.stringValue, odd)
        expectEqual(card["author"]?.stringValue, odd)
        expectEqual(card["checks"]?["failed"]?.arrayValue?.first?["name"]?.stringValue, odd)
        let read = try a.read()
        expectEqual(try JSONDecoder().decode(JSON.self, from: Data(read.compactText.utf8)), read)
    },
    test("a stack has its rows lowest first, how many merged, its line and one verdict, on the stack") {
        let a = try Agents()
        let id = a.loginStack { $0.checks = Checks(with(.failed, "migrations")) }
        let card = try a.shown(id)
        expectEqual(card["kind"], "stack")
        expectEqual(card["name"], "acme/shop#447 stack")
        expectEqual(card["heading"], "Login")
        expectEqual(card["merged"], "1 of 3")
        expectEqual(card["turn"], "yours")
        expectEqual(card["line"], "#450 migrations failed")
        let rows = card["rows"]?.arrayValue ?? []
        expectEqual(rows.compactMap { $0["name"]?.stringValue }, ["acme/shop#447", "acme/shop#450", "acme/shop#451"])
        expectEqual(rows.compactMap { $0["state"]?.stringValue }, ["merged", "open", "open"])
        expectEqual(rows.compactMap { $0["about"]?.stringValue }, ["447@9c1d2ef", "450@9c1d2ef;9217", "451@9c1d2ef"])
        expect(rows.allSatisfy { $0["land"] == nil && $0["id"] == nil }, "a row has no verdict and no id")
        expectEqual(card["byHand"], nil)
        expectEqual(try a.land(id), ["not allowed yet", "#450 migrations failed"])
    },
    test("a repository says its main branch, its release and what's open, and never that a job of it may be run again") {
        let a = try Agents()
        a.github.put(shop { $0.main.checks = Checks(with(.failed, "e2e")) })
        let id = a.repositoryCard("acme/shop")
        try a.answer("github allow rerun")
        let card = try a.shown(id)
        expectEqual(card["name"], "acme/shop")
        expectEqual(card["turn"], "yours")
        expectEqual(card["line"], "e2e failed on main")
        expectEqual(card["head"]?.stringValue, commit("6b0a3f1"))
        expectEqual(card["failed"]?.arrayValue?.first?["rerun"], ["no": "only a pull request's own checks"])
        expectEqual(card["latestRelease"], ["tag": "v4.12.0", "at": "2026-12-08T13:20:00Z"])
        expectEqual(card["open"], 18)
        expectEqual(card["about"], "main@6b0a3f1;9217")
    },
    test("it waits eight seconds, then says stale, and nothing stale is a yes") {
        let a = try Agents()
        a.github.put(readyPull())
        let id = a.card("acme/shop#458")
        try a.answer("github allow land", "--card", Agents.id(id), "--at", "458@9c1d2ef")
        expectEqual(try a.land(id), ["yes #458"])
        a.clock.advance(1000)
        a.github.holds = true
        let editor = a.editor
        var said: JSON?
        Task { @MainActor in said = try? await editor.registry.runAutomationCommand("github", params: .object([:]), editor: editor) }
        spinRunLoop(until: { a.github.waiting > 0 })
        a.h.scheduler.advance(by: .seconds(7))
        expect(said == nil, "it waits")
        a.h.scheduler.advance(by: .seconds(2))
        spinRunLoop(until: { said != nil })
        let read = try require(said)
        expectEqual(read["stale"], true)
        expectEqual(read["trouble"], "GitHub didn't answer")
        let no = read["cards"]?.arrayValue?.first?["land"]?["no"]?.arrayValue?.compactMap(\.stringValue) ?? []
        expect(no.contains("what's known of #458 isn't fresh"), "\(no)")
        a.github.holds = false
        a.github.release()
        spinRunLoop(until: { !a.hub.isAsking })
    },
    test("facts confirmed a minute or two ago are no yes in an answer that says it's stale") {
        let a = try Agents()
        a.github.put(readyPull { $0.mergeMethod = "squash" })
        a.github.put(pull("acme/shop#431") { $0.checks = Checks(with(.failed, "e2e")) })
        let ready = a.card("acme/shop#458"), failed = a.card("acme/shop#431")
        let stacked = a.loginStack()
        try a.answer("github allow land", "--card", Agents.id(ready), "--at", "458@9c1d2ef")
        try a.allowLogin(stacked)
        try a.answer("github allow rerun")
        expectEqual(try a.land(ready), ["yes #458"])
        expectEqual(try a.shown(failed)["checks"]?["failed"]?.arrayValue?.first?["rerun"], true)
        a.clock.advance(120)
        a.github.holds = true
        let editor = a.editor
        var said: JSON?
        Task { @MainActor in said = try? await editor.registry.runAutomationCommand("github", params: .object([:]), editor: editor) }
        spinRunLoop(until: { a.github.waiting > 0 })
        a.h.scheduler.advance(by: .seconds(9))
        spinRunLoop(until: { said != nil })
        let read = try require(said)
        expectEqual(read["stale"], true)
        @MainActor func card(_ id: ShapeID) -> JSON? { read["cards"]?.arrayValue?.first { $0["id"]?.stringValue == Agents.id(id) } }
        expectEqual(card(ready)?["land"], ["no": ["what's known of #458 isn't fresh"]])
        expectEqual(card(stacked)?["land"], ["no": ["what's known of #450 isn't fresh"]])
        expectEqual(card(failed)?["checks"]?["failed"]?.arrayValue?.first?["rerun"], ["no": "what's known of it isn't fresh"])
        a.github.holds = false
        a.github.release()
        spinRunLoop(until: { !a.hub.isAsking })
        expectEqual(try a.land(ready), ["yes #458"])
    },
    test("one GitHub never answers for, on another card or the plate, leaves the others' verdicts as they are, and a card by itself isn't stale") {
        for call in ["card", "plate"] {
            let a = try Agents()
            a.github.put([readyPull(), pull("acme/shop#900")])
            a.github.put(pull("acme/shop#431") { $0.checks = Checks(with(.failed, "e2e")) })
            let ready = a.card("acme/shop#458"), failed = a.card("acme/shop#431"), stacked = a.loginStack()
            if call == "card" { a.card("acme/shop#900") }
            a.group("To review", around: [], asking: "reviews for zed")
            try a.answer("github allow land", "--card", Agents.id(ready), "--at", "458@9c1d2ef")
            try a.allowLogin(stacked)
            try a.answer("github allow rerun")
            a.github.fails = {
                switch $0 {
                case .pulls(let ids) where call == "card" && ids.contains("PR_shop_900"): .tooMuch
                case .plate where call == "plate": .tooMuch
                default: nil
                }
            }
            for _ in 0..<2 {
                a.clock.advance(120)
                let read = try a.read()
                expectEqual(read["stale"], true, call)
                @MainActor func card(_ id: ShapeID) -> JSON? { read["cards"]?.arrayValue?.first { $0["id"]?.stringValue == Agents.id(id) } }
                expectEqual(card(ready)?["land"]?["number"], 458, call)
                expectEqual(card(stacked)?["land"]?["number"], 450, call)
                expectEqual(card(failed)?["checks"]?["failed"]?.arrayValue?.first?["rerun"], true, call)
            }
            a.clock.advance(120)
            for id in [ready, stacked] {
                let read = try a.read("--card", Agents.id(id))
                expectEqual(read["stale"], false, call)
                expectEqual(read["trouble"], nil, call)
                expect(read["cards"]?.arrayValue?.first?["land"]?["number"] != nil, call)
            }
            let watched = Agents.id(failed)
            _ = try a.read("--watching", watched, "--every", "5")
            expectEqual(try a.read("--watching", watched, "--every", "5"), ["nothing new": true], call)
        }
    },
    test("a plate that's still being asked for when the time is up is unknown, not empty") {
        let a = try Agents()
        a.github.put(readyPull())
        a.card("acme/shop#458")
        a.github.isSlow = { $0 == .plate }
        let editor = a.editor
        var said: JSON?
        Task { @MainActor in said = try? await editor.registry.runAutomationCommand("github", params: ["plate": true], editor: editor) }
        spinRunLoop(until: { a.github.waiting > 0 })
        a.h.scheduler.advance(by: .seconds(9))
        spinRunLoop(until: { said != nil })
        expectEqual(said?["stale"], true)
        expectEqual(said?["trouble"], "GitHub didn't answer")
        a.github.isSlow = nil
        a.github.release()
        spinRunLoop(until: { !a.hub.isAsking })
        expectEqual(try a.read("--plate")["stale"], false)
    },
    test("a stack's no names the one above that isn't fresh, and what a line is about doesn't make its card's read stale") {
        let a = try Agents()
        a.github.put([readyPull(), pull("acme/shop#900")])
        let stacked = a.loginStack()
        let ready = a.card("acme/shop#458", says: "After #900", about: "900@9c1d2ef")
        try a.allowLogin(stacked)
        try a.answer("github allow land", "--card", Agents.id(ready), "--at", "458@9c1d2ef")
        a.clock.advance(120)
        a.github.fails = { if case .pulls(let ids) = $0, ids.contains("PR_shop_451") || ids.contains("PR_shop_900") { .tooMuch } else { nil } }
        expectEqual(try a.land(stacked), ["what's known of #451 isn't fresh"])
        let read = try a.read("--card", Agents.id(ready))
        expectEqual(read["stale"], false)
        expectEqual(read["cards"]?.arrayValue?.first?["land"]?["number"], 458)
        // Nor does saying yes to one ask for the other.
        a.github.forgetCalls()
        try a.answer("github allow land", "--card", Agents.id(ready), "--at", "458@9c1d2ef")
        expect(!a.github.calls.contains { if case .pulls(let ids) = $0 { ids.contains("PR_shop_900") } else { false } }, "\(a.github.calls)")
    },
    test("a yes to landing needs the branch it goes into confirmed too") {
        let a = try Agents()
        a.github.put(readyPull())
        let id = a.card("acme/shop#458")
        try a.answer("github allow land", "--card", Agents.id(id), "--at", "458@9c1d2ef")
        expectEqual(try a.land(id), ["yes #458"])
        a.clock.advance(120)
        a.github.fails = { if case .branch = $0 { .tooMuch } else { nil } }
        expectEqual(try a.land(id), ["what's known of main isn't fresh"])
    },
    test("offline it says so, stale, and a card GitHub hasn't is its name and why") {
        let a = try Agents()
        a.github.put(readyPull())
        let id = a.card("acme/shop#458"), gone = a.card("acme/shop#999")
        let lost = try a.shown(gone)
        expectEqual(lost.objectValue?.keys.sorted(), ["id", "kind", "name", "trouble"])
        expectEqual(lost["trouble"], "Not found, or no access")
        a.github.trouble = .offline
        let read = try a.read("--card", Agents.id(id))
        expectEqual(read["stale"], true)
        expectEqual(read["trouble"], "Offline")
        expectEqual(read["cards"]?.arrayValue?.count, 1)
        let no = read["cards"]?.arrayValue?.first?["land"]?["no"]?.arrayValue?.compactMap(\.stringValue) ?? []
        expect(no.contains("what's known of #458 isn't fresh"), "\(no)")
    },
    test("an id that isn't a card, a shape that isn't one and another board's card are refused") {
        let a = try Agents(), other = try Agents()
        a.github.put(readyPull())
        let theirs = other.card("acme/shop#458"), box = a.group("Plans", around: [])
        expect(try a.refusal("github", "--card", Agents.id(ShapeID())).hasPrefix("unknown_id"))
        expect(try a.refusal("github", "--card", Agents.id(box)).hasPrefix("invalid_value"))
        expect(try a.refusal("github", "--card", Agents.id(theirs)).hasPrefix("unknown_id"))
        expect(try a.refusal("github allow land", "--card", Agents.id(theirs), "--no").hasPrefix("unknown_id"))
        expect(try a.refusal("github allow land", "--card", Agents.id(box), "--no").hasPrefix("invalid_value"))
        expect(try a.refusal("github unwatch", "--card", Agents.id(box)).hasPrefix("invalid_value"))
        expectEqual(a.hub.answers.all().count, 0)
    },
    test("cards say their group and whether they're selected; a group with a question is listed with it") {
        let a = try Agents()
        a.github.put([pull("acme/shop#431"), pull("acme/shop#432")])
        let first = a.card("acme/shop#431"), second = a.card("acme/shop#432")
        let reviews = a.group("To review", around: [first], asking: "reviews for zed")
        let empty = a.group("Mine", around: [], asking: "mine for zed")
        a.group("Notes", around: [])
        a.editor.selectedShapeIDs = [second]
        let read = try a.read()
        let cards = (read["cards"]?.arrayValue ?? []).sorted { $0["name"]?.stringValue ?? "" < $1["name"]?.stringValue ?? "" }
        expectEqual(cards.map { $0["in"]?.stringValue }, ["To review", nil])
        expectEqual(cards.map { $0["selected"]?.boolValue }, [nil, true])
        expectEqual(read["groups"], [["id": .string(Agents.id(reviews)), "name": "To review", "asks": "reviews for zed", "more": []],
                                     ["id": .string(Agents.id(empty)), "name": "Mine", "asks": "mine for zed", "more": []]])
        expectEqual(read["removedByYou"], nil)
        expectEqual(read["plate"], nil)
    },
    test("--plate lists each of yours once, under how it's yours, with its stack and whether it's on the board") {
        let a = try Agents()
        a.loginStack()
        a.github.put([pull("acme/shop#431") { $0.asked = [ask("zed")] }, pull("acme/web#12", "Upgrade to React 20", by: "sam")])
        @MainActor func entry(_ text: String, _ title: String) -> Plate.Entry {
            Plate.Entry(name: name(text), id: a.github.pulls[name(text)]!.id, title: title, updatedAt: .ago(hours: 1))
        }
        a.github.plate = Plate(mine: [entry("acme/shop#450", "Show stock on the cart page")], asked: [entry("acme/shop#431", "Add refunds to orders")],
                               team: [entry("acme/web#12", "Upgrade to React 20")], reviewed: [entry("acme/shop#431", "Add refunds to orders")], isCut: true)
        let plate = try require(try a.read("--plate")["plate"])
        expectEqual(plate["yours"]?.arrayValue?.first?["stack"], "acme/shop#447 stack")
        expectEqual(plate["yours"]?.arrayValue?.first?["onBoard"], true)
        expectEqual(plate["askedOfYou"]?.arrayValue?.map { $0["line"]?.stringValue }, ["Waiting on you"])
        expectEqual(plate["askedOfYou"]?.arrayValue?.first?["about"], "431@9c1d2ef")
        expectEqual(plate["reviewedByYou"], [])
        expectEqual(plate["askedOfYourTeam"]?.arrayValue?.map { $0["name"]?.stringValue }, ["acme/web#12"])
        expectEqual(plate["cut"], true)
    },
    test("a query says which cards are read, and which of the plate") {
        let a = try Agents()
        a.github.put([pull("acme/shop#431") { $0.asked = [ask("zed")] }, pull("acme/shop#432", by: "zed"), pull("acme/shop#433", by: "sam")])
        let first = a.card("acme/shop#431"), second = a.card("acme/shop#432")
        a.group("To review", around: [first], asking: "reviews for zed")
        a.group("Mine", around: [second], asking: "mine for zed")
        a.github.plate = Plate(mine: [Plate.Entry(name: name("acme/shop#432"), id: "PR_shop_432", title: "", updatedAt: .ago(hours: 1))],
                               team: [Plate.Entry(name: name("acme/shop#433"), id: "PR_shop_433", title: "", updatedAt: .ago(hours: 1)),
                                      Plate.Entry(name: name("acme/shop#434"), id: "PR_shop_434", title: "", updatedAt: .ago(hours: 1))])
        _ = try a.read()
        let mine = try a.read("[author=zed]")
        expectEqual(mine["cards"]?.arrayValue?.map { $0["name"] }, ["acme/shop#432"])
        expectEqual(mine["groups"]?.arrayValue?.map { $0["name"] }, ["Mine"], "the groups those cards are in")
        expectEqual(mine["warnings"], nil)
        expectEqual(try a.read("[author=nobody]")["cards"], [])
        let plate = try require(try a.read("[author=sam]", "--plate")["plate"])
        expectEqual(plate["askedOfYourTeam"]?.arrayValue?.map { $0["name"] }, ["acme/shop#433"])
        expectEqual(plate["yours"], [])
        expectEqual(plate["unanswered"], ["acme/shop#434"], "GitHub said nothing of that one")
        expect(try a.refusal("github", "[authr=zed]").hasPrefix("unknown_attribute"))
        expect(try a.refusal("github", "[author=zed]", "--card", Agents.id(first)).hasPrefix("invalid_value"))
        expect(try a.refusal("github", "basket pull-request", "--plate").hasPrefix("unsupported"), "the plate's are on no board")
    },
    test("clearing by a query takes only what it finds, and still keeps what isn't finished") {
        let a = try Agents()
        a.github.put(["acme/shop#431", "acme/shop#432", "acme/shop#433"].map { text in
            pull(text, by: text == "acme/shop#432" ? "sam" : "priya") {
                guard text != "acme/shop#433" else { return }
                $0.state = .merged
                $0.mergedAt = .ago(days: 3)
            }
        })
        for text in ["acme/shop#431", "acme/shop#432", "acme/shop#433"] { a.card(text) }
        _ = try a.read()
        expectEqual(try a.answer("github clear", "[author=priya]")["cleared"], ["acme/shop#431"])
        expectEqual(Set(GitHubNames.onBoard(a.editor)), ["acme/shop#432", "acme/shop#433"])
        expect(try a.refusal("github clear", "[authr=priya]").hasPrefix("unknown_attribute"))
        a.card("acme/shop#999")
        let short = try a.answer("github clear", "[author=priya]")
        expect(short["warnings"]?.arrayValue?.first?.stringValue?.contains("1 shape") == true, "one nobody can say the author of is said: \(short)")
        expectEqual(Set(GitHubNames.onBoard(a.editor)), ["acme/shop#432", "acme/shop#433", "acme/shop#999"])
    },
    test("a group's question that can't be asked is said, with why") {
        let a = try Agents()
        let group = a.group("Red", around: [], asking: "[chekcs=failed] for zed")
        let read = try a.read()["groups"]?.arrayValue?.first
        expectEqual(read?["id"], .string(Agents.id(group)))
        expect(read?["trouble"]?.stringValue?.contains("chekcs") == true, "\(String(describing: read))")
        expectEqual(read?["more"], nil)
    },
    test("the commands say what they take, and refuse what doesn't go together") {
        let a = try Agents()
        let commands = a.editor.registry.automationCommands.filter { $0.name.hasPrefix("github") }
        expectEqual(commands.map(\.name), ["github", "github add", "github search", "github clear", "github allow rerun", "github allow land", "github unwatch"])
        expect(commands.allSatisfy { !$0.summary.isEmpty && !$0.examples.isEmpty })
        for command in commands {
            for example in command.examples { expect(example.command.hasPrefix("canvas \(command.name)"), example.command) }
        }
        let id = a.card("acme/shop#431")
        expect(try a.refusal("github", "--watching", Agents.id(id)).hasPrefix("invalid_value"))
        expect(try a.refusal("github", "--every", "5").hasPrefix("invalid_value"))
        expect(try a.refusal("github", "--watching", Agents.id(id), "--every", "5", "--plate").hasPrefix("invalid_value"))
    },
])

@MainActor let readBoardTests = Suite("canvas github add and clear", [
    test("a name that isn't one, one GitHub hasn't and more than ten add nothing") {
        let a = try Agents()
        a.github.put(pull("acme/shop#431"))
        expect(try a.refusal("github add", "acme shop").hasPrefix("invalid_value"))
        expect(try a.refusal("github add", "acme/shop#431", "acme/shop#999").hasPrefix("invalid_value: acme/shop#999"))
        expect(try a.refusal("github add", "acme/nothing").hasPrefix("invalid_value: acme/nothing"))
        expect(try a.refusal("github add", arguments: (1...11).map { "acme/shop#\($0)" }).hasPrefix("too_many"))
        expectEqual(a.editor.document.shapes.count, 0)
        a.github.trouble = .offline
        expect(try a.refusal("github add", "acme/shop#432").hasPrefix("unavailable"))
    },
    test("add puts cards in a group by its title or beside what's there, in one step, and says what it did in the order asked") {
        let a = try Agents()
        a.loginStack()
        a.github.put([pull("acme/shop#431") { $0.asked = [ask("zed")] }, pull("acme/shop#432") { $0.asked = [ask("zed")] }])
        a.github.put(shop())
        let first = a.card("acme/shop#431"), group = a.group("To review", around: [first], asking: "reviews for zed")
        let added = try a.answer("github add", "acme/shop#431", "acme/shop#432", "acme/shop#451 stack", "acme/shop", "--to", "To review")["added"]?.arrayValue ?? []
        expectEqual(a.editor.undoHistory.undoName, "Add from GitHub")
        expectEqual(added.compactMap { $0["did"]?.stringValue }, ["was there already", "added", "was there already", "added"])
        expectEqual(added.compactMap { $0["kind"]?.stringValue }, ["pull-request", "pull-request", "stack", "repository"])
        expectEqual(added.compactMap { $0["name"]?.stringValue }, ["acme/shop#431", "acme/shop#432", "acme/shop#447 stack", "acme/shop"])
        expectEqual(added.map { $0["in"]?.stringValue }, ["To review", "To review", nil, "To review"])
        expectEqual(a.editor.document.shapes.filter { a.editor.holder(of: $0.id) == group }.count, 3)
        // What an agent put there is on no group's list of missing ones, and a second time is no step.
        expectEqual(try a.read()["groups"]?.arrayValue?.first?["more"], [])
        try a.answer("github add", "acme/shop#432", "--to", Agents.id(group))
        a.editor.undo()
        expectEqual(a.editor.document.shapes.filter { a.editor.holder(of: $0.id) == group }.count, 1)
    },
    test("a new stack is named by its lowest pull request and as tall as its rows, and one pull request of it added with it is that card") {
        let a = try Agents()
        let there = a.loginStack()
        a.editor.transact { $0.delete([there]) }
        let added = try a.answer("github add", "acme/shop#451 stack", "acme/shop#450")["added"]?.arrayValue ?? []
        expectEqual(added.compactMap { $0["name"]?.stringValue }, ["acme/shop#447 stack", "acme/shop#447 stack"])
        expectEqual(Set(added.compactMap { $0["id"]?.stringValue }).count, 1)
        let card = try require(a.editor.document.shapes.compactMap { $0.typed(as: StackCard.self) }.first)
        expectEqual(card.props.of, StackName(name("acme/shop#447")))
        expect(card.props.frame.height > 200, "three rows fit in \(card.props.frame.height)")
    },
    test("a card and a name nothing has aren't groups to add to, and nothing is added") {
        let a = try Agents()
        a.github.put([pull("acme/shop#431"), pull("acme/shop#432")])
        let card = a.card("acme/shop#431")
        a.group("To review", around: [card])
        let count = a.editor.document.shapes.count
        expect(try a.refusal("github add", "acme/shop#432", "--to", Agents.id(card)).hasPrefix("invalid_value"))
        expect(try a.refusal("github add", "acme/shop#432", "--to", "Nowhere").contains("Nowhere"))
        expectEqual(a.editor.document.shapes.count, count)
    },
    test("clear takes off what finished before today, says what keeps the rest, and only what was taken off by hand is removed by you") {
        let a = try Agents()
        a.github.put([pull("acme/shop#431") { $0.state = .merged; $0.mergedAt = .ago(hours: 40) }, pull("acme/shop#432") { $0.state = .merged; $0.mergedAt = .ago(hours: 1) },
                      pull("acme/shop#433"), pull("acme/shop#434") { $0.asked = [ask("zed")] }])
        let old = a.card("acme/shop#431"), today = a.card("acme/shop#432"), open = a.card("acme/shop#433"), asked = a.card("acme/shop#434")
        a.group("To review", around: [today], asking: "reviews for zed")
        let read = try a.read()
        expectEqual(read["cards"]?.arrayValue?.first { $0["id"]?.stringValue == Agents.id(old) }?["clear"], true)
        expectEqual(read["cards"]?.arrayValue?.first { $0["id"]?.stringValue == Agents.id(today) }?["clear"], ["no": "from tomorrow"])
        expectEqual(read["cards"]?.arrayValue?.first { $0["id"]?.stringValue == Agents.id(open) }?["clear"], nil)
        expectEqual(try a.answer("github clear"), ["cleared": ["acme/shop#431"], "kept": [["name": "acme/shop#432", "why": "from tomorrow"]]])
        expectEqual(a.editor.document[old] == nil, true)
        a.editor.transact("Delete") { $0.delete([asked]) }
        let after = try a.read()
        expectEqual(after["removedByYou"]?.arrayValue?.compactMap { $0["name"]?.stringValue }, ["acme/shop#434"])
        expectEqual(after["groups"]?.arrayValue?.first?["more"], [])
        try a.answer("github add", "acme/shop#434")
        expectEqual(try a.read()["removedByYou"], nil)
    },
    test("clearing a group says what's kept in a group inside it") {
        let a = try Agents()
        a.github.put([pull("acme/shop#431") { $0.state = .merged; $0.mergedAt = .ago(hours: 1) }, pull("acme/shop#432") { $0.state = .merged; $0.mergedAt = .ago(hours: 1) }])
        let inside = a.card("acme/shop#431")
        a.card("acme/shop#432")
        let login = a.group("Login", around: [inside])
        a.group("Work", around: [login])
        _ = try a.read()
        let kept: JSON = ["cleared": [], "kept": [["name": "acme/shop#431", "why": "from tomorrow"]]]
        expectEqual(try a.answer("github clear", "--in", "Work"), kept)
        expectEqual(try a.answer("github clear", "--in", "Login"), kept)
    },
    test("while somebody presses on the board, adding and clearing are refused, and nothing joins their step") {
        let a = try Agents()
        a.github.put([pull("acme/shop#431") { $0.state = .merged; $0.mergedAt = .ago(hours: 40) }, pull("acme/shop#432")])
        let old = a.card("acme/shop#431")
        _ = try a.read()
        // The press comes while GitHub is asked.
        a.github.holds = true
        let editor = a.editor
        var refused: RPCError?
        Task { @MainActor in
            do throws(RPCError) {
                _ = try await editor.registry.runAutomationCommand("github add", params: .object(["name": ["acme/shop#432"]]), editor: editor)
            } catch { refused = error }
        }
        spinRunLoop(until: { a.github.waiting > 0 })
        let at = try require(editor.document[old]?.box)
        a.h.press(at: CGPoint(x: at.midX, y: at.midY))
        a.h.drag(to: CGPoint(x: at.midX + 40, y: at.midY + 200))
        a.github.holds = false
        a.github.release()
        spinRunLoop(until: { refused != nil })
        expectEqual(refused?.data?["reason"], "busy")
        expect(try a.refusal("github clear").hasPrefix("busy"))
        a.h.release()
        expectEqual(editor.document.shapes.count, 1)
        expectEqual(try a.answer("github add", "acme/shop#432")["added"]?.arrayValue?.first?["did"], "added")
        expectEqual(try a.answer("github clear")["cleared"], ["acme/shop#431"])
    },
    test("clear on a board with nothing finished takes nothing off") {
        let a = try Agents()
        a.card("acme/shop#431")
        expectEqual(try a.answer("github clear"), ["cleared": [], "kept": []])
        expectEqual(a.editor.document.shapes.count, 1)
    },
])

/// What the board shown has cards of.
@MainActor
private enum GitHubNames {
    static func onBoard(_ editor: CanvasEditor) -> [String] {
        editor.document.shapes.compactMap { $0.typed(as: PullRequestCard.self)?.props.pull?.text }
    }
}
