import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Mentions
import Prompts
import Selection
import TestKit

// A note's words in a sentence longer than what's left of their line: they flow with it.

private let long = "in a British way, plainly and briefly, with no word that a reader would have to look up before going on"

extension NoteBoard {
    /// The height the page has with these words typed out in it; its own are put back.
    func height(spelled words: String) throws -> CGFloat {
        written(words, on: page)
        let height = try require(frame(page)).height
        h.editor.undo()
        return height
    }
    /// Where the purple is in the page's card as drawn, a rectangle a line, from its top.
    func purpleLines() throws -> [CGRect] {
        let card = try require(frame(page)).insetBy(dx: 2, dy: 2)
        let rep = renderBitmap(h.editor, size: CGSize(width: 480, height: 400), scale: 1)
        var lines: [CGRect] = []
        for y in Int(card.minY)..<min(400, Int(card.maxY)) {
            let xs = (Int(card.minX)..<min(480, Int(card.maxX))).filter { x in
                let color = rep.colorAt(x: x, y: y) ?? .clear
                return color.blueComponent - color.greenComponent > 0.08
            }
            guard let left = xs.first, let right = xs.last else { continue }
            let row = CGRect(x: CGFloat(left), y: CGFloat(y), width: CGFloat(right - left + 1), height: 1)
            if let last = lines.last, last.maxY == row.minY { lines[lines.count - 1] = last.union(row) } else { lines.append(row) }
        }
        // Lines of one note's words touch, one under the next.
        return lines.flatMap { block in
            stride(from: block.minY, to: block.maxY, by: 18).map { top in
                let row = CGRect(x: block.minX, y: top, width: block.width, height: 18)
                let xs = (Int(row.minX)..<Int(row.maxX)).filter { x in
                    let color = rep.colorAt(x: x, y: Int(row.midY) - 7) ?? .clear
                    return color.blueComponent - color.greenComponent > 0.08
                }
                return CGRect(x: CGFloat(xs.first ?? 0), y: top, width: CGFloat((xs.last ?? 0) - (xs.first ?? 0) + 1), height: 18)
            }
        }
    }
    /// A page whose words are a long note's, in a sentence.
    static func flowing(_ before: String = "Write it ", _ after: String = ", then stop", note words: String = long) throws -> (board: NoteBoard, note: ShapeID) {
        let board = try NoteBoard("Hi")
        let note = board.note(words, "tone")
        _ = try board.saying(before + "{{tone}}" + after)
        return (board, note)
    }
}

