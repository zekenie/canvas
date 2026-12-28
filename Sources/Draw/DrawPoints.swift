import Canvas
import CoreGraphics
import CanvasRPC
import DrawScript
import Queries
import Topology

// What `canvas draw` needs from concerns it doesn't own, each an extension point with at most one
// contribution, from the plugins that own the concerns (AutomationTests bind them to fixtures of
// their own): what a shape is called (DrawNames, Titles'), what an edge is (DrawEdges,
// Connections'), what tells two edges of one pair apart (DrawEdgeIdentities, one for each property,
// Types' `is`), what's wrong with a shape drawn and which other shapes a run's writes reach (DrawChecks,
// Validation's), how text of a media type is written (DrawTextFormats, one for each media type, Mentions' for mention text),
// how a value a script writes joins what a shape holds (DrawValueWriters, one for each property), the attributes that write part of
// a property (DrawAttributes, DrawAttributes.swift) and the order of members a script says (DrawOrders, there too), what a row says
// once the file has answered (DrawLateReports, DrawLateReports.swift), what a shape with no title is called for the pill that
// stands for it (DrawLabels, Mentions'), what each row of a run reports (DrawReports, Types'), how shapes are grouped (DrawGroups,
// Grouping's) and which connections a measure says are one line through a shape (DrawLines, Types').
// Without one, `draw` does without: no titles (a titled statement is `no_names`), no edges
// (`no_edges`), no groups (`group` and `ungroup` are `no_groups`), only the schemas' bounds checked,
// text kept as written, a value replacing what the shape holds, and no line through a shape in a measure.

// MARK: Names

/// What shapes are called, for `canvas draw`, which names shapes by their titles: how a shape's
/// name is read, which of its kind's properties a title is written to, whether its kind works one
/// out by itself, and how a title is folded (as the plugin that owns titles folds them). Only the
/// sugar makes one (`registrar.drawNames`).
@MainActor
public struct DrawNaming {
    public let name: @MainActor (AnyShapeRecord, Registry) -> String?
    let namingProperty: @MainActor (ShapeKind, Registry) -> String?
    let isDerived: @MainActor (ShapeKind, Registry) -> Bool
    /// Whether a kind's name is which thing a shape stands for, so a board has one of a name, whatever its case.
    let isOneOnBoard: @MainActor (ShapeKind, Registry) -> Bool
    /// Whether such a kind's names are the same only letter for letter.
    let keepsCase: @MainActor (ShapeKind, Registry) -> Bool
    public let fold: @Sendable (String) -> String?
}

/// What names shapes for `canvas draw`: at most one plugin.
public enum DrawNames {}

extension DrawNames: KeyedExtensionPoint {
    public typealias Contribution = DrawNaming
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of _: DrawNaming, for _: ShapeTarget) -> [AnyHashable] { [DrawPointKey(name: label)] }
    public static func summary(of _: DrawNaming, for _: ShapeTarget) -> String { label }
    static let label = "draw names"
}

// MARK: Labels

/// What a shape with no title is called where a pill stands for it, as `canvas draw` makes one for a far note an edge ends at:
/// the name the plugin that names shapes in words gives it (Mentions': its first line, else its values), which a title
/// would be, if it had one. Only the sugar makes one (`registrar.drawLabels`).
@MainActor
public struct DrawLabeling {
    let label: @MainActor (AnyShapeRecord, Registry) -> String?
}

/// What names a shape that has no title for the pill that stands for it: at most one plugin.
public enum DrawLabels {}

extension DrawLabels: KeyedExtensionPoint {
    public typealias Contribution = DrawLabeling
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of _: DrawLabeling, for _: ShapeTarget) -> [AnyHashable] { [DrawPointKey(name: label)] }
    public static func summary(of _: DrawLabeling, for _: ShapeTarget) -> String { label }
    static let label = "draw labels"
}

// MARK: Edges

/// A connection a script asks for (`edge "A" -> "B"`), as the plugin that makes connections gets
/// it: between which shapes (either may be new in the script), aimed at which of their sides (none:
/// where the connection aims by itself), with a head at its start too (`<->`), and the attributes
/// the statement gives it, by key, as written (only keys the plugin declares). Its ends' names and
/// the edge as written are for messages.
///
/// An end may be a stand-in (Topology's: a shape that stands for another, which the script put beside
/// the shape it connects, because what the edge names is on another board): `fromStandsFor` and
/// `toStandsFor` are the kinds of what it stands for, none for an end that's the shape itself. A
/// connection to a stand-in is made as one to what it stands for would be, on the stand-in's own
/// sides.
public struct EdgeRequest: Hashable, Sendable {
    /// A side of a shape an end aims at.
    public enum Side: String, Hashable, Sendable, CaseIterable {
        case top, right, bottom, left
    }

    public var from: ShapeID
    public var to: ShapeID
    public var fromSide: Side?
    public var toSide: Side?
    /// The part of `from` it starts at (a row: `"orders".customer_id`), and of `to` it ends at; nil for the shapes as wholes.
    public var fromPart: PartID?
    public var toPart: PartID?
    public var bothHeads: Bool
    /// Each attribute the statement gives, by key: a word or a quoted string's text, or a JSON
    /// value's text, as written.
    public var attributes: [String: String]
    /// How a message names where it starts: `"Web"`, in quotes.
    public var fromName: String
    /// How a message names where it ends.
    public var toName: String
    /// The edge as written, ends and arrow: `"Web" -> "API"`.
    public var written: String
    /// The kinds of what its start stands for, when it's a stand-in; none otherwise.
    public var fromStandsFor: [ShapeKind]
    /// The kinds of what its end stands for, when it's a stand-in; none otherwise.
    public var toStandsFor: [ShapeKind]
    /// The connections already joining the pair, for a maker that draws a second apart from the first
    /// (`registry.drawConnection(beside:)`); nil: the maker reads them.
    public var beside: [ShapeID]?
    /// Whether a new connection's line goes round the shapes between its ends, as one a person makes does. A script's edge doesn't: a run
    /// lays its connections out before the shapes are placed, and sends one that would cross something through a stand-in.
    public var goesRound: Bool

    public init(from: ShapeID, to: ShapeID, fromSide: Side? = nil, toSide: Side? = nil, fromPart: PartID? = nil, toPart: PartID? = nil,
                bothHeads: Bool = false, attributes: [String: String] = [:], fromName: String = "", toName: String = "", written: String = "",
                fromStandsFor: [ShapeKind] = [], toStandsFor: [ShapeKind] = [], beside: [ShapeID]? = nil, goesRound: Bool = false) {
        self.goesRound = goesRound
        self.from = from
        self.to = to
        self.fromPart = fromPart
        self.toPart = toPart
        self.fromSide = fromSide
        self.toSide = toSide
        self.bothHeads = bothHeads
        self.attributes = attributes
        self.fromName = fromName
        self.toName = toName
        self.written = written
        self.fromStandsFor = fromStandsFor
        self.toStandsFor = toStandsFor
        self.beside = beside
    }
}

