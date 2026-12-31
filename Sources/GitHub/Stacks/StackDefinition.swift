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

/// A stack of pull requests as a card: how much of it is merged, whose turn it is, and each of them on a rail down to the branch they go into, bright
/// when one is the person's turn. Made as tall as its rows need, and never another size by itself: it draws those it has room for, the next to
/// merge always among them.
@MainActor
struct StackDefinition {
    let faces: CardFaces
}

extension StackDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<StackCard>, in context: RenderContext) {
        var face = face(of: shape, in: context)
        // Its heading is in the field over it, there where it's still to be typed too.
        if context.isEditing { face.title = "" }
        StackDrawing.draw(face, in: shape.props.frame, context)
    }

    func indicatorPath(of shape: ShapeRecord<StackCard>, in context: ShapeContext) -> CGPath { CardDrawing.path(shape.props.frame) }

    private func face(of shape: ShapeRecord<StackCard>, in context: RenderContext) -> CardFace {
        faces.face(of: AnyShapeRecord(shape), context.service(GitHubBoard.self))
    }
}

/// Its arrows go with it: "Delete Stack and 2 Arrows".
extension StackDefinition: TakesBoundShapes {}

extension StackDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<StackCard>, in context: RenderContext) {
        StackDrawing.drawSkeleton(face(of: shape, in: context), in: shape.props.frame, context)
    }
}

/// Edited as it's put down, while which one it is is typed; from then on, its heading, where that is.
extension StackDefinition: LabeledShape {
    var editsThroughStandIn: Bool { false }
    var editingStepName: String? { StackCard.words.nameStep }
    func discardsWhenEditingEnds(_ props: StackCard) -> Bool { !props.isNamed }

    func editingFrame(of shape: ShapeRecord<StackCard>, in context: ShapeContext) -> CGRect? {
        shape.props.isNamed ? StackHeading.place(on: shape.props.frame) : TitleField.pillRow(above: shape.props.frame, zoom: context.zoom)
    }

    func makeEditingView(for shape: ShapeRecord<StackCard>, context: EditContext<StackCard>) -> EditingView {
        guard shape.props.isNamed else { return CardField.make(for: context) }
        let heading = StackHeading(shape.props.heading, tone: context.service(CardKeeper<StackCard>.self)?.face(of: shape.id)?.tone ?? .dim, context: context)
        return EditingView(view: heading, firstResponder: heading.textView)
    }

    /// Where its heading is, or would be: a click there on the card selected types it.
    func labelFrame(of shape: ShapeRecord<StackCard>, in context: ShapeContext) -> CGRect? {
        shape.props.isNamed ? StackHeading.place(on: shape.props.frame) : nil
    }

    /// The heading stays where it is: a drag from it moves the card.
    func labelDragSession(of shape: ShapeRecord<StackCard>, from origin: CGPoint, in editor: CanvasEditor) -> (any Session)? { nil }
}

/// The stack's own tab in the panel.
enum StackTab {}

extension StackTab: DetailTab {
    static var title: String { "Stack" }
    static var order: Order<Self> { .first }
}

@MainActor
enum StackStyle {
    static let label = "Stack"
    static let symbol = "square.stack.3d.up"
    /// The heading's field, for VoiceOver, and while it's empty.
    static let heading = "Heading"
    /// The rows as a list, for VoiceOver.
    static let rows = "Pull requests"
    static let show = "Show Its Stack"
    static func more(_ count: Int) -> String { "+\(count) ›" }
    static func spokenMore(_ count: Int) -> String { "\(count) more" }
    /// Beside a row in the panel: one that's in, and one that isn't.
    static let merged = "circle.fill"
    static let open = "circle"
    /// The room at a title's right for how much of the stack is merged, which its heading's field leaves.
    static let noteRoom: CGFloat = 110
}

extension StackCard: LinkedCard {
    static let words = LinkedCardWords(label: StackStyle.label, symbol: StackStyle.symbol, command: "stack", otherWords: [],
                                       fieldName: "Pull request link", unread: "Not a pull request")
    /// Any pull request in it names it.
    static func link(in text: String) -> GitHubLink? {
        switch GitHubLink(text) {
        case .pull(let name): .stack(StackName(name))
        case .stack(let name): .stack(name)
        case .repository, .search, nil: nil
        }
    }
    var isNamed: Bool { of != nil }
    mutating func take(_ link: GitHubLink) { if case .stack(let name) = link { of = name } }

    static let ofProperty = "of"

    /// Its row in the table of contents: its heading, else its name.
    var rowText: String { heading.isEmpty ? of?.text ?? "" : heading }
}

extension PluginRegistrar {
    /// The kind: its look, its name, its rows, its panel, and the tool and the command that make one.
    mutating func stacks(saying faces: CardFaces) {
        service { CardKeeper<StackCard>(editor: $0, saying: faces) }
        service { StackRowsWatch(editor: $0) }
        shape(StackDefinition(faces: faces)) { stack in
            stack.label(StackStyle.label, systemImage: StackStyle.symbol)
            stack.tool(label: StackStyle.label, systemImage: StackStyle.symbol, shortcut: "k",
                       placing: stack.editingPlacement(size: StackForm.size(rows: nil), minimumSize: StackForm.leastSize) { StackCard() })
            stack.resizable(minimumSize: StackForm.leastSize)
            stack.title(writtenTo: StackCard.ofProperty, symbolInPill: true, contents: false, bars: true) { $0.props.of?.text }
            stack.mentionable(detail: { $0.props.heading.isEmpty ? nil : $0.props.heading }, detailIsName: true)
            stack.joinsAnything()
            stack.contentsRow { stack, _ in ContentsLabel(stack.props.rowText, placeholder: StackStyle.label, systemImage: StackStyle.symbol) }
            stack.contentsLine { stack, context in
                let face = faces.face(of: AnyShapeRecord(stack), context.service(GitHubBoard.self))
                return face.line(face.title, known: stack.props.of?.pull.short, whole: stack.props.of?.text, placeholder: StackStyle.label, symbol: StackStyle.symbol)
            }
            stack.pullItems()
            stack.details(header: { $stack in
                TitleHeader($stack.heading, placeholder: StackStyle.heading, subtitle: stack.of?.text)
            }) {
                DetailSection(in: StackTab.self, when: { $0.isNamed }) { $stack in
                    if let face = $stack.service(CardKeeper<StackCard>.self)?.face(of: $stack.shapeID) {
                        CardStatus(face: face) {
                            if !face.rows.isEmpty { StackRowList(rows: face.rows) { $stack.service(StackRowsWatch.self)?.open($0) } }
                        }
                    }
                }
                .named(StackStyle.label)
                .enabledWhileReadOnly()
            }
            stack.accessibility { stack, editor in
                let face = faces.face(of: AnyShapeRecord(stack), editor.gitHub)
                return AccessibleTraits(value: face.spoken.joined(separator: ". "), states: [face.spokenState].compactMap { $0 })
            }
        }
        cardPills(of: StackCard.kind, saying: faces)
        linkCommand(StackCard.self)
        showsItsStack()
    }
}
