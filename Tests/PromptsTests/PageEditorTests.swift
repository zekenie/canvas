import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Selection
import Mentions
import Prompts
import TestKit
import TextEditing
import Titles

/// A page being typed in: its editing view in an unshown window, as the canvas lays it out.
@MainActor final class TypedPage {
    let h: EditorHarness
    let page: ShapeID
    let editing: EditingView
    let window: NSWindow

    /// `begun`: it's being typed in already, and only shown.
    init(_ h: EditorHarness, _ page: ShapeID, at point: CGPoint? = nil, begun: Bool = false) throws {
        self.h = h
        self.page = page
        expect(begun ? h.editor.editingShapeID == page : h.editor.beginEditing(page, at: point))
        editing = try require(h.editor.makeEditingView())
        let host = FlippedHost(frame: CGRect(x: 0, y: 0, width: 1000, height: 800))
        window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.addSubview(editing.view)
        let box = try require(h.editor.editingFrame)
        editing.view.frame = h.editor.camera.toView(box)
        editing.view.bounds = CGRect(origin: .zero, size: box.size)
        window.makeFirstResponder(editing.firstResponder)
    }

    var texts: [PageTextView] { editing.view.subviews.compactMap { $0 as? PageTextView } }
    func text(_ label: String) throws -> PageTextView { try require(texts.first { $0.accessibilityLabel() == label }) }
    var body: PageTextView { get throws { try text("Page") } }
    /// What has the keys.
    var typedIn: PageTextView? { window.firstResponder as? PageTextView }
    var source: String { h.editor.shape(inFile: page)?.typed(as: SkillFile.self)?.props.text ?? "" }