/// What edges are, for `canvas draw`: the kind connections are (nil while nothing draws them), the
/// attribute keys an edge takes beside `from:` and `to:`, the sides of a kind an edge may leave by
/// and what it may carry from each, and what an edge at one of its rows may carry (for `canvas
/// kinds`), which shapes a connection joins, and how one is made or changed. Only the sugar makes
/// one (`registrar.drawEdges`).
@MainActor
public struct DrawEdging {
    let kind: @MainActor (Registry) -> ShapeKind?
    let attributes: [String]
    /// The attributes that tell two edges of one pair apart, each with the word that says it tells none (a channel's `none`):
    /// an edge that writes one with another value than an arrow of the pair holds is another arrow, not a change of it.
    let tellsApart: [String: String]
    let sides: @MainActor (ShapeKind, Registry) -> [EdgeRequest.Side: [String]]
    /// What an edge at one of a kind's rows (`"orders".customer_id`) may carry, either way: none for a kind with no rows.
    let rows: @MainActor (ShapeKind, Registry) -> [String]
    let ends: @MainActor (AnyShapeRecord, Registry) -> (from: ShapeID, to: ShapeID)?
    /// The rows (parts) an edge's ends are bound to: nil each for an end that is a whole shape.
    let parts: @MainActor (AnyShapeRecord, Registry) -> (from: PartID?, to: PartID?)
    /// Where an edge's line runs, nil for a maker that says none: what a run asks to say which shapes a line runs over.
    let line: DrawLinePoints?
    let make: @MainActor (EdgeRequest, AnyShapeRecord?, ShapeContext) throws(DrawError) -> AnyShapeRecord
}

/// Where a connection's line runs, for a run that says which shapes it runs over (`LinesOverShapes`). Only the sugar makes one
/// (`registrar.drawEdges(line:)`).
@MainActor
public struct DrawLinePoints {
    /// The line as drawn over `shapes`, as points along it, its ends included; empty where nothing of it is drawn (a bundle's member:
    /// its lead is drawn for it).
    let points: @MainActor (AnyShapeRecord, ShapeContext) -> [CGPoint]
    /// The attributes that say how the line runs (an arrow's `bend`): an edge that writes one is that line, however far, and goes
    /// through no stand-in on one board.
    let shapedBy: @MainActor (Registry) -> [String]
    /// The attribute that, true, paints the line behind the shapes it passes (an arrow's `behind`): what a document's
    /// `place.behind` writes. Nil for a maker with none, whose lines stay where it paints them.
    let behind: @MainActor (Registry) -> String?
    /// Whether a connection runs as one a script names does, its line bent and its end aimed by nobody: one a run may send through a
    /// stand-in with others.
    let isUnaimed: @MainActor (AnyShapeRecord, Registry) -> Bool

    public init(points: @escaping @MainActor (AnyShapeRecord, ShapeContext) -> [CGPoint], shapedBy: @escaping @MainActor (Registry) -> [String] = { _ in [] },
                behind: @escaping @MainActor (Registry) -> String? = { _ in nil },
                isUnaimed: @escaping @MainActor (AnyShapeRecord, Registry) -> Bool = { _, _ in false }) {
        self.points = points
        self.shapedBy = shapedBy
        self.behind = behind
        self.isUnaimed = isUnaimed
    }
}

/// What makes edges for `canvas draw`: at most one plugin.
public enum DrawEdges {}

extension DrawEdges: KeyedExtensionPoint {
    public typealias Contribution = DrawEdging
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of _: DrawEdging, for _: ShapeTarget) -> [AnyHashable] { [DrawPointKey(name: label)] }
    public static func summary(of _: DrawEdging, for _: ShapeTarget) -> String { label }
    static let label = "draw edges"

    /// Attribute keys a script can write on an edge: none of the language's own (`from:`, `to:`,
    /// `style:`), none a draw result's row has of its own (`line`, `did`, `kind`: the row carries an
    /// edge's attributes beside them), and none twice.
    public static func check(_ registry: Registry) throws(RegistryError) {
        let rowKeys = Set(DrawChange.CodingKeys.allCases.map(\.stringValue))
        for edging in registry.contributions(to: DrawEdges.self).map(\.value) {
            var seen: Set<String> = []
            for key in edging.tellsApart.keys where !edging.attributes.contains(key) {
                throw RegistryError.invalid(point: "DrawEdges", reason: "attribute \(key): it tells edges apart and is no attribute of the maker's")
            }
            for key in edging.attributes {
                func refuse(_ reason: String) -> RegistryError { .invalid(point: "DrawEdges", reason: "attribute \(key): \(reason)") }
                guard isScriptKey(key) else {
                    throw refuse("a key is a word a script can write before a colon")
                }
                guard !languageEdgeKeys.contains(key) else { throw refuse("the language keeps \(key): for itself") }
                guard !rowKeys.contains(key) else { throw refuse("a draw result's row has \(key) of its own") }
                guard seen.insert(key).inserted else { throw refuse("it's declared twice") }
            }
        }
    }
}

// MARK: Edge identities

/// A property of the edge kind that tells two edges of one pair apart (an arrow's `is`): an edge is its
/// pair and, for a statement that writes some of these, what it writes of them. The plugin that owns the
/// property names it, so whatever makes edges names none; one the edge kind lacks (no plugin gave it the
/// property) tells nothing apart. Only the sugar makes one (`registrar.drawEdgeIdentity`).
public struct DrawEdgeIdentifying {
    let key: String
}

/// What tells the edges of one pair apart for `canvas draw`: at most one plugin for each property key,
/// read in plugin order.
public enum DrawEdgeIdentities {}

