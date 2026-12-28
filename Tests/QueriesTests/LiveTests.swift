@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Foundation
import Queries
import QueryLanguage
import TestKit
import Topology

// Values a kind's shapes have that no board keeps (`registrar.liveValues`): a depot, off the document, says the weather of each tile by
// its label, and says of some that it hasn't heard. They are attributes of a tile as its properties are.

/// What the depot says of each tile, by its label: nil for one it hasn't heard of.
@MainActor final class Depot: EditorService {
    private(set) var said: [String: JSONObject] = [:]
    private weak var editor: CanvasEditor?

    init(editor: CanvasEditor) { self.editor = editor }

    func say(_ values: JSONObject?, of label: String, moving names: Set<String>? = nil) {
        let before = said[label] ?? [:]
        said[label] = values
        let moved = names ?? Set(before.keys).union(values?.keys.map { $0 } ?? []), shapes = editor?.document.shapes.filter { $0.propertiesJSON?["label"] == .string(label) } ?? []
        editor?.queries?.liveValuesMoved(Dictionary(uniqueKeysWithValues: shapes.map { ($0.id, moved) }))
    }
}

private let weather: [LiveValue] = [
    LiveValue("sky", .choice(["clear", "rain", "snow"]), "what it looks like"), LiveValue("degrees", .number, "how warm it is"),
    LiveValue("asOf", .date, "when it was read"), LiveValue("isWindy", .yesNo, "whether it blows"), LiveValue("crew", .list(.text), "who is there"),
    LiveValue("trips", .records([LiveValue("to", .text, "where"), LiveValue("miles", .number, "how far")]), "what goes out"),
]

private func depotPlugin(of kind: ShapeKind = "tile", _ values: [LiveValue] = weather, id: PluginID = "depot") -> Contributor {
    Contributor(id: id) { registrar in
        if id == "depot" { registrar.service { Depot(editor: $0) } }
        registrar.liveValues(of: kind, from: "the depot", values, prepare: { $0.service(Depot.self)?.said ?? [:] }) { record, said in
            guard let label = record.propertiesJSON?["label"]?.stringValue, let values = said[label] else { return .missing("The depot hasn't said") }
            return LiveReading(values)
        }
    }
}

