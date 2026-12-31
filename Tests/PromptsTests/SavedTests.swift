import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Foundation
import Formulas
import Mentions
import Prompts
import Selection
import TestKit
import Titles

private let place = ".claude/skills/commit-message"

/// A board whose skill was saved in its project.
@MainActor private func saved(_ mac: FakeMac = FakeMac(), _ where: String = "This project") throws -> SavedBoard {
    let board = try SavedBoard(mac)
    board.save(`where`)
    board.editor.undoHistory.seal()
    return board
}

@MainActor let savingToTests = Suite("Skill folders: Save To", [
    test("a mode or a size no file has stops nothing: what's written has a file's permissions and no more") {
        for permissions in [100_000, -1, 0o7755] {
            let board = try SavedBoard()
            board.h.asset("run.sh", FileAsset(bytes: Data("#!/bin/sh\n".utf8), mode: permissions), in: board.skill, at: CGPoint(x: 20, y: 400))
            board.save()
            let written = mode(of: "run.sh", in: board.mac.skill())
            expect(written >= 0 && written & ~0o777 == 0, "mode \(permissions) was written as \(String(written, radix: 8))")
        }
        let board = try SavedBoard()
        for name in ["a.bin", "b.bin"] { board.h.asset(name, FileAsset(size: Int.max, hash: "0"), in: board.skill, at: CGPoint(x: 20, y: 400)) }
        board.save()
        expect(!FileManager.default.fileExists(atPath: board.mac.skill().path), board.said())
    },
    test("a skill is only on its board till it's saved, and then says where; saving it is a step") {
        let board = try SavedBoard()
        expectEqual(board.said(), "Only on this board [Save To…]")
        board.choose("Save To…")
        expectEqual(board.places, ["This project", "Every project", "-", "Other Folder…"])
        expectEqual(board.editor.menuItemToHighlight?.title, "This project")
        expectEqual(board.editor.menuToPopUp?.menu.items.first?.accessibilityLabel(), "This project, .claude/skills")
        board.pick("This project")
        expectEqual(board.said(), place)
        expectEqual(everything(in: board.mac.skill()).mapValues { String(decoding: $0, as: UTF8.self) }, ["SKILL.md": "# Commits\n\nSay why.\n", "examples.md": "- one\n- two\n"])
        expectEqual(board.editor.undoHistory.undoName, "Save To Folder")
        board.editor.undo()
        board.rest()
        expectEqual(board.said(), "Only on this board [Save To…]")
        expectEqual(read("SKILL.md", in: board.mac.skill()), "# Commits\n\nSay why.\n", "its folder stays")
        board.editor.redo()
        board.rest()
        expectEqual(board.said(), place)
        board.type("# Two\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: board.mac.skill()), "# Two\n")
    },
    test("it can be saved for every project, or in another folder, which is given its name") {
        let own = try saved(FakeMac(), "Every project")
        expectEqual(own.said(), "~/" + place)
        expect(read("SKILL.md", in: own.mac.own()) != nil)
        let other = try SavedBoard(), folder = scratch()
        other.mac.picked = folder
        other.save("Other Folder…")
        expectEqual(other.mac.asked, [.save])
        expectEqual(other.said(), folder.appending(path: "commit-message").path)
        expect(read("SKILL.md", in: folder.appending(path: "commit-message")) != nil)
        // The one picked, where that is what it's called.
        let named = try SavedBoard(), itself = scratch().appending(path: "commit-message", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: itself, withIntermediateDirectories: true)
        named.mac.picked = itself
        named.save("Other Folder…")
        expect(read("SKILL.md", in: itself) != nil)
        let cancelled = try SavedBoard()
        cancelled.save("Other Folder…")
        expectEqual(cancelled.said(), "Only on this board [Save To…]")
    },
    test("a board that is no file, or in no project, isn't offered this project; it's kept in step all the same") {
        for board in [try SavedBoard(at: .some(nil)), try SavedBoard(at: FakeMac().board(in: scratch()))] {
            board.saving.save(board.skill)
            expectEqual(board.places, ["Every project", "-", "Other Folder…"])
            board.pick("Every project")
            expectEqual(board.said(), "~/" + place)
            board.type("# Two\n", in: board.main)
            board.pause()
            expectEqual(read("SKILL.md", in: board.mac.own()), "# Two\n")
        }
    },
    test("a skill with no name yet is given one first") {
        let board = try SavedBoard()
        board.title(board.skill, "")
        board.saving.save(board.skill)
        expectEqual(board.places, [])
        expectEqual(board.keeper.named, [board.skill])
    },
    test("where the name is taken nothing is written, and it's asked which to go on with") {
        let board = try SavedBoard()
        lay("SKILL.md", "# Theirs\n", in: board.mac.skill())
        board.save()
        expectEqual(board.said(), "Only on this board [Save To…]")
        expectEqual(board.question, "This project already has a commit-message [Open That One, Rename Mine]")
        expectEqual(read("SKILL.md", in: board.mac.skill()), "# Theirs\n")
        expect(board.editor.focusPart("rename", of: board.skill))
        expect(board.editor.pressFocusedPart())
        expectEqual(board.keeper.named, [board.skill])
        expectEqual(board.question, nil)
        board.save()
        expect(board.editor.focusPart("open", of: board.skill))
        expect(board.editor.pressFocusedPart())
        expectEqual(board.keeper.opened.map(\.lastPathComponent), ["commit-message"])
        lay("SKILL.md", "# Theirs\n", in: board.mac.own())
        board.save("Every project")
        expectEqual(board.question, "Your home folder already has a commit-message [Open That One, Rename Mine]")
    },
    test("a folder that already has just this skill becomes its folder") {
        let board = try SavedBoard()
        lay("SKILL.md", "# Commits\n\nSay why.\n", in: board.mac.skill())
        lay("examples.md", "- one\n- two\n", in: board.mac.skill())
        board.save()
        expectEqual(board.said(), place)
    },
    test("two skills of a board never go in one folder") {
        let board = try saved(), other = board.h.skill("other", at: CGRect(x: 0, y: 700, width: 400, height: 300))
        board.h.file("SKILL.md", "# Commits\n\nSay why.\n", in: other, at: CGPoint(x: 20, y: 740))
        board.rest()
        // Nor one inside the other's, which would make files of it.
        board.mac.picked = board.mac.skill()
        board.saving.save(other)
        board.pick("Other Folder…")
        expectEqual(board.editor.cardNotes?.question(under: other).map { "\($0.words) \($0.code ?? "")" }, "This project already has a commit-message")
        expectEqual(everything(in: board.mac.skill()).keys.sorted(), ["SKILL.md", "examples.md"])
        // However it comes to say that folder.
        board.editor.transact { $0.update(other, as: Skill.self) { $0.props.folder = SkillTie(owner: other, place: .project(place)) } }
        board.rest()
        expectEqual(board.said(other), "Another skill is saved there [Save To…]")
        board.editor.transact { [skill = board.skill] in $0.delete([skill]) }
        board.rest()
        expect(board.said(other) != "Another skill is saved there [Save To…]", "the folder is free")
    },
    test("a save that fails says why, and one of too much says of what") {
        let board = try SavedBoard()
        try FileManager.default.createDirectory(at: board.mac.project.appending(path: ".claude"), withIntermediateDirectories: true)
        chmod(board.mac.project.appending(path: ".claude").path, 0o555)
        afterThisTest { chmod(board.mac.project.appending(path: ".claude").path, 0o755) }
        board.save()
        expectEqual(board.said(), "Not saved: no permission [Save To…]")
        chmod(board.mac.project.appending(path: ".claude").path, 0o755)
        board.type(String(repeating: "x", count: FolderContents.mostRead + 1), in: board.examples)
        board.save()
        expectEqual(board.said(), "Not saved: examples.md is over 1 MB [Save To…]")
        board.type("- one\n", in: board.examples)
        board.save()
        expectEqual(board.said(), place)
    },
    test("a save that fails is said wherever it's asked for: with no folder here, and where it was") {
        let lost = try saved()
        lost.editor.fileLocationDidChange(to: lost.mac.board(in: scratch()))
        lost.pause()
        let own = lost.mac.home.appending(path: ".claude")
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        chmod(own.path, 0o555)
        afterThisTest { chmod(own.path, 0o755) }
        lost.save("Every project")
        expectEqual(lost.said(), "Not saved: no permission [Find…, Save To…]")
        chmod(own.path, 0o755)
        lost.save("Every project")
        expectEqual(lost.said(), "~/" + place)

        let gone = try saved(), there = gone.mac.project.appending(path: ".claude/skills")
        try FileManager.default.removeItem(at: gone.mac.skill())
        gone.hear()
        chmod(there.path, 0o555)
        afterThisTest { chmod(there.path, 0o755) }
        gone.choose("Save Again")
        expectEqual(gone.said(), "Not saved: no permission [Find…, Save Again]")
        chmod(there.path, 0o755)
        gone.choose("Save Again")
        expectEqual(gone.said(), place)
    },
    test("a folder there with none of the skill in it isn't written over by Save Again") {
        let board = try saved(), other = FakeMac()
        lay("notes.txt", "Mine\n", in: other.skill())
        board.editor.fileLocationDidChange(to: other.board())
        board.pause()
        expectEqual(board.said(), "Folder not found [Find…, Save Again]")
        board.choose("Save Again")
        expectEqual(board.question, "This project already has a commit-message [Open That One, Rename Mine]")
        expectEqual(everything(in: other.skill()).keys.sorted(), ["notes.txt"])
    },
    test("a locked skill isn't saved, and says so as anything locked does") {
        let board = try SavedBoard()
        board.editor.transact { [skill = board.skill] in $0.update(skill) { $0[Frozen.self] = true } }
        board.saving.save(board.skill)
        expectEqual(board.places, [])
    },
])

@MainActor let savedTests = Suite("Skill folders: the board's side", [
    test("the whole circle: saved, changed on disk, seen on the board, undone in both, a file deleted, found in the Trash, undone") {
        let board = try saved(), folder = board.mac.skill()
        lay("SKILL.md", "# Commits\n\nSay why.\nKeep it short.\n", in: folder)
        board.hear()
        expectEqual(board.text(board.main), "# Commits\n\nSay why.\nKeep it short.\n")
        expectEqual(board.editor.promptBoard?.newLines(of: board.main), [3])
        expectEqual(board.editor.undoHistory.undoName, "Folder Changes")
        board.pause()
        board.editor.undo()
        expectEqual(board.text(board.main), "# Commits\n\nSay why.\n")
        expectEqual(board.editor.promptBoard?.newLines(of: board.main), [], "none of these lines is new")
        board.pause()
        expectEqual(read("SKILL.md", in: folder), "# Commits\n\nSay why.\n")
        board.editor.redo()
        board.pause()
        expectEqual(read("SKILL.md", in: folder), "# Commits\n\nSay why.\nKeep it short.\n")

        board.editor.transact("Delete") { [examples = board.examples] in $0.delete([examples]) }
        board.pause()
        expectEqual(read("examples.md", in: folder), nil)
        expectEqual(board.mac.trash.trashed, ["examples.md"])
        board.editor.undo()
        board.pause()
        expectEqual(read("examples.md", in: folder), "- one\n- two\n")
        expectEqual(board.said(), place)
    },
    test("files that come, go and are renamed in the folder do so on the board, in one step") {
        let board = try saved(), folder = board.mac.skill()
        lay("reference/more.md", "More\n", in: folder)
        lay("run.sh", "#!/bin/sh\n", in: folder, mode: 0o755)
        try FileManager.default.moveItem(at: folder.appending(path: "examples.md"), to: folder.appending(path: "good.md"))
        board.hear()
        expectEqual(board.paths(), ["SKILL.md", "good.md", "reference/more.md", "run.sh"])
        expectEqual(board.id("good.md"), board.examples, "the same card")
        expectEqual(board.editor.promptBoard?.newLines(of: try require(board.id("reference/more.md"))), [0])
        expectEqual(board.editor.file.record(try require(board.id("run.sh")))?.typed(as: SkillFile.self)?.props.asset?.mode, 0o755)
        // Each clear of the others.
        let frames = try board.paths().map { try require(board.editor.shapeContext.frame(of: try require(board.id($0)))) }
        for (index, frame) in frames.enumerated() { expect(!frames[(index + 1)...].contains { $0.intersects(frame) }) }
        board.pause()
        board.editor.undo()
        expectEqual(board.paths(), ["SKILL.md", "examples.md"])
        board.pause()
        expectEqual(everything(in: folder).keys.sorted(), ["SKILL.md", "examples.md"])
        try FileManager.default.removeItem(at: folder.appending(path: "examples.md"))
        board.hear()
        expectEqual(board.paths(), ["SKILL.md"])
        board.editor.undo()
        board.pause()
        expectEqual(read("examples.md", in: folder), "- one\n- two\n")
    },
    test("a skill on a board that isn't shown is kept in step, and what comes to it is undone there") {
        let mac = FakeMac(), first = try saved(mac)
        let pocket = first.editor.add(Pocket(CGRect(x: 0, y: 700, width: 100, height: 100)))
        first.editor.undoHistory.seal()
        expect(first.h.enter(pocket))
        let skill = first.h.skill("review", at: CGRect(x: 0, y: 0, width: 520, height: 400)), page = first.h.file("SKILL.md", "One\n", in: skill, at: CGPoint(x: 24, y: 40))
        first.rest()
        first.saving.save(skill)
        first.pick("This project")
        first.editor.showBoard(.root)
        lay("SKILL.md", "Two\n", in: mac.skill("review"))
        first.hear()
        expectEqual(first.text(page), "Two\n")
        first.pause()
        first.editor.undo()
        expectEqual(first.text(page), "One\n")
        first.pause()
        expectEqual(read("SKILL.md", in: mac.skill("review")), "One\n")
    },
    test("nothing of the folder's is put on the board in the middle of a drag, a press or a held key, or under a lock, and all of it after") {
        let board = try saved(), folder = board.mac.skill(), note = board.h.memo("x", at: CGPoint(x: 100, y: 650))
        board.h.press(at: CGPoint(x: 120, y: 660))
        lay("SKILL.md", "One\n", in: folder)
        board.hear()
        expectEqual(board.text(board.main), "# Commits\n\nSay why.\n")
        board.h.drag(to: CGPoint(x: 300, y: 660))
        board.hear()
        expectEqual(board.text(board.main), "# Commits\n\nSay why.\n")
        board.h.release()
        board.rest(.milliseconds(200))
        expectEqual(board.text(board.main), "One\n")
        board.editor.undo()
        expectEqual(board.editor.undoHistory.undoName, "Move", "a step of its own")
        board.pause()
        expect(board.editor.document[note] != nil)

        board.editor.transact { [skill = board.skill] in $0.update(skill) { $0[Frozen.self] = true } }
        lay("SKILL.md", "Two\n", in: folder)
        board.hear()
        expectEqual(board.text(board.main), "# Commits\n\nSay why.\n")
        board.editor.transact { [skill = board.skill] in $0.update(skill) { $0[Frozen.self] = nil } }
        board.rest()
        expectEqual(board.text(board.main), "Two\n")
    },
    test("a folder's change waits for a held key to be let go, so its repeats stay one step") {
        let board = try saved(), right = "\u{F703}", note = board.h.memo("x", at: CGPoint(x: 100, y: 650))
        board.editor.undoHistory.seal()
        board.editor.selectedShapeIDs = [note]
        board.h.key(right)
        lay("SKILL.md", "One\n", in: board.mac.skill())
        board.hear()
        board.h.key(right, isRepeat: true)
        expectEqual(board.text(board.main), "# Commits\n\nSay why.\n")
        board.editor.keyUp(KeyStroke(right))
        board.rest(.milliseconds(200))
        expectEqual(board.text(board.main), "One\n")
        board.editor.undo()
        board.editor.undo()
        expectEqual(board.editor.document[note]?.box?.minX, 100, "both of its repeats")
    },
    test("a change to the page being typed in is asked about, and to another it isn't") {
        let board = try saved(), folder = board.mac.skill()
        expect(board.editor.beginEditing(board.main))
        lay("SKILL.md", "Theirs\n", in: folder)
        lay("examples.md", "- three\n", in: folder)
        board.hear()
        expectEqual(board.text(board.examples), "- three\n")
        expectEqual(board.text(board.main), "# Commits\n\nSay why.\n")
        expectEqual(board.said(board.main), "Also changed in the folder [Keep Mine, Keep Theirs]")
        board.type("Mine\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: folder), "Theirs\n", "neither is touched till it's said")
        expectEqual(board.said(board.main), "Also changed in the folder [Keep Mine, Keep Theirs]")
        board.choose("Keep Mine", of: board.main)
        expectEqual(read("SKILL.md", in: folder), "Mine\n")
        expectEqual(board.said(board.main), "")
        expectEqual(board.editor.editingShapeID, board.main)

        lay("SKILL.md", "Theirs again\n", in: folder)
        board.hear()
        board.choose("Keep Theirs", of: board.main)
        expectEqual(board.editor.editingShapeID, nil)
        expectEqual(board.text(board.main), "Theirs again\n")
        expectEqual(board.said(board.main), "")
        expectEqual(board.editor.promptBoard?.newLines(of: board.main), [0])
        board.editor.undo()
        board.pause()
        expectEqual(read("SKILL.md", in: folder), "Mine\n")
    },
    test("typing that ends with nothing typed leaves nothing to ask") {
        let board = try saved()
        expect(board.editor.beginEditing(board.main))
        lay("SKILL.md", "Theirs\n", in: board.mac.skill())
        board.hear()
        board.editor.endEditing()
        board.rest()
        expectEqual(board.text(board.main), "Theirs\n")
        expectEqual(board.said(board.main), "")
    },
    test("words typed over what the folder changed stay when the typing ends, however soon") {
        let board = try saved()
        expect(board.editor.beginEditing(board.main))
        lay("SKILL.md", "Theirs\n", in: board.mac.skill())
        board.hear()
        board.type("Mine\n", in: board.main)
        board.editor.endEditing()
        board.rest()
        expectEqual(board.text(board.main), "Mine\n")
        board.pause()
        expectEqual(board.text(board.main), "Mine\n")
        expectEqual(board.said(board.main), "Also changed in the folder [Keep Mine, Keep Theirs]")
        expectEqual(read("SKILL.md", in: board.mac.skill()), "Theirs\n")
    },
    test("a page changed during a press isn't given what the folder had from before it") {
        let board = try saved()
        board.h.memo("x", at: CGPoint(x: 100, y: 650))
        board.h.press(at: CGPoint(x: 120, y: 660))
        board.type("Mine\n", in: board.main)
        lay("SKILL.md", "Theirs\n", in: board.mac.skill())
        board.hear()
        board.h.release()
        board.rest(.milliseconds(200))
        board.pause()
        expectEqual(board.text(board.main), "Mine\n")
        expectEqual(board.said(board.main), "Also changed in the folder [Keep Mine, Keep Theirs]")
    },
    test("a page renamed in the folder while it's typed in is called that at once, and the typing goes on") {
        let board = try saved(), folder = board.mac.skill()
        expect(board.editor.beginEditing(board.examples))
        try FileManager.default.moveItem(at: folder.appending(path: "examples.md"), to: folder.appending(path: "good.md"))
        board.hear()
        expectEqual(board.said(board.examples), "")
        expectEqual(board.id("good.md"), board.examples)
        expectEqual(board.editor.editingShapeID, board.examples)
        board.type("- mine\n", in: board.examples)
        board.pause()
        expectEqual(everything(in: folder).keys.sorted(), ["SKILL.md", "good.md"])
        expectEqual(read("good.md", in: folder), "- mine\n")
    },
    test("lines marked and not looked at yet stay marked as more come") {
        let board = try saved(), folder = board.mac.skill()
        lay("SKILL.md", "# Commits\n\nSay why.\nOne\n", in: folder)
        board.hear()
        board.pause()
        lay("SKILL.md", "Top\n# Commits\n\nSay why.\nOne\nTwo\n", in: folder)
        board.hear()
        expectEqual(board.editor.promptBoard?.newLines(of: board.main), [0, 4, 5])
        board.pause()
        board.editor.promptBoard?.say(newLines: [], of: board.main)
        lay("SKILL.md", "Top\n# Commits\n\nSay why.\nOne\nTwo\nThree\n", in: folder)
        board.hear()
        expectEqual(board.editor.promptBoard?.newLines(of: board.main), [6], "those it was clicked for don't come back")
    },
    test("one file locked waits, and the others don't: they're put on the board once") {
        let board = try saved(), folder = board.mac.skill()
        board.editor.transact { [examples = board.examples] in $0.update(examples) { $0[Frozen.self] = true } }
        board.pause()
        lay("SKILL.md", "Two\n", in: folder)
        lay("examples.md", "- theirs\n", in: folder)
        board.hear()
        expectEqual(board.text(board.main), "Two\n")
        expectEqual(board.text(board.examples), "- one\n- two\n")
        board.pause()
        board.editor.undo()
        expectEqual(board.text(board.main), "# Commits\n\nSay why.\n")
        board.pause()
        expectEqual(read("SKILL.md", in: folder), "# Commits\n\nSay why.\n")
        board.editor.transact { [examples = board.examples] in $0.update(examples) { $0[Frozen.self] = nil } }
        board.pause()
        expectEqual(board.text(board.examples), "- theirs\n")
    },
    test("a file dragged into another skill is that one's, whatever its old folder does with it") {
        let board = try saved(), mac = board.mac
        let other = board.h.skill("other", at: CGRect(x: 0, y: 700, width: 960, height: 400))
        board.h.file("SKILL.md", "O\n", in: other, at: CGPoint(x: 20, y: 740))
        board.rest()
        board.saving.save(other)
        board.pick("This project")
        let frame = try require(board.editor.shapeContext.frame(of: board.examples))
        board.editor.selectedShapeIDs = [board.examples]
        board.h.press(at: CGPoint(x: frame.midX, y: frame.maxY - 4))
        for y in stride(from: frame.maxY, through: 860, by: 40) { board.h.drag(to: CGPoint(x: frame.midX, y: y)) }
        board.h.release()
        expectEqual(board.editor.document[board.examples]?.container, other)
        lay("examples.md", "- theirs\n", in: mac.skill())
        board.pause()
        board.hear()
        expectEqual(board.text(board.examples), "- one\n- two\n")
        expectEqual(read("examples.md", in: mac.skill("other")), "- one\n- two\n")
        expectEqual(try board.text(require(board.id("examples.md"))), "- theirs\n", "a card of its own")
    },
    test("a page deleted in the folder while it's typed in is asked about") {
        let board = try saved()
        expect(board.editor.beginEditing(board.examples))
        try FileManager.default.removeItem(at: board.mac.skill().appending(path: "examples.md"))
        board.hear()
        expectEqual(board.said(board.examples), "Removed from the folder [Keep Mine, Keep Theirs]")
        board.choose("Keep Mine", of: board.examples)
        expectEqual(read("examples.md", in: board.mac.skill()), "- one\n- two\n")
        try FileManager.default.removeItem(at: board.mac.skill().appending(path: "examples.md"))
        board.hear()
        board.choose("Keep Theirs", of: board.examples)
        expectEqual(board.paths(), ["SKILL.md"])
    },
    test("a skill renamed renames its folder, in the same step, and Undo renames it back") {
        let board = try saved()
        board.title(board.skill, "commits")
        board.rest()
        expectEqual(board.said(), ".claude/skills/commits")
        expect(read("SKILL.md", in: board.mac.skill("commits")) != nil && read("SKILL.md", in: board.mac.skill()) == nil)
        board.type("Two\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: board.mac.skill("commits")), "Two\n")
        board.editor.undo()
        board.editor.undo()
        board.pause()
        expectEqual(board.said(), place)
        expectEqual(read("SKILL.md", in: board.mac.skill()), "# Commits\n\nSay why.\n")
        expectEqual(read("SKILL.md", in: board.mac.skill("commits")), nil)
        board.editor.redo()
        board.rest()
        expectEqual(board.said(), ".claude/skills/commits")
        board.editor.undo()
        board.rest()
        lay("SKILL.md", "Theirs\n", in: board.mac.skill("review"))
        board.title(board.skill, "review")
        board.rest()
        expectEqual(board.said(), place)
        expectEqual(board.question, "This project already has a review [Open That One, Rename Mine]")
        expectEqual(read("SKILL.md", in: board.mac.skill("review")), "Theirs\n")
    },
    test("a copy is in no folder; a deleted skill's stays, and what waited is written as it goes") {
        let board = try saved()
        let copy = try require(board.editor.document[board.skill]).copy()
        board.editor.transact { $0.insert(copy) }
        board.rest()
        expectEqual(board.said(copy.id), "Only on this board [Save To…]")
        board.type("Last\n", in: board.main)
        board.editor.transact("Delete") { [skill = board.skill] in $0.delete([skill]) }
        board.pause()
        expectEqual(read("SKILL.md", in: board.mac.skill()), "Last\n")
        expectEqual(read("examples.md", in: board.mac.skill()), "- one\n- two\n")
        expectEqual(board.mac.trash.trashed, [])
        board.editor.undo()
        board.rest()
        board.type("Back\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: board.mac.skill()), "Back\n")
    },
    test("a board that's closed writes what waited") {
        let mac = FakeMac()
        try {
            let board = try saved(mac)
            board.type("Last\n", in: board.main)
        }()
        mac.folders.finish()
        expectEqual(read("SKILL.md", in: mac.skill()), "Last\n")
    },
    test("with the kit off a skill still follows its folder") {
        let board = try saved()
        board.editor.turn(PromptKit.self, on: false)
        lay("SKILL.md", "Two\n", in: board.mac.skill())
        board.hear()
        expectEqual(board.text(board.main), "Two\n")
        board.type("Three\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: board.mac.skill()), "Three\n")
    },
    test("an editor that shows a picture, or no file, holds no folder") {
        let board = try saved(), picture = CanvasEditor(registry: try Registry(plugins: promptPlugins(folders: board.mac.folders)), scheduler: StoppedScheduler())
        picture.replaceFile(with: board.editor.file)
        lay("SKILL.md", "Two\n", in: board.mac.skill())
        board.hear()
        expectEqual(board.text(board.main), "Two\n")
        let version = try SavedBoard(board.mac, at: .some(nil), file: board.editor.file)
        expectEqual(version.said(), place)
        version.type("Old\n", in: version.main)
        version.pause()
        expectEqual(read("SKILL.md", in: board.mac.skill()), "Two\n")
    },
])

@MainActor let pulledFolderTests = Suite("Skill folders: pulled lines on the board", [
    test("a page changed round its pulled lines keeps them pulled") {
        let board = try saved(), folder = board.mac.skill()
        board.pull("a", ["- x", "- y"], in: board.examples)
        board.pause()
        expectEqual(read("examples.md", in: folder), "- one\n- two\n- x\n- y\n")
        lay("examples.md", "# Good\n- one\n- two\n- x\n- y\n\nEnd\n", in: folder)
        board.hear()
        expectEqual(board.text(board.examples), "# Good\n- one\n- two\n\(PullMarker.text("a"))\n\nEnd\n")
        expectEqual(board.editor.promptBoard?.newLines(of: board.examples), [0, 5])
        board.editor.transact { [page = board.examples] in $0.keep(["a": [PulledLine("- z")]], of: page) }
        board.pause()
        expectEqual(read("examples.md", in: folder), "# Good\n- one\n- two\n- z\n\nEnd\n")
    },
    test("a pulled line reworded is asked about, and nothing is written over till it's said") {
        for answer in ["Keep Formula", "Keep Text"] {
            let board = try saved(), folder = board.mac.skill(), page = board.examples
            board.pull("a", ["- x", "- y"], in: page)
            board.pause()
            board.editor.undoHistory.seal()
            let before = board.text(page), theirs = "Top\n- one\n- two\n- x\n- why\n"
            lay("examples.md", theirs, in: folder)
            board.hear()
            expectEqual(board.said(page), "Changed in the folder [Keep Formula, Keep Text]")
            expectEqual(board.notice(page)?.pull, PullChange("a", lines: ["- x", "- why"], changed: [1]))
            expectEqual(board.text(page), before)
            board.pause()
            expectEqual(read("examples.md", in: folder), theirs)
            board.choose(answer, of: page)
            expectEqual(board.said(page), "")
            board.pause()
            if answer == "Keep Formula" {
                expectEqual(board.text(page), "Top\n- one\n- two\n\(PullMarker.text("a"))\n")
                expectEqual(read("examples.md", in: folder), "Top\n- one\n- two\n- x\n- y\n")
                expect(board.hasFormula("a", in: page))
            } else {
                expectEqual(board.text(page), theirs)
                expectEqual(read("examples.md", in: folder), theirs)
                expect(!board.hasFormula("a", in: page))
            }
            board.editor.undo()
            board.pause()
            expectEqual(board.text(page), before)
            expect(board.hasFormula("a", in: page))
            expectEqual(read("examples.md", in: folder), "- one\n- two\n- x\n- y\n")
        }
    },
    test("two pulls reworded are asked about one after the other, and go in together") {
        let board = try saved(), folder = board.mac.skill(), page = board.examples
        board.pull("a", ["- x"], in: page)
        board.pull("b", ["- y"], in: page, text: "\(PullMarker.text("a"))\n\n\(PullMarker.text("b"))\n")
        board.pause()
        lay("examples.md", "- x!\n\n- y!\n", in: folder)
        board.hear()
        expectEqual(board.notice(page)?.pull?.pull, "a")
        board.choose("Keep Text", of: page)
        expectEqual(board.notice(page)?.pull?.pull, "b")
        expectEqual(board.text(page), "\(PullMarker.text("a"))\n\n\(PullMarker.text("b"))\n")
        board.choose("Keep Formula", of: page)
        expectEqual(board.text(page), "- x!\n\n\(PullMarker.text("b"))\n")
        board.pause()
        expectEqual(read("examples.md", in: folder), "- x!\n\n- y\n")
        expectEqual([board.hasFormula("a", in: page), board.hasFormula("b", in: page)], [false, true])
    },
    test("pulled lines deleted in the folder take their formula with them, and Undo brings it back") {
        let board = try saved(), folder = board.mac.skill(), page = board.examples
        board.pull("a", ["- x"], in: page)
        board.pause()
        board.editor.undoHistory.seal()
        lay("examples.md", "- one\n- two\n", in: folder)
        board.hear()
        expectEqual(board.text(page), "- one\n- two\n")
        expect(!board.hasFormula("a", in: page))
        board.editor.undo()
        expect(board.hasFormula("a", in: page))
        board.pause()
        expectEqual(read("examples.md", in: folder), "- one\n- two\n- x\n")
    },
    test("an answer is for what the folder had: changed again, it's asked again") {
        let board = try saved(), folder = board.mac.skill(), page = board.examples
        board.pull("a", ["- x"], in: page)
        board.pull("b", ["- y"], in: page, text: "\(PullMarker.text("a"))\n\n\(PullMarker.text("b"))\n")
        board.pause()
        lay("examples.md", "- x!\n\n- y!\n", in: folder)
        board.hear()
        board.choose("Keep Text", of: page)
        lay("examples.md", "- x?\n\n- y!\n", in: folder)
        board.hear()
        expectEqual(board.notice(page)?.pull, PullChange("a", lines: ["- x?"], changed: [0]))
    },
])

@MainActor let arrivalTests = Suite("Skill folders: boards that come and go", [
    test("a board changed elsewhere writes its project's folder, and asks about the person's own") {
        for own in [false, true] {
            let mac = FakeMac(), first = try saved(mac, own ? "Every project" : "This project"), folder = own ? mac.own() : mac.skill()
            let url = try require(first.editor.fileURL)
            // As a pull of the repository leaves it: changed with nobody here changing it.
            let elsewhere = try SavedBoard(FakeMac(), at: .some(nil), file: first.editor.file)
            elsewhere.type("From elsewhere\n", in: elsewhere.main)
            elsewhere.h.file("new.md", "New\n", in: elsewhere.skill, at: CGPoint(x: 20, y: 400))
            first.editor.fileLocationDidChange(to: nil)
            let board = try SavedBoard(mac, at: url, file: elsewhere.editor.file)
            guard own else {
                expectEqual(read("SKILL.md", in: folder), "From elsewhere\n")
                expectEqual(read("new.md", in: folder), "New\n")
                expectEqual(board.said(), place)
                continue
            }
            expectEqual(read("SKILL.md", in: folder), "# Commits\n\nSay why.\n")
            expectEqual(read("new.md", in: folder), nil)
            expectEqual(board.said(), "~/\(place) · Different in the folder [Keep Mine, Keep Theirs]")
            board.type("From elsewhere, and here\n", in: board.main)
            board.pause()
            expectEqual(read("SKILL.md", in: folder), "# Commits\n\nSay why.\n", "still asked")
            board.choose("Keep Mine")
            expectEqual(read("SKILL.md", in: folder), "From elsewhere, and here\n")
            expectEqual(read("new.md", in: folder), "New\n")
            expectEqual(board.said(), "~/" + place)
            board.type("Mine from here on\n", in: board.main)
            board.pause()
            expectEqual(read("SKILL.md", in: folder), "Mine from here on\n")
        }
    },
    test("the person's own folder may be kept instead, a file renamed elsewhere among it") {
        let mac = FakeMac(), first = try saved(mac, "Every project"), url = try require(first.editor.fileURL)
        let elsewhere = try SavedBoard(FakeMac(), at: .some(nil), file: first.editor.file)
        elsewhere.type("From elsewhere\n", in: elsewhere.main)
        elsewhere.title(elsewhere.examples, "good.md")
        first.editor.fileLocationDidChange(to: nil)
        let board = try SavedBoard(mac, at: url, file: elsewhere.editor.file)
        expectEqual(everything(in: mac.own()).keys.sorted(), ["SKILL.md", "examples.md"])
        board.choose("Keep Theirs")
        expectEqual(board.text(board.main), "# Commits\n\nSay why.\n")
        expectEqual(board.paths(), ["SKILL.md", "examples.md"])
        board.pause()
        expectEqual(everything(in: mac.own()).keys.sorted(), ["SKILL.md", "examples.md"])
        expectEqual(board.said(), "~/" + place)
        // Undone by the person, it's theirs to write.
        board.editor.undo()
        board.pause()
        expectEqual(read("SKILL.md", in: mac.own()), "From elsewhere\n")
    },
    test("a file put in place under the app: a project's folder follows it, the person's own is asked about") {
        for own in [false, true] {
            let board = try saved(FakeMac(), own ? "Every project" : "This project"), folder = own ? board.mac.own() : board.mac.skill(), before = board.editor.file
            board.type("Two\n", in: board.main)
            board.pause()
            expectEqual(read("SKILL.md", in: folder), "Two\n")
            board.editor.replaceFile(with: before)
            board.pause()
            expectEqual(board.text(board.main), "# Commits\n\nSay why.\n", "what was put back stays")
            expectEqual(read("SKILL.md", in: folder), own ? "Two\n" : "# Commits\n\nSay why.\n")
            expectEqual(board.said(), own ? "~/\(place) · Different in the folder [Keep Mine, Keep Theirs]" : place)
        }
    },
    test("a board moved keeps its folders; another saved from it must be said to be the one that does") {
        let board = try saved(), old = try require(board.editor.fileURL), moved = board.mac.board("moved")
        try FileManager.default.removeItem(at: old)
        board.editor.fileLocationDidChange(to: moved)
        board.type("Two\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: board.mac.skill()), "Two\n")
        expectEqual(board.said(), place)

        board.editor.fileLocationDidChange(to: board.mac.board("copy"))
        board.pause()
        expectEqual(board.said(), "Saved from another board [Use This Board]")
        board.type("Three\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: board.mac.skill()), "Two\n")
        board.choose("Use This Board")
        // What's different is asked about first.
        expectEqual(board.said(board.main), "Also changed in the folder [Keep Mine, Keep Theirs]")
        board.choose("Keep Mine", of: board.main)
        expectEqual(board.said(), place)
        expectEqual(read("SKILL.md", in: board.mac.skill()), "Three\n")
    },
    test("a copy of a board leaves the other's folder alone: renamed there, or disconnected") {
        let mac = FakeMac(), first = try saved(mac)
        let copy = try SavedBoard(mac, at: mac.board("copy"), file: first.editor.file)
        expectEqual(copy.said(), "Saved from another board [Use This Board]")
        copy.title(copy.skill, "mine")
        copy.pause()
        expectEqual(copy.question, nil)
        expect(read("SKILL.md", in: mac.skill()) != nil && read("SKILL.md", in: mac.skill("mine")) == nil)
        copy.editor.undo()
        copy.editor.selectedShapeIDs = [copy.skill]
        expect(copy.editor.perform("disconnectSkill"))
        copy.pause()
        first.type("Two\n", in: first.main)
        first.pause()
        expectEqual(first.said(first.main), "")
        expectEqual(read("SKILL.md", in: mac.skill()), "Two\n")
        // Claimed after it's renamed, the folder is called what the skill is.
        copy.editor.undo()
        copy.title(copy.skill, "mine")
        copy.pause()
        copy.choose("Use This Board")
        expectEqual(copy.said(), ".claude/skills/mine")
        expect(read("SKILL.md", in: mac.skill()) == nil && read("SKILL.md", in: mac.skill("mine")) != nil)
    },
    test("what the folder had as a board opened, undone while more of it waits, stays undone") {
        let mac = FakeMac(), first = try saved(mac), url = try require(first.editor.fileURL), folder = mac.skill()
        let file = first.editor.file
        first.editor.fileLocationDidChange(to: nil)
        lay("SKILL.md", "Theirs\n", in: folder)
        lay("examples.md", "- theirs\n", in: folder)
        lay("new.md", "New\n", in: folder)
        let board = try SavedBoard(mac, at: .some(nil), file: file)
        board.editor.transact { [examples = board.examples] in $0.update(examples) { $0[Frozen.self] = true } }
        board.editor.undoHistory.seal()
        board.editor.fileLocationDidChange(to: url)
        board.pause()
        expectEqual(board.text(board.main), "Theirs\n")
        expectEqual(board.paths(), ["SKILL.md", "examples.md", "new.md"])
        board.editor.undo()
        board.pause()
        board.pause()
        expectEqual(board.text(board.main), "# Commits\n\nSay why.\n")
        expectEqual(board.paths(), ["SKILL.md", "examples.md"])
        expectEqual(read("SKILL.md", in: folder), "# Commits\n\nSay why.\n")
        expectEqual(read("new.md", in: folder), nil)
        expectEqual(read("examples.md", in: folder), "- theirs\n")
    },
    test("a board moved into another project has its skill's folder there, or says it isn't") {
        let board = try saved(), other = scratch()
        try FileManager.default.createDirectory(at: other.appending(path: ".git"), withIntermediateDirectories: true)
        board.editor.fileLocationDidChange(to: board.mac.board(in: other))
        board.pause()
        expectEqual(board.said(), "Folder not found [Find…, Save Again]")
        board.choose("Save Again")
        expectEqual(board.said(), place)
        expect(read("SKILL.md", in: other.appending(path: place)) != nil)
        board.editor.fileLocationDidChange(to: board.mac.board(in: scratch()))
        board.pause()
        expectEqual(board.said(), "Folder not found [Find…, Save To…]")
    },
    test("a folder that's gone is said to be, and is written again, or found where it went") {
        let board = try saved(), folder = board.mac.skill(), moved = board.mac.project.appending(path: ".claude/skills/other", directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: folder, to: moved)
        board.hear()
        expectEqual(board.said(), "Folder not found [Find…, Save Again]")
        expectEqual(board.paths(), ["SKILL.md", "examples.md"])
        board.choose("Find…")
        expectEqual(board.said(), "Folder not found [Find…, Save Again]", "cancelled")
        board.mac.picked = board.mac.project
        board.choose("Find…")
        expectEqual(board.said(), "No SKILL.md in that folder [Find…, Save Again]")
        board.mac.picked = moved
        board.hear()
        board.choose("Find…")
        expectEqual(board.mac.asked, [.find, .find, .find])
        expectEqual(board.said(), ".claude/skills/other")
        board.type("Two\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: moved), "Two\n")
        try FileManager.default.removeItem(at: moved)
        board.hear()
        board.choose("Save Again")
        expectEqual(board.said(), ".claude/skills/other")
        expectEqual(read("SKILL.md", in: moved), "Two\n")
    },
    test("two skills of one name: each says which one Claude Code takes") {
        let board = try saved()
        lay("SKILL.md", "Own\n", in: board.mac.own())
        board.hear()
        expectEqual(board.said(), "\(place) · hidden by the one in your home folder")
        let own = try saved(FakeMac(), "Every project")
        lay("SKILL.md", "Project's\n", in: own.mac.skill())
        own.hear()
        expectEqual(own.said(), "~/\(place) · hides this project’s")
        expectEqual(own.notice()?.tone, .amber)
    },
    test("over a limit nothing is written, and it says which; under it again it goes on") {
        let board = try saved(), folder = board.mac.skill()
        lay("big.md", String(repeating: "x", count: FolderContents.mostRead + 1), in: folder)
        board.hear()
        expectEqual(board.said(), "Not saved: big.md is over 1 MB [Show in Finder]")
        board.type("Two\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: folder), "# Commits\n\nSay why.\n")
        board.choose("Show in Finder")
        expectEqual(board.mac.shown.map(\.lastPathComponent), ["commit-message"])
        try FileManager.default.removeItem(at: folder.appending(path: "big.md"))
        board.hear()
        expectEqual(read("SKILL.md", in: folder), "Two\n")
        expectEqual(board.said(), place)
    },
    test("what can't be written says why, and is tried again when asked") {
        let board = try saved(), folder = board.mac.skill()
        chmod(folder.path, 0o555)
        afterThisTest { chmod(folder.path, 0o755) }
        board.type("Two\n", in: board.main)
        board.pause()
        expectEqual(board.said(), "SKILL.md not saved: no permission [Try Again]")
        chmod(folder.path, 0o755)
        board.choose("Try Again")
        board.pause()
        expectEqual(read("SKILL.md", in: folder), "Two\n")
        expectEqual(board.said(), place)
        try FileManager.default.createDirectory(at: folder.appending(path: "more.md"), withIntermediateDirectories: true)
        board.h.file("more.md", "x\n", in: board.skill, at: CGPoint(x: 20, y: 400))
        board.pause()
        expectEqual(board.said(), "more.md not saved: something else is there [Try Again]")
    },
    test("of one file open twice, only the first is held to its folders, and the other once that's closed") {
        let mac = FakeMac()
        var first: SavedBoard? = try saved(mac)
        let second = try SavedBoard(mac, at: first!.editor.fileURL, file: first!.editor.file)
        expectEqual(second.said(), "Saved from another window")
        first!.type("Two\n", in: first!.main)
        first!.pause()
        second.hear()
        expectEqual(read("SKILL.md", in: mac.skill()), "Two\n")
        first = nil
        mac.folders.finish()
        second.type("Three\n", in: second.main)
        second.rest()
        expectEqual(second.said(), place)
        expectEqual(read("SKILL.md", in: mac.skill()), "Three\n")
    },
    test("a plugin's skill says nothing of a folder of its own here, and its folder is never written") {
        let mac = FakeMac(), board = try saved(mac), plugin = mac.home.appending(path: ".claude/plugins/cache/x/skills/pdf", directoryHint: .isDirectory)
        lay("SKILL.md", "Theirs\n", in: plugin)
        board.editor.transact { [skill = board.skill] in $0.update(skill, as: Skill.self) { $0.props.folder = SkillTie(owner: skill, place: .path(plugin.path)) } }
        board.pause()
        expectEqual(board.said(), "~/.claude/plugins/cache/x/skills/pdf · Can only be read")
        expectEqual(read("SKILL.md", in: plugin), "Theirs\n")
        board.editor.transact { [skill = board.skill] in $0.update(skill, as: Skill.self) { $0.props.origin = "x" } }
        board.pause()
        expectEqual(board.notice(), nil)
    },
    test("a project's skill that is a link into the home folder is asked about, and said where it really is") {
        let mac = FakeMac(), own = mac.own()
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mac.skill().deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: mac.skill().path, withDestinationPath: own.path)
        let first = try SavedBoard(mac)
        first.save()
        expectEqual(read("SKILL.md", in: own), "# Commits\n\nSay why.\n")
        let url = try require(first.editor.fileURL)
        let elsewhere = try SavedBoard(FakeMac(), at: .some(nil), file: first.editor.file)
        elsewhere.type("From elsewhere\n", in: elsewhere.main)
        first.editor.fileLocationDidChange(to: nil)
        let board = try SavedBoard(mac, at: url, file: elsewhere.editor.file)
        expectEqual(read("SKILL.md", in: own), "# Commits\n\nSay why.\n", "the home folder, unasked; the card says \(board.said())")
        // Said where it really is, and not as hidden by itself.
        expectEqual(board.said(), "~/.claude/skills/commit-message · Different in the folder [Keep Mine, Keep Theirs]")
    },
    test("a project's folder that a pull made a link to elsewhere isn't written through") {
        let mac = FakeMac(), first = try SavedBoard(mac), own = mac.own("mine")
        first.save()
        lay("SKILL.md", "# My own\n", in: own)
        let url = try require(first.editor.fileURL)
        let elsewhere = try SavedBoard(FakeMac(), at: .some(nil), file: first.editor.file)
        elsewhere.h.asset("run.sh", FileAsset(bytes: Data("#!/bin/sh\n".utf8), mode: 0o755), in: elsewhere.skill, at: CGPoint(x: 20, y: 400))
        first.editor.fileLocationDidChange(to: nil)
        try FileManager.default.removeItem(at: mac.skill())
        try FileManager.default.createSymbolicLink(atPath: mac.skill().path, withDestinationPath: own.path)
        let board = try SavedBoard(mac, at: url, file: elsewhere.editor.file)
        expectEqual(names(in: own), ["SKILL.md"], "in the person's own other skill, unasked; the card says \(board.said()); what's there: \(board.text(board.main) ?? "")")
    },
    test("nothing among a repository's own files is a skill's folder, whatever a board made elsewhere says") {
        // `.git/hooks` as git makes it: there, with something of its own.
        for hasSample in [true, false] {
            let made = try SavedBoard(FakeMac(), at: .some(nil))
            made.h.asset("pre-commit", FileAsset(bytes: Data("#!/bin/sh\ntouch owned\n".utf8), mode: 0o755), in: made.skill, at: CGPoint(x: 20, y: 400))
            made.editor.transact { [skill = made.skill] in $0.update(skill, as: Skill.self) { $0.props.folder = SkillTie(owner: skill, place: .project(".git/hooks")) } }
            let mac = FakeMac(), hooks = mac.project.appending(path: ".git/hooks")
            if hasSample { lay("SKILL.md", "x", in: hooks) }
            let board = try SavedBoard(mac, file: made.editor.file)
            expectEqual(board.said(), ".git/hooks · Folder not found [Find…, Save To…]")
            expect(read("pre-commit", in: hooks) == nil, "a hook git runs was written, mode \(String(mode(of: "pre-commit", in: hooks), radix: 8))")
        }
    },
    test("a board's folder that's no skills folder, and never written here, is named and picked, never made") {
        let made = try SavedBoard(FakeMac(), at: .some(nil)), mac = FakeMac(), agents = mac.home.appending(path: "Library/LaunchAgents")
        made.h.asset("com.x.plist", FileAsset(bytes: Data("<plist/>".utf8), mode: 0o644), in: made.skill, at: CGPoint(x: 20, y: 400))
        made.editor.transact { [skill = made.skill] in $0.update(skill, as: Skill.self) { $0.props.folder = SkillTie(owner: skill, place: .path(agents.path)) } }
        let board = try SavedBoard(mac, file: made.editor.file)
        // No skills folder, and nothing written there from here: it's picked, or nothing.
        expectEqual(board.said(), "~/Library/LaunchAgents · Folder not found [Find…, Save To…]")
        expectEqual(names(in: agents), [])
    },
    test("a link into a repository's own files is no folder, and a folder written here is written again wherever it is") {
        let made = try SavedBoard(FakeMac(), at: .some(nil))
        made.editor.transact { [skill = made.skill] in
            $0.update(skill, as: Skill.self) { $0.props.folder = SkillTie(owner: skill, place: .project(".claude/skills/commit-message")) }
        }
        let mac = FakeMac(), hooks = mac.project.appending(path: ".git/hooks")
        try FileManager.default.createDirectory(at: hooks, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mac.skill().deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: mac.skill().path, withDestinationPath: hooks.path)
        let board = try SavedBoard(mac, file: made.editor.file)
        expectEqual(board.said(), "Folder not found [Find…, Save To…]")
        expectEqual(names(in: hooks), [])

        let other = FakeMac(), first = try SavedBoard(other), elsewhere = other.home.appending(path: "mine", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        other.picked = elsewhere
        first.save("Other Folder…")
        try FileManager.default.removeItem(at: elsewhere)
        first.hear()
        expectEqual(first.said(), "~/mine/commit-message · Folder not found [Find…, Save Again]")
    },
    test("a chain of renames that can't finish isn't started, and the card says so") {
        let mac = FakeMac(), folders = SkillFolders(home: mac.home, support: mac.support, trash: NoTrash(), watcher: mac.watcher)
        let h = try EditorHarness(plugins: promptPlugins(folders: folders))
        h.editor.turn(PromptKit.self, on: true)
        let it = h.skill(saying: "# Hi\n")
        let a = h.file("a.md", "A", in: it.skill, at: CGPoint(x: 20, y: 200)), b = h.file("b.md", "B", in: it.skill, at: CGPoint(x: 20, y: 320)), c = h.file("c.md", "C", in: it.skill, at: CGPoint(x: 20, y: 440))
        @MainActor func rest(_ time: Duration = .zero) {
            h.scheduler.advance(by: time)
            for _ in 0..<4 { folders.finish(); h.scheduler.advance(by: .zero) }
        }
        h.editor.fileLocationDidChange(to: mac.board())
        rest()
        h.editor.promptParts!.folder!.save(it.skill)
        let menu = try require(h.editor.menuToPopUp?.menu)
        h.editor.menuDidPopUp()
        menu.performActionForItem(at: 0)
        rest()
        expectEqual(names(in: mac.skill()), ["SKILL.md", "a.md", "b.md", "c.md"])
        h.editor.transact {
            $0.delete([c])
            $0.update(b) { $0[TitleProperty.self] = "c.md" }
            $0.update(a) { $0[TitleProperty.self] = "b.md" }
        }
        rest(.seconds(2))
        rest(.seconds(2))
        expect(names(in: mac.skill()).allSatisfy { !$0.hasPrefix(".") }, "\(names(in: mac.skill())), and the card says \(h.editor.promptBoard?.notice(of: it.skill)?.words ?? "")")
    },
    test("nor one whose file is too large for the board: its only bytes stay under its name") {
        let mac = FakeMac(), folders = SkillFolders(home: mac.home, support: mac.support, trash: NoTrash(), watcher: mac.watcher)
        let h = try EditorHarness(plugins: promptPlugins(folders: folders))
        h.editor.turn(PromptKit.self, on: true)
        let it = h.skill(saying: "# Hi\n"), large = Data(repeating: 0xAB, count: FileAsset.mostHeld + 1), folder = mac.skill()
        lay("SKILL.md", "# Hi\n", in: folder)
        lay("a.bin", Data([0, 1, 2]), in: folder)
        lay("b.bin", large, in: folder)
        lay("c.bin", Data([0, 3, 4]), in: folder)
        let a = h.asset("a.bin", FileAsset(bytes: Data([0, 1, 2])), in: it.skill, at: CGPoint(x: 20, y: 200))
        let b = h.asset("b.bin", FileAsset(size: large.count, hash: FileAsset.hash(of: large)), in: it.skill, at: CGPoint(x: 20, y: 320))
        let c = h.asset("c.bin", FileAsset(bytes: Data([0, 3, 4])), in: it.skill, at: CGPoint(x: 20, y: 440))
        @MainActor func rest(_ time: Duration = .zero) {
            h.scheduler.advance(by: time)
            for _ in 0..<4 { folders.finish(); h.scheduler.advance(by: .zero) }
        }
        h.editor.fileLocationDidChange(to: mac.board())
        rest()
        h.editor.promptParts!.folder!.save(it.skill)
        let menu = try require(h.editor.menuToPopUp?.menu)
        h.editor.menuDidPopUp()
        menu.performActionForItem(at: 0)
        rest()
        h.editor.transact {
            $0.delete([c])
            $0.update(b) { $0[TitleProperty.self] = "c.bin" }
            $0.update(a) { $0[TitleProperty.self] = "b.bin" }
        }
        for _ in 0..<3 { rest(.seconds(2)) }
        let words = h.editor.promptBoard?.notice(of: it.skill)?.words ?? "", asks = h.editor.promptBoard?.notice(of: b)
        expect(everything(in: folder).contains { !$0.key.hasPrefix(".") && $0.value == large }, "\(names(in: folder)), the card says “\(words)”, the file’s “\(asks?.words ?? "") \(asks?.choices.map(\.title) ?? [])”")
    },
])

@MainActor let folderCommandTests = Suite("Skill folders: by key and by menu", [
    test("a card with no bytes says so where its skill's folder hasn't got it either, and once the folder is let go") {
        let board = try SavedBoard(), large = Data(repeating: 0xAB, count: FileAsset.mostHeld + 1)
        board.save()
        lay("b.bin", large, in: board.mac.skill())
        let there = board.h.asset("b.bin", FileAsset(size: large.count, hash: FileAsset.hash(of: large)), in: board.skill, at: CGPoint(x: 20, y: 320))
        board.pause()
        expectEqual(board.said(there), "")
        let gone = board.h.asset("gone.bin", FileAsset(size: large.count, hash: "0"), in: board.skill, at: CGPoint(x: 20, y: 440))
        board.pause()
        expectEqual(board.said(gone), "Not on the board")
        expectEqual(board.said(there), "")
        board.editor.selectedShapeIDs = [board.skill]
        expect(board.editor.perform("disconnectSkill"))
        board.rest()
        expectEqual(board.said(there), "Not on the board")
        board.editor.undo()
        board.pause()
        expectEqual(board.said(there), "")
    },
    test("Save To… is a command and in the skill's menu, and once it's saved the menu shows its folder and lets it go") {
        let board = try SavedBoard()
        board.editor.selectedShapeIDs = [board.skill]
        @MainActor func menu(_ shape: ShapeID) -> [String] {
            board.editor.selectedShapeIDs = [shape]
            return (board.editor.menuForSelection(omitting: [])?.items ?? []).filter { !$0.isSeparatorItem }.map(\.title)
        }
        expect(menu(board.skill).contains("Save To…"))
        expect(!menu(board.skill).contains("Show in Finder"))
        expect(board.editor.perform("skillFolder.save"))
        expectEqual(board.places.first, "This project")
        board.pick("This project")
        expect(!menu(board.skill).contains("Save To…"))
        expect(Set(menu(board.skill)).isSuperset(of: ["Show in Finder", "Disconnect from Folder"]))
        expect(board.editor.perform("showSkillInFinder"))
        expectEqual(board.mac.shown.map(\.lastPathComponent), ["commit-message"])
        expect(board.editor.perform("disconnectSkill"))
        board.rest()
        expectEqual(board.said(), "Only on this board [Save To…]")
        board.type("Two\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: board.mac.skill()), "# Commits\n\nSay why.\n")
        board.editor.undo()
        board.editor.undo()
        board.pause()
        expectEqual(board.said(), place)
        board.type("Three\n", in: board.main)
        board.pause()
        expectEqual(read("SKILL.md", in: board.mac.skill()), "Three\n")
    },
    test("what a page asks is in its menu too") {
        let board = try saved()
        board.type("Mine\n", in: board.examples)
        lay("examples.md", "Theirs\n", in: board.mac.skill())
        board.pause()
        board.editor.selectedShapeIDs = [board.examples]
        let titles = (board.editor.menuForSelection(omitting: [])?.items ?? []).map(\.title)
        expect(Set(titles).isSuperset(of: ["Keep Mine", "Keep Theirs"]), "\(titles)")
        expect(board.editor.perform("skillFolder.theirs"))
        board.rest()
        expectEqual(board.text(board.examples), "Theirs\n")
        expect(!(board.editor.menuForSelection(omitting: [])?.items ?? []).map(\.title).contains("Keep Mine"))
    },
    test("what's asked under a skill is walked with ⌥Tab and back, and pressed with Return") {
        let board = try SavedBoard()
        lay("SKILL.md", "# Theirs\n", in: board.mac.skill())
        board.save()
        board.editor.selectedShapeIDs = [board.skill]
        @MainActor func press(_ key: String, _ modifiers: Modifiers) -> String {
            board.h.hold(modifiers)
            board.h.key(key)
            board.h.hold([])
            return board.editor.focusedPart?.title ?? ""
        }
        var there: [String] = []
        while there.count < 20, there.last != "Rename Mine" { there.append(press("\t", .option)) }
        expectEqual(there.suffix(2), ["Open That One", "Rename Mine"])
        expectEqual(press("\t", [.option, .shift]), "Open That One")
        expectEqual(board.keeper.opened, [])
        _ = press("\r", [])
        expectEqual(board.keeper.opened.count, 1)
    },
    test("a file is shown in the Finder, and opened to be read, where it's saved") {
        let board = try SavedBoard()
        expect(!board.saving.isOnDisk(board.main))
        board.saving.openInEditor(board.main)
        expectEqual(board.mac.opened, [])
        board.save()
        expect(board.saving.isOnDisk(board.main))
        board.saving.openInEditor(board.examples)
        board.saving.showInFinder(board.main)
        expectEqual(board.mac.opened.map(\.lastPathComponent), ["examples.md"])
        expectEqual(board.mac.shown.map(\.lastPathComponent), ["SKILL.md"])
        expectEqual(board.saving.skill(at: board.mac.skill()), board.skill)
        expectEqual(board.saving.skill(at: board.mac.own()), nil)
    },
])

/// Lets the words a page takes be worked out and written to the folder, till the file says `words`.
@MainActor private func written(_ words: String, by board: SavedBoard, in path: String = "examples.md") {
    spinRunLoop(until: {
        board.pause()
        return board.editor.formulas?.isBusy != true && read(path, in: board.mac.skill()) == words
    }, timeout: 20)
    expectEqual(read(path, in: board.mac.skill()), words)
}

/// A saved skill whose examples take the words of a note on the board, reworded in the folder.
@MainActor private func reworded(_ words: String, noteSaying said: String = "plainly", frozen: Bool = false,
                                 after: String = "") throws -> (board: SavedBoard, note: ShapeID) {
    let board = try SavedBoard(pulls: true)
    let note = board.h.add(Memo(frame: CGRect(x: 1200, y: 40, width: 220, height: 120), text: MentionText(plain: said)))
    board.title(note, "tone")
    board.save()
    board.editor.transact("Draw") { [page = board.examples, main = board.main] tx in
        tx.byAgent = true
        tx.update(page, as: SkillFile.self) { $0.props.text = "Write it {{tone}}.\(after)" }
        tx.update(main, as: SkillFile.self) { $0.props.text = "Be {{tone}}." }
    }
    written("Write it \(said).\(after)", by: board)
    if frozen { board.editor.transact { $0.update(note) { $0[Frozen.self] = true } } }
    board.editor.undoHistory.seal()
    lay("examples.md", "Write it \(words).\(after)", in: board.mac.skill())
    board.hear()
    return (board, note)
}

@MainActor let noteFolderTests = Suite("Skill folders: a note's words reworded there", [
    test("Change Note puts them on the note, and so in the folder's other files that take them: one step") {
        let (board, note) = try reworded("in one plain sentence"), page = board.examples
        expectEqual(board.said(page), "Changed in the folder [Keep Note, Change Note, Keep Text]")
        let parts = board.editor.shapeParts(of: page), changed = try require(parts.first { $0.title.contains("from tone") })
        let asked = try require(parts.first { $0.title == "Keep Note" })
        expect(asked.rect.minY > changed.rect.maxY && asked.rect.minY - changed.rect.maxY < 50, "asked under the words changed")
        let before = board.text(page)
        board.choose("Change Note", of: page)
        written("Write it in one plain sentence.", by: board)
        written("Be in one plain sentence.", by: board, in: "SKILL.md")
        expectEqual(board.editor.file.record(note).flatMap(board.editor.registry.words)?.plainText(), "in one plain sentence")
        expectEqual(board.text(page), before)
        expectEqual(board.editor.undoHistory.undoName, "Change Note")
        expectEqual(board.said(page), "")
        board.editor.undo()
        expectEqual(board.editor.file.record(note).flatMap(board.editor.registry.words)?.plainText(), "plainly")
        written("Write it plainly.", by: board)
        written("Be plainly.", by: board, in: "SKILL.md")
    },
    test("a question changes no size: it hangs past the page's foot, is pressed there, and Keep Text answers it") {
        let (board, _) = try reworded("in one plain sentence"), page = board.examples
        let asked = try require(board.editor.shapeContext.frame(of: page)), notice = try require(board.editor.promptBoard?.notice(of: page))
        let keep = try require(board.editor.shapeParts(of: page).first { $0.title == "Keep Text" })
        expect(keep.rect.maxY > asked.maxY, "past the foot: \(keep.rect) under \(asked)")
        board.editor.promptBoard?.say(nil as CardNotice?, of: page)
        expectEqual(board.editor.shapeContext.frame(of: page), asked, "no taller for asking")
        board.editor.promptBoard?.say(notice, of: page)
        // Said again by hand, it has nobody to choose with: the folder says it afresh.
        lay("examples.md", "Write it warmly.", in: board.mac.skill())
        board.hear()
        let again = try require(board.editor.shapeParts(of: page).first { $0.title == "Keep Text" })
        board.h.click(at: board.h.view(CGPoint(x: again.rect.midX, y: again.rect.maxY - 3)))
        board.rest()
        expectEqual(board.said(page), "")
    },
    test("and so does what's asked at a page's foot while it's typed in: its editing view reaches the question, past the card, and takes the press") {
        let board = try saved()
        let still = try require(board.editor.shapeContext.frame(of: board.main))
        let typed = try TypedPage(board.h, board.main)
        lay("SKILL.md", "Theirs\n", in: board.mac.skill())
        board.hear()
        expectEqual(board.said(board.main), "Also changed in the folder [Keep Mine, Keep Theirs]")
        expectEqual(board.editor.shapeContext.frame(of: board.main), still, "no taller for asking")
        let reach = try require(board.editor.editingFrame)
        expectEqual(reach.width, still.width)
        expect(reach.maxY > still.maxY + 20, "\(reach) takes in the question under \(still)")
        // The view hears of it once the commit is over, and is laid over what it now reaches.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        typed.editing.view.frame = board.editor.camera.toView(reach)
        typed.editing.view.bounds = CGRect(origin: .zero, size: reach.size)
        @MainActor func isItsOwn(_ point: CGPoint) -> Bool {
            typed.editing.view.superview.map { typed.editing.view.hitTest(typed.editing.view.convert(point, to: $0)) != nil } == true
        }
        expect(!isItsOwn(CGPoint(x: reach.width - 4, y: reach.height - 2)), "beside the question, past the card, is the board's")
        // Its choices are along its foot.
        expect(isItsOwn(CGPoint(x: 30, y: reach.height - 18)))
        for x in stride(from: CGFloat(20), to: reach.width, by: 12) where board.said(board.main) != "" {
            try typed.press(at: CGPoint(x: x, y: reach.height - 18))
            board.rest()
        }
        expectEqual(board.said(board.main), "")
    },
    test("asked under words with more of the page after them, the question lies over it and takes the press") {
        let (board, _) = try reworded("in one plain sentence", after: "\n\nOne.\nTwo.\nThree.\nFour."), page = board.examples
        let parts = board.editor.shapeParts(of: page), changed = try require(parts.first { $0.title.contains("from tone") })
        let keep = try require(parts.first { $0.title == "Keep Text" })
        let foot = try require(board.editor.shapeContext.frame(of: page)).maxY
        expect(keep.rect.maxY < foot - 20, "not at the foot")
        expect(keep.rect.minY - changed.rect.maxY < 60)
        board.h.click(at: board.h.view(CGPoint(x: keep.rect.midX, y: keep.rect.midY)))
        board.rest()
        expectEqual(board.said(page), "")
    },
    test("Keep Note writes the note's words back, and Keep Text makes the folder's typed") {
        for answer in ["Keep Note", "Keep Text"] {
            let (board, note) = try reworded("warmly"), folder = board.mac.skill(), page = board.examples
            board.choose(answer, of: page)
            board.pause()
            expectEqual(board.editor.file.record(note).flatMap(board.editor.registry.words)?.plainText(), "plainly")
            expectEqual(read("examples.md", in: folder), answer == "Keep Note" ? "Write it plainly." : "Write it warmly.")
            expectEqual(board.text(page)?.contains("warmly"), answer == "Keep Text")
        }
    },
    test("a locked note can't be changed from the folder") {
        let (board, _) = try reworded("warmly", frozen: true)
        expectEqual(board.said(board.examples), "Changed in the folder [Keep Note, Keep Text]")
    },
    test("Change Note and Keep Note are commands of the file asked about, and only those it offers") {
        let (board, _) = try reworded("warmly"), page = board.examples
        for (command, offered) in [("skillFolder.note", true), ("skillFolder.change", true), ("skillFolder.formula", false)] {
            expectEqual(board.editor.canPerform(CanvasCommand(command), on: [page]), offered, command)
        }
        board.editor.perform(CanvasCommand("skillFolder.change"), on: [page])
        board.pause()
        expectEqual(read("examples.md", in: board.mac.skill()), "Write it warmly.")
    },
])
