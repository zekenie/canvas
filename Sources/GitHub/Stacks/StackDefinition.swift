import AppKit
import Canvas
import Connections
import DetailPanel
import Mentions
import Selection
import SwiftUI
import TableOfContents
import Titles

/// A stack of pull requests as a card: how much of it is merged, whose turn it is, and each of them on a rail down to the branch they go into, with
/// a dot when one is the person's turn. Made as tall as its rows need, and never another size by itself: it draws those it has room for, the next to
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

/// Edited by its heading, where that is.
extension StackDefinition: LabeledShape {
    var editsThroughStandIn: Bool { false }
    var editingStepName: String? { StackStyle.nameStep }

    func editingFrame(of shape: ShapeRecord<StackCard>, in context: ShapeContext) -> CGRect? {
        heading(of: shape, in: context)
    }

    private func heading(of shape: ShapeRecord<StackCard>, in context: ShapeContext) -> CGRect {
        StackHeading.place(on: shape.props.frame, isYours: context.service(CardKeeper<StackCard>.self)?.face(of: shape.id)?.isYours == true)
    }

    func makeEditingView(for shape: ShapeRecord<StackCard>, context: EditContext<StackCard>) -> EditingView {
        let heading = StackHeading(shape.props.heading, context: context)
        return EditingView(view: heading, firstResponder: heading.textView)
    }

    /// Where its heading is, or would be: a click there on the card selected types it.
    func labelFrame(of shape: ShapeRecord<StackCard>, in context: ShapeContext) -> CGRect? {
        shape.props.of == nil ? nil : heading(of: shape, in: context)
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
    static let nameStep = "Name Stack"
}

extension StackCard {
    static let ofProperty = "of"

    /// Its row in the table of contents: its heading, else its name.
    var rowText: String { heading.isEmpty ? of?.text ?? "" : heading }
}

extension PluginRegistrar {
    /// The kind: its look, its name, its rows and its panel. A link to a pull request in it makes one, pasted or in the GitHub field, and so does an agent.
    mutating func stacks(saying faces: CardFaces) {
        service { CardKeeper<StackCard>(editor: $0, saying: faces) }
        service { StackRowsWatch(editor: $0) }
        shape(StackDefinition(faces: faces)) { stack in
            stack.label(StackStyle.label, systemImage: StackStyle.symbol)
            stack.placedWithoutTool(stack.placement(size: StackForm.size(rows: nil), minimumSize: StackForm.leastSize) { StackCard() }.onlyByPrograms())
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
                DetailSection(in: StackTab.self, when: { $0.of != nil }) { $stack in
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
        showsItsStack()
    }
}
