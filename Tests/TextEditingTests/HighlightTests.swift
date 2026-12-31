import AppKit
import CanvasTesting
import TestKit
import TextEditing

// `EditingTextView.highlights`: ranges of the text drawn on a rounded background under it, as a
// mention's pill is. Where they go, when the view draws them again, and what it draws, over a text
// view in an unshown window. Slash commands mark a command typed on a line with them (SlashCommandsTests).

private let sand = NSColor(red: 1, green: 0.9, blue: 0.4, alpha: 1)

private func mark(_ location: Int, _ length: Int) -> TextHighlight {
    TextHighlight(range: NSRange(location: location, length: length), fill: sand)
}

/// A text view of the kind `make` makes, in an unshown window, the keyboard in it.
@MainActor private func textInWindow<View: EditingTextView>(_ string: String, _ make: (CGRect) -> View) -> (window: NSWindow, view: View) {
    let window = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    let view = make(CGRect(x: 0, y: 0, width: 300, height: 200))
    view.string = string
    window.contentView = view
    window.makeFirstResponder(view)
    return (window, view)
}

@MainActor private func highlightedText(_ string: String = "apple banana cherry") -> (window: NSWindow, view: EditingTextView) {
    textInWindow(string) { EditingTextView(frame: $0) }
}

/// A text view that counts the times it was told to be drawn again. (`needsDisplay` can't say: AppKit
/// keeps the dirty rects an earlier request left, so it doesn't go back to false when set to it.)
@MainActor private final class RedrawCountingText: EditingTextView {
    private(set) var redraws = 0

    override var needsDisplay: Bool {
        didSet { if needsDisplay { redraws += 1 } }
    }
}

/// A text view that keeps what it was told of its spelling.
@MainActor private final class SpellingMarks: EditingTextView {
    private(set) var marks: [(value: Int, range: NSRange)] = []

    override func setSpellingState(_ value: Int, range: NSRange) {
        marks.append((value, range))
        super.setSpellingState(value, range: range)
    }
}

