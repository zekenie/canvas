import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Mentions
import Prompts
import Selection
import TestKit
import Titles

// A note's words in a sentence, by the pixels they're drawn on.

/// A page's card as drawn at 2x, read by its colors.
@MainActor private struct Drawn {
    let rep: NSBitmapImageRep
    init(_ board: NoteBoard) { rep = renderBitmap(board.h.editor, size: CGSize(width: 480, height: 400), scale: 2) }

    /// Purple as pointed at.
    func isDeep(_ point: CGPoint) -> Bool { let c = color(Int(point.x * 2), Int(point.y * 2)); return c.blueComponent - c.greenComponent > 0.18 }
    func isBlue(_ point: CGPoint) -> Bool { isBlue(Int(point.x * 2), Int(point.y * 2)) }
    private func isBlue(_ x: Int, _ y: Int) -> Bool { let c = color(x, y); return c.blueComponent - c.redComponent > 0.2 && c.blueComponent > 0.9 }
    /// How many blanks are filled as aimed at on the row of a sentence whose words' purple is `rect`: read just under their tops, over the letters.
    func aimed(besides rect: CGRect) -> Int {
        var run = 0, count = 0
        for x in 0..<rep.pixelsWide {
            run = isBlue(x, Int(rect.minY * 2) + 3) ? run + 1 : 0
            if run == 20 { count += 1 }
        }
        return count
    }
    func isPurple(_ point: CGPoint) -> Bool { isPurple(Int(point.x * 2), Int(point.y * 2)) }
    private func isPurple(_ x: Int, _ y: Int) -> Bool { color(x, y).blueComponent - color(x, y).greenComponent > 0.08 }
    /// The purple's extent in `rect`: the rows and columns that have some.
    func purple(in rect: CGRect) -> CGRect? {
        let xs = Int(rect.minX * 2)..<Int(rect.maxX * 2), ys = Int(rect.minY * 2)..<Int(rect.maxY * 2)
        let rows = ys.filter { y in xs.contains { isPurple($0, y) } }, columns = xs.filter { x in ys.contains { isPurple(x, $0) } }
        guard let top = rows.first, let bottom = rows.last, let left = columns.first, let right = columns.last else { return nil }
        return CGRect(x: CGFloat(left) / 2, y: CGFloat(top) / 2, width: CGFloat(right - left + 1) / 2, height: CGFloat(bottom - top + 1) / 2)
    }
    /// Where a column is blue, first to last.
    func blue(at x: CGFloat, from top: CGFloat, to bottom: CGFloat) -> CGRect? {
        let rows = (Int(top * 2)..<Int(bottom * 2)).filter { isBlue(Int(x * 2), $0) }
        return rows.first.flatMap { first in rows.last.map { CGRect(x: 0, y: CGFloat(first) / 2, width: 0, height: CGFloat($0 - first + 1) / 2) } }
    }
    /// The first caret in `rect`: a column that's blue.
    func caret(in rect: CGRect) -> CGRect? {
        stride(from: rect.minX, to: rect.maxX, by: 0.5).lazy.compactMap { x in blue(at: x, from: rect.minY, to: rect.maxY).map { $0.offsetBy(dx: x, dy: 0) } }.first
    }
    func reds(in rect: CGRect) -> Int {
        (Int(rect.minX * 2)..<Int(rect.maxX * 2)).reduce(0) { count, x in
            count + (Int(rect.minY * 2)..<Int(rect.maxY * 2)).filter { let c = color(x, $0); return c.redComponent - max(c.greenComponent, c.blueComponent) > 0.25 }.count
        }
    }
    private func color(_ x: Int, _ y: Int) -> NSColor { rep.colorAt(x: x, y: y) ?? .clear }
    /// The first and last rows with ink on them in `rect`, in pixels: letters, on paper or on purple.
    func ink(in rect: CGRect) -> ClosedRange<Int>? {
        let rows = (Int(rect.minY * 2)..<Int(rect.maxY * 2)).filter { y in
            (Int(rect.minX * 2)..<Int(rect.maxX * 2)).contains { x in color(x, y).brightnessComponent < 0.5 }
        }
        return rows.first.flatMap { first in rows.last.map { first...$0 } }
    }
}

extension NoteBoard {
    /// The page saying `words`, its pulls answered.
    func saying(_ words: String) throws -> [CGRect] {
        agentWrites(words)
        wait("its words") { !pulls.isEmpty && pulls.indices.allSatisfy { answer($0)?.lines.isEmpty == false } }
        return parts.map(\.rect)
    }
}

