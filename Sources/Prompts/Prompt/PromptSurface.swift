import AppKit
import Canvas

/// What a prompt's words are typed on: its card on the board, or its full page.
@MainActor
protocol PromptSurface: AnyObject {
    var shapeID: ShapeID { get }
    var shape: ShapeRecord<PromptCard>? { get }
    /// The turn whose words they are; nil for those being written.
    var turn: PartID? { get }
    /// Where typing was asked for, in world units, and with how many clicks; nil where it wasn't by a press.
    var startPoint: CGPoint? { get }
    var startClickCount: Int { get }
    var frame: CGRect? { get }
    var isReadOnly: Bool { get }
    func service<S: EditorService>(_ type: S.Type) -> S?
    func update(_ change: (inout any PromptAsking) -> Void)
    /// Escape: the typing is over, and a turn's words are as they were asked.
    func end()
    func showCaret(_ rect: CGRect, in view: NSView)
    /// Tab, or ⇧Tab, out of the words.
    func walkedPast(forward: Bool)
    /// ⌘⏎.
    func run()
    /// ⇧↩, which adds another prompt beside this one where that's seen: whether it did.
    func addBeside() -> Bool
}

extension PromptSurface {
    /// The words, and what's in their blanks.
    var asked: (any PromptAsking)? { shape?.props.asked(at: turn) }
}

/// The card on the board.
final class CardPromptSurface: PromptSurface {
    private let context: EditContext<PromptCard>
    private weak var picks: PromptPicks?
    let turn: PartID?

    init(_ context: EditContext<PromptCard>, turn: PartID?) {
        self.context = context
        self.turn = turn
        picks = context.service(PromptPicks.self)
    }

    var shapeID: ShapeID { context.shapeID }
    var shape: ShapeRecord<PromptCard>? { context.shape }
    var startPoint: CGPoint? { context.startPoint }
    var startClickCount: Int { context.startClickCount }
    var frame: CGRect? { context.frame }
    var isReadOnly: Bool { false }
    func service<S: EditorService>(_ type: S.Type) -> S? { context.service(type) }
    func update(_ change: (inout any PromptAsking) -> Void) { context.update { $0.ask(at: turn, change) } }

    func end() {
        let id = shapeID, state = context.service(PromptState.self)
        if let turn, context.shape?.props.edit(of: turn) != nil { context.update { $0.edits.removeAll { $0.id == turn } } }
        context.end()
        state?.close()
        state?.goBack(to: id)
    }
    func showCaret(_ rect: CGRect, in _: NSView) { context.keepInView(rect) }

    func walkedPast(forward: Bool) {
        let id = shapeID, picks = picks, turn = turn, state = context.service(PromptState.self)
        context.end()
        // Back from the words is the card, as Escape: the rows are after them.
        if forward { picks?.focusFirstRow(of: id, at: turn) } else { state?.goBack(to: id) }
    }

    func run() {
        let id = shapeID, picks = picks
        context.end()
        picks?.run(id)
    }

    func addBeside() -> Bool { picks?.addBeside(shapeID) == true }
}
