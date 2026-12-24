import AppKit
import Canvas
import Connections
import DetailPanel
import LineRows
import Neighbors
import Palette
import SwiftUI
import Topology

// A row of the kit's selected as the panel's subject (E6: "POST /orders/{id}/refunds"): its own tab, what its card holds (an
// endpoint's name, summary, body, responses and connections; a column's type, null, references and on delete; a method's summary and
// connections), beside Neighbors' Connections, whose lists for a row are the kit's lights (Calls It, Calls, Writes, Reads; Keys To,
// Keyed By) and what mentions it. No Issues tab: the kit has no checks (decided 23).

/// An endpoint's own tab, when its row is the panel's subject: its card's fields.
public enum EndpointTab {}

extension EndpointTab: DetailTab {
    public static var title: String { KitStyle.endpointTab }
    public static var order: Order<Self> { .first }
}

/// A column's own tab, when its row is the panel's subject: its card's fields.
public enum ColumnTab {}

extension ColumnTab: DetailTab {
    public static var title: String { KitStyle.columnTab }
    public static var order: Order<Self> { .first }
}

/// A class's method's own tab, when its row is the panel's subject: its card's fields.
public enum MethodTab {}

extension MethodTab: DetailTab {
    public static var title: String { KitStyle.methodTab }
    public static var order: Order<Self> { .first }
}

/// A type's field's own tab, when its row is the panel's subject: its card's fields.
public enum FieldTab {}

extension FieldTab: DetailTab {
    public static var title: String { KitStyle.fieldTab }
    public static var order: Order<Self> { .first }
}

extension KitStyle {
    /// The rows' own tabs' titles: what each row is.
    nonisolated public static let endpointTab = "Endpoint"
    nonisolated public static let columnTab = "Column"
    nonisolated public static let methodTab = "Method"
    nonisolated public static let fieldTab = "Field"
}

/// What a row's card holds, a line each: its label and what it says, as the card prints it (`lineRowCard(of:)`), read-only (the card,
/// ⌘↓ in the row, is where it's written). A line that holds nothing says so faintly.
struct RowCardDetails: View {
    let row: DetailRow

    var body: some View {
        if let card = row.editor.lineRowCard(of: row.address) {
            VStack(alignment: .leading, spacing: RowPanelStyle.lineSpacing) {
                ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                    LabeledContent(line.label) {
                        Text(line.value.isEmpty ? RowPanelStyle.empty : line.value)
                            .foregroundStyle(line.value.isEmpty ? .tertiary : .primary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The row tabs' looks.
@MainActor
enum RowPanelStyle {
    static let lineSpacing: CGFloat = 6
    /// What a line that holds nothing says.
    static let empty = "—"
}

extension PluginID {
    public static let engineeringLights: PluginID = "engineering-lights"
}

/// The kit's lights for Neighbors, rows' alone: a selected endpoint's or method's Calls It (what calls it), Calls (what it calls),
/// Writes and Reads (the tables it writes and reads), and a selected column's Keys To and Keyed By, each in its relation's color (a
/// key's, the link's blue), its query written from the channel's edge type id, and under each shape listed the rows of it the arrows are
/// at ("orders API", then "POST /orders/{id}/refunds"). A row's panel lists them before what mentions it (E6: a row's lights alone come
/// before those that serve both, `NeighborList.order`); hovering asks none of them, and a whole table or API keeps the shipped lights. A
/// plugin value of its own, so a list without Neighbors leaves it out; after the shipped lights in the list, which keep their places.
public struct EngineeringLightsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .engineeringLights }

    public func register(into registrar: inout PluginRegistrar) {
        func light(_ title: String, _ color: RGB, _ channel: ChannelID, _ direction: EdgeDirection) {
            let type = EdgeTypeID(rawValue: channel.rawValue), word = direction == .outgoing ? "edge-from" : "edge-to"
            registrar.neighborLight(title, color: NSColor(color), serves: .rows, query: { ":\(word)(\($0), \(type))" },
                                    caption: { Self.farRows(of: $1, at: $2, type, direction, in: $0) })
        }
        light(KitStyle.callsItTitle, KitStyle.callsTint, Calls.id, .incoming)
        light(KitStyle.callsLightTitle, KitStyle.callsTint, Calls.id, .outgoing)
        light(KitStyle.writesLightTitle, KitStyle.writesTint, Writes.id, .outgoing)
        light(KitStyle.readsLightTitle, KitStyle.readsTint, Reads.id, .outgoing)
        light(KitStyle.keysToTitle, KitStyle.linkBlue, ForeignKey.id, .outgoing)
        light(KitStyle.keyedByTitle, KitStyle.linkBlue, ForeignKey.id, .incoming)
    }

    /// The rows of `neighbor` that a row's connections of a type are at, by their names now, in the order they are there: what its line
    /// in the list says under its name. Nil where they are at the shape as a whole.
    @MainActor private static func farRows(of row: PartAddress, at neighbor: ShapeID, _ type: EdgeTypeID, _ direction: EdgeDirection, in editor: CanvasEditor) -> String? {
        let edges = editor.topology?.edges(of: row.shape, part: row.part, direction, types: .only(type)) ?? []
        let far = Set(edges.compactMap { direction == .outgoing ? $0.target == neighbor ? $0.targetPart : nil : $0.source == neighbor ? $0.sourcePart : nil })
        guard !far.isEmpty, let record = editor.shape(inFile: neighbor) else { return nil }
        let names = editor.registry.parts(of: record)?.filter { far.contains($0.id) && !$0.name.isEmpty }.map(\.name) ?? []
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }
}

extension KitStyle {
    /// The kit's lights' titles, over their lists in a row's Connections tab.
    nonisolated public static let callsItTitle = "Calls It"
    nonisolated public static let callsLightTitle = "Calls"
    nonisolated public static let writesLightTitle = "Writes"
    nonisolated public static let readsLightTitle = "Reads"
    nonisolated public static let keysToTitle = "Keys To"
    nonisolated public static let keyedByTitle = "Keyed By"
}
