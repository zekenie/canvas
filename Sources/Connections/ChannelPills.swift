import Adornments
import AppKit
import Canvas

// A titled channel's pill on the line (`writes`, `reads`): where a connection on it has its label, a capsule in the
// channel's tint with its title in white, the same in both appearances; the line stays ink, and a person's own color for the
// connection colors the line, never the pill (arrow-look 2.2). A channel whose title goes without saying on one line
// (`Channel.isSaidOnLine`: `calls`) has it where several are drawn as one ("calls · 9"), and VoiceOver and every list say it all the
// same. The adornment at a label's lead (`AdornmentPlacement.inLabelLead`,
// Adornments'): the connector keeps room for it, and the label's words come after it; zoomed out, the skeleton's capsule is its
// tint. A plugin may know something of a connection that its pill says before its words, in a sign (`ConnectionSigns`: the engineering
// kit's `+ writes`, an arrow about to be drawn); a connection with no words for a pill has the sign alone. A plugin value of its own, so a
// list without Adornments leaves it out.

extension PluginID {
    public static let connectionPills: PluginID = "connection-pills"
}

/// What a connection's pill says before its words, from the plugin that knows it.
public struct ConnectionSign: Hashable, Sendable {
    /// A character or two: `+`.
    public var text: String
    /// What the sign is in where it's all the pill says: its words are in a color of their own.
    public var tint: AdornmentTint
    /// How strong the pill is, sign and words: less than 1 for a connection whose line is faint (`ConnectionLook.isFaint`).
    public var opacity: CGFloat

    public init(_ text: String, tint: AdornmentTint, opacity: CGFloat = 1) {
        self.text = text
        self.tint = tint
        self.opacity = opacity
    }
}

/// The signs of connections' pills: a list, asked in plugin order for each connection whose pill is made, the first answer winning. One
/// that reads more than the connection tells Adornments when it may have changed (`editor.adornmentsDidChange(for:)`).
public enum ConnectionSigns {}

extension ConnectionSigns: ExtensionPoint {
    public typealias Contribution = @MainActor (AnyShapeRecord, AdornmentContext) -> ConnectionSign?
    public static var owner: PluginID { .ports }
    public static func summary(of _: Contribution, for _: ShapeTarget) -> String { "connection sign" }
}

extension PluginRegistrar {
    /// Says what the pills of the connections this plugin knows something of start with (`ConnectionSigns`): nil for any other.
    public mutating func connectionSign(_ sign: @escaping @MainActor (AnyShapeRecord, AdornmentContext) -> ConnectionSign?) {
        contribute(sign, to: ConnectionSigns.self)
    }
}

extension ConnectionSigns {
    /// `label`, the pill of `connection`, after its sign; the sign alone for a connection with no pill of its own. Nil with neither.
    @MainActor
    public static func signed(_ label: AdornmentLabel?, of connection: AnyShapeRecord, in context: AdornmentContext) -> AdornmentLabel? {
        guard let sign = context.registry.contributions(to: ConnectionSigns.self).lazy.compactMap({ $0.value(connection, context) }).first else { return label }
        return (label?.after(sign.text) ?? AdornmentLabel(sign.text).tinted(sign.tint)).opacity(sign.opacity)
    }
}

/// The pill that leads the label of a connection on a titled channel, or one with a sign.
public enum ChannelPill {}

extension ChannelPill: Adornment {
    public static var placement: AdornmentPlacement { .inLabelLead }

    /// The pill a connection has: its sign, if a plugin gives it one (`ConnectionSigns`), and its channel's title, and for a bundle's lead how
    /// many it draws for; nil with no sign on an untitled channel, and
    /// for one connection alone on a channel that leaves its title unsaid (`Channel.isSaidOnLine`). A pill
    /// that takes the lead before this one, to say more of the connection, begins with it.
    @MainActor
    public static func label(of connection: AnyShapeRecord, in context: AdornmentContext) -> AdornmentLabel? {
        ConnectionSigns.signed(title(of: connection, in: context), of: connection, in: context)
    }

    @MainActor
    private static func title(of connection: AnyShapeRecord, in context: AdornmentContext) -> AdornmentLabel? {
        guard let channel = connection[ChannelProperty.self] else { return nil }
        // A member of a bundle draws none (it is hidden, its lead's pill is the one).
        let count = context.layoutInput(ConnectionBundle.input, of: connection)?.count ?? 1
        guard count > 1 || context.registry.isChannelSaidOnLine(channel) else { return nil }
        return ChannelPills.label(of: channel, count: count, in: context.registry)
    }
}

/// Each titled channel's pill, made once: a tint is equal to itself only, so one is kept per channel (its title and tint are the
/// channel's, whatever registry declares it).
@MainActor
enum ChannelPills {
    private struct Key: Hashable {
        let channel: ChannelID
        let count: Int
    }
    private static var kept: [Key: AdornmentLabel] = [:]

    /// The pill for a connection on `channel`: its title in white on its tint, and for a bundle's lead how many it draws for
    /// ("writes · 9", E8); nil for an untitled channel.
    static func label(of channel: ChannelID, count: Int = 1, in registry: Registry) -> AdornmentLabel? {
        guard let title = registry.channelTitle(channel) else { return nil }
        let text = count > 1 ? ConnectionsStyle.bundleTitle(title, count: count) : title
        let key = Key(channel: channel, count: count)
        if let known = kept[key], known.text == text { return known }
        guard let tint = registry.channelTint(channel) else { return nil }
        let label = AdornmentLabel(text).tinted(AdornmentTint(tint, ink: .white, style: .solid))
        if kept.count >= 512 { kept.removeAll(keepingCapacity: true) }
        kept[key] = label
        return label
    }
}

/// A titled channel's pill on its connections: the shapes holding a channel (the connector's kind), each showing its channel's
/// title in its tint. After `PortsPlugin`, whose channels it reads, and Adornments.
public struct ConnectionPillsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .connectionPills }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.forShapes(holding: ChannelProperty.self) { connections in
            connections.adornment(ChannelPill.self) { shape, context in ChannelPill.label(of: shape, in: context) }
            // VoiceOver: the relation the pill shows, said as a label part after the connection's kind ("Arrow, from X to Y, writes").
            connections.accessibility { shape, editor in
                shape[ChannelProperty.self].flatMap { editor.registry.channelTitle($0) }.map { AccessibleTraits(labelParts: [$0]) }
            }
        }
    }
}
