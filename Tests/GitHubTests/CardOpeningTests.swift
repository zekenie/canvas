import Adornments
import Boards
import Canvas
import CanvasTesting
import ContextMenus
import CoreGraphics
import Draw
import Drawings
import Foundation
import GitHub
import Keyboard
import Mentions
import Selection
import TestKit

// What opens a card, its page on GitHub or what's drawn inside it, the pill that says something is, and what never opens a page.

/// Puts something on a card's board; `drawing`: kept as a drawing of it, as `canvas-pr` keeps one.
@MainActor private func fill(_ id: ShapeID, in h: EditorHarness, drawing: Bool = true, commit: String? = "9c1d2ef") {
    h.editor.transact(on: BoardID(owner: id)) { $0.insert(ShapeRecord(Box(CGRect(x: 0, y: 0, width: 100, height: 100)))) }
    h.editor.transact { t in
        if drawing { t.setFileValue(DrawingsProperty.self, to: DrawingRecords(drawings: ["pr": DrawingRecord(board: BoardID(owner: id).description)])) }
        t.update(id) { $0.modify(as: PullRequestCard.self) { $0.props.drawn = commit } }
    }
    h.editor.undoHistory.seal()
}

private let page = "https://github.com/acme/shop/pull/431"
private let inside = CGPoint(x: 200, y: 150)

