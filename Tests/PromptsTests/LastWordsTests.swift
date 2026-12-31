import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Mentions
import Prompts
import Selection
import TestKit
import Titles

@MainActor private func change(_ h: EditorHarness, _ note: ShapeID, to words: String) {
    h.editor.transact("Typing") { $0.update(note) { record in record.modify(as: Memo.self) { $0.props.text = MentionText(plain: words) } } }
}

/// The page as the skill's folder and a prompt have it.
@MainActor private func out(_ h: EditorHarness, _ page: ShapeID) -> String {
    PulledLines(h.editor.file[PulledLinesProperty.self]).writtenOut(h.page(page)?.props.text ?? "", of: page)
}

/// A copy of the board's page as a paste makes one, locked.
@MainActor private func lockedCopy(of board: NoteBoard) throws -> ShapeID {
    let editor = board.h.editor, page = try require(editor.document[board.page])
    var copy = editor.asCopied(page).copy()
    copy[TitleProperty.self] = "copy.md"
    copy[Frozen.self] = true
    editor.transact("Paste") { $0.insert(copy) }
    board.h.wait(2000)
    return copy.id
}

/// A page that says `text`, its note `tone` of `words`, answered and at rest.
@MainActor private func used(_ words: String = "plainly", as text: String = "Be {{tone}}.\n") throws -> (NoteBoard, ShapeID) {
    let board = try NoteBoard("")
    let note = board.note(words, "tone")
    board.agentWrites(text)
    board.wait("said") { !board.said().isEmpty }
    board.h.wait(2000)
    return (board, note)
}

