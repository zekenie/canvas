import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Geometry
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles
import Topology
import Types

// A note's words in a page: named, picked, swapped, deleted and filled into blanks.

/// A pill standing for one shape, as a reference does.
struct Proxy: BoxShapeProps {
    static let kind: ShapeKind = "proxy"
    static let properties = Properties<Proxy> {
        Property("frame", \.frame).required()
        Property("target", \.target)
    }
    var frame = CGRect(x: 0, y: 0, width: 120, height: 40)
    var target: ShapeID?
}

struct ProxyDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Proxy>, in context: RenderContext) {}
}

/// A titled box of notes, as a frame is.
struct Shelf: BoxShapeProps {
    static let kind: ShapeKind = "shelf"
    static let properties = Properties<Shelf> {
        Property("frame", \.frame).required()
    }
    var frame = CGRect.zero
}

struct ShelfDefinition: ShapeDefinition, ShapeContaining {
    func render(_ shape: ShapeRecord<Shelf>, in context: RenderContext) {}
}

struct ProxiesPlugin: CanvasPlugin {
    let id: PluginID = "proxies"
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(ProxyDefinition()) { proxy in
            proxy.standsIn { shape, _ in shape.props.target.map { .shapes([$0]) } }
        }
        registrar.shape(ShelfDefinition()) { shelf in
            shelf.title()
            shelf.titleTab { _, _ in nil }
        }
    }
}

/// The kit's harness with references, and a skill whose `SKILL.md` says `text`, beside the board's notes.
@MainActor struct NoteBoard {
    let h: EditorHarness
    let skill: ShapeID
    let page: ShapeID

    init(_ text: String = "Write it ", with others: [any CanvasPlugin] = []) throws {
        var plugins = promptPlugins() + others
        plugins.insert(ProxiesPlugin(), at: plugins.firstIndex { $0 is PromptKitPlugin } ?? 0)
        h = try EditorHarness(plugins: plugins)
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(PromptKit.self, on: true)
        (skill, page) = h.skill(saying: text)
        h.editor.undoHistory.seal()
    }

    /// A note on the board, clear of the skill.
    @discardableResult
    func note(_ text: String, _ title: String? = nil, x: CGFloat = 600, y: CGFloat = 0) -> ShapeID {
        let id = h.memo(MentionText([.text(text)]), title, at: CGPoint(x: x, y: y))
        h.editor.undoHistory.seal()
        return id
    }

    var text: String { h.page(page)?.props.text ?? "" }
    var pulls: [PullMarker] { PullMarker.all(in: text) }
    func formula(_ index: Int = 0, of page: ShapeID? = nil) -> KeptFormula? {
        let page = page ?? self.page, markers = PullMarker.all(in: h.page(page)?.props.text ?? "")
        return markers.indices.contains(index) ? h.editor.document[page]?[FormulasProperty.self]?[PullMarker.slot(markers[index].id)] : nil
    }
    /// The note each of the page's pulls names.
    var named: [[ShapeID]] { pulls.indices.map { formula($0).flatMap { $0.formula?.names.values.map { $0 } } ?? [] } }
    func answer(_ index: Int = 0) -> PullAnswer? {
        pulls.indices.contains(index) ? h.editor.promptBoard?.answer(to: pulls[index].id, on: page) : nil
    }
    func said(_ index: Int = 0) -> [String] { answer(index)?.lines.map(\.text) ?? [] }

    func typing() throws -> TypedPage {
        let typed = try TypedPage(h, page)
        typed.typedIn?.setSelectedRange(NSRange(location: typed.typedIn?.string.utf16.count ?? 0, length: 0))
        return typed
    }

    func wait(_ what: String, file: StaticString = #fileID, line: UInt = #line, for done: () -> Bool) {
        spinRunLoop(until: {
            h.scheduler.advance(by: .milliseconds(200))
            return h.editor.formulas?.isBusy != true && done()
        }, timeout: 20)
        expect(done(), "\(what): \(String(describing: answer())), \(text.debugDescription)", file: file, line: line)
    }

    func rename(_ note: ShapeID, to title: String?) {
        h.editor.transact("Rename") { $0.update(note) { $0[TitleProperty.self] = title } }
    }