@MainActor let cardOpeningTests = Suite("Opening a pull request's card", [
    test("Return, a double-click and ⌘↓ open its page while nothing is drawn in it, and what's drawn once something is") {
        let desk = CardDesk(), h = try desk.harness(), id = h.card("acme/shop#431")
        h.click(at: inside)
        h.click(at: inside, clickCount: 2)
        expect(h.key("\r"))
        h.hold(.command)
        expect(h.key(String(KeyChord.downArrow.key)))
        h.hold([])
        expectEqual(desk.opened.map(\.absoluteString), [page, page, page])
        expectEqual(h.editor.board, .root)
        fill(id, in: h)
        expect(h.key("\r"))
        expectEqual(h.editor.board, BoardID(owner: id))
        expectEqual(desk.opened.count, 3)
    },
    test("going to a card (⌘K, a crumb, a mention) opens no page: it selects one with nothing drawn, and goes inside one that has") {
        let desk = CardDesk(), h = try desk.harness(), id = h.card("acme/shop#431")
        h.editor.follow(id)
        expectEqual(h.editor.selectedShapeIDs, [id])
        expectEqual(h.editor.board, .root)
        fill(id, in: h)
        h.editor.follow(id)
        expectEqual(h.editor.board, BoardID(owner: id))
        expectEqual(desk.opened, [])
    },
    test("Open on GitHub (⇧⌘O) opens the page of the one selected, drawn in or not, and of the card whose board is shown with nothing selected") {
        let desk = CardDesk(), h = try desk.harness(), id = h.card("acme/shop#431"), other = h.card("acme/web#7", at: CGPoint(x: 100, y: 400))
        let command = try require(h.editor.registry.menuBarCommands.first { $0.command == .openOnGitHub })
        expectEqual(command.title, "Open on GitHub")
        expectEqual(command.key, MenuKey(key: "o", modifiers: [.command, .shift]))
        expect(!h.editor.canPerform(.openOnGitHub), "nothing selected on a board that's no card's")
        fill(id, in: h)
        h.editor.selectedShapeIDs = [id]
        h.editor.perform(.openOnGitHub)
        h.editor.selectedShapeIDs = [id, other]
        expect(!h.editor.canPerform(.openOnGitHub), "one page at a time")
        h.enter(id)
        h.editor.selectedShapeIDs = []
        h.editor.perform(.openOnGitHub)
        expectEqual(desk.opened.map(\.absoluteString), [page, page])
        h.editor.selectedShapeIDs = h.editor.document.shapes.map(\.id)
        expect(!h.editor.canPerform(.openOnGitHub), "a box has no page")
    },
    test("its menu has Open on GitHub and Open Board in place of Open, and each does what it says") {
        let desk = CardDesk(), h = try desk.harness(), id = h.card("acme/shop#431")
        let menu = try require(h.secondaryClick(at: inside))
        expect(menu.outline.contains("Open on GitHub") && menu.outline.contains("Open Board") && !menu.outline.contains("Open"), "\(menu.outline)")
        try menu.choose("Open on GitHub")
        expectEqual(desk.opened.map(\.absoluteString), [page])
        try require(h.secondaryClick(at: inside)).choose("Open Board")
        expectEqual(h.editor.board, BoardID(owner: id), "even with nothing in it")
        expectEqual(desk.opened.count, 1)
    },
    test("a pill says what it changes is drawn inside, and once more is pushed, that it was before the last push; a click on it goes there") {
        let desk = CardDesk(), h = try desk.harness(), id = h.card("acme/shop#431")
        desk.faces[name("acme/shop#431")] = HandFaces.pushed
        expect(h.drawnPill(of: id) == nil, "nothing drawn")
        fill(id, in: h)
        expectEqual(h.drawnPill(of: id)?.text, "What it changes")
        desk.faces[name("acme/shop#431")]?.head = "1111111aaa"
        h.editor.adornmentsDidChange(for: [id])
        expectEqual(h.drawnPill(of: id)?.text, "Before the last push")
        let pill = try require(h.editor.adornmentFrames(of: id).first { $0.label.systemImage == "square.stack" })
        h.click(at: h.view(CGPoint(x: pill.rect.midX, y: pill.rect.midY)))
        h.wait(1)
        expectEqual(h.editor.board, BoardID(owner: id))
        expectEqual(desk.opened, [])
    },
    test("notes someone made on a card's board are no drawing, nor is a drawing whose commit isn't kept, and the pill goes with the drawing") {
        let h = try CardDesk().harness(), id = h.card("acme/shop#431")
        fill(id, in: h, drawing: false)
        expect(h.drawnPill(of: id) == nil, "made by hand")
        fill(id, in: h, commit: nil)
        expect(h.drawnPill(of: id) == nil, "no commit")
        fill(id, in: h)
        expect(h.drawnPill(of: id) != nil)
        h.editor.transact(on: BoardID(owner: id)) { t in for shape in t.document.shapes { t.delete([shape.id]) } }
        expect(h.drawnPill(of: id) == nil, "its board is empty")
        h.editor.undo()
        h.editor.goBack()
        expectEqual(h.editor.board, .root)
        expect(h.drawnPill(of: id) != nil)
        h.editor.transact { $0.setFileValue(DrawingsProperty.self, to: DrawingRecords()) }
        expect(h.drawnPill(of: id) == nil, "its drawing was let go")
    },
    test("VoiceOver hears a card's name, whether it's the person's turn, and its words; before they're known, that it's loading") {
        let desk = CardDesk(), h = try desk.harness(), id = h.card("acme/shop#431")
        desk.faces[name("acme/shop#431")] = HandFaces.said
        let said = try require(h.editor.accessibleDescription(of: id))
        expectEqual(said.label, "acme/shop#431, Pull Request, your turn")
        expectEqual(said.value, "Switch accounts to the new login. migrations failed, 20 min. Approved. #440 already used migration 0142.")
        desk.faces[name("acme/shop#431")] = nil
        expectEqual(h.editor.accessibleDescription(of: id)?.value, "Loading")
        expectEqual(h.editor.accessibleDescription(of: id)?.label, "acme/shop#431, Pull Request")
    },
    test("deleting one names it, and undo brings back what was drawn inside it") {
        let h = try CardDesk().harness(), id = h.card("acme/shop#431")
        fill(id, in: h)
        h.editor.selectedShapeIDs = [id]
        h.editor.perform(.delete)
        expectEqual(h.cards.count, 0)
        expect(h.editor.undoHistory.undoName?.hasPrefix("Delete") == true, h.editor.undoHistory.undoName ?? "no step")
        h.editor.undo()
        expectEqual(h.pulls, ["acme/shop#431"])
        expectEqual(h.editor.file[BoardID(owner: id)].shapes.count, 1)
    },
    test("Settings say whose account the GitHub CLI is signed in to, or what to do about it") {
        let client = ScriptedGitHub()
        client.login = "priya"
        expectEqual(try awaitResult { await GitHubAccount.asked(of: client) }.text, "priya")
        client.trouble = .signedOut
        expectEqual(try awaitResult { await GitHubAccount.asked(of: client) }, .trouble(.signedOut))
        expectEqual(GitHubAccount.trouble(.signedOut).text, "Not signed in")
        expectEqual(GitHubAccount.trouble(.signedOut).command, "gh auth login")
        expectEqual(GitHubAccount.trouble(.notInstalled).text, "GitHub CLI isn't installed")
        expectEqual(GitHubAccount.trouble(.notInstalled).command, nil)
    },
])
