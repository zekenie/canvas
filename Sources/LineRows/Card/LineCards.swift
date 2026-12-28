import AppKit
import Canvas

// What shows a row's card: a core card (`CanvasCard`) hung from the row, its view the card's lines, the keyboard on its first
// stop, given back to the row's line as it closes. It follows the row as commits move it (a row above added, the table moved),
// shows what the row holds now, and closes when the row goes. It holds no step: each line is the row's commit.

/// The card of a row, to the core: its shape and its row.
struct LineCardID: Hashable, Sendable {
    let shape: ShapeID
    let row: PartID
}

@MainActor
final class LineCards: LineCardShowing {
    private unowned let editor: CanvasEditor
    private weak var shown: LineFormView?
    private var shownID: LineCardID?
    /// The row's rect now, and what the card shows reloaded, for the card showing.
    private var anchorNow: (@MainActor () -> CGRect?)?
    /// Shows what the row holds now, true where its size changed.
    private var reload: (@MainActor () -> Bool)?
    /// How wide the row it hangs from was laid out when last followed.
    private var anchorWidth: CGFloat?

    init(editor: CanvasEditor) {
        self.editor = editor
    }

    func show<Model: LineModel>(_ card: LineCard<Model.Row>, of row: PartID, in session: LineSession<Model>) -> Bool {
        guard let anchor = session.worldRect(of: row), let view = LineForm(card: card, style: session.model.style, host: LineCardHost(session, row: row), look: LineCards.look) else { return false }
        view.headerDidChange = { [weak self] header in self?.editor.setCardLabel(LineCardStyle.label(header.name)) }
        let id = LineCardID(shape: session.id, row: row)
        let made = CanvasCard(id: id, about: session.id, anchor: anchor, view: view, firstResponder: view.firstResponderStop,
                              returnsKeyboardTo: session.field, accessibilityLabel: LineCardStyle.label(card.header.name),
                              size: { [weak view, weak session] room in
                                  guard let view else { return .zero }
                                  return Self.size(of: view, over: row, in: room, from: session)
                              },
                              didClose: { [weak self, weak view] _ in self?.closed(view) })
        shown = view
        shownID = id
        anchorWidth = anchor.width
        anchorNow = { [weak session] in session?.worldRect(of: row) }
        reload = { [weak view] in view?.reload() ?? false }
        guard editor.showCard(made) else {
            forget()
            return false
        }
        return true
    }

    /// The lines under the header that names the row, every one of them.
    static let look = LineFormLook(padding: LineCardStyle.padding, top: LineCardStyle.padding + LineCardStyle.headerHeight + LineCardStyle.headerGap,
                                   showsHeader: true, lineHeight: LineCardStyle.lineHeight, labelWidth: LineCardStyle.labelWidth, folds: false,
                                   bandInset: LineCardStyle.bandInset, lead: nil)

    /// How large the card wants to be in `room`, view points: the kind's width, and never narrower than the row it hangs from as the
    /// shape is laid out now (a table laid out wider while a long line is typed), so no words of the row peek out beside it. A line's
    /// words are whole where they fit: wider for the longest one (a relations line names its endpoint last, where a cut falls), up to
    /// `widthMost` and the room; past that it is cut at its end.
    private static func size<Model: LineModel>(of view: LineForm<Model.Row>, over row: PartID, in room: CGSize, from session: LineSession<Model>?) -> CGSize {
        // The editing view is the shape's world laid over the canvas: its frame over its bounds is the zoom.
        let zoom = session.map { $0.bounds.width > 0 ? $0.frame.width / $0.bounds.width : 1 } ?? 1
        let width = (session?.worldRect(of: row)?.width ?? 0) * zoom
        let wanted = max(view.wantedWidth ?? LineCardStyle.width, width, min(view.wholeWidth, LineCardStyle.widthMost))
        return CGSize(width: min(wanted, room.width), height: min(view.linesHeight, room.height))
    }

    func follow(_ changes: ChangeSet?) {
        guard let shownID, editor.card?.id == AnyHashable(shownID) else { return }
        guard let rect = anchorNow?() else { return editor.closeCard() }
        // Every commit, not only the card's shape's: the lines read what other shapes hold (the key an arrow is, a type note's name).
        let resized = changes != nil ? reload?() ?? false : false
        // A row laid out wider or narrower: the card is at least its width (`size(of:over:in:from:)`).
        let widened = anchorWidth.map { $0 != rect.width } ?? false
        anchorWidth = rect.width
        editor.moveCard(to: rect)
        if resized || widened { editor.cardDidResize() }
    }

    private func closed(_ view: LineFormView?) {
        (view as? AnyLineCardClosing)?.didClose()
        if view == nil || view === shown { forget() }
    }

    private func forget() {
        shown = nil
        shownID = nil
        anchorNow = nil
        reload = nil
        anchorWidth = nil
    }
}

extension LineCardLine {
    /// What the line says of `row`, as its stop shows it: its words (a list's lines one under another), "yes" or "no", its option
    /// (the first, where the row holds none).
    func printed(_ row: Row, in context: LineContext) -> String {
        switch kind {
        case .text(let text): text.lines(row, context).map(\.string).joined(separator: "\n")
        case .toggle(let get, _): get(row) ? LineCardStyle.yes : LineCardStyle.no
        case .choice(let options, let get, _): get(row) ?? options.first ?? ""
        }
    }
}

/// A card's view told it's taken down, whatever its rows are.
@MainActor
protocol AnyLineCardClosing: AnyObject {
    func didClose()
}

extension LineForm: AnyLineCardClosing {}

/// What a row's card is shown by: the session of the shape being edited, which writes the row, and has the keyboard back on the row's
/// line as the card closes; nothing is past the form's ends.
@MainActor
private final class LineCardHost<Model: LineModel>: LineFormHost {
    private weak var session: LineSession<Model>?
    private let row: PartID
    private let model: Model
    private let editor: CanvasEditor
    private let shape: ShapeID

    init(_ session: LineSession<Model>, row: PartID) {
        self.session = session
        self.row = row
        model = session.model
        editor = session.editor
        shape = session.id
    }

    var context: LineContext { LineContext(editor: editor, shape: shape, row: row) }
    var stored: Model.Row? { session?.storedRow(row) }
    func commit(_ row: Model.Row, over held: Model.Row) -> CardCommit { session?.commitCard(row, over: held) ?? .unchanged }
    func card(of row: Model.Row) -> LineCard<Model.Row>? { model.card(of: row, in: context) }
    func stepSaysIt(_ row: Model.Row, over before: Model.Row) -> Bool { model.stepSaysIt(row, over: before) }
    func lights(_ light: PartAddress?) { session?.service.setLight(light) }
    func didResize() { editor.cardDidResize() }
    func isDone() { editor.closeCard() }
    func endsEditing() { session?.end() }
    var goesOn: Bool { false }
    func passes(_ key: LineKey) -> Bool { false }
    func follows(_ target: PartAddress) -> Bool { false }
}