extension DrawEdgeIdentities: KeyedExtensionPoint {
    public typealias Contribution = DrawEdgeIdentifying
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of identity: DrawEdgeIdentifying, for _: ShapeTarget) -> [AnyHashable] {
        [DrawPointKey(name: "draw edge identity \(identity.key)")]
    }
    public static func summary(of identity: DrawEdgeIdentifying, for _: ShapeTarget) -> String { "draw edge identity \(identity.key)" }

    /// A key a script can write before a colon, none of the language's own, and none of the maker's
    /// attributes: an identity key is a property of the edge kind's schema (checked per run, against its
    /// vocabulary).
    public static func check(_ registry: Registry) throws(RegistryError) {
        let attributes = Set(registry.contributions(to: DrawEdges.self).flatMap(\.value.attributes))
        for key in registry.contributions(to: DrawEdgeIdentities.self).map(\.value.key) {
            func refuse(_ reason: String) -> RegistryError { .invalid(point: "DrawEdgeIdentities", reason: "identity \(key): \(reason)") }
            guard isScriptKey(key) else {
                throw refuse("a key is a word a script can write before a colon")
            }
            guard !languageEdgeKeys.contains(key) else { throw refuse("the language keeps \(key): for itself") }
            guard !attributes.contains(key) else { throw refuse("it's one of the maker's attributes, and an identity key is a property of the kind's schema") }
        }
    }
}

// MARK: Checks

/// Something wrong with a shape a script drew (an error: it's invalid; or a warning), or something it still
/// needs, and the property it's about, if one. `canvas draw` reports it with the statement's line, and draws
/// anyway. What a shape still needs is no warning of a shape the script wrote (its row's `problems` say it);
/// of one the script did not write, a run says it as it says any other issue it brings.
public struct DrawIssue: Hashable, Sendable {
    /// How much it matters.
    public enum Level: Hashable, Sendable {
        /// The shape is flagged, and as valid as it was.
        case warning
        /// The shape is invalid.
        case error
        /// The shape still needs something: not flagged, not invalid.
        case incomplete
    }

    public var message: String
    public var level: Level
    /// The property it's about (`title`), if it's about one.
    public var field: String?
    /// What was meant, or what to do (`did you mean orders?`), where there is something to offer.
    public var hint: String?

    public init(_ message: String, level: Level, field: String? = nil, hint: String? = nil) {
        self.message = message
        self.level = level
        self.field = field
        self.hint = hint
    }

    /// A warning, or (`isError`) an error.
    public init(_ message: String, isError: Bool = false, field: String? = nil, hint: String? = nil) {
        self.init(message, level: isError ? .error : .warning, field: field, hint: hint)
    }

    public var isError: Bool { level == .error }
    public var isIncomplete: Bool { level == .incomplete }
}

/// What's wrong with a shape, as it's about to be drawn, against the shapes of the board it's
/// drawn on (with the rest of the script); and, of what a run wrote, which other shapes to look at
/// (`touched`: those whose issues the writes may change though the run did not write them, on any board,
/// given what the transaction did so far, `Transaction.pending`, and its shapes). `rest` is how to see
/// the issues a run brought to more shapes than it says (a command to ask). Only the sugar makes one
/// (`registrar.drawChecks`).
@MainActor
public struct DrawCheck {
    let check: @MainActor (AnyShapeRecord, ShapeContext) -> [DrawIssue]
    let touched: (@MainActor (ChangeSet, ShapeContext) -> Set<ShapeID>)?
    let rest: String?
}

/// What checks shapes drawn for `canvas draw`: at most one plugin. Without one, a shape is checked
/// against its kind's schema (`registry.schemaViolations(of:)`).
public enum DrawChecks {}

extension DrawChecks: KeyedExtensionPoint {
    public typealias Contribution = DrawCheck
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of _: DrawCheck, for _: ShapeTarget) -> [AnyHashable] { [DrawPointKey(name: label)] }
    public static func summary(of _: DrawCheck, for _: ShapeTarget) -> String { label }
    static let label = "draw checks"
}

// MARK: Text formats

/// A shape a text names: what to write for it.
public struct DrawTextShape: Hashable, Sendable {
    public let id: ShapeID
    /// What it's called (folded): its title, or, for a shape the script renames, the title it will have.
    public let title: String
}

/// A row a text names after its shape (`"orders".customer_id`), for a text format: the shape, its record as the script starts
/// it, and the row.
public struct DrawTextRow {
    public let shape: DrawTextShape
    public let record: AnyShapeRecord
    public let row: PartName
}

/// What a text format may ask while it writes one string: the registry, the string's schema where it
/// is, and which shape a name stands for, found as the rest of the script finds one.
@MainActor
public struct DrawTextContext {
    public let registry: Registry
    /// The string's schema at its place, as its kind's schema declares it: its own members, and a
    /// `$ref` left unfollowed, so what's written beside the reference (an annotation a kind adds to
    /// a shared definition) is there to read.
    public let schema: JSONObject
    /// The shape whose attribute the string is, if it is a shape's: a new one has its id already, so
    /// a text that names a shape can refuse the shape itself (a type that is its own type).
    public let owner: ShapeID?
    let lookup: DrawTextLookup

    /// A service of the editor the script draws on (Types' index, say), for a text that must read what only a
    /// service knows: nil without its plugin. Read-only use: a format writes nothing but its string.
    public func service<S: EditorService>(_ type: S.Type) -> S? { lookup.editor.service(type) }

    /// The shape called `name`, as a title names one in the script, among those `admits` takes (nil:
    /// it does; a string says why it doesn't, as a clause that follows the kind: `which can't be
    /// named here`): a shape the script draws, restates or renames to it (also one drawn further
    /// down); else the one on the board the run draws on; else the one on the board the window
    /// shows; else the one anywhere else in the file the app can show. Two or more in the same
    /// place are `ambiguous_title`; shapes the script deletes don't count; and one that's called
    /// that but none `admits` is `invalid_value`, saying why. What's thrown is a refusal as the
    /// script's own are, which the run says on the statement's line.
    public func shape(called name: String, admitting admits: @MainActor (AnyShapeRecord) -> String? = { _ in nil }) throws(DrawError) -> DrawTextShape {
        try lookup.shape(called: name, admitting: { record, _ in admits(record) })
    }

    /// The row `written` names, when it's written as a script names a row after its shape's title (`"orders".customer_id`,
    /// `"orders API"."POST /orders"`): the shape found as `shape(called:admitting:)` finds one, then its row by name as a
    /// statement's end finds one (exactly, else folded; two of that name `ambiguous_title`, none `unknown_row` with the ones it's
    /// like), among the rows the shape has as the script starts. Nil for text not written so, which names a shape by its title.
    public func row(written: String, admitting admits: @MainActor (AnyShapeRecord) -> String? = { _ in nil }) throws(DrawError) -> DrawTextRow? {
        guard written.drop(while: \.isWhitespace).first == "\"", let parsed = try? ShapeName.parsingRow(written), let row = parsed.row,
              let title = parsed.name.title else { return nil }
        let shape = try shape(called: title, admitting: admits)
        return try lookup.row(named: row, of: shape, said: parsed.name.written)
    }