@MainActor let flowedWordTests = Suite("A note's words that flow with their sentence", [
    test("they start where they stand and go on at the next line's start, in the room their words would take, and the sentence follows on") {
        for (before, after) in [("Write it ", ", then stop"), ("- Write it ", "."), ("## Write ", " here"), ("One two three four five six ", " and on")] {
            let (board, _) = try NoteBoard.flowing(before, after)
            let height = try require(board.frame(board.page)).height, lines = try board.purpleLines()
            expectEqual(height, try board.height(spelled: before + long + after), "\(before)as the words typed out are")
            expect(lines.count > 1, "\(before)\(lines)")
            let left = lines.map(\.minX).min() ?? 0
            expect((lines.first?.minX ?? 0) > left + 8, "\(before)from where they stand: \(lines)")
            // A list item's lines hang under its words.
            expectEqual(lines.dropFirst().map(\.minX), lines.dropFirst().map { _ in lines[1].minX }, "\(before)")
        }
    },
    test("they're one thing on every line: said once, lit by their note on each, and a click on any line acts") {
        let (board, note) = try NoteBoard.flowing()
        expectEqual(board.parts.count, 1)
        let lines = try board.purpleLines()
        expect(lines.count > 1, "\(lines)")
        board.h.editor.hovered = note
        let rep = renderBitmap(board.h.editor, size: CGSize(width: 480, height: 400), scale: 1)
        for line in lines {
            let color = try require(rep.colorAt(x: Int(line.minX) + 2, y: Int(line.midY)))
            expect(color.blueComponent - color.greenComponent > 0.18, "darker on \(line)")
        }
        board.h.editor.hovered = nil
        for line in lines {
            board.h.click(at: board.h.editor.camera.toView(CGPoint(x: line.midX, y: line.midY)))
            expectEqual(board.h.editor.card?.accessibilityLabel, "Note", "\(line)")
            board.h.editor.cancel()
        }
    },
    test("typed in, they break where they did at rest, an arrow steps over them, and copied they're their source") {
        let (board, _) = try NoteBoard.flowing()
        let height = try require(board.frame(board.page)).height
        let typed = try board.typing(), text = try require(typed.typedIn)
        expectEqual(board.h.editor.editingFrame?.height, height)
        let after = (text.string as NSString).range(of: ", then")
        let before = (text.string as NSString).range(of: "Write it ")
        text.setSelectedRange(NSRange(location: after.location, length: 0))
        text.moveLeft(nil)
        expectEqual(text.selectedRange(), NSRange(location: NSMaxRange(before), length: 0), "to before them")
        text.moveRight(nil)
        expectEqual(text.selectedRange(), NSRange(location: after.location, length: 0))
        text.selectAll(nil)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        expect(text.writeSelection(to: pasteboard, types: [.string]))
        expectEqual(pasteboard.string(forType: .string), "Write it \(long), then stop", "the words go out")
        let source = board.text
        expectEqual((text.accessibilitySelectedText() ?? "").components(separatedBy: long).count, 2, "the words are said, once")
        expectEqual(board.text, source, "as it was")
    },
    test("one ⌫ takes them selected, the next takes them away, and Undo brings them back") {
        let (board, _) = try NoteBoard.flowing()
        let typed = try board.typing(), text = try require(typed.typedIn)
        text.setSelectedRange(NSRange(location: (text.string as NSString).range(of: ", then").location, length: 0))
        text.deleteBackward(nil)
        expectEqual(board.pulls.count, 1, "selected first")
        text.deleteBackward(nil)
        expectEqual(board.pulls.count, 0)
        expectEqual(board.text, "Write it , then stop")
        board.h.editor.endEditing()
        board.h.editor.undo()
        expectEqual(board.pulls.count, 1)
    },
    test("the note reworded, the card grows with them, and one Undo takes both back, typed in or not") {
        for isTyped in [false, true] {
            let (board, note) = try NoteBoard.flowing(note: "plainly")
            let short = try require(board.frame(board.page)).height
            let text = isTyped ? try require(try board.typing().typedIn) : nil
            let characters = text?.string.utf16.count
            board.h.editor.transact("Type") { $0.update(note, as: Memo.self) { $0.props.text = MentionText([.text(long)]) } }
            board.wait("kept up") { board.said() == [long] }
            board.h.wait(1)
            let grown = try require(board.frame(board.page)).height
            expect(grown > short, "\(isTyped ? "typed in" : "at rest"): \(grown) of \(short)")
            expectEqual(text?.string.utf16.count, characters, "no character more in what's typed in")
            board.h.editor.endEditing()
            board.h.editor.undo()
            board.wait("back") { board.said() == ["plainly"] }
            board.h.wait(1)
            expectEqual(board.frame(board.page)?.height, short)
        }
    },
    test("a word wider than its line is broken in it, and words by the hundred are all there") {
        for words in [String(repeating: "x", count: 200), Array(repeating: "and on it goes", count: 40).joined(separator: " ")] {
            let (board, _) = try NoteBoard.flowing("Say ", "", note: words)
            let card = try require(board.frame(board.page)), rect = try require(board.parts.first).rect
            expect(card.contains(rect), "\(rect) in \(card)")
            let room = try board.height(spelled: "Say " + words)
            expect(abs(card.height - room) <= 18, "\(card.height) for \(room)")
        }
    },
])
