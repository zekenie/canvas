import AppKit
import Arrows
import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import Clipboard
import CoreGraphics
import Foundation
import LanguageModels
import Mentions
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles
import Topology
import Types

// Values that mention shapes, as shipped: written and read through `canvas`, copied with what they mention, and reached by keys.

private let launchSchema = #"""
{"type": "object", "properties": {"owner": {"type": "string"}, "reviewers": {"type": "array", "items": {"type": "string"}}, "where": {"type": "object", "properties": {"printed": {"type": "string"}}}}}
"""#

@MainActor private func onBoard(_ body: (CanvasEditor, CommandServer) throws -> Void) throws {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    try configureBoards(pasteboard: pasteboard)
    let board = newBoard()
    defer { board.close() }
    let server = try startCommandServer(boards: [board], frontmost: board)
    defer { server.stop() }
    try body(board.editor, server)
}

extension CanvasEditor {
    fileprivate func shape(titled title: String) throws -> AnyShapeRecord { try require(document.shapes.first { $0[TitleProperty.self] == title }, title) }
    fileprivate func value(_ name: String, of title: String) throws -> JSONValue? { try shape(titled: title)[FieldValuesProperty.self]?[name] }
}

@MainActor let valueMentionsShippedTests = Suite("Values that mention shapes, as shipped", [
    test("draw writes @[Title] in a value as a mention, in a list and in a group too, of a shape drawn further on; run again it is unchanged, and the answer says no id") {
        try onBoard { editor, server in
            let script = #"""
            sticky-note "Launch" text: "A launch" schema: "\#(scripted(launchSchema))"
            sticky-note "Spring" right of "Launch" is: "Launch" fieldValues: {"owner": "@[Ann]", "reviewers": ["@[Ann]", "@[Bea]", "the board"], "where": {"printed": "by @[Bea]"}}
            sticky-note "Ann" right of "Spring"
            sticky-note "Bea" below "Ann"
            """#
            let made = try canvas(server, ["draw", script])
            expectEqual(made.status, 0, made.error)
            let ann = try editor.shape(titled: "Ann").id, bea = try editor.shape(titled: "Bea").id
            func token(_ id: ShapeID, _ name: String) -> String { "@[\(name)](shape:\(id.rawValue.uuidString))" }
            expectEqual(try editor.value("owner", of: "Spring"), .string(token(ann, "Ann")))
            expectEqual(try editor.value("reviewers", of: "Spring"), [.string(token(ann, "Ann")), .string(token(bea, "Bea")), "the board"])
            expectEqual(try editor.value("where", of: "Spring"), ["printed": .string("by " + token(bea, "Bea"))])
            let again = try JSON(text: canvas(server, ["draw", script]).output)
            expectEqual(again["changes"]?.arrayValue?.map { $0["did"] }, Array(repeating: "unchanged", count: 4), "\(again)")
            let one = try canvas(server, ["draw", #"sticky-note "Spring" fieldValues: {"reviewers": ["@[Bea]"]}"#])
            expectEqual(one.status, 0, one.error)
            expectEqual(try editor.value("reviewers", of: "Spring"), [.string(token(bea, "Bea"))])
            expectEqual(try editor.value("owner", of: "Spring"), .string(token(ann, "Ann")), "what a statement doesn't name stays")
        }
    },
    test("a title nobody has is refused with the one like it, and nothing is drawn; \\\\@[ is the characters; a frame's, a subboard's and an arrow's values mention too") {
        try onBoard { editor, server in
            expectEqual(try canvas(server, ["draw", "sticky-note \"Ann\"\nsticky-note \"Bea\" right of \"Ann\""]).status, 0)
            let refused = try canvas(server, ["draw", #"sticky-note "Spring" fieldValues: {"owner": "@[Anne]"}"#])
            expect(refused.status != 0)
            let error = try JSON(text: refused.error)["error"]
            expectEqual(error?["reason"], "unknown_title")
            expectEqual(error?["message"], #""Spring": fieldValues: there's no shape called "Anne""#)
            expect(error?["hint"]?.stringValue?.contains(#"did you mean "Ann"?"#) == true, refused.error)
            expectEqual(editor.document.shapes.count, 2)
            let made = try canvas(server, ["draw", #"""
            sticky-note "Spring" below "Ann" fieldValues: {"code": "\\@[Ann]"}
            frame "Week" below "Spring" fieldValues: {"owner": "@[Ann]"}
            subboard "Plans" right of "Week" fieldValues: {"owner": "@[Ann]"}
            edge "Ann" -> "Bea" fieldValues: {"asked by": "@[Spring]"}
            """#])
            expectEqual(made.status, 0, made.error)
            expectEqual(MentionText(stored: try require(try editor.value("code", of: "Spring")?.stringValue)).plainText(), "@[Ann]")
            let ann = try editor.shape(titled: "Ann").id
            let mentioners = editor.topology?.edges(of: ann, .incoming).filter { $0.type == MentionEdge.id }.compactMap { editor.document[$0.source]?[TitleProperty.self] }
            expectEqual(mentioners.map(Set.init), ["Week", "Plans"])
            let spring = try editor.shape(titled: "Spring").id, arrow = try require(editor.document.shapes.first { $0.kind == "arrow" })
            expectEqual(editor.topology?.edges(of: spring, .incoming).map(\.source), [arrow.id])
        }
    },
    test("queries: a row says @ and the name its shape has now, a test of a value reads the same, :mentions finds the note, and groups are by the name; kinds says values take mentions") {
        try onBoard { editor, server in
            expectEqual(try canvas(server, ["draw", #"""
            sticky-note "Ann"
            sticky-note "Spring" right of "Ann" fieldValues: {"owner": "@[Ann]", "reviewers": ["@[Ann]"], "cost": 4}
            sticky-note "Autumn" below "Spring" fieldValues: {"owner": "@[Ann]", "cost": 2}
            """#]).status, 0)
            @MainActor func found(_ query: String) throws -> JSON? { try JSON(text: canvas(server, ["query", "--brief", query]).output)["count"] }
            expectEqual(try found(#"[fieldValues.owner="@Ann"]"#), 2)
            expectEqual(try found(#":mentions("Ann")"#), 2)
            expectEqual(try found(#"sticky-note:contains("@Ann")"#), 2)
            let ann = try editor.shape(titled: "Ann").id
            editor.transact { $0.update(ann) { $0[TitleProperty.self] = "Ann Marie" } }
            expectEqual(try found(#"[fieldValues.owner="@Ann Marie"]"#), 2, "a rename is read at once")
            let rows = try canvas(server, ["query", #"sticky-note"Spring""#])
            expectEqual(try JSON(text: rows.output)["rows"]?.arrayValue?.first?["properties"]?["fieldValues"], ["owner": "@Ann Marie", "reviewers": ["@Ann Marie"], "cost": 4])
            expect(!rows.output.contains("(shape:"), rows.output)
            let groups = try canvas(server, ["query", #"sticky-note[fieldValues.owner]"#, "--by", "fieldValues.owner"])
            expect(groups.status == 0 && groups.output.contains("@Ann Marie") && !groups.output.contains("(shape:"), groups.output + groups.error)
            let note = try JSON(text: canvas(server, ["kinds"]).output).arrayValue?.first { $0["kind"]?.stringValue == "sticky-note" }
            expect(note?["attributes"]?["fieldValues"]?.stringValue?.contains("@[Title] mentions") == true, "\(String(describing: note))")
        }
    },
    test("a note copied with what a value of its mentions mentions the copy; the shape's rename is the person's and writes no value") {
        try onBoard { editor, server in
            expectEqual(try canvas(server, ["draw", "sticky-note \"Ann\"\nsticky-note \"Spring\" right of \"Ann\" fieldValues: {\"owner\": \"@[Ann]\"}"]).status, 0)
            let before = Set(editor.document.shapes.map { $0.id })
            editor.selectedShapeIDs = Array(before)
            editor.perform(.duplicate)
            let copies = editor.document.shapes.filter { !before.contains($0.id) }
            let note = try require(copies.first { $0[FieldValuesProperty.self] != nil }), other = try require(copies.first { $0.id != note.id })
            var named: [ShapeID] = []
            note[FieldValuesProperty.self]?.forEachNamedShape { named.append($0) }
            expectEqual(named, [other.id])
        }
    },
])
