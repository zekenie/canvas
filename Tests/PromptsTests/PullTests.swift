import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Mentions
import Formulas
import Geometry
import LanguageModels
import FormulaWords
import Prompts
import Selection
import TestKit
import TextEditing
import Titles
import Types

/// The kit's notes, which here can be types too, as the product's can.
private struct TypedMemosPlugin: CanvasPlugin {
    let id: PluginID = "memos"
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(MemoDefinition()) { memo in
            memo.title()
            memo.mentionable()
            memo.typeable()
            memo.typeWords(\.text, drawnIn: { _, _ in nil })
            memo.canBeType()
            memo.textCard(words: { $0.props.text }, make: { Memo(frame: $0, text: $1) }, write: { $0.props.text = $1 })
            memo.makesTextCardsByDefault()
        }
    }
}

/// The kit's harness with what a formula over types takes besides.
@MainActor func pullHarness(_ model: ScriptedLanguageModel = ScriptedLanguageModel()) throws -> EditorHarness {
    let h = try EditorHarness(plugins: pullPlugins(promptPlugins(), model))
    h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
    h.editor.turn(PromptKit.self, on: true)
    h.editor.undoHistory.seal()
    return h
}

@MainActor func pullPlugins(_ base: [any CanvasPlugin], _ model: ScriptedLanguageModel = ScriptedLanguageModel()) -> [any CanvasPlugin] {
    var plugins = base
    plugins[plugins.firstIndex { $0 is LanguageModelsPlugin } ?? 0] = LanguageModelsPlugin(model: model)
    let formulas = plugins.firstIndex { $0 is FormulasPlugin } ?? plugins.count
    plugins.insert(contentsOf: [TitleQueriesPlugin(), TypeQueriesPlugin()] as [any CanvasPlugin], at: formulas)
    plugins.insert(TypeFormulasPlugin(), at: formulas + 3)
    plugins.append(FormulaWordsPlugin(prompt: "WRITE A FORMULA"))
    plugins[plugins.firstIndex { $0 is MemosPlugin } ?? 0] = TypedMemosPlugin()
    return plugins
}

/// A board with a `Commit` type, four commits of which two are liked, and a page that pulls.
@MainActor struct PullBoard {
    let h: EditorHarness
    let skill: ShapeID
    let page: ShapeID
    var notes: [ShapeID] = []

    static let liked = #"{:is-a("Commit")}[liked].title"#

    init(_ formula: String = PullBoard.liked, page text: String = "# Good ones\n\n<!--pull:a1-->\n", model: ScriptedLanguageModel = ScriptedLanguageModel()) throws {
        h = try pullHarness(model)
        let type = h.memo("", "Commit", at: CGPoint(x: 600, y: 0))
        h.editor.transact { $0.update(type) { $0[TypeSchemaProperty.self] = SchemaText(#"{"type": "object", "properties": {"liked": {"type": "boolean"}}}"#) } }
        for (index, title) in ["Hold to number the shapes nearby", "Press X to keep the highlights on", "Fix the minimap", "Bump the version"].enumerated() {
            let note = h.memo("", title, at: CGPoint(x: 600, y: 140 + CGFloat(index) * 130))
            h.editor.transact { $0.update(note) { $0[IsAProperty.self] = [TypeLink(type)]; $0[FieldValuesProperty.self] = FieldValues(["liked": .bool(index < 2)]) } }
            notes.append(note)
        }
        skill = h.skill("examples", at: CGRect(x: 0, y: 0, width: 520, height: 500))
        page = h.file("examples.md", text, in: skill, at: CGPoint(x: 24, y: 40))
        h.editor.transact { $0.update(page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(formula))]) } }
        h.editor.undoHistory.seal()
    }

