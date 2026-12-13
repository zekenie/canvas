import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import Foundation
import Queries
import TestKit

// `canvas draw` with an attribute that writes part of a property (`DrawAttributes`), and rows that say more once the file has answered
// (`DrawLateReports`). These tests' attribute is `counts`, a list of words on tiles, which hold `facts` (DrawValueWriterTests): each
// word becomes a fact, how many links the file has that end at the tile. So what it writes is what the run draws, and it is right only
// the second time it is written. Of a link, which holds facts too, it counts those that end where that one does. The rows say the same
// count, as `links`.

@MainActor private func linksTo(_ shape: ShapeID, in editor: CanvasEditor) -> Int {
    let end = editor.file.root[shape]?.typed(as: Link.self)?.props.to ?? shape
    return editor.file.root.shapes.filter { $0.typed(as: Link.self)?.props.to == end }.count
}

@MainActor private func countsPlugin(named name: String = "counts") -> Contributor {
    Contributor(id: "counts") { registrar in
        registrar.drawAttribute(name, writing: FactsProperty.key, schema: ["type": "array", "items": ["type": "string"]],
                                describes: "a fact for each word") { value, context throws(DrawError) in
            let words = (value.arrayValue ?? []).compactMap(\.stringValue)
            let refusals = words.compactMap { word in
                word.firstIndex(of: "!").map { at in
                    DrawError("\(word) shouts", reason: "bad_word", hint: "say it", statement: word, column: word.distance(from: word.startIndex, to: at) + 1, length: 1)
                }
            }
            if let first = refusals.first { throw DrawError(first.message, reason: first.reason, errors: refusals) }
            let count = linksTo(context.shape, in: context.editor)
            if count > 0, words.contains("lonely") { throw DrawError("lonely is for a tile nothing ends at", reason: "bad_word", hint: "leave it out") }
            var facts = context.held(FactsProperty.key)?.objectValue ?? [:]
            for word in words { facts[word] = .number(Double(count)) }
            return DrawAttributeWritten([FactsProperty.key: facts.isEmpty ? .null : .object(facts)],
                                        warnings: count == 0 ? [DrawIssue("nothing ends here", field: name, hint: "draw a link to it")] : [])
        }
        registrar.drawLateReports(members: ["links"], applies: { drawn, _ in drawn.contains { $0.kind == Tile.kind } }) { shapes, editor in
            Dictionary(uniqueKeysWithValues: shapes.compactMap { id -> (ShapeID, DrawShapeReport)? in
                let count = linksTo(id, in: editor)
                guard count > 0 else { return nil }
                return (id, DrawShapeReport(warnings: count == 2 ? [DrawIssue("two end here", field: name, hint: "keep one")] : [],
                                            problems: count > 2 ? [ShapeProblem(field: nil, path: nil, class: "wrong", message: "too many")] : [],
                                            members: ["links": .number(Double(count)), "undeclared": true]))
            })
        }
    }
}

@MainActor private func countingEditor(_ more: [any CanvasPlugin] = []) throws -> CanvasEditor { try drawEditor([factsPlugin(), countsPlugin()] + more) }

@MainActor private func facts(_ title: String, in editor: CanvasEditor) -> JSONObject? { shape(title, in: editor)?[FactsProperty.self]?.members }

private let linked = "tile \"A\" facts: {\"x\": 1} counts: [\"in\"]\ntile \"B\" right of \"A\"\nedge \"B\" -> \"A\""

