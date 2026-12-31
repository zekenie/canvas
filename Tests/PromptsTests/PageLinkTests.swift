@_spi(Host) import Canvas
import AppKit
import CoreGraphics
import Foundation
import Selection
import CanvasTesting
import Prompts
import TestKit
import Titles

extension EditorHarness {
    func text(_ page: ShapeID) -> String { self.page(page)?.props.text ?? "" }
    func links(_ page: ShapeID) -> [PageLink] { self.page(page)?.props.links ?? [] }
    /// The file renamed, as its pill's field does it.
    func rename(_ file: ShapeID, _ path: String) {
        editor.transact("Rename") { _ = $0.renameFile(file, to: FilePath(path)!) }
    }
    func write(_ page: ShapeID, _ text: String) {
        editor.transact("Typing") { $0.update(page, as: SkillFile.self) { $0.props.text = text } }
    }
}

@MainActor let pageLinkTests = Suite("Page links", [
    test("A page says what its links go to, in the step that changed them") {
        let h = try promptHarness()
        let (skill, main) = h.skill(saying: "Read [examples.md](examples.md) first.\n")
        expectEqual(h.links(main), [PageLink(path: "examples.md", anchor: nil, target: nil)])
        let file = h.file("examples.md", "# Examples\n", in: skill, at: CGPoint(x: 500, y: 40))
        expectEqual(h.links(main), [PageLink(path: "examples.md", anchor: nil, target: file)])
        h.editor.transact("Delete") { _ = $0.removeFile(file) }
        expectEqual(h.links(main), [PageLink(path: "examples.md", anchor: nil, target: nil)])
        h.editor.undo()
        expectEqual(h.links(main), [PageLink(path: "examples.md", anchor: nil, target: file)])
    },
    test("A rename rewrites every link to the file in the same step, and keeps a label typed otherwise") {
        let h = try promptHarness()
        let (skill, main) = h.skill()
        let file = h.file("examples.md", "# Examples\n", in: skill, at: CGPoint(x: 500, y: 40))
        let said = "[examples.md](examples.md), [the good ones](examples.md), `examples.md` and examples.md by hand.\n"
        h.write(main, said)
        h.editor.undoHistory.seal()
        h.rename(file, "samples.md")
        expectEqual(h.text(main), "[samples.md](samples.md), [the good ones](samples.md), `samples.md` and samples.md by hand.\n")
        expectEqual(h.links(main), [PageLink(path: "samples.md", anchor: nil, target: file)])
        h.editor.undo()
        expectEqual(h.text(main), said)
        expectEqual(h.page(file)?.path?.text, "examples.md")
        expectEqual(h.links(main), [PageLink(path: "examples.md", anchor: nil, target: file)])
    },
    test("A file moved to a subfolder rewrites the links to it and its own") {
        let h = try promptHarness()
        let (skill, main) = h.skill(saying: "See [examples.md](examples.md).\n")
        let file = h.file("examples.md", "Back to [SKILL.md](SKILL.md).\n", in: skill, at: CGPoint(x: 500, y: 40))
        h.editor.undoHistory.seal()
        h.rename(file, "reference/examples.md")
        expectEqual(h.text(main), "See [reference/examples.md](reference/examples.md).\n")
        expectEqual(h.text(file), "Back to [../SKILL.md](../SKILL.md).\n")
        expectEqual(h.links(file), [PageLink(path: "../SKILL.md", anchor: nil, target: main)])
    },
    test("A link to a heading follows the heading, and its label if it says it") {
        let h = try promptHarness()
        let (skill, main) = h.skill(saying: "[trailers.md › On main](trailers.md#on-main), [here](trailers.md#on-main)\n")
        let file = h.file("trailers.md", "# Trailers\n\n## On main\n\nOne.\n", in: skill, at: CGPoint(x: 500, y: 40))
        h.editor.undoHistory.seal()
        h.write(file, "# Trailers\n\n## On the main branch\n\nOne.\n")
        expectEqual(h.text(main), "[trailers.md › On the main branch](trailers.md#on-the-main-branch), [here](trailers.md#on-the-main-branch)\n")
        h.editor.undo()
        expectEqual(h.text(main), "[trailers.md › On main](trailers.md#on-main), [here](trailers.md#on-main)\n")
    },
    test("Headings put in another order leave their links as they were") {
        let h = try promptHarness()
        let (skill, main) = h.skill(saying: "[one](notes.md#one)\n")
        let file = h.file("notes.md", "## One\n\n## Two\n", in: skill, at: CGPoint(x: 500, y: 40))
        h.editor.undoHistory.seal()
        h.write(file, "## Two\n\n## One\n")
        expectEqual(h.text(main), "[one](notes.md#one)\n")
    },
    test("A link to another skill's file goes to nothing and isn't said to be missing") {
        let h = try promptHarness()
        let (_, main) = h.skill(saying: "Read [query](../canvas/query.md) and ../canvas/draw.md.\n")
        expectEqual(h.links(main), [])
    },
    test("Links are kept with the kit off") {
        let h = try promptHarness(on: false)
        let (skill, main) = h.skill(saying: "[a](a.md)\n")
        let file = h.file("a.md", "", in: skill, at: CGPoint(x: 500, y: 40))
        h.rename(file, "b.md")
        expectEqual(h.text(main), "[a](b.md)\n")
        expectEqual(h.links(main), [PageLink(path: "b.md", anchor: nil, target: file)])
    },
])

