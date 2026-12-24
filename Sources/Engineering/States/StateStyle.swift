import AppKit
import Canvas
import Palette

/// A state's look, beside the kit's own (`KitStyle`): a small card on the kit's paper with round corners, as big as what it says, its
/// name in it and a quiet line or two under that. A start has a dot at its left with an arrow into it; an end, a ring round it. World
/// units.
@MainActor
enum StateStyle {
    static let label = "State"
    static let symbol = "circle.circle"
    /// Its row in the table of contents and its panel's header while it has no name; on the card it says `label`, faint.
    static let placeholder = "Untitled State"

    static let cornerRadius: CGFloat = 14
    /// From the card's edges to its words: at its sides, above and below; and at its left where a mark's sign is before them.
    static let inset: CGFloat = 16
    static let signedInset: CGFloat = 26
    static let topInset: CGFloat = 10
    /// The narrowest a state is (a short name still has as much room at its right as at its left), and the widest its words are before they go on to another line.
    static let leastWidth: CGFloat = 56
    static let mostWordsWidth: CGFloat = 220

    static let nameFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    static let nameLine: CGFloat = 19
    static let wordsFont = NSFont.systemFont(ofSize: 12.5)
    static let wordsLine: CGFloat = 16
    /// TextKit 2 sets a name's glyphs a point lower in their line than string drawing does, and its words' where it does: the editor's text
    /// starts a point higher, and its name has a point after it.
    static let editorRise: CGFloat = 1
    static let placeholderInk = KitStyle.secondaryInk

    /// The ring round an end: how far out of the card, and how wide its line is.
    static let ringGap: CGFloat = 5
    static let ringWidth: CGFloat = 1.75
    /// A start's dot and the arrow from it into the card: all of it within the room the canvas draws past a shape's edge (40), and the
    /// margin a board's picture has round its shapes (32), so a start at a board's left edge is whole in one.
    static let dot: CGFloat = 11
    static let dotReach: CGFloat = 32
    static let arrowWidth: CGFloat = 1.75
    static let arrowHead: CGFloat = 5.5
    /// Between the arrow's tip and the card; past the ring, where the start is an end too.
    static let arrowGap: CGFloat = 3
    /// What's drawn off the paper, on the canvas: an arrow's ink, light on a dark canvas.
    static let canvasInk = NSColor(name: nil) { $0.isDark ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.11, alpha: 1) }
    /// The ring round a marked end: its mark's ink, and on a dark canvas its paper, which reads there.
    static func ringInk(_ diff: Diff) -> NSColor {
        NSColor(name: nil) { NSColor($0.isDark ? DiffStyle.skeletonPaper(diff) : DiffStyle.ink(diff)) }
    }

    /// Zoomed out, a bar where a line is: its name's 0.55 em a column, its words' 0.5.
    static let skeletonNameColumn: CGFloat = 0.55 * 15
    static let skeletonWordsColumn: CGFloat = 0.5 * 12.5
    static let skeletonWordsBar: CGFloat = 6
    /// The least the dot and the ring's gap are on screen, view points, for a skeleton to draw them.
    static let skeletonLeastMark: CGFloat = 1.5

    /// Between two states side by side, room for an arrow and a few words on it ("leaves the warehouse" on one line); and one above another.
    static let besideGap: CGFloat = 170
    static let belowGap: CGFloat = 72

    static let addStep = "Add State"
    static let editStep = "Edit State"
    /// What VoiceOver calls the text its name and words are typed in, and what it says a state is.
    static let fieldName = "State name and words"
    static let startState = "start", endState = "end"
    /// Making a state a start, or not one: the menu's item, checked on one, and its steps.
    static let startItem = "Start State"
    static let makeStartStep = "Make Start State", clearStartStep = "Clear Start State"

    static func path(_ frame: CGRect, grownBy gap: CGFloat = 0) -> CGPath {
        let rect = frame.insetBy(dx: -gap, dy: -gap), radius = min(cornerRadius + gap, rect.width / 2, rect.height / 2)
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
}
