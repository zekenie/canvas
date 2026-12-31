import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Find
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles

/// Whoever runs prompts, standing in: what it was asked to run.
@MainActor private final class Runner: PromptRunning {
    var ran: [[ShapeID]] = []
    let editor: CanvasEditor
    init(_ h: EditorHarness) throws {
        editor = h.editor
        try require(editor.promptParts).runs = self
    }
    /// As Run does: what keeps a prompt from going is shown, and nothing is sent.
    func run(_ prompts: [ShapeID]) {
        for prompt in prompts {
            guard let parts = editor.promptParts?.prompt, let request = parts.request(of: prompt, at: nil) else { continue }
            if request.obstacles.isEmpty { ran.append([prompt]) } else { parts.show(request.obstacles, of: prompt) }
        }
    }
    func run(_ prompt: ShapeID, from turn: PartID) {}
    func stop(_ prompt: ShapeID, at index: Int?) {}
    func turn(_ prompt: ShapeID) {}
}

@MainActor private func titles(_ h: EditorHarness, _ prompt: ShapeID) -> [String] { h.editor.shapeParts(of: prompt).map(\.title).filter { !$0.hasSuffix("Corner") && !["Open Full Page", "Turn Over"].contains($0) } }

@MainActor private func press(_ h: EditorHarness, _ prompt: ShapeID, _ starts: String) throws {
    let part = try require(h.editor.shapeParts(of: prompt).first { $0.title.hasPrefix(starts) })
    part.press(h.editor)
}

@MainActor private func choose(_ h: EditorHarness, _ item: String) throws {
    let menu = try require(h.editor.menuToPopUp).menu
    let index = menu.items.firstIndex { $0.title == item }
    menu.performActionForItem(at: try require(index))
}

/// Picks a skill in the list open at the skill's row, by its name, and closes it.
@MainActor private func tick(_ h: EditorHarness, _ name: String) throws {
    let (field, window) = try listField(h)
    field.insertText(name, replacementRange: NSRange(location: 0, length: field.string.utf16.count))
    field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    h.editor.closeCard()
    window.close()
}

@MainActor private func props(_ h: EditorHarness, _ prompt: ShapeID) -> PromptCard? { h.editor.document[prompt]?.typed(as: PromptCard.self)?.props }

/// Waits for the sign-in's list of models, which has all it offers and no other.
@MainActor func listed(_ h: EditorHarness, _ prompt: ShapeID) throws {
    let model = try require(h.editor.languageModel as? ScriptedLanguageModel)
    model.models = ModelCatalog(ModelCatalog.shipped.models, isComplete: true)
    _ = h.editor.promptParts?.prompt?.request(of: prompt, at: nil)
    expect(spinRunLoop { h.editor.shapeParts(of: prompt).contains { $0.title.hasSuffix("· retired") } })
}

/// The field of the row's list that's open, in an unshown window.
@MainActor func listField(_ h: EditorHarness) throws -> (NSTextView, NSWindow) {
    let shown = try require(h.editor.card), field = try require(shown.firstResponder as? NSTextView)
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    // As the canvas puts a card up: in the window first, then where it goes, then with the keyboard.
    let box = NSView(), size = shown.size(CGSize(width: 800, height: 600))
    box.addSubview(shown.view)
    box.frame.origin = CGPoint(x: -400, y: -400)
    window.contentView?.addSubview(box)
    box.frame = CGRect(origin: CGPoint(x: 100, y: 300), size: size)
    shown.view.frame = box.bounds
    shown.view.layoutSubtreeIfNeeded()
    window.makeFirstResponder(field)
    expect(h.editor.card != nil, "it stays open")
    return (field, window)
}

/// A prompt's words being typed, in an unshown window: those of what's open of it, or of its box.
@MainActor final class Typing {
    let h: EditorHarness
    let view: NSView
    let text: EditingTextView
    let window: NSWindow

    init(_ h: EditorHarness, _ prompt: ShapeID) throws {
        self.h = h
        expect(h.editor.editingShapeID == prompt || h.editor.beginEditing(prompt))
        let editing = try require(h.editor.makeEditingView())
        view = editing.view
        text = try require(editing.firstResponder as? EditingTextView)
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 800), styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView?.addSubview(view)
        let box = try require(h.editor.editingFrame)
        view.frame = h.editor.camera.toView(box)
        view.bounds = CGRect(origin: .zero, size: box.size)
        window.makeFirstResponder(text)
        text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
    }

    func press(_ characters: String, _ code: UInt16, _ held: NSEvent.ModifierFlags = []) {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: held, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code).map(text.keyDown)
    }

    func type(_ words: String) {
        for character in words { text.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }
}