/// A skill whose `SKILL.md` names `examples.md` beside it.
@MainActor private func linked(_ said: String = "# Hi\n\nRead [examples.md](examples.md) first.\n") throws -> (h: EditorHarness, main: ShapeID, file: ShapeID) {
    let h = try promptHarness()
    let (skill, main) = h.skill(saying: said)
    let file = h.file("examples.md", "# Good ones\n\nMatch how these sound.\n", in: skill, at: CGPoint(x: 520, y: 40))
    h.editor.undoHistory.seal()
    return (h, main, file)
}

@MainActor let pageArrowTests = Suite("Page arrows", [
    test("An arrow goes from the line that names a file to the file, pressed and then deleted by key") {
        let (h, main, file) = try linked()
        h.editor.selectedShapeIDs = [main]
        let arrow = try require(h.editor.shapeParts(of: main).first { $0.role == .connection })
        expectEqual(arrow.title, "Arrow to examples.md")
        expectEqual(arrow.lights, [file])
        // Its head is short of the file's left edge, level with the letters of its first line, a heading.
        let frame = try require(h.editor.shapeContext.frame(of: file))
        expectEqual(arrow.rect.maxX, frame.minX - PageRoute.clear)
        expect(abs(arrow.rect.midY - frame.minY - 25) < 0.5, "\(arrow.rect) in \(frame)")
        expect(h.editor.focusPart(arrow.id, of: main))
        h.key(.delete)
        h.editor.undoHistory.seal()
        expectEqual(h.text(main), "# Hi\n\nRead first.\n")
        expectEqual(h.links(main), [])
        h.editor.undo()
        expectEqual(h.text(main), "# Hi\n\nRead [examples.md](examples.md) first.\n")
    },
    test("A file laid out again has its arrow at its first line where that is now") {
        let (h, main, file) = try linked()
        @MainActor func head() throws -> CGRect { try require(h.editor.shapeParts(of: main).first { $0.role == .connection }?.rect) }
        h.editor.selectedShapeIDs = [main]
        let before = try head()
        h.write(file, "Match how these sound.\n")
        let words = try head()
        expect(words.midY < before.midY - 1, "a line of words is higher than a heading: \(words), \(before)")
        h.editor.transact { $0.update(file, as: SkillFile.self) { $0.props.fold = .line; $0.props.frame.size = SkillSpace.line } }
        let folded = try require(h.editor.shapeContext.frame(of: file)), line = try head()
        expect(abs(line.midY - folded.midY) < 2, "\(line) at \(folded)")
    },
    test("A link with words of its own leaves them") {
        let (h, main, _) = try linked("See [the good ones](examples.md).\n")
        h.editor.selectedShapeIDs = [main]
        let arrow = try require(h.editor.shapeParts(of: main).first { $0.role == .connection })
        expect(h.editor.focusPart(arrow.id, of: main))
        h.key(.delete)
        expectEqual(h.text(main), "See the good ones.\n")
    },
    test("A press on an arrow selects the link") {
        let (h, main, _) = try linked()
        h.editor.selectedShapeIDs = [main]
        let arrow = try require(h.editor.shapeParts(of: main).first { $0.role == .connection })
        h.editor.selectedShapeIDs = []
        let point = CGPoint(x: arrow.rect.midX - 6, y: arrow.rect.midY)
        expect(h.editor.button(atViewPoint: point) != nil, "there's a button at \(point)")
        h.click(at: point)
        expectEqual(h.editor.selectedShapeIDs, [main])
        expectEqual(h.editor.focusedPart?.title, "Arrow to examples.md")
    },
    test("No arrow to a file that isn't there, to itself, or out of the skill") {
        let (h, main, file) = try linked("[gone](gone.md) [me](SKILL.md) [out](../x/SKILL.md) and `examples.md`\n")
        h.editor.selectedShapeIDs = [main]
        expectEqual(h.editor.shapeParts(of: main).filter { $0.role == .connection }.map(\.lights), [[file]])
    },
])

/// The card's pill for a link that's missing, pressed, and the menu it pops.
@MainActor private func offered(_ said: String = "Read [gone.md](gone.md) first.\n") throws -> (h: EditorHarness, main: ShapeID, file: ShapeID, menu: NSMenu) {
    let (h, main, file) = try linked(said)
    let pill = try require(h.editor.shapeParts(of: main).first { $0.title.hasSuffix("missing") })
    pill.press(h.editor)
    return (h, main, file, try require(h.editor.menuToPopUp?.menu))
}

