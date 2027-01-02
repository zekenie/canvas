import AppKit
import Boards
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import GitHub
import Selection
import TestKit
import TextEditing
import Titles

// Links to GitHub, pasted: each a card, a pull request in a stack its stack.

@MainActor let cardMakingTests = Suite("Links pasted", [
    test("a link pasted is a card, named and selected, in one step") {
        let desk = CardDesk(), h = try desk.harness()
        desk.paste("https://github.com/acme/shop/pull/431#discussion_r1\n", in: h)
        expectEqual(h.pulls, ["acme/shop#431"])
        expectEqual(h.editor.selectedShapeIDs, h.cards.map(\.id))
        expectEqual(h.editor.undoHistory.undoName, "Paste GitHub Links")
        h.editor.undo()
        expectEqual(h.pulls, [])
    },
    test("a pull request pasted that's in a stack becomes the stack once GitHub says so, in the paste's step, with its row selected") {
        let desk = CardDesk(), h = try desk.harness()
        putStack(of: 4, in: desk)
        desk.paste("https://github.com/acme/shop/pull/449", in: h)
        expectEqual(h.pulls, ["acme/shop#449"], "its card at once")
        let card = h.cards[0]
        desk.land(h)
        expectEqual(h.pulls, [])
        expectEqual(h.stacks.map(\.id), [card.id], "the same shape")
        expectEqual(h.stacks.first?.props.of?.text, "acme/shop#447 stack")
        expectEqual(h.stacks.first?.props.frame, CGRect(origin: card.props.frame.origin, size: CGSize(width: 360, height: 289)))
        expectEqual(h.editor.selectedItems?.ids, [AnyHashable(name("acme/shop#449"))])
        expectEqual(h.editor.undoHistory.undoName, "Paste GitHub Links")
        h.editor.undo()
        expectEqual(h.editor.document.shapes.count, 0, "one step")
    },
    test("an issue's link pasted whose number is a pull request's becomes the pull request, or its stack, in the paste's step; an issue stays one") {
        let desk = CardDesk(), h = try desk.harness(), page = "https://github.com/acme/shop/issues"
        putStack(of: 3, in: desk)
        desk.github.put(pull("acme/shop#431"))
        desk.github.items[try require(ItemName("acme/shop#460"))] = ItemFacts(title: "Checkout hangs on Safari", by: "lena", at: acmeNow, state: .open)
        desk.paste("\(page)/431\n\(page)/448\n\(page)/460", in: h)
        desk.land(h)
        expectEqual(h.pulls, ["acme/shop#431"])
        expectEqual(h.stacks.map { $0.props.of?.text }, ["acme/shop#447 stack"])
        expectEqual(h.editor.document.shapes.compactMap { $0.typed(as: ItemCard.self)?.props.link?.text }, ["acme/shop#460"])
        h.editor.undo()
        expectEqual(h.editor.document.shapes.count, 0, "one step")
    },
    test("two links of one stack are one card, known or not; one that's here already is that one, and a card of the pull request itself stays") {
        for isKnown in [false, true] {
            let desk = CardDesk(), h = try desk.harness()
            putStack(of: 3, in: desk)
            if isKnown {
                let first = h.card("acme/shop#447")
                desk.settle(h)
                h.editor.transact { $0.delete([first]) }
            }
            desk.paste("https://github.com/acme/shop/pull/448\nhttps://github.com/acme/shop/pull/449\nhttps://github.com/acme/web", in: h)
            desk.land(h)
            expectEqual(h.stacks.count, 1, "known: \(isKnown)")
            expectEqual(h.pulls, [])
            expectEqual(h.repositories.count, 1)
            desk.paste("https://github.com/acme/shop/pull/447", in: h)
            h.scheduler.advance(by: .seconds(0.1))
            expectEqual(h.editor.document.shapes.count, 2)
            expectEqual(h.editor.selectedItems?.ids, [AnyHashable(name("acme/shop#447"))])
        }
        let desk = CardDesk(), h = try desk.harness(), own = h.card("acme/shop#448")
        putStack(of: 3, in: desk)
        desk.settle(h)
        desk.paste("https://github.com/acme/shop/pull/448", in: h)
        desk.land(h)
        expectEqual(h.editor.document.shapes.map(\.id), [own], "the card that says it is it")
    },
    test("every other link pasted is a card too, and a pasted pull request an agent's or a person's own card was made of is left as it is") {
        let desk = CardDesk(), h = try desk.harness()
        desk.paste("https://github.com/acme/shop/issues/460\nhttps://github.com/acme/shop/blob/main/orders/refund.py\nhttps://github.com/priya", in: h)
        let items = h.editor.document.shapes.compactMap { $0.typed(as: ItemCard.self)?.props }
        expectEqual(items.map { $0.link?.text }, ["acme/shop#460", "acme/shop/orders/refund.py", "priya"])
        expect(items.allSatisfy { $0.frame.size == CGSize(width: 360, height: 97) })
        desk.paste("https://github.com/Acme/Shop/issues/460#issuecomment-3", in: h)
        expectEqual(h.editor.document.shapes.count, 3)
        putStack(of: 3, in: desk)
        let drawn = h.card("acme/shop#447", at: CGPoint(x: 900, y: 100))
        desk.land(h)
        expectEqual(h.editor.document[drawn]?.kind, PullRequestCard.kind)
    },
    test("several pasted are a column, and more than four are rows of three; none covers another") {
        for (count, columns) in [(3, 1), (4, 1), (5, 3), (8, 3)] {
            let desk = CardDesk(), h = try desk.harness()
            desk.paste((1...count).map { "https://github.com/acme/shop/pull/\($0)" }.joined(separator: "\n"), in: h)
            let frames = h.cards.map(\.props.frame)
            expectEqual(frames.count, count)
            expectEqual(Set(frames.map { $0.minX.rounded() }).count, columns, "\(count) cards")
            for (i, a) in frames.enumerated() { for b in frames[(i + 1)...] { expect(!a.intersects(b), "\(a) \(b)") } }
        }
    },
    test("a link pasted to one that's here already selects it, where it is, and makes no other") {
        let desk = CardDesk(), h = try desk.harness(), id = h.card("Acme/Shop#431", at: CGPoint(x: 40, y: 60))
        desk.paste("https://github.com/acme/shop/pull/431", in: h)
        expectEqual(h.cards.map(\.id), [id])
        expectEqual(h.cards.first?.props.frame.origin, CGPoint(x: 40, y: 60))
        expectEqual(h.editor.selectedShapeIDs, [id])
        desk.paste("https://github.com/acme/shop/pull/431\nhttps://github.com/acme/shop/pull/432", in: h)
        expectEqual(h.pulls.count, 2)
        expectEqual(h.cards.first?.props.frame.origin, CGPoint(x: 40, y: 60))
        expectEqual(h.editor.selectedShapeIDs, [h.cards[1].id], "the one it made")
    },
    test("text that is more than links, or links elsewhere, is no card") {
        let desk = CardDesk(), h = try desk.harness()
        for text in ["look at https://github.com/acme/shop/pull/431", "https://github.com/acme/shop/pull/431\nand this", "https://example.com/acme/shop/pull/431",
                     "acme/shop#431"] {
            desk.paste(text, in: h)
            expectEqual(h.cards.count, 0, text)
        }
    },
    test("with the kit off there's no tool and no /github; a link pasted is still a card, and the kit stays off; a card says what it does and opens") {
        let desk = CardDesk(), h = try desk.harness(on: false), id = h.card("acme/shop#431")
        desk.faces[name("acme/shop#431")] = HandFaces.review
        expect(!h.key("g"))
        expect(!h.slash("github", "acme/shop#7"))
        expectEqual(h.cards.count, 1)
        desk.paste("https://github.com/acme/shop/pull/7", in: h)
        expectEqual(h.pulls, ["acme/shop#431", "acme/shop#7"])
        expect(!h.editor.kits.contains(GitHubKit.id))
        h.editor.selectedShapeIDs = [id]
        expect(h.key("\r"))
        expectEqual(desk.opened.map(\.absoluteString), ["https://github.com/acme/shop/pull/431"])
        expectEqual(h.editor.accessibleDescription(of: id)?.value?.hasPrefix("Email a receipt for refunds. Waiting on you, 1 day"), true)
    },
])
