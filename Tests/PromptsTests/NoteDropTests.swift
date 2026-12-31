import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Formulas
import Mentions
import Prompts
import Selection
import TestKit
import Titles
import Topology

// A note dragged over a page's words, and what a note says of the pages that take them.

extension NoteBoard {
    /// Where a point of a page is in the view, `x` from its card's left and `y` from its top.
    func over(_ x: CGFloat, _ y: CGFloat, of page: ShapeID? = nil) throws -> CGPoint {
        let frame = try require(h.editor.shapeContext.frame(of: page ?? self.page))
        return h.editor.camera.toView(CGPoint(x: frame.minX + x, y: frame.minY + y))
    }

    /// Takes hold of a note and brings it to a point, not yet let go.
    func carry(_ note: ShapeID, to point: CGPoint) throws {
        let frame = try require(h.editor.shapeContext.frame(of: note))
        h.editor.selectedShapeIDs = []
        h.press(at: h.editor.camera.toView(CGPoint(x: frame.midX, y: frame.midY)))
        h.drag(to: h.editor.camera.toView(CGPoint(x: frame.midX - 20, y: frame.midY + 20)))
        h.drag(to: point)
    }

    /// A page of the skill with no fields over its words, under `SKILL.md`: its first line is at 20 from its top.
    func plain(_ text: String, _ path: String = "notes.md", y: CGFloat = 500) -> ShapeID {
        let id = h.file(path, text, in: skill, at: CGPoint(x: 24, y: y))
        h.editor.undoHistory.seal()
        return id
    }
    func text(of page: ShapeID) -> String { h.page(page)?.props.text ?? "" }
    func names(of page: ShapeID) -> [ShapeID] {
        PullMarker.all(in: text(of: page)).indices.compactMap { formula($0, of: page)?.formula?.names.values.first }
    }
    func said(of page: ShapeID) -> [String] {
        PullMarker.all(in: text(of: page)).flatMap { h.editor.promptBoard?.answer(to: $0.id, on: page)?.lines.map(\.text) ?? [] }
    }
    func written(_ text: String, on page: ShapeID) {
        h.editor.transact("Draw") { tx in
            tx.byAgent = true
            tx.update(page, as: SkillFile.self) { $0.props.text = text }
        }
    }

    func drop(_ note: ShapeID, at point: CGPoint) throws {
        try carry(note, to: point)
        h.release()
        h.wait(1)
    }

    func chips(_ id: ShapeID) -> [String] { h.editor.adornmentFrames(of: id).compactMap { $0.label.text } }
    var undoNames: [String] { [h.editor.undoHistory.undoName].compactMap { $0 } }
    func frame(_ id: ShapeID) -> CGRect? { h.editor.shapeContext.frame(of: id) }
}

/// A note that's red all over, and as tall as it is wide.
private struct Slab: BoxShapeProps {
    static let kind: ShapeKind = "slab"
    static let properties = Properties<Slab>(title: "Slab") {
        Property("frame", \.frame).required()
        Property("text", \.text)
    }
    var frame = CGRect.zero
    var text: MentionText = "plainly"
}

private struct SlabDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Slab>, in context: RenderContext) {
        NSColor.red.setFill()
        shape.frame.fill()
    }
}

private let slabs = Contributor(id: "slabs") { registrar in
    registrar.shape(SlabDefinition()) { slab in
        slab.title()
        slab.mentionable()
        slab.textCard(words: { $0.props.text }, make: { Slab(frame: $0, text: $1) }, write: { $0.props.text = $1 })
    }
}

