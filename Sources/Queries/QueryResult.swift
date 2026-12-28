import Canvas
import CanvasRPC
import CoreGraphics
import QueryLanguage
import Topology

// What a query is asked with, and what it answers: the shapes that match, in file order, as rows,
// with how many there are, what's worth saying about the answer, and what it cost. Rows are values,
// made off the main actor and read anywhere; the command line writes them as JSON.

/// A query to run (`QueryState.run(_:)`): its text, how many rows to list, whether to list any, and
/// which of each row's attributes to show.
public struct QueryRequest: Sendable, Equatable {
    /// Which attributes a row shows.
    public enum Properties: Sendable, Equatable {
        /// Every attribute the shape has, text cut at `QueryBudget.cut` characters (`cut` names those).
        case all
        /// None: `id`, `kind`, `title`, `board` and `inside` alone.
        case none
        /// Only these, whole.
        case only([String])
    }

    public var text: String
    /// The most rows listed, at least 1 (`every`: all of them); `count` is always of all.
    public var limit: Int
    /// Only how many match: no rows.
    public var countOnly: Bool
    public var properties: Properties
    /// How to put the matches together, and list the groups (`QueryResult.groups`, at most `limit`) in place of rows. Nil: rows.
    public var grouping: QueryGrouping?
    /// Which edges the query's edge words see: with every stand-in forwarded (`.resolved`, the
    /// default, what every caller has always had), or as `.recorded` or `.literal` say
    /// (`EdgeView`). Those inside `:as-drawn()` see them as they were drawn, whatever this says.
    public var edges: EdgeView
    /// How long to wait, at most, for answers still arriving (`TopologyIndex.isSettling`) before the
    /// query takes up the file: only a query that reads edges, or holds a word that waits as they do
    /// (`QueryPlan.waitsForAnswers`), waits, holding nothing of the file, and one that goes on with answers
    /// still pending says so (`pending`). The wait counts against the deadline. Nil: don't wait.
    public var settle: Duration?
    /// The most time the query may take in all, from when it's run, where the file's own deadline
    /// (`QueryBudget.deadline(forShapes:)`) is a time without a sign of life: what a caller that has
    /// someone waiting for the answer says, as `canvas query` does (`QueryBudget.commandDeadline`,
    /// under `canvas`'s wait). Nil: the file's alone.
    public var deadline: Duration?

    public init(_ text: String, limit: Int = QueryBudget.rows, countOnly: Bool = false, properties: Properties = .all, grouping: QueryGrouping? = nil,
                edges: EdgeView = .resolved, settle: Duration? = nil, deadline: Duration? = nil) {
        self.grouping = grouping
        self.text = text
        self.limit = limit
        self.countOnly = countOnly
        self.properties = properties
        self.edges = edges
        self.settle = settle
        self.deadline = deadline
    }

    /// The `limit` of a request for every row, however many match.
    public static let every = Int.max
}

/// One query of a batch (`QueryState.matches(_:)`): ids only, for a plugin that keeps answers.
public struct QueryMatchRequest: Sendable {
    public var text: String
    /// The shape this request is about, which its query's `:scope`, `:scope-start` and `:scope-end`
    /// name (`QueryBinding.scope`): each request of a batch has its own, so a phrase asked of many
    /// shapes is one text in one batch. A query that uses those words and has none is refused
    /// (`unsupported`) alone, and a shape that is none the query ranges over (gone, kept aside, on a
    /// board the app can't show) is refused `unknown_id`, as `#<id>` would be. Nil: bound to nothing.
    /// Or one of the shape's rows: the edge words anchored at `:scope` then read the edges a walk follows
    /// from that row (`LayeredWalk`), those at it and those at its shape as a whole.
    public var scope: PartAddress?
    /// Whether the answer says which rows of its matches the edges at `:scope` come in at
    /// (`QueryMatches.parts`): what a hover marks of the shapes one step away.
    public var findsParts = false
    /// The edges its edge words see: `.recorded` for a stand-in's own query, which asks what to
    /// stand for and so can't see through itself. Those inside `:as-drawn()` see them as they were drawn.
    public var edges: EdgeView
    /// At most this many ids, at least 1 (`every`, the default: all of them); `count` is of all
    /// admitted. Ids are no rows, so none is built for them.
    public var limit: Int
    /// Whether a match may be listed, asked off the main actor of each before `limit` is applied:
    /// the first match is the first admitted one, and `count` counts the admitted.
    public var admitting: @Sendable (AnyShapeRecord) -> Bool
    /// Of the matches `admitting` turns away, those a step of the caller's could admit (a shape that
    /// could be made public), asked off the main actor of each: counted apart (`QueryMatches.heldBack`),
    /// so the caller can say what it left out. Nil: none is.
    public var holdingBack: (@Sendable (AnyShapeRecord) -> Bool)?

