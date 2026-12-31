import AppKit
import Canvas

/// An answer as words that are typed in: its card and its full page each make one, and `PageEditorView` types on it as on a page. What's typed is
/// the person's, over what came (`PromptTurn.edited`). While it's still coming, or its card can't be written, it's read and copied there.
@MainActor
class AnswerSurface: PageSurface {
    let answer: AnswerPlace
    /// Weak: the view may be there for a moment after its window closed.
    private(set) weak var editor: CanvasEditor?
    /// What it said as typing began.
    private let began: String?

    init(_ answer: AnswerPlace, in editor: CanvasEditor) {
        self.answer = answer
        self.editor = editor
        began = editor.typedWords(of: answer)
    }

    // MARK: The card's, or the page's

    var startPoint: CGPoint? { nil }
    var startClickCount: Int { 0 }
    var frame: CGRect? { nil }
    var isLive: Bool { shape != nil }
    var walksPresses: Bool { false }
    /// The headings that are open.
    var open: [String] {
        get { [] }
        set {}
    }
    func transact(_: (inout Transaction) -> Void) {}
    func end() {}
    func commit() {}
    func showCaret(_: CGRect, in _: NSView) {}
    func sheet(of shape: ShapeRecord<SkillFile>) -> PageSheet { PageSheet(words: shape.props.text, width: shape.frame.width) }
    func say(_: PageEditing) {}
    func walkedPast(forward _: Bool) -> Bool { true }

    // MARK: The same on both

    var shapeID: ShapeID { answer.prompt }
    var shape: ShapeRecord<SkillFile>? { editor?.typedWords(of: answer).map { ShapeRecord(id: shapeID, SkillFile(text: $0, open: open)) } }
    var isReadOnly: Bool { editor?.canType(in: answer) != true }
    var isPage: Bool { false }
    var label = ThreadStyle.answer
    var isQuiet = false
    func service<S: EditorService>(_ type: S.Type) -> S? { editor?.service(type) }
    func press(_: PagePill, clicks _: Int) {}
    func keys(of _: CardPress) -> (below: (@MainActor () -> Void)?, remove: (@MainActor () -> Void)?) { (nil, nil) }

    func update(_ change: (inout SkillFile) -> Void) {
        guard let was = shape?.props else { return }
        var now = was
        change(&now)
        if now.open != was.open { open = now.open }
        guard !isReadOnly, !PageSheet.isSameBytes(now.text, was.text) else { return }
        write(now.text) { transact($0) }
    }

    private func write(_ text: String?, _ transact: ((inout Transaction) -> Void) -> Void) {
        let answer = answer, came = editor?.came(for: answer)
        let room = editor?.service(PromptRoom.self)
        transact {
            $0.write(text, as: answer, over: came)
            room?.include(answer.prompt, in: &$0)
        }
    }

    /// Left with nothing in it, it says what came again, or, where the file has none of that, what it said before.
    func settle(_ transact: ((inout Transaction) -> Void) -> Void) {
        guard let editor, let words = editor.typedWords(of: answer), words.allSatisfy(\.isWhitespace) else { return }
        write(editor.came(for: answer) == nil ? began : nil, transact)
    }

    /// The typing is over, as its step closes: what it pushed that the card doesn't need any more goes back in it.
    func leave() {
        editor?.service(PromptState.self)?.stopAnswering(on: shapeID)
        editor?.service(PromptRoom.self)?.make(for: shapeID, as: ThreadStyle.editAnswer)
    }
}

/// On its card.
final class CardAnswerSurface: AnswerSurface {
    private let context: EditContext<PromptCard>
    private weak var state: PromptState?
    private let run: @MainActor () -> Void

    init(_ answer: AnswerPlace, _ context: EditContext<PromptCard>, in state: PromptState, of editor: CanvasEditor, run: @escaping @MainActor () -> Void) {
        self.context = context
        self.state = state
        self.run = run
        super.init(answer, in: editor)
    }

