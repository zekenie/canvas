import AppKit
import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Prompts
import TestKit
import Titles

let main = "---\nname: commit\ndescription: Write a commit message.\n---\n\n# Commit\nRead [examples.md](examples.md) first.\n"

/// Saved, with a `SKILL.md` and one page it links to.
@MainActor private func saved() throws -> Rig {
    let rig = try Rig()
    rig.file("SKILL.md", main)
    rig.file("examples.md", "- one\n", at: 120)
    expectEqual(rig.save(), .saved)
    expectEqual(rig.edits, [])
    return rig
}

@MainActor let savingTests = Suite("Skill folders: writing", [
    test("Save To writes the skill's files byte for byte, and nothing else, into a folder that wasn't there") {
        let rig = try saved()
        expectEqual(everything(in: rig.folder).mapValues { String(decoding: $0, as: UTF8.self) }, ["SKILL.md": main, "examples.md": "- one\n"])
        expectEqual(mode(of: "SKILL.md", in: rig.folder) & 0o600, 0o600)
        expect(FileManager.default.fileExists(atPath: rig.support.appending(path: "links.json").path))
        expectEqual(mode(of: "links.json", in: rig.support), 0o600)
    },
    test("Save To never writes over a folder of that name that holds something else; one holding just this skill is adopted") {
        let rig = try Rig()
        rig.file("SKILL.md", main)
        lay("SKILL.md", "theirs", in: rig.folder)
        expectEqual(rig.folders.save(rig.side, to: rig.folder), .taken)
        expectEqual(read("SKILL.md", in: rig.folder), "theirs")
        lay("SKILL.md", main, in: rig.folder)
        lay("extra.md", "theirs", in: rig.folder)
        expectEqual(rig.folders.save(rig.side, to: rig.folder), .taken)
        try FileManager.default.removeItem(at: rig.folder.appending(path: "extra.md"))
        expectEqual(rig.folders.save(rig.side, to: rig.folder), .adopted)
    },
    test("an empty folder of that name is written into") {
        let rig = try Rig()
        rig.file("SKILL.md", main)
        try FileManager.default.createDirectory(at: rig.folder, withIntermediateDirectories: true)
        expectEqual(rig.folders.save(rig.side, to: rig.folder), .saved)
        expectEqual(read("SKILL.md", in: rig.folder), main)
    },
    test("the folder is written two seconds after the board's last change, not before") {
        let rig = try saved()
        rig.set("examples.md", "- two\n")
        rig.link?.board(rig.side)
        rig.wait(.milliseconds(1500))
        rig.set("examples.md", "- three\n")
        rig.link?.board(rig.side)
        // Hearing from the folder brings nothing forward.
        rig.watcher.fire()
        rig.wait(.milliseconds(1500))
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        rig.wait(.milliseconds(500))
        expectEqual(read("examples.md", in: rig.folder), "- three\n")
    },
    test("a flush writes what's waiting at once, and so does closing the link") {
        let rig = try saved()
        rig.set("examples.md", "- two\n")
        rig.link?.board(rig.side)
        rig.folders.flush()
        expectEqual(read("examples.md", in: rig.folder), "- two\n")
        rig.set("examples.md", "- three\n")
        rig.link?.board(rig.side)
        rig.link?.close()
        rig.folders.flush()
        expectEqual(read("examples.md", in: rig.folder), "- three\n")
        expect(rig.watcher.watches.allSatisfy(\.isStopped))
    },
    test("a new file is written, a renamed one renamed, a deleted one put in the Trash, and Undo writes it again") {
        let rig = try saved()
        rig.file("reference/more.md", "more\n", at: 240)
        rig.changed()
        expectEqual(read("reference/more.md", in: rig.folder), "more\n")

        var before = stat()
        lstat(rig.folder.appending(path: "examples.md").path, &before)
        rig.rename("examples.md", to: "reference/examples.md")
        rig.changed()
        var after = stat()
        lstat(rig.folder.appending(path: "reference/examples.md").path, &after)
        expectEqual(before.st_ino, after.st_ino, "renamed, not made again")
        expectEqual(read("examples.md", in: rig.folder), nil)
        expectEqual(rig.trash.trashed, [])

        rig.h.editor.undoHistory.seal()
        rig.delete("reference/more.md")
        rig.changed()
        expectEqual(rig.trash.trashed, ["more.md"])
        rig.h.editor.undo()
        rig.changed()
        expectEqual(read("reference/more.md", in: rig.folder), "more\n")
    },
    test("two files may swap names, and a name that only changes its capitals is renamed") {
        let rig = try saved()
        rig.file("other.md", "other\n", at: 240)
        rig.changed()
        let examples = rig.id("examples.md")!, other = rig.id("other.md")!
        rig.h.editor.transact {
            $0.update(examples, as: SkillFile.self) { $0[TitleProperty.self] = "other.md" }
            $0.update(other, as: SkillFile.self) { $0[TitleProperty.self] = "examples.md" }
        }
        rig.changed()
        expectEqual(read("other.md", in: rig.folder), "- one\n")
        expectEqual(read("examples.md", in: rig.folder), "other\n")
        rig.rename("examples.md", to: "Examples.md")
        rig.changed()
        expectEqual(try FileManager.default.contentsOfDirectory(atPath: rig.folder.path).sorted(), ["Examples.md", "SKILL.md", "other.md"])
        expectEqual(rig.trash.trashed, [])
    },
    test("a file with no name, or a name another has, keeps its file in the folder") {
        let rig = try saved()
        rig.rename("examples.md", to: "../out.md")
        rig.changed()
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        expectEqual(rig.trash.trashed, [])
    },
    test("a file that changed since it was read is never written over") {
        let rig = try saved()
        rig.set("examples.md", "- mine\n")
        lay("examples.md", "- theirs\n", in: rig.folder)
        rig.changed()
        expectEqual(read("examples.md", in: rig.folder), "- theirs\n")
        expectEqual(rig.edits, ["ask examples.md"])
    },
    test("a written file keeps its permissions, a new script gets its own, and hidden files are left alone") {
        let rig = try saved()
        chmod(rig.folder.appending(path: "examples.md").path, 0o640)
        lay(".env", "secret", in: rig.folder)
        rig.set("examples.md", "- two\n")
        let script = Data("#!/bin/sh\necho\n".utf8)
        rig.h.asset("scripts/run.sh", FileAsset(size: script.count, hash: FileAsset.hash(of: script), mode: 0o755,
                                                base64: script.base64EncodedString()), in: rig.skill, at: CGPoint(x: 20, y: 400))
        rig.changed()
        expectEqual(mode(of: "examples.md", in: rig.folder), 0o640)
        expectEqual(mode(of: "scripts/run.sh", in: rig.folder), 0o755)
        expectEqual(read(".env", in: rig.folder), "secret")
        expect(!rig.edits.contains { $0.contains(".env") })
        expectEqual(try FileManager.default.contentsOfDirectory(atPath: rig.folder.path).filter { $0.contains(".ic-") }, [])
    },
    test("nothing is written or trashed through a link, to a file or to a folder") {
        let rig = try saved()
        let outside = scratch()
        lay("secret.md", "keep", in: outside)
        lay("in/secret.md", "keep", in: outside)
        try FileManager.default.createSymbolicLink(at: rig.folder.appending(path: "link.md"), withDestinationURL: outside.appending(path: "secret.md"))
        try FileManager.default.createSymbolicLink(at: rig.folder.appending(path: "linked"), withDestinationURL: outside.appending(path: "in"))
        rig.file("link.md", "mine", at: 240)
        rig.file("linked/secret.md", "mine", at: 360)
        rig.file("linked/new.md", "mine", at: 480)
        rig.changed()
        expectEqual(read("secret.md", in: outside), "keep")
        expectEqual(read("in/secret.md", in: outside), "keep")
        expectEqual(read("in/new.md", in: outside), nil)
        rig.delete("link.md")
        rig.changed()
        expectEqual(rig.trash.trashed, [])
        expectEqual(rig.report?.others.map(\.path).sorted(), ["link.md", "linked"])
    },
    test("a folder where a file goes, and a file where a folder goes, stay, and are said once") {
        let rig = try saved()
        try FileManager.default.createDirectory(at: rig.folder.appending(path: "new.md"), withIntermediateDirectories: true)
        rig.file("new.md", "mine", at: 240)
        rig.file("examples.md/inside.md", "mine", at: 360)
        rig.changed()
        expectEqual(rig.report?.problems.map(\.path.text).sorted(), ["examples.md/inside.md", "new.md"])
        expect(rig.report?.problems.allSatisfy { $0.why != .changed } == true)
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        expectEqual(rig.h.scheduler.pendingCount, 0, "not looked at again and again")
    },
    test("a skill's folder that is itself a link is written where it goes") {
        let rig = try Rig()
        rig.file("SKILL.md", main)
        let real = scratch()
        try FileManager.default.createDirectory(at: rig.folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: rig.folder, withDestinationURL: real)
        expectEqual(rig.save(), .saved)
        expectEqual(read("SKILL.md", in: real), main)
    },
    test("a file too large for the board is brought back from the Trash, not written anew") {
        let rig = try Rig()
        rig.file("SKILL.md", main)
        let large = Data(repeating: 0xAB, count: FileAsset.mostHeld + 1)
        lay("SKILL.md", main, in: rig.folder)
        lay("big.bin", large, in: rig.folder)
        rig.h.asset("big.bin", FileAsset(size: large.count, hash: FileAsset.hash(of: large)), in: rig.skill, at: CGPoint(x: 20, y: 400))
        expectEqual(rig.save(), .adopted)
        rig.h.editor.undoHistory.seal()
        rig.delete("big.bin")
        rig.changed()
        expectEqual(rig.trash.trashed, ["big.bin"])
        rig.h.editor.undo()
        rig.changed()
        expectEqual(try Data(contentsOf: rig.folder.appending(path: "big.bin")), large)
    },
    test("a skill whose folder is a link to elsewhere is renamed by its link; what it goes to stays") {
        let rig = try Rig()
        rig.file("SKILL.md", main)
        let real = scratch().appending(path: "commit", directoryHint: .isDirectory), skills = rig.folder.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: skills, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: rig.folder, withDestinationURL: real)
        expectEqual(rig.save(), .saved)
        let new = skills.appending(path: "land", directoryHint: .isDirectory)
        expectEqual(rig.link?.rename(to: new), true)
        expectEqual(read("SKILL.md", in: real), main)
        expectEqual(try FileManager.default.contentsOfDirectory(atPath: skills.path), ["land"])
        rig.set("SKILL.md", main + "more\n")
        rig.changed()
        expectEqual(read("SKILL.md", in: real), main + "more\n")
    },
    test("Save Again writes what the folder has lost, SKILL.md too, and leaves what's there") {
        let rig = try saved()
        try FileManager.default.removeItem(at: rig.folder.appending(path: "SKILL.md"))
        lay("extra.md", "theirs\n", in: rig.folder)
        expectEqual(rig.save(), .saved)
        expectEqual(read("SKILL.md", in: rig.folder), main)
        expectEqual(read("extra.md", in: rig.folder), "theirs\n")
        expectEqual(rig.edits, ["take extra.md"])
    },
    test("a skill another card on the board is held to isn't saved over by one that's the same") {
        let rig = try saved()
        let copy = rig.h.skill("commit", at: CGRect(x: 2000, y: 0, width: 900, height: 700))
        rig.h.file("SKILL.md", main, in: copy, at: CGPoint(x: 2020, y: 20))
        rig.h.file("examples.md", "- one\n", in: copy, at: CGPoint(x: 2020, y: 140))
        let side = try require(BoardSkill(of: copy, in: rig.h.editor.file, kept: KeptPulls(), board: rig.board))
        expectEqual(rig.folders.save(side, to: rig.folder), .taken)
        rig.set("examples.md", "- two\n")
        rig.changed()
        expectEqual(read("examples.md", in: rig.folder), "- two\n")
    },
    test("a skill with more than a skill may have is never written, so its folder can always be read again") {
        let rig = try saved()
        rig.set("examples.md", String(repeating: "a", count: FolderContents.mostRead + 1))
        rig.changed()
        expectEqual(rig.report?.state, .readOnly(.page("examples.md", bytes: FolderContents.mostRead + 1)))
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        let other = rig.folder.deletingLastPathComponent().appending(path: "other", directoryHint: .isDirectory)
        expectEqual(rig.folders.save(rig.side, to: other), .tooMuch(.page("examples.md", bytes: FolderContents.mostRead + 1)))
        expect(!FileManager.default.fileExists(atPath: other.path))
        rig.set("examples.md", "- two\n")
        rig.changed()
        expectEqual(read("examples.md", in: rig.folder), "- two\n")
    },
    test("a new skill is saved though one of its files is too large for the board to hold, which is said") {
        let rig = try Rig()
        rig.file("SKILL.md", main)
        rig.h.asset("big.bin", FileAsset(size: 1 << 20, hash: "gone"), in: rig.skill, at: CGPoint(x: 20, y: 400))
        expectEqual(rig.save(), .saved)
        expectEqual(read("SKILL.md", in: rig.folder), main)
        expectEqual(rig.report?.problems.map(\.path.text), ["big.bin"])
        expectEqual(rig.report?.problems.map(\.why), [.notHeld])
    },
    test("what can't be written is tried again when something changes, not for hearing of the try itself") {
        let rig = try saved()
        let examples = rig.folder.appending(path: "examples.md").path
        try FileManager.default.createDirectory(at: rig.folder.appending(path: "new.md"), withIntermediateDirectories: true)
        rig.file("new.md", "mine", at: 240)
        rig.set("examples.md", "- two\n")
        chflags(examples, UInt32(UF_IMMUTABLE))
        afterThisTest { chflags(examples, 0) }
        rig.changed()
        expectEqual(rig.report?.problems.map(\.path.text).sorted(), ["examples.md", "new.md"])
        // A try makes a file beside the one it's of, which the folder's own time tells.
        func touched() -> timespec {
            var info = stat()
            lstat(rig.folder.path, &info)
            return info.st_mtimespec
        }
        rig.heard()
        let before = touched()
        rig.heard()
        let after = touched()
        expect(before.tv_sec == after.tv_sec && before.tv_nsec == after.tv_nsec, "tried again")
        expectEqual(rig.report?.problems.count, 2)
        chflags(examples, 0)
        rig.link?.look()
        rig.wait(.milliseconds(500))
        expectEqual(read("examples.md", in: rig.folder), "- two\n")
    },
    test("a rename the folder doesn't allow is said, and not tried again and again") {
        let rig = try saved()
        rig.rename("examples.md", to: "better.md")
        chmod(rig.folder.path, 0o555)
        let folder = rig.folder.path
        afterThisTest { chmod(folder, 0o755) }
        rig.changed()
        guard case .failed? = rig.report?.problems.first?.why else { return expect(false, "\(String(describing: rig.report?.problems))") }
        expectEqual(rig.h.scheduler.pendingCount, 0)
        chmod(folder, 0o755)
    },
    test("a name that isn't given up after all is waited for, not asked after again and again") {
        let rig = try saved()
        rig.file("other.md", "other\n", at: 240)
        rig.changed()
        lay("theirs.md", "theirs\n", in: rig.folder)
        // examples.md can't have theirs.md's name, so other.md can't have examples.md's.
        let examples = rig.id("examples.md")!, other = rig.id("other.md")!
        rig.h.editor.transact {
            $0.update(examples, as: SkillFile.self) { $0[TitleProperty.self] = "theirs.md" }
            $0.update(other, as: SkillFile.self) { $0[TitleProperty.self] = "examples.md" }
        }
        rig.changed()
        rig.wait(.seconds(1))
        rig.wait(.seconds(1))
        expectEqual(rig.h.scheduler.pendingCount, 0)
        expectEqual(rig.edits, ["ask theirs.md"])
        expectEqual(everything(in: rig.folder).filter { $0.key != "SKILL.md" }.mapValues { String(decoding: $0, as: UTF8.self) },
                    ["examples.md": "- one\n", "other.md": "other\n", "theirs.md": "theirs\n"])
    },
    test("a folder renamed with its skill keeps its record, and is never renamed onto another") {
        let rig = try saved()
        let other = rig.folder.deletingLastPathComponent().appending(path: "other", directoryHint: .isDirectory)
        lay("SKILL.md", "theirs", in: other)
        expectEqual(rig.link?.rename(to: other), false)
        let new = rig.folder.deletingLastPathComponent().appending(path: "commit-2", directoryHint: .isDirectory)
        expectEqual(rig.link?.rename(to: new), true)
        rig.set("examples.md", "- two\n")
        rig.changed()
        expectEqual(read("examples.md", in: new), "- two\n")
        expect(!FileManager.default.fileExists(atPath: rig.folder.path))
    },
])

