import AppKit
import Formulas
import Palette

/// Every number of how an answer is rested on: when the pointer's rest lights it and its let-go lets go, how strongly each part of
/// what it read is lit, what the lit arrows are drawn in, and how the formula's pill and the counts at the window's edge look.
@MainActor
enum FacesStyle {
    // MARK: Time

    /// How long the pointer rests on an answer before it is lit, and how long it has been off the shape, its pill and its answer
    /// before the light lets go.
    nonisolated static let rest: Duration = .milliseconds(150)
    nonisolated static let release: Duration = .milliseconds(150)
    /// How long what is lit takes to come or go, a frame at a time; none with Reduce Motion.
    nonisolated static let fade: Duration = .milliseconds(160)
    nonisolated static let fadeFrame: Duration = .milliseconds(16)
    /// How long commits must have stopped before what is lit is worked out again, in place.
    nonisolated static let settle: Duration = .milliseconds(60)

    // MARK: Strength

    /// What a part keeps that only weighed against what gave the answer (a `max` or `first` that another gave).
    nonisolated static let away: CGFloat = 0.3
    /// How much of the board's own look the rest of it keeps while a formula is being written (resting on an answer, none).
    nonisolated static let writingRest: CGFloat = 0.25
    /// What each level keeps of the one before, for what was read that was itself worked out; how many levels are followed.
    nonisolated static let keeps: CGFloat = 0.85
    nonisolated static let deepest = 6
    /// How many workings are made of what lies deeper than the first level, the strongest first.
    nonisolated static let deeperWorkings = 400
    /// What a part turned away by a test, or with nothing to give, is lit at.
    nonisolated static let leftOut: CGFloat = 0.62
    /// An arrow that led to what was read is never drawn fainter than this on the dimmed board.
    nonisolated static let arrowFloor: CGFloat = 0.55

    // MARK: Lines

    /// An arrow that led to something: 2.6 + 2.1 × strength view points wide, in the purple of what is lit, as strong as it and no
    /// fainter than `arrowFloor`. Mixed with the canvas rather than let through, or the arrow's own line would show along it.
    static func led(_ strength: CGFloat) -> NSColor {
        let purple = FormulaMarkLook.tone, canvas = Swatch.canvas, kept = Double(max(arrowFloor, strength))
        return NSColor(light: purple.light.over(canvas.light, alpha: kept), dark: purple.dark.over(canvas.dark, alpha: kept))
    }
    nonisolated static let arrowWidth: CGFloat = 2.6
    nonisolated static let arrowSpread: CGFloat = 2.1
    /// What was left out is thin, gray and dashed: the arrow that led to it, or, where none did, its own outline.
    nonisolated static let leftWidth: CGFloat = 1.5
    nonisolated static let apartColor = NSColor(white: 0.71, alpha: 1)
    /// The steps a line's strength is drawn in, so the lines of one answer are a few groups.
    nonisolated static let lineSteps = 20
    /// A title that was read: a ring this wide round its pill.
    nonisolated static let titleRing: CGFloat = 1.5
    /// A loop is lit in red on either canvas.
    static let loop = NSColor(light: RGB(hex: 0xDD2222), dark: RGB(hex: 0xFF6B60))
    /// What is left out: white on the dark canvas, the ink on the light one, either at 45%.
    static let left = NSColor(light: RGB(white: 0.12), dark: RGB(white: 1)).fading(to: 0.45)

    // MARK: The pill

    nonisolated static let pillHeight: CGFloat = 22
    nonisolated static let pillPaddingLeading: CGFloat = 9
    nonisolated static let pillPaddingTrailing: CGFloat = 10
    nonisolated static let pillFont: CGFloat = 13
    /// The room from the last chip, and from the chips' row or the shape where it stands on a line of its own.
    nonisolated static let pillGap: CGFloat = 4
    nonisolated static let pillLift: CGFloat = 6
    nonisolated static let pillMargin: CGFloat = 8
    /// How far under a container's top edge it stands where there is no room above, clear of a title's tab on the edge; and how much of
    /// the edge a title is taken to need, for a pill of something inside to stay clear of.
    nonisolated static let pillUnderTitle: CGFloat = 15
    nonisolated static let titleRoom: CGFloat = 150
    /// It opens from this far to its left.
    nonisolated static let pillOpensFrom: CGFloat = 8
    nonisolated static let pillCorner: CGFloat = 11
    nonisolated static let pillLineWidth: CGFloat = 1
    /// The ring round the pill while the keyboard is on it, in the pill's points.
    static let focusRingWidth: CGFloat = 2
    static let focusRingStandoff: CGFloat = 2
    /// Its shadow: how far down, how soft, how dark on the light canvas and the dark.
    nonisolated static let pillShadowDrop: CGFloat = 2
    nonisolated static let pillShadowBlur: CGFloat = 10
    nonisolated static let pillShadow = ByGround(light: 0.18, dark: 0.5)
    /// What it is filled with and outlined in, as shares of its color: the red of one that says what is wrong, and the canvas's ink where no
    /// type gives it a tint.
    nonisolated static let wrongPillFill = ByGround(light: 0.10, dark: 0.16)
    nonisolated static let wrongPillLine: CGFloat = 0.4
    nonisolated static let plainPillFill: CGFloat = 0.08
    nonisolated static let plainPillLine: CGFloat = 0.25
    /// How far down its text starts in its first line, how tall a further line is, and the least room a line has.
    nonisolated static let pillTextInset: CGFloat = 3
    nonisolated static let pillLineHeight: CGFloat = 17
    nonisolated static let pillLeast: CGFloat = 40
    /// The shares of its ink a formula's words are drawn in: the signs and functions, words in quotes, a name while another is asked about.
    nonisolated static let quietInk: CGFloat = 0.65
    nonisolated static let wordsInk: CGFloat = 0.85
    nonisolated static let awayInk: CGFloat = 0.5
    /// What is said where there is no answer.
    static let message = NSColor(light: RGB(hex: 0xDD2222), dark: RGB(hex: 0xFFB3AD))
    /// The line under a name, and the wave under what is wrong: how far under the top of its line each is, and how it waves.
    nonisolated static let pillUnderline: CGFloat = 1.5
    nonisolated static let pillUnderlineDrop: CGFloat = 16
    nonisolated static let waveDrop: CGFloat = 16
    nonisolated static let waveStep: CGFloat = 2
    nonisolated static let waveHeight: CGFloat = 1.5
    /// How far to each side of its words the pointer is still on a name.
    nonisolated static let nameReach: CGFloat = 2

    // MARK: The counts at the window's edge

    nonisolated static let countHeight: CGFloat = 28
    nonisolated static let countPadding: CGFloat = 12
    nonisolated static let countInset: CGFloat = 10
    nonisolated static let countFont: CGFloat = 13
    nonisolated static let countShadowDrop: CGFloat = 4
    nonisolated static let countShadowBlur: CGFloat = 14
    nonisolated static let countShadow: CGFloat = 0.4
    /// What was read is counted at the edge it is past when it was at least this strong, and not left out.
    nonisolated static let countsFrom: CGFloat = 0.35
    /// A shape is past an edge when its middle is this far outside the part the panels leave.
    nonisolated static let countOutset: CGFloat = 8

    /// A number that is another on the dark canvas.
    struct ByGround: Sendable {
        let light, dark: CGFloat
        subscript(isDark: Bool) -> CGFloat { isDark ? dark : light }
    }
}