    /// A shape a name found (`shape(called:admitting:)`), as the script starts it: of its kind, its rows (`registry.parts(of:)`)
    /// as they are before the script writes them; nil for one gone.
    public func record(of shape: DrawTextShape) -> AnyShapeRecord? { lookup.record(of: shape) }
    /// The same, by id.
    public func record(of id: ShapeID) -> AnyShapeRecord? { lookup.record(of: id) }

    /// As above, for a rule that needs what the script writes on a shape it draws or restates: `admits`
    /// is also given the keys of the properties its statement writes, which its record, as the
    /// statement starts it, doesn't have yet (empty for a shape the script doesn't mention). A type
    /// the script draws with `schema:` is one, though its record has none until the statement is read.
    /// A caller that only asks whether there is one, and drops the refusal, says `suggesting: false`: its "did you mean"
    /// reads every title in the file.
    public func shape(called name: String, suggesting: Bool = true,
                      admitting admits: @MainActor (AnyShapeRecord, _ writing: Set<String>) -> String?) throws(DrawError) -> DrawTextShape {
        try lookup.shape(called: name, suggesting: suggesting, admitting: admits)
    }
}

/// How strings whose schema says `contentMediaType: mediaType` are written by a script: `write`
/// turns the text as the script wrote it into what the property keeps, or refuses it; `describes`
/// says in `canvas kinds` what the text takes (`<Title> names`, in brackets after the attribute's type). Only
/// the sugar makes one (`registrar.drawTextFormat`).
@MainActor
public struct DrawTextFormatting {
    let mediaType: String
    let describes: String
    /// A string a shape keeps as the words a person reads, for a format of words; nil for one of names (a color's, a type's).
    let plain: (@MainActor (String) -> String)?
    let write: @MainActor (String, DrawTextContext) throws(DrawError) -> String
}

/// How text of each media type is written in `canvas draw`: at most one plugin for each. A string
/// a script writes is written by the format of its schema's media type, wherever it is in the
/// value: a shape's attributes (and its styles'), an edge's own, and strings inside an object or a
/// list. A schema whose media type no format handles is kept as written.
public enum DrawTextFormats {}

extension DrawTextFormats: KeyedExtensionPoint {
    public typealias Contribution = DrawTextFormatting
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of format: DrawTextFormatting, for _: ShapeTarget) -> [AnyHashable] {
        [DrawPointKey(name: "draw text \(format.mediaType)")]
    }
    public static func summary(of format: DrawTextFormatting, for _: ShapeTarget) -> String { "draw text \(format.mediaType)" }

    /// A media type a schema can say, and words `canvas kinds` can show after it.
    public static func check(_ registry: Registry) throws(RegistryError) {
        for format in registry.contributions(to: DrawTextFormats.self).map(\.value) {
            guard !format.mediaType.isEmpty else { throw .invalid(point: "DrawTextFormats", reason: "a media type can't be blank") }
            guard !format.describes.isEmpty else {
                throw .invalid(point: "DrawTextFormats", reason: "\(format.mediaType) says nothing of what it describes, which canvas kinds shows after the type")
            }
        }
    }
}

// MARK: Reports

/// What a plugin says of a shape a run made, changed or restated, beside its validation issues: warnings
/// about what its statement wrote, and the shape's `problems` (what its values still need and what is
/// wrong with them), which the shape's row carries.
public struct DrawShapeReport: Sendable {
    public var warnings: [DrawIssue]
    public var problems: [ShapeProblem]
    /// Members the shape's row carries, by key, flat beside its own (`is`, say): only the keys the plugin declared
    /// (`registrar.drawReports(members:)`); any other is left out.
    public var members: [String: JSONValue]

    public init(warnings: [DrawIssue] = [], problems: [ShapeProblem] = [], members: [String: JSONValue] = [:]) {
        self.warnings = warnings
        self.problems = problems
        self.members = members
    }
}

/// How a plugin reports on a shape: `written` is what the statement wrote for each of its properties, by
/// key, after the value writers wrote them and before they joined what the shape held (nil for a shape
/// whose statement changed nothing: a restated one is reported on, never warned about), and `shapes` the
/// board as the script leaves it; `bothHeads` is whether the statement of a connection wrote `<->` (false for any
/// other shape). Only the sugar makes one (`registrar.drawReports`).
@MainActor
public struct DrawReporting {
    /// The keys of the members the report may add to a row.
    let members: [String]
    let report: @MainActor (AnyShapeRecord, _ written: JSONObject?, ShapeContext, _ bothHeads: Bool) -> DrawShapeReport
}

/// What reports on each shape and edge a run made, changed or restated, as the script leaves the board:
/// at most one plugin.
public enum DrawReports {}

extension DrawReports: KeyedExtensionPoint {
    public typealias Contribution = DrawReporting
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of _: DrawReporting, for _: ShapeTarget) -> [AnyHashable] { [DrawPointKey(name: label)] }
    public static func summary(of reporting: DrawReporting, for _: ShapeTarget) -> String {
        reporting.members.isEmpty ? label : label + " members " + reporting.members.joined(separator: ", ")
    }
    static let label = "draw reports"

    /// The members a report adds to a row are words a script reads beside the row's own: none blank, none twice,
    /// none the row's own (`line`, `did`, `kind`, `problems`), none an attribute an edge's row carries
    /// (`DrawEdges`), so a clash is a registry error and not a value lost.
    public static func check(_ registry: Registry) throws(RegistryError) {
        for reporting in registry.contributions(to: DrawReports.self).map(\.value) {
            try checkRowMembers(reporting.members, point: "DrawReports", in: registry)
        }
    }
}

/// Holds the members a plugin adds to a draw result's row to what a row can carry; `taken` are those another point adds.
@MainActor
func checkRowMembers(_ members: [String], taken: Set<String> = [], point: String, in registry: Registry) throws(RegistryError) {
    let rowKeys = Set(DrawChange.CodingKeys.allCases.map(\.stringValue))
    let attributes = Set(registry.contributions(to: DrawEdges.self).flatMap { $0.value.attributes })
    var seen = taken
    for key in members {
        func refuse(_ reason: String) -> RegistryError { .invalid(point: point, reason: "member \(key): \(reason)") }
        guard isScriptKey(key) else { throw refuse("a key is a word a row can carry") }
        guard !rowKeys.contains(key) else { throw refuse("a draw result's row has \(key) of its own") }
        guard !attributes.contains(key) else { throw refuse("an edge's row carries \(key) as an attribute") }
        guard seen.insert(key).inserted else { throw refuse("it's declared twice") }
    }
}

// MARK: Value writers