@MainActor let promptCardTests = Suite("A prompt's card", [
    test("an empty one has a row for its skill, model and effort, what's sent and Run; a blank adds its row first") {
        let h = try promptHarness(), prompt = h.prompt("", at: .zero)
        expectEqual(titles(h, prompt), ["skill: none", "model: claude-sonnet-5-6", "effort: medium", "about 0 tokens in, what’s sent", "Run"])
        let short = try require(h.editor.shapeContext.frame(of: prompt)).height
        h.editor.transact("Type") { $0.update(prompt, as: PromptCard.self) { $0.props.text = "{{change}} and {{change}}" } }
        expectEqual(titles(h, prompt).first, "change: drop a card, or @")
        expectEqual(titles(h, prompt).count, 6, "a name used twice is one row")
        expectEqual(try require(h.editor.shapeContext.frame(of: prompt)).height, short + 24)
    },
    test("a row says what's in it: a card's title, how many, or that the card is gone; Run says how many times") {
        let h = try promptHarness(), cards = (0..<3).map { h.memo("x", "C\($0)", at: CGPoint(x: 400 * Double($0 + 1), y: 0)) }
        let prompt = h.prompt("{{a}}", at: .zero)
        h.editor.transact("Fill") { _ = $0.put(cards[0], called: "C0", in: prompt, at: "a") }
        expectEqual(titles(h, prompt).first, "a: x, from C0, note")
        h.editor.transact("Fill") { _ = $0.put(cards[1], called: "C1", in: prompt, at: "a") }
        expectEqual(titles(h, prompt).first, "a: 2 notes")
        expectEqual(titles(h, prompt).last, "Run 2")
        h.editor.undo()
        h.editor.transact("Delete") { $0.delete([cards[0]]) }
        expectEqual(titles(h, prompt).first, "a: C0 · gone")
        let third = h.memo("z", "C2", at: CGPoint(x: 900, y: 0))
        h.editor.transact("Fill") { _ = $0.put(third, called: "C2", in: prompt, at: "a") }
        expectEqual(titles(h, prompt).last, "Run", "one of them gone, none runs")
    },
    test("Run with a row empty says needed, takes the keys there and sends nothing; filled, it asks for nothing") {
        let h = try promptHarness(), runner = try Runner(h), card = h.memo("x", "C", at: CGPoint(x: 500, y: 0)), prompt = h.prompt("{{a}}", at: .zero)
        try press(h, prompt, "Run")
        expectEqual(runner.ran.count, 0)
        expectEqual(titles(h, prompt).first, "a: needed")
        expectEqual(h.editor.focusedPart?.title, "a: needed")
        h.editor.transact("Fill") { _ = $0.put(card, called: "C", in: prompt, at: "a") }
        try press(h, prompt, "Run")
        expectEqual(runner.ran, [[prompt]])
    },
    test("⌘↩ in one with no words stays in its words, where what it lacks is typed") {
        let h = try promptHarness(), prompt = h.prompt("", at: .zero)
        let typing = try Typing(h, prompt)
        typing.text.onCommit?()
        expectEqual(h.editor.editingShapeID, prompt)
    },
    test("signed out, its foot says so, with Settings where Run stood") {
        let h = try promptHarness(), prompt = h.prompt("Hi", at: .zero)
        h.editor.promptBoard?.say(CardNotice("Not signed in", tone: .red, choices: [.init(CardNotice.settings, "Settings…")]), of: prompt) { _ in }
        expectEqual(titles(h, prompt).filter { $0.contains("Run") || $0.contains("tokens") }, [])
        expectEqual(titles(h, prompt).filter { $0 == "Not signed in: Settings…" }.count, 1)
    },
    test("⌘↩ runs the prompts selected, every one, and isn't offered with anything else among them") {
        let h = try promptHarness(), runner = try Runner(h), one = h.prompt("a", at: .zero), two = h.prompt("b", at: CGPoint(x: 500, y: 0))
        let card = h.memo("x", "C", at: CGPoint(x: 0, y: 500))
        h.editor.selectedShapeIDs = [one, two]
        h.hold(.command)
        h.key("\r")
        expectEqual(runner.ran, [[one], [two]])
        h.editor.selectedShapeIDs = [one, card]
        h.key("\r")
        expectEqual(runner.ran.count, 2)
    },
    test("by keys alone: ⌥Tab reaches its rows and buttons in order, Return opens a row's menu, and Tab goes on row by row") {
        let h = try promptHarness(), prompt = h.prompt("{{a}}", at: .zero)
        h.editor.selection = prompt
        h.hold(.option)
        var walked: [String] = []
        for _ in h.editor.shapeParts(of: prompt) {
            h.key("\t")
            walked.append(try require(h.editor.focusedPart).title)
        }
        expect(walked.contains("Open Full Page"), "\(walked)")
        expectEqual(walked.filter { !$0.hasSuffix("Corner") && !["Open Full Page", "Turn Over"].contains($0) }, titles(h, prompt))
        h.hold([])
        h.editor.focusPart("model", of: prompt)
        h.key("\r")
        expect(h.editor.menuToPopUp?.menu.items.contains { $0.title == "Run on Several…" } == true)
        h.key("\t")
        expectEqual(h.editor.focusedPart?.title, "effort: medium")
    },
    test("the model and the effort are picked from menus and the skill from its list, a step each, and a new prompt takes the last picked") {
        let h = try promptHarness(), it = h.skill(), prompt = h.prompt("a", at: CGPoint(x: 700, y: 0))
        try press(h, prompt, "model")
        try choose(h, "claude-opus-5-6")
        try press(h, prompt, "effort")
        try choose(h, "high")
        try press(h, prompt, "skill")
        try tick(h, "commit-message")
        expectEqual(props(h, prompt)?.models, ["claude-opus-5-6"])
        expectEqual(props(h, prompt)?.effort, "high")
        expectEqual(h.editor.skills(triedBy: prompt).first, it.skill)
        h.editor.undo()
        expectEqual(h.editor.skills(triedBy: prompt).first, nil)
        expectEqual(props(h, prompt)?.effort, "high")
        h.editor.selection = nil
        expect(h.editor.insert(ToolID(placing: PromptCard.kind), beside: []))
        let made = try require(h.editor.editingShapeID, "placed by hand, it's ready to type in")
        expectEqual(props(h, made)?.models, ["claude-opus-5-6"])
        expectEqual(props(h, made)?.effort, "high")
    },
    test("a model the sign-in no longer has says retired, has no effort and keeps it from going") {
        let h = try promptHarness(), runner = try Runner(h), prompt = h.prompt("a", at: .zero)
        h.editor.transact("Model") { $0.update(prompt, as: PromptCard.self) { $0.props.models = ["claude-opus-4"] } }
        // The app's own list says nothing of a model it leaves out: the sign-in's does.
        expectEqual(titles(h, prompt).prefix(2).last, "model: claude-opus-4")
        try listed(h, prompt)
        expectEqual(titles(h, prompt).prefix(2).last, "model: claude-opus-4 · retired")
        expectEqual(titles(h, prompt).count, 4)
        try press(h, prompt, "Run")
        expectEqual(runner.ran.count, 0)
    },
    test("⇧↩ makes another prompt beside it, on the same skill") {
        let h = try promptHarness(), it = h.skill(), prompt = h.prompt("a", at: CGPoint(x: 700, y: 0))
        let registry = h.editor.registry
        h.editor.transact("Join") { _ = $0.join(prompt, to: it.skill, by: registry) }
        h.editor.selection = prompt
        h.hold(.shift)
        h.key("\r")
        let made = try require(h.editor.editingShapeID)
        expect(made != prompt)
        expectEqual(h.editor.skills(triedBy: made).first, it.skill)
    },
    test("a card let go on a row goes in it, and on the words as an @ where the caret would be; a skill doesn't go in") {
        let h = try promptHarness(), prompt = h.prompt("Write {{a}} now", at: CGPoint(x: 0, y: 0)), card = h.memo("x", "C", at: CGPoint(x: 600, y: 300))
        let row = try require(h.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("a:") })
        h.editor.selection = nil
        h.press(at: CGPoint(x: 610, y: 310))
        h.drag(to: CGPoint(x: row.rect.midX, y: row.rect.midY))
        expectEqual(h.editor.hintedShapeID, prompt)
        expect(h.editor.hintedPart != nil, "the row it would go in is lit")
        h.release()
        expectEqual(props(h, prompt)?.values(of: "a").map(\.card), [card])
        expectEqual(h.editor.document[card]?.box?.origin, CGPoint(x: 600, y: 300), "and it stays where it was")
        h.press(at: CGPoint(x: 610, y: 310))
        h.drag(to: CGPoint(x: 340, y: 20))
        h.release()
        expectEqual(props(h, prompt)?.text.plainText(), "Write {{a}} now {{C}}", "a note goes in by its name")
        expectEqual(props(h, prompt)?.values(of: "C").map(\.card), [card])
    },
    test("its words are typed in place: a blank renamed keeps its cards, and the names there are offered after {{") {
        let h = try promptHarness(), card = h.memo("x", "C", at: CGPoint(x: 600, y: 300)), prompt = h.prompt("{{change}}", at: .zero)
        h.editor.transact("Fill") { _ = $0.put(card, called: "C", in: prompt, at: "change") }
        let typing = try Typing(h, prompt)
        typing.text.setSelectedRange(NSRange(location: 8, length: 0))
        typing.type("s")
        expectEqual(props(h, prompt)?.names, ["changes"])
        expectEqual(props(h, prompt)?.values(of: "changes").map(\.card), [card])
        typing.text.setSelectedRange(NSRange(location: 2, length: 7))
        typing.text.insertText("", replacementRange: NSRange(location: 2, length: 7))
        typing.type("delta")
        expectEqual(props(h, prompt)?.values(of: "delta").map(\.card), [card])
        typing.text.setSelectedRange(NSRange(location: (typing.text.string as NSString).length, length: 0))
        typing.type(" {{d")
        typing.text.keyDown(with: try require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: typing.window.windowNumber,
                                                                context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)))
        expectEqual(props(h, prompt)?.text.plainText(), "{{delta}} {{delta}}")
    },
    test("Escape ends the typing") {
        let h = try promptHarness(), prompt = h.prompt("Hi", at: .zero), typing = try Typing(h, prompt)
        typing.type(" there")
        typing.press("\u{1b}", 53)
        expectEqual(h.editor.editingShapeID, nil)
        expectEqual(props(h, prompt)?.text.plainText(), "Hi there")
    },
    test("Tab out of the words reaches the first row, and ⌘↩ while typing runs") {
        let h = try promptHarness(), runner = try Runner(h), prompt = h.prompt("Hi", at: .zero)
        var typing = try Typing(h, prompt)
        typing.text.doCommand(by: #selector(NSResponder.insertTab(_:)))
        expectEqual(h.editor.editingShapeID, nil)
        expectEqual(h.editor.focusedPart?.title, "skill: none")
        typing = try Typing(h, prompt)
        typing.text.onCommit?()
        expectEqual(runner.ran, [[prompt]])
        expectEqual(h.editor.editingShapeID, nil)
    },
    test("a row's list takes cards in and out without closing, and offers neither itself nor what has no words") {
        let h = try promptHarness(), card = h.memo("x", "Keep the zoom", at: CGPoint(x: 600, y: 300)), it = h.skill("commit-message", at: CGRect(x: 0, y: 700, width: 520, height: 400))
        let prompt = h.prompt("{{a}}", at: .zero)
        try press(h, prompt, "a:")
        let (field, window) = try listField(h)
        field.insertText("Keep", replacementRange: NSRange(location: NSNotFound, length: 0))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(props(h, prompt)?.values(of: "a").map(\.card), [card])
        expect(h.editor.card != nil, "the list stays for more")
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(props(h, prompt)?.values(of: "a").count, 0, "picked again, it's taken out")
        _ = it
        field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        expectEqual(h.editor.card?.id, nil)
        window.close()
    },
    test("the token count turns it over to what's sent, a row each with its tokens, opened to be read, with Claude Code's own line where that's the sign-in") {
        for method in [SignInMethod.apiKey, .claudeCode] {
            let desk = try Desk(), h = desk.h, it = h.skill(saying: "# Commit messages\nSay why.\n"), prompt = h.prompt("Write it", at: CGPoint(x: 700, y: 0))
            desk.model.signedIn = method
            NotificationCenter.default.post(name: .languageModelSignInDidChange, object: nil)
            h.file("examples.md", "An example", in: it.skill, at: CGPoint(x: 24, y: 160))
            desk.join(prompt, to: it.skill)
            _ = titles(h, prompt)
            desk.settle()
            try press(h, prompt, "about")
            expectEqual(titles(h, prompt).filter { $0.contains("example") }, [], "a file it can read is only listed: \(titles(h, prompt))")
            let sent = try require(titles(h, prompt).first { $0.contains("commit-message") })
            let closed = try require(h.editor.shapeContext.frame(of: prompt)).height
            try press(h, prompt, sent)
            expect(try require(h.editor.shapeContext.frame(of: prompt)).height > closed, "its words show under it")
            let said = h.editor.accessibleDescription(of: prompt)?.value ?? ""
            for part in ["What’s sent", "loaded commit-message", "you Write it", "unread examples.md"] { expect(said.contains(part), "\(part) is in “\(said)”") }
            expectEqual(said.contains("added by Claude Code"), method == .claudeCode)
        }
    },
    test("a locked one is run and read, and nothing of it is changed") {
        let h = try promptHarness(), runner = try Runner(h), prompt = h.prompt("a", at: .zero)
        h.editor.transact("Lock") { $0.update(prompt) { $0[Frozen.self] = true } }
        try press(h, prompt, "model")
        expect(h.editor.menuToPopUp == nil)
        try press(h, prompt, "Run")
        expectEqual(runner.ran, [[prompt]])
    },
    test("Find finds its words once") {
        let h = try promptHarness()
        h.prompt("Keep the zoom", at: .zero)
        let find = try require(h.editor.find)
        find.open()
        find.query = "zoom"
        while find.isIndexing { h.wait(0) }
        _ = try awaitResult { await find.settled() }
        expectEqual(find.results.map(\.hitCount), [1])
    },
    test("a section Find holds open over the file under it is drawn and pressed there, until Find is closed") {
        let h = try promptHarness(), it = h.skill()
        let lines = (1...24).map { "Say what changed (\($0))." }.joined(separator: "\n")
        let long = h.file("notes.md", "Read it.\n\n## Subject\n\n\(lines)\n\n## Trailers\n\n\(lines)\nThe zebra crossing.\n", in: it.skill, at: CGPoint(x: 24, y: 60))
        let under = h.file("examples.md", "# Good\n\nKeep it.\n", in: it.skill, at: CGPoint(x: 24, y: 360))
        let find = try require(h.editor.find)
        find.open()
        find.query = "zebra crossing"
        while find.isIndexing { h.wait(0) }
        _ = try awaitResult { await find.settled() }
        h.wait(1)
        let open = try require(h.editor.shapeContext.frame(of: long)), below = try require(h.editor.shapeContext.frame(of: under))
        let both = open.intersection(below)
        expect(!both.isEmpty, "the section held open reaches the file under it: \(open) \(below)")
        h.click(at: CGPoint(x: both.midX, y: both.midY))
        expectEqual(h.editor.selection, long)
        find.close()
        h.wait(1)
        h.editor.selection = nil
        h.click(at: CGPoint(x: both.midX, y: both.midY))
        expectEqual(h.editor.selection, under)
    },
    test("its menu runs it, fills each blank and opens each row, and VoiceOver hears its words") {
        let h = try promptHarness(), prompt = h.prompt("{{a}}", at: .zero)
        let items = try require(h.secondaryClick(at: CGPoint(x: 20, y: 20))).items.map(\.title)
        for item in ["Run", "Fill a…", "Skill…", "Model…", "Effort…", "Turn Over", "New Prompt Beside"] {
            expect(items.contains(item), "\(item) is in \(items)")
        }
        expectEqual(h.editor.accessibleDescription(of: prompt)?.value, "{{a}}")
    },
    test("kit off, a prompt that's there still draws its rows and runs") {
        let h = try promptHarness(on: false), runner = try Runner(h), prompt = h.prompt("a", at: .zero)
        try press(h, prompt, "Run")
        expectEqual(runner.ran, [[prompt]])
    },
    test("another beside one is one step, on the same skill, from its typing too; with the kit off ⇧↩ there is a new line") {
        for on in [true, false] {
            let h = try promptHarness(on: on), it = h.skill(), prompt = h.prompt("a", at: CGPoint(x: 700, y: 0)), registry = h.editor.registry
            h.editor.transact("Join") { _ = $0.join(prompt, to: it.skill, by: registry) }
            let typing = try Typing(h, prompt), count = h.editor.document.shapes.count
            typing.press("\r", 36, .shift)
            guard on else {
                expectEqual(h.editor.editingShapeID, prompt)
                expectEqual(props(h, prompt)?.text.plainText(), "a\n")
                continue
            }
            let made = try require(h.editor.editingShapeID)
            expect(made != prompt)
            expectEqual(h.editor.skills(triedBy: made).first, it.skill)
            h.editor.endEditing()
            h.editor.undo()
            expectEqual(h.editor.document.shapes.count, count)
        }
    },
    test("a blank renamed in each place it's used keeps its cards; one taken out and another typed there later doesn't get them") {
        let h = try promptHarness(), card = h.memo("x", "C", at: CGPoint(x: 600, y: 300)), prompt = h.prompt("{{a}} or {{a}}", at: .zero)
        h.editor.transact("Fill") { _ = $0.put(card, called: "C", in: prompt, at: "a") }
        let typing = try Typing(h, prompt)
        for place in [3, 13] {
            typing.text.setSelectedRange(NSRange(location: place, length: 0))
            typing.type("b")
        }
        expectEqual(props(h, prompt)?.text.plainText(), "{{ab}} or {{ab}}")
        expectEqual(props(h, prompt)?.values(of: "ab").map(\.card), [card])
        typing.text.insertText("", replacementRange: NSRange(location: 0, length: (typing.text.string as NSString).length))
        typing.type("{{z}} {{ab}}")
        expectEqual(props(h, prompt)?.values(of: "z").count, 0)
        expectEqual(props(h, prompt)?.values(of: "ab").map(\.card), [card], "typed again, it has what it had")
    },
    test("a blank's tint starts at the words' margin, and is clear of what's after it and of the line over it, typed in or at rest") {
        let h = try promptHarness(), prompt = h.prompt("{{one}}.\n{{two}}.", at: .zero)
        let rep = renderBitmap(h.editor, size: CGSize(width: 400, height: 80), scale: 2), left = PromptStyle.padding * 2
        /// The columns with a tint on a row of pixels: what isn't gray.
        func tinted(_ y: Int) -> [Int] {
            (Int(left) - 10..<200).filter { x in rep.colorAt(x: x, y: y).map { max($0.redComponent, $0.greenComponent, $0.blueComponent) - min($0.redComponent, $0.greenComponent, $0.blueComponent) > 0.08 } == true }
        }
        let rows = (8..<100).filter { !tinted($0).isEmpty }, gaps = zip(rows, rows.dropFirst()).filter { $1 - $0 > 1 }
        expectEqual(gaps.count, 1, "a line's is clear of the next's")
        let middle = tinted(rows[rows.count / 4]), words = ("{{one}}" as NSString).size(withAttributes: [.font: PromptStyle.font]).width * 2
        expect(CGFloat(middle.first ?? 0) >= left, "at the margin")
        expect(CGFloat(middle.last ?? 0) <= left + words + 1, "clear of the full stop")
        let typing = try Typing(h, prompt), typed = typing.text.highlights.flatMap(typing.text.frames)
        expectEqual(typed.map { $0.minX - typing.text.textContainerOrigin.x }, [0, 0])
        expectEqual(typed.map(\.height), [16, 16])
        let first = try require(rows.first), box = try require(h.editor.editingFrame)
        expectClose(CGFloat(first) / 2, box.minY + typing.text.frame.minY + typed[0].minY, within: 0.5)
        expect(CGFloat(rows.count) == (typed[0].height + typed[1].height) * 2, "as at rest")
    },
    test("a blank renamed after words were typed before it keeps its cards") {
        let h = try promptHarness(), card = h.memo("x", "C", at: CGPoint(x: 600, y: 300)), prompt = h.prompt("{{a}}", at: .zero)
        h.editor.transact("Fill") { _ = $0.put(card, called: "C", in: prompt, at: "a") }
        let typing = try Typing(h, prompt)
        typing.text.insertText("", replacementRange: NSRange(location: 2, length: 1))
        typing.text.setSelectedRange(NSRange(location: 0, length: 0))
        typing.type("For ")
        typing.text.setSelectedRange(NSRange(location: 6, length: 0))
        typing.type("b")
        expectEqual(props(h, prompt)?.text.plainText(), "For {{b}}")
        expectEqual(props(h, prompt)?.values(of: "b").map(\.card), [card])
    },
    test("typed past what the card shows at rest, it grows, and is cut again once the typing ends") {
        let h = try promptHarness(), prompt = h.prompt(MentionText([.text(String(repeating: "line\n", count: 60))]), at: .zero)
        let rest = try require(h.editor.shapeContext.frame(of: prompt)).height
        let typing = try Typing(h, prompt)
        expect(try require(h.editor.editingFrame).height >= 61 * 18)
        _ = typing
        h.editor.endEditing()
        expectEqual(try require(h.editor.shapeContext.frame(of: prompt)).height, rest)
    },
    test("Return on an empty row opens its list, and an @ typed in its field isn't part of a name") {
        let h = try promptHarness(), card = h.memo("x", "Zoom", at: CGPoint(x: 600, y: 300)), prompt = h.prompt("{{a}}", at: .zero)
        h.editor.focusPart("blank:a", of: prompt)
        h.key("\r")
        let (field, window) = try listField(h)
        field.insertText("@Zo", replacementRange: NSRange(location: NSNotFound, length: 0))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(props(h, prompt)?.values(of: "a").map(\.card), [card])
        window.close()
    },
    test("@ on an empty row opens its list; on a filled one it does nothing") {
        let h = try promptHarness(), card = h.memo("x", "Zoom", at: CGPoint(x: 600, y: 300)), prompt = h.prompt("{{a}}", at: .zero)
        h.editor.focusPart("blank:a", of: prompt)
        expect(h.key("@"))
        let (field, window) = try listField(h)
        expectEqual(field.string, "")
        field.insertText("Zo", replacementRange: NSRange(location: NSNotFound, length: 0))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(props(h, prompt)?.values(of: "a").map(\.card), [card])
        window.close()
        h.editor.closeCard()
        h.editor.selection = prompt
        h.editor.focusPart("blank:a", of: prompt)
        h.key("@")
        expect(h.editor.editingShapeID == nil && h.editor.card == nil)
    },
    test("cards dragged with the arrow between them go in without it, and what has no words is refused, in words that go with the drag") {
        let h = try promptHarness(), a = h.memo("x", "A", at: CGPoint(x: 600, y: 300)), b = h.memo("y", "B", at: CGPoint(x: 600, y: 500)), prompt = h.prompt("{{a}}", at: .zero)
        var link = ShapeRecord(Link())
        (link.props.from, link.props.to) = (a, b)
        h.editor.transact { $0.insert(link) }
        let row = try require(h.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("a:") }).rect
        h.editor.selectedShapeIDs = [a, b, link.id]
        h.press(at: CGPoint(x: 610, y: 310))
        h.drag(to: CGPoint(x: row.midX, y: row.midY))
        h.release()
        expectEqual(props(h, prompt)?.values(of: "a").map(\.card), [a, b])
        let it = h.skill("s", at: CGRect(x: 0, y: 900, width: 520, height: 400)), picture = h.asset("a.png", FileAsset(bytes: Data([0x89, 0x50, 0, 1])), in: it, at: CGPoint(x: 24, y: 940))
        let notes = try require(h.editor.cardNotes)
        h.editor.camera.origin = CGPoint(x: 0, y: 400)
        h.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.frame.origin = CGPoint(x: 560, y: 940) } }
        h.press(at: CGPoint(x: 40, y: 560))
        h.drag(to: CGPoint(x: 700, y: 560))
        expectEqual(notes.drawn().count, 1)
        h.wait(500)
        expectEqual(notes.drawn().count, 1, "while the drag is on")
        h.editor.cancel()
        h.wait(500)
        expectEqual(notes.drawn().count, 0)
        _ = picture
    },
    test("Run says what's in the way: the keys go to a card that's gone or a retired model, and one in the words is named under the card") {
        let h = try promptHarness(), runner = try Runner(h), cards = (0..<3).map { h.memo("x", "C\($0)", at: CGPoint(x: 400 * Double($0 + 1), y: 0)) }
        let prompt = h.prompt("{{a}}", at: .zero), other = h.prompt("b", at: CGPoint(x: 0, y: 500))
        h.editor.transact("Fill") { for card in cards { _ = $0.put(card, called: "C", in: prompt, at: "a") } }
        h.editor.transact("Delete") { $0.delete([cards[1]]) }
        expectEqual(titles(h, prompt).first, "a: 3 cards · 1 gone")
        try press(h, prompt, "Run")
        expectEqual(h.editor.focusedPart?.title, "a: 3 cards · 1 gone")
        let named = h.prompt(MentionText([.text("As "), .mention(PartAddress(other), label: "b")]), at: CGPoint(x: 0, y: 900))
        try press(h, named, "Run")
        expectEqual(try require(h.editor.cardNotes).drawn().count, 1)
        h.wait(5_000)
        expectEqual(try require(h.editor.cardNotes).drawn().count, 0)
        expectEqual(runner.ran.count, 0)
    },
    test("the row of the blank the caret is in is lit while it's typed, and no longer once the typing ends") {
        let h = try promptHarness(), prompt = h.prompt("Say {{a}} then", at: .zero)
        @MainActor func shot() throws -> Data { try require(renderBitmap(h.editor, size: CGSize(width: 400, height: 260)).tiffRepresentation) }
        let typing = try Typing(h, prompt), plain = try shot()
        typing.text.setSelectedRange(NSRange(location: 7, length: 0))
        expect(try shot() != plain)
        typing.text.setSelectedRange(NSRange(location: 14, length: 0))
        expect(try shot() == plain)
        typing.text.setSelectedRange(NSRange(location: 7, length: 0))
        h.editor.endEditing()
        let rest = try shot()
        expect(h.editor.beginEditing(prompt))
        h.editor.endEditing()
        expect(try shot() == rest)
    },
    test("each thing done to one is a step that ⌘Z takes back and ⇧⌘Z does again") {
        let h = try promptHarness(), it = h.skill(), card = h.memo("x", "C", at: CGPoint(x: 700, y: 500)), prompt = h.prompt("{{a}} b", at: CGPoint(x: 700, y: 0))
        h.editor.selectedShapeIDs = [prompt]
        @MainActor func state() -> [String] { [props(h, prompt).map { "\($0)" } ?? "none", "\(String(describing: h.editor.skills(triedBy: prompt).first))"] + titles(h, prompt) }
        var states = [state()]
        @MainActor func did(_ what: String, _ body: @MainActor () throws -> Void) throws {
            let steps = h.editor.undoHistory.undoName
            try body()
            expect(state() != states.last, what + " after \(steps ?? "nothing")")
            states.append(state())
        }
        try did("skill") { try press(h, prompt, "skill"); try tick(h, "commit-message") }
        try did("model") { try press(h, prompt, "model"); try choose(h, "claude-opus-5-6") }
        try did("effort") { try press(h, prompt, "effort"); try choose(h, "high") }
        try did("fill") {
            let row = try require(h.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("a:") }).rect
            h.press(at: CGPoint(x: 710, y: 510))
            h.drag(to: CGPoint(x: row.midX, y: row.midY))
            h.release()
        }
        try did("take out") {
            h.editor.selectedShapeIDs = [prompt]
            try press(h, prompt, "a:")
            let (field, window) = try listField(h)
            field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            window.close()
        }
        try did("delete") { h.editor.transact("Delete") { $0.delete([prompt]) } }
        for state0 in states.dropLast().reversed() {
            h.editor.undo()
            expectEqual(state(), state0)
        }
        for state0 in states.dropFirst() {
            h.editor.redo()
            expectEqual(state(), state0)
        }
        _ = (it, card)
    },
    test("deleted by an agent while its list or its words are open, or locked with the list open, nothing breaks and nothing is written") {
        for open in ["a:"] {
            let h = try promptHarness(), prompt = h.prompt("{{a}}", at: .zero)
            _ = h.memo("x", "C", at: CGPoint(x: 700, y: 500))
            try press(h, prompt, open)
            h.editor.transact("Delete") { $0.byAgent = true; $0.delete([prompt]) }
            expectEqual(h.editor.card?.id, nil)
        }
        let h = try promptHarness(), prompt = h.prompt("{{a}}", at: .zero), typing = try Typing(h, prompt)
        h.editor.transact("Delete") { $0.byAgent = true; $0.delete([prompt]) }
        expectEqual(h.editor.editingShapeID, nil)
        typing.type("more")
        expectEqual(props(h, prompt), nil)
        h.editor.undo()
        expectEqual(props(h, prompt)?.text.plainText(), "{{a}}")
        _ = h.memo("x", "C", at: CGPoint(x: 700, y: 500))
        try press(h, prompt, "a:")
        let (field, window) = try listField(h)
        h.editor.transact("Lock") { $0.update(prompt) { $0[Frozen.self] = true } }
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(props(h, prompt)?.values(of: "a").count, 0)
        window.close()
    },
    test("another board shown while its list is open closes it, and one on a board not shown says what it sends") {
        let h = try promptHarness(), prompt = h.prompt("{{a}} b", at: .zero), home = h.editor.board
        try press(h, prompt, "a:")
        let pocket = ShapeRecord(Pocket(CGRect(x: 900, y: 0, width: 200, height: 200)))
        h.editor.transact { $0.insert(pocket) }
        expect(h.enter(pocket.id))
        expectEqual(h.editor.card?.id, nil)
        expectEqual(try require(h.editor.promptParts?.prompt?.request(of: prompt, at: nil)).obstacles, [.needed(blank: "a")])
        h.editor.showBoard(home)
        expectEqual(titles(h, prompt).first, "a: drop a card, or @")
    },
    test("names in emoji and right to left are rows, filled, read and walked as any") {
        let h = try promptHarness(), card = h.memo("x", "\u{05E9}\u{05DC}\u{05D5}\u{05DD} \u{1F469}\u{200D}\u{1F4BB}", at: CGPoint(x: 700, y: 500)), prompt = h.prompt("{{\u{1F469}\u{200D}\u{1F4BB}}} {{\u{05E9}\u{05DC}\u{05D5}\u{05DD}}}", at: .zero)
        h.editor.transact("Fill") { _ = $0.put(card, called: "C", in: prompt, at: nil) }
        expectEqual(titles(h, prompt).prefix(2), ["\u{1F469}\u{200D}\u{1F4BB}: x, from \u{05E9}\u{05DC}\u{05D5}\u{05DD} \u{1F469}\u{200D}\u{1F4BB}, note", "\u{05E9}\u{05DC}\u{05D5}\u{05DD}: drop a card, or @"])
        h.editor.focusPart("blank:\u{1F469}\u{200D}\u{1F4BB}", of: prompt)
        h.key("\t")
        expectEqual(h.editor.focusedPart?.title, "\u{05E9}\u{05DC}\u{05D5}\u{05DD}: drop a card, or @")
        h.hold(.shift)
        h.key("\t")
        expect(h.editor.focusedPart?.title.hasPrefix("\u{1F469}\u{200D}\u{1F4BB}") == true)
    },
    test("several selected, the menu runs them and opens nothing of one of them") {
        let h = try promptHarness(), a = h.prompt("a", at: .zero), b = h.prompt("b", at: CGPoint(x: 600, y: 0))
        h.editor.selectedShapeIDs = [a, b]
        let items = try require(h.secondaryClick(at: CGPoint(x: 20, y: 60))).items.map(\.title)
        expect(items.contains("Run"))
        expect(!items.contains("Model…"))
    },
    test("signed in another way, the models and what's added are that way's") {
        let h = try promptHarness(), prompt = h.prompt("a", at: .zero)
        try listed(h, h.retired(prompt))
        let model = try require(h.editor.languageModel as? ScriptedLanguageModel)
        model.models = .shipped
        NotificationCenter.default.post(name: .languageModelSignInDidChange, object: nil)
        expect(spinRunLoop { !h.editor.shapeParts(of: prompt).contains { $0.title.hasSuffix("· retired") } })
    },
])

extension EditorHarness {
    /// A prompt on a model there isn't any more.
    fileprivate func retired(_ prompt: ShapeID) -> ShapeID {
        editor.transact("Model") { $0.update(prompt, as: PromptCard.self) { $0.props.models = ["claude-opus-4"] } }
        return prompt
    }
}
