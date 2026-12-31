import AppKit
import Canvas
import Connections
import DetailPanel
import Keyboard
import Mentions
import Scheduling
import Selection
import SwiftUI
import TableOfContents
import Titles

/// A pull request as a card: GitHub's title, whose turn it is, its checks, and who wrote it and which it is, bright when it's the person's turn
/// and dim when it isn't. Its name is in the pill over it. As big whatever it says, so nothing on a board moves when GitHub answers. Planned
/// for a time of a day, it is as long as that and as wide as the hours' lane, and says less (`SlotCard`).
@MainActor
struct PullDefinition {
    let faces: CardFaces
}

extension PullDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<PullRequestCard>, in context: RenderContext) {
        let face = face(of: shape, in: context), frame = context.shapes.frame(of: shape)
        guard let slot = shape[SlotProperty.self] else { return CardDrawing.draw(face, .pull, in: frame, context) }
        SlotCard.draw(face, slot, number: shape.props.pull?.short ?? "", in: frame, context)
    }

    func indicatorPath(of shape: ShapeRecord<PullRequestCard>, in context: ShapeContext) -> CGPath { CardDrawing.path(context.frame(of: shape)) }

    fileprivate func face(of shape: ShapeRecord<PullRequestCard>, in context: RenderContext) -> CardFace {
        faces.face(of: AnyShapeRecord(shape), context.service(GitHubBoard.self))
    }
}

/// Planned for a time, it lies among a day's meetings as long as that.
extension PullDefinition: SlotSized {
    func unscheduledSize(of shape: ShapeRecord<PullRequestCard>, in context: ShapeContext) -> CGSize { CardForm.pull.size }
}

/// What it changes is drawn inside it.
extension PullDefinition: BoardOwning {}

/// Its arrows go with it: "Delete Pull Request and 2 Arrows".
extension PullDefinition: TakesBoundShapes {}

extension PullDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<PullRequestCard>, in context: RenderContext) {
        let face = face(of: shape, in: context), frame = context.shapes.frame(of: shape)
        guard shape[SlotProperty.self] != nil else { return CardDrawing.drawSkeleton(face, .pull, in: frame, context) }
        SlotCard.drawSkeleton(face, in: frame, context)
    }
}

/// Edited only as it's put down, while which one it is is typed.
extension PullDefinition: Editable {
    var opensByEditing: Bool { false }
    var editsThroughStandIn: Bool { false }
    var editingStepName: String? { PullRequestCard.words.nameStep }
    func discardsWhenEditingEnds(_ props: PullRequestCard) -> Bool { !props.isNamed }

    func editingFrame(of shape: ShapeRecord<PullRequestCard>, in context: ShapeContext) -> CGRect? {
        TitleField.pillRow(above: context.frame(of: shape), zoom: context.zoom)
    }

    func makeEditingView(for shape: ShapeRecord<PullRequestCard>, context: EditContext<PullRequestCard>) -> EditingView {
        CardField.make(for: context)
    }
}

/// The pull request's own tab in the panel.
enum PullTab {}

extension PullTab: DetailTab {
    static var title: String { "Pull Request" }
    static var order: Order<Self> { .first }
}

@MainActor
enum PullStyle {
    static let label = "Pull Request"
    static let symbol = "arrow.triangle.pull"
}

extension PullRequestCard: LinkedCard {
    static let words = LinkedCardWords(label: PullStyle.label, symbol: PullStyle.symbol, command: "pr", otherWords: ["pull", "github"],
                                       fieldName: "Pull request link", unread: "Not a pull request")
    static func link(in text: String) -> GitHubLink? {
        if case .pull(let name) = GitHubLink(text) { .pull(name) } else { nil }
    }
    var isNamed: Bool { pull != nil }
    mutating func take(_ link: GitHubLink) { if case .pull(let name) = link { pull = name } }
}

extension PluginRegistrar {
    /// The kind: its look, its name, its panel, and the tool and the command that make one.
    mutating func pullRequests(saying faces: CardFaces) {
        service { CardKeeper<PullRequestCard>(editor: $0, saying: faces) }
        shape(PullDefinition(faces: faces)) { pull in
            pull.label(PullStyle.label, systemImage: PullStyle.symbol)
            pull.tool(label: PullStyle.label, systemImage: PullStyle.symbol, shortcut: "p",
                      placing: pull.editingPlacement(size: CardForm.pull.size) { PullRequestCard() })
            pull.title(writtenTo: PullRequestCard.pullProperty, symbolInPill: true, contents: false, bars: true) { $0.props.pull?.text }
            pull.mentionable(detail: { $0.props.headline.isEmpty ? nil : $0.props.headline }, detailIsName: true)
            pull.joinsAnything()
            pull.schedulable()
            // In a slot its card says its number, and a pill would lie over the slot above.
            pull.titlePillLook { pull, title in title != nil && pull[SlotProperty.self] != nil ? TitlePillLook(hidesPill: true) : nil }
            pull.contentsRow { pull, _ in ContentsLabel(pull.props.rowText, placeholder: PullStyle.label, systemImage: PullStyle.symbol) }
            pull.contentsLine { pull, context in
                let face = faces.face(of: AnyShapeRecord(pull), context.service(GitHubBoard.self))
                return face.line(face.title, known: pull.props.pull?.short, whole: pull.props.pull?.text, placeholder: PullStyle.label, symbol: PullStyle.symbol)
            }
            pull.details(header: { $pull in
                DetailHeader(pull.pull?.text ?? PullStyle.label, subtitle: $pull.service(CardKeeper<PullRequestCard>.self)?.face(of: $pull.shapeID)?.title)
            }) {
                DetailSection(in: PullTab.self, when: { $0.pull != nil }) { $pull in
                    if let face = $pull.service(CardKeeper<PullRequestCard>.self)?.face(of: $pull.shapeID) { CardStatus(face: face) }
                }
                .named(PullStyle.label)
                .enabledWhileReadOnly()
            }
            pull.accessibility { pull, editor in
                let face = faces.face(of: AnyShapeRecord(pull), editor.gitHub)
                let said = [pull[SlotProperty.self]?.times()].compactMap { $0 } + face.spoken
                return AccessibleTraits(value: said.joined(separator: ". "), states: [face.spokenState].compactMap { $0 })
            }
        }
        cardPills(of: PullRequestCard.kind, saying: faces)
        drawnPills(saying: faces)
        linkCommand(PullRequestCard.self)
    }
}

extension PullRequestCard {
    static let pullProperty = "pull"

    /// Its row in the table of contents: "#431 Add refunds to orders", by what the board keeps.
    var rowText: String { pull.map { headline.isEmpty ? $0.text : "\($0.short) \(headline)" } ?? "" }
}