@MainActor let noteDropTests = Suite("A note dragged onto a page", [
    test("let go under the last line it's used on a line of its own, and goes back: one step") {
        let board = try NoteBoard("End every message with:")
        let note = board.note("Session: and its folder.\nThen Co-Authored-By.", "trailers")
        let was = board.frame(note), before = board.h.editor.document
        try board.drop(note, at: board.over(100, try require(board.frame(board.page)).height - 4))
        expectEqual(board.text.hasPrefix("End every message with:\n<!--"), true, board.text.debugDescription)
        expectEqual(board.named, [[note]])
        expectEqual(board.frame(note), was, "the note went back")
        expectEqual(board.undoNames, ["Use Note"])
        board.wait("its lines kept") { board.said() == ["Session: and its folder.\nThen Co-Authored-By."] }
        board.h.editor.undo()
        expectEqual(board.text, "End every message with:")
        expectEqual(board.h.editor.document[note], before[note])
    },
    test("carried over a page or a prompt it's well smaller than that is, however far out, whichever way it's long, in one scale, and clear of the row it's aimed at") {
        let board = try NoteBoard("Say:", with: [slabs]), prompt = board.h.prompt("Keep it {{length}}", at: CGPoint(x: 0, y: 600))
        for size in [CGSize(width: 200, height: 200), CGSize(width: 120, height: 400), CGSize(width: 130, height: 80), CGSize(width: 420, height: 120)] {
            var slab = ShapeRecord(Slab(frame: CGRect(origin: CGPoint(x: 600, y: 0), size: size)))
            slab[TitleProperty.self] = "slab"
            board.h.editor.transact { $0.insert(slab) }
            for (target, zoom) in [(board.page, 0.5), (prompt, 0.5), (board.page, 1), (prompt, 1)] as [(ShapeID, CGFloat)] {
                board.h.editor.camera.setZoom(zoom, around: .zero)
                let card = board.h.editor.camera.toView(try require(board.frame(target))), at = try board.over(100, 20, of: target)
                try board.carry(slab.id, to: at)
                let rep = renderBitmap(board.h.editor, size: CGSize(width: 480, height: 1000), scale: 1)
                let red = (0..<480).flatMap { x in (0..<1000).filter { y in rep.colorAt(x: x, y: y).map { $0.redComponent > 0.9 && $0.greenComponent < 0.3 } == true }.map { CGPoint(x: x, y: $0) } }
                let width = (red.map(\.x).max() ?? 0) - (red.map(\.x).min() ?? 0), height = (red.map(\.y).max() ?? 0) - (red.map(\.y).min() ?? 0)
                expect(red.count > 100 && max(width, height) < card.width * 0.4, "\(width) by \(height) over \(card.width), at \(zoom)")
                expect(abs(width / size.width - height / size.height) < 0.03, "\(width) by \(height) of \(size)")
                expect((red.map(\.y).min() ?? 0) > at.y + 12, "under the row")
                board.h.editor.cancel()
            }
            board.h.editor.transact { $0.delete([slab.id]) }
        }
    },
    test("on a line it goes between the words, spaced as they are; a list's mark stays first") {
        let board = try NoteBoard("Write it now\n- after")
        let note = board.note("plainly", "tone")
        let line = try require(board.frame(board.page))
        try board.carry(note, to: board.over(line.width - 20, 20))
        board.h.release()
        board.h.wait(1)
        expectEqual(board.text.hasPrefix("Write it now <!--"), true, board.text.debugDescription)
        expectEqual(board.text.hasSuffix("-->\n- after"), true, board.text.debugDescription)
        board.h.editor.undo()
        try board.drop(note, at: board.over(2, 20))
        expectEqual(board.text.hasPrefix("<!--"), true, board.text.debugDescription)
        expectEqual(board.text.contains("--> Write it now"), true, board.text.debugDescription)
    },
    test("the pointer says the same over a page's words and over a prompt's, marked the same, and they come out the same") {
        let board = try NoteBoard("Hi"), editor = board.h.editor
        let one = board.note("plainly", "tone"), two = board.note("in full", "length", y: 200), none = board.note("72", y: 400)
        // Before the first word, after the last, on a line with nothing, and on a blank.
        let cases: [(words: String, end: Bool, notes: [ShapeID])] = [("Write it. Now", false, [one]), ("Write it. Now", true, [one]), ("Write it", true, [one, two]), ("", false, [one]),
                                                                    ("", false, [one, two]), ("- after", false, [one]), ("{{limit}} at most", false, [none])]
        for (words, atEnd, notes) in cases {
            let page = board.plain(words), prompt = board.h.prompt(MentionText([.text(words)]), at: CGPoint(x: 0, y: 1200))
            var aims: [NoteAimInWords?] = [], came: [String] = []
            for target in [page, prompt] {
                let point = try board.over(atEnd ? require(board.frame(target)).width - 20 : 20, 20, of: target)
                let from = try require(board.frame(notes[0]))
                editor.selectedShapeIDs = notes
                board.h.press(at: board.h.view(CGPoint(x: from.midX, y: from.midY)))
                board.h.drag(to: board.h.view(CGPoint(x: from.midX + 20, y: from.midY + 20)))
                board.h.drag(to: point)
                aims.append(target == page ? NoteAimInWords(overPageIn: editor) : PromptInWords(prompt, in: editor)?.aim)
                board.h.release()
                var said = target == page ? board.text(of: page) : editor.document[prompt]?.typed(as: PromptCard.self)?.props.text.plainText() ?? ""
                if target == page {
                    let called = [one: "tone", two: "length", none: "limit"], names = board.names(of: page)
                    for (marker, note) in zip(PullMarker.all(in: said), names).reversed() {
                        said = (said as NSString).replacingCharacters(in: NSRange(marker.range), with: "{{\(called[note] ?? "")}}")
                    }
                }
                came.append(said)
                expectEqual(editor.document[none]?[TitleProperty.self], notes == [none] ? "limit" : nil)
                editor.undo()
            }
            expect(aims[0]?.said != nil && aims[0] == aims[1], "\(words): \(aims)")
            expectEqual(came[0], came[1])
            editor.transact { $0.delete([page, prompt]) }
        }
    },
    test("in a blank it fills every one of the name, and a note with no name takes it") {
        let board = try NoteBoard("Hi")
        let page = board.plain("{{limit}} characters, {{Limit}} at most")
        let note = board.note("72")
        try board.drop(note, at: board.over(40, 20, of: page))
        expectEqual(board.h.editor.document[note]?[TitleProperty.self], "limit")
        expectEqual(board.names(of: page), [note, note])
        expectEqual(board.undoNames, ["Fill limit"])
        board.h.editor.undo()
        expectEqual(board.text(of: page), "{{limit}} characters, {{Limit}} at most")
        expectEqual(board.h.editor.document[note]?[TitleProperty.self], nil)
    },
    test("on another note's words it takes their place in every use in the skill: one step") {
        let board = try NoteBoard("Hi")
        let old = board.note("plainly, as you'd tell a teammate", "tone"), new = board.note("warmly, with one small joke", "warmer", y: 200)
        let page = board.plain(""), other = board.plain("", "examples.md", y: 700)
        board.written("{{tone}}", on: page)
        board.written("They read {{tone}}.", on: other)
        board.wait("both used") { board.said(of: page) == ["plainly, as you'd tell a teammate"] && board.names(of: other) == [old] }
        expectEqual(board.chips(old), ["tone", "notes.md", "+1"])
        try board.drop(new, at: board.over(40, 20, of: page))
        expectEqual(board.names(of: page), [new])
        expectEqual(board.names(of: other), [new])
        expectEqual(board.undoNames, ["Swap Note"])
        board.wait("the other's words") { board.said(of: page) == ["warmly, with one small joke"] }
        expectEqual(board.chips(new), ["warmer", "notes.md", "+1"])
        expectEqual(board.chips(old), ["tone"])
        board.h.editor.undo()
        expectEqual(board.names(of: page), [old])
        expectEqual(board.names(of: other), [old])
    },
    test("on its own words nothing happens, and what isn't a note isn't taken") {
        let board = try NoteBoard("Hi")
        let note = board.note("plainly", "tone")
        let page = board.plain("")
        board.written("{{tone}}", on: page)
        board.wait("used") { board.said(of: page) == ["plainly"] }
        let was = board.frame(note), text = board.text(of: page), step = board.undoNames
        try board.drop(note, at: board.over(30, 20, of: page))
        expectEqual(board.text(of: page), text)
        expectEqual(board.frame(note), was)
        expectEqual(board.undoNames, step, "no step")
        let pointer = board.h.add(Pocket(CGRect(x: 640, y: 300, width: 100, height: 60)))
        try board.drop(pointer, at: board.over(100, 20, of: page))
        expectEqual(board.text(of: page), text)
    },
    test("in code nothing goes: it's put after the block") {
        let board = try NoteBoard("Hi")
        let note = board.note("plainly", "tone")
        let page = board.plain("```\nrun this\n```\nafter")
        try board.drop(note, at: board.over(60, 40, of: page))
        expectEqual(board.text(of: page).hasPrefix("```\nrun this\n```\n<!--"), true, board.text(of: page).debugDescription)
        expectEqual(board.text(of: page).hasSuffix("-->\nafter"), true, board.text(of: page).debugDescription)
    },
    test("several at once are a list on a line and commas in a sentence") {
        let board = try NoteBoard("Say:")
        let one = board.note("one", "first"), two = board.note("two", "second", y: 200)
        board.h.editor.selectedShapeIDs = [one, two]
        let height = try require(board.frame(board.page)).height
        board.h.press(at: CGPoint(x: 700, y: 60))
        board.h.drag(to: CGPoint(x: 680, y: 80))
        board.h.drag(to: try board.over(100, height - 4))
        board.h.release()
        board.h.wait(1)
        let lines = board.text.components(separatedBy: "\n")
        expectEqual(lines.count, 3, board.text.debugDescription)
        expectEqual(lines.dropFirst().allSatisfy { $0.hasPrefix("- <!--") }, true, board.text.debugDescription)
        expectEqual(board.named.flatMap { $0 }, [one, two])
    },
    test("a locked page takes nothing, and with the kit off a note only moves") {
        let board = try NoteBoard("Say:")
        let note = board.note("one", "first")
        board.h.editor.transact { $0.update(board.page) { $0[Frozen.self] = true } }
        let was = board.frame(note)
        try board.drop(note, at: board.over(100, 20))
        expectEqual(board.text, "Say:")
        expectEqual(board.frame(note), was)
        board.h.editor.transact { $0.update(board.page) { $0[Frozen.self] = false } }
        board.h.editor.turn(PromptKit.self, on: false)
        try board.drop(note, at: board.over(100, 20))
        expectEqual(board.text, "Say:")
        expectEqual(board.frame(note) == was, false)
    },
])

