import AppKit
import Boards
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import Draw
import GitHub
import Selection
import TestKit
import TextEditing
import Titles

// Making a stack's card: a script's, a pull request's Show Its Stack, and how tall one is made.

/// Draws `script`, as an agent does.
@MainActor private func drawn(_ script: String, on h: EditorHarness) {
    do { _ = try draw(script: script, dryRun: false, reveal: false, program: "canvas", in: h.editor) } catch { expect(false, "\(error)") }
}

@MainActor let stackMakingTests = Suite("Making a stack's card", [
    test("a script that names one without \" stack\" says the same card again, beside the pull request's own card too") {
        let h = try CardDesk().harness()
        drawn(#"stack "acme/shop#447""#, on: h)
        drawn(#"stack "Acme/Shop#447""#, on: h)
        expectEqual(h.stacks.map { $0.props.of?.text }, ["acme/shop#447 stack"])
        h.card("acme/shop#447", at: CGPoint(x: 600, y: 100))
        drawn(#"stack "acme/shop#447" heading: "Login""#, on: h)
        expectEqual(h.stacks.map(\.props.heading), ["Login"])
        expectEqual(h.pulls, ["acme/shop#447"])
    },
    test("and in the script that names it so, the short name and the whole one are it, unless a card of the pull request has the short one") {
        let h = try CardDesk().harness()
        drawn("stack \"acme/shop#447\"\nrepository \"acme/web\" right of \"acme/shop#447\"\nrepository \"acme/api\" right of \"acme/shop#447 stack\"", on: h)
        expectEqual(h.stacks.count, 1)
        expectEqual(h.repositories.count, 2)
        h.card("acme/shop#431", at: CGPoint(x: 100, y: 500))
        drawn("stack \"acme/shop#431\"\nrepository \"acme/ops\" below \"acme/shop#431\"", on: h)
        expectEqual(h.stacks.count, 2)
        let card = try require(h.cards.first), ops = try require(h.repositories.first { $0.props.repo?.text == "acme/ops" })
        expect(ops.props.frame.minY >= card.props.frame.maxY, "below the pull request's card")
    },
    test("one made of a stack that's known is as tall as its pull requests need, up to six, and named by the lowest, in the step that makes it") {
        for (count, height) in [(2, 197), (4, 289), (6, 381), (9, 381)] as [(Int, CGFloat)] {
            let desk = CardDesk(), h = try desk.harness()
            putStack(of: count, in: desk)
            let pull = h.card("acme/shop#448")
            desk.settle(h)
            h.editor.selectedShapeIDs = [pull]
            h.editor.perform(.init("showItsStack"))
            expectEqual(h.stacks.first?.props.frame.size, CGSize(width: 360, height: height), "\(count)")
            expectEqual(h.stacks.first?.props.of?.text, "acme/shop#447 stack", "by the lowest")
            expectEqual(h.editor.undoHistory.undoName, "Add Stack")
            h.editor.undo()
            expectEqual(h.stacks.count, 0)
        }
    },
    test("Show Its Stack is in a pull request's menu once it's in one: it puts the stack beside it in one step, then selects that one") {
        let desk = CardDesk(), h = try desk.harness()
        putStack(of: 4, in: desk)
        desk.github.put(readyPull("acme/shop#470"))
        let id = h.card("acme/shop#449"), alone = h.card("acme/shop#470", at: CGPoint(x: 100, y: 300)), inside = CGPoint(x: 200, y: 150)
        expect(try !require(h.secondaryClick(at: inside)).outline.contains("Show Its Stack"), "not known yet")
        desk.settle(h)
        try require(h.secondaryClick(at: inside)).choose("Show Its Stack")
        let made = try require(h.stacks.first)
        expectEqual(made.props.of?.text, "acme/shop#447 stack")
        expectEqual(made.props.frame.height, 289)
        for card in h.cards { expect(!card.props.frame.intersects(made.props.frame), "beside it") }
        expectEqual(h.editor.selectedShapeIDs, [made.id])
        expectEqual(h.editor.undoHistory.undoName, "Add Stack")
        h.editor.undo()
        expectEqual(h.stacks.count, 0)
        h.editor.redo()
        h.editor.selectedShapeIDs = [id]
        try require(h.secondaryClick(at: inside)).choose("Show Its Stack")
        expectEqual(h.stacks.map(\.id), [made.id])
        expectEqual(h.editor.selectedShapeIDs, [made.id])
        h.editor.selectedShapeIDs = [alone]
        expect(try !require(h.secondaryClick(at: CGPoint(x: 200, y: 350))).outline.contains("Show Its Stack"), "in none")
    },
])
