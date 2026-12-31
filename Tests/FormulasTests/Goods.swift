import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Queries
import TestKit
import Topology

// A file formulas are kept for: notes (chores) with values typed on them, of types that give them fields, some with a formula;
// places (a corral holds shapes around it, a pocket on a board of its own); arrows (links), some of a relationship, whose type is
// joined by a link to each type at its ends, each giving the shapes of that type a row; tiles, whose titles only the main actor
// says; buoys, which stand for other shapes. What Types gives notes in the app, in miniature.

// MARK: What shapes hold

/// What a shape is called.
enum Caption {}
extension Caption: ShapeProperty {
    static let key: PropertyKey = "caption"
    static var defaultValue: String? { nil }
    static func isNone(_ value: String) -> Bool { value.allSatisfy(\.isWhitespace) }
}

/// The values typed on a shape, by name.
struct TypedValues: Codable, Hashable, Sendable {
    var values: [String: JSONValue] = [:]
}

extension TypedValues: SchemaDescribed {
    static func schema(in _: inout SchemaDefinitions) -> JSONObject { ["type": "object"] }
}

enum Typed {}
extension Typed: ShapeProperty {
    static let key: PropertyKey = "typed"
    static var defaultValue: TypedValues? { nil }
    static func isNone(_ value: TypedValues) -> Bool { value.values.isEmpty }
}

/// The types a shape is of, in order.
enum Sorts {}
extension Sorts: ShapeProperty {
    static let key: PropertyKey = "sorts"
    static var defaultValue: [ShapeID]? { nil }
    static func isNone(_ value: [ShapeID]) -> Bool { value.isEmpty }
}

/// What a type gives the shapes of it. A shape that holds one is a type, and no formula is for it.
struct Recipe: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case number, day, yesNo, text, choice, any

        var formula: FormulaKind {
            switch self {
            case .number: .number
            case .day: .day
            case .yesNo: .yesNo
            case .text: .text
            case .choice: .choice([.text("East"), .text("West")])
            case .any: .any
            }
        }
    }

    struct Field: Codable, Hashable, Sendable {
        var key: String
        var label: String
        var kind: Kind
        var formula: String?
        var names: [String: ShapeID] = [:]
    }

    var fields: [Field] = []
    var tint: String?
    var tintFormula: String?
    /// Whether it is a relationship's: a link to it or from it says a type its links join, and gives the shapes of that type a row.
    var relates = false
    /// What each shape of it is checked by, by what that is called.
    var checks: [String: String] = [:]
}

extension Recipe: SchemaDescribed {
    static func schema(in _: inout SchemaDefinitions) -> JSONObject { ["type": "object"] }
}

enum Recipes {}
extension Recipes: ShapeProperty {
    static let key: PropertyKey = "recipe"
    static var defaultValue: Recipe? { nil }
}

/// A shape's color, which a formula may give.
enum Tint {}
extension Tint: ShapeProperty {
    static let key: PropertyKey = "tint"
    static var defaultValue: String? { nil }
}

struct TintFormulas: FormulaTarget {
    static let name = "color"
    static let colors = ["red", "green", "blue"]
    /// Where its formulas are kept: `$color`.
    static let kept = "$" + name

    func typed(on record: AnyShapeRecord) -> FormulaValue? { record[Tint.self].map { .text($0) } }

    func problem(with answer: FormulaValue) -> FormulaProblem? {
        if case .text(let text) = answer, Self.colors.contains(text) { return nil }
        return FormulaProblem(.unfit, short: "no color", message: "No color is called “\(answer.shown())”.")
    }
}

/// What a shape keeps a formula for, many times over: `$pick:a`, each of as many values as it comes to.
struct PickFormulas: FormulaTarget {
    static let name = "pick"
    static let hasManySlots = true
    static let holdsSeveral = true

    func caption(of _: String) -> String { "picked" }
    func typed(on _: AnyShapeRecord) -> FormulaValue? { nil }
    func problem(with _: FormulaValue) -> FormulaProblem? { nil }
}

/// Stands for the shapes it cites, but none that is flagged: a link that ends at one ends at each of them.
struct Buoy: BoxShapeProps {
    static let kind: ShapeKind = "buoy"
    static let properties = Properties<Buoy> {
        Property("frame", \.frame).required()
        Property("stands", \.stands)
        Property("asks", \.asks)
    }
    var frame: CGRect
    var stands: [Citation]
    /// What somebody is to say it stands for, where the file doesn't (`TopologyIndex.provide`).
    var asks = ""