@MainActor let noteSettleTests = Suite("A note or a page put down in a skill", [
    test("under a page's foot, its name's pill clear of it, it stays where it was let go and the skill grows to it: one step; nearer, it goes as far down as any card") {
        let board = try NoteBoard("Say:"), page = try require(board.frame(board.page))
        board.h.editor.transact { $0.update(board.skill, as: Skill.self) { $0.props.frame.size.height = page.maxY + 110 - $0.props.frame.minY } }
        board.h.editor.undoHistory.seal()
        let note = board.note("plainly", "tone"), size = try require(board.frame(note)).size, was = try require(board.frame(board.skill))
        @MainActor func drop(_ under: CGFloat) throws {
            try board.drop(note, at: board.h.editor.camera.toView(CGPoint(x: page.minX + 100, y: page.maxY + under + size.height / 2)))
        }
        try drop(40)
        let put = try require(board.frame(note)), skill = try require(board.frame(board.skill))
        expectEqual(board.h.editor.document[note]?.container, board.skill)
        expectEqual(put.minY, page.maxY + 40, "where it was let go")
        expect(skill.maxY >= put.maxY + SkillSpace.inset && skill.maxY > was.maxY, "\(skill) round \(put)")
        board.h.editor.undo()
        expectEqual(board.frame(board.skill), was)
        expect(board.h.editor.document[note]?.container == nil)
        try drop(4)
        expectEqual(board.frame(note)?.minY, page.maxY + SkillSpace.gap)
    },
    test("a note let go in a short skill whose page asks about its folder grows the skill, and the question stays over it, to be answered") {
        let board = try NoteBoard("Say:"), page = try require(board.frame(board.page))
        board.h.editor.transact { $0.update(board.skill, as: Skill.self) { $0.props.frame.size.height = page.maxY + 110 - $0.props.frame.minY } }
        var chosen: [String] = []
        board.h.editor.promptBoard?.say(CardNotice("Changed in the folder", choices: [.init("note", "Keep Note"), .init("text", "Keep Text")]),
                                        of: board.page) { chosen.append($0) }
        @MainActor func choices() -> [CGRect] { board.h.editor.shapeParts(of: board.page).filter { $0.title.hasPrefix("Keep") }.map(\.rect) }
        let was = try require(board.frame(board.skill)), asked = choices()
        expectEqual(asked.count, 2)
        // The colors along the top and the foot of each choice.
        @MainActor func drawn() -> [NSColor?] {
            let picture = renderBitmap(board.h.editor, size: CGSize(width: 1000, height: 800), scale: 2)
            return choices().flatMap { rect in
                [rect.minY + 1, rect.maxY - 2].flatMap { y in
                    stride(from: rect.minX + 6, to: rect.maxX - 6, by: 3).map { x in
                        let at = board.h.editor.camera.toView(CGPoint(x: x, y: y))
                        return picture.colorAt(x: Int(at.x * 2), y: Int(at.y * 2))
                    }
                }
            }
        }
        let alone = drawn()
        for under in [4, 40] as [CGFloat] {
            board.h.editor.undoHistory.seal()
            let note = board.note("plainly", "tone \(Int(under))"), size = try require(board.frame(note)).size
            try board.drop(note, at: board.h.editor.camera.toView(CGPoint(x: page.minX + 100, y: page.maxY + under + size.height / 2)))
            board.h.wait(1000)
            expectEqual(board.h.editor.document[note]?.container, board.skill)
            expect(try require(board.frame(board.skill)).maxY > was.maxY, "the skill grew")
            expectEqual(drawn(), alone, "nothing over the choices, let go \(under) under the page")
            chosen = []
            for rect in choices() {
                // Answering takes the question down, so it's asked again for the next.
                board.h.click(at: board.h.editor.camera.toView(CGPoint(x: rect.midX, y: rect.midY)))
            }
            expectEqual(chosen, ["note", "text"], "let go \(under) under the page")
            board.h.editor.undo()
        }
    },
    test("a note a growing skill pushes down keeps its name's pill clear of the skill's border") {
        let board = try NoteBoard("Say:"), page = try require(board.frame(board.page))
        board.h.editor.transact { $0.update(board.skill, as: Skill.self) { $0.props.frame.size.height = page.maxY + 110 - $0.props.frame.minY } }
        let skill = try require(board.frame(board.skill))
        let below = board.note("plainly", "tone", x: skill.minX, y: skill.maxY + 10), note = board.note("warmly", "warmer", x: 1300)
        let size = try require(board.frame(note)).size
        try board.drop(note, at: board.h.editor.camera.toView(CGPoint(x: page.minX + 100, y: page.maxY + 40 + size.height / 2)))
        let now = try require(board.frame(board.skill))
        expect(now.maxY > skill.maxY)
        expectEqual(board.frame(below)?.minY, now.maxY + SkillSpace.gap)
    },
    test("just under a page's foot, with a clear place beside the page inside the skill, it still goes the short way down and the skill grows") {
        let board = try NoteBoard("Say:"), page = try require(board.frame(board.page))
        board.h.editor.transact { $0.update(board.skill, as: Skill.self) { $0.props.frame.size = CGSize(width: 1100, height: page.maxY + 110 - $0.props.frame.minY) } }
        board.h.editor.undoHistory.seal()
        let note = board.note("plainly", "tone", x: 1300), size = try require(board.frame(note)).size, was = try require(board.frame(board.skill))
        for under in [4, 20, 30] as [CGFloat] {
            try board.drop(note, at: board.h.editor.camera.toView(CGPoint(x: page.minX + 100 + size.width / 2, y: page.maxY + under + size.height / 2)))
            expectEqual(board.frame(note)?.origin, CGPoint(x: page.minX + 100, y: page.maxY + SkillSpace.gap), "let go \(under) under")
            expect((board.frame(board.skill)?.maxY ?? 0) > was.maxY, "the skill grows")
            board.h.editor.undo()
        }
    },
    test("let go over a note, a file's card or a page's edge it goes to the nearest clear place, and so does a page") {
        let board = try NoteBoard("Say:"), page = try require(board.frame(board.page))
        board.h.editor.transact { $0.update(board.skill, as: Skill.self) { $0.props.frame.size = CGSize(width: 1100, height: 700) } }
        let held = board.note("in full", "length", x: page.minX, y: page.maxY + 80), file = board.h.file("b.md", "more\n", in: board.skill, at: CGPoint(x: 560, y: page.minY))
        board.h.editor.put([held], in: board.skill)
        board.h.editor.undoHistory.seal()
        let others = [board.page, held, file]
        for (index, over) in [held, file, board.page].enumerated() {
            let isFile = index == 0, put = isFile ? board.h.file("c.md", "last\n", in: board.skill, at: CGPoint(x: 700, y: 500)) : board.note("warmly", "warmer", x: 1300)
            let on = try require(board.frame(over)), size = try require(board.frame(put)).size
            // Its far corner over them, its middle clear of their words.
            let at = CGPoint(x: on.maxX - 20, y: on.maxY - 10)
            _ = board.h.editor.transact("Move") { transaction in
                transaction.moveBox(put, to: at)
                return transaction.settle([put])
            }
            let now = try require(board.frame(put))
            expectEqual(board.h.editor.document[put]?.container, board.skill)
            for other in others where other != put { expect(!now.intersects(try require(board.frame(other))), "\(now) over \(String(describing: board.frame(other)))") }
            expect(hypot(now.minX - at.x, now.minY - at.y) < size.height + SkillSpace.gap * 2, "near: \(now) from \(at)")
            board.h.editor.transact { $0.delete([put]) }
        }
    },
])

