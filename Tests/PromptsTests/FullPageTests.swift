import AppKit
import CanvasRPC
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import ContextMenus
import Adornments
import Foundation
import Formulas
import FullPage
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import SwiftUI
import TestKit
import TextEditing
import Titles
import Types

/// The canvas with the window's chrome around it, as the app's windows have it.
struct Host: View {
    let editor: CanvasEditor
    let focus: CanvasFocus
    @State private var sidebar = false
    @State private var inspector = false

    var body: some View {
        CanvasRepresentable(editor: editor, focus: focus)
            .modifier(BoardChrome(editor: editor, showsSidebar: $sidebar, showsInspector: $inspector, onExit: focus.take))
            .transaction { $0.disablesAnimations = true }
    }
}

/// An editor in a window of its own, never shown, with its pages.
@MainActor
final class Window {
    let window: NSWindow
    let editor: CanvasEditor

    init(_ editor: CanvasEditor, size: CGSize = CGSize(width: 1100, height: 760)) {
        self.editor = editor
        window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        let hosting = NSHostingView(rootView: Host(editor: editor, focus: CanvasFocus()))
        hosting.frame = CGRect(origin: .zero, size: size)
        window.contentView = hosting
        window.settle()
        window.makeFirstResponder(all(CanvasView.self).first)
    }

    func all<V: NSView>(_ type: V.Type) -> [V] { window.contentView?.descendants(type) ?? [] }
    var contents: (any PageBody)? { editor.pages?.contents }
    /// The words of a file that are typed in under its fields, and any text by what VoiceOver calls it.
    var body: PageTextView? { all(PageTextView.self).first { $0.accessibilityLabel() == "Page" } }
    func text(_ label: String) -> NSTextView? { all(NSTextView.self).first { $0.accessibilityLabel() == label && !$0.isHiddenOrHasHiddenAncestor } }
    var texts: [String] { all(NSTextView.self).filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.string) }

    /// The keyboard into the words, the caret after the last of `words`.
    func caret(after words: String? = nil, file: StaticString = #fileID, line: UInt = #line) throws {
        let body = try require(body, "a page", file: file, line: line)
        window.makeFirstResponder(body)
        let at = words.map { NSMaxRange((body.string as NSString).range(of: $0)) } ?? (body.string as NSString).length
        body.setSelectedRange(NSRange(location: at, length: 0))
    }

    /// A click on the pill after some words.
    func clickPill(after words: String) throws {
        let body = try require(body), range = (body.string as NSString).range(of: words + "\u{FFFC}")
        let rect = window.convertFromScreen(body.firstRect(forCharacterRange: NSRange(location: NSMaxRange(range) - 1, length: 1), actualRange: nil))
        let event = try require(NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: rect.midX, y: rect.midY), modifierFlags: [], timestamp: 0,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        body.mouseDown(with: event)
        window.settle()
    }
    var list: NSTableView? { all(NSTableView.self).first { !$0.isHiddenOrHasHiddenAncestor } }
    var rows: [String] {
        guard let list else { return [] }
        return (0..<list.numberOfRows).compactMap { list.view(atColumn: 0, row: $0, makeIfNecessary: true)?.accessibilityLabel() }
    }
    var words: [String] { all(NSTextField.self).filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.stringValue) }
    /// What's pressed on a thread's page, and how each of its runs stands, by what VoiceOver says of each.
    var pieces: [String] { all(NSButton.self).filter { !$0.isHiddenOrHasHiddenAncestor && String(describing: Swift.type(of: $0)) == "PieceButton" }.compactMap { $0.accessibilityLabel() } }
    var says: [String] { all(NSView.self).filter { String(describing: Swift.type(of: $0)) == "PieceView" && $0.isAccessibilityElement() }.compactMap { $0.accessibilityLabel() } }
    var typing: NSTextView? { window.firstResponder as? NSTextView }

    func press(_ chords: Chord...) {
        let driver = KeyDriver(window)
        for chord in chords {
            driver.send(chord)
            driver.release(chord)
            window.settle()
        }
    }

    func type(_ text: String) {
        typing?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        window.settle()
    }

    func open(_ id: ShapeID) {
        editor.selectedShapeIDs = [id]
        window.settle()
        press(Chord(Key.down, .command))
    }

    func perform(_ command: CanvasCommand) {
        editor.perform(command)
        window.settle()
    }

    private static let folder = ProcessInfo.processInfo.environment["PROMPT_SHOTS"]

    func shoot(_ name: String, dark: Bool = false) throws {
        guard let folder = Self.folder else { return }
        let url = URL(filePath: folder).appending(path: "full", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        window.appearance = appearance
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
        window.settle()
        let view = try require(window.contentView?.superview), scale: CGFloat = 2
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = view.bounds.size
        appearance.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: rep) }
        try rep.representation(using: .png, properties: [:])?.write(to: url.appending(path: "\(name).png"))
        window.appearance = nil
        window.settle()
    }
}

private let skillWords = """
---
name: commit-message
description: Write this repository’s commit messages. Use when committing.
---
# Commit messages
Say why the change was made before what it does.

## First line
- One sentence, what changed
- Never “Update” or “Fix”

## Body
- What started it, and what was ruled out
- Read [examples.md](examples.md) and [the trailers](#landing-on-main)

## Landing on main
End with `Co-Authored-By`.
"""

/// A skill with its page and two files, and a window.
@MainActor private func desk(_ text: String = skillWords) throws -> (Desk, Window, skill: ShapeID, main: ShapeID, examples: ShapeID) {
    let desk = try Desk()
    let (skill, main) = desk.h.skill(saying: text)
    let examples = desk.h.file("examples.md", "# Good ones\nMatch how these sound.\n", in: skill, at: CGPoint(x: 24, y: 600))
    desk.editor.undoHistory.seal()
    return (desk, Window(desk.editor), skill, main, examples)
}