    init(_ frame: CGRect, for shapes: [ShapeID] = []) {
        self.frame = frame
        stands = shapes.map(Citation.init)
    }
}

extension Buoy { init() { self.init(.zero) } }

struct BuoyDefinition {}
extension BuoyDefinition: ShapeDefinition {
    func render(_: ShapeRecord<Buoy>, in _: RenderContext) {}
}

// MARK: Edges

/// A link, from the shape it starts on to the shape it ends on.
enum WireEdge {}
extension WireEdge: EdgeType {
    static let id: EdgeTypeID = "wire"
    static let summary: String? = "a link, from the shape it starts on to the shape it ends on"
}

/// From a shape to each type it is of.
enum SortEdge {}
extension SortEdge: EdgeType {
    static let id: EdgeTypeID = "sort"
    static let summary: String? = "from a shape to a type it is of"
}

// MARK: The plugin

/// What the fixtures hold, the edges between them, what they are called, and the names formulas read off them.
func goodsPlugin() -> Contributor {
    Contributor(id: "goods") { registrar in
        registrar.declare(Caption.self)
        registrar.declare(Typed.self)
        registrar.declare(Sorts.self)
        registrar.declare(Recipes.self)
        registrar.declare(Tint.self)
        @MainActor func hold<K: ShapeProps>(_ kind: K.Type) {
            registrar.optIn(kind, to: Typed.self)
            registrar.optIn(kind, to: Sorts.self)
            registrar.optIn(kind, to: FormulasProperty.self)
            registrar.edges(kind) { record, _, sink in
                for sort in record[Sorts.self] ?? [] { sink.emit(SortEdge.id, from: record.id, to: sort, slot: Sorts.key.rawValue) }
            }
        }
        registrar.shape(BuoyDefinition()) { buoy in
            buoy.standsIn(admitting: { _ in { $0[Flagged.self] != true } }) { shape, _ in
                if !shape.props.asks.isEmpty { return .provided(ForwardingKey(shape.props.asks)) }
                return shape.props.stands.isEmpty ? nil : .shapes(shape.props.stands.map(\.shape))
            }
        }
        // Of a type nobody declares.
        registrar.edges(Chore.self) { record, _, sink in
            if Goods.isFlagged(record), let sort = record[Sorts.self]?.first { sink.emit("flag", from: record.id, to: sort, slot: "flag") }
        }
        hold(Chore.self)
        hold(Pocket.self)
        hold(Corral.self)
        hold(Tile.self)
        hold(Link.self)
        hold(Buoy.self)
        registrar.optIn(Chore.self, to: Caption.self)
        registrar.optIn(Pocket.self, to: Caption.self)
        registrar.optIn(Corral.self, to: Caption.self)
        registrar.optIn(Link.self, to: Caption.self)
        registrar.optIn(Buoy.self, to: Caption.self)
        registrar.optIn(Chore.self, to: Recipes.self)
        registrar.optIn(Chore.self, to: Tint.self)
        registrar.optIn(Corral.self, to: Tint.self)
        registrar.edgeType(WireEdge.self)
        registrar.edgeType(SortEdge.self)
        registrar.edges(Link.self) { record, _, sink in
            guard let link = record.props as? Link, let from = link.from, let to = link.to else { return }
            sink.emit(WireEdge.id, from: from, to: to)
        }
        registrar.queryNames(attribute: Caption.key.rawValue,
                             source: { kind, registry in
                                 kind == Tile.kind ? .derived : registry.properties(for: kind).contains(Caption.key) ? .named : .none
                             },
                             named: { Goods.folded($0[Caption.self]) },
                             derived: { record, _ in Goods.folded((record.props as? Tile)?.label) },
                             fold: { Goods.folded($0) })
        registrar.queryPseudoClass("heavy", "a chore of estimate 5 or more", example: "chore:heavy", reads: .file,
                                   prepare: { _ in () },
                                   matches: { shape, _ in ((shape.record.props as? Chore)?.estimate ?? 0) >= 5 ? .yes : .no })
        registrar.queryPseudoClass("east", "it stands right of 200", example: "chore:east", reads: .file,
                                   prepare: { _ in () },
                                   matches: { shape, _ in (shape.record.box?.minX ?? 0) > 200 ? .yes : .no })
        registrar.queryPseudoClass("kin", "it is of a type whose title starts with an A", example: ":kin", reads: .file,
                                   prepare: { $0.fact(TypeTitles.self) },
                                   matches: { shape, types in (shape.record[Sorts.self] ?? []).contains { types.titles[$0]?.hasPrefix("A") ?? false } ? .yes : .no })
        registrar.queryPseudoClass("namesake", "a chore called as some type of the file is", example: "chore:namesake", reads: .file,
                                   prepare: { Set($0.fact(TypeTitles.self).titles.values) },
                                   matches: { shape, titles in
                                       shape.record.kind == Chore.kind && Goods.folded(shape.record[Caption.self]).map(titles.contains) ?? false ? .yes : .no
                                   })
        registrar.queryPseudoClass("sorted-as", "it is of a type called so", example: #":sorted-as("Acme")"#, argument: "name", reads: .file,
                                   prepare: { (file: QueryFilePreparation, name: String) -> Set<ShapeID> in
                                       Set(file.fact(TypeTitles.self).titles.filter { $0.value == name }.keys)
                                   },
                                   matches: { shape, types in (shape.record[Sorts.self] ?? []).contains { types.contains($0) } ? .yes : .no })
        registrar.queryRelation("is-of", "it is, however far, of a type S matches", example: #":is-of("Acme")"#, reads: .file, transitive: true,
                                prepare: { $0.fact(SortLists.self) },
                                seeds: { Set($0.lists.keys) },
                                related: { shape, sorts in sorts.lists[shape] ?? [] })
        registrar.queryPseudoClass("audited", "someone flagged it, which a query that is kept can't ask", example: ":audited",
                                   prepare: { _ in () },
                                   matches: { _, _ in .onMain },
                                   onMain: { record, _, _, _ in record[Flagged.self] == true })
        registrar.formulaNames(givers: { Goods.types(in: $0).map(\.id) },
                               key: { Goods.key(of: $0) },
                               names: { key, editor in Goods.names(of: key, in: editor) },
                               typed: { record, key in record[Typed.self]?.values[key] },
                               typedKeys: { record in record[Typed.self]?.values.keys.sorted() ?? [] })
        registrar.formulaChecks { key, editor in
            key.givers.flatMap { giver in
                (editor.shape(inFile: giver)?[Recipes.self]?.checks ?? [:]).sorted { $0.key < $1.key }.map { name, formula in
                    FormulaNames.Check(slot: Goods.check + name, giver: giver, formula: FormulaText(formula), refusal: Goods.refusal)
                }
            }
        }
        registrar.forShapes(holding: Tint.self) {
            $0.takesFormula(TintFormulas())
            $0.takesFormula(PickFormulas())
        }
        registrar.service { GoodsNames(editor: $0) }
    }
}