/// How far apart two colors are to read by, as WCAG has it.
func contrast(_ a: NSColor, _ b: NSColor) -> Double {
    func light(_ color: NSColor) -> Double {
        func line(_ part: CGFloat) -> Double { part <= 0.03928 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        return 0.2126 * line(color.redComponent) + 0.7152 * line(color.greenComponent) + 0.0722 * line(color.blueComponent)
    }
    let (one, other) = (light(a), light(b))
    return (max(one, other) + 0.05) / (min(one, other) + 0.05)
}

private let long = "in a British way, plainly and briefly, with no word that a reader would have to look up before going on"

@MainActor let inlineWordTests = Suite("A note's words in a sentence", [
    test("they stand on the line's own baseline, under a heading's marks too, and their purple is whole: clear of the line above, round at each corner") {
        let board = try NoteBoard("Hi")
        board.note("HxH", "tone")
        for mark in ["", "- ", "### ", "## ", "# "] {
            let rect = try require(board.saying(mark + "HxH {{tone}} HxH").first), drawn = Drawn(board)
            let around = CGRect(x: rect.minX, y: rect.minY - 6, width: rect.width, height: rect.height + 12)
            let words = drawn.ink(in: around), beside = drawn.ink(in: around.offsetBy(dx: rect.width + 2, dy: 0))
            expectEqual(words?.upperBound, beside?.upperBound, "\(mark)the foot of the letters")
            let purple = try require(drawn.purple(in: around.insetBy(dx: -3, dy: 0)))
            expectEqual(purple.height, rect.height, "\(mark)all of the purple is there")
            for corner in [CGPoint(x: purple.minX, y: purple.minY), CGPoint(x: purple.maxX - 0.5, y: purple.minY), CGPoint(x: purple.minX, y: purple.maxY - 0.5), CGPoint(x: purple.maxX - 0.5, y: purple.maxY - 0.5)] {
                expect(!drawn.isPurple(corner), "\(mark)round at \(corner)")
            }
        }
    },
    test("they're darker while what they're from is pointed at: the note, what stands for it, or by the keys on them, everywhere it's used") {
        let board = try NoteBoard("Hi")
        let note = board.note("plainly", "tone"), other = board.note("briefly", "length", y: 200)
        let pill = board.h.add(Proxy(frame: CGRect(x: 600, y: 400, width: 120, height: 40), target: note))
        let elsewhere = board.plain("", y: 320)
        board.written("Write {{tone}}, {{length}}", on: elsewhere)
        _ = try board.saying("Say it {{tone}}")
        board.wait("both pages") { board.said(of: elsewhere) == ["plainly", "briefly"] }
        @MainActor func dark() -> [Bool] {
            let drawn = Drawn(board), rects = [board.page, elsewhere].flatMap { page in board.h.editor.shapeParts(of: page).filter { $0.id.base is PulledRow }.map(\.rect) }
            return rects.map { drawn.isDeep(CGPoint(x: $0.minX + 2, y: $0.midY)) }
        }
        expectEqual(dark(), [false, false, false])
        for (shape, lit) in [(note, [true, true, false]), (pill, [true, true, false]), (other, [false, false, true])] {
            board.h.editor.hovered = shape
            expectEqual(dark(), lit)
        }
        board.h.editor.hovered = nil
        board.h.editor.selection = board.page
        expect(board.h.editor.focusPart(try require(board.parts.first).id, of: board.page))
        expectEqual(dark(), [true, true, false], "the keys on them")
    },
    test("a hover that dims the board leaves the pages whose words it lights, and the skill they're in") {
        let board = try NoteBoard("Hi", with: [Contributor(id: "dims") { registrar in
            registrar.outlines { editor in Outlines(dim: editor.hovered.map { Dimming(focus: [$0: 1]) }) }
        }])
        let note = board.note("plainly", "tone"), other = board.note("briefly", "length", y: 200)
        let pill = board.h.add(Proxy(frame: CGRect(x: 600, y: 400, width: 120, height: 40), target: note)), page = board.plain("no words")
        _ = try board.saying("Say it {{tone}}")
        for (shape, kept) in [(note, [note, board.page, board.skill]), (pill, [pill, board.page, board.skill]), (other, [other])] {
            board.h.editor.hovered = shape
            expectEqual(board.h.editor.boardDim?.focus, Dictionary(uniqueKeysWithValues: kept.map { ($0, 1) }))
        }
        expect(board.h.editor.boardDim?.focus[page] == nil)
        board.h.editor.hovered = nil
        expectEqual(board.h.editor.boardDim, nil, "alone it dims nothing")
    },
    test("a note dragged onto another's words darkens each of them it would take, and onto a blank fills each of its name, in every page in view") {
        let board = try NoteBoard("Hi")
        board.note("plainly", "tone")
        let new = board.note("warmly", "warmer", y: 200), page = board.plain("", y: 320)
        board.written("Write {{tone}}. {{limit}} words, {{voice}}", on: page)
        _ = try board.saying("Say it {{tone}}, {{Limit}}, {{limit}}")
        board.wait("both pages") { board.said(of: page) == ["plainly"] }
        let rects = [board.page, page].flatMap { page in board.h.editor.shapeParts(of: page).filter { $0.id.base is PulledRow }.map(\.rect) }
        try board.carry(new, to: CGPoint(x: rects[0].midX, y: rects[0].midY))
        var drawn = Drawn(board)
        for rect in rects {
            expect(drawn.isDeep(CGPoint(x: rect.minX + 2, y: rect.midY)))
            expect(drawn.isDeep(CGPoint(x: rect.midX, y: rect.minY + 0.5)), "to its very top")
        }
        // The blank after the words: beside its braces the fill is there too.
        board.h.drag(to: CGPoint(x: rects[0].maxX + 40, y: rects[0].midY))
        drawn = Drawn(board)
        expectEqual(rects.map(drawn.aimed), [2, 1], "each of its name, not the blank of another")
        expect(!drawn.isDeep(CGPoint(x: rects[0].minX + 2, y: rects[0].midY)), "and no note's words")
        board.h.release()
        expectEqual(board.names(of: board.page).filter { $0 == new }.count, 2)
        expectEqual(board.names(of: page).filter { $0 == new }.count, 1)
    },
    test("under a card's last line, where a caret would be cut, a line goes across the foot, inside the card; with room for one it's a caret as tall as a letter") {
        let board = try NoteBoard("Say:"), frame = try require(board.frame(board.page)), note = board.note("one", "first")
        try board.carry(note, to: board.over(100, frame.height - 4))
        let drawn = Drawn(board), left = frame.minX + 15, right = frame.maxX - 40
        let across = [left, right].map { x in drawn.blue(at: x, from: frame.maxY - 14, to: frame.maxY - 2.5) }
        expectEqual(across[0]?.height, 2, "\(across)")
        expectEqual(across[1], across[0], "all of it")
        expect((across[0]?.maxY ?? .infinity) < frame.maxY - 3, "clear of the ring round the card")
        board.h.editor.cancel()
        // Under words with another line after them, there's room.
        let page = board.plain("```\nrun this\n```\nafter", y: 250), top = try require(board.frame(page)).minY
        try board.carry(note, to: board.over(60, 40, of: page))
        let caret = try require(Drawn(board).blue(at: frame.minX + 15, from: top + 58, to: top + 92))
        expect((14...18).contains(caret.height), "\(caret)")
    },
    test("the caret stands on its line's baseline and is as tall as its letters, on a heading too, on a page and on a prompt") {
        let board = try NoteBoard("Hi"), note = board.note("one", "first")
        let page = board.plain("# Begins high\nThen on", y: 120), prompt = board.h.prompt("Then on", at: CGPoint(x: 24, y: 300))
        for (target, y, letters) in [(page, 20.0, "a heading"), (page, 46.0, "words"), (prompt, 20.0, "a prompt's")] {
            let frame = try require(board.frame(target))
            try board.carry(note, to: board.over(2, y, of: target))
            let drawn = Drawn(board), row = CGRect(x: frame.minX + 4, y: frame.minY + y - 14, width: 200, height: 30)
            let caret = try require(drawn.caret(in: row), letters)
            board.h.editor.cancel()
            let ink = try require(Drawn(board).ink(in: CGRect(x: caret.minX, y: frame.minY + y - 12, width: 60, height: 24)), letters)
            let top = CGFloat(ink.lowerBound) / 2, bottom = CGFloat(ink.upperBound + 1) / 2
            expect(caret.minY <= top && caret.maxY >= bottom, "\(letters): \(caret) round \(top)...\(bottom)")
            expect(top - caret.minY < 5, "\(letters): \(caret) no higher over them than \(top)")
        }
    },
    test("the name of a note with nothing on it can be read, in the light and the dark, and lit too") {
        let board = try NoteBoard("Hi")
        let note = board.note("", "limit")
        board.agentWrites("Write {{limit}} words")
        board.wait("said") { board.parts.count == 1 }
        for (isLit, dark) in [(false, false), (false, true), (true, false), (true, true)] {
            board.h.editor.hovered = isLit ? note : nil
            let rep = renderBitmap(board.h.editor, size: CGSize(width: 480, height: 400), scale: 4, dark: dark)
            let rect = try require(board.parts.first?.rect).insetBy(dx: 2, dy: 3)
            let colors = (Int(rect.minX * 4)..<Int(rect.maxX * 4)).flatMap { x in (Int(rect.minY * 4)..<Int(rect.maxY * 4)).compactMap { rep.colorAt(x: x, y: $0) } }
            let ground = try require(colors.first), most = colors.map { contrast($0, ground) }.max() ?? 0
            expect(most >= 4.5, "\(isLit ? "lit" : "at rest"), \(dark ? "dark" : "light"): \(most)")
        }
    },
    test("a line that would run a command is in ink as the others are: only what's said under them is red") {
        let board = try NoteBoard("")
        board.note("plainly\n!`ls`", "tone")
        board.agentWrites("{{tone}}\n")
        board.wait("said") { board.said() == ["plainly\n!`ls`"] && !board.parts.isEmpty }
        let words = try require(board.parts.first?.rect), drawn = Drawn(board)
        expectEqual(drawn.reds(in: words), 0)
        expect(drawn.reds(in: CGRect(x: words.minX, y: words.maxY, width: words.width, height: 24)) > 20)
    },
])
