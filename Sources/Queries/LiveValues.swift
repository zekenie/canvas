import Canvas
import CanvasRPC

// Values a kind's shapes have that no board keeps: what somewhere else says of a shape now (what GitHub says of the pull request a
// card names). A plugin declares them for a kind, each with its name, what it is and what it says, and keeps them itself, off the
// document. From then on they are attributes of the kind as its properties are: a query tests them (`[state="open"]`), sorts them
// into groups and adds them up, a row lists them, the vocabulary says them, and a formula reads them (`sum(inside.additions)`).
// Nothing writes one: a board holds none, a script that sets one is refused as for any name the kind hasn't, and a shape made to
// match a query (`QueryState.fit`) skips it.
//
// A shape's are read off its record and what the plugin keeps, never by its id, so a record that is on no board is read the same
// (`QueryState.judge`). Where the plugin doesn't know a shape's yet it says why (`LiveReading.why`): one that isn't there is read as
// nothing, and whoever asked is told which shapes that was so of, so an answer is never short without saying so.

/// What a live value is.
public indirect enum LiveKind: Sendable, Hashable {
    case text, number, yesNo, date
    /// One of these words.
    case choice([String])
    /// Several, of one kind.
    case list(LiveKind)
    /// Several things, each with values of its own (a stack's pull requests): a path reads into them (`[pulls.state="open"]`).
    case records([LiveValue])
}

/// A value a kind's shapes have that no board keeps, as its plugin declares it.
public struct LiveValue: Sendable, Hashable {
    /// What a query and a formula call it: a letter or `_`, then letters, digits, `-` and `_`.
    public let name: String
    public let kind: LiveKind
    /// What it says of a shape, in a few words, lowercase, no period: `whose turn it is`.
    public let about: String
    /// Whether the kind keeps a property of this name, which this one stands over while it is known (a title kept as it last was).
    public let isKept: Bool

    public init(_ name: String, _ kind: LiveKind, _ about: String, isKept: Bool = false) {
        self.name = name
        self.kind = kind
        self.about = about
        self.isKept = isKept
    }
}

/// What a plugin knows of one shape's live values.
public struct LiveReading: Sendable, Equatable {
    /// Those it has, by name. One that is known to be nothing (nobody has reviewed it) is left out, with `missing` nil.
    public var values: JSONObject
    /// Why those left out aren't known, said of the shape: `GitHub hasn’t answered`. Nil where what is left out is known to be nothing.
    public var missing: String?
    /// The same for some of them alone, by name: one left out, or one that is there and isn't all of it (a stack whose third pull request
    /// hasn't been heard of).
    public var partly: [String: String]

    public init(_ values: JSONObject, missing: String? = nil, partly: [String: String] = [:]) {
        self.values = values
        self.missing = missing
        self.partly = partly
    }

    /// Why a value isn't known, or not all of it; nil for one that is.
    public func why(_ name: String) -> String? { partly[name] ?? (values[name] == nil ? missing : nil) }

    /// Nothing is known of it, and why.
    public static func missing(_ why: String) -> LiveReading { LiveReading([:], missing: why) }
}

/// A kind's live values, type-erased: what `prepare` took on the main actor is handed back as it was to `read`. Only the sugar makes
/// one (`registrar.liveValues`).
public struct LiveSource: Sendable {
    /// Who says them, as a person would: `GitHub`.
    let from: String
    let values: [LiveValue]
    let prepare: @MainActor (CanvasEditor) -> any Sendable
    let read: @Sendable (AnyShapeRecord, any Sendable) -> LiveReading
}

/// What says the values shapes have that no board keeps: for each kind, a name once.
public enum LiveValues {}

extension LiveValues: KeyedExtensionPoint {
    public typealias Contribution = LiveSource
    public static var owner: PluginID { .queries }
    public static func uniqueKeys(of source: LiveSource, for shapes: ShapeTarget) -> [AnyHashable] {
        [QueryPointKey(name: "live values of \(shapes)")]
    }
    public static func summary(of source: LiveSource, for shapes: ShapeTarget) -> String {
        "live values from \(source.from) \(source.values.map(\.name).joined(separator: ", ")) → \(shapes)"
    }

