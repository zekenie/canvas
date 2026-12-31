import AppKit
import Canvas
import Geometry
import Selection

/// Words outside a card, over the board: what a drag will do ("Becomes trailers.md"), and a small question about a card. In view points, so they're
/// read at any zoom, and nothing of the board is moved by them. A caption is a plugin's to take back once the drag is over; a question stays
/// while its card has it.
@MainActor
public final class CardNotes {
    public enum Place: Hashable {
        case under(ShapeID)
        case over(ShapeID)
        /// Beside the pointer, there in world units.
        case pointer(CGPoint)
    }

    /// A choice of a question, as the pointer has it.
    struct Button: Hashable, Sendable {
        let shape: ShapeID
        let choice: CardNotice.Choice.ID
    }

    private struct Question {
        let notice: CardNotice
        let choose: @MainActor (CardNotice.Choice.ID) -> Void
    }

    private unowned let editor: CanvasEditor
    private(set) var caption: (words: String, place: Place)?
    private var questions: [ShapeID: Question] = [:]

    init(editor: CanvasEditor) { self.editor = editor }

    /// Says what a drag will do, or why it won't; nil once it's over. One at a time: there's one drag.
    public func say(_ words: String?, at place: Place) {
        caption = words.map { ($0, place) }
        editor.setNeedsDisplay()
    }

    /// Asks something under a card; nil once it's answered. `choose` is given the choice that's pressed.
    public func ask(_ notice: CardNotice?, under shape: ShapeID, choose: @escaping @MainActor (CardNotice.Choice.ID) -> Void = { _ in }) {
        questions[shape] = notice.map { Question(notice: $0, choose: choose) }
        editor.setNeedsDisplay()
        editor.canvasButtonsDidChange()
    }

    public func question(under shape: ShapeID) -> CardNotice? { questions[shape]?.notice }

    // MARK: Where they are

    /// What's drawn, and where its corner is, in view points: the questions, then the caption over them.
    public func drawn() -> [(piece: CardPiece, corner: CGPoint)] {
        let asked = questions.keys.sorted { $0.rawValue < $1.rawValue }.compactMap { self.asked(under: $0) }
        guard let caption, let said = placed(.caption(caption.words), caption.place) else { return asked }
        return asked + [said]
    }

    /// The choices of a card's question, in view points.
    func presses(under shape: ShapeID) -> [CardPress] { asked(under: shape).map { $0.piece.presses(at: $0.corner) } ?? [] }

    func button(atViewPoint point: CGPoint) -> Button? {
        for shape in questions.keys {
            if let press = presses(under: shape).last(where: { $0.rect.contains(point) }), let choice = press.id as? CardNotice.Choice.ID { return Button(shape: shape, choice: choice) }
        }
        return nil
    }

    func press(_ button: Button) { questions[button.shape]?.choose(button.choice) }

    private func asked(under shape: ShapeID) -> (piece: CardPiece, corner: CGPoint)? {
        guard let question = questions[shape] else { return nil }
        return placed(.question(question.notice) { [weak self] choice, _ in self?.press(Button(shape: shape, choice: choice)) }, .under(shape))
    }

    /// Nil where its card isn't on the board shown.
    private func placed(_ piece: CardPiece, _ place: Place) -> (piece: CardPiece, corner: CGPoint)? {
        func card(_ id: ShapeID) -> CGRect? { editor.document[id].flatMap { editor.shapeContext.frame(of: $0) }.map(editor.camera.toView) }
        switch place {
        case .under(let id): return card(id).map { (piece, CGPoint(x: $0.minX.rounded(), y: ($0.maxY + PromptStyle.noteGap).rounded())) }
        case .over(let id): return card(id).map { (piece, CGPoint(x: $0.minX.rounded(), y: ($0.minY - PromptStyle.noteGap - piece.size.height).rounded())) }
        case .pointer(let point):
            let point = editor.camera.toView(point)
            return (piece, CGPoint(x: (point.x + PromptStyle.pointerGap.width).rounded(), y: (point.y + PromptStyle.pointerGap.height).rounded()))
        }
    }
}

extension CardNotes: EditorService {}

private struct CardNotesOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        guard let notes = context.editor.cardNotes else { return }
        for (piece, corner) in notes.drawn() { piece.draw(at: corner) }
    }
}

extension CanvasEditor {
    public var cardNotes: CardNotes? { service(CardNotes.self) }
}

extension PluginRegistrar {
    /// Captions beside what's dragged, and questions under the kit's cards, their choices pressed with the pointer and the keys.
    mutating func cardNotes() {
        service { CardNotes(editor: $0) }
        overlay(CardNotesOverlay())
        canvasButtons(at: { editor, point in editor.cardNotes?.button(atViewPoint: point) }, click: { button, editor in editor.cardNotes?.press(button) })
        questions(under: Skill.self)
        questions(under: SkillFile.self)
        questions(under: PromptCard.self)
    }

    private mutating func questions<P: ShapeProps>(under _: P.Type) {
        shapeParts(on: P.self, order: 1, named: "question") { editor, shape in
            (editor.cardNotes?.presses(under: shape.id) ?? []).map { press in
                ShapePart(id: press.id, title: press.title, role: press.role, rect: editor.camera.toWorld(press.rect), press: press.press)
            }
        }
    }
}