    public init(_ text: String, scope: ShapeID? = nil, edges: EdgeView = .resolved, limit: Int = QueryMatchRequest.every,
                admitting: @escaping @Sendable (AnyShapeRecord) -> Bool = { _ in true },
                holdingBack: (@Sendable (AnyShapeRecord) -> Bool)? = nil) {
        self.text = text
        self.scope = scope.map { PartAddress($0) }
        self.edges = edges
        self.limit = limit
        self.admitting = admitting
        self.holdingBack = holdingBack
    }

    /// Every match for a place a walk can be, a shape or one of its rows, with the rows the edges there come in at
    /// (`findsParts`): one step of a walk (`QueryState.reaches(_:)` is the whole of it).
    public init(_ text: String, steppingFrom place: PartAddress, edges: EdgeView = .resolved) {
        self.init(text, edges: edges)
        scope = place
        findsParts = true
    }

    /// The `limit` of a request for every match, however many: what a plugin that shows or stands for
    /// all of them asks (the lights a hover shows, a reference that stands for every match).
    public static let every = Int.max
}

/// A batched query's answer: what ran, and the shapes, by id.
public struct QueryMatches: Sendable, Equatable {
    /// What ran, as the language writes it (`QueryPlan.canonical`).
    public var canonical: String
    /// The admitted matches in file order, at most the request's `limit`.
    public var ids: [ShapeID]
    /// How many shapes match and are admitted, listed or not.
    public var count: Int
    /// How many shapes match and are held back: turned away by `admitting`, taken by the request's
    /// `holdingBack`. 0 for a request that holds none back.
    public var heldBack: Int
    /// For a request that asks (`findsParts`), the rows of the shapes in `ids` that the edges at `:scope`
    /// come in at, of those that stand alone, each once: none for a shape they come to as a whole.
    public var parts: [PartAddress]
    /// `editor.revision` as the file was taken up: every request of a batch has the same.
    public var revision: Int

    public init(canonical: String, ids: [ShapeID], count: Int, heldBack: Int = 0, parts: [PartAddress] = [], revision: Int) {
        self.canonical = canonical
        self.ids = ids
        self.count = count
        self.heldBack = heldBack
        self.parts = parts
        self.revision = revision
    }
}

/// A query's answer: the query as the language writes it, how many shapes match, the first of them
/// as rows in file order, what's worth saying about it, and the board shown as it took up the file.
public struct QueryResult: Sendable {
    /// What ran, as the language writes it (`QueryPlan.canonical`).
    public var query: String
    /// How many shapes match, listed or not.
    public var count: Int
    /// The first `limit` of them, in file order; none when only counting.
    public var rows: [QueryRow]
    public var warnings: [QueryWarning]
    /// The board the window showed as the query took up the file (`:current-board`'s), and the
    /// boards from the root down to it: where it ran, which may not be where its request found the
    /// window, since a query may wait for answers to settle, or for a model to write it.
    public var shown: BoardID
    public var shownPath: [BoardID]
    /// What it cost, on the main actor and off it.
    public var timings: QueryTimings
    /// What the words the query names say the file no longer holds (`QueryAbsent`, the words' `absent`), each
    /// id once, in the order the words say them (the words in the order of their names); empty for none.
    /// Kept when only counting.
    public var absent: [QueryAbsent]
    /// The matches put together, where the request says how (`QueryRequest.grouping`).
    public var groups: QueryGroups?

    public init(query: String, count: Int, rows: [QueryRow], warnings: [QueryWarning], shown: BoardID = .root, shownPath: [BoardID] = [.root],
                timings: QueryTimings = QueryTimings(), absent: [QueryAbsent] = [], groups: QueryGroups? = nil) {
        self.absent = absent
        self.groups = groups
        self.query = query
        self.count = count
        self.rows = rows
        self.warnings = warnings
        self.shown = shown
        self.shownPath = shownPath
        self.timings = timings
    }
}

