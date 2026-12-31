import AppKit
@_spi(Host) import Canvas
@_spi(Host) import CanvasUI
import CanvasTesting
import Find
import Formulas
import StickyNotes
import Foundation
import Geometry
import JumpTo
import LanguageModels
import Locking
import Mentions
import Prompts
import Selection
import ShippedTesting
import SlashCommands
import TableOfContents
import TestKit
import Titles

/// A page long enough to fold: each section but the first is closed on its card.
private let long: String = {
    let lines = (1...24).map { "Say what changed, and why it did (\($0))." }.joined(separator: "\n")
    return "---\nname: commit-message\ndescription: Writes commit messages for this project\n---\n\nRead [examples.md](examples.md) first.\n\n"
        + "## Subject\n\n\(lines)\n\n## Body\n\n\(lines)\n\n## Trailers\n\nName the zebra crossing.\n\n\(lines)\n"
}()

/// The app's window over a skill with its files and a prompt that tries it.
@MainActor private struct Kit {
    let walk: PromptWalk
    let skill: ShapeID
    let main: ShapeID
    let examples: ShapeID
    let loose: ShapeID
    let prompt: ShapeID
    var editor: CanvasEditor { walk.editor }

    init(sidebar: Bool = false) throws {
        walk = try PromptWalk(sidebar: sidebar)
        let editor = walk.editor
        var skill = ShapeRecord(Skill(frame: CGRect(x: 0, y: 0, width: 468, height: 760)))
        skill[TitleProperty.self] = "commit-message"
        var card = ShapeRecord(PromptCard(frame: CGRect(x: 640, y: 40, width: 360, height: 46), text: "Write a commit message for the zoom change."))
        card[TitleProperty.self] = nil
        var files: [ShapeID] = []
        editor.transact { [skill, card] transaction in
            transaction.insert(skill)
            for (path, text, y) in [("SKILL.md", long, 40.0), ("examples.md", "# Good\n\nKeep the zoom when a board reopens", 560.0), ("notes.md", "Nothing links here.", 660.0)] {
                if let id = transaction.addFile(SkillFile(frame: CGRect(x: 24, y: y, width: 420, height: 90), text: text), at: FilePath(path)!, to: skill.id) { files.append(id) }
            }
            transaction.insert(card)
        }
        (self.skill, prompt) = (skill.id, card.id)
        (main, examples, loose) = (try require(files.first), try require(files.dropFirst().first), try require(files.last))
        editor.undoHistory.seal()
        walk.window.settle()
    }

    /// The person presses Run; `holding`, the answer waits for `release()`.
    func press(answering words: String, holding: Bool = false) throws {
        walk.model.queue(script: (holding ? [.hold] : []) + [.text(words), .end(.endTurn)])
        try require(editor.promptParts?.runs).run([prompt])
    }

    var rows: [ContentsEntry] { editor.tableOfContents?.entries ?? [] }

    func row(_ id: ShapeID) -> ContentsEntry? { rows.first { $0.id == id } }

    func label(_ id: ShapeID) -> String { editor.accessibleDescription(of: id)?.label ?? "" }

    func search(_ words: String, file: StaticString = #fileID, line: UInt = #line) throws {
        let find = try require(editor.find, file: file, line: line)
        find.open()
        find.query = words
        walk.wait("found \(words)", file: file, line: line) { !find.results.isEmpty }
        walk.window.settle()
    }

    /// Where Find draws the hit it's at.
    func rects(file: StaticString = #fileID, line: UInt = #line) throws -> [CGRect] {
        let find = try require(editor.find, file: file, line: line), current = try require(find.currentHit, "a hit", file: file, line: line)
        return find.rects(of: current.hit, in: current.shape)
    }

    func show(_ shapes: [ShapeID]) { walk.look(at: shapes) }
}

