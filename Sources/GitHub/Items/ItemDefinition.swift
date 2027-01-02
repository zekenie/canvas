import AppKit
import Canvas
import Connections
import DetailPanel
import Mentions
import Selection
import SwiftUI
import TableOfContents
import Titles

/// Anything else with a page on GitHub as a card: an issue, a commit, a branch, a file, a release, a workflow run, a person, or a page that's only
/// its link. What it is is the symbol in the pill over it, with its name. As big whatever it says.
@MainActor
struct ItemDefinition {
    let faces: CardFaces
}

extension ItemDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<ItemCard>, in context: RenderContext) {
        CardDrawing.draw(face(of: shape, in: context), .item, in: context.shapes.frame(of: shape), context)
    }

    func indicatorPath(of shape: ShapeRecord<ItemCard>, in context: ShapeContext) -> CGPath { CardDrawing.path(context.frame(of: shape)) }

    private func face(of shape: ShapeRecord<ItemCard>, in context: RenderContext) -> CardFace {
        faces.face(of: AnyShapeRecord(shape), context.service(GitHubBoard.self))
    }
}

extension ItemDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<ItemCard>, in context: ShapeContext) -> CGSize { CardForm.item.size }
}

/// Its arrows go with it: "Delete GitHub Item and 2 Arrows".
extension ItemDefinition: TakesBoundShapes {}

extension ItemDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<ItemCard>, in context: RenderContext) {
        CardDrawing.drawSkeleton(face(of: shape, in: context), .item, in: context.shapes.frame(of: shape), context)
    }
}

/// The item's own tab in the panel.
enum ItemTab {}

extension ItemTab: DetailTab {
    static var title: String { "Item" }
    static var order: Order<Self> { .first }
}

@MainActor
enum ItemStyle {
    static let label = "GitHub Item"
    static let symbol = "link"
}

extension ItemCard {
    static let linkProperty = "link"

    /// Its row in the table of contents: "acme/shop#460 Checkout hangs on Safari".
    var rowText: String { [link?.text, headline].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ") }
}

extension GitHubBoard {
    func facts(of item: ItemName?) -> ItemFacts? { item.flatMap { hub.answer($0).facts } }
}

extension PluginRegistrar {
    /// The kind: its look, its name and its panel. No tool and no command of its own: a link makes one, pasted or in the GitHub field, and so does an agent.
    mutating func items(saying faces: CardFaces) {
        service { CardKeeper<ItemCard>(editor: $0, saying: faces) }
        shape(ItemDefinition(faces: faces)) { item in
            item.label(ItemStyle.label, systemImage: ItemStyle.symbol)
            item.placedWithoutTool(item.placement(size: CardForm.item.size) { ItemCard() }.onlyByPrograms())
            item.title(writtenTo: ItemCard.linkProperty, contents: false, bars: true) { $0.props.link?.text }
            item.mentionable(symbol: { $0.props.link?.symbol(nil) ?? ItemStyle.symbol }, detail: { $0.props.headline.isEmpty ? nil : $0.props.headline }, detailIsName: true)
            item.joinsAnything()
            item.contentsRow { item, _ in
                ContentsLabel(item.props.rowText, placeholder: ItemStyle.label, systemImage: item.props.link?.symbol(nil) ?? ItemStyle.symbol)
            }
            item.contentsLine { item, context in
                let board = context.service(GitHubBoard.self), link = item.props.link
                let face = faces.face(of: AnyShapeRecord(item), board)
                return face.line(face.title, known: link?.text, whole: link?.text, placeholder: ItemStyle.label,
                                 symbol: link?.symbol(board?.facts(of: link)) ?? ItemStyle.symbol)
            }
            item.details(header: { $item in
                DetailHeader(item.link?.text ?? ItemStyle.label, subtitle: $item.service(CardKeeper<ItemCard>.self)?.face(of: $item.shapeID)?.title)
            }) {
                DetailSection(in: ItemTab.self, when: { $0.link != nil }) { $item in
                    if let face = $item.service(CardKeeper<ItemCard>.self)?.face(of: $item.shapeID) { CardStatus(face: face) }
                }
                .named(ItemStyle.label)
                .enabledWhileReadOnly()
            }
            item.accessibility { item, editor in
                let said = [item.props.link?.label(editor.gitHub?.facts(of: item.props.link))].compactMap { $0 } + faces.face(of: AnyShapeRecord(item), editor.gitHub).spoken
                return AccessibleTraits(value: said.joined(separator: ". "))
            }
        }
        cardPills(of: ItemCard.kind, saying: faces)
        // The symbol in its pill is what it is: an issue's, a branch's, a file's.
        forShapes(adopting: ShapeCapability("of kind \(ItemCard.kind)") { $0.kind == ItemCard.kind }) { cards in
            cards.titlePillLook { record, title, context in
                guard title != nil, let link = record.typed(as: ItemCard.self)?.props.link else { return nil }
                return TitlePillLook(symbol: link.symbol(context.service(GitHubBoard.self)?.facts(of: link)))
            }
        }
    }
}
