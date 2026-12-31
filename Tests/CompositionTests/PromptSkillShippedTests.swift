import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Geometry
import Clipboard
import Connections
import Foundation
import LanguageModels
import Mentions
import ShippedTesting
import Prompts
import Selection
import SlashCommands
import TestKit
import Subboards
import Titles

@MainActor private func kitBoard(_ pasteboard: NSPasteboard) -> EditorHarness {
    let h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: pasteboard, model: ScriptedLanguageModel()) }
    h.editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
    h.editor.turn(PromptKit.self, on: true)
    return h
}

/// Picks a skill by what its name starts with, as a person does: the card's skill row pressed (its part `row`), the name typed in the list, Return.
@MainActor private func pickSkill(_ h: EditorHarness, _ typed: String, on prompt: ShapeID, at row: String) throws {
    h.editor.selection = prompt
    try require(h.editor.shapeParts(of: prompt).first { $0.title == row }, "\(h.editor.shapeParts(of: prompt).map(\.title))").press(h.editor)
    let shown = try require(h.editor.card), field = try require(shown.firstResponder as? NSTextView)
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let box = NSView(), size = shown.view.frame.size
    box.addSubview(shown.view)
    box.frame.origin = CGPoint(x: -400, y: -400)
    window.contentView?.addSubview(box)
    box.frame = CGRect(origin: CGPoint(x: 100, y: 300), size: size)
    shown.view.frame = box.bounds
    window.makeFirstResponder(field)
    field.insertText(typed, replacementRange: NSRange(location: 0, length: 0))
    field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    h.editor.closeCard()
    h.wait(1)
}

/// A skill with its `SKILL.md`, 400 by 300.
@MainActor private func skill(_ h: EditorHarness, _ name: String, at origin: CGPoint, from plugin: String? = nil) -> ShapeID {
    var skill = ShapeRecord(Skill(frame: CGRect(origin: origin, size: CGSize(width: 400, height: 300))))
    skill[TitleProperty.self] = name
    h.editor.transact { transaction in
        transaction.insert(skill)
        transaction.addFile(SkillFile(frame: CGRect(x: origin.x + 24, y: origin.y + 40, width: 340, height: 100), text: "---\nname: \(name)\n---\n# Hi\n"),
                            at: .main, to: skill.id)
    }
    if let plugin { h.editor.transact { $0.update(skill.id, as: Skill.self) { $0.props.origin = plugin } } }
    h.wait(1)
    return skill.id
}

@MainActor private func skills(_ h: EditorHarness) -> [AnyShapeRecord] { h.editor.document.shapes.filter { $0.kind == Skill.kind } }
@MainActor private func tries(_ h: EditorHarness) -> [ShapeID] {
    h.editor.document.shapes.filter { $0.kind == PromptCard.kind }.flatMap { h.editor.skills(triedBy: $0.id) }
}

