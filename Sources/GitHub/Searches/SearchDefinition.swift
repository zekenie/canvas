import AppKit
import Canvas
import Connections
import DetailPanel
import Keyboard
import Mentions
import Selection
import SwiftUI
import TableOfContents
import Titles

/// A search of GitHub as a card: the pull requests and issues it finds, a row each, kept up as a stack's are. What's searched for is in the pill
/// over it. Never bright: what a search finds is nobody's turn. Another size only by hand.
@MainActor
struct SearchDefinition {
    let faces: CardFaces
}

extension SearchDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<SearchCard>, in context: RenderContext) {
        SearchDrawing.draw(face(of: shape, in: context), in: shape.props.frame, context)
    }

    func indicatorPath(of shape: ShapeRecord<SearchCard>, in context: ShapeContext) -> CGPath { CardDrawing.path(shape.props.frame) }

    private func face(of shape: ShapeRecord<SearchCard>, in context: RenderContext) -> CardFace {
        faces.face(of: AnyShapeRecord(shape), context.service(GitHubBoard.self))
    }
}

/// Its arrows go with it: "Delete Search and 2 Arrows".
extension SearchDefinition: TakesBoundShapes {}

extension SearchDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<SearchCard>, in context: RenderContext) {
        SearchDrawing.drawSkeleton(face(of: shape, in: context), in: shape.props.frame, context)
    }
}

/// Edited as it's put down, while it's typed, and again by Edit Search: a search is changed as often as it's made.
extension SearchDefinition: Editable {
    var opensByEditing: Bool { false }
    var editsThroughStandIn: Bool { false }
    var editingStepName: String? { SearchStyle.edit }
    func discardsWhenEditingEnds(_ props: SearchCard) -> Bool { !props.isNamed }

    func editingFrame(of shape: ShapeRecord<SearchCard>, in context: ShapeContext) -> CGRect? {
        TitleField.pillRow(above: shape.props.frame, zoom: context.zoom)
    }

    func makeEditingView(for shape: ShapeRecord<SearchCard>, context: EditContext<SearchCard>) -> EditingView { CardField.make(for: context) }
}

/// The search's own tab in the panel.
enum SearchTab {}

extension SearchTab: DetailTab {
    static var title: String { "Search" }
    static var order: Order<Self> { .first }
}

@MainActor
enum SearchStyle {
    static let label = "Search"
    static let symbol = "magnifyingglass"
    static let edit = "Edit Search"
    static let editSymbol = "pencil"
    /// What puts the pull requests selected in one on the board, and its step where it's several.
    static let add = "Add to Board"
    static let addSeveral = "Add Pull Requests"
    /// The rows as a list, for VoiceOver.
    static let rows = "Found"
    static func more(_ count: Int) -> String { "+\(count.formatted()) ›" }
    static func spokenMore(_ count: Int) -> String { "\(count.formatted()) more" }
}

extension SearchCard: LinkedCard {
    static let words = LinkedCardWords(label: SearchStyle.label, symbol: SearchStyle.symbol, command: "search", otherWords: ["find"],
                                       fieldName: "GitHub search", unread: "Not a search", placeholder: "Search GitHub", argument: "search")
    static func link(in text: String) -> GitHubLink? { SearchText(typed: text).map(GitHubLink.search) }
    var isNamed: Bool { query != nil }
    var written: String? { query?.text }
    mutating func take(_ link: GitHubLink) { if case .search(let search) = link { query = search } }

    static let queryProperty = "query"
}

extension PluginRegistrar {
    /// The kind: its look, its name, its rows, its panel, and the tool and the command that make one.
    mutating func searches(saying faces: CardFaces) {
        service { CardKeeper<SearchCard>(editor: $0, saying: faces) }
        service { SearchRowsWatch(editor: $0) }
        shape(SearchDefinition(faces: faces)) { search in
            search.label(SearchStyle.label, systemImage: SearchStyle.symbol)
            // No key of its own: the letters are few, and `/search` takes the words with it.
            search.tool(label: SearchStyle.label, systemImage: SearchStyle.symbol,
                        placing: search.editingPlacement(size: CardForm.search.size, minimumSize: SearchForm.leastSize) { SearchCard() })
            search.resizable(minimumSize: SearchForm.leastSize)
            search.title(writtenTo: SearchCard.queryProperty, keepsCase: true, symbolInPill: true, contents: false, bars: true) { $0.props.query?.text }
            search.mentionable()
            search.joinsAnything()
            search.contentsRow { search, _ in
                ContentsLabel(search.props.query?.text ?? "", placeholder: SearchStyle.label, systemImage: SearchStyle.symbol)
            }
            search.contentsLine { search, context in
                let count = faces.face(of: AnyShapeRecord(search), context.service(GitHubBoard.self)).count
                return ContentsLine(search.props.query?.text ?? "", placeholder: SearchStyle.label, symbol: SearchStyle.symbol, trailing: count.map { $0.formatted() })
            }
            search.foundItems()
            search.details(header: { $search in DetailHeader(search.query?.text ?? SearchStyle.label) }) {
                DetailSection(in: SearchTab.self, when: { $0.isNamed }) { $search in
                    if let face = $search.service(CardKeeper<SearchCard>.self)?.face(of: $search.shapeID) {
                        CardStatus(face: face) {
                            if !face.found.isEmpty { FoundList(found: face.found) { $search.service(SearchRowsWatch.self)?.open($0) } }
                            DetailCommandButton(command: .editSearch, systemImage: SearchStyle.editSymbol).padding(.top, CardStyle.panelSpacing)
                        }
                    }
                }
                .named(SearchStyle.label)
                .enabledWhileReadOnly()
            }
            search.accessibility { search, editor in
                AccessibleTraits(value: faces.face(of: AnyShapeRecord(search), editor.gitHub).spoken.joined(separator: ". "))
            }
        }
        cardPills(of: SearchCard.kind, saying: faces)
        linkCommand(SearchCard.self)
        editsSearches()
        addsFound()
    }
}
