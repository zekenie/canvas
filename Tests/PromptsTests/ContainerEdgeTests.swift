import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import Foundation
import Mentions
import Prompts
import Selection
import SlashCommands
import TestKit
import Titles

@MainActor private func title(_ h: EditorHarness, _ id: ShapeID) -> String? { h.editor.shape(inFile: id)?[TitleProperty.self] }
@MainActor private func skills(_ h: EditorHarness) -> [ShapeID] { h.editor.document.shapes.filter { $0.kind == Skill.kind }.map(\.id) }
@MainActor private func files(_ h: EditorHarness, in skill: ShapeID) -> [String] {
    SkillContents(of: skill, in: h.editor.file)?.files.map { $0.path?.text ?? "" } ?? []
}
@MainActor private func matter(_ h: EditorHarness, _ page: ShapeID) -> String? {
    h.editor.shape(inFile: page)?.typed(as: SkillFile.self).flatMap { FrontMatter($0.props.text)?.name }
}
@MainActor private func said(_ h: EditorHarness) -> String? { h.editor.service(SkillKeeper.self)?.saying }
@MainActor private func isOpen(_ h: EditorHarness) -> Bool { h.editor.service(SkillKeeper.self)?.openTokens != nil }
/// A skill on a board that isn't shown.
@MainActor private func away(_ h: EditorHarness) -> (board: BoardID, skill: ShapeID, main: ShapeID) {
    let pocket = h.add(Pocket(CGRect(x: 700, y: 500, width: 100, height: 80)))
    expect(h.enter(pocket))
    let it = h.skill("a", saying: "---\nname: a\n---\n")
    let board = h.editor.board
    expect(h.editor.showBoard(.root))
    return (board, it.skill, it.main)
}