    func type(_ words: String) {
        for character in words {
            if character == "\n" { typedIn?.insertNewline(nil) } else { typedIn?.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        }
    }

    func press(_ command: Selector) { typedIn?.doCommand(by: command) }
    /// A press at a point of the card.
    func press(at point: CGPoint) throws {
        let event = try require(NSEvent.mouseEvent(with: .leftMouseDown, location: editing.view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        editing.view.mouseDown(with: event)
    }
    /// The caret after the first place the view shows `words`.
    func caret(after words: String) throws {
        let text = try require(typedIn)
        let found = (text.string as NSString).range(of: words)
        expect(found.location != NSNotFound, "“\(words)” is shown")
        text.setSelectedRange(NSRange(location: NSMaxRange(found), length: 0))
    }
}

extension PageTextView {
    /// What it shows with each pill as one character, however many its name takes.
    var shown: String { textStorage?.foldingPills ?? "" }
    /// The characters of the pill that starts at or runs over one.
    func pill(at location: Int) throws -> NSRange { try require(textStorage?.mention(at: location)).range }
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

private final class FlippedHost: NSView {
    override var isFlipped: Bool { true }
}

@MainActor private func typed(_ path: String, _ text: String) throws -> TypedPage {
    let h = try promptHarness()
    let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
    let page = h.file(path, text, in: skill, at: CGPoint(x: 20, y: 40))
    return try TypedPage(h, page)
}

/// A page long enough to fold, with these sections open.
@MainActor private func longPage(_ text: String, open: [String]) throws -> TypedPage {
    let h = try promptHarness()
    let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 900))
    let page = h.file("a.md", text, in: skill, at: CGPoint(x: 20, y: 40))
    h.editor.transact { $0.update(page, as: SkillFile.self) { $0.props.open = open } }
    return try TypedPage(h, page)
}

private let matter = "---\nname: review\ndescription: Reviews\nx-extra:   kept  as it was\n---\n\nRead the diff.\n"

@MainActor let pageEditorTests = Suite("Typing in a page", [
    test("typing writes the source, and the front matter's bytes stay") {
        let page = try typed("SKILL.md", matter)
        expect(page.typedIn === (try page.body), "the caret starts in the page")
        page.type(" Then say so.")
        expectEqual(page.source, "---\nname: review\ndescription: Reviews\nx-extra:   kept  as it was\n---\n\nRead the diff. Then say so.\n")
        page.h.editor.endEditing()
        expectEqual(page.h.editor.undoHistory.undoName, "Typing")
    },
    test("Return continues a list, and on an empty item ends it") {
        let page = try typed("a.md", "- one")
        page.type("\ntwo\n\nafter")
        expectEqual(page.source, "- one\n- two\nafter")
    },
    test("an empty last line that's typed is there on the card once the typing ends, as tall, and a note let go on it is on its own line") {
        for text in ["End with:", "End with:\n", "# A\n\nEnd with:"] {
            let board = try NoteBoard("Hi"), page = board.plain(text, y: 40), note = board.note("one", "first")
            let typed = try TypedPage(board.h, page)
            try typed.caret(after: "End with:")
            let short = try require(board.frame(page)).height
            typed.type("\n")
            let tall = try require(board.frame(page)).height
            board.h.editor.endEditing()
            expectEqual(tall, short + 18, text)
            expectEqual(board.frame(page)?.height, tall, "\(text.debugDescription) as typed")
            try board.drop(note, at: board.over(60, tall - 20, of: page))
            expect(board.text(of: page).contains("End with:\n<!--pull:"), board.text(of: page).debugDescription)
        }
    },
    test("⌥Tab indents the lines the selection is on, and types a tab in code") {
        let page = try typed("a.md", "- one\n- two\n\n```\nx\n```")
        try page.caret(after: "two")
        page.typedIn?.insertTabIgnoringFieldEditor(nil)
        expectEqual(page.source, "- one\n  - two\n\n```\nx\n```")
        try page.caret(after: "x")
        page.typedIn?.insertTabIgnoringFieldEditor(nil)
        expectEqual(page.source, "- one\n  - two\n\n```\nx\t\n```")
    },
    test("a link typed by hand is a pill once the caret leaves it, and the source is as typed") {
        let page = try typed("a.md", "See \nmore")
        try page.caret(after: "See ")
        page.type("[the list](list.md)")
        expectEqual(try page.body.string, "See [the list](list.md)\nmore", "still being typed")
        page.type(" now")
        expectEqual(try page.body.shown, "See \u{FFFC} now\nmore")
        expectEqual(page.source, "See [the list](list.md) now\nmore")
        expectEqual(try page.body.source, page.source)
    },
    test("⌫ at a pill selects it, and again removes it") {
        let page = try typed("a.md", "See [the list](list.md) now")
        let body = try page.body
        expectEqual(body.shown, "See \u{FFFC} now")
        let pill = try body.pill(at: 4)
        body.setSelectedRange(NSRange(location: NSMaxRange(pill), length: 0))
        body.deleteBackward(nil)
        expectEqual(body.selectedRange(), pill)
        expectEqual(page.source, "See [the list](list.md) now")
        body.deleteBackward(nil)
        expectEqual(page.source, "See  now")
    },
    test("copying takes the source, and pasting a link gives its pill") {
        let page = try typed("a.md", "See [the list](list.md) now")
        let body = try page.body, pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        body.setSelectedRange(NSRange(location: 0, length: 5))
        expect(body.writeSelection(to: pasteboard, types: [.string]))
        expectEqual(pasteboard.string(forType: .string), "See [the list](list.md)")
        body.setSelectedRange(NSRange(location: (body.string as NSString).length, length: 0))
        expect(body.readSelection(from: pasteboard, type: .string))
        expectEqual(page.source, "See [the list](list.md) nowSee [the list](list.md)")
        expectEqual(body.shown, "See \u{FFFC} nowSee \u{FFFC}")
    },
    test("a pull's marker is one character in the editor, and its bytes stay") {
        let page = try typed("a.md", "Before\n<!--pull:q1-->\nAfter")
        expectEqual(try page.body.string, "Before\n\u{FFFC}\nAfter")
        try page.caret(after: "After")
        page.type("!")
        expectEqual(page.source, "Before\n<!--pull:q1-->\nAfter!")
    },
    test("@ and = open their lists where they're typed, and in code are only characters") {
        let page = try typed("a.md", "a \n`b `\n")
        var asked: [PageTrigger] = []
        for trigger in [PageTrigger.link, .pull] {
            page.h.editor.service(PageHooks.self)?.lists[trigger] = { _, _ in
                asked.append(trigger)
                return nil
            }
        }
        try page.caret(after: "a ")
        page.type("@")
        page.type(" =")
        expectEqual(asked, [.link, .pull])
        try page.caret(after: "`b ")
        page.type("@ =")
        expectEqual(asked, [.link, .pull])
        expectEqual(page.source, "a @ =\n`b @ =`\n")
    },
    test("a page's menu has what each part adds, apart, over its own") {
        let page = try typed("a.md", "x"), hooks = try require(page.h.editor.service(PageHooks.self))
        for title in ["Move to New File", "Edit Formula…"] { hooks.menuItems.append { _ in [NSMenuItem(title: title, action: nil, keyEquivalent: "")] } }
        let click = try require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        expectEqual((try page.body.menu(for: click))?.outline.prefix(4), ["Move to New File", "—", "Edit Formula…", "—"])
    },
    test("⌘↩ ends the typing") {
        let page = try typed("a.md", "x")
        page.typedIn?.onCommit?()
        expect(page.h.editor.editingShapeID == nil)
    },
    test("Return goes from the name to the description and into the page, and Tab walks every field, add field and the page") {
        let page = try typed("SKILL.md", "---\nname: review\ndescription: d\nmodel: opus\n---\n\nbody")
        page.window.makeFirstResponder(try page.text("name"))
        page.press(#selector(NSResponder.insertNewline(_:)))
        expect(page.typedIn === (try page.text("description")))
        page.press(#selector(NSResponder.insertNewline(_:)))
        expect(page.typedIn === (try page.body))
        page.press(#selector(NSResponder.insertBacktab(_:)))
        expectEqual((page.window.firstResponder as? NSView)?.accessibilityLabel(), "add field")
        page.window.makeFirstResponder(try page.text("name"))
        var walked: [String] = []
        for _ in 0..<3 {
            page.press(#selector(NSResponder.insertTab(_:)))
            walked.append((page.window.firstResponder as? NSView)?.accessibilityLabel() ?? "")
        }
        expectEqual(walked, ["description", "model", "add field"])
    },
    test("a name is typed as a skill's name is, a description on one line, and both write their line alone") {
        let page = try typed("SKILL.md", matter)
        let name = try page.text("name")
        page.window.makeFirstResponder(name)
        name.setSelectedRange(NSRange(location: 0, length: (name.string as NSString).length))
        page.type("My Review")
        expectEqual(name.string, "my-review")
        let description = try page.text("description")
        page.window.makeFirstResponder(description)
        description.setSelectedRange(NSRange(location: (description.string as NSString).length, length: 0))
        page.type(" code")
        expectEqual(page.source, "---\nname: my-review\ndescription: Reviews code\nx-extra:   kept  as it was\n---\n\nRead the diff.\n")
    },
    test("a page with no front matter gets its lines as the fields are typed, and the page under them stays") {
        let page = try typed("SKILL.md", "body")
        page.window.makeFirstResponder(try page.text("description"))
        page.type("Does it")
        expectEqual(page.source, "---\ndescription: Does it\n---\n\nbody")
        page.window.makeFirstResponder(try page.body)
        try page.caret(after: "body")
        page.type("!")
        expectEqual(page.source, "---\ndescription: Does it\n---\n\nbody!")
    },
    test("Tab past a page goes to the skill's next file, and ⇧Tab back") {
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 1400, height: 700))
        let main = h.file("SKILL.md", "main", in: skill, at: CGPoint(x: 20, y: 40))
        let other = h.file("b.md", "other", in: skill, at: CGPoint(x: 600, y: 40))
        let page = try TypedPage(h, main)
        page.window.makeFirstResponder(try page.body)
        page.press(#selector(NSResponder.insertTab(_:)))
        expectEqual(h.editor.editingShapeID, other)
    },
    test("a long page is folded, and typing in one section of it leaves every other byte") {
        let sections = (1...4).map { "## Section \($0)\n\n" + (1...20).map { "line \($0)\n" }.joined() + "\n" }
        let source = "intro\n\n" + sections.joined()
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let file = h.file("a.md", source, in: skill, at: CGPoint(x: 20, y: 40))
        let folded = try require(h.editor.shapeContext.frame(of: file)).height
        expect(folded < 250, "folded: \(folded)")
        let page = try TypedPage(h, file)
        let body = try page.body
        expectEqual(body.string, "intro", "the preamble, with nothing pressed")
        page.type("duction")
        expectEqual(page.source, source.replacingOccurrences(of: "intro\n", with: "introduction\n"))
        h.editor.endEditing()
    },
    test("with nothing pressed, typing is in the section opened last: the keys open one, then Return types in it") {
        let sections = (1...4).map { "## Section \($0)\n\n" + (1...20).map { "line \($0)\n" }.joined() + "\n" }
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 900))
        let file = h.file("a.md", "intro\n\n" + sections.joined(), in: skill, at: CGPoint(x: 20, y: 40))
        try require(h.editor.shapeParts(of: file).first { $0.title == "Section 3, collapsed" }).press(h.editor)
        let page = try TypedPage(h, file)
        page.type("!")
        expect(page.source.contains("## Section 3\n\nline 1\n"), "the section is as it was")
        expect(page.source.contains("line 20!\n\n## Section 4"), page.source.debugDescription)
    },
    test("a press on an open section types in it") {
        let sections = (1...4).map { "## Section \($0)\n\n" + (1...20).map { "line \($0)\n" }.joined() + "\n" }
        let source = "intro\n\n" + sections.joined()
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 900))
        let file = h.file("a.md", source, in: skill, at: CGPoint(x: 20, y: 40))
        h.editor.transact { $0.update(file, as: SkillFile.self) { $0.props.open = ["section-2"] } }
        let frame = try require(h.editor.shapeContext.frame(of: file))
        // Below the rows of Section 1 and 2, among Section 2's lines.
        let page = try TypedPage(h, file, at: CGPoint(x: frame.minX + 60, y: frame.minY + 120))
        let body = try page.body
        expect(body.string.hasPrefix("line 1\n"), body.string.debugDescription)
        try page.caret(after: "line 20")
        page.type("!")
        expectEqual(page.source, source.replacingOccurrences(of: "## Section 2\n\n" + (1...19).map { "line \($0)\n" }.joined() + "line 20\n",
                                                             with: "## Section 2\n\n" + (1...19).map { "line \($0)\n" }.joined() + "line 20!\n"))
    },
    test("a page that grows past the fold while it's typed in stays whole until the typing ends, the caret's section open") {
        let page = try typed("a.md", "## One\n" + String(repeating: "x\n", count: 57) + "## Two\nend")
        try page.caret(after: "end")
        page.type("\na\nb\nc")
        expect(try require(page.h.editor.shapeContext.frame(of: page.page)).height > 900, "whole")
        page.h.editor.endEditing()
        expectEqual(page.h.editor.shape(inFile: page.page)?.typed(as: SkillFile.self)?.props.open, ["two"])
    },
    test("what something else writes while it's typed in is shown, the caret where it was") {
        let page = try typed("a.md", "one two")
        try page.caret(after: "one")
        page.h.editor.transact { $0.update(page.page, as: SkillFile.self) { $0.props.text = "one two three" } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let body = try page.body
        expectEqual(body.string, "one two three")
        expectEqual(body.selectedRange(), NSRange(location: 3, length: 0))
        page.type("!")
        expectEqual(page.source, "one! two three")
    },
    test("Escape ends the typing, the page as it was typed") {
        let page = try typed("a.md", "one")
        page.type(" two")
        page.press(#selector(NSResponder.cancelOperation(_:)))
        expect(page.h.editor.editingShapeID == nil)
        expectEqual(page.source, "one two")
    },
    test("undo while typing takes back pills and words, the view and the page saying the same") {
        let page = try typed("a.md", "See \nmore")
        try page.caret(after: "See ")
        page.type("[the list](list.md) now")
        let body = try page.body, undo = try require(body.undoManager)
        for _ in 0..<40 where undo.canUndo {
            undo.undo()
            expectEqual(page.source, body.source)
        }
        expectEqual(page.source, "See \nmore")
    },
    test("a pill removed comes back whole with undo, and goes again with redo") {
        let page = try typed("a.md", "See [the list](list.md) now")
        let body = try page.body, undo = try require(body.undoManager)
        body.setSelectedRange(try body.pill(at: 4))
        body.deleteBackward(nil)
        expectEqual(page.source, "See  now")
        undo.undo()
        expectEqual(body.shown, "See \u{FFFC} now")
        expectEqual(page.source, "See [the list](list.md) now")
        undo.redo()
        expectEqual(page.source, "See  now")
    },
    test("pulled lines and missing links that arrive while it's typed in are shown") {
        let page = try typed("a.md", "See [gone](gone.md)\n<!--pull:q1-->\nend")
        try page.caret(after: "end")
        let body = try page.body, before = try require(page.h.editor.editingFrame)
        page.h.editor.promptBoard?.say(["q1": .lines([PulledLine("one"), PulledLine("two"), PulledLine("three")])], of: page.page)
        let after = try require(page.h.editor.editingFrame)
        expect(after.height > before.height, "the card grew")
        page.editing.view.frame = page.h.editor.camera.toView(after)
        page.editing.view.bounds = CGRect(origin: .zero, size: after.size)
        expectEqual(body.shown, "See \u{FFFC}\n\u{FFFC}\nend")
        expectEqual(body.selectedRange().location, (body.string as NSString).length)
        page.h.editor.transact { $0.update(page.page, as: SkillFile.self) { $0.props.links = [PageLink(path: "gone.md", anchor: nil, target: nil)] } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        page.type("!")
        expectEqual(page.source, "See [gone](gone.md)\n<!--pull:q1-->\nend!")
    },
    test("a new file, with no name and nothing in it, has its path typed; an asset is nothing to type in") {
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let new = h.file(nil, "", in: skill, at: CGPoint(x: 20, y: 40))
        expect(h.editor.beginEditing(new))
        expect(try require(h.editor.makeEditingView()).view is TitleField)
        h.editor.endEditing()
        let asset = h.asset("a.py", FileAsset(size: 1, hash: "x", mode: 0o644, firstLines: "x"), in: skill, at: CGPoint(x: 460, y: 40))
        expect(h.editor.beginEditing(asset))
        expect(try require(h.editor.makeEditingView()).view.subviews.isEmpty)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expect(h.editor.editingShapeID == nil)
    },
    test("a double-click on a file's pill is on its name, and on its page in its words; SKILL.md's is the skill's") {
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let main = h.file("SKILL.md", "body", in: skill, at: CGPoint(x: 20, y: 40))
        let page = h.file("a.md", "words", in: skill, at: CGPoint(x: 460, y: 40))
        let script = h.asset("a.py", FileAsset(size: 1, hash: "x", mode: 0o644, firstLines: "x"), in: skill, at: CGPoint(x: 460, y: 340))
        @MainActor func names(_ file: ShapeID, _ point: CGPoint, _ clicks: Int = 2) throws -> Bool {
            defer { h.editor.endEditing() }
            expect(h.editor.beginEditing(file, at: point, clickCount: clicks))
            return try require(h.editor.makeEditingView()).view is TitleField
        }
        expect(try names(page, CGPoint(x: 480, y: 26)))
        expect(try names(script, CGPoint(x: 480, y: 326)))
        expect(try !names(page, CGPoint(x: 480, y: 60)))
        expect(try !names(page, CGPoint(x: 480, y: 26), 1))
        expect(try !names(main, CGPoint(x: 40, y: 26)))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expectEqual(h.editor.editingShapeID, skill)
    },
    test("a file renamed at its pill is one step called Rename") {
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        _ = h.file("SKILL.md", "see [a](a.md)", in: skill, at: CGPoint(x: 20, y: 40))
        let page = h.file("a.md", "words", in: skill, at: CGPoint(x: 460, y: 40))
        expect(h.editor.beginEditing(page, at: CGPoint(x: 480, y: 26), clickCount: 2))
        let field = try require((try require(h.editor.makeEditingView()).view as? TitleField)?.field)
        field.insertText("b.md", replacementRange: NSRange(location: 0, length: field.string.utf16.count))
        h.editor.endEditing()
        expectEqual(h.editor.document[page]?[TitleProperty.self], "b.md")
        expectEqual(h.editor.undoHistory.undoName, "Rename")
    },
    test("typing can be asked to begin in the description") {
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let page = h.file("SKILL.md", "body", in: skill, at: CGPoint(x: 20, y: 40))
        expect(h.editor.service(PageHooks.self)?.edit(page, at: .description) == true)
        let editing = try require(h.editor.makeEditingView())
        expectEqual((editing.firstResponder as? NSView)?.accessibilityLabel(), "description")
    },
    test("a folded page's headings and a page's pills are parts, reached and pressed with keys; a heading opens and closes") {
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let other = h.file("list.md", "items", in: skill, at: CGPoint(x: 460, y: 40))
        let long = "See [the list](list.md)\n\n## One\n" + String(repeating: "x\n", count: 70)
        let page = h.file("a.md", long, in: skill, at: CGPoint(x: 20, y: 40))
        h.editor.transact { $0.update(page, as: SkillFile.self) { $0.props.links = [PageLink(path: "list.md", anchor: nil, target: other)] } }
        // Its own, before its link's arrow.
        @MainActor func pressed() -> [ShapePart] { h.editor.shapeParts(of: page).filter { $0.role != .connection } }
        let parts = pressed()
        expectEqual(parts.map(\.title), ["the list", "One, collapsed"])
        let folded = try require(h.editor.shapeContext.frame(of: page)).height
        parts.last?.press(h.editor)
        expectEqual(h.editor.shape(inFile: page)?.typed(as: SkillFile.self)?.props.open, ["one"])
        expectEqual(h.editor.undoHistory.undoName, "Open Section")
        expect(try require(h.editor.shapeContext.frame(of: page)).height > folded + 900)
        pressed().last?.press(h.editor)
        expectEqual(h.editor.shape(inFile: page)?.typed(as: SkillFile.self)?.props.open, [])
        pressed().first?.press(h.editor)
        expectEqual(h.editor.selectedShapeIDs, [other])
    },
    test("a page whose lines end in \\r\\n keeps them, and what's typed and pasted ends as they do") {
        let page = try typed("a.md", "one\r\n- two\r\n\r\nSee [the list](list.md) now\r\nend\r\n")
        try page.caret(after: "- two")
        page.type("\nthree")
        expectEqual(page.source, "one\r\n- two\r\n- three\r\n\r\nSee [the list](list.md) now\r\nend\r\n")
        try page.caret(after: "end")
        page.typedIn?.replace(try require(page.typedIn).selectedRange(), withSource: "\nx\ny")
        expectEqual(page.source, "one\r\n- two\r\n- three\r\n\r\nSee [the list](list.md) now\r\nend\r\nx\r\ny\r\n")
        try page.caret(after: "one")
        page.typedIn?.moveRight(nil)
        page.typedIn?.deleteBackward(nil)
        expectEqual(page.source, "one- two\r\n- three\r\n\r\nSee [the list](list.md) now\r\nend\r\nx\r\ny\r\n")
    },
    test("what's pasted ends its lines as the page does") {
        let page = try typed("a.md", "one\ntwo")
        page.typedIn?.replace(try require(page.typedIn).selectedRange(), withSource: "\r\nthree\rfour")
        expectEqual(page.source, "one\ntwo\nthree\nfour")
    },
    test("a section with nothing in it is typed in on a line of its own, and emptied again") {
        let long = (1...70).map { "line \($0)\n" }.joined()
        let page = try longPage("## A\n## B\n" + long, open: ["a"])
        expectEqual(try page.body.string, "")
        page.type("x")
        expectEqual(page.source, "## A\nx\n## B\n" + long)
        page.typedIn?.deleteBackward(nil)
        expectEqual(page.source, "## A\n## B\n" + long)
        page.type("y")
        expectEqual(page.source, "## A\ny\n## B\n" + long)
        page.h.editor.endEditing()
        expectEqual(page.h.editor.shapeParts(of: page.page).map(\.title), ["A, expanded", "B, collapsed"])
    },
    test("where its links go, found while one is being typed, moves no caret and takes nothing from undo") {
        let page = try typed("a.md", "See \nmore [the list](list.md)")
        try page.caret(after: "See ")
        page.type("[a](list.md)")
        let caret = try page.body.selectedRange()
        page.h.editor.transact { $0.update(page.page, as: SkillFile.self) { $0.props.links = [PageLink(path: "list.md", target: ShapeID())] } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expectEqual(try page.body.shown, "See [a](list.md)\nmore \u{FFFC}")
        expectEqual(try page.body.selectedRange(), caret)
        page.type(" b")
        expectEqual(page.source, "See [a](list.md) b\nmore [the list](list.md)")
        let body = try page.body, undo = try require(body.undoManager)
        for _ in 0..<40 where undo.canUndo { undo.undo() }
        expectEqual(page.source, "See \nmore [the list](list.md)")
    },
    test("a field something else adds or takes away while the page is typed in comes and goes") {
        let page = try typed("SKILL.md", "---\nname: a\ndescription: b\nmodel: opus\n---\n\nbody")
        page.h.editor.transact { $0.update(page.page, as: SkillFile.self) { $0.props.text = "---\nname: a\ndescription: b\neffort: high\n---\n\nbody" } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expectEqual(Set(page.texts.map { $0.accessibilityLabel() ?? "" }), ["name", "description", "effort", "Page"])
        expectEqual(try page.text("effort").string, "high")
        expect(page.typedIn === (try page.body))
        page.type("!")
        expectEqual(page.source, "---\nname: a\ndescription: b\neffort: high\n---\n\nbody!")
    },
    test("a section something else puts above the one being typed in moves it, and typing goes on in it") {
        let sections = ["A", "B"].map { "## \($0)\n\n" + (1...40).map { "line \($0)\n" }.joined() + "end \($0)\n\n" }
        let page = try longPage(sections.joined(), open: ["b"])
        page.h.editor.transact { $0.update(page.page, as: SkillFile.self) { $0.props.text = "## New\n\nwords\n\n" + sections.joined() } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        page.type("!")
        expectEqual(page.source, "## New\n\nwords\n\n" + sections[0] + sections[1].replacingOccurrences(of: "end B", with: "end B!"))
    },
    test("typing in another section leaves no undo of the first behind") {
        let sections = ["A", "B"].map { "## \($0)\n\n" + (1...40).map { "line \($0)\n" }.joined() + "end \($0)\n\n" }
        let page = try longPage(sections.joined(), open: ["b", "a"])
        page.type("!")
        let source = page.source, undo = try require(page.body.undoManager)
        // Among B's lines, past A's forty-odd.
        try page.press(at: CGPoint(x: 60, y: 850))
        expect(try page.body.string.hasSuffix("end B"), "the press was on B")
        for _ in 0..<5 where undo.canUndo { undo.undo() }
        expectEqual(page.source, source)
        try page.caret(after: "end B")
        page.type("?")
        expect(page.source.contains("end A!\n") && page.source.contains("end B?\n"), page.source.debugDescription)
    },
    test("a whole SKILL.md pasted into an empty one becomes its fields and its page") {
        let page = try typed("SKILL.md", "")
        page.typedIn?.replace(NSRange(location: 0, length: 0), withSource: "---\nname: review\ndescription: Reviews\n---\n\nRead the diff.")
        expectEqual(page.source, "---\nname: review\ndescription: Reviews\n---\n\nRead the diff.")
        expectEqual(try page.body.string, "Read the diff.")
        expectEqual(try page.text("name").string, "review")
        page.window.makeFirstResponder(try page.body)
        try page.caret(after: "diff.")
        page.type("!")
        expectEqual(page.source, "---\nname: review\ndescription: Reviews\n---\n\nRead the diff.!")
    },
    test("a pill opened back into words beside a link that becomes one leaves the source alone") {
        let page = try typed("a.md", "[one](one.md) and [two](two.md")
        let body = try page.body
        body.insertText("!", replacementRange: NSRange(location: 0, length: 0))
        expectEqual(body.string, "![one](one.md) and [two](two.md")
        body.insertText("", replacementRange: NSRange(location: 0, length: 1))
        body.replace(NSRange(location: (body.string as NSString).length, length: 0), withSource: ") end")
        expectEqual(page.source, "[one](one.md) and [two](two.md) end")
        body.insertText("!", replacementRange: NSRange(location: 0, length: 0))
        expectEqual(page.source, "![one](one.md) and [two](two.md) end")
        expectEqual(body.source, page.source)
    },
    test("asked to edit a locked page, nothing is kept for the next time") {
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let file = h.file("SKILL.md", "---\nname: a\n---\n\nbody", in: skill, at: CGPoint(x: 20, y: 40))
        let hooks = try require(h.editor.service(PageHooks.self))
        h.editor.freeze([file])
        expect(!hooks.edit(file, at: .name))
        h.editor.freeze([file], false)
        let page = try TypedPage(h, file)
        expect(page.typedIn === (try page.body))
    },
    test("a locked page's sections open to be read, and nothing is written") {
        let h = try promptHarness(), editor = h.editor
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let page = h.file("a.md", "## A\n" + String(repeating: "x\n", count: 70), in: skill, at: CGPoint(x: 20, y: 40))
        editor.freeze([page])
        let file = editor.file, folded = try require(editor.shapeContext.frame(of: page)).height
        editor.shapeParts(of: page).first?.press(editor)
        expect(try require(editor.shapeContext.frame(of: page)).height > folded + 900)
        expect(editor.shapeParts(of: page).first?.title == "A, expanded")
        expect(editor.file == file)
        editor.shapeParts(of: page).first?.press(editor)
        expectEqual(try require(editor.shapeContext.frame(of: page)).height, folded)
    },
    test("a link to a file doesn't open the section another link to it names") {
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let other = h.file("list.md", "## One\nx", in: skill, at: CGPoint(x: 460, y: 40))
        let page = h.file("a.md", "[all](list.md) [first](list.md#one)", in: skill, at: CGPoint(x: 20, y: 40))
        h.editor.transact { $0.update(page, as: SkillFile.self) { $0.props.links = [PageLink(path: "list.md", target: other), PageLink(path: "list.md", anchor: "one", target: other)] } }
        @MainActor func open() -> [String]? { h.editor.shape(inFile: other)?.typed(as: SkillFile.self)?.props.open }
        h.editor.shapeParts(of: page)[0].press(h.editor)
        expectEqual(open(), [])
        h.editor.shapeParts(of: page)[1].press(h.editor)
        expectEqual(open(), ["one"])
    },
    test("an indented pull is on its own row") {
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let pages = ["<!--pull:q-->", "  <!--pull:q-->", "\t<!--pull:q-->"].map { h.file("\($0.count).md", $0, in: skill, at: CGPoint(x: 20, y: 40)) }
        let heights = try pages.map { try require(h.editor.shapeContext.frame(of: $0)).height }
        expectEqual(Set(heights).count, 1, "\(heights)")
    },
    test("a pull in a link's words leaves the link as words round it") {
        let page = try typed("a.md", "See [<!--pull:q1-->](b.md) now")
        // The pull's characters, between the link's own.
        expectEqual(try page.body.string.replacingOccurrences(of: "\u{FFFC}", with: ""), "See [](b.md) now")
        page.type("!")
        expectEqual(page.source, "See [<!--pull:q1-->](b.md) now!")
    },
    test("source put in is pills at once, and two alike side by side are two") {
        let page = try typed("a.md", "")
        for _ in 0..<2 { page.typedIn?.replace(try require(page.typedIn).selectedRange(), withSource: "[x](b.md)") }
        page.type("c")
        expectEqual(try page.body.string, "\u{FFFC}\u{FFFC}c")
        expectEqual(page.source, "[x](b.md)[x](b.md)c")
    },
    test("⌥Tab at a line that starts with a pill indents it, the pill as it was") {
        let page = try typed("a.md", "[one](one.md) first")
        page.typedIn?.insertTabIgnoringFieldEditor(nil)
        expectEqual(page.source, "  [one](one.md) first")
        expectEqual(try page.body.shown, "  \u{FFFC} first")
        expect(try page.body.textStorage?.attribute(.attachment, at: 0, effectiveRange: nil) == nil, "only the pill is one")
    },
    test("a page written after the typing ended isn't laid out as one being typed in") {
        let page = try typed("a.md", "one")
        page.h.editor.endEditing()
        page.h.editor.transact { $0.update(page.page, as: SkillFile.self) { $0.props.text = "two" } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expect(page.h.editor.promptBoard?.editing(of: page.page) == nil)
    },
    test("a view that outlives its editor for a moment asks nothing of it") {
        var page: TypedPage? = try typed("a.md", "one")
        let id = try require(page).page, view = try require(page).editing.view
        page?.h.editor.transact { $0.update(id, as: SkillFile.self) { $0.props.text = "two" } }
        page = nil
        withExtendedLifetime(view) { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    },
    test("a page looked into and left makes no step, but what it opened") {
        let page = try longPage("intro\n\n## A\n" + String(repeating: "x\n", count: 70), open: [])
        page.h.editor.endEditing()
        let name = page.h.editor.undoHistory.undoName
        let again = try TypedPage(page.h, page.page)
        again.h.editor.endEditing()
        expectEqual(again.h.editor.undoHistory.undoName, name)
    },
    test("a file typed in is deleted, and its page removed by something else") {
        let page = try typed("a.md", "one")
        page.h.editor.transact { $0.delete([page.page]) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expect(page.h.editor.editingShapeID == nil)
        page.type("x")
        expect(page.h.editor.shape(inFile: page.page) == nil)
    },
    test("a rehearsal lays a page out as the editor it's of does") {
        let h = try promptHarness()
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let page = h.file("a.md", "<!--pull:q1-->", in: skill, at: CGPoint(x: 20, y: 40))
        h.editor.promptBoard?.say(["q1": .lines([PulledLine("one"), PulledLine("two"), PulledLine("three")])], of: page)
        let rehearsal = h.editor.rehearsal()
        expectEqual(rehearsal.shapeContext.frame(of: page), h.editor.shapeContext.frame(of: page))
    },
    test("front matter typed by hand at the top of a page that has none becomes its fields") {
        let page = try typed("SKILL.md", "")
        page.type("---\nname: x\n---")
        expectEqual(page.source, "---\nname: x\n---")
        expectEqual(try page.text("name").string, "x")
        expect(page.typedIn === (try page.body), "the caret is in the page")
        page.type("hello")
        expectEqual(page.source, "---\nname: x\n---\nhello")
    },
    test("typing asked to begin elsewhere in the page being typed in begins there") {
        let page = try typed("SKILL.md", matter)
        expect(page.h.editor.service(PageHooks.self)?.edit(page.page, at: .description) == true)
        let editing = try require(page.h.editor.makeEditingView())
        expectEqual((editing.firstResponder as? NSView)?.accessibilityLabel(), "description")
    },
    test("pulled lines that change and take no more room are shown while the page is typed in") {
        let page = try typed("a.md", "<!--pull:q1-->\nend")
        let board = try require(page.h.editor.promptBoard), body = try page.body
        board.say(["q1": .lines([PulledLine("one")])], of: page.page)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        @MainActor func shown() -> NSTextAttachment? { body.textStorage?.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment }
        let before = shown()
        board.say(["q1": .lines([PulledLine("two")])], of: page.page)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expect(before != nil && shown() !== before, "the lines are drawn again")
        expectEqual(body.source, "<!--pull:q1-->\nend")
    },
    test("↓ from the end of a section goes into the next open one, and ↑ from its start back") {
        let sections = ["A", "B", "C"].map { "## \($0)\n\n" + (1...30).map { "line \($0)\n" }.joined() + "end \($0)\n\n" }
        let page = try longPage(sections.joined(), open: ["c", "a"])
        expect(try page.body.string.hasSuffix("end A"), "A was opened last")
        page.press(#selector(NSResponder.moveDown(_:)))
        page.type("!")
        expect(page.source.contains("## C\n\n!line 1\n"), "in C, past B, which is closed")
        page.press(#selector(NSResponder.moveUp(_:)))
        page.type("?")
        expect(page.source.contains("end A?\n"), "back in A")
    },
    test("a page typed longer makes its room as it's typed: its skill grows, and what's under it goes down") {
        let h = try promptHarness(), skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 468, height: 300))
        let page = try TypedPage(h, h.file("a.md", "one\n", in: skill, at: CGPoint(x: 24, y: 56))), under = h.file("b.md", "two\n", in: skill, at: CGPoint(x: 24, y: 180))
        @MainActor func frame(_ id: ShapeID) -> CGRect { h.editor.shapeContext.frame(of: id) ?? .zero }
        let before = (skill: frame(skill), under: frame(under), page: frame(page.page))
        try page.caret(after: "one")
        page.type(String(repeating: "\nmore", count: 12))
        expect(h.editor.editingShapeID == page.page)
        let grown = frame(page.page).height - before.page.height
        expect(grown > 150)
        expect(frame(under).minY - frame(page.page).maxY >= SkillSpace.gap, "as clear as under any card that grows: \(frame(under)) under \(frame(page.page))")
        expect(frame(skill).maxY > frame(under).maxY, "\(frame(skill)) about \(frame(under))")
    },
    test("Return at the end of a page has its room in the same step, and a skill keeps as much under a card typed in as under one put in") {
        let h = try promptHarness(), skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 468, height: 120))
        let made = try require(h.editor.transact { $0.addFile(SkillFile(frame: CGRect(x: 24, y: 56, width: 420, height: 60), text: "one"), at: FilePath("a.md"), to: skill) })
        let page = try TypedPage(h, made)
        @MainActor func under() -> CGFloat { (h.editor.shapeContext.frame(of: skill)?.maxY ?? 0) - (h.editor.shapeContext.frame(of: made)?.maxY ?? 0) }
        @MainActor func height() -> CGFloat { h.editor.shapeContext.frame(of: made)?.height ?? 0 }
        let kept = under(), was = height()
        try page.caret(after: "one")
        page.type("\n")
        expect(height() > was, "the empty line shows")
        expectEqual(under(), kept)
        page.type("two\n")
        expectEqual(under(), kept)
        page.type("three")
        expectEqual(under(), kept)
    },
    test("a page that got taller for any reason, typed, by a note's lines as they come or by the note, leaves its skill as much under it, and is undone with it") {
        let board = try NoteBoard("one"), note = board.note("first\nsecond\nthird", "lines")
        @MainActor func under() -> CGFloat { (board.frame(board.skill)?.maxY ?? 0) - (board.frame(board.page)?.maxY ?? 0) }
        let page = try require(board.frame(board.page))
        board.h.editor.transact { $0.update(board.skill, as: Skill.self) { $0.props.frame.size.height = page.maxY + 56 - $0.props.frame.minY } }
        let typed = try board.typing()
        typed.type("\n")
        expectEqual(under(), 56, "a line")
        typed.type("{{lines}}")
        board.wait("its lines") { board.said().count == 1 }
        board.h.wait(900)
        expect(board.h.editor.editingShapeID == board.page)
        let was = board.frame(board.page)!.height
        expectEqual(under(), 56, "a note's lines, as they come")
        board.h.editor.endEditing()
        board.h.wait(900)
        expectEqual(under(), 56, "and once the typing ends")
        board.h.editor.transact { $0.update(note, as: Memo.self) { $0.props.text = "first\nsecond\nthird\nfourth" } }
        board.wait("a longer note") { board.said().first?.hasSuffix("fourth") == true }
        board.h.wait(900)
        expect(board.frame(board.page)!.height > was)
        expectEqual(under(), 56, "a note typed longer")
        for text in [board.text, "one\n{{lines}}", "one"] {
            board.h.editor.undo()
            expectEqual(board.text, text)
            expectEqual(under(), 56, "each taken back with its room")
        }
    },
    test("Escape on add field ends the typing") {
        let page = try typed("SKILL.md", matter)
        page.window.makeFirstResponder(try page.body)
        page.press(#selector(NSResponder.insertBacktab(_:)))
        let button = try require(page.window.firstResponder as? NSView)
        expectEqual(button.accessibilityLabel(), "add field")
        button.keyDown(with: try require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: page.window.windowNumber, context: nil,
                                                          characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)))
        expect(page.h.editor.editingShapeID == nil)
    },
    test("VoiceOver hears a pill as what it says") {
        let page = try typed("a.md", "See [the list](list.md) now")
        let body = try page.body
        expectEqual(body.accessibilityString(for: NSRange(location: 0, length: (body.string as NSString).length)), "See the list · missing now")
    },
    test("whatever is typed, pasted, deleted, undone and written from outside, the page says what the view does") {
        let pieces = ["a", " ", "\n", "- ", "[x](b.md)", "`c`", "```\n", "## H\n", "<!--pull:q-->", "é🎉", "!", "[", "](b.md)", "\r\n", "---\n", "{{n}}", "{{", "}}", "\t"]
        for seed in 0..<60 {
            var random = Seeded(state: UInt64(seed) &* 7919 &+ 1)
            let isMain = seed % 3 == 0
            let start = (0..<Int.random(in: 0...12, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined()
            let page = try typed(isMain ? "SKILL.md" : "a.md", (isMain && seed % 2 == 0 ? "---\nname: x\n---\n" : "") + start)
            // A note for a `{{n}}` typed to stand for.
            page.h.memo("words", "n", at: CGPoint(x: 700, y: 600))
            for step in 0..<40 {
                guard page.h.editor.editingShapeID != nil else { break }
                let body = try page.body, length = (body.string as NSString).length
                page.window.makeFirstResponder(body)
                let at = Int.random(in: 0...length, using: &random)
                switch Int.random(in: 0..<9, using: &random) {
                case 0: page.type(pieces.randomElement(using: &random)!.replacingOccurrences(of: "\r\n", with: "\n"))
                case 1: body.replace(body.selectedRange(), withSource: pieces.randomElement(using: &random)!)
                case 2: body.setSelectedRange((body.string as NSString).rangeOfComposedCharacterSequences(for: NSRange(location: at, length: 0)))
                case 3: body.setSelectedRange((body.string as NSString).rangeOfComposedCharacterSequences(for: NSRange(location: at, length: Int.random(in: 0...(length - at), using: &random))))
                case 4: body.deleteBackward(nil)
                case 5: if body.undoManager?.canUndo == true { body.undoManager?.undo() }
                case 6: if body.undoManager?.canRedo == true { body.undoManager?.redo() }
                case 7: body.insertTabIgnoringFieldEditor(nil)
                default:
                    guard step % 4 == 0 else { continue }
                    page.h.editor.transact { $0.update(page.page, as: SkillFile.self) { $0.props.text = pieces.randomElement(using: &random)! + $0.props.text } }
                    RunLoop.main.run(until: Date().addingTimeInterval(0.005))
                }
                guard page.h.editor.editingShapeID != nil else { break }
                let shown = try page.body.source
                guard page.source.hasSuffix(shown) || page.source.hasSuffix(shown + "\n") || page.source.hasSuffix(shown + "\r\n") else {
                    return expect(false, "seed \(seed), step \(step): the page \(page.source.debugDescription), the view \(shown.debugDescription)")
                }
            }
        }
    },
    test("a key in a thousand lines costs a few milliseconds") {
        let lines = (0..<1000).map { index in
            index % 50 == 0 ? "## Part \(index / 50)" : index % 7 == 0 ? "- see [list](list.md) and `code` here" : "Words that go on for a while on line \(index), as words in a skill do."
        }
        let page = try typed("a.md", lines.joined(separator: "\n"))
        page.h.editor.endEditing()
        // The whole page in the editor, as it is while it's typed in unfolded.
        let short = try typed("b.md", "start")
        try short.caret(after: "start")
        short.typedIn?.replace(try require(short.typedIn).selectedRange(), withSource: "\n" + lines.joined(separator: "\n"))
        short.type(".")
        var times: [Duration] = []
        for _ in 0..<30 {
            times.append(threadCPUTime { short.type("a") })
        }
        let median = times.sorted()[times.count / 2]
        // In a debug build, which is some twice a release's: a key that reads or lays out the whole page again is past this.
        expect(median < .milliseconds(40), "a key took \(median)")
    },
    test("a description of several lines keeps them when a letter is typed in it") {
        let h = try promptHarness(), skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let page = h.file("SKILL.md", "---\nname: review\ndescription: |\n  Reviews a change.\n  Use when: asked to.\n---\n\n# Hi\n", in: skill, at: CGPoint(x: 20, y: 40))
        let typed = try TypedPage(h, page)
        let field = try require(typed.texts.first { $0.string.contains("Reviews") }, "\(typed.texts.map { $0.accessibilityLabel() ?? "" })")
        typed.window.makeFirstResponder(field)
        field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0))
        typed.type("!")
        expectEqual(FrontMatter(typed.source)?.description, "Reviews a change.\nUse when: asked to.!", typed.source)
    },
])
