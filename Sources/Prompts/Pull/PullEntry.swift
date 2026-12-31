import AppKit
import Canvas
import Formulas
import FormulaWords

/// How pulls are put into pages and what they're drawn as: what a page's parts ask of this one, set on their hooks, and the words
/// being worked out into formulas.
@MainActor
final class PullEntry {
    unowned let editor: CanvasEditor
    let kit: KitID
    /// The words being worked out, and those that couldn't be, while they're typed beside.
    private var questions: [PullQuestion] = []
    /// What each note and frame is titled, to tell when one is named, and the names still being typed.
    var titles: [ShapeID: String?] = [:]
    var naming: [ShapeID: ScheduledTask] = [:]
    /// The pages and prompts that were typed in as a note was named, and which notes.
    var waiting: [ShapeID: Set<ShapeID>] = [:]
    /// What the agent's step under way has named and written.
    var agentNamed: Set<ShapeID> = [], agentWrote: Set<ShapeID> = []

    init(editor: CanvasEditor, kit: KitID) {
        self.editor = editor
        self.kit = kit
        guard let hooks = editor.service(PageHooks.self), let looks = editor.service(PageLooks.self) else { return }
        hooks.lists[.pull] = { [weak self] textView, location in
            guard let self else { return nil }
            let list = PullList(self, over: textView, at: NSRange(location: location, length: 1))
            // The `=` is in the text already, and no change follows it.
            self.editor.onceSettled { [weak textView] in textView.flatMap { list.read($0) } }
            return list
        }
        hooks.lists[.note] = { [weak self] textView, location in
            guard let self, self.editor.isOn(self.kit) else { return nil }
            let list = NoteList(NoteChoices(self.editor, from: textView.page), at: location, in: textView) { [weak self] row, range, textView in
                self?.picked(row, over: range, in: textView)
            }
            self.editor.onceSettled { [weak textView] in textView.flatMap { list.read($0) } }
            return list
        }
        hooks.typedName = { [weak self] textView, end in self?.typedName(textView, end: end) }
        hooks.useNote = { [weak self] note, name, range, textView in self?.use(note, named: name, over: range, in: textView) }
        // The hooks are the editor's own, so what they hold of it is unowned, or a closed file's editor would stay.
        hooks.pressBlock = { [unowned editor] marker, page, clicks in editor.pressPull(marker, of: page, clicks: clicks) }
        hooks.escapes = { [weak self] textView in self?.escape(textView) ?? false }
        hooks.menuItems.append { [unowned editor] textView in editor.pullItems(in: textView) }
        hooks.copies = { [weak self] source, page, pasteboard in self?.copy(source, of: page, to: pasteboard) }
        hooks.pastes = { [weak self] pasteboard, textView in self?.paste(from: pasteboard, into: textView) ?? false }
        let owner = UUID()
        looks.block = { [unowned editor] marker, record, reading, width in
            let rows = PulledRows(marker, of: record, reading: reading, width: width), id = record.id
            return rows.block(marker.id, editor: editor, owner: owner, page: id)
        }
        readTitles()
    }

    // MARK: Putting one in

    /// The words as a formula, where they read as one as they are.
    func formula(typed words: String, on page: ShapeID) -> String? {
        guard words.first == "{" || words.contains("("), let formulas = editor.formulas, let record = editor.shape(inFile: page) else { return nil }
        let typed = FormulaText(words, order: .labelsFirst), key = formulas.key(of: record)
        return key.flatMap { formulas.problem(with: typed, for: $0) } == nil ? words : nil
    }

    func newID(on page: ShapeID) -> String {
        let taken = Set(editor.shape(inFile: page)?.typed(as: SkillFile.self)?.pullMarkers.map(\.id) ?? [])
        var id: String
        repeat { id = String(format: "%04x", Int.random(in: 0...0xFFFF)) } while taken.contains(id)
        return id
    }

    func kept(_ written: FormulaText, on page: ShapeID) -> KeptFormula {
        guard let formulas = editor.formulas, let record = editor.shape(inFile: page) else { return KeptFormula(written) }
        return KeptFormula(formulas.bound(written, for: formulas.key(of: record)))
    }

    /// The marker in the words' place and the formula kept: one step.
    func insert(_ formula: FormulaText, over range: NSRange, in textView: PageTextView, step: String = "Pull Lines") {
        let page = textView.page, id = newID(on: page), kept = kept(formula, on: page)
        guard let board = editor.file.board(containing: page) else { return }
        editor.undoHistory.group(step) {
            editor.transact(on: board) { $0.setPullFormula(kept, id, of: page) }
            textView.replace(range, withSource: PullMarker.text(id))
        }
    }

    // MARK: Words

    private static let test = FormulaWordsTest(prompt: "The formula finds the lines written into a page. Give several values as a list.",
                                               fills: "lines written into a page, one per value", accepts: .several)

