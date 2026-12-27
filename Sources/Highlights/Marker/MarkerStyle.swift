import CoreGraphics
import Palette

/// The marker's pen and its ink. Lengths are view points, times milliseconds.
enum MarkerStyle {
    /// The pen: a highlighter's flat tip held at -38 degrees and never turned, so the line is 2.5 thick going up to the right and 6 going
    /// across. Small, because it is seen many times a day.
    static let tip = PenTip(long: 6, short: 2.5, round: 0.95, held: -0.66, slow: 0.18)
    /// On white the ink's edge takes 0.7 from each side: a broader tip leaves as much yellow as on black.
    static let onLight: CGFloat = 1.12
    /// A finer pen for something small: a skeleton far out.
    static let finest: CGFloat = 0.7

    /// How far from a card and its name the ink's outer edge may be: 18 is 10 to 12 clear and the ink itself. What is large on screen gets up
    /// to 28, as a corner is only as round as the distance lets it be.
    static let reach: ClosedRange<CGFloat> = 18...28
    /// The end runs back on to the start, this much of its width above it, while the pen lifts by the other: someone closed it.
    static let joinRise: CGFloat = 0.3
    static let joinLift: CGFloat = 0.7
    /// How near something must be for the loop to squeeze.
    static let near: CGFloat = 12

    /// A row's swipe: as tall as the line of text, a degree off level, past the card on both sides.
    static func rowTip(_ height: CGFloat) -> PenTip {
        let long = height * 0.84
        return PenTip(long: long, short: long * 0.34, round: long * 0.13, held: 1.76, slow: 0.04)
    }

    /// Along an arrow: the ink's width to the line's, and its limits.
    static let alongWidth: CGFloat = 5
    static let along: ClosedRange<CGFloat> = 8...18
    static func alongTip(_ wide: CGFloat) -> PenTip { PenTip(long: wide, short: wide * 0.84, round: wide * 0.22, held: -0.66, slow: 0.05) }
    /// It runs on past both ends, and round an arrow's heads by this much each side.
    static let past: CGFloat = 5
    static let round: CGFloat = 2
    /// An arrow's own line, written over the ink as far as the pen has come: a white line would drown in yellow.
    static let line = Tone(light: RGB(hex: 0x1D1D1D), dark: RGB(hex: 0x1C1C1C))
    static let thinnestLine: CGFloat = 1.4

    // MARK: Time

    /// It starts this long before the view stops, or this part of the way before: the move and the mark are one gesture.
    static let lead: Double = 90
    static let leadPart: Double = 0.12
    static let loop: ClosedRange<Double> = 280...360
    static let swipe: Double = 300
    static let words: ClosedRange<Double> = 160...300
    static let arrow: ClosedRange<Double> = 280...420
    static func time(_ length: CGFloat, in range: ClosedRange<Double>) -> Double { min(max(240 + Double(length) * 0.09, range.lowerBound), range.upperBound) }
    /// Several, one after the other as one hand would: three are done half a second after the view stops, and so are ten.
    static func step(_ count: Int) -> Double { count > 1 ? min(185, 480 / Double(count - 1)) : 0 }
    static let shortest: Double = 220
    static let dries: Double = 700
    static let leaves: Double = 260
    static let fades: Double = 200

    // MARK: Ink

    /// Lemon, the one hue no mark on the board has. On black it has to be nearly solid: at 85% it is mustard.
    struct Ink {
        var wet: RGB
        var dry: RGB
        /// A little deeper at its edge, where a marker's pools, this wide.
        var edge: RGB
        var rim: CGFloat = 0.6
        /// Whether the edge is that deep from the first, not as it dries.
        var isRimmed = false
        /// Deeper once more where the line lies on itself.
        var twice: (color: RGB, alpha: CGFloat)?
        var alpha: CGFloat
    }

    static func ink(isDark: Bool) -> Ink {
        isDark ? Ink(wet: RGB(hex: 0xFFF573), dry: RGB(hex: 0xF6E742), edge: RGB(hex: 0xD6C31C), twice: (RGB(hex: 0xFFF8AA), 0.62), alpha: 0.97)
            : Ink(wet: RGB(hex: 0xFFF100), dry: RGB(hex: 0xFFE500), edge: RGB(hex: 0xE3BC00), twice: (RGB(hex: 0xEEC600), 0.45), alpha: 0.92)
    }

    /// Round a card, and along an arrow: on a light canvas solid with a dark edge, as yellow alone hardly shows there (3.1 to 1 with it).
    static func outlined(isDark: Bool, thin: CGFloat = 1) -> Ink {
        var ink = ink(isDark: isDark)
        guard !isDark else { return ink }
        ink.edge = RGB(hex: 0xB38600)
        ink.rim = 0.7 * thin
        ink.isRimmed = true
        ink.alpha = 1
        return ink
    }

    /// Over a card's words, multiplied: black stays black.
    static let print = Ink(wet: RGB(hex: 0xFFF86E), dry: RGB(hex: 0xFFF252), edge: RGB(hex: 0xEBCF2A), alpha: 1)

    /// What is in a loop goes this many levels of 255 lighter, where every other card is a light gray: the mark no longer hangs on its hue.
    /// Colored paper, less.
    static let lighter: CGFloat = 20
    static let lighterColored: CGFloat = 7
    static let lightens: Double = 220

    /// On the minimap.
    static let map = Tone(light: RGB(hex: 0xF2CC00), dark: RGB(hex: 0xF6E742))
}
