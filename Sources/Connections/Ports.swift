import AppKit
import Canvas
import CanvasRPC
import Selection
import Topology

/// Ports, as a plugin (data-canvas's): drag targets just outside the sides of a hovered shape, each a
/// dot, from which a drag draws a connection (an arrow) that may end only on a shape that takes its
/// channel. A channel is a kind of connection, declared by the plugin that owns what it means
/// (`registrar.channel(NoteLink.self)`); a kind has ports on the channels it opts into
/// (`note.ports(NoteLink.self)`), and a connection drawn on one keeps it (`ChannelProperty`). What a
/// connection is, is the connector's business: one plugin draws them (`registrar.connects(Arrow.self,
/// edgeType: ArrowEdge.self) { … }`, `ArrowPortsPlugin`'s), and the ports code reads no arrow. A
/// connection bound at both ends is an edge in Topology's graph, of its channel's type (each channel
/// is an edge type, under the family the connector names), or the family's without one. The dots
/// are canvas buttons (Selection's `CanvasButtons`), dragged rather than clicked.
extension PluginID {
    public static let ports: PluginID = "ports"
}

// MARK: Channels

/// A channel's id: what a connection drawn on the channel keeps (`ChannelProperty`), so never changed
/// once shipped. Only its channel type writes it (`static let id: ChannelID = "note-link"`); the
/// build's id audit refuses another module that writes it without depending on the channel's.
public struct ChannelID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public var description: String { rawValue }
}

extension ChannelID {
    /// What a person calls the connections on it, in the plural, from its id: "note links" for
    /// `note-link`. A line of the panel says it ("“Order” doesn’t take note links.").
    public var pluralName: String { rawValue.replacingOccurrences(of: "-", with: " ") + "s" }
}

extension EdgeTypeID {
    /// A channel's edge type: the same name, so a connection's type is the channel it keeps.
    init(_ channel: ChannelID) { self.init(rawValue: channel.rawValue) }
}

extension ChannelID: SchemaDescribed {
    /// A string: the channels are whatever plugins declare, so a schema can't list them.
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "minLength": 1, "description": "The kind of connection it is: a channel some plugin declares."]
    }
}

/// A kind of connection (data-canvas's channel): what a drag from a port draws, and what may take it.
/// The type is the key: the plugin that owns what it means declares it (`registrar.channel(C.self)`),
/// and kinds have ports on it (`x.ports(C.self)`), so both import that plugin's module.
///
///     public enum NoteLink {}
///     extension NoteLink: Channel {
///         public static let id: ChannelID = "note-link"
///         public static var color: NSColor { .systemBrown }
///         public static let summary: String? = "an arrow drawn on the note-link channel"
///     }
public protocol Channel {
    /// What a connection drawn on it keeps: never change it once shipped.
    static var id: ChannelID { get }
    /// Its ports' dots. Computed (`static var`), as colors aren't `Sendable`. Default: gray.
    static var color: NSColor { get }
    /// What a connection drawn on it is, in one line: its edge type's summary (`EdgeType.summary`).
    /// Nil (the default): nothing said.
    static var summary: String? { get }
    /// Whether a kind with ports on every channel (`portsOnEveryChannel`: a subboard, which connects to anything with
    /// ports) has ports on it too: true (the default) for a channel any shape may be at an end of; false for one only the
    /// kinds that opt into it are (a key, column to column: a subboard takes no keys). A stand-in's ports on every channel
    /// (a reference's) include it all the same, since what it stands for decides.
    static var isOnEveryChannel: Bool { get }
    /// Whether every kind with dots on its sides starts connections on it too (`.source`, on its dots' sides, after the channels
    /// it has ports on), so a note or a frame may start one though nothing about it opted in: the kit's `calls`, which any shape
    /// may make of an endpoint. False by default.
    static var anyKindMayStart: Bool { get }
    /// What a connection on it is called (`writes`): its pill on the line, in `tint`, and its row in the list a release opens
    /// where several fit. Nil (the default): no pill, and never offered (a key, a note link).
    static var title: String? { get }
    /// Whether one connection on it says the title on its line: true (the default). False for what an arrow between its ends means
    /// unless it says otherwise (a call, from a method to a method), which would be the same word on every line of a board: it's
    /// said where several are drawn as one ("calls · 9"), in lists, and by VoiceOver.
    static var isSaidOnLine: Bool { get }
    /// The pill's capsule, white text on it, the same in both appearances; nil (the default): its dots' `color`.
    static var tint: NSColor? { get }
}