    /// Works the words out while typing goes on elsewhere; its formula takes their place, or what's missing is said under them.
    func ask(_ words: String, at range: NSRange, in textView: PageTextView) {
        let page = textView.page
        guard let translator = editor.formulaWords, let formulas = editor.formulas, let record = editor.shape(inFile: page),
              let key = formulas.key(of: record) else { return }
        let question = PullQuestion("=" + words, in: textView)
        questions.append(question)
        mark(question, .reading, over: textView, at: range)
        editor.promptBoard?.say(remarks: remarks(of: page), of: page)
        question.task = Task { @MainActor [weak self, weak question] in
            do throws(FormulaWordsProblem) {
                let formula = try await translator.ask(words, for: key, as: Self.test, on: page)
                if let question { self?.land(formula, for: question) }
            } catch {
                if let question { self?.fail(error, for: question) }
            }
        }
    }

    private func land(_ formula: String, for question: PullQuestion) {
        guard questions.contains(where: { $0 === question }) else { return }
        let page = question.page
        if let textView = question.textView, let range = question.mark?.range {
            // Letters still being put together would be lost.
            if textView.hasMarkedText() {
                _ = editor.scheduler.schedule(after: .milliseconds(200)) { [weak self, weak question] in if let question { self?.land(formula, for: question) } }
                return
            }
            drop(question)
            let selection = textView.selectedRange(), length = textView.string.utf16.count
            insert(FormulaText(formula, order: .labelsFirst), over: range, in: textView)
            // Typing goes on where it was.
            if selection.location > NSMaxRange(range) {
                textView.setSelectedRange(NSRange(location: selection.location + textView.string.utf16.count - length, length: selection.length))
            } else if NSMaxRange(selection) < range.location {
                textView.setSelectedRange(selection)
            }
            return
        }
        drop(question)
        // Typing ended: the words are the page's by now, if they're still there.
        guard let board = editor.file.board(containing: page), editor.canTransact, !editor.isReadOnly(inFile: page),
              let text = editor.shape(inFile: page)?.typed(as: SkillFile.self)?.props.text, let found = question.place(in: text) else { return }
        let id = newID(on: page), kept = kept(FormulaText(formula, order: .labelsFirst), on: page)
        editor.byItself {
            editor.transact(on: board, "Pull Lines") { transaction in
                transaction.update(page, as: SkillFile.self) { $0.props.text = (text as NSString).replacingCharacters(in: found, with: PullMarker.text(id)) }
                transaction.setPullFormula(kept, id, of: page)
            }
        }
    }

    private func fail(_ problem: FormulaWordsProblem, for question: PullQuestion) {
        guard problem != .cancelled, questions.contains(where: { $0 === question }) else { return }
        var why = problem.words ?? ""
        if case .cannot(let said) = problem, !said.isEmpty { why = said }
        question.why = why
        if let textView = question.textView, let range = question.mark?.range { mark(question, .failed, over: textView, at: range) }
        editor.promptBoard?.say(remarks: remarks(of: question.page), of: question.page)
    }

    /// The question is over: its box goes, and what was said under it.
    private func drop(_ question: PullQuestion) {
        question.task?.cancel()
        question.mark?.removeFromSuperview()
        questions.removeAll { $0 === question }
        editor.promptBoard?.say(remarks: remarks(of: question.page), of: question.page)
    }

    private func remarks(of page: ShapeID) -> [String: String] {
        Dictionary(questions.filter { $0.page == page && $0.why?.isEmpty == false }.map { ($0.words, $0.why ?? "") }) { $1 }
    }

    private func mark(_ question: PullQuestion, _ state: PullMark.State, over textView: PageTextView, at range: NSRange) {
        question.mark?.removeFromSuperview()
        let mark = PullMark(range, state, over: textView)
        mark.onChange = { [weak self, weak question] in if let question { self?.reopen(question) } }
        question.mark = mark
    }

    /// Words changed after they were asked about are asked about again: the list is open on them, as it was.
    private func reopen(_ question: PullQuestion) {
        guard questions.contains(where: { $0 === question }) else { return }
        let textView = question.textView, range = question.mark?.range
        drop(question)
        guard let textView, let range, textView.list == nil, textView.window?.firstResponder === textView else { return }
        let list = PullList(self, over: textView, at: range)
        textView.list = list
        list.read(textView)
    }

    /// Escape with the caret on words that are being worked out, or couldn't be, leaves them as they're typed.
    private func escape(_ textView: PageTextView) -> Bool {
        let caret = textView.selectedRange()
        guard let question = questions.first(where: { question in
            question.textView === textView && question.mark.map { caret.location >= $0.range.location && NSMaxRange(caret) <= NSMaxRange($0.range) } == true
        }) else { return false }
        drop(question)
        return true
    }

    // MARK: The pasteboard

    /// A page's own copy: the words with the formulas of their pulls.
    static let pasteboardType = NSPasteboard.PasteboardType("com.infinitecanvas.prompts.pulls")

