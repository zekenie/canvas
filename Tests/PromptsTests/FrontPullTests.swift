import Canvas
import Foundation
import LanguageModels
import Prompts
import TestKit

private func marked(_ short: String) -> String { short.replacing(/<([a-z])>/) { PullMarker.text(String($0.1)) } }

private func written(_ source: String, _ pulls: [String: [String]]) -> CommandGuard.Page { CommandGuard.write(source) { pulls[$0.id] ?? [] } }

/// What a `SKILL.md` whose pulls came to `pulls` says once written out: `key` reads as `value`, and the file read back, as it was left or
/// with its body added to, is the page again.
@MainActor private func expectReads(_ front: String, _ pulls: [String: [String]], _ key: String = "description", as value: String,
                                    file: StaticString = #fileID, line: UInt = #line) {
    let source = marked("---\nname: a\n\(front)\n---\nbody\n"), out = written(source, pulls)
    let matter = FrontMatter(out.text)
    expectEqual(matter?.problem, nil, out.text, file: file, line: line)
    expectEqual(matter?[key], value, out.text, file: file, line: line)
    expectEqual(FrontMatter.body(of: out.text), "body\n", out.text, file: file, line: line)
    for added in ["", "more\n"] {
        let back = PulledBack(out.text + added, known: out.text, spans: out.pulled, page: source)
        expectEqual(back.changes, [], out.text, file: file, line: line)
        expectEqual(back.page().text, source + added, out.text, file: file, line: line)
    }
}

