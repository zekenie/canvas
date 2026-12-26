import AppKit
import Boards
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import DetailPanel
import Draw
import Drawings
import GitHub
import Selection
import SwiftUI
import TestKit

// A card with keys alone, in a window: its field, the pill that opens what's drawn in it, its menu, and its panel.

/// A board with a pull request's card on it, drawn inside, and the window it's in.
@MainActor
private struct Bench {
    let desk = CardDesk()
    let window: CardWindow
    let card = ShapeID()

    init() throws {
        desk.faces[name("acme/shop#431")] = HandFaces.pushed
        var props = PullRequestCard(frame: CGRect(x: 100, y: 150, width: 360, height: 121), pull: PullName("acme/shop#431"))
        props.drawn = "9c1d2ef"
        let root = CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: card, props))])
        let box = AnyShapeRecord(ShapeRecord(Box(CGRect(x: 0, y: 0, width: 100, height: 100))))
        window = try CardWindow(desk, file: CanvasFile(root: root, children: [card: CanvasDocument(shapes: [box])]))
        let drawing = DrawingRecord(board: BoardID(owner: card).description)
        window.editor.transact { $0.setFileValue(DrawingsProperty.self, to: DrawingRecords(drawings: ["pr": drawing])) }
        window.window.settle()
    }

    var editor: CanvasEditor { window.editor }

    func walk() -> KeyWalk {
        let window = window, editor = window.editor, card = card
        return KeyWalk(window.window, editor: editor, readers: [.canvas(window.canvas, selection: { editor.selectedShapeIDs.map { $0 == card ? "card" : "?" } },
                                                                        part: { editor.focusedPart?.title },
                                                                        frame: {
                                                                            guard let rect = editor.focusedPart?.rect ?? editor.selectionBounds else { return nil }
                                                                            return editor.shownFrame(ofWorld: rect, in: window.canvas)
                                                                        })], settle: .runLoop)
    }
}

@MainActor let cardKeyTests = Suite("A pull request's card with keys alone", [
    test("P and Return put one down and its field has the keyboard; what's typed is its name, and the keyboard is the canvas's again, the card selected") {
        let desk = CardDesk(), w = try CardWindow(desk)
        defer { w.window.close() }
        w.window.press("p")
        w.window.press(.return)
        w.window.settle()
        let field = try require(w.field)
        expect(w.window.firstResponder === field, "the field has the keyboard")
        w.window.type("nonsense")
        w.window.press(.return)
        w.window.settle()
        expect(w.window.firstResponder === field, "what isn't one stays")
        w.window.press("a", modifiers: .command)
        field.selectAll(nil)
        w.window.type("acme/shop#431")
        w.window.press(.return)
        w.window.settle()
        let card = try require(w.editor.document.shapes.first)
        expectEqual(card.typed(as: PullRequestCard.self)?.props.pull?.text, "acme/shop#431")
        expectEqual(w.editor.selectedShapeIDs, [card.id])
        expect(w.window.firstResponder === w.canvas, "the canvas has the keyboard")
        expectEqual(w.editor.undoHistory.undoName, "Add Pull Request")
    },
    test("Escape in the field takes the card away and gives the canvas the keyboard; so does a click elsewhere with nothing readable typed, and one with a name keeps it") {
        for (typed, isEscape, kept) in [("acme/shop#431", true, 0), ("nonsense", false, 0), ("acme/shop#431", false, 1)] {
            let desk = CardDesk(), w = try CardWindow(desk)
            defer { w.window.close() }
            w.window.press("p")
            w.window.press(.return)
            w.window.settle()
            w.window.type(typed)
            if isEscape { w.window.press(.escape) } else { w.window.makeFirstResponder(w.canvas) }
            w.window.settle()
            expectEqual(w.editor.document.shapes.count, kept, "\(typed), Escape: \(isEscape)")
            expectEqual(w.editor.editingShapeID, nil)
            expect(w.window.firstResponder === w.canvas)
        }
    },
    test("⌥Tab goes from the card to What it changes and back, showing where it is, and Return or Space there goes inside") {
        let b = try Bench()
        defer { b.window.window.close() }
        let walk = b.walk()
        walk.press(.tab)
        expectEqual(walk.focus.id, "canvas/card")
        let titles = b.editor.shapeParts(of: b.card).map(\.title)
        expect(titles.contains("What it changes"), "\(titles)")
        let ids = titles.map { "canvas/card/\($0)" }
        walk.go(ids[0], by: .optionTab)
        let cycle = walk.expectCycle(ids, wraps: .closed, forward: .optionTab, back: .optionBackTab)
        walk.expectShows(cycle.stops, by: .optionTab)
        for key in [Chord.return, .space] {
            walk.go("canvas/card/What it changes", by: .optionTab)
            walk.press(key)
            expectEqual(b.editor.board, BoardID(owner: b.card))
            b.editor.goBack()
            b.window.window.settle()
            b.editor.selectedShapeIDs = [b.card]
        }
        expectEqual(b.desk.opened, [])
    },
    test("Return on it goes inside, and its menu, opened by keys, has both ways to open it") {
        let b = try Bench()
        defer { b.window.window.close() }
        let walk = b.walk()
        walk.press(.tab)
        walk.press(.return)
        expectEqual(b.editor.board, BoardID(owner: b.card))
        // In no window: the menu is asked for, and never pops up on the screen.
        let h = try b.desk.harness(), card = h.card("acme/shop#431")
        h.editor.selectedShapeIDs = [card]
        expect(h.key(Chord(Key.return, .control)))
        let menu = try require(h.editor.menuToPopUp).menu
        let titles = menu.outline
        expectEqual(titles.filter { $0.hasPrefix("Open") }.count, 2, "\(titles)")
        try menu.choose("Open on GitHub")
        expectEqual(b.desk.opened.map(\.absoluteString), ["https://github.com/acme/shop/pull/431"])
    },
    test("its panel says what the card says, a line each, and its button opens the page, reached with Tab and pressed with Space") {
        let b = try Bench()
        defer { b.window.window.close() }
        b.editor.selectedShapeIDs = [b.card]
        b.window.window.settle()
        let words = b.window.hosting.controls(.staticText).map { $0.label ?? $0.title ?? "" }
        expectEqual(words, ["acme/shop#431", "Add refunds to orders",
                            "Info: Your turn", "Warning: priya pushed since your review, 40 min", "24 checks passed", "priya #431, +836 −41"])
        let button = try require(b.window.hosting.controls(.button).first { $0.label == "Open on GitHub" })
        expect(button.isEnabled)
        button.press()
        expectEqual(b.desk.opened.map(\.absoluteString), ["https://github.com/acme/shop/pull/431"])
        // Tab stops at buttons only where macOS's Keyboard navigation is on.
        guard NSApplication.shared.isFullKeyboardAccessEnabled else { return }
        let walk = b.walk()
        b.window.window.selectKeyView(following: b.window.canvas)
        walk.go("window/Open on GitHub")
        walk.press(.space)
        expectEqual(b.desk.opened.count, 2)
    },
])
