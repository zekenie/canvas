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
    /// Between a neighbor's name and its board's, where it's on another.
    nonisolated static let boardSeparator = " · "
    /// Between two neighbors, as VoiceOver is told them.
    nonisolated static let spokenSeparator = ", "

    /// What's only nearest: no way to it but the space between.
    static let nearest = NSColor(light: RGB(hex: 0x3A3A3C), dark: RGB(hex: 0xFFFFFF))
    static let nearestRing: CGFloat = 2
    /// Between a number and what it lies on.
    static let haloColor = NSColor(light: RGB(hex: 0xFFFFFF), dark: RGB(hex: 0x1C1C1E))
    /// The digit is white while white's contrast is at least this much of black's: on the purple, which either reads on, white, as on every
    /// color but the bright green.
    nonisolated static let whiteFavored = 0.6

    // The number at a shape's top left corner, standing off it to the left, so it covers neither the shape's title pill, which is
    // over it, nor what its first row begins with. View points.
    nonisolated static let badge: CGFloat = 24
    nonisolated static let badgeOut: CGFloat = 10
    static let digitFont = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .bold)
    nonisolated static let halo: CGFloat = 2
    nonisolated static let shadow: CGFloat = 0.4
    nonisolated static let shadowBlur: CGFloat = 4
    nonisolated static let shadowDrop: CGFloat = 1
    /// A badge is kept this far in from the clear view's edges.
    nonisolated static let badgeInset: CGFloat = 14

    // The number of a shape out of view, at the edge it's past: a pill of the number, its name and the way to it.
    /// A shape with less of it than this in view is out of it.
    nonisolated static let leastShown: CGFloat = 30
    nonisolated static let dockInset: CGFloat = 12
    nonisolated static let dockGap: CGFloat = 6
    nonisolated static let dockPadding: CGFloat = 9
    nonisolated static let dockSpacing: CGFloat = 6
    static let nameFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    nonisolated static let mostName: CGFloat = 220
    nonisolated static let pointer: CGFloat = 9
    nonisolated static let pointerLine: CGFloat = 1.8
}