    override var startPoint: CGPoint? { context.startPoint }
    override var startClickCount: Int { context.startClickCount }
    override var frame: CGRect? { context.frame }
    override var isLive: Bool { editor?.editingShapeID == shapeID && shape != nil }

    override var open: [String] {
        get { editor?.promptBoard?.look(of: shapeID).open[answer.turn] ?? [] }
        set { editor?.promptBoard?.look(at: shapeID) { $0.open[answer.turn] = newValue } }
    }

    /// A part of the typing's step.
    override func transact(_ body: (inout Transaction) -> Void) {
        context.transact(ThreadStyle.editAnswer, body)
        editor?.undoHistory.finishing(answer) { [weak self] in
            guard let self, let editor, editor.editingShapeID != shapeID else { return }
            settle { body in editor.transact { body(&$0) } }
            leave()
        }
    }

    override func end() {
        context.end()
        state?.goBack(to: shapeID)
    }

    /// ⌘⏎ presses the card's button.
    override func commit() {
        context.end()
        run()
    }

    override func showCaret(_ rect: CGRect, in _: NSView) { context.keepInView(rect) }

    /// The card's own, so a word typed stands where the card has it.
    override func sheet(of shape: ShapeRecord<SkillFile>) -> PageSheet {
        state?.answer(of: answer.turn, on: shapeID).map { $0.sheet.moved(down: $0.top) } ?? super.sheet(of: shape)
    }

    override func say(_ editing: PageEditing) { state?.type(in: answer, editing) }

    /// Tab leaves as Escape does: there's one thing to type in here.
    override func walkedPast(forward _: Bool) -> Bool {
        end()
        return true
    }
}

/// An answer's words typed in over where its card draws them, on the whole of the card: only what's pressed of the words is this view's, and the
/// rest of the card is pressed as it is.
final class AnswerEditor: PageEditorView {
    private let surface: AnswerSurface
    private weak var state: PromptState?

    init(_ surface: AnswerSurface, in state: PromptState) {
        self.surface = surface
        self.state = state
        super.init(surface: surface)
        state.answerEditor = self
        if let now = state.answer(of: surface.answer.turn, on: surface.shapeID) { alphaValue = now.isDim ? ThreadStyle.dimAlpha : 1 }
    }

    /// ⌘. with the keys on the answer stops a run, and the words stay open.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if hasKeyboard, event.isStop, state?.stop(shapeID) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let found = super.hitTest(point)
        guard found === self, let sheet else { return found }
        let local = superview.map { convert(point, from: $0) } ?? point
        return sheet.headings.contains { $0.rect.contains(local) } || sheet.slots.values.contains { $0.rect.contains(local) } ? self : nil
    }

    /// Whether a part of an answer is drawn here, and not by its card.
    func isOver(_ slot: PageSheet.Slot, of turn: PartID, on prompt: ShapeID) -> Bool {
        prompt == shapeID && turn == surface.answer.turn && window != nil && texts[slot] != nil
    }

    /// Its card was laid out again: the words follow, and with none to show it's over.
    func follow() {
        guard let now = state?.answer(of: surface.answer.turn, on: shapeID), now.run == surface.answer.run else {
            // Once what says so is done.
            Task { @MainActor [weak self] in self?.wordsWent() }
            return
        }
        // As faint as its card has what a turn asked anew will replace.
        alphaValue = now.isDim ? ThreadStyle.dimAlpha : 1
        readAnew()
    }

    /// Its card shows it no more, or its turn was taken away: the typing is over.
    override func wordsWent() {
        guard window != nil, state?.answerEditor === self, surface.editor?.editingShapeID == shapeID else { return }
        surface.end()
    }
}

extension CanvasEditor {
    /// Has an answer say what came again.
    func revert(_ answer: AnswerPlace) { transact(ThreadStyle.revert) { $0.write(nil, as: answer, over: nil) } }
}

extension NSEvent {
    /// ⌘.
    var isStop: Bool { keyCode == 47 && modifierFlags.intersection([.command, .shift, .option, .control]) == .command }
}