    /// Each is a word a query can write bare, said once, and no property's of the kind unless it says it stands over that one.
    public static func check(_ registry: Registry) throws(RegistryError) {
        for declared in registry.contributions(to: LiveValues.self) {
            func refuse(_ reason: String) -> RegistryError { .invalid(point: "LiveValues", reason: "\(declared.pluginID) \(reason)") }
            guard case .kind(let kind) = declared.target else { throw refuse("gives live values to \(declared.target), which is no one kind") }
            let schema = KindSchema(registry.schema(for: kind) ?? JSONSchema([:]))
            var seen: Set<String> = []
            for value in declared.value.values {
                guard isIdentifier(value.name) else {
                    throw refuse("gives \(kind) the live value \"\(value.name)\", which a query can't write: a letter or _, then letters, digits, - and _")
                }
                guard seen.insert(value.name).inserted else { throw refuse("gives \(kind) the live value \(value.name) twice") }
                guard (schema.properties[value.name] != nil) == value.isKept else {
                    throw refuse(value.isKept ? "says \(kind) keeps \(value.name), which is no property of it"
                                              : "gives \(kind) the live value \(value.name), which is a property of it")
                }
            }
        }
    }
}

extension LiveValues {
    /// Every kind's that has any, each in the order its plugin gives them.
    @MainActor
    public static func declared(in registry: Registry) -> [ShapeKind: [LiveValue]] {
        registry.contributions(to: LiveValues.self).reduce(into: [:]) { byKind, source in
            if case .kind(let kind) = source.target { byKind[kind] = source.value.values }
        }
    }
}

extension PluginRegistrar {
    /// Values `kind`'s shapes have that no board keeps, said by `from` ("GitHub"): attributes of the kind to queries, rows, the
    /// vocabulary and formulas. `prepare` runs on the main actor in the turn a query takes up the file: take what the plugin keeps,
    /// O(1), as every query of the file does. `read` says one shape's anywhere, off its record alone and what `prepare` took: the
    /// record may be on no board (`QueryState.judge`). The plugin says when a shape's have moved, no commit saying so
    /// (`QueryState.liveValuesMoved`). One plugin a kind: the one that defines it.
    public mutating func liveValues<Prepared: Sendable>(of kind: ShapeKind, from: String, _ values: [LiveValue],
                                                        prepare: @escaping @MainActor (CanvasEditor) -> Prepared,
                                                        read: @escaping @Sendable (AnyShapeRecord, Prepared) -> LiveReading) {
        contribute(LiveSource(from: from, values: values, prepare: { prepare($0) },
                              read: { record, prepared in (prepared as? Prepared).map { read(record, $0) } ?? LiveReading([:]) }),
                   to: LiveValues.self, for: .kind(kind))
    }
}

// MARK: As a schema

extension LiveKind {
    /// As a kind's schema says a property of it.
    var schema: JSONObject {
        switch self {
        case .text: ["type": "string"]
        case .number: ["type": "number"]
        case .yesNo: ["type": "boolean"]
        case .date: ["type": "string", "format": .string(KindSchema.dateTime)]
        case .choice(let words): ["type": "string", "enum": .array(words.map(JSONValue.string))]
        case .list(let items): ["type": "array", "items": .object(items.schema)]
        case .records(let members):
            ["type": "array", "items": ["type": "object", "additionalProperties": false,
                                        "properties": .object(Dictionary(members.map { ($0.name, .object($0.kind.schema)) }, uniquingKeysWith: { first, _ in first }))]]
        }
    }
}

extension JSONSchema {
    /// A kind's schema with its live values beside its properties, as queries read it.
    func adding(_ live: [LiveValue]) -> JSONSchema {
        guard !live.isEmpty else { return self }
        var json = json, properties = json["properties"]?.objectValue ?? [:]
        for value in live {
            var schema = value.kind.schema
            schema["description"] = .string(value.about)
            properties[value.name] = .object(schema)
        }
        json["properties"] = .object(properties)
        return JSONSchema(json)
    }
}

