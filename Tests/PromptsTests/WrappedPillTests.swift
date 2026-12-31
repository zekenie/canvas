import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles

// A pill too long for its line is in pieces, a character each (Mentions'): wherever the kit draws one, or counts the characters of words
// that hold one, it is still one link or one name.

private let long = "Quarterly planning for the whole design team and everyone it touches"
private let label = "the very long list of everything we have agreed about how these are written"
private let link = "[\(label)](list.md)"

/// A prompt that names a note with a long name, then `words`; and where each of some of those words is drawn.
@MainActor private func asking(_ words: String) throws -> (h: EditorHarness, note: ShapeID, prompt: ShapeID) {
    let h = try promptHarness(), note = h.memo("dry", long, at: CGPoint(x: 600, y: 300))
    let prompt = h.prompt(MentionText([.mention(note, label: long), .text(words)]), at: .zero)
    let pill = try require(h.editor.mentionPills(of: prompt).first)
    expect(pill.lines.count > 1, "the name wraps: \(pill.lines)")
    return (h, note, prompt)
}

/// Where some of the words after the pill are drawn, in world units: the pill counts as one letter.
@MainActor private func box(_ h: EditorHarness, _ prompt: ShapeID, _ words: String, after: String) throws -> CGRect {
    let placed = try require(h.editor.registry.mentionTextPlacements(of: try require(h.editor.document[prompt]), in: h.editor.shapeContext).last)
    let string = placed.style.measuredString(placed.text, width: placed.box.width, names: placed.names)
    let range = NSRange(location: 1 + (after as NSString).range(of: words).location, length: (words as NSString).length)
    let box = try require(placed.style.lineRects(of: [range], in: string, size: placed.box.size)[0].first, "\(words) in \(string.string)")
    return box.offsetBy(dx: placed.box.minX, dy: placed.box.minY)
}

@MainActor private func page(_ text: String) throws -> (h: EditorHarness, page: ShapeID) {
    let h = try promptHarness()
    let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
    let page = h.file("SKILL.md", text, in: skill, at: CGPoint(x: 24, y: 40))
    _ = h.file("list.md", "- one", in: skill, at: CGPoint(x: 480, y: 40))
    h.wait(1000)
    return (h, page)
}

@MainActor private func isPill(_ text: PageTextView, _ location: Int) -> Bool {
    text.textStorage?.attribute(.attachment, at: location, effectiveRange: nil) != nil
}

/// The characters of the view's text that are its link's.
@MainActor private func pillRange(_ text: PageTextView) -> NSRange {
    let all = (0..<(text.textStorage?.length ?? 0)).filter { isPill(text, $0) }
    return NSRange(location: all.first ?? 0, length: all.count)
}

