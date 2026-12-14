import Adornments
import AppKit
import Palette

// The looks of the kit's three kinds at rest, beside the kit's own (`KitStyle`): what each is called and its symbol, the
// size a new one is, its marks, and its skeleton's, a kind's skeleton's beside its full look's.

/// A table's look.
@MainActor
enum TableStyle {
    static let label = "Table"
    static let symbol = "tablecells"
    /// What it's called while it has no title, one name everywhere: its pill (dimmed) and the field typed in it, its row in
    /// the table of contents, its panel's header.
    static let placeholder = "Untitled Table"
    /// A new table's width.
    static let width: CGFloat = 260
    /// The widest a commit or a paste makes a table for its columns to read whole (`TableDefinition.wholeWidth`): past it, a
    /// long type is cut short, as at any width the person leaves it.
    static let mostWholeWidth: CGFloat = 560
    /// The widest one of its rules makes it: past it the rule is cut short until the caret is in it, since a condition can run on
    /// past any width.
    static let mostRuleWidth: CGFloat = 460
    /// The room between its columns and the rules under them, a thin line in its middle (`KitStyle.hairline`).
    static let rulesGap: CGFloat = 8
    /// Where that line starts, from the paper's left edge.
    static let hairlineInset: CGFloat = 14
    /// What kind of part a rule is.
    static let ruleWord = "Rule"
    /// The narrowest it's resized to: a name and a short type.
    static let minimumWidth: CGFloat = 120
    /// What its rows are, said by VoiceOver: "5 columns", "5 columns, 2 rules".
    static func accessibleRows(_ columns: Int, rules: Int) -> String {
        func counted(_ count: Int, _ word: String) -> String { count == 1 ? "1 \(word)" : "\(count.formatted()) \(word)s" }
        return rules == 0 ? counted(columns, "column") : "\(counted(columns, "column")), \(counted(rules, "rule"))"
    }
    /// What VoiceOver calls the field a new table's name is typed in.
    static let titleFieldName = "Table name"
    static let addStep = "Add Table"
    static let renameStep = "Rename Table"
    /// A column's steps, each a commit of its line.
    static let addColumnStep = "Add Column"
    static let pasteColumnsStep = "Paste Columns"
    static let renameColumnStep = "Rename Column"
    static let changeColumnStep = "Change Column"
    static let deleteColumnStep = "Delete Column"
    static let deleteColumnsStep = "Delete Columns"
    static let moveColumnStep = "Move Column"
    /// A rule's, and a block's of both.
    static let addRuleStep = "Add Rule"
    static let pasteRulesStep = "Paste Rules"
    static let changeRuleStep = "Change Rule"
    static let deleteRuleStep = "Delete Rule"
    static let deleteRulesStep = "Delete Rules"
    static let moveRuleStep = "Move Rule"
    static let pasteRowsStep = "Paste Rows"
    static let deleteRowsStep = "Delete Rows"
    /// A line's `→` the only change: a key made, re-aimed, or taken out.
    static let addKeyStep = "Add Key"
    static let changeKeyStep = "Change Key"
    static let deleteKeyStep = "Delete Key"
    /// ⌘L on a table, a table picked: the key column made and its key drawn.
    static let addKeyColumnStep = "Add Key Column"
    /// A key in the list a plain arrow between two tables opens.
    static let keyTitle = "key"
    /// A column's on delete or on update changed in its card.
    static let changeKeyActionStep = "Change Key Action"
    /// What a key does when the row it names is deleted or changes its key, as its card offers them: SQL's, the default first.
    static let keyActions = ["no action", "restrict", "cascade", "set null", "set default"]
    /// The lines of a column's card.
    static let typeLine = "type", referencesLine = "references", nullLine = "null", uniqueLine = "unique", primaryKeyLine = "primary key"
    static let defaultLine = "default", onDeleteLine = "on delete", onUpdateLine = "on update"
    /// How faint a key's target's pill is behind it in a line.
    static let keyPillFill: CGFloat = 0.14

    /// The gutter's marks: a primary key's key, in the frames' gold made to read on the paper (it measured 2.9), and a
    /// unique column's "1" in a rounded square, in the types' grey.
    static let keySymbol = "key.horizontal"
    static let uniqueSymbol = "1.square"
    static let markSize = KitStyle.markSize
    static let keyColor = KitStyle.onPaper(KitStyle.keyGold).solid.light
    /// A column that starts a key (the key index's): a link, in the frames' blue made to read on the paper.
    static let linkSymbol = "link"
    static let linkColor = KitStyle.onPaper(KitStyle.linkBlue).solid.light
    static let uniqueColor = KitStyle.secondaryInk

