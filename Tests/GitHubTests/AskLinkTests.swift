import AppKit
import Boards
@_spi(Host) import Canvas
import CanvasTesting
import GitHub
import LanguageModels
import Mentions
import Selection
import SlashCommands
import TestKit
import TextEditing

// The GitHub field: G, `/github`, a link typed or pasted, and the card it becomes.

private let kitStep = "Turn On GitHub"
private let page = "https://github.com/acme/shop"

@MainActor let askLinkTests = Suite("The GitHub field: links", [
    test("the kit has one tool, GitHub: G puts a field in the middle of the view, typed in at once, and the tool before is still the tool") {
        let a = try Asking(), tools = a.editor.registry.tools.filter { $0.label == "GitHub" }
        expectEqual(tools.count, 1)
        expect(tools[0].picture != nil, "GitHub's own mark")
        let tool = a.editor.currentToolID
        try a.open()
        expectEqual(a.editor.currentToolID, tool)
        let field = try require(a.fields.first)
        expectEqual(field.props.frame.size, CGSize(width: 360, height: 44))
        expect(abs(field.props.frame.midX - 500) < 1 && abs(field.props.frame.midY - 400) < 60, "\(field.props.frame)")
        expectEqual(a.editor.editingShapeID, field.id)
        expectEqual(try a.text().standing?.string, "Link or description")
        try a.type("the kafka migration")
        a.editor.endEditing()
        try a.open()
        expectEqual(a.fields.count, 2)
        expect(!a.fields[0].props.frame.intersects(a.fields[1].props.frame), "another is put down clear of one that was left")
    },
    test("a link pasted is its card where the field was, as big as one is, selected, in the field's own step, and no Return") {
        let a = try Asking()
        a.desk.github.put(pull("acme/shop#431"))
        try a.open()
        let corner = try require(a.fields.first).props.frame.origin, id = a.fields[0].id
        try a.paste("\(page)/pull/431/files#diff-1")
        expect(a.isLooking)
        a.wait()
        expectEqual(a.h.pulls, ["acme/shop#431"])
        expectEqual(a.h.cards.first?.id, id, "the same shape")
        expectEqual(a.h.cards.first?.props.frame, CGRect(origin: corner, size: CGSize(width: 360, height: 121)))
        expectEqual(a.editor.editingShapeID, nil)
        expectEqual(a.editor.selectedShapeIDs, [id])
        expectEqual(a.editor.undoHistory.undoName, "Add GitHub")
        a.editor.undo()
        expectEqual(a.editor.document.shapes.count, 0, "one step")
        expectEqual(a.editor.undoHistory.undoName, kitStep)
        expectEqual(a.desk.model.requests.count, 0, "no model for a link")
    },
    test("a pull request in a stack is the stack, by its lowest, with that pull request's row selected and room for them all") {
        let a = try Asking()
        putStack(of: 4, merged: 1, in: a.desk)
        try a.open()
        try a.paste("\(page)/pull/449")
        a.wait()
        expectEqual(a.h.pulls, [])
        let stack = try require(a.h.stacks.first)
        expectEqual(stack.props.of?.text, "acme/shop#447 stack")
        expectEqual(stack.props.frame.height, 289)
        expectEqual(a.editor.selectedShapeIDs, [stack.id])
        expectEqual(a.editor.selectedItems?.ids, [AnyHashable(name("acme/shop#449"))])
    },
    test("each other link is its own card: a repository, a search, an issue, a commit, a branch, a file, a release, a run, a person, any page") {
        let links: [(String, (Asking) -> String?)] = [
            (page, { $0.h.repositories.first?.props.repo?.text }), ("\(page)/pulls?q=is%3Aopen", { $0.h.searches.first?.props.query?.text }),
            ("\(page)/issues/460", { $0.items.first ?? nil }), ("\(page)/commit/9c1d2ef00000", { $0.items.first ?? nil }),
            ("\(page)/tree/refunds-v2", { $0.items.first ?? nil }), ("\(page)/blob/main/orders/refund.py#L3", { $0.items.first ?? nil }),
            ("\(page)/releases/tag/v4.12.0", { $0.items.first ?? nil }), ("\(page)/actions/runs/921", { $0.items.first ?? nil }),
            ("https://github.com/priya", { $0.items.first ?? nil }), ("\(page)/wiki/Refund-runbook", { $0.items.first ?? nil }),
        ]
        let named = ["acme/shop", "repo:acme/shop is:pr is:open", "acme/shop#460", "acme/shop@9c1d2ef", "acme/shop:refunds-v2", "acme/shop/orders/refund.py",
                     "acme/shop v4.12.0", "acme/shop run 921", "priya", "acme/shop/wiki/Refund-runbook"]
        for ((link, card), text) in zip(links, named) {
            let a = try Asking()
            try a.open()
            try a.paste(link)
            a.wait()
            expectEqual(card(a), text, link)
            expectEqual(a.editor.document.shapes.count, 1, link)
            expectEqual(a.editor.selectedShapeIDs.count, 1, link)
        }
    },
    test("a name typed and Return is that too, and a number is an issue's where it is one") {
        let a = try Asking()
        a.desk.github.items[try require(ItemName("acme/shop#460"))] = ItemFacts(title: "Checkout hangs on Safari", by: "lena", at: acmeNow, state: .open)
        a.desk.github.put(pull("acme/shop#431"))
        a.desk.github.put(RepoFacts(name: repo("acme/shop"), id: "R_shop", main: BranchFacts(head: commit("6b0a3f1"), headAt: .ago(hours: 1))))
        try a.ask("acme/shop#460")
        expectEqual(a.items, ["acme/shop#460"])
        try a.ask("acme/shop#431")
        expectEqual(a.h.pulls, ["acme/shop#431"])
        try a.ask("acme/shop")
        expectEqual(a.h.repositories.count, 1)
        expectEqual(a.desk.model.requests.count, 0)
    },
    test("a name that reads as a repository's and is none GitHub knows is words for the model; one it knows, or can't say of, is the repository") {
        let a = try Asking()
        a.desk.github.surroundings.open = [GitHubFind(.pull(name("acme/shop#431")), title: "Fix sign-in", detail: "pull request, branch sam/fix-login")]
        a.desk.github.put(pull("acme/shop#431"))
        a.desk.model.queue("CARD acme/shop#431")
        try a.ask("sam/fix-login")
        expectEqual(a.h.pulls, ["acme/shop#431"])
        expectEqual(a.h.repositories.count, 0)
        expectEqual(a.desk.model.requests.count, 1)
        a.desk.github.put(RepoFacts(name: repo("acme/web"), id: "R_web", main: BranchFacts(head: commit("77aa"), headAt: .ago(hours: 1))))
        try a.ask("acme/web")
        a.desk.github.trouble = .offline
        try a.ask("acme/infra")
        expectEqual(a.h.repositories.map { $0.props.repo?.text }, ["acme/web", "acme/infra"])
        expectEqual(a.desk.model.requests.count, 1)
    },
    test("a search typed as GitHub writes one is that search's card, letter for letter, with no model; with another word in it, it's words") {
        for typed in ["is:open label:incident", #"is:pr (author:@me OR author:sam) -label:"on hold""#, "-is:draft no:assignee"] {
            let a = try Asking()
            try a.ask(typed)
            expectEqual(a.h.searches.map { $0.props.query?.text }, [typed])
            expectEqual(a.desk.model.requests.count, 0, typed)
        }
        for typed in ["is:open refunds", "hotfix:login", "label: incident", "OR"] {
            let a = try Asking()
            a.desk.model.queue("NONE")
            try a.ask(typed)
            expectEqual(a.h.searches.count, 0, typed)
            expectEqual(a.desk.model.requests.count, 1, typed)
        }
    },
    test("locked while it looks, it stays as it is and looks no more") {
        let a = try Asking()
        a.desk.github.holds = true
        try a.open()
        try a.paste("\(page)/pull/431")
        a.editor.endEditing()
        let id = try require(a.fields.first?.id)
        a.editor.freeze([id])
        a.desk.github.holds = false
        a.desk.github.release()
        a.wait()
        expectEqual(a.said(id), "\(page)/pull/431")
        expectEqual(a.fields.count, 1)
    },
    test("an issue's link whose number is a pull request's is the pull request, as github.com has it") {
        let a = try Asking()
        a.desk.github.put(pull("acme/shop#431"))
        try a.open()
        try a.paste("\(page)/issues/431")
        a.wait()
        expectEqual(a.h.pulls, ["acme/shop#431"])
        expectEqual(a.items, [])
    },
    test("one that's on the board already is selected, by its row in a stack, and the field goes with nothing to undo") {
        let a = try Asking()
        putStack(of: 3, in: a.desk)
        let card = a.h.card("acme/web#7"), stack = a.h.stack("acme/shop#447")
        a.desk.settle(a.h)
        for (link, id) in [("https://github.com/Acme/Web/pull/7", card), ("\(page)/pull/448", stack)] {
            let before = a.editor.undoHistory.undoName
            try a.open()
            try a.paste(link)
            a.wait()
            expectEqual(a.fields.count, 0, link)
            expectEqual(a.editor.document.shapes.count, 2)
            expectEqual(a.editor.selectedShapeIDs, [id], link)
            expectEqual(a.editor.undoHistory.undoName, before)
        }
        expectEqual(a.editor.selectedItems?.ids, [AnyHashable(name("acme/shop#448"))])
    },
    test("a stack with a card on another board of the file is gone to, never made a second time") {
        let inside = ShapeID(), owner = ShapeID(), desk = CardDesk()
        putStack(of: 3, in: desk)
        let card = AnyShapeRecord(ShapeRecord(id: owner, PullRequestCard(frame: CGRect(x: 0, y: 0, width: 360, height: 121), pull: name("acme/web#7"))))
        let held = AnyShapeRecord(ShapeRecord(id: inside, StackCard(frame: CGRect(x: 0, y: 0, width: 360, height: 243), of: StackName("acme/shop#447"))))
        let a = try Asking(desk, file: CanvasFile(root: CanvasDocument(shapes: [card]), children: [owner: CanvasDocument(shapes: [held])]))
        desk.settle(a.h)
        try a.open()
        try a.paste("\(page)/pull/448")
        a.wait()
        expectEqual(a.editor.board, BoardID(owner: owner))
        expectEqual(a.editor.selectedShapeIDs, [inside])
        expectEqual(a.editor.file[.root].shapes.count, 1)
    },
    test("with GitHub out of reach a link is still its card, which says so") {
        let a = try Asking()
        a.desk.github.trouble = .offline
        try a.open()
        try a.paste("\(page)/pull/431")
        a.wait()
        let id = try require(a.h.cards.first?.id)
        a.desk.settle(a.h)
        expectEqual(a.h.pulls, ["acme/shop#431"])
        expectEqual(a.editor.gitHub?.face(of: try require(a.editor.document[id]))?.lines.map(\.words), ["Offline"])
    },
    test("Escape lets go of what it's looking for, then of the field, and leaves nothing to undo; so do Return and Tab with nothing typed") {
        let a = try Asking()
        a.desk.github.holds = true
        try a.open()
        try a.paste("\(page)/pull/431")
        expect(a.isLooking)
        try a.pressEscape()
        expect(!a.isLooking)
        expectEqual(a.fields.first?.props.text.plainText(), "\(page)/pull/431", "its words stay")
        expect(a.editor.editingShapeID != nil)
        try a.pressEscape()
        a.desk.github.holds = false
        a.desk.github.release()
        a.desk.settle(a.h)
        expectEqual(a.editor.document.shapes.count, 0)
        expectEqual(a.editor.undoHistory.undoName, kitStep)
        for key in [#selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:))] {
            try a.open()
            try a.type("  ")
            try a.press(key)
            expectEqual(a.editor.document.shapes.count, 0)
            expectEqual(a.editor.undoHistory.undoName, kitStep)
        }
    },
    test("left while it looks, it lands all the same, in the step that put it down, and takes nothing from what's typed or selected elsewhere") {
        let a = try Asking(), other = a.h.card("acme/web#7", at: CGPoint(x: 40, y: 60))
        a.desk.settle(a.h)
        a.desk.github.put(pull("acme/shop#431"))
        a.desk.github.holds = true
        try a.open()
        try a.paste("\(page)/pull/431")
        a.editor.endEditing()
        a.editor.selectedShapeIDs = [other]
        expect(a.isLooking)
        expectEqual(a.fields.count, 1)
        a.desk.github.holds = false
        a.desk.github.release()
        a.wait()
        expectEqual(a.h.pulls, ["acme/web#7", "acme/shop#431"])
        expectEqual(a.editor.selectedShapeIDs, [other])
        a.editor.undo()
        expectEqual(a.h.pulls, ["acme/web#7"], "one step")
        expectEqual(a.fields.count, 0)
    },
    test("what's done since keeps its own step, and the card that lands has one under no one's") {
        let a = try Asking(), other = a.h.card("acme/web#7", at: CGPoint(x: 40, y: 60))
        a.desk.settle(a.h)
        a.desk.github.put(pull("acme/shop#431"))
        a.desk.github.holds = true
        try a.open()
        try a.paste("\(page)/pull/431")
        a.editor.endEditing()
        a.editor.transact("Nudge") { $0.translate([other], by: CGPoint(x: 5, y: 0)) }
        a.editor.undoHistory.seal()
        a.desk.github.holds = false
        a.desk.github.release()
        a.wait()
        expectEqual(a.h.pulls.count, 2)
        expectEqual(a.editor.undoHistory.undoName, "Add GitHub")
        a.editor.undo()
        expectEqual(a.h.cards.first?.props.frame.minX, 45, "the nudge stands")
        expectEqual(a.fields.count, 1, "the field is as it was left")
    },
    test("undone while it looks, it's gone and nothing lands; opened again it asks for nothing by itself") {
        let a = try Asking()
        a.desk.github.holds = true
        try a.open()
        try a.paste("\(page)/pull/431")
        a.editor.endEditing()
        a.editor.undo()
        a.desk.github.holds = false
        a.desk.github.release()
        a.desk.settle(a.h)
        expectEqual(a.editor.document.shapes.count, 0)
        a.editor.redo()
        a.desk.settle(a.h)
        expectEqual(a.fields.count, 1)
        expect(!a.isLooking)
    },
    test("/github opens the field, beside what's selected, and with a link after it is that card; it's the kit's one command, and with the kit off there's none") {
        let a = try Asking()
        a.desk.github.put(pull("acme/shop#431"))
        let box = a.h.card("acme/web#7")
        a.editor.selectedShapeIDs = [box]
        expect(a.h.slash("github"))
        let field = try require(a.fields.first).props.frame, card = try require(a.h.cards.first).props.frame
        expect(!field.intersects(card) && abs(field.minY - card.minY) < 1, "beside it: \(field)")
        a.editor.endEditing()
        a.editor.selectedShapeIDs = []
        expect(a.h.slash("github", "\(page)/pull/431"))
        a.desk.pass(1, a.h)
        a.wait()
        expectEqual(a.h.pulls, ["acme/web#7", "acme/shop#431"])
        // The words the four commands were find it still.
        expectEqual(a.editor.slashCommands?.commands(for: .everything([])).filter { ["github", "pr", "stack", "repo", "search"].contains($0.name) }.map(\.name), ["github"])
        expect(!a.h.key("p") && !a.h.key("k"))
        let off = try CardDesk().harness(on: false)
        expect(!off.key("g"))
        expect(!off.slash("github", page))
    },
    test("an agent draws a card by its name, never a field") {
        let a = try Asking()
        expect(a.editor.registry.placement(for: AskCard.kind) == nil)
        expect(a.editor.registry.placement(for: ItemCard.kind) != nil)
        expect(a.editor.registry.placement(for: PullRequestCard.kind) != nil)
    },
    test("the stack a link becomes, taller than the field, moves down what it would lie over") {
        let a = try Asking()
        putStack(of: 4, in: a.desk)
        try a.open()
        let under = try require(a.fields.first).props.frame
        a.editor.endEditing()
        let card = a.h.card("acme/web#7", at: CGPoint(x: under.minX, y: under.maxY + 30))
        a.h.editor.camera = a.editor.camera
        let id = a.h.add(AskCard(frame: under, text: "https://github.com/acme/shop/pull/448"))
        a.editor.selectedShapeIDs = [id]
        a.editor.beginEditing(id)
        try a.reopen()
        try a.pressReturn()
        a.wait()
        let stack = try require(a.h.stacks.first).props.frame, below = try require(a.editor.document[card]?.box)
        expect(below.minY >= stack.maxY, "\(stack) \(below)")
    },
])