extension Channel {
    public static var color: NSColor { .systemGray }
    public static var summary: String? { nil }
    public static var isOnEveryChannel: Bool { true }
    public static var anyKindMayStart: Bool { false }
    public static var title: String? { nil }
    public static var isSaidOnLine: Bool { true }
    public static var tint: NSColor? { nil }
}

/// What a connection drawn on a channel knows: which it is. An added property the connector's kind
/// opts into (`registrar.connects`), with no default, so a connection made any other way (`canvas
/// draw`'s `channel: none`) has none, and binds wherever it's let to.
public enum ChannelProperty {}

extension ChannelProperty: ShapeProperty {
    public static let key: PropertyKey = "channel"
    public static var defaultValue: ChannelID? { nil }
}

/// A channel as declared: `Channels` stores one per channel.
@MainActor
public struct ChannelDeclaration {
    public let id: ChannelID
    let color: NSColor
    /// Whether kinds with ports on every channel have ports on it (`Channel.isOnEveryChannel`).
    let isOnEveryChannel: Bool
    /// Whether every kind with dots starts connections on it (`Channel.anyKindMayStart`).
    var anyKindMayStart = false
    /// What a connection on it is called, whether one alone says so on its line, and its pill's capsule (`Channel.title`,
    /// `isSaidOnLine`, `tint`).
    var title: String? = nil
    var isSaidOnLine = true
    var tint: NSColor? = nil
}

/// The channels plugins declare. Each id once: two declarations of one is `RegistryError.conflict`.
public enum Channels {}

extension Channels: KeyedExtensionPoint {
    public typealias Contribution = ChannelDeclaration
    public static var owner: PluginID { .ports }
    public static func uniqueKeys(of channel: ChannelDeclaration, for _: ShapeTarget) -> [AnyHashable] { [ChannelKey(id: channel.id)] }
    public static func summary(of channel: ChannelDeclaration, for _: ShapeTarget) -> String { "channel \(channel.id)" }
}

struct ChannelKey: Hashable, CustomStringConvertible {
    let id: ChannelID
    var description: String { "channel \(id)" }
}

// MARK: Ports

/// A side of a shape's bounds, where a port's dot sits, just outside its middle.
public enum PortSide: CaseIterable, Hashable, Sendable {
    case top, right, bottom, left
}

/// What a kind's ports on a channel do (data-canvas's port end).
public enum PortRole: Hashable, Sendable {
    /// Its dots start connections, and connections end on it: the default.
    case both
    /// Its dots start connections; none ends on it.
    case source
    /// Connections end on it; it has no dots.
    case target

    /// Whether a kind with this role may be `role`: where a connection starts (`.source`), where it
    /// ends (`.target`), or either (`.both`, which only a kind whose ports do both may be).
    public func allows(_ role: PortRole) -> Bool { self == .both || self == role }

    /// What a shape that stands for others is, taking the ports of what it stands for: what both
    /// allow. `.both` with a role is that role; nil for connections that only start and ones that
    /// only end, which nothing both are can be.
    func shared(with other: PortRole) -> PortRole? {
        if self == .both { return other }
        return other == .both || other == self ? self : nil
    }
}

/// A kind's ports on one channel, from `x.ports(C.self, sides:role:)`, or on every channel there is,
/// from `x.portsOnEveryChannel(sides:role:)` (`channel` nil: the port table expands it, when it's
/// built, to every channel the registry declares); or on its parts (`x.partPorts(C.self, role:)`:
/// `onParts`, a dot at each end of the row the pointer is on, and connections ending on a row); or on no
/// channel (`x.joinsAnything(sides:)`: `joinsAnything`, `channel` nil). Only the sugar makes one.
@MainActor
public struct PortContribution {
    let channel: ChannelID?
    let sides: [PortSide]
    let role: PortRole
    var onParts = false
    /// Its shapes join any other with a plain connection where the pair shares no channel, from a dot on each of `sides`.
    var joinsAnything = false
    /// Whether those dots are its parts' (`PartFrame.isConnectable`), level with each, where it has any.
    var joinsAtParts = false
    /// Whether a shape's dots show now with no pointer near, in the accent: where dragging from one is something to be told of.
    var showsAtRest: (@MainActor (ShapeID, CanvasEditor) -> Bool)?
}

/// Which kinds have ports, on which channels, where. One contribution per kind and channel, its rows and the shape as a whole said
/// apart; a kind may have ports on several.
public enum ShapePorts {}

