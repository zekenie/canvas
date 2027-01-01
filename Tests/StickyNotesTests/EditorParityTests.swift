import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Mentions
import StickyNotes
import TestKit
import TextEditing
import Types
import Titles

// The note's editing view (a TextKit 2 text view) against the canvas's render (string drawing): the
// same text must fall on the same lines, so nothing moves when editing starts or ends.

/// Wraps, breaks, and leaves a line blank. No i or j, so each line is one run of inked rows.
let multiLineText = "Buy bread, butter and coffee for the party, then ask Sam about the cake tomorrow\nat noon.\n\nAnd tell the others."

/// The most a pixel may differ, in any channel (0...255), between the two: anti-aliasing. A line a
/// point off differs by more than 200.
let antiAliasing = 16

/// Draws `text` in `frame` into `rep` (a `renderBitmap` of `size` at `scale`), as the note's render
/// drew it before its lines had a fixed height: the font and the color alone.
@MainActor func drawAsBefore(_ text: String, in frame: CGRect, into rep: NSBitmapImageRep, size: CGSize, scale: CGFloat) {
    let cg = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    cg.translateBy(x: 0, y: size.height * scale)
    cg.scaleBy(x: scale, y: -scale)
    NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor(white: 0.12, alpha: 1)])
            .draw(with: frame.insetBy(dx: 16, dy: 16), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        NSGraphicsContext.restoreGraphicsState()
    }
}


/// The most a pixel may differ where pills are, in any channel (0...255): a quarter. A pill's edges
/// are anti-aliased by string drawing on the canvas and by TextKit 2 in the editor, each its own way;
/// a pill or a line a point off differs by far more.
let pillAntiAliasing = 64

/// Where each pill in a text view's text is, in the view's coordinates: TextKit 2's frame for each
/// attachment, in text order, one in pieces a rect a line, as the canvas's are (`MentionPillFrame.lines`).
@MainActor func attachmentFrames(in view: NSTextView) -> [CGRect] {
    guard let layout = view.textLayoutManager, let content = layout.textContentManager, let storage = view.textStorage else { return [] }
    layout.ensureLayout(for: layout.documentRange)
    var frames: [CGRect] = []
    storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
        guard value is MentionAttachment || value is MentionContinuation,
              let location = content.location(content.documentRange.location, offsetBy: range.location),
              let fragment = layout.textLayoutFragment(for: location) else { return }
        let inFragment = fragment.frameForTextAttachment(at: location)
        guard !inFragment.isEmpty else { return }
        let frame = inFragment.offsetBy(dx: fragment.layoutFragmentFrame.minX + view.textContainerOrigin.x,
                                        dy: fragment.layoutFragmentFrame.minY + view.textContainerOrigin.y)
        // A piece beside the one before it, on its line, is more of the same rect.
        if value is MentionContinuation, let last = frames.last, abs(last.minY - frame.minY) < 1 {
            frames[frames.count - 1] = last.union(frame)
        } else {
            frames.append(frame)
        }
    }
    return frames
}

/// Whether two rects are the same to within `tolerance` points on every edge.
func isClose(_ a: CGRect, _ b: CGRect, within tolerance: CGFloat) -> Bool {
    abs(a.minX - b.minX) <= tolerance && abs(a.maxX - b.maxX) <= tolerance
        && abs(a.minY - b.minY) <= tolerance && abs(a.maxY - b.maxY) <= tolerance
}

