import Canvas
import Colors
import Connections
import DetailPanel
import Find
import Keyboard
import LineRows
import Mentions
import Palette
import Queries
import Selection
import SwiftUI
import TableOfContents
import Titles
import Types

extension PluginID {
    public static let engineeringTypes: PluginID = "engineering-types"
}

/// The kit's type (an interface, a struct, a DTO, a payload, an enum): the `data-type` kind, a card whose rows are its fields, and always a
/// type of the file, its schema what they say (`TypeCardSchema`); the Type tool (Y) and `/type`; `canvas draw`'s `fields:`; Find over
/// its fields, and their names for agents' queries. What the kit makes a new type of wherever a row names one ("New type Refund"), and
/// an OpenAPI document's types. A plugin value of its own, in the kit, after Types, Colors, Find and Queries: a list without
/// those leaves it out, and a type a row names there is its words.
public struct EngineeringTypesPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .engineeringTypes }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.join(EngineeringKit.self)
        registrar.keyHint("⌘↓ in a Field", "Show the Field's Details", while: .text)
        // The schema rule is before what Types keeps in a schema's text (`$color`), which then is written in what it wrote.
        registrar.shape(TypeCardDefinition()) { type in
            type.label(TypeCardStyle.label, systemImage: TypeCardStyle.symbol)
            type.optIn(to: DiffProperty.self)
            type.keepsPropsInStep(TypeCardDefinition.keep)
            type.isAlwaysType(color: RowTypes.typeColor)
            type.buildsOnTypes()
            type.colorable()
            let size = CGSize(width: TypeCardStyle.width, height: TypeCardRows.height(lines: 0))
            type.tool(label: TypeCardStyle.label, systemImage: TypeCardStyle.toolSymbol, shortcut: "y", placing: type.editingPlacement(size: size) { TypeCard() })
            type.tint(NSColor(KitStyle.secondaryInk))
            type.title(symbolInPill: true, placeholderInPill: TypeCardStyle.placeholder, bars: true)
            type.mentionable()
            type.resizable(minimumSize: CGSize(width: TypeCardStyle.minimumWidth, height: TypeCardRows.height(lines: 0)))
            type.contentsRow { _, _ in ContentsLabel("", placeholder: TypeCardStyle.placeholder, systemImage: TypeCardStyle.symbol) }
            type.details(header: { $type in TitleHeader($type, placeholder: TypeCardStyle.placeholder, systemImage: TypeCardStyle.symbol) }) {}
            type.accessibility { type, _ in AccessibleTraits(value: TypeCardStyle.accessibleRows(type.props.fields.count { !$0.isNote })) }
            // Its fields written as lines; a field's card (⌘↓, or the "›" on its row).
            type.lineRows(TypeCardLines())
            // Its fields do nothing, so none has a dot: an arrow to it is to the type.
            type.joinsAnything()
            type.connectMakings(called: KitMakings.called, KitMakings.makings)
            type.rowDetails(in: FieldTab.self, id: "field", when: \.isConnectable) { RowCardDetails(row: $0) }
        }
        registrar.makingType()
        registrar.typeCardDraw()
        TypeCardFind.register(into: &registrar)
        registrar.queryPartNames(of: TypeCard.kind) { record, part in
            record.typed(as: TypeCard.self)?.props.fields.first { $0.id == part }.map { $0.isNote ? "" : $0.isAlias ? $0.type : $0.name }
        }
    }
}
