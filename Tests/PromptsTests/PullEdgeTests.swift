import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Formulas
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles
import Types

// Pulled lines where something else is going on: typing, another board, another file, a change that comes late.

@MainActor private func wait(_ seconds: Double = 0.05) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

@MainActor private func like(_ h: EditorHarness, _ note: ShapeID, _ isLiked: Bool) -> (inout Transaction) -> Void {
    { $0.update(note) { $0[FieldValuesProperty.self] = FieldValues(["liked": .bool(isLiked)]) } }
}

/// The page typed in, the caret at its end.
@MainActor private func typing(_ board: PullBoard) throws -> (TypedPage, PageTextView) {
    let page = try TypedPage(board.h, board.page), text = try page.body
    page.window.makeFirstResponder(text)
    text.setSelectedRange(NSRange(location: text.string.utf16.count, length: 0))
    return (page, text)
}

@MainActor private func mark(_ text: PageTextView) -> NSView? { text.subviews.first { "\(type(of: $0))" == "PullMark" } }

@MainActor let pullEdgeTests = Suite("Pulled lines, while other things go on", [
    // MARK: Words being worked out

    test("a formula that lands leaves the caret where typing goes on") {
        let model = ScriptedLanguageModel(answers: [PullBoard.liked])
        model.holdsAnswers = true
        let (board, page, _) = try askedPage("the good ones", of: model)
        spinRunLoop(until: { model.waiting == 1 }, timeout: 20)
        page.type("\nand on")
        model.release()
        board.wait("landed") { board.text.contains("<!--pull:") }
        page.type(" and on")
        expect(board.text.contains("\nand on and on"), board.text.debugDescription)
    },
    test("the words asked about are the ones replaced, not the same words before them") {
        let model = ScriptedLanguageModel(answers: [PullBoard.liked])
        model.holdsAnswers = true
        let (board, page, _) = try askedPage("the good ones", of: model, page: "I typed =the good ones here.\n\n")
        spinRunLoop(until: { model.waiting == 1 }, timeout: 20)
        page.type("\nand on")
        model.release()
        board.wait("landed") { board.text.contains("<!--pull:") }
        expect(board.text.hasPrefix("I typed =the good ones here.\n<!--pull:"), board.text.debugDescription)
    },
    test("Escape while words are worked out leaves them as text, still typing") {
        let model = ScriptedLanguageModel(answers: [PullBoard.liked])
        model.holdsAnswers = true
        let (board, page, text) = try askedPage("the good ones", of: model)
        spinRunLoop(until: { model.waiting == 1 }, timeout: 20)
        page.press(#selector(NSResponder.cancelOperation(_:)))
        expectEqual(board.h.editor.editingShapeID, board.page)
        expect(mark(text) == nil)
        model.release()
        wait(0.2)
        expect(board.text.contains("=the good ones"), board.text.debugDescription)
        expectEqual(board.formulaSlots, [])
        page.press(#selector(NSResponder.cancelOperation(_:)))
        expect(board.h.editor.editingShapeID == nil, "the next ends the typing")
    },
    test("changing words that couldn't be a formula lists what fits them again") {
        let (board, page, text) = try askedPage("the ones from Tuesday", of: ScriptedLanguageModel(answers: ["CANNOT: Nothing here has a day."]))
        board.wait("said") { board.h.editor.promptBoard?.reading(of: board.page).remarks.isEmpty == false }
        for _ in 0..<"the ones from Tuesday".count { page.press(#selector(NSResponder.deleteBackward(_:))) }
        page.type("liked commits")
        board.wait("a list") { text.caretListWindow?.list.rows.first?.item?.title == "Commits that are liked" }
        expectEqual(board.h.editor.promptBoard?.reading(of: board.page).remarks, [:])
        page.press(#selector(NSResponder.insertNewline(_:)))
        expect(board.text.hasPrefix("# Good ones\n<!--pull:"), board.text.debugDescription)
        expect(!board.text.contains("="), board.text.debugDescription)
    },
    test("words changed in their middle are replaced whole") {
        let (board, page, text) = try askedPage("the comits", of: ScriptedLanguageModel(answers: ["CANNOT: What are those?"]))
        board.wait("said") { board.h.editor.promptBoard?.reading(of: board.page).remarks.isEmpty == false }
        try page.caret(after: "the com")
        page.type("m")
        board.wait("a list") { text.caretListWindow != nil }
        page.press(#selector(NSResponder.insertNewline(_:)))
        expect(!board.text.contains("its") && board.text.contains("<!--pull:"), board.text.debugDescription)
    },
    test("typing ended before the formula lands: it takes the words' place, and one Undo gives them back") {
        let model = ScriptedLanguageModel(answers: [PullBoard.liked])
        model.holdsAnswers = true
        let (board, _, _) = try askedPage("the good ones", of: model)
        spinRunLoop(until: { model.waiting == 1 }, timeout: 20)
        board.h.editor.endEditing()
        model.release()
        board.wait("landed") { board.text.contains("<!--pull:") }
        expectEqual(board.formulaSlots.count, 1)
        board.h.editor.undo()
        expect(board.text.contains("=the good ones"), board.text.debugDescription)
        expectEqual(board.formulaSlots, [])
    },

    // MARK: In a sentence

    test("in a sentence several are joined by commas, on one line, and nothing found is said") {
        let board = try PullBoard(page: "Like <!--pull:a1--> and so on.\n")
        board.wait("their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
        expectEqual(board.parts.map(\.title), ["Hold to number the shapes nearby, Press X to keep the highlights on"])
        board.like(0, false)
        board.wait("one") { board.answer?.lines.map(\.source) == [board.notes[1]] }
        expectEqual(board.parts.map(\.lights), [[board.notes[1]]])
        board.like(1, false)
        board.wait("none") { board.parts.first?.title == "no liked commits" }
    },
    test("in a sentence a mistake is said under it, with the last value kept") {
        let board = try PullBoard(#"count({:is-a("Commit")}[liked])"#, page: "We've kept <!--pull:a1--> so far.\n")
        board.wait("kept") { board.kept == ["2"] }
        let height = try require(board.h.editor.shapeContext.frame(of: board.page)).height
        board.set(#"count({:is-a("Commit")}[likd])"#)
        board.wait("a mistake") { if case .mistake = board.answer { true } else { false } }
        expectEqual(board.parts.map(\.title), ["2"])
        expect(try require(board.h.editor.shapeContext.frame(of: board.page)).height > height)
    },
    test("a pull in a block of code shows its lines, never its marker") {
        let board = try PullBoard(page: "```\n<!--pull:a1-->\n```\n")
        board.wait("their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
        expectEqual(board.parts.count, 2)
        let frame = try require(board.h.editor.shapeContext.frame(of: board.page))
        expect(try require(board.parts.first?.rect).maxX < frame.maxX - PromptStyle.padding, "inside the code's own block")
    },

    // MARK: The menu and the keys

    test("the menu's pull is the one clicked, and a click off them has none") {
        let board = try PullBoard(page: "# Good ones\n\n<!--pull:a1-->\n\nWords.\n\n<!--pull:b2-->\n")
        board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self]?["$pull:b2"] = KeptFormula(FormulaText(#"{:is-a("Commit")}[not liked].title"#)) } }
        board.wait("both") { board.parts.count == 4 }
        let last = try require(board.parts.last?.rect), frame = try require(board.h.editor.shapeContext.frame(of: board.page))
        let menu = try require(board.h.secondaryClick(at: board.h.view(CGPoint(x: last.midX, y: last.midY))))
        try menu.choose("Remove")
        expect(board.text.contains("<!--pull:a1-->") && !board.text.contains("b2"), board.text.debugDescription)
        expectEqual(board.h.editor.undoHistory.undoName, "Remove Pulled Lines")
        let away = try require(board.h.secondaryClick(at: board.h.view(CGPoint(x: frame.midX, y: frame.minY + 20)))).outline
        for title in ["Edit Formula", "Go to Note", "Keep as Text", "Remove"] { expect(!away.contains(title), "\(away)") }
    },
    test("Delete on a pulled line takes its pull out and leaves the page, and Undo brings it back") {
        let board = try PullBoard()
        board.wait("their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
        try board.focus(1)
        board.h.key(.delete)
        expectEqual(board.text, "# Good ones\n\n")
        expectEqual(board.formulaSlots, [])
        board.h.editor.undo()
        expectEqual(board.formulaSlots, ["$pull:a1"])
        expect(board.text.contains("<!--pull:a1-->"))
    },
    test("while the page is typed in, a right click on its pulled lines has their items") {
        let board = try PullBoard()
        board.wait("their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
        let line = try require(board.parts.last?.rect), frame = try require(board.h.editor.shapeContext.frame(of: board.page))
        let (page, text) = try typing(board)
        @MainActor func menu(at point: CGPoint) throws -> NSMenu {
            let event = try require(NSEvent.mouseEvent(with: .rightMouseDown, location: page.editing.view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                                       windowNumber: page.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            return try require(text.menu(for: event))
        }
        expect(!(try menu(at: CGPoint(x: 40, y: 20))).outline.contains("Keep as Text"))
        let onLine = try menu(at: CGPoint(x: line.midX - frame.minX, y: line.midY - frame.minY))
        expectEqual(Array(onLine.outline.prefix(5)), ["Edit Formula", "Go to Note", "Keep as Text", "Remove", "—"])
        try onLine.choose("Go to Note")
        expectEqual(board.h.editor.selectedShapeIDs, [board.notes[1]])
    },
    test("a locked page's pulls keep up, and nothing of them can be changed") {
        let board = try PullBoard()
        board.wait("their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
        board.h.editor.transact { $0.update(board.page) { $0[Frozen.self] = true } }
        board.like(2, true)
        board.wait("three") { board.said.count == 3 && board.parts.count == 3 }
        let line = try require(board.parts.first?.rect)
        let menu = try require(board.h.secondaryClick(at: board.h.view(CGPoint(x: line.midX, y: line.midY)))).outline
        expect(menu.contains("Go to Note"), "\(menu)")
        for title in ["Edit Formula", "Keep as Text", "Remove"] { expect(!menu.contains(title), "\(menu)") }
        try board.focus(0)
        board.h.key(.delete)
        expect(board.text.contains("<!--pull:a1-->"))
    },
    test("Keep as Text leaves out every line the folder would") {
        let board = try PullBoard()
        board.h.editor.transact { $0.update(board.notes[1]) { $0[TitleProperty.self] = "Say !`ls` and more" } }
        board.wait("a command") { board.said.last == "- Say !`ls` and more" }
        try board.focus(0)
        board.h.editor.perform("keepPullAsText", on: [board.page])
        expectEqual(board.text, "# Good ones\n\n- Hold to number the shapes nearby\n")
    },

    // MARK: What the lines come from

    test("the same words from another note light that one") {
        let board = try PullBoard()
        board.h.editor.transact { $0.update(board.notes[2]) { $0[TitleProperty.self] = "Press X to keep the highlights on" } }
        board.wait("their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
        board.h.editor.transact {
            like(board.h, board.notes[1], false)(&$0)
            like(board.h, board.notes[2], true)(&$0)
        }
        board.wait("the other note") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[2]] }
    },
    test("a whole note's words follow a note it names, and a frame's what leaves it") {
        let board = try PullBoard(#"{"Notes"}"#)
        let named = board.h.memo("", "Ada", at: CGPoint(x: 1200, y: 0))
        let corral = board.h.editor.add(Corral(CGRect(x: 1200, y: 200, width: 400, height: 500)))
        let one = board.h.memo("One", at: CGPoint(x: 1220, y: 220))
        let two = board.h.memo(MentionText([.text("Ask "), .mention(named, label: "Ada")]), at: CGPoint(x: 1220, y: 380))
        board.h.editor.put([one, two], in: corral)
        board.set(#"{"Notes"}"#, names: ["Notes": corral])
        board.wait("both") { board.said == ["- One", "- Ask @Ada"] }
        board.h.editor.transact { $0.update(named) { $0[TitleProperty.self] = "Grace" } }
        board.wait("the new name") { board.said == ["- One", "- Ask @Grace"] }
        board.h.editor.transact { $0.delete([one]) }
        board.wait("one gone") { board.said == ["- Ask @Grace"] }
    },
    test("three pages in a ring are mistakes, and one let go lets all of them be") {
        let board = try PullBoard()
        let b = board.h.file("b.md", "<!--pull:a1-->\n", in: board.skill, at: CGPoint(x: 24, y: 300))
        let c = board.h.file("c.md", "<!--pull:a1-->\n", in: board.skill, at: CGPoint(x: 24, y: 400))
        @MainActor func pull(_ page: ShapeID, _ formula: String, _ names: [String: ShapeID]) {
            board.h.editor.transact { $0.update(page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(formula, names: names))]) } }
        }
        @MainActor func isMistake(_ page: ShapeID) -> Bool { if case .mistake = board.h.editor.promptBoard?.answer(to: "a1", on: page) { true } else { false } }
        pull(board.page, #"{"b.md"}"#, ["b.md": b])
        pull(b, #"{"c.md"}"#, ["c.md": c])
        pull(c, #"{"examples.md"}"#, ["examples.md": board.page])
        board.wait("a ring") { isMistake(board.page) && isMistake(b) && isMistake(c) }
        pull(c, #"count({:is-a("Commit")})"#, [:])
        board.wait("none") { !isMistake(board.page) && !isMistake(b) && !isMistake(c) }
        board.wait("all the way round") { board.kept == ["### b.md\n### c.md\n4"] }
    },
    test("one found of many is a list still, and a count is a line of its own") {
        let board = try PullBoard()
        board.like(0, false)
        board.wait("one") { board.said == ["- Press X to keep the highlights on"] }
        board.set(#"count({:is-a("Commit")}[liked])"#)
        board.wait("a count") { board.said == ["1"] }
    },
    test("the count in the list is of the lines that come") {
        let board = try PullBoard(page: "# Good ones\n\n")
        board.h.editor.transact { $0.update(board.notes[1]) { $0[TitleProperty.self] = nil } }
        let (page, text) = try typing(board)
        page.type("=commits i liked")
        board.wait("a count") { text.caretListWindow?.list.rows.first?.item?.detail != nil }
        expectEqual(text.caretListWindow?.list.rows.first?.item?.detail, "1 line")
    },
    test("a type and a field of any name are offered as they are, and work") {
        let board = try PullBoard(page: "")
        let type = board.h.memo("", #"Say "hi""#, at: CGPoint(x: 1200, y: 0))
        board.h.editor.transact { $0.update(type) { $0[TypeSchemaProperty.self] = SchemaText(#"{"type": "object", "properties": {"in-review": {"type": "boolean"}}}"#) } }
        let note = board.h.memo("", "Hello", at: CGPoint(x: 1200, y: 200))
        board.h.editor.transact { $0.update(note) { $0[IsAProperty.self] = [TypeLink(type)]; $0[FieldValuesProperty.self] = FieldValues(["in-review": .bool(true)]) } }
        let (page, text) = try typing(board)
        page.type("=say in review")
        board.wait("a count") { text.caretListWindow?.list.rows.first?.item?.detail == "1 line" }
        page.press(#selector(NSResponder.insertNewline(_:)))
        let pull = try require(board.h.page(board.page)?.props.text.split(separator: ":").last?.prefix { $0 != "-" })
        board.wait("its line") { board.h.editor.promptBoard?.answer(to: String(pull), on: board.page)?.lines.map(\.text) == ["- Hello"] }
    },

    // MARK: Boards and files

    test("a page on a board not shown keeps up, and its marker taken out there takes the formula along") {
        let board = try PullBoard()
        let pocket = board.h.add(Pocket(CGRect(x: 0, y: 700, width: 100, height: 80)))
        let there = BoardID(owner: pocket)
        expect(board.h.enter(pocket))
        let skill = board.h.skill("other", at: CGRect(x: 0, y: 0, width: 520, height: 300))
        let far = board.h.file("far.md", "<!--pull:a1-->\n", in: skill, at: CGPoint(x: 24, y: 40))
        board.h.editor.transact { $0.update(far) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(PullBoard.liked))]) } }
        expect(board.h.editor.showBoard(.root))
        board.like(2, true)
        board.wait("three") { board.h.editor.file[PulledLinesProperty.self]["a1", on: far]?.count == 3 }
        board.h.editor.transact(on: there, "Write") { $0.update(far, as: SkillFile.self) { $0.props.text = "Nothing.\n" } }
        board.wait("no formula") { board.h.editor.shape(inFile: far)?[FormulasProperty.self] == nil }
        board.h.editor.undo()
        expect(board.h.editor.shape(inFile: far)?[FormulasProperty.self]?["$pull:a1"] != nil)
    },
    test("another file in this one's place starts over") {
        let board = try PullBoard()
        board.wait("kept") { board.kept?.count == 2 }
        let other = try PullBoard(#"{:is-a("Commit")}.title"#)
        other.wait("kept") { other.kept?.count == 4 }
        board.h.editor.replaceFile(with: other.h.editor.file)
        expect(board.h.editor.promptBoard?.answer(to: "a1", on: board.page) == nil || board.h.editor.shape(inFile: board.page) == nil)
        board.wait("the other's") { board.h.editor.promptBoard?.answer(to: "a1", on: other.page)?.lines.count == 4 }
        expect(board.h.editor.promptBoard?.answer(to: "a1", on: board.page) == nil)
    },
    test("a picture of the board, and a card before anything is worked out, show the lines it last came to") {
        let board = try PullBoard()
        board.wait("their notes kept") { board.h.editor.file[PulledLinesProperty.self]["a1", on: board.page]?.map(\.source) == [board.notes[0], board.notes[1]] }
        let still = CanvasEditor(registry: board.h.editor.registry, scheduler: StoppedScheduler())
        still.replaceFile(with: board.h.editor.file)
        expectEqual(still.promptBoard?.reading(of: board.page).pulls["a1"]?.lines.map(\.text), board.said)
        expectEqual(still.shapeParts(of: board.page).filter { $0.id.base is PulledRow }.count, 2)
        expectEqual(still.shapeContext.frame(of: board.page), board.h.editor.shapeContext.frame(of: board.page))
    },
    test("a file opened again draws its lines, its first editor gone") {
        let size = CGSize(width: 560, height: 300)
        var file = CanvasFile(), first = Data()
        weak var gone: CanvasEditor?
        try autoreleasepool {
            let board = try PullBoard()
            board.wait("their notes kept") { board.h.editor.file[PulledLinesProperty.self]["a1", on: board.page]?.map(\.source) == [board.notes[0], board.notes[1]] }
            first = try require(renderBitmap(board.h.editor, size: size).tiffRepresentation)
            file = board.h.editor.file
            gone = board.h.editor
        }
        wait()
        expect(gone == nil, "nothing holds the first editor")
        let again = try pullHarness()
        again.editor.replaceFile(with: file)
        expect(renderBitmap(again.editor, size: size).tiffRepresentation == first, "drawn the same")
    },
    test("a held key's nudges are one step whatever is kept meanwhile") {
        let board = try PullBoard()
        board.wait("kept") { board.kept?.count == 2 }
        board.like(2, true)
        board.wait("three") { board.said.count == 3 }
        board.h.editor.undoHistory.seal()
        board.h.editor.selectedShapeIDs = [board.notes[3]]
        let at = board.h.editor.document[board.notes[3]]?.box
        board.like(3, true)
        spinRunLoop(until: { board.h.editor.formulas?.isBusy != true && board.said.count == 4 }, timeout: 20)
        board.h.editor.undoHistory.seal()
        _ = board.h.key(Chord(.right))
        for _ in 0..<20 {
            board.h.scheduler.advance(by: .milliseconds(100))
            wait(0.005)
            _ = board.h.key(Chord(.right), isRepeat: true)
        }
        board.h.editor.undo()
        expectEqual(board.h.editor.document[board.notes[3]]?.box, at)
        board.wait("kept in the end") { board.kept?.count == 4 }
    },
    test("typing is one step whatever is kept meanwhile") {
        let board = try PullBoard()
        board.wait("kept") { board.kept?.count == 2 }
        let was = board.text
        board.h.editor.undoHistory.seal()
        let (page, _) = try typing(board)
        page.type("One")
        board.h.editor.transact { like(board.h, board.notes[1], false)(&$0) }
        board.wait("kept again") { board.kept?.count == 1 }
        page.type(" two")
        board.h.editor.endEditing()
        expect(board.text.contains("One two"))
        for _ in 0..<3 where board.text != was { board.h.editor.undo() }
        expectEqual(board.text, was)
    },
    test("with the kit off what's there keeps up") {
        let board = try PullBoard()
        board.h.editor.turn(PromptKit.self, on: false)
        board.like(2, true)
        board.wait("three") { board.said.count == 3 }
    },

    // MARK: The pasteboard

    test("cut and pasted back it is as it was; pasted into the description it's words") {
        let board = try PullBoard()
        board.wait("two") { board.said.count == 2 }
        let main = board.h.file("SKILL.md", "---\nname: examples\ndescription: Say\n---\n\nHi\n", in: board.skill, at: CGPoint(x: 24, y: 300))
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let was = board.text
        var (page, text) = try typing(board)
        text.selectAll(nil)
        expect(text.writeSelection(to: pasteboard, types: [.string]))
        text.insertText("", replacementRange: text.selectedRange())
        expect(text.readSelection(from: pasteboard, type: .string))
        board.h.editor.endEditing()
        expectEqual(board.text, was)
        expectEqual(board.formulaSlots, ["$pull:a1"])
        page = try TypedPage(board.h, main)
        text = try page.text("description")
        page.window.makeFirstResponder(text)
        text.selectAll(nil)
        expect(text.readSelection(from: pasteboard, type: .string))
        board.h.editor.endEditing()
        let said = board.h.page(main)?.props.text ?? ""
        expect(!said.contains("<!--") && said.contains("Hold to number"), said.debugDescription)
        expect(board.h.editor.document[main]?[FormulasProperty.self] == nil)
    },
    test("a page whose pull goes to another takes the formula it had, whatever others keep under its name") {
        let board = try PullBoard()
        let twin = board.h.file("twin.md", "<!--pull:a1-->\n", in: board.skill, at: CGPoint(x: 24, y: 300))
        board.h.editor.transact { $0.update(twin) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText("1 + 1"))]) } }
        let new = board.h.file("new.md", "", in: board.skill, at: CGPoint(x: 24, y: 400))
        board.h.editor.transact {
            $0.update(new, as: SkillFile.self) { $0.props.text = "<!--pull:a1-->\n" }
            $0.update(board.page, as: SkillFile.self) { $0.props.text = "" }
        }
        board.wait("moved") { board.formulaSlots.isEmpty }
        expect(board.h.editor.document[new]?[FormulasProperty.self]?["$pull:a1"]?.formula?.text.contains("liked") == true)
    },
    test("many lines cost the main thread little") {
        let board = try PullBoard(#"{:is-a("Commit")}.title"#)
        let type = try require(board.h.editor.document[board.notes[0]]?[IsAProperty.self])
        board.h.editor.transact { transaction in
            for index in 0..<3_000 {
                var note = ShapeRecord(Memo(frame: CGRect(x: 2_000 + CGFloat(index % 60) * 230, y: CGFloat(index / 60) * 130, width: 220, height: 120), text: ""))
                note[TitleProperty.self] = "Note \(index)"
                note[IsAProperty.self] = type
                transaction.insert(note)
            }
        }
        board.wait("all") { board.kept?.count == 3_004 }
        board.wait("their notes") { board.answer?.lines.allSatisfy { $0.source != nil } == true }
        let spent = threadCPUTime {
            board.h.editor.transact { $0.update(board.notes[2]) { $0[TitleProperty.self] = "Another" } }
            board.wait("the new words") { board.kept?.contains("- Another") == true }
        }
        expect(spent < .milliseconds(500), "\(spent)")
    },

    // MARK: Gone meanwhile

    test("a page deleted while its words are worked out stays deleted, and Undo brings it back as it was") {
        let model = ScriptedLanguageModel(answers: [PullBoard.liked])
        model.holdsAnswers = true
        let (board, _, _) = try askedPage("the good ones", of: model)
        spinRunLoop(until: { model.waiting == 1 }, timeout: 20)
        board.h.editor.endEditing()
        board.h.editor.undoHistory.seal()
        board.h.editor.transact("Delete") { $0.delete([board.page]) }
        model.release()
        wait(0.2)
        expect(board.h.page(board.page) == nil)
        board.h.editor.undo()
        expect(board.text.contains("=the good ones"))
    },
    test("two asked about at once each land where they were typed") {
        let model = ScriptedLanguageModel(answers: [PullBoard.liked, #"count({:is-a("Commit")})"#])
        model.holdsAnswers = true
        let (board, page, text) = try askedPage("the good ones", of: model)
        page.type("\n=how many there are of them")
        let list = try require(text.caretListWindow?.list)
        list.highlight(row: try require(list.rows.firstIndex { $0.item?.title.hasPrefix("= ") == true }))
        page.press(#selector(NSResponder.insertNewline(_:)))
        page.type(" in all")
        spinRunLoop(until: { model.waiting == 2 }, timeout: 20)
        model.release()
        board.wait("both") { PullMarker.all(in: board.text).count == 2 }
        expect(board.text.hasSuffix("--> in all\n") || board.text.hasSuffix("--> in all"), board.text.debugDescription)
        expectEqual(board.formulaSlots.count, 2)
        expect(mark(text) == nil)
    },
    test("a note taken off the board takes its line, and Undo brings it back") {
        let board = try PullBoard()
        board.wait("their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
        try board.focus(1)
        board.h.editor.transact("Delete") { $0.delete([board.notes[1]]) }
        board.wait("one") { board.said.count == 1 && board.parts.count == 1 }
        expect(board.h.editor.focusedPart == nil)
        board.h.editor.undo()
        board.wait("two") { board.parts.map(\.lights) == [[board.notes[0]], [board.notes[1]]] }
    },
    test("a page deleted and brought back has its lines") {
        let board = try PullBoard()
        board.wait("two") { board.said.count == 2 }
        board.h.editor.transact("Delete") { $0.delete([board.page]) }
        board.h.editor.undo()
        board.wait("two again") { board.parts.count == 2 && board.formulaSlots == ["$pull:a1"] }
    },
    test("an agent's change of a note, and of a page's words, is followed as anyone's") {
        let board = try PullBoard()
        board.wait("two") { board.said.count == 2 }
        board.h.editor.transact {
            $0.byAgent = true
            $0.update(board.notes[1]) { $0[TitleProperty.self] = "Press P" }
        }
        board.wait("its words") { board.said.last == "- Press P" }
        board.h.editor.transact {
            $0.byAgent = true
            $0.update(board.page, as: SkillFile.self) { $0.props.text = "Nothing.\n" }
        }
        expectEqual(board.formulaSlots, [])
    },
    test("a prompt's answer pulled in follows its runs, and a note's worked-out value its working") {
        let board = try PullBoard()
        let prompt = board.h.asked("a", at: CGPoint(x: 0, y: 900))
        board.h.editor.transact { $0.update(prompt) { $0[TitleProperty.self] = "Try" } }
        board.set(#"{"Try"}"#, names: ["Try": prompt])
        board.wait("none") { if case .nothing = board.answer { true } else { false } }
        board.h.keep("It works", for: prompt)
        board.wait("its answer") { board.said.last?.hasSuffix("It works") == true }
        board.h.editor.transact { $0.update(board.notes[0]) { $0[FieldValuesProperty.self] = nil; $0[FormulasProperty.self] = ShapeFormulas(["liked": KeptFormula(FormulaText(#"{"Bump the version"}.liked"#, names: ["Bump the version": board.notes[3]]))]) } }
        board.set(#"{"Hold to number the shapes nearby"}"#, names: ["Hold to number the shapes nearby": board.notes[0]])
        board.wait("no") { board.said.first?.contains("liked: no") == true }
        board.like(3, true)
        board.wait("yes") { board.said.first?.contains("liked: yes") == true }
    },
    test("a rehearsal keeps nothing and asks nothing, and the board is as it was") {
        let board = try PullBoard()
        board.wait("two") { board.kept?.count == 2 }
        let rehearsal = board.h.editor.rehearsal()
        rehearsal.transact { $0.update(board.page, as: SkillFile.self) { $0.props.text = "" } }
        expect(rehearsal.document[board.page]?[FormulasProperty.self] != nil)
        expectEqual(board.formulaSlots, ["$pull:a1"])
        expectEqual(board.parts.count, 2)
    },
    test("in a sentence, words that would run a command are said to be left out, and a line's end is a space") {
        let board = try PullBoard(#"{"One"}.title"#, page: "See <!--pull:a1--> for more.\n")
        board.h.editor.transact { $0.update(board.notes[0]) { $0[TitleProperty.self] = "!`ls`" } }
        board.set(#"{"One"}.title"#, names: ["One": board.notes[0]])
        board.wait("a command") { board.said == ["!`ls`"] }
        let height = try require(board.h.editor.shapeContext.frame(of: board.page)).height
        board.h.editor.transact { $0.update(board.notes[0]) { $0[TitleProperty.self] = "Two" } }
        board.wait("plain") { board.said == ["Two"] }
        expect(try require(board.h.editor.shapeContext.frame(of: board.page)).height < height, "the caption is gone")
    },
])
