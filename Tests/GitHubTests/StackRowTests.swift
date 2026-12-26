import Boards
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import CoreGraphics
import Draw
import Drawings
import Foundation
import GitHub
import Keyboard
import Selection
import TestKit
import Titles

// A stack's pull requests one by one: selected, opened as what they change or as their page, read by VoiceOver; and what the card itself opens.

private func link(_ number: Int) -> String { "https://github.com/acme/shop/pull/\(number)" }
/// The middle of row `index` of a card at (100, 100).
private func middle(_ index: Int) -> CGPoint { CGPoint(x: 260, y: 192 + CGFloat(index) * 46) }

/// The login stack's card, its four rows by hand.
@MainActor
private struct Login {
    let desk = CardDesk(), h: EditorHarness, id: ShapeID
    init(height: CGFloat = 289) throws {
        h = try desk.harness()
        desk.stacks[name("acme/shop#447")] = HandFaces.stack
        id = h.stack("acme/shop#447", height: height)
        h.editor.selectedShapeIDs = []
    }
    var opened: [String] { desk.opened.map(\.absoluteString) }
    var selected: [Int]? { h.editor.selectedItems?.ids.compactMap { ($0.base as? PullName)?.number } }

    /// A pull request's card away from the stack; `fill`: something on its board, drawn there at `commit` if it says one.
    @discardableResult
    func card(_ number: Int, at y: CGFloat, filled: Bool = true, drawnAt commit: String? = nil) -> ShapeID {
        let id = h.card("acme/shop#\(number)", at: CGPoint(x: 600, y: y))
        if filled { h.editor.transact(on: BoardID(owner: id)) { $0.insert(ShapeRecord(Box(CGRect(x: 0, y: 0, width: 100, height: 100)))) } }
        if let commit {
            h.editor.transact { t in
                var records = t.fileValue(DrawingsProperty.self)
                records.drawings["pr\(id)"] = DrawingRecord(board: BoardID(owner: id).description)
                t.setFileValue(DrawingsProperty.self, to: records)
                t.update(id) { $0.modify(as: PullRequestCard.self) { $0.props.drawn = commit } }
            }
        }
        h.editor.selectedShapeIDs = []
        return id
    }
}

