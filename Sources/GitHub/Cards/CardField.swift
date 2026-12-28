import AppKit
import Canvas
import Dispatch
import Selection
import SlashCommands
import Titles

// A new card, named by a link: the field over it, where its pill will be, that says to paste one, and the command that takes one after it. Each
// kind says which links name it (`LinkedCard`); one that names a card there is already goes to that card.

/// A kind of card made by naming it.
@MainActor
protocol LinkedCard: BoxShapeProps {
    static var words: LinkedCardWords { get }
    /// The link `text` is, or what it names, where it names one of these.
    static func link(in text: String) -> GitHubLink?
    var isNamed: Bool { get }
    /// What the field holds as one that's named is typed in again; nil for a kind whose name stays.
    var written: String? { get }
    /// Names it: once, or again for a kind whose name can be typed in again (`written`).
    mutating func take(_ link: GitHubLink)
}

extension LinkedCard {
    var written: String? { nil }
}

/// What a kind of card is called where one is made.
struct LinkedCardWords {
    let label: String
    let symbol: String
    /// `/pr`, and what finds it besides.
    let command: String
    let otherWords: [String]
    /// The field's name for VoiceOver, and what it says of what it can't take.
    let fieldName: String
    let unread: String
    /// What the field says while it's empty, and what the command takes.
    var placeholder = "Paste a link"
    var argument = "link"

    var addStep: String { "Add \(label)" }
    var nameStep: String { "Name \(label)" }
}

/// The field a new card is named in, over it. It takes a link or a name; Return keeps what reads as one, marks what doesn't and leaves it to be put
/// right, and with nothing typed, or on Escape, the card goes; one that has its name already keeps it.
@MainActor
enum CardField {
    static func make<Card: LinkedCard>(for context: EditContext<Card>) -> EditingView {
        let words = Card.words
        let field = TitleField(title: context.shape?.props.written, systemImage: words.symbol, tint: nil, placeholder: words.placeholder, name: words.fieldName)
        // The pill under it says what it did until this is done.
        if context.shape?.props.isNamed == true { field.leastWidth = field.chipWidth }
        // Once it is, what the field holds as it closes is not read again.
        var isDone = false
        field.began = { [weak field] in if let field { context.keepInView(field.bounds, skippingNudges: true) } }
        field.finished = { [weak field] ending in
            guard let field else { return }
            let text = field.field.string
            guard ending != .escape, !text.allSatisfy(\.isWhitespace) else {
                isDone = true
                return context.end()
            }
            guard let link = Card.link(in: text) else {
                field.isWrong = true
                context.service(CardKeeper<Card>.self)?.announce(words.unread)
                return
            }
            isDone = true
            context.service(CardKeeper<Card>.self)?.settle(link, context)
        }
        // A click elsewhere keeps what reads and is new here, as leaving any field does; the rest goes with the card.
        field.left = { [weak field] in
            guard !isDone, field?.window != nil else { return }
            isDone = true
            if let field, let link = Card.link(in: field.field.string) {
                context.service(CardKeeper<Card>.self)?.keep(link, context)
                // Named, its pill is its name: the field is gone from over it at once.
                field.isHidden = true
            }
            // A turn later: the keyboard is still on its way.
            DispatchQueue.main.async { context.end() }
        }
        return EditingView(view: field, firstResponder: field.field)
    }
}

extension CanvasEditor {
    /// Has the rows of the cards of `kind` listed again as what GitHub says of them changes: for a kind whose rows are its items.
    func relistRows(of kind: ShapeKind) {
        gitHub?.follow { [weak self] ids in
            guard let self else { return }
            let cards = ids.filter { self.document[$0]?.kind == kind }
            if !cards.isEmpty { shapesDidChangeLayout(cards) }
        }
    }
}

/// Per editor: what the cards of a kind say, and naming the one being put down, or going to the one its name has already.
@MainActor
final class CardKeeper<Card: LinkedCard> {
    private weak var editor: CanvasEditor?
    private let faces: CardFaces

    init(editor: CanvasEditor, saying faces: CardFaces) {
        self.editor = editor
        self.faces = faces
    }

    /// What a card says, for the panel, which has its id.
    func face(of id: ShapeID) -> CardFace? { editor.flatMap { editor in editor.file.record(id).map { faces.face(of: $0, editor.gitHub) } } }

    func announce(_ text: String) { editor?.announce(text) }

    /// Names the card and ends its editing; or, with one of that name there already, takes it away and selects that one.
    func settle(_ link: GitHubLink, _ context: EditContext<Card>) {
        let existing = keep(link, context)
        context.end()
        if let existing { editor?.goTo([existing]) }
    }

    /// Names the card, unless there's one of that name: which is given back, and this one left with no name, so it goes.
    @discardableResult
    func keep(_ link: GitHubLink, _ context: EditContext<Card>) -> ShapeID? {
        guard let editor else { return nil }
        if let own = editor.file.record(context.shapeID), link.isCard(own, in: editor) { return nil }
        if let existing = editor.card(of: link, besides: context.shapeID) { return existing }
        let named = editor.naming(link), size = editor.size(of: link)
        context.update { card in
            // One given another name keeps the size a person gave it.
            if !card.isNamed { card.frame.size = size }
            card.take(named)
        }
        return nil
    }
}

extension CardKeeper: EditorService {}

extension CanvasEditor {
    /// The card of `link` made beside `shapes`, in a step named `step`, or gone to where there is one.
    func putCard<Card: LinkedCard>(of link: GitHubLink, _: Card.Type, beside shapes: [ShapeID], named step: String) {
        if let existing = card(of: link) { return goTo([existing]) }
        guard let placement = registry.placement(for: Card.kind) else { return }
        let named = naming(link)
        insert(placement.sized(size(of: link)).mapping { record in
            var record = record
            record.modify(as: Card.self) { $0.props.take(named) }
            return record
        }.unedited(), named: step, beside: shapes)
    }
}

extension PluginRegistrar {
    /// `/pr`, `/stack`, `/repo`, `/search`: a new card with its field open, as the tool puts one down; with a link or a name after it, that one's card, or
    /// the one there is already, selected.
    mutating func linkCommand<Card: LinkedCard>(_: Card.Type) {
        let words = Card.words
        selectionSlashCommand(.atOnce(words.command, argument: words.argument, step: words.addStep,
                                      when: { _, editor in !editor.isBoardReadOnly },
                                      accepts: { $0.isEmpty || Card.link(in: $0.text) != nil }) { target, arguments, editor in
            let beside: [ShapeID] = if case .selection(let ids) = target { ids } else { [] }
            if let link = Card.link(in: arguments.text) { return editor.putCard(of: link, Card.self, beside: beside, named: words.addStep) }
            if let placement = editor.registry.placement(for: Card.kind) { editor.insert(placement, named: words.addStep, beside: beside) }
        }.makingNew().otherWords(words.otherWords).naming(everything: { $0.accessibleBoardName ?? "" }))
    }
}
