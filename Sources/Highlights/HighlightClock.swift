import CoreGraphics
import Foundation

/// Where a highlight is in its time, in milliseconds: what everything drawn of it is a function of, so any moment of it can be drawn.
struct HighlightClock: Hashable {
    /// Since the view came to rest; below zero while it is on its way there.
    var since: Double
    /// Since it began to go; below zero while it stays.
    var left: Double = -1
    /// How long the view took to get there; 0 where it stayed.
    var travel: Double = 0
    /// Since it took over from the one before.
    var age: Double = 0
    /// Since the view set off for it.
    var started: Double { since + travel }
    /// Whether the system asks for less motion: what moves fades in where it is instead.
    var isReduced = false

    /// How much of it is there, as it goes: 1, falling to 0 over `leaves`.
    func stays(_ leaves: Double) -> CGFloat { 1 - ramp(left, 0, leaves, .inOut) }
}

/// How a change goes over its time.
enum Ease {
    case linear
    /// Slow at first, then faster.
    case into
    /// Fast at first, then slower.
    case out
    /// Slow at both ends.
    case inOut

    func callAsFunction(_ p: CGFloat) -> CGFloat {
        switch self {
        case .linear: p
        case .into: p * p * p
        case .out: 1 - pow(1 - p, 3)
        case .inOut: p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2
        }
    }
}

/// How far along (0 to 1) something is at `time` that starts at `from` and takes `length`.
func ramp(_ time: Double, _ from: Double, _ length: Double, _ ease: Ease = .out) -> CGFloat {
    ease(CGFloat(min(max((time - from) / max(length, 1e-6), 0), 1)))
}
