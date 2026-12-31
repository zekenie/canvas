import AppKit
import Canvas

/// An answer typed in on its prompt's page, where it's read: all of it, unfolded.
final class PageAnswerSurface: AnswerSurface {
    /// The width it's set at, its margins among it.
    var width: CGFloat
    private var editing: PageEditing?
    /// Whether it stands on Before's side of the talk.
    var isBefore = false
    /// The typing is over, though the view may be there for a moment after.
    var isOver = false
    var left: (@MainActor () -> Void)?
    var walked: (@MainActor (_ forward: Bool) -> Void)?
    /// ⌘⏎.
    var ran: (@MainActor () -> Void)?

    init(_ answer: AnswerPlace, width: CGFloat, isQuiet: Bool, in editor: CanvasEditor) {
        self.width = width
        super.init(answer, in: editor)
        self.isQuiet = isQuiet
    }

    override var isLive: Bool { !isOver && shape != nil }

    /// Typing is a step until the keys leave the words.
    override func transact(_ body: (inout Transaction) -> Void) {
        guard let editor else { return }
        editor.transact(ThreadStyle.editAnswer, coalescing: answer, body)
        editor.undoHistory.finishing(answer) { [weak self, weak editor] in
            guard let self, let editor, isOver else { return }
            settle { body in editor.transact { body(&$0) } }
            leave()
        }
    }

    override func end() { left?() }
    override func commit() { ran?() }
    override func showCaret(_ rect: CGRect, in view: NSView) { view.scrollToVisible(rect.insetBy(dx: 0, dy: -PageStyle.lineHeight)) }
    override func sheet(of shape: ShapeRecord<SkillFile>) -> PageSheet { PageSheet(whole: shape.props.text, width: width, editing: editing) }
    override func say(_ editing: PageEditing) { self.editing = editing }

    override func walkedPast(forward: Bool) -> Bool {
        walked?(forward)
        return true
    }
}
