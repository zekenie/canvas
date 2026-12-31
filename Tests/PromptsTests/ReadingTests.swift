import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing

private final class Flipped: NSView {
    override var isFlipped: Bool { true }
}

/// An answer's words open to be read or typed in: the view over its card in an unshown window, as the canvas lays it out.
@MainActor
final class Reading {
    let desk: Desk
    let view: NSView
    let first: NSTextView
    let window: NSWindow
    var isOver: Bool { desk.editor.editingShapeID == nil }

    /// Opened from its card's part, as Return on it does, or pressed at a point of the card; `begun`, it's open already, and only shown.
    init(_ desk: Desk, _ prompt: ShapeID, at press: CGPoint? = nil, selectingWord: Bool = false, opening part: ShapePart? = nil, begun: Bool = false) throws {
        self.desk = desk
        let corner = try require(desk.editor.shapeContext.frame(of: prompt)).origin
        if begun {
            expectEqual(desk.editor.editingShapeID, prompt)
        } else if let press {
            expect(desk.editor.beginEditing(prompt, at: CGPoint(x: corner.x + press.x, y: corner.y + press.y), clickCount: selectingWord ? 2 : 1))
        } else {
            try require(part ?? desk.editor.shapeParts(of: prompt).last { $0.title.hasPrefix("Claude: ") }).press(desk.editor)
        }
        let made = try require(desk.editor.makeEditingView())
        view = made.view
        first = try require(made.firstResponder as? NSTextView)
        let host = Flipped(frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
        window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.addSubview(view)
        layOut()
        window.makeFirstResponder(first)
    }

    /// Puts it over its card again, as the canvas does when that's grown.
    func layOut() {
        guard let box = desk.editor.editingFrame else { return }
        view.frame = desk.editor.camera.toView(box)
        view.bounds = CGRect(origin: .zero, size: box.size)
    }

    /// What has the keys.
    var typedIn: NSTextView? { window.firstResponder as? NSTextView }
    func type(_ words: String) {
        for character in words {
            if character == "\n" { typedIn?.insertNewline(nil) } else { typedIn?.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
            layOut()
        }
    }

    /// Has the words of the part typed in be these, as Select All and typing do.
    func retype(_ words: String) {
        typedIn?.selectAll(nil)
        typedIn?.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0))
        layOut()
    }

    func press(_ command: Selector) { typedIn?.doCommand(by: command) }
    func leave() { press(#selector(NSResponder.cancelOperation(_:))) }

    /// A key pressed with ⌘ held, as the window hands it round.
    func command(_ character: String, _ code: UInt16) throws -> Bool {
        let event = try require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                 characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code))
        return window.contentView?.performKeyEquivalent(with: event) == true
    }

    var texts: [NSTextView] { view.subviews.compactMap { $0 as? NSTextView } }
    var said: [String] { texts.map(\.string).sorted() }
    func copied(_ words: String) throws -> String {
        let range = (first.string as NSString).range(of: words)
        first.setSelectedRange(range)
        return (first.string as NSString).substring(with: first.selectedRange())
    }
}

/// Where the first line of the last answer is, from the card's corner.
@MainActor func answerTop(_ desk: Desk, _ prompt: ShapeID) -> CGFloat {
    let card = desk.editor.shapeContext.frame(of: prompt)!, part = desk.editor.shapeParts(of: prompt).last { $0.title.hasPrefix("Claude: ") }!
    return part.rect.minY - card.minY + 4
}

private let long = "Start here\n" + (1...6).map { "## Part \($0)\n\n" + String(repeating: "a line of \($0)\n", count: 15) }.joined()