@MainActor let highlightTests = Suite("Highlights", [
    test("room an owner keeps after a name's last letter, by a kern, is outside its mark; any other mark takes its half of it") {
        let (_, view) = highlightedText(), marked = mark(6, 6), named = TextHighlight(range: marked.range, fill: sand, isName: true)
        let before = try require(view.frames(of: marked).first)
        try require(view.textStorage).addAttribute(.kern, value: CGFloat(4), range: NSRange(location: 11, length: 1))
        let after = try require(view.frames(of: named).first), other = try require(view.frames(of: marked).first)
        expect(abs(before.minX - after.minX) < 0.01 && abs(before.width - after.width) < 0.01, "\(before) \(after)")
        expect(abs(other.width - before.width - 2) < 0.01, "\(before) \(other)")
    },

    test("a name among the words is never marked as misspelled nor corrected, and what was marked of it as it was typed is taken off; the words round it are checked") {
        // Asks the Mac's own spelling checker, which answers later.
        @MainActor func flagged(_ marks: [TextHighlight]) -> [NSRange] {
            let (window, view) = textInWindow("say {{chnge}} and helo now") { SpellingMarks(frame: $0) }
            defer { window.close() }
            view.isContinuousSpellCheckingEnabled = true
            view.highlights = marks
            view.checkTextInDocument(nil)
            spinRunLoop(until: { view.marks.contains { $0.range == NSRange(location: 18, length: 4) } }, timeout: 20)
            return view.marks.filter { $0.value != 0 }.map(\.range)
        }
        let name = NSRange(location: 4, length: 9), words = [NSRange(location: 6, length: 5), NSRange(location: 18, length: 4)]
        expectEqual(flagged([TextHighlight(range: name, fill: sand)]), words)
        expectEqual(flagged([TextHighlight(range: name, fill: sand, isName: true)]), [words[1]])
        // Marked while its braces were open, and closed: it's a name from then on.
        let (window, view) = textInWindow("say {{chnge}") { SpellingMarks(frame: $0) }
        defer { window.close() }
        view.highlighting = { ($0 as NSString).range(of: "{{chnge}}").length > 0 ? [TextHighlight(range: ($0 as NSString).range(of: "{{chnge}}"), fill: sand, isName: true)] : [] }
        view.refreshHighlights()
        view.setSelectedRange(NSRange(location: 12, length: 0))
        view.insertText("}", replacementRange: NSRange(location: 12, length: 0))
        expect(view.marks.last.map { $0.value == 0 && $0.range == NSRange(location: 4, length: 9) } == true, "\(view.marks)")
    },
    test("a highlight is a rect around its text, a little wider at both ends than the text, centered in its line") {
        let (_, view) = highlightedText()
        let apple = try require(view.frames(of: mark(0, 5)).first)
        let banana = try require(view.frames(of: mark(6, 6)).first)
        let whole = try require(view.frames(of: mark(0, 19)).first)
        expectEqual(view.frames(of: mark(0, 5)).count, 1)
        expect(apple.width > 0 && apple.width < banana.maxX, "apple is the first of the line")
        expect(banana.minX > apple.minX && banana.maxX < whole.maxX, "banana is after it and before the end")
        expectEqual(whole.minX, apple.minX, "the same start")
        expectEqual(apple.height, banana.height)
        expect(apple.minX < view.textContainerOrigin.x + (view.textContainer?.lineFragmentPadding ?? 0), "reaching past the text's start")
        let line = try require(view.caretFrame)
        expect(apple.height <= line.height, "no taller than the line")
        expect(abs(apple.midY - line.midY) < 2, "centered in it: \(apple) in \(line)")
    },

    test("a range that wraps is a rect a line") {
        let (_, view) = highlightedText(String(repeating: "banana ", count: 40))
        let frames = view.frames(of: mark(0, 280))
        expect(frames.count >= 3, "\(frames.count) lines: \(frames)")
        for (above, below) in zip(frames, frames.dropFirst()) { expect(below.minY > above.minY, "one under the other: \(above), \(below)") }
        for frame in frames { expect(frame.minX >= 0 && frame.maxX <= view.bounds.width + 4, "within the view: \(frame)") }
    },

    test("nothing is drawn for a range that is empty or isn't in the text") {
        let (_, view) = highlightedText()
        expectEqual(view.frames(of: mark(0, 0)), [])
        expectEqual(view.frames(of: mark(15, 10)), [], "past the end")
        expectEqual(view.frames(of: mark(40, 2)), [], "beyond it")
        expectEqual(view.frames(of: mark(-1, 3)), [])
        expectEqual(view.frames(of: mark(NSNotFound, 3)), [])
        expectEqual(view.frames(of: mark(19, 1)), [], "at the end")
    },

    test("the view is drawn again when its highlights change, and not when they don't; read-only, it lets go of them") {
        let (_, view) = textInWindow("apple banana cherry") { RedrawCountingText(frame: $0) }
        let first = view.redraws
        view.highlights = [mark(0, 5)]
        expect(view.redraws > first, "a change draws again")
        let drawn = view.redraws
        view.highlights = [mark(0, 5)]
        expectEqual(view.redraws, drawn, "the same highlights draw nothing again")
        view.highlights = [mark(0, 5), mark(6, 6)]
        expect(view.redraws > drawn, "another change does")
        let changed = view.redraws
        view.isEditable = false
        expectEqual(view.highlights, [])
        expect(view.redraws > changed, "and letting go of them")
        view.isEditable = true
        expectEqual(view.highlights, [], "and they don't come back")
    },

    test("it draws the fill where the frame is, in the view's coordinates, and not beside it") {
        let (_, view) = highlightedText()
        let highlight = mark(6, 6)
        let frame = try require(view.frames(of: highlight).first)
        view.highlights = [highlight]
        let rep = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: rep) }
        let scale = CGFloat(rep.pixelsWide) / view.bounds.width
        @MainActor func color(_ x: CGFloat, _ y: CGFloat) -> NSColor? {
            rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.deviceRGB)
        }
        // Where the text can't be: the highlight's padding before its first letter (2 points, so a point
        // and a half in is past the rect's anti-aliased edge and short of the glyph), and below the line.
        // The fill is sand, (1, 0.9, 0.4): pale in red and green, well under the background in blue.
        let padding = try require(color(frame.minX + 1.5, frame.midY))
        expect(padding.redComponent > 0.95 && padding.greenComponent > 0.85 && padding.blueComponent < 0.7, "the fill: \(padding)")
        let beside = try require(color(frame.minX + 4, frame.maxY + 60))
        expect(beside.redComponent > 0.95 && beside.greenComponent > 0.95 && beside.blueComponent > 0.95, "the view's background: \(beside)")
        // The rounded corner leaves its corner pixel to the background.
        let corner = try require(color(frame.minX + 0.2, frame.minY + 0.2))
        expect(corner.blueComponent > 0.9, "a rounded corner: \(corner)")
    },

    test("a highlight with a symbol makes room for it before its text, with a kern, and takes it back when it goes; the text stays as it is") {
        let (_, view) = highlightedText()
        let plain = try require(view.frames(of: mark(6, 6)).first)
        let applePlain = try require(view.frames(of: mark(0, 5)).first)
        view.highlights = [TextHighlight(range: NSRange(location: 6, length: 6), fill: sand, symbol: "magnifyingglass")]
        expectEqual(view.string, "apple banana cherry")
        let moved = try require(view.frames(of: mark(6, 6)).first)
        // The room is a kern on the space before it, whose gap TextKit 2 splits between the two: the word's segment
        // starts halfway in, the word itself a whole room on.
        let kern = try require(view.textStorage?.attribute(.kern, at: 5, effectiveRange: nil) as? CGFloat)
        expect(kern >= 10, "an em's room, nearly: \(kern)")
        expect(abs(moved.minX - (plain.minX + kern / 2)) < 0.5, "the word moved over for the symbol: \(plain) then \(moved)")
        view.highlights = []
        expectEqual(view.textStorage?.attribute(.kern, at: 5, effectiveRange: nil) as? CGFloat, nil, "taken back")
        expectEqual(try require(view.frames(of: mark(6, 6)).first).minX, plain.minX)
        view.highlights = [TextHighlight(range: NSRange(location: 0, length: 5), fill: sand, symbol: "magnifyingglass")]
        let indented = try require(view.frames(of: mark(0, 5)).first)
        expect(indented.minX > applePlain.minX + 8, "at the text's start, an indent: \(applePlain) then \(indented)")
        expect(((view.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.firstLineHeadIndent ?? 0) > 0)
    },

    test("highlights derived from the text follow it as it's typed, kept while it's read-only, and their room follows them") {
        let (window, view) = highlightedText("apple banana cherry")
        view.highlighting = { text in
            guard let range = text.range(of: "banana") else { return [] }
            return [TextHighlight(range: NSRange(range, in: text), fill: sand, symbol: "magnifyingglass")]
        }
        expectEqual(view.highlights.map(\.range), [NSRange(location: 6, length: 6)])
        view.setSelectedRange(NSRange(location: 0, length: 0))
        window.type("ripe ")
        expectEqual(view.string, "ripe apple banana cherry")
        expectEqual(view.highlights.map(\.range), [NSRange(location: 11, length: 6)], "moved with the typing")
        expectEqual(view.textStorage?.attribute(.kern, at: 5, effectiveRange: nil) as? CGFloat, nil, "the old room let go")
        expectEqual((view.textStorage?.attribute(.kern, at: 10, effectiveRange: nil) as? CGFloat).map { $0 > 0 }, true, "the new one made")
        view.isEditable = false
        expectEqual(view.highlights.map(\.range), [NSRange(location: 11, length: 6)], "what the text means, read-only too")
    },

    test("the keyboard arriving tells which way it came: Tab from the stop before, Shift-Tab from the one after") {
        let window = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let container = NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let before = EditingTextView(frame: CGRect(x: 0, y: 150, width: 300, height: 40)), after = EditingTextView(frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        let view = EditingTextView(frame: CGRect(x: 0, y: 60, width: 300, height: 80))
        for text in [before, view, after] {
            text.tabBehavior = .movesKeyView
            container.addSubview(text)
        }
        before.nextKeyView = view
        view.nextKeyView = after
        after.nextKeyView = before
        window.contentView = container
        var heard: [NSWindow.SelectionDirection] = []
        view.onEnter = { heard.append($0) }
        window.makeFirstResponder(after)
        _ = window.press(.backTab)
        expect(window.firstResponder === view)
        expectEqual(heard, [.selectingPrevious])
        window.makeFirstResponder(before)
        _ = window.press(.tab)
        expectEqual(heard, [.selectingPrevious, .selectingNext])
    },
])

