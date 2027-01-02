import AppKit
import Canvas
import CanvasRPC
import CanvasTesting
import DetailPanel
import Foundation
import Mentions
import Selection
import TestKit
import TextEditing
import Titles
import Topology
import Types

// Values that mention shapes: text anywhere in `fieldValues` is mention text in its stored form, so what names a shape there is told of it, a
// copy's mentions are the copies', and everything that reads a value reads the names. Typed in the card and in the panel, by the same `@`
// as a note's words; the rows are StickyNotesTests' (`noteRowMentionTests`).

private func token(_ id: ShapeID, _ label: String) -> String { MentionText([.mention(id, label: label)]).stored }
private func mention(_ id: ShapeID, _ label: String) -> JSONValue { .string(token(id, label)) }

private let a = ShapeID(), b = ShapeID()

private let launchSchema = #"""
{"type": "object", "properties": {
  "owner": {"type": "string"}, "reviewers": {"type": "array", "items": {"type": "string"}}, "budget": {"type": "number"},
  "where": {"type": "object", "properties": {"printed": {"type": "string"}}}, "code": {"type": "string", "maxLength": 12}}, "x-canvas-title": "owner"}
"""#

@MainActor let fieldMentionsTests = Suite("Values that mention shapes", [
    test("the shapes a value names, at any depth, each once it is said, under the name of its field; text with no token in it names none") {
        let values = FieldValues(["owner": mention(a, "Ann"), "reviewers": [mention(a, "Ann"), "Kim", mention(b, "Bea")], "where": ["printed": mention(b, "Bea")],
                                  "note": "@Ann, and nothing"])
        var named: [ShapeID] = []
        values.forEachNamedShape { named.append($0) }
        expectEqual(named, [a, a, b, b])
        var leaves: [String] = []
        values.forEachNamingLeaf { leaves.append(($0 as? CaptionedMentionText)?.caption ?? "none") }
        expectEqual(leaves, ["owner", "reviewers", "reviewers", "printed"])
        expect(!FieldValues(["note": "@Ann", "n": 3, "on": true]).mayMention)
    },
    test("a copy's mentions name what the shapes they named became; any other stays, and so does every value with none") {
        let to = ShapeID(), values = FieldValues(["owner": mention(a, "Ann"), "reviewers": [mention(b, "Bea"), "Kim"], "budget": 3])
        let renamed = values.renamingShapes { $0 == a ? to : nil }
        expectEqual(renamed, FieldValues(["owner": mention(to, "Ann"), "reviewers": [mention(b, "Bea"), "Kim"], "budget": 3]))
    },
    test("read, each mention is @ and a name, the one given or the one it holds; text that only looks like one reads as it was typed") {
        let values = FieldValues(["owner": mention(a, "Ann"), "reviewers": [mention(b, "Bea")], "note": .string(MentionText(plain: "see @[x](shape:1)").stored),
                                  "with": .string("Kim and \(token(b, "Bea"))")])
        expectEqual(values.plain { $0.shape == a ? "Ann Marie" : nil }, FieldValues(["owner": "@Ann Marie", "reviewers": ["@Bea"], "note": "see @[x](shape:1)", "with": "Kim and @Bea"]))
        expectEqual(FieldText.shown(mention(a, "Ann"), as: .text), "@Ann")
        expectEqual(values.name, "see @[x](shape:1) · Kim and @…", "a note called by its values says no other shape's name, as one called by its words")
    },
    test("the line that adds a value: a mention begins it, after a name, a colon or nothing; the colon inside one ends no name, and a formula has none") {
        func read(_ line: String) -> [String] {
            let reading = NewValueLine.read(line)
            return [reading.name, reading.text, reading.isFormula ? "=" : ""]
        }
        let ann = token(a, "Ann")
        expectEqual(read("owner \(ann)"), ["owner", ann, ""])
        expectEqual(read("owner: ask \(ann) first"), ["owner", "ask \(ann) first", ""])
        expectEqual(read("the owner: \(ann)"), ["the owner", ann, ""])
        expectEqual(read(ann), ["", ann, ""])
        expectEqual(read("cost = \(ann).cost"), ["cost", "@Ann.cost", "="])
        expectEqual(read("owner @Ann"), ["owner", "@Ann", ""], "a name mentions nothing, picked yet or not")
        expectEqual(read("owner @"), ["owner", "@", ""])
        expectEqual(read("@Ann"), ["", "@Ann", ""])
        expectEqual(read("ann@example.com"), ["ann@example.com", "", ""], "in a word it is a letter")
        expectEqual(read("rate @ 5"), ["rate @", "5", ""], "and by itself")
        expectEqual(read("owner = @Ann"), ["owner", "@Ann", "="])
        expectEqual(read("= sum(\(MentionText([.mention(ShapeID(), label: "Ann")]).stored).cost)"), ["", "sum(@Ann.cost)", "="], "a formula names shapes in words")
    },
    test("a value is an edge from the shape that holds it, quoted after its field's name, and goes with the value") {
        let editor = try fieldEditor()
        let ann = editor.addInstance("Ann", of: []), id = editor.addInstance("Spring", of: [editor.addType(launchSchema, title: "Launch")], at: CGPoint(x: 600, y: 400))
        @MainActor func mentioners() -> [ShapeID] { editor.topology?.edges(of: ann, .incoming).filter { $0.type == MentionEdge.id }.map(\.source) ?? [] }
        editor.fieldWriter?.set(["printed": .string("by \(token(ann, "Ann"))")], at: FieldPath(field: "where"), of: id)
        expectEqual(mentioners(), [id])
        expectEqual(editor.mentions?.quote(of: id, around: ann), "printed: by @Ann")
        editor.fieldWriter?.remove(at: FieldPath(field: "where"), of: id)
        expectEqual(mentioners(), [])
    },
    test("the title from a field, the check, and what a card says of a list read the names: the one a mention holds where it is kept, the one now where it is shown") {
        let editor = try fieldEditor()
        let ann = editor.addInstance("Ann", of: []), type = editor.addType(launchSchema, title: "Launch"), id = editor.addInstance("", of: [type], at: CGPoint(x: 600, y: 400))
        editor.transact { $0.update(ann) { $0[TitleProperty.self] = "Ann Marie Park" } }
        editor.fieldWriter?.set(mention(ann, "Ann"), at: FieldPath(field: "code"), of: id)
        editor.fieldWriter?.set([mention(ann, "Ann"), "Kim"], at: FieldPath(field: "reviewers"), of: id)
        let record = try require(editor.document[id]), book = try require(editor.fieldBook)
        expectEqual(try require(editor.fieldChecks).check(of: record), .clean, "twelve characters is about what is read, not the token")
        let field = try require(book.fields(of: record).field(named: "reviewers"))
        let value = try require(record[FieldValuesProperty.self]?["reviewers"])
        expectEqual(FieldSummary.of(value, field: field, in: book, types: [type]), .items(["@Ann Marie Park", "Kim"]))
        expectEqual(FieldSummary.of(value, field: field, in: book, types: [type], keepingMentions: true), .items([token(ann, "Ann"), "Kim"]))
    },
    test("an answer keeps the mentions of what it was told, wherever their names still are, and nothing it says makes one") {
        let values: JSONValue = ["a": .string("ask \(token(a, "Ann")) then \(token(b, "Ann Lee"))"), "b": [mention(a, "Ann")]]
        func kept(_ said: JSONValue, _ held: JSONValue?) -> JSONValue { said.keepingMentions(of: held) { _ in nil } }
        expectEqual(kept(.string("ask @Ann then @Ann Lee"), values["a"]), values["a"], "the longer name is not taken for the shorter")
        let shorter: JSONValue = .string(token(b, "Ann Lee") + " alone, @Anna and @Bo")
        expectEqual(kept("@Ann Lee alone, @Anna and @Bo", values["a"]), shorter)
        expectEqual(kept(["@Ann", "Kim"], values["b"]), [mention(a, "Ann"), "Kim"])
        expectEqual(kept("@Ann", nil), "@Ann", "no value said it")
        let twins: JSONValue = [mention(a, "Ann"), mention(b, "Ann")]
        expectEqual(kept(["@Ann", "@Ann", "Bo"], twins), [mention(a, "Ann"), mention(b, "Ann"), "Bo"], "two of one name stay two")
        expectEqual(kept(["y": "@Ann", "z": "ask @Ann"], ["x": mention(a, "Ann"), "y": mention(b, "Ann")]), ["y": mention(b, "Ann"), "z": .string("ask " + token(a, "Ann"))],
                    "a member's own first")
        let lookalike = "see @[x](shape:\(a.rawValue.uuidString))"
        expectEqual(kept(.string(lookalike), nil), .string(MentionText(plain: lookalike).stored), "its characters are characters")
    },
    test("a fill is told the names and leaves the mentions it says again, and the value of a field it doesn't say") {
        let bench = try FillBench()
        let ann = bench.editor.addInstance("Ann", of: []), feature = bench.addFeature(), note = bench.editor.addInstance(of: [feature])
        bench.editor.fieldWriter?.set(.string("sort the mail with \(token(ann, "Ann"))"), at: FieldPath(field: "purpose"), of: note)
        bench.typeWords(note, "also the parcels, already started")
        bench.fillNow(note, answer: #"{"purpose": "sort the mail and the parcels with @Ann", "status": "doing"}"#)
        expect(bench.message.contains("sort the mail with @Ann") && !bench.message.contains("shape:"), bench.message)
        expectEqual(bench.value(note, "purpose"), .string("sort the mail and the parcels with \(token(ann, "Ann"))"))
        expectEqual(bench.value(note, "status"), "doing")
    },
    test("in the panel @ in a value of text lists what can be mentioned, a pick is the value, one step; in a number it is a letter; an undo shows the value it put back") {
        let panel = try TypePanelWindow()
        let editor = panel.editor, type = editor.addType(launchSchema, title: "Launch"), ann = editor.addInstance("Ann", of: [], at: CGPoint(x: 40, y: 700))
        let id = editor.addInstance("", of: [type])
        editor.selection = id
        panel.window.spin { panel.boxes.count >= 3 }
        let owner = try require(panel.boxes.first as? MentionTextView<AnyMentionable>)
        panel.focus(owner)
        panel.window.type("ask @an")
        expectEqual(try require(owner.picker).highlightedCandidate?.id, ann)
        panel.window.pressReturn()
        panel.window.settle()
        expectEqual(editor.fieldWriter?.values(of: id)["owner"], .string("ask \(token(ann, "Ann")) "))
        expect(panel.window.firstResponder === owner, "the same box, with the keyboard")
        editor.undo()
        panel.window.settle()
        expectEqual(editor.fieldWriter?.values(of: id)["owner"], nil)
        expectEqual(owner.string, "")
        let budget = try require(panel.boxes[1] as? MentionTextView<AnyMentionable>)
        panel.focus(budget)
        panel.window.type("@an")
        expect(budget.picker == nil, "a number mentions nothing")
    },
])
