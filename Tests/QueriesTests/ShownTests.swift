@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Foundation
import Queries
import QueryLanguage
import TestKit
import Topology

// Values shapes show beyond those they hold (`registrar.queryShownValues`): chores hold `facts` (PathTests), and a service keeps what
// else each shows under its members, with no commit. A path into `facts` reads what a chore shows, a row says the rest in `told`, and a
// standing query asks again only the shapes whose tested members moved.

/// What each chore shows that it doesn't hold, kept off the document. `named` values are another shape, said by its name.
@MainActor final class Showing: EditorService {
    private(set) var values: [ShapeID: JSONObject] = [:]
    private(set) var named: [ShapeID: [String: ShapeID]] = [:]
    var isArriving = false
    private weak var editor: CanvasEditor?

    init(editor: CanvasEditor) { self.editor = editor }

    func show(_ value: JSONValue?, as member: String, on shape: ShapeID) {
        values[shape, default: [:]][member] = value
        editor?.queries?.shownValuesMoved([shape: [member]])
    }

    func show(_ other: ShapeID, named member: String, on shape: ShapeID) {
        named[shape, default: [:]][member] = other
        editor?.queries?.shownValuesMoved([shape: [member]])
    }
}

private struct ShownTable: Sendable {
    var values: [ShapeID: JSONObject] = [:]
    var named: [ShapeID: [String: ShapeID]] = [:]
}

private func showingPlugin(attribute: String = Facts.key.rawValue, member: String = "told", id: PluginID = "showing") -> Contributor {
    Contributor(id: id) { registrar in
        registrar.service { Showing(editor: $0) }
        registrar.queryShownValues(of: attribute, member: member,
                                   prepare: { editor in
                                       guard let showing = editor.service(Showing.self) else { return ShownTable() }
                                       return ShownTable(values: showing.values, named: showing.named)
                                   },
                                   members: { record, table, name in
                                       let names = (table.named[record.id] ?? [:]).compactMapValues { name($0).map(JSONValue.string) }
                                       return (table.values[record.id] ?? [:]).merging(names) { value, _ in value }
                                   },
                                   isArriving: { $0.service(Showing.self)?.isArriving ?? false })
    }
}

private func shape(_ n: Int, _ facts: JSONObject?, in container: Int? = nil) -> AnyShapeRecord {
    var record = chore(id(n), caption: "C\(n)", Chore(unit))
    record[Facts.self] = facts.map(Bag.init)
    return container.map { held(record, in: id($0)) } ?? record
}

