import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import Foundation
import Formulas
import LanguageModels
import Mentions
import Prompts
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles

/// A shipped board in a project of its own, the kit on: its skills are saved under a temporary home.
@MainActor private struct KitBoard {
    let h: EditorHarness
    let model = ScriptedLanguageModel()
    let folders: SkillFolders
    let project: URL

    var editor: CanvasEditor { h.editor }

    init() throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "prompt-kit-\(UUID().uuidString)", directoryHint: .isDirectory)
        afterThisTest { try? FileManager.default.removeItem(at: place) }
        let (project, folders) = (place.appending(path: "project", directoryHint: .isDirectory), SkillFolders(home: place.appending(path: "home", directoryHint: .isDirectory)))
        try FileManager.default.createDirectory(at: project.appending(path: ".git"), withIntermediateDirectories: true)
        let plugins = ShippedPlugins.plugins(model: model).map { $0.id == .prompts ? PromptsPlugin(folders: folders, reducesMotion: { true }) : $0 }
        let registry = try Registry(plugins: plugins)
        h = EditorHarness { CanvasEditor(registry: registry, scheduler: $0) }
        (self.project, self.folders) = (project, folders)
        h.editor.viewportDidResize(to: CGSize(width: 1400, height: 900))
        h.editor.turn(PromptKit.self, on: true)
        let board = project.appending(path: "a.canvasboard")
        try Data().write(to: board)
        h.editor.fileLocationDidChange(to: board)
        h.wait(1)
    }

    /// Lets timers, tasks and the folders' queue go on until it's so.
    func wait(_ what: String, file: StaticString = #fileID, line: UInt = #line, until done: () -> Bool) {
        spinRunLoop(until: {
            h.wait(100)
            folders.finish()
            return done()
        }, timeout: 20)
        expect(done(), what, file: file, line: line)
    }

    func saved(_ path: String) -> String? {
        (try? Data(contentsOf: project.appending(path: ".claude/skills/commits/\(path)"))).map { String(decoding: $0, as: UTF8.self) }
    }

    /// The board as it is, where `PROMPT_SHOTS` says, as the kit's own pictures.
    func shoot(_ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["PROMPT_SHOTS"] else { return }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for isDark in [false, true] {
            let picture = renderBitmap(editor, size: CGSize(width: 1400, height: 900), scale: 1.5, dark: isDark)
            try picture.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "\(name)\(isDark ? "-dark" : "").png"))
        }
    }

    func only(_ kind: ShapeKind) throws -> ShapeID {
        let found = editor.document.shapes.filter { $0.kind == kind }
        expectEqual(found.count, 1)
        return try require(found.first?.id)
    }
}