@MainActor let noteMarkTests = Suite("What a note says of where it's used", [
    test("a note no page takes says nothing on the board, and `not used` in a skill, with a `Name` to give it") {
        let board = try NoteBoard("Hello")
        let outside = board.note("on the board", "tone"), held = board.note("the British way", nil, x: 40, y: 200)
        board.h.editor.put([held], in: board.skill)
        expectEqual(board.chips(outside), ["tone"])
        expectEqual(board.chips(held), ["Name", "not used"])
        board.rename(held, to: "spelling")
        expectEqual(board.chips(held), ["spelling", "not used"])
    },
    test("on a board with a skill or a prompt, a note with no name selected alone has the `Name`, and it's named there; on others none does") {
        let h = try promptHarness(), note = h.memo("plainly", at: CGPoint(x: 0, y: 0)), other = h.memo("in full", at: CGPoint(x: 300, y: 0))
        @MainActor func names() -> [String] { [note, other].flatMap { h.editor.adornmentFrames(of: $0).compactMap { $0.label.text } } }
        h.editor.selectedShapeIDs = [note]
        expectEqual(names(), [], "no skill and no prompt")
        let prompt = h.prompt("Say it", at: CGPoint(x: 0, y: 400))
        expectEqual(names(), ["Name"], "as one comes, with nothing else done")
        h.editor.selectedShapeIDs = [note, other]
        expectEqual(names(), [])
        h.editor.selectedShapeIDs = []
        expectEqual(names(), [])
        h.editor.selectedShapeIDs = [other]
        expectEqual(names(), ["Name"])
        h.editor.transact { $0.delete([prompt]) }
        expectEqual(names(), [], "and as the last goes")
        h.editor.undo()
        expectEqual(names(), ["Name"])
        let pill = try require(h.editor.titlePillRect(of: other)), point = h.editor.camera.toView(CGPoint(x: pill.midX, y: pill.midY))
        h.click(at: point)
        expectEqual(h.editor.selectedShapeIDs, [other])
        h.click(at: point, clickCount: 2)
        let field = try require((h.editor.card?.view as? TitleField)?.field, "its name, to type")
        field.insertText("length", replacementRange: NSRange(location: 0, length: field.string.utf16.count))
        h.editor.closeCard()
        expectEqual(h.editor.document[other]?[TitleProperty.self], "length")
        expectEqual(names(), ["length"])
    },
    test("a double-click on a held note's Name pill, or its name's, names it, and the skill's words stay as they were") {
        let board = try NoteBoard("Hello")
        let held = board.note("the British way", nil, x: 40, y: 200)
        board.h.editor.put([held], in: board.skill)
        for name in ["voice", "spelling"] {
            let pill = try require(board.h.editor.titlePillRect(of: held))
            let point = board.h.editor.camera.toView(CGPoint(x: pill.midX, y: pill.midY))
            board.h.click(at: point)
            board.h.click(at: point, clickCount: 2)
            let field = try require((board.h.editor.card?.view as? TitleField)?.field, "its name, to type")
            field.insertText(name, replacementRange: NSRange(location: 0, length: field.string.utf16.count))
            board.h.editor.closeCard()
            expectEqual(board.h.editor.document[held]?[TitleProperty.self], name)
            expectEqual(board.h.editor.editingShapeID, nil)
            board.h.wait(1000)
        }
        expectEqual(board.h.editor.document[held]?.typed(as: Memo.self)?.props.text, MentionText([.text("the British way")]))
        // And the skill's own name, on its tab, in its field.
        let tab = try require(board.h.editor.titlePillRect(of: board.skill))
        let at = board.h.editor.camera.toView(CGPoint(x: tab.midX, y: tab.midY))
        board.h.click(at: at)
        board.h.click(at: at, clickCount: 2)
        expectEqual(board.h.editor.editingShapeID, board.skill)
        expect(try require(board.h.editor.makeEditingView()).view is TitleField)
        board.h.editor.endEditing()
    },
    test("a used one says the page, then how many more; a press goes there") {
        let board = try NoteBoard("")
        let note = board.note("plainly", "tone", x: 2000, y: 2000)
        let page = board.plain("")
        board.written("{{tone}}", on: page)
        board.wait("used") { board.said(of: page) == ["plainly"] }
        expectEqual(board.chips(note), ["tone", "notes.md"])
        let chip = try require(board.h.editor.shapeParts(of: note).first { $0.title == "used in notes.md" })
        chip.press(board.h.editor)
        expectEqual(board.h.editor.selection, page)
        board.h.editor.transact { _ = $0.renameFile(page, to: FilePath("guide.md")!) }
        expectEqual(board.chips(note), ["tone", "guide.md"], "a rename is followed")
        board.agentWrites("{{tone}}")
        board.wait("in the main page too") { board.said() == ["plainly"] }
        expectEqual(board.chips(note), ["tone", "SKILL.md", "+1"], "SKILL.md first")
        board.h.editor.transact { $0.delete([page]) }
        expectEqual(board.chips(note), ["tone", "SKILL.md"])
        board.h.editor.undo()
        expectEqual(board.chips(note), ["tone", "SKILL.md", "+1"])
    },
    test("a pill that stands for a note says what the note does, and a frame of them what it does") {
        let board = try NoteBoard("")
        let note = board.note("plainly", "tone", x: 2000, y: 2000)
        var proxy = ShapeRecord(Proxy(frame: CGRect(x: 600, y: 300, width: 120, height: 40), target: note))
        proxy[TitleProperty.self] = nil
        board.h.editor.transact { $0.insert(proxy) }
        var shelf = ShapeRecord(Shelf(frame: CGRect(x: 600, y: 500, width: 300, height: 200)))
        shelf[TitleProperty.self] = "Never say"
        board.h.editor.transact { $0.insert(shelf) }
        board.agentWrites("{{tone}}\n{{Never say}}")
        board.wait("used") { board.said() == ["plainly"] && board.pulls.count == 2 }
        expectEqual(board.chips(proxy.id), ["SKILL.md"])
        expectEqual(board.chips(shelf.id), ["Never say", "SKILL.md"])
        // On the name's own line, after it.
        let drawn = board.h.editor.adornmentFrames(of: shelf.id).map(\.rect)
        let name = try require(drawn.first), used = try require(drawn.last)
        expectEqual(used.midY, name.midY)
        expect(used.minX >= name.maxX, "\(used) after \(name)")
    },
    test("a name too long for its tab is cut before what says it's used is pushed off the line") {
        let board = try NoteBoard("")
        var shelf = ShapeRecord(Shelf(frame: CGRect(x: 600, y: 500, width: 200, height: 160)))
        let name = "Never say any of these words in a message"
        shelf[TitleProperty.self] = name
        board.h.editor.transact { $0.insert(shelf) }
        board.agentWrites("{{\(name)}}")
        board.wait("used") { board.pulls.count == 1 && board.chips(shelf.id).count == 2 }
        let drawn = board.h.editor.adornmentFrames(of: shelf.id).map(\.rect)
        let tab = try require(drawn.first), used = try require(drawn.last)
        expectEqual(used.midY, tab.midY)
        expect(used.minX >= tab.maxX && used.maxX <= 800, "\(used) after \(tab), on the shelf")
    },
])