/// A shape that matched: its id (what a follow-up names it by, `#…`), kind, name, the board it's on
/// ("root" or its owner's id) and the names of the shapes it's inside, outermost first (the owners
/// of the boards above it, as the path names them, and the containers it's in, by their names, else
/// their kinds' labels); its attributes as they read (own properties as encoded, added ones when
/// set, text through its format; none that says where it is, which `at` does, and not its name); which of them were
/// cut; where it is (`at`); where it runs, if it's a connection; and whether it's being typed into.
public struct QueryRow: Sendable, Equatable {
    public var id: ShapeID
    public var kind: ShapeKind
    /// Nil for an untitled shape.
    public var title: String?
    public var board: BoardID
    /// Empty for a shape inside nothing (on the top board, in no container).
    public var inside: [String]
    /// Where the shape is: its stored box, `[[x, y], [width, height]]` in world units, as the engine reads the file (off the
    /// main actor); `canvas query` says the frame it is laid out in instead, as a draw's row says it (QueryCommands, on the main
    /// actor). Nil for a shape with no box (an arrow). On every row, whatever properties are listed.
    public var at: CGRect?
    /// Nil when the request lists none.
    public var properties: JSONObject?
    /// The attributes cut at `QueryBudget.cut` characters, by name; nil for none.
    public var cut: [String]?
    public var connection: QueryConnection?
    /// True while it's being typed into; nil otherwise.
    public var editing: Bool?
    /// In a query that names a word that says why a shape matched (`:incomplete`, `:invalid`), what the
    /// app says of this one: a field and what's the matter with it. Nil for a row with none.
    public var problems: [ShapeProblem]?
    /// What the words the query names add to the rows they matched (`registrar.queryPseudoClass(rowMembers:)`), by
    /// member, written flat beside the row's own members. Nil for none.
    public var members: [String: JSON]?

    /// The keys a row writes of its own, which a word's members can't be.
    public static let ownKeys: Set<String> = Set(Key.allCases.map(\.rawValue))

    public init(id: ShapeID, kind: ShapeKind, title: String? = nil, board: BoardID = .root, inside: [String] = [], at: CGRect? = nil,
                properties: JSONObject? = nil, cut: [String]? = nil, connection: QueryConnection? = nil, editing: Bool? = nil,
                problems: [ShapeProblem]? = nil, members: [String: JSON]? = nil) {
        self.at = at
        self.members = members
        self.id = id
        self.kind = kind
        self.title = title
        self.board = board
        self.inside = inside
        self.properties = properties
        self.cut = cut
        self.connection = connection
        self.editing = editing
        self.problems = problems
    }
}

/// Something a shape's values still need, or have wrong, as a result lists it: a draw's row and a query's. `field` is the member of the property it is about and `path` where in its value (a
/// JSON Pointer), each nil when the problem is about the whole shape; `class` what it is (`needed`,
/// `wrong`, `warning`); `message` what the app says of it.
public struct ShapeProblem: Sendable, Hashable, Encodable {
    public var field: String?
    public var path: String?
    public var problemClass: String
    public var message: String

    public init(field: String?, path: String?, class problemClass: String, message: String) {
        self.field = field
        self.path = path
        self.problemClass = problemClass
        self.message = message
    }

    private enum CodingKeys: String, CodingKey {
        case field, path, problemClass = "class", message
    }
}

/// Written as the command line shows it: what's absent (no title, inside nothing, no properties,
/// nothing cut, not a connection, not being typed into) is left out.
extension QueryRow: Encodable {
    fileprivate enum Key: String, CodingKey, CaseIterable {
        case id, kind, title, board, inside, at, properties, cut, connection, editing, problems
    }

    private struct MemberKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue _: Int) { nil }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encode(board, forKey: .board)
        if !inside.isEmpty { try container.encode(inside, forKey: .inside) }
        try container.encodeIfPresent(at, forKey: .at)
        try container.encodeIfPresent(properties, forKey: .properties)
        try container.encodeIfPresent(cut, forKey: .cut)
        try container.encodeIfPresent(connection, forKey: .connection)
        try container.encodeIfPresent(editing, forKey: .editing)
        try container.encodeIfPresent(problems, forKey: .problems)
        if let members, !members.isEmpty {
            var more = encoder.container(keyedBy: MemberKey.self)
            for (key, value) in members.sorted(by: { $0.key < $1.key }) { try more.encode(value, forKey: MemberKey(stringValue: key)) }
        }
    }
}

