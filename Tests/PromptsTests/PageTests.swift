import Foundation
import Prompts
import TestKit

@MainActor let pageTests = Suite("A page's text", [
    test("each line is what it is, and none is lost: joined with their ends they're the source") {
        let source = "---\nname: a\n---\r\n# Title\n\nWords\n- item\n1. first\n```sh\n# not a heading\n```\n"
        let page = PageText(source)
        expectEqual(page.paragraphs.map(\.kind), [.frontMatter, .frontMatter, .frontMatter, .heading(level: 1), .blank, .text, .item, .item, .fence, .code, .fence, .blank])
        expectEqual(page.paragraphs.map { page[$0.range] }, source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n"))
        expect(page.isCode(at: (source as NSString).range(of: "not a").location))
        expect(!page.isCode(at: (source as NSString).range(of: "Words").location))
        expectEqual(PageText("").paragraphs.map(\.kind), [.blank])
        expectEqual(PageText("a\n\n---\n").paragraphs.map(\.kind), [.text, .blank, .text, .blank], "a rule further down starts no front matter")
    },
    test("headings have their level, an anchor of their own, and everything under them") {
        let page = PageText("# One Two!\nx\n## Same\ny\n## Same ##\n# Last")
        expectEqual(page.headings.map(\.title), ["One Two!", "Same", "Same", "Last"])
        expectEqual(page.headings.map(\.level), [1, 2, 2, 1])
        expectEqual(page.headings.map(\.anchor), ["one-two", "same", "same-1", "last"])
        expectEqual(page.headings.map { page[$0.section] }, ["# One Two!\nx\n## Same\ny\n## Same ##\n", "## Same\ny\n", "## Same ##\n", "# Last"])
        expectEqual(page.heading(at: "same-1")?.line, page.headings[2].line)
        expectEqual(PageText("#no\n####### no").headings, [])
    },
    test("links go to files, with their heading; the web's, a picture's and code's are none") {
        let page = PageText("é [Style](reference/style.md#tone) and [here](#top), [web](https://a.b/c.md) ![pic](a.png) `[no](no.md)`\n```\n[no](no.md)\n```")
        expectEqual(page.links.map(\.path), ["reference/style.md", ""])
        expectEqual(page.links.map(\.anchor), ["tone", "top"])
        expectEqual(page.links.first?.label, "Style")
        expectEqual(page.links.map { page[$0.range] }, ["[Style](reference/style.md#tone)", "[here](#top)"])
        expectEqual(page.links.map { page[$0.target] }, ["reference/style.md#tone", "#top"])
        expectEqual(PageText("[a](my%20file.md)").links.first?.path, "my file.md")
    },
    test("blanks are the names in double braces, not code's") {
        let page = PageText("Write for {{ change }} and {{style}} `{{no}}` {{}}\n```\n{{no}}\n```")
        expectEqual(page.blanks.map(\.name), ["change", "style"])
        expectEqual(page.blanks.map { page[$0.range] }, ["{{ change }}", "{{style}}"])
    },
    test("the lines Claude Code would run are found: a command after !, and each line of a ```! block") {
        let page = PageText("Now: !`git status`\nWow!`x`\n`ls`\n```!\ngit diff\ngit log\n```\n```sh\nls\n```")
        expectEqual(page.commands.map { page[$0] }, ["Now: !`git status`", "git diff", "git log"])
    },
    test("paths typed by hand are found, bare or in backticks: not a link's, a web address's, or a word with a dot in it") {
        let page = PageText("Run `scripts/condense.py` first, read ../canvas/query.md and notes.md. [a](b.md) e.g. https://x.dev/c.md `git log`\n```\nsee d.md\n```")
        expectEqual(page.paths.map(\.path), ["scripts/condense.py", "../canvas/query.md", "notes.md"])
        expectEqual(page.paths.map(\.isCode), [true, false, false])
        expectEqual(page.paths.map { page[$0.range] }, ["`scripts/condense.py`", "../canvas/query.md", "notes.md"])
    },
    test("a line's inline code and a list item's marker are found where they are") {
        let page = PageText("  12. a `b` ``c`d``\n- x\n# H `i`")
        expectEqual(page.codeSpans.map { page[$0] }, ["`b`", "``c`d``", "`i`"])
    },
    test("strong and slanted words are found with their marks, and a mark that's only a character isn't") {
        func found(_ line: String) -> [String] {
            let page = PageText(line)
            return PageEmphasis.all(in: line, except: page.codeSpans + page.links.map(\.range)).map {
                ($0.isStrong ? "b" : "") + ($0.isSlanted ? "i" : "") + " " + (line as NSString).substring(with: NSRange($0.range))
            }
        }
        expectEqual(found("- **Say why.** Then *what*, __then__ _how_."), ["b **Say why.**", "b __then__", "i *what*", "i _how_"])
        expectEqual(found("**one** and **two**"), ["b **one**", "b **two**"])
        expectEqual(found("**`code` in it, [a](b_c_d.md)**"), ["b **`code` in it, [a](b_c_d.md)**"])
        expectEqual(found("**a *b* c** and ***both***"), ["bi ***both***", "b **a *b* c**", "i *b*"])
        for line in ["* an item", "2 * 3 * 4", "a_name_like_this", "a*b*c", "`**code**`", "**never closed", "\\*not\\*", "** spaced **", "****", "***", "_", "`a**` b **`c`"] {
            expectEqual(found(line), [], line)
        }
    },
    test("a heading's marks alone are a heading with no words") {
        expectEqual(["#", "##", "# ", "## ##"].map { PageText($0).headings.map { "\($0.level)\($0.title)" } }, [["1"], ["2"], ["1"], ["2"]])
    },
])

@MainActor let frontMatterTests = Suite("Front matter", [
    test("its fields are read, plain, quoted, on several lines and in blocks") {
        let source = "---\nname: commit-message\ndescription: \"Says: it \\\"well\\\"\"\nsingle: 'it''s'\nlong: one\n  two\nblock: |\n  a\n    b\nfolded: >-\n  a\n  b\n\n  c\nallowed-tools:\n  - Read\n# a remark\nurl: https://a.b\n---\nBody"
        let matter = try require(FrontMatter(source))
        expectEqual(matter.problem, nil)
        expectEqual(matter.name, "commit-message")
        expectEqual(matter.description, "Says: it \"well\"")
        expectEqual(matter["single"], "it's")
        expectEqual(matter["long"], "one two")
        expectEqual(matter["block"], "a\n  b")
        expectEqual(matter["folded"], "a b\nc")
        expectEqual(matter["allowed-tools"], "- Read")
        expectEqual(matter["url"], "https://a.b")
        expectEqual((source as NSString).substring(from: matter.range.upperBound), "Body")
    },
    test("one that can't be read says where: no closing line, a line that's no field, a colon and a space in plain words, a quote left open") {
        expectEqual(FrontMatter("---\nname: a\nnonsense\n---")?.problem?.line, 3)
        for (source, line) in [("---\nname: a\n", "---"), ("---\nname: a\nnonsense\n---", "nonsense"), ("---\ndescription: Use: when\n---", "description: Use: when"),
                               ("---\nname: \"a\n---", "name: \"a")] {
            let problem = FrontMatter(source)?.problem
            expectEqual(problem.map { (source as NSString).substring(with: NSRange($0.range)) }, line, source)
            expectEqual(FrontMatter.setting("name", to: "b", in: source), source, "and it's never written")
        }
        expectEqual(FrontMatter("name: a"), nil)
        expectEqual(FrontMatter("\u{FEFF}---\nname: a\n---\n")?.name, "a")
    },
    test("a list or a map under a field is shown as written and never rewritten as one line; one in brackets is written as brackets") {
        let source = "---\nallowed-tools:\n  - Read\n  - Grep\ntags: [a, b]\nmetadata:\n  owner: me\nnote: |\n  one\n---\n"
        let matter = try require(FrontMatter(source))
        expectEqual(matter.fields.map(\.isOneValue), [false, true, false, true])
        expectEqual(FrontMatter.setting("tags", to: "[a, b, c]", in: source), source.replacingOccurrences(of: "[a, b]", with: "[a, b, c]"))
        expectEqual(FrontMatter.setting("name", to: "", in: "---\n---\n"), "---\nname:\n---\n", "an empty one is only its key")
    },
    test("a field written as a block of lines is written as one again, under its mark and indent, with the file's line ends") {
        for end in ["\n", "\r\n"] {
            let source = ["---", "description: |-", "    One.", "", "    Two: three.", "license: MIT", "---", ""].joined(separator: end)
            let written = FrontMatter.setting("description", to: "One.\n\nTwo: three!", in: source)
            expectEqual(written, source.replacingOccurrences(of: "three.", with: "three!"))
            expectEqual(FrontMatter(written)?.description, "One.\n\nTwo: three!")
            // What a block can't say is said in quotes.
            expectEqual(FrontMatter(FrontMatter.setting("description", to: " in", in: source))?.description, " in")
        }
    },
    test("a field is written alone: every other byte stays, line ends and unknown fields too, and what's written reads back") {
        let source = "---\r\nname: a\r\nlicense:   MIT\r\n---\r\n\r\nBody\r\n"
        expectEqual(FrontMatter.setting("name", to: "b", in: source), source.replacingOccurrences(of: "name: a", with: "name: b"))
        expectEqual(FrontMatter.setting("license", to: "MIT", in: source), source, "the same value changes nothing")
        expectEqual(FrontMatter.setting("name", to: nil, in: source), source.replacingOccurrences(of: "name: a\r\n", with: ""))
        expectEqual(FrontMatter.setting("description", to: "Hi", in: source), source.replacingOccurrences(of: "MIT\r\n", with: "MIT\r\ndescription: Hi\r\n"))
        expectEqual(FrontMatter.setting("name", to: "a", in: ""), "---\nname: a\n---\n")
        expectEqual(FrontMatter.setting("name", to: "a", in: "Body"), "---\nname: a\n---\n\nBody")
        expectEqual(FrontMatter.setting("name", to: nil, in: "Body"), "Body")
        for value in ["Use when: asked", "\"quoted\"", "- item", "true", "12", "", " a ", "two\nlines", "it's # fine", "é/ñ", "#tag", "a:"] {
            let written = FrontMatter.setting("description", to: value, in: source), read = try require(FrontMatter(written))
            expectEqual(read.description, value)
            expectEqual(read.problem, nil)
        }
        let block = "---\ndescription: >\n  one\n  two\n\nname: a\n---\n"
        expectEqual(FrontMatter.setting("description", to: "x", in: block), "---\ndescription: x\n\nname: a\n---\n")
    },
])

@MainActor let pageEditsTests = Suite("A page's edits", [
    test("Return in a list starts the next item as this one is marked, a number counting on; on an empty one it ends the list") {
        expectEqual(PageEdits.newline(after: "- one", at: 5), PageEdits.Change(replacing: 5..<5, with: "\n- "))
        expectEqual(PageEdits.newline(after: "  * one two", at: 7), PageEdits.Change(replacing: 7..<7, with: "\n  * "))
        expectEqual(PageEdits.newline(after: "9) nine", at: 7), PageEdits.Change(replacing: 7..<7, with: "\n10) "))
        expectEqual(PageEdits.newline(after: "- [x] done", at: 10), PageEdits.Change(replacing: 10..<10, with: "\n- [ ] "))
        expectEqual(PageEdits.newline(after: "- ", at: 2), PageEdits.Change(replacing: 0..<2, with: ""))
        expectEqual(PageEdits.newline(after: "  - ", at: 4), PageEdits.Change(replacing: 0..<4, with: ""))
        expectEqual(PageEdits.newline(after: "- one", at: 0), PageEdits.Change(replacing: 0..<0, with: "\n"), "before the marker, a plain line")
        expectEqual(PageEdits.newline(after: "words", at: 5), PageEdits.Change(replacing: 5..<5, with: "\n"))
    },
    test("Return in code keeps the line's indent, and starts no list") {
        expectEqual(PageEdits.newline(after: "    - flag", at: 10, isCode: true), PageEdits.Change(replacing: 10..<10, with: "\n    "))
        expectEqual(PageEdits.newline(after: "\tx", at: 2, isCode: true), PageEdits.Change(replacing: 2..<2, with: "\n\t"))
    },
    test("a SKILL.md's body is what's under its front matter and the blank line after it, without the last line's end, and splicing it back keeps every byte") {
        for (source, body) in [("---\nname: a\n---\n\nBody\n", "Body"), ("---\nname: a\n---\nBody", "Body"), ("---\nname: a\n---\n", ""), ("---\nname: a\n---", ""),
                               ("---\nname: a\n---\n\n", ""), ("# T\r\n\r\nx\r\n", "# T\r\n\r\nx"), ("", ""), ("---\nnonsense\n---\nb", "---\nnonsense\n---\nb")] {
            let chunk = PageEdits.chunk(.whole, of: source, isMain: true)
            expectEqual(chunk.text, body, source)
            expectEqual(chunk.spliced(chunk.text), source, source)
        }
        expectEqual(PageEdits.chunk(.whole, of: "---\nname: a\n---", isMain: true).spliced("x"), "---\nname: a\n---\nx")
        expectEqual(PageEdits.chunk(.whole, of: "---\nname: a\n---\nx", isMain: false).text, "---\nname: a\n---\nx", "only SKILL.md has fields above its page")
    },
    test("a section is its lines under its heading, less the blank ones before the next; before the first heading is the preamble") {
        let source = "intro\n\n# A\none\n\n## B\n\ntwo\n\n# C"
        expectEqual(PageEdits.chunk(.preamble, of: source, isMain: false).text, "intro")
        expectEqual(PageEdits.chunk(.section(0), of: source, isMain: false).text, "one")
        expectEqual(PageEdits.chunk(.section(1), of: source, isMain: false).text, "two", "nor the blank one it starts with: that's the room under its heading")
        let last = PageEdits.chunk(.section(2), of: source, isMain: false)
        expectEqual(last.text, "")
        expectEqual(last.spliced(""), source)
        expectEqual(last.spliced("three"), source + "\nthree")
        let one = PageEdits.chunk(.section(0), of: source, isMain: false)
        expectEqual(one.spliced("one\nmore"), source.replacingOccurrences(of: "one", with: "one\nmore"))
        expectEqual(PageEdits.chunk(.section(0), of: "# A\n\n# B", isMain: false).spliced("x"), "# A\nx\n\n# B")
        expectEqual(PageEdits.chunk(.section(0), of: "# A\n# B", isMain: false).spliced("x"), "# A\nx\n# B")
    },
    test("what's typed in a page is what's cut from it again, the empty lines it ends in too") {
        for source in ["", "one", "one\n", "one\r\ntwo", "# A\n\none"] {
            for typed in ["two\n", "two\n\n", "two\nthree"] {
                let written = PageEdits.chunk(.whole, of: source, isMain: false).spliced(typed)
                expectEqual(PageEdits.chunk(.whole, of: written, isMain: false).text, typed, "\(typed.debugDescription) in \(source.debugDescription): \(written.debugDescription)")
            }
        }
    },
    test("every part of a page cut out and put back is the page, whatever it holds, and a field written leaves the rest") {
        let pieces = ["a", "\n", "\r\n", "\n\n", "## H\n", "# T", "```\n", "- x\n", "---\n", "name: b\n", "description: |\n  one\n  two\n", "tools:\n  - a\n", "é🎉", " "]
        var state: UInt64 = 88_172_645_463_325_252
        func next(_ count: Int) -> Int {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Int(state % UInt64(count))
        }
        for _ in 0..<3_000 {
            let source = (next(2) == 0 ? "---\nname: a\n" : "") + (0..<next(12)).map { _ in pieces[next(pieces.count)] }.joined(), page = PageText(source)
            for isMain in [true, false] {
                for chunk in [PageChunk.whole, .preamble] + page.headings.indices.map({ .section($0) }) {
                    let cut = PageEdits.chunk(chunk, of: source, isMain: isMain)
                    expect(cut.spliced(cut.text).utf8.elementsEqual(source.utf8), "\(chunk) of \(source.debugDescription)")
                }
            }
            expectEqual(page.paragraphs.map { page[$0.range] }, page.lines)
            guard let matter = FrontMatter(source), matter.problem == nil else { continue }
            let written = FrontMatter.setting("description", to: "it: \"does\" #1", in: source), now = FrontMatter(written)
            expect(now?.problem == nil && now?.description == "it: \"does\" #1", "written \(written.debugDescription)")
            expectEqual(now?.fields.filter { $0.key != "description" }.map(\.value), matter.fields.filter { $0.key != "description" }.map(\.value))
            expect(written.hasSuffix((source as NSString).substring(from: matter.range.upperBound)), "the page under it")
        }
    },
])