@MainActor let lastWordsTests = Suite("A deleted note's last words", [
    test("They're what the page said last, reworded and deleted at once, and are kept in the file") {
        let (board, note) = try used()
        change(board.h, note, to: "warmly")
        board.h.wait(200)
        board.h.editor.deleteShapes([note])
        board.h.wait(2000)
        expectEqual(board.said(), ["warmly"])
        expectEqual(out(board.h, board.page), "Be warmly.\n")
    },
    test("A note used and deleted at once has its words kept") {
        let board = try NoteBoard("")
        let note = board.note("plainly", "tone")
        board.agentWrites("Be {{tone}}.\n")
        spinRunLoop(until: { board.h.scheduler.advance(by: .milliseconds(50)); return board.said() == ["plainly"] }, timeout: 5)
        board.h.editor.deleteShapes([note])
        board.h.wait(3000)
        expectEqual(board.said(), ["plainly"])
        expectEqual(out(board.h, board.page), "Be plainly.\n")
    },
    test("Deleting a note and undoing it puts the page back as it was, in one step") {
        let (board, note) = try used()
        board.h.editor.undoHistory.seal()
        let before = board.h.editor.document
        board.h.editor.deleteShapes([note])
        board.h.wait(2000)
        let after = board.h.editor.document
        board.h.editor.undo()
        expect(board.h.editor.document == before, "back")
        board.h.editor.redo()
        expect(board.h.editor.document == after, "and again")
        board.h.wait(1000)
        expectEqual(board.said(), ["plainly"])
    },
    test("Undoing a swap of a deleted note says its own words again, never the other's") {
        let (board, note) = try used()
        board.note("warmly", "warmer", y: 200)
        board.h.editor.deleteShapes([note])
        board.h.wait(2000)
        board.h.editor.undoHistory.seal()
        let field = try board.openName()
        field.pick(try require(field.listed.firstIndex { $0.hasPrefix("warmer") }))
        board.wait("swapped") { board.said() == ["warmly"] }
        board.h.wait(2000)
        board.h.editor.undo()
        board.h.wait(2000)
        expectEqual(board.said(), ["plainly"])
        expectEqual(out(board.h, board.page), "Be plainly.\n")
    },
    test("They go with their lines to a new file") {
        let (board, note) = try used(as: "# Commit\n\n## The trailer\nBe {{tone}}.")
        board.h.editor.deleteShapes([note])
        board.h.wait(2000)
        let typed = try TypedPage(board.h, board.page), body = try typed.body
        let start = (body.string as NSString).range(of: "## The").location
        body.setSelectedRange(NSRange(location: start, length: (body.string as NSString).length - start))
        board.h.editor.perform(CanvasCommand("move-to-new-file"))
        board.h.editor.endEditing()
        board.h.wait(3000)
        let made = try require(board.h.links(board.page).first?.target)
        expectEqual(board.said(of: made), ["plainly"])
        expect(out(board.h, made).contains("Be plainly."), out(board.h, made))
    },
    test("A subboard deleted with a used note on it leaves them") {
        let board = try NoteBoard()
        let pocket = board.h.editor.add(Pocket(CGRect(x: 700, y: 500, width: 100, height: 80)))
        expect(board.h.enter(pocket))
        board.note("the British way", "spelling", x: 0)
        expect(board.h.editor.showBoard(.root))
        board.agentWrites("Use {{spelling}}.")
        board.wait("said") { board.said() == ["the British way"] }
        board.h.wait(2000)
        board.h.editor.deleteShapes([pocket])
        board.h.wait(2000)
        expectEqual(board.said(), ["the British way"])
        expectEqual(out(board.h, board.page), "Use the British way.")
    },
    test("A file opened again has its words and its last name") {
        let (board, note) = try used()
        board.rename(note, to: "voice")
        board.h.wait(2000)
        board.h.editor.deleteShapes([note])
        board.h.wait(2000)
        let was = board.answer()
        expectEqual(was, .mistake("voice was deleted", last: was?.lines ?? []))
        let again = try NoteBoard("")
        again.h.editor.replaceFile(with: board.h.editor.file)
        again.h.wait(2000)
        let marker = PullMarker.all(in: again.h.page(board.page)?.props.text ?? "").first
        expectEqual(marker.flatMap { again.h.editor.promptBoard?.answer(to: $0.id, on: board.page) }, was)
    },
    test("A copy of a page has the words and the name its note had last, not those it was copied with, locked and opened again too") {
        let (board, note) = try used()
        let copy = try lockedCopy(of: board)
        change(board.h, note, to: "warmly")
        board.rename(note, to: "voice")
        board.h.wait(2000)
        board.h.editor.deleteShapes([note])
        board.h.wait(2000)
        @MainActor func check(_ h: EditorHarness, _ when: String) throws {
            let marker = try require(PullMarker.all(in: h.page(copy)?.props.text ?? "").first)
            guard case .mistake(let why, let last)? = h.editor.promptBoard?.answer(to: marker.id, on: copy) else { return expect(false, when) }
            expectEqual(why, "voice was deleted", when)
            expectEqual(last.map(\.text), ["warmly"], when)
            expectEqual(out(h, copy), "Be warmly.\n", when)
        }
        try check(board.h, "deleted")
        expectEqual(board.h.page(copy)?[LastWordsProperty.self]?.pulls.map(\.words), ["plainly"], "a locked page is never written")
        let again = try NoteBoard("")
        again.h.editor.replaceFile(with: board.h.editor.file)
        again.h.wait(2000)
        try check(again.h, "opened again")
    },
    test("A new note of them has the note's own lines, however the pressed place shows them, and a field keeps its value") {
        let (board, note) = try used("one\ntwo")
        let other = board.plain("x\n")
        board.written("{{tone}}\n", on: other)
        board.wait("block") { board.said(of: other) == ["one\ntwo"] }
        board.h.wait(2000)
        board.h.editor.deleteShapes([note])
        board.h.wait(2000)
        expectEqual(board.said(of: other), ["one\ntwo"])
        let field = try board.openName()
        expectEqual(field.listed.first, "New note “tone” — with these words")
        field.pick(0)
        board.h.wait(2000)
        let made = try require(board.named.first?.first)
        expectEqual(board.h.editor.file.record(made)?.typed(as: Memo.self)?.props.text.plainText(), "one\ntwo")
        expectEqual(board.said(of: other), ["one\ntwo"])
    },
    test("A field of a deleted note offers no note of its words") {
        let board = try PullBoard()
        board.set(#"{"Fix the minimap"}.'liked'"#, names: ["Fix the minimap": board.notes[2]])
        board.wait("said") { board.said == ["no"] }
        board.h.wait(2000)
        board.h.editor.deleteShapes([board.notes[2]])
        board.h.wait(2000)
        board.h.editor.selection = board.page
        try board.focus(0)
        expect(board.h.key(Chord("\r")))
        let field = try NameField(board.h)
        expect(!field.listed.contains { $0.hasPrefix("New note") }, "\(field.listed)")
    },
    test("A page copied into a file without the note says them, and that the note isn't in it") {
        let (board, _) = try used()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let body = try TypedPage(board.h, board.page).body
        body.selectAll(nil)
        expect(body.writeSelection(to: pasteboard, types: [.string]))
        let there = try NoteBoard("")
        let text = try TypedPage(there.h, there.page).body
        expect(text.readSelection(from: pasteboard, type: .string))
        there.h.editor.endEditing()
        there.h.wait(2000)
        expectEqual(there.said(), ["plainly"])
        expectEqual(out(there.h, there.page).trimmingCharacters(in: .newlines), "Be plainly.")
        guard case .mistake(let why, _)? = there.answer() else { return expect(false, "\(String(describing: there.answer()))") }
        expectEqual(why, "tone isn't in this file")
    },
    test("What's asked of them in the folder is as of a note: Keep Note or Keep Text") {
        let board = try SavedBoard(pulls: true)
        let note = board.h.add(Memo(frame: CGRect(x: 1200, y: 40, width: 220, height: 120), text: MentionText(plain: "plainly")))
        board.title(note, "tone")
        board.save()
        board.editor.transact("Draw") { [page = board.examples] tx in
            tx.byAgent = true
            tx.update(page, as: SkillFile.self) { $0.props.text = "Write it {{tone}}.\n" }
        }
        spinRunLoop(until: { board.pause(); return read("examples.md", in: board.mac.skill()) == "Write it plainly.\n" }, timeout: 8)
        board.editor.deleteShapes([note])
        for _ in 0..<3 { board.pause() }
        expectEqual(read("examples.md", in: board.mac.skill()), "Write it plainly.\n")
        lay("examples.md", "Write it warmly.\n", in: board.mac.skill())
        board.hear()
        expectEqual(board.said(board.examples), "Changed in the folder [Keep Note, Keep Text]")
    },
])