@MainActor private func showing(_ shapes: [AnyShapeRecord], more: [any CanvasPlugin] = []) throws -> (h: EditorHarness, showing: Showing) {
    let h = try EditorHarness(plugins: queryPlugins(more: [CorralsPlugin(), corralCaptionsPlugin(), factsPlugin, showingPlugin()] + more), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
    return (h, try require(h.editor.service(Showing.self)))
}

@MainActor private func registryError(_ more: [any CanvasPlugin]) -> String? {
    do throws(RegistryError) { _ = try Registry(plugins: queryPlugins(more: more)) } catch { return "\(error)" }
    return nil
}

@MainActor let shownTests = Suite("Values a shape shows that it doesn't hold", [
    test("a path reads what a shape shows, held or not; one it holds stands; the bare attribute, text and properties are what it holds") {
        let (h, showing) = try showing([shape(1, ["points": 3]), shape(2, ["points": 9]), shape(3, nil), pocket(id(5), caption: "Pantry")])
        showing.show(8, as: "points", on: id(1))
        showing.show(8, as: "points", on: id(3))
        showing.show("late already", as: "state", on: id(3))
        showing.show(8, as: "points", on: id(5))
        expectMatches([
            "chore[facts.points>5]": [2, 3], "chore[facts.points=3]": [1], "chore[facts.points=8]": [3], "chore[facts.points]": [1, 2, 3],
            "chore[facts.points!=8]": [1, 2], "[facts.state~=late]": [3], #"[facts.state=""]"#: [1, 2], "chore:not([facts.points])": [],
            "[facts]": [1, 2], #":contains("late already")"#: [],
        ], on: h)
        let rows = try answer("chore", on: h).rows
        expectEqual(rows.map { $0.members?["told"] }, [["points": 8], nil, ["points": 8, "state": "late already"]])
        expectEqual(rows.map { $0.properties?["facts"] }, [["points": 3], ["points": 9], nil])
        expectEqual(try answer("chore", on: h, properties: .none).rows[2].members?["told"], ["points": 8, "state": "late already"])
        expectEqual(try answer("chore[facts.points>5]", on: h, countOnly: true).count, 2)
    },
    test("a shape shown is said by its name, derived ones too, and tested by it") {
        let (h, showing) = try showing([shape(1, nil), shape(2, nil), shape(3, nil), tile(id(4), label: "Roof")])
        showing.show(id(3), named: "next", on: id(1))
        showing.show(id(4), named: "next", on: id(2))
        expectMatches(["[facts.next=C3]": [1], "[facts.next=Roof]": [2]], on: h)
        expectEqual(try answer("chore", on: h).rows.map { $0.members?["told"] }, [["next": "C3"], ["next": "Roof"], nil])
    },
    test("a standing query asks again the shapes whose tested members moved, and no other") {
        let (h, showing) = try showing([shape(1, nil), shape(2, ["points": 9]), shape(3, nil)])
        let told = Box<[StandingQueryChange]>([])
        let query = try standing("chore[facts.points>5]", on: h, told: told)
        expectEqual(query.matches, ids([2]))
        let before = asked(on: h)
        showing.show(7, as: "points", on: id(1))
        settle(query)
        expectEqual(query.matches, ids([1, 2]))
        expectEqual(told.value.last, StandingQueryChange(flipped: ids([1]), isSettled: true))
        expectEqual(asked(on: h), [before[0], before[1] + 1, before[2] + 1, before[3]], "one shape asked, and no walk")
        showing.show("x", as: "state", on: id(3))
        showing.show(2, as: "points", on: id(77))
        expectEqual(asked(on: h)[1], before[1] + 1, "nothing it tests moved, on no shape there is")
        showing.show(nil, as: "points", on: id(1))
        settle(query)
        expectEqual(query.matches, ids([2]))
    },
    test("a value moved on a shape another is found by asks the whole file") {
        let (h, showing) = try showing([pocket(id(5), caption: "Pantry"), corral(id(6)), shape(1, nil, in: 6)])
        let query = try standing("chore:is(:inside(corral:has(chore[facts.points>5])))", on: h)
        expectEqual(query.matches, [])
        showing.show(7, as: "points", on: id(1))
        settle(query)
        expectEqual(query.matches, ids([1]))
    },
    test("a query that goes by them waits while some are being worked out, and says so when they don't come; one that doesn't go by them never waits") {
        let (h, showing) = try showing([shape(1, nil)])
        let topology = try require(h.editor.topology)
        let source = topology.keepsSettling(edges: false, feedsChecks: true) { showing.isArriving }
        defer { source.cancel() }
        showing.isArriving = true
        let tests = try start(QueryRequest("chore[facts.points>5]", countOnly: true, settle: .seconds(2)), on: h)
        let lists = try start(QueryRequest("chore", settle: .seconds(2)), on: h)
        let counts = try start(QueryRequest("chore", countOnly: true, settle: .seconds(2)), on: h)
        spinRunLoop(until: { counts.done })
        expect(!tests.done && !lists.done, "it waits")
        showing.show(7, as: "points", on: id(1))
        showing.isArriving = false
        topology.settleSourceChanged()
        spinRunLoop(until: { tests.done && lists.done })
        expectEqual(tests.result?.count, 1)
        expectEqual(lists.result?.rows.first?.members?["told"], ["points": 7])
        expectEqual((tests.result?.warnings ?? []) + (lists.result?.warnings ?? []) + (counts.result?.warnings ?? []), [])
        showing.isArriving = true
        let late = try start(QueryRequest("chore[facts.points>5]", settle: .seconds(2)), on: h)
        h.scheduler.advance(by: .seconds(2))
        spinRunLoop(until: { late.done })
        expectEqual(late.result?.warnings.map(\.reason), [.pending])
        expectEqual(late.result?.count, 1, "what there is")
    },
    test("a reader, which what works them out may ask, reads what shapes hold") {
        let (h, showing) = try showing([shape(1, nil), shape(2, ["points": 9])])
        showing.show(8, as: "points", on: id(1))
        let reader = try require(h.editor.queries).reader()
        let plan = try reader.plan("chore[facts.points>5]", binding: nil).get()
        expectEqual(try reader.terms(of: plan, scope: nil).ids, [id(2)])
    },
    test("random values shown or held, moved and typed: a query over what shapes show is the query over a file that holds it all, and a standing one stays so") {
        for seed in UInt64(1)...24 {
            var rolls = Dice(state: seed)
            func value() -> JSONValue {
                switch Int.random(in: 0..<6, using: &rolls) {
                case 0: .bool(.random(using: &rolls))
                case 1: .string(["late", "on time", "2026-10-0\(Int.random(in: 1...9, using: &rolls))"].randomElement(using: &rolls)!)
                case 2: .array([.number(1), .string("late")])
                default: .number(Double(Int.random(in: 0...6, using: &rolls)))
                }
            }
            let members = ["a", "b"], numbers = Array(1...8)
            let (h, showing) = try showing([corral(id(20))] + numbers.map { shape($0, Bool.random(using: &rolls) ? ["a": value()] : nil, in: $0 > 5 ? 20 : nil) })
            let queries = ["chore[facts.a>2]", "chore[facts.b]", "chore[facts.a=late]", "chore[facts.b!=3]", "chore[facts.a>=2026-10-04]", "chore[facts.b~=late]",
                           #"chore[facts.a=""]"#, "chore[facts.a=true], chore[facts.b=true]", "chore:not([facts.a<4])", "corral:has(chore[facts.b>3])",
                           "chore:inside(corral:has([facts.a<3]))"]
            let kept = try queries.map { try standing($0, on: h) }
            for _ in 0..<12 {
                let shape = id(numbers.randomElement(using: &rolls)!), member = members.randomElement(using: &rolls)!
                if Int.random(in: 0..<3, using: &rolls) == 0 {
                    let typed = value()
                    h.editor.transact { transaction in
                        transaction.update(shape) { record in
                            var held = record[Facts.self]?.json ?? [:]
                            if held.removeValue(forKey: member) == nil { held[member] = typed }
                            record[Facts.self] = Bag(held)
                        }
                    }
                } else {
                    showing.show(Bool.random(using: &rolls) ? value() : nil, as: member, on: shape)
                }
            }
            // The same file, what each shows typed where nothing is held.
            let typed = h.editor.document.shapes.map { record in
                var record = record
                if let shown = showing.values[record.id] { record[Facts.self] = Bag(shown.merging(record[Facts.self]?.json ?? [:]) { _, held in held }) }
                return record
            }
            let held = try EditorHarness(plugins: queryPlugins(more: [CorralsPlugin(), corralCaptionsPlugin(), factsPlugin]), file: CanvasFile(root: CanvasDocument(shapes: typed)))
            for (text, query) in zip(queries, kept) {
                let expected = try matched(text, on: held)
                expectEqual(try matched(text, on: h), expected, "seed \(seed): \(text)")
                settle(query)
                expectEqual(query.matches, Set(expected), "seed \(seed): standing \(text)")
                query.stop()
            }
        }
    },
    test("an attribute its owner reads is tested, searched and listed as it reads, and no shape is made to fit it; one plugin reads each") {
        // Facts are read as the text each member has under `says`, and as nothing where none has one.
        func reading(_ id: PluginID = "reading") -> Contributor {
            Contributor(id: id) { $0.queryReading(of: Facts.key.rawValue) { held in
                let said = (held.objectValue ?? [:]).compactMapValues { $0["says"] }
                return said.isEmpty ? nil : .object(said)
            } }
        }
        let shapes = [shape(1, ["state": ["says": "late", "by": "Ann"]]), shape(2, ["state": ["by": "late"]])]
        let h = try EditorHarness(plugins: queryPlugins(more: [CorralsPlugin(), corralCaptionsPlugin(), factsPlugin, reading()]), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
        expectMatches(["[facts.state=late]": [1], "[facts]": [1], "[facts.state.by]": [], #":contains("late")"#: [1], #":contains("Ann")"#: []], on: h)
        expectEqual(try answer("chore", on: h).rows.map { $0.properties?["facts"] }, [["state": "late"], nil])
        let queries = try require(h.editor.queries), fresh = shape(3, nil)
        expect(queries.fit(fresh, toMatch: "chore[facts.state=late]", kindIsOpen: false) == nil)
        expect(registryError([factsPlugin, reading(), reading("again")])?.contains("query reading facts") == true)
    },
    test("one plugin says them, under an attribute a query can write, in a member a row doesn't have") {
        expect(registryError([factsPlugin, showingPlugin(), showingPlugin(member: "more", id: "again")]) != nil, "two")
        expect(registryError([factsPlugin, showingPlugin(attribute: "a b")])?.contains("which a query can't write") == true)
        expect(registryError([factsPlugin, showingPlugin(member: "problems")])?.contains("which a row has of its own") == true)
        expectEqual(registryError([factsPlugin, showingPlugin()]), nil)
    },
])