// MARK: Read, off the main actor

/// A kind's live values as a query took them up.
struct TakenLive: Sendable {
    let source: LiveSource
    let prepared: any Sendable

    func reading(of record: AnyShapeRecord) -> LiveReading { source.read(record, prepared) }
}

extension QueryVocabulary {
    /// Every kind's live values as they are now: for each capture of the file, a query's and a reader's.
    @MainActor
    func takeLive(_ editor: CanvasEditor) -> [ShapeKind: TakenLive] { live.mapValues { TakenLive(source: $0, prepared: $0.prepare(editor)) } }
}

/// The shapes an answer passed over, each with why its values weren't known.
typealias MissingValues = [ShapeID: String]

extension QueryWarning {
    /// Shapes whose values weren't known where the query went by them: how many, which (the first few by name) and why.
    static func unanswered(_ missing: [(name: String, why: String)]) -> QueryWarning {
        let shown = 5
        var reasons: [String] = []
        for item in missing where !reasons.contains(item.why) { reasons.append(item.why) }
        let said = reasons.map { why in
            let names = missing.filter { $0.why == why }.map(\.name)
            let more = names.count - shown
            return "\(why): \(names.prefix(shown).joined(separator: ", "))\(more > 0 ? " and \(more) more" : "")."
        }
        let who = missing.count == 1 ? "1 shape's values aren't known yet, and were read as nothing" : "\(missing.count) shapes' values aren't known yet, and were read as nothing"
        return QueryWarning(.unanswered, "\(who). \(said.joined(separator: " "))")
    }
}

extension QueryWarning.Reason {
    /// The query went by values of some shapes that nobody has said yet (`LiveReading.missing`): it passed those shapes over.
    public static let unanswered = QueryWarning.Reason(rawValue: "unanswered")
}

extension QueryResult {
    /// What it says of shapes whose values nobody has said yet: whoever lists what a query found and leaves its other warnings out says these.
    public var unanswered: [QueryWarning] { warnings.filter { $0.reason == .unanswered } }
}

// MARK: Moving

extension QueryState {
    /// Live values of these shapes have moved (`registrar.liveValues`), by name, with no commit: each standing query that goes by one
    /// asks those shapes again, and whoever keeps answers of their own is told.
    public func liveValuesMoved(_ moved: [ShapeID: Set<String>]) {
        guard !moved.isEmpty else { return }
        for query in standing.all { query.heardLive(moved) }
        let names = moved.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        for hear in shownListeners { hear { text in self.tested(by: text).map { $0.goesBy(live: names) } ?? false } }
        for hear in liveListeners { hear(moved) }
    }

    /// Calls `body` as live values move, with the shapes and the names: for an engine that reads them itself (formulas).
    public func onLiveValuesMoved(_ body: @escaping @MainActor ([ShapeID: Set<String>]) -> Void) { liveListeners.append(body) }

    /// What a record's live values are now, on a board or on none; nil for a kind that has none.
    public func live(of record: AnyShapeRecord) -> LiveReading? {
        guard let editor, let source = vocabulary.live[record.kind] else { return nil }
        return source.read(record, source.prepare(editor))
    }
}

/// What a text goes by that moves with no commit: the members it tests of the attribute shapes show more of than they hold, every
/// attribute it tests, and whether it looks for words in all of them.
struct TestedValues {
    var shown: Set<String> = []
    var attributes: Set<String> = []
    var searchesText = false

    func goesBy(live names: Set<String>) -> Bool { searchesText || !attributes.isDisjoint(with: names) }
}

extension QueryPlan {
    /// Whether what it matches may move as live values of these names do.
    func goesBy(live names: Set<String>) -> Bool { uses.searchesText || !uses.attributes.isDisjoint(with: names) }
}
