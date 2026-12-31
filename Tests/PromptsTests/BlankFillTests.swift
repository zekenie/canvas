@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Mentions
import Prompts
import TestKit
import Titles

@MainActor let blankFillTests = Suite("Blanks a naming fills", [
    test("All that one naming fills, pages and prompts, is one step") {
        let board = try NoteBoard("Keep it {{limit}}.")
        let other = board.plain("Under {{limit}}.")
        let prompt = board.h.prompt("Say {{limit}}", at: CGPoint(x: 600, y: 500))
        let note = board.note("five lines", nil)
        board.h.editor.undoHistory.seal()
        board.rename(note, to: "limit")
        board.wait("filled") { board.names(of: other) == [note] && board.named == [[note]] }
        board.h.wait(1000)
        expectEqual(board.undoNames, ["Fill limit"])
        board.h.editor.undo()
        expectEqual(board.text, "Keep it {{limit}}.")
        expectEqual(board.text(of: other), "Under {{limit}}.")
        expectEqual(board.h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.values(of: "limit").map(\.card) ?? [], [])
    },
    test("A page typed in as its note is named fills once it's left, whoever named it") {
        for byAgent in [false, true] {
            let board = try NoteBoard("Keep it {{limit}}.")
            let note = board.note("five lines", nil)
            if !byAgent { board.rename(note, to: "limit") }
            let typed = try board.typing()
            if byAgent { board.h.editor.transact("Draw") { $0.byAgent = true; $0.update(note) { $0[TitleProperty.self] = "limit" } } }
            board.h.wait(3000)
            typed.type(" And")
            expectEqual(board.text, "Keep it {{limit}}. And", "nothing is put under the caret")
            board.h.editor.endEditing()
            board.h.wait(3000)
            expectEqual(board.named, [[note]])
        }
    },
    test("A blank written with a run of spaces or in capitals is the note's name as a title reads, however it's filled") {
        let board = try NoteBoard("Be {{house  style}}, {{ House   STYLE }} and {{house style}}.")
        let note = board.note("plain", nil)
        board.rename(note, to: "house style")
        board.wait("named") { board.named == [[note], [note], [note]] }
        expectEqual(board.h.editor.promptBoard?.reading(of: board.page).names.values.sorted(), ["house style", "house style", "house style"])
        let drawn = try NoteBoard("")
        let there = drawn.note("plain", "house style")
        drawn.agentWrites("Be {{house  style}}.")
        drawn.wait("drawn") { drawn.named == [[there]] }
    },
    test("An agent's step that names one note and then another fills both") {
        let board = try NoteBoard("{{limit}} and {{tone}}")
        let limit = board.note("five", nil), tone = board.note("plainly", nil, y: 200)
        board.h.editor.undoHistory.group("Draw") {
            for (note, title) in [(limit, "limit"), (tone, "tone")] {
                board.h.editor.transact("Draw") { $0.byAgent = true; $0.update(note) { $0[TitleProperty.self] = title } }
            }
        }
        board.h.wait(1000)
        expectEqual(board.named, [[limit], [tone]])
    },
    test("Moving a titled note to another board names nothing: a page that says it isn't filled, there or on undo and redo") {
        let board = try NoteBoard("Write {{date}} at the top")
        let note = board.note("today", "date")
        let pocket = board.h.add(Pocket(CGRect(x: 900, y: 500, width: 200, height: 200)))
        // A board with something on it already: one made by the move would have the note as brought in.
        board.h.editor.transact(on: BoardID(owner: pocket)) { $0.insert(ShapeRecord(Memo(frame: CGRect(x: 0, y: 0, width: 220, height: 120), text: "there"))) }
        board.h.wait(2000)
        // The skill is there too, where the page that says it is.
        board.h.editor.transact("Move") { _ = $0.move([board.skill], to: BoardID(owner: pocket)) }
        board.h.wait(2000)
        board.h.editor.transact("Move") { _ = $0.move([note], to: BoardID(owner: pocket)) }
        board.h.wait(2000)
        expectEqual(board.h.editor.file.board(containing: note), BoardID(owner: pocket))
        board.h.editor.undo()
        board.h.wait(2000)
        board.h.editor.redo()
        board.h.wait(2000)
        expectEqual(board.h.editor.shape(inFile: board.page)?.typed(as: SkillFile.self)?.props.text, "Write {{date}} at the top")
    },
    test("Many notes named at once cost one read of the names, however many prompts ask") {
        let board = try NoteBoard("")
        var notes: [ShapeID] = []
        board.h.editor.transact { transaction in
            for index in 0..<200 {
                let note = ShapeRecord(Memo(frame: CGRect(x: 2000 + CGFloat(index % 20) * 240, y: CGFloat(index / 20) * 130, width: 220, height: 120), text: "words"))
                transaction.insert(note)
                if index < 40 { notes.append(note.id) }
            }
        }
        for index in 0..<30 { board.h.prompt(MentionText(plain: "Say {{note\(index)}}, {{other\(index)}} and {{third\(index)}}"), at: CGPoint(x: 1000, y: CGFloat(index) * 120)) }
        board.h.wait(2000)
        let spent = threadCPUTime {
            board.h.editor.transact("Draw") { transaction in
                transaction.byAgent = true
                for (index, note) in notes.enumerated() { transaction.update(note) { $0[TitleProperty.self] = "note\(index)" } }
            }
        }
        print("naming 40 notes with 30 prompts asking: \(spent)")
        expectEqual(board.h.editor.document.shapes.reduce(0) { $0 + ($1.typed(as: PromptCard.self)?.props.blanks.count ?? 0) }, 30)
        expect(spent < .seconds(1), "\(spent)")
    },
])
