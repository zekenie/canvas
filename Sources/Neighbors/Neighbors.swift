import AppKit
import Canvas
import Keyboard
import Palette
import Selection

extension PluginID {
    public static let neighbors: PluginID = "neighbors"
}

/// Neighbors: hover a shape, on the canvas or by its row in the table of contents, and everything it
/// leads to is outlined in a color that says how, each shape fading with its distance, and the rest of
/// the board dimmed once the pointer rests (`ReachState`); hover one row of it that stands alone (an
/// API's endpoint) and what that row leads to is, row to row; select one and its panel lists what is
/// connected to it, one step away and by how (`NeighborDetailsPlugin`). A **light** is one color, a
/// title, the keys held while hovering that show it and the question that finds its shapes
/// (`NeighborLight`): the shapes it points to (a plain hover), the shapes that point to it (⌥), what it
/// mentions and what mentions it (⌃⌥). The questions are queries, asked of the query engine for the
/// shape hovered (one step for the panel's lists, the step repeated for the reach), so what counts as a
/// neighbor is the graph's and the lights' to say, never this module's: it knows no kind, edge type or
/// concern, and the plugins that own the edges contribute the lights (`registrar.neighborLight`:
/// arrows' are Arrows', mentions' are Mentions', and each says its keys). A shape in two lights shown
/// together has a ring for each; a shape on another board lights the card that holds it on the board
/// shown. The core strokes the outlines (`Outlines.tinted`) and the minimap fills the same shapes, so
/// connected shapes off screen show there too. A surface: what an edge's owner shows its edges on.
public struct NeighborLight: Sendable {
    /// What the panel calls the shapes it matches, as the head of their list ("Points To").
    public var title: String
    /// What the shapes it matches are outlined in.
    public var color: NSColor
    /// The keys held while hovering that show it: none for a plain hover, `.option` for ⌥. Hovering
    /// shows the lights whose keys are exactly those held of the keys some light names, so a key no
    /// light names (⇧ for a click that adds to the selection) changes nothing. The panel lists every
    /// light whatever is held.
    public var keys: Modifiers
    /// Which way it runs from its subject, which a told light asks by (`ReachState.reach(of:downstream:upstream:)`); nil for one that
    /// is neither, as mentions. No two lights that serve shapes claim one.
    public var direction: NeighborDirection?
    /// The query that finds the shapes at the other end, one step, given the selector that names what it
    /// is asked of: `:scope` for the shape hovered, and for each the reach steps from (or the row of it:
    /// an edge word anchored at it alone then reads that row's edges), and `#`, then its id, for the one
    /// selected. What's outlined at hop 1 and what the panel lists, and the step the reach repeats.
    public var query: @Sendable (String) -> String
    /// The query that finds what runs between the shape and those (an arrow), given the same
    /// selector: outlined with them, in the same color, and never listed. Nil for none.
    public var between: (@Sendable (String) -> String)?
    /// A line under a listed shape's name, from the shape the list is of and the listed one (a
    /// mentioner's text around its mention). Nil for none. Asked of the rows in view, as each is
    /// drawn, so it reads what's kept, never a board.
    /// The subject is the shape, or the row (`PartAddress.part`), whose list it is.
    public var caption: (@MainActor @Sendable (_ editor: CanvasEditor, _ subject: PartAddress, _ neighbor: ShapeID) -> String?)?
    /// The query that finds the shapes ⌘'s numbers go to from a shape (`HopState`), given the selector that names it, as `query` is:
    /// what the person sees it joined to, so an arrow's far end and never what a stand-in stands for. Nil, as by default, for a
    /// light the numbers don't follow.
    public var hops: (@Sendable (String) -> String)?
    /// What it's asked about: shapes (hovered, and selected), rows (a row selected, whose panel lists its connections: `#S::part(R)`
    /// is the selector its query is given), or both. Shapes, by default. Hovering asks only those that serve shapes, of a shape or of
    /// the row of it under the pointer, and a row's list only those that serve rows.
    public var serves: NeighborSubjects
    /// Whether the panel lists its matches under its title. False for one another light lists already, shown by other keys; such a
    /// light stands after the listed ones in the registry, so a listed one's place in it is the same with it or without.
    public var isListed: Bool

