import Canvas
import Connections
import DetailPanel
import LineRows
import Mentions
import Palette
import Selection
import SwiftUI
import TableOfContents
import Titles

// The engineering kit: database tables, their enums and the databases that hold them, REST APIs, and classes, the code between
// the two, drawn the way the design draws them. One product module, in parts: the kinds' props and shared look (Model), the line
// grammars rows are written in (Grammar), what an endpoint's row and a method's share (Rows), the kinds drawn, placed and written
// (Tables, APIs, Classes), what's pasted (Readers) and what agents read (Agents). Its plugin joins the kit, so its tools (the
// toolbar's kit segment, Insert ▸ Engineering), its commands, slash commands and what ⌘L's list offers to make are gone from a file
// with it off; its kinds, their looks and its words for `canvas draw` never switch, so a table drawn with it on stays drawn,
// editable and moved with it off.

/// The engineering kit: File ▸ Kits ▸ Engineering.
public enum EngineeringKit {}

extension EngineeringKit: Kit {
    public static let id: KitID = "engineering"
    public static var title: String { "Engineering" }
}

extension PluginID {
    public static let engineering: PluginID = "engineering"
}

/// The kit's plugin: the `table`, `enum-type`, `api`, `endpoint` (one endpoint taken out of an API), `class` and `database` kinds; the
/// Table, Enum, API, Class and Database tools, each a new shape whose name is typed in its pill as it lands (a database's tab), "Add
/// Table"; `/table NAME`, `/api [NAME]`, `/class [NAME]`, `/database NAME` and Create Database; what could be made for a name typed in
/// ⌘L's list (`KitMakings`); ⌘V of SQL ("Paste SQL") and of OpenAPI ("Paste OpenAPI"); and `canvas draw`'s `columns:`, `values:`,
/// `server:`, `endpoints:` and `methods:`, lines in their grammars. Its kinds opt into Titles (the name in the pill, bars zoomed out),
/// Mentions, the table of contents and the detail panel's header; Locking, Publishing and Grouping are every shape's.
public struct EngineeringPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .engineering }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.join(EngineeringKit.self)
        registrar.service { KitNames(editor: $0) }
        // The keys of a row, listed with the kit that has rows: a file with it off lists none.
        registrar.keyHint("↩ in a Row", "Next Row; on an Empty Row, Finish", while: .text)
        registrar.keyHint("Home or End in a Row", "First or Last Row", while: .text)
        registrar.keyHint("⌥↑ ⌥↓ in a Row", "Move the Row", while: .text)
        registrar.keyHint("⌘⌫ then ⌫ in a Row", "Delete the Row", while: .text)
        registrar.keyHint("⇧↩ in a Row", "New Shape Beside It", while: .text)
        registrar.keyHint("⌘L in a Row", "Connect the Row", while: .text)
        registrar.keyHint("⌘↓ in a Column", "Show the Column's Details", while: .text)
        registrar.keyHint("⌘↓ in an Endpoint", "Show the Endpoint's Details", while: .text)
        registrar.keyHint("⌘↓ in a Method", "Show the Method's Details", while: .text)
        registrar.keyHint("⌥⇥ on a Table, API or Class", "Select Its Rows", while: .canvas)
        registrar.keyHint("Space on an Endpoint", "Change the Endpoint's Method", while: .canvas)
        // Keys: arrows on the `foreign-key` channel, column to column, and the index of each table's that its rows read.
        registrar.channel(ForeignKey.self)
        // A plain arrow drawn between two tables is offered one.
        registrar.connectionMade { KeyPicks.offer(for: $0, in: $1) }
        // What an API's endpoints and a class's methods do: write or read a table, a pill on the line, and call one another.
        registrar.channel(Calls.self)
        registrar.channel(Writes.self)
        registrar.channel(Reads.self)
        registrar.service { KeyIndex(editor: $0) }
        registrar.service { RowArrows(editor: $0) }
        // A key's marks and width, from its column: a crow's foot (bars when unique), bars (a bar and a circle when nullable), 2.5.
        registrar.connectionLook(KeyLooks.look)
        var editedTable: Placement?
        registrar.shape(TableDefinition()) { table in
            table.label(TableStyle.label, systemImage: TableStyle.symbol)
            let size = CGSize(width: TableStyle.width, height: KitStyle.height(rows: 1))
            let placing = table.editingPlacement(size: size) { DatabaseTable.starter() }
            editedTable = placing
            table.tool(label: TableStyle.label, systemImage: TableStyle.symbol, placing: placing)
            table.tint(NSColor(KitStyle.secondaryInk))
            table.title(symbolInPill: true, placeholderInPill: TableStyle.placeholder, bars: true)
            table.mentionable()
            table.resizable(minimumSize: CGSize(width: TableStyle.minimumWidth, height: KitStyle.height(rows: 1)))
            table.contentsRow { _, _ in ContentsLabel("", placeholder: TableStyle.placeholder, systemImage: TableStyle.symbol) }
            table.details(header: { $table in TitleHeader($table, placeholder: TableStyle.placeholder, systemImage: TableStyle.symbol) }) {}
            table.accessibility { table, _ in AccessibleTraits(value: TableStyle.accessibleRows(table.props.columns.count, rules: table.props.rules.count)) }
            table.lineRows(TableLines())
            // Its columns take keys both ways: a dot at each end of the row the pointer is on, and a key's end on a row.
            table.partPorts(ForeignKey.self)
            // An endpoint writes or reads it as a whole: it takes them on its sides, with no dots there.
            table.ports(Writes.self, role: .target)
            table.ports(Reads.self, role: .target)
            // Anything else, plain, as every kind of the kit's is joined: a note about it, the enum it goes by. Its rows fill it and
            // have the dots at its sides, so its own are above and below.
            table.joinsAnything(sides: [.top, .bottom])
            table.connectMakings(called: KitMakings.called, KitMakings.makings)
            // ⌘L's picker on a table: from a row, the tables and their columns, a key to the row picked (a table's, its primary key);
            // from the table, a table picked makes the key column for it ("Add Key Column").
            table.connectPicks(admitting: KeyPicks.admits, KeyPicks.plan)
            // A column selected as the panel's subject: its own tab, what its card holds, beside its Connections. A rule has no card, so
            // none.
            table.rowDetails(in: ColumnTab.self, id: "column", when: \.isConnectable) { RowCardDetails(row: $0) }
        }
        registrar.shape(EnumDefinition()) { type in
            type.label(EnumStyle.label, systemImage: EnumStyle.symbol)
            let size = CGSize(width: EnumStyle.width, height: KitStyle.height(rows: 1))
            type.tool(label: EnumStyle.label, systemImage: EnumStyle.symbol, placing: type.editingPlacement(size: size) { DatabaseEnum() })
            type.tint(NSColor(KitStyle.enumPurple))
            type.title(symbolInPill: true, placeholderInPill: EnumStyle.placeholder, bars: true)
            type.titlePillLook { _, _ in TitlePillLook(tint: EnumStyle.titleTint) }
            type.mentionable()
            type.resizable(minimumSize: CGSize(width: EnumStyle.minimumWidth, height: KitStyle.height(rows: 1)))
            type.contentsRow { _, _ in ContentsLabel("", placeholder: EnumStyle.placeholder, systemImage: EnumStyle.symbol) }
            type.details(header: { $type in TitleHeader($type, placeholder: EnumStyle.placeholder, systemImage: EnumStyle.symbol) }) {}
            type.accessibility { type, _ in AccessibleTraits(value: EnumStyle.accessibleRows(type.props.values.count)) }
            type.lineRows(EnumLines())
            // A name typed in its pill, or renamed, reads whole at rest as a commit of its lines makes it (UX walk 5 paste-5-1).
            type.keepsInStep(EnumDefinition.widenForTitle)
            type.joinsAnything()
            type.connectMakings(called: KitMakings.called, KitMakings.makings)
        }
        var placedAPI: Placement?
        registrar.shape(APIDefinition()) { api in
            api.label(APIStyle.label, systemImage: APIStyle.symbol)
            let size = CGSize(width: APIStyle.width, height: APIRows.height(lines: 1))
            let placing = api.editingPlacement(size: size) { API() }
            placedAPI = placing
            api.tool(label: APIStyle.label, systemImage: APIStyle.symbol, placing: placing)
            api.tint(NSColor(KitStyle.secondaryInk))
            api.title(symbolInPill: true, placeholderInPill: APIStyle.placeholder, bars: true)
            api.mentionable()
            api.resizable(minimumSize: CGSize(width: APIStyle.minimumWidth, height: APIRows.height(lines: 1)))
            api.contentsRow { _, _ in ContentsLabel("", placeholder: APIStyle.placeholder, systemImage: APIStyle.symbol) }
            api.details(header: { $api in TitleHeader($api, placeholder: APIStyle.placeholder, systemImage: APIStyle.symbol) }) {}
            api.accessibility { api, _ in AccessibleTraits(value: APIStyle.accessibleRows(api.props.endpoints.count { $0.endpoint != nil }),
                                                         states: api.props.deprecated ? [APIStyle.deprecatedState] : []) }
            // Its server and rows written as lines; an endpoint's card (⌘↓, or the "›" on its row).
            api.lineRows(APILines())
            // An endpoint's row has a dot at each end: it calls another endpoint (or is called, by anything with dots), writes and
            // reads tables. Calls first, so its dots are calls' blue and a drag onto another endpoint calls it.
            api.partPorts(Calls.self)
            api.partPorts(Writes.self, role: .source)
            api.partPorts(Reads.self, role: .source)
            // The API as a whole is joined at its server, its own line: what calls the service, where the endpoint isn't known or
            // doesn't matter.
            api.joinsAnything()
            api.connectMakings(called: KitMakings.called, KitMakings.makings)
            // An endpoint selected as the panel's subject (E6): its own tab, what its card holds, beside its Connections. A path
            // prefix has no card, so none.
            api.rowDetails(in: EndpointTab.self, id: "endpoint", when: \.isConnectable) { RowCardDetails(row: $0) }
        }
        // One endpoint taken out of an API, standing alone (E3 panel 4): no tool (a row taken out makes one), titled by its name.
        registrar.shape(EndpointDefinition()) { endpoint in
            endpoint.label(EndpointStyle.label, systemImage: APIStyle.symbol)
            endpoint.tint(NSColor(KitStyle.secondaryInk))
            endpoint.title(symbolInPill: true, placeholderInPill: EndpointStyle.label, bars: true) { EndpointStyle.title(of: $0.props.endpoint) }
            endpoint.mentionable()
            endpoint.resizable(minimumSize: CGSize(width: APIStyle.minimumWidth, height: KitStyle.height(rows: 1)))
            endpoint.contentsRow { _, _ in ContentsLabel("", placeholder: EndpointStyle.placeholder, systemImage: APIStyle.symbol) }
            endpoint.details(header: { $endpoint in
                TitleHeader($endpoint.endpoint.name, placeholder: EndpointStyle.title(of: endpoint.endpoint), systemImage: APIStyle.symbol)
            }) {}
            endpoint.accessibility { endpoint, _ in AccessibleTraits(value: EndpointStyle.accessibleValue(of: endpoint.props.endpoint),
                                                              states: endpoint.props.endpoint.deprecated ? [APIStyle.deprecatedState] : []) }
            // Its one row, as LineRows moves rows: an item of it, its chip its lead (the method menu, a drag into an API).
            endpoint.lineRows(EndpointLines())
            // Its row's dots, as an API's row's: it calls, writes and reads, and is called.
            endpoint.partPorts(Calls.self)
            endpoint.partPorts(Writes.self, role: .source)
            endpoint.partPorts(Reads.self, role: .source)
            endpoint.joinsAnything(sides: [.top, .bottom])
            endpoint.connectMakings(called: KitMakings.called, KitMakings.makings)
        }
        // A class (a controller, a service, a model, a job): its methods, each a row that arrows leave and come to as an endpoint's do.
        var placedClass: Placement?
        registrar.shape(ClassDefinition()) { code in
            code.label(ClassStyle.label, systemImage: ClassStyle.symbol)
            let placing = code.editingPlacement(size: CGSize(width: ClassStyle.width, height: ClassRows.height(lines: 0))) { CodeClass() }
            placedClass = placing
            code.tool(label: ClassStyle.label, systemImage: ClassStyle.symbol, placing: placing)
            code.tint(NSColor(KitStyle.secondaryInk))
            code.title(symbolInPill: true, placeholderInPill: ClassStyle.placeholder, bars: true)
            code.mentionable()
            code.resizable(minimumSize: CGSize(width: ClassStyle.minimumWidth, height: ClassRows.height(lines: 0)))
            code.contentsRow { _, _ in ContentsLabel("", placeholder: ClassStyle.placeholder, systemImage: ClassStyle.symbol) }
            code.details(header: { $code in TitleHeader($code, placeholder: ClassStyle.placeholder, systemImage: ClassStyle.symbol) }) {}
            code.accessibility { code, _ in AccessibleTraits(value: ClassStyle.accessibleRows(code.props.methods.count)) }
            // Its methods written as lines; a method's card (⌘↓, or the "›" on its row).
            code.lineRows(ClassLines())
            // A method's row has a dot at each end, and the class as a whole its own at its strip (above and below too): either calls
            // an endpoint, a method or a class and is called by one, and writes and reads tables. Calls first, so its dots are calls'
            // blue and a drag onto another method calls it.
            code.partPorts(Calls.self)
            code.partPorts(Writes.self, role: .source)
            code.partPorts(Reads.self, role: .source)
            code.ports(Calls.self)
            code.ports(Writes.self, role: .source)
            code.ports(Reads.self, role: .source)
            // Anything else, plain: a note about it, the enum it goes by, an API as a whole.
            code.joinsAnything()
            code.connectMakings(called: KitMakings.called, KitMakings.makings)
            // A method selected as the panel's subject: its own tab, what its card holds, beside its Connections.
            code.rowDetails(in: MethodTab.self, id: "method", when: \.isConnectable) { RowCardDetails(row: $0) }
        }
        registrar.shape(DatabaseDefinition()) { database in
            database.label(DatabaseStyle.label, systemImage: DatabaseStyle.symbol)
            let place = database.placement(size: DatabaseStyle.defaultSize, minimumSize: DatabaseStyle.minimumSize) { Database() }
            database.tool(label: DatabaseStyle.label, systemImage: DatabaseStyle.symbol, placing: place)
            database.tint(DatabaseStyle.tint)
            database.title(symbolInPill: true, placeholderInPill: DatabaseStyle.placeholder)
            database.titleTab { _, _ in TitleTabLook(surface: DatabaseStyle.fill, edge: DatabaseStyle.border) }
            database.mentionable()
            database.resizable(minimumSize: place.minimumSize)
            database.contentsRow { _, _ in ContentsLabel("", placeholder: DatabaseStyle.placeholder, systemImage: DatabaseStyle.symbol) }
            database.details(header: { $database in TitleHeader($database, placeholder: DatabaseStyle.placeholder, systemImage: DatabaseStyle.symbol) }) {}
            database.accessibility { database, editor in
                editor.document[database.id] == nil ? nil
                    : AccessibleTraits(value: DatabaseStyle.accessibleContents(editor.shapeContext.contents(of: database.id).count))
            }
            // Not on its top edge, which is its title's tab, as a frame's is.
            database.joinsAnything(sides: [.right, .bottom, .left])
            database.connectMakings(called: KitMakings.called, KitMakings.makings)
        }
        if let editedTable { registrar.tableCommands(placing: editedTable) }
        if let placedAPI { registrar.apiCommands(placing: placedAPI) }
        if let placedClass { registrar.classCommands(placing: placedClass) }
        // New Version, Group by Prefix and Change Method ▸, the selection's menu's and the command bar's.
        registrar.apiChanges()
        registrar.rowsDraw()
        registrar.apiDraw()
        registrar.classDraw()
        // ⌘V of SQL, and of OpenAPI: tables and enums, an API and its types, put down by names, the kit's (gone with it off).
        registrar.sqlPaste()
        registrar.openAPIPaste()
    }
}
