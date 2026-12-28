import Canvas
import Connections
import DetailPanel
import Keyboard
import LineRows
import Mentions
import Palette
import Selection
import SwiftUI
import TableOfContents
import Titles

// The engineering kit: database tables and the databases that hold them, REST APIs, classes, the code between the two, and
// states, what a thing goes through, drawn the way the design draws them (types are EngineeringTypes.swift's). One product module,
// in parts: the kinds' props and shared look (Model), the line grammars rows are written in (Grammar), what an endpoint's row and
// a method's share (Rows), the kinds drawn, placed and written (Tables, APIs, Classes, States, TypeCards), what's pasted (Readers)
// and what agents read (Agents). Its plugin joins the kit, so its tools (a button
// each in the toolbar, Insert ▸ Engineering), its commands, slash commands and what ⌘L's list offers to make are gone from a file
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

/// The kit's plugin: the `table`, `api`, `endpoint` (one endpoint taken out of an API), `class`, `state` and `database` kinds; the
/// Table, API, Class, State and Database tools, each with a key of its own (T, A, C, S, D) and each a new shape whose name is typed in
/// its pill as it lands (a database's tab, a state's card), "Add Table"; `/table`, `/api`, `/class`, `/state` and `/database`, each with
/// a name or none (MakingCommands.swift), Create Database, and Create States, a state for each value a column's rule lists; what
/// could be made for a name typed in ⌘L's list (`KitMakings`); ⌘V of SQL ("Paste SQL") and of OpenAPI ("Paste OpenAPI"); and `canvas draw`'s `columns:`, `rules:`, `server:`, `endpoints:` and `methods:`, lines in
/// their grammars. Its kinds opt into Titles (the name in the pill, bars zoomed out), Mentions, the table of contents and the detail
/// panel's header; Locking, Publishing and Grouping are every shape's.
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
        registrar.keyHint("↩ in a State", "Its Words; There, Finish", while: .text)
        registrar.keyHint("⇧↩ in a State", "New State Beside It", while: .text)
        registrar.keyHint("⌥⇥ on a Table, API, Class or Type", "Select Its Rows", while: .canvas)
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
        // Any connection's line is faint where it goes with a row or a card that does.
        registrar.connectionLook { ArrowMarks.look(KeyLooks.look($0), $0) }
        // What is to become of a card or an arrow (`diff`), and Mark as ▸, of them and of rows.
        registrar.marks()
        registrar.applyingChanges()
        registrar.shape(TableDefinition()) { table in
            table.label(TableStyle.label, systemImage: TableStyle.symbol)
            table.optIn(to: DiffProperty.self)
            let size = CGSize(width: TableStyle.width, height: KitStyle.height(rows: 1))
            table.tool(label: TableStyle.label, systemImage: TableStyle.symbol, shortcut: "t", placing: table.editingPlacement(size: size) { DatabaseTable.starter() })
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
            // Anything else, plain, as every kind of the kit's is joined: a note about it. Its rows fill it and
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
        registrar.shape(APIDefinition()) { api in
            api.label(APIStyle.label, systemImage: APIStyle.symbol)
            api.optIn(to: DiffProperty.self)
            let size = CGSize(width: APIStyle.width, height: APIRows.height(lines: 1))
            api.tool(label: APIStyle.label, systemImage: APIStyle.symbol, shortcut: "a", placing: api.editingPlacement(size: size) { API() })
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
            // ⌘↓: every endpoint written out in the window, one form each (FullPage).
            api.fullPage()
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
            endpoint.optIn(to: DiffProperty.self)
            endpoint.keepsInStep(DiffProperty.keepRow)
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
        registrar.shape(ClassDefinition()) { code in
            code.label(ClassStyle.label, systemImage: ClassStyle.symbol)
            code.optIn(to: DiffProperty.self)
            let size = CGSize(width: ClassStyle.width, height: ClassRows.height(lines: 0))
            code.tool(label: ClassStyle.label, systemImage: ClassStyle.symbol, shortcut: "c", placing: code.editingPlacement(size: size) { CodeClass() })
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
            // Anything else, plain: a note about it, an API as a whole.
            code.joinsAnything()
            code.connectMakings(called: KitMakings.called, KitMakings.makings)
            // A method selected as the panel's subject: its own tab, what its card holds, beside its Connections.
            code.rowDetails(in: MethodTab.self, id: "method", when: \.isConnectable) { RowCardDetails(row: $0) }
        }
        // A state: one step of what something goes through, its ways out the arrows from it. Its name is said on it, so it has no pill.
        registrar.service { StateMachine(editor: $0) }
        registrar.shape(StateDefinition()) { state in
            state.label(StateStyle.label, systemImage: StateStyle.symbol)
            state.optIn(to: DiffProperty.self)
            state.tool(label: StateStyle.label, systemImage: StateStyle.symbol, shortcut: "s",
                       placing: state.editingPlacement(size: StateWords.cardSize(named: nil)) { MachineState() })
            state.tint(NSColor(KitStyle.secondaryInk))
            state.title(pill: false)
            state.titlePillLook { _, _ in TitlePillLook(hidesPill: true) }
            state.mentionable()
            state.contentsRow { _, _ in ContentsLabel("", placeholder: StateStyle.placeholder, systemImage: StateStyle.symbol) }
            state.details(header: { $state in TitleHeader($state, placeholder: StateStyle.placeholder, systemImage: StateStyle.symbol) }) {}
            state.accessibility { state, editor in
                AccessibleTraits(value: state.props.text.isEmpty ? nil : state.props.text,
                                 states: (state.props.start ? [StateStyle.startState] : [])
                                     + (editor.service(StateMachine.self)?.isEnd(state.id) == true ? [StateStyle.endState] : []))
            }
            // To another state, what it goes on to; to anything else, what's said of it: a table it's a row of, a note.
            state.joinsAnything()
            state.connectMakings(called: KitMakings.called, KitMakings.makings)
        }
        registrar.startStates()
        registrar.createStatesCommand()
        registrar.shape(DatabaseDefinition()) { database in
            database.label(DatabaseStyle.label, systemImage: DatabaseStyle.symbol)
            let place = database.editingPlacement(size: DatabaseStyle.defaultSize, minimumSize: DatabaseStyle.minimumSize) { Database() }
            database.tool(label: DatabaseStyle.label, systemImage: DatabaseStyle.symbol, shortcut: "d", placing: place)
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
        // `/table`, `/api`, `/class`, `/state` and `/database`, and Create Database, the selection's menu's.
        registrar.makingCommands()
        registrar.createDatabaseCommand()
        // New Version, Group by Prefix and Change Method ▸, the selection's menu's and the command bar's.
        registrar.apiChanges()
        registrar.rowsDraw()
        registrar.apiDraw()
        registrar.classDraw()
        // ⌘V of SQL, and of OpenAPI: tables, an API and its types, put down by names, the kit's (gone with it off).
        registrar.sqlPaste()
        registrar.openAPIPaste()
    }
}