    public init(_ title: String, color: NSColor, keys: Modifiers = [], direction: NeighborDirection? = nil, serves: NeighborSubjects = .shapes,
                isListed: Bool = true, query: @escaping @Sendable (String) -> String, between: (@Sendable (String) -> String)? = nil,
                caption: (@MainActor @Sendable (_ editor: CanvasEditor, _ subject: PartAddress, _ neighbor: ShapeID) -> String?)? = nil,
                hops: (@Sendable (String) -> String)? = nil) {
        self.title = title
        self.color = color
        self.keys = keys
        self.direction = direction
        self.serves = serves
        self.isListed = isListed
        self.query = query
        self.between = between
        self.caption = caption
        self.hops = hops
    }

    /// The selector that names a subject in a light's query: `#` and the shape's id, and for a row `::part(` and its id `)`, the
    /// query language's (an edge word's anchor takes it).
    public static func selector(of subject: PartAddress) -> String {
        subject.part.map { "#\(subject.shape)::part(\($0))" } ?? "#\(subject.shape)"
    }

    /// The query whose matches are outlined: the shapes at the other end, and what runs between.
    public func lit(_ selector: String) -> String {
        between.map { "\(query(selector)), \($0(selector))" } ?? query(selector)
    }

    /// A light's color as one sRGB value (`0xRRGGBB`) in the light appearance and another in the
    /// dark, for a light whose color is chosen against both canvases rather than left to a system
    /// color.
    public static func color(light: Int, dark: Int) -> NSColor {
        NSColor(light: RGB(hex: UInt32(truncatingIfNeeded: light)), dark: RGB(hex: UInt32(truncatingIfNeeded: dark)))
    }
}

/// Which way a light runs from its subject: to what it points to, or to what points to it.
public enum NeighborDirection: Sendable, Equatable {
    case downstream, upstream
}

/// What a light is asked about: shapes, rows, or both (`NeighborLight.serves`).
public enum NeighborSubjects: Sendable, Equatable {
    case shapes, rows, both

    /// Whether it serves this subject: a shape (part nil), or a row.
    public func serves(_ subject: PartAddress) -> Bool {
        switch self {
        case .shapes: subject.part == nil
        case .rows: subject.part != nil
        case .both: true
        }
    }
}

/// The lights, each a plugin's (`registrar.neighborLight`), in plugin order: a shape's first light is
/// its first ring.
public enum NeighborLights {}

extension NeighborLights: ExtensionPoint {
    public typealias Contribution = NeighborLight
    public static var owner: PluginID { .neighbors }
    public static func summary(of _: NeighborLight, for _: ShapeTarget) -> String { "neighbor light" }

    /// One light of those that serve shapes for each way: a told light has one color each way.
    public static func check(_ registry: Registry) throws(RegistryError) {
        var claimed: [NeighborDirection: String] = [:]
        for light in registry.neighborLights where light.serves != .rows && light.isListed {
            guard let direction = light.direction else { continue }
            if let other = claimed.updateValue(light.title, forKey: direction) {
                throw .invalid(point: "NeighborLights", reason: "\(other) and \(light.title) both run \(direction)")
            }
        }
    }
}