    /// An enum-typed column's pill: the frames' purple as Palette makes it on the paper, faint behind the enum's name in
    /// its ink, a line of it round.
    static let enumPill: AdornmentTint = {
        let roles = KitStyle.onPaper(KitStyle.enumPurple)
        return AdornmentTint(NSColor(roles.solid), ink: NSColor(roles.ink), style: .light)
    }()
    /// How strong the purple is behind an enum's name typed in a line, as a light pill's is.
    static let enumPillFill: CGFloat = 0.14
    /// The nullable's `?` after a type, in the names' ink.
    static let nullMark = "?"

    /// Zoomed out: a bar where a name is and one where its type is, the names' 15-point text greeked (0.52 em a column),
    /// the types' 13-point monospaced (0.6 em), each bar where the text's x-height is.
    static let skeletonNameColumn = KitStyle.skeletonNameColumn
    static let skeletonTypeColumn: CGFloat = 0.6 * 13
    static let skeletonBarHeight = KitStyle.skeletonBarHeight
    static let skeletonMostColumns = KitStyle.skeletonMostColumns
    static let skeletonLeastRow = KitStyle.skeletonLeastRow
}

/// An enum's look.
@MainActor
enum EnumStyle {
    static let label = "Enum"
    static let symbol = "list.bullet"
    static let placeholder = "Untitled Enum"
    /// What the first line of an enum with no values says, faint: the first word of a status, the commonest enum there is.
    static let firstValue = "pending"
    static let width: CGFloat = 220
    static let minimumWidth: CGFloat = 100
    /// The widest a commit or a draw makes an enum for its values to read whole (`EnumDefinition.wholeWidth`), as a table's.
    static let mostWholeWidth: CGFloat = TableStyle.mostWholeWidth
    static func accessibleRows(_ count: Int) -> String { count == 1 ? "1 value" : "\(count.formatted()) values" }
    static let titleFieldName = "Enum name"
    static let addStep = "Add Enum"
    static let renameStep = "Rename Enum"
    /// A value's steps, each a commit of its line.
    static let addValueStep = "Add Value"
    static let pasteValuesStep = "Paste Values"
    static let renameValueStep = "Rename Value"
    static let deleteValueStep = "Delete Value"
    static let deleteValuesStep = "Delete Values"
    static let moveValueStep = "Move Value"
    /// What a new enum holds: none. Its height keeps one row's room.
    static let skeletonColumn: CGFloat = 0.6 * 14

    /// Its title's pill: solid, the frames' purple as Palette makes it on the canvas, its text white or black as reads.
    static let titleTint: AdornmentTint = {
        let roles = Swatch(KitStyle.enumPurple)
        return AdornmentTint(NSColor(roles.solid), ink: NSColor(roles.onSolid), style: .solid)
    }()
}

/// A database's look: a region of its board, as a frame is (a surface a step up from the canvas, a hairline border, no
/// shadow), its name in a tab on its top edge after a cylinder.
@MainActor
enum DatabaseStyle {
    static let label = "Database"
    static let symbol = "cylinder"
    /// What it's called while it has no title, its tab (dimmed) as its panel's header and its row.
    static let placeholder = "Untitled Database"
    static let createStep = "Create Database"
    /// What a click with its tool, or a database made around nothing, is.
    static let defaultSize = CGSize(width: 640, height: 400)
    /// The smallest one is drawn or resized to.
    static let minimumSize = CGSize(width: 96, height: 64)
    /// How far one made around shapes reaches past them, world units (Create Frame's).
    static let padding: CGFloat = 32
    static let cornerRadius: CGFloat = 12
    /// Its border, and how far either side of its edge one that holds shapes is pressed, view points.
    static let borderWidth: CGFloat = 1
    static let borderReach: CGFloat = 6
    static let fill = NSColor(name: nil) { $0.isDark ? NSColor(white: 0.15, alpha: 1) : NSColor(white: 1, alpha: 1) }
    static let border = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.14) : NSColor(white: 0, alpha: 0.12) }
    static let tint = NSColor.systemGray
    /// What VoiceOver reads as its value: what it holds, "4 shapes".
    static func accessibleContents(_ count: Int) -> String {
        switch count {
        case 0: "Empty"
        case 1: "1 shape"
        default: "\(count.formatted()) shapes"
        }
    }

    static func path(_ rect: CGRect, radius: CGFloat = cornerRadius) -> CGPath {
        let radius = max(0, min(radius, rect.width / 2, rect.height / 2))
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
}