/// How a property's value a script writes is made what the shape keeps, for a property whose owner
/// says so: `write` turns the value as written into what it stores (names into ids: it may ask
/// `context.shape(called:)`, as a text format does), and `merge` joins it with what the shape holds
/// now (nil for a new shape, or one without it). A writer may take text too (`describes`, what the text says, which
/// `canvas kinds` shows before the property's own type): a quoted value is then handed to `write` as a string, where
/// it would be refused as JSON written as text, and `write` reads it (a table's columns, a line each). Only the sugar
/// makes one (`registrar.drawValueWriter`).
@MainActor
public struct DrawValueWriting {
    let key: String
    /// What a quoted value says, for a writer that takes text (`lines (name type …)`); nil for one that takes the
    /// property's JSON alone.
    let describes: String?
    let write: @MainActor (JSONValue, DrawTextContext) throws(DrawError) -> JSONValue
    let merge: @MainActor (_ written: JSONValue, _ held: JSONValue?, _ registry: Registry) -> JSONValue
    /// The edges the value as written implies, from the shape its statement draws (a column's line's `→ customers.id`: a key);
    /// nil for a writer whose values imply none.
    let edges: @MainActor (JSONValue, DrawTextContext) throws(DrawError) -> [DrawImpliedEdge]
    /// Whether its values imply edges at all (`edges` answers none otherwise).
    let impliesEdges: Bool
    /// What JSON a script writes is read as before the property's schema checks it, for a writer that takes a shorthand the
    /// stored form doesn't (a column's `"type": "uuid"` for `{"words": "uuid"}`); nil: as written.
    var reading: (@MainActor (JSONValue) -> JSONValue)? = nil
    /// What a value as the script wrote it leaves unplaced or unread, or says that its writer likely didn't mean, a sentence each, said as warnings on the statement's line when
    /// the statement changes what the shape holds (`held`) of it; nil: none.
    var notes: (@MainActor (_ written: JSONValue, _ held: JSONValue?) -> [String])? = nil
    /// What of a text is other properties' to write, for a writer whose words are written among another's (a table's `columns:`, whose
    /// lines may say its rules): nil, or nil from it, for none.
    var elsewhere: (@MainActor (_ text: String) -> DrawTextApart?)? = nil
}

/// A text a script gives one property, some of whose words are others' (`DrawValueWriting.elsewhere`): the run reads the statement as
/// if it had written each itself, joined to what it writes of it. Left whole where the statement writes one of the others as JSON,
/// which words can't join.
public struct DrawTextApart: Hashable, Sendable {
    /// What is left for the property it was written for.
    public var left: String
    /// Each other property's text, by key.
    public var others: [String: String]

    public init(left: String, others: [String: String]) {
        self.left = left
        self.others = others
    }
}

/// An edge a value implies (`DrawValueWriting.edges`): from the shape whose statement writes the value, at the row `fromRow`
/// (nil: the shape as a whole), to the shape called `to` (a title, found as an edge's end is), at its row `toRow`, with the edge
/// maker's attributes (`channel: foreign-key`). The run draws it as `edge "orders".customer_id -> "customers".id channel:
/// foreign-key` on the statement's line: an edge the script writes itself between the same rows is the same edge, drawn once,
/// and one the board has already is `unchanged`, so a value written again draws nothing new; a value that implies none leaves
/// the shape's edges alone.
public struct DrawImpliedEdge: Hashable, Sendable {
    public var fromRow: String?
    public var to: String
    public var toRow: String?
    public var attributes: [String: String]
    /// The type of edge the row has only one of, if it has: the edges of this type the board has from the row to anywhere else are
    /// this edge before it's re-aimed, and the run deletes them, as a line typed in the app re-aims the key its column had.
    public var replacesType: String?

    public init(fromRow: String?, to: String, toRow: String?, attributes: [String: String] = [:], replacesType: String? = nil) {
        self.fromRow = fromRow
        self.to = to
        self.toRow = toRow
        self.attributes = attributes
        self.replacesType = replacesType
    }
}

/// What writes a property's values in `canvas draw`: at most one plugin for each property key.
public enum DrawValueWriters {}

extension DrawValueWriters: KeyedExtensionPoint {
    public typealias Contribution = DrawValueWriting
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of writer: DrawValueWriting, for _: ShapeTarget) -> [AnyHashable] {
        [DrawPointKey(name: "draw value \(writer.key)")]
    }
    public static func summary(of writer: DrawValueWriting, for _: ShapeTarget) -> String { "draw value \(writer.key)" }

    /// A key a script can write: not blank.
    public static func check(_ registry: Registry) throws(RegistryError) {
        for writer in registry.contributions(to: DrawValueWriters.self).map(\.value) {
            if writer.key.isEmpty { throw .invalid(point: "DrawValueWriters", reason: "a property key can't be blank") }
            if writer.describes?.isEmpty == true {
                throw .invalid(point: "DrawValueWriters", reason: "\(writer.key) takes text and says nothing of it, which canvas kinds shows")
            }
        }
    }
}

// MARK: Groups

/// How shapes are grouped, for `canvas draw`'s `group` and `ungroup`. The plugin that owns what a group is writes them: `group` is
/// handed the shapes a statement names (two or more, each once, all on the board the run draws on, in the order written) and the
/// run's transaction, and puts exactly those shapes in one group of their own; `ungroup`, the shapes it names (one or more, each
/// once), and leaves each in no group. Each writes through the transaction, a read-only shape refusing the write as it refuses any
/// (the run says which, `read_only`), and says whether it changed anything: a group already as asked, or shapes already in none,
/// are no change, and the statement's row says `unchanged`. A run applies the statements in script order, once every shape and
/// edge it draws is in the transaction, so a shape the script draws can be named. Draw knows no meaning of a group: not what holds
/// one, nor which of the shapes are in one. Only the sugar makes one (`registrar.drawGroups`).
@MainActor
public struct DrawGrouping {
    let group: @MainActor (_ shapes: [ShapeID], _ transaction: inout Transaction) -> Bool
    let ungroup: @MainActor (_ shapes: [ShapeID], _ transaction: inout Transaction) -> Bool
}

/// What groups shapes for `canvas draw`: at most one plugin.
public enum DrawGroups {}

extension DrawGroups: KeyedExtensionPoint {
    public typealias Contribution = DrawGrouping
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of _: DrawGrouping, for _: ShapeTarget) -> [AnyHashable] { [DrawPointKey(name: label)] }
    public static func summary(of _: DrawGrouping, for _: ShapeTarget) -> String { label }
    static let label = "draw groups"
}

// MARK: Lines through a shape

/// A connection a document draws, as `canvas measure` makes it: its record and the shapes its two ends name.
public struct DrawnConnection {
    public let record: AnyShapeRecord
    public let from: ShapeID
    public let to: ShapeID
}

