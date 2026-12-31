import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Find
import Keyboard
import Mentions
import Prompts
import TestKit
import Titles

@MainActor let kindTests = Suite("The three kinds", [
    test("the kit is off in a file until it's turned on, and its tools are Skill L and Prompt M; a file has no tool") {
        let h = try promptHarness(on: false), registry = h.editor.registry
        expect(!h.editor.isOn(PromptKit.self))
        expectEqual(registry.tools.filter { registry.kit(ofTool: $0.id) == PromptKit.id }.map { registry.help(for: $0) }, ["Skill (L)", "Prompt (M)"])
        expectEqual(registry.tools.contains { $0.id == ToolID(placing: SkillFile.kind) }, false)
        expectEqual([Skill.kind, SkillFile.kind, PromptCard.kind].map { registry.label(of: $0).name }, ["Skill", "Skill File", "Prompt"])
    },
    test("a board with one of each, all they hold given, saves and reads back the same") {
        let h = try promptHarness(), codec = BoardCodec(registry: h.editor.registry)
        let skill = h.skill("commit-message", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let file = h.file("SKILL.md", "# Hi\r\n<!--pull:a-->", in: skill, at: CGPoint(x: 40, y: 40))
        h.asset("run.sh", FileAsset(size: 2, hash: "ab", mode: 0o755, firstLines: "ls", base64: "bHM="), in: skill, at: CGPoint(x: 40, y: 300))
        let prompt = h.prompt("Write for {{change}}", at: CGPoint(x: 1000, y: 0))
        for place in [SkillPlace.project(".claude/skills/commit-message"), .personal("commit-message"), .path("/a/b")] {
            h.editor.transact("Fill") { tx in
                tx.update(skill, as: Skill.self) { $0.props.folder = SkillTie(owner: skill, place: place)
                    // A skill with an origin is only read, so it's given last.
                    if place == .path("/a/b") { $0.props.origin = "tools" } }
                tx.update(file, as: SkillFile.self) { $0.props.open = ["hi"]; $0.props.links = [PageLink(path: "a.md", anchor: "b", target: file), PageLink(path: "c.md")] }
                tx.update(prompt, as: PromptCard.self) {
                    $0.props.blanks = [PromptBlank(name: "change", values: [PromptValue(card: file, label: "SKILL.md")])]
                    $0.props.models = ["claude-opus-5-5"]
                    $0.props.effort = "high"
                }
            }
            let read = try codec.decode(try codec.encode(h.editor.file)).file
            expectEqual(read.root.shapes.map(\.id), h.editor.document.shapes.map(\.id))
            expectEqual(read.root[skill]?.typed(as: Skill.self)?.props, h.editor.document[skill]?.typed(as: Skill.self)?.props)
            expectEqual(read.root[skill]?.typed(as: Skill.self)?.tie?.place, place)
            expectEqual(read.root[file]?.typed(as: SkillFile.self)?.props, h.editor.document[file]?.typed(as: SkillFile.self)?.props)
            expectEqual(read.root[prompt]?.typed(as: PromptCard.self)?.props, h.editor.document[prompt]?.typed(as: PromptCard.self)?.props)
        }
    },
    test("a copy of a saved skill is saved nowhere, and what it names in itself is its own") {
        let h = try promptHarness()
        let skill = h.skill("a", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let file = h.file("SKILL.md", "[b](b.md)", in: skill, at: CGPoint(x: 40, y: 40)), other = h.file("b.md", "", in: skill, at: CGPoint(x: 40, y: 200))
        h.editor.transact("Tie") { tx in
            tx.update(skill, as: Skill.self) { $0.props.folder = SkillTie(owner: skill, place: .personal("a")) }
            tx.update(file, as: SkillFile.self) { $0.props.links = [PageLink(path: "b.md", target: other)] }
        }
        // As a paste makes one: each shape under another id, what they name in each other renamed with them.
        let ids = [skill: ShapeID(), file: ShapeID(), other: ShapeID()]
        let copies = h.editor.document.shapes.map { shape in
            (shape.remappingReferences({ ids[$0] }, in: h.editor.shapeContext) ?? shape).copy(as: ids[shape.id]!, container: shape.container.flatMap { ids[$0] })
        }
        h.editor.transact("Paste") { tx in copies.forEach { tx.insert($0) } }
        let copy = try require(h.editor.document[ids[skill]!]?.typed(as: Skill.self))
        expectEqual(copy.tie, nil)
        expect(copy.props.folder != nil)
        let contents = try require(SkillContents(of: copy.id, on: h.editor.document))
        expectEqual(contents.files.count, 2)
        expectEqual(contents.main?.props.links.first?.target, contents[try require(FilePath("b.md"))]?.id)
    },
    test("deleting a skill takes its files, and undo brings them back") {
        let h = try promptHarness()
        let skill = h.skill("a", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        h.file("SKILL.md", "", in: skill, at: CGPoint(x: 40, y: 40))
        h.editor.transact("Delete") { $0.delete([skill]) }
        expectEqual(h.editor.document.shapes.count, 0)
        h.editor.undo()
        expectEqual(h.editor.document.shapes.count, 2)
    },
    test("a card's height is its text's, and it only gets wider by hand") {
        let h = try promptHarness()
        let skill = h.skill("a", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let short = h.file("SKILL.md", "One", in: skill, at: CGPoint(x: 40, y: 40)), before = try require(h.editor.shapeContext.frame(of: short)).height
        h.editor.transact("Type") { $0.update(short, as: SkillFile.self) { $0.props.text = "One\nTwo\nThree" } }
        expect(try require(h.editor.shapeContext.frame(of: short)).height > before)
    },
    test("each draws, in both appearances and as a skeleton") {
        let h = try promptHarness()
        let skill = h.skill("a", at: CGRect(x: 40, y: 40, width: 500, height: 400))
        h.file("SKILL.md", "Words", in: skill, at: CGPoint(x: 60, y: 80))
        h.prompt("Ask", at: CGPoint(x: 600, y: 80))
        for dark in [false, true] {
            let picture = renderBitmap(h.editor, size: CGSize(width: 1000, height: 800), dark: dark)
            let board = picture.colorAt(x: 990, y: 790)
            for point in [(300, 300), (400, 100), (900, 90)] { expect(picture.colorAt(x: point.0, y: point.1) != board, "\(point)") }
        }
        h.zoom(to: 0.05)
        _ = renderBitmap(h.editor, size: CGSize(width: 1000, height: 800))
    },
    test("Find finds a file's and a prompt's words, on their line") {
        let h = try promptHarness()
        let skill = h.skill("a", at: CGRect(x: 0, y: 0, width: 900, height: 700))
        let file = h.file("notes.md", "One\nneedle", in: skill, at: CGPoint(x: 40, y: 40)), prompt = h.prompt("A needle", at: CGPoint(x: 1000, y: 0))
        // A page starts nearer its card's top than a prompt's words do.
        for (id, top) in [(file, 10 + 18), (prompt, 14)] as [(ShapeID, CGFloat)] {
            let found = try require(h.editor.findWords("needle", on: id)), rect = try require(h.editor.rects(of: found).first)
            let frame = try require(h.editor.shapeContext.frame(of: id))
            expectEqual(rect.minY, frame.minY + top)
        }
    },
    test("what the parts tell each other is kept for the file, and lays its page out again") {
        let h = try promptHarness()
        let skill = h.skill("a", at: CGRect(x: 0, y: 0, width: 900, height: 700)), page = h.file("SKILL.md", "", in: skill, at: CGPoint(x: 40, y: 40))
        let board = try require(h.editor.promptBoard)
        expectEqual(h.editor.shapeContext.layoutInput(PageReading.key, of: h.editor.document[page]!), PageReading())
        board.say(["a": .mistake("no", last: [PulledLine("x")])], of: page)
        board.say(newLines: [0], of: page)
        expectEqual(board.answer(to: "a", on: page)?.lines, [PulledLine("x")])
        expectEqual(h.editor.shapeContext.layoutInput(PageReading.key, of: h.editor.document[page]!), PageReading(pulls: ["a": .mistake("no", last: [PulledLine("x")])], newLines: [0]))
        board.say(newLines: [], of: page)
        expectEqual(board.newLines(of: page), [])
    },
    test("a skill's folder is the project's, the person's or where it's said to be") {
        let folders = SkillFolders(home: URL(filePath: "/home", directoryHint: .isDirectory)), project = URL(filePath: "/work", directoryHint: .isDirectory)
        expectEqual(folders.folder(at: .project(".claude/skills/a"), project: project)?.path, "/work/.claude/skills/a")
        expectEqual(folders.folder(at: .project(".claude/skills/a"), project: nil), nil)
        expectEqual(folders.folder(at: .personal("a"), project: nil)?.path, "/home/.claude/skills/a")
        expectEqual(folders.folder(at: .path("/x/a"), project: nil)?.path, "/x/a")
    },
])
