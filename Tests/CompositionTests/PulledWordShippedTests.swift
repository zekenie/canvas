import AppKit
@_spi(Host) import Canvas
@_spi(Host) import CanvasUI
import CanvasRPC
import CanvasTesting
import Find
import Formulas
import Foundation
import FullPage
import Geometry
import JumpTo
import LanguageModels
import Mentions
import Neighbors
import Prompts
import References
import Selection
import ShippedTesting
import StickyNotes
import Subboards
import TableOfContents
import TestKit
import TextEditing
import Titles

// Wherever a page's words are shown, said or handed to an agent, a pull in them is the words of the note it stands for: a note with words, one
// that's gone, one with none, and one on another board, each in a first line, a heading, a list and a field.

/// What a place says of a page's words: every string of it, and words that must be among them.
private struct Place {
    let name: String
    let said: [String]
    let words: [String]

    init(_ name: String, _ said: [String], says words: String...) { (self.name, self.said, self.words) = (name, said, words) }
}

@MainActor private final class PulledSkill {
    let walk: PromptWalk
    let server: CommandServer
    let skill: ShapeID, main: ShapeID, guide: ShapeID
    let notes: [String: ShapeID]
    var editor: CanvasEditor { walk.editor }

    static let mainText = "---\nname: review\ndescription: Use it to write <!--pull:tone-->, never <!--pull:gone-->, as <!--pull:blank--> or <!--pull:far-->\nmodel: <!--pull:tone-->\n---\n\nFirst <!--pull:tone--> of all. Read [guide.md](guide.md) and [the <!--pull:tone--> one](guide.md#how-to-write).\n\n- Item <!--pull:tone--> then <!--pull:gone-->\n"
    static let guideText = "First <!--pull:tone--> here\n\n# How to write <!--pull:tone-->\n\n- Say it <!--pull:tone-->\n\n## Never <!--pull:gone-->\n\nZebra <!--pull:gone--> crossing\n\n## Blank <!--pull:blank-->\n\nx\n\n## Far <!--pull:far-->\n\ny\n\n## <!--pull:tone-->\n\nz\n"
    static let description = "Use it to write plainly, as told, never briefly, as {{blank}} or loudly"

    init() throws {
        walk = try PromptWalk(sidebar: true)
        let editor = walk.editor
        var notes: [String: ShapeID] = [:]
        var skill = ShapeRecord(Skill(frame: CGRect(x: 0, y: 0, width: 620, height: 1500)))
        skill[TitleProperty.self] = "review"
        var pocket = ShapeRecord(Subboard(frame: CGRect(x: 1100, y: 0, width: 240, height: 160)))
        pocket[TitleProperty.self] = "Voices"
        var records: [ShapeRecord<StickyNote>] = []
        for (index, (name, words)) in [("tone", "plainly, as told"), ("gone", "briefly"), ("blank", ""), ("far", "loudly")].enumerated() {
            var note = ShapeRecord(StickyNote(frame: CGRect(x: 700, y: CGFloat(index) * 220, width: 200, height: 200), text: MentionText([.text(words)])))
            note[TitleProperty.self] = name
            notes[name] = note.id
            records.append(note)
        }
        self.notes = notes
        func formulas(_ names: [String]) -> ShapeFormulas {
            ShapeFormulas(Dictionary(uniqueKeysWithValues: names.map { ("$pull:\($0)", KeptFormula(FormulaText("{\"\($0)\"}", names: [$0: notes[$0]!]))) }))
        }
        var files: [ShapeID] = []
        editor.transact { [skill, pocket] transaction in
            transaction.insert(skill)
            transaction.insert(pocket)
            for note in records where note.id != notes["far"] { transaction.insert(note) }
            for (path, text, y, height) in [("SKILL.md", Self.mainText, 40.0, 300.0), ("guide.md", Self.guideText, 520.0, 600.0)] {
                if let id = transaction.addFile(SkillFile(frame: CGRect(x: 24, y: y, width: 560, height: height), text: text), at: FilePath(path)!, to: skill.id) { files.append(id) }
            }
        }
        editor.transact(on: BoardID(owner: pocket.id), "Add") { transaction in
            transaction.insert(records.first { $0.id == notes["far"] }!)
        }
        editor.transact { transaction in
            for file in files { transaction.update(inFile: file) { $0[FormulasProperty.self] = formulas(["tone", "gone", "blank", "far"]) } }
        }
        editor.undoHistory.seal()
        (self.skill, main, guide) = (skill.id, files[0], files[1])
        server = try startCommandServer(boards: [walk.board], frontmost: walk.board)
        walk.window.settle()
        let kept = { (pull: String, page: ShapeID) in editor.file[PulledLinesProperty.self][pull, on: page]?.map(\.text) }
        walk.wait("pulled") { kept("far", files[1]) == ["loudly"] && kept("gone", files[1]) == ["briefly"] }
        editor.transact { $0.delete([notes["gone"]!]) }
        walk.wait("deleted") { editor.promptBoard?.answer(to: "gone", on: files[1]).map { "\($0)".contains("deleted") } == true }
        walk.window.settle()
    }

