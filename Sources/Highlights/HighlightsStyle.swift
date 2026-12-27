import AppKit
import Palette

/// What every highlight goes by, whatever its style: how long it stays, how the view gets to it, and the pill its words stand in. A style's
/// own numbers are its own (`MarkerStyle`).
enum HighlightsStyle {
    // MARK: How long

    /// A frame of it, while it moves.
    nonisolated static let frame: Duration = .milliseconds(16)
    /// How long one is seen, its view at rest, before the next that was asked for takes over.
    nonisolated static let seen: Duration = .milliseconds(1500)
    /// How long one stays with nobody doing anything, on screen.
    nonisolated static let stays: Duration = .seconds(60)
    /// One that waits its turn is passed over once another has been asked for this much later: what is pointed at now is what the person sees.
    nonisolated static let stale: Duration = .seconds(10)

    // MARK: Where the view lands

    /// A card's rows are about 7 points at 50%, the smallest that can be made out: in view and no smaller than this, the view stays.
    nonisolated static let madeOut: CGFloat = 0.5
    /// From here up a move keeps the person's zoom (rows at about 10 points); below it goes to 100%.
    nonisolated static let reads: CGFloat = 0.7
    /// Room at the view's edges for a mark round the thing, and for the title over it: with less it isn't comfortably in view.
    nonisolated static let margin: CGFloat = 48
    nonisolated static let title: CGFloat = 28

    // MARK: How it gets there

    /// A quarter of a second, and a quarter more for each view it goes: about as fast as an eye can follow.
    nonisolated static let least: Double = 250
    nonisolated static let perView: Double = 250
    /// The furthest it slides all the way, in views. Further, a card moves more than its own width in the 50 ms an eye adds up: a smear.
    nonisolated static let slides: CGFloat = 1.5
    /// What a doubling of the zoom counts for, in views.
    nonisolated static let doubling: CGFloat = 0.35
    /// A view this wide takes that long; a wider one longer, up to half as long again.
    nonisolated static let usualWidth: CGFloat = 1100
    nonisolated static let mostWider: CGFloat = 1.5
    /// How wide the seam between the view left and the view ahead is: about half a card, so none is cut with a line.
    nonisolated static let seam: CGFloat = 140
    /// With less motion the view left fades out over the view ahead.
    nonisolated static let dissolves: Double = 200

    // MARK: Words

    nonisolated static let words: CGFloat = 12
    nonisolated static let wordsPadding = CGSize(width: 11, height: 4.5)
    /// As high as a line of words.
    nonisolated static let wordsHeight: CGFloat = 24
    nonisolated static let mostWordsWidth: CGFloat = 320
    nonisolated static let mostWordLines = 4
    nonisolated static let wordsHalo: CGFloat = 1.5
    /// How far in from the view's edges.
    nonisolated static let wordsInset: CGFloat = 10
    /// How far they keep from other shapes, and from what else has words.
    nonisolated static let clearOfShapes: CGFloat = 4
    nonisolated static let clearOfWords: CGFloat = 2
    /// With no place free, they go where they cover least: a name or words on an arrow count as this many times a card, and under the minimap
    /// nobody would see them.
    nonisolated static let overWords: CGFloat = 3
    nonisolated static let underCover: CGFloat = 20
    /// The furthest a name stands over its shape.
    nonisolated static let nameReach: CGFloat = 60
    /// A place chosen for them holds while the zoom is within about a quarter of what it was chosen at.
    nonisolated static let wordsKeep: CGFloat = 0.22
    @MainActor static let wordsFont = NSFont.systemFont(ofSize: words, weight: .semibold)
    @MainActor static let wordsFill = NSColor(light: RGB(hex: 0x2C2C2E), dark: RGB(hex: 0x48484B))
    @MainActor static let wordsHaloColor = NSColor(Swatch.canvas)

    // MARK: The label at the view's edge

    /// The most of them at once.
    nonisolated static let mostLabels = 4
    nonisolated static let labelAppears: Double = 180
    /// Before the name of what is lit on another board, in the light's color.
    nonisolated static let labelDot: CGFloat = 7
    /// Of what is lit on a board gone to, the first the view tries to have in it.
    nonisolated static let mostLanded = 12
    @MainActor static func labelFill(_ touch: EdgeLabel.Touch) -> NSColor {
        switch touch {
        case .none: NSColor(RGB(hex: 0x2C2C2E))
        case .hovered: NSColor(RGB(hex: 0x3A3A3C))
        case .pressed: NSColor(RGB(hex: 0x1C1C1E))
        }
    }
    static let go = "Go to Highlight"

    // MARK: What the command answers

    /// How many of what it leads to are listed.
    nonisolated static let mostNearest = 12
}
