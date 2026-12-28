import AppKit
import Palette

/// What the rows that do something share in words and looks (an API's endpoints, a class's methods): the types they name and the
/// connections their cards write.
@MainActor
enum RowStyle {
    /// How strong a type's color is behind its name in a line, as a light pill's is.
    static let pillFill: CGFloat = 0.14
    /// A type note made from a line's or a card's list ("New type Problem"), with the words that name it: Types' step's name.
    static let newTypeStep = "New Type"
    /// What the list's action row says: "New type Problem".
    static func newTypeOffer(_ name: String) -> String { "New type \(name)" }

    /// A row's connection lines written (its card): one made, one's relation changed alone, one re-aimed, one taken out.
    static let connectStep = "Connect"
    static let changeRelationStep = "Change Relation"
    static let changeConnectionStep = "Change Connection"
    static let deleteArrowStep = "Delete Arrow"
    /// What a connection line goes to: the link's blue, faint behind it, light and dark, as a column's key is on its card.
    static let linkFill = NSColor(Swatch(KitStyle.linkBlue).solid).fading(to: pillFill)
    /// Between the relation's chip and it, past the space typed there: the two would touch.
    static let linkGap: CGFloat = 4
    static let linkInk = NSColor(Swatch(KitStyle.linkBlue).ink)
    /// What the card's connection lines are called.
    static let connectionsLine = "relations"
    /// Draw's reason for a name two shapes answer to.
    nonisolated static let ambiguousReason = "ambiguous_title"
    /// What the card's line of what a row does is called.
    static let summaryLine = "summary"
    /// A row's card is wider than the usual: a summary is a sentence.
    static let cardWidth: CGFloat = 360
}
