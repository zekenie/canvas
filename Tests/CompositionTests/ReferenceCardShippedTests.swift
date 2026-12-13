import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Engineering
import Foundation
import Frames
import Geometry
import LanguageModels
import References
import ShippedTesting
import TestKit
import Titles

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
        // Dragged to where there is room under it, and for its arrow, it stays there.
        editor.transact { $0.translate([was[0].id], by: CGPoint(x: -300, y: -300)) }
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
    test("a reference two arrows go into is a card, one that one goes into a pill: the most arrows' card level with its rows, the rest over and under it") {
        let editor = emptyEditor()
        _ = try drawnInProcess(api, on: editor)
        let script = [edge("GET /a", "students"), edge("POST /a"), edge("PATCH /a"), edge("DELETE /a")].joined(separator: "\n")
        let rows = try drawnInProcess(script, on: editor)["changes"]?.arrayValue ?? []
        expectEqual(rows.filter { $0["did"] == "created" }.map { $0["look"] }, [nil, "mirror"])
        let drawn = references(editor)
        expectEqual(drawn.map(\.props.look), [.pill, .mirror])
        let (pill, card) = (drawn[0].frame, drawn[1].frame)
        expect(pill.maxY <= card.minY, "\(pill) over \(card)")
        for arrow in editor.document.shapes.compactMap({ $0.typed(as: Arrow.self) }) where arrow.props.end.binding?.shapeID == drawn[1].id {
            let line = try require(editor.shapeContext.geometry(of: arrow.id)?.outline), from = try require(line.first), to = try require(line.last)
            expect(abs(from.y - to.y) < 12, "\(from) to \(to)")
        }
        let before = editor.file
        _ = try drawnInProcess(script, on: editor)
        expectEqual(editor.file, before)
        let kept = emptyEditor()
        _ = try drawnInProcess(api + "\n" + edge("GET /a", "flags", "via: reference look: pill") + "\n" + edge("POST /a"), on: kept)
        expectEqual(references(kept).map(\.props.look), [.pill], "look: pill")
        _ = try drawnInProcess(edge("PATCH /a"), on: kept)
        expectEqual(references(kept).map(\.props.look), [.pill], "two ran into it already: somebody's pill")
    },
    test("the second arrow into a pill makes a card of it, and an arrow deleted leaves it one") {
        let editor = emptyEditor()
        _ = try drawnInProcess(api + "\n" + edge("GET /a"), on: editor)
        expectEqual(references(editor).map(\.props.look), [.pill])
        let before = editor.file
        let rows = try drawnInProcess(edge("POST /a"), on: editor)["changes"]?.arrayValue ?? []
        expectEqual(rows.compactMap { $0["did"]?.stringValue }, ["updated", "connected"])
        expectEqual(rows.first?["also"], ["moved"])
        expectEqual(references(editor).map(\.props.look), [.mirror])
        editor.undo()
        expectEqual(editor.file, before)
        editor.redo()
        _ = try drawnInProcess(#"delete edge "API"."POST /a" -> "flags""#, on: editor)
        expectEqual(references(editor).map(\.props.look), [.mirror])
    },
    test("a pill with no room to be a card where it stands is one where there is room, though another's pill is on the other side: an edge a run piles up no arrows") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            table "jobs" columns: "id uuid pk\ncrew uuid\nname text"
            table "crews" below "jobs" (gap: 150) columns: "id uuid pk\nlead uuid"
            table "sites" right of "jobs" (gap: 350) columns: "id uuid pk\nname text\nkind text"
            api "API" right of "sites" (gap: 350) endpoints: "GET /a\nPOST /a\nPATCH /a\nDELETE /a\nGET /b\nPOST /b"
            """#, on: editor)
        var warned: [JSON] = []
        for edge in [edge("PATCH /a", "jobs", ""), edge("PATCH /a", "crews", ""), edge("GET /b", "jobs", "")] {
            warned = try drawnInProcess(edge, on: editor)["warnings"]?.arrayValue ?? []
        }
        let drawn = references(editor)
        expectEqual(drawn.map(\.props.look), [.mirror, .pill])
        expectEqual(drawn.map(\.arrows), [2, 1])
        expectEqual(warned, [], "its arrows run over nothing")
        let solid = editor.document.shapes.filter { $0.kind != Arrow.kind && $0.id != drawn[0].id }.compactMap { editor.shapeContext.geometry(of: $0.id)?.bounds }
        expect(!solid.contains(where: drawn[0].frame.intersects), "\(drawn[0].frame)")
    },
    test("a card goes on the side its shape's own calls don't run, in one run and over two") {
        let calls = #"edge "API"."GET /a" -> "API"."DELETE /a" channel: calls"#
        for runs in [[calls + "\n" + edge("POST /a") + "\n" + edge("PATCH /a")], [calls, edge("POST /a") + "\n" + edge("PATCH /a")]] {
            let editor = emptyEditor()
            _ = try drawnInProcess(#"""
                api "API" endpoints: "GET /a\nPOST /a\nPATCH /a\nDELETE /a"
                table "flags" right of "API" (gap: 600) columns: "id uuid pk\nname text"
                """#, on: editor)
            for run in runs { _ = try drawnInProcess(run, on: editor) }
            let api = try require(editor.document.shapes.first { $0.kind == API.kind }.flatMap { editor.shapeContext.frame(of: $0.id) })
            let loop = try require(editor.document.shapes.first { $0.typed(as: Arrow.self)?.props.end.binding?.shapeID == $0.typed(as: Arrow.self)?.props.start.binding?.shapeID && $0.kind == Arrow.kind })
            expect((editor.shapeContext.geometry(of: loop.id)?.bounds.maxX ?? 0) > api.maxX, "its call runs on the right")
            expectEqual(references(editor).map(\.props.look), [.mirror])
            expect(references(editor)[0].frame.maxX < api.minX, "\(references(editor)[0].frame) left of \(api)")
        }
    },
    test("with no room for a card its reference is a pill, where it would be: between two tables, in a frame that holds only that, where its edge puts it") {
        let edges = edge("GET /a") + "\n" + edge("POST /a")
        let between = #"""
            table "flags" columns: "id uuid pk\na text\nb text\nc text"
            api "API" below "flags" (gap: 1100) endpoints: "GET /a\nPOST /a"
            table "l" left of "API" (gap: 200) columns: "id uuid pk\na text\nb text\nc text"
            table "r" right of "API" (gap: 200) columns: "id uuid pk\na text\nb text\nc text"
            """#
        let framed = #"""
            table "flags" columns: "id uuid pk\na text\nb text\nc text"
            frame "F" below "flags" (gap: 1100) size: 800x260
            api "API" in "F" endpoints: "GET /a\nPOST /a"
            """#
        let beside = between + "\n" + edge("GET /a", "flags", #"via: reference right of "API" (gap: 60) level with "API""#) + "\n" + edge("POST /a")
        for (script, then) in [(between, edges), (framed, edges), (beside, "")] {
            let editor = emptyEditor()
            let first = try drawnInProcess(script, on: editor)
            let result = then.isEmpty ? first : try drawnInProcess(then, on: editor)
            expectEqual(references(editor).map(\.props.look), [.pill], script)
            expectEqual(result["warnings"]?.arrayValue ?? [], [], script)
        }
        // With room in the frame it goes there, as much lower as its top takes.
        let editor = emptyEditor()
        _ = try drawnInProcess(framed.replacingOccurrences(of: "800x260", with: "940x300") + "\n" + edges, on: editor)
        let frame = try require(editor.document.shapes.first { $0.kind == Frame.kind }?.box), card = try require(references(editor).first)
        expectEqual(card.props.look, .mirror)
        expect(frame.contains(card.frame), "\(card.frame) in \(frame)")
    },
    test("a pill whose card has no room is as it was, but where the run put something on it: then it lands as a pill elsewhere") {
        let between = #"""
            table "flags" columns: "id uuid pk\na text\nb text\nc text"
            api "API" below "flags" (gap: 1100) endpoints: "GET /a\nPOST /a"
            table "l" left of "API" (gap: 330) columns: "id uuid pk\na text\nb text\nc text"
            table "r" right of "API" (gap: 330) columns: "id uuid pk\na text\nb text\nc text"
            """# + "\n" + edge("GET /a")
        let editor = emptyEditor()
        _ = try drawnInProcess(between, on: editor)
        let was = references(editor)[0]
        _ = try drawnInProcess(edge("POST /a"), on: editor)
        expectEqual(references(editor).map(\.arrows), [2])
        expectEqual(references(editor).map(\.props), [was.props], "as it was")
        editor.undo()
        // Two notes far off say where the third goes, which can only be on the pill.
        _ = try drawnInProcess(#"""
            sticky-note "X" above "flags" (gap: 300) size: 100x100
            sticky-note "Y" left of "l" (gap: 600) size: 100x100
            """#, on: editor)
        let notes = editor.document.shapes.filter { ["X", "Y"].contains(editor.registry.title(of: $0)) }
        editor.transact { transaction in
            for (note, at) in zip(notes, [CGPoint(x: was.frame.minX, y: notes[0].box!.minY), CGPoint(x: notes[1].box!.minX, y: was.frame.minY)]) {
                transaction.translate([note.id], by: CGPoint(x: at.x - note.box!.minX, y: at.y - note.box!.minY))
            }
        }
        _ = try drawnInProcess(edge("POST /a") + "\n" + #"sticky-note "N" left level with "X" top level with "Y" size: 90x100"#, on: editor)
        let note = try require(editor.document.shapes.first { editor.registry.title(of: $0) == "N" }?.box)
        expectEqual(note.origin, was.frame.origin)
        expectEqual(references(editor).map(\.arrows), [2])
        expectEqual(references(editor).map(\.props.look), [.pill])
        expect(!references(editor)[0].frame.intersects(note), "\(references(editor)[0].frame) clear of \(note)")
    },
    test("a pill that goes along with its shape and is a card there has room for the whole of it") {
        let editor = emptyEditor()
        _ = try drawnInProcess(api + "\n" + edge("GET /a", "flags", "via: reference from: right") + "\n" + #"sticky-note "Wall" right of "API" (gap: 1400)"#, on: editor)
        expect(references(editor)[0].frame.minX > 0)
        _ = try drawnInProcess(#"api "API" left of "Wall" (gap: 260)"# + "\n" + edge("POST /a"), on: editor)
        let card = references(editor)[0], wall = try require(editor.document.shapes.first { editor.registry.title(of: $0) == "Wall" }?.box)
        expectEqual(card.arrows, 2)
        expectEqual(card.props.look, .mirror)
        expect(!card.frame.intersects(wall), "\(card.frame) clear of \(wall)")
    },
    test("a pill a shape of the run was pushed past stays there, and a run again changes nothing") {
        let editor = emptyEditor()
        _ = try drawnInProcess(api + "\n" + edge("GET /a", "flags", "via: reference from: right"), on: editor)
        let was = references(editor)[0].props
        let script = #"sticky-note "Beside" right of "API" (gap: 130)"# + "\n" + edge("POST /a")
        _ = try drawnInProcess(script, on: editor)
        expectEqual(references(editor).map(\.props), [was])
        let drawn = editor.file
        _ = try drawnInProcess(script, on: editor)
        expectEqual(editor.file, drawn)
    },
    test("a card that grows with what it stands for lands again where it would lie over something, and stays where it wouldn't") {
        let editor = emptyEditor()
        _ = try drawnInProcess(api + "\n" + ["GET /a", "POST /a"].map { edge($0) }.joined(separator: "\n") + "\n"
            + ["PATCH /a", "DELETE /a"].map { edge($0, "students") }.joined(separator: "\n"), on: editor)
        let was = references(editor).map(\.frame)
        expectEqual(references(editor).map(\.props.look), [.mirror, .mirror])
        // The lower of the two has nothing under it.
        _ = try drawnInProcess(#"table "students" columns: "id uuid pk\nname text\na text\nb text\nc text""#, on: editor)
        expectEqual(references(editor).map(\.frame.origin), was.map(\.origin))
        let before = editor.file
        let script = #"table "flags" columns: "id uuid pk\nname text\nis_on boolean\na text\nb text\nc text""#
        let rows = try drawnInProcess(script, on: editor)["changes"]?.arrayValue ?? []
        expectEqual(rows.map { [$0["kind"], $0["did"]] }, [["table", "updated"], ["reference", "moved"]])
        let now = references(editor)
        expectEqual(now[1].frame.origin, was[1].origin)
        expect(now[0].frame.height > was[0].height && !now[0].frame.intersects(now[1].frame), "\(now.map(\.frame))")
        let drawn = editor.file
        _ = try drawnInProcess(script, on: editor)
        expectEqual(editor.file, drawn)
        editor.undo()
        expectEqual(editor.file, before, "one step")
    },
    test("a shape moved takes its card along, and one put where a card stands is kept clear of the whole of it") {
        let editor = emptyEditor()
        _ = try drawnInProcess(api + "\n" + edge("GET /a") + "\n" + edge("POST /a"), on: editor)
        @MainActor func box(_ kind: ShapeKind, _ title: String) throws -> CGRect {
            let shape = try require(editor.document.shapes.first { $0.kind == kind && editor.registry.title(of: $0) == title })
            return try require(editor.shapeContext.frame(of: shape.id))
        }
        let was = references(editor)[0].frame, from = try box(API.kind, "API")
        _ = try drawnInProcess(#"api "API" right of "flags" (gap: 1100)"#, on: editor)
        let now = references(editor)[0].frame, to = try box(API.kind, "API")
        expectEqual(now.minX - was.minX, to.minX - from.minX)
        expectEqual(now.size, was.size)
        _ = try drawnInProcess(#"table "new" left of "API" (gap: 100) columns: "id uuid pk""#, on: editor)
        expect(!(try box(DatabaseTable.kind, "new")).intersects(references(editor)[0].frame))
    },
    test("three arrows from rows of one shape to another near it go through a card, the board's own with them; two, and lines a script or a person keeps, stay lines") {
        // The table is over the API, so the lines bend away to it.
        let near = api.replacingOccurrences(of: #"right of "flags" (gap: 900)"#, with: #"right of "flags" (gap: 120) below "flags" (gap: 60)"#)
            .replacingOccurrences(of: #"below "flags" (gap: 200)"#, with: #"left of "flags" (gap: 900)"#)
        let edges = ["GET /a", "POST /a", "PATCH /a"].map { edge($0, "flags", "") }
        for runs in [[edges.joined(separator: "\n")], edges] {
            let editor = emptyEditor()
            _ = try drawnInProcess(near, on: editor)
            for run in runs.dropLast() { _ = try drawnInProcess(run, on: editor) }
            expectEqual(references(editor).map(\.arrows), [], "two stay lines")
            let before = editor.file
            let rows = try drawnInProcess(runs[runs.count - 1], on: editor)["changes"]?.arrayValue ?? []
            expectEqual(rows.compactMap { $0["did"]?.stringValue }, runs.count == 1 ? ["created", "connected", "connected", "connected"] : ["created", "connected", "reconnected", "reconnected"])
            expectEqual(references(editor).map(\.arrows), [3])
            expectEqual(references(editor).map(\.props.look), [.mirror])
            let drawn = editor.file
            _ = try drawnInProcess(edges.joined(separator: "\n"), on: editor)
            expectEqual(editor.file, drawn, "said again")
            editor.undo()
            expectEqual(editor.file, before, "one step")
        }
        let kept = [edges[0] + "via: none", edges[1], edges[2]].joined(separator: "\n")
        for script in [kept, kept.replacingOccurrences(of: "via: none", with: "bend: 40")] {
            let editor = emptyEditor()
            _ = try drawnInProcess(near + "\n" + script, on: editor)
            expectEqual(references(editor).map(\.arrows), [], script)
        }
        // One that a later run says is a line is one, whatever else it adds; and one that is drawn beside the card stays beside it.
        let said = emptyEditor()
        _ = try drawnInProcess(near + "\n" + edges[0] + "\n" + edges[1], on: said)
        _ = try drawnInProcess(edges[0] + "via: none\n" + edges[2], on: said)
        expectEqual(references(said).map(\.arrows), [])
        _ = try drawnInProcess(edges[1] + #"text: "all of it""# + "\n" + edge("DELETE /a", "flags", "via: none"), on: said)
        expectEqual(references(said).map(\.arrows), [])
        let beside = emptyEditor()
        _ = try drawnInProcess(near + "\n" + edges.joined(separator: "\n") + "\n" + edge("DELETE /a", "flags", "via: none"), on: beside)
        _ = try drawnInProcess(#"delete edge "API"."GET /a" -> "flags""#, on: beside)
        _ = try drawnInProcess(edges[0], on: beside)
        expectEqual(references(beside).map(\.arrows), [3])
        // One that the run restates has one row, its statement's, with all it says.
        let restated = emptyEditor()
        _ = try drawnInProcess(near + "\n" + edges[0] + "\n" + edges[1], on: restated)
        let rows = try drawnInProcess([edges[0] + #"text: "all of it""#, edges[1], edges[2]].joined(separator: "\n"), on: restated)["changes"]?.arrayValue ?? []
        expectEqual(rows.filter { $0["kind"] == "arrow" }.map { [$0["line"], $0["did"], $0["via"]] }, [[1, "reconnected", "reference"], [2, "reconnected", "reference"], [3, "connected", "reference"]])
        expectEqual(restated.document.shapes.filter { $0.kind == Arrow.kind }.compactMap { $0.propertiesJSON?["text"]?.stringValue }.filter { !$0.isEmpty }, ["all of it"])
        // A line a person bent stays as they left it, and counts for nothing: the others go once they are three themselves.
        let editor = emptyEditor()
        _ = try drawnInProcess(near + "\n" + edges[0] + "\n" + edges[1], on: editor)
        let bent = try require(editor.document.shapes.first { $0.kind == Arrow.kind })
        editor.transact { $0.update(bent.id, as: Arrow.self) { $0.props.bend = 40 } }
        _ = try drawnInProcess(edges[2], on: editor)
        expectEqual(references(editor).map(\.arrows), [])
        _ = try drawnInProcess(edge("DELETE /a", "flags", ""), on: editor)
        expectEqual(references(editor).map(\.arrows), [3])
        expectEqual(editor.document[bent.id]?.typed(as: Arrow.self)?.props.bend, 40)
    },
    test("a crowd of lines stays lines where the far shape is level beside its rows already, and where a card has no room") {
        let level = api.replacingOccurrences(of: "900", with: "300")
        let shut = #"""
            table "flags" columns: "id uuid pk\na text\nb text\nc text"
            api "API" below "flags" (gap: 200) endpoints: "GET /a\nPOST /a\nPATCH /a"
            table "l" left of "API" (gap: 200) columns: "id uuid pk\na text\nb text\nc text"
            table "r" right of "API" (gap: 200) columns: "id uuid pk\na text\nb text\nc text"
            """#
        for script in [level, shut] {
            let editor = emptyEditor()
            _ = try drawnInProcess(script, on: editor)
            let result = try drawnInProcess(["GET /a", "POST /a", "PATCH /a"].map { edge($0, "flags", "") }.joined(separator: "\n"), on: editor)
            expectEqual(result["changes"]?.arrayValue?.compactMap { $0["did"]?.stringValue }, ["connected", "connected", "connected"], script)
            expectEqual(references(editor).map(\.arrows), [], script)
        }
    },
    test("a pill beside a card its shape's lines leave one side to goes in the card's column, not under the lines on the other") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            table "flags" columns: "id uuid pk\nname text"
            table "messages" above "flags" (gap: 80) columns: "id uuid pk\nname text"
            table "schools" left of "messages" (gap: 2400) columns: "id uuid pk"
            api "API" left of "flags" (gap: 300) below "flags" (gap: 100) endpoints: "GET /a\nPOST /a\nPATCH /a\nDELETE /a\nGET /b"
            """#, on: editor)
        _ = try drawnInProcess([edge("GET /a", "schools", ""), edge("GET /a", "messages", ""), edge("POST /a", "messages", ""), edge("GET /b", "messages", ""),
                                edge("PATCH /a", "flags", ""), edge("DELETE /a", "flags", "")].joined(separator: "\n"), on: editor)
        let drawn = references(editor), api = try require(editor.document.shapes.first { $0.kind == API.kind }.flatMap { editor.shapeContext.frame(of: $0.id) })
        expectEqual(drawn.map(\.props.look).sorted { $0.rawValue < $1.rawValue }, [.mirror, .pill])
        for one in drawn { expect(one.frame.maxX < api.minX, "\(one.frame) left of \(api)") }
    },
])
