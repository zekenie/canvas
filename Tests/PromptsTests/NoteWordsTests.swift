@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Mentions
import Prompts
import TestKit

/// A saved skill whose page uses a note `tone` of `words`, written to its folder as `written`.
@MainActor private func saved(_ words: String, page text: String, written: String) throws -> (SavedBoard, ShapeID) {
    let board = try SavedBoard(pulls: true)
    let note = board.h.add(Memo(frame: CGRect(x: 1200, y: 40, width: 220, height: 120), text: MentionText(plain: words)))
    board.title(note, "tone")
    board.save()
    board.editor.transact("Draw") { [page = board.examples] tx in
        tx.byAgent = true
        tx.update(page, as: SkillFile.self) { $0.props.text = text }
    }
    spinRunLoop(until: { board.pause(); return board.editor.formulas?.isBusy != true && read("examples.md", in: board.mac.skill()) == written }, timeout: 8)
    expectEqual(read("examples.md", in: board.mac.skill()), written)
    return (board, note)
}

@MainActor private func words(_ board: SavedBoard, _ note: ShapeID) -> String? {
    board.editor.file.record(note)?.typed(as: Memo.self)?.props.text.plainText()
}

@MainActor let noteWordsTests = Suite("A note's words in a folder", [
    test("A line of a note that would run something is left out of it, and the others are written") {
        let (board, _) = try saved("Write it plainly.\nToday is !`date`\nEnd with a trailer.", page: "Rules:\n{{tone}}\n",
                                   written: "Rules:\nWrite it plainly.\nEnd with a trailer.\n")
        expectEqual(board.editor.file[PulledLinesProperty.self].pulls.first?.lines.count, 1)
    },
    test("A block of code a note opens and closes is written whole") {
        _ = try saved("For example:\n```\nFix the zoom\n```", page: "Rules:\n{{tone}}\n", written: "Rules:\nFor example:\n```\nFix the zoom\n```\n")
    },
    test("A note's block of code is left out where the page is in one, or the note leaves it open, or it would run") {
        _ = try saved("```\nopen", page: "Rules:\n{{tone}}\n", written: "Rules:\nopen\n")
        expectEqual(CommandGuard.write("```\n<!--pull:a1-->\n```\n") { _ in ["```\nx\n```"] }.text, "```\nx\n```\n")
        _ = try saved("```!\ndate\n```", page: "Rules:\n{{tone}}\n", written: "Rules:\n")
    },
    test("A list item whose first line is left out is an item still") {
        let written = CommandGuard.write("Rules:\n<!--pull:a1-->\n") { _ in ["- !`date`\n  kept", "- two"] }
        expectEqual(written.text, "Rules:\n- kept\n- two\n")
        expectEqual(written.leftOut.map(\.line), [0])
    },
    test("A note of two lines reworded in the folder can be changed from there") {
        let (board, note) = try saved("Session: x\nCo-Authored-By: y", page: "End with:\n{{tone}}\n", written: "End with:\nSession: x\nCo-Authored-By: y\n")
        lay("examples.md", "End with:\nSession: z\nCo-Authored-By: y\n", in: board.mac.skill())
        board.hear()
        expectEqual(board.said(board.examples), "Changed in the folder [Keep Note, Change Note, Keep Text]")
        board.choose("Change Note", of: board.examples)
        board.pause()
        expectEqual(words(board, note), "Session: z\nCo-Authored-By: y")
    },
    test("Change Note isn't offered where a line of the note is left out, which it would take from the note") {
        let (board, note) = try saved("be kind\n!`date`", page: "Rules:\n{{tone}}\n", written: "Rules:\nbe kind\n")
        lay("examples.md", "Rules:\nbe brief\n", in: board.mac.skill())
        board.hear()
        expectEqual(board.said(board.examples), "Changed in the folder [Keep Note, Keep Text]")
        expectEqual(words(board, note), "be kind\n!`date`")
    },
    test("An edit beside the place of a note with nothing to say leaves the page using it") {
        let (board, note) = try saved("", page: "Be {{tone}} and brief.\n", written: "Be  and brief.\n")
        lay("examples.md", "Be  and short.\n", in: board.mac.skill())
        board.hear()
        expectEqual(PullMarker.all(in: board.text(board.examples) ?? "").count, 1)
        board.editor.transact("Typing") { $0.update(note) { $0.modify(as: Memo.self) { $0.props.text = MentionText(plain: "kind") } } }
        spinRunLoop(until: { board.pause(); return read("examples.md", in: board.mac.skill()) == "Be kind and short.\n" }, timeout: 8)
        expectEqual(read("examples.md", in: board.mac.skill()), "Be kind and short.\n")
    },
    test("Words written where a left out note goes are asked about, and the note keeps its own") {
        let (board, note) = try saved("run !`date` first", page: "Be {{tone}} ok.\n", written: "Be  ok.\n")
        lay("examples.md", "Be kind ok.\n", in: board.mac.skill())
        board.hear()
        expectEqual(board.said(board.examples), "Changed in the folder [Keep Note, Keep Text]")
        expectEqual(words(board, note), "run !`date` first")
    },
    test("Change Note gives a note one wording, however many places of a file reword it") {
        for (other, choices) in [("warmly", nil), ("coldly", "Changed in the folder [Keep Note, Keep Text]")] as [(String, String?)] {
            let (board, note) = try saved("plainly", page: "Write it {{tone}}.\n\nBe {{tone}}.\n", written: "Write it plainly.\n\nBe plainly.\n")
            lay("examples.md", "Write it warmly.\n\nBe \(other).\n", in: board.mac.skill())
            board.hear()
            board.choose("Change Note", of: board.examples)
            for _ in 0..<5 { board.pause() }
            if let choices {
                expectEqual(board.said(board.examples), choices)
                expectEqual(words(board, note), "plainly", "nothing is written until each place is answered")
                board.choose("Keep Text", of: board.examples)
                for _ in 0..<5 { board.pause() }
            }
            expectEqual(words(board, note), "warmly")
            expectEqual(read("examples.md", in: board.mac.skill()), "Write it warmly.\n\nBe \(other).\n")
        }
    },
])