@MainActor let skillNotesTests = Suite("A skill's notes", [
    test("the panel lists those it holds and those its files take words from, another board's after its name") {
        let board = try NoteBoard("")
        let tone = board.note("plainly, as you'd\ntell a teammate", "tone"), held = board.note("72", "limit", x: 40, y: 200)
        board.h.editor.put([held], in: board.skill)
        var notes: [SkillNote] { board.h.editor.skillNotes(of: board.skill) }
        expectEqual(notes.map(\.name), ["limit"])
        board.agentWrites("{{tone}}")
        board.wait("used") { board.said() == ["plainly, as you'd\ntell a teammate"] }
        expectEqual(notes.map(\.name), ["limit", "tone"])
        expectEqual(notes.map(\.detail), ["72", "plainly, as you'd tell a teammate"])
        expectEqual(notes.map(\.id), [held, tone])
        expect(board.h.said(board.skill).contains("1 file, 1 note"), board.h.said(board.skill))
    },
])

@MainActor let noteFileTests = Suite("A note made a file", [
    test("a note a skill holds turns into a file, and the pages that said its words link to it: one step") {
        let board = try NoteBoard("")
        let note = board.note("Session: and its folder.", "trailers", x: 40, y: 200), outside = board.note("out", "other")
        board.h.editor.put([note], in: board.skill)
        board.agentWrites("End with:\n{{trailers}}")
        board.wait("used") { board.said() == ["Session: and its folder."] }
        board.h.editor.undoHistory.seal()
        let before = board.h.editor.document
        expect(!board.h.editor.canPerform(CanvasCommand("turn-note-into-file"), on: [outside]), "a note on the board is no skill's")
        expect(board.h.editor.canPerform(CanvasCommand("turn-note-into-file"), on: [note]))
        board.h.editor.perform(CanvasCommand("turn-note-into-file"), on: [note])
        expectEqual(board.h.page(note)?[TitleProperty.self], "trailers.md")
        expectEqual(board.h.page(note)?.props.text, "Session: and its folder.")
        expectEqual(board.text, "End with:\n[trailers.md](trailers.md)")
        expectEqual(board.formula()?.formula, nil)
        expectEqual(board.undoNames, ["Turn into File"])
        board.h.editor.undo()
        expectEqual(board.text.hasPrefix("End with:\n<!--"), true, board.text.debugDescription)
        expectEqual(board.formula()?.formula?.names.values.map { $0 }, [note])
        expectEqual(board.h.editor.document[note], before[note])
        // A file's own Turn into Note is the way back.
        board.h.editor.redo()
        board.h.editor.perform(CanvasCommand("turn-file-into-note"), on: [note])
        let back = try require(board.h.editor.selectedShapeIDs.first.flatMap { board.h.editor.document[$0] })
        expectEqual(back.kind, Memo.kind)
        expectEqual(back[TitleProperty.self], "trailers")
        expectEqual(board.h.editor.registry.words(of: back)?.plainText(), "Session: and its folder.")
    },
])

