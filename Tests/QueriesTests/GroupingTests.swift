@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Foundation
import Queries
import QueryLanguage
import TestKit

// A query's matches put together: counted by an attribute, a kind or what they're inside, with sums and the like of others.

/// What a grouping of a query answers, a line a group (`red 2 | 3`), the whole's measures first where there are any.
@MainActor private func grouped(_ query: String, by names: [String] = [], _ measures: [QueryGrouping.Measure] = [], limit: Int = 100, on h: EditorHarness,
                                file: StaticString = #fileID, line: UInt = #line) throws -> (lines: [String], result: QueryResult) {
    let result = try awaitResult(file: file, line: line) {
        try await h.editor.queries!.run(QueryRequest(query, limit: limit, grouping: QueryGrouping(by: names, measures)))
    }
    let groups = try require(result.groups, file: file, line: line)
    func said(_ measured: [QueryGroups.Measured]) -> String {
        measured.map { " | " + ($0.value.map { $0.stringValue ?? "\($0.numberValue ?? .nan)" } ?? "-") + ($0.without > 0 ? " (\($0.without) without)" : "") }.joined()
    }
    let lines = groups.groups.map { group in
        group.values.map { value in
            switch value {
            case .none: "-"
            case .text(let text), .day(let text): text
            case .number(let number): "\(number)"
            case .flag(let flag): "\(flag)"
            case .shape(_, let called): "in \(called)"
            }
        }.joined(separator: ", ") + " \(group.count)" + said(group.measured)
    }
    return ((measures.isEmpty ? [] : ["all \(result.count)" + said(groups.whole)]) + lines, result)
}

@MainActor private func refusedGrouping(by names: [String] = [], _ measures: [QueryGrouping.Measure] = [], on h: EditorHarness) throws -> QueryError? {
    let settled = Settled()
    Task {
        do throws(QueryError) { _ = try await h.editor.queries!.run(QueryRequest("*", grouping: QueryGrouping(by: names, measures))) } catch { settled.error = error }
        settled.isDone = true
    }
    spinRunLoop(until: { settled.isDone })
    return settled.error
}

@MainActor private final class Settled { var error: QueryError?, isDone = false }

/// Chores 1 to 5: two by Ann (estimates 1 and 2), two by Bo (5 and none), one nobody's (4); pocket 10 holds tile 11.
@MainActor private func board(_ more: [any CanvasPlugin] = []) throws -> EditorHarness {
    func task(_ n: Int, _ note: String, _ estimate: Int?, done: Bool = false) -> AnyShapeRecord {
        var props = Chore(unit)
        props.note = note
        props.estimate = estimate
        props.status = done ? .done : .todo
        return chore(id(n), caption: "Chore \(n)", props)
    }
    let root = CanvasDocument(shapes: [task(1, "Ann", 1), task(2, "Bo", 5, done: true), task(3, "Ann", 2), task(4, "Bo", nil), task(5, "", 4), pocket(id(10), caption: "Shelf")])
    let file = CanvasFile(root: root, children: [id(10): CanvasDocument(shapes: [tile(id(11), label: "Oslo")])])
    return try EditorHarness(plugins: queryPlugins(words: false, more: more), file: file)
}

