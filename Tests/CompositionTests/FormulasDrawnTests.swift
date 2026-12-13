import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Clipboard
import Foundation
import Formulas
import Queries
import Selection
import TestKit
import Titles
import Types

// A script that says formulas in every way one can be said, its lines in any order, and drawn again; and what queries then tell apart,
// held to a walk of the file as it changes at random.

private func rows(_ result: JSON) -> [JSON] { (result["changes"] ?? result["rows"])?.arrayValue ?? [] }
private func row(_ result: JSON, _ title: String) -> JSON? { rows(result).first { $0["title"]?.stringValue == title } }
private func messages(_ result: JSON) -> [String] { (result["warnings"]?.arrayValue ?? []).compactMap { $0["message"]?.stringValue } }

/// A type with two formulas, one of them under a field called something else than its key; Acme with a formula of its own for each and
/// one more; Bolt with a value typed over one.
private let everyWay = [
    #"sticky-note "Order" schema: "{\"type\": \"object\", \"properties\": {\"total\": {\"type\": \"number\"}}}""#,
    #"sticky-note "Placed by" right of "Order" relationship: true schema: "{\"type\": \"object\"}""#,
    #"sticky-note "Customer" right of "Placed by" schema: "{\"type\": \"object\", \"properties\": {\"avg\": {\"type\": \"number\", \"title\": \"Average order\"}}}" formulas: {"average order": "avg(orders.total)", "orderCount": "count(orders)"}"#,
    #"edge "Order" -> "Placed by""#,
    #"edge "Placed by" -> "Customer" text: "orders""#,
    #"sticky-note "Acme" below "Customer" is: "Customer" formulas: {"average order": "max(orders.total)", "bonus": "average order * 2"}"#,
    #"sticky-note "Bolt" right of "Acme" is: "Customer" fieldValues: {"avg": 60}"#,
    ##"sticky-note "#1041" below "Order" is: "Order" fieldValues: {"total": 32}"##,
    ##"sticky-note "#1042" below "#1041" is: "Order" fieldValues: {"total": 65}"##,
    ##"edge "#1041" -> "Acme" is: "Placed by" formulas: {"share": "from.total / 100"}"##,
    ##"edge "#1042" -> "Acme" is: "Placed by""##,
]