/// Two connections the app draws as the halves of one line through a shape, `first ——[through]——> second`: the first runs into
/// `through` and the second out of it, and what is between them is one arc through it.
public struct DrawLine: Hashable, Sendable {
    public let first: ShapeID
    public let second: ShapeID
    public let through: ShapeID

    public init(first: ShapeID, second: ShapeID, through: ShapeID) {
        self.first = first
        self.second = second
        self.through = through
    }
}

/// Which connections the app draws as one line through a shape, for `canvas measure` of a document, so a tool that lays the document
/// out sees the line the app will draw (canvas-digest's check): handed the connections the document draws and the shapes they join,
/// by id, it answers the pairs. The plugin that says which arrows make one line says it (Types': the two ends of a relationship
/// type); Draw knows no meaning of it. Only the sugar makes one (`registrar.drawLines`).
@MainActor
public struct DrawLining {
    let lines: @MainActor (_ connections: [DrawnConnection], _ shapes: [ShapeID: AnyShapeRecord], Registry) -> [DrawLine]
}

/// What says which connections are one line, for `canvas measure`: at most one plugin.
public enum DrawLines {}

extension DrawLines: KeyedExtensionPoint {
    public typealias Contribution = DrawLining
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of _: DrawLining, for _: ShapeTarget) -> [AnyHashable] { [DrawPointKey(name: label)] }
    public static func summary(of _: DrawLining, for _: ShapeTarget) -> String { label }
    static let label = "draw lines"
}

/// The one key each draw point's contribution claims: "draw names" in a conflict.
struct DrawPointKey: Hashable, CustomStringConvertible {
    let name: String
    var description: String { name }
}

/// Whether a key is a word a script can write before a colon: what every point that takes keys a script
/// writes (an edge's attributes and identity, a report's members) checks.
func isScriptKey(_ key: String) -> Bool {
    !key.isEmpty && !key.contains(where: { $0.isWhitespace || $0 == ":" || $0 == "\"" })
}

// MARK: Sugar (what the concerns write)

extension PluginRegistrar {
    /// Reports on each shape and edge `canvas draw` makes, changes or restates, once the script's shapes
    /// are all in the transaction (so a type drawn further down is read): `problems` go on the shape's
    /// row, `warnings` among the run's, with the statement's line, and `members` (the keys declared here)
    /// beside the row's own. It is also asked of each connection a run deletes, with the record as it was,
    /// which the transaction no longer has: for its members and warnings only. At most one plugin reports.
    public mutating func drawReports(members: [String] = [],
                                     _ report: @escaping @MainActor (AnyShapeRecord, _ written: JSONObject?, ShapeContext, _ bothHeads: Bool) -> DrawShapeReport) {
        contribute(DrawReporting(members: members, report: report), to: DrawReports.self)
    }

    /// Says which of the connections a document draws the app draws as the halves of one line through a shape (`canvas measure` of
    /// a document answers them as `lines`): handed the connections, each with the shapes its ends name, and those shapes by id, in the
    /// order the document lists them. At most one plugin says it.
    public mutating func drawLines(_ lines: @escaping @MainActor (_ connections: [DrawnConnection], _ shapes: [ShapeID: AnyShapeRecord], Registry) -> [DrawLine]) {
        contribute(DrawLining(lines: lines), to: DrawLines.self)
    }

    /// Writes the values of the property `key` in `canvas draw`: `write` gets the value as the script
    /// wrote it (JSON) and what it may ask (`DrawTextContext`), and returns what the property stores,
    /// or throws a refusal, which `draw` says on the statement's line; `merge` joins that with what the
    /// shape holds now (`held`: nil for a new shape, or one without a value), and its result is what
    /// the shape is set to, so a script run again changes nothing. Without a writer a value replaces
    /// what the shape holds. At most one plugin writes each property.
    /// `describes`, for a writer that takes text as well as the property's JSON: what the text says, which `canvas
    /// kinds` shows as what the attribute takes (`lines (name type [null] …)`, then `or` and the property's own type),
    /// and a quoted value reaches `write` as a string for it to read. `notes`: what that text leaves unplaced or unread and `held` doesn't
    /// hold already, a sentence each, said as warnings on the line of a statement that changes the value. `reading`, for a writer that
    /// takes a shorthand in its JSON the stored form doesn't: what the JSON is read as before the property's schema checks it.
    public mutating func drawValueWriter(for key: PropertyKey, describes: String? = nil,
                                         reading: (@MainActor (JSONValue) -> JSONValue)? = nil,
                                         write: @escaping @MainActor (JSONValue, DrawTextContext) throws(DrawError) -> JSONValue = { value, _ in value },
                                         notes: (@MainActor (_ written: JSONValue, _ held: JSONValue?) -> [String])? = nil,
                                         merge: @escaping @MainActor (_ written: JSONValue, _ held: JSONValue?) -> JSONValue) {
        contribute(DrawValueWriting(key: key.rawValue, describes: describes, write: write, merge: { written, held, _ in merge(written, held) },
                                    edges: { _, _ in [] }, impliesEdges: false, reading: reading, notes: notes), to: DrawValueWriters.self)
    }

    /// The same for a writer whose values imply edges (`DrawImpliedEdge`): `implies` gives the edges the value as written implies,
    /// from the shape its statement draws, which the run draws with the script's own. `elsewhere`, for a writer whose text may hold
    /// words of another property's: which are whose.
    public mutating func drawValueWriter(for key: PropertyKey, describes: String? = nil,
                                         reading: (@MainActor (JSONValue) -> JSONValue)? = nil,
                                         write: @escaping @MainActor (JSONValue, DrawTextContext) throws(DrawError) -> JSONValue,
                                         implies: @escaping @MainActor (JSONValue, DrawTextContext) throws(DrawError) -> [DrawImpliedEdge],
                                         notes: (@MainActor (_ written: JSONValue, _ held: JSONValue?) -> [String])? = nil,
                                         elsewhere: (@MainActor (_ text: String) -> DrawTextApart?)? = nil,
                                         merge: @escaping @MainActor (_ written: JSONValue, _ held: JSONValue?) -> JSONValue) {
        contribute(DrawValueWriting(key: key.rawValue, describes: describes, write: write, merge: { written, held, _ in merge(written, held) },
                                    edges: implies, impliesEdges: true, reading: reading, notes: notes, elsewhere: elsewhere), to: DrawValueWriters.self)
    }