extension PluginRegistrar {
    /// A light: hovering a shape with `keys` held (none, a plain hover) outlines the matches of
    /// `query`, and of `between`, in `color`, and the shape's panel lists the matches of `query` under
    /// `title` (`NeighborDetailsPlugin`), each with `caption`'s line under it if it gives one. Each
    /// query is given the selector that names the shape (`#` and its id) and returns a query in the
    /// query language, written from the edge types' ids, never as literals. Lights are in plugin
    /// order, and a plugin's in the order it gives them. A light shown with keys is said beside it
    /// with `registrar.keyHint(…, while: .pointer)`, once for its keys, for the Keyboard Shortcuts
    /// window.
    ///
    /// `direction` says which way it runs from its subject (`NeighborLight.direction`), for a told light and for the lines a plugin
    /// draws itself (`CanvasEditor.lineTint`). `isListed` false leaves it out of the panel's lists and a told light.
    ///
    /// `serves` says whether a shape, a row (a row selected: its panel's Connections tab), or both are what it's asked about: a light
    /// for rows is given `#S::part(R)`, and hovering never asks it. `hops`: the query of the shapes ⌘'s numbers go to (`NeighborLight.hops`),
    /// in this light's color; nil for a light they don't follow.
    public mutating func neighborLight(
        _ title: String, color: NSColor, keys: Modifiers = [], direction: NeighborDirection? = nil, serves: NeighborSubjects = .shapes,
        isListed: Bool = true,
        query: @escaping @Sendable (String) -> String,
        between: (@Sendable (String) -> String)? = nil,
        caption: (@MainActor @Sendable (_ editor: CanvasEditor, _ subject: PartAddress, _ neighbor: ShapeID) -> String?)? = nil,
        hops: (@Sendable (String) -> String)? = nil
    ) {
        contribute(NeighborLight(title, color: color, keys: keys, direction: direction, serves: serves, isListed: isListed, query: query, between: between, caption: caption, hops: hops),
                   to: NeighborLights.self)
    }
}

extension Registry {
    /// The lights plugins gave, in order.
    public var neighborLights: [NeighborLight] {
        let all = contributions(to: NeighborLights.self).map(\.value)
        return all.filter(\.isListed) + all.filter { !$0.isListed }
    }
}

/// The plugin: a service that follows what's hovered and asks the engine (`ReachState`), another that numbers what's beside the
/// selection while ⌘ is held (`HopState`) with the keys that go there, ⌘1 to ⌘9, and the
/// outlines they hand the core, the numbers' in the hover's place while they show. Needs `QueriesPlugin` and `TopologyPlugin` to light anything,
/// `SelectionPlugin` for something to hover (the table of contents' rows set Selection's hover too),
/// and a light from some plugin; without any of them it does nothing.
public struct NeighborsPlugin: ListedPlugin {
    /// The settings its editors read; nil for the app's (`ReachSettings.app`, the system's).
    private let settings: ReachSettings?

    public init() { settings = nil }
    /// With settings of the caller's own: a test's.
    public init(reach settings: ReachSettings) { self.settings = settings }
    public var id: PluginID { .neighbors }

    public func register(into registrar: inout PluginRegistrar) {
        let own = settings
        // Hovering asks about a shape: the lights that serve rows alone aren't asked.
        registrar.service { ReachState(editor: $0, lights: $0.registry.neighborLights.filter { $0.serves != .rows }, settings: own ?? .app) }
        registrar.service { HopState(editor: $0, lights: $0.registry.neighborLights.filter { $0.hops != nil }) }
        // Pinned, the lights stay under the numbers, which are in their own lights' colors.
        registrar.outlines { editor in
            guard let reach = editor.reach else { return Outlines() }
            return reach.held == nil && !reach.isToldShowing ? editor.hops?.outlines ?? reach.outlines : reach.outlines
        }
        registrar.overlay(HopOverlay())
        // The digit is the number row's key whatever the layout types there, and the keypad's.
        for number in 1...HopStyle.most {
            registrar.shortcut(KeyChord(Character("\(number)"), .command), HopStyle.goToNeighbor, when: { $0.canStepSelection }) { $0.hops?.hop(to: number) }
        }
        registrar.keyHint(HopStyle.holding, HopStyle.numberNeighbors, while: .canvas)
    }
}

extension CanvasEditor {
    /// What's lit for the shape hovered; nil without NeighborsPlugin.
    public var reach: ReachState? { service(ReachState.self) }
    /// The numbers ⌘ shows on what's beside the selection; nil without NeighborsPlugin.
    public var hops: HopState? { service(HopState.self) }
}
