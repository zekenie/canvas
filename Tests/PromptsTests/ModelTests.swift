import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Prompts
import TestKit
import Titles

/// No pull comes to anything: the markers are taken out.
private struct NoPulledText: PulledText {
    func writtenOut(_ text: String, of page: ShapeID) -> String { PullMarker.replaced(in: text) { _ in [] } }
}

@MainActor let nameTests = Suite("Names and paths", [
    test("a skill's name is 1 to 64 lowercase letters, digits and hyphens, none at an end and never two together") {
        for name in ["a", "commit-message", "x2", "2-up", String(repeating: "a", count: 64)] { expectEqual(SkillName(name)?.text, name) }
        for name in ["", "-", "-a", "a-", "a--b", "Commit", "a b", "a_b", "é", "a/b", String(repeating: "a", count: 65)] { expectEqual(SkillName(name), nil, name) }
    },
    test("typing a name fixes it as it goes: capitals small, spaces and underscores hyphens, accents and other marks gone; a hyphen at the end waits") {
        expectEqual(SkillName.typed("Commit Message"), "commit-message")
        expectEqual(SkillName.typed("Commit "), "commit-")
        expectEqual(SkillName.typed("  Résumé  _tips!"), "resume-tips")
        expectEqual(SkillName.typed("--"), "")
        expectEqual(SkillName.typed(String(repeating: "ab", count: 50)).count, 64)
        expectEqual(SkillName(near: "Commit Message -")?.text, "commit-message")
        expectEqual(SkillName(near: "!?"), nil)
    },
    test("a name that's taken takes the next number, within 64 characters") {
        let name = try require(SkillName("commit-message")), second = try require(SkillName("commit-message-2"))
        expectEqual(name.free(among: []), name)
        expectEqual(name.free(among: [name]).text, "commit-message-2")
        expectEqual(name.free(among: [name, second]).text, "commit-message-3")
        let long = try require(SkillName(String(repeating: "a", count: 61) + "-bc"))
        expectEqual(long.free(among: [long]).text, String(repeating: "a", count: 61) + "-2")
    },
    test("a file's path stays in the skill's folder and names no hidden file") {
        for path in ["SKILL.md", "examples.md", "reference/a b.md", "scripts/run.sh", "a..b/c.md"] { expectEqual(FilePath(path)?.text, path) }
        for path in ["", "/a.md", "a//b.md", "a/", "../a.md", "a/../b.md", "a/..", ".", ".git/config", "a/.env", "a\n.md"] { expectEqual(FilePath(path), nil, path) }
        expect(try require(FilePath("SKILL.md")).isMain)
        expect(!(try require(FilePath("reference/SKILL.md")).isMain))
        expectEqual(FilePath("A/b.MD")?.key, FilePath("a/B.md")?.key)
        expectEqual(FilePath("guides/a.md")?.folder, "guides")
        expectEqual(FilePath("guides/a.md")?.name, "a.md")
        expectEqual(["a.md", "a.MD", "a.markdown", "a.sh", "Makefile"].map { FilePath($0)?.isPage }, [true, true, true, false, false])
    },
    test("a name typed for a file is a page where it says no ending, and a card's title makes a page's name") {
        expectEqual(FilePath(typed: " zoom-notes ")?.text, "zoom-notes.md")
        expectEqual(FilePath(typed: "reference/a.txt")?.text, "reference/a.txt")
        expectEqual(FilePath(typed: "../a"), nil)
        expectEqual(FilePath(typed: ""), nil)
        expectEqual(FilePath(pageFor: "Zoom notes, 2nd").text, "zoom-notes-2nd.md")
        expectEqual(FilePath(pageFor: "?!").text, "notes.md")
    },
    test("a path that's taken takes the next number before its ending, capitals aside") {
        let path = try require(FilePath("ref/examples.md"))
        expectEqual(path.free(among: [.main]), path)
        expectEqual(path.free(among: [try require(FilePath("ref/Examples.md"))]).text, "ref/examples-2.md")
        let plain = try require(FilePath("Makefile"))
        expectEqual(plain.free(among: [plain]).text, "Makefile-2")
    },
    test("a link is followed from its page's folder, and written so it's followed back; one that leaves the skill goes nowhere") {
        let page = try require(FilePath("reference/deep/a.md"))
        expectEqual(page.following("b.md")?.text, "reference/deep/b.md")
        expectEqual(page.following("./../b.md")?.text, "reference/b.md")
        expectEqual(page.following("../../SKILL.md"), .main)
        expectEqual(page.following("../../../other/SKILL.md"), nil)
        expectEqual(page.following("/etc/hosts"), nil)
        for (path, written) in [("reference/deep/b.md", "b.md"), ("reference/c.md", "../c.md"), ("SKILL.md", "../../SKILL.md"), ("other/deep/a.md", "../../other/deep/a.md")] {
            let file = try require(FilePath(path))
            expectEqual(file.written(from: page), written)
            expectEqual(page.following(written), file)
        }
        expectEqual(page.written(from: .main), "reference/deep/a.md")
    },
    test("a path with a space, a bracket or a per cent in it is written so its link is read back as it") {
        for path in ["zoom notes.md", "a (1).md", "50%.md", "c#.md", "naïve/日本.md"] {
            let file = try require(FilePath(path)), written = file.written(from: .main)
            let link = try require(PageText("See [it](\(written)).").links.first, path)
            expectEqual(FilePath.main.following(link.path), file)
            expectEqual(link.anchor, nil)
        }
    },
    test("SKILL.md in other letters is it too") { expect(try require(FilePath("skill.md")).isMain) },
])