    /// The same, `merge` handed the registry too, for a join that goes by what other plugins say (Types keeps every
    /// directive plugins hold in a schema, `registry.heldDirectives`).
    public mutating func drawValueWriter(for key: PropertyKey, describes: String? = nil,
                                         write: @escaping @MainActor (JSONValue, DrawTextContext) throws(DrawError) -> JSONValue = { value, _ in value },
                                         notes: (@MainActor (_ written: JSONValue, _ held: JSONValue?) -> [String])? = nil,
                                         merge: @escaping @MainActor (_ written: JSONValue, _ held: JSONValue?, _ registry: Registry) -> JSONValue) {
        contribute(DrawValueWriting(key: key.rawValue, describes: describes, write: write, merge: merge, edges: { _, _ in [] }, impliesEdges: false,
                                    notes: notes), to: DrawValueWriters.self)
    }

    /// Names shapes for `canvas draw`: `name` is what a shape is called (folded, as `fold` folds a
    /// title; nil for none, or blank), `namingProperty` the property of a kind's schema a title is
    /// written to (nil: its shapes can't be given one), `isDerived` whether the kind works a name out
    /// by itself (`title { … }`; no shipped kind's), `isOneOnBoard` whether a kind's name is which
    /// thing a shape stands for, so a board has one of a name, whatever its case (a script that says
    /// it again updates it where it is, and one with no name is refused), `keepsCase` whether such a
    /// kind's names are the same only letter for letter, and `fold` how a title a
    /// script writes is folded before it's matched (nil: it's blank). At most one plugin names shapes.
    public mutating func drawNames(name: @escaping @MainActor (AnyShapeRecord, Registry) -> String?,
                                   namingProperty: @escaping @MainActor (ShapeKind, Registry) -> String?,
                                   isDerived: @escaping @MainActor (ShapeKind, Registry) -> Bool,
                                   isOneOnBoard: @escaping @MainActor (ShapeKind, Registry) -> Bool = { _, _ in false },
                                   keepsCase: @escaping @MainActor (ShapeKind, Registry) -> Bool = { _, _ in false },
                                   fold: @escaping @Sendable (String) -> String?) {
        contribute(DrawNaming(name: name, namingProperty: namingProperty, isDerived: isDerived, isOneOnBoard: isOneOnBoard, keepsCase: keepsCase, fold: fold),
                   to: DrawNames.self)
    }

    /// Names a shape that has no title for the pill `canvas draw` puts beside the shape an edge ends at on another board:
    /// `label` is what the shape is called where it is named in words (nil for none). At most one plugin names them.
    public mutating func drawLabels(_ label: @escaping @MainActor (AnyShapeRecord, Registry) -> String?) {
        contribute(DrawLabeling(label: label), to: DrawLabels.self)
    }

    /// Makes edges for `canvas draw`: `kind` is what connections are (nil: nothing draws them now,
    /// and an edge is `no_edges`), `attributes` the keys an edge takes beside `from:` and `to:`,
    /// `sides` which sides of a kind an edge may leave by and what it carries from each, `rows` what an
    /// edge at one of its rows carries (what `canvas kinds` lists; none by default), `ends` which shapes
    /// a connection starts and ends on (nil: not two), and
    /// `make` a connection as a request asks, not inserted: new (`existing` nil), or `existing`
    /// changed (only what the request names; itself when nothing would change). It throws what it
    /// can't do, with a reason (`no_channel`, `cannot_connect`, `invalid_value`); `draw` says which
    /// line. Its closure says so, `{ request, existing, shapes throws(DrawError) in … }`, as a
    /// command's does. `shapes` is the board as the script leaves it, so either end may be new. At
    /// most one plugin makes edges. `tellsApart` names those of `attributes` that tell two edges of one pair apart, each
    /// with the word that says it tells none: an edge that writes one is another arrow than the pair's that hold another
    /// value of it (two channels between one endpoint and one table).
    public mutating func drawEdges(kind: @escaping @MainActor (Registry) -> ShapeKind?, attributes: [String] = [],
                                   tellsApart: [String: String] = [:],
                                   sides: @escaping @MainActor (ShapeKind, Registry) -> [EdgeRequest.Side: [String]],
                                   rows: @escaping @MainActor (ShapeKind, Registry) -> [String] = { _, _ in [] },
                                   ends: @escaping @MainActor (AnyShapeRecord, Registry) -> (from: ShapeID, to: ShapeID)?,
                                   parts: @escaping @MainActor (AnyShapeRecord, Registry) -> (from: PartID?, to: PartID?) = { _, _ in (nil, nil) },
                                   line: DrawLinePoints? = nil,
                                   make: @escaping @MainActor (EdgeRequest, AnyShapeRecord?, ShapeContext) throws(DrawError) -> AnyShapeRecord) {
        contribute(DrawEdging(kind: kind, attributes: attributes, tellsApart: tellsApart, sides: sides, rows: rows, ends: ends, parts: parts, line: line, make: make), to: DrawEdges.self)
    }

    /// Says that the property `key` of the edge kind tells two edges of one pair apart in `canvas draw`
    /// (an arrow's `is`): a statement that writes it addresses the edge of the pair that holds that value,
    /// and one that writes none of these keys any edge of the pair (two are `ambiguous_edge`). The plugin
    /// that owns the property says so; a property the edge kind lacks tells nothing apart. At most one
    /// plugin names each key.
    public mutating func drawEdgeIdentity(_ key: PropertyKey) {
        contribute(DrawEdgeIdentifying(key: key.rawValue), to: DrawEdgeIdentities.self)
    }

    /// Checks each shape `canvas draw` makes or changes, as the script leaves the board: what it
    /// finds is reported as warnings (an error too: the shape is drawn, invalid). `touched` says, of
    /// what a run wrote (the transaction's `pending`, and its shapes), which other shapes to look at,
    /// on any board of the file: the run checks each as it found it and as it leaves it, by `check`,
    /// and warns of each issue it brought to one (at most `Drawing.broughtLimit` shapes, then a count
    /// and `rest`, a command that lists them all). It may name more shapes than change, never fewer.
    /// Without it a run says only what is wrong with the shapes it wrote. At most one plugin checks shapes.
    public mutating func drawChecks(touched: (@MainActor (ChangeSet, ShapeContext) -> Set<ShapeID>)? = nil, rest: String? = nil,
                                    _ check: @escaping @MainActor (AnyShapeRecord, ShapeContext) -> [DrawIssue]) {
        contribute(DrawCheck(check: check, touched: touched, rest: rest), to: DrawChecks.self)
    }

