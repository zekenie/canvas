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

// Making a stack's card: the K tool and its field, `/stack`, a pull request's Show Its Stack, how tall one is made, and the one there is already.

private let kitStep = "Turn On GitHub"

/// The K tool's card, clicked down at `point`, and its field.
@MainActor private func placed(_ h: EditorHarness, at point: CGPoint = CGPoint(x: 500, y: 400)) throws -> TitleField {
    expect(h.key("k"), "K is the tool")
    h.click(at: point)
    return try require(h.editor.makeEditingView()?.view as? TitleField)
}

@MainActor private func give(_ text: String, to field: TitleField) {
    field.field.insertText(text, replacementRange: NSRange(location: 0, length: field.field.string.utf16.count))
    field.field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
}

/// Puts a stack of `count` pull requests on GitHub, #447 the lowest, `merged` of them in.
@MainActor private func putStack(of count: Int, merged: Int = 0, in desk: CardDesk) {
    let names = (0..<count).map { "acme/shop#\(447 + $0)" }, facts = stack(names, merged: merged)
    desk.github.put(names.enumerated().map { index, name in
        pull(name, "Part \(index + 1)", by: "zed") { pull in
            pull.stack = facts
            if index < merged { pull.state = .merged }
        }
    })
}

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
    test("K and a click put one down with a pull request's field; a link or a name of one, or the stack's own name, and Return name it, in one step") {
        for typed in ["https://github.com/acme/shop/pull/447/files", "acme/shop#447", "acme/shop#447 stack"] {
            let h = try CardDesk().harness(), typing = try placed(h)
            expectEqual(typing.placeholder, "Paste a link")
            expectEqual(typing.field.accessibilityLabel(), "Pull request link")
            give(typed, to: typing)
            expectEqual(h.stacks.map { $0.props.of?.text }, ["acme/shop#447 stack"])
            expectEqual(h.stacks.first?.props.frame.size, CGSize(width: 360, height: 243), "room for three")
            expectEqual(h.editor.undoHistory.undoName, "Add Stack")
            h.editor.undo()
            expectEqual(h.stacks.count, 0)
            expectEqual(h.editor.undoHistory.undoName, kitStep, "one step")
        }
    },
    test("what isn't a pull request stays in the field, marked, and Escape takes the card away with nothing to undo") {
        let h = try CardDesk().harness(), typing = try placed(h)
        for wrong in ["https://github.com/acme/shop", "447", "the login stack"] {
            give(wrong, to: typing)
            expect(typing.isWrong, wrong)
            expectEqual(h.editor.announcements.last, "Not a pull request")
        }
        typing.field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        expectEqual(h.stacks.count, 0)
        expectEqual(h.editor.undoHistory.undoName, kitStep)
    },
    test("one made of a stack that's known is as tall as its pull requests need, up to six, and named by the lowest, in the step that makes it") {
        for (count, height) in [(2, 197), (4, 289), (6, 381), (9, 381)] as [(Int, CGFloat)] {
            let desk = CardDesk(), h = try desk.harness()
            putStack(of: count, in: desk)
            h.card("acme/shop#448")
            desk.settle(h)
            expect(h.slash("stack", "acme/shop#448"))
            expectEqual(h.stacks.first?.props.frame.size, CGSize(width: 360, height: height), "\(count)")
            expectEqual(h.stacks.first?.props.of?.text, "acme/shop#447 stack", "by the lowest")
            expectEqual(h.editor.undoHistory.undoName, "Add Stack")
            h.editor.undo()
            expectEqual(h.stacks.count, 0)
        }
    },
    test("one typed into its field takes the size its pull requests need too, and one made before they're known keeps its size as they come") {
        let desk = CardDesk(), h = try desk.harness()
        putStack(of: 5, in: desk)
        give("acme/shop#447", to: try placed(h))
        let made = try require(h.stacks.first)
        expectEqual(made.props.frame.height, 243)
        desk.settle(h)
        expectEqual(h.editor.shapeItems(of: made.id).map(\.title).last, "2 more")
        expectEqual(h.stacks.first?.props, made.props, "nothing written as they came")
        // Known now, so a new one has room for them all.
        h.editor.transact { $0.delete([made.id]) }
        give("acme/shop#449", to: try placed(h))
        expectEqual(h.stacks.first?.props.frame.height, 335)
        expectEqual(h.stacks.first?.props.of?.text, "acme/shop#447 stack")
    },
    test("one on the board that holds the pull request, by any of its rows, is selected instead, from the field, the command and a paste") {
        let desk = CardDesk(), h = try desk.harness()
        putStack(of: 4, merged: 1, in: desk)
        let id = h.stack("acme/shop#447")
        desk.settle(h)
        for row in ["acme/shop#447", "acme/shop#449", "https://github.com/acme/shop/pull/450"] {
            h.editor.selectedShapeIDs = []
            give(row, to: try placed(h, at: CGPoint(x: 700, y: 600)))
            expectEqual(h.stacks.map(\.id), [id], row)
            expectEqual(h.editor.selectedShapeIDs, [id], row)
            h.editor.selectedShapeIDs = []
            expect(h.slash("stack", row))
            expectEqual(h.stacks.map(\.id), [id], row)
            expectEqual(h.editor.selectedShapeIDs, [id], row)
        }
        h.editor.selectedShapeIDs = []
        expect(h.slash("stack", "acme/shop#460"), "another's")
        expectEqual(h.stacks.count, 2)
    },
    test("one on another board of the file is gone to, never made a second time") {
        let desk = CardDesk(), inside = ShapeID(), owner = ShapeID()
        putStack(of: 3, in: desk)
        let card = AnyShapeRecord(ShapeRecord(id: owner, PullRequestCard(frame: CGRect(x: 0, y: 0, width: 360, height: 121), pull: name("acme/web#7"))))
        let held = AnyShapeRecord(ShapeRecord(id: inside, StackCard(frame: CGRect(x: 0, y: 0, width: 360, height: 243), of: StackName("acme/shop#447"))))
        let h = try desk.harness(file: CanvasFile(root: CanvasDocument(shapes: [card]), children: [owner: CanvasDocument(shapes: [held])]))
        desk.settle(h)
        expect(h.slash("stack", "acme/shop#448"))
        expectEqual(h.editor.board, BoardID(owner: owner))
        expectEqual(h.editor.selectedShapeIDs, [inside])
        expectEqual(h.editor.file[.root].shapes.count, 1)
    },
    test("a pull request in no stack is still made one, and its card says so") {
        let desk = CardDesk(), h = try desk.harness()
        desk.github.put(readyPull("acme/shop#458"))
        expect(h.slash("stack", "acme/shop#458"))
        let id = try require(h.stacks.first?.id)
        desk.settle(h)
        expectEqual(h.editor.accessibleDescription(of: id)?.value, "Not in a stack. #458 Ready to merge, 2 hours")
        expectEqual(h.editor.shapeItems(of: id).count, 1)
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
    test("with the kit off there's no tool and no /stack, and a card there is says what it does and opens") {
        let desk = CardDesk(), h = try desk.harness(on: false), id = h.stack("acme/shop#447")
        desk.stacks[name("acme/shop#447")] = HandFaces.stack
        expect(!h.key("k"))
        expect(!h.slash("stack", "acme/shop#7"))
        expectEqual(h.stacks.count, 1)
        h.editor.selectedShapeIDs = [id]
        expect(h.key("\r"))
        expectEqual(desk.opened.map(\.absoluteString), ["https://github.com/acme/shop/pull/447"])
        expectEqual(h.editor.shapeItems(of: id).count, 4)
    },
])