/// Notes that hold more than words, so they are cards with one size of letters: each made one of a type with no fields,
/// which gives it no rows. The type goes in with them, far from what the tests draw.
@MainActor func cards(_ notes: [ShapeRecord<StickyNote>]) -> [ShapeRecord<StickyNote>] {
    var type = ShapeRecord(StickyNote(frame: CGRect(x: 40_000, y: 40_000, width: 260, height: 200)))
    type[TypeSchemaProperty.self] = SchemaText(#"{"type": "object"}"#)
    type[TitleProperty.self] = "Card"
    return [type] + notes.map { note in
        var card = note
        card[IsAProperty.self] = [TypeLink(type.id)]
        return card
    }
}

@MainActor let noteEditorTests = Suite("Note editor", [
    test("the render draws a card's text as it did before its lines had a fixed height, to the pixel, at 1× and 2×") {
        let editor = CanvasEditor(registry: try Registry(plugins: notePlugins), scheduler: ManualScheduler())
        let note = ShapeRecord(StickyNote(frame: CGRect(x: 20, y: 15, width: 200, height: 200), text: MentionText(plain: multiLineText)))
        editor.transact { for note in cards([note]) { $0.insert(note) } }
        let size = CGSize(width: 240, height: 240)
        for scale in [CGFloat(1), 2] {
            let drawn = renderBitmap(editor, size: size, scale: scale)
            expect(editor.beginEditing(note.id))
            let before = renderBitmap(editor, size: size, scale: scale)      // the note, but not its text
            editor.endEditing()
            drawAsBefore(multiLineText, in: note.frame, into: before, size: size, scale: scale)
            expectEqual(largestDifference(drawn, before, in: note.frame, scale: scale), 0, "at \(scale)×")
        }
    },
    test("a card's lines fall on the render's, pixel for pixel but anti-aliasing, at 1× and 2×, zoomed in and out: a note doesn't move when editing starts") {
        for (scale, zoom) in [(1, 1), (2, 1), (1, 2), (2, 0.6)] as [(CGFloat, CGFloat)] {
            let editor = CanvasEditor(registry: try Registry(plugins: notePlugins), scheduler: ManualScheduler())
            editor.camera.setZoom(zoom, around: .zero)
            let note = ShapeRecord(StickyNote(frame: CGRect(x: 20, y: 15, width: 200, height: 200), text: MentionText(plain: multiLineText)))
            editor.transact { for note in cards([note]) { $0.insert(note) } }
            let size = CGSize(width: 240 * zoom, height: 240 * zoom), inView = editor.camera.toView(note.frame)
            let drawn = renderBitmap(editor, size: size, scale: scale)
            expect(editor.beginEditing(note.id))
            let fill = renderBitmap(editor, size: size, scale: scale)       // the canvas leaves the text to the editing view
            let edited = renderBitmap(editor, size: size, scale: scale, editing: try require(editor.makeEditingView()))
            let tops = lineTops(drawn, over: fill, in: inView, scale: scale)
            expectEqual(tops.count, 6, "at \(scale)×, zoom \(zoom): the render's lines")
            expectEqual(lineTops(edited, over: fill, in: inView, scale: scale), tops, "at \(scale)×, zoom \(zoom): the editor's lines")
            let difference = largestDifference(drawn, edited, in: inView, scale: scale)
            expect(difference <= antiAliasing, "at \(scale)×, zoom \(zoom): a pixel differs by \(difference)")
        }
    },
    test("in each size of a plain note's letters, its lines and its pills fall on the render's, at 1× and 2×, zoomed in and out") {
        // Words for a 220-point square, more at a time: the first few that come out in each size.
        let words = "Ask Sam about lunch and the cake for Tuesday, then call them back about the plates, the cups, the lamp and the hall, as we said we would last week when we met at the park to talk about the party for Ann and her team, who all want to come".split(separator: " ")
        var seen: [CGFloat] = []
        for count in 3...words.count {
            let text = words.prefix(count).joined(separator: " "), frame = CGRect(x: 20, y: 15, width: 220, height: 220)
            let trial = CanvasEditor(registry: try Registry(plugins: notePlugins), scheduler: ManualScheduler())
            let tried = ShapeRecord(StickyNote(frame: frame, text: MentionText(plain: text)))
            trial.transact { $0.insert(tried) }
            // What a square of these holds; past it the note grows, in the smallest letters.
            guard trial.document[tried.id]?.typed(as: StickyNote.self)?.props.frame.height == 220, trial.beginEditing(tried.id),
                  let size = (trial.makeEditingView()?.firstResponder as? NSTextView)?.font?.pointSize, !seen.contains(size) else { continue }
            seen.append(size)
            for (scale, zoom) in [(1, 1), (2, 1), (1, 2)] as [(CGFloat, CGFloat)] {
                let editor = CanvasEditor(registry: try Registry(plugins: notePlugins), scheduler: ManualScheduler())
                editor.camera.setZoom(zoom, around: .zero)
                let note = ShapeRecord(StickyNote(frame: frame, text: MentionText(plain: text)))
                editor.transact { $0.insert(note) }
                let canvas = CGSize(width: 260 * zoom, height: 260 * zoom), inView = editor.camera.toView(note.frame)
                let drawn = renderBitmap(editor, size: canvas, scale: scale)
                expect(editor.beginEditing(note.id))
                let fill = renderBitmap(editor, size: canvas, scale: scale)
                let editing = try require(editor.makeEditingView())
                let edited = renderBitmap(editor, size: canvas, scale: scale, editing: editing)
                let letters = try require((editing.firstResponder as? NSTextView)?.font).pointSize
                expectEqual(letters, size, "one size for these words, however they are looked at")
                let tops = lineTops(drawn, over: fill, in: inView, scale: scale)
                expectEqual(lineTops(edited, over: fill, in: inView, scale: scale), tops, "\(letters) points at \(scale)×, zoom \(zoom): the editor's lines")
                let difference = largestDifference(drawn, edited, in: inView, scale: scale)
                expect(difference <= antiAliasing, "\(letters) points at \(scale)×, zoom \(zoom): a pixel differs by \(difference)")
                editor.endEditing()
            }
        }
        expectEqual(seen, [30, 26, 22, 19, 17, 16], "every size, stepping down as there is more to say")
    },
    test("a plain note's letters are as big as what it shows allows: a pill by its name and not its stored id, and a word with the mark after it") {
        let editor = CanvasEditor(registry: try Registry(plugins: notePlugins), scheduler: ManualScheduler())
        let people = ["Sam", "Ann", "Bob", "Kim"].enumerated().map { index, name in
            ShapeRecord(StickyNote(frame: CGRect(x: 1_000 + 300 * CGFloat(index), y: 1_000, width: 200, height: 200), text: MentionText(plain: name)))
        }
        let pills = people.flatMap { person -> [MentionRun] in [.mention(person.id, label: person.props.text.plainText()), .text(" ")] }
        editor.transact { for person in people { $0.insert(person) } }
        for (text, size) in [(MentionText(pills), 30), (MentionText(plain: "Congratulations"), 26), (MentionText(plain: "Congratulations!"), 22),
                             (MentionText(plain: "👨‍👩‍👧‍👦👨‍👩‍👧‍👦👨‍👩‍👧‍👦👨‍👩‍👧‍👦👨‍👩‍👧‍👦👨‍👩‍👧‍👦"), 30)] as [(MentionText, CGFloat)] {
            let note = ShapeRecord(StickyNote(frame: CGRect(x: 20, y: 20, width: 220, height: 220), text: text))
            editor.transact { $0.insert(note) }
            expect(editor.beginEditing(note.id))
            let view = try require(editor.makeEditingView()?.firstResponder as? MentionTextView<AnyMentionable>)
            expectEqual(view.style?.font.pointSize, size, text.plainText())
            editor.endEditing()
        }
    },
    test("where a plain note's first value would go is under its words as they're drawn: by a renamed mention's name now, and measured once") {
        let editor = CanvasEditor(registry: try Registry(plugins: notePlugins), scheduler: ManualScheduler())
        var sam = ShapeRecord(StickyNote(frame: CGRect(x: 1_000, y: 1_000, width: 200, height: 200)))
        sam[TitleProperty.self] = "Sam"
        let note = ShapeRecord(StickyNote(frame: CGRect(x: 20, y: 20, width: 220, height: 220), text: MentionText([.text("Ask "), .mention(sam.id, label: "Sam")])))
        editor.transact { $0.insert(sam); $0.insert(note) }
        @MainActor func top() throws -> CGFloat {
            let record = try require(editor.document[note.id])
            let rows = try require(editor.registry.typeRows(of: StickyNote.kind))
            guard let bare = rows.bare(record, editor.shapeContext, false) else { return -1 }
            return bare.block.minY
        }
        let before = try top()
        expectEqual(before, 20 + 16 + 37 + 12, "one line at 30 points")
        let measured = NoteWordsCounts.measured
        expectEqual(try top(), before)
        expectEqual(NoteWordsCounts.measured, measured, "kept")
        editor.transact { $0.update(sam.id) { $0[TitleProperty.self] = "Samantha from the plates" } }
        let after = try top()
        expect(after > before + 20, "on two lines now: \(after)")
    },
    test("with pills, a card's and a plain note's lines and pills fall on the render's, at 1× and 2×, zoomed in and out: nothing moves when editing starts") {
        for (scale, zoom, isCard) in [(1, 1, true), (2, 1, true), (1, 2, true), (2, 2, true), (1, 0.6, true), (2, 0.6, true),
                                      (1, 1, false), (2, 1, false), (1, 2, false), (2, 2, false), (2, 0.6, false), (2, 1.1, false),
                                      (1, 1.33, false)] as [(CGFloat, CGFloat, Bool)] {
            let editor = CanvasEditor(registry: try Registry(plugins: notePlugins), scheduler: ManualScheduler())
            editor.camera.setZoom(zoom, around: .zero)
            var groceries = ShapeRecord(StickyNote(frame: CGRect(x: 600, y: 15, width: 200, height: 200), text: "Milk"))
            groceries[TitleProperty.self] = "Groceries"
            var sam = ShapeRecord(StickyNote(frame: CGRect(x: 600, y: 300, width: 200, height: 200), text: "Sam"))
            sam[TitleProperty.self] = "Sam about the cake and candles"
            // A pill among words, one too long for a line, and a missing one, on lines of text.
            let text = MentionText([.text("Buy "), .mention(groceries.id, label: "Groceries"), .text(" for the party, then ask "),
                                    .mention(sam.id, label: "Sam"), .text(" tomorrow\nat noon. "), .mention(ShapeID(), label: "Gone"),
                                    .text("\n\nAnd tell the others.")])
            let note = ShapeRecord(StickyNote(frame: CGRect(x: 20, y: 15, width: 200, height: 200), text: text))
            editor.transact { $0.insert(groceries); $0.insert(sam); for note in isCard ? cards([note]) : [note] { $0.insert(note) } }
            let size = CGSize(width: 240 * zoom, height: 240 * zoom), inView = editor.camera.toView(note.frame)
            let drawn = renderBitmap(editor, size: size, scale: scale)
            let pills = editor.mentionPills(of: note.id)
            expectEqual(pills.map(\.isLive), [true, true, false], "at \(scale)×, zoom \(zoom): the canvas's pills")
            expect(editor.beginEditing(note.id))
            let fill = renderBitmap(editor, size: size, scale: scale)
            let editing = try require(editor.makeEditingView())
            let edited = renderBitmap(editor, size: size, scale: scale, editing: editing)
            // Laid out alike: each pill where the canvas has it.
            let textView = try require(editing.firstResponder as? NSTextView)
            let inEditor = attachmentFrames(in: textView).map { $0.offsetBy(dx: note.frame.minX, dy: note.frame.minY) }
            expectEqual(inEditor.count, pills.flatMap(\.lines).count, "at \(scale)×, zoom \(zoom): the editor's pills")
            expect(pills[1].lines.count == 2, "Sam's is too long for a line: \(pills[1].lines)")
            for (canvasPill, editorPill) in zip(pills.flatMap(\.lines), inEditor) {
                expect(isClose(canvasPill, editorPill, within: 0.01), "at \(scale)×, zoom \(zoom): a pill at \(canvasPill) on the canvas is at \(editorPill) in the editor")
            }
            // Drawn alike: the text to anti-aliasing, everywhere but on the pills.
            let onPills = pills.flatMap(\.lines).map { editor.camera.toView($0).insetBy(dx: -1, dy: -1) }
            let offPills = largestDifference(drawn, edited, in: inView, excluding: onPills, scale: scale)
            // Bigger letters at a zoom between pixels: string drawing and TextKit 2 may each put a line on another pixel, with
            // no mention in it too.
            if isCard || (scale * zoom).rounded() == scale * zoom {
                expect(offPills <= antiAliasing, "at \(scale)×, zoom \(zoom): a pixel of text differs by \(offPills)")
            }
            // At a whole number of pixels to a point, the pills too, and every line starts on the render's.
            // Between (60%), string drawing draws a pill's image where its layout puts it, part way
            // into a pixel, and TextKit 2 on the nearest pixel, so a pill's edge may be a pixel apart.
            guard (scale * zoom).rounded() == scale * zoom else { continue }
            let tops = lineTops(drawn, over: fill, in: inView, scale: scale)
            expect(tops.count >= 6, "at \(scale)×, zoom \(zoom): the render's lines, \(tops)")
            expectEqual(lineTops(edited, over: fill, in: inView, scale: scale), tops, "at \(scale)×, zoom \(zoom): the editor's lines")
            let difference = largestDifference(drawn, edited, in: inView, scale: scale)
            expect(difference <= pillAntiAliasing, "at \(scale)×, zoom \(zoom): a pixel differs by \(difference)")
            editor.endEditing()
        }
    },
    test("an empty note's caret is as tall as its first letter's, in the middle of a note a line tall, and big in a square") {
        for (height, tall) in [(52, 19), (220, 36)] as [(CGFloat, CGFloat)] {
            let editor = CanvasEditor(registry: try Registry(plugins: notePlugins), scheduler: ManualScheduler())
            let note = ShapeRecord(StickyNote(frame: CGRect(x: 20, y: 20, width: 260, height: height), givenHeight: height))
            editor.transact { $0.insert(note) }
            let (window, _) = windowedCanvas(editor)
            expect(editor.beginEditing(note.id))
            let view = try require(window.firstResponder as? MentionTextView<AnyMentionable>)
            let empty = try require(view.caretFrame)
            expect(abs(empty.height - tall) <= 1, "\(height) tall: the caret is \(empty.height)")
            if height == 52 { expect(abs(empty.midY - height / 2) <= 2, "its middle is at \(empty.midY)") }
            view.insertText("f", replacementRange: view.selectedRange())
            let typed = try require(view.caretFrame)
            expectEqual([typed.minY, typed.height], [empty.minY, empty.height], "\(height) tall: the first letter moves nothing")
            editor.endEditing()
        }
    },
    test("a plain note's letters step down as it's written and back up on undo, and are a card's once it's given a type, while it's edited") {
        let editor = CanvasEditor(registry: try Registry(plugins: notePlugins), scheduler: ManualScheduler())
        let few = "Ask Sam", more = " about lunch and the cake for Tuesday, then call them back about the plates and the cups"
        let note = ShapeRecord(StickyNote(frame: CGRect(x: 20, y: 20, width: 220, height: 220), text: MentionText(plain: few)))
        editor.transact { for shape in cards([]) + [note] { $0.insert(shape) } }
        let type = try require(editor.document.shapes.first { $0[TypeSchemaProperty.self] != nil }).id
        let (window, _) = windowedCanvas(editor)
        expect(editor.beginEditing(note.id))
        let view = try require(window.firstResponder as? NSTextView)
        // The size of every character, and where the text starts.
        @MainActor func letters() -> [CGFloat] {
            var sizes: [CGFloat] = []
            view.textStorage?.enumerateAttribute(.font, in: NSRange(location: 0, length: view.textStorage?.length ?? 0)) { font, _, _ in
                sizes.append((font as? NSFont)?.pointSize ?? 0)
            }
            return sizes
        }
        expectEqual(letters(), [30])
        view.setSelectedRange(NSRange(location: (few as NSString).length, length: 0))
        view.insertText(more, replacementRange: view.selectedRange())
        expectEqual(letters(), [19], "all of it, what was there before too")
        expectEqual(view.selectedRange().location, ((few + more) as NSString).length, "the caret stays at the end")
        try require(view.undoManager).undo()
        expectEqual(view.string, few)
        expectEqual(letters(), [30], "undone, big again")
        try require(view.undoManager).redo()
        expectEqual(letters(), [19])
        editor.transact { $0.update(note.id) { $0[IsAProperty.self] = [TypeLink(type)] } }
        spinRunLoop(until: { letters() == [16] })
        expectEqual(letters(), [16], "a card's, with nothing typed since")
        expectEqual(view.textContainerInset, NSSize(width: 16, height: 15))
        editor.endEditing()
    },
    test("text typed into a new note, even once all it had was deleted, is on the lines the render will draw it on") {
        let editor = CanvasEditor(registry: try Registry(plugins: notePlugins), scheduler: ManualScheduler())
        let note = ShapeRecord(StickyNote(frame: CGRect(x: 20, y: 15, width: 200, height: 200)))
        editor.transact { $0.insert(note) }
        expect(editor.beginEditing(note.id))
        let editing = try require(editor.makeEditingView())
        let textView = try require(editing.firstResponder as? NSTextView)
        textView.insertText("Scratch that", replacementRange: textView.selectedRange())
        textView.selectAll(nil)
        textView.deleteBackward(nil)
        textView.insertText(multiLineText, replacementRange: textView.selectedRange())
        expectEqual(editor.document[note.id]?.typed(as: StickyNote.self)?.props.text.stored, multiLineText)

        let size = CGSize(width: 240, height: 240), scales: [CGFloat] = [1, 2]
        let fill = scales.map { renderBitmap(editor, size: size, scale: $0) }
        let edited = scales.map { renderBitmap(editor, size: size, scale: $0, editing: editing) }
        editor.endEditing()
        let drawn = scales.map { renderBitmap(editor, size: size, scale: $0) }
        for (i, scale) in scales.enumerated() {
            let tops = lineTops(drawn[i], over: fill[i], in: note.frame, scale: scale)
            expect(tops.count >= 6, "at \(scale)×: the render's lines, \(tops)")
            expectEqual(lineTops(edited[i], over: fill[i], in: note.frame, scale: scale), tops, "at \(scale)×: the editor's lines")
            let difference = largestDifference(drawn[i], edited[i], in: note.frame, scale: scale)
            expect(difference <= antiAliasing, "at \(scale)×: a pixel differs by \(difference)")
        }
    },
])