@MainActor let stackRowTests = Suite("A stack's pull requests", [
    test("a click on one of the card selected selects it, ↑ and ↓ go from one to the next, and Escape goes back to the card") {
        let b = try Login()
        b.h.click(at: middle(1))
        expectEqual(b.h.editor.selectedShapeIDs, [b.id])
        b.h.wait(600)
        b.h.click(at: middle(1))
        expectEqual(b.selected, [451])
        expect(b.h.key(String(KeyChord.downArrow.key)))
        expectEqual(b.selected, [450])
        expect(b.h.key(String(KeyChord.upArrow.key)))
        expect(b.h.key(String(KeyChord.upArrow.key)))
        expectEqual(b.selected, [452])
        b.h.escape()
        expectEqual(b.selected, nil)
        expectEqual(b.h.editor.selectedShapeIDs, [b.id])
        expectEqual(b.opened, [])
    },
    test("Return, ⌘↓ and a double-click open a pull request's page while what it changes is drawn nowhere, and ⇧⌘O always does") {
        let b = try Login()
        b.h.editor.selectedShapeIDs = [b.id]
        b.h.editor.selectItems([name("acme/shop#450")], of: b.id)
        expect(b.h.key("\r"))
        b.h.hold(.command)
        expect(b.h.key(String(KeyChord.downArrow.key)))
        b.h.hold([])
        expectEqual(b.opened, [link(450), link(450)])
        b.h.wait(600)
        b.h.click(at: middle(0))
        b.h.click(at: middle(0), clickCount: 2)
        expectEqual(b.opened, [link(450), link(450), link(452)])
        b.card(452, at: 100, drawnAt: "9c1d2ef")
        b.h.editor.selectedShapeIDs = [b.id]
        b.h.editor.selectItems([name("acme/shop#452")], of: b.id)
        b.h.editor.perform(.openOnGitHub)
        expectEqual(b.opened.last, link(452))
        expectEqual(b.opened.count, 4)
        expectEqual(b.h.editor.board, .root)
        b.h.editor.selectItems([name("acme/shop#452"), name("acme/shop#451")], of: b.id)
        expect(!b.h.editor.canPerform(.openOnGitHub), "one page at a time")
    },
    test("one drawn opens as what it changes: drawn at the commit it stands at, else at any, else the first card with something on its board") {
        let b = try Login()
        b.desk.github.put(pull("acme/shop#451"))
        @MainActor func opens(_ card: ShapeID?, _ why: String) {
            b.h.editor.selectedShapeIDs = [b.id]
            b.h.editor.selectItems([name("acme/shop#451")], of: b.id)
            expect(b.h.key("\r"))
            expectEqual(b.h.editor.board, card.map { BoardID(owner: $0) } ?? .root, why)
            if card != nil { b.h.editor.goBack() }
        }
        b.card(451, at: 60, filled: false)
        b.desk.settle(b.h)
        opens(nil, "nothing on its board")
        expectEqual(b.opened, [link(451)])
        let notes = b.card(451, at: 200)
        opens(notes, "notes someone made")
        let old = b.card(451, at: 340, drawnAt: "1111111")
        opens(old, "drawn, before the last push")
        let now = b.card(451, at: 480, drawnAt: "9c1d2ef")
        opens(now, "drawn as it is now")
        expectEqual(b.opened.count, 1)
    },
    test("the card itself opens its next pull request, where GitHub has the stack, by Return, ⇧⌘O and its menu, and its title keeps its place in the menu once") {
        let b = try Login()
        b.desk.stacks = [:]
        let facts = stack(["acme/shop#447", "acme/shop#450", "acme/shop#451"], merged: 2)
        b.desk.github.put(facts.rows.enumerated().map { index, row in pull(row.name.text) { $0.stack = facts; if index < 2 { $0.state = .merged } } })
        b.desk.settle(b.h)
        b.h.editor.selectedShapeIDs = [b.id]
        expect(b.h.key("\r"))
        b.h.editor.perform(.openOnGitHub)
        let menu = try require(b.h.secondaryClick(at: CGPoint(x: 260, y: 112)))
        expectEqual(menu.outline.filter { $0.contains("Open") }, ["Open on GitHub"])
        try menu.choose("Open on GitHub")
        expectEqual(b.opened, Array(repeating: link(451), count: 3))
    },
    test("the line that says how many more there are is walked to like a row, and opens the stack on GitHub") {
        let b = try Login(height: 200)
        expectEqual(b.h.editor.shapeItems(of: b.id).map(\.title).last, "2 more")
        b.h.editor.selectedShapeIDs = [b.id]
        b.h.editor.selectItems([name("acme/shop#451")], of: b.id)
        expect(b.h.key(String(KeyChord.downArrow.key)))
        expectEqual(b.selected, [], "the line, no pull request")
        expect(b.h.key("\r"))
        expectEqual(b.opened, [link(447)])
        b.h.editor.perform(.openOnGitHub)
        expectEqual(b.opened.count, 2)
        b.h.wait(600)
        b.h.editor.selectedShapeIDs = []
        b.h.click(at: CGPoint(x: 440, y: 276), clickCount: 1)
        b.h.click(at: CGPoint(x: 440, y: 276), clickCount: 2)
        expectEqual(b.opened.count, 3)
    },
    test("none is moved or deleted: they're GitHub's, so ⌫ and ⌥↓ leave the board as it was") {
        let b = try Login()
        b.h.editor.selectedShapeIDs = [b.id]
        b.h.editor.selectItems([name("acme/shop#451")], of: b.id)
        let before = b.h.editor.document.shapes, step = b.h.editor.undoHistory.undoName
        b.h.editor.perform(.delete)
        b.h.hold(.option)
        _ = b.h.key(String(KeyChord.downArrow.key))
        b.h.hold([])
        expectEqual(b.h.editor.document.shapes, before)
        expectEqual(b.h.editor.undoHistory.undoName, step)
        expectEqual(b.selected, [451])
    },
    test("rows are where they're drawn as facts come: a click finds the ones there are now, and one that's gone is let go") {
        let b = try Login()
        b.desk.stacks = [:]
        expectEqual(b.h.editor.shapeItems(of: b.id).count, 0)
        var facts = stack(["acme/shop#447", "acme/shop#450", "acme/shop#451"])
        b.desk.github.put(facts.rows.map { row in pull(row.name.text) { $0.stack = facts } })
        b.desk.settle(b.h)
        b.h.editor.selectedShapeIDs = [b.id]
        b.h.click(at: middle(0))
        expectEqual(b.selected, [451])
        facts.rows.removeLast()
        for row in facts.rows { b.desk.github.change(row.name) { $0.stack = facts } }
        b.desk.github.change(name("acme/shop#451")) { $0.stack = nil }
        b.desk.pass(120, b.h)
        expectEqual(b.h.editor.shapeItems(of: b.id).compactMap { ($0.id.base as? PullName)?.number }, [450, 447])
        expectEqual(b.selected ?? [], [], "gone with its row")
    },
    test("VoiceOver hears whose turn it is, how much is merged and the line that matters, then each pull request, whole") {
        let b = try Login(), said = try require(b.h.editor.accessibleDescription(of: b.id))
        expectEqual(said.label, "acme/shop#447 stack, Stack, your turn")
        expectEqual(said.value, "New login. 2 of 4 merged. #451 migrations failed, 20 min")
        expectEqual(b.h.editor.shapeItems(of: b.id).map(\.title), [
            "Delete the old sessions table, #452, Draft, 24 passed",
            "Switch accounts to the new login, #451, Approved, migrations failed, next to merge",
            "Add the new login, #450, Merged yesterday", "Add the session model, #447, Merged Sunday",
        ])
    },
    test("on a board that can't be changed its rows are selected and opened all the same, and its heading isn't typed") {
        let b = try Login()
        b.h.editor.freeze([b.id])
        b.h.editor.selectedShapeIDs = [b.id]
        b.h.click(at: middle(1))
        expectEqual(b.selected, [451])
        expect(b.h.key("\r"))
        expectEqual(b.opened, [link(451)])
        b.h.editor.selectItems([], of: b.id)
        b.h.wait(600)
        b.h.click(at: CGPoint(x: 150, y: 119))
        expectEqual(b.h.editor.editingShapeID, nil)
    },
])