    func close() {
        server.stop()
        walk.board.close()
    }

    func fold(_ fold: FileFold) {
        editor.transact { $0.update(inFile: guide) { $0.modify(as: SkillFile.self) { $0.props.fold = fold } } }
        walk.window.settle()
    }

    func select(_ ids: ShapeID...) {
        editor.selectedShapeIDs = ids
        walk.window.settle()
    }

    func text(_ page: ShapeID) -> String { editor.shape(inFile: page)?.typed(as: SkillFile.self)?.props.text ?? "" }

    /// The window's text and what VoiceOver hears of its views: all there is of it but what's drawn.
    var inWindow: [String] {
        ([walk.window.contentView].compactMap { $0 } + (walk.window.contentView?.descendants(NSView.self) ?? [])).filter { !$0.isHiddenOrHasHiddenAncestor }.flatMap { view in
            [(view as? NSTextView)?.string, (view as? NSTextField)?.stringValue, view.accessibilityLabel(), view.accessibilityValue() as? String, view.toolTip].compactMap { $0 }
        }
    }

    /// What VoiceOver hears of a card, and of each thing on it.
    func spoken(_ id: ShapeID) -> [String] {
        let card = editor.accessibleDescription(of: id)
        return [card.map { "\($0)" } ?? ""] + editor.shapeParts(of: id).map(\.title)
    }

    /// Opens Find on some words.
    func find(_ words: String) throws -> FindState {
        let find = try require(editor.find)
        find.open()
        find.query = words
        walk.wait("found \(words)") { find.isSettled }
        walk.window.settle()
        return find
    }

    func ask(_ arguments: String..., input: String? = nil) throws -> String {
        let result = try canvas(server, arguments, input: input)
        return result.output + result.error
    }

    /// The full page of a file, open.
    func page<R>(of file: ShapeID, _ body: () throws -> R) throws -> R {
        select(file)
        expect(editor.openPage(file))
        walk.window.settle()
        defer {
            editor.closePage()
            walk.window.settle()
        }
        return try body()
    }

    var pageRows: [String] {
        guard let list = walk.window.contentView?.descendants(NSTableView.self).first(where: { !$0.isHiddenOrHasHiddenAncestor }) else { return [] }
        return (0..<list.numberOfRows).compactMap { list.view(atColumn: 0, row: $0, makeIfNecessary: true)?.accessibilityLabel() }
    }

    /// The panel's text boxes, by what VoiceOver calls them.
    func box(_ label: String, file: StaticString = #fileID, line: UInt = #line) throws -> NSTextView {
        try require(walk.window.contentView?.descendants(NSTextView.self).first { $0.accessibilityLabel() == label }, label, file: file, line: line)
    }
}

/// An answer without the names of a page's formulas (`$pull:tone`), which are how an agent writes one, and no marker.
private func unslotted(_ answer: String) -> String { answer.replacing("\"$pull:", with: "\"") }

