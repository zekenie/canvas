import AppKit
import Canvas
import Connections
import DetailPanel
import Mentions
import Selection
import SwiftUI
import TableOfContents
import Titles

/// A repository as a card: what its main branch's checks say, its latest release and how many pull requests are open, bright only when a check failed
/// on main. Its name is in the pill over it. As big whatever it says.
@MainActor
struct RepositoryDefinition {
    let faces: CardFaces
}

extension RepositoryDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<RepositoryCard>, in context: RenderContext) {
        CardDrawing.draw(face(of: shape, in: context), .repository, in: context.shapes.frame(of: shape), context)
    }

    func indicatorPath(of shape: ShapeRecord<RepositoryCard>, in context: ShapeContext) -> CGPath { CardDrawing.path(context.frame(of: shape)) }

    private func face(of shape: ShapeRecord<RepositoryCard>, in context: RenderContext) -> CardFace {
        faces.face(of: AnyShapeRecord(shape), context.service(GitHubBoard.self))
    }
}

extension RepositoryDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<RepositoryCard>, in context: ShapeContext) -> CGSize { CardForm.repository.size }
}

/// Its arrows go with it: "Delete Repository and 2 Arrows".
extension RepositoryDefinition: TakesBoundShapes {}

extension RepositoryDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<RepositoryCard>, in context: RenderContext) {
        CardDrawing.drawSkeleton(face(of: shape, in: context), .repository, in: context.shapes.frame(of: shape), context)
    }
}

/// The repository's own tab in the panel.
enum RepositoryTab {}

extension RepositoryTab: DetailTab {
    static var title: String { "Repository" }
    static var order: Order<Self> { .first }
}

@MainActor
enum RepositoryStyle {
    static let label = "Repository"
    static let symbol = "book.closed"
}

extension RepositoryCard {
    static let repoProperty = "repo"
}

extension PluginRegistrar {
    /// The kind: its look, its name and its panel. A link makes one, pasted or in the GitHub field, and so does an agent.
    mutating func repositories(saying faces: CardFaces) {
        service { CardKeeper<RepositoryCard>(editor: $0, saying: faces) }
        shape(RepositoryDefinition(faces: faces)) { repository in
            repository.label(RepositoryStyle.label, systemImage: RepositoryStyle.symbol)
            repository.placedWithoutTool(repository.placement(size: CardForm.repository.size) { RepositoryCard() }.onlyByPrograms())
            repository.title(writtenTo: RepositoryCard.repoProperty, symbolInPill: true, contents: false, bars: true) { $0.props.repo?.text }
            repository.mentionable()
            repository.joinsAnything()
            repository.contentsRow { repository, _ in
                ContentsLabel(repository.props.repo?.text ?? "", placeholder: RepositoryStyle.label, systemImage: RepositoryStyle.symbol)
            }
            repository.contentsLine { repository, context in
                faces.face(of: AnyShapeRecord(repository), context.service(GitHubBoard.self))
                    .line(nil, known: nil, whole: repository.props.repo?.text, placeholder: RepositoryStyle.label, symbol: RepositoryStyle.symbol)
            }
            repository.details(header: { $repository in DetailHeader(repository.repo?.text ?? RepositoryStyle.label) }) {
                DetailSection(in: RepositoryTab.self, when: { $0.repo != nil }) { $repository in
                    if let face = $repository.service(CardKeeper<RepositoryCard>.self)?.face(of: $repository.shapeID) { CardStatus(face: face) }
                }
                .named(RepositoryStyle.label)
                .enabledWhileReadOnly()
            }
            repository.accessibility { repository, editor in
                let face = faces.face(of: AnyShapeRecord(repository), editor.gitHub)
                return AccessibleTraits(value: face.spoken.joined(separator: ". "), states: [face.spokenState].compactMap { $0 })
            }
        }
        cardPills(of: RepositoryCard.kind, saying: faces)
    }
}