    private struct Copied: Codable {
        var source: String
        var formulas: [String: KeptFormula]
        /// What each said, for where nothing else can say it.
        var said: [LastPull]
    }

    /// Copied outside, a pull is its lines as text.
    private func copy(_ source: String, of page: ShapeID, to pasteboard: NSPasteboard) {
        let markers = PullMarker.all(in: source)
        guard !markers.isEmpty, let record = editor.shape(inFile: page) else { return }
        let board = editor.promptBoard, formulas = record[FormulasProperty.self]
        let copied = Copied(source: source, formulas: Dictionary(markers.compactMap { marker in
            formulas?[PullMarker.slot(marker.id)].map { (marker.id, $0) }
        }) { first, _ in first }, said: editor.asCopied(record)[LastWordsProperty.self]?.pulls.filter { said in markers.contains { $0.id == said.id } } ?? [])
        pasteboard.addTypes([Self.pasteboardType], owner: nil)
        pasteboard.setData(try? JSONEncoder().encode(copied), forType: Self.pasteboardType)
        pasteboard.setString(PullMarker.replaced(in: source) { board?.answer(to: $0.id, on: page)?.lines.map(\.text) ?? [] }, forType: .string)
    }

    /// Pasted into a page, each pull is that page's own: a formula of its own, under an id of its own where the one it had is taken. One step.
    private func paste(from pasteboard: NSPasteboard, into textView: PageTextView) -> Bool {
        let page = textView.page
        guard let data = pasteboard.data(forType: Self.pasteboardType), let copied = try? JSONDecoder().decode(Copied.self, from: data),
              let board = editor.file.board(containing: page) else { return false }
        // What's typed over goes with its own.
        let left = NSMutableString(string: textView.source), selection = textView.selectedRange()
        left.deleteCharacters(in: NSRange(location: textView.source(in: NSRange(location: 0, length: selection.location)).utf16.count,
                                          length: textView.source(in: selection).utf16.count))
        var source = copied.source, taken = Set(PullMarker.all(in: left as String).map(\.id)), formulas: [String: KeptFormula] = [:], said: [String: LastPull?] = [:]
        for marker in PullMarker.all(in: copied.source) {
            guard let formula = copied.formulas[marker.id], formulas[marker.id] == nil else { continue }
            var id = marker.id
            if taken.contains(id) {
                id = newID(on: page)
                source = source.replacingOccurrences(of: PullMarker.text(marker.id), with: PullMarker.text(id))
            }
            taken.insert(id)
            formulas[id] = formula
            if var one = copied.said.first(where: { $0.id == marker.id }) {
                one.id = id
                said[id] = one
            }
        }
        editor.undoHistory.group("Paste") {
            if !formulas.isEmpty {
                editor.transact(on: board) { transaction in
                    for (id, formula) in formulas { transaction.setPullFormula(formula, id, of: page) }
                    if !said.isEmpty { transaction.keep(said, on: page) }
                }
            }
            textView.replace(textView.selectedRange(), withSource: source)
        }
        return true
    }
}

extension PullEntry: EditorService {
    func documentDidSettle(_ changes: ChangeSet, in _: CanvasEditor) {
        followNames(changes)
    }

    func editingDidEnd(_ page: ShapeID, in _: CanvasEditor) {
        finishNaming(page)
        for question in questions where question.page == page { question.leave() }
        // One still being worked out lands in the page; the rest is said, and over.
        questions.removeAll { $0.page == page && $0.why != nil }
    }
}

/// Words after a `=` that a model is asked about, and what came of it.
@MainActor
private final class PullQuestion {
    let page: ShapeID
    /// The `=` and the words, as they were asked about.
    let words: String
    private(set) weak var textView: PageTextView?
    weak var mark: PullMark?
    var task: Task<Void, Never>?
    /// Why there's no formula for them; nil until that's known.
    var why: String?
    /// The page before the words, as typing left it.
    private var before = ""

    init(_ words: String, in textView: PageTextView) {
        self.words = words
        self.textView = textView
        page = textView.page
    }

    /// Typing ended: where the words were is told by what's before them.
    func leave() {
        if let textView, let mark { before = textView.source(in: NSRange(location: 0, length: mark.range.location)) }
        mark?.removeFromSuperview()
        textView = nil
    }

    /// Where the words are in the page: the same words in two places are told apart by what they follow.
    func place(in text: String) -> NSRange? {
        let source = text as NSString, before = Array(before.utf16)
        var best: (range: NSRange, shared: Int)?, at = 0
        while true {
            let found = source.range(of: words, options: .literal, range: NSRange(at..<source.length))
            guard found.location != NSNotFound else { return best?.range }
            var shared = 0
            while shared < min(before.count, found.location), source.character(at: found.location - 1 - shared) == before[before.count - 1 - shared] { shared += 1 }
            if shared > best?.shared ?? -1 { best = (found, shared) }
            at = NSMaxRange(found)
        }
    }
}