/// The parts of the kit with each other, on the board the app ships: each is what the others ask, none a stand-in.
@MainActor let promptKitShippedTests = Suite("The Prompt kit, as shipped", [
    test("each part answers for itself, the kit on or off") {
        let board = try KitBoard()
        for isOn in [true, false] {
            board.editor.turn(PromptKit.self, on: isOn)
            let parts = try require(board.editor.promptParts), hooks = try require(board.editor.service(PageHooks.self))
            expect(parts.folder != nil && parts.container != nil && parts.links != nil && parts.prompt != nil && parts.runs != nil)
            expect(hooks.lists[.link] != nil && hooks.lists[.pull] != nil && hooks.pressPill != nil && hooks.pressBlock != nil)
        }
    },
    test("a skill is made, linked, fed from the board, saved, tried, changed and tried again") {
        let board = try KitBoard(), h = board.h, editor = board.editor
        h.key("l")
        h.click(at: CGPoint(x: 420, y: 260))
        editor.endEditing()
        h.wait(1)
        let skill = try board.only(Skill.kind), main = try board.only(SkillFile.kind)
        editor.transact { $0.update(skill) { $0[TitleProperty.self] = "commits" } }

        // A file its page names, with what a formula finds on the board in it.
        var note = ShapeRecord(StickyNote(frame: CGRect(x: 100, y: 600, width: 200, height: 200)))
        note[TitleProperty.self] = "Keep the zoom"
        var examples: ShapeID?
        editor.transact { [note] transaction in
            transaction.insert(note)
            transaction.update(main, as: SkillFile.self) { $0.props.text += "\nRead [examples.md](examples.md) first.\n" }
            let spot = transaction.freeSpot(for: CGSize(width: 420, height: 120), in: skill, beside: main) ?? .zero
            examples = transaction.addFile(SkillFile(frame: spot, text: "# Good\n\n<!--pull:a-->\n"), at: FilePath("examples.md"), to: skill)
            if let examples { transaction.update(examples) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a": KeptFormula(FormulaText("{sticky-note}.title"))]) } }
        }
        let page = try require(examples)
        board.wait("the note's line") { editor.promptBoard?.answer(to: "a", on: page)?.lines.map(\.text) == ["- Keep the zoom"] }
        expectEqual(editor.shapeParts(of: main).filter { $0.role == .connection }.map(\.lights), [[page]])

        try board.shoot("made")

        // Saved from its button, under which the places are listed.
        editor.selection = skill
        let button = try require(editor.shapeParts(of: skill).first { $0.title == "Save To…" })
        button.press(editor)
        let menu = try require(editor.menuToPopUp?.menu)
        editor.menuDidPopUp()
        try menu.choose("This project")
        board.wait("saved, its pulled lines written out") { board.saved("examples.md") == "# Good\n\n- Keep the zoom\n" }
        expect(board.saved("SKILL.md")?.contains("name: commits") == true)
        expectEqual(editor.promptBoard?.notice(of: skill)?.path, ".claude/skills/commits")

        // Tried: a prompt beside it, ready to type.
        editor.selection = skill
        h.hold(.command)
        h.key("\r")
        h.hold([])
        h.wait(1)
        let prompt = try board.only(PromptCard.kind)
        expectEqual(editor.editingShapeID, prompt)
        expectEqual(editor.skills(triedBy: prompt).first, skill)
        editor.endEditing()
        editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.text = "Write one." } }

        let arrow = try require(editor.joinedSkills(of: prompt).first?.arrows.first), drawn = try require(editor.shapeContext.geometry(of: arrow)).bounds
        let card = try require(editor.shapeContext.frame(of: prompt)), tall = card.height
        expect(abs(drawn.minY - card.minY - 28) < 8, "level at its place under the card's top: \(drawn), \(card)")
        board.model.queue(script: [.read("examples.md"), .text("Keep my place"), .end(.endTurn)])
        editor.selection = prompt
        h.hold(.command)
        h.key("\r")
        h.hold([])
        board.wait("answered") { editor.promptBoard?.standing(of: prompt) == .finished }
        let asked = try require(board.model.lastRequest)
        expect(asked.system?.contains("Read [examples.md](examples.md) first.") == true)
        let words = try require(PromptInWords(prompt, in: editor)?.turns.last)
        expectEqual(words.you, "Write one.")
        expect(words.claude.contains("Keep my place"), "\(words)")
        expect(editor.promptBoard?.isRead(page) == true, "the file it read is lit")
        expect(try require(editor.shapeContext.frame(of: prompt)).height > tall)
        expectEqual(try require(editor.shapeContext.geometry(of: arrow)).bounds, drawn, "the skill's arrow is where it was")
        try board.shoot("answered")

        // The board changes: the page and its folder follow, and it's asked again, reading it as it is now.
        editor.transact { [id = note.id] in $0.update(id) { $0[TitleProperty.self] = "Keep the scroll" } }
        board.wait("followed in the folder") { board.saved("examples.md") == "# Good\n\n- Keep the scroll\n" }
        board.model.queue(script: [.read("examples.md"), .text("Keep where I was"), .end(.endTurn)])
        try require(editor.shapeParts(of: prompt).first { $0.title == "Run Again" }).press(editor)
        board.wait("answered again") { editor.file.latestAnswer(of: prompt)?.text == "Keep where I was" }
        let kept = editor.file[PromptAnswersProperty.self], read = editor.file.latestAnswer(of: prompt)?.read.last
        expectEqual(kept.text(read?.text), "# Good\n\n- Keep the scroll\n")
        expectEqual(editor.document[prompt]?.typed(as: PromptCard.self)?.props.turns.count, 1, "asked again, not said again")
        try board.shoot("changed")
    },
    test("a skill that's in a folder already opens whole and asks nothing, and the two are kept in step, the project's and the person's own") {
        for isOwn in [false, true] {
            let board = try KitBoard(), editor = board.editor
            let place = (isOwn ? board.folders.home : board.project).appending(path: ".claude/skills/commits", directoryHint: .isDirectory)
            func lay(_ path: String, _ text: String) throws { try Data(text.utf8).write(to: place.appending(path: path)) }
            func read(_ path: String) -> String? { (try? Data(contentsOf: place.appending(path: path))).map { String(decoding: $0, as: UTF8.self) } }
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            let main = "---\nname: commits\ndescription: Say why\n---\n\nRead [examples.md](examples.md) first.\n"
            try lay("SKILL.md", main)
            try lay("examples.md", "# Good\n")
            try require(editor.promptParts?.container).open(place)
            board.h.wait(1)
            let skill = try board.only(Skill.kind), contents = try require(SkillContents(of: skill, on: editor.document))
            let page = try require(contents.main), examples = try require(contents[try require(FilePath("examples.md"))])
            expectEqual(editor.shapeParts(of: page.id).filter { $0.role == .connection }.map(\.lights), [[examples.id]])
            board.wait("held to its folder") { editor.promptBoard?.notice(of: skill)?.path?.hasSuffix(".claude/skills/commits") == true }
            expectEqual(editor.promptBoard?.notice(of: skill)?.choices, [])
            expectEqual(read("SKILL.md"), main, "opening writes nothing")

            // Renamed on the board: the file in the folder, and the link to it in the other.
            editor.transact("Rename") { $0.update(examples.id) { $0[TitleProperty.self] = "good.md" } }
            board.wait("renamed there") { read("good.md") == "# Good\n" && read("SKILL.md")?.contains("[good.md](good.md)") == true }

            // Changed in the folder: on the page, its new line marked till it's looked at.
            try lay("good.md", "# Good\n- one\n")
            NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
            board.wait("changed here") { editor.document[examples.id]?.typed(as: SkillFile.self)?.props.text == "# Good\n- one\n" }
            expectEqual(editor.promptBoard?.newLines(of: examples.id), [1])
            editor.selection = examples.id
            board.wait("looked at") { editor.promptBoard?.newLines(of: examples.id) == [] }
        }
    },
])
