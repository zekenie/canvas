import AppKit
import Canvas
import Palette

/// Every number of the reach's look and timing: how a shape's strength
/// falls with its hop and how the reach divides, the rings it is drawn with, the steps the dim's focus
/// is snapped to, and how long the pointer rests, the pulse's steps and the release take.
@MainActor
enum ReachStyle {
    /// What each hop past the first keeps of the one before: strength = `hopKeeps`^(hop − 1) × min(1, share).
    nonisolated static let hopKeeps = 0.6
    /// A ring's strength is drawn in steps of 1 / `ringSteps`, so the rings of one answer are a few groups each.
    nonisolated static let ringSteps = 40
    /// A ring under this strength is left out, and its shape sinks into the dimmed board.
    nonisolated static let faintest = 0.04
    /// A ring's width in view points at strength 1, and at none: 1 + 2.5 × strength.
    nonisolated static let widest: CGFloat = 3.5
    nonisolated static let narrowest: CGFloat = 1
    /// How opaque a row's mark is at no strength, from which it goes to 1: more than a ring keeps, since it is a thin line on a shape
    /// the dim fades with it, and a path is followed by its rows however far it goes.
    nonisolated static let rowFaintest: CGFloat = 0.5
    /// The ring round what the reach is held on (`ReachState.hold`), as wide as the strongest light's: the accent, a hover's and the
    /// selection's color, which no light is in.
    static let pinned = NSColor.controlAccentColor
    /// The strengths a shape kept by the dim is drawn at, past hop 1 (which is always 1): the nearest of
    /// these. People tell three or four ordered steps apart, and each step the core draws is a layer.
    nonisolated static let fadeSteps: [CGFloat] = [0.65, 0.35, 0.12]
    /// The most an arrow between two shapes of the reach that the reach didn't travel (a cycle's, two at
    /// one hop) is kept at, however near its ends: it isn't the reach's path, so it stays in view without
    /// competing with the arrows that are (on a dense board, full-strength ones read as patches of noise).
    nonisolated static let sparedMost: CGFloat = 0.35
    /// How long the pointer rests on a shape before the board dims and the rest of its reach shows.
    nonisolated static let rest: Duration = .milliseconds(150)
    /// How long nothing is hovered before the dim and the lights go.
    nonisolated static let release: Duration = .milliseconds(150)
    /// How much longer they stay where the pointer is on a part of a shape that another plugin answers to: what that lights comes as
    /// the release ends, from the dim there is, so the board isn't whole for a frame between the two.
    nonisolated static let handOver: Duration = .milliseconds(50)
    /// Whether the rest of the reach comes in a hop at a time (the pulse) rather than all at once.
    nonisolated static let pulses = true
    /// The pulse: each hop past the first arrives this long after the one before, at its own strength,
    /// so a shape only ever brightens; those from `pulseTiers` on together, settled as they arrive.
    nonisolated static let pulseStep: Duration = .milliseconds(80)
    /// The tiers the pulse brings in: hops 1, 2, 3, and 4 and beyond.
    nonisolated static let pulseTiers = 4
    /// The pulse's last step, every tier shown: settled.
    nonisolated static let settledStep = pulseTiers - 1
    /// How long commits must have stopped before the reach is asked again (as the panel's lists wait).
    nonisolated static let settle: Duration = .milliseconds(100)

    /// What a share of the reach counts for, followed from `subject`: itself from a shape as a whole, whose reach thins out as it
    /// spreads; from a row, nothing. A request doesn't divide among what each step of it does (a method that writes two tables
    /// writes both), so what is in it is told by its hop alone, however much the methods on the way do.
    nonisolated static func counted(_ share: Double, from subject: PartAddress) -> Double { subject.part == nil ? share : 1 }

    /// A shape's strength from its hop (1 and on) and its share of the reach.
    nonisolated static func strength(hop: Int, share: Double) -> Double {
        guard hop > 1 else { return 1 }
        return pow(hopKeeps, Double(hop - 1)) * min(1, max(0, share))
    }

    /// What the farthest of a told light keeps: it was asked for by name, so all of it is to be seen, where a hover's thins out to nothing.
    nonisolated static let toldFaintest = 0.3

    /// How strong a told light lights what is this far: by its hop alone. How many each step leads to says nothing of what was asked.
    nonisolated static func told(hop: Int) -> Double { max(strength(hop: hop, share: 1), toldFaintest) }

    /// The ring step a strength is drawn at, 1 to `ringSteps`; nil for one under `faintest`.
    nonisolated static func ringStep(_ strength: Double) -> Int? {
        guard strength >= faintest else { return nil }
        return min(ringSteps, max(1, Int((strength * Double(ringSteps)).rounded())))
    }

    /// A ring step's strength.
    nonisolated static func strength(ofStep step: Int) -> CGFloat { CGFloat(step) / CGFloat(ringSteps) }

    /// A ring's width at a strength, in view points.
    nonisolated static func width(_ strength: CGFloat) -> CGFloat { narrowest + (widest - narrowest) * strength }

    /// The strength the dim keeps a shape at: 1 for hop 1, else the nearest of `fadeSteps`.
    nonisolated static func fade(hop: Int, strength: Double) -> CGFloat {
        guard hop > 1, strength < 1 else { return 1 }
        let s = CGFloat(strength)
        return fadeSteps.min { abs($0 - s) < abs($1 - s) } ?? 1
    }

    /// A light's color on a row at a ring step: translucent by its strength, since a row lies on its shape's paper, light on the
    /// dark canvas too, where a color mixed toward the canvas would stand out the more the fainter it is.
    nonisolated static func rowColor(_ color: NSColor, step: Int) -> NSColor {
        step < ringSteps ? color.fading(to: rowFaintest + (1 - rowFaintest) * strength(ofStep: step)) : color
    }

    /// A light's color at a ring step: mixed toward the canvas by its strength, opaque, so an arrow's
    /// own line doesn't show through its cover, in either appearance.
    nonisolated static func color(_ color: NSColor, step: Int) -> NSColor {
        guard step < ringSteps else { return color }
        let strength = Double(strength(ofStep: step))
        return NSColor(name: nil) { appearance in
            let resolved = NSColor.resolved(in: appearance) { color }
            var rgb: RGB?
            appearance.performAsCurrentDrawingAppearance { rgb = RGB(resolved.cgColor) }
            guard let rgb else { return resolved }
            return NSColor(rgb.over(Swatch.canvas[dark: appearance.isDark], alpha: strength))
        }
    }
}