/// What the names formulas read come from, worked out from the file alone.
enum Goods {
    /// What a check is kept under, before its name, and what is said of one that isn't yes or no.
    static let check = "$check:", refusal = "A check is yes or no."

    /// A title on one line, trimmed; nil for none.
    static func folded(_ text: String?) -> String? {
        guard let text else { return nil }
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? nil : line
    }

    /// Whether someone flagged a chore that is of a type.
    static func isFlagged(_ record: AnyShapeRecord) -> Bool {
        record.kind == Chore.kind && record[Flagged.self] == true && record[Sorts.self]?.isEmpty == false
    }

    static func key(of record: AnyShapeRecord) -> FormulaNamesKey? {
        guard !record.isOpaque, record[Recipes.self] == nil else { return nil }
        var seen: Set<ShapeID> = []
        return FormulaNamesKey((record[Sorts.self] ?? []).filter { seen.insert($0).inserted })
    }

    @MainActor static func records(in editor: CanvasEditor) -> [AnyShapeRecord] {
        editor.withoutObservingDocument { editor.file }.everyBoard.flatMap { editor.file[$0].shapes }
    }

    /// The file's types, in the order their ids have.
    @MainActor static func types(in editor: CanvasEditor) -> [AnyShapeRecord] {
        records(in: editor).filter { $0[Recipes.self] != nil }.sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
    }

    /// An end of a relationship: a link between its type and a type its links come from or go to, which gives the shapes of that
    /// type a row.
    struct End: Hashable {
        let link: ShapeID
        let relationship: ShapeID
        let type: ShapeID
        /// Whether the relationship's links come from shapes of this type.
        let isStart: Bool
        /// The types at the other end.
        let far: [ShapeID]
        let label: String
    }