/// What only the arrows, the clipboard and the command bar the app ships do with a skill.
@MainActor let promptSkillShippedTests = Suite("A skill, as shipped", [
    test("no arrow is drawn between two files by hand, and the picker lists none for one; a prompt's words still reach a file") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = kitBoard(pasteboard), it = skill(h, "a", at: .zero), other = skill(h, "b", at: CGPoint(x: 0, y: 400))
        let main = try require(SkillContents(of: it, on: h.editor.document)?.main?.id), far = try require(SkillContents(of: other, on: h.editor.document)?.main?.id)
        let before = h.editor.document.shapes.count
        h.editor.connect([main, far])
        expectEqual(h.editor.document.shapes.count, before)
        expect(h.editor.undoHistory.undoName != "Connect", "a step that did nothing")
        let picker = ConnectPicker(editor: h.editor, source: main)
        expect(picker?.rows.contains { if case .shape(let choice, _) = $0 { choice.candidate.id == far } else { false } } != true)
    },
    test("⇧↩ on a selected prompt, and Insert's item for it, make another on the same skill") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = kitBoard(pasteboard), it = skill(h, "a", at: .zero)
        h.editor.selection = it
        h.editor.perform(.trySkill)
        h.wait(1)
        h.editor.endEditing()
        let first = try require(h.editor.selection)
        expectEqual(h.editor.skills(triedBy: first).first, it)
        h.key(Chord(.return, .shift))
        h.wait(1)
        h.editor.endEditing()
        h.editor.selection = first
        h.editor.perform(.insertBeside)
        h.wait(1)
        let prompts = h.editor.document.shapes.filter { $0.kind == PromptCard.kind }
        expectEqual(prompts.map { h.editor.skills(triedBy: $0.id).first == it }, [true, true, true])
    },
    test("the dot on a skill's edge, let go on nothing, makes the prompt that tries it; its end dragged to another skill moves the try") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = kitBoard(pasteboard), it = skill(h, "a", at: .zero), other = skill(h, "b", at: CGPoint(x: 0, y: 400))
        h.editor.selection = it
        h.move(to: CGPoint(x: 200, y: 150))
        h.move(to: CGPoint(x: 412, y: 150))
        h.press(at: CGPoint(x: 412, y: 150))
        h.drag(to: CGPoint(x: 600, y: 160))
        h.drag(to: CGPoint(x: 800, y: 170))
        h.release()
        h.wait(1)
        let prompts = h.editor.document.shapes.filter { $0.kind == PromptCard.kind }
        expectEqual(prompts.count, 1)
        expectEqual(tries(h), [it])
        // The arrow's tail, dragged onto the other skill.
        let prompt = try require(prompts.first?.id), arrow = try require(h.editor.document.shapes.first { h.editor.registry.connectionEnds(of: $0)?.to == prompt })
        h.editor.endEditing()
        h.editor.selection = arrow.id
        let tail = try require(h.editor.shapeParts(of: arrow.id).first { $0.title.localizedCaseInsensitiveContains("start") }, "\(h.editor.shapeParts(of: arrow.id).map(\.title))")
        h.press(at: CGPoint(x: tail.rect.midX, y: tail.rect.midY))
        h.drag(to: CGPoint(x: 300, y: 400))
        h.drag(to: CGPoint(x: 200, y: 640))
        h.release()
        h.wait(1)
        expectEqual(tries(h), [other])
        h.editor.undo()
        expectEqual(tries(h), [it])
    },
    test("the dot let go on a prompt that's there joins it, and a prompt that tried another skill tries both") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = kitBoard(pasteboard), it = skill(h, "a", at: .zero), other = skill(h, "b", at: CGPoint(x: 0, y: 400))
        let prompt = ShapeRecord(PromptCard(frame: CGRect(x: 700, y: 100, width: 360, height: 100), text: "Write one."))
        h.editor.transact { $0.insert(prompt) }
        for (source, middle) in [(it, 150), (other, 550)] as [(ShapeID, CGFloat)] {
            h.editor.selection = source
            h.move(to: CGPoint(x: 200, y: middle))
            h.move(to: CGPoint(x: 412, y: middle))
            h.press(at: CGPoint(x: 412, y: middle))
            h.drag(to: CGPoint(x: 600, y: 160))
            h.drag(to: CGPoint(x: 850, y: 150))
            h.release()
            h.wait(1)
            expect(tries(h).contains(source), "\(tries(h))")
        }
        expectEqual(tries(h), [it, other])
        expectEqual(h.editor.document.shapes.filter { h.editor.registry.connectionEnds(of: $0) != nil }.count, 2)
        h.editor.undo()
        expectEqual(tries(h), [it])
    },
    test("two skills' arrows end one under the other in the order the skills stand, however they're placed, and never cross") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = kitBoard(pasteboard), lower = skill(h, "a", at: CGPoint(x: 0, y: 500)), upper = skill(h, "b", at: CGPoint(x: 100, y: -300))
        let prompt = ShapeRecord(PromptCard(frame: CGRect(x: 800, y: 100, width: 360, height: 100), text: "Write one."))
        h.editor.transact { $0.insert(prompt) }
        h.editor.transact { transaction in
            _ = transaction.join(prompt.id, to: lower, by: h.editor.registry)
            _ = transaction.join(prompt.id, to: upper, by: h.editor.registry)
        }
        h.wait(1)
        @MainActor func ends() throws -> [CGFloat] {
            try h.editor.joinedSkills(of: prompt.id).map { joined in
                let arrow = try require(joined.arrows.first), outline = try require(h.editor.shapeContext.geometry(of: arrow)).outline
                return try require(outline.max { $0.x < $1.x }).y - 100
            }
        }
        expectEqual(h.editor.skills(triedBy: prompt.id), [upper, lower])
        @MainActor func expectPlaces() throws {
            let found = try ends()
            expect(found.count == 2 && zip(found, [28, 50]).allSatisfy { abs($0 - CGFloat($1)) <= 2 }, "\(found)")
            // And each head comes in level, however far above or below its skill stands.
            for joined in h.editor.joinedSkills(of: prompt.id) {
                let geometry = try require(h.editor.arrowGeometry(of: try require(joined.arrows.first)))
                let wings = try require(geometry.arrowheads(strokeWidth: 3.5).first)
                expectClose((wings.wing.y + wings.otherWing.y) / 2, wings.tip.y, within: 1e-6)
            }
        }
        try expectPlaces()
        h.editor.transact { $0.update(upper, as: Skill.self) { $0.props.frame.origin.y = 1400 } }
        h.wait(1)
        expectEqual(h.editor.skills(triedBy: prompt.id), [lower, upper])
        try expectPlaces()
    },
    test("a skill on another board, picked at the skill row by its name, comes as a pill beside the card, joined, and is called as it is there") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = kitBoard(pasteboard), board = ShapeRecord(Subboard(frame: CGRect(x: 0, y: 0, width: 240, height: 160)))
        h.editor.transact { $0.insert(board) }
        var far = ShapeRecord(Skill(frame: CGRect(x: 0, y: 0, width: 400, height: 300)))
        far[TitleProperty.self] = "release-notes"
        h.editor.transact(on: BoardID(owner: board.id), "Skill") { transaction in
            transaction.insert(far)
            transaction.addFile(SkillFile(frame: CGRect(x: 24, y: 40, width: 340, height: 100), text: "---\nname: release-notes\n---\n# Notes\n"), at: .main, to: far.id)
        }
        let prompt = ShapeRecord(PromptCard(frame: CGRect(x: 800, y: 100, width: 360, height: 100), text: "Write what changed"))
        h.editor.transact { $0.insert(prompt) }
        try pickSkill(h, "release", on: prompt.id, at: "skill: none")
        expectEqual(h.editor.skills(triedBy: prompt.id), [far.id])
        let pill = try require(h.editor.joinedSkills(of: prompt.id).first?.end)
        expect(pill != far.id && h.editor.document[pill] != nil, "a pill on this board stands for it")
        expect(h.editor.shapeParts(of: prompt.id).contains { $0.title == "skill: release-notes" }, "\(h.editor.shapeParts(of: prompt.id).map(\.title))")
        h.editor.undo()
        expectEqual(h.editor.skills(triedBy: prompt.id), [])
        expect(h.editor.document[pill] == nil, "one step")
        // With a skill already beside the card, the pill takes a place its arrow reaches the card from without crossing that skill.
        let near = skill(h, "commit-message", at: CGPoint(x: 320, y: 100))
        h.editor.transact { _ = $0.join(prompt.id, to: near, by: h.editor.registry) }
        h.wait(1)
        try pickSkill(h, "release", on: prompt.id, at: "skill: commit-message")
        let second = try require(h.editor.joinedSkills(of: prompt.id).first { $0.end != near })
        let box = try require(h.editor.document[second.end]?.box), card = try require(h.editor.document[prompt.id]?.box)
        let skillBox = try require(h.editor.document[near]?.box)
        expect(box.maxX < card.minX && !box.intersects(skillBox), "on the arrow's side, off that skill: \(box)")
        let arrow = try require(h.editor.arrowGeometry(of: try require(second.arrows.first)))
        let line = try require(arrow.levelBody).measured(), inside = skillBox.insetBy(dx: 2, dy: 2)
        for step in 0...50 {
            let point = line.point(atFraction: CGFloat(step) / 50)
            expect(!inside.contains(point), "the arrow from \(box) crosses the skill at \(point)")
        }
    },
    test("a skill duplicated or pasted, on its board or another file's, is another of the next number, in no folder and no plugin's; a file cut and pasted in its skill is a file") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        for plugin in [nil, "/plugins/x"] as [String?] {
            let h = kitBoard(pasteboard), it = skill(h, "tidy", at: .zero, from: plugin)
            h.editor.selection = it
            h.editor.perform(.duplicate)
            h.wait(1)
            expectEqual(skills(h).map { $0[TitleProperty.self] }, ["tidy", "tidy-2"])
            let copy = try require(skills(h).last?.typed(as: Skill.self))
            expectEqual(copy.props.origin, nil)
            expectEqual(SkillContents(of: copy.id, on: h.editor.document)?.main.flatMap { FrontMatter($0.props.text)?.name }, "tidy-2")
            h.editor.undo()
            expectEqual(skills(h).count, 1, "one step")
            h.editor.selection = it
            h.editor.perform(.copy)
            h.editor.perform(.paste)
            h.wait(1)
            expectEqual(skills(h).map { $0[TitleProperty.self] }, ["tidy", "tidy-2"])
            let there = kitBoard(pasteboard)
            there.editor.perform(.paste)
            there.wait(1)
            expectEqual(skills(there).map { $0[TitleProperty.self] }, ["tidy"])
            expectEqual(skills(there).first.flatMap { SkillContents(of: $0.id, on: there.editor.document)?.files.count }, 1)
            expectEqual(skills(there).first?.typed(as: Skill.self)?.props.origin, nil)
        }
    },
    test("/skill lists New Skill, then the person's skills, and picking one opens it") {
        let pasteboard = NSPasteboard.withUniqueName()
        let home = URL(filePath: NSTemporaryDirectory()).appending(path: "prompt-kit-home-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer {
            pasteboard.releaseGlobally()
            try? FileManager.default.removeItem(at: home)
        }
        let root = home.appending(path: ".claude/skills/tidy", directoryHint: .isDirectory), elsewhere = home.appending(path: "elsewhere", directoryHint: .isDirectory)
        for (folder, name) in [(root, "tidy"), (elsewhere, "far")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try "---\nname: \(name)\ndescription: d\n---\n".write(to: folder.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        }
        let folders = SkillFolders(home: home, hands: FolderHands(pick: { _, _, picked in picked(elsewhere) }))
        let plugins = ShippedPlugins.plugins(pasteboard: pasteboard, model: ScriptedLanguageModel()).map { $0 is PromptsPlugin ? PromptsPlugin(folders: folders) : $0 }
        let editor = CanvasEditor(registry: try Registry(plugins: plugins), document: CanvasDocument(), scheduler: ManualScheduler())
        editor.turn(PromptKit.self, on: true)
        let (window, canvas) = windowed(editor)
        editor.viewportDidResize(to: canvas.bounds.size)
        @MainActor func choose(_ row: String) throws {
            window.makeFirstResponder(canvas)
            window.type("/")
            window.type("skill")
            spinRunLoop(until: { editor.service(SkillKeeper.self)?.isListing == false })
            window.press("\r")
            let rows = try require(editor.slashBar?.typing?.choices?.listed.map(\.title))
            expectEqual(rows, ["New Skill", "tidy", "Open Folder…"])
            window.type(row)
            window.press("\r")
        }
        try choose("tidy")
        expectEqual(editor.document.shapes.filter { $0.kind == Skill.kind }.map { $0[TitleProperty.self] }, ["tidy"])
        expectEqual(editor.undoHistory.undoName, "Open Skill")
        try choose("New")
        expectEqual(editor.document.shapes.filter { $0.kind == Skill.kind }.count, 2)
        expectEqual(editor.undoHistory.undoName, "Add Skill")
        // One that's in no listed place is picked in a panel.
        editor.endEditing()
        try choose("Open Folder")
        expect(editor.document.shapes.contains { $0.kind == Skill.kind && $0[TitleProperty.self] == "far" })
    },
])
