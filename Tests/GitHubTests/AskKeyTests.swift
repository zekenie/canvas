import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import GitHub
import LanguageModels
import Mentions
import Selection
import TestKit
import TextEditing

// The GitHub field with keys alone, in a window: G, typing, `@`, Return, Escape and a click elsewhere, and how it's drawn.

@MainActor private func looking(_ w: CardWindow) -> Bool {
    w.editor.document.shapes.contains { $0.kind == AskCard.kind && w.editor.accessibleDescription(of: $0.id)?.value?.hasSuffix("Looking") == true }
}

@MainActor let askKeyTests = Suite("The GitHub field with keys alone", [
    test("G opens it with the keyboard in it; a link typed and Return is the card, selected, and the canvas has the keyboard again") {
        let desk = CardDesk(), w = try CardWindow(desk)
        defer { w.window.close() }
        desk.github.put(pull("acme/shop#431"))
        w.window.press("g")
        w.window.settle()
        let field = try require(w.field)
        expect(w.window.firstResponder === field, "the field has the keyboard")
        w.window.type("https://github.com/acme/shop/pull/431")
        w.window.press(.return)
        spinRunLoop(until: { w.editor.document.shapes.first?.kind == PullRequestCard.kind }, timeout: 10)
        w.window.settle()
        let card = try require(w.editor.document.shapes.first)
        expectEqual(card.typed(as: PullRequestCard.self)?.props.pull?.text, "acme/shop#431")
        expectEqual(w.editor.selectedShapeIDs, [card.id])
        expect(w.window.firstResponder === w.canvas, "the canvas has the keyboard")
    },
    test("@ lists the board's shapes, Return there picks one, and the pill is among the words; the next Return asks") {
        let desk = CardDesk(), w = try CardWindow(desk)
        defer { w.window.close() }
        w.editor.transact { $0.insert(ShapeRecord(ItemCard(frame: CGRect(x: 40, y: 40, width: 360, height: 97), link: ItemName("acme/shop#466")))) }
        desk.model.queue("NONE")
        w.window.press("g")
        w.window.settle()
        w.window.type("PR that fixes @466")
        w.window.settle()
        w.window.press(.return)
        w.window.settle()
        @MainActor func words() -> String? { w.editor.document.shapes.lazy.compactMap { $0.typed(as: AskCard.self)?.props.text }.first?.plainText() }
        expectEqual(words()?.trimmingCharacters(in: .whitespaces), "PR that fixes @acme/shop#466")
        expect(!looking(w), "that Return was the list's")
        w.window.press(.return)
        spinRunLoop(until: { desk.model.requests.count == 1 }, timeout: 10)
        expect(desk.model.requests.first?.messages.first?.text.contains("PR that fixes acme/shop#466") == true)
    },
    test("a click elsewhere keeps its words, and opening it types in them again; Escape there puts them back as they were") {
        let desk = CardDesk(), w = try CardWindow(desk)
        defer { w.window.close() }
        w.window.press("g")
        w.window.settle()
        w.window.type("sam’s react upgrade")
        w.window.makeFirstResponder(w.canvas)
        w.editor.endEditing()
        w.window.settle()
        let card = try require(w.editor.document.shapes.first)
        @MainActor func words() -> String? { w.editor.document[card.id]?.typed(as: AskCard.self)?.props.text.plainText() }
        expectEqual(words(), "sam’s react upgrade")
        w.editor.selectedShapeIDs = [card.id]
        w.window.press(.return)
        w.window.settle()
        expect(w.window.firstResponder === w.field)
        w.window.type(" docs")
        expectEqual(words(), "sam’s react upgrade docs")
        w.window.press(.escape)
        w.window.settle()
        expectEqual(words(), "sam’s react upgrade")
        expect(w.window.firstResponder === w.canvas)
    },
    test("it's drawn as its cards are: the mark and the words where theirs are, the sign of Return once there's something to send, and bright only while it's typed in") {
        let a = try Asking()
        let id = a.h.add(AskCard(frame: CGRect(x: 100, y: 100, width: 360, height: 44), text: "sam’s react upgrade"))
        @MainActor func drawn(dark: Bool) -> NSBitmapImageRep { renderBitmap(a.editor, size: CGSize(width: 600, height: 300), dark: dark) }
        for dark in [false, true] {
            a.editor.endEditing()
            let left = drawn(dark: dark)
            expectEqual(pixel(left, at: CGPoint(x: 300, y: 104))[0], dark ? 143 : 248, "dim while nobody's in it")
            expect(ink(left, in: CGRect(x: 111, y: 114, width: 16, height: 16)) > 60, "the mark")
            expect(ink(left, in: CGRect(x: 135, y: 112, width: 120, height: 20)) > 200, "the words")
            expectEqual(ink(left, in: CGRect(x: 430, y: 112, width: 20, height: 20)), 0)
            a.editor.beginEditing(id)
            let typing = drawn(dark: dark)
            expectEqual(pixel(typing, at: CGPoint(x: 300, y: 104))[0], 235)
            expect(ink(typing, in: CGRect(x: 430, y: 112, width: 20, height: 20)) > 10, "Return's sign")
            expectEqual(ink(typing, in: CGRect(x: 135, y: 112, width: 120, height: 20)), 0, "the words are the field's")
        }
    },
])