extension ShapePorts: KeyedExtensionPoint {
    public typealias Contribution = PortContribution
    public static var owner: PluginID { .ports }
    public static func uniqueKeys(of ports: PortContribution, for target: ShapeTarget) -> [AnyHashable] {
        [PortKey(target: target, channel: ports.channel, joinsAnything: ports.joinsAnything, onParts: ports.onParts)]
    }
    public static func summary(of ports: PortContribution, for target: ShapeTarget) -> String {
        "ports " + (ports.joinsAnything ? "joining anything" : ports.channel.map(\.rawValue) ?? "on every channel") + (ports.onParts ? " on rows" : "")
            + (target == .any ? "" : " → \(target)")
    }

    /// Every channel a kind has ports on is declared, and the connector's own kind has none: a
    /// connection doesn't start or end on another; only a kind with parts (`PartedShape`) has ports on its parts; and one with a
    /// channel on its rows and on the shape as a whole has it in one role.
    public static func check(_ registry: Registry) throws(RegistryError) {
        let declared = Set(registry.contributions(to: Channels.self).map(\.value.id))
        let connector = registry.connectorKind
        var roles: [PortKey: PortRole] = [:]
        for ports in registry.contributions(to: ShapePorts.self) {
            if let channel = ports.value.channel {
                let other = PortKey(target: ports.target, channel: channel, joinsAnything: false, onParts: !ports.value.onParts)
                if let role = roles[other], role != ports.value.role {
                    throw .invalid(point: "ShapePorts", reason: "\(ports.pluginID) gives \(ports.target) ports on channel \(channel) in one role on its rows and another as a whole")
                }
                roles[PortKey(target: ports.target, channel: channel, joinsAnything: false, onParts: ports.value.onParts)] = ports.value.role
            }
            if ports.value.onParts, case .kind(let kind) = ports.target, !registry.partedKinds.contains(kind) {
                throw .invalid(point: "ShapePorts", reason: "\(ports.pluginID) gives \(kind) ports on its parts, but its shapes have none (PartedShape)")
            }
            if let channel = ports.value.channel, !declared.contains(channel) {
                throw .invalid(point: "ShapePorts", reason: "\(ports.pluginID) gives \(ports.target) ports on channel \(channel), which no installed plugin declares")
            }
            if let connector, ports.target == .kind(connector) {
                throw .invalid(point: "ShapePorts", reason: "\(ports.pluginID) gives \(connector) ports, but it's what connections are")
            }
        }
    }
}

struct PortKey: Hashable, CustomStringConvertible {
    let target: ShapeTarget
    /// Nil: on every channel, or on none (`joinsAnything`).
    let channel: ChannelID?
    let joinsAnything: Bool
    /// On its rows, said apart from the shape as a whole: a kind may have a channel on both.
    let onParts: Bool
    var description: String {
        "\(target)'s ports " + (joinsAnything ? "joining anything" : "on " + (channel.map(\.rawValue) ?? "every channel")) + (onParts ? " on rows" : "")
    }
}

// MARK: The connector

/// A drag from a port, as the connector gets it: where it starts, and on what it may be drawn.
public struct Connection: Sendable {
    /// The shape whose port was pressed: where the connection starts.
    public let shape: ShapeID
    public let side: PortSide
    /// The part of it the dot was at (a row: `partPorts`), the connection starting there; nil for a dot on a side.
    public let part: PartID?
    /// The channels of the port pressed, in the port table's order (plugin order, as
    /// `registry.dotChannels(of:side:)` has them). A connection is drawn on the first of them the shape it
    /// ends on takes (`CanvasEditor.channel(of:endingAt:)`); on one that takes none it ends only where one of
    /// the two joins anything (`joinsAnything`), drawn plain, on no channel (`CanvasEditor.ending(of:at:point:)`).
    /// None: a dot a kind that joins anything has on a side of no channel's.
    public let channels: [ChannelID]
    /// Where the press was, in world units.
    public let origin: CGPoint

    public init(shape: ShapeID, side: PortSide, part: PartID? = nil, channels: [ChannelID], origin: CGPoint) {
        self.shape = shape
        self.side = side
        self.part = part
        self.channels = channels
        self.origin = origin
    }
}

/// A connection asked for without a drag (`registry.connection(_:existing:in:)`): from which shape
/// to which, aimed at which of their sides (none: where the connector aims by itself, an arrow at
/// the shape's center), on which channel (none: a plain connection, as one drawn some other way),
/// and whether it has a head at its start as well as its end. The caller chooses the channel, as a
/// drag from a port would (`dotChannels`, `takes`), and the sides (`portSides`).
public struct ConnectionRequest: Hashable, Sendable {
    public var from: ShapeID
    public var to: ShapeID
    public var fromSide: PortSide?
    public var toSide: PortSide?
    /// The part of `from` it starts at (a row), and of `to` it ends at; nil for the shapes as wholes.
    public var fromPart: PartID?
    public var toPart: PartID?
    public var channel: ChannelID?
    public var bothHeads: Bool
    /// The connections already joining the pair, for a new arrow aimed at both centers, which is bent apart
    /// from them (into the first offset none of them holds); nil: read when it is made. A run of `canvas draw` says it: it has arrows of its own the
    /// file doesn't hold yet.
    public var beside: [ShapeID]?
    /// Whether a new connection's line goes round the shapes between its ends, as one a person makes does. `canvas draw` says no: it
    /// lays its connections out before the shapes are placed, and sends one that would cross something through a stand-in.
    public var goesRound: Bool

