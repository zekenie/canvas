import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Mentions
import Prompts
import TestKit
import TextEditing

/// A skill's `SKILL.md` being typed in after "Before writing, read ", beside `examples.md` and a note.
@MainActor private func typing(on: Bool = true) throws -> (h: EditorHarness, typed: TypedPage, main: ShapeID, file: ShapeID, note: ShapeID) {
    let h = try promptHarness(on: on)
    let (skill, main) = h.skill(saying: "Before writing, read ")
    let file = h.file("examples.md", "# Good ones\n\n## On main\n\nOne.\n", in: skill, at: CGPoint(x: 520, y: 40))
    let note = h.memo("Match how these sound.", "extra examples", at: CGPoint(x: 40, y: 500))
    let typed = try TypedPage(h, main)
    try typed.caret(after: "read ")
    return (h, typed, main, file, note)
}

extension TypedPage {
    var listed: [String] {
        typedIn?.caretListWindow?.list.rows.map { row in
            switch row {
            case .item(let item): item.detail.map { "\(item.title) — \($0)" } ?? item.title
            case .empty(let words): "(\(words))"
            case .header(let words): words
            }
        } ?? []
    }
}

@MainActor let pageListTests = Suite("Page link list", [
    test("@ lists the skill's files, then the board's notes, and a new file by what's typed") {
        let (h, typed, main, _, _) = try typing()
        typed.type("@")
        expectEqual(typed.listed, ["examples.md — in this skill", "extra examples — a note"])
        typed.type("ex")
        expectEqual(typed.listed, ["examples.md — in this skill", "extra examples — a note", "New file “ex.md”"])
        typed.press(#selector(NSResponder.insertNewline(_:)))
        expectEqual(typed.source, "Before writing, read [examples.md](examples.md) ")
        expectEqual(typed.listed, [])
        expectEqual(h.text(main), "Before writing, read [examples.md](examples.md) ")
    },
    test("A note picked puts its words in, and stays the note it is") {
        let (h, typed, main, _, note) = try typing()
        typed.type("@extra")
        expectEqual(typed.listed, ["extra examples — a note", "New file “extra.md”"])
        typed.press(#selector(NSResponder.insertNewline(_:)))
        let pull = try require(PullMarker.all(in: typed.source).first)
        expectEqual(typed.source, "Before writing, read " + PullMarker.text(pull.id))
        expectEqual(h.text(main), typed.source)
        expectEqual(h.editor.document[main]?[FormulasProperty.self]?[PullMarker.slot(pull.id)]?.formula?.names, ["extra examples": note])
        expectEqual(h.editor.document[note]?.kind, Memo.kind)
    },
    test("A name no file has makes one beside the page, the caret staying in the sentence, and one Undo takes both back") {
        let (h, typed, main, file, _) = try typing()
        typed.type("@reference/tones")
        expectEqual(typed.listed, ["New file “reference/tones.md”"])
        typed.press(#selector(NSResponder.insertNewline(_:)))
        expectEqual(typed.source, "Before writing, read [reference/tones.md](reference/tones.md) ")
        let made = try require(h.links(main).first?.target ?? h.editor.skillLinks(in: h.editor.document[main]!.container!)?.links.first?.target)
        let frame = try require(h.editor.shapeContext.frame(of: made)), beside = try require(h.editor.shapeContext.frame(of: file))
        expect(!frame.intersects(beside))
        expectEqual(h.editor.editingShapeID, main)
        h.editor.endEditing()
        h.editor.undo()
        // The pick is one step: the link and the file go, the words typed stay.
        expectEqual(h.text(main), "Before writing, read @reference/tones")
        expectEqual(h.editor.document[made] == nil, true)
    },
    test("# lists a file's headings and links to one") {
        let (h, typed, main, file, _) = try typing()
        typed.type("@examples#on")
        expectEqual(typed.listed, ["On main — examples.md", "Good ones — examples.md"])
        typed.press(#selector(NSResponder.insertNewline(_:)))
        expectEqual(typed.source, "Before writing, read [examples.md › On main](examples.md#on-main) ")
        h.editor.endEditing()
        expectEqual(h.links(main), [PageLink(path: "examples.md", anchor: "on-main", target: file)])
    },
    test("Escape leaves the words as typed, and a sentence going on closes the list") {
        let (_, typed, _, _, _) = try typing()
        typed.type("@zz")
        typed.press(#selector(NSResponder.cancelOperation(_:)))
        expectEqual(typed.listed, [])
        expectEqual(typed.source, "Before writing, read @zz")
        typed.type(" @nobody ")
        expectEqual(typed.listed, [])
    },
    test("A write from outside to the page being typed in shuts its list, and leaves words being composed as they are") {
        let (h, typed, main, _, _) = try typing()
        @MainActor func outside(_ words: String) {
            h.editor.transact { $0.update(main, as: SkillFile.self) { $0.props.text = words } }
            // The view hears of it in a task of its own.
            var turns = 0
            spinRunLoop(until: { turns += 1; return turns > 20 })
        }
        typed.type("@ex")
        expect(!typed.listed.isEmpty)
        outside("Read it.")
        expectEqual(typed.listed, [])
        expectEqual(try typed.body.source, "Read it.")
        try typed.body.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        outside("Read all of it.")
        expect(try typed.body.hasMarkedText())
        expectEqual(try typed.body.source, "Read it.ni")
    },
    test("With the kit off, the files are listed and nothing is made") {
        let (h, typed, _, _, _) = try typing(on: false)
        typed.type("@ex")
        expectEqual(typed.listed, ["examples.md — in this skill"])
        h.editor.endEditing()
    },
])
