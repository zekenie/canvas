import AppKit
import Canvas
import Neighbors
import Topology

extension PluginID {
    public static let arrowLights: PluginID = "arrow-lights"
}

/// Arrows' lights for Neighbors: hover a shape and what it points to is outlined in green, and with
/// ⌥ held what points to it in purple, the arrows between with them; its panel lists each under the light's
/// title, the arrows left out. A plugin value of its own, after Neighbors, so a list without
/// Neighbors leaves it out, and `ArrowPortsPlugin`, which declares the `arrow` edges its queries
/// name: in a list without that one the engine refuses both, and nothing lights.
///
/// - What it points to: the shapes an arrow out of it ends at, and what a reference stands for
///   (`arrow` and `stands-for`); for an arrow, the shape it ends at (`:end-of`). Between: the arrows
///   themselves (`:starts-at`).
/// - What points to it (⌥): the shapes an arrow into it starts at, and a reference that stands for it
///   when an arrow comes into the reference (it is on the way from where that arrow starts) or when it has
///   no arrows (it only names the shape). Not a reference that arrows only leave: they are the shape's own
///   arrows, and a board that draws its callers as references would light for each of them, as if the
///   caller were called back. For an arrow, the shape it starts at (`:start-of`). Between: those arrows
///   (`:ends-at`).
///
/// ⌘'s numbers (`HopState`) go to the same shapes by arrows alone: a reference pill is where its arrow goes, and what it stands for
/// a key of its own away (References' Go to Original, ⌘↓).
///
/// Neighbors asks each in the engine's resolved view of the edges and in the literal one, so a
/// reference's own arrows count, and so does what it stands for: an arrow into a reference is, to the
/// graph, an arrow into the shape, and drawn, one into the pill. The resolved view, where a reference
/// stands for its shape, leaves it no arrows, so which ones it has is asked `:as-drawn`.
public struct ArrowLightsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .arrowLights }

    public func register(into registrar: inout PluginRegistrar) {
        let arrow = ArrowEdge.id.rawValue, standing = StandingEdge.id.rawValue, link = LinkEdge.id.rawValue
        registrar.neighborLight(ArrowStyle.pointsTo, color: ArrowStyle.pointsToLight, direction: .downstream, query: {
            ":edge-from(\($0), \(arrow)|\(standing)|\(link)), :end-of(\($0), \(arrow))"
        }, between: {
            ":starts-at(\($0), \(arrow))"
        }, hops: {
            ":edge-from(\($0), \(arrow)|\(link)), :end-of(\($0), \(arrow))"
        })
        registrar.neighborLight(ArrowStyle.pointedToBy, color: ArrowStyle.pointedToByLight, keys: .option, direction: .upstream, query: {
            ":edge-to(\($0), \(arrow)|\(link)), :edge-to(\($0), \(standing)):as-drawn(:edge-from(*, \(arrow)), :not(:edge-to(*, \(arrow)))), :start-of(\($0), \(arrow))"
        }, between: {
            ":ends-at(\($0), \(arrow))"
        }, hops: {
            ":edge-to(\($0), \(arrow)|\(link)), :start-of(\($0), \(arrow))"
        })
        // What links to a page by its words lights on a plain hover too: a link is read from the file it names as much as from
        // the words that name it (a skill's reference file, hovered, shows the sections that send Claude there). Listed once, above.
        registrar.neighborLight(ArrowStyle.pointedToBy, color: ArrowStyle.pointedToByLight, direction: .upstream, isListed: false, query: {
            ":edge-to(\($0), \(link))"
        })
        registrar.keyHint("⌥ Hover", "Show What Points to It", while: .pointer)
        registrar.pinsLights(with: .option, "Pin What Points to It")
    }
}

/// The lights' colors, chosen in a design audit with Mentions' two (`MentionStyle`), from renders of
/// the four over both canvases, a fixed sRGB value for each appearance rather than a system color:
/// each is clear of Validation's red and orange and of Find's orange (so a lit shape never reads as
/// one with an issue or a hit), is not the accent (the selection's and a hover's color), and is at
/// least 3:1 against the canvas in the light and the dark. The two purples, this one and what
/// mentions a shape, are close for some color-vision deficiencies.
extension ArrowStyle {
    /// The lights' titles, over their lists in a shape's panel.
    nonisolated static let pointsTo = "Points To"
    nonisolated static let pointedToBy = "Pointed To By"
    /// What a shape points to, and the arrows out of it: green.
    static let pointsToLight = NeighborLight.color(light: 0x07933B, dark: 0x2FD359)
    /// What points to it, and the arrows into it: purple.
    static let pointedToByLight = NeighborLight.color(light: 0x8C21A4, dark: 0xB851FD)
}
