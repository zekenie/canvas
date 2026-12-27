import AppKit
import CoreGraphics
import Foundation
import Palette

/// Lift's numbers. One number moves everything: how high the thing is. 0 is on the board, 1 is held, 1.74 is the top of its jump. How big it
/// is, how far its shadow falls and how soft that is, and the light on its face all follow from it, so they can't come apart. Lengths are
/// view points unless said otherwise, times milliseconds.
enum LiftStyle {
    // MARK: How high

    /// From rest, once past where it is held, with no swing below: tossed and caught, not on a spring, which swings, nor eased, which has no
    /// jump in it. The top is at 200 ms; at `settles` it is as good as still, and stands at 1 from then on, so what is drawn later (a pan) finds
    /// it where the last frame left it.
    static func rise(_ time: Double) -> CGFloat {
        guard time > 0 else { return 0 }
        guard time < settles else { return 1 }
        let u = time / 80
        return CGFloat(1 - (1 + u - 2 * u * u) * exp(-u))
    }

    static let settles: Double = 720

    /// How much of its height is left as it is put down: from rest, to rest.
    static func fall(_ time: Double) -> CGFloat {
        guard time > 0 else { return 1 }
        let u = 6.5 * time / leaves
        return CGFloat((1 + u) * exp(-u))
    }

    static let leaves: Double = 260
    /// Lower than this it is on the board.
    static let least: CGFloat = 0.002
    /// It starts before the view has stopped, or this part of the way before, so the two are one move.
    static let lead: Double = 110
    static let leadPart: Double = 0.2
    /// Between several, down each column and then the next: enough to count them.
    static let stagger: Double = 70
    /// With less motion asked for it fades in where it will stay.
    static let fades: Double = 180

    // MARK: A card

    /// How far each end of its longer side moves out when it is held. Not a share of it: 5% is 2 points on a skeleton and 19 on a frame, and
    /// they should come up as far as each other.
    static let grows: CGFloat = 8
    /// Its arrows stay on the board and go in under it. A head half under its edge looks like a mistake and one wholly under looks like depth,
    /// so a card with arrows grows at least as far as an arrow's end is long (world units).
    static let growsOverHeads: CGFloat = 12.5
    /// And a little up the view, away from its shadow. At 6 or more its rows stop facing the arrows that point at them.
    static let up: CGFloat = 2

    /// One shadow: how soft and how far down on the board, and how much more for each height; how much bigger than the thing it is, and how
    /// strong. Softness is a blur as Core Graphics has it, twice the spread of the curve.
    struct Shade {
        let blur: (CGFloat, CGFloat)
        let down: (CGFloat, CGFloat)
        let spread: CGFloat
        let strength: CGFloat
    }

    /// A wide shade on what is round it, the shadow it casts, and a thin one under its edge. A black shadow has next to nothing to take from a
    /// dark canvas: what shows there is cards and arrows going gray near it, so the wide one does the work. In light the same would be a sheet
    /// over a dimmed window, so there it is nearly nothing, and the cast one is short and close.
    static func shades(isDark: Bool) -> [Shade] {
        isDark ? [Shade(blur: (150, 40), down: (4, 6), spread: 22, strength: 0.5), Shade(blur: (50, 20), down: (2, 8), spread: 2, strength: 0.55),
                  Shade(blur: (6, 16), down: (1, 11), spread: -2, strength: 0.8)]
            : [Shade(blur: (110, 40), down: (4, 8), spread: 8, strength: 0.09), Shade(blur: (14, 20), down: (2, 12), spread: -3, strength: 0.24),
               Shade(blur: (2, 5), down: (0.5, 2.5), spread: 0, strength: 0.16)]
    }

    /// Its shadow is whole from this height up.
    static let shaded: CGFloat = 0.6
    /// The shadows of something smaller than this across are smaller too, or they would be spread too thin to see.
    static let small: CGFloat = 80

    // MARK: Its face

    /// The light on it, in levels of 255 added to its colors: a card's gray paper goes white, and a dark frame's as much lighter. A colored
    /// note is out of one color already, and turns another past 7.
    static let light: CGFloat = 20
    static let lightOnColor: CGFloat = 7
    /// Of a card pointed at for one of its rows, that row goes white and the rest goes quiet: its words this much of the way to the paper.
    /// The whole card comes up all the same, as a row that came out by itself looked like one being dragged to another place in the list.
    static let quiet: CGFloat = 0.5
    /// From one row of a card that is up to another, the white goes over in this time, and the card dips and comes back by this much of a jump.
    static let shifts: Double = 240
    static let nods: CGFloat = 0.4
    /// How round a row's band is, world units, and how far past words it goes.
    static let bandRadius: CGFloat = 3
    static let aroundWords = CGSize(width: 3, height: 1)

    // MARK: An arrow

    /// A line, up off the board: how much wider each side for each height, and how far up; its heads up to so much bigger about their tips,
    /// less where there is one at both ends, or a table's reach the next row. Its words' pill grows as a card does.
    static let lineGrows: CGFloat = 2.2
    static let lineUp: CGFloat = 2.5
    static let headGrows: CGFloat = 2
    static let headsGrow: CGFloat = 1.4
    /// Between the bars of a line's end, at the least.
    static let barsApart: CGFloat = 1.5
    static let labelGrows: CGFloat = 5
    static let lineColor = Tone(light: RGB(hex: 0x000000), dark: RGB(hex: 0xFFFFFF))
    /// What it passes over stops this far short of it: other lines, never a card.
    static let lineGap: CGFloat = 2

    static func lineShades(isDark: Bool) -> [Shade] {
        isDark ? [Shade(blur: (30, 12), down: (2, 5), spread: 4, strength: 0.5), Shade(blur: (5, 9), down: (1, 7), spread: 0, strength: 0.85)]
            : [Shade(blur: (16, 14), down: (1, 8), spread: 1, strength: 0.3), Shade(blur: (2, 4), down: (0.5, 3), spread: 0, strength: 0.22)]
    }

    /// The shadows of a line drawn this wide are as they are said to be; a finer one's are smaller, to this.
    static let usualLine: CGFloat = 3.5
    static let smallestLine: CGFloat = 0.45

    // MARK: Words, and what it leads to

    static let words: Double = 260
    static let wordsAppear: Double = 160
    static let wordsLeave: Double = 180
    /// How far under a card, or over its name, the middle of a line of words is; how far past the name they start beside it; and how far off an
    /// arrow's line they are.
    static let wordsUnder: CGFloat = 21
    static let wordsOver: CGFloat = 19
    static let wordsByName: CGFloat = 8
    static let wordsOffLine: CGFloat = 14
    /// First which one, then what it leads to.
    static let lights: Double = 140

    // MARK: The label at the view's edge

    @MainActor static func labelFill(_ touch: EdgeLabel.Touch, isDark: Bool) -> NSColor {
        let level: Double = switch touch {
        case .none: 1
        case .hovered: 0.88
        case .pressed: 0.76
        }
        return NSColor(RGB(white: isDark ? level : 1 - level))
    }
    @MainActor static func labelInk(isDark: Bool) -> NSColor { isDark ? NSColor(RGB(hex: 0x1C1C1C)) : .white }

    // MARK: The minimap

    static let mapGrows: CGFloat = 1.2
    static let mapLine: CGFloat = 1.5
    static let mapStroke: CGFloat = 2
    static let mapMark = Tone(light: RGB(hex: 0x000000), dark: RGB(hex: 0xFFFFFF))
}
