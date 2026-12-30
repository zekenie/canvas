import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Mentions
import Selection
import TestKit
import TextEditing

// A mention whose name is too wide for its line: it flows with the words, in pieces a character each, and is one thing all the
// same, on the canvas and in a text being edited: one mention, one step of the caret, one Backspace, one name read aloud.

private let long = "Quarterly planning for the whole design team"

@MainActor private let note = MentionTextStyle(font: .systemFont(ofSize: 16), color: NSColor(white: 0.12, alpha: 1), lineHeight: 19)

private func live(_ label: String) -> MentionResolution {
    .live(MentionAppearance(label: label, systemImage: "rectangle.fill", kindName: "Plate", detail: "Plate"))
}

/// "Ask Ann about <the long name> today", in a jot 200 wide.
@MainActor private let asking = MentionText([.text("Ask Ann about "), .mention(idA, label: long), .text(" today")])

/// A jot being edited that says `text`, the plate it mentions called by the long name.
@MainActor private func editing(_ text: MentionText = asking, called name: String = long) throws -> EditedJot {
    try EditedJot(text) { $0.rename(idA, name) }
}

@MainActor private extension EditedJot {
    /// Every character of the one pill.
    var pillRange: NSRange {
        get throws {
            let (location, pill) = try require(pills.first)
            return NSRange(location: location, length: pill.length)
        }
    }

    /// The pill's rects on the board, a line each, in the text view's coordinates, which are the jot's.
    var lines: [CGRect] { h.editor.mentionPills(of: jot).flatMap(\.lines) }
}

