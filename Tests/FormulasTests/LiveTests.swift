@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Formulas
import Foundation
import Queries
import TestKit

// Formulas that read values no board keeps (Queries' `registrar.liveValues`): a depot, off the document, says the weather of each tile by
// its label, and hasn't said of some.

@MainActor private final class Depot: EditorService {
    private(set) var said: [String: JSONObject] = [:]
    private weak var editor: CanvasEditor?

    init(editor: CanvasEditor) { self.editor = editor }

    func say(_ values: JSONObject?, of label: String) {
        let moved = Set((said[label] ?? [:]).keys).union(values.map { Set($0.keys) } ?? [])
        said[label] = values
        let shapes = editor?.document.shapes.filter { $0.propertiesJSON?["label"] == .string(label) } ?? []
        editor?.queries?.liveValuesMoved(Dictionary(uniqueKeysWithValues: shapes.map { ($0.id, moved) }))
    }
}

private func tile(_ n: Int, _ label: String, _ typed: [String: JSONValue] = [:], own: [String: String] = [:]) -> AnyShapeRecord {
    record(id(n), Tile(unit, label: label), label, typed, own: own)
}

private let reader = id(1)

/// A chore that reads, and tiles 11 and on so labelled, with nothing said of any.
@MainActor private func depot(_ tiles: [AnyShapeRecord]) throws -> (h: EditorHarness, depot: Depot) {
    let plugin = Contributor(id: "depot") { registrar in
        registrar.service { Depot(editor: $0) }
        registrar.liveValues(of: "tile", from: "the depot", [
            LiveValue("sky", .choice(["clear", "rain"]), "what it looks like"), LiveValue("degrees", .number, "how warm it is"), LiveValue("isWindy", .yesNo, "whether it blows"),
            LiveValue("readAt", .date, "when it was read"), LiveValue("crew", .list(.text), "who is there"), LiveValue("code", .text, "what it goes by"),
            LiveValue("label", .text, "what it is called there", isKept: true),
        ], prepare: { $0.service(Depot.self)?.said ?? [:] }) { record, said in
            record.propertiesJSON?["label"]?.stringValue.flatMap { said[$0] }.map { LiveReading($0) } ?? .missing("The depot hasn’t said")
        }
    }
    let h = try EditorHarness(plugins: goods() + [plugin], file: CanvasFile(root: CanvasDocument(shapes: [record(reader, Chore(unit), "Reader")] + tiles)))
    return (h, try require(h.editor.service(Depot.self)))
}