/// Tiles so labelled, 1 and on, and chore 50, with nothing said of any. No word or text of a plugin's: a stored `:contains` is refused where one
/// reads the editor.
@MainActor private func depot(_ labels: [String]) throws -> (h: EditorHarness, depot: Depot) {
    let shapes = labels.enumerated().map { tile(id($0.offset + 1), label: $0.element) } + [chore(id(50), caption: "Alpha")]
    let h = try EditorHarness(plugins: queryPlugins(words: false, more: [depotPlugin()]), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
    return (h, try require(h.editor.service(Depot.self)))
}

@MainActor private func registryError(_ more: [any CanvasPlugin]) -> String? {
    do throws(RegistryError) { _ = try Registry(plugins: queryPlugins(more: more)) } catch { return "\(error)" }
    return nil
}

@MainActor let liveTests = Suite("Values a kind has that no board keeps", [
    test("they are tested as properties are, each as what it is, and into the things a value holds") {
        let (h, depot) = try depot(["Oslo", "Rome", "Lima"])
        depot.say(["sky": "snow", "degrees": -4, "asOf": "2026-10-02T09:00:00Z", "isWindy": true, "crew": ["Ann", "Bo"]], of: "Oslo")
        depot.say(["sky": "clear", "degrees": 21, "asOf": "2026-10-03T09:00:00Z", "trips": [["to": "Pisa", "miles": 220], ["to": "Bari", "miles": 280]]], of: "Rome")
        depot.say(["sky": "clear", "degrees": 17], of: "Lima")
        expectMatches([
            #"tile[sky="clear"]"#: [2, 3], #"[sky!="clear"]"#: [1, 50], "[degrees>=17]": [2, 3], "[degrees<0]": [1], "[isWindy]": [1], "[isWindy=false]": [2, 3],
            "[asOf>2026-10-02]": [2], "[crew~=Bo]": [1], "[crew]": [1], #"[trips.to="Bari"]"#: [2], "[trips.miles>300]": [], #":contains("pisa")"#: [2],
            "tile:not([sky=snow])": [2, 3], "tile": [1, 2, 3],
        ], on: h)
        expectEqual(refusal(#"tile[sky="fog"]"#, on: h)?.reason, .invalidValue, "a word it never says is a slip, not an empty answer")
        expectEqual(refusal("tile[trips.cost>3]", on: h)?.reason, .unknownAttribute)
        expectEqual(refusal("chore[sky=clear]", on: h)?.reason, .unknownAttribute, "another kind has none of them")
    },
    test("a row lists them beside its properties; the board keeps none, and no shape is made to fit one") {
        let (h, depot) = try depot(["Oslo"])
        depot.say(["sky": "snow", "degrees": -4, "unheard of": 1], of: "Oslo")
        let row = try require(try answer("tile", on: h).rows.first)
        expectEqual(row.properties?["sky"], "snow")
        expectEqual(row.properties?["degrees"], -4)
        expectEqual(row.properties?["unheard of"], nil, "only what was declared")
        expectEqual(try answer("tile", on: h, properties: .only(["degrees"])).rows.first?.properties, ["degrees": -4])
        let record = try require(h.editor.document.shapes.first)
        expectEqual(record.propertiesJSON?["sky"], nil)
        expect(try require(h.editor.queries).fit(record, toMatch: "tile[sky=clear]", kindIsOpen: false) == nil)
    },
    test("a shape nobody has said anything of is read as having none, and the answer says which and why; one that doesn't go by them says nothing") {
        let (h, depot) = try depot(["Oslo", "Rome", "Lima"])
        depot.say(["sky": "snow"], of: "Oslo")
        let told = try answer("tile[sky=snow]", on: h, countOnly: true)
        expectEqual(told.count, 1)
        expectEqual(told.warnings, [QueryWarning(.unanswered, "2 shapes' values aren't known yet, and were read as nothing. The depot hasn't said: Rome, Lima.")])
        expectEqual(try answer("tile", on: h, countOnly: true).warnings, [], "a count of tiles goes by none")
        expectEqual(try answer("tile", on: h, properties: .none).warnings, [])
        expectEqual(try answer("tile", on: h, properties: .only(["label"])).warnings, [])
        expectEqual(try answer("tile", on: h).warnings.map(\.reason), [.unanswered], "a row that lists them has less in it than it might")
        expectEqual(try answer("tile[degrees>3]", on: h, countOnly: true).warnings.first?.message.contains("Oslo"), false, "one that was said to have none has none")
    },
    test("a standing query asks again the shapes that moved, where it goes by what moved, and nobody else") {
        let (h, depot) = try depot(["Oslo", "Rome"])
        let query = try standing("tile[sky=clear]", on: h), searching = try standing(#"tile:contains("Pisa")"#, on: h), kinds = try standing("tile", on: h)
        expectEqual(query.matches, [])
        let before = asked(on: h)
        depot.say(["sky": "clear"], of: "Rome")
        settle(query)
        settle(searching)
        expectEqual(query.matches, ids([2]))
        expectEqual(asked(on: h), [before[0], before[1] + 2, before[2] + 2, before[3]], "the two that go by it, one shape each")
        depot.say(["sky": "clear", "crew": ["Pisa"]], of: "Rome", moving: ["crew"])
        settle(searching)
        expectEqual(searching.matches, ids([2]))
        expectEqual(asked(on: h)[1], before[1] + 3, "what the first tests hasn't moved")
        expectEqual(kinds.matches, ids([1, 2]))
        depot.say(nil, of: "Rome")
        settle(query)
        expectEqual(query.matches, [])
    },
    test("whoever keeps answers is told which texts go by what moved, and an engine which shapes") {
        let (h, depot) = try depot(["Oslo"])
        let queries = try require(h.editor.queries), told = Box<[Bool]>([]), moved = Box<[[ShapeID: Set<String>]]>([])
        queries.onShownValuesMoved { reads in told.value += ["tile[sky=clear]", "tile[degrees>3]", "tile", #":contains("x")"#, "tile[nothing="].map(reads) }
        queries.onLiveValuesMoved { moved.value.append($0) }
        depot.say(["sky": "clear"], of: "Oslo")
        expectEqual(told.value, [true, false, false, true, false])
        expectEqual(moved.value, [[id(1): ["sky"]]])
    },
    test("a reader reads them, says what it passed over, and asks whole again once that is said") {
        let (h, depot) = try depot(["Oslo", "Rome"])
        depot.say(["sky": "clear"], of: "Oslo")
        let queries = try require(h.editor.queries), first = try queries.reader()
        let plan = try first.plan("tile[sky=clear]", binding: nil).get(), terms = try first.terms(of: plan, scope: nil)
        expectEqual(terms.ids, [id(1)])
        expectEqual(terms.unanswered, [id(2): "The depot hasn't said"])
        expectEqual(try first.terms(of: plan, scope: nil).unanswered, terms.unanswered, "what is used again says so again")
        expectEqual(first.live(of: id(1))?.values, ["sky": "clear"])
        expectEqual(first.live(of: id(50)), nil)
        let record = try require(h.editor.document.shapes.first)
        expectEqual(queries.live(of: record)?.values, ["sky": "clear"], "and off a record, on the main actor")
        expectEqual(queries.live(of: tile(id(99), label: "Oslo"))?.values, ["sky": "clear"], "on a board or on none")
        expectEqual(LiveValues.declared(in: h.editor.registry), ["tile": weather])
        depot.say(["sky": "clear"], of: "Rome")
        let next = try queries.reader()
        expectEqual(try next.recheck(ids([2]), of: plan, scope: nil, since: terms), nil)
        let now = try next.terms(of: plan, scope: nil)
        expectEqual(now.ids, [id(1), id(2)])
        expectEqual(now.unanswered, [:])
        depot.say(["sky": "rain"], of: "Rome")
        expectEqual(try queries.reader().recheck(ids([2]), of: plan, scope: nil, since: now), [])
        depot.say(nil, of: "Rome")
        expectEqual(try queries.reader().recheck(ids([2]), of: plan, scope: nil, since: now), nil)
    },
    test("the vocabulary says them apart from what is set, with who says them") {
        let vocabulary = try QueryVocabulary(registry: Registry(plugins: queryPlugins(more: [depotPlugin()])))
        let tile = try require(vocabulary.kind("tile"))
        expectEqual(tile.attribute("sky")?.live?.about, "what it looks like")
        expectEqual(tile.attribute("label")?.live, nil)
        let lines = vocabulary.text.split(separator: "\n").map(String.init), at = try require(lines.firstIndex { $0.hasPrefix("- tile") })
        expect(!lines[at].contains("sky"), lines[at])
        expect(lines[at + 1].hasPrefix("  From the depot, kept right by it, asked and never set: sky clear|rain|snow (what it looks like), degrees number (how warm it is)"), lines[at + 1])
        expect(lines[at + 1].contains("trips JSON [{miles, to}] (what goes out)"), lines[at + 1])
    },
    test("a kind's are one plugin's, on a kind there is, each a word a query writes, once, and no property's unless it says so") {
        func one(_ value: LiveValue) -> [any CanvasPlugin] { [depotPlugin([value])] }
        expectEqual(registryError(one(LiveValue("sky", .text, "it"))), nil)
        expect(registryError([depotPlugin(), depotPlugin(id: "again")])?.contains("live values of tile") == true)
        expect(registryError([depotPlugin(of: "cloud")])?.contains("which no plugin registers") == true)
        expect(registryError(one(LiveValue("a b", .text, "it")))?.contains("which a query can't write") == true)
        expect(registryError([depotPlugin([LiveValue("sky", .text, "it"), LiveValue("sky", .text, "it")])])?.contains("twice") == true)
        expect(registryError(one(LiveValue("label", .text, "it")))?.contains("which is a property of it") == true)
        expectEqual(registryError(one(LiveValue("label", .text, "it", isKept: true))), nil)
        expect(registryError(one(LiveValue("sky", .text, "it", isKept: true)))?.contains("which is no property of it") == true)
    },
    test("one that stands over a property is what the shape reads as while it is known, and what is kept once it isn't") {
        let kept = Contributor(id: "kept") { registrar in
            registrar.service { Depot(editor: $0) }
            registrar.liveValues(of: "chore", from: "the depot", [LiveValue("estimate", .number, "how long it takes", isKept: true)], prepare: { $0.service(Depot.self)?.said ?? [:] }) { _, said in
                said["all"].map { LiveReading($0) } ?? .missing("The depot hasn't said")
            }
        }
        let h = try EditorHarness(plugins: queryPlugins(more: [kept]), file: CanvasFile(root: CanvasDocument(shapes: [chore(id(1), caption: "Alpha", Chore(unit, estimate: 3))])))
        expectMatches(["[estimate=3]": [1]], on: h)
        expectEqual(try answer("[estimate=3]", on: h).warnings, [], "what is kept is an answer")
        try require(h.editor.service(Depot.self)).say(["estimate": 7], of: "all")
        expectMatches(["[estimate=3]": [], "[estimate=7]": [1]], on: h)
    },
])