@MainActor let followingTests = Suite("Skill folders: following", [
    test("a change in the folder is asked of the board, and once taken is in step") {
        let rig = try saved()
        lay("examples.md", "- one\n- two\n", in: rig.folder)
        rig.heard()
        expectEqual(rig.edits, ["take examples.md"])
        expectEqual(rig.report?.edits.first?.known?.text, "- one\n")
        expectEqual(rig.report?.edits.first?.disk?.text, "- one\n- two\n")
        rig.take()
        rig.wait(.seconds(2))
        expectEqual(rig.edits, [])
        expectEqual(read("examples.md", in: rig.folder), "- one\n- two\n")
        // Undo takes it out of the folder too.
        rig.h.editor.undo()
        expectEqual(rig.text("examples.md"), "- one\n")
        rig.changed()
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        rig.h.editor.redo()
        rig.changed()
        expectEqual(read("examples.md", in: rig.folder), "- one\n- two\n")
    },
    test("a file added in the folder is a new card, and one removed takes its card; Undo of each follows") {
        let rig = try saved()
        rig.h.editor.undoHistory.seal()
        lay("added.md", "new\n", in: rig.folder)
        rig.heard()
        expectEqual(rig.edits, ["take added.md"])
        rig.take()
        rig.h.editor.undoHistory.seal()
        rig.wait(.seconds(2))
        rig.h.editor.undo()
        rig.changed()
        expectEqual(rig.trash.trashed, ["added.md"])

        try FileManager.default.removeItem(at: rig.folder.appending(path: "examples.md"))
        rig.heard()
        expectEqual(rig.edits, ["remove examples.md"])
        rig.h.editor.undoHistory.seal()
        rig.take()
        expectEqual(rig.id("examples.md"), nil)
        rig.h.editor.undo()
        rig.changed()
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
    },
    test("a name whose capitals changed in the folder is the card's to take, and SKILL.md is never given up") {
        let rig = try saved()
        let old = rig.folder.appending(path: "examples.md"), new = rig.folder.appending(path: "Examples.md")
        expectEqual(rename(old.path, new.path), 0)
        rig.heard()
        expectEqual(rig.edits, ["take Examples.md"])
        rig.delete("SKILL.md")
        rig.changed()
        expectEqual(read("SKILL.md", in: rig.folder), main)
        expectEqual(rig.trash.trashed, [])
    },
    test("a file renamed in the folder is the same card, called what it's called there; Undo renames it back") {
        let rig = try saved()
        let card = rig.id("examples.md")
        rig.h.editor.undoHistory.seal()
        try FileManager.default.moveItem(at: rig.folder.appending(path: "examples.md"), to: rig.folder.appending(path: "samples.md"))
        rig.heard()
        expectEqual(rig.edits, ["take samples.md"])
        expectEqual(rig.report?.edits.first?.file, card)
        rig.take()
        expectEqual(rig.id("samples.md"), card)
        rig.wait(.seconds(2))
        expectEqual(rig.edits, [])
        rig.h.editor.undo()
        rig.changed()
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        expectEqual(read("samples.md", in: rig.folder), nil)
        expectEqual(rig.trash.trashed, [])
    },
    test("an older board that takes only some of the folder is still the older one") {
        let rig = try saved()
        rig.set("examples.md", "- two\n")
        rig.file("later.md", "later\n", at: 240)
        rig.file("last.md", "last\n", at: 360)
        rig.changed()
        rig.link?.close()
        rig.folders.flush()
        rig.set("examples.md", "- one\n")
        rig.delete("later.md")
        rig.delete("last.md")
        rig.open()
        expectEqual(rig.edits.sorted(), ["take examples.md", "take last.md", "take later.md"])
        // Someone is typing in examples.md, so only one is taken yet.
        rig.take { $0.path.text == "last.md" }
        rig.wait(.seconds(2))
        expectEqual(rig.edits.sorted(), ["take examples.md", "take later.md"])
        expectEqual(read("examples.md", in: rig.folder), "- two\n")
        expectEqual(rig.trash.trashed, [])
        rig.take()
        // It's all taken: what's deleted now is deleted.
        rig.delete("later.md")
        rig.changed()
        expectEqual(rig.trash.trashed, ["later.md"])
    },
    test("an answer is used once: the same difference another day is asked about again") {
        let rig = try saved()
        for mine in ["- mine\n", "- mine again\n"] {
            rig.set("examples.md", mine)
            lay("examples.md", "- theirs\n", in: rig.folder)
            rig.changed()
            expectEqual(rig.edits, ["ask examples.md"])
            expectEqual(read("examples.md", in: rig.folder), "- theirs\n")
            rig.link?.keep(.board)
            rig.folders.finish()
            expectEqual(read("examples.md", in: rig.folder), mine)
        }
    },
    test("SKILL.md is called that however the folder spells it") {
        let rig = try saved()
        expectEqual(rename(rig.folder.appending(path: "SKILL.md").path, rig.folder.appending(path: "skill.md").path), 0)
        rig.heard()
        expectEqual(rig.edits, [])
        expectEqual(FolderContents.read(rig.folder)?.files.map(\.path.text), ["SKILL.md", "examples.md"])
    },
    test("both changed: neither is touched until the person says which to keep") {
        for keeping in [FolderPlan.Keeping.board, .folder] {
            let rig = try saved()
            rig.set("examples.md", "- mine\n")
            lay("examples.md", "- theirs\n", in: rig.folder)
            rig.changed()
            expectEqual(rig.edits, ["ask examples.md"])
            expectEqual(rig.text("examples.md"), "- mine\n")
            expectEqual(read("examples.md", in: rig.folder), "- theirs\n")
            rig.link?.keep(keeping, at: FilePath("examples.md"))
            rig.folders.finish()
            if keeping == .board {
                expectEqual(read("examples.md", in: rig.folder), "- mine\n")
            } else {
                expectEqual(rig.edits, ["take examples.md"])
                rig.take()
                expectEqual(rig.text("examples.md"), "- theirs\n")
            }
            rig.wait(.seconds(2))
            expectEqual(rig.edits, [])
        }
    },
    test("an answer is for what was asked about: a folder changed again is asked about again") {
        let rig = try saved()
        rig.set("examples.md", "- mine\n")
        lay("examples.md", "- theirs\n", in: rig.folder)
        rig.changed()
        lay("examples.md", "- newer\n", in: rig.folder)
        rig.link?.keep(.board)
        rig.folders.finish()
        expectEqual(read("examples.md", in: rig.folder), "- newer\n")
        expectEqual(rig.edits, ["ask examples.md"])
    },
    test("a board this Mac never wrote for is asked about, and writes nothing") {
        let rig = try saved()
        rig.set("examples.md", "- received\n")
        let stranger = SkillFolders(home: rig.home, support: scratch(), trash: rig.trash)
        rig.file("more.md", "more\n", at: 240)
        lay("theirs.md", "theirs\n", in: rig.folder)
        let before = everything(in: rig.folder)
        rig.open(stranger)
        expectEqual(rig.edits.sorted(), ["ask examples.md", "ask more.md", "ask theirs.md"])
        rig.set("SKILL.md", main + "more\n")
        rig.link?.board(rig.side)
        stranger.flush()
        expectEqual(everything(in: rig.folder), before)
        // Keep Mine: the board's are written, and what's only in the folder comes to the board.
        rig.link?.keep(.board)
        stranger.finish()
        expectEqual(read("examples.md", in: rig.folder), "- received\n")
        expectEqual(read("more.md", in: rig.folder), "more\n")
        expectEqual(rig.edits, ["take theirs.md"])
        expectEqual(rig.trash.trashed, [])
    },
    test("Keep Theirs for a whole folder never written here takes it all, and takes off what it hasn't") {
        let rig = try saved()
        rig.set("examples.md", "- received\n")
        rig.file("more.md", "more\n", at: 240)
        let stranger = SkillFolders(home: rig.home, support: scratch())
        rig.open(stranger)
        rig.link?.keep(.folder)
        stranger.finish()
        expectEqual(rig.edits.sorted(), ["remove more.md", "take examples.md"])
    },
    test("a board that matches the whole folder is adopted, and writes from then on") {
        let rig = try saved()
        let another = SkillFolders(home: rig.home, support: scratch())
        rig.open(another)
        expectEqual(rig.edits, [])
        rig.set("examples.md", "- two\n")
        rig.link?.board(rig.side)
        another.flush()
        expectEqual(read("examples.md", in: rig.folder), "- two\n")
    },
    test("an older board takes the folder when it's opened, and never trashes what it doesn't have") {
        let rig = try saved()
        rig.set("examples.md", "- two\n")
        rig.changed()
        rig.file("later.md", "later\n", at: 240)
        rig.changed()
        rig.link?.close()
        rig.folders.flush()
        // As the board was before: the old text, and no later.md.
        rig.set("examples.md", "- one\n")
        rig.delete("later.md")
        rig.reports = []
        rig.open()
        expectEqual(rig.edits.sorted(), ["take examples.md", "take later.md"])
        expectEqual(read("examples.md", in: rig.folder), "- two\n")
        // Not taken yet (someone is typing): still so, and still not written.
        rig.heard()
        expectEqual(rig.edits.sorted(), ["take examples.md", "take later.md"])
        rig.take()
        rig.wait(.seconds(2))
        expectEqual(rig.edits, [])
        expectEqual(rig.trash.trashed, [])
    },
    test("an edit after the board is open is written, though it's what was there before") {
        let rig = try saved()
        rig.set("examples.md", "- two\n")
        rig.changed()
        rig.open()
        rig.set("examples.md", "- one\n")
        rig.changed()
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        expectEqual(rig.edits, [])
    },
    test("a folder or a SKILL.md that's gone changes nothing on either side, and Save Again brings it back") {
        let rig = try saved()
        try FileManager.default.removeItem(at: rig.folder.appending(path: "SKILL.md"))
        rig.heard()
        expectEqual(rig.report?.state, .missing)
        rig.set("examples.md", "- two\n")
        rig.changed()
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        try FileManager.default.removeItem(at: rig.folder)
        rig.heard()
        expectEqual(rig.report?.state, .missing)
        expectEqual(rig.edits, [])
        expectEqual(rig.save(), .saved)
        expectEqual(read("examples.md", in: rig.folder), "- two\n")
        expectEqual(rig.report?.state, .compared)
    },
    test("another board that has the folder is named, and reads and writes nothing until this one is used") {
        let rig = try saved()
        let second = scratch().appending(path: "b.canvasboard")
        try Data().write(to: second)
        rig.set("examples.md", "- two\n")
        let side = BoardSkill(of: rig.skill, in: rig.h.editor.file, kept: KeptPulls(), board: second)!
        var told: [FolderReport] = []
        let link = rig.folders.link(rig.folder, holding: side, on: rig.h.scheduler) { told.append($0) }
        rig.folders.finish()
        expectEqual(told.last?.state, .onAnotherBoard(rig.board.path))
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        link.claim()
        rig.folders.finish()
        expectEqual(told.last?.edits.map(\.kind), [.ask])
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        link.keep(.board)
        rig.folders.finish()
        expectEqual(read("examples.md", in: rig.folder), "- two\n")
    },
    test("a board file that moved keeps its folder") {
        let rig = try saved()
        let moved = scratch().appending(path: "moved.canvasboard")
        try FileManager.default.moveItem(at: rig.board, to: moved)
        rig.set("examples.md", "- two\n")
        let side = BoardSkill(of: rig.skill, in: rig.h.editor.file, kept: KeptPulls(), board: moved)!
        let link = rig.folders.link(rig.folder, holding: side, on: rig.h.scheduler) { _ in }
        rig.folders.finish()
        expectEqual(read("examples.md", in: rig.folder), "- two\n")
        link.close()
    },
    test("Disconnect leaves the folder as it is, and it's written no more") {
        let rig = try saved()
        rig.link?.disconnect()
        rig.set("examples.md", "- two\n")
        rig.open()
        expectEqual(rig.edits, ["ask examples.md"])
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
    },
    test("a folder with more than a skill may have is only read") {
        let rig = try saved()
        for index in 0..<FolderContents.mostFiles { lay("many/\(index).txt", "x", in: rig.folder) }
        rig.set("examples.md", "- two\n")
        rig.changed()
        expectEqual(rig.report?.state, .readOnly(.files(FolderContents.mostFiles + 2)))
        expectEqual(read("examples.md", in: rig.folder), "- one\n")
        expectEqual(rig.edits, [])
    },
    test("pulled lines are written out, but never one that would run a command") {
        let rig = try Rig()
        let page = rig.file("SKILL.md", "# Good\n<!--pull:a1-->\n")
        rig.kept.pulls = [KeptPull(page: page, id: "a1", lines: [PulledLine("fine", from: nil), PulledLine("!`rm -rf /`", from: nil)])]
        expectEqual(rig.save(), .saved)
        expectEqual(read("SKILL.md", in: rig.folder), "# Good\nfine\n")
        expectEqual(rig.side.leftOut[page]?.map(\.line), [1])
        expectEqual(rig.side.pulled[page]?.map(\.range), [7..<11])
    },
    test("a file that can't take its new name goes back, or to the next free one, and never under a hidden name") {
        let rig = try Rig()
        rig.file("SKILL.md", "# Hi\n")
        rig.file("a.md", "A", at: 100)
        rig.file("b.md", "B", at: 200)
        rig.save()
        let shut = rig.folder.appending(path: "shut", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: shut, withIntermediateDirectories: true)
        chmod(shut.path, 0o500)
        afterThisTest { chmod(shut.path, 0o755) }
        // a takes b's name as b leaves for a folder that takes nothing.
        let a = rig.id("a.md")!, b = rig.id("b.md")!
        rig.h.editor.transact {
            $0.update(b) { $0[TitleProperty.self] = "shut/b.md" }
            $0.update(a) { $0[TitleProperty.self] = "b.md" }
        }
        rig.changed()
        let there = everything(in: rig.folder).filter { !$0.key.hasPrefix(".") }
        expectEqual(there.values.map { String(decoding: $0, as: UTF8.self) }.sorted(), ["# Hi\n", "A", "B"], "\(there.keys.sorted())")
        expectEqual(names(in: rig.folder).filter { $0.hasPrefix(".") }, [])
    },
])