    public init(from: ShapeID, to: ShapeID, fromSide: PortSide? = nil, toSide: PortSide? = nil, fromPart: PartID? = nil, toPart: PartID? = nil,
                channel: ChannelID? = nil, bothHeads: Bool = false, beside: [ShapeID]? = nil, goesRound: Bool = true) {
        self.goesRound = goesRound
        self.beside = beside
        self.fromPart = fromPart
        self.toPart = toPart
        self.from = from
        self.to = to
        self.fromSide = fromSide
        self.toSide = toSide
        self.channel = channel
        self.bothHeads = bothHeads
    }
}

/// What draws connections: its kind, which opts into `ChannelProperty`; which shapes it can start
/// from and end on; for a drag from a port, the session that draws one; and, to connect shapes
/// without a drag, how it makes (or changes) one and reads where one runs. Only the sugar makes one.
@MainActor
public struct ConnectorContribution {
    let kind: ShapeKind
    let canConnect: @MainActor (ShapeID, ShapeContext) -> Bool
    let make: (@MainActor (ConnectionRequest, AnyShapeRecord?, ShapeContext) -> AnyShapeRecord?)?
    let ends: (@MainActor (AnyShapeRecord) -> (from: ShapeID, to: ShapeID)?)?
    let begin: @MainActor (Connection, CanvasEditor) -> (any Session)?
    /// The parts (rows) a connection's start and end are bound to, nil each for a whole shape.
    var parts: (@MainActor (AnyShapeRecord) -> (from: PartID?, to: PartID?))? = nil
    /// Where a connection's line runs, as points along it.
    var line: (@MainActor (AnyShapeRecord, ShapeContext) -> [CGPoint])? = nil
    /// The kind's properties that say how that line runs (an arrow's `bend`).
    var lineKeys: [String] = []
    /// The kind's property that, true, paints a connection behind the shapes it passes (an arrow's `behind`).
    var behindKey: String? = nil
    /// Whether a connection runs as one made by name does: its line bent, and its end aimed, by nobody.
    var isUnaimed: (@MainActor (AnyShapeRecord) -> Bool)? = nil
    /// The family of edges its connections are (Topology's): each channel's edge type is under it.
    let edgeType: EdgeTypeID
}

/// Who draws connections: at most one plugin. Without one, no shape shows ports.
public enum Connectors {}

extension Connectors: KeyedExtensionPoint {
    public typealias Contribution = ConnectorContribution
    public static var owner: PluginID { .ports }
    public static func uniqueKeys(of _: ConnectorContribution, for _: ShapeTarget) -> [AnyHashable] { ["the connector"] }
    public static func summary(of connector: ConnectorContribution, for _: ShapeTarget) -> String { "connector → \(connector.kind)" }
}

// MARK: Sugar

extension ShapeRegistrar {
    /// Gives this kind ports on `channel`: a dot just outside the middle of each of `sides`, shown as
    /// the pointer comes near one of its shapes in the select tool, from which a drag draws a
    /// connection on the channel (unless `role` is `.target`); and connections on it may end on its
    /// shapes (unless `role` is `.source`). `note.ports(NoteLink.self)` is on all four sides, and
    /// `note.ports(NoteLink.self, sides: [.left, .right])` on two.
    public mutating func ports<C: Channel>(_ channel: C.Type, sides: [PortSide] = PortSide.allCases, role: PortRole = .both) {
        contribute(PortContribution(channel: C.id, sides: sides, role: role), to: ShapePorts.self)
    }

    /// Gives this kind ports on every channel an installed plugin declares (the port table expands
    /// it, in plugin order, when it's built), as `ports` does one, so the kind names none: a kind
    /// can't import the plugins that own the channels. For a kind that stands for other shapes,
    /// whose instance-level ports follow what it stands for (`CanvasEditor.channel(of:endingAt:)`):
    /// `x.portsOnEveryChannel(sides: [.left, .right])`. And for a kind that connects to anything
    /// that has ports, after the channel of its own (a subboard's: `x.ports(SubboardLink.self)`,
    /// then `x.portsOnEveryChannel()`), so its dots are its own channel's and a drag to another of
    /// its kind is drawn on it. An earlier contribution of the kind's on a channel is its only one
    /// there.
    public mutating func portsOnEveryChannel(sides: [PortSide] = PortSide.allCases, role: PortRole = .both) {
        contribute(PortContribution(channel: nil, sides: sides, role: role), to: ShapePorts.self)
    }

