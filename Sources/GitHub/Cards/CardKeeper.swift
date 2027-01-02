import Canvas
import CoreGraphics
import Selection

// A card made of what it names: put down beside something, or what another shape becomes.

/// Per editor: what the cards of a kind say, for the panel and for what's asked of a card by its id.
@MainActor
final class CardKeeper<Card: BoxShapeProps> {
    private weak var editor: CanvasEditor?
    private let faces: CardFaces

    init(editor: CanvasEditor, saying faces: CardFaces) {
        self.editor = editor
        self.faces = faces
    }

    /// What a card says.
    func face(of id: ShapeID) -> CardFace? { editor.flatMap { editor in editor.file.record(id).map { faces.face(of: $0, editor.gitHub) } } }

    func announce(_ text: String) { editor?.announce(text) }
}

extension CardKeeper: EditorService {}

extension CanvasEditor {
    /// A new card of `link`, as big as one is made, its middle on `point`, in no document yet: nil where its kind isn't here.
    func newCard(of link: GitHubLink, at point: CGPoint = .zero) -> AnyShapeRecord? {
        registry.placement(for: link.card.kind)?.sized(size(of: link)).mapping(naming(link).naming).shape(at: point)
    }

    /// The card of `link` made beside `shapes`, in a step named `step`, or gone to where there is one.
    func putCard(of link: GitHubLink, beside shapes: [ShapeID], named step: String) {
        if let existing = card(of: link) { return goTo([existing]) }
        guard let placement = registry.placement(for: link.card.kind) else { return }
        insert(placement.sized(size(of: link)).mapping(naming(link).naming).unedited(), named: step, beside: shapes)
    }

    /// Has the rows of the cards of `kind` listed again as what GitHub says of them changes: for a kind whose rows are its items.
    func relistRows(of kind: ShapeKind) {
        gitHub?.follow { [weak self] ids in
            guard let self else { return }
            let cards = ids.filter { self.document[$0]?.kind == kind }
            if !cards.isEmpty { shapesDidChangeLayout(cards) }
        }
    }
}

extension GitHubLink {
    /// A card of its kind, given which one it is.
    @MainActor
    func naming(_ record: AnyShapeRecord) -> AnyShapeRecord {
        var record = record
        switch self {
        case .pull(let name): record.modify(as: PullRequestCard.self) { $0.props.pull = name }
        case .stack(let name): record.modify(as: StackCard.self) { $0.props.of = name }
        case .repository(let name): record.modify(as: RepositoryCard.self) { $0.props.repo = name }
        case .search(let search): record.modify(as: SearchCard.self) { $0.props.query = search }
        case .item(let name): record.modify(as: ItemCard.self) { $0.props.link = name }
        }
        return record
    }

    /// The step that puts its card down: "Add Pull Request".
    @MainActor
    func addStep(in registry: Registry) -> String {
        if case .item(let name) = self { "Add \(name.label(nil))" } else { "Add \(registry.label(of: card.kind).name)" }
    }
}