@MainActor let wrappingTests = Suite("Wrapping", [
    test("a name breaks between words, each piece no wider than the line; a word too long for a line is broken in it, and nothing is broken more than a name takes") {
        @MainActor func widths(_ label: String, line: CGFloat) -> [CGFloat] {
            let string = note.attributedString(MentionText([.mention(idA, label: "")]), width: line) { _ in live(label) }
            var widths: [CGFloat] = []
            string.enumerateAttribute(.attachment, in: NSRange(location: 0, length: string.length)) { value, _, _ in
                if let piece = value as? NSTextAttachment { widths.append(piece.bounds.width) }
            }
            return widths
        }
        @MainActor func breaksWord(_ label: String, line: CGFloat) -> Bool {
            MentionTextStyle.breaksWordOfName(in: note.attributedString(MentionText([.mention(idA, label: "")]), width: line) { _ in live(label) })
        }
        expectEqual(widths(long, line: 168).count, 7, "a word each")
        expect(!breaksWord(long, line: 168))
        expectEqual(widths("Groceries", line: 168).count, 1)
        // Three lines' worth of one word.
        let word = "MentionValidationPluginRegistrarTests"
        expect(breaksWord(word, line: 120))
        expect((3...4).contains(widths(word, line: 120).count), "\(widths(word, line: 120))")
        // A script with no spaces breaks between its letters, a few to a piece.
        let letters = widths(String(repeating: "四半期計画", count: 16), line: 168)
        expect((10...40).contains(letters.count), "\(letters.count)")
        for label in [long, word, String(repeating: "四半期計画", count: 16), "/orders/{id}/refunds/{refundId}/lines"] {
            for line: CGFloat in [40, 90, 168, 400] {
                expect(widths(label, line: line).allSatisfy { $0 <= line && $0 > 0 }, "\(label) on \(line): \(widths(label, line: line))")
            }
        }
    },

    test("a pill whole on a line is one character; one too wide for it is one for each piece, all as tall as the line lets it be; by itself, or on one line, it's cut") {
        let short = note.attributedString(MentionText([.mention(idA, label: "")]), width: 168) { _ in live("Groceries") }
        expectEqual(short.length, 1)
        let string = note.attributedString(MentionText([.mention(idA, label: "")]), width: 168) { _ in live(long) }
        expectEqual(string.length, 7)
        let pill = try require(string.attribute(.attachment, at: 0, effectiveRange: nil) as? MentionAttachment)
        expectEqual(pill.length, 7)
        expectEqual(pill.rest.count, 6)
        for piece in pill.rest {
            expectEqual(piece.bounds.height, pill.bounds.height)
            expectEqual(piece.bounds.minY, pill.bounds.minY)
            expect(piece.bounds.width <= 168 && piece.head === pill, "\(piece.bounds)")
        }
        // However wide the line, a name wider than 16 em flows: a pill that long moved whole to the next line would leave a hole.
        expectEqual(note.attributedString(MentionText([.mention(idA, label: "")]), width: 1_000) { _ in live(long) }.length, 7)
        expectEqual(MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live(long), style: note, width: 168).length, 1)
        // It reads back as one mention.
        let back: MentionText = MentionTextStyle.mentionText(from: string)
        expectEqual(back, MentionText([.mention(idA, label: long)]))
    },

    test("on the canvas a long name is whole, on as many lines as it needs, and is found on each of them and nowhere between") {
        let h = try mentionHarness()
        h.editor.add(Plate(CGRect(x: 300, y: 0, width: 120, height: 80)), titled: long, id: idA)
        let jot = h.editor.add(Jot(CGRect(x: 0, y: 0, width: 200, height: 200), text: asking), titled: nil)
        let pills = h.editor.mentionPills(of: jot)
        expectEqual(pills.count, 1, "one mention, however many lines")
        let pill = try require(pills.first)
        expect(pill.lines.count >= 2, "\(pill.lines)")
        for (line, next) in zip(pill.lines, pill.lines.dropFirst()) {
            expect(next.minY > line.maxY - 1 && next.minY - line.minY < 25, "a line below: \(line), \(next)")
        }
        let frame = CGRect(x: 0, y: 0, width: 200, height: 200)
        for line in pill.lines { expect(frame.contains(line), "\(line) in the jot") }
        for line in pill.lines { expect(pill.contains(CGPoint(x: line.midX, y: line.midY))) }
        let last = try require(pill.lines.last)
        expect(!pill.contains(CGPoint(x: last.maxX + 4, y: last.midY)), "past its end, on its last line")
        expectEqual(pill.frame, pill.lines[0])
    },

    test("Find marks a name's every line, and the words after it where they are") {
        let text = MentionText([.mention(idA, label: long), .text(" today")])
        let string = note.attributedString(text, width: 168) { _ in live(long) }
        let reading = text.reading { _, label in label }
        let name = reading.drawnRange(of: NSRange(location: 3, length: 4)), after = reading.drawnRange(of: NSRange(location: long.utf16.count + 1, length: 5))
        expectEqual(name, NSRange(location: 0, length: 1), "a mention counts as one character")
        let rects = note.lineRects(of: [name, after], in: string, size: CGSize(width: 168, height: 400))
        expect(rects[0].count >= 2, "\(rects[0])")
        expectEqual(rects[1].count, 1)
        let whole = try require(rects[0].last), word = try require(rects[1].first)
        expect(word.minY > whole.minY - 1 && (word.minY > whole.minY + 1 || word.minX >= whole.maxX), "\(word) after \(whole)")
        expect(word.width > 20 && word.width < 60, "the word's own width: \(word)")
    },

    // MARK: Being edited

    test("each piece is where the canvas draws it") {
        let session = try editing()
        let onCanvas = session.lines, range = try session.pillRange
        expect(onCanvas.count >= 2)
        // A point on each of the canvas's lines is on the pill in the text view.
        for line in onCanvas {
            for x in [line.minX + 2, line.maxX - 2] {
                session.textView.setSelectedRange(NSRange(location: 0, length: 0))
                expect(session.textView.selectPill(at: CGPoint(x: x, y: line.midY)), "\(x) on \(line)")
                expectEqual(session.textView.selectedRange(), range, "\(x) on \(line)")
            }
        }
        expect(!session.textView.selectPill(at: CGPoint(x: 5, y: 190)))
    },

    test("the caret steps over it with one press, either way, up and down too, and never stops inside it") {
        let session = try editing()
        let range = try session.pillRange, view = session.textView
        view.setSelectedRange(NSRange(location: range.location, length: 0))
        session.window.press(.right)
        expectEqual(view.selectedRange(), NSRange(location: NSMaxRange(range), length: 0))
        session.window.press(.left)
        expectEqual(view.selectedRange(), NSRange(location: range.location, length: 0))
        view.setSelectedRange(NSRange(location: range.location + 2, length: 0))
        expect([range.location, NSMaxRange(range)].contains(view.selectedRange().location), "\(view.selectedRange())")
        // From the first line down to the last and back: every stop is off the pill.
        view.setSelectedRange(NSRange(location: 2, length: 0))
        var stops: [Int] = []
        for _ in 0..<6 { session.window.press(.down); stops.append(view.selectedRange().location) }
        expect(stops.contains { $0 >= NSMaxRange(range) }, "down gets past it: \(stops)")
        for _ in 0..<6 { session.window.press(.up); stops.append(view.selectedRange().location) }
        expect(view.selectedRange().location <= range.location, "and up: \(stops)")
        expect(stops.allSatisfy { $0 <= range.location || $0 >= NSMaxRange(range) }, "\(stops) around \(range)")
    },

    test("⇧→ and ⇧← take it into a selection whole, and leave it out again") {
        let session = try editing()
        let range = try session.pillRange, view = session.textView
        let shiftRight = Chord(Key.right, .shift), shiftLeft = Chord(Key.left, .shift)
        view.setSelectedRange(NSRange(location: range.location, length: 0))
        session.window.press(shiftRight)
        expectEqual(view.selectedRange(), range)
        expect(try require(session.pills.first).pill.isSelected)
        session.window.press(shiftRight)
        expectEqual(view.selectedRange(), NSRange(location: range.location, length: range.length + 1), "and the space after it")
        session.window.press(shiftLeft)
        session.window.press(shiftLeft)
        expectEqual(view.selectedRange().length, 0, "back where it began")
        expectEqual(view.selectedRange().location, range.location)
        view.setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
        session.window.press(shiftLeft)
        expectEqual(view.selectedRange(), range)
        session.window.press(shiftRight)
        expectEqual(view.selectedRange(), NSRange(location: NSMaxRange(range), length: 0))
    },

    test("one Backspace deletes it, and so do ⌦ and ⌘⌫ from a line of it; undo brings it back whole, and redo takes it again") {
        for (chord, caret) in [(Chord.delete, 1), (Chord.forwardDelete, 0), (Chord(Key.delete, .command), 1)] {
            let session = try editing()
            let range = try session.pillRange, view = session.textView, before = session.storage.length
            view.setSelectedRange(NSRange(location: caret == 0 ? range.location : NSMaxRange(range), length: 0))
            session.window.press(chord)
            expect(session.pills.isEmpty, "\(chord): \(session.string)")
            expect(!session.string.contains("\u{FFFC}"), "\(chord): none of it is left: \(session.string)")
            expectEqual(session.committed?.mentioned, [])
            expect(session.string.hasSuffix(" today"), "\(chord): what's after it stays: \(session.string)")
            try require(view.undoManager).undo()
            expectEqual(session.storage.length, before, "\(chord), undone")
            expectEqual(session.committed?.mentioned, [idA])
            expectEqual(try session.pillRange, range)
            try require(view.undoManager).redo()
            expect(session.pills.isEmpty && !session.string.contains("\u{FFFC}"), "\(chord), redone")
        }
    },

    test("typing over it, or beside it, is plain text, and it stays one mention of what it names") {
        let session = try editing()
        let range = try session.pillRange
        session.textView.setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
        session.type("x")
        expectEqual(session.committed, MentionText([.text("Ask Ann about "), .mention(idA, label: long), .text("x today")]))
        session.textView.setSelectedRange(range)
        session.type("milk")
        expectEqual(session.committed, MentionText(plain: "Ask Ann about milkx today"))
    },

    test("⌃T beside it changes nothing, on either side of it") {
        let session = try editing(MentionText([.text("Ask"), .mention(idA, label: long), .text("today")]))
        let range = try session.pillRange, before = session.string
        expect(range.length > 1)
        for caret in [range.location, NSMaxRange(range)] {
            session.textView.setSelectedRange(NSRange(location: caret, length: 0))
            session.textView.transpose(nil)
            expectEqual(session.string, before, "at \(caret)")
            expectEqual(try session.pillRange, range)
            expectEqual(session.textView.mentionText.mentioned, [idA])
        }
        session.textView.setSelectedRange(NSRange(location: 2, length: 0))
        session.textView.transpose(nil)
        expect(session.string.hasPrefix("Aks"), "elsewhere it swaps two letters: \(session.string)")
    },

    test("in a paragraph written from the right its words are in their order; a name written from the right is on one line, cut") {
        @MainActor func string(_ label: String) -> NSAttributedString {
            note.attributedString(MentionText([.text("שלום "), .mention(idA, label: ""), .text(" עולם")]), width: 200) { _ in live(label) }
        }
        let english = string(long), size = CGSize(width: 200, height: 400)
        let storage = NSTextStorage(attributedString: english), manager = NSLayoutManager(), container = NSTextContainer(size: size)
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        var pieces: [(line: CGFloat, x: CGFloat)] = []
        english.enumerateAttribute(.attachment, in: NSRange(location: 0, length: english.length)) { value, range, _ in
            guard value != nil else { return }
            let glyph = manager.glyphIndexForCharacter(at: range.location)
            pieces.append((manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY, manager.location(forGlyphAt: glyph).x))
        }
        expectEqual(pieces.count, 7)
        let together = zip(pieces, pieces.dropFirst()).filter { $0.line == $1.line }
        expect(!together.isEmpty)
        for (before, after) in together { expect(before.x < after.x, "\(pieces)") }

        let hebrew = string("תכנון רבעוני עבור כל צוות העיצוב שלנו במשרד")
        var count = 0
        hebrew.enumerateAttribute(.attachment, in: NSRange(location: 0, length: hebrew.length)) { value, range, _ in
            guard let piece = value as? NSTextAttachment else { return }
            count += range.length
            expect(piece.bounds.width <= 200, "\(piece.bounds)")
        }
        expectEqual(count, 1)
    },

    test("a click on any of its lines selects it, and a double-click goes to what it names") {
        let session = try editing()
        let range = try session.pillRange
        for line in session.lines {
            session.textView.setSelectedRange(NSRange(location: 0, length: 0))
            session.pressAndRelease(at: CGPoint(x: line.midX, y: line.midY))
            expectEqual(session.textView.selectedRange(), range, "\(line)")
        }
        let last = try require(session.lines.last)
        session.moveMouse(to: CGPoint(x: last.midX, y: last.midY))
        expectEqual(session.h.editor.hovered, idA)
        session.click(at: CGPoint(x: last.midX, y: last.midY), clicks: 2)
        session.h.scheduler.advance(by: .zero)
        expectEqual(session.h.editor.selectedShapeIDs, [idA])
    },

    test("a rename keeps its characters, so what was typed before is undone where it was: a longer name, one word, and back") {
        let session = try editing()
        let range = try session.pillRange, view = session.textView
        view.setSelectedRange(NSRange(location: session.storage.length, length: 0))
        session.type("!")
        for name in ["Food", "The quarterly planning of the whole design team and of everyone who works with them", "", long] {
            if name.isEmpty { session.h.editor.delete(idA) } else if session.h.editor.document[idA] != nil { session.h.editor.rename(idA, name) }
            expectEqual(try session.pillRange, range, "called “\(name)”")
        }
        try require(view.undoManager).undo()
        expect(session.string.hasSuffix(" today"), session.string)
        expectEqual(try session.pillRange, range)
    },

    test("in a narrower line and in bigger letters it breaks again, in as many characters") {
        let session = try editing(MentionText([.text("See "), .mention(idA, label: "Design team"), .text(".")]), called: "Design team")
        let range = try session.pillRange
        expectEqual(range.length, 2)
        let pill = try require(session.pills.first).pill
        expect(pill.bounds.width > 80, "whole, in its first character: \(pill.bounds)")
        expectEqual(pill.rest.map(\.bounds.width), [0])
        session.textView.restyle(MentionTextStyle(font: .systemFont(ofSize: 40), color: .black, lineHeight: 48))
        let big = try require(session.pills.first).pill
        expectEqual(try session.pillRange, range)
        expect(try require(big.rest.first).bounds.width > 20, "in two: \(big.rest.map(\.bounds))")
    },

    test("copy, VoiceOver and its menu have it as one mention") {
        let session = try editing()
        let range = try session.pillRange, view = session.textView
        view.setSelectedRange(range)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        expect(view.writeSelection(to: board, type: .string))
        expectEqual(board.string(forType: .string), "@" + long)
        let whole = NSRange(location: 0, length: session.storage.length)
        expectEqual(view.accessibilityString(for: whole), "Ask Ann about \(long), Plate today")
        expectEqual(view.accessibilityString(for: range), "\(long), Plate")
        expectEqual(view.accessibilitySelectedText(), "\(long), Plate")
        // Its menu, from its last line, turns all of it into its name.
        let last = try require(session.lines.last)
        let menu = try require(view.menu(for: session.mouse(.rightMouseDown, at: CGPoint(x: last.midX, y: last.midY))))
        try menu.choose("Remove Mention")
        expectEqual(session.committed, MentionText(plain: "Ask Ann about \(long) today"))
    },
])
