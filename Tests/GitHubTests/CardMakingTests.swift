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

// Making a pull request's card: the P tool and its field, `/pr`, and links pasted.

/// The only step there is to undo on a new board: the kit turned on.
private let kitStep = "Turn On GitHub"

/// The field open over a card being put down.
@MainActor private func field(_ h: EditorHarness) throws -> TitleField { try require(h.editor.makeEditingView()?.view as? TitleField) }

@MainActor private func type(_ text: String, in field: TitleField) {
    field.field.insertText(text, replacementRange: NSRange(location: 0, length: field.field.string.utf16.count))
}

/// The P tool's card, clicked down at `point`, and its field.
@MainActor private func placed(_ h: EditorHarness, at point: CGPoint = CGPoint(x: 500, y: 400)) throws -> TitleField {
    expect(h.key("p"), "P is the tool")
    h.click(at: point)
    expect(h.editor.editingShapeID != nil, "its field is open")
    return try field(h)
}

@MainActor let cardMakingTests = Suite("Making a pull request's card", [
    test("P and a click put one down with a field that says to paste a link; a link or a name and Return name it, in one step") {
        for (typed, named) in [("https://github.com/acme/shop/pull/431/files", "acme/shop#431"), ("acme/web#7", "acme/web#7")] {
            let h = try CardDesk().harness(), typing = try placed(h)
            expectEqual(typing.placeholder, "Paste a link")
            expectEqual(typing.field.accessibilityLabel(), "Pull request link")
            type(typed, in: typing)
            typing.field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            expectEqual(h.pulls, [named])
            expectEqual(h.cards.first?.props.frame.size, CGSize(width: 360, height: 121))
            expectEqual(h.editor.editingShapeID, nil)
            expectEqual(h.editor.undoHistory.undoName, "Add Pull Request")
            h.editor.undo()
            expectEqual(h.pulls, [], "one step")
            expectEqual(h.editor.undoHistory.undoName, kitStep)
        }
    },
    test("what isn't a pull request stays in the field, marked, until it's typed over, and says so to VoiceOver") {
        let h = try CardDesk().harness(), typing = try placed(h)
        for wrong in ["https://github.com/acme/shop", "https://example.com/acme/shop/pull/1", "431"] {
            type(wrong, in: typing)
            expect(!typing.isWrong, "typing takes the mark off")
            typing.field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            expect(typing.isWrong, wrong)
            expectEqual(typing.field.string, wrong)
            expect(h.editor.editingShapeID != nil, "still being typed")
        }
        expectEqual(h.editor.announcements.last, "Not a pull request")
        type("acme/shop#431", in: typing)
        typing.field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(h.pulls, ["acme/shop#431"])
    },
    test("Escape, or Return with nothing typed, takes the card away and leaves nothing to undo") {
        for (typed, key) in [("acme/shop#431", #selector(NSResponder.cancelOperation(_:))), ("", #selector(NSResponder.insertNewline(_:))),
                             ("  ", #selector(NSResponder.insertTab(_:)))] {
            let h = try CardDesk().harness(), typing = try placed(h)
            type(typed, in: typing)
            typing.field.doCommand(by: key)
            expectEqual(h.pulls, [], "\(typed) \(key)")
            expectEqual(h.editor.editingShapeID, nil)
            expectEqual(h.editor.undoHistory.undoName, kitStep)
        }
    },
    test("one that's on the board already is selected, and the new card goes") {
        let h = try CardDesk().harness(), first = h.card("acme/shop#431"), typing = try placed(h, at: CGPoint(x: 600, y: 600))
        type("https://github.com/ACME/shop/pull/431", in: typing)
        typing.field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(h.cards.map(\.id), [first])
        expectEqual(h.editor.selectedShapeIDs, [first])
    },
    test("/pr puts one down with its field open; with a link or a name after it, that card; and one already here is selected") {
        let h = try CardDesk().harness()
        expect(h.slash("pr"))
        expect(h.editor.editingShapeID != nil)
        h.editor.endEditing()
        expectEqual(h.pulls, [])
        expect(h.slash("pr", "https://github.com/acme/shop/pull/431"))
        expect(h.slash("pr", "acme/web#7"))
        expectEqual(h.pulls, ["acme/shop#431", "acme/web#7"])
        expectEqual(h.editor.editingShapeID, nil)
        expectEqual(h.editor.undoHistory.undoName, "Add Pull Request")
        let frames = h.cards.map(\.props.frame)
        expect(!frames[0].intersects(frames[1]), "beside each other: \(frames)")
        h.editor.selectedShapeIDs = []
        expect(h.slash("pr", "acme/shop#431"))
        expectEqual(h.pulls.count, 2)
        expectEqual(h.editor.selectedShapeIDs, [h.cards[0].id])
        expect(!h.slash("pr", "nonsense"), "what isn't one isn't taken")
        expectEqual(h.pulls.count, 2)
    },
    test("a link pasted is a card, named and selected, in one step") {
        let desk = CardDesk(), h = try desk.harness()
        desk.paste("https://github.com/acme/shop/pull/431#discussion_r1\n", in: h)
        expectEqual(h.pulls, ["acme/shop#431"])
        expectEqual(h.editor.selectedShapeIDs, h.cards.map(\.id))
        expectEqual(h.editor.undoHistory.undoName, "Paste GitHub Links")
        h.editor.undo()
        expectEqual(h.pulls, [])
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
    test("with the kit off there's no tool and no /pr; a link pasted is still a card, and the kit stays off; a card says what it does and opens") {
        let desk = CardDesk(), h = try desk.harness(on: false), id = h.card("acme/shop#431")
        desk.faces[name("acme/shop#431")] = HandFaces.review
        expect(!h.key("p"))
        expect(!h.slash("pr", "acme/shop#7"))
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