@MainActor let noteFileEdgeTests = Suite("A note made a file, where it can't be", [
    test("a name already a file's takes the next one, and a locked note stays a note") {
        let board = try NoteBoard("")
        _ = board.plain("x", "tone.md")
        let note = board.note("plainly", "tone", x: 40, y: 200)
        board.h.editor.put([note], in: board.skill)
        board.h.editor.transact { $0.update(note) { $0[Frozen.self] = true } }
        expect(!board.h.editor.canPerform(CanvasCommand("turn-note-into-file"), on: [note]))
        board.h.editor.transact { $0.update(note) { $0[Frozen.self] = false } }
        board.h.editor.perform(CanvasCommand("turn-note-into-file"), on: [note])
        expectEqual(board.h.page(note)?[TitleProperty.self], "tone-2.md")
    },
])

@MainActor let noteKeptTests = Suite("Notes of a skill, deleted, locked and with the kit off", [
    test("a note let go in a skill's empty room is the skill's and stays a note") {
        let board = try NoteBoard("")
        let note = board.note("the British way", "spelling")
        try board.drop(note, at: board.h.editor.camera.toView(CGPoint(x: 260, y: 300)))
        expectEqual(board.h.editor.document[note]?.container, board.skill)
        expectEqual(board.h.editor.document[note]?.kind, Memo.kind)
        expectEqual(board.chips(note), ["spelling", "not used"])
    },
    test("a reference let go there stays one, and dragged onto a page its note is used") {
        let board = try NoteBoard("")
        let note = board.note("plainly", "tone", x: 2000)
        let proxy = board.h.add(Proxy(frame: CGRect(x: 640, y: 300, width: 120, height: 40), target: note))
        let page = board.plain("Say:")
        try board.drop(proxy, at: board.over(2, board.h.editor.shapeContext.frame(of: page)!.height - 4, of: page))
        board.wait("used") { board.said(of: page) == ["plainly"] }
        expectEqual(board.names(of: page), [note])
        try board.drop(proxy, at: board.h.editor.camera.toView(CGPoint(x: 260, y: 300)))
        expectEqual(board.h.editor.document[proxy]?.container, board.skill)
        expectEqual(board.h.editor.document[proxy]?.kind, Proxy.kind)
    },
    test("deleting the skill takes its notes, and Undo brings all of it back") {
        let board = try NoteBoard("")
        let held = board.note("British", "spelling", x: 40, y: 200), outside = board.note("plainly", "tone", x: 2000)
        board.h.editor.put([held], in: board.skill)
        board.agentWrites("{{tone}} and {{spelling}}")
        board.wait("used") { board.said(of: board.page) == ["plainly", "British"] }
        board.h.editor.undoHistory.seal()
        board.h.editor.selectedShapeIDs = [board.skill]
        board.h.editor.perform(.delete)
        expect(board.h.editor.document[held] == nil && board.h.editor.document[outside] != nil)
        expectEqual(board.chips(outside), ["tone"])
        board.h.editor.undo()
        board.wait("back") { board.said(of: board.page) == ["plainly", "British"] }
        expectEqual(board.chips(outside), ["tone", "SKILL.md"])
        expectEqual(board.chips(held), ["spelling", "SKILL.md"])
    },
    test("a locked note is still used, and with the kit off what's there stays and keeps up") {
        let board = try NoteBoard("")
        let note = board.note("plainly", "tone", x: 2000)
        board.h.editor.transact { $0.update(note) { $0[Frozen.self] = true } }
        board.agentWrites("{{tone}}")
        board.wait("used") { board.said() == ["plainly"] }
        expectEqual(board.chips(note).suffix(1), ["SKILL.md"])
        board.h.editor.transact { $0.update(note) { $0[Frozen.self] = false } }
        board.h.editor.turn(PromptKit.self, on: false)
        board.rename(note, to: "voice")
        board.h.editor.transact { $0.update(note, as: Memo.self) { $0.props.text = "warmly" } }
        board.wait("kept up") { board.said() == ["warmly"] }
        expectEqual(board.chips(note), ["voice", "SKILL.md"])
    },
])