/// A skill named commit-message: `examples.md` left of `reference/style.md`, `SKILL.md` under both, and a file with no name.
@MainActor private func world(_ h: EditorHarness, main: String = "---\nname: commit-message\n---\n") -> (skill: ShapeID, main: ShapeID, examples: ShapeID, style: ShapeID) {
    let skill = h.skill("commit-message", at: CGRect(x: 0, y: 0, width: 1200, height: 900))
    let style = h.file("reference/style.md", "Style", in: skill, at: CGPoint(x: 600, y: 40))
    let examples = h.file("examples.md", "One\r\nTwo", in: skill, at: CGPoint(x: 40, y: 40))
    let main = h.file("SKILL.md", main, in: skill, at: CGPoint(x: 40, y: 500))
    h.file(nil, "Unnamed", in: skill, at: CGPoint(x: 600, y: 500))
    return (skill, main, examples, style)
}

@MainActor let contentsTests = Suite("A skill's files", [
    test("SKILL.md comes first, then the rest as they're read, down and then across, each by its path, capitals aside") {
        let h = try promptHarness(), it = world(h)
        let contents = try require(SkillContents(of: it.skill, on: h.editor.document))
        expectEqual(contents.files.map { $0.path?.text }, ["SKILL.md", "examples.md", "reference/style.md", nil])
        expectEqual(contents.main?.id, it.main)
        expectEqual(contents[try require(FilePath("Reference/STYLE.md"))]?.id, it.style)
        expectEqual(contents[it.examples]?.path?.text, "examples.md")
        expectEqual(contents.paths.count, 3)
        expectEqual(SkillContents(of: it.main, on: h.editor.document)?.skill, nil, "a file isn't a skill")
        expectEqual(SkillContents(of: it.skill, in: h.editor.file)?.files.map(\.id), contents.files.map(\.id), "the same from the file")
    },
    test("a snapshot is every named file by path, byte for byte, and says which skill it is") {
        let h = try promptHarness(), it = world(h)
        let snapshot = try require(SkillSnapshot(of: it.skill, in: h.editor.file, pulls: NoPulledText()))
        expectEqual(snapshot.name?.text, "commit-message")
        expectEqual(snapshot.files.map(\.path.text), ["SKILL.md", "examples.md", "reference/style.md"])
        expectEqual(snapshot[try require(FilePath("examples.md"))]?.content.bytes, Data("One\r\nTwo".utf8))
        expectEqual(snapshot.files.map(\.mode), [nil, nil, nil])
        expectEqual(SkillSnapshot(of: it.skill, in: h.editor.file, pulls: NoPulledText()), snapshot, "the same of the same board")
    },
    test("an asset is its own bytes and mode, and one too large to hold is the folder's, by its hash; the second file at a path has no place") {
        let h = try promptHarness(), it = world(h), bytes = Data([0, 255, 10, 13])
        h.asset("run.sh", FileAsset(size: 4, hash: "aa", mode: 0o755, firstLines: "", base64: bytes.base64EncodedString()), in: it.skill, at: CGPoint(x: 40, y: 700))
        h.asset("big.png", FileAsset(size: 900_000, hash: "bb"), in: it.skill, at: CGPoint(x: 40, y: 740))
        h.file("Examples.md", "Later", in: it.skill, at: CGPoint(x: 40, y: 800))
        let snapshot = try require(SkillSnapshot(of: it.skill, in: h.editor.file, pulls: NoPulledText()))
        let script = try require(snapshot[try require(FilePath("run.sh"))])
        expectEqual(script.content, .bytes(bytes))
        expectEqual(script.mode, 0o755)
        expectEqual(snapshot[try require(FilePath("big.png"))]?.content, .inFolder(size: 900_000, hash: "bb"))
        expectEqual(snapshot.files.filter { $0.path.key == "examples.md" }.map(\.id), [it.examples])
    },
    test("pulls are written out: a marker on its own line goes with its line, one in a sentence only itself, and the rest is untouched") {
        let marker = PullMarker.text("a3f9"), other = PullMarker.text("b1")
        expectEqual(NoPulledText().writtenOut("One\n\(marker)\nTwo \(other)!\n", of: ShapeID()), "One\nTwo !\n")
        expectEqual(NoPulledText().writtenOut("One\r\n  \(marker)  \r\nTwo", of: ShapeID()), "One\r\nTwo")
        expectEqual(NoPulledText().writtenOut("<!--pull:-->\n<!-- pull:a -->", of: ShapeID()), "<!--pull:-->\n<!-- pull:a -->", "not markers")
        expectEqual(PullMarker.all(in: "é\n\(marker)").map(\.range), [2..<2 + marker.utf16.count], "UTF-16")

        let h = try promptHarness(), it = world(h, main: "# Examples\n\(marker)\nof \(other).\n")
        var kept = KeptPulls()
        kept["a3f9", on: it.main] = [PulledLine("- one", from: it.examples), PulledLine("- two")]
        kept["b1", on: it.main] = [PulledLine("3")]
        let snapshot = try require(SkillSnapshot(of: it.skill, in: h.editor.file, pulls: PulledLines(kept)))
        expectEqual(snapshot[.main]?.content.bytes.map { String(decoding: $0, as: UTF8.self) }, "# Examples\n- one\n- two\nof 3.\n")
        expectEqual(PulledLines(kept).writtenOut("\(marker)", of: it.main), "- one\n- two", "a last line with no end keeps none")
        expectEqual(PulledLines(kept).writtenOut("\(marker)\n", of: it.style), "", "another page's pull of that id is its own")
        kept["b1", on: it.main] = nil
        expectEqual(kept.pulls.count, 1)
    },
    test("kept answers are a turn's own, replaced and forgotten") {
        let turn = PartID(), one = PromptAnswer(text: "One", at: Date())
        var kept = KeptAnswers()
        kept[turn] = [one]
        expectEqual([kept[turn], kept[PartID()]], [[one], []])
        kept[turn] = []
        expectEqual(kept, KeptAnswers())
    },
])