/// Where a connection (a shape that carries an edge itself, in slot `""`: an arrow) runs: its edge's
/// type, from the shape it starts on to the shape it ends on.
///
/// A connection into or out of a stand-in (`EdgeForwarding`) reads, in the resolved view, at what
/// the stand-in stands for: `from` and `to` are the first such pair in file order, `via` says which
/// stand-in each end that was one went through, and `more` the other pairs (a stand-in for several
/// shapes), in file order. A connection as it was drawn has neither.
public struct QueryConnection: Sendable, Equatable, Encodable {
    public var type: EdgeTypeID
    public var from: QueryEnd
    public var to: QueryEnd
    /// The stand-in at each end that went through one; nil when no end did.
    public var via: QueryVia?
    /// The other resolved pairs, in file order; nil when there are none.
    public var more: [QueryPair]?

    public init(type: EdgeTypeID, from: QueryEnd, to: QueryEnd, via: QueryVia? = nil, more: [QueryPair]? = nil) {
        self.type = type
        self.from = from
        self.to = to
        self.via = via
        self.more = more
    }
}

/// The stand-ins a connection went through: the one at its start, the one at its end, each only if
/// that end was one.
public struct QueryVia: Sendable, Equatable, Encodable {
    public var from: QueryEnd?
    public var to: QueryEnd?

    public init(from: QueryEnd? = nil, to: QueryEnd? = nil) {
        self.from = from
        self.to = to
    }
}

/// One resolved pair of a connection: where it starts and where it ends.
public struct QueryPair: Sendable, Equatable, Encodable {
    public var from: QueryEnd
    public var to: QueryEnd

    public init(from: QueryEnd, to: QueryEnd) {
        self.from = from
        self.to = to
    }
}

/// An end of a connection: its shape's id, its name if it has one, and the row of it the connection is bound to, by the
/// row's name, when it's bound to one (a key's column, `customer_id`; an endpoint, `POST /orders/{id}/refunds`) and the
/// shape's kind names its parts (`registrar.queryPartNames`).
public struct QueryEnd: Sendable, Equatable, Encodable {
    public var id: ShapeID
    public var title: String?
    public var row: String?

    public init(id: ShapeID, title: String? = nil, row: String? = nil) {
        self.id = id
        self.title = title
        self.row = row
    }
}

/// Something worth saying about an answer that doesn't stop it: a reason to branch on, and a
/// message.
public struct QueryWarning: Sendable, Equatable, Encodable {
    /// Why: `limited`, `editing`, `no_title_match`, `pending`, `unknown_field`; the command line adds its own (`--ask`'s).
    public struct Reason: RawRepresentable, Hashable, Sendable, Encodable, CustomStringConvertible {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public var description: String { rawValue }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }

        /// More shapes match than are listed.
        public static let limited = Reason(rawValue: "limited")
        /// A shape listed, or one whose text the query read, is being typed into: it's read as the
        /// board has it (a note's text as of its last keystroke), and may still change.
        public static let editing = Reason(rawValue: "editing")
        /// A name tested for with `=` (`[title="…"]`) is no shape's.
        public static let noTitleMatch = Reason(rawValue: "no_title_match")
        /// Answers the edges wait on were still arriving when the wait for them (`settle`) ran out:
        /// the query went on without them, and what it says of edges may change.
        public static let pending = Reason(rawValue: "pending")
        /// A path into an attribute's members (`[fieldValues.stauts="x"]`) names one no shape of the file
        /// can hold: the query went on, and may match what a type no longer has.
        public static let unknownField = Reason(rawValue: "unknown_field")
    }

    public var reason: Reason
    public var message: String

    public init(_ reason: Reason, _ message: String) {
        self.reason = reason
        self.message = message
    }

    /// Answers still arriving when the wait ran out: `count` stand-ins are asked and unanswered
    /// (`TopologyIndex.pendingStandIns`; none if what's busy is only a wait before asking, or a plugin
    /// working out what a word reads), said of edges when only edges were waited for; a query that holds
    /// a word that waits counts none, as what that word waits on isn't counted.
    public static func pending(_ count: Int, ofEdges: Bool = true) -> QueryWarning {
        let waiting = count == 0 ? "Answers are" : count == 1 ? "1 answer is" : "\(count) answers are"
        return QueryWarning(.pending, "\(waiting) still arriving; what the query says\(ofEdges ? " of edges" : "") may change.")
    }
}