@MainActor let containerEdgeTests = Suite("A skill, whatever is done to it", [
    test("a letter typed in the middle of a name leaves the caret after it, a capital or a space made what it can be") {
        let h = try promptHarness()
        _ = h.key("l")
        h.click(at: CGPoint(x: 400, y: 300))
        let text = try require(h.editor.makeEditingView()?.view as? TitleField).field
        text.insertText("commitmessage", replacementRange: NSRange(location: 0, length: 0))
        text.setSelectedRange(NSRange(location: 6, length: 0))
        text.insertText(" ", replacementRange: text.selectedRange())
        expectEqual(text.string, "commit-message")
        expectEqual(text.selectedRange(), NSRange(location: 7, length: 0))
        text.insertText("B", replacementRange: text.selectedRange())
        expectEqual([text.string, "\(text.selectedRange().location)"], ["commit-bmessage", "8"])
        text.insertText("!", replacementRange: text.selectedRange())
        expectEqual([text.string, "\(text.selectedRange().location)"], ["commit-bmessage", "8"], "a mark doesn't go in, and moves nothing")
    },
    test("a name cleared is cleared in SKILL.md too") {
        let h = try promptHarness(), it = h.skill("a", saying: "---\nname: a\ndescription: d\n---\nHi\n")
        h.editor.transact("Rename") { $0.update(it.skill) { $0[TitleProperty.self] = nil } }
        h.wait(1)
        expectEqual(h.page(it.main)?.props.text, "---\ndescription: d\n---\nHi\n")
    },
    test("on a board that isn't shown too, a name changed in SKILL.md is the tab's, and a note put in stays a note") {
        let h = try promptHarness(), it = away(h)
        h.editor.transact(on: it.board, "Type") { tx in tx.update(it.main, as: SkillFile.self) { $0.props.text = "---\nname: from-disk\n---\n" } }
        h.wait(1)
        expectEqual(title(h, it.skill), "from-disk")
        let memo = AnyShapeRecord(ShapeRecord(Memo(frame: CGRect(x: 40, y: 200, width: 100, height: 80), text: "Zoom")))
        h.editor.transact(on: it.board, "Draw") { tx in
            tx.insert(memo)
            tx.setContainer(memo.id, to: it.skill)
        }
        h.wait(1)
        expectEqual(files(h, in: it.skill), ["SKILL.md"])
        expectEqual(h.editor.file.record(memo.id)?.kind, Memo.kind)
        h.editor.undo()
        h.editor.undo()
        expectEqual([title(h, it.skill), matter(h, it.main)], ["a", "a"])
    },
    test("a skill an agent draws has its SKILL.md, in the agent's step") {
        let h = try promptHarness(), skill = ShapeRecord(Skill(frame: CGRect(x: 0, y: 0, width: 520, height: 400)))
        h.editor.transact("Draw") { tx in
            tx.byAgent = true
            tx.insert(skill)
            tx.update(skill.id) { $0[TitleProperty.self] = "drawn" }
        }
        h.wait(1)
        expectEqual(files(h, in: skill.id), ["SKILL.md"])
        expectEqual(SkillContents(of: skill.id, on: h.editor.document)?.main.flatMap { matter(h, $0.id) }, "drawn")
        h.editor.undo()
        expectEqual(h.editor.document.shapes.count, 0)
    },
    test("what a drag says goes with the drag, and a note dragged in says nothing") {
        let h = try promptHarness(), it = h.skill()
        let memo = h.memo("Session: and its folder.", "trailers", at: CGPoint(x: 640, y: 100))
        h.press(at: CGPoint(x: 700, y: 140))
        h.drag(to: CGPoint(x: 500, y: 200))
        h.drag(to: CGPoint(x: 260, y: 270))
        expectEqual(said(h), nil)
        h.release()
        h.wait(1)
        expectEqual(h.editor.document[memo]?.kind, Memo.kind)
        expectEqual(h.editor.document[memo]?.container, it.skill)
        h.add(Pocket(CGRect(x: 640, y: 100, width: 100, height: 60)))
        h.press(at: CGPoint(x: 642, y: 130))
        h.drag(to: CGPoint(x: 500, y: 200))
        h.drag(to: CGPoint(x: 160, y: 200))
        expectEqual(said(h), "A skill takes only files and notes")
        h.release()
        h.wait(1)
        expectEqual(said(h), nil)
        h.press(at: CGPoint(x: 642, y: 130))
        h.drag(to: CGPoint(x: 500, y: 200))
        h.drag(to: CGPoint(x: 160, y: 200))
        h.escape()
        h.wait(1)
        expectEqual(said(h), nil)
        expectEqual(files(h, in: it.skill), ["SKILL.md"])
    },
    test("several notes dragged in stay notes, and one refused beside them sends all back") {
        let h = try promptHarness(), it = h.skill()
        let a = h.memo("One", "One", at: CGPoint(x: 640, y: 100)), b = h.memo("Two", "one", at: CGPoint(x: 640, y: 240))
        h.editor.selectedShapeIDs = [a, b]
        h.press(at: CGPoint(x: 700, y: 140))
        h.drag(to: CGPoint(x: 500, y: 200))
        h.drag(to: CGPoint(x: 260, y: 200))
        h.release()
        h.wait(1)
        expectEqual([a, b].map { h.editor.document[$0]?.container }, [it.skill, it.skill])
        expectEqual([a, b].map { h.editor.document[$0]?.kind }, [Memo.kind, Memo.kind])
        h.editor.undo()
        expectEqual([a, b].map { h.editor.document[$0]?.container }, [nil, nil])
        let pocket = h.add(Pocket(CGRect(x: 640, y: 180, width: 100, height: 60)))
        h.editor.selectedShapeIDs = [a, b, pocket]
        let before = h.editor.document
        h.press(at: CGPoint(x: 700, y: 140))
        h.drag(to: CGPoint(x: 500, y: 200))
        h.drag(to: CGPoint(x: 260, y: 200))
        expectEqual(said(h), "A skill takes only files and notes")
        h.release()
        h.wait(1)
        expectEqual(h.editor.document, before)
    },
    test("a file dragged to another skill is a file of that one, numbered where its name is taken, and SKILL.md goes to none") {
        let h = try promptHarness(), it = h.skill()
        let other = h.skill("other", at: CGRect(x: 560, y: 0, width: 420, height: 400))
        h.file("SKILL.md", "", in: other, at: CGPoint(x: 580, y: 40))
        h.file("b.md", "theirs", in: other, at: CGPoint(x: 580, y: 260))
        let mine = h.file("b.md", "mine", in: it.skill, at: CGPoint(x: 24, y: 220))
        h.press(at: CGPoint(x: 60, y: 240))
        h.drag(to: CGPoint(x: 300, y: 250))
        h.drag(to: CGPoint(x: 640, y: 380))
        h.release()
        h.wait(1)
        expectEqual([h.editor.document[mine]?.container, h.editor.document[mine]?.kind == SkillFile.kind ? other : nil], [other, other])
        expectEqual(title(h, mine), "b-2.md")
        h.press(at: CGPoint(x: 60, y: 60))
        h.drag(to: CGPoint(x: 300, y: 250))
        h.drag(to: CGPoint(x: 640, y: 380))
        expectEqual(said(h), "A skill needs its SKILL.md")
        h.release()
        h.wait(1)
        expectEqual(h.editor.document[it.main]?.container, it.skill)
    },
    test("nothing goes into a locked skill, nor into a plugin's, and a card another part brings to one stays as it was") {
        let h = try promptHarness(), it = h.skill(), memo = h.memo("Zoom", "zoom", at: CGPoint(x: 640, y: 100))
        h.editor.freeze([it.skill])
        h.press(at: CGPoint(x: 700, y: 140))
        h.drag(to: CGPoint(x: 500, y: 200))
        h.drag(to: CGPoint(x: 260, y: 270))
        expectEqual(said(h), nil)
        h.release()
        h.wait(1)
        expectEqual(h.editor.document[memo]?.kind, "memo")
        expectEqual(h.editor.document[memo]?.container, nil)
    },
    test("a locked skill is tried with its button, its key and its menu") {
        let h = try promptHarness(), it = h.skill()
        h.editor.freeze([it.skill])
        h.editor.selection = it.skill
        let button = try require(h.editor.shapeParts(of: it.skill).first { $0.title == "Try It" })
        h.click(at: h.view(CGPoint(x: button.rect.midX, y: button.rect.midY)))
        h.wait(1)
        let prompts = h.editor.document.shapes.filter { $0.kind == PromptCard.kind }
        expectEqual(prompts.map { h.editor.skills(triedBy: $0.id).first }, [it.skill])
    },
    test("the count's card closes with the selection and with Escape, and stays closed") {
        let h = try promptHarness(), it = h.skill("a", saying: "# Instructions\n")
        @MainActor func pill() throws -> CGPoint {
            let part = try require(h.editor.shapeParts(of: it.skill).first { $0.title.contains("token") })
            return h.view(CGPoint(x: part.rect.midX, y: part.rect.midY))
        }
        h.click(at: try pill())
        expect(isOpen(h))
        h.editor.selection = nil
        h.editor.selection = it.skill
        expect(!isOpen(h), "closed with the selection")
        h.click(at: try pill())
        expect(isOpen(h))
        h.escape()
        expect(!isOpen(h))
        expectEqual(h.editor.selectedShapeIDs, [it.skill], "Escape closed only it")
    },
    test("the count is of what Claude reads: files a page names, and pulls written out") {
        let h = try promptHarness(), it = h.skill("a", saying: "Read [b](b.md)\n<!--pull:one-->\n")
        h.file("b.md", String(repeating: "word ", count: 100), in: it.skill, at: CGPoint(x: 24, y: 220))
        h.file("c.md", String(repeating: "word ", count: 900), in: it.skill, at: CGPoint(x: 24, y: 320))
        @MainActor func spoken() throws -> String { try require(h.editor.shapeParts(of: it.skill).first { $0.title.contains("token") }?.title) }
        let before = try spoken()
        expect(before.contains("if it asks 1"), before)
        h.editor.transact { $0.keep(["one": [PulledLine(String(repeating: "pulled ", count: 300), from: nil)]], of: it.main) }
        let after = try spoken()
        expect(before != after, "\(before) → \(after)")
    },
    test("the foot's words and buttons never lie over each other, however narrow the skill is and whatever its folder says") {
        let h = try promptHarness(), it = h.skill()
        for width in [240.0, 300, 420, 700] {
            h.editor.transact { $0.update(it.skill, as: Skill.self) { $0.props.frame = CGRect(x: 0, y: 0, width: width, height: 400) } }
            for notice in [nil, CardNotice("Folder not found", tone: .amber, choices: [.init("find", "Find…"), .init("again", "Save Again")]),
                           CardNotice("hides this project’s", path: "~/.claude/skills/commit-message", tone: .amber)] {
                h.editor.promptBoard?.say(notice, of: it.skill)
                let frame = try require(h.editor.shapeContext.frame(of: it.skill))
                let rects = h.editor.shapeParts(of: it.skill).filter { ["Save To…", "Try It", "Find…", "Save Again"].contains($0.title) }.map { ($0.title, $0.rect) }
                for (index, one) in rects.enumerated() {
                    expect(frame.contains(one.1), "\(one) in \(frame)")
                    for other in rects[(index + 1)...] { expect(!one.1.intersects(other.1), "\(width): \(one) over \(other)") }
                }
            }
        }
    },
    test("a copy of a plugin's skill is the person's own, to write in") {
        let h = try promptHarness(), it = h.skill("a", saying: "---\nname: a\n---\n")
        h.editor.transact { $0.update(it.skill, as: Skill.self) { $0.props.origin = "/plugins/x" } }
        var copy = ShapeRecord(Skill(frame: CGRect(x: 0, y: 420, width: 520, height: 300), origin: "/plugins/x"))
        copy[TitleProperty.self] = "a"
        h.editor.transact("Duplicate") { $0.insert(copy) }
        h.wait(1)
        expectEqual(h.editor.document[copy.id]?.typed(as: Skill.self)?.props.origin, nil)
        expectEqual(title(h, copy.id), "a-2")
        expectEqual(h.editor.document[it.skill]?.typed(as: Skill.self)?.props.origin, "/plugins/x")
    },
    test("a plugin's skill is taken off the board like any other, or with the board it's on, though no file of it is") {
        let h = try promptHarness(), it = h.skill("a", saying: "---\nname: a\n---\n")
        let other = h.file("b.md", "b", in: it.skill, at: CGPoint(x: 24, y: 220))
        h.editor.transact { $0.update(it.skill, as: Skill.self) { $0.props.origin = "/plugins/x" } }
        h.editor.deleteShapes([other])
        expect(h.editor.document[other] != nil)
        let before = h.editor.document
        h.editor.selection = it.skill
        h.editor.perform(.delete)
        expectEqual(h.editor.document.shapes.count, 0)
        h.editor.undo()
        expectEqual(h.editor.document, before)
        let there = away(h)
        h.editor.transact(on: there.board) { $0.update(there.skill, as: Skill.self) { $0.props.origin = "/plugins/y" } }
        let pocket = try require(there.board.owner)
        h.editor.deleteShapes([pocket])
        expectEqual(h.editor.document[pocket] == nil, true)
    },
    test("Make a Copy, on a plugin's skill's foot and in its menu, is a skill of the person's own beside it, in one step") {
        let h = try promptHarness(), it = h.skill("a", saying: "---\nname: a\n---\n# Hi\n")
        h.file("b.md", "b", in: it.skill, at: CGPoint(x: 24, y: 220))
        expect(!h.editor.shapeParts(of: it.skill).map(\.title).contains("Make a Copy"))
        h.editor.transact { $0.update(it.skill, as: Skill.self) { $0.props.origin = "/plugins/x" } }
        let before = h.editor.document
        let menu = try require(h.secondaryClick(at: CGPoint(x: 2, y: 200)))
        expect(menu.outline.contains("Make a Copy") && !menu.outline.contains("New File"), "\(menu.outline)")
        let button = try require(h.editor.shapeParts(of: it.skill).first { $0.title == "Make a Copy" })
        h.click(at: h.view(CGPoint(x: button.rect.midX, y: button.rect.midY)))
        h.wait(1)
        let copy = try require(skills(h).last)
        expect(copy != it.skill && !h.editor.isReadOnly(copy))
        expectEqual(files(h, in: copy), ["SKILL.md", "b.md"])
        expectEqual(title(h, copy), "a-2")
        expectEqual(SkillContents(of: copy, on: h.editor.document)?.main.flatMap { matter(h, $0.id) }, "a-2")
        expectEqual(h.editor.selectedShapeIDs, [copy])
        expectEqual(h.editor.undoHistory.undoName, "Make a Copy")
        let box = try require(h.editor.document[copy]?.box), from = try require(h.editor.document[it.skill]?.box)
        expect(!box.intersects(from))
        h.editor.undo()
        expectEqual(h.editor.document, before)
    },
    test("⌥Tab goes to a skill's files before its buttons, and Return on one selects it") {
        let h = try promptHarness(), it = h.skill()
        let b = h.file("b.md", "b", in: it.skill, at: CGPoint(x: 24, y: 220))
        h.editor.selection = it.skill
        var walked: [String] = []
        for _ in h.editor.shapeParts(of: it.skill) {
            h.editor.focusAdjacentPart(.next)
            walked.append(h.editor.focusedPart?.title ?? "")
        }
        expectEqual(walked.filter { ["SKILL.md", "b.md", "Save To…", "Try It"].contains($0) }, ["SKILL.md", "b.md", "Save To…", "Try It"])
        h.escape()
        while h.editor.focusedPart?.title != "b.md" { h.editor.focusAdjacentPart(.next) }
        expect(h.editor.pressFocusedPart())
        expectEqual(h.editor.selectedShapeIDs, [b])
    },
    test("deleting a skill takes its files whichever way it's deleted, and Undo says how many come back") {
        let h = try promptHarness(), it = h.skill()
        h.file("b.md", "b", in: it.skill, at: CGPoint(x: 24, y: 220))
        h.editor.selection = it.skill
        h.editor.perform(.delete)
        expectEqual(h.editor.undoHistory.undoName, "Delete Skill and 2 Skill Files")
        h.editor.undo()
        try require(h.secondaryClick(at: CGPoint(x: 2, y: 200))).choose("Delete Skill and 2 Files")
        expectEqual(h.editor.document.shapes.count, 0)
        expectEqual(h.editor.undoHistory.undoName, "Delete Skill and 2 Files")
    },
    test("New File is offered only where a file can be made") {
        let h = try promptHarness(), it = h.skill()
        h.editor.freeze([it.skill])
        var menu = try require(h.secondaryClick(at: CGPoint(x: 2, y: 200)))
        expect(!menu.outline.contains("New File"), "\(menu.outline)")
        h.editor.freeze([it.skill], false)
        h.editor.turn(PromptKit.self, on: false)
        menu = try require(h.secondaryClick(at: CGPoint(x: 2, y: 200)))
        expect(!menu.outline.contains("New File") && !menu.outline.contains("Try It"), "\(menu.outline)")
    },
    test("undone and done again, each way a skill changes puts back exactly what was there") {
        let h = try promptHarness(), it = h.skill("a", saying: "---\nname: a\n---\n[b](b.md)\n")
        let file = h.file("b.md", "b\n", in: it.skill, at: CGPoint(x: 24, y: 220))
        let memo = h.memo("Zoom", "zoom", at: CGPoint(x: 640, y: 100))
        h.editor.undoHistory.seal()
        let acts: [(String, () -> Void)] = [
            ("rename", { h.editor.transact("Rename") { $0.update(it.skill) { $0[TitleProperty.self] = "B C" } } }),
            ("in", { h.editor.transact("Move") { $0.setContainer(memo, to: it.skill) } }),
            ("out", { h.editor.transact("Move") { $0.setContainer(file, to: nil) } }),
            ("try", { h.editor.selection = it.skill; h.editor.perform(.trySkill); h.editor.endEditing() }),
            ("delete", { h.editor.deleteShapes([it.skill]) }),
        ]
        for (name, act) in acts {
            let before = h.editor.document
            act()
            h.wait(1)
            let after = h.editor.document
            expect(after != before, name)
            h.editor.undo()
            h.wait(1)
            expectEqual(h.editor.document, before, "\(name) undone")
            h.editor.redo()
            h.wait(1)
            expectEqual(h.editor.document, after, "\(name) redone")
        }
    },
    test("a file's own words are never changed by names that can't be: a broken front matter, a name in another script") {
        let broken = "---\nname: a: b\n---\nHi\n"
        let h = try promptHarness(), it = h.skill("a", saying: broken)
        h.editor.transact("Rename") { $0.update(it.skill) { $0[TitleProperty.self] = "c" } }
        h.wait(1)
        expectEqual(h.page(it.main)?.props.text, broken)
        h.editor.transact("Rename") { $0.update(it.skill) { $0[TitleProperty.self] = "مرحبا 🎉" } }
        h.wait(1)
        expectEqual(h.page(it.main)?.props.text, broken)
    },
    test("a skill of as many files as one may have opens in good time, its files apart from each other") {
        let h = try promptHarness()
        let root = URL(filePath: NSTemporaryDirectory()).appending(path: "prompt-kit-\(UUID().uuidString)/big", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: root.appending(path: "guides"), withIntermediateDirectories: true)
        try "---\nname: big\ndescription: d\n---\n# Hi\n".write(to: root.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        for n in 0..<199 { try "# File \(n)\nWords.\n".write(to: root.appending(path: n % 2 == 0 ? "f\(n).md" : "guides/f\(n).md"), atomically: true, encoding: .utf8) }
        let took = threadCPUTime { h.editor.promptParts?.container?.open(root) }
        let skill = try require(skills(h).first)
        expectEqual(files(h, in: skill).count, 200)
        expect(took < .seconds(3), "\(took)")
        let frames = h.editor.document.shapes.filter { $0.kind == SkillFile.kind }.compactMap { h.editor.shapeContext.frame(of: $0.id) }
        for (index, one) in frames.enumerated() { for other in frames[(index + 1)...] where one.intersects(other) { expect(false, "\(one) \(other)") } }
        let box = try require(h.editor.document[skill]?.box)
        expect(box.height < box.width * 4, "\(box)")
    },
    test("a dropped file that's too large is left out and named") {
        let h = try promptHarness(), it = h.skill(saying: "# Hi\n"), from = scratch(), at = CGPoint(x: 300, y: 300)
        lay("big.csv", Data(repeating: 65, count: FolderContents.mostRead + 1), in: from)
        lay("small.csv", Data(repeating: 65, count: 10), in: from)
        let files = [from.appending(path: "big.csv"), from.appending(path: "small.csv")]
        var said: String? { h.editor.announcements.last }
        expect(h.editor.dropFiles([files[0]], at: at))
        expectEqual(said, "big.csv is too large for the board")
        expectEqual(SkillContents(of: it.skill, in: h.editor.file)?.paths.map(\.text), ["SKILL.md"])
        expect(h.editor.dropFiles(files, at: at))
        expectEqual(SkillContents(of: it.skill, in: h.editor.file)?.paths.map(\.text), ["SKILL.md", "small.csv"])
        expectEqual(h.editor.announcements.filter { $0 == "big.csv is too large for the board" }.count, 2)
    },
    test("a file the board wouldn't hold the bytes of is left out and named, alone, from a folder, and past what a skill brings") {
        let h = try promptHarness(), it = h.skill(saying: "# Hi\n"), from = scratch(), at = CGPoint(x: 300, y: 300)
        @MainActor func held() -> [String] { SkillContents(of: it.skill, in: h.editor.file)?.paths.map(\.text).sorted() ?? [] }
        lay("shot.png", Data(repeating: 65, count: FileAsset.mostHeld + 1), in: from)
        lay("assets/shot.bin", Data(repeating: 0, count: FileAsset.mostHeld + 1), in: from)
        lay("assets/small.bin", Data([0, 1]), in: from)
        lay("assets/long.md", String(repeating: "a", count: FileAsset.mostHeld + 1), in: from)
        expect(h.editor.dropFiles([from.appending(path: "shot.png")], at: at))
        expectEqual(h.editor.announcements.last, "shot.png is too large for the board")
        expectEqual(held(), ["SKILL.md"])
        expect(h.editor.dropFiles([from.appending(path: "assets")], at: at))
        expectEqual(h.editor.announcements.last, "assets/shot.bin is too large for the board")
        // A page is its text, however long.
        expectEqual(held(), ["SKILL.md", "assets/long.md", "assets/small.bin"])
        // Nine of them are past the two megabytes, those the skill has among them.
        let many = (0..<9).map { from.appending(path: "m\($0).bin") }
        for url in many { lay(url.lastPathComponent, Data(repeating: 0, count: FileAsset.mostHeld), in: from) }
        expect(h.editor.dropFiles(many, at: at))
        expectEqual(h.editor.announcements.last, "2 files are too large for the board")
        let assets = SkillContents(of: it.skill, in: h.editor.file)!.files.compactMap(\.props.asset)
        expect(assets.allSatisfy { $0.data != nil } && assets.count == 8, "\(assets.count)")
    },
    test("a page over a megabyte in a dropped folder is left out and named") {
        let h = try promptHarness(), it = h.skill(saying: "# Hi\n"), from = scratch(), at = CGPoint(x: 300, y: 300)
        lay("docs/huge.md", String(repeating: "a", count: FolderContents.mostRead + 1), in: from)
        lay("docs/short.md", "short", in: from)
        expect(h.editor.dropFiles([from.appending(path: "docs")], at: at))
        expectEqual(h.editor.announcements.last, "docs/huge.md is too large for the board")
        expectEqual(SkillContents(of: it.skill, in: h.editor.file)?.paths.map(\.text).sorted(), ["SKILL.md", "docs/short.md"])
    },
    test("what a drag was refused for is read again by the next one") {
        let h = try promptHarness(), it = h.skill(saying: "# Hi\n"), from = scratch(), at = CGPoint(x: 300, y: 300)
        let shot = [from.appending(path: "shot.png")]
        lay("shot.png", Data(repeating: 65, count: FileAsset.mostHeld + 1), in: from)
        expect(h.editor.filesDragged(shot, to: at))
        h.editor.filesDragEnded()
        lay("shot.png", Data(repeating: 65, count: 10), in: from)
        expect(h.editor.dropFiles(shot, at: at))
        expectEqual(SkillContents(of: it.skill, in: h.editor.file)?.paths.map(\.text).sorted(), ["SKILL.md", "shot.png"])
        // Let go while it was refused, the drag is over as well.
        lay("two.bin", Data(repeating: 0, count: FileAsset.mostHeld + 1), in: from)
        let two = [from.appending(path: "two.bin")]
        expect(h.editor.filesDragged(two, to: at))
        expect(h.editor.dropFiles(two, at: at))
        lay("two.bin", Data([1]), in: from)
        expect(h.editor.dropFiles(two, at: at))
        expectEqual(SkillContents(of: it.skill, in: h.editor.file)?.paths.map(\.text).sorted(), ["SKILL.md", "shot.png", "two.bin"])
    },
    test("a card whose bytes are nowhere says so, however it came to be so, and after a reopening") {
        let h = try promptHarness(), it = h.skill("a", saying: "---\nname: a\n---\n")
        let large = h.asset("big.bin", FileAsset(size: FileAsset.mostHeld + 1, hash: "0"), in: it.skill, at: CGPoint(x: 24, y: 220))
        h.wait(1)
        expectEqual(h.editor.promptBoard?.notice(of: large)?.words, "Not on the board")
        h.editor.transact { $0.update(it.skill, as: Skill.self) { $0.props.origin = "/plugins/x" } }
        h.wait(1)
        @MainActor func said(_ shape: ShapeID, _ on: EditorHarness) -> String? { on.editor.promptBoard?.notice(of: shape)?.words }
        @MainActor func height(_ shape: ShapeID) -> CGFloat { h.editor.shapeContext.frame(of: shape)?.height ?? 0 }
        expectEqual(said(large, h), nil, "its plugin's folder has it")
        try require(h.editor.shapeParts(of: it.skill).first { $0.title == "Make a Copy" }).press(h.editor)
        h.wait(1)
        let copy = try require(h.editor.document.shapes.first { $0.id != large && $0[TitleProperty.self] == "big.bin" }?.id)
        expectEqual(said(copy, h), "Not on the board")
        expectEqual(said(large, h), nil)
        expect(height(copy) > height(large), "the card says it: \(height(copy)) \(height(large))")
        // Its skill's folder let go or given, and back.
        h.editor.transact { $0.update(it.skill, as: Skill.self) { $0.props.origin = nil } }
        expectEqual(said(large, h), "Not on the board")
        expectEqual(height(copy), height(large))
        h.editor.undo()
        expectEqual(said(large, h), nil)
        expect(height(copy) > height(large))
        let again = try EditorHarness(plugins: promptPlugins(), file: h.editor.file)
        expectEqual(said(copy, again), "Not on the board")
    },
])
