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
])