    /// The ends of the file's relationships, in the order their links' ids have.
    @MainActor static func ends(in editor: CanvasEditor) -> [End] {
        let types = Dictionary(uniqueKeysWithValues: types(in: editor).map { ($0.id, $0) })
        func relates(_ id: ShapeID) -> Bool { types[id]?[Recipes.self]?.relates ?? false }
        func title(_ id: ShapeID) -> String? { folded(types[id]?[Caption.self]) }
        struct Drawn { let link: AnyShapeRecord, relationship: ShapeID, type: ShapeID, isStart: Bool }
        let drawn = records(in: editor).sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }.compactMap { record -> Drawn? in
            guard let link = record.props as? Link, let from = link.from, let to = link.to, types[from] != nil, types[to] != nil, relates(from) != relates(to) else { return nil }
            return relates(to) ? Drawn(link: record, relationship: to, type: from, isStart: true) : Drawn(link: record, relationship: from, type: to, isStart: false)
        }
        return drawn.map { end in
            var far: [ShapeID] = []
            for other in drawn where other.relationship == end.relationship && other.isStart != end.isStart && !far.contains(other.type) { far.append(other.type) }
            let label = end.isStart ? title(end.relationship) : far.count == 1 ? title(far[0]).map { $0.lowercased() + "s" } : nil
            return End(link: end.link.id, relationship: end.relationship, type: end.type, isStart: end.isStart, far: far,
                       label: folded(end.link[Caption.self]) ?? label ?? "leads to")
        }
    }

    @MainActor static func names(of key: FormulaNamesKey, in editor: CanvasEditor) -> FormulaNames {
        let types = Dictionary(uniqueKeysWithValues: types(in: editor).map { ($0.id, $0) })
        var values: [FormulaNames.Value] = [], targets: [String: FormulaNames.Target] = [:]
        // Of two types that give one name, the last listed wins.
        for giver in key.givers.reversed() {
            guard let recipe = types[giver]?[Recipes.self] else { continue }
            for field in recipe.fields where !values.contains(where: { $0.key == field.key }) {
                values.append(FormulaNames.Value(key: field.key, label: field.label, kind: field.kind.formula, giver: giver,
                                                 formula: field.formula.map { FormulaText($0, names: field.names) }))
            }
            if targets.isEmpty, recipe.tint != nil || recipe.tintFormula != nil {
                targets[TintFormulas.kept] = FormulaNames.Target(giver: giver, formula: recipe.tintFormula.map { FormulaText($0) },
                                                                 given: recipe.tint.map { .text($0) } ?? .blank)
            }
        }
        // The ends of one relationship that give one name are one row, which each of them declares: on both sides, where shapes of one
        // type are joined to each other and either is called so.
        struct Row: Hashable { let relationship: ShapeID, label: String }
        let ends = ends(in: editor).filter { key.givers.contains($0.type) }
        var seen: Set<Row> = []
        let rows = ends.compactMap { end -> FormulaNames.Row? in
            func row(_ end: End) -> Row { Row(relationship: end.relationship, label: end.label) }
            guard seen.insert(row(end)).inserted else { return nil }
            let declaring = ends.filter { row($0) == row(end) }
            let searches = [true, false].filter { isStart in declaring.contains { $0.isStart == isStart } }.map { isStart in
                FormulaNames.Row.Search(query: ":edge-to(#\(end.relationship.rawValue.uuidString), sort):\(isStart ? "starts-at" : "ends-at")(:scope)", nearIsStart: isStart)
            }
            var far: [FormulaNamesKey] = []
            for key in declaring.flatMap(\.far).map({ FormulaNamesKey([$0]) }) where !far.contains(key) { far.append(key) }
            return FormulaNames.Row(label: end.label, declared: declaring.map(\.link), searches: searches, far: far)
        }
        return FormulaNames(title: key.givers.first.flatMap { folded(types[$0]?[Caption.self]) }, values: values, rows: rows, targets: targets)
    }
}

/// Says the names may have changed when what they are made from has, as the plugin that gives them does in the app.
@MainActor
final class GoodsNames {
    private weak var editor: CanvasEditor?
    private var made: Made?
    /// The types' titles, and how many times they have changed.
    private(set) var titles: [ShapeID: String] = [:]
    private(set) var revision = 0
    /// The types each shape is of, and how many times those of a shape that another is of have changed.
    private(set) var lists: [ShapeID: [ShapeID]] = [:]
    private(set) var listsRevision = 0
    private var leaving: [(ShapeID) -> Void] = []
    private var there: Set<ShapeID> = []

    private struct Made: Equatable {
        let types: [AnyShapeRecord]
        let ends: [Goods.End]
    }

    init(editor: CanvasEditor) {
        self.editor = editor
        look()
    }

    /// Calls `body` with each shape as it goes.
    func onLeaving(_ body: @escaping (ShapeID) -> Void) { leaving.append(body) }