    var answer: PullAnswer? { h.editor.promptBoard?.answer(to: "a1", on: page) }
    var said: [String] { answer?.lines.map(\.text) ?? [] }
    var kept: [String]? { h.editor.file[PulledLinesProperty.self]["a1", on: page]?.map(\.text) }
    var text: String { h.page(page)?.props.text ?? "" }
    /// Sets the page's one formula.
    func set(_ formula: String, names: [String: ShapeID] = [:]) {
        h.editor.transact { $0.update(page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(formula, names: names))]) } }
    }
    func like(_ note: Int, _ isLiked: Bool) {
        h.editor.transact { $0.update(notes[note]) { $0[FieldValuesProperty.self] = FieldValues(["liked": .bool(isLiked)]) } }
    }
    /// The page's pulled lines as the keys walk them.
    var parts: [ShapePart] { h.editor.shapeParts(of: page).filter { $0.id.base is PulledRow } }
    /// The keys on the page's `index`th pulled line.
    func focus(_ index: Int) throws {
        expect(h.editor.focusPart(try require(parts.dropFirst(index).first).id, of: page))
    }
    var formulaSlots: [String] { h.editor.document[page]?[FormulasProperty.self].map { $0.bySlot.keys.sorted() } ?? [] }

    /// Runs what's scheduled and what formulas work out until `done`.
    func wait(_ what: String, file: StaticString = #fileID, line: UInt = #line, for done: () -> Bool) {
        spinRunLoop(until: {
            h.scheduler.advance(by: .milliseconds(200))
            return h.editor.formulas?.isBusy != true && done()
        }, timeout: 20)
        expect(done(), "\(what): \(String(describing: answer))", file: file, line: line)
    }
}

@MainActor let pullTests = Suite("Pulled lines", [
    test("what the formula finds is a line each, and each says its note") { try pulled0() },
    test("a note's change is a line's, and the lines are kept as they rest with no step of undo") { try pulled1() },
    test("a whole note comes in with no `.title`, and a count sits in a sentence") { try pulled2() },
    test("nothing found says so quietly, and a mistake keeps the last lines") { try pulled3() },
    test("a page can't pull from itself") { try pulled4() },
    test("a marker taken out takes its formula along, and undo brings both back") { try pulled5() },
    test("copied to another page it has a formula of its own, and outside it's the lines") { try pulled6() },
    test("Keep as Text leaves typed lines and no formula, one step") { try pulled7() },
    test("a card that joins the answer is marked new until the page's card is clicked, and a changed formula marks none") { try pulledJoins() },
    test("Remove takes the lines and the formula") { try pulled8() },
    test("lines that come of themselves make their room: the skill grows, what's under goes down, with no step of undo") { try pulledRoom() },
    test("keys alone: a line is a part, ⌘↓ goes to its note, Return opens the formula") { try pulled9() },
    test("`=` lists what fits with how much it brings, and Return puts it in, one step") { try pulled10() },
    test("`= ` is a plain equals sign, and Escape leaves the words") { try pulled11() },
    test("words are worked out while typing goes on, and their formula takes their place") { try pulledFromWords() },
    test("words that can't be a formula stay, with what's missing under them") { try pulledFailed() },
    test("a line that would run a command is said to be left out") { try pulledCommand() },
    test("past eight lines the card says how many more, and all of them are kept") { try pulledMany() },
    test("two pages that would pull each other: one is a mistake") { try pulledLoop() },
    test("a line pointed at lights its note, and the menu on it has what can be done") { try pulledPointed() },
    test("pictures of each state") { try pulledShots() },
])

