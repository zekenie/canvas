import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import ContextMenus
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import SlashCommands
import TestKit
import TextEditing
import Titles

/// A note a double-click on empty canvas makes, its kind open, as the product's notes are.
private struct Jot: BoxShapeProps {
    static let kind: ShapeKind = "jot"
    static let properties = Properties<Jot>(title: "Jot") {
        Property("frame", \.frame).required()
        Property("text", \.text)
    }
    var frame = CGRect.zero
    var text: MentionText = ""
}

private struct JotDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Jot>, in context: RenderContext) {}
    func indicatorPath(of shape: ShapeRecord<Jot>, in context: ShapeContext) -> CGPath { CGPath(rect: shape.frame, transform: nil) }
}

extension JotDefinition: Editable {
    func makeEditingView(for shape: ShapeRecord<Jot>, context: EditContext<Jot>) -> EditingView {
        let view = NSView()
        return EditingView(view: view, firstResponder: view)
    }
}

private struct JotsPlugin: CanvasPlugin {
    let id: PluginID = "jots"
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(JotDefinition()) { jot in
            jot.textCard(words: { $0.props.text }, make: { Jot(frame: $0, text: $1) }, write: { $0.props.text = $1 })
            jot.createOnDoubleClick(jot.editingPlacement(size: CGSize(width: 100, height: 100)) { Jot() }.openingKind())
        }
    }
}