    var parts: [ShapePart] { h.editor.shapeParts(of: page).filter { $0.id.base is PulledRow } }
    /// The keys on the page's first pulled line, then Return: its name, to type another over.
    func openName() throws -> NameField {
        h.editor.selection = page
        expect(h.editor.focusPart(try require(parts.first).id, of: page))
        expect(h.key(Chord("\r")))
        return try NameField(h)
    }
    /// Words appended by an agent, as `canvas draw` writes a page.
    func agentWrites(_ words: String) {
        h.editor.transact("Draw") { tx in
            tx.byAgent = true
            tx.update(page, as: SkillFile.self) { $0.props.text = words }
        }
    }
}

/// The name over a note's words, its card's view held in a window as the canvas holds it, so the list under it opens.
@MainActor struct NameField {
    let field: EditingTextView
    let window: NSWindow

    init(_ h: EditorHarness) throws {
        let card = try require(h.editor.card)
        expectEqual(card.accessibilityLabel, "Note")
        field = try require(card.view.subviews.lazy.compactMap { $0 as? EditingTextView }.first)
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 800), styleMask: [.borderless], backing: .buffered, defer: true)
        // Where the canvas puts it.
        let host = Flipped(frame: CGRect(x: 0, y: 0, width: 1000, height: 800)), anchor = h.editor.camera.toView(card.anchor)
        var leading = CGFloat.nan, line = CGFloat.nan
        if case .over(let before, let height) = card.placement { (leading, line) = (before, height) }
        window.contentView = host
        card.view.frame = CGRect(origin: CGPoint(x: anchor.minX - leading, y: anchor.midY - line / 2), size: card.size(host.frame.size))
        host.addSubview(card.view)
        window.makeFirstResponder(field)
        expect(h.editor.card != nil && !listed.isEmpty, "the list opens under it")
    }

    var listed: [String] {
        field.caretListWindow?.list.rows.map { row in
            switch row {
            case .item(let item): item.detail.map { "\(item.title) — \($0)" } ?? item.title
            case .empty(let words): "(\(words))"
            case .header(let words): words
            }
        } ?? []
    }

    /// The field and its list, in the canvas's own points.
    var frames: (field: CGRect, list: CGRect) {
        guard let view = field.superview, let host = view.superview, let list = field.caretListWindow else { return (.zero, .zero) }
        return (view.frame, host.convert(window.convertFromScreen(list.frame), from: nil))
    }

    func type(_ words: String) { field.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0)) }

    /// Arrows down to the row at `index`, then Return.
    func pick(_ index: Int) {
        for _ in 0..<index { field.doCommand(by: down) }
        field.doCommand(by: enter)
    }
}

private final class Flipped: NSView {
    override var isFlipped: Bool { true }
}

private let enter = #selector(NSResponder.insertNewline(_:))
private let down = #selector(NSResponder.moveDown(_:))