@MainActor private func pulled0() throws {
    let board = try PullBoard()
    board.wait("two lines") { board.said.count == 2 }
    expectEqual(board.said, ["- Hold to number the shapes nearby", "- Press X to keep the highlights on"])
    board.wait("their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
}

@MainActor private func pulledRoom() throws {
    let board = try PullBoard(), editor = board.h.editor
    let under = board.h.file("under.md", "x\n", in: board.skill, at: CGPoint(x: 24, y: 200))
    board.wait("two lines") { board.said.count == 2 }
    @MainActor func frame(_ id: ShapeID) -> CGRect { editor.shapeContext.frame(of: id) ?? .zero }
    editor.transact { $0.moveBox(under, to: CGPoint(x: 24, y: frame(board.page).maxY + 30)) }
    editor.transact { $0.update(board.skill, as: Skill.self) { $0.props.frame.size.height = frame(under).maxY + 60 } }
    board.h.wait(1)
    let before = (skill: frame(board.skill), under: frame(under), page: frame(board.page))
    editor.transact("Like") { transaction in
        for index in 2..<4 { transaction.update(board.notes[index]) { $0[FieldValuesProperty.self] = FieldValues(["liked": true]) } }
    }
    board.wait("four lines, kept") { board.kept?.count == 4 }
    let grown = frame(board.page).height - before.page.height
    expect(grown > 20)
    expect(frame(under).minY >= before.under.minY + grown, "\(before.under) to \(frame(under))")
    expect(frame(board.skill).height >= before.skill.height + grown)
    expectEqual(editor.undoHistory.undoName, "Like")
    editor.undo()
    board.wait("two again") { board.kept?.count == 2 }
}

@MainActor private func pulled1() throws {
    let board = try PullBoard()
    board.wait("kept") { board.kept?.count == 2 }
    let steps = board.h.editor.undoHistory.canUndo
    board.h.editor.transact("Rename") { $0.update(board.notes[1]) { $0[TitleProperty.self] = "Press P" } }
    board.wait("the new words kept") { board.kept?.last == "- Press P" }
    expect(board.h.editor.undoHistory.canUndo == steps)
    board.h.editor.undo()
    board.wait("undone with the rename alone") { board.said.last == "- Press X to keep the highlights on" }
}

@MainActor private func pulled2() throws {
    let whole = try PullBoard(#"{:is-a("Commit")}[liked]"#)
    whole.wait("cards") { whole.said.count == 2 }
    // These notes say nothing but what they're valued.
    expectEqual(whole.said[0], "### Hold to number the shapes nearby\nliked: yes")
    whole.h.editor.transact { $0.update(whole.notes[1], as: Memo.self) { $0.props.text = "The owner asked." } }
    // One that says something is that, right under its title.
    whole.wait("its words") { whole.said.last == "### Press X to keep the highlights on\nThe owner asked." }
    let count = try PullBoard(#"count({:is-a("Commit")}[liked])"#, page: "We've kept <!--pull:a1--> so far.\n")
    count.wait("a count") { count.said == ["2"] }
}

@MainActor private func pulled3() throws {
    let board = try PullBoard()
    board.wait("kept") { board.kept?.count == 2 }
    board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{:is-a("Commit")}[likd].title"#))]) } }
    board.wait("a mistake") { if case .mistake = board.answer { true } else { false } }
    expectEqual(board.said.count, 2)
    for note in board.notes { board.h.editor.transact { $0.update(note) { $0[FieldValuesProperty.self] = FieldValues(["liked": .bool(false)]) } } }
    board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(PullBoard.liked))]) } }
    board.wait("nothing") { board.answer == .nothing("no liked commits") }
    board.wait("nothing kept") { board.kept == [] }
}

