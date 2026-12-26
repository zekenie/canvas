import AppKit
import Palette

/// The look of a pill at the view's edge (`EdgePill`), and of a number's badge, which stands on the same ground. View points.
@MainActor
enum EdgeStyle {
    /// A shape with less of it than this in view is out of it.
    nonisolated static let leastShown: CGFloat = 30
    nonisolated static let height: CGFloat = 24
    /// How far in from the clear view's edges.
    nonisolated static let inset: CGFloat = 12
    /// Between one and what it keeps clear of.
    nonisolated static let gap: CGFloat = 6
    nonisolated static let padding: CGFloat = 9
    nonisolated static let spacing: CGFloat = 6
    static let digitFont = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .bold)
    static let nameFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    nonisolated static let mostName: CGFloat = 220
    /// A symbol that leads one: the room it has, and its size.
    nonisolated static let symbol: CGFloat = 12
    nonisolated static let symbolPoint: CGFloat = 10.5
    nonisolated static let pointer: CGFloat = 9
    nonisolated static let pointerLine: CGFloat = 1.8
    nonisolated static let edge: CGFloat = 2

    /// Between one and what it lies on.
    static let haloColor = NSColor(light: RGB(hex: 0xFFFFFF), dark: RGB(hex: 0x1C1C1E))
    nonisolated static let halo: CGFloat = 2
    nonisolated static let shadow: CGFloat = 0.4
    nonisolated static let shadowBlur: CGFloat = 4
    nonisolated static let shadowDrop: CGFloat = 1
}
