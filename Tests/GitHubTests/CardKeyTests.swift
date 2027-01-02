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

// A card with keys alone, in a window: the pill that opens what's drawn in it, its menu, and its panel.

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
