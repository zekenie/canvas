import AppKit
import Palette

/// A type's look at rest, beside the kit's own (`KitStyle`): the kit's paper, a field a row, 24 apart: its name in ink, and at the right
/// its type in grey. A type with no fields is as tall as a class with no methods. World units.
@MainActor
enum TypeCardStyle {
    static let label = "Type"
    static let symbol = "curlybraces"
    /// Its tool's, beside the API's in the toolbar, whose symbol the pill's is.
    static let toolSymbol = "curlybraces.square"
    /// Its row in the table of contents, its panel's header and its pill while it has no name.
    static let placeholder = "Untitled Type"
    /// A new type's width, the narrowest it's resized to, and the widest its fields make it: past it, a field's type is cut short.
    static let width: CGFloat = 260
    static let minimumWidth: CGFloat = 120
    static let mostWholeWidth: CGFloat = 560

    /// From the paper's left to a field's name.
    static let inset: CGFloat = 14
    /// How far in a field of a field is under it, and the line beside those: from the paper's left, and how strong.
    static let nestedInset: CGFloat = 18
    static let guideInset: CGFloat = 4
    static let guideColor = NSColor(KitStyle.ink).withAlphaComponent(0.14)
    /// How tall a type with no fields is.
    static let bareHeight: CGFloat = 32
    /// Between a field's name and its type, at least; and between a type and what follows it.
    static let gap: CGFloat = 20
    static let wordGap: CGFloat = 7
    /// The line under the words that say what the type is, at the bottom of their row.
    static let ruleColor = NSColor(KitStyle.ink).withAlphaComponent(0.12)
    static let ruleWidth: CGFloat = 1
    /// Zoomed out, a bar where a name is: the code's 0.6 em a column; and where a type is, smaller.
    static let skeletonColumn: CGFloat = 0.6 * 14
    static let skeletonTypeColumn: CGFloat = 0.6 * 13

    /// Values as they're written in code: `"open"`, `404`.
    static let literalInk: UInt32 = 0x8A3B12

    /// What its rows are, said by VoiceOver: "4 fields".
    static func accessibleRows(_ count: Int) -> String { count == 1 ? "1 field" : "\(count.formatted()) fields" }
    static let optionalWord = "optional"
    /// A row's kind word, in Mentions' catalog, the picker, VoiceOver.
    static let fieldWord = "Field"
    /// What VoiceOver calls the field its name is typed in.
    static let titleFieldName = "Type name"
    /// What the first empty line of a type with no fields says, faint.
    static let firstField = "field type"
    static let addStep = "Add Type"
    static let renameStep = "Rename Type"
    /// A field's steps, each a commit of its line.
    static let addFieldStep = "Add Field"
    static let pasteFieldsStep = "Paste Fields"
    static let renameFieldStep = "Rename Field"
    static let changeFieldStep = "Change Field"
    static let deleteFieldStep = "Delete Field"
    static let deleteFieldsStep = "Delete Fields"
    static let moveFieldStep = "Move Field"
}