/// Fails for each place that says a marker, or none of the words it should, and says what it says.
@MainActor private func check(_ places: [Place], file: StaticString = #fileID, line: UInt = #line) {
    for place in places {
        let marked = place.said.filter { $0.contains("pull:") || $0.contains("<!--") }
        expect(marked.isEmpty, "\(place.name) says a marker: \(marked)", file: file, line: line)
        let missing = place.words.filter { words in !place.said.contains { $0.contains(words) } }
        expect(missing.isEmpty, "\(place.name) doesn't say \(missing): \(place.said)", file: file, line: line)
    }
}

@MainActor let pulledWordShippedTests = Suite("Pulled words, wherever they're said", [
    test("every place that says a page's words says its pulls', and none a marker") {
        let it = try PulledSkill()
        defer { it.close() }
        let editor = it.editor, cards = [it.skill, it.main, it.guide]
        var places: [Place] = []
        // The cards: whole, and folded to their headings.
        places.append(Place("VoiceOver on the cards", cards.flatMap(it.spoken)))
        it.walk.look(at: [it.skill])
        try it.walk.shoot("pulled-card"); try it.walk.shoot("pulled-card-dark", dark: true)
        it.fold(.opened)
        places.append(Place("a folded card's headings", it.spoken(it.guide), says: "Never briefly, collapsed", "Blank {{blank}}, collapsed",
                            "Far loudly, collapsed", "plainly, as told, collapsed"))
        try it.walk.shoot("pulled-folded"); try it.walk.shoot("pulled-folded-dark", dark: true)
        // The window round them.
        places.append(Place("the sidebar", (editor.tableOfContents?.entries ?? []).flatMap { [$0.spokenName] + ($0.children ?? []).map(\.spokenName) } + it.inWindow))
        for id in [it.main, it.guide, it.skill] {
            it.select(id)
            places.append(Place("the panel", it.inWindow + it.spoken(id)))
        }
        places.append(Place("the panel's description", [try it.box("Description").string], says: PulledSkill.description))
        it.walk.look(at: [it.skill])
        try it.walk.shoot("pulled-panel"); try it.walk.shoot("pulled-panel-dark", dark: true)
        it.select()
        // Going to them.
        for words in ["Zebra", "Use it", "plainly", "Item", "How to write"] {
            let find = try it.find(words)
            places.append(Place("Find’s results", find.results.flatMap { [find.rowName(of: $0) ?? "", String(FindSnippet.faint(of: $0, in: find).characters)] } + [find.announcement ?? ""] + it.inWindow))
        }
        try it.walk.shoot("pulled-find"); try it.walk.shoot("pulled-find-dark", dark: true)
        editor.find?.close()
        it.walk.window.settle()
        for words in ["review", "guide", "write"] {
            it.walk.press(Chord("k", .command))
            it.walk.type(words)
            let jump = try require(editor.jumpTo)
            places.append(Place("Jump To", jump.rows.compactMap { $0.candidate.map { "\($0.title) \($0.path)" } }))
            jump.close()
            it.walk.window.settle()
        }
        // What stands for them, and what they're joined to.
        places.append(Place("mentions", cards.flatMap { id in
            [editor.mentions?.labels.label(of: id) ?? ""] + (editor.registry.mentionAppearance(of: editor.shape(inFile: id)!).map { ["\($0.label) \($0.detail)"] } ?? [])
        }))
        let pills = cards.enumerated().map { index, id in
            ShapeRecord(Reference(frame: CGRect(x: 1100, y: 500 + CGFloat(index) * 60, width: 260, height: 40), target: ReferenceTarget(id: id, label: "")))
        }
        editor.transact { transaction in pills.forEach { transaction.insert($0) } }
        it.walk.window.settle()
        places.append(Place("references", pills.flatMap { it.spoken($0.id) }, says: "review", "guide.md"))
        for id in cards { places.append(Place("Connections", ["\(try editor.connections(of: id))"])) }
        // What Find and an agent's highlight look for words in.
        places.append(Place("the texts a card shows", (editor.shownTexts(of: it.guide) + editor.shownTexts(of: it.main)).map(\.text) + editor.texts(near: "How to write plainly", on: it.guide, limit: 3),
                            says: "# How to write plainly, as told", "Zebra briefly crossing", "description: " + PulledSkill.description, "## Blank {{blank}}", "## Far loudly"))
        // An agent.
        places.append(Place("canvas query", [try it.ask("query", "skill"), try it.ask("query", "skill-file:contains(\"How to write plainly, as told\")"), try it.ask("query", "skill-file[text*=\"never briefly\"]")]
            .map(unslotted), says: "First plainly, as told here", PulledSkill.description))
        places.append(Place("canvas highlight", [try it.ask("highlight", "\"guide.md\".\"How to write plainly\""), try it.ask("highlight", "\"guide.md\".\"no such words\"")].map(unslotted)))
        places.append(Place("what Claude is sent of a card", cards.map { "\(editor.cardWords(of: $0))" }, says: "First plainly, as told here"))
        // The full page.
        for id in [it.guide, it.main] {
            try it.page(of: id) {
                places.append(Place("the full page", it.inWindow))
                if id == it.guide {
                    places.append(Place("the full page's headings", it.pageRows, says: "How to write plainly, as told", "Never briefly", "Blank {{blank}}", "Far loudly"))
                }
                let name = id == it.guide ? "pulled-full" : "pulled-full-main"
                try it.walk.shoot(name); try it.walk.shoot(name + "-dark", dark: true)
            }
        }
        // Typed in: what VoiceOver hears of the text, and the list of a file's headings.
        expect(editor.beginEditing(it.main))
        it.walk.window.settle()
        let page = try it.box("Page")
        it.walk.window.makeFirstResponder(page)
        page.selectAll(nil)
        places.append(Place("a page typed in", it.inWindow + [page.accessibilitySelectedText() ?? ""], says: "First plainly, as told of all."))
        page.setSelectedRange(NSRange(location: (page.string as NSString).length, length: 0))
        it.walk.type("See @guide.md#")
        places.append(Place("the headings a link is made to", it.walk.listed, says: "How to write plainly, as told — guide.md", "Never briefly — guide.md", "Blank {{blank}} — guide.md", "Far loudly — guide.md"))
        try it.walk.shoot("pulled-list"); try it.walk.shoot("pulled-list-dark", dark: true)
        places.append(Place("what was said aloud", editor.announcements + [editor.undoHistory.undoName ?? ""]))
        check(places)
    },
    test("Find finds words that run on into a pull, shows the pull's words round them, and lands on both; a pull's own words are the note's to be found") {
        let it = try PulledSkill()
        defer { it.close() }
        let across = try it.find("How to write plain")
        expectEqual(across.results.map(\.id), [it.guide])
        expectEqual(across.results.map { String(FindSnippet.faint(of: $0, in: across).characters).contains("How to write plainly, as told") }, [true])
        let own = try it.find("plainly, as")
        expectEqual(own.results.map(\.id), [try require(it.notes["tone"])])
        let words = try require(it.editor.findWords("How to write plainly", on: it.guide)), lines = it.editor.rects(of: words)
        expectEqual(lines.count, 1)
        // As wide as the words it's of, the pull's among them.
        let short = try require(it.editor.findWords("How to write", on: it.guide).flatMap { it.editor.rects(of: $0).first })
        expect(try require(lines.first).width > short.width + 20, "\(lines) \(short)")
    },
    test("canvas query says a page's pulls as their words, and finds the page by them, never by a marker") {
        let it = try PulledSkill()
        defer { it.close() }
        @MainActor func count(_ selector: String) throws -> Int {
            let said = try require(try JSONSerialization.jsonObject(with: Data(it.ask("query", selector).utf8)) as? [String: Any])
            return try require(said["count"] as? Int, "\(said)")
        }
        expectEqual(try count("skill-file:contains(\"How to write plainly, as told\")"), 1)
        expectEqual(try count("skill-file[text*=\"never briefly\"]"), 1)
        expectEqual(try count("skill-file[text*=\"Blank {{blank}}\"]"), 1)
        expectEqual(try count("skill-file[text*=\"pull:\"]"), 0)
        // As it changes, no commit saying so of the page.
        it.editor.transact { $0.update(it.notes["tone"]!) { $0.modify(as: StickyNote.self) { $0.props.text = "gently" } } }
        it.walk.wait("answered") { it.editor.promptBoard?.answer(to: "tone", on: it.guide)?.lines.map(\.text) == ["gently"] }
        expectEqual(try count("skill-file:contains(\"How to write gently\")"), 1)
    },
    test("an agent that writes a page back as it read it keeps its pulls, but for words it wrote over, in one step") {
        let it = try PulledSkill()
        defer { it.close() }
        let old = it.text(it.guide), formulas = it.editor.document[it.guide]?[FormulasProperty.self]
        let read = it.editor.shownTexts(of: it.guide).filter { !$0.isName }.map(\.text).joined(separator: "\n")
        @MainActor func write(_ text: String) throws {
            let said = String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
            let result = try canvas(it.server, ["draw", "-"], input: "skill-file \"guide.md\" text: \(said)")
            expectEqual(result.status, 0, result.output + result.error)
            it.walk.window.settle()
        }
        try write(read.replacing("Zebra", with: "Lion"))
        expectEqual(it.text(it.guide), old.replacing("Zebra", with: "Lion"))
        expectEqual(it.editor.document[it.guide]?[FormulasProperty.self], formulas)
        it.editor.undo()
        expectEqual(it.text(it.guide), old)
        try write(read.replacing("Far loudly", with: "Far away"))
        expectEqual(it.text(it.guide), old.replacing("Far <!--pull:far-->", with: "Far away"))
        expectEqual(it.editor.document[it.guide]?[FormulasProperty.self]?.bySlot.keys.sorted(), ["$pull:blank", "$pull:gone", "$pull:tone"])
    },
    test("the full page's headings are listed by their words, and found by them, as the notes change") {
        let it = try PulledSkill()
        defer { it.close() }
        try it.page(of: it.guide) {
            expect(it.pageRows.contains { $0.hasPrefix("How to write plainly, as told") }, "\(it.pageRows)")
            _ = it.editor.pages?.focusFilter()
            it.walk.window.settle()
            it.walk.type("loudly")
            expectEqual(it.pageRows.filter { !$0.hasPrefix("guide.md") }.map { $0.hasPrefix("Far loudly") }, [true], "\(it.pageRows)")
        }
        try it.page(of: it.guide) {
            it.editor.transact { $0.update(it.notes["tone"]!) { $0.modify(as: StickyNote.self) { $0.props.text = "gently" } } }
            it.walk.wait("said") { it.pageRows.contains { $0.hasPrefix("How to write gently") } }
        }
    },
    test("the panel's Description says its pulls' words, and typed in, keeps those it leaves alone") {
        let it = try PulledSkill()
        defer { it.close() }
        it.select(it.skill)
        let box = try it.box("Description")
        expectEqual(box.string, PulledSkill.description)
        it.walk.window.makeFirstResponder(box)
        box.insertText("Read it", replacementRange: NSRange(location: 0, length: 6))
        it.walk.window.settle()
        expect(it.text(it.main).contains("description: Read it to write <!--pull:tone-->, never <!--pull:gone-->, as <!--pull:blank--> or <!--pull:far-->\n"), it.text(it.main))
        expectEqual(try it.box("Description").string, PulledSkill.description.replacing("Use it", with: "Read it"))
        // In a pull's words, they're words from then on.
        box.insertText("softly", replacementRange: (box.string as NSString).range(of: "loudly"))
        it.walk.window.settle()
        expect(it.text(it.main).contains(", as <!--pull:blank--> or softly\n"), it.text(it.main))
    },
])
