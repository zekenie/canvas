import Adornments
import AppKit
import Canvas
import Formulas
import Palette

// The values of a card (a subboard's) said along its foot, under its small picture: `files = 133   lines = 28,649`. In world units like the
// card, so they grow with it. The kind draws its card, and asks here for the foot: Types knows no kind, a kind opts in with `valuesFoot()`.

/// The kinds whose card has a foot for its values. A kind opts in with `valuesFoot()`.
public enum ValuesFeet {}

extension ValuesFeet: ExtensionPoint {
    public typealias Contribution = ValuesFootMark
    public static var owner: PluginID { .types }
}

/// One kind's: only the sugar makes one.
public struct ValuesFootMark {
    /// How wide the card's border is: the foot is inside it.
    let edge: CGFloat
    /// The card the foot is along the bottom of; nil while a shape's has no room for one.
    let card: @MainActor (AnyShapeRecord, CanvasEditor) -> CGRect?
}

extension ShapeRegistrar {
    /// This kind's card says its shape's values along its foot, inside its border (`edge`): the kind draws it (`RenderContext.valuesFoot(of:in:)`),
    /// and what else the card shows above it (`ValuesFoot.above`). Where the values stand is a place for whatever lights or writes them.
    /// `card` is the card a shape has now, where that isn't always one with room for a foot: nil for none, and the kind draws none there.
    public mutating func valuesFoot(edge: CGFloat = 0, in card: (@MainActor (ShapeRecord<Definition.Props>, CanvasEditor) -> CGRect?)? = nil) {
        contribute(ValuesFootMark(edge: edge, card: { record, editor in
            guard let card, let shape = record.typed(as: Definition.Props.self) else { return editor.shapeContext.frame(of: record) }
            return card(shape, editor)
        }), to: ValuesFeet.self)
    }
}

/// How the foot looks.
@MainActor
enum ValuesFootStyle {
    /// The strip along the card's foot, as tall as this, and the room in from its edge.
    static let height: CGFloat = 30
    static let inset: CGFloat = 12
    static let font = NSFont.systemFont(ofSize: 13)
    /// A place stands out from the words round a value as a row's does.
    static let parts = AdornmentPartsSetting(font: font, restGap: ElsewhereWords.Gaps.foot.values, padding: FormulaMarkLook.padding, boxHeight: 19,
                                             corner: FormulaMarkLook.corner)

    /// The foot of a card, where the values stand: along its bottom edge, inside its border `edge` wide.
    static func strip(of card: CGRect, edge: CGFloat) -> CGRect {
        let inside = card.insetBy(dx: edge, dy: edge), height = min(height, inside.height)
        return CGRect(x: inside.minX, y: inside.maxY - height, width: inside.width, height: height)
    }
}

/// A card's foot, laid out and ready to draw.
@MainActor
public struct ValuesFoot {
    let line: AdornmentPartsLine
    /// The strip it is in, in world units, and the parts where they stand in it, from its top-left corner.
    let strip: CGRect
    let placed: [PlacedPart]
    let mark: (FormulaCell) -> FormulaMark?

    /// What is left of `card` above the foot, for its picture.
    public func above(_ card: CGRect) -> CGRect {
        CGRect(x: card.minX, y: card.minY, width: card.width, height: max(0, strip.minY - card.minY))
    }

    /// The parts where they stand, in world units.
    var parts: [AdornmentFrame.Part] { placed.map { $0.framed(at: strip.origin, set: ValuesFootStyle.parts) } }

    /// Draws it, each value in its look where it is lit, and the words in the card's ink.
    public func draw(in cg: CGContext) {
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: strip.minX, y: strip.minY)
        line.draw(placed, hovered: nil, look: { part in
            (part.base.base as? FormulaCell).flatMap(mark).map { AdornmentPartLook(FormulaMarkLook($0, onDark: NSAppearance.currentDrawing().isDark)) }
        }, in: cg)
    }
}

extension RenderContext {
    /// The values a card says along its foot (`valuesFoot(edge:)`), laid out for `card` (world units), or nil where the shape has none to say
    /// or its kind's card has no foot.
    @MainActor
    public func valuesFoot<P: ShapeProps>(of shape: ShapeRecord<P>, in card: CGRect) -> ValuesFoot? {
        service(ElsewhereValues.self)?.foot(of: shape.id, kind: P.kind, in: card) { AnyShapeRecord(shape) }
    }
}