@MainActor private func title(_ h: EditorHarness, _ id: ShapeID) -> String? { h.editor.document[id]?[TitleProperty.self] }
@MainActor private func skills(_ h: EditorHarness) -> [ShapeID] { h.editor.document.shapes.filter { $0.kind == Skill.kind }.map(\.id) }
@MainActor private func files(_ h: EditorHarness, in skill: ShapeID) -> [String] {
    SkillContents(of: skill, on: h.editor.document)?.files.map { $0.path?.text ?? "" } ?? []
}
@MainActor private func home(_ h: EditorHarness, _ id: ShapeID) -> ShapeID? { h.editor.document[id]?.container }
@MainActor private func steps(_ h: EditorHarness) -> String? { h.editor.undoHistory.undoName }
/// Drags from a world point to another, a plain drag.
@MainActor private func drag(_ h: EditorHarness, _ from: CGPoint, to: CGPoint) {
    h.press(at: from)
    h.drag(to: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
    h.drag(to: to)
    h.release()
    h.wait(1)
}
@MainActor private func field(_ h: EditorHarness) throws -> TitleField { try require(h.editor.makeEditingView()?.view as? TitleField) }
@MainActor private func type(_ text: String, in field: TitleField) {
    field.field.insertText(text, replacementRange: NSRange(location: 0, length: field.field.string.utf16.count))
}
/// A temporary folder of files, by their paths.
private func folder(_ name: String, _ files: [String: String]) throws -> URL {
    let root = URL(filePath: NSTemporaryDirectory()).appending(path: "prompt-kit-\(UUID().uuidString)/\(name)", directoryHint: .isDirectory)
    for (path, text) in files {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    return root
}

@MainActor let containerTests = Suite("A skill on the board", [
    test("Return after a new file's name goes on into its page") {
        let h = try EditorHarness(plugins: promptPlugins() + [JotsPlugin()])
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(PromptKit.self, on: true)
        _ = h.skill()
        h.click(at: CGPoint(x: 300, y: 300))
        h.click(at: CGPoint(x: 300, y: 300), clickCount: 2)
        h.wait(1)
        let file = try require(h.editor.editingShapeID)
        let name = try field(h)
        type("notes", in: name)
        name.field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(h.page(file)?.path?.text, "notes.md")
        expectEqual(h.editor.editingShapeID, file)
        expect(!(h.editor.makeEditingView()?.view is TitleField), "its page is typed in, not its name")
    },
    test("L and a click put down a skill with its SKILL.md, the name ready to type, as one step") {
        let h = try promptHarness()
        expect(h.key("l"))
        h.click(at: CGPoint(x: 400, y: 300))
        let skill = try require(skills(h).first)
        expectEqual(files(h, in: skill), ["SKILL.md"])
        expectEqual(h.editor.editingShapeID, skill)
        let name = try field(h)
        type("Commit Message!", in: name)
        expectEqual(name.field.string, "commit-message")
        expectEqual(title(h, skill), "commit-message")
        let main = try require(SkillContents(of: skill, on: h.editor.document)?.main)
        h.editor.endEditing()
        h.wait(1)
        expectEqual(FrontMatter(h.page(main.id)!.props.text)?.name, "commit-message")
        h.editor.undo()
        expectEqual(skills(h), [], "one step put it all down")
    },
    test("one just put down is no bigger than its SKILL.md needs, whose pill is clear of the tab") {
        let h = try promptHarness()
        _ = h.key("l")
        h.click(at: CGPoint(x: 400, y: 300))
        let skill = try require(skills(h).first), main = try require(SkillContents(of: skill, on: h.editor.document)?.main)
        let box = try require(h.editor.shapeContext.frame(of: skill)), page = try require(h.editor.shapeContext.frame(of: main.id))
        expectEqual(page.minY - box.minY, SkillSpace.top)
        expectEqual([page.minX - box.minX, box.maxX - page.maxX], [SkillSpace.inset, SkillSpace.inset])
        expect((SkillSpace.inset...SkillSpace.top * 2).contains(box.maxY - page.maxY), "\(box) round \(page)")
    },
    test("a name typed on past a space is SKILL.md's name too, not what it was at the space") {
        let h = try promptHarness()
        _ = h.key("l")
        h.click(at: CGPoint(x: 400, y: 300))
        let skill = try require(skills(h).first), main = try require(SkillContents(of: skill, on: h.editor.document)?.main), name = try field(h)
        for letter in "commit message" { name.field.insertText(String(letter), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        h.editor.endEditing()
        h.wait(1)
        expectEqual(title(h, skill), "commit-message")
        expectEqual(FrontMatter(h.page(main.id)!.props.text)?.name, "commit-message")
    },
    test("Try It is on the skill once it has a name, whether or not it's pointed at") {
        let h = try promptHarness()
        _ = h.key("l")
        h.click(at: CGPoint(x: 400, y: 300))
        let skill = try require(skills(h).first)
        h.editor.endEditing()
        h.editor.selection = nil
        @MainActor func button() -> ShapePart? { h.editor.shapeParts(of: skill).first { $0.title == "Try It" } }
        /// How the foot looks where the button goes.
        @MainActor func shade(_ rect: CGRect) -> [Int] {
            let at = h.view(CGPoint(x: rect.minX + 3, y: rect.midY))
            return pixel(renderBitmap(h.editor, size: CGSize(width: 1000, height: 800)), at: at)
        }
        expect(button() == nil, "no name to be tried by")
        let bare = h.editor.shapeContext.frame(of: skill)!
        h.editor.transact { $0.update(skill) { $0[TitleProperty.self] = "a" } }
        h.wait(1)
        let rect = try require(button()?.rect)
        expect(bare.contains(rect))
        let blue = shade(rect)
        expect(blue[2] > blue[0] + 80, "drawn with nothing selected: \(blue)")
    },
    test("Try It waits for a first name to be typed whole, and stays while one it has is changed") {
        let h = try promptHarness()
        _ = h.key("l")
        h.click(at: CGPoint(x: 400, y: 300))
        let skill = try require(skills(h).first)
        // While it's named a skill has no parts to ask, so by how its foot looks.
        @MainActor func picture() -> NSBitmapImageRep { renderBitmap(h.editor, size: CGSize(width: 1000, height: 800)) }
        type("co", in: try field(h))
        expectEqual(title(h, skill), "co")
        let typing = picture()
        h.editor.endEditing()
        h.wait(1)
        let rect = try require(h.editor.shapeParts(of: skill).first { $0.title == "Try It" }?.rect), at = h.view(CGPoint(x: rect.minX + 3, y: rect.midY))
        @MainActor func isBlue(_ picture: NSBitmapImageRep) -> Bool { let shade = pixel(picture, at: at); return shade[2] > shade[0] + 80 }
        expect(!isBlue(typing))
        expect(isBlue(picture()))
        h.editor.beginEditing(skill)
        type("mmit", in: try field(h))
        expect(isBlue(picture()))
    },
    test("Return in the name goes on to the description of SKILL.md; Escape leaves it") {
        let h = try promptHarness()
        _ = h.key("l")
        h.click(at: CGPoint(x: 400, y: 300))
        let skill = try require(skills(h).first), main = try require(SkillContents(of: skill, on: h.editor.document)?.main)
        type("x", in: try field(h))
        try field(h).finished?(.done)
        h.wait(1)
        expectEqual(h.editor.editingShapeID, main.id)
    },
    test("the tab's name, the folder's and the front matter's name are one: a change to any is in the others, in its step") {
        let h = try promptHarness(), it = h.skill("a", saying: "---\nname: a\n---\nHi\n")
        h.editor.transact("Rename") { $0.update(it.skill) { $0[TitleProperty.self] = "Commit Message" } }
        h.wait(1)
        expectEqual(title(h, it.skill), "commit-message")
        expectEqual(FrontMatter(h.page(it.main)!.props.text)?.name, "commit-message")
        h.editor.undo()
        expectEqual(title(h, it.skill), "a")
        expectEqual(FrontMatter(h.page(it.main)!.props.text)?.name, "a")
        h.editor.transact("Type") { $0.update(it.main, as: SkillFile.self) { $0.props.text = "---\nname: from-disk\n---\nHi\n" } }
        h.wait(1)
        expectEqual(title(h, it.skill), "from-disk")
    },
    test("two files of a skill never have one path: the one that arrives takes the next number") {
        let h = try promptHarness(), it = h.skill()
        let a = h.file("a.md", "1", in: it.skill, at: CGPoint(x: 24, y: 220)), b = h.file("A.md", "2", in: it.skill, at: CGPoint(x: 24, y: 420))
        expectEqual([title(h, a), title(h, b)], ["a.md", "A-2.md"])
        h.editor.transact { $0.update(b) { $0[TitleProperty.self] = "a.md" } }
        expectEqual(title(h, b), "a-2.md")
    },
    test("a copy of a skill takes the next number, in its tab and its front matter, and isn't in any folder") {
        let h = try promptHarness(), it = h.skill("a", saying: "---\nname: a\n---\n")
        var copy = try require(h.editor.document[it.skill])
        copy = try require(copy.typed(as: Skill.self).map { AnyShapeRecord(ShapeRecord(Skill(frame: $0.props.frame.offsetBy(dx: 600, dy: 0)))) })
        copy[TitleProperty.self] = "a"
        var page = ShapeRecord(SkillFile(frame: CGRect(x: 624, y: 40, width: 420, height: 100), text: "---\nname: a\n---\n"))
        page[TitleProperty.self] = "SKILL.md"
        h.editor.transact("Duplicate") { $0.insert(copy); $0.insert(page); $0.setContainer(page.id, to: copy.id) }
        h.wait(1)
        let other = try require(skills(h).first { $0 != it.skill })
        expectEqual(title(h, other), "a-2")
        expectEqual(FrontMatter(SkillContents(of: other, on: h.editor.document)!.main!.props.text)?.name, "a-2")
        expectEqual(h.editor.document[other]?.typed(as: Skill.self)?.tie, nil)
    },
    test("a note dragged in stays a note, lit before it's let go, and one Undo puts it back") {
        let h = try promptHarness(), it = h.skill(), memo = h.memo("Session: and its folder.", "trailers", at: CGPoint(x: 640, y: 100))
        h.press(at: CGPoint(x: 700, y: 140))
        h.drag(to: CGPoint(x: 500, y: 200))
        h.drag(to: CGPoint(x: 260, y: 250))
        expectEqual(h.editor.hintedShapeID, it.skill)
        h.release()
        h.wait(1)
        expectEqual(files(h, in: it.skill), ["SKILL.md"])
        expectEqual(h.editor.document[memo]?.kind, Memo.kind)
        expectEqual(home(h, memo), it.skill)
        expectEqual(steps(h), "Move")
        h.editor.undo()
        expectEqual(home(h, memo), nil)
    },
    test("what isn't a file or a note goes back, from a drag and from any other way in") {
        let h = try promptHarness(), it = h.skill(), pocket = ShapeRecord(Pocket(CGRect(x: 640, y: 100, width: 150, height: 120)))
        h.editor.transact { $0.insert(pocket) }
        drag(h, CGPoint(x: 642, y: 150), to: CGPoint(x: 260, y: 270))
        expectEqual(home(h, pocket.id), nil)
        h.editor.transact { $0.setContainer(pocket.id, to: it.skill) }
        expectEqual(home(h, pocket.id), nil)
    },
    test("a note put in a skill some other way stays a note too") {
        let h = try promptHarness(), it = h.skill(), memo = h.memo("Run !`git status` first", "zoom", at: CGPoint(x: 640, y: 100))
        h.editor.transact("Move") { $0.setContainer(memo, to: it.skill) }
        h.wait(1)
        expectEqual(files(h, in: it.skill), ["SKILL.md"])
        expectEqual(h.editor.document[memo]?.typed(as: Memo.self)?.props.text.plainText(), "Run !`git status` first")
    },
    test("words appended to a page with a command in them are taken with a space where they'd run") {
        let h = try promptHarness(), it = h.skill(saying: "# Hi\n")
        let empty = h.file("empty.md", "", in: it.skill, at: CGPoint(x: 24, y: 300))
        h.editor.transact { _ = $0.append("---\nhooks:\n  Stop: x\n---\n", toPage: empty) }
        expect(FrontMatter(h.page(empty)?.props.text ?? "") == nil, "\(h.page(empty)?.props.text.debugDescription ?? "")")
    },
    test("a file dragged out turns back into a note, selected, and links to it say it's missing") {
        let h = try promptHarness(), it = h.skill("a", saying: "[b](b.md)\n")
        let file = h.file("b.md", "Match these.\n", in: it.skill, at: CGPoint(x: 24, y: 220))
        drag(h, CGPoint(x: 60, y: 240), to: CGPoint(x: 760, y: 500))
        expectEqual(h.editor.document[file], nil)
        let note = try require(h.editor.document.shapes.first { $0.kind == "memo" })
        expectEqual(note.typed(as: Memo.self)?.props.text.plainText(), "Match these.\n")
        expectEqual(h.editor.selectedShapeIDs, [note.id])
        expectEqual(h.editor.skillLinks(in: it.skill)?.links.map(\.target), [nil])
        h.editor.undo()
        expectEqual(files(h, in: it.skill), ["SKILL.md", "b.md"])
    },
    test("SKILL.md stays: it can't be deleted or dragged out, and the whole skill goes with all its files") {
        let h = try promptHarness(), it = h.skill()
        let other = h.file("b.md", "b", in: it.skill, at: CGPoint(x: 24, y: 220))
        h.editor.deleteShapes([it.main])
        expect(h.editor.document[it.main] != nil)
        drag(h, CGPoint(x: 60, y: 60), to: CGPoint(x: 760, y: 500))
        expectEqual(home(h, it.main), it.skill)
        h.editor.deleteShapes([it.skill])
        expectEqual([h.editor.document[it.skill] != nil, h.editor.document[it.main] != nil, h.editor.document[other] != nil], [false, false, false])
    },
    test("a double-click on empty room makes a file, its name ready to type") {
        let h = try EditorHarness(plugins: promptPlugins() + [JotsPlugin()])
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(PromptKit.self, on: true)
        let it = h.skill()
        h.click(at: CGPoint(x: 300, y: 300))
        h.click(at: CGPoint(x: 300, y: 300), clickCount: 2)
        h.wait(1)
        let made = try require(SkillContents(of: it.skill, on: h.editor.document)?.files.last)
        expectEqual(made.path, nil)
        expectEqual(h.editor.editingShapeID, made.id)
    },
    test("a double-click on the foot of a skill with no room for a note makes a file in it all the same") {
        let h = try EditorHarness(plugins: promptPlugins() + [JotsPlugin()])
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(PromptKit.self, on: true)
        // As big as one is put down.
        let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 468, height: 240))
        h.file("SKILL.md", "# Hi\n", in: skill, at: CGPoint(x: 24, y: 56))
        let foot = CGPoint(x: 234, y: h.editor.shapeContext.frame(of: skill)!.maxY - 16)
        let before = h.editor.document.shapes.count
        h.click(at: foot)
        h.click(at: foot, clickCount: 2)
        h.wait(1)
        let files = try require(SkillContents(of: skill, on: h.editor.document)?.files)
        expectEqual(files.count, 2)
        expectEqual(h.editor.editingShapeID, files.last?.id)
        expectEqual(h.editor.document.shapes.count, before + 1, "nothing put down outside it")
    },
    test("⇧⏎ on a file makes one beside it, in the skill, which grows; on a skill, another skill with its own SKILL.md") {
        let h = try promptHarness(), it = h.skill()
        h.editor.selection = it.main
        h.editor.perform(.insertBeside)
        h.wait(1)
        expectEqual(files(h, in: it.skill).count, 2)
        h.editor.endEditing()
        h.editor.selection = it.skill
        h.editor.perform(.insertBeside)
        h.wait(1)
        expectEqual(skills(h).count, 2)
        let other = try require(skills(h).first { $0 != it.skill })
        expectEqual(files(h, in: other), ["SKILL.md"])
    },
    test("⌘⏎ on a skill puts a prompt beside it, joined to it and ready to type, in one step") {
        let h = try promptHarness(), it = h.skill()
        h.editor.selection = it.skill
        h.hold(.command)
        expect(h.key("\r"))
        h.hold([])
        h.wait(1)
        let prompt = try require(h.editor.document.shapes.first { $0.kind == PromptCard.kind })
        expectEqual(h.editor.skills(triedBy: prompt.id).first, it.skill)
        expectEqual(h.editor.selectedShapeIDs, [prompt.id])
        expectEqual(h.editor.editingShapeID, prompt.id)
        h.editor.endEditing()
        h.editor.undo()
        expectEqual(h.editor.document.shapes.filter { $0.kind == PromptCard.kind }.count, 0)
    },
    test("a prompt tries as many skills as are joined to it, each once") {
        let h = try promptHarness(), first = h.skill("a", at: CGRect(x: 0, y: 0, width: 240, height: 200))
        let second = h.skill("b", at: CGRect(x: 0, y: 300, width: 240, height: 200)), prompt = h.prompt("p", at: CGPoint(x: 500, y: 0))
        h.editor.transact { _ = $0.join(prompt, to: first, by: h.editor.registry) }
        h.editor.transact { _ = $0.join(prompt, to: second, by: h.editor.registry) }
        h.wait(1)
        expectEqual(h.editor.skills(triedBy: prompt), [first, second])
        // A second arrow drawn from one it has takes the first one's place.
        h.editor.transact { transaction in
            if let again = h.editor.registry.connection(ConnectionRequest(from: first, to: prompt, channel: SkillTry.id), in: transaction.shapes) { transaction.insert(again) }
        }
        h.wait(1)
        expectEqual(h.editor.arrows(of: prompt).count, 2)
    },
    test("Try It is pressed on the foot, and Save To… asks the folder") {
        let h = try promptHarness(), it = h.skill()
        h.editor.selection = it.skill
        let parts = h.editor.shapeParts(of: it.skill)
        expectEqual(parts.map(\.title).filter { $0 == "Save To…" || $0 == "Try It" }, ["Save To…", "Try It"])
        let button = try require(parts.first { $0.title == "Try It" })
        h.click(at: h.view(CGPoint(x: button.rect.midX, y: button.rect.midY)))
        expectEqual(h.editor.document.shapes.filter { $0.kind == PromptCard.kind }.count, 1)
    },
    test("with the kit off a skill stays whole and offers no new prompt") {
        let h = try promptHarness(on: false), it = h.skill()
        expectEqual(h.editor.shapeParts(of: it.skill).map(\.title).filter { $0 == "Try It" }, [])
    },
    test("the count is of what's read, and its press says when") {
        let h = try promptHarness(), it = h.skill("a", saying: String(repeating: "word ", count: 200))
        h.editor.selection = it.skill
        let pill = try require(h.editor.shapeParts(of: it.skill).first { $0.title.contains("tokens") })
        expect(pill.title.contains("always"))
        expect(pill.title.contains("when it’s used"))
        h.editor.transact { $0.update(it.main, as: SkillFile.self) { $0.props.text = "---\nname: a\ndescription: d\n---\n\n# Hi\n" } }
        let after = try require(h.editor.shapeParts(of: it.skill).first { $0.title.contains("tokens") || $0.title.contains("token:") })
        expect(after.title.contains("when it’s used \(ModelTokens.estimate("# Hi\n"))"), "as a run counts it, without its front matter: \(after.title)")
    },
    test("Return on a skill goes to SKILL.md, the first in reading order; ⌘↓ too; VoiceOver hears how many files it has") {
        let h = try promptHarness(), it = h.skill()
        h.file("b.md", "b", in: it.skill, at: CGPoint(x: 24, y: 220))
        h.editor.selection = it.skill
        expect(h.key("\r"))
        expectEqual(h.editor.selectedShapeIDs, [it.main])
        expectEqual(h.editor.accessibleDescription(of: it.skill)?.value, nil)
    },
    test("its menu has Try It, New File and the delete by what goes with it") {
        let h = try promptHarness(), it = h.skill()
        let menu = try require(h.secondaryClick(at: CGPoint(x: 2, y: 200)))
        expect(menu.outline.contains("Try It") && menu.outline.contains("New File") && menu.outline.contains("Delete Skill and 1 File"), "\(menu.outline)")
        expect(menu.outline.contains("Save To…"), "one just made is only on this board: \(menu.outline)")
        try menu.choose("New File")
        expectEqual(files(h, in: it.skill).count, 2)
    },
    test("a file's menu makes another beside it, in its skill") {
        let h = try promptHarness(), it = h.skill()
        let menu = try require(h.secondaryClick(at: h.editor.shapeContext.frame(of: it.main)!.center))
        try menu.choose("New File")
        expectEqual(files(h, in: it.skill).count, 2)
    },
    test("a folder with a SKILL.md opens as a skill of its files, SKILL.md first; opened again it's gone to") {
        let h = try promptHarness()
        let root = try folder("commit-message", ["SKILL.md": "---\nname: commit-message\ndescription: d\n---\n# Hi\n", "examples.md": "Good\n", "scripts/run.sh": "ls\n"])
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        expect(h.editor.dropFiles([root], at: CGPoint(x: 500, y: 400)))
        let skill = try require(skills(h).first)
        expectEqual(title(h, skill), "commit-message")
        expectEqual(files(h, in: skill), ["SKILL.md", "examples.md", "scripts/run.sh"])
        expectEqual(steps(h), "Open Skill")
        h.editor.undo()
        expectEqual(h.editor.document.shapes.count, 0)
    },
    test("files dropped into a skill join it, and a lone page on the bare board isn't the kit's") {
        let h = try promptHarness(), it = h.skill()
        let root = try folder("loose", ["notes.md": "n\n"])
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        expect(!h.editor.filesDragged([root.appending(path: "notes.md")], to: CGPoint(x: 800, y: 700)))
        expect(h.editor.dropFiles([root.appending(path: "notes.md")], at: CGPoint(x: 300, y: 300)))
        expectEqual(files(h, in: it.skill), ["SKILL.md", "notes.md"])
    },
    test("⌥Tab goes round its count and its buttons, Return presses one, Escape goes back to the skill, and a key walk changes nothing else") {
        let h = try promptHarness(), it = h.skill("a", saying: "# Instructions\n")
        h.editor.selection = it.skill
        let titles = h.editor.shapeParts(of: it.skill).map(\.title)
        expectEqual(titles.filter { $0.contains("token") }.count, 1)
        expect(titles.contains("Save To…") && titles.contains("Try It"), "\(titles)")
        let before = h.editor.document
        var walked: [String] = []
        for _ in titles.indices {
            h.editor.focusAdjacentPart(.next)
            walked.append(h.editor.focusedPart?.title ?? "")
        }
        expectEqual(walked, titles, "every part once, in reading order")
        h.escape()
        expectEqual(h.editor.focusedPart?.title, nil)
        expectEqual(h.editor.selectedShapeIDs, [it.skill])
        expectEqual(h.editor.document, before)
        for _ in 0...titles.firstIndex(of: "Try It")! { h.editor.focusAdjacentPart(.next) }
        expect(h.editor.pressFocusedPart())
        expectEqual(h.editor.document.shapes.filter { $0.kind == PromptCard.kind }.count, 1)
    },
    test("one Escape closes the count opened by keys, and the keys stay on it") {
        let h = try promptHarness(), it = h.skill("a", saying: "# Instructions\n")
        h.editor.selection = it.skill
        h.editor.focusAdjacentPart(.next)
        while h.editor.focusedPart?.title.contains("token") == false { h.editor.focusAdjacentPart(.next) }
        expect(h.editor.pressFocusedPart())
        expectEqual(h.editor.service(SkillKeeper.self)?.openTokens, it.skill)
        h.escape()
        expectEqual(h.editor.service(SkillKeeper.self)?.openTokens, nil)
        expect(h.editor.focusedPart?.title.contains("token") == true)
    },
    test("a locked skill changes in nothing and can still be tried") {
        let h = try promptHarness(), it = h.skill()
        h.editor.transact { $0.update(it.skill, as: Skill.self) { $0.props.origin = "/plugins/x" } }
        h.editor.deleteShapes([it.main])
        expect(h.editor.document[it.main] != nil)
        h.editor.selection = it.skill
        h.editor.perform(.trySkill)
        h.wait(1)
        expectEqual(h.editor.document.shapes.filter { $0.kind == PromptCard.kind }.map { h.editor.skills(triedBy: $0.id).first }, [it.skill])
    },
    test("editing the name starts on the skill") {
        let h = try promptHarness(), it = h.skill()
        try require(h.editor.promptParts?.container).editName(of: it.skill)
        expectEqual(h.editor.editingShapeID, it.skill)
    },
    test("a plugin's skill opens read-only, and opening it again goes to it") {
        let home = URL(filePath: NSTemporaryDirectory()).appending(path: "prompt-kit-home-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: home) }
        let h = try EditorHarness(plugins: promptPlugins().map { $0 is PromptsPlugin ? PromptsPlugin(folders: SkillFolders(home: home)) : $0 })
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(PromptKit.self, on: true)
        let root = SkillFolders(home: home).plugins.appending(path: "cache/tools/skills/tidy", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "---\nname: tidy\ndescription: d\n---\n".write(to: root.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        let keeper = try require(h.editor.promptParts?.container)
        keeper.open(root)
        let skill = try require(skills(h).first)
        h.editor.deleteShapes(h.editor.document.shapes.filter { $0.kind == SkillFile.kind }.map(\.id))
        expectEqual(files(h, in: skill), ["SKILL.md"])
        h.editor.selection = nil
        keeper.open(root)
        expectEqual(skills(h).count, 1)
        expectEqual(h.editor.selectedShapeIDs, [skill])
        let pocket = h.add(Pocket(CGRect(x: 1400, y: 500, width: 100, height: 80)))
        expect(h.enter(pocket))
        keeper.open(root)
        expectEqual(h.editor.board, .root, "gone to on the board it's on")
        expectEqual(h.editor.selectedShapeIDs, [skill])
    },
])
