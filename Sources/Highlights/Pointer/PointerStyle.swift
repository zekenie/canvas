import AppKit
import CoreGraphics
import Foundation
import Palette

/// Pointer's numbers. How high the thing it taps comes up is Lift's (`LiftStyle`). Lengths are view points, times milliseconds.
enum PointerStyle {
    // MARK: The dart

    /// 32 long and 26 across: near twice the Mac's own arrow, and without its stem. Its tip is as wide as the Mac's (44°), so it reads as a
    /// pointer, not as the head of an arrow on the board, which is thin.
    static let long: CGFloat = 32
    static let half: CGFloat = 13
    static let notch: CGFloat = 8.5
    static let tipRound: CGFloat = 1
    static let wingRound: CGFloat = 2.4
    /// Round it and its words, of the canvas's color.
    static let halo: CGFloat = 2
    /// How much bigger it is up in the air.
    static let bigger: CGFloat = 0.1

    /// Yellow is the one color no mark of the app has, and a pointer in color is somebody else's, as in any shared document: the person's own
    /// is black and white. The words stay quiet, in a dark pill a step stronger than a title's, so a long line of them is no yellow bar. In
    /// light, where yellow is near white, the dart has a darker edge a point wide.
    static let dart = Tone(light: RGB(hex: 0xFFC800), dark: RGB(hex: 0xFFD60A))
    static let rim = RGB(hex: 0xCC9600)
    static let rimWidth: CGFloat = 1
    static let haloColor = Tone(light: RGB(hex: 0xFFFFFF), dark: RGB(hex: 0x1C1C1C))
    static let pill = Tone(light: RGB(hex: 0x2C2C2E), dark: RGB(hex: 0x5A5A5F))
    static let edgeInk = RGB(hex: 0x1C1C1C)

    /// Its shadow on the board, and in the air: how strong, how soft (as Core Graphics has a blur) and how far down.
    static func shade(isDark: Bool, high: CGFloat) -> (strength: CGFloat, blur: CGFloat, down: CGFloat) {
        (isDark ? mix(0.5, 0.42, high) : mix(0.3, 0.2, high), mix(5, 15, high), mix(1.5, 9, high))
    }

    // MARK: Its words

    @MainActor static let wordsFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    /// Half as high as a line of them: a pill 24 high, tucked under the dart's near wing, its foot level with the far one, so the two are 32
    /// high together.
    static let cap: CGFloat = 12
    static let wordsFrom = CGSize(width: 25, height: 20)
    static let padding: CGFloat = 11
    static let leading: CGFloat = 16
    /// Up to this long they are only ever on one line.
    static let short: CGFloat = 130

    // MARK: Where it stands

    /// It touches the card where that lies, and the card comes up under it and moves it back. It rests this far off the edge then: with its
    /// tip on the edge it looked like a hand carrying the card. And further from one with an outline of its own.
    static let rests: CGFloat = 7
    static let clearOfOutline: CGFloat = 4
    /// How far in from the view's edges it stays, words and all; and how much of a card that is partly out of the view it points at.
    static let inset: CGFloat = 10
    static let insetOnCard: CGFloat = 44
    /// What a line of words more than they need costs, and standing without them.
    static let moreLines: CGFloat = 45
    static let noWords: CGFloat = 4000
    static let outOfView: CGFloat = 1e5

    // MARK: How it gets there

    /// A hand's way from one place to another (`settled`), met as it goes: what comes in from outside the view is moving already.
    static func enters(_ part: CGFloat) -> CGFloat { (settled(0.3 + 0.7 * min(max(part, 0), 1)) - settled(0.3)) / (1 - settled(0.3)) }

    /// How long a hand takes for a distance: longer for further, but not by much (Fitts's law, aiming at 10 points).
    static func reach(_ distance: CGFloat) -> Double { min(max(120 + 58 * log2(Double(distance) / 10 + 1), 280), 540) }
    /// And from one thing to the next, over the board.
    static func hop(_ distance: CGFloat) -> Double { min(max(110 + 45 * log2(Double(distance) / 10 + 1), 200), 320) }

    /// It comes in from this far outside the view, or, where the view stays, from no further off than this.
    static let outside: CGFloat = 40
    static let comesFrom: CGFloat = 420
    /// It hangs this far over the thing, and goes down on it at the last.
    static let hovers: CGFloat = 5
    static let down: Double = 100
    static let late: Double = 15
    static let back: Double = 260
    static let opensAfter: Double = 40
    static let opens: Double = 190
    /// Their pill grows from this part of its size, and comes this far as it lengthens.
    static let opensFrom: CGFloat = 0.35
    static let slides: CGFloat = 10
    /// Words with no room beside it stand by the card once that has settled.
    static let saysAfter: Double = 245
    /// It goes from one to the next of so many at the most, which takes it two seconds: more are no steps to be led through. Of those it touches
    /// the one it stays at, and the others come up after that, the nearest first.
    static let visits = 8
    static let wave: Double = 60
    static let mostWave: Double = 500

    // MARK: How it goes

    static let leaves: Double = 280
    static let closes: Double = 110
    /// It lets go: back the way it came, and out.
    static let backsAway: CGFloat = 26
    /// Another that takes over within this time finds it standing.
    static let waits: Double = 60
    /// With less motion asked for it fades in where it stands.
    static let fades: Double = 200

    // MARK: At the view's edge

    @MainActor static let edgeFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let edgeName: CGFloat = 220
    static let edgeClear: CGFloat = 9
    /// How far along the edge it goes for a free place, and how far in from outside it comes.
    static let edgeSlides: CGFloat = 200
    static let edgeComes: CGFloat = 28
    static let edgeHigh: CGFloat = 0.15

    static func edgeFill(_ touch: EdgeLabel.Touch, isDark: Bool) -> RGB {
        let fill = dart[dark: isDark]
        return switch touch {
        case .none: fill
        case .hovered: RGB.white.over(fill, alpha: 0.3)
        case .pressed: RGB.black.over(fill, alpha: 0.14)
        }
    }

    // MARK: The minimap

    static let mapAppears: Double = 160
    static let mapLine: CGFloat = 1.5
    static let mapStroke: CGFloat = 2.5
}
