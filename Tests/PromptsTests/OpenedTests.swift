import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import Foundation
import Prompts
import LanguageModels
import Selection
import TestKit
import Titles

/// A skill as it's opened from its folder: its page folded to its sections, every other file a line beside it.
private let mainPage = """
---
name: tidy
description: \(String(repeating: "Tidy a thing and then tidy it again. ", count: 12))
---
# Tidying

What comes before the sections.

## First
Read [zebra.md](zebra.md) and then [apple.md](docs/apple.md).
\(String(repeating: "A line.\n", count: 40))
### Deeper
More of it.

## Second
\(String(repeating: "Another line.\n", count: 30))
"""

@MainActor private final class Opened {
    let h: EditorHarness
    let skill: ShapeID
    private let home: URL

    init(copying real: URL? = nil, ofPlugin: Bool = false) throws {
        home = URL(filePath: NSTemporaryDirectory()).appending(path: "prompt-kit-home-\(UUID().uuidString)", directoryHint: .isDirectory)
        let folders = SkillFolders(home: home)
        h = try EditorHarness(plugins: promptPlugins().map { $0 is PromptsPlugin ? PromptsPlugin(folders: folders) : $0 })
        h.editor.viewportDidResize(to: CGSize(width: 1100, height: 800))
        h.editor.turn(PromptKit.self, on: true)
        let root = home.appending(path: ofPlugin ? ".claude/plugins/acme/tidy" : ".claude/skills/tidy", directoryHint: .isDirectory)
        if let real {
            try FileManager.default.createDirectory(at: root.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: real, to: root)
        } else {
        try FileManager.default.createDirectory(at: root.appending(path: "docs"), withIntermediateDirectories: true)
        try mainPage.write(to: root.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        try "# Zebra\n## Stripes\nblack and white\n".write(to: root.appending(path: "zebra.md"), atomically: true, encoding: .utf8)
        try "Apples.\n".write(to: root.appending(path: "docs/apple.md"), atomically: true, encoding: .utf8)
        try "Nobody says this.\n".write(to: root.appending(path: "loose.md"), atomically: true, encoding: .utf8)
        }
        try require(h.editor.promptParts?.container).open(root)
        skill = try require(h.editor.document.shapes.first { $0.kind == Skill.kind }?.id)
        h.wait(1)
    }

    isolated deinit { try? FileManager.default.removeItem(at: home) }

    func file(_ path: String) throws -> ShapeID {
        try require(SkillContents(of: skill, on: h.editor.document)?.files.first { $0.path?.text == path }?.id)
    }
    func fold(_ path: String) throws -> FileFold? { try h.editor.document[file(path)]?.typed(as: SkillFile.self)?.props.fold }
    func frame(_ path: String) throws -> CGRect { try require(h.editor.shapeContext.frame(of: file(path))) }
    func titles(_ path: String) throws -> [String] { try h.editor.shapeParts(of: file(path)).map(\.title) }
    func press(_ title: String, of path: String) throws {
        let found = try h.editor.shapeParts(of: file(path)).first { $0.title == title }, all = try titles(path)
        try require(found, "no part “\(title)”: \(all)").press(h.editor)
        h.wait(1)
    }
    func click(_ world: CGPoint) {
        h.click(at: h.view(world))
        h.wait(1)
    }
}

@MainActor let openedTests = Suite("A skill opened from its folder", [
    test("its page shows the sections under its title, and every other file is a line in one column, in the order it's named") {
        let o = try Opened()
        expectEqual(try o.fold("SKILL.md"), .card)
        let titles = try o.titles("SKILL.md")
        expect(titles.contains("First, collapsed") && titles.contains("Second, collapsed"), "\(titles)")
        expect(!titles.contains { $0.hasPrefix("Tidying") || $0.hasPrefix("Deeper") }, "\(titles)")
        let main = try o.frame("SKILL.md")
        let column = try ["zebra.md", "docs/apple.md", "loose.md"].map { path in
            let fold = try o.fold(path)
            expectEqual(fold, .line)
            return try o.frame(path)
        }
        expectEqual(column.map(\.height), [36, 36, 36])
        expectEqual(Set(column.map(\.minX)).count, 1)
        expect(column[0].minX >= main.maxX + 40)
        expectEqual(column.map(\.minY), [main.minY, main.minY + 48, main.minY + 96])
        expect(try o.h.editor.titlePillRect(of: o.file("zebra.md")) == nil)
        expect(try o.h.editor.titlePillRect(of: o.file("SKILL.md")) != nil)
    },
    test("a plugin's, which can't open a line, has its files as whole cards, none over another") {
        let o = try Opened(ofPlugin: true)
        expect(o.h.editor.isReadOnly(o.skill))
        let paths = ["SKILL.md", "zebra.md", "docs/apple.md", "loose.md"]
        for path in paths { expectEqual(try o.fold(path), .card) }
        let frames = try paths.map(o.frame)
        for (at, frame) in frames.enumerated() { expect(!frames.dropFirst(at + 1).contains { $0.intersects(frame) }, "\(frames)") }
    },
    test("a deeper heading shows once the one above it is open") {
        let o = try Opened()
        try o.press("First, collapsed", of: "SKILL.md")
        expect(try o.titles("SKILL.md").contains("Deeper, collapsed"))
        try o.press("First, expanded", of: "SKILL.md")
        expect(try !o.titles("SKILL.md").contains("Deeper, collapsed"))
    },
    test("a line opens by its disclosure, by a click on its name once selected and by Return, and closes again, each a step Undo takes back") {
        let o = try Opened()
        let zebra = try o.file("zebra.md"), line = try o.frame("zebra.md")
        o.h.editor.selection = nil
        o.click(CGPoint(x: line.midX, y: line.midY))
        expectEqual(o.h.editor.selection, zebra, "a click only selects")
        expectEqual(try o.fold("zebra.md"), .line)
        o.click(CGPoint(x: line.midX, y: line.midY))
        expectEqual(try o.fold("zebra.md"), .opened)
        expect(try o.titles("zebra.md").contains("Stripes, collapsed"))
        expect(try o.frame("zebra.md").height > line.height)
        let under = try o.frame("docs/apple.md").minY, above = try o.frame("zebra.md").maxY
        expect(under >= above, "what's under it makes room")
        o.click(CGPoint(x: line.midX, y: line.midY))
        expectEqual(try o.fold("zebra.md"), .line)
        o.h.editor.undo()
        expectEqual(try o.fold("zebra.md"), .opened)
        o.h.editor.redo()
        expectEqual(try o.fold("zebra.md"), .line)
        o.h.editor.selection = zebra
        _ = o.h.key("\r")
        // The canvas makes the view of what begins to be edited.
        _ = o.h.editor.makeEditingView()
        // Editing ends, and the card opens, a turn later: waited for, as no fixed time is sure to hold one on a busy machine.
        spinRunLoop(until: { o.h.editor.editingShapeID == nil })
        expectEqual(try o.fold("zebra.md"), .opened)
        expectEqual(o.h.editor.editingShapeID, nil)
        o.h.editor.selection = try o.file("loose.md")
        try o.press("loose.md, headings, collapsed", of: "loose.md")
        expectEqual(try o.fold("loose.md"), .opened)
    },
    test("a locked file's line neither opens nor shakes the step history") {
        let o = try Opened()
        let zebra = try o.file("zebra.md")
        o.h.editor.transact { $0.update(zebra) { $0[Frozen.self] = true } }
        let step = o.h.editor.undoHistory.undoName
        o.h.editor.service(PageHooks.self)?.edit(zebra)
        o.h.wait(1)
        expectEqual(o.h.editor.undoHistory.undoName, step)
    },
    test("a long description is cut to two lines, opens by its disclosure, and typing in it keeps it open") {
        let o = try Opened()
        let main = try o.file("SKILL.md"), short = try o.frame("SKILL.md").height
        try o.press("description, collapsed", of: "SKILL.md")
        expect(try o.frame("SKILL.md").height > short)
        try o.press("description, expanded", of: "SKILL.md")
        expectEqual(try o.frame("SKILL.md").height, short)
        let turn = try require(o.h.editor.shapeParts(of: main).first { $0.title == "description, collapsed" }).rect
        let page = try TypedPage(o.h, main, at: CGPoint(x: turn.minX - 20, y: turn.midY))
        try page.text("description").insertText(" More.", replacementRange: NSRange(location: NSNotFound, length: 0))
        o.h.editor.endEditing()
        o.h.wait(1)
        expect(try o.titles("SKILL.md").contains("description, expanded"))
    },
    test("the count on the skill is all its files, and a link to a heading opens what it's under") {
        let o = try Opened()
        let token = try require(o.h.editor.shapeParts(of: o.skill).first { $0.title.contains("token") })
        let total = try ["SKILL.md", "zebra.md", "docs/apple.md", "loose.md"].reduce(0) { sum, path in
            // `SKILL.md` as a run sends it, without its front matter.
            let text = try require(o.h.editor.document[o.file(path)]?.typed(as: SkillFile.self)).props.text
            return sum + ModelTokens.estimate(path == "SKILL.md" ? FrontMatter.body(of: text) : text)
        }
        expect(token.title.hasPrefix("\(total) tokens"), "\(token.title), \(total)")
        let zebra = try o.file("zebra.md")
        o.h.editor.service(PageHooks.self)?.follow(PagePill(label: "z", target: zebra, anchor: "stripes"))
        o.h.wait(1)
        expectEqual(try o.fold("zebra.md"), .opened)
        expect(try o.titles("zebra.md").contains("Stripes, expanded"))
    },
    test("the repository's canvas skill, opened, is drawn to be looked at") {
        guard shotsFolder != nil else { return }
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let o = try Opened(copying: repository.appending(path: ".claude/skills/canvas"))
        o.h.wait(500)
        let size = CGSize(width: 1100, height: 800)
        try shoot(renderBitmap(o.h.editor, size: size, scale: 2), "opened")
        try shoot(renderBitmap(o.h.editor, size: size, scale: 2, dark: true), "opened-dark")
        o.h.editor.selection = nil
        let zebra = try o.file("reference/formulas.md")
        try o.press("reference/formulas.md, headings, collapsed", of: "reference/formulas.md")
        o.h.wait(500)
        try shoot(renderBitmap(o.h.editor, size: size, scale: 2), "opened-one-open")
    },
])