    /// Gives this kind's parts (its rows: the kind must be a `PartedShape`) ports on `channel`: the row the pointer is on
    /// shows a dot at each end, from which a drag draws a connection on the channel starting at that row (unless `role` is
    /// `.target`); and a connection on it ending on one of its shapes binds the row under its end (unless `role` is
    /// `.source`). A table's columns: `table.partPorts(ForeignKey.self)`. With `ports` on the same channel besides, its shapes take
    /// it as a whole too: at the line they have of their own over their rows, or where they show no row (the kit's class).
    public mutating func partPorts<C: Channel>(_ channel: C.Type, role: PortRole = .both) {
        contribute(PortContribution(channel: C.id, sides: [], role: role, onParts: true), to: ShapePorts.self)
    }

    /// Lets this kind's shapes be joined to any other, either way round, whatever the other opted into: on a channel where the
    /// two share one, as ever, and plain, on none, where they don't. It gives each of `sides` that starts no channel a dot of its
    /// own, gray, from which a drag draws a plain connection. For a kind whose channels say what some of its connections mean
    /// (a table's key) and whose other connections are worth drawing too (a note about the table): `table.joinsAnything(sides:
    /// [.top, .bottom])`. A connection never joins a shape and what it holds, nor ends on a connection, as ever.
    public mutating func joinsAnything(sides: [PortSide] = PortSide.allCases) {
        contribute(PortContribution(channel: nil, sides: sides, role: .both, joinsAnything: true), to: ShapePorts.self)
    }
}

extension PluginRegistrar {
    /// Declares a channel this plugin owns, so kinds can have ports on it, and its edge type
    /// (Topology's, of the same name, with the channel's summary), under the family of edges the
    /// connector draws (a root without a connector): a connection drawn on it is an edge of that type.
    public mutating func channel<C: Channel>(_ channel: C.Type) {
        contribute(ChannelDeclaration(id: C.id, color: C.color, isOnEveryChannel: C.isOnEveryChannel, anyKindMayStart: C.anyKindMayStart,
                                      title: C.title, isSaidOnLine: C.isSaidOnLine, tint: C.tint ?? (C.title == nil ? nil : C.color)), to: Channels.self)
        edgeType(EdgeTypeID(C.id), parent: { $0.connector?.edgeType }, summary: C.summary)
    }

    /// Ports on `channel` for a kind another plugin registers, as `ports` on a kind's own
    /// registrar.
    public mutating func ports<K: ShapeProps, C: Channel>(_ kind: K.Type, on channel: C.Type, sides: [PortSide] = PortSide.allCases,
                                                          role: PortRole = .both) {
        contribute(PortContribution(channel: C.id, sides: sides, role: role), to: ShapePorts.self, for: .kind(K.kind))
    }

    /// Ports on every channel for a kind another plugin registers, as `portsOnEveryChannel` on a
    /// kind's own registrar.
    public mutating func portsOnEveryChannel<K: ShapeProps>(_ kind: K.Type, sides: [PortSide] = PortSide.allCases, role: PortRole = .both) {
        contribute(PortContribution(channel: nil, sides: sides, role: role), to: ShapePorts.self, for: .kind(K.kind))
    }

    /// Ports on `channel` on the parts of a kind another plugin registers, as `partPorts` on a kind's own registrar.
    public mutating func partPorts<K: ShapeProps, C: Channel>(_ kind: K.Type, on channel: C.Type, role: PortRole = .both) {
        contribute(PortContribution(channel: C.id, sides: [], role: role, onParts: true), to: ShapePorts.self, for: .kind(K.kind))
    }

    /// Lets a kind another plugin registers be joined to anything, as `joinsAnything` on a kind's own registrar.
    /// `atParts`: a shape with parts that can be joined to (`PartFrame.isConnectable`) has its left and right dots at one of them, not at
    /// its middle: the one the pointer is on, else its last (a prompt's answers: what's dragged out is one of them).
    /// While `showsAtRest` is true of one of its shapes, its dots show there with no pointer near, in the accent.
    public mutating func joinsAnything<K: ShapeProps>(_ kind: K.Type, sides: [PortSide] = PortSide.allCases, atParts: Bool = false,
                                                      showsAtRest: (@MainActor (ShapeID, CanvasEditor) -> Bool)? = nil) {
        contribute(PortContribution(channel: nil, sides: sides, role: .both, joinsAnything: true, joinsAtParts: atParts, showsAtRest: showsAtRest), to: ShapePorts.self,
                   for: .kind(K.kind))
    }

