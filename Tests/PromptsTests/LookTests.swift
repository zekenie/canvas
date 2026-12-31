import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Mentions
import Prompts
import Selection
import TestKit

@MainActor let lookTests = Suite("The pieces of a card", [
    test("a line's end is against its far side, a column is one under another, and what's pressed is where it's drawn") {
        let run = CardPiece.button("Run", .go).pressed(CardPress("run", "Run") { _ in }), left = CardPiece.words("about 141 tokens in")
        let line = CardPiece.line([left], end: [run], width: 300)
        expectEqual(line.size, CGSize(width: 300, height: run.size.height))
        expectEqual(line.presses.map(\.rect), [CGRect(origin: CGPoint(x: 300 - run.size.width, y: 0), size: run.size)])
        let column = CardPiece.column([.space(10), line, .space(5)], gap: 2)
        expectEqual(column.size, CGSize(width: 300, height: 10 + 2 + line.size.height + 2 + 5))
        expectEqual(column.presses(at: CGPoint(x: 100, y: 50)).map(\.rect), [line.presses[0].rect.offsetBy(dx: 100, dy: 62)])
        expectEqual(CardPiece.line([left], end: [run], width: 10).presses[0].rect.minX, left.size.width + PromptStyle.pieceGap, "too narrow, nothing covers anything")
    },
    test("a row is as wide as its card, and what doesn't fit is cut, not pushed out of it") {
        let long = String(repeating: "a long name ", count: 20)
        for value in [CardPiece.RowValue.text(long), .chip(long, symbol: "note.text", .missing)] {
            expectEqual(CardPiece.row("change", value, width: 260).size, CGSize(width: 260, height: PromptStyle.rowHeight))
        }
        expect(CardPiece.chip(long, width: 120).size.width <= 120)
    },
    test("a notice is one line where there's room, and else its words with the choices under them; each choice is told") {
        let h = try promptHarness(), notice = CardNotice("Also changed in the folder", tone: .amber, choices: [.init("mine", "Keep Mine"), .init("theirs", "Keep Theirs")])
        var chosen: [String] = []
        let wide = CardPiece.notice(notice, width: 600) { choice, _ in chosen.append(choice) }, narrow = CardPiece.notice(notice, width: 180) { choice, _ in chosen.append(choice) }
        expectEqual(Set(wide.presses.map(\.rect.minY)).count, 1)
        expectEqual(wide.presses.map(\.title), ["Keep Mine", "Keep Theirs"])
        expect(narrow.size.width <= 180)
        expect(narrow.size.height > wide.size.height * 2)
        for width in [CGFloat(200), 260, 340, 600] {
            expect(CardPiece.notice(CardNotice("hides this project’s", path: "~/.claude/skills/commit-message", tone: .amber), width: width) { _, _ in }.size.width <= width)
        }
        narrow.presses.forEach { $0.press(h.editor) }
        expectEqual(chosen, ["mine", "theirs"])
    },
    test("what a card says is pressed is pressed with the pointer and with the keys alike") {
        var pressed: [String] = []
        let presses = Contributor(id: "presses") { registrar in
            registrar.cardPresses(on: Box.self, named: "two halves") { editor, box in
                let frame = box.frame, half = CGSize(width: frame.width / 2, height: frame.height)
                return [CardPress("a", "Left", rect: CGRect(origin: frame.origin, size: half)) { _ in pressed.append("left") },
                        CardPress("b", "Right", rect: CGRect(origin: CGPoint(x: frame.midX, y: frame.minY), size: half)) { _ in pressed.append("right") }]
            }
        }
        let h = try EditorHarness(plugins: promptPlugins() + [presses]), box = ShapeRecord(Box(CGRect(x: 100, y: 100, width: 200, height: 60)))
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.transact { $0.insert(box) }
        h.click(at: CGPoint(x: 120, y: 130))
        h.click(at: CGPoint(x: 280, y: 130))
        expectEqual(pressed, ["left", "right"])
        expectEqual(h.editor.shapeParts(of: box.id).map(\.title), ["Left", "Right"])
        expect(h.editor.focusPart("b", of: box.id))
        expect(h.editor.pressFocusedPart())
        expectEqual(pressed, ["left", "right", "right"])
    },
    test("a question under a card is in view points, pressed with the pointer and the keys, and goes with its card") {
        let h = try promptHarness(), it = h.skill(), notes = try require(h.editor.cardNotes)
        var chosen: [String] = []
        notes.ask(CardNotice("This project already has a", code: "commit-message", choices: [.init("open", "Open That One"), .init("rename", "Rename Mine")]), under: it.skill) { chosen.append($0) }
        let size = try require(notes.drawn().first).piece.size
        h.zoom(to: 0.5)
        let asked = try require(notes.drawn().first), card = h.editor.camera.toView(try require(h.editor.shapeContext.frame(of: it.skill)))
        expectEqual(asked.piece.size, size)
        expect(asked.corner.y > card.maxY)
        let button = try require(asked.piece.presses(at: asked.corner).last).rect
        h.click(at: CGPoint(x: button.midX, y: button.midY))
        expectEqual(chosen, ["rename"])
        expectEqual(h.editor.shapeParts(of: it.skill).suffix(2).map(\.title), ["Open That One", "Rename Mine"])
        expect(h.editor.focusPart("open", of: it.skill))
        expect(h.editor.pressFocusedPart())
        expectEqual(chosen, ["rename", "open"])
        h.editor.transact { $0.delete([it.skill]) }
        expectEqual(notes.drawn().count, 0)
        h.editor.undo()
        expectEqual(notes.drawn().count, 1)
        notes.ask(nil, under: it.skill)
        expectEqual(notes.drawn().count, 0)
    },
    test("a question over a page is told from it in the dark too: lighter than the page, with an edge") {
        let paper = NSColor(white: 0.19, alpha: 1), asked = CardPiece.question(CardNotice("Not under this heading")) { _, _ in }
        let rep = drawing(CGSize(width: asked.size.width + 40, height: asked.size.height + 40), dark: true, on: paper) { asked.draw(at: CGPoint(x: 20, y: 20)) }
        let scale = CGFloat(rep.pixelsWide) / (asked.size.width + 40)
        @MainActor func light(_ x: CGFloat, _ y: CGFloat) -> CGFloat { rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.brightnessComponent ?? 0 }
        let middle = 20 + asked.size.height / 2
        expect(light(26, middle) > light(3, 3) + 0.04, "\(light(26, middle)) on \(light(3, 3))")
        expect(light(20.5, middle) > light(26, middle) + 0.04, "its edge")
    },
    test("a caption is by the pointer, or over or under a card, one at a time") {
        let h = try promptHarness(), it = h.skill(), notes = try require(h.editor.cardNotes), card = try require(h.editor.shapeContext.frame(of: it.skill))
        notes.say("Becomes trailers.md", at: .pointer(CGPoint(x: 300, y: 200)))
        expect(try require(notes.drawn().first).corner.x > 300)
        notes.say("A skill needs its SKILL.md", at: .over(it.skill))
        let over = try require(notes.drawn().first)
        expect(over.corner.y + over.piece.size.height < h.editor.camera.toView(card).minY)
        expectEqual(notes.drawn().count, 1)
        notes.say(nil, at: .over(it.skill))
        expectEqual(notes.drawn().count, 0)
    },
    test("an answer's words are laid out as a page is: long, they fold to their headings, pressed to open") {
        let h = try promptHarness(), short = CardPiece.markdown("# One\n\nSays **why**\n", width: 360) { _, _ in }
        expectEqual(short.size.width, 360)
        expectEqual(short.presses.count, 0)
        let long = "# One\n" + String(repeating: "x\n", count: 70) + "# Two\ny\n"
        var turned: [String] = []
        let folded = CardPiece.markdown(long, width: 360) { anchor, _ in turned.append(anchor) }, opened = CardPiece.markdown(long, width: 360, open: ["one"]) { _, _ in }
        expectEqual(folded.presses.map(\.title), ["One, collapsed", "Two, collapsed"])
        expectEqual(opened.presses.map(\.title), ["One, expanded", "Two, collapsed"])
        expect(opened.size.height > folded.size.height + 900)
        folded.presses.last?.press(h.editor)
        expectEqual(turned, ["two"])
        let size = CGSize(width: 360, height: short.size.height)
        expect(drawing(size, dark: false, on: .white) { short.draw(at: .zero) }.tiffRepresentation != drawing(size, dark: false, on: .white) {}.tiffRepresentation)
    },
    test("a pull's lines are each pressed, and light the card they're of, where what draws them says so") {
        let h = try promptHarness(), it = h.skill(saying: "Top\n\(PullMarker.text("p"))\n"), memo = h.memo("one", at: CGPoint(x: 900, y: 0))
        expectEqual(h.editor.shapeParts(of: it.main).filter { $0.title == "Pulled lines" }.count, 1)
        var pressed = 0
        let looks = try require(h.editor.service(PageLooks.self))
        looks.block = { marker, _, _, width in
            PageBlock(key: marker.id, size: CGSize(width: width, height: 40), presses: (0..<2).map { line in
                CardPress("\(marker.id) \(line)", "Line \(line + 1)", rect: CGRect(x: 0, y: CGFloat(line) * 20, width: width, height: 20), lights: line == 0 ? memo : nil) { _ in pressed += 1 }
            }) { _ in }
        }
        looks.changed([it.main])
        let parts = h.editor.shapeParts(of: it.main).filter { $0.title.hasPrefix("Line") }
        expectEqual(parts.map(\.lights), [[memo], []])
        expectEqual(try require(parts.last?.rect).minY - (try require(parts.first?.rect)).minY, 20)
        h.click(at: CGPoint(x: try require(parts.first?.rect).midX, y: try require(parts.first?.rect).midY))
        expectEqual(pressed, 1)
        expectEqual(h.editor.shapeParts(of: it.main).filter { $0.title == "Pulled lines" }.count, 0)
    },
    test("a card's pill is one thing on a prompt: in a sentence it's the capsule its row has, its symbol as dark, in both appearances") {
        let h = try promptHarness(), note = h.memo("Keep it", "Keep the zoom", at: CGPoint(x: 900, y: 0))
        let prompt = h.prompt(MentionText([.text("Write it for "), .mention(note, label: "Keep the zoom")]), at: .zero)
        let record = try require(h.editor.document[prompt]), style = try require(h.editor.registry.mentionTextPlacements(of: record, in: h.editor.shapeContext).first).style
        let shown = MentionAppearance(label: "Keep the zoom", systemImage: "circle.fill", kindName: "", detail: "")
        let pill = MentionAttachment(target: PartAddress(note), storedLabel: "", resolution: .live(shown), style: style)
        let row = CardPiece.chip("Keep the zoom", symbol: "circle.fill")
        expect(abs(pill.bounds.width - row.size.width) < 2, "\(pill.bounds.width), \(row.size.width)")
        for dark in [false, true] {
            let paper = NSColor(white: dark ? 0.19 : 1, alpha: 1)
            /// How light one is where it's only its fill, at its edge and in its corner, and the strongest its symbol gets.
            @MainActor func look(_ size: CGSize, _ draw: @escaping @MainActor () -> Void) -> [CGFloat] {
                let rep = drawing(size, dark: dark, on: paper, draw), scale = CGFloat(rep.pixelsWide) / size.width
                @MainActor func light(_ x: CGFloat, _ y: CGFloat) -> CGFloat { rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.brightnessComponent ?? 0 }
                let marks = stride(from: 9, to: 18, by: 0.5).flatMap { x in stride(from: 4, to: size.height - 4, by: 0.5).map { light(x, $0) } }
                return [light(5, size.height / 2), light(0.75, size.height / 2), light(0.75, 1), try! require(dark ? marks.max() : marks.min())]
            }
            let sentence = look(pill.bounds.size) { pill.image?.draw(in: CGRect(origin: .zero, size: pill.bounds.size)) }, rowed = look(row.size) { row.draw(at: .zero) }
            expect(zip(sentence, rowed).allSatisfy { abs($0 - $1) < 0.06 }, "\(dark ? "dark" : "light"): \(sentence), \(rowed)")
        }
    },
    test("every piece draws, in both appearances") {
        for dark in [false, true] {
            let paper = NSColor(white: dark ? 0.19 : 1, alpha: 1), width: CGFloat = 340, padded = NSEdgeInsets(top: 0, left: PromptStyle.padding, bottom: 0, right: PromptStyle.padding)
            @MainActor func foot(_ left: CardPiece, _ right: [CardPiece]) -> CardPiece { .row([left], end: right, width: width) }
            let rows = CardPiece.column([
                .row("change", .text("drop a card, or @", .quiet), width: width, look: .lit),
                .row("change", .text("needed", .amber), width: width, look: .needed),
                .row("change", .chip("Keep the zoom when a board reopens", symbol: "arrow.triangle.branch"), width: width),
                .row("change", .chip("Keep the zoom… · gone", symbol: "arrow.triangle.branch", .missing), width: width),
                .row("model", .text("claude-opus-4 · retired", .amber), width: width),
                .row("effort", .text("medium"), width: width),
                CardPiece.rule(width: width - PromptStyle.padding * 2).inset(padded),
                foot(.link("about 3.3k tokens in"), [.button("Run", shortcut: "⌘⏎", .go)]),
                .space(6),
                foot(.link("about 141 tokens in"), [.button("Run", shortcut: "⌘⏎", .go, isOn: false)]),
                .space(6),
                foot(.words("finished", color: PromptStyle.Tone.green.ink), [.button("Stop", shortcut: "⌘.")]),
                .space(8),
                foot(.chip("Not linked", .dashed), [.chip("141 tokens", .count(.quiet)), .chip("6.2k tokens", .count(.amber))]),
                CardPiece.rule(width: width - PromptStyle.padding * 2).inset(padded),
                CardPiece.notice(CardNotice("Only on this board", choices: [.init("save", "Save To…")]), width: width - 28) { _, _ in }.inset(padded),
                .space(8),
                CardPiece.notice(CardNotice("Also changed in the folder", tone: .amber, choices: [.init("a", "Keep Mine"), .init("b", "Keep Theirs")]), width: width - 28) { _, _ in }.inset(padded),
                .space(8),
                CardPiece.notice(CardNotice("hides this project’s", path: "~/.claude/skills/commit", tone: .amber), width: width - 28) { _, _ in }.inset(padded),
                .space(12),
                CardPiece.caption("Becomes trailers.md").inset(padded),
                .space(12),
                CardPiece.question(CardNotice("This project already has a", code: "commit-message", choices: [.init("a", "Open That One"), .init("b", "Rename Mine")]), width: 280) { _, _ in }.inset(padded),
            ])
            let size = CGSize(width: width + 40, height: rows.size.height + 40)
            let empty = drawing(size, dark: dark, on: paper) {}, picture = drawing(size, dark: dark, on: paper) { rows.draw(at: CGPoint(x: 20, y: 20)) }
            expect(picture.tiffRepresentation != empty.tiffRepresentation)
            try shoot(picture, "pieces-\(dark ? "dark" : "light")")
        }
    },
])