@MainActor let drawPartTests = Suite("draw: an attribute that writes part of a property", [
    test("it is written over the rest of its statement, and means what the run drew: one step, and the same again is unchanged") {
        let editor = try countingEditor()
        let first = try drawn(linked, on: editor)
        expectEqual(facts("A", in: editor), ["x": 1, "in": 1])
        expectEqual(messages(first), [], "what is said is said of the file with the run in it")
        expectEqual(rows(first).map { $0["did"] }, ["created", "created", "connected"])
        expectEqual(editor.undoHistory.undoName, "Draw")
        let again = try drawn(linked, on: editor)
        expectEqual(rows(again).map { $0["did"] }, ["unchanged", "unchanged", "unchanged"])
        editor.undo()
        expectEqual(editor.document.shapes.count, 0, "one undo takes back all of it")
        editor.redo()
        expectEqual(facts("A", in: editor), ["x": 1, "in": 1])
    },
    test("a row whose shape only the second writing changed says updated; what there is to say of it is said on its line, with its hint") {
        let editor = try countingEditor()
        let alone = try drawn("tile \"A\" counts: [\"in\"]\ntile \"B\" right of \"A\"", on: editor)
        expectEqual(alone["warnings"]?.arrayValue?.first, ["line": 1, "message": "\"A\": nothing ends here", "severity": "warning", "attribute": "counts", "hint": "draw a link to it"])
        let more = try drawn("edge \"B\" -> \"A\"\ntile \"A\" counts: [\"in\"]", on: editor)
        expectEqual(rows(more).last?["did"], "updated")
        expectEqual(facts("A", in: editor), ["in": 1])
        expectEqual(messages(more), [])
    },
    test("what can't be written is refused before anything is drawn, each problem with the rest of the script's, saying where in its own text it is") {
        let editor = try countingEditor()
        let error = try refused("tile \"A\" counts: [\"fine\", \"wh!at\", \"o!\"]\ntile \"B\" nope: 1", on: editor)
        let errors = error.data?["errors"]?.arrayValue ?? []
        expectEqual(errors.map { $0["reason"]?.stringValue }, ["bad_word", "bad_word", "unknown_attribute"])
        expectEqual(errors.first?["statement"], "wh!at")
        expectEqual(errors.first?["column"], 3)
        expectEqual(errors.first?["length"], 1)
        expectEqual(errors.first?["message"], "\"A\": wh!at shouts")
        expectEqual(errors.last?["statement"], "tile \"B\" nope: 1")
        expectEqual(editor.document.shapes.count, 0)
    },
    test("an edge takes it too: over the rest of its statement and what its arrow holds, what it can't write refused with the script's others") {
        let editor = try countingEditor()
        @MainActor func held() -> JSONObject? { editor.document.shapes.first { $0.kind == Link.kind }?[FactsProperty.self]?.members }
        let script = "tile \"A\"\ntile \"B\" right of \"A\"\nedge \"B\" -> \"A\" counts: [\"in\"] facts: {\"x\": 1}"
        let dry = try drawn(script, on: editor, ["--dry-run"]), first = try drawn(script, on: editor)
        for result in [dry, first] { expectEqual(messages(result), [], "said of the file with the arrow in it") }
        expectEqual(held(), ["x": 1, "in": 1])
        expectEqual(rows(try drawn(script, on: editor)).map { $0["did"] }, ["unchanged", "unchanged", "unchanged"])
        let more = try drawn("tile \"C\" below \"A\"\nedge \"C\" -> \"A\"\nedge \"B\" -> \"A\" counts: [\"in\"]", on: editor)
        expectEqual(rows(more).map { $0["did"] }, ["created", "connected", "reconnected"], "only the second writing changed the arrow")
        expectEqual(held(), ["x": 1, "in": 2])
        editor.undo()
        expectEqual(held(), ["x": 1, "in": 1], "one step")
        let errors = try refused("edge \"B\" -> \"A\" counts: [\"o!\"]\ntile \"D\" nope: 1", on: editor).data?["errors"]?.arrayValue ?? []
        expectEqual(errors.map { $0["reason"]?.stringValue }, ["bad_word", "unknown_attribute"])
        expectEqual(errors.first?["message"], "edge \"B\" -> \"A\": o! shouts")
        expectEqual(errors.first?["line"], 1)
    },
    test("rows say what the file answers once the run is in it, declared members alone, and problems after the row's own") {
        let editor = try countingEditor()
        expectEqual(rows(try drawn(linked, on: editor)).map { $0["links"] }, [1, nil, 1], "a shape's row, and an edge's")
        expectEqual(rows(try drawn(linked, on: editor)).first?["undeclared"], nil)
        let crowd = (1...3).map { "tile \"T\($0)\" below \"\($0 == 1 ? "A" : "T\($0 - 1)")\"\nedge \"T\($0)\" -> \"A\"" }.joined(separator: "\n")
        let row = rows(try drawn("tile \"A\"\n" + crowd, on: editor)).first
        expectEqual(row?["links"], 4)
        expectEqual(row?["problems"], [["class": "wrong", "message": "too many"]])
    },
    test("what the late report warns of is said on its shape's line, or its edge's, among the run's own; a dry run and a rehearsal say it too") {
        let editor = try countingEditor()
        _ = try drawn(linked, on: editor)
        let script = "tile \"D\" right of \"B\" counts: [\"in\"]\ntile \"A\"\nedge \"D\" -> \"A\"\ntile \"E\" right of \"D\" counts: [\"in\"]"
        func alone(_ line: Double, _ name: String) -> JSON {
            ["line": .number(line), "message": .string("\"\(name)\": nothing ends here"), "severity": "warning", "attribute": "counts", "hint": "draw a link to it"]
        }
        func two(_ line: Double, _ name: String) -> JSON {
            ["line": .number(line), "message": .string("\(name): two end here"), "severity": "warning", "attribute": "counts", "hint": "keep one"]
        }
        let said = [alone(1, "D"), two(2, "\"A\""), two(3, "edge \"D\" -> \"A\""), alone(4, "E")]
        /// The warnings about a line: not that something landed out of view.
        func ofLines(_ result: JSON?) -> [JSON]? { result?["warnings"]?.arrayValue?.filter { $0["line"] != nil } }
        expectEqual(ofLines(try drawn(script, on: editor, ["--dry-run"])), said)
        let list = try require(String(data: JSONEncoder().encode([script]), encoding: .utf8))
        expectEqual(ofLines(try run(["rehearse", "-"], on: editor, input: list).get()["runs"]?.arrayValue?.first), said)
        let real = try drawn(script, on: editor)
        expectEqual(ofLines(real), said)
        expectEqual(rows(real)[1]["did"], "unchanged", "a shape restated as it is has its row's say all the same")
    },
    test("a dry run and a rehearsal say what the run would, and leave the file as it was") {
        let editor = try countingEditor()
        let before = editor.file
        let dry = try drawn(linked, on: editor, ["--dry-run"])
        expectEqual(editor.file, before)
        expect(!editor.canUndo, "no step")
        expectEqual(dry["dryRun"], true)
        let list = try require(String(data: JSONEncoder().encode([linked, "tile \"C\" below \"A\" counts: [\"in\"]\nedge \"B\" -> \"C\""]), encoding: .utf8))
        let runs = try run(["rehearse", "-"], on: editor, input: list).get()["runs"]?.arrayValue ?? []
        expectEqual(runs.map { rows($0).first?["links"] }, [1, 1])
        expectEqual(runs.flatMap(messages), [])
        expectEqual(editor.file, before)
        let real = try drawn(linked, on: editor)
        expectEqual(withoutIDs(rows(real)), withoutIDs(rows(dry)))
    },
    test("a document writes it too, after its edges; applied again it is unchanged; and a kind that holds no such property has no such attribute") {
        let editor = try drawEditor([pens, factsPlugin(), countsPlugin(), recordsPlugin])
        func node(_ key: String, _ label: String, _ x: Double, _ props: JSONObject = [:]) -> JSON {
            ["key": .string(key), "kind": "tile", "props": .object(props.merging(["label": .string(label)]) { own, _ in own }), "place": ["at": [.number(x), 0]]]
        }
        let document: JSON = ["drawing": "D", "nodes": [node("a", "A", 0, ["counts": ["in"]]), node("b", "B", 400)], "edges": [["from": "b", "to": "a"]]]
        @MainActor func applied() throws -> JSON { try run(["apply", "-"], on: editor, input: document.compactText).get() }
        let first = try applied()
        expectEqual(facts("A", in: editor), ["in": 1], first.compactText)
        expectEqual(messages(first), [])
        let again = try applied()
        expectEqual(again["nodes"]?.arrayValue?.map { $0["did"] }, ["unchanged", "unchanged"])
        expectEqual(facts("A", in: editor), ["in": 1])
        let two: JSON = ["drawing": "D", "nodes": [node("a", "A", 0, ["counts": ["in"]]), node("b", "B", 400), node("c", "C", 800)],
                         "edges": [["from": "b", "to": "a", "props": ["counts": ["in"]]], ["from": "c", "to": "a"]]]
        @MainActor func edges() throws -> [JSON?] { try run(["apply", "-"], on: editor, input: two.compactText).get()["edges"]?.arrayValue?.map { $0["did"] } ?? [] }
        expectEqual(try edges(), ["updated", "created"])
        expectEqual(editor.document.shapes.compactMap { $0.kind == Link.kind ? $0[FactsProperty.self]?.members : nil }, [["in": 2]])
        expectEqual(try edges(), ["unchanged", "unchanged"])
        expectEqual(try refused("pen \"P\" counts: [\"in\"]", on: editor).reason, "unknown_attribute")
    },
    test("a document's run says what the late report warns of by the node's key, or the edge's place, a dry run too, and nothing else of the report") {
        let editor = try drawEditor([pens, factsPlugin(), countsPlugin(), recordsPlugin])
        let nodes: [JSON] = [("a", "A", 0), ("b", "B", 400), ("c", "C", 800)].map { (key: String, label: String, x: Double) in
            ["key": .string(key), "kind": "tile", "props": ["label": .string(label)], "place": ["at": [.number(x), 0]]]
        }
        let document: JSON = ["drawing": "D", "nodes": .array(nodes), "edges": [["from": "b", "to": "a"], ["from": "c", "to": "a"]]]
        for options in [["--dry-run"], [], []] {
            let result = try run(["apply", "-"] + options, on: editor, input: document.compactText).get()
            let edges: [JSON] = [0, 1].map {
                ["edge": .number($0), "message": .string("edges[\(Int($0))]: two end here"), "severity": "warning", "attribute": "counts", "hint": "keep one"]
            }
            expectEqual(result["warnings"]?.arrayValue, [["key": "a", "message": "\"a\": two end here", "severity": "warning", "attribute": "counts", "hint": "keep one"]] + edges,
                        result.compactText)
            expectEqual(result["nodes"]?.arrayValue?.first?["links"], nil)
        }
    },
    test("two that write parts of one property each keep the other's, the second time too; two plugins each add members of their own to a row") {
        let editor = try countingEditor([Contributor(id: "tally") { registrar in
            registrar.drawAttribute("tally", writing: FactsProperty.key, schema: ["type": "string"], describes: "a fact for a word") { value, context throws(DrawError) in
                var facts = context.held(FactsProperty.key)?.objectValue ?? [:]
                facts[value.stringValue ?? ""] = .number(Double(linksTo(context.shape, in: context.editor) * 10))
                return DrawAttributeWritten([FactsProperty.key: .object(facts)])
            }
            registrar.drawLateReports(members: ["tens"], applies: { _, _ in true }) { shapes, editor in
                Dictionary(uniqueKeysWithValues: shapes.map { ($0, DrawShapeReport(members: ["tens": .number(Double(linksTo($0, in: editor) * 10))])) })
            }
        }])
        for (script, second) in [("counts: [\"in\"] tally: \"ten\"", "ten"), ("tally: \"more\" counts: [\"in\"]", "more")] {
            let result = try drawn("tile \"\(second)\" \(script)\ntile \"to \(second)\" right of \"\(second)\"\nedge \"to \(second)\" -> \"\(second)\"", on: editor)
            expectEqual(facts(second, in: editor), ["in": 1, second: 10])
            expectEqual(rows(result).first.map { [$0["links"], $0["tens"]] }, [1, 10])
        }
    },
    test("one that writes several properties may have the name of one of them, and stands in its place; it hears what the statement writes to each") {
        var heard: [[JSONValue?]] = []
        let editor = try drawEditor([factsPlugin(), Contributor(id: "both") { registrar in
            registrar.drawAttribute("facts", writing: FactsProperty.key, "label", schema: ["type": "string"], describes: "words") { value, context throws(DrawError) in
                heard.append([context.held("label"), context.before("label"), context.written("label"), context.held(FactsProperty.key)])
                return DrawAttributeWritten([FactsProperty.key: ["said": value], "other": 1])
            }
        }])
        _ = try drawn("tile \"A\"", on: editor)
        let result = try drawn("tile \"A\" facts: \"hello\"", on: editor)
        expectEqual(rows(result).map { $0["did"] }, ["updated"])
        expectEqual(facts("A", in: editor), ["said": "hello"])
        expectEqual(heard.map { $0[0] }, ["A", "A"], "asked twice")
        expectEqual(heard.map { $0[2] }, [nil, nil], "the statement writes none of them itself")
        expectEqual(try run(["kinds"], on: editor).get().arrayValue?.first { $0["kind"] == "tile" }?["attributes"]?["facts"]?.compactText.contains("words"), true)
        expectEqual(rows(try drawn("tile \"A\" facts: \"hello\"", on: editor)).map { $0["did"] }, ["unchanged"])
    },
    test("canvas kinds lists it, with what it takes; a name of the language's or of a property beside it is a registry error") {
        let editor = try countingEditor()
        let kinds = try run(["kinds"], on: editor).get().arrayValue ?? []
        let attributes = kinds.first { $0["kind"] == "tile" }?["attributes"]
        expect(attributes?["counts"]?.compactText.contains("a fact for each word") == true, attributes?.compactText ?? "")
        for name in ["size", "label", "facts", "two words"] {
            var said: String?
            do { _ = try drawEditor([factsPlugin(), countsPlugin(named: name)]) } catch { said = "\(error)" }
            expect(said?.contains("attribute \(name)") == true, "\(name): \(said ?? "no error")")
        }
    },
    test("a shape the run itself makes read-only is written all the same; drawn again it is unchanged, and changed after that it is refused") {
        let sealing = Contributor(id: "sealing") { $0.readOnlyShapes { $0[FactsProperty.self]?.members["sealed"] == true } }
        let editor = try countingEditor([sealing])
        let script = "tile \"A\" facts: {\"sealed\": true} counts: [\"in\"]\ntile \"B\" right of \"A\"\nedge \"B\" -> \"A\""
        _ = try drawn(script, on: editor)
        expectEqual(facts("A", in: editor), ["sealed": true, "in": 1])
        expectEqual(rows(try drawn(script, on: editor)).map { $0["did"] }, ["unchanged", "unchanged", "unchanged"])
        _ = try drawn("tile \"C\" below \"A\"\nedge \"C\" -> \"A\"", on: editor)
        expectEqual(try refused(script, on: editor).reason, "read_only")
        expectEqual(facts("A", in: editor), ["sealed": true, "in": 1])
    },
    test("what is refused only once the run is in the file is said, on its line, and what the statement wrote stays") {
        let editor = try countingEditor()
        let result = try drawn("tile \"A\" counts: [\"lonely\"]\ntile \"B\" right of \"A\"\nedge \"B\" -> \"A\"", on: editor)
        expectEqual(result["warnings"]?.arrayValue, [["line": 1, "message": "\"A\": lonely is for a tile nothing ends at", "severity": "warning", "attribute": "counts",
                                                      "hint": "leave it out"]])
        expectEqual(facts("A", in: editor), ["lonely": 0])
    },
])