@MainActor let liveTests = Suite("Values no board keeps, in formulas", [
    test("they are read as values of the shape's own, each as what it is, by any formula") {
        let (h, depot) = try depot([tile(11, "Oslo"), tile(12, "Rome")])
        depot.say(["sky": "rain", "degrees": 4, "isWindy": true, "readAt": "2026-10-02T12:00:00Z", "crew": ["Ann", "Bo"], "code": "007"], of: "Oslo")
        depot.say(["sky": "clear", "degrees": 21, "isWindy": false, "readAt": "2026-10-05T12:00:00Z"], of: "Rome")
        for (formula, shown) in ["sum({tile}.degrees)": "25", "count({tile}[sky = 'clear'])": "1", "count({tile}[isWindy])": "1", "max({tile}.readAt) - min({tile}.readAt)": "3",
                                 "count({tile[sky=\"clear\"]})": "1", "{\"Oslo\"}.code": "007", "count({\"Oslo\"}.crew)": "2", "count({tile}[degrees > 100])": "0",
                                 "count({tile}.crew)": "2", "avg({tile}[readAt > 2026-10-03].degrees)": "21"] {
            h.give(formula, in: "answer", of: reader)
            h.settleFormulas()
            expectEqual(h.shows(reader, "answer"), shown, formula)
        }
    },
    test("an answer follows them with no commit, and nothing of it is written") {
        let (h, depot) = try depot([tile(11, "Oslo"), tile(12, "Rome")])
        depot.say(["sky": "rain", "degrees": 4], of: "Oslo")
        depot.say(["sky": "clear", "degrees": 21], of: "Rome")
        h.give("sum({tile}.degrees)", in: "total", of: reader)
        h.give("count({tile[sky=clear]})", in: "clear", of: reader)
        h.settleFormulas()
        let revision = h.editor.revision
        depot.say(["sky": "clear", "degrees": 10], of: "Oslo")
        h.settleFormulas()
        expectEqual([h.shows(reader, "total"), h.shows(reader, "clear")], ["31", "2"])
        depot.say(["sky": "rain"], of: "Rome")
        h.settleFormulas()
        expectEqual([h.shows(reader, "total"), h.shows(reader, "clear")], ["10", "1"], "one that is known to be nothing is blank")
        expectEqual(h.editor.revision, revision)
    },
    test("one nobody has said is waited for, by the shape it is of, and never passed over; what doesn't read it doesn't wait") {
        let (h, depot) = try depot([tile(11, "Oslo"), tile(12, "Rome")])
        depot.say(["sky": "clear", "degrees": 4], of: "Oslo")
        h.give("sum({tile}.degrees)", in: "total", of: reader)
        h.give("count({tile[sky=clear]})", in: "clear", of: reader)
        h.give("count({tile})", in: "tiles", of: reader)
        h.give("{\"Oslo\"}.degrees", in: "oslo", of: reader)
        h.settleFormulas()
        expectEqual(h.shows(reader, "total"), "! waits for Rome | Rome: The depot hasn’t said.")
        expectEqual(h.shows(reader, "clear"), "! waits for Rome | Rome: The depot hasn’t said.")
        expectEqual([h.shows(reader, "tiles"), h.shows(reader, "oslo")], ["2", "4"])
        depot.say(["sky": "rain", "degrees": 1], of: "Rome")
        h.settleFormulas()
        expectEqual([h.shows(reader, "total"), h.shows(reader, "clear")], ["5", "1"])
        depot.say(nil, of: "Rome")
        h.settleFormulas()
        expectEqual([h.shows(reader, "total"), h.shows(reader, "clear")], ["! waits for Rome | Rome: The depot hasn’t said.", "! waits for Rome | Rome: The depot hasn’t said."])
    },
    test("one the kind keeps too is what the shape has until it is said") {
        let (h, depot) = try depot([tile(11, "Oslo")])
        h.give("{\"Oslo\"}.label", in: "label", of: reader)
        h.settleFormulas()
        expectEqual(h.shows(reader, "label"), "Oslo")
        depot.say(["label": "OSL"], of: "Oslo")
        h.settleFormulas()
        expectEqual(h.shows(reader, "label"), "OSL")
    },
    test("what is typed on the shape or worked out for it under the same name comes first") {
        let (h, depot) = try depot([tile(11, "Oslo", ["degrees": 100]), tile(12, "Rome", own: ["degrees": "7 * 6"])])
        depot.say(["degrees": 4], of: "Oslo")
        depot.say(["degrees": 21], of: "Rome")
        h.give("sum({tile}.degrees)", in: "total", of: reader)
        h.settleFormulas()
        expectEqual(h.shows(reader, "total"), "142")
        h.type(nil, in: "degrees", of: id(11))
        h.give(nil, in: "degrees", of: id(12))
        h.settleFormulas()
        expectEqual(h.shows(reader, "total"), "25")
    },
    test("they are names the file has before it has a shape of the kind, and a word one never says is a slip") {
        let (h, depot) = try depot([])
        h.give("count({tile}[sky = 'clear'])", in: "clear", of: reader)
        h.give("sum({tile}.degrees)", in: "total", of: reader)
        h.settleFormulas()
        expectEqual([h.shows(reader, "clear"), h.shows(reader, "total")], ["0", "0"])
        h.editor.transact { $0.insert(tile(11, "Oslo")) }
        depot.say(["sky": "clear", "degrees": 3], of: "Oslo")
        h.settleFormulas()
        expectEqual([h.shows(reader, "clear"), h.shows(reader, "total")], ["1", "3"])
        h.give("count({tile}[wind = 'high'])", in: "clear", of: reader)
        h.settleFormulas()
        expect(h.shows(reader, "clear").contains("wind"), h.shows(reader, "clear"))
    },
    test("whoever asks for a value of a shape, or what it is called, has them too") {
        let (h, depot) = try depot([tile(11, "Oslo")])
        let record = try require(h.editor.shape(inFile: id(11)))
        expectEqual(h.formulas.value(in: "degrees", on: record), nil)
        depot.say(["degrees": 4], of: "Oslo")
        expectEqual(h.formulas.value(in: "degrees", on: record), .number(4))
        expectEqual(h.formulas.held(in: "degrees", on: record), nil, "it holds none itself")
        expectEqual(h.formulas.liveNames(of: record).map(\.key), ["sky", "degrees", "isWindy", "readAt", "crew", "code", "label"])
        let told = try awaitResult { await h.formulas.working(FormulaText("sum({tile}.degrees)"), on: reader) }
        expectEqual(told?.outcome, .value(.number(4)))
    },
])