    /// `K` is what connections are, and this plugin draws them: a drag from a port calls `begin` with
    /// the connection, for the session that draws it (nil to draw nothing), and `canConnect` says
    /// which shapes one can start from and end on (those it can attach to), in the document it's
    /// given (the editor's, or a transaction's). `K` opts into `ChannelProperty`, which a connection
    /// drawn on a channel sets. To connect shapes without a drag (`registry.connection`), `make`
    /// makes one as a request says, not inserted, with the request's channel set before it asks
    /// any rule; or, given an existing connection, changes it: only the sides the request names, and
    /// its heads, keeping the rest (its channel, its curve); nil if it can't. And `ends` reads which
    /// shapes a connection starts and ends on (nil unless both). Without them, a connection is only
    /// ever drawn from a port. `F` is the family of edges its connections are (Topology's), which
    /// this declares: a connection `ends` finds bound at both ends is one edge from the one to the
    /// other, of its channel's type (`F`'s child) or, drawn on none, of `F`; one without `ends`
    /// carries none. A channel no plugin declares (a file from a newer app) is kept as written, its
    /// type one nobody declares, unless it's another edge type's id (`mention`): a connection is
    /// never an edge of a type that isn't a channel's, so it's then of `F`.
    public mutating func connects<K: ShapeProps, F: EdgeType>(_ kind: K.Type, edgeType family: F.Type,
                                                              canConnect: @escaping @MainActor (ShapeID, ShapeContext) -> Bool,
                                                              make: (@MainActor (ConnectionRequest, AnyShapeRecord?, ShapeContext) -> AnyShapeRecord?)? = nil,
                                                              ends: (@MainActor (AnyShapeRecord) -> (from: ShapeID, to: ShapeID)?)? = nil,
                                                              parts: (@MainActor (AnyShapeRecord) -> (from: PartID?, to: PartID?))? = nil,
                                                              line: (@MainActor (AnyShapeRecord, ShapeContext) -> [CGPoint])? = nil, lineKeys: [String] = [],
                                                              behindKey: String? = nil,
                                                              isUnaimed: (@MainActor (AnyShapeRecord) -> Bool)? = nil,
                                                              begin: @escaping @MainActor (Connection, CanvasEditor) -> (any Session)?) {
        optIn(K.self, to: ChannelProperty.self)
        edgeType(F.self)
        contribute(ConnectorContribution(kind: K.kind, canConnect: canConnect, make: make, ends: ends, begin: begin, parts: parts, line: line, lineKeys: lineKeys, behindKey: behindKey, isUnaimed: isUnaimed,
                                         edgeType: F.id),
                   to: Connectors.self, for: .kind(K.kind))
        guard let ends else { return }
        let familyID = F.id
        edges(K.self) { record, registry, sink in
            guard let (from, to) = ends(record) else { return }
            var type = familyID
            if let channel = record[ChannelProperty.self] {
                let named = EdgeTypeID(channel)
                if registry.declares(channel) || !registry.declaresEdgeType(named) { type = named }
            }
            let ends = parts?(record)
            sink.emit(type, from: from, to: to, fromPart: ends?.from, toPart: ends?.to)
        }
    }
}

// MARK: Lookups (the rest are the port table's, `PortTable.swift`)

/// Where a connection let go on a shape ends, and on what.
public struct ConnectionEnding: Hashable, Sendable {
    /// At a row of the shape (the connector finds which, from the same point), not the shape as a whole.
    public let isAtPart: Bool
    /// The channel it's drawn on; nil for a plain connection.
    public let channel: ChannelID?

    public init(isAtPart: Bool, channel: ChannelID?) {
        self.isAtPart = isAtPart
        self.channel = channel
    }
}

extension CanvasEditor {
    /// The channel `connection` would be drawn on if it ended at `shape`: the first of its channels
    /// that `shape` takes as a target (as `registry.takes(_:_:as:)` has it for its kind; for a
    /// shape that stands for others, a reference, what it stands for now: `ports(of:)`); nil if it
    /// takes none (or it holds where the connection starts or is held by it: `mayConnect`, or it's
    /// kept aside). The shape it starts from is asked as any other: a drag let go back on it joins it
    /// to itself, which the connector draws as it says (arrows: a loop). Cheap enough to ask of each
    /// shape under the pointer: it reads the port table the editor keeps, a stand-in's, kept until
    /// what it stands for changes, and the two shapes' containers.
    public func channel(of connection: Connection, endingAt shape: AnyShapeRecord) -> ChannelID? {
        guard !shape.isOpaque, shapeContext.mayConnect(shape.id, connection.shape) else { return nil }
        return service(PortState.self)?.dropEntry(of: shape, on: connection.channels, as: .target)?.channel
    }