@MainActor let formulasDrawnTests = Suite("Formulas as scripts say them, shipped", [
    test("a type's formula, a shape's own and a value typed over, the lines in any order, come to one thing; the same again is unchanged; each null takes one layer off") {
        var said: Set<String> = []
        for seed in 0 ..< 12 {
            let desk = try CustomerDesk()
            defer { desk.close() }
            var random = Seeded(seed: UInt64(seed)), lines = everyWay
            if seed == 1 { lines.reverse() } else if seed > 1 { lines.shuffle(using: &random) }
            let script = lines.joined(separator: "\n"), drawn = try desk.draw(script), made = desk.editor.file
            expectEqual(row(drawn, "Acme")?["computed"], ["avg": 65, "bonus": 130, "orderCount": 2], script)
            expectEqual(row(drawn, "Bolt")?["computed"], ["orderCount": 0], script)
            expectEqual(row(drawn, "Customer")?["computed"]?["avg"], ["shapes": 0, "blank": 0, "first": []], "each says something else")
            expectEqual(messages(drawn), [#""Bolt": a formula of Customer gives "avg", and this value stands in the answer's place"#], script)
            let again = try desk.draw(script)
            expectEqual(Set(rows(again).compactMap { $0["did"]?.stringValue }), ["unchanged"], script)
            expectEqual(desk.editor.file, made, script)
            let held = try desk.query("sticky-note, arrow")
            let told = rows(held).map { ($0["title"]?.compactText ?? "") + ($0["computed"]?.compactText ?? "") + ($0["properties"]?.compactText ?? "") }.sorted()
            // The shapes a type's names mean are other ones each time.
            said.insert(told.joined(separator: "\n").replacing(#/[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}/#, with: "id"))
            guard seed == 0 else { continue }
            for (line, title, computed) in [
                (#"sticky-note "Acme" formulas: {"average order": null}"#, "Acme", ["avg": 48.5, "bonus": 97, "orderCount": 2]),
                (#"sticky-note "Bolt" fieldValues: {"avg": null}"#, "Bolt", ["orderCount": 0]),
                (#"sticky-note "Acme" formulas: {"bonus": null}"#, "Acme", ["avg": 48.5, "orderCount": 2]),
                (#"sticky-note "Customer" formulas: {"orderCount": null}"# + "\n" + #"sticky-note "Acme""#, "Acme", ["avg": 48.5]),
            ] as [(String, String, JSON)] {
                expectEqual(row(try desk.draw(line), title)?["computed"], computed, line)
                expect(rows(try desk.draw(line)).allSatisfy { $0["did"] == "unchanged" }, line)
            }
        }
        expectEqual(said.count, 1, said.joined(separator: "\n\n"))
    },
    test("a name said on a shape is its type's field, by what that is called too, when the same script draws the type after it") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let script = #"""
            sticky-note "Acme" is: "Customer" fieldValues: {"spent": 4} formulas: {"average order": "spent * 3"}
            sticky-note "Customer" right of "Acme" schema: "{\"properties\": {\"avg\": {\"type\": \"number\", \"title\": \"Average order\"}, \"spent\": {\"type\": \"number\"}}}" formulas: {"avg": "spent * 2"}
            """#
        for _ in 0 ..< 2 { expectEqual(row(try desk.draw(script), "Acme")?["computed"], ["avg": 12]) }
        expectEqual(row(try desk.draw(#"sticky-note "Acme" formulas: {"Average-Order": null}"#), "Acme")?["computed"], ["avg": 8])
    },
    test("a row says a shape's formulas as a script writes them, and that again is unchanged") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(everyWay.joined(separator: "\n"))
        @MainActor func formulas() throws -> JSON? { rows(try desk.query(#"[title="Acme"]"#)).first?["properties"]?["formulas"] }
        let written = try require(try formulas())
        expectEqual(written, ["avg": "max(orders.total)", "bonus": "avg * 2"], "a value by its key, as it is kept")
        expectEqual(rows(try desk.draw(#"sticky-note "Acme" formulas: "# + written.compactText)).first?["did"], "unchanged")
        expectEqual(rows(try desk.query(#"[formulas.bonus*="avg"]"#)).first?["title"], "Acme")
        expectEqual(try desk.query(#":contains("max(orders")"#)["count"], 1)
        // One left half written is nobody's formula yet.
        let acme = try require(desk.editor.document.shapes.first { $0[TitleProperty.self] == "Acme" }?.id)
        desk.editor.transact { $0.update(acme) { $0[FormulasProperty.self] = ShapeFormulas(["bonus": KeptFormula(draft: "avg(")]) } }
        expectEqual(try formulas(), nil)
        expectEqual(try desk.query(#"[title="Acme"][formulas]"#)["count"], 0)
    },
    test("a value said beside another that reads the same is warned of, and a formula said so fills the one there is") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let one = try desk.draw(#"sticky-note "A" fieldValues: {"unit price": 4} formulas: {"unit price": "7"}"#)
        expectEqual(messages(one), [#""A": it has a formula of its own for "unit price", and this value stands in the answer's place"#])
        _ = try desk.draw(#"sticky-note "A" fieldValues: {"unit price": null} formulas: {"unitPrice": "8"}"#)
        expectEqual(row(try desk.draw(#"sticky-note "A""#), "A")?["computed"], ["unit price": 8], "its name is the one it has")
        _ = try desk.draw(#"sticky-note "B" below "A" formulas: {"line total": "8"}"#)
        let beside = try desk.draw(#"sticky-note "B" fieldValues: {"line total": 5}"#)
        expectEqual(messages(beside), [#""B": "line total" stands beside its "lineTotal", which reads the same"#])
        expectEqual(beside["warnings"]?.arrayValue?.first?["hint"], "write lineTotal, and line total as null")
        expectEqual(messages(try desk.draw(#"sticky-note "B" fieldValues: {"line total": null, "lineTotal": 5}"#)), [#""B": it has a formula of its own for "lineTotal", and this value stands in the answer's place"#])
    },
    test("an edge's formulas are worked out of the shapes it joins now: put on another, it says that one's, and a script that says it there finds it unchanged") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let editor = desk.editor
        _ = try desk.draw(#"""
            sticky-note "Left" fieldValues: {"cost": 3}
            sticky-note "Middle" right of "Left" fieldValues: {"cost": 5}
            sticky-note "Right" right of "Middle" fieldValues: {"cost": 9}
            edge "Left" -> "Middle" formulas: {"gap": "to.cost - from.cost"}
            """#)
        @MainActor func gap() throws -> JSON? { rows(try desk.query("arrow")).first?["computed"] }
        expectEqual(try gap(), ["gap": 2])
        let right = try require(rows(try desk.query(#"[title="Right"]"#)).first?["id"]?.stringValue.flatMap(UUID.init(uuidString:)).map { ShapeID($0) })
        let arrow = try require(editor.document.shapes.first { $0.typed(as: Arrow.self) != nil }?.id)
        editor.transact("Re-aim") {
            $0.update(arrow, as: Arrow.self) { $0.props.end = .bound(ArrowBinding(shapeID: right, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false)) }
        }
        expectEqual(try gap(), ["gap": 6])
        let again = try desk.draw(#"edge "Left" -> "Right" formulas: {"gap": "to.cost - from.cost"}"#)
        expectEqual(rows(again).map { $0["did"] }, ["unchanged"])
        expectEqual(rows(again).first?["computed"], ["gap": 6])
        expectEqual(rows(try desk.draw(#"edge "Left" <-> "Right" formulas: {"gap": null}"#)).first?["computed"], nil)
        expectEqual(rows(try desk.query("arrow")).map { $0["properties"]?["formulas"] }, [nil])
        editor.undo()
        editor.undo()
        expectEqual(try gap(), ["gap": 2])
    },
    test("a copy of a board works its formulas out of its own shapes, its types' and its shapes' own, and says them in the same words") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let editor = desk.editor
        _ = try desk.draw(#"subboard "Trip" formulas: {"cost": "sum(inside.cost)"}"#)
        _ = try desk.draw(#"""
            sticky-note "Fare" in "Trip" schema: "{\"properties\": {\"n\": {\"type\": \"number\"}}}" formulas: {"cost": "n * {'Rate'}.n"}
            sticky-note "Rate" below "Fare" in "Trip" fieldValues: {"n": 4}
            sticky-note "Leg" right of "Fare" in "Trip" is: "Fare" fieldValues: {"n": 2}
            sticky-note "Fee" below "Leg" in "Trip" formulas: {"cost": "{'Rate'}.n + 1"}
            """#)
        let trip = try require(editor.document.shapes.first?.id)
        editor.selection = trip
        editor.copySelection()
        editor.paste()
        let copy = try require(editor.document.shapes.first { $0.id != trip }?.id)
        @MainActor func costs(_ board: ShapeID) throws -> [JSON?] {
            [rows(try desk.query("#\(board.rawValue.uuidString)")).first?["computed"]?["cost"]]
                + (try ["Leg", "Fee"].map { title in rows(try desk.query("#\(board.rawValue.uuidString) *[title=\"\(title)\"]")).first?["computed"]?["cost"] })
        }
        expectEqual(try costs(trip), [13, 8, 5])
        expectEqual(try costs(copy), [13, 8, 5])
        let rate = try require(rows(try desk.query("#\(copy.rawValue.uuidString) *[title=\"Rate\"]")).first?["id"]?.stringValue)
        _ = try desk.draw("sticky-note #\(rate) fieldValues: {\"n\": 10}")
        expectEqual(try costs(trip), [13, 8, 5], "the one copied is as it was")
        expectEqual(try costs(copy), [31, 20, 11])
        expectEqual(rows(try desk.query(#"[title="Fee"]"#)).map { $0["properties"]?["formulas"] }, [["cost": "{'Rate'}.n + 1"], ["cost": "{'Rate'}.n + 1"]])
    },
    test(":typed-over and tests of answers, standing and asked afresh, are what a walk of the file says as shapes, types and answers change; a shape that changed is asked alone") {
        for seed in 1 ... 3 {
            let desk = try CustomerDesk()
            defer { desk.close() }
            let editor = desk.editor, queries = try require(editor.queries), formulas = try require(editor.formulas), book = try require(editor.fieldBook)
            let names = (0 ..< 8).map { "N\($0)" }
            _ = try desk.draw(([#"sticky-note "T" schema: "{\"properties\": {\"n\": {\"type\": \"number\"}, \"twice\": {\"type\": \"number\", \"title\": \"Doubled\"}}}" formulas: {"twice": "n * 2"}"#,
                                #"sticky-note "U" right of "T" is: "T" schema: "{\"properties\": {\"more\": {\"type\": \"number\"}}}" formulas: {"more": "n + 1"}"#,
                                #"frame "Box" right of "U" size: 600x400"#]
                + names.enumerated().map { place, name in #"sticky-note "\#(name)" \#(place == 0 ? #"below "T""# : #"right of "N\#(place - 1)""#) is: "\#(place % 2 == 0 ? "T" : "U")" fieldValues: {"n": \#(place)}"# }
                + [#"edge "N0" -> "N1""#, #"edge "N2" -> "N3""#]).joined(separator: "\n"))
            _ = try desk.draw(#"sticky-note "Held" in "Box" is: "T" fieldValues: {"n": 1}"#)
            let texts = [":typed-over", #":typed-over("twice")"#, #":typed-over("doubled")"#, #":typed-over("more")"#, ":not(:typed-over)", "[fieldValues.twice>6]",
                         "frame:has([fieldValues.twice>6])", ":edge-from([fieldValues.more>3])", "sticky-note:typed-over[fieldValues.twice>6]"]
            let standing = try texts.map { try queries.stand($0) }
            defer { standing.forEach { $0.stop() } }
            @MainActor func settle() { expect(spinRunLoop(until: { !formulas.isBusy && standing.allSatisfy(\.isSettled) }, timeout: 20), "settled") }
            /// The shapes a value or a formula of their own stands over a type's on, for the value called `key` alone where there is one.
            @MainActor func walked(_ key: String?) -> Set<ShapeID> {
                Set(editor.document.shapes.filter { record in
                    guard record[TypeSchemaProperty.self] == nil, record[IsAProperty.self]?.isEmpty == false else { return false }
                    return book.fields(of: record).fields.contains { given in
                        guard given.field.formula != nil, key == nil || given.field.name == key else { return false }
                        let over = record[FieldValuesProperty.self]?[given.field.name] != nil || record[FormulasProperty.self]?[given.field.name]?.formula != nil
                        // What the engine shows there is the type's answer where nothing is over it.
                        if case .giver? = formulas.sources(of: record.id)[given.field.name] { expect(!over, "\(given.field.name)") } else { expect(over, "\(given.field.name)") }
                        return over
                    }
                }.map(\.id))
            }
            settle()
            var random = Seeded(seed: UInt64(seed)), done = 0
            for step in 0 ..< 45 {
                let name = names.randomElement(using: &random)!, number = Int.random(in: 0 ... 9, using: &random)
                let key = ["twice", "more"].randomElement(using: &random)!
                let kind = Int.random(in: 0 ... 9, using: &random)
                let line = switch kind {
                case 0, 1: #"sticky-note "\#(name)" fieldValues: {"\#(key)": \#(number)}"#
                case 2: #"sticky-note "\#(name)" fieldValues: {"\#(key)": null}"#
                case 3, 4: #"sticky-note "\#(name)" formulas: {"\#(key)": "n * \#(number)"}"#
                case 5: #"sticky-note "\#(name)" formulas: {"\#(key)": null}"#
                case 6: #"sticky-note "\#(name)" is: \#([#""T""#, #""U""#, "null", #"["T", "U"]"#].randomElement(using: &random)!)"#
                case 7: #"sticky-note "\#(number % 2 == 0 ? "Held" : name)" fieldValues: {"n": \#(number)}"#
                case 8: number < 3 ? #"sticky-note "U" formulas: {"twice": null, "more": null}"# : #"sticky-note "U" formulas: {"\#(key)": "n * \#(number)"}"#
                default: "undo"
                }
                let before = (queries.standingWholeAsks, queries.standingShapesAsked), was = editor.file
                if line == "undo" { editor.undo() } else { _ = try desk.draw(line) }
                settle()
                if kind < 6, editor.file != was {
                    expectEqual(queries.standingWholeAsks, before.0, "\(seed).\(step) \(line): no query of the file again")
                    // The shape, once as it changed and once more as what it comes to did, of each query at most.
                    expect(queries.standingShapesAsked - before.1 <= 2 * texts.count, "\(seed).\(step) \(line): \(queries.standingShapesAsked - before.1)")
                    done += 1
                }
                for (text, query) in zip(texts, standing) {
                    let now = Set(try queries.runAtOnce(QueryRequest(text)).rows.map(\.id))
                    expectEqual(query.matches, now, "\(seed).\(step) \(line): \(text)")
                }
                expectEqual(standing[0].matches, walked(nil), "\(seed).\(step) \(line)")
                for place in [1, 2] { expectEqual(standing[place].matches, walked("twice"), "\(seed).\(step) \(line): \(texts[place])") }
                expectEqual(standing[3].matches, walked("more"), "\(seed).\(step) \(line)")
            }
            expect(done > 10, "\(done) shapes changed alone")
        }
    },
])

/// Numbers that look random and are the same each run.
private struct Seeded: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 1 }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
