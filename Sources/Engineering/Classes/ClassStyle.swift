import AppKit
import Palette

/// A class's look at rest, beside the kit's own (`KitStyle`): the kit's paper, a strip at its top where a line to the class as a
/// whole comes in, then a method a row, 24 apart: its name in ink, what it takes in grey after it, and at the right what it gives
/// back. A class with no methods is its strip alone, its name in the pill above it. World units.
@MainActor
enum ClassStyle {
    static let label = "Class"
    static let symbol = "cube"
    /// Its row in the table of contents, its panel's header and its pill while it has no name.
    static let placeholder = "Untitled Class"
    /// A new class's width, the narrowest it's resized to, and the widest its methods make it: past it, what they take is cut short.
    /// A method's name is never cut but where the person made the class narrower.
    static let width: CGFloat = 260
    static let minimumWidth: CGFloat = 120
    static let mostWholeWidth: CGFloat = 620

    /// From the paper's left to a method's name.
    static let inset: CGFloat = 14
    /// The band above the first row, over the rows' own inset: room for a line to the class to come in clear of the first method's.
    static let band: CGFloat = 10
    /// The strip a line to the class as a whole comes in at, down from the paper's top.
    static let line: CGFloat = 16
    /// How tall a class with no methods is.
    static let bareHeight: CGFloat = 32
    /// Between what a method takes and what it gives back, at least; and between the arrow and the type after it.
    static let gap: CGFloat = 16
    static let arrowGap: CGFloat = 6
    /// Zoomed out, a bar where a line is: the code's 0.6 em a column.
    static let skeletonColumn: CGFloat = 0.6 * 14

    /// What its rows are, said by VoiceOver: "4 methods".
    static func accessibleRows(_ count: Int) -> String { count == 1 ? "1 method" : "\(count.formatted()) methods" }
    /// A row's kind word, in Mentions' catalog, the picker, VoiceOver.
    static let methodWord = "Method"
    /// What VoiceOver calls the field its name is typed in.
    static let titleFieldName = "Class name"
    /// What the first empty line of a class with no methods says, faint.
    static let firstMethod = "method"
    static let addStep = "Add Class"
    static let renameStep = "Rename Class"
    /// A method's steps, each a commit of its line.
    static let addMethodStep = "Add Method"
    static let pasteMethodsStep = "Paste Methods"
    static let renameMethodStep = "Rename Method"
    static let changeMethodStep = "Change Method"
    static let deleteMethodStep = "Delete Method"
    static let deleteMethodsStep = "Delete Methods"
    static let moveMethodStep = "Move Method"
}