    /// Where `connection` would end if it were let go at `point` (world units) of `shape`, and on what: nil where it ends nowhere on
    /// it. On the first of its channels the shape takes (`channel(of:endingAt:)`), at the row at the point where it's taken on rows;
    /// else plain, where either shape joins anything (`joinsAnything`), at the row at the point only for rows that stand alone (an
    /// endpoint). A shape that has a line of its own over rows that stand alone (an API's server) is the shape as a whole there:
    /// what its rows take isn't taken, and a plain connection ends on it. Back on the shape it started at, a connection from a row
    /// is never plain. With no `point`, whether it may end somewhere on it. What the dots, the outlines of what a connection could
    /// end on and the connector's drag all go by.
    public func ending(of connection: Connection, at shape: AnyShapeRecord, point: CGPoint?) -> ConnectionEnding? {
        service(PortState.self)?.ending(of: connection, at: shape, point: point)
    }

    /// The channel `connection` is drawn on once its end is bound to `shape`, at `part` of it (a row) or as a whole: the first of
    /// its channels taken there (`takes(_:from:part:as:)`), nil for a plain one. Read from the binding, so it can't disagree with
    /// where the end is.
    public func channel(of connection: Connection, endingAt shape: AnyShapeRecord, part: PartID?) -> ChannelID? {
        connection.channels.first { takes($0, from: shape.id, part: part, as: .target) }
    }

    /// Whether two shapes may be joined by a connection on no channel because one of them joins anything (`joinsAnything`).
    public func joinsPlainly(_ a: AnyShapeRecord, _ b: AnyShapeRecord) -> Bool {
        service(PortState.self)?.joinsPlainly(a, b) ?? false
    }

    /// Whether `connection`, already drawn, may have its end in `role` (where it starts, `.source`;
    /// where it ends, `.target`) at `shape`, as far as what a stand-in stands for goes: for a
    /// stand-in (a reference), the connection's channel must be one it takes now in that role, the
    /// judgement a drag's end gets from `channel(of:endingAt:)`. True for any other shape, for a
    /// connection on no channel or one no plugin declares, and without ports (`PortsPlugin`). What
    /// the connector adds to its own rules when it re-aims an end, since the static rule lets any
    /// channel end at a stand-in.
    public func portsAllow(_ connection: AnyShapeRecord, as role: PortRole, at shape: AnyShapeRecord) -> Bool {
        service(PortState.self)?.allows(connection, as: role, at: shape) ?? true
    }

    #if DEBUG
    /// How many stand-ins' ports are kept (debug builds): one for each it was asked about, until it
    /// or its file goes (and, as what it stands for changes, they're worked out again).
    public var standingPortsKept: Int { service(PortState.self)?.standingPortsKept ?? 0 }
    #endif
}

extension ShapeContext {
    /// Whether a connection may join two shapes where they are: not when one holds the other, at any
    /// depth (a frame and a note in it, or a frame inside it), either way round. One between them
    /// would run from inside the one (an arrow aims its end at a shape that holds its other end at a
    /// point inside it), and the containment says already what it would. A port's drag ends on
    /// neither (`channel(of:endingAt:)`), Connect refuses the pair, `canvas draw` refuses the edge,
    /// and the connector keeps its ends to it (`ArrowPortsPlugin`'s rule). True for a shape and
    /// itself, which is another rule's. O(the shapes' depth).
    public func mayConnect(_ a: ShapeID, _ b: ShapeID) -> Bool { !nests(a, b) }

    /// Whether a connection may join two ends on one shape: a row and another row, or the shape to itself, never a row and the shape
    /// it is a row of (a class's method doesn't call its class). True for ends on two shapes, which `mayConnect` is asked of.
    public func mayConnect(_ a: PartAddress, _ b: PartAddress) -> Bool { a.shape != b.shape || (a.part == nil) == (b.part == nil) }

    /// Whether the end of a connection on no channel let go at `point` (world units) of `shape` is at the row there, not the shape
    /// as a whole: where its rows stand alone (an API's endpoints), but on the line it has of its own over them (its server, which
    /// is the API). With no point (an end put on a shape by keys), only for a shape that is all its one row. A stand-in that shows the
    /// rows of what it stands for (a reference expanded) answers as that shape does.
    public func plainEndIsAtPart(of shape: AnyShapeRecord, at point: CGPoint?) -> Bool {
        isAllItsOneRow(shape) || point.flatMap { row(of: shape, at: $0) }?.standsAlone == true
    }