/// What a query cost: thread CPU on the main actor (reading and resolving it, taking up the file,
/// and each slice) and off it (the evaluation's stretches between slices, summed), how many slices it
/// took, the longest, and the most one record a slice asked could have cost (the longest stretch
/// between two reads of a slice's clock: one record, or a few cheap ones).
public struct QueryTimings: Sendable, Equatable {
    public var main: Duration
    public var offMain: Duration
    public var slices: Int
    public var longestSlice: Duration
    public var costliestRecord: Duration

    public init(main: Duration = .zero, offMain: Duration = .zero, slices: Int = 0, longestSlice: Duration = .zero,
                costliestRecord: Duration = .zero) {
        self.main = main
        self.offMain = offMain
        self.slices = slices
        self.longestSlice = longestSlice
        self.costliestRecord = costliestRecord
    }
}

/// A named shape, for `--ask`'s titles: its name, id, kind, board, and the names of the shapes it's
/// inside, outermost first, as a row's `inside` names them.
public struct QueryTitle: Sendable, Equatable {
    public var title: String
    public var id: ShapeID
    public var kind: ShapeKind
    public var board: BoardID
    public var inside: [String]

    public init(title: String, id: ShapeID, kind: ShapeKind, board: BoardID, inside: [String]) {
        self.title = title
        self.id = id
        self.kind = kind
        self.board = board
        self.inside = inside
    }
}

/// Where the person is, for `--ask`: the board shown, the names of the boards on the way to it from
/// the top (none at the top), and what they have selected there, up to a limit, with how many that
/// is in all.
public struct QueryWhere: Sendable, Equatable {
    public var board: BoardID
    public var path: [String]
    public var selected: [QuerySelected]
    public var selectedCount: Int

    public init(board: BoardID, path: [String], selected: [QuerySelected], selectedCount: Int) {
        self.board = board
        self.path = path
        self.selected = selected
        self.selectedCount = selectedCount
    }
}

/// A selected shape: its id, kind and name, if it has one.
public struct QuerySelected: Sendable, Equatable {
    public var id: ShapeID
    public var kind: ShapeKind
    public var title: String?

    public init(id: ShapeID, kind: ShapeKind, title: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
    }
}

// MARK: Refusals the answer makes

extension QueryError {
    /// The query's task was cancelled (the command line gave up waiting, say).
    static var cancelledQuery: QueryError { QueryError(.cancelled, "The query was cancelled.") }
    /// Past a deadline: the time `allowed` (`QueryBudget.deadline(forShapes:)`, or the request's own).
    static func tooSlow(after allowed: Duration) -> QueryError {
        let seconds = Double(allowed.components.seconds) + Double(allowed.components.attoseconds) / 1e18
        // A file's allowance has a fraction (12.5 s at 100,000 shapes), said to a tenth; a whole one as it is.
        let tenths = Int((seconds * 10).rounded(.down))
        let said = tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
        return QueryError(.tooSlow, "The query took more than \(said) seconds.",
                          hint: "Start from a kind, a title or an id, or give transitive words a type.")
    }
    /// The editor went while the query ran.
    static var boardClosed: QueryError { QueryError(.boardClosed, "The board was closed before the command finished.") }
    /// No Topology: nothing says what a query ranges over.
    static var noTopology: QueryError {
        QueryError(.noTopology, "Nothing in this app knows what's on which board, or what's inside or connected to what.")
    }
    /// A query stored to be run later (`checkStored`) that uses a word reading the editor.
    static func readsTheEditor(_ word: String) -> QueryError {
        QueryError(.unsupported, cantBeUsed(word), hint: "A stored query reads only the file, never who is looking or what is selected.")
    }
    /// What a stored query that uses `word`, which reads the editor, is refused with: the status a
    /// reference that holds one shows, and what the model is sent back.
    public static func cantBeUsed(_ word: String) -> String { "“\(word)” can’t be used here." }
}