/// A page whose front matter has a line's pull is written with the page's own `---` lines and without the pull's line, and read back as it
/// was left, or added to, is the page again. `matter` has the markers as `marked` has them.
@MainActor private func expectLeftOut(_ matter: String, _ pulls: [String: [String]], ending: String = "\n", reads: [String: String] = [:],
                                      as expected: String? = nil, file: StaticString = #fileID, line: UInt = #line) {
    func lines(_ text: String) -> String { text.replacingOccurrences(of: "\n", with: ending) }
    let source = lines(marked("---\n\(matter)\n---\n# Title\n")), out = written(source, pulls)
    let bare = lines(marked("---\n" + (expected ?? matter.replacingOccurrences(of: #"(?m)^[ \t]*<[a-z]>(\n|$)"#, with: "", options: .regularExpression).trimmingCharacters(in: .newlines)) + "\n---\n# Title\n"))
    expectEqual(out.text, bare, file: file, line: line)
    let front = FrontMatter(out.text)
    expectEqual(front?.problem, nil, out.text, file: file, line: line)
    expectEqual(FrontMatter.body(of: out.text), lines("# Title\n"), out.text, file: file, line: line)
    for (key, value) in reads { expectEqual(front?[key], value, out.text, file: file, line: line) }
    for added in ["", lines("more\n")] {
        let back = PulledBack(out.text + added, known: out.text, spans: out.pulled, page: source)
        expectEqual(back.changes, [], out.text, file: file, line: line)
        expectEqual(back.page().text, source + added, out.text, file: file, line: line)
        // Written again, the folder has what it had.
        expectEqual(written(back.page().text, pulls).text, out.text + added, file: file, line: line)
    }
}

@MainActor let frontPullTests = Suite("Skill folders: pulled words in front matter", [
    test("words YAML would read as something else are quoted, and read back as they were") {
        for words in ["Note: read it", "ends:", "a #b", "# A heading", "- a dash", "\"so\" it goes", "'quoted'", "[one]", "{one}", "*all*", "&a", "!x",
                      "|", "> more", "%a", "@who", "`code`", "true", "Null", "12", "a:\tb", "a\t#b", "back\\slash: \"q\""] {
            expectReads("description: <a>", ["a": [words]], as: words)
        }
        expectReads("description: <a>", ["a": ["one", "two: three"]], as: "one, two: three")
    },
    test("what an older YAML reader takes for a number or a date, and characters it won't have, are quoted and escaped") {
        for (words, line) in [("1_000", "\"1_000\""), (".inf", "\".inf\""), ("-.NaN", "\"-.NaN\""), ("1:30", "\"1:30\""), ("2026-01-02", "\"2026-01-02\""),
                                 ("2026-01-02 10:00:00", "\"2026-01-02 10:00:00\""), ("<<", "\"<<\""), ("a\u{7F}b", "\"a\\u007Fb\""),
                                 ("a\u{1}b", "\"a\\u0001b\""), ("\tfirst", "\"\\tfirst\"")] {
            expectEqual(written(marked("---\ndescription: <a>\n---\n"), ["a": [words]]).text, "---\ndescription: \(line)\n---\n")
            expectReads("description: <a>", ["a": [words]], as: words)
        }
        expectEqual(FrontMatter.setting("description", to: "a\u{85}b", in: ""), "---\ndescription: \"a\\u0085b\"\n---\n")
        expectEqual(written(marked("---\ntags: [<a>, two]\n---\n"), ["a": [""]]).text, "---\ntags: [\"\", two]\n---\n")
    },
    test("in a sentence the whole value is quoted, what was typed round the pull with it") {
        expectReads("description: Say \"<a>\" \\ then", ["a": ["a: b"]], as: "Say \"a: b\" \\ then")
        expectReads("description: Use when <a> and <b>", ["a": ["x: y"], "b": ["z"]], as: "Use when x: y and z")
        expectReads("description: Use when\n  <a> happens", ["a": ["this: that"]], as: "Use when this: that happens")
    },
    test("a field already quoted has only the words escaped") {
        expectReads("description: \"Say \\\"<a>\\\" now\"", ["a": ["a \"b\" \\c"]], as: "Say \"a \"b\" \\c\" now")
        expectReads("description: 'It''s <a>'", ["a": ["Bo's: own"]], as: "It's Bo's: own")
    },
    test("words that need no quotes are written as they are") {
        for (front, words) in [("description: <a>", "plain words, with \"some\" marks"),
                               ("description: \"<a>\"", "a: b"), ("description: |\n  <a> done", "a: b # c")] {
            let source = marked("---\nname: a\n\(front)\n---\n# Note: <b>\n"), pulls = ["a": [words], "b": ["x: y"]]
            let plain = source.replacingOccurrences(of: PullMarker.text("a"), with: words).replacingOccurrences(of: PullMarker.text("b"), with: "x: y")
            expectEqual(written(source, pulls).text, plain)
        }
        let untouched = "---\ndescription: 'typed'\nother: a\n---\nbody <!--pull:z-->\n"
        expectEqual(written(untouched, ["z": ["k: v"]]).text, "---\ndescription: 'typed'\nother: a\n---\nbody k: v\n")
    },
    test("a list's item and a map's value are quoted too") {
        for front in ["tags:\n  - <a>\n  - two", "metadata:\n  note: <a>\n  other: two", "tags: [<a>, two]"] {
            let source = marked("---\n\(front)\n---\n"), out = written(source, ["a": ["x, y: \"z\""]])
            let quoted = "\"x, y: \\\"z\\\"\""
            expectEqual(out.text, source.replacingOccurrences(of: PullMarker.text("a"), with: quoted))
            expectEqual(PulledBack(out.text, known: out.text, spans: out.pulled, page: source).page().text, source)
        }
    },
    test("words reworded in the folder are asked about as words, and words typed round them are the page's") {
        let source = marked("---\ndescription: Use <a>\n---\n"), pulls = ["a": ["x: y"]], out = written(source, pulls)
        expectEqual(out.text, "---\ndescription: \"Use x: y\"\n---\n")
        let typed = PulledBack("---\ndescription: \"Use x: y always\"\n---\n", known: out.text, spans: out.pulled, page: source)
        expectEqual(typed.page().text, marked("---\ndescription: Use <a> always\n---\n"))
        let reworded = PulledBack("---\ndescription: \"Use x: z\"\n---\n", known: out.text, spans: out.pulled, page: source)
        expectEqual(reworded.changes.map(\.lines), [["x: z"]])
        expectEqual(reworded.page().text, source)
        // Kept as text, what needs quotes has them.
        expectEqual(reworded.page(typed: ["a"]).text, "---\ndescription: \"Use x: z\"\n---\n")
    },
    test("what a model is offered says the same words as the folder") {
        let h = try Two(joined: false), page = try require(SkillContents(of: h.commit, on: h.editor.document)?.main?.id)
        h.editor.transact { transaction in
            transaction.update(page, as: SkillFile.self) { $0.props.text = marked("---\nname: commit-message\ndescription: <a>\n---\nSay why.\n") }
            transaction.keep(["a": [PulledLine("Write: \"well\" # always")]], of: page)
        }
        h.desk.join(h.prompt, to: h.commit)
        h.desk.join(h.prompt, to: h.changelog)
        let system = try require(try h.ask().system)
        expect(system.contains("- commit-message: Write: \"well\" # always\n"), system)
    },
    test("a skill loaded whole goes without its front matter, whatever its pull says") {
        let h = try Two(joined: false), page = try require(SkillContents(of: h.commit, on: h.editor.document)?.main?.id)
        h.editor.transact { transaction in
            transaction.update(page, as: SkillFile.self) { $0.props.text = marked("---\nname: commit-message\ndescription: <a>\n---\nSay why.\n") }
            transaction.keep(["a": [PulledLine("Note: always")]], of: page)
        }
        h.desk.join(h.prompt, to: h.commit)
        let system = try require(try h.ask().system)
        expect(system.contains("Say why.") && !system.contains("description:"), system)
    },
    test("saved to a folder it's quoted there, left alone nothing is asked, and changed there the page keeps its pull and its own front matter") {
        let rig = try Rig()
        let source = marked("---\nname: commit\ndescription: <a>\n---\nBody\n"), page = rig.file("SKILL.md", source)
        rig.kept.pulls = [KeptPull(page: page, id: "a", lines: [PulledLine("Note: \"one\"", from: nil)])]
        let saved = "---\nname: commit\ndescription: \"Note: \\\"one\\\"\"\n---\nBody\n"
        expectEqual(rig.save(), .saved)
        expectEqual(read("SKILL.md", in: rig.folder), saved)
        rig.open()
        expectEqual(rig.edits, [])
        expectEqual(read("SKILL.md", in: rig.folder), saved)
        lay("SKILL.md", saved + "More\n", in: rig.folder)
        let back = PulledBack(saved + "More\n", known: saved, spans: rig.side.pulled[page] ?? [], page: source)
        expectEqual(back.changes, [])
        expectEqual(back.page().text, source + "More\n")
    },
    test("a typed value with a tab YAML would read as something else is quoted") {
        for value in ["a:\tb", "a\t#b"] {
            let out = FrontMatter.setting("description", to: value, in: "---\nname: a\n---\n")
            expect(out.contains("description: \""), out)
            expectEqual(FrontMatter(out)?.description, value)
        }
    },
    test("a pull alone on its line in front matter is no part of a value: the front matter closes where it did, whatever the pull comes to") {
        for pulls in [["a": ["x"]], ["a": []], ["a": ["Note: \"one\"", "two"]]] {
            expectLeftOut("name: a\ndescription:\n  <a>", pulls)
            expectLeftOut("name: a\ndescription: Use when\n  <a>", pulls, reads: ["description": "Use when"])
            expectLeftOut("description: Use when\n  <a>\nlicense: x", pulls, reads: ["description": "Use when", "license": "x"])
        }
        let x = ["a": ["x: y"], "b": ["# z"]]
        expectLeftOut("description:\n  <a>\n  then this", x, reads: ["description": "then this"])
        expectLeftOut("description: Use when\n  <a>\n  done", x, reads: ["description": "Use when done"])
        expectLeftOut("description: Use when\n  <a>\n  <b>\n  done", x, reads: ["description": "Use when done"])
        expectLeftOut("description: |\n  one\n<a>\n  two\nlicense: x", x, reads: ["license": "x"])
        expectLeftOut("description: \"Use\n  <a>\n  done\"\nlicense: x", x, reads: ["license": "x"])
        expectLeftOut("tags:\n  - one\n  <a>", x)
        expectLeftOut("tags:\n  - one\n  <a>\n  - two\nlicense: x", x, reads: ["license": "x"])
        expectLeftOut("name: a\n<a>", x)
        expectLeftOut("description: Use when\n  <a>\nlicense: x", x, ending: "\r\n", reads: ["license": "x"])
        expectLeftOut("description:\n  <a>", x, ending: "\r\n")
    },
    test("a value that a pull in a sentence has quoted keeps its place with a line's pull inside it") {
        let pulls = ["a": ["x"], "b": ["y: z"]]
        expectLeftOut("description: Use <b>\n<a>\n  done", pulls, as: "description: \"Use y: z\n  done\"")
        expectLeftOut("description: Use <b>\n  <a>\n  done\nlicense: x", pulls, reads: ["description": "Use y: z done", "license": "x"],
                      as: "description: \"Use y: z\n  done\"\nlicense: x")
    },
    test("with no guard, as a page is counted and tried, a line's pull is written where it stands and the front matter still closes") {
        for matter in ["name: a\ndescription:\n  <a>", "description: Use when\n  <a>\nlicense: x", "description: Use when\n  <a>\n  done"] {
            let h = try Two(joined: false), page = try require(SkillContents(of: h.commit, on: h.editor.document)?.main?.id)
            h.editor.transact { $0.keep(["a": [PulledLine("x: y")]], of: page) }
            let source = marked("---\n\(matter)\n---\n# Title\n")
            let out = PulledLines(h.editor.file[PulledLinesProperty.self]).writtenOut(source, of: page)
            expect(out.hasPrefix("---\n") && out.hasSuffix("\n---\n# Title\n"), out)
            expectEqual(out.components(separatedBy: "\n").filter { $0 == "---" }.count, 2, out)
        }
    },
])