/// A highlight's line, drawn in an appearance: the color at the fill's left edge, a point in (the line), and a third of the
/// way along its top (the line, or the gap of a dash).
@MainActor private func strokeSamples(_ highlight: TextHighlight, dark: Bool) throws -> (edge: NSColor, inside: NSColor, along: [NSColor]) {
    let (window, view) = highlightedText()
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    view.highlights = [highlight]
    let frame = try require(view.frames(of: highlight).first)
    let rep = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: rep) }
    let scale = CGFloat(rep.pixelsWide) / view.bounds.width
    func color(_ x: CGFloat, _ y: CGFloat) -> NSColor? { rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.deviceRGB) }
    let along = stride(from: frame.minX + 6, to: frame.maxX - 6, by: 0.5).compactMap { color($0, frame.minY + 0.5) }
    return (try require(color(frame.minX + 0.5, frame.midY)), try require(color(frame.minX + 1.6, frame.midY)), along)
}

@MainActor let highlightStrokeTests = Suite("Highlights' lines", [
    test("a stroked highlight draws its line round the fill, in both appearances; a dashed one breaks it, solid one doesn't") {
        let line = NSColor(red: 0.6, green: 0.1, blue: 0.8, alpha: 1)
        for dark in [false, true] {
            let solid = try strokeSamples(TextHighlight(range: NSRange(location: 6, length: 6), fill: .clear, stroke: line), dark: dark)
            expect(solid.edge.blueComponent > 0.5 && solid.edge.greenComponent < 0.5, "the line at the edge (dark \(dark)): \(solid.edge)")
            expect(solid.along.allSatisfy { $0.greenComponent < 0.5 }, "unbroken along its top (dark \(dark))")
            let dashed = try strokeSamples(TextHighlight(range: NSRange(location: 6, length: 6), fill: .clear, stroke: line, isDashed: true), dark: dark)
            expect(dashed.along.contains { $0.greenComponent < 0.5 }, "dashes (dark \(dark))")
            expect(dashed.along.contains { abs($0.greenComponent - $0.blueComponent) < 0.1 }, "and gaps, the background (dark \(dark))")
            let plain = try strokeSamples(TextHighlight(range: NSRange(location: 6, length: 6), fill: .clear), dark: dark)
            expect(abs(plain.edge.greenComponent - plain.edge.blueComponent) < 0.1, "no line without one (dark \(dark)): \(plain.edge)")
        }
    },
])
