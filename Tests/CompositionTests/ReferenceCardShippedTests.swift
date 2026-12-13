import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Engineering
import Foundation
import Geometry
import LanguageModels
import References
import ShippedTesting
import TestKit

// Several arrows of one shape into one other, through a reference, shipped: they share one.

@MainActor private func emptyEditor() -> CanvasEditor {
    let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
    editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
    return editor
}

/// The references on the board, each with how many arrows run into it.
@MainActor private func references(_ editor: CanvasEditor) -> [(id: ShapeID, props: Reference, frame: CGRect, arrows: Int)] {
    let ends = editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }.compactMap(\.props.end.binding?.shapeID)
    return editor.document.shapes.compactMap { $0.typed(as: Reference.self) }.map { shape in
        (shape.id, shape.props, editor.shapeContext.frame(of: shape.id) ?? .null, ends.filter { $0 == shape.id }.count)
    }
}

private let api = #"""
    table "flags" columns: "id uuid pk\nname text\nis_on boolean"
    table "students" below "flags" (gap: 200) columns: "id uuid pk\nname text"
    api "API" right of "flags" (gap: 900) endpoints: "GET /a\nPOST /a\nPATCH /a\nDELETE /a"
    """#

private func edge(_ row: String, _ table: String = "flags", _ rest: String = "via: reference") -> String {
    #"edge "API"."\#(row)" -> "\#(table)" channel: \#(row.hasPrefix("GET") ? "reads" : "writes") \#(rest)"#
}

@MainActor let referenceCardShippedTests = Suite("References several arrows go into, shipped", [
    test("the arrows of one shape to one far shape go into one reference, in one run or a run each") {
        let edges = [edge("GET /a"), edge("POST /a"), edge("DELETE /a")]
        for runs in [[edges.joined(separator: "\n")], edges] {
            let editor = emptyEditor()
            _ = try drawnInProcess(api, on: editor)
            var said: [JSON?] = []
            for run in runs { said += try drawnInProcess(run, on: editor)["changes"]?.arrayValue?.filter { $0["did"] == "connected" }.map { $0["shared"] } ?? [] }
            expectEqual(said, [nil, true, true], "\(runs.count) runs")
            expectEqual(references(editor).map(\.arrows), [3], "\(runs.count) runs")
            _ = try drawnInProcess(edge("PATCH /a", "students"), on: editor)
            expectEqual(references(editor).map(\.arrows), [3, 1], "another shape has its own")
        }
    },
    test("share: none, a place and another side each give an arrow a reference of its own") {
        for own in ["via: reference share: none", #"via: reference right of "API" (gap: 200) below "API" (gap: 60)"#, "via: reference from: right"] {
            let editor = emptyEditor()
            _ = try drawnInProcess(api, on: editor)
            _ = try drawnInProcess(edge("GET /a", "flags", "via: reference from: left"), on: editor)
            _ = try drawnInProcess(edge("POST /a", "flags", own), on: editor)
            expectEqual(references(editor).map(\.arrows), [1, 1], own)
        }
    },
    test("share: true takes the shape's own reference before a nearer one of another's") {
        let editor = emptyEditor()
        _ = try drawnInProcess(api + #"""

            api "Other" below "API" (gap: 120) endpoints: "GET /b"
            """#, on: editor)
        _ = try drawnInProcess(edge("GET /a", "flags", #"via: reference above "API" (gap: 300)"#), on: editor)
        _ = try drawnInProcess(#"edge "Other"."GET /b" -> "flags" channel: reads via: reference"#, on: editor)
        _ = try drawnInProcess(edge("DELETE /a", "flags", "via: reference share: true"), on: editor)
        expectEqual(references(editor).map(\.arrows), [2, 1])
    },
    test("look: mirror draws what the reference stands for, in the size it takes on the board, and look: pill its name again; a run again changes nothing") {
        let editor = emptyEditor()
        _ = try drawnInProcess(api, on: editor)
        let script = edge("GET /a", "flags", "look: mirror") + "\n" + edge("POST /a", "flags")
        let rows = try drawnInProcess(script, on: editor)["changes"]?.arrayValue ?? []
        expectEqual(rows.compactMap { $0["did"]?.stringValue }, ["created", "connected", "connected"], "through one, with no via:")
        expectEqual(rows.first?["look"], "mirror")
        let card = try require(references(editor).first), flags = try require(editor.document.shapes.first { $0.kind == DatabaseTable.kind })
        expectEqual(card.props.look, .mirror)
        let size = try require(editor.shapeContext.frame(of: flags.id)?.size)
        expectEqual(card.frame, MirrorPlan(pill: card.props.frame, original: size, scale: 1).frame)
        expectEqual(rows.first?["at"]?.arrayValue?.last, [.number(card.frame.width), .number(card.frame.height)], "the whole card")
        let before = editor.file
        _ = try drawnInProcess(script, on: editor)
        expectEqual(editor.file, before)
        _ = try drawnInProcess(edge("GET /a", "flags", "scale: 0.5"), on: editor)
        expectEqual(references(editor).map(\.props.scale), [0.5])
        let pill = try drawnInProcess(edge("POST /a", "flags", "look: pill"), on: editor)["changes"]?.arrayValue?.first
        expectEqual(pill?["did"], "updated")
        expectEqual(pill?["look"], nil)
        expectEqual(references(editor).map(\.frame), references(editor).map(\.props.frame))
        editor.undo()
        editor.undo()
        expectEqual(editor.file, before, "a step each")
    },
    test("a reference whose edge makes a card of it keeps its place where the card has room there, and lands again beside its shape where it hasn't") {
        let editor = emptyEditor()
        _ = try drawnInProcess(api + "\n" + edge("GET /a") + "\n" + edge("PATCH /a", "students"), on: editor)
        let was = references(editor)
        let first = try drawnInProcess(edge("PATCH /a", "students", "look: mirror"), on: editor)["changes"]?.arrayValue?.first
        expectEqual(first?["did"], "updated")
        expectEqual(first?["also"], ["moved"], "in its place it would be over the API")
        let card = references(editor)[1].frame
        expectEqual(card.maxX, was[1].frame.maxX, "in the column")
        expect(card.minY >= was[0].frame.maxY, "\(card)")
        // Dragged to where there is room under it, it stays there.
        editor.transact { $0.translate([was[0].id], by: CGPoint(x: -100, y: -300)) }
        let there = references(editor)[0].props.frame
        let second = try drawnInProcess(edge("GET /a", "flags", "look: mirror"), on: editor)["changes"]?.arrayValue?.first
        expectEqual(second?["did"], "updated")
        expectEqual(second?["also"], nil)
        expectEqual(references(editor)[0].props.frame, there)
    },
    test("look: is refused on an edge drawn straight, and of a kind it isn't") {
        let editor = emptyEditor()
        _ = try drawnInProcess(api + "\n" + edge("GET /a", "flags", "via: none"), on: editor)
        for rest in ["via: none look: mirror", "look: banana", "look: mirror"] {
            expectEqual(try refusedInProcess(edge("GET /a", "flags", rest), on: editor).reason, "invalid_value", rest)
        }
    },
])