    /// Whether the end, in `role`, of a connection on `channel` let go at `point` (world units) of `shape` is at the row there, not
    /// the shape as a whole: where its rows take the channel (`takesOnRows`), but, for one that takes it as a whole too (a class), not on
    /// the line it has of its own over them, nor where it shows none, nor with no point (an end put on a shape by keys).
    public func channelEndIsAtPart(of shape: AnyShapeRecord, on channel: ChannelID, as role: PortRole, at point: CGPoint?) -> Bool {
        guard takesOnRows(shape, channel, as: role) else { return false }
        return !registry.takesAsWhole(shape.kind, standingFor: kindsStoodFor(by: shape), channel, as: role) || point.flatMap { row(of: shape, at: $0) } != nil
    }

    /// Whether `shape` has rows that take `channel` in `role`: its kind's own; for a stand-in, those of what it stands for while it shows
    /// them (a reference expanded: a class's, an API's, a table's), and none of a pill's, which shows none.
    public func takesOnRows(_ shape: AnyShapeRecord, _ channel: ChannelID, as role: PortRole) -> Bool {
        let stood = kindsStoodFor(by: shape)
        guard registry.takesOnParts(shape.kind, standingFor: stood, channel, as: role) else { return false }
        return stood.isEmpty || service(PortState.self)?.showsRowsStoodFor(shape, in: self) == true
    }

    /// The kinds of the shapes a stand-in stands for now; none for any other shape, and for one that stands for nothing.
    private func kindsStoodFor(by shape: AnyShapeRecord) -> [ShapeKind] { service(PortState.self)?.standingKinds(of: shape) ?? [] }

    /// Whether `shape` is all its one row (an endpoint taken out of its API), or is a stand-in that shows one that is.
    private func isAllItsOneRow(_ shape: AnyShapeRecord) -> Bool {
        if registry.isAllItsOneRow(shape.kind) { return true }
        let stood = kindsStoodFor(by: shape)
        return !stood.isEmpty && stood.allSatisfy(registry.isAllItsOneRow) && service(PortState.self)?.showsRowsStoodFor(shape, in: self) == true
    }

    /// The row of `shape` an end let go at `point` would be at, the nearest that is one (`PartFrames.frame(nearestY:)`), and
    /// whether it stands alone; nil for a shape that shows none, and on the line a shape has of its own over its rows
    /// (`ShapeGeometry.line`), which is the shape as a whole. A row a stand-in shows (a reference expanded) is read as the row of the
    /// shape it stands for, and what is over the rows there, its own name, is that shape as a whole too.
    func row(of shape: AnyShapeRecord, at point: CGPoint) -> (id: PartID, standsAlone: Bool)? {
        guard let geometry = geometry(of: shape.id), let row = geometry.parts.frame(nearestY: point.y) else { return nil }
        if isAllItsOneRow(shape) { return (row.id, true) }
        if let line = geometry.line, point.y < line.maxY { return nil }
        guard let ports = service(PortState.self), ports.isStandIn(shape) else { return (row.id, registry.standsAlone(part: row.id, of: shape)) }
        if let first = geometry.parts.shownFrames.first, point.y < first.rect.minY { return nil }
        return (row.id, ports.partName(row.id, stoodForBy: shape)?.standsAlone == true)
    }
}

// MARK: The plugin

/// A horizontal any kind can opt into: ports, dots on its shapes' sides that a drag connects from,
/// on channels that say what may connect to what. The connector (arrows, through `ArrowPortsPlugin`)
/// draws the connections. Needs Selection, whose canvas buttons the dots are.
public struct PortsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .ports }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.declare(ChannelProperty.self)
        registrar.service { PortState(editor: $0) }
        registrar.overlay(PortOverlay())
        registrar.canvasButtons(at: { editor, point in editor.service(PortState.self)?.dot(atViewPoint: point) },
                                drag: { dot, origin, editor in editor.service(PortState.self)?.connect(from: dot, at: origin) })
        // ⌘L connects two selected shapes, or one to itself: the port's drag from the keyboard (its item: `ConnectMenuPlugin`).
        registrar.connectCommand()
        // The release of every connection: a titled channel's, the first answer (several fit: drawn plain, and offered).
        registrar.connectionMade(ChannelRelease.answer)
        // A shape's arrows are its ⌥Tab parts: every shape by its nature can have one bound to it.
        registrar.forEveryShape { shapes in
            shapes.shapeParts(named: "arrows") { editor, shape in editor.connectionParts(of: shape.id) }
        }
    }
}