@MainActor let promptFullPageTests = Suite("A file and a run fill the window", [
    test("⌘↓ on a file opens its page: its headings down the side, its words typed in beside them, a step Undo takes back") {
        let (desk, w, _, main, _) = try desk()
        w.open(main)
        expectEqual(desk.editor.page, main)
        expectEqual(w.rows, ["Commit messages", "First line", "Body", "Landing on main"])
        try w.shoot("file")
        try w.shoot("file-dark", dark: true)
        try w.caret()
        let body = try require(w.body)
        w.type("\nMine.")
        expect(desk.h.text(main).hasSuffix("`Co-Authored-By`.\nMine."), desk.h.text(main))
        w.type(" And more.")
        w.press(Chord(Key.escape))
        expect(w.window.firstResponder === w.list, "\(String(describing: w.window.firstResponder))")
        desk.editor.undo()
        expectEqual(desk.h.text(main), skillWords, "one step")
        w.window.settle()
        expectEqual(body.string.hasSuffix("Mine. And more."), false, "the page follows Undo")
        w.press(Chord(Key.escape))
        expectEqual(desk.editor.page, nil)
        expectEqual(desk.editor.selection, main)
    },
    test("a file that's one line on the board has all its words on its page") {
        let (desk, w, _, _, examples) = try desk()
        desk.editor.transact { $0.update(inFile: examples) { $0.modify(as: SkillFile.self) { $0.props.fold = .line } } }
        w.open(examples)
        expectEqual(w.body?.string, "# Good ones\nMatch how these sound.")
    },
    test("a description cut to two lines on its card is whole on its page") {
        let long = (1...60).map { "word\($0)" }.joined(separator: " ")
        let (_, w, _, main, _) = try desk("---\nname: commit-message\ndescription: \(long)\n---\nSay why.\n")
        w.open(main)
        expect(w.texts.contains(long), "\(w.texts)")
    },
    test("a heading of the list brings its part to the top, and the filter finds the words under it") {
        let (desk, w, _, main, _) = try desk(skillWords + "\n" + (1...80).map { "Line \($0)." }.joined(separator: "\n") + "\n\n## Last\nThe lighthouse keeper.\n")
        w.open(main)
        let scroll = try require(w.body?.enclosingScrollView)
        w.press(.down, .down, .down, .down)
        expect(scroll.contentView.bounds.minY > 0, "scrolled to it")
        _ = desk.editor.pages?.focusFilter()
        w.window.settle()
        w.type("lighthouse")
        expectEqual(w.rows.count, 1, "\(w.rows)")
        expect(w.rows.first?.hasPrefix("Last") == true, "\(w.rows)")
    },
    test("far down a long page each heading stands where the list brings it, over its own words, and does after a line is typed") {
        let parts = (1...40).map { n in
            "## Part \(n)\n" + String(repeating: "Say why the change was made before what it does, and what was ruled out. ", count: n % 7 + 1)
                + "\n\n```\none\ntwo\n```\n\n- a point\n- another"
        }
        let (_, w, _, main, _) = try desk("# Long\n\n" + parts.joined(separator: "\n\n"))
        w.open(main)
        let body = try require(w.body)
        @MainActor func stands(_ part: Int) throws -> CGFloat {
            let row = try require(w.rows.firstIndex { $0.hasPrefix("Part \(part)") && !$0.hasPrefix("Part \(part)0") })
            w.list?.selectRowIndexes([row], byExtendingSelection: false)
            w.window.settle()
            let words = (body.string as NSString).range(of: "## Part \(part)")
            return w.window.contentLayoutRect.maxY - w.window.convertFromScreen(body.firstRect(forCharacterRange: words, actualRange: nil)).maxY
        }
        let first = try stands(2)
        for part in [9, 23, 17, 34, 28] { expectEqual(try stands(part).rounded(), first.rounded(), "part \(part)") }
        try w.caret(after: "## Part 28")
        w.type(", in short\nA line more")
        for part in [34, 12, 31] { expectEqual(try stands(part).rounded(), first.rounded(), "part \(part), a line typed above") }
    },
    test("a click on a link opens its file in the same view and ⌘[ comes back; one to a heading here jumps") {
        let (desk, w, _, main, examples) = try desk()
        w.open(main)
        try w.clickPill(after: "Read ")
        expectEqual(desk.editor.page, examples)
        desk.editor.goBack()
        w.window.settle()
        expectEqual(desk.editor.page, main)
        // ⌥⌘↩ follows the one at the caret.
        try w.caret(after: "Read \u{FFFC}")
        w.press(Chord(.return, [.command, .option]))
        expectEqual(desk.editor.page, examples)
        desk.editor.goBack()
        w.window.settle()
        expectEqual(desk.editor.page, main)
        try w.caret(after: "and \u{FFFC}")
        w.press(Chord(.return, [.command, .option]))
        expectEqual(desk.editor.page, main)
        expectEqual(w.list?.selectedRow, 3, "at its heading")
    },
    test("a note made from its name in a page's words here leaves for the board, and ⌘[ is back at the caret in them") {
        let (desk, w, _, main, _) = try desk()
        w.open(main)
        try w.caret(after: "Commit messages")
        for letter in " {{first" { w.type(String(letter)) }
        w.press(Chord(Key.return))
        desk.h.wait(1)
        w.window.settle()
        expectEqual(desk.editor.page, nil)
        expectEqual(desk.editor.selectedShapeIDs.map { desk.editor.document[$0]?[TitleProperty.self] }, ["first"])
        desk.editor.endEditing()
        w.perform(.goBack)
        expectEqual(desk.editor.page, main)
        expect(w.window.firstResponder === w.body, "\(String(describing: w.window.firstResponder))")
        w.type(" too")
        expect(desk.h.text(main).contains("--> too\n"), desk.h.text(main))
    },
    test("Tab past the last stop of a page goes to the list, and the fields are typed in as on the card") {
        let (desk, w, _, main, _) = try desk()
        w.open(main)
        w.contents?.focus(nil)
        expectEqual((w.window.firstResponder as? NSView)?.accessibilityLabel(), "name")
        var labels: [String] = []
        for _ in 0..<6 {
            labels.append(w.window.firstResponder === w.list ? "list" : (w.window.firstResponder as? NSView)?.accessibilityLabel() ?? "?")
            w.press(Chord(Key.tab))
        }
        expectEqual(Array(labels.prefix(5)), ["name", "description", "add field", "Page", "list"])
        expectEqual(desk.h.text(main), skillWords)
    },
    test("a locked page is read and not typed in; a removed file says so, and Undo brings it back") {
        let (desk, w, _, _, examples) = try desk()
        desk.editor.transact("Lock") { $0.update(examples) { $0[Frozen.self] = true } }
        desk.editor.undoHistory.seal()
        w.open(examples)
        expectEqual(w.body?.isEditable, false)
        expectEqual(w.body?.isSelectable, true)
        try w.shoot("read-only")
        desk.editor.transact("Unlock") { $0.update(examples) { $0[Frozen.self] = false } }
        desk.editor.undoHistory.seal()
        w.window.settle()
        expectEqual(w.body?.isEditable, true)
        desk.editor.transact("Delete") { $0.delete([examples]) }
        w.window.settle()
        expect(w.words.contains("examples.md was deleted"), "\(w.words)")
        // The link that pointed at it went with it, in the one step Undo takes back.
        expect(w.all(NSButton.self).contains { $0.title == "Undo" && !$0.isHidden })
        try w.shoot("removed")
        desk.editor.undo()
        w.window.settle()
        expect(w.body != nil)
    },
    test("+N lines on a card opens its page, where every line is") {
        let h = try promptHarness()
        let (_, main) = h.skill(saying: (1...100).map { "Line \($0)." }.joined(separator: "\n\n"))
        h.editor.undoHistory.seal()
        let w = Window(h.editor)
        let more = try require(h.editor.shapeParts(of: main).first { $0.title.hasSuffix(" lines") }, "\(h.editor.shapeParts(of: main).map(\.title))")
        more.press(h.editor)
        w.window.settle()
        expectEqual(h.editor.page, main)
        expect(w.body?.string.contains("Line 100.") == true)
    },
    test("a pull has every line on the page, each walked to, gone to with ⌘↓ and said for VoiceOver; \"+N more\" on the card opens there") {
        let board = try PullBoard()
        for index in 1...9 {
            let note = board.h.memo("", "More \(index)", at: CGPoint(x: 900, y: CGFloat(index) * 130))
            board.h.editor.transact { $0.update(note) { $0[IsAProperty.self] = board.h.editor.document[board.notes[0]]?[IsAProperty.self]; $0[FieldValuesProperty.self] = FieldValues(["liked": .bool(true)]) } }
        }
        board.wait("eleven") { board.said.count == 11 }
        board.h.editor.undoHistory.seal()
        let w = Window(board.h.editor)
        let more = try require(board.h.editor.shapeParts(of: board.page).first { $0.title.hasSuffix(" more") }, "\(board.h.editor.shapeParts(of: board.page).map(\.title))")
        more.press(board.h.editor)
        w.window.settle()
        expectEqual(board.h.editor.page, board.page)
        let stops = w.all(NSView.self).filter { $0.accessibilityRole() == .button && $0.accessibilityLabel()?.hasPrefix("- ") == true && !$0.isHiddenOrHasHiddenAncestor }
        expectEqual(stops.count, 11, "every line, not eight")
        w.window.makeFirstResponder(stops[1])
        w.press(Chord(.down, .command))
        expectEqual(board.h.editor.page, nil)
        expectEqual(board.h.editor.selection, board.notes[1])
    },
    test("\"=\" on a page lists what can be pulled, and the one picked is written in place") {
        let board = try PullBoard(page: "# Good ones\n\n")
        board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = nil } }
        board.h.editor.undoHistory.seal()
        let w = Window(board.h.editor)
        w.open(board.page)
        try w.caret()
        let body = try require(w.body)
        for character in "=commits i liked" { w.press(Chord(character)) }
        board.wait("a list") { body.caretListWindow?.list.rows.first?.item?.detail == "2 lines" }
        w.press(Chord(.return))
        expect(board.text.hasPrefix("# Good ones\n<!--pull:"), board.text.debugDescription)
        expectEqual(board.h.editor.page, board.page)
    },
    test("several runs have a part each, and one being written is read as it comes") {
        let (desk, w, _, _, _) = try desk()
        let prompt = desk.h.prompt("Write one", at: CGPoint(x: 700, y: 0))
        desk.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.models = ["claude-opus-5-6", "claude-haiku-5-5"] } }
        desk.editor.undoHistory.seal()
        desk.model.queue(script: [.text("Half"), .hold, .text(" and whole"), .end(.endTurn)])
        desk.model.queue(script: [.text("Other"), .end(.endTurn)])
        desk.runs.run([prompt])
        w.open(prompt)
        expectEqual(w.rows.filter { $0.hasPrefix("Claude ") }.count, 2, "\(w.rows)")
        desk.wait { w.texts.contains { $0.hasPrefix("Half") || $0 == "Other" } }
        desk.model.release()
        desk.wait { w.texts.contains("Half and whole") || w.texts.contains("Other and whole") }
    },
    test("a plugin's file is read and not typed in; a prompt deleted under its page says so") {
        let (desk, w, skill, main, _) = try desk()
        desk.editor.transact { $0.update(skill, as: Skill.self) { $0.props.origin = "a-plugin" } }
        desk.editor.undoHistory.seal()
        w.open(main)
        expectEqual(w.body?.isEditable, false)
        desk.editor.closePage()
        w.window.settle()
        let prompt = desk.h.prompt("Write one", at: CGPoint(x: 700, y: 0))
        desk.editor.undoHistory.seal()
        w.open(prompt)
        desk.editor.transact("Delete") { $0.delete([prompt]) }
        w.window.settle()
        expect(w.words.contains { $0.hasSuffix(" was deleted") }, "\(w.words)")
    },
    test("a script's page has its text, read-only") {
        let (desk, w, skill, _, _) = try desk()
        let script = "#!/bin/sh\ngit log -1 --format=%B\n"
        let asset = desk.h.asset("scripts/last.sh", FileAsset(size: script.utf8.count, hash: "x", firstLines: script, base64: Data(script.utf8).base64EncodedString()), in: skill, at: CGPoint(x: 24, y: 700))
        desk.editor.undoHistory.seal()
        w.open(asset)
        let text = try require(w.text("scripts/last.sh"))
        expectEqual(text.string, script)
        expectEqual(text.isEditable, false)
        try w.shoot("script")
    },
    test("\"@\" on a page names a file of the skill, as on the card") {
        let (desk, w, _, main, _) = try desk()
        w.open(main)
        try w.caret()
        let body = try require(w.body)
        for character in " @exa" { w.press(Chord(character)) }
        desk.wait { body.caretListWindow?.list.rows.isEmpty == false }
        w.press(Chord(.return))
        let text = desk.editor.shape(inFile: main)?.typed(as: SkillFile.self)?.props.text ?? ""
        expect(text.contains("`Co-Authored-By`. [examples.md](examples.md)"), text.debugDescription)
        expectEqual(desk.editor.page, main)
    },
    test("a picture's page has the picture; a script the board doesn't hold has its first lines") {
        let (desk, w, skill, _, _) = try desk()
        let pixels = try require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:]))
        let picture = desk.h.asset("dot.png", FileAsset(size: pixels.count, hash: "p", firstLines: "", base64: pixels.base64EncodedString()), in: skill, at: CGPoint(x: 24, y: 700))
        let large = desk.h.asset("large.sh", FileAsset(size: 4_000_000, hash: "l", firstLines: "#!/bin/sh\n"), in: skill, at: CGPoint(x: 24, y: 800))
        desk.editor.undoHistory.seal()
        w.open(picture)
        expect(w.all(NSImageView.self).contains { $0.accessibilityLabel()?.contains("dot.png") == true && $0.image != nil && !$0.isHiddenOrHasHiddenAncestor })
        desk.editor.closePage()
        w.window.settle()
        w.open(large)
        expectEqual(w.text("large.sh")?.string, "#!/bin/sh\n")
    },
    test("⌘↓ on a skill goes to its first page, and a file and a prompt have Open Full Page in their menus") {
        let (desk, w, skill, main, _) = try desk()
        let prompt = desk.h.prompt("a", at: CGPoint(x: 700, y: 0))
        w.open(skill)
        expectEqual(desk.editor.page, nil)
        expectEqual(desk.editor.selection, main)
        for shape in [main, prompt] {
            let titles = desk.h.items(shape)
            expect(titles.contains { $0.contains("Open Full Page") }, "\(titles)")
        }
    },
    test("a prompt never run opens to its words, typed in, and what will be sent") {
        // With the kit's own reading of what would be sent, which a desk stands in for.
        let h = try promptHarness(), prompt = h.prompt("Write one", at: CGPoint(x: 700, y: 0))
        h.editor.undoHistory.seal()
        let w = Window(h.editor)
        w.open(prompt)
        expectEqual(w.rows.map { $0.components(separatedBy: ", ")[0] }, ["What’s sent"])
        let typed = try require(w.text("Prompt"))
        w.window.makeFirstResponder(typed)
        typed.setSelectedRange(NSRange(location: (typed.string as NSString).length, length: 0))
        w.type(" for me")
        expectEqual(h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.text.plainText(), "Write one for me")
        w.press(Chord(Key.escape))
        expect(w.window.firstResponder === w.list)
        h.editor.undo()
        expectEqual(h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.text.plainText(), "Write one")
        try w.shoot("never-run")
    },
    test("a thread's page: every turn and answer whole, the reply typed in, what's sent and each file as it was read") {
        let (desk, w, skill, main, examples) = try desk()
        let prompt = desk.h.prompt("Write the commit message", at: CGPoint(x: 700, y: 0))
        desk.editor.transact("Join") { _ = $0.join(prompt, to: skill, by: desk.editor.registry) }
        desk.editor.undoHistory.seal()
        desk.model.queue(script: [.read("examples.md"), .text("Update zoom persistence logic"), .end(.endTurn)])
        desk.runs.run([prompt])
        desk.wait { desk.board.standing(of: prompt) == .finished }
        w.open(prompt)
        // A row a turn, then each file it read and what's sent, each with its tokens.
        expectEqual(w.rows.map { $0.components(separatedBy: ", ")[0] }, ["Write the commit message", "Files it read", "SKILL.md", "examples.md", "What’s sent"])
        expect(w.pieces.contains { $0.hasPrefix("loaded commit-message, ") } && w.pieces.contains { $0.hasPrefix("read examples.md, ") }, "\(w.pieces)")
        expect(w.says.contains { $0.hasPrefix("Claude: finished claude-") }, "\(w.says)")
        expect(w.texts.contains("Update zoom persistence logic"), "\(w.texts)")
        expect(w.texts.contains("# Good ones\nMatch how these sound.\n"), "\(w.texts)")
        // The file changes: what was read is what's shown.
        desk.h.write(examples, "# Others\n")
        expect(w.texts.contains("# Good ones\nMatch how these sound.\n"), "\(w.texts)")
        desk.h.write(main, skillWords + "\nSay what someone will notice.")
        w.window.makeFirstResponder(try require(w.text("Reply")))
        w.type("Shorter")
        desk.model.queue(script: [.hold])
        desk.runs.run([prompt])
        w.window.settle()
        desk.wait { desk.runsOf(prompt).contains { $0.phase != .inLine(0) } }
        try w.shoot("run-running")
        desk.runs.stop(prompt, at: nil)
        desk.model.queue(script: [.text("A board opens at the zoom you left it at"), .end(.endTurn)])
        desk.runs.run([prompt])
        desk.wait { desk.board.standing(of: prompt) == .finished }
        w.window.settle()
        expectEqual(Array(w.rows.prefix(2)), ["Write the commit message", "Shorter"])
        expect(w.words.contains("commit-message thread"), "\(w.words)")
        try w.shoot("run")
        try w.shoot("run-dark", dark: true)
        // Tab walks what's read, top to bottom, then the box at the foot, then the list.
        w.contents?.focus(nil)
        var walked: [String] = []
        while w.window.firstResponder !== w.list, walked.count < 30 {
            walked.append((w.window.firstResponder as? NSView)?.accessibilityLabel()?.components(separatedBy: ", ")[0] ?? "?")
            w.press(Chord(Key.tab))
        }
        walked = walked.map { $0.hasPrefix("model: ") ? "model" : $0 }
        let box = ["Reply", "skill: commit-message", "model", "effort: medium"]
        // What's loaded already isn't loaded again, though its words changed.
        // What changed after the first turn is said under it, as on the card, and listed again with its lines after the thread.
        let changed = ["changed SKILL.md", "changed examples.md"]
        let read = ["You", "loaded commit-message", "read examples.md", "Claude"] + changed + ["You", "Claude"] + changed + ["SKILL.md", "examples.md", "What’s sent"]
        expectEqual(walked, read + box + ["about 139 tokens in", "Run Again"], "\(walked)")
        // ⇧Tab goes back the way it came.
        w.contents?.focus(nil)
        w.press(Chord(Key.tab), Chord(Key.tab), Chord(Key.tab, .shift))
        expectEqual((w.window.firstResponder as? NSView)?.accessibilityLabel()?.components(separatedBy: ", ")[0], "loaded commit-message")
        // A file's row goes to the file as it was read, and Escape to the list.
        w.press(Chord(.space))
        expect(w.window.firstResponder !== w.list)
        w.press(Chord(Key.escape))
        expect(w.window.firstResponder === w.list)
    },
    test("a reply, and Run Again, go to where the answer will be, though the page was scrolled to what was read; a growing answer doesn't pull it back") {
        let (desk, w, skill, _, examples) = try desk()
        let prompt = desk.h.prompt("Write the commit message", at: CGPoint(x: 700, y: 0))
        desk.editor.transact("Join") { _ = $0.join(prompt, to: skill, by: desk.editor.registry) }
        // A file read that is long, so the page's foot is far from the thread's end.
        desk.h.write(examples, (1...80).map { "Example \($0)." }.joined(separator: "\n"))
        let long = (1...40).map { "Line \($0) of an answer." }.joined(separator: "\n")
        desk.model.queue(script: [.read("examples.md"), .text(long), .end(.endTurn)])
        desk.runs.run([prompt])
        desk.wait { desk.board.standing(of: prompt) == .finished }
        // Short, so the page scrolls far.
        w.window.setContentSize(CGSize(width: 1100, height: 460))
        w.window.settle()
        w.open(prompt)
        let scroll = try require(w.all(NSScrollView.self).first { $0.documentView.map { String(describing: Swift.type(of: $0)) } == "Document" })
        @MainActor func bottom() {
            scroll.contentView.scroll(to: CGPoint(x: 0, y: scroll.documentView!.frame.height - scroll.contentSize.height))
            scroll.reflectScrolledClipView(scroll.contentView)
            w.window.settle()
        }
        @MainActor func isSeen(_ view: NSView) -> Bool { view.convert(view.bounds, to: scroll.documentView).intersects(scroll.contentView.bounds) }
        @MainActor func shows(_ words: String) -> Bool { w.all(NSTextView.self).contains { $0.isDescendant(of: scroll) && $0.string.contains(words) && isSeen($0) } }
        bottom()
        expect(!shows("Shorter"), "not there yet")
        w.window.makeFirstResponder(try require(w.text("Reply")))
        w.type("Shorter")
        desk.model.queue(script: [.text("Just"), .hold, .text(" the line.\n" + long), .end(.endTurn)])
        w.press(.commandReturn)
        desk.wait { w.texts.contains("Just") }
        w.window.settle()
        let words = try require(w.all(NSTextView.self).first { $0.string == "Shorter" && $0 !== w.text("Reply") })
        expect(isSeen(words), "your words, \(scroll.contentView.bounds)")
        expect(shows("Just"), "and the answer under them")
        try w.shoot("reply")
        try w.shoot("reply-dark", dark: true)
        // Scrolled away since, it's left there as the answer grows.
        scroll.contentView.scroll(to: .zero)
        desk.model.release()
        desk.wait { desk.board.standing(of: prompt) == .finished }
        w.window.settle()
        expectEqual(scroll.contentView.bounds.minY, 0)
        bottom()
        desk.model.queue(script: [.text("Again, then."), .end(.endTurn)])
        desk.runs.run([prompt])
        desk.wait { desk.board.standing(of: prompt) == .finished }
        w.window.settle()
        expect(shows("Again, then."), "\(scroll.contentView.bounds)")
    },
    test("the page of a thread that parted: Before and Now side by side, the words asked of both said once, and a list of each side and what changed") {
        let (desk, w, skill, main, _) = try desk()
        let note = desk.h.memo("", "Keep the zoom when a board reopens", at: CGPoint(x: 1200, y: 0))
        let prompt = desk.h.prompt("Write one", at: CGPoint(x: 700, y: 0))
        desk.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.text = MentionText([.text("Write the commit message for "), .mention(note, label: "Keep the zoom when a board reopens")]) } }
        desk.editor.transact("Join") { _ = $0.join(prompt, to: skill, by: desk.editor.registry) }
        desk.editor.undoHistory.seal()
        @MainActor func ask(_ answer: String, _ run: () -> Void) {
            desk.model.queue(script: [.read("examples.md"), .text(answer), .end(.endTurn)])
            run()
            // A run starts once who's signed in has been asked, so it's waited for by what it answers.
            desk.wait {
                let last = desk.editor.document[prompt]?.typed(as: PromptCard.self)?.props.turns.last
                return desk.board.standing(of: prompt) == .finished && last.map { desk.editor.file.answers(to: $0.id).first?.text == answer } == true
            }
        }
        ask("Update zoom persistence logic\n\nStores the zoom level on close and restores it on load.") { desk.runs.run([prompt]) }
        desk.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.text = "Say what someone will notice, not what the code does" } }
        ask("A board opens at the zoom you left it at") { desk.runs.run([prompt]) }
        let old = try require(desk.editor.document[prompt]?.typed(as: PromptCard.self)?.props.turns)
        desk.h.write(main, skillWords + "\nSay what someone will notice.")
        ask("A board opens at the zoom you left it at\n\nIt used to go back to 100% every time, so you lost your place.") { desk.runs.run(prompt, from: old[0].id) }
        expectEqual(desk.editor.document[prompt]?.typed(as: PromptCard.self)?.props.before, PromptBranch(from: 0, turns: old))
        w.open(prompt)
        expectEqual(w.rows.map { $0.components(separatedBy: ", ")[0] },
                    ["Now", "Write the commit message for Keep the zoom when a board reopens", "Before",
                     "Write the commit message for Keep the zoom when a board reopens", "Say what someone will notice", "Changed", "SKILL.md", "Files it read", "SKILL.md",
                     "examples.md", "What’s sent"], "\(w.rows)")
        expectEqual(w.rows.filter { $0.hasPrefix("Now") || $0.hasPrefix("Before") }, ["Now, 1", "Before, 2"])
        expect(w.rows.contains("SKILL.md, +1"), "\(w.rows)")
        // The first words once, over both; the reply's on Before's side alone.
        expectEqual(w.texts.filter { $0.hasPrefix("Write the commit message for") }, ["Write the commit message for \u{FFFC}"], "a pill, as on the card")
        let before = try require(w.text("You, before your change")), now = try require(w.all(NSTextView.self).first { $0.string.hasPrefix("A board opens at the zoom you left it at\n") })
        let old0 = try require(w.all(NSTextView.self).first { $0.string.hasPrefix("Update zoom") })
        expect(before.convert(CGPoint.zero, to: nil).x < now.convert(CGPoint.zero, to: nil).x, "Before is left of Now")
        expectEqual(old0.convert(CGPoint.zero, to: nil).y.rounded(), now.convert(CGPoint.zero, to: nil).y.rounded(), "level")
        expect(w.says.contains { $0.hasPrefix("Claude: finished ") } && w.says.contains { $0.hasPrefix("Claude: claude-") && $0.hasSuffix(", from before your change") }, "\(w.says)")
        try w.shoot("parted")
        try w.shoot("parted-dark", dark: true)
        // Before's side is walked before Now's.
        w.contents?.focus(nil)
        var walked: [String] = []
        while w.window.firstResponder !== w.list, walked.count < 30 {
            walked.append((w.window.firstResponder as? NSView)?.accessibilityLabel()?.components(separatedBy: ", ")[0] ?? "?")
            w.press(Chord(Key.tab))
        }
        expectEqual(Array(walked.prefix(5)), ["You", "loaded commit-message", "read examples.md", "Claude", "You"], "\(walked)")
        try w.shoot("parted-walked")
    },
    test("the box at the foot of a prompt's page sets what it sets on the card, with keys alone, and ⌘⏎ and ⌘. run and stop from anywhere on it") {
        let (desk, w, skill, _, _) = try desk()
        let prompt = desk.h.prompt("Write one for {{change}}", at: CGPoint(x: 700, y: 0))
        desk.editor.transact("Join") { _ = $0.join(prompt, to: skill, by: desk.editor.registry) }
        desk.editor.undoHistory.seal()
        w.open(prompt)
        @MainActor func button(_ start: String) throws -> NSButton {
            try require(w.all(NSButton.self).first { $0.accessibilityLabel()?.hasPrefix(start) == true && !$0.isHiddenOrHasHiddenAncestor }, "\(w.pieces)")
        }
        // Never run: the rows of its card, and no turns.
        expectEqual(w.pieces.map { $0.components(separatedBy: ":")[0] }.filter { ["change", "skill", "model", "effort"].contains($0) }, ["change", "skill", "model", "effort"])
        try w.shoot("never-run-rows")
        // Run with the blank empty: the row says so and nothing is sent.
        w.window.makeFirstResponder(try require(w.text("Prompt")))
        w.press(Chord(.return, .command))
        desk.wait("\(w.pieces)") { w.pieces.contains("change: needed") }
        expectEqual(desk.model.requests.count, 0)
        expectEqual(desk.editor.page, prompt)
        // Its skills are ticked in a list under its row: Return takes the ticked one away.
        w.window.makeFirstResponder(try button("skill: "))
        w.press(Chord(.space))
        let list = try require(desk.editor.promptPageList), listed = try require(list.superview)
        // A list opens only in a window, and the page's own shows none.
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView?.addSubview(listed)
        listed.frame.origin = CGPoint(x: 100, y: 300)
        window.makeFirstResponder(list)
        list.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        w.window.settle()
        desk.wait("\(w.pieces)") { w.pieces.contains("skill: none") }
        desk.editor.undo()
        desk.wait { w.pieces.contains("skill: commit-message") }
        // The count goes to what's sent.
        w.window.makeFirstResponder(try button("about "))
        w.press(Chord(.return))
        expectEqual(w.list.map { w.rows[$0.selectedRow].components(separatedBy: ", ")[0] }, "What’s sent")
        // ⌘. stops a run with the keys on what's read.
        desk.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.text = "Write one" } }
        desk.model.queue(script: [.text("Half"), .hold])
        w.window.settle()
        w.window.makeFirstResponder(try button("Run"))
        w.press(Chord(.return, .command))
        desk.wait("\(w.texts)") { w.texts.contains("Half") }
        w.window.makeFirstResponder(try require(w.text("You")))
        w.press(Chord(".", .command))
        desk.wait { desk.board.standing(of: prompt) == .finished || w.says.contains { $0.hasPrefix("Claude: stopped") } }
        expect(w.says.contains { $0.hasPrefix("Claude: stopped") }, "\(w.says)")
        expectEqual(desk.editor.page, prompt)
    },
    test("on a page Run held down, or clicked twice, asks once and stops nothing: the runs' own Stops are its only ones") {
        for models in [["claude-sonnet-5-6"], ["claude-sonnet-5-6", "claude-opus-5-6"]] {
            let (desk, w, _, _, _) = try desk()
            let prompt = desk.h.prompt("Write one", at: CGPoint(x: 700, y: 0))
            desk.models(models, on: prompt)
            desk.model.holdsAnswers = true
            desk.model.fallback = { _ in .success(ModelResponse(text: "more")) }
            w.open(prompt)
            @MainActor func button(_ start: String) throws -> NSButton {
                try require(w.all(NSButton.self).first { $0.accessibilityLabel()?.hasPrefix(start) == true && !$0.isHiddenOrHasHiddenAncestor }, "\(w.pieces)")
            }
            @MainActor func key(isRepeat: Bool) throws {
                let event = try require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.window.windowNumber,
                                                         context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: isRepeat, keyCode: 36))
                w.window.firstResponder?.keyDown(with: event)
                w.window.settle()
            }
            w.window.makeFirstResponder(try button("Run"))
            try key(isRepeat: false)
            desk.wait("\(w.pieces)") { desk.model.waiting == models.count && w.pieces.contains("Stop") }
            w.window.settle()
            expectEqual(w.pieces.filter { $0 == "Stop" }.count, models.count, "\(w.pieces)")
            for _ in 0..<3 { try key(isRepeat: true) }
            // The second click of a double click, on a Stop that's come under it.
            let stop = try button("Stop")
            @MainActor func click(_ type: NSEvent.EventType) throws -> NSEvent {
                try require(NSEvent.mouseEvent(with: type, location: stop.convert(CGPoint(x: stop.bounds.midX, y: stop.bounds.midY), to: nil), modifierFlags: [],
                                               timestamp: 0, windowNumber: w.window.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1))
            }
            NSApp.postEvent(try click(.leftMouseUp), atStart: true)
            stop.mouseDown(with: try click(.leftMouseDown))
            desk.settle()
            expectEqual(desk.board.standing(of: prompt), .running)
            expectEqual(w.pieces.filter { $0 == "Stop" }.count, models.count, "\(w.pieces)")
            expectEqual(desk.model.requests.count, models.count)
            desk.end([prompt])
        }
    },
    test("a thread's page says what changed as its card does: a count for each there is, the lines themselves, and how long an old answer took") {
        let (desk, w, skill, main, _) = try desk()
        let prompt = desk.h.prompt("Write the commit message", at: CGPoint(x: 700, y: 0))
        desk.editor.transact("Join") { _ = $0.join(prompt, to: skill, by: desk.editor.registry) }
        desk.editor.undoHistory.seal()
        @MainActor func askAgain() {
            desk.model.queue("Two")
            desk.runs.run(prompt, from: desk.card(prompt).turns[0].id)
            desk.wait { desk.latest(prompt) == "Two" && desk.board.standing(of: prompt) == .finished }
        }
        desk.answer(prompt, "## Why\n\nIt used to go back to **100%**.")
        desk.h.write(main, skillWords.replacingOccurrences(of: "- Never “Update” or “Fix”\n", with: ""))
        askAgain()
        w.open(prompt)
        // Each count there is, and none where there's none.
        expect(w.rows.contains("SKILL.md, −1"), "\(w.rows)")
        // An answer is formatted as its card draws it, the old one faint, and keeps how long it took though not that it finished.
        let old = try require(w.all(NSTextView.self).first { $0.accessibilityLabel() == "Claude, from before your change" })
        let strong = try require(old.textStorage?.attribute(.font, at: (old.string as NSString).range(of: "100%").location, effectiveRange: nil) as? NSFont)
        expect(strong.fontDescriptor.symbolicTraits.contains(.bold), "\(strong)")
        expect(w.says.contains { $0.hasPrefix("Claude: claude-") && $0.hasSuffix(" s, from before your change") }, "\(w.says)")
        // The header starts where the words do.
        let icon = try require(w.all(NSImageView.self).first { view in
            view.superview?.subviews.contains { ($0 as? NSTextField)?.stringValue == "commit-message thread" } == true
        }, "\(w.all(NSTextField.self).map(\.stringValue))")
        let words = try require(w.text("You"))
        let (header, column) = (icon.convert(CGPoint.zero, to: nil).x, words.convert(CGPoint.zero, to: nil).x)
        expect(abs(header - column) <= 1.5, "\(header) \(column)")
        // Its row in the list goes to the lines.
        @MainActor func lines(of row: String) throws -> NSTextView {
            let list = try require(w.list)
            list.selectRowIndexes([try require(w.rows.firstIndex(of: row), "\(w.rows)")], byExtendingSelection: false)
            w.window.makeFirstResponder(list)
            w.press(Chord(.return))
            return try require(w.window.firstResponder as? NSTextView)
        }
        let taken = try lines(of: "SKILL.md, −1")
        expectEqual(taken.accessibilityLabel(), "changed SKILL.md")
        expect(taken.string.contains("− - Never “Update” or “Fix”"), taken.string)
        try w.shoot("changed")
        try w.shoot("changed-dark", dark: true)
        // With a second skill joined each is sent by its description, and a change to one shows with the rest.
        let other = desk.h.skill("review", at: CGRect(x: 0, y: 900, width: 460, height: 300))
        desk.h.file("SKILL.md", "---\nname: review\ndescription: Look it over.\n---\n# Review\n", in: other, at: CGPoint(x: 24, y: 940))
        desk.editor.transact("Join") { _ = $0.join(prompt, to: other, by: desk.editor.registry) }
        askAgain()
        desk.h.write(main, skillWords.replacingOccurrences(of: "Use when committing.", with: "Use for every commit."))
        askAgain()
        w.window.settle()
        let said = try lines(of: try require(w.rows.first { $0.hasSuffix("+1 −1") }, "\(w.rows)"))
        expect(said.string.contains("− description: Write this repository’s commit messages. Use when committing."), said.string)
        expect(said.string.contains("+ description: Write this repository’s commit messages. Use for every commit."), said.string)
    },
    test("a turn that was asked says on its page what was sent: a note's words and a card's name as they went, and what says otherwise now has its line") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let desk = try Desk(pasteboard: pasteboard), tone = desk.h.memo("plain words", "tone", at: CGPoint(x: 0, y: 900))
        let cats = desk.h.memo("x", "cats", at: CGPoint(x: 0, y: 1100))
        let prompt = desk.h.prompt(MentionText([.text("Use {{tone}} on "), .mention(cats, label: "cats")]), at: CGPoint(x: 700, y: 0))
        desk.fill(prompt, "tone", with: [(tone, "tone")])
        desk.answer(prompt, "Plain answer")
        desk.editor.transact("Typing") {
            $0.update(tone, as: Memo.self) { $0.props.text = "SHOUTING" }
            $0.update(cats) { $0[TitleProperty.self] = "dogs" }
        }
        desk.h.wait(1000)
        let w = Window(desk.editor)
        w.open(prompt)
        let you = try require(w.text("You"))
        let words = you.attributedString()
        var read = ""
        words.enumerateAttribute(.attachment, in: NSRange(location: 0, length: words.length)) { pill, range, _ in
            read += (pill as? MentionAttachment)?.shownLabel ?? words.attributedSubstring(from: range).string
        }
        expectEqual(read, "Use plain words on cats")
        expect(w.pieces.contains("changed tone, 1 added, 1 removed") && w.pieces.contains("changed cats"), "\(w.pieces)")
        w.window.makeFirstResponder(you)
        w.press(Chord("c", .command))
        expectEqual(pasteboard.string(forType: .string), "Use plain words on cats")
        // The note's lines, as a file's are; of a card only its name was kept, so there's no section for it.
        let lines = try require(w.text("changed tone"), "\(w.all(NSTextView.self).compactMap { $0.accessibilityLabel() })")
        expectEqual(lines.string, "− plain words\n+ SHOUTING")
        expect(w.rows.contains("tone, +1 −1") && !w.rows.contains { $0.hasPrefix("cats") }, "\(w.rows)")
        try w.shoot("as-sent")
        try w.shoot("as-sent-dark", dark: true)
    },
    test("the menu over a half of a turn is the same on the card and on its page, asked, while a run goes and read-only, and so is what Copy Answer takes") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let desk = try Desk(pasteboard: pasteboard), prompt = desk.h.prompt("Write one", at: CGPoint(x: 100, y: 100))
        desk.models(["claude-one", "claude-two"], on: prompt)
        desk.model.queue("Alpha")
        desk.model.queue("Beta")
        desk.runs.run([prompt])
        desk.wait { desk.board.runs(of: prompt) == nil && desk.kept(prompt).count == 2 }
        /// The items that can be pressed, of the menu over your half.
        @MainActor func onCard() throws -> [String] {
            let half = try require(desk.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("You: ") }, "\(desk.buttons(prompt))")
            let menu = try require(desk.h.secondaryClick(at: desk.h.view(half.rect.center)))
            return menu.items.filter { !$0.isSeparatorItem && $0.isEnabled }.map(\.title)
        }
        @MainActor func onPage(_ w: Window) throws -> [String] {
            let view = try require(w.text("You"))
            let event = try require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.window.windowNumber,
                                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
            return try require(view.menu(for: event)).items.filter { !$0.isSeparatorItem && $0.isEnabled }.map(\.title)
        }
        @MainActor func compare(_ how: String) throws {
            desk.editor.closePage()
            desk.editor.selectedShapeIDs = [prompt]
            let card = try onCard()
            let w = Window(desk.editor)
            w.open(prompt)
            expectEqual(try onPage(w), card, how)
        }
        try compare("asked")
        desk.editor.closePage()
        desk.editor.selectedShapeIDs = [prompt]
        expect(desk.editor.perform("copyAnswer", on: [prompt]))
        let taken = pasteboard.string(forType: .string)
        let w = Window(desk.editor)
        w.open(prompt)
        w.window.makeFirstResponder(try require(w.text("You")))
        let event = try require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.window.windowNumber,
                                                   context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        let copy = try require(try require(w.text("You")).menu(for: event)?.items.first { $0.title == "Copy Answer" })
        pasteboard.clearContents()
        _ = copy.target?.perform(copy.action, with: copy)
        expectEqual(pasteboard.string(forType: .string), taken, "from your half of a turn that ran twice")
        desk.editor.closePage()
        desk.editor.transact("Lock") { $0.update(prompt) { $0[Frozen.self] = true } }
        try compare("read-only")
        desk.editor.transact("Unlock") { $0.update(prompt) { $0[Frozen.self] = false } }
        for _ in 0..<2 { desk.model.queue(script: [.text("Gam"), .hold, .end(.endTurn)]) }
        desk.runs.run(prompt, from: desk.card(prompt).turns[0].id)
        desk.wait { desk.runsOf(prompt).map(\.text) == ["Gam", "Gam"] }
        try compare("a run going")
        desk.editor.closePage()
        desk.end([prompt])
    },
    test("Escape out of a turn's words on its page folds it on the card behind too: its button is the reply's again") {
        let desk = try Desk(), prompt = desk.h.prompt("Write one", at: CGPoint(x: 100, y: 100))
        desk.answer(prompt, "First")
        desk.write("And?", on: prompt)
        expectEqual(desk.button(prompt), "Reply")
        let w = Window(desk.editor)
        w.open(prompt)
        w.window.makeFirstResponder(try require(w.text("You")))
        w.press(Chord(.return))
        expectEqual(desk.button(prompt), "Run Again", "open, it's the turn the button asks")
        w.press(Chord(Key.escape))
        expectEqual(desk.button(prompt), "Reply")
    },
    test("a turn's words and answers on its page have the turn's menu and keys: Run Again, Edit, Continue, the keeping, and Delete from Here at its end") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let desk = try Desk(pasteboard: pasteboard), prompt = desk.h.prompt("Write one", at: CGPoint(x: 100, y: 100))
        desk.answer(prompt, "First")
        desk.answer(prompt, to: "Shorter", "Second")
        let w = Window(desk.editor)
        w.open(prompt)
        @MainActor func words(_ label: String, _ string: String) throws -> NSTextView {
            try require(w.all(NSTextView.self).first { $0.accessibilityLabel() == label && $0.string == string && !$0.isHiddenOrHasHiddenAncestor }, "\(w.texts)")
        }
        @MainActor func menu(_ view: NSTextView) throws -> [String] {
            let event = try require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.window.windowNumber,
                                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
            return try require(view.menu(for: event)).items.map { $0.isSeparatorItem ? "-" : $0.title }
        }
        let offered = ["Run Again", "Edit", "Continue on New Card", "-", "Keep as Note", "Keep Thread as Note", "Copy Answer", "-", "Delete from Here"]
        expectEqual(try menu(words("You", "Write one")), offered)
        expectEqual(try menu(words("Claude", "Second")), offered)
        // ⌘C with nothing selected copies that half.
        w.window.makeFirstResponder(try words("You", "Shorter"))
        w.press(Chord("c", .command))
        expectEqual(pasteboard.string(forType: .string), "Shorter")
        w.window.makeFirstResponder(try words("Claude", "First"))
        w.press(Chord("c", .command))
        expectEqual(pasteboard.string(forType: .string), "First")
        // ↩ on your words types in them where they are; Escape has them as they were asked, the keys on them.
        w.window.makeFirstResponder(try words("You", "Write one"))
        w.press(Chord(.return))
        let typing = try require(w.window.firstResponder as? NSTextView)
        expect(typing.isEditable, "typed in where they are")
        w.type(" again")
        expectEqual(desk.card(prompt).edits.first?.text.plainText(), "Write one again")
        try w.shoot("editing-turn")
        w.press(Chord(Key.escape))
        expectEqual(desk.card(prompt).edits, [])
        expectEqual((w.window.firstResponder as? NSTextView)?.string, "Write one")
        expectEqual((w.window.firstResponder as? NSTextView)?.isEditable, false)
        expectEqual(desk.editor.page, prompt)
        // ⌫ takes that turn and what came after; Undo has them back.
        w.window.makeFirstResponder(try words("You", "Shorter"))
        w.press(Chord(Key.delete))
        desk.wait { desk.turns(prompt) == ["Write one"] }
        desk.editor.undo()
        desk.wait { desk.turns(prompt) == ["Write one", "Shorter"] }
        // ⌘↩ on an earlier turn asks it again, and what came after goes to Before.
        desk.model.queue("Third")
        w.window.makeFirstResponder(try words("You", "Write one"))
        w.press(Chord(.return, .command))
        desk.wait("\(w.texts)") { desk.latest(prompt) == "Third" && desk.board.standing(of: prompt) == .finished }
        expectEqual(desk.card(prompt).before?.turns.count, 2)
        // ⇧↩ goes on with it on a new card, on its own page.
        w.window.settle()
        w.window.makeFirstResponder(try words("Claude", "Third"))
        w.press(Chord(.return, .shift))
        w.window.settle()
        expect(desk.editor.page != nil && desk.editor.page != prompt, "\(String(describing: desk.editor.page))")
    },
    test("Stop pressed with keys, and a run that ends with them on it, leave them on the page: Tab and Escape still answer") {
        for byKeys in [true, false] {
            let desk = try Desk(), prompt = desk.h.prompt("Write it", at: CGPoint(x: 600, y: 100))
            let w = Window(desk.editor)
            desk.model.queue(script: [.text("Start "), .hold, .text("end"), .end(.endTurn)])
            desk.run(prompt)
            w.open(prompt)
            desk.wait { w.all(NSButton.self).contains { $0.accessibilityLabel() == "Stop" } }
            w.window.makeFirstResponder(try require(w.all(NSButton.self).first { $0.accessibilityLabel() == "Stop" }))
            if byKeys { w.press(Chord(Key.return)) } else { desk.model.release() }
            desk.wait { desk.board.standing(of: prompt) != .running && !w.all(NSButton.self).contains { $0.accessibilityLabel() == "Stop" } }
            expect(w.window.firstResponder !== w.window, "the keys are on the window")
            w.press(Chord(Key.escape), Chord(Key.escape))
            expectEqual(desk.editor.page, nil, "Escape, Escape leaves, keys by \(byKeys)")
            desk.end([prompt])
        }
    },
    test("words selected in an answer still being written stay selected as more of it comes") {
        let desk = try Desk(), prompt = desk.h.prompt("Write it", at: CGPoint(x: 600, y: 100))
        let w = Window(desk.editor)
        desk.model.queue(script: [.text("Start of the answer "), .hold, .text("and more"), .hold])
        desk.run(prompt)
        w.open(prompt)
        desk.wait { w.all(NSTextView.self).contains { $0.accessibilityLabel() == "Claude" } }
        let answer = try require(w.all(NSTextView.self).first { $0.accessibilityLabel() == "Claude" })
        w.window.makeFirstResponder(answer)
        answer.setSelectedRange(NSRange(location: 0, length: 5))
        desk.model.release()
        desk.wait(answer.string) { answer.string.contains("and more") }
        expectEqual(answer.selectedRange(), NSRange(location: 0, length: 5))
        desk.end([prompt])
    },
    // AppKit may hold a page's view for a moment after its window closed, and what was written just before has the view read its shape then.
    test("a file's page held past its editor asks nothing of it, written on as its window closed") {
        try leavePage { $0.h.skill(saying: "One.\n").main } writing: { desk, main in
            desk.editor.transact { $0.update(main, as: SkillFile.self) { $0.props.text = "Two.\n" } }
        }
    },
    test("a prompt's page held past its editor asks nothing of it, written on as its window closed") {
        try leavePage { $0.h.prompt("one", at: .zero) } writing: { desk, prompt in desk.write("two", on: prompt) }
    },
])

/// Opens the page of what's made, writes on it and lets its window and its editor go, the page itself held for a moment after.
@MainActor private func leavePage(of made: (Desk) -> ShapeID, writing: (Desk, ShapeID) -> Void, file: StaticString = #fileID, line: UInt = #line) throws {
    weak var editor: CanvasEditor?
    weak var board: PromptBoard?
    let page = try autoreleasepool {
        let desk = try Desk(), id = made(desk), w = Window(desk.editor)
        (editor, board) = (desk.editor, desk.editor.promptBoard)
        w.open(id)
        let page = try require(w.contents, "a page", file: file, line: line)
        writing(desk, id)
        return page
    }
    expect(editor == nil && board == nil, "the editor went with its window, and its services with it", file: file, line: line)
    withExtendedLifetime(page) { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
}

extension Desk {
    /// Turns the run loop until `done`.
    fileprivate func wait(_ said: @autoclosure () -> String = "", file: StaticString = #fileID, line: UInt = #line, _ done: () -> Bool) {
        // Words that come are drawn a moment later, by the editor's clock.
        spinRunLoop(until: { h.wait(60); return done() }, timeout: 10)
        expect(done(), said(), file: file, line: line)
    }
}