    /// Groups shapes for `canvas draw`'s `group "A" and "B"` and `ungroup "A"`: `group` puts the shapes it is handed (two or more,
    /// each once, on the board the run draws on, in the order the statement names them) in one group of their own, `ungroup` takes
    /// the shapes it is handed (one or more, each once) out of every group; each writes through the transaction the run applies
    /// everything in, once every shape and edge the script draws is in it, and says whether it changed anything (a group already as
    /// asked, or shapes already in none, change nothing). A shape that is read-only refuses the write as any change is refused, and
    /// the run says so (`read_only`). Without this, a script with either statement is `no_groups`. At most one plugin groups shapes.
    public mutating func drawGroups(group: @escaping @MainActor (_ shapes: [ShapeID], _ transaction: inout Transaction) -> Bool,
                                    ungroup: @escaping @MainActor (_ shapes: [ShapeID], _ transaction: inout Transaction) -> Bool) {
        contribute(DrawGrouping(group: group, ungroup: ungroup), to: DrawGroups.self)
    }

    /// Writes the strings of a script whose schema says `contentMediaType: mediaType`: `write` gets
    /// the text as the script wrote it (its string's escapes undone) and what it may ask
    /// (`DrawTextContext`), and returns the text to keep, or throws a refusal, which `draw` says on
    /// the statement's line (its closure says so, `{ text, context throws(DrawError) in … }`).
    /// `describes` is said after the attribute's type in `canvas kinds`, as `text (<Title> names)`.
    /// `plain`, for a format of words (a color's name or a type's is none), says a string the shape keeps as a person reads it
    /// (mention text's `@[label](shape:ID)` is `@label`): such a property holds the shape's words, and a rewrite of it says what it
    /// dropped. At most one plugin writes each media type.
    public mutating func drawTextFormat(mediaType: String, describes: String,
                                        plain: (@MainActor (String) -> String)? = nil,
                                        write: @escaping @MainActor (String, DrawTextContext) throws(DrawError) -> String) {
        contribute(DrawTextFormatting(mediaType: mediaType, describes: describes, plain: plain, write: write), to: DrawTextFormats.self)
    }
}

// MARK: Reading them

extension Registry {
    /// Whether a script can name a shape of `kind` at all: it has a property a title is written to,
    /// or a title worked out from what it is. A kind that can't be named lists no channels in
    /// `canvas kinds`, and its shapes are ends of edges only as `drawCanName(_:)` of a record says.
    @MainActor public func drawCanName(_ kind: ShapeKind) -> Bool {
        guard let naming = drawNaming else { return false }
        return naming.namingProperty(kind, self) != nil || naming.isDerived(kind, self)
    }

    /// Whether a script can name this shape, by its title or, with none, by its id: a shape of a kind
    /// it can name (`drawCanName(_:)` of the kind), or a stand-in that stands for what's provided for
    /// what its record asks (a reference drawn by its query), which has no title and names no shape
    /// it could be named by instead. An arrow is named by its two ends, and a stand-in for the shapes
    /// its record names by the shape it stands for, so neither is.
    @MainActor public func drawCanName(_ record: AnyShapeRecord) -> Bool {
        if drawCanName(record.kind) { return true }
        guard let forwarding = standIns.forwarding(of: record), case .provided = forwarding else { return false }
        return true
    }

    /// Whether something makes connections for `canvas draw`, and so `drawConnection` can.
    @MainActor public var drawsConnections: Bool { drawEdging?.kind(self) != nil }

    /// A new connection from one shape to another, by id: the maker `canvas draw` makes `edge "A" -> "B"`
    /// with, on the channel policy it picks (the first channel the start has a dot on that the end
    /// takes; a plain connection when neither has ports), not inserted. Nil when nothing makes
    /// connections or the maker refuses the pair (an end that can't be connected, no channel they
    /// share), which `draw` would say with a reason. `shapes` is the board the connection is made
    /// in, either end in it. `standingFor` is what an end stands for when it is a stand-in
    /// (`EdgeRequest.fromStandsFor`, `toStandsFor`): the ends are then connected as what they stand for
    /// is. `beside` names the connections already joining the pair, for a maker that draws a second
    /// apart from the first; nil: the maker reads them. `parts` are the parts of the ends it joins (rows), none for whole shapes, and
    /// `attributes` the maker's own, as the statement would write them (`channel: none`).
    @MainActor public func drawConnection(from: ShapeID, to: ShapeID, in shapes: ShapeContext,
                                          standingFor: (from: [ShapeKind], to: [ShapeKind]) = ([], []),
                                          beside: [ShapeID]? = nil, parts: (from: PartID?, to: PartID?) = (nil, nil),
                                          attributes: [String: String] = [:]) -> AnyShapeRecord? {
        guard let edging = drawEdging, let kind = edging.kind(self) else { return nil }
        let request = EdgeRequest(from: from, to: to, fromPart: parts.from, toPart: parts.to, attributes: attributes,
                                  fromStandsFor: standingFor.from, toStandsFor: standingFor.to, beside: beside, goesRound: true)
        guard let made = try? edging.make(request, nil, shapes), made.kind == kind else { return nil }
        return made
    }

    /// What names shapes, if something does.
    public var drawNaming: DrawNaming? { contributions(to: DrawNames.self).first?.value }
    var drawEdging: DrawEdging? { contributions(to: DrawEdges.self).first?.value }
    /// The attributes of the maker that tell the edges of one pair apart, each with the word that says it tells none.
    var drawEdgeApart: [String: String] { drawEdging?.tellsApart ?? [:] }
    /// The property keys that tell the edges of one pair apart, in plugin order.
    var drawEdgeIdentityKeys: [String] { contributions(to: DrawEdgeIdentities.self).map(\.value.key) }
    var drawCheck: DrawCheck? { contributions(to: DrawChecks.self).first?.value }

    /// What a pill for a shape with no title is called: what Mentions would call it (a note by its words or its values), else its
    /// kind's name.
    @MainActor func drawLabel(of record: AnyShapeRecord) -> String {
        contributions(to: DrawLabels.self).first?.value.label(record, self) ?? "Untitled " + label(of: record.kind).name
    }

    /// What groups shapes for `group` and `ungroup`, if something does.
    var drawGrouping: DrawGrouping? { contributions(to: DrawGroups.self).first?.value }

    var drawReporting: DrawReporting? { contributions(to: DrawReports.self).first?.value }

    /// What says which connections are one line through a shape, if something does.
    var drawLining: DrawLining? { contributions(to: DrawLines.self).first?.value }

    /// The writers of values, by property key.
    var drawValueWriters: [String: DrawValueWriting] {
        Dictionary(contributions(to: DrawValueWriters.self).map { ($0.value.key, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// The formats that write text, by media type.
    var drawTextFormats: [String: DrawTextFormatting] {
        Dictionary(contributions(to: DrawTextFormats.self).map { ($0.value.mediaType, $0.value) }, uniquingKeysWith: { first, _ in first })
    }
}