@MainActor let groupingTests = Suite("Grouping", [
    test("by an attribute: how many have each value, the largest first, a tie in the values' order, and those with none last") {
        let h = try board()
        expectEqual(try grouped("chore", by: ["note"], on: h).lines, ["Ann 2", "Bo 2", "- 1"])
        expectEqual(try grouped("chore", by: ["status"], on: h).lines, ["todo 4", "done 1"])
        expectEqual(try grouped("chore:not([note=Ann])", by: ["note"], on: h).lines, ["Bo 2", "- 1"], "only what the query matches")
        expectEqual(try grouped("chore", by: ["estimate"], on: h).lines, ["1.0 1", "2.0 1", "4.0 1", "5.0 1", "- 1"], "numbers in their order")
        expectEqual(try grouped("chore", by: ["caption"], on: h).lines.first, "Chore 1 1", "a name is one too")
    },
    test("by its kind and by what it's inside, by two at once, and none of a query that matches nothing") {
        let h = try board()
        expectEqual(try grouped("*", by: ["kind"], on: h).lines, ["chore 5", "pocket 1", "tile 1"])
        expectEqual(try grouped("*", by: ["inside"], on: h).lines, ["in Shelf 1", "- 6"])
        expectEqual(try grouped("chore", by: ["note", "status"], on: h).lines, ["Ann, todo 2", "Bo, done 1", "Bo, todo 1", "-, todo 1"])
        expectEqual(try grouped("chore[note=Zed]", by: ["note"], [.init(.sum, of: "estimate")], on: h).lines, ["all 0 | -"])
    },
    test("sums, means, the least and the most, over all and in each group, saying how many have no value to go by") {
        let h = try board()
        let all: [QueryGrouping.Measure] = [.init(.sum, of: "estimate"), .init(.avg, of: "estimate"), .init(.min, of: "estimate"), .init(.max, of: "estimate")]
        expectEqual(try grouped("chore", by: ["note"], all, on: h).lines, [
            "all 5 | 12.0 (1 without) | 3.0 (1 without) | 1.0 (1 without) | 5.0 (1 without)",
            "Ann 2 | 3.0 | 1.5 | 1.0 | 2.0",
            "Bo 2 | 5.0 (1 without) | 5.0 (1 without) | 5.0 (1 without) | 5.0 (1 without)",
            "- 1 | 4.0 | 4.0 | 4.0 | 4.0",
        ])
        let whole = try grouped("chore", [.init(.sum, of: "estimate")], on: h)
        expectEqual(whole.lines, ["all 5 | 12.0 (1 without)"], "no groups: everything is one")
        expectEqual(whole.result.rows, [])
    },
    test("values no board keeps group as any do: a list's shape is in the group of each, a moment by its day, and what nobody has said is said") {
        let values: [LiveValue] = [LiveValue("crew", .list(.text), "who"), LiveValue("at", .date, "when"),
                                   LiveValue("trips", .records([LiveValue("to", .text, "where"), LiveValue("miles", .number, "how far")]), "trips")]
        let said: [String: JSONObject] = [
            "Oslo": ["crew": ["Ann", "Bo", "Ann"], "at": "2026-10-03T09:00:00Z", "trips": [["to": "Rome", "miles": 10], ["to": "Lima", "miles": 30]]],
            "Rome": ["crew": ["Bo"], "at": "2026-10-02T23:59:00Z", "trips": [["to": "Lima", "miles": 5]]], "Lima": ["at": "2026-10-03T01:00:00Z"],
        ]
        let depot = Contributor(id: "depot") { registrar in
            registrar.liveValues(of: "tile", from: "the depot", values, prepare: { _ in said }) { record, said in
                (record.propertiesJSON?["label"]?.stringValue).flatMap { said[$0] }.map { LiveReading($0) } ?? .missing("The depot hasn't said")
            }
        }
        let shapes = ["Oslo", "Rome", "Lima", "Bern"].enumerated().map { tile(id($0.offset + 1), label: $0.element) }
        let h = try EditorHarness(plugins: queryPlugins(words: false, more: [depot]), file: CanvasFile(root: CanvasDocument(shapes: shapes)))
        let crews = try grouped("tile", by: ["crew"], [.init(.sum, of: "trips.miles")], on: h)
        expectEqual(crews.lines, ["all 4 | 45.0 (2 without)", "Bo 2 | 45.0", "Ann 1 | 40.0", "- 2 | - (2 without)"])
        expectEqual(crews.result.warnings.map(\.reason), [.unanswered])
        expect(crews.result.warnings.first?.message.contains("Bern") == true && crews.result.warnings.first?.message.contains("Lima") == false, "\(crews.result.warnings)")
        expectEqual(try grouped("tile", by: ["at"], on: h).lines, ["2026-10-02 1", "2026-10-03 2", "- 1"])
        expectEqual(try grouped("tile", by: ["trips.to"], on: h).lines, ["Lima 2", "Rome 1", "- 2"])
        expectEqual(try grouped("tile", [.init(.min, of: "at"), .init(.max, of: "at")], on: h).lines, ["all 4 | 2026-10-02T23:59:00Z (1 without) | 2026-10-03T09:00:00Z (1 without)"])
        expectEqual(try refusedGrouping(by: ["trips"], on: h)?.hint, "Say which: trips.miles, trips.to.")
        expectEqual(try refusedGrouping(by: ["trips.cost"], on: h)?.reason, .unknownAttribute)
    },
    test("the limit is of groups, and says how many there are") {
        let few = try grouped("chore", by: ["caption"], limit: 2, on: try board())
        expectEqual(few.lines, ["Chore 1 1", "Chore 2 1"])
        expectEqual(few.result.groups?.count, 5)
        expectEqual(few.result.warnings, [QueryWarning(.limited, "2 of 5 groups listed. --limit 20 lists more.")])
    },
    test("a name that is no attribute's is refused with the one like it, and so is a sum of what is no number") {
        let h = try board()
        let slip = try refusedGrouping(by: ["estimat"], on: h)
        expectEqual(slip?.reason, .unknownAttribute)
        expectEqual(slip?.hint, "Did you mean estimate?")
        expectEqual(slip?.span, nil)
        expectEqual(try refusedGrouping(by: ["note=x"], on: h)?.reason, .syntax)
        expectEqual(try refusedGrouping(by: ["note][status"], on: h)?.reason, .syntax)
        expectEqual(try refusedGrouping([.init(.sum, of: "note")], on: h)?.message, "note isn't numbers, so it has no sum.")
        expectEqual(try refusedGrouping([.init(.max, of: "status")], on: h)?.message, "status isn't numbers or dates, so it has no max.")
    },
])