@MainActor let readingTests = Suite("Reading an answer", [
    test("its words are selected and copied as they're written; Escape ends it, and nothing of it is changed") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "# Keep\n\n- the `zoom`, see [style](style.md) <!--pull:a-->\n")
        let reading = try Reading(desk, prompt)
        expectEqual(reading.said, ["# Keep\n\n- the `zoom`, see [style](style.md) <!--pull:a-->"], "a link is its words, not a pill, so it's copied as it is")
        expectEqual(try reading.copied("see [style]"), "see [style]")
        let card = desk.card(prompt)
        reading.leave()
        expect(reading.isOver)
        expectEqual(desk.card(prompt), card)
    },
    test("an answer is set in the mono font, headings, marks and code too, in the view it's read in as on its card") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "# Keep\n- the `zoom` it was left at\nand more")
        let reading = try Reading(desk, prompt), text = try require(reading.first.textStorage)
        var fonts: [NSFont] = []
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, _, _ in if let font = value as? NSFont { fonts.append(font) } }
        expect(!fonts.isEmpty && fonts.allSatisfy(\.isFixedPitch), "\(fonts.map(\.fontName))")
    },
    test("an answered prompt's dot shows in blue with no pointer near; one with no answer, or turned over, shows none") {
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: CGPoint(x: 40, y: 60))
        let frame = try require(desk.editor.shapeContext.frame(of: prompt))
        @MainActor func isBlue() -> Bool {
            let hasAnswer = desk.editor.shapeContext.geometry(of: prompt)?.parts.contains(where: \.isConnectable) == true
            let found = pixel(renderBitmap(desk.editor, size: CGSize(width: 600, height: 400)), at: hasAnswer ? desk.dot(prompt) : CGPoint(x: 412, y: frame.midY))
            return found[2] > 180 && found[0] < 100
        }
        expect(frame.maxX < 500 && !isBlue())
        desk.answer(prompt, "Keep the zoom")
        expect(isBlue())
        desk.runs.turn(prompt)
        expect(!isBlue())
    },
    test("pressed on a word it starts there, and only the words are its: the rest of the card is pressed as it is") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "Keep the zoom")
        let run = try require(desk.editor.shapeParts(of: prompt).first { $0.title == "Run Again" }).rect, top = answerTop(desk, prompt)
        let reading = try Reading(desk, prompt, at: CGPoint(x: 20, y: top + 10), selectingWord: true)
        expectEqual((reading.first.string as NSString).substring(with: reading.first.selectedRange()), "Keep")
        expectEqual(reading.view.hitTest(CGPoint(x: run.midX, y: run.midY)), nil)
        expect(reading.view.hitTest(CGPoint(x: 60, y: 40 + top + 10)) === reading.first)
    },
    test("a folded answer's part that was opened last is what's typed in, else the lines above its headings, and with neither the first part opens") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, long)
        do {
            let reading = try Reading(desk, prompt)
            expectEqual(reading.said, ["Start here"])
            let turn = try require(desk.card(prompt).turns.last).id
            desk.board.look(at: prompt) { $0.open[turn] = ["part-2"] }
            reading.layOut()
            expectEqual(reading.said, ["Start here"])
            desk.editor.endEditing()
            let again = try Reading(desk, prompt)
            expect(again.said.count == 1 && again.said[0].contains("a line of 2"), "\(again.said)")
            desk.editor.endEditing()
        }
        desk.answer(prompt, long.replacingOccurrences(of: "Start here\n", with: ""))
        let reading = try Reading(desk, prompt)
        expectEqual(reading.said.count, 1)
        expect(reading.said[0].contains("a line of 1"))
    },
    test("what's still coming comes there too, what's selected staying so; turned over or run again, it's over") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.model.queue(script: [.text("Keep the"), .hold, .text(" zoom"), .hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        let reading = try Reading(desk, prompt)
        expectEqual(reading.said, ["Keep the"], "the mark of where it's writing isn't copied")
        reading.first.setSelectedRange(NSRange(location: 0, length: 4))
        desk.model.release()
        desk.until { desk.model.waiting == 1 }
        expectEqual(reading.said, ["Keep the zoom"])
        expectEqual(reading.first.selectedRange(), NSRange(location: 0, length: 4))
        desk.runs.turn(prompt)
        desk.settle()
        expect(reading.isOver)
        desk.end([prompt])
    },
    test("⌘⏎ in the words runs the prompt again, and the words go") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "one")
        let reading = try Reading(desk, prompt)
        desk.model.queue(script: [.hold])
        expect(try reading.command("\r", 36))
        desk.until { desk.model.requests.count == 2 && desk.model.waiting == 1 }
        expect(reading.isOver)
        desk.end([prompt])
    },
    test("a press where no word of an answer has come opens the box instead") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.model.queue(script: [.hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        expect(!desk.buttons(prompt).contains { $0.hasPrefix("Claude: ") })
        expect(desk.editor.beginEditing(prompt, at: CGPoint(x: 60, y: 90)))
        let opened = try require(desk.editor.makeEditingView()?.firstResponder as? NSTextView)
        expect(opened.isEditable && opened.string.isEmpty)
        desk.end([prompt])
    },
    test("its words stand on the same pixels as the card's") {
        let desk = try Desk(), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "# Keep the zoom\n\nA board used to open at 100% wherever you had left it. It now opens at the zoom you closed it at.\n\n- one `camera`\n- 日本語 and שלום 🙂\n\n```\nlet x = 1\n```\nend")
        let size = CGSize(width: 440, height: 400), card = renderBitmap(desk.editor, size: size, scale: 2)
        let reading = try Reading(desk, prompt), under = renderBitmap(desk.editor, size: size, scale: 2), host = try require(reading.window.contentView)
        reading.window.appearance = NSAppearance(named: .aqua)
        host.setFrameSize(size)
        let words = try require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: words)
        let both = drawing(size, on: .white) {
            under.draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
            words.draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        try shoot(both, "answer-reading")
        func dark(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> Bool {
            (bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 1) < 0.5
        }
        var inks = (card: 0, under: 0, off: 0)
        for y in 90..<550 {
            for x in 100..<720 {
                let on = dark(card, x, y)
                if on { inks.card += 1 }
                if dark(under, x, y) { inks.under += 1 }
                if on != dark(both, x, y) { inks.off += 1 }
            }
        }
        expect(inks.card > 400, "\(inks)")
        expect(inks.under < inks.card / 20, "the card leaves the words to the view: \(inks)")
        expect(inks.off < inks.card / 8, "\(inks)")
    },
])
