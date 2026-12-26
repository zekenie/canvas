import AppKit
import Canvas
import Palette

/// The numbers' words, look and timing (`HopState`).
@MainActor
enum HopStyle {
    /// One for each digit that isn't 0.
    nonisolated static let most = 9
    /// The places kept for neighbors on other boards where the rest are only what's nearest, which would fill all nine.
    nonisolated static let mostKeptElsewhere = 3
    /// How long ⌘ is held alone before the numbers show, so ⌘C and ⌘Z show none. A number pressed sooner goes all the same.
    nonisolated static let delay: Duration = .milliseconds(250)
    /// How long commits must have stopped before what's numbered is asked again (as the reach waits).
    nonisolated static let settle: Duration = .milliseconds(100)

    nonisolated static let goToNeighbor = "Go to Neighbor"
    nonisolated static let holding = "Hold ⌘"
    nonisolated static let numberNeighbors = "Number the Neighbors"
    /// Between two neighbors, as VoiceOver is told them.
    nonisolated static let spokenSeparator = ", "

    /// What's only nearest: no way to it but the space between.
    static let nearest = NSColor(light: RGB(hex: 0x3A3A3C), dark: RGB(hex: 0xFFFFFF))
    static let nearestRing: CGFloat = 2
    /// The digit is white while white's contrast is at least this much of black's: on the purple, which either reads on, white, as on every
    /// color but the bright green.
    nonisolated static let whiteFavored = 0.6

    // The number at a shape's top left corner, standing off it to the left, so it covers neither the shape's title pill, which is
    // over it, nor what its first row begins with; one out of view has a pill at the edge it's past (`EdgePill`). View points.
    nonisolated static let badge = EdgeStyle.height
    nonisolated static let badgeOut: CGFloat = 10
    /// A badge is kept this far in from the clear view's edges.
    nonisolated static let badgeInset: CGFloat = 14
}