@MainActor private func pulled4() throws {
    let board = try PullBoard(#"{:is-a("Commit")}[liked]"#)
    board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{"examples.md"}"#, names: ["examples.md": board.page]))]) } }
    board.wait("a mistake") { board.answer == .mistake("This pulls from its own page", last: []) }
}

@MainActor private func pulled5() throws {
    let board = try PullBoard()
    board.wait("kept") { board.kept?.count == 2 }
    board.h.editor.transact("Delete") { $0.update(board.page, as: SkillFile.self) { $0.props.text = "# Good ones\n" } }
    board.wait("no formula") { board.formulaSlots.isEmpty }
    board.h.editor.undo()
    expectEqual(board.formulaSlots, ["$pull:a1"])
    expect(board.text.contains("<!--pull:a1-->"))
}

@MainActor private func pulled6() throws {
    let board = try PullBoard()
    board.wait("two lines") { board.said.count == 2 }
    let other = board.h.file("other.md", "# Other\n", in: board.skill, at: CGPoint(x: 24, y: 300))
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    var page = try TypedPage(board.h, board.page)
    var text = try page.body
    page.window.makeFirstResponder(text)
    text.selectAll(nil)
    expect(text.writeSelection(to: pasteboard, types: [.string]))
    expectEqual(pasteboard.string(forType: .string), "# Good ones\n\n- Hold to number the shapes nearby\n- Press X to keep the highlights on")
    board.h.editor.endEditing()
    page = try TypedPage(board.h, other)
    text = try page.body
    page.window.makeFirstResponder(text)
    try page.caret(after: "# Other")
    page.press(#selector(NSResponder.insertNewline(_:)))
    expect(text.readSelection(from: pasteboard, type: .string))
    board.h.editor.endEditing()
    expect(board.h.page(other)?.props.text.contains("<!--pull:a1-->") == true, board.h.page(other)?.props.text ?? "")
    expect(board.h.editor.document[other]?[FormulasProperty.self]?["$pull:a1"] != nil)
    expectEqual(board.formulaSlots, ["$pull:a1"])
}

@MainActor private func pulled7() throws {
    let board = try PullBoard()
    board.wait("two lines") { board.said.count == 2 }
    board.h.editor.undoHistory.seal()
    try board.focus(0)
    expect(board.h.editor.perform("keepPullAsText", on: [board.page]))
    expectEqual(board.text, "# Good ones\n\n- Hold to number the shapes nearby\n- Press X to keep the highlights on\n")
    expectEqual(board.formulaSlots, [])
    board.h.editor.undo()
    expect(board.text.contains("<!--pull:a1-->"))
    expectEqual(board.formulaSlots, ["$pull:a1"])
}

@MainActor private func pulled8() throws {
    let board = try PullBoard()
    board.wait("two lines") { board.said.count == 2 }
    try board.focus(1)
    expect(board.h.editor.perform("removePull", on: [board.page]))
    expectEqual(board.text, "# Good ones\n\n")
    expectEqual(board.formulaSlots, [])
}

@MainActor private func pulled9() throws {
    let board = try PullBoard()
    board.wait("their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
    var opened: [FormulaOpening] = []
    board.h.editor.formulaLight?.opens = { opened.append($0); return true }
    board.h.editor.goTo([board.page])
    let parts = board.h.editor.shapeParts(of: board.page)
    let lines = parts.filter { $0.title.hasPrefix("- ") }
    expectEqual(lines.map(\.title), ["- Hold to number the shapes nearby", "- Press X to keep the highlights on"])
    expectEqual(lines.map(\.lights), [[board.notes[0]], [board.notes[1]]])
    func walk() throws {
        for _ in 0...parts.count where board.h.editor.focusedPart?.title != lines[1].title { board.h.key(.optionTab) }
        expectEqual(board.h.editor.focusedPart?.title, lines[1].title)
    }
    try walk()
    board.h.key(Chord("\r"))
    expectEqual(opened.map(\.cell), [FormulaCell(board.page, "$pull:a1")])
    try walk()
    board.h.key(Chord(.down, .command))
    expectEqual(board.h.editor.selectedShapeIDs, [board.notes[1]])
}

@MainActor private func pulled10() throws {
    let board = try PullBoard(page: "# Good ones\n\n")
    board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = nil } }
    board.h.editor.undoHistory.seal()
    let page = try TypedPage(board.h, board.page)
    let text = try page.body
    page.window.makeFirstResponder(text)
    text.setSelectedRange(NSRange(location: text.string.utf16.count, length: 0))
    page.type("=commits i liked")
    board.wait("a list with counts") { text.caretListWindow?.list.rows.first?.item?.detail == "2 lines" }
    expectEqual(text.caretListWindow?.list.rows.compactMap(\.item?.title), ["Commits that are liked", "All commits", "How many are liked", "= commits i liked"])
    page.press(#selector(NSResponder.insertNewline(_:)))
    expect(text.caretListWindow == nil)
    expect(board.text.hasPrefix("# Good ones\n<!--pull:"), board.text.debugDescription)
    expectEqual(board.formulaSlots.count, 1)
    board.h.editor.endEditing()
    // One step takes the pick back: the words are there again.
    board.h.editor.undo()
    expectEqual(board.text, "# Good ones\n=commits i liked\n")
    expectEqual(board.formulaSlots, [])
}

@MainActor private func pulled11() throws {
    let board = try PullBoard(page: "# Good ones\n\n")
    let page = try TypedPage(board.h, board.page)
    let text = try page.body
    page.window.makeFirstResponder(text)
    text.setSelectedRange(NSRange(location: text.string.utf16.count, length: 0))
    page.type("= liked")
    expect(text.caretListWindow == nil)
    page.type("\n=liked")
    board.wait("a list") { text.caretListWindow != nil }
    page.press(#selector(NSResponder.cancelOperation(_:)))
    expect(text.caretListWindow == nil)
    expect(board.text.contains("\n=liked"), board.text.debugDescription)
}

@MainActor private func pulledShots() throws {
    guard shotsFolder != nil else { return }
    let size = CGSize(width: 800, height: 360)
    func shot(_ board: PullBoard, _ name: String, dark: Bool = false) throws {
        try shoot(renderBitmap(board.h.editor, size: size, scale: 2, dark: dark), "pull/\(name)")
    }
    let lines = try PullBoard()
    lines.wait("lines") { lines.answer?.lines.map(\.source) == [lines.notes[0], lines.notes[1]] }
    try shot(lines, "lines")
    try shot(lines, "lines-dark", dark: true)
    let note = try require(lines.h.editor.shapeContext.frame(of: try require(lines.h.editor.document[lines.notes[1]])))
    lines.h.move(to: lines.h.view(CGPoint(x: note.midX, y: note.midY)))
    try shot(lines, "lit")
    let count = try PullBoard(#"count({:is-a("Commit")}[liked])"#, page: "We've kept <!--pull:a1--> good examples so far.\n")
    count.wait("count") { count.said == ["2"] }
    try shot(count, "one-value")
    let several = try PullBoard(page: "Like <!--pull:a1--> and so on.\n")
    several.wait("two") { several.said.count == 2 }
    try shot(several, "sentence-several")
    several.like(0, false)
    several.like(1, false)
    several.wait("none") { several.said.isEmpty }
    try shot(several, "sentence-nothing")
    let wrong = try PullBoard(#"count({:is-a("Commit")}[liked])"#, page: "We've kept <!--pull:a1--> good examples so far.\n\nAnd more.\n")
    wrong.wait("kept") { wrong.kept == ["2"] }
    wrong.set(#"count({:is-a("Commit")}[likd])"#)
    wrong.wait("a mistake") { if case .mistake = wrong.answer { true } else { false } }
    try shot(wrong, "sentence-mistake")
    let scripts = try PullBoard(#"{:is-a("Commit")}.title"#, page: "# Good ones\n\n```\n<!--pull:a1-->\n```\n")
    for (note, title) in ["🧑🏽‍💻 Ship it 🚀", "اضغط لترقيم الأشكال القريبة", "一个很长的标题，需要在卡片上换行显示，所以它会占用不止一行的空间，看看它是怎么换行的", "Supercalifragilistic_words_that_have_no_space_to_break_at_and_go_on_past_the_edge_of_it"].enumerated() {
        scripts.h.editor.transact { $0.update(scripts.notes[note]) { $0[TitleProperty.self] = title } }
    }
    scripts.wait("all") { scripts.said.last?.contains("Super") == true }
    try shot(scripts, "scripts")
    let many = try PullBoard(#"{:is-a("Commit")}.title"#)
    for index in 0..<8 {
        let note = many.h.memo("", "Pull requests keep themselves up to date \(index)", at: CGPoint(x: 850, y: CGFloat(index) * 130))
        let type = try require(many.h.editor.document[many.notes[0]]?[IsAProperty.self])
        many.h.editor.transact { $0.update(note) { $0[IsAProperty.self] = type } }
    }
    many.wait("many") { many.said.count == 12 }
    try shot(many, "many")
    let none = try PullBoard(#"{:is-a("Commit")}[liked = false & liked].title"#)
    none.wait("nothing") { if case .nothing = none.answer { true } else { false } }
    try shot(none, "nothing")
    let mistake = try PullBoard()
    mistake.wait("kept") { mistake.kept?.count == 2 }
    mistake.h.editor.transact { $0.update(mistake.page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{:is-a("Commit")}[likd].title"#))]) } }
    mistake.wait("a mistake") { if case .mistake = mistake.answer { true } else { false } }
    try shot(mistake, "mistake")
    try shot(mistake, "mistake-dark", dark: true)
    let command = try PullBoard()
    command.h.editor.transact { $0.update(command.notes[1]) { $0[TitleProperty.self] = "Clean up !`rm -rf build`" } }
    command.wait("a command") { command.said.last?.contains("rm") == true }
    try shot(command, "command")
    let changed = try PullBoard()
    changed.wait("kept") { changed.kept?.count == 2 }
    changed.h.editor.promptBoard?.say(CardNotice("Changed in the folder", choices: [.init("formula", "Keep Formula"), .init("text", "Keep Text")],
                                                 pull: PullChange("a1", lines: ["- Hold to number the shapes nearby", "- Add a shortcut to pin highlights"], changed: [1])),
                                      of: changed.page)
    try shot(changed, "changed")
    // Typing: the list, the box, reading and what's missing.
    let typing = try PullBoard(page: "# Good ones\n\n")
    typing.h.editor.transact { $0.update(typing.page) { $0[FormulasProperty.self] = nil } }
    let page = try TypedPage(typing.h, typing.page)
    page.window.appearance = NSAppearance(named: .aqua)
    let text = try page.body
    page.window.makeFirstResponder(text)
    text.setSelectedRange(NSRange(location: text.string.utf16.count, length: 0))
    page.type("=commits i liked")
    typing.wait("a list") { text.caretListWindow?.list.rows.first?.item?.detail != nil }
    func typed(_ name: String) throws { try shootTyped(typing, page, name, size) }
    try typed("pull/typing")
    if let list = text.caretListWindow?.contentView, let rep = list.bitmapImageRepForCachingDisplay(in: list.bounds) {
        list.cacheDisplay(in: list.bounds, to: rep)
        try shoot(rep, "pull/list")
    }
    for (name, model) in [("reading", ScriptedLanguageModel(answers: [PullBoard.liked])), ("cannot", ScriptedLanguageModel(answers: ["CANNOT: Nothing here has a day."]))] {
        model.holdsAnswers = name == "reading"
        let (board, page, _) = try askedPage("the ones from Tuesday", of: model)
        if name == "cannot" { board.wait("said") { board.h.editor.promptBoard?.reading(of: board.page).remarks.isEmpty == false } }
        try shootTyped(board, page, "pull/" + name, size)
        model.release()
    }
}

/// A page with `=words` typed at its end and the row that asks for them picked.
@MainActor func askedPage(_ words: String, of model: ScriptedLanguageModel, page source: String = "# Good ones\n\n") throws -> (PullBoard, TypedPage, PageTextView) {
    let board = try PullBoard(page: source, model: model)
    board.h.editor.transact { $0.update(board.page) { $0[FormulasProperty.self] = nil } }
    let page = try TypedPage(board.h, board.page)
    let text = try page.body
    page.window.appearance = NSAppearance(named: .aqua)
    page.window.makeFirstResponder(text)
    text.setSelectedRange(NSRange(location: text.string.utf16.count, length: 0))
    page.type("=" + words)
    let list = try require(text.caretListWindow?.list)
    let row = try require(list.rows.firstIndex { $0.item?.title == "= " + words })
    list.highlight(row: row)
    page.press(#selector(NSResponder.insertNewline(_:)))
    return (board, page, text)
}

@MainActor private func pulledFromWords() throws {
    let model = ScriptedLanguageModel(answers: [PullBoard.liked])
    model.holdsAnswers = true
    let (board, page, _) = try askedPage("the good ones", of: model)
    spinRunLoop(until: { model.waiting == 1 }, timeout: 20)
    page.type("\nand on")
    expect(board.text.contains("=the good ones\nand on"), board.text.debugDescription)
    model.release()
    board.wait("landed") { board.text.contains("<!--pull:") }
    expect(!board.text.contains("=the good ones") && board.text.contains("and on"), board.text.debugDescription)
    expectEqual(board.formulaSlots.count, 1)
}

@MainActor private func pulledFailed() throws {
    let (board, _, _) = try askedPage("the ones from Tuesday", of: ScriptedLanguageModel(answers: ["CANNOT: Nothing here has a day."]))
    board.wait("said") { board.h.editor.promptBoard?.reading(of: board.page).remarks.isEmpty == false }
    expectEqual(board.h.editor.promptBoard?.reading(of: board.page).remarks ?? [:], ["=the ones from Tuesday": "Nothing here has a day."])
    expect(board.text.contains("=the ones from Tuesday"), board.text.debugDescription)
    expectEqual(board.formulaSlots, [])
}

/// The board with the page's views over it. Its box is drawn where the views stand: moved to the harness's own window to be drawn, the list
/// would close and take it.
@MainActor private func shootTyped(_ board: PullBoard, _ page: TypedPage, _ name: String, _ size: CGSize) throws {
    let host = try require(page.window.contentView)
    let over = try require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: over)
    let frame = page.editing.view.frame
    let picture = renderBitmap(board.h.editor, size: size, scale: 2, editing: page.editing)
    host.addSubview(page.editing.view)
    page.editing.view.frame = frame
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
    over.draw(in: CGRect(x: 0, y: size.height * 2 - host.bounds.height * 2, width: host.bounds.width * 2, height: host.bounds.height * 2), from: .zero,
              operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
    try shoot(picture, name)
}

@MainActor private func pulledCommand() throws {
    let board = try PullBoard()
    board.h.editor.transact { $0.update(board.notes[1]) { $0[TitleProperty.self] = "Clean up !`rm -rf build`" } }
    board.wait("a command") { board.said.last == "- Clean up !`rm -rf build`" }
    expect(board.h.editor.shapeParts(of: board.page).contains { $0.title == "- Clean up !`rm -rf build`" })
}

@MainActor private func pulledMany() throws {
    let board = try PullBoard(#"{:is-a("Commit")}.title"#)
    let type = try require(board.h.editor.document[board.notes[0]]?[IsAProperty.self])
    for index in 0..<8 {
        let note = board.h.memo("", "More \(index)", at: CGPoint(x: 850, y: CGFloat(index) * 130))
        board.h.editor.transact { $0.update(note) { $0[IsAProperty.self] = type } }
    }
    board.wait("all kept") { board.kept?.count == 12 }
    expectEqual(board.h.editor.shapeParts(of: board.page).filter { $0.title.hasPrefix("- ") }.count, 8)
}

@MainActor private func pulledLoop() throws {
    let board = try PullBoard()
    let other = board.h.file("other.md", "<!--pull:b2-->\n", in: board.skill, at: CGPoint(x: 24, y: 300))
    func pull(_ pull: String, of page: ShapeID, from: String, _ source: ShapeID) {
        board.h.editor.transact { $0.update(page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:" + pull: KeptFormula(FormulaText("{\"\(from)\"}", names: [from: source]))]) } }
    }
    pull("b2", of: other, from: "examples.md", board.page)
    pull("a1", of: board.page, from: "other.md", other)
    board.wait("both mistakes") {
        board.answer == .mistake("other.md pulls from this page", last: [])
            && board.h.editor.promptBoard?.answer(to: "b2", on: other) == .mistake("examples.md pulls from this page", last: [])
    }
}

@MainActor private func pulledPointed() throws {
    let board = try PullBoard()
    board.wait("their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
    let line = try require(board.h.editor.shapeParts(of: board.page).first { $0.title.hasPrefix("- Press X") })
    let rect = try require(line.rect)
    board.h.move(to: board.h.view(CGPoint(x: rect.midX, y: rect.midY)))
    expect(board.h.editor.hoveredShapes.contains(board.notes[1]), "\(board.h.editor.hoveredShapes)")
    let titles = try require(board.h.secondaryClick(at: board.h.view(CGPoint(x: rect.midX, y: rect.midY)))).items.map(\.title)
    for title in ["Edit Formula", "Go to Note", "Keep as Text", "Remove"] { expect(titles.contains(title), "\(titles)") }
}

@MainActor private func pulledJoins() throws {
    let board = try PullBoard()
    board.wait("two lines and their notes") { board.answer?.lines.map(\.source) == [board.notes[0], board.notes[1]] }
    func joined() -> Set<ShapeID> { board.h.editor.promptBoard?.joined(board.page) ?? [] }
    expectEqual(joined(), [], "what a board opens with is no news")
    board.like(2, true)
    board.wait("a third, marked") { board.said.count == 3 && joined() == [board.notes[2]] }
    board.h.editor.selection = board.page
    board.wait("clicked") { joined().isEmpty }
    board.h.editor.selection = nil
    board.like(0, false)
    board.wait("one leaves") { board.answer?.lines.map(\.source) == [board.notes[1], board.notes[2]] }
    expectEqual(joined(), [], "a card leaving makes no other news")
    board.set(#"{:is-a("Commit")}[liked]"#)
    board.wait("whole notes") { board.said.first?.hasPrefix("### ") == true }
    expectEqual(joined(), [], "another question, not another card")
}