    private func look() {
        guard let editor else { return }
        let now = Made(types: Goods.types(in: editor), ends: Goods.ends(in: editor)), before = made
        made = now
        let titles = Dictionary(uniqueKeysWithValues: now.types.map { ($0.id, Goods.folded($0[Caption.self]) ?? "") })
        if titles != self.titles {
            self.titles = titles
            revision += 1
        }
        let records = Goods.records(in: editor), shapes = Set(records.map(\.id))
        let lists = Dictionary(uniqueKeysWithValues: records.compactMap { record in record[Sorts.self].map { (record.id, $0) } })
        if lists != self.lists {
            if Set(lists.values.joined()).union(self.lists.values.joined()).contains(where: { lists[$0] != self.lists[$0] }) { listsRevision += 1 }
            self.lists = lists
        }
        for id in there where !shapes.contains(id) { leaving.forEach { $0(id) } }
        there = shapes
        guard let before, before != now else { return }
        editor.onceSettled { [weak self] in self?.editor?.formulas?.namesDidChange() }
    }
}

extension GoodsNames: EditorService {
    func documentDidChange(_: ChangeSet, in _: CanvasEditor) { look() }
    func boardDidChange(_ change: BoardChange, in _: CanvasEditor) { if change.isFileReplaced { look() } }
}

/// The titles of the file's types, which a word of the fixtures' goes by: one renamed changes what the word says of shapes whose
/// records say nothing new.
struct TypeTitles {
    let titles: [ShapeID: String]
}

extension TypeTitles: QueryFileFact {
    static func current(in editor: CanvasEditor) -> TypeTitles { TypeTitles(titles: editor.service(GoodsNames.self)?.titles ?? [:]) }
    static func revision(in editor: CanvasEditor) -> Int? { editor.service(GoodsNames.self)?.revision }
}

/// The types each shape is of, which a word of the fixtures' follows as far as they go. A shape that is given a type moves no
/// revision, since only that shape says so: what is read of it is its own record.
struct SortLists {
    let lists: [ShapeID: [ShapeID]]
}

extension SortLists: QueryFileFact {
    static func current(in editor: CanvasEditor) -> SortLists { SortLists(lists: editor.service(GoodsNames.self)?.lists ?? [:]) }
    static func revision(in editor: CanvasEditor) -> Int? { editor.service(GoodsNames.self)?.listsRevision }
}

// MARK: Files

/// The day it is in the tests.
let decemberDay = FormulaDay(year: 2026, month: 12, day: 12)

extension FormulaDay {
    func later(_ days: Int) -> FormulaDay { FormulaDay(number: number + days) }
}

@MainActor func goods(today: @escaping @MainActor () -> FormulaDay = { decemberDay }) -> [any CanvasPlugin] {
    [ChoresPlugin(), PocketsPlugin(), CorralsPlugin(), TilesPlugin(), LinksPlugin(), TopologyPlugin(), QueriesPlugin(), FormulasPlugin(today: today), goodsPlugin()]
}

let unit = CGRect(x: 0, y: 0, width: 100, height: 60)

func id(_ n: Int) -> ShapeID { ShapeID(UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))!) }

func record(_ id: ShapeID, _ props: some ShapeProps, _ caption: String? = nil, of sorts: [ShapeID] = [], _ typed: [String: JSONValue] = [:],
            own: [String: String] = [:], in container: ShapeID? = nil) -> AnyShapeRecord {
    var record = AnyShapeRecord(ShapeRecord(id: id, props))
    record[Caption.self] = caption
    record[Sorts.self] = sorts.isEmpty ? nil : sorts
    record[Typed.self] = typed.isEmpty ? nil : TypedValues(values: typed)
    record[FormulasProperty.self] = own.isEmpty ? nil : ShapeFormulas(own.mapValues { KeptFormula(FormulaText($0)) })
    return container.map { record.copy(as: id, container: $0) } ?? record
}

func type(_ id: ShapeID, _ caption: String, _ fields: [Recipe.Field], tint: String? = nil, tintFormula: String? = nil, relates: Bool = false) -> AnyShapeRecord {
    var record = AnyShapeRecord(ShapeRecord(id: id, Chore(unit)))
    record[Caption.self] = caption
    record[Recipes.self] = Recipe(fields: fields, tint: tint, tintFormula: tintFormula, relates: relates)
    return record
}

func field(_ key: String, _ kind: Recipe.Kind = .number, _ label: String? = nil, formula: String? = nil, names: [String: ShapeID] = [:]) -> Recipe.Field {
    Recipe.Field(key: key, label: label ?? key, kind: kind, formula: formula, names: names)
}