@MainActor let noteKeyTests = Suite("A note's chips by keys alone", [
    test("⌥Tab reaches the page's chip and how many more, Return goes there and opens the list of the others") {
        let board = try NoteBoard("")
        let note = board.note("plainly", "tone", x: 700, y: 40)
        let page = board.plain("")
        board.written("{{tone}}", on: page)
        board.agentWrites("{{tone}}")
        board.wait("used") { board.said() == ["plainly"] && board.said(of: page) == ["plainly"] }
        let h = board.h
        h.editor.selection = note
        h.hold(.option)
        var walked: [String] = []
        for _ in h.editor.shapeParts(of: note) {
            h.key("\t")
            walked.append(try require(h.editor.focusedPart).title)
        }
        h.hold([])
        expectEqual(walked.filter { $0.hasPrefix("used in") || $0.contains("more") }, ["used in SKILL.md", "1 more page"])
        h.editor.selection = note
        h.editor.focusPart(try require(h.editor.shapeParts(of: note).first { $0.title == "1 more page" }).id, of: note)
        h.key("\r")
        expectEqual(h.editor.menuToPopUp?.menu.items.map(\.title), ["notes.md"])
        h.editor.menuDidPopUp()
        h.editor.selection = note
        h.editor.focusPart(try require(h.editor.shapeParts(of: note).first { $0.title == "used in SKILL.md" }).id, of: note)
        h.key("\r")
        expectEqual(h.editor.selection, board.page)
    },
])