@MainActor let pageChoiceTests = Suite("A missing link", [
    test("A missing link's pill offers to make its file, name another, or take the link out") {
        let (h, main, _, menu) = try offered()
        expectEqual(menu.items.map(\.title), ["Make This File", "Pick Another…", "Remove Link"])
        try menu.choose("Make This File")
        let made = try require(h.links(main).first?.target)
        expectEqual(h.page(made)?.path?.text, "gone.md")
        h.editor.undo()
        expectEqual(h.links(main), [PageLink(path: "gone.md", anchor: nil, target: nil)])
    },
    test("Remove Link leaves the sentence") {
        let (h, main, _, menu) = try offered("See [the old ones](gone.md).\n")
        try menu.choose("Remove Link")
        expectEqual(h.text(main), "See the old ones.\n")
    },
    test("Pick Another lists the skill's files and names the one picked") {
        let (h, main, file, menu) = try offered()
        h.editor.menuDidPopUp()
        try menu.choose("Pick Another…")
        let files = try require(h.editor.menuToPopUp?.menu)
        expectEqual(files.items.map(\.title), ["examples.md"])
        try files.choose("examples.md")
        expectEqual(h.text(main), "Read [examples.md](examples.md) first.\n")
        expectEqual(h.links(main).map(\.target), [file])
    },
])

@MainActor let pageNameTests = Suite("Two files of one name", [
    test("A file renamed to another's name takes the next number in the same step, and its links follow it there") {
        let (h, main, file) = try linked("Read [examples.md](examples.md).\n")
        let skill = try require(h.editor.document[file]?.container)
        let other = h.file("tones.md", "Tones.", in: skill, at: CGPoint(x: 40, y: 600))
        h.editor.undoHistory.seal()
        h.editor.transact("Rename") { $0.update(file) { $0[TitleProperty.self] = "Tones.md" } }
        h.editor.undoHistory.seal()
        expectEqual(h.page(file)?.path?.text, "Tones-2.md")
        expectEqual(h.page(other)?.path?.text, "tones.md")
        expectEqual(h.text(main), "Read [Tones-2.md](Tones-2.md).\n")
        h.editor.undo()
        expectEqual(h.page(file)?.path?.text, "examples.md")
        expectEqual(h.text(main), "Read [examples.md](examples.md).\n")
    },
    test("A new file named with no ending is a page, and one named with another ending is left so") {
        let h = try promptHarness()
        let skill = h.skill().skill
        let first = h.file(nil, "", in: skill, at: CGPoint(x: 40, y: 600)), second = h.file(nil, "", in: skill, at: CGPoint(x: 40, y: 800))
        for (file, typed) in [(first, "examples"), (second, "run.sh")] { h.editor.transact("Rename") { $0.update(file) { $0[TitleProperty.self] = typed } } }
        expectEqual(h.page(first)?.path?.text, "examples.md")
        expectEqual(h.page(second)?.path?.text, "run.sh")
    },
])

@MainActor let pageKeyTests = Suite("A file's parts by keys", [
    test("⌥Tab reaches a pill, a link's arrow and the folder's question; Return goes to a pill's file, and Back comes back") {
        let (h, main, file) = try linked("Read [examples.md](examples.md) and [gone.md](gone.md).\n")
        var chosen: [String] = []
        h.editor.promptBoard?.say(CardNotice("Also changed in the folder", choices: [.init("mine", "Keep Mine"), .init("theirs", "Keep Theirs")]), of: main) { chosen.append($0) }
        h.editor.selectedShapeIDs = [main]
        /// ⌥Tab round the parts until the one titled so has the keys, then Return.
        @MainActor func press(_ title: String) {
            for _ in 0..<h.editor.shapeParts(of: main).count {
                h.key(Chord(Key.tab, .option))
                if h.editor.focusedPart?.title == title { break }
            }
            expectEqual(h.editor.focusedPart?.title, title)
            h.key(Chord(Key.return))
        }
        expect(h.editor.shapeParts(of: main).contains { $0.title == "Arrow to examples.md" }, "\(h.editor.shapeParts(of: main).map(\.title))")
        press("Keep Theirs")
        expectEqual(chosen, ["theirs"])
        press("gone.md, missing")
        expectEqual(h.editor.menuToPopUp?.menu.items.map(\.title), ["Make This File", "Pick Another…", "Remove Link"])
        h.editor.menuDidPopUp()
        press("examples.md")
        expectEqual(h.editor.selectedShapeIDs, [file])
        h.editor.perform(.goBack)
        expectEqual(h.editor.selectedShapeIDs, [main])
    },
])
