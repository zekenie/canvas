import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles

// What a page's words are where they're shown or kept apart from it: its headings in a list, a link, a file's name or a skill's; its fields.

extension NoteBoard {
    /// A page's text with `<name>` for each pull of the note called so, whose formulas it's given with it.
    func write(_ short: String, to page: ShapeID, from notes: [String: ShapeID], byAgent: Bool = false) {
        h.editor.transact("Write") { transaction in
            transaction.byAgent = byAgent
            transaction.update(page) { file in
                file[FormulasProperty.self] = ShapeFormulas(Dictionary(uniqueKeysWithValues: notes.map { name, note in
                    (PullMarker.slot(name), KeptFormula(FormulaText("{\"\(name)\"}", names: [name: note])))
                }))
                file.modify(as: SkillFile.self) { $0.props.text = notes.keys.reduce(short) { $0.replacing("<\($1)>", with: PullMarker.text($1)) } }
            }
        }
        h.editor.undoHistory.seal()
    }
}

@MainActor let pulledWordTests = Suite("Pulled words in what's said of a page", [
    test("a heading's anchor is its own words: a pull's are a note's, which may change") {
        expectEqual(PageText("# How \(PullMarker.text("a")) to\n## \(PullMarker.text("a"))\n## \(PullMarker.text("b"))\n").headings.map(\.anchor), ["how-to", "pulled", "pulled-1"])
    },
    test("@file# lists headings by their words, found by them, and a link says the ones that stay") {
        let board = try NoteBoard("Read "), tone = board.note("plainly", "tone")
        let file = board.h.file("examples.md", "", in: board.skill, at: CGPoint(x: 520, y: 40))
        board.write("# Say it <tone>\n\n# Other\n\n# <tone>\n", to: file, from: ["tone": tone])
        let typed = try board.typing()
        typed.type("@examples#")
        expectEqual(typed.listed, ["Say it plainly — examples.md", "Other — examples.md", "plainly — examples.md"])
        typed.type("it plain")
        expectEqual(typed.listed, ["Say it plainly — examples.md"])
        typed.press(#selector(NSResponder.insertNewline(_:)))
        expectEqual(board.text, "Read [examples.md › Say it](examples.md#say-it) ")
        typed.type("@examples#pl")
        typed.press(#selector(NSResponder.insertNewline(_:)))
        expectEqual(board.text, "Read [examples.md › Say it](examples.md#say-it) [examples.md](examples.md#pulled) ")
    },
    test("a link's label follows its heading's own words, no pull's") {
        let board = try NoteBoard("[examples.md › Say it](examples.md#say-it)\n"), tone = board.note("plainly", "tone")
        let file = board.h.file("examples.md", "# Say it\n", in: board.skill, at: CGPoint(x: 520, y: 40))
        board.write("# Say this <tone>\n", to: file, from: ["tone": tone])
        expectEqual(board.text, "[examples.md › Say this](examples.md#say-this)\n")
    },
    test("lines moved to a file of their own name it by their heading's own words") {
        let board = try NoteBoard(""), tone = board.note("plainly", "tone")
        for (heading, name) in [("## How <tone>", "how.md"), ("## <tone>", "notes.md")] {
            board.write("# Top\n\n\(heading)\n- one\n", to: board.page, from: ["tone": tone])
            let typed = try TypedPage(board.h, board.page), body = try typed.body
            body.setSelectedRange(NSRange(location: 7, length: (body.string as NSString).length - 8))
            board.h.editor.perform(CanvasCommand("move-to-new-file"))
            expect(!board.text.contains("pull"), board.text)
            if name == "how.md" { expectEqual(board.text, "# Top\n\n[how.md](how.md)\n") }
            board.h.editor.endEditing()
        }
    },
    test("a skill named by a pull is called what the note says") {
        let board = try NoteBoard("---\nname: commit-message\n---\n"), job = board.note("Code Review", "job")
        board.write("---\nname: <job>\ndescription: x\n---\n", to: board.page, from: ["job": job], byAgent: true)
        expectEqual(board.h.editor.document[board.skill]?[TitleProperty.self], "code-review")
        expectEqual(board.text, "---\nname: code-review\ndescription: x\n---\n")
    },
    test("a field's pulls are the note's words on the card, each pressed to go to it, no longer than they are and counted so") {
        let board = try NoteBoard(""), notes = ["a", "b", "c", "d", "e", "f"].reduce(into: [:]) { $0[$1] = board.note($1, $1, y: CGFloat($0.count) * 200) }
        board.write("---\nname: commit-message\ndescription: a b c d e f\n---\n", to: board.page, from: notes)
        let typed = try require(board.h.editor.shapeContext.frame(of: board.page)).height
        board.write("---\nname: commit-message\ndescription: <a> <b> <c> <d> <e> <f>\n---\n", to: board.page, from: notes)
        board.wait("said") { board.parts.count == 6 }
        expectEqual(board.parts.map(\.lights), ["a", "b", "c", "d", "e", "f"].map { [notes[$0]!] })
        expectEqual(try require(board.h.editor.shapeContext.frame(of: board.page)).height, typed, "all on one line, as typed")
    },
    test("a picture of a folded page and of a long description is what it would be with the pulls' words typed there: its headings, its counts, where it's cut") {
        let board = try NoteBoard(""), tone = board.note("plainly", "tone")
        let file = board.h.file("examples.md", "", in: board.skill, at: CGPoint(x: 24, y: 300))
        board.h.editor.transact { $0.update(file, as: SkillFile.self) { $0.props.fold = .opened } }
        let matter = "---\nname: commit-message\ndescription: Say <tone> what \(String(repeating: "was changed and <tone> ", count: 41))\n---\n\nRead [examples](examples.md)\n"
        let headings = "# Say it <tone>\n\n- one\n\n# Never <tone>, or <tone>\n\nBy <tone>.\n"
        @MainActor func picture() throws -> Data {
            let picture = BoardPicture(file: board.h.editor.file, registry: board.h.editor.registry, showing: [board.skill, board.page, file])
            return try require(picture.pngData(within: CGSize(width: 1400, height: 1000), scale: 1, appearance: try require(NSAppearance(named: .aqua))))
        }
        board.write(matter.replacing("<tone>", with: "plainly"), to: board.page, from: [:])
        board.write(headings.replacing("<tone>", with: "plainly"), to: file, from: [:])
        let typed = try picture()
        board.write(matter, to: board.page, from: ["tone": tone])
        board.write(headings, to: file, from: ["tone": tone])
        // The skill's own count is of what's kept, as what's sent is.
        board.wait("kept") { [board.page, file].allSatisfy { board.h.editor.file[PulledLinesProperty.self]["tone", on: $0] != nil } }
        expect(try picture() == typed)
    },
    test("fields that can't be read show a pull's words too") {
        let board = try NoteBoard(""), tone = board.note("plainly", "tone")
        board.write("---\nname: commit-message\nSay it <tone>\n---\n", to: board.page, from: ["tone": tone])
        board.wait("said") { board.parts.count == 1 }
        expectEqual(board.parts.map(\.lights), [[tone]])
    },
    test("the list of skills a prompt picks from counts a description's pulls as their words") {
        let board = try NoteBoard(""), notes = ["a", "b", "c", "d", "e", "f"].reduce(into: [:]) { $0[$1] = board.note($1, $1, y: CGFloat($0.count) * 200) }
        let prompt = board.h.prompt("Write one", at: CGPoint(x: 900, y: 0))
        @MainActor func listed() throws -> [String?] {
            try require(board.h.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("skill:") }).press(board.h.editor)
            let view = try require(board.h.editor.card?.view), pane = try require(view.subviews.lazy.compactMap { $0 as? CaretListPane }.first)
            defer { board.h.editor.cancel() }
            return pane.list.rows.map { if case .item(let item) = $0 { item.detail } else { nil } }
        }
        board.write("---\nname: commit-message\ndescription: a b c d e f\n---\n", to: board.page, from: notes)
        let typed = try listed()
        board.write("---\nname: commit-message\ndescription: <a> <b> <c> <d> <e> <f>\n---\n", to: board.page, from: notes)
        board.wait("kept") { board.h.editor.file[PulledLinesProperty.self]["f", on: board.page] != nil }
        expectEqual(try listed(), typed)
        expect(typed.contains { $0 != nil }, "\(typed)")
    },
])