@MainActor let promptAroundWindowTests = Suite("The Prompt kit in the app's window", [
    test("VoiceOver hears a skill and its count, a file that isn't linked, and how a prompt stands; the sidebar marks the prompt's row") {
        let kit = try Kit(sidebar: true)
        defer { kit.walk.board.close() }
        expectEqual(kit.label(kit.skill), "commit-message, skill, 3 files")
        expectEqual(kit.label(kit.loose), "notes.md, page, not linked")
        expectEqual(kit.row(kit.prompt)?.marks.map(\.help), [])
        expectEqual(kit.row(kit.prompt)?.label?.title, "Write a commit message for the zoom change.")
        try kit.press(answering: "Keep the zoom when a board reopens", holding: true)
        kit.walk.window.settle()
        expectEqual(kit.row(kit.prompt)?.marks.map(\.help), ["Running"])
        kit.walk.model.release()
        kit.walk.wait("answered") { kit.editor.promptBoard?.standing(of: kit.prompt) == .finished }
        expectEqual(kit.row(kit.prompt)?.marks.map(\.help), ["Finished"])
        expectEqual(kit.label(kit.prompt), "Prompt, 1 turn, finished")
        expect(kit.editor.announcements.contains { $0.hasSuffix("finished") }, "\(kit.editor.announcements)")

        kit.walk.model.queue(script: [.fail(.overloaded)])
        try require(kit.editor.promptParts?.runs).run([kit.prompt])
        kit.walk.wait("failed") { kit.editor.promptBoard?.standing(of: kit.prompt) == .failed }
        expectEqual(kit.row(kit.prompt)?.marks.map(\.help), ["Failed"])
        expectEqual(kit.editor.announcements.last, "Prompt, failed")

        kit.show([kit.skill, kit.prompt])
        try kit.walk.shoot("around-sidebar")
        try kit.walk.shoot("around-sidebar-dark", dark: true)
    },
    test("the side panel says a skill's description, typed there and written into SKILL.md, its files with their tokens, and a file's own") {
        let kit = try Kit()
        defer { kit.walk.board.close() }
        kit.editor.selectedShapeIDs = [kit.skill]
        kit.walk.window.settle()
        kit.show([kit.skill])
        try kit.walk.shoot("around-panel-skill")
        try kit.walk.shoot("around-panel-skill-dark", dark: true)

        let content = try require(kit.walk.window.contentView)
        @MainActor func box() -> NSTextView? { content.descendants(NSTextView.self).first { $0.accessibilityLabel() == "Description" } }
        @MainActor func text() -> String { kit.editor.shape(inFile: kit.main)?.typed(as: SkillFile.self)?.props.text ?? "" }
        let area = try require(box())
        expectEqual(area.string, "Writes commit messages for this project")
        let written = text()
        kit.walk.window.makeFirstResponder(area)
        area.selectAll(nil)
        area.insertText("Writes the subject line", replacementRange: area.selectedRange())
        kit.walk.window.settle()
        expectEqual(text(), written.replacingOccurrences(of: "Writes commit messages for this project", with: "Writes the subject line"))
        expectEqual(kit.editor.undoHistory.undoName, "Change Description")
        kit.editor.undo()
        kit.walk.window.settle()
        expectEqual(text(), written)
        kit.walk.wait("shows it again") { box()?.string == "Writes commit messages for this project" }

        // Typed into the page, the panel says it.
        kit.editor.transact { transaction in
            transaction.update(inFile: kit.main, as: SkillFile.self) { $0.props.text = written.replacingOccurrences(of: "for this project", with: "here") }
        }
        kit.walk.wait("follows the page") { box()?.string == "Writes commit messages here" }

        // A press on a file goes to it.
        let list = try require(content.descendants(NSTableView.self).first { $0.numberOfRows == 3 }, "the files, a row each")
        let buttons = list.descendants(NSButton.self).sorted { $0.convert($0.bounds, to: list).minY < $1.convert($1.bounds, to: list).minY }
        try require(buttons.count == 3 ? buttons.last : nil, "\(buttons.count) rows to press").performClick(nil)
        kit.walk.window.settle()
        kit.walk.wait("gone to it") { kit.editor.selectedShapeIDs == [kit.loose] }
        try kit.walk.shoot("around-panel-file")

        kit.editor.selectedShapeIDs = [kit.skill]
        kit.editor.transact { transaction in transaction.update(kit.skill) { $0[LockedProperty.self] = true } }
        kit.walk.wait("read only") { box()?.isEditable == false }
    },
    test("Find opens a folded part for the words in it and marks them there, and closes it again as it closes") {
        let kit = try Kit()
        defer { kit.walk.board.close() }
        kit.show([kit.skill])
        let before = kit.walk.frame(kit.main), document = kit.editor.document
        try kit.search("zebra crossing")
        kit.walk.wait("opened") { kit.walk.frame(kit.main).height > before.height + 200 }
        let marks = try kit.rects()
        expect(marks.count == 1 && marks[0].height < 30 && marks[0].width < 200, "the words themselves: \(marks)")
        expect(kit.walk.frame(kit.main).contains(marks.first ?? .zero), "\(marks) in \(kit.walk.frame(kit.main))")
        kit.show([kit.main])
        try kit.walk.shoot("around-find-page")
        try require(kit.editor.find).close()
        kit.walk.wait("closed again") { kit.walk.frame(kit.main) == before }
        expectEqual(kit.editor.document, document, "nothing was written")
    },
    test("Find opens a file that's one line, marks the words in it, and leaves it one line") {
        let kit = try Kit()
        defer { kit.walk.board.close() }
        kit.editor.transact { $0.update(inFile: kit.examples) { $0.modify(as: SkillFile.self) { $0.props.fold = .line } } }
        kit.walk.window.settle()
        kit.show([kit.skill])
        let before = kit.walk.frame(kit.examples), document = kit.editor.document
        try kit.search("board reopens")
        kit.walk.wait("opened") { kit.walk.frame(kit.examples).height > before.height + 20 }
        let marks = try kit.rects()
        expect(marks.count == 1 && marks[0].width < 200 && marks[0].minY >= before.maxY - 8, "the words, under its name: \(marks) under \(before)")
        expect(kit.walk.frame(kit.examples).contains(marks.first ?? .zero), "\(marks) in \(kit.walk.frame(kit.examples))")
        kit.show([kit.examples])
        try kit.walk.shoot("around-find-line")
        try require(kit.editor.find).close()
        kit.walk.wait("one line again") { kit.walk.frame(kit.examples) == before }
        expectEqual(kit.editor.document, document, "nothing was written")
    },
    test("Find marks what was said and answered where the card says it, turns a card back from what's sent, and leaves it as it was; a pull's marker is nobody's word") {
        let kit = try Kit()
        defer { kit.walk.board.close() }
        try kit.press(answering: "Keep the xylophone when a board reopens")
        kit.walk.wait("answered") { kit.editor.promptBoard?.standing(of: kit.prompt) == .finished }
        let board = try require(kit.editor.promptBoard)
        for words in ["xylophone", "zoom change"] {
            board.look(at: kit.prompt) { $0.isTurned = true }
            kit.show([kit.prompt])
            try kit.search(words)
            kit.walk.wait("turned to the thread") { !board.look(of: kit.prompt).isTurned }
            kit.walk.wait("marked") { (try? kit.rects())?.isEmpty == false }
            let marks = try kit.rects()
            expect(marks.allSatisfy { kit.walk.frame(kit.prompt).contains($0) }, "\(marks)")
            expectEqual(try require(kit.editor.find).total, 1, "\(words) is said once")
            try kit.walk.shoot("around-find-\(words.prefix(4))")
            try require(kit.editor.find).close()
            kit.walk.wait("turned back") { board.look(of: kit.prompt).isTurned }
        }

        // Deleted while Find holds it turned, and brought back: it's as the person left it.
        try kit.search("zoom change")
        kit.walk.wait("turned to the thread") { !board.look(of: kit.prompt).isTurned }
        kit.editor.transact { $0.delete([kit.prompt]) }
        kit.walk.wait("nothing found") { kit.editor.find?.total == 0 }
        try require(kit.editor.find).close()
        kit.editor.undo()
        kit.walk.window.settle()
        expect(board.look(of: kit.prompt).isTurned)
    },
    test("⌘K goes to a skill or a file by name, two SKILL.mds told apart by their skill") {
        let kit = try Kit()
        defer { kit.walk.board.close() }
        kit.editor.transact { transaction in
            var other = ShapeRecord(Skill(frame: CGRect(x: 1100, y: 0, width: 468, height: 240)))
            other[TitleProperty.self] = "review"
            transaction.insert(other)
            _ = transaction.addFile(SkillFile(frame: CGRect(x: 1124, y: 40, width: 420, height: 90), text: "Read it."), at: FilePath("SKILL.md")!, to: other.id)
        }
        kit.walk.window.settle()
        kit.walk.press(Chord("k", .command))
        kit.walk.type("SKILL")
        let jump = try require(kit.editor.jumpTo)
        @MainActor func candidates() -> [String] {
            var said: [String] = []
            for row in jump.rows {
                guard let found = row.candidate else { continue }
                said.append("\(found.title) \("\(found.path)")")
            }
            return said
        }
        kit.walk.wait("listed") { candidates().count >= 2 }
        let said = candidates()
        expect(said.contains { $0.contains("commit-message") } && said.contains { $0.contains("review") }, "\(said)")
        try kit.walk.shoot("around-jump")
        jump.close()
    },
    test("with the kit off everything there stays, is found and runs; nothing new is made by hand") {
        let kit = try Kit()
        defer { kit.walk.board.close() }
        kit.editor.turn(PromptKit.self, on: false)
        kit.walk.window.settle()
        expect(!kit.editor.isToolEnabled("skill") && !kit.editor.isToolEnabled("prompt-card"), "no tool")
        expectEqual(kit.label(kit.skill), "commit-message, skill, 3 files")
        kit.editor.selectedShapeIDs = [kit.skill]
        expect(!kit.editor.canPerform(.trySkill, on: [kit.skill]), "no Try It")
        expectEqual(kit.editor.shapeParts(of: kit.skill).map(\.title).filter { $0 == "Try It" }, [])
        // No /skill, and a folder dropped from the Finder opens nothing; with the kit on, both are there.
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("---\nname: tidy\n---\n\nTidy it.\n".utf8).write(to: folder.appending(path: "SKILL.md"))
        let commands = try require(kit.editor.slashCommands)
        expect(commands.command(named: "skill", for: .everything(kit.editor.document.shapes.map(\.id))) == nil, "no /skill")
        expect(!kit.editor.dropFiles([folder], at: CGPoint(x: 1300, y: 700)), "nothing takes the folder")
        kit.editor.turn(PromptKit.self, on: true)
        expect(commands.command(named: "skill", for: .everything(kit.editor.document.shapes.map(\.id))) != nil, "/skill")
        kit.editor.turn(PromptKit.self, on: false)
        try kit.press(answering: "Still runs")
        kit.walk.wait("answered") { kit.editor.promptBoard?.standing(of: kit.prompt) == .finished }
        kit.show([kit.skill, kit.prompt])
        try kit.walk.shoot("around-kit-off")
    },
    test("a board with a skill, its arrows, pulled lines and an answer is pictured whole, and opens whole with no folder and no sign-in") {
        let kit = try Kit()
        defer { kit.walk.board.close() }
        kit.editor.transact { transaction in
            var note = ShapeRecord(StickyNote(frame: CGRect(x: 640, y: 320, width: 200, height: 200), text: "Keep the zoom per board"))
            note[TitleProperty.self] = "Zoom"
            transaction.insert(note)
            transaction.update(inFile: kit.examples, as: SkillFile.self) { $0.props.text = "# Good\n\n<!--pull:a-->\n" }
            transaction.update(inFile: kit.examples) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a": KeptFormula(FormulaText("{sticky-note}.title"))]) }
        }
        kit.walk.wait("pulled") { kit.editor.file[PulledLinesProperty.self]["a", on: kit.examples] != nil }
        try kit.press(answering: "Keep the zoom when a board reopens")
        kit.walk.wait("answered") { kit.editor.promptBoard?.standing(of: kit.prompt) == .finished }

        let data = try kit.walk.board.data(ofType: boardType)
        for dark in [false, true] {
            let picture = try BoardPicture(data: data, registry: kit.editor.registry)
            let size = picture.size(within: CGSize(width: 1600, height: 1200))
            let image = try require(picture.image(size: size, scale: 2, appearance: NSAppearance(named: dark ? .darkAqua : .aqua)!))
            guard let folder = ProcessInfo.processInfo.environment["PROMPT_SHOTS"] else { continue }
            let png = try require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: URL(filePath: folder).appending(path: dark ? "quicklook-dark.png" : "quicklook.png"))
        }

        let elsewhere = BoardDocument()
        try elsewhere.read(from: data, ofType: boardType)
        defer { elsewhere.close() }
        let opened = elsewhere.editor
        expectEqual(opened.document.shapes.count, kit.editor.document.shapes.count)
        expectEqual(opened.file.latestAnswer(of: kit.prompt)?.text, "Keep the zoom when a board reopens")
        expectEqual(opened.file[PulledLinesProperty.self], kit.editor.file[PulledLinesProperty.self])
        expectEqual(opened.shape(inFile: kit.main)?.typed(as: SkillFile.self)?.props.text, long)
        expectEqual(kit.walk.model.requests.count, 1, "opening it asks nothing")
    },
    test("by keys alone the panel is walked from the name to the description, the folder and the files, and Return goes to a file") {
        let kit = try Kit()
        defer { kit.walk.board.close() }
        kit.editor.selectedShapeIDs = [kit.skill]
        kit.walk.window.settle()
        kit.walk.press(Chord("i", [.command, .option]))
        @MainActor func focused() -> String { (kit.walk.window.firstResponder as? NSView)?.accessibilityLabel() ?? "" }
        var stops: [String] = []
        for _ in 0..<2 {
            kit.walk.press(Chord("\t"))
            stops.append(focused())
        }
        expectEqual(stops, ["Description", "Files"], "after the name")
        kit.walk.press(.down, .return)
        kit.walk.wait("gone to the second file") { kit.editor.selectedShapeIDs == [kit.examples] }
    },
])