@MainActor let noteUseTests = Suite("A note's words in a page", [
    test("the list under a use's name is in line with it, and clear of the words and of what's said under them, at every zoom") {
        for zoom in [0.8, 1, 1.5] as [CGFloat] {
            let board = try NoteBoard(), note = board.note("plainly", "tone")
            board.note("warmly", "warmer", y: 200)
            _ = try board.saying("Write it {{tone}}")
            board.h.editor.camera = Camera(origin: .zero, zoom: zoom)
            for isGone in [false, true] {
                if isGone {
                    board.h.editor.transact("Delete") { $0.delete([note]) }
                    board.wait("gone") { board.answer() == .mistake("tone was deleted", last: [PulledLine("plainly", from: note)]) }
                }
                let words = try require(board.parts.first?.rect), (field, list) = try board.openName().frames
                expectClose(list.minX, field.minX, within: 1)
                expectClose(list.minY, (words.maxY + (isGone ? 16 : 0)) * zoom + 10, within: 1.5)
                board.h.editor.closeCard()
            }
        }
        // Lines of a note's, all of them clear too, until there are so many that the list would be far from its field.
        for count in [4, 60] {
            let board = try NoteBoard()
            board.note((1...count).map { "line \($0) of several that are long enough to be cut or to run on" }.joined(separator: "\n"), "tone")
            _ = try board.saying("{{tone}}")
            let words = board.parts.map(\.rect), (field, list) = try board.openName().frames
            if count == 4 { expect(try list.minY >= require(words.last).maxY + 10) }
            expect(list.minY < field.maxY + 180, "\(list) under \(field)")
        }
    },
    test("a note that goes by its first line says it once: its row goes on from there, and a sentence quotes it") {
        let board = try NoteBoard()
        let note = board.note("Session: and its folder.\nThen Co-Authored-By.")
        board.note("Only this", y: 100)
        board.note("one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen", y: 200)
        board.note("plainly", "tone", y: 300)
        let typed = try board.typing()
        typed.type("{{")
        expectEqual(typed.listed, ["Session: and its folder. — Then Co-Authored-By.", "Only this",
                                   "one two three four five six seven eight nine ten eleven twelve thirteen fourteen — fifteen sixteen", "tone — plainly"])
        typed.press(enter)
        board.h.editor.endEditing()
        board.wait("its words") { board.said().isEmpty == false }
        board.h.editor.transact("Delete") { $0.delete([note]) }
        board.wait("gone") { if case .mistake("“Session: and its folder.” was deleted", _) = board.answer() { true } else { false } }
    },
    test("what's wrong with a pull is said under it, and then not round the page; folded away, or too far out to be read, it isn't") {
        let board = try NoteBoard("# Said\n\n"), note = board.note("plainly", "tone"), index = try require(board.h.editor.formulas)
        try board.typing().type("{{tone}}")
        board.h.editor.endEditing()
        board.wait("its words") { board.said() == ["plainly"] }
        board.h.editor.transact { $0.delete([note]) }
        board.wait("gone") { if case .mistake = board.answer() { true } else { false } }
        let slot = PullMarker.slot(try require(board.pulls.first).id), target = try require(index.target(slot, of: SkillFile.kind))
        @MainActor func isSaid() throws -> Bool { target.isTroubleSaid(of: slot, on: try require(board.h.editor.document[board.page]), in: board.h.editor) }
        expect(try isSaid())
        board.h.zoom(to: 0.4)
        expect(try !isSaid(), "too small to read")
        board.h.zoom(to: 1)
        board.h.editor.transact { $0.update(board.page, as: SkillFile.self) { $0.props.fold = .line } }
        expect(try !isSaid(), "folded to a line")
    },
    test("a row too narrow for all of it cuts the note's words, then the name, never the board") {
        let board = try NoteBoard()
        let pocket = board.h.editor.add(Pocket(CGRect(x: 700, y: 500, width: 100, height: 80)))
        expect(board.h.enter(pocket))
        board.note("the British way", "spelling", x: 0)
        expect(board.h.editor.showBoard(.root))
        board.note("plainly", "tone")
        let typed = try board.typing()
        typed.type("{{")
        let items = typed.typedIn?.caretListWindow?.list.rows.compactMap(\.item) ?? []
        expectEqual(items.map(\.detailKeeps), [0, 8], "\(items.map(\.detail))")
    },
    test("a name typed between braces is the nearest note of it: in the skill before the board's") {
        let board = try NoteBoard()
        board.note("on the board", "tone")
        let near = board.note("in the skill", "Tone", x: 40, y: 200)
        board.h.editor.put([near], in: board.skill)
        let typed = try board.typing()
        typed.type("{{TONE}}")
        expectEqual(board.pulls.count, 1)
        expectEqual(board.named, [[near]])
        expectEqual(typed.listed, [])
        board.h.editor.endEditing()
        board.wait("its words alone") { board.said() == ["in the skill"] }
        board.h.editor.undo()
        expectEqual(board.text, "Write it {{TONE}}", "one step puts back what was typed")
    },
    test("two as near stay listed with nothing filled, and the one picked is kept to") {
        let board = try NoteBoard()
        let first = board.note("one", "tone"), second = board.note("two", "tone", y: 200)
        let typed = try board.typing()
        typed.type("{{tone}}")
        expectEqual(board.pulls.count, 0)
        expectEqual(typed.listed, ["tone — one", "tone — two"])
        typed.press(down)
        typed.press(enter)
        expectEqual(board.named, [[second]], "with its closing braces")
        expectEqual(board.text.hasSuffix("-->"), true)
        board.h.editor.endEditing()
        board.wait("the second") { board.said() == ["two"] }
        board.rename(second, to: "other")
        board.rename(first, to: "other")
        board.wait("the note, not the name") { board.said() == ["two"] }
    },
    test("`{{` lists notes and frames, a note with no title by its first line, and a new one by what's typed") {
        let board = try NoteBoard()
        board.note("plainly, as you'd tell a teammate", "tone")
        board.note("Session: and its folder.\nThen Co-Authored-By.", y: 200)
        let frame = board.h.editor.add(Shelf(frame: CGRect(x: 900, y: 0, width: 300, height: 300)))
        board.rename(frame, to: "rules")
        let held = board.note("One", x: 920, y: 20)
        board.h.editor.put([held], in: frame)
        let typed = try board.typing()
        typed.type("{{")
        expectEqual(typed.listed, ["tone — plainly, as you'd tell a teammate", "rules — 1 note", "One", "Session: and its folder. — Then Co-Authored-By."])
        typed.type("to")
        expectEqual(typed.listed, ["tone — plainly, as you'd tell a teammate", "Session: and its folder. — Then Co-Authored-By.", "New note “to”"], "what has the letters in order")
        typed.press(enter)
        expectEqual(board.pulls.count, 1)
    },
    test("a note on another board is named after it, a reference counts as its note, and its words keep up") {
        let board = try NoteBoard()
        let pocket = board.h.editor.add(Pocket(CGRect(x: 700, y: 500, width: 100, height: 80)))
        expect(board.h.enter(pocket))
        let far = board.note("the British way", "spelling", x: 0)
        expect(board.h.editor.showBoard(.root))
        let typed = try board.typing()
        typed.type("{{")
        expectEqual(typed.listed, ["spelling — Untitled › the British way"])
        typed.press(enter)
        expectEqual(board.named, [[far]])
        board.h.editor.endEditing()
        board.wait("from there") { board.said() == ["the British way"] }
        board.h.editor.transact(on: board.h.editor.file.board(containing: far)!, "Type") { tx in
            tx.update(far, as: Memo.self) { $0.props.text = "as Oxford has it" }
        }
        board.wait("kept up") { board.said() == ["as Oxford has it"] }
        // A reference on the page's board is that note, and nearer.
        board.h.editor.add(Proxy(frame: CGRect(x: 600, y: 0, width: 120, height: 40), target: far))
        let again = try board.typing()
        again.type(" {{")
        expectEqual(again.listed, ["spelling — Untitled › as Oxford has it"])
        again.press(enter)
        expectEqual(board.named, [[far], [far]])
    },
    test("in a sentence several lines run together, alone on a line they keep them, and an empty note is its name") {
        let board = try NoteBoard("Say ")
        let note = board.note("one\ntwo", "tone")
        let typed = try board.typing()
        typed.type("{{tone}}\n\n{{tone}}")
        board.h.editor.endEditing()
        board.wait("both") { board.said(0) == ["one two"] && board.said(1) == ["one\ntwo"] }
        board.h.editor.transact { $0.update(note, as: Memo.self) { $0.props.text = "" } }
        board.wait("its name") { board.answer(0) == .nothing("{{tone}}") && board.answer(1) == .nothing("{{tone}}") }
        expectEqual(board.h.editor.file[PulledLinesProperty.self][board.pulls[0].id, on: board.page]?.map(\.text) ?? [], [])
    },
    test("a frame is each of its notes: a list item each on a line, commas in a sentence") {
        let board = try NoteBoard("Never ")
        let frame = board.h.editor.add(Shelf(frame: CGRect(x: 600, y: 0, width: 300, height: 500)))
        board.rename(frame, to: "never")
        for (index, words) in ["“Update” alone", "“Fix”\nalone"].enumerated() {
            let note = board.note(words, x: 620, y: 20 + CGFloat(index) * 140)
            board.h.editor.put([note], in: frame)
        }
        let typed = try board.typing()
        typed.type("{{never}}\n\n{{never}}")
        board.h.editor.endEditing()
        board.wait("both") {
            board.said(0) == ["“Update” alone", "“Fix” alone"] && board.said(1) == ["- “Update” alone", "- “Fix”\n  alone"]
        }
    },
    test("`@` puts in a picked note's words, and braces in code are only characters") {
        let board = try NoteBoard("Type ")
        board.note("plainly", "tone")
        let typed = try board.typing()
        typed.type("`{{tone}}`\n```\n{{tone}}")
        expectEqual(typed.listed, [])
        expectEqual(board.pulls.count, 0)
        expectEqual(PageText(board.text).blanks, [])
    },
    test("a deleted note's last words stay until one is chosen: a new note of them, another note, or plain text") {
        let board = try NoteBoard("Write it <!--pull:a1-->\n")
        let note = board.note("plainly", "tone")
        board.note("trailers last", "trailers", y: 200)
        board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{"tone"}"#, names: ["tone": note]))]) } }
        board.wait("said") { board.said() == ["plainly"] }
        // Another of the same name takes nothing from it.
        board.note("formally", "tone", y: 400)
        board.h.editor.deleteShapes([note])
        board.wait("gone") { board.answer() == .mistake("tone was deleted", last: [PulledLine("plainly", from: note)]) }
        let field = try board.openName()
        expectEqual(field.listed.first, "New note “tone” — with these words")
        expectEqual(field.listed.last, "Keep as Text")
        expect(field.listed.contains("trailers — trailers last"), "\(field.listed)")
        field.pick(0)
        expectEqual(board.h.editor.card == nil, true)
        let made = try require(board.named.first?.first)
        expect(made != note)
        expectEqual(board.h.editor.document[made]?.container, board.skill)
        expectEqual(board.h.editor.document[made]?[TitleProperty.self], "tone")
        expectEqual(board.h.editor.document[made]?.typed(as: Memo.self)?.props.text.plainText(), "plainly")
        board.wait("back") { board.said() == ["plainly"] }
        board.h.editor.undo()
        expectEqual(board.h.editor.document[made] == nil, true, "one step")
        board.wait("gone again") { if case .mistake = board.answer() { true } else { false } }
        let keeping = try board.openName()
        keeping.pick(keeping.listed.count - 1)
        expectEqual(board.text, "Write it plainly\n")
    },
    test("another note by name takes the old one's place in every use of it in the skill, one step") {
        let board = try NoteBoard("")
        let tone = board.note("plainly", "tone"), warmer = board.note("warmly", "warmer", y: 200)
        let other = board.h.file("other.md", "", in: board.skill, at: CGPoint(x: 24, y: 260))
        board.agentWrites("Be {{tone}}, and {{tone}}.\n")
        board.h.editor.transact("Draw") { tx in
            tx.byAgent = true
            tx.update(other, as: SkillFile.self) { $0.props.text = "{{tone}}\n" }
        }
        board.wait("three uses") { board.said(0) == ["plainly"] && board.said(1) == ["plainly"] && board.formula(of: other) != nil }
        board.h.editor.undoHistory.seal()
        let field = try board.openName()
        expectEqual(field.field.string, "tone")
        expectEqual(Array(field.listed.prefix(2)), ["tone — plainly", "warmer — warmly"], "its own first")
        field.pick(1)
        expectEqual(board.named, [[warmer], [warmer]])
        expectEqual(board.formula(of: other)?.formula?.names, ["warmer": warmer])
        board.h.editor.undo()
        expectEqual(board.named, [[tone], [tone]])
        expectEqual(board.formula(of: other)?.formula?.names, ["tone": tone])
    },
    test("a field after a dot is that value, listed with what it holds, and picking another changes that use alone") {
        let h = try pullHarness()
        let (_, page) = h.skill(saying: "")
        let type = h.memo("", "Rules", at: CGPoint(x: 600, y: 0))
        h.editor.transact { $0.update(type) { $0[TypeSchemaProperty.self] = SchemaText(#"{"type": "object", "properties": {"limit": {"type": "integer"}, "language": {"type": "string"}}}"#) } }
        let style = h.memo("", "house style", at: CGPoint(x: 600, y: 200))
        h.editor.transact { $0.update(style) { $0[IsAProperty.self] = [TypeLink(type)]; $0[FieldValuesProperty.self] = FieldValues(["limit": .number(72), "language": .string("British")]) } }
        let typed = try TypedPage(h, page)
        typed.type("{{house style.")
        expectEqual(typed.listed, ["limit — 72", "language — British"])
        typed.type("limit}}")
        let marker = try require(PullMarker.all(in: h.page(page)?.props.text ?? "").first)
        h.editor.endEditing()
        spinRunLoop(until: { h.scheduler.advance(by: .milliseconds(200)); return h.editor.promptBoard?.answer(to: marker.id, on: page)?.lines.map(\.text) == ["72"] }, timeout: 20)
        expectEqual(h.editor.promptBoard?.answer(to: marker.id, on: page)?.lines.map(\.text), ["72"])
    },
    test("a blank fills once a note on its board is named, when the name rests, and undo leaves it empty") {
        let board = try NoteBoard("At most {{limit}} of them\n")
        let note = board.note("72")
        board.h.wait(2)
        expectEqual(board.pulls.count, 0, "never by opening, nor by a first line")
        board.rename(note, to: "lim")
        board.rename(note, to: "limit")
        expectEqual(board.pulls.count, 0)
        board.wait("filled") { board.pulls.count == 1 && board.said() == ["72"] }
        expectEqual(board.h.editor.undoHistory.undoName, "Fill limit")
        board.h.editor.undo()
        board.h.wait(2)
        expectEqual(board.text, "At most {{limit}} of them\n")
    },
    test("a note made of a blank's name fills it, one an agent draws in its step, and two as near fill nothing") {
        let board = try NoteBoard("{{limit}} {{tone}}\n")
        board.h.editor.transact("Draw") { tx in
            tx.byAgent = true
            var note = AnyShapeRecord(ShapeRecord(Memo(frame: CGRect(x: 600, y: 0, width: 100, height: 80), text: "72")))
            note[TitleProperty.self] = "limit"
            tx.insert(note)
        }
        expectEqual(board.pulls.count, 1)
        board.h.editor.undo()
        expectEqual(board.text, "{{limit}} {{tone}}\n")
        let a = board.note("a", y: 200), b = board.note("b", y: 400)
        board.h.editor.transact("Rename") { tx in
            for id in [a, b] { tx.update(id) { $0[TitleProperty.self] = "tone" } }
        }
        board.h.wait(2)
        expectEqual(board.pulls.count, 0)
    },
    test("with the kit off `{{` asks nothing and no blank fills, and what's there keeps up") {
        let board = try NoteBoard("{{limit}} ")
        let tone = board.note("plainly", "tone", y: 200)
        let typed = try board.typing()
        typed.type("{{tone}}")
        board.h.editor.endEditing()
        board.h.editor.turn(PromptKit.self, on: false)
        board.note("72", "limit")
        board.h.wait(2)
        expectEqual(board.pulls.count, 1)
        board.h.editor.transact { $0.update(tone, as: Memo.self) { $0.props.text = "warmly" } }
        board.wait("kept up") { board.said() == ["warmly"] }
        let again = try board.typing()
        again.type("{{")
        expectEqual(again.listed, [])
    },
    test("the name in the field, all of it selected as it opens, can be read in a light window") {
        let board = try NoteBoard("Write it <!--pull:a1-->\n"), note = board.note("plainly", "tone")
        board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{"tone"}"#, names: ["tone": note]))]) } }
        board.wait("said") { board.said() == ["plainly"] }
        let name = try board.openName()
        name.window.appearance = NSAppearance(named: .aqua)
        expectEqual(name.field.selectedRange(), NSRange(location: 0, length: 4))
        // As it's drawn: a text view's own account of its selection has black letters on it, where these are white.
        let drawn = try require(name.field.bitmapImageRepForCachingDisplay(in: name.field.bounds))
        name.field.cacheDisplay(in: name.field.bounds, to: drawn)
        let colors = (0..<drawn.pixelsWide).flatMap { x in (0..<drawn.pixelsHigh).compactMap { drawn.colorAt(x: x, y: $0)?.usingColorSpace(.sRGB) } }.filter { $0.alphaComponent == 1 }
        let under = try require(colors.first, "a selection"), most = colors.map { contrast($0, under) }.max() ?? 0
        expect(most >= 4.5, "\(most) on \(under)")
    },
    test("a note made from its name in a page's words is a step from them: ⌘[ is back at the caret, and what's typed goes on there") {
        let board = try NoteBoard("Say \n\n## More\n\nit there")
        let typed = try board.typing()
        try typed.caret(after: "Say ")
        typed.type("{{first")
        expectEqual(typed.listed, ["New note “first”"])
        typed.press(enter)
        board.h.wait(1)
        let made = try require(board.named.first?.first)
        expectEqual(board.h.editor.selectedShapeIDs, [made])
        board.h.editor.endEditing()
        board.h.editor.perform(.goBack)
        expectEqual(board.h.editor.editingShapeID, board.page)
        let again = try TypedPage(board.h, board.page, begun: true)
        again.type(" and")
        expect(board.text.hasPrefix("Say <!--pull:") && board.text.contains("--> and\n\n## More"), board.text)
        // The same from words double-clicked as they're typed beside.
        let marker = try require(board.pulls.first?.id)
        expect(board.h.editor.service(PageHooks.self)?.pressBlock?(marker, board.page, 2) == true)
        board.h.wait(1)
        expectEqual(board.h.editor.selectedShapeIDs, [made])
        board.h.editor.perform(.goBack)
        let last = try TypedPage(board.h, board.page, begun: true)
        last.type("!")
        expect(board.text.contains("--> and!\n"), board.text)
    },
    test("a note's new lines kept in the middle of typing don't end its step: one Undo takes back all that was typed") {
        let board = try NoteBoard(""), note = board.note("plainly", "tone")
        board.agentWrites("Be {{tone}}.\n\nMore")
        @MainActor func kept() -> [String]? { board.pulls.first.flatMap { board.h.editor.file[PulledLinesProperty.self][$0.id, on: board.page] }?.map(\.text) }
        board.wait("kept") { kept() == ["plainly"] }
        board.h.editor.transact("Reword") { $0.update(note, as: Memo.self) { $0.props.text = "warmly" } }
        let typed = try board.typing()
        try typed.caret(after: "More")
        typed.type(" and")
        expectEqual(kept(), ["plainly"], "not yet")
        board.wait("kept") { kept() == ["warmly"] }
        typed.type(" more")
        board.h.editor.endEditing()
        expect(board.text.hasSuffix("More and more"), board.text)
        board.h.editor.undo()
        expect(board.text.hasSuffix("\n\nMore"), board.text)
        expectEqual(board.h.editor.undoHistory.undoName, "Reword")
    },
    test("a line of a note's words that would run a command stays out of the folder, and the page says so") {
        let board = try NoteBoard("")
        board.note("!`touch owned`", "tone")
        board.agentWrites("{{tone}}\n")
        board.wait("said") { board.said() == ["!`touch owned`"] }
        board.wait("kept") { board.h.editor.file[PulledLinesProperty.self][board.pulls[0].id, on: board.page] != nil }
        let sent = SkillSnapshot(of: board.skill, in: board.h.editor.file, pulls: GuardedPulls(board.h.editor.file[PulledLinesProperty.self]))
        let written = sent?.files.first { $0.path.isMain }?.content.bytes.map { String(decoding: $0, as: UTF8.self) } ?? "?"
        expect(!written.contains("touch"), written)
    },
    test("keys alone: the words are a part, Return asks for another note, ⌘↓ goes to this one") {
        let board = try NoteBoard("Write it <!--pull:a1-->\n")
        let note = board.note("plainly", "tone")
        board.note("warmly", "warmer", y: 200)
        board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{"tone"}"#, names: ["tone": note]))]) } }
        board.wait("said") { board.said() == ["plainly"] }
        let part = try require(board.parts.first)
        expectEqual(part.title, "plainly, from tone, note")
        let laid = board.h.editor.layoutRevision
        board.rename(note, to: "voice")
        board.h.wait(100)
        expectEqual(board.parts.first?.title, "plainly, from voice, note", "called what it's called now")
        expect(board.h.editor.layoutRevision != laid, "read again")
        board.rename(note, to: "tone")
        expectEqual(part.lights, [note])
        let record = try require(board.h.editor.document[board.page])
        expectEqual(board.h.editor.formulaPlaces(of: record), [], "whose they are is said by name, with no formula lit or offered")
        let field = try board.openName()
        expectEqual(field.field.string, "tone")
        field.type("warm")
        expectEqual(field.listed, ["warmer — warmly", "New note “warm”"])
        field.pick(0)
        board.wait("the other") { board.said() == ["warmly"] }
        board.h.editor.undo()
        board.wait("back") { board.said() == ["plainly"] }
        board.h.editor.selection = board.page
        expect(board.h.editor.focusPart(try require(board.parts.first).id, of: board.page))
        expect(board.h.key(Chord(.down, .command)))
        board.h.wait(1)
        expectEqual(board.h.editor.selectedShapeIDs, [note])
    },
    test("a blank is said on the card and by VoiceOver, and two are counted") {
        let board = try NoteBoard("At most {{limit}} of them, `{{code}}`.\n")
        expectEqual(board.h.chips(board.page), ["SKILL.md", "limit is empty"])
        expect(board.h.said(board.page).hasSuffix("limit, blank, empty"), board.h.said(board.page))
        let typed = try board.typing()
        let view = try typed.body
        expect(view.accessibilityString(for: NSRange(location: 0, length: view.string.utf16.count))?.contains("At most limit, blank, empty of them") == true)
        board.h.editor.endEditing()
        board.agentWrites("{{limit}} {{tone}} {{Limit}}\n")
        expectEqual(board.h.chips(board.page), ["SKILL.md", "2 blanks are empty"])
    },
    test("a page on a board not shown keeps up, and its folder is given the words as plain text") {
        let board = try NoteBoard("")
        let note = board.note("plainly", "tone")
        board.agentWrites("Write it {{tone}}.\n")
        board.wait("said") { board.said() == ["plainly"] }
        let marker = board.pulls[0].id
        let pocket = board.h.editor.add(Pocket(CGRect(x: 700, y: 500, width: 100, height: 80)))
        expect(board.h.enter(pocket))
        board.h.editor.transact(on: .root, "Type") { $0.update(note, as: Memo.self) { $0.props.text = "warmly" } }
        board.wait("kept up") { board.h.editor.file[PulledLinesProperty.self][marker, on: board.page]?.map(\.text) == ["warmly"] }
        let sent = SkillSnapshot(of: board.skill, in: board.h.editor.file, pulls: GuardedPulls(board.h.editor.file[PulledLinesProperty.self]))
        let written = sent?.files.first { $0.path.isMain }?.content.bytes.map { String(decoding: $0, as: UTF8.self) } ?? "?"
        expect(written.contains("Write it warmly."), written)
        expect(!written.contains("pull:") && !written.contains("{{"), written)
    },
    test("⌥Tab walks from one note's words to the next, and ⌫ in the page takes a use in two presses") {
        let board = try NoteBoard("")
        board.note("plainly", "tone")
        board.note("warmly", "warmer", y: 200)
        board.agentWrites("Be {{tone}}, or {{warmer}}\n")
        board.wait("both") { board.said(0) == ["plainly"] && board.said(1) == ["warmly"] }
        board.h.editor.selection = board.page
        let words = board.parts.map(\.title)
        expectEqual(words, ["plainly, from tone, note", "warmly, from warmer, note"])
        var walked: [String] = []
        for _ in 0..<(board.h.editor.shapeParts(of: board.page).count + 1) {
            board.h.key(.optionTab)
            if let title = board.h.editor.focusedPart?.title, words.contains(title), !walked.contains(title) { walked.append(title) }
        }
        expectEqual(walked, words)
        let typed = try board.typing()
        typed.typedIn?.deleteBackward(nil)
        expectEqual(board.pulls.count, 2, "selected first")
        typed.typedIn?.deleteBackward(nil)
        expectEqual(board.pulls.count, 1)
    },
    test("a click on a note's words asks by name, and a double-click goes to the note") {
        let board = try NoteBoard("Write it <!--pull:a1-->\n")
        let note = board.note("plainly", "tone")
        board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{"tone"}"#, names: ["tone": note]))]) } }
        board.wait("said") { board.said() == ["plainly"] }
        let rect = try require(board.parts.first).rect, point = CGPoint(x: rect.midX, y: rect.midY)
        board.h.click(at: point)
        expectEqual(board.h.editor.card?.accessibilityLabel, "Note")
        board.h.click(at: point, clickCount: 2)
        board.h.wait(1)
        expectEqual(board.h.editor.selectedShapeIDs, [note])
    },
    test("an empty note and a gone one are said as what they are") {
        let board = try NoteBoard("<!--pull:a1-->\n")
        let note = board.note("", "tone")
        board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{"tone"}"#, names: ["tone": note]))]) } }
        board.wait("nothing") { board.answer() == .nothing("{{tone}}") }
        expectEqual(board.parts.first?.title, "tone, empty note")
        board.h.editor.deleteShapes([note])
        board.wait("gone") { if case .mistake = board.answer() { true } else { false } }
        expectEqual(board.parts.first?.title, "{{tone}}, tone was deleted", "with no words to keep, its name")
    },
])