@MainActor let wrappedPillTests = Suite("A name too long for its line", [
    test("one click on the words of a card never run puts the caret there, and one on the second line of a wrapped pill in them picks the pill") {
        let after = " and keep it."
        let h = try promptHarness(), note = h.memo("dry", long, at: CGPoint(x: 600, y: 300))
        let prompt = h.prompt(MentionText([.text("Follow "), .mention(note, label: long), .text(after)]), at: .zero)
        let pill = try require(h.editor.mentionPills(of: prompt).first)
        expectEqual(pill.lines.count, 2, "the name wraps")
        @MainActor func click(_ point: CGPoint) throws -> EditingTextView {
            h.editor.endEditing()
            h.editor.selection = nil
            h.wait(1000)
            h.click(at: h.editor.camera.toView(point))
            expectEqual(h.editor.editingShapeID, prompt, "at \(point)")
            return try require(h.editor.makeEditingView()?.firstResponder as? EditingTextView)
        }
        // Before the first word, on the pill's first line.
        var text = try click(CGPoint(x: 15, y: pill.lines[0].midY))
        expectEqual(text.selectedRange(), NSRange(location: 0, length: 0))
        // After the words that follow the pill on its second line.
        text = try click(CGPoint(x: try require(h.editor.shapeContext.frame(of: prompt)).maxX - 8, y: pill.lines[1].midY))
        let caret = text.selectedRange()
        let end = NSMaxRange(try require(text.textStorage?.mention(at: 7)).range)
        expect(caret.length == 0 && caret.location > end, "\(caret) in \(text.string.debugDescription)")
        // On the pill, on each of its lines: the pill, whole, as on a note.
        for line in pill.lines {
            text = try click(CGPoint(x: line.midX, y: line.midY))
            expectEqual(text.selectedRange(), try require(text.textStorage?.mention(at: 7)).range, "on \(line)")
        }
        h.editor.endEditing()
    },
    test("on a prompt, a blank after it is tinted where its words are") {
        let words = " then fill {{topic}} now"
        let (h, _, prompt) = try asking(words)
        h.editor.selectedShapeIDs = []
        let blank = try box(h, prompt, "{{topic}}", after: words)
        let card = try require(h.editor.shapeContext.frame(of: prompt))
        let picture = renderBitmap(h.editor, size: CGSize(width: 1000, height: 800), scale: 1)
        let tinted = picture.colorAt(x: Int(blank.midX), y: Int(blank.minY + 3)), paper = picture.colorAt(x: Int(card.maxX - 6), y: Int(blank.minY + 3))
        expect(tinted != paper, "tinted at \(blank): \(String(describing: tinted))")
    },
    test("on a prompt, a note let go on the words after it fills their blank and goes in between the words it was let go by") {
        let words = " then fill {{topic}} now"
        let (h, _, prompt) = try asking(words)
        let tone = h.memo("warm", "tone", at: CGPoint(x: 600, y: 600))
        @MainActor func carry(over some: String) throws {
            let box = try box(h, prompt, some, after: words)
            h.press(at: CGPoint(x: 610, y: 610))
            h.drag(to: CGPoint(x: box.midX, y: box.midY))
        }
        try carry(over: "{{topic}}")
        expectEqual(PromptInWords(prompt, in: h.editor)?.aim?.said, "Fill topic")
        h.release()
        h.editor.undo()
        try carry(over: "then")
        expectEqual(PromptInWords(prompt, in: h.editor)?.aim?.said, "Use tone here")
        h.release()
        let text = try require(h.editor.document[prompt]?.typed(as: PromptCard.self)).props.text.plainText()
        expect(["@\(long) {{tone}} then fill {{topic}} now", "@\(long) then {{tone}} fill {{topic}} now"].contains(text), text)
        _ = tone
    },
    test("on a page, a link's long name wraps with the words, one link to press, and the file is as it was") {
        let text = "See \(link) now"
        let (h, page) = try page(text)
        let parts = h.editor.shapeParts(of: page).filter { $0.title == label }
        expectEqual(parts.count, 1, "said once: \(h.editor.shapeParts(of: page).map(\.title))")
        expect((parts.first?.rect.height ?? 0) > 30, "on two lines: \(String(describing: parts.first?.rect))")
        let typed = try TypedPage(h, page), body = try typed.body
        let pill = pillRange(body)
        expect(pill.length > 1, body.string)
        expectEqual(body.source, text)
        body.setSelectedRange(NSRange(location: (body.string as NSString).length, length: 0))
        typed.type(" and then")
        expectEqual(typed.source, text + " and then")
        expectEqual(body.accessibilityString(for: NSRange(location: 0, length: (body.string as NSString).length)), "See \(label), Skill File now and then")
    },
    test("on a page, the keys take it whole: a step over it, one Backspace to select and one to delete, and Undo brings it back") {
        let text = "See \(link) now"
        let (h, page) = try page(text)
        let typed = try TypedPage(h, page), body = try typed.body
        let pill = pillRange(body), pasteboard = NSPasteboard(name: NSPasteboard.Name("wrapped-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        body.setSelectedRange(NSRange(location: pill.location, length: 0))
        body.moveRight(nil)
        expectEqual(body.selectedRange(), NSRange(location: NSMaxRange(pill), length: 0))
        body.moveLeft(nil)
        expectEqual(body.selectedRange(), NSRange(location: pill.location, length: 0))
        body.setSelectedRange(NSRange(location: NSMaxRange(pill), length: 0))
        body.moveLeftAndModifySelection(nil)
        expectEqual(body.selectedRange(), pill)
        _ = body.writeSelection(to: pasteboard, types: [.string])
        expectEqual(pasteboard.string(forType: .string), link)
        body.setSelectedRange(NSRange(location: NSMaxRange(pill), length: 0))
        body.deleteBackward(nil)
        expectEqual(body.selectedRange(), pill)
        body.deleteBackward(nil)
        expectEqual(typed.source, "See  now")
        typed.window.undoManager?.undo()
        expectEqual(typed.source, text)
        expectEqual(pillRange(body).length, pill.length)
        body.setSelectedRange(NSRange(location: NSMaxRange(pill), length: 0))
        body.deleteWordBackward(nil)
        expectEqual(typed.source, "See  now", "a word's delete takes it whole too")
    },
    test("on a page, a link typed by hand collapses to the pieces, and its source stays as typed") {
        let (h, page) = try page("start")
        let typed = try TypedPage(h, page), body = try typed.body
        body.setSelectedRange(NSRange(location: 5, length: 0))
        typed.type(" \(link) end")
        expectEqual(typed.source, "start \(link) end")
        expectEqual(body.source, "start \(link) end")
        expect(pillRange(body).length > 1, body.string)
    },
    test("on a prompt's page, words copied across it have its name, whole and once") {
        let desk = try Desk(), h = desk.h
        let note = h.memo("dry", long, at: CGPoint(x: 600, y: 300))
        let prompt = h.prompt(MentionText([.text("Say "), .mention(note, label: long), .text(" again")]), at: .zero)
        desk.run(prompt)
        desk.answer(prompt, "Done.")
        let w = Window(desk.editor, size: CGSize(width: 700, height: 600))
        w.open(prompt)
        let words = try require(w.all(NSTextView.self).first { $0.string.hasPrefix("Say ") })
        expect((words.string as NSString).length > "Say X again".utf16.count, "the name wraps: \(words.string)")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("wrapped-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        words.setSelectedRange(NSRange(location: 0, length: (words.string as NSString).length))
        _ = words.writeSelection(to: pasteboard, types: [.string])
        expectEqual(pasteboard.string(forType: .string), "Say \(long) again")
        // From inside the name, the whole of it.
        words.setSelectedRange(NSRange(location: 0, length: 0))
        words.setSelectedRange(NSRange(location: 5, length: (words.string as NSString).length - 5))
        _ = words.writeSelection(to: pasteboard, types: [.string])
        expectEqual(pasteboard.string(forType: .string), "\(long) again")
    },
])
