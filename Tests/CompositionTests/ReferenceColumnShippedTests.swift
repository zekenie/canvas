import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Connections
import CoreGraphics
import Draw
import Engineering
import Foundation
import Frames
import Geometry
import LanguageModels
import References
import ShippedTesting
import TestKit
import Titles

// The references `canvas draw` puts beside a shape, shipped: a column on the side what they stand for is on, so no arrow of the
// shape runs through another's reference and no label lies on another, in one run or a run for each edge; in the frame the shape is in
// where they fit, else wholly outside it, which is said once; and each arrow ends on the near side of its own.

@MainActor private func emptyEditor() -> CanvasEditor {
    let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
    editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
    return editor
}

@MainActor private func warnings(_ result: JSON) -> [String] {
    (result["warnings"]?.arrayValue ?? []).compactMap { $0["message"]?.stringValue }
}

/// The references on the board with the arrows that run into each, by id.
@MainActor private func pills(_ editor: CanvasEditor) -> [(record: ShapeRecord<Reference>, rect: CGRect)] {
    editor.document.shapes.compactMap { $0.typed(as: Reference.self) }.map { ($0, editor.shapeContext.frame(of: $0.id) ?? $0.props.frame) }
}

/// Every arrow into a reference ends at its near side, crosses no other reference, and its label is clear of every reference and of
/// every other such arrow's label.
@MainActor private func expectClean(_ editor: CanvasEditor, _ what: String) throws {
    let pills = pills(editor)
    var labels: [CGRect] = []
    for arrow in editor.document.shapes.compactMap({ $0.typed(as: Arrow.self) }) {
        guard let pill = pills.first(where: { [arrow.props.start.binding?.shapeID, arrow.props.end.binding?.shapeID].contains($0.record.id) }) else { continue }
        let geometry = try require(editor.shapeContext.geometry(of: arrow.id))
        let line = editor.registry.connectionLine(of: try require(editor.document[arrow.id]), in: editor.shapeContext)
        for other in pills where other.record.id != pill.record.id {
            expect(!zip(line, line.dropFirst()).contains { a, b in
                (0...8).contains { other.rect.contains(CGPoint(x: a.x + (b.x - a.x) * CGFloat($0) / 8, y: a.y + (b.y - a.y) * CGFloat($0) / 8)) }
            }, "\(what): an arrow runs through the reference at \(other.rect)")
        }
        let end = arrow.props.end.binding?.shapeID == pill.record.id ? line.last : line.first
        let at = try require(end)
        expect(pill.rect.insetBy(dx: -20, dy: -20).contains(at), "\(what): the arrow ends at \(at), off its reference \(pill.rect)")
        if let label = geometry.label {
            expect(!pills.contains { $0.rect.intersects(label) }, "\(what): a label on a reference")
            // Less its padding: at two rows 24 apart, their arrows parted to several references, the labels may touch.
            let read = label.insetBy(dx: 2, dy: 4)
            expect(!labels.contains { $0.intersects(read) }, "\(what): a label on another: \(label) of \(labels)")
            labels.append(read)
        }
    }
}

/// How many columns the references stand in on the side of the board's API that has more: by the edge of each that faces it.
@MainActor private func columns(_ editor: CanvasEditor) throws -> Int {
    let api = try require(editor.document.shapes.first { $0.kind == API.kind }.flatMap { editor.shapeContext.geometry(of: $0.id)?.bounds })
    let rects = pills(editor).map(\.rect)
    expect(rects.allSatisfy { $0.maxX < api.minX || $0.minX > api.maxX }, "beside it: \(rects), \(api)")
    return max(Set(rects.filter { $0.maxX < api.minX }.map(\.maxX)).count, Set(rects.filter { $0.minX > api.maxX }.map(\.minX)).count)
}

private let threeTables = #"""
    api "API" endpoints: "GET /d"
    table "job_assignments" above "API" (gap: 200) columns: "id uuid pk"
    table "jobs" right of "job_assignments" columns: "id uuid pk"
    table "crews" right of "jobs" columns: "id uuid pk"
    """#
private let threeEdges = ["job_assignments", "jobs", "crews"].map { #"edge "API"."GET /d" -> "\#($0)" channel: reads via: reference"# }

/// An API in a frame of `size`, whose three endpoints write two tables far to its left.
private func people(_ size: String) -> String {
    #"""
    table "repositories" columns: "id uuid pk"
    table "goals" below "repositories" (gap: 200) columns: "id uuid pk"
    frame "People" right of "repositories" (gap: 600) size: \#(size)
    api "People API" in "People" endpoints: "POST /repositories\nPATCH /repositories/{id}\nPOST /repositories/{id}/goals"
    """#
}
private let peopleEdges = #"""
    edge "People API"."POST /repositories" -> "repositories" channel: writes via: reference
    edge "People API"."PATCH /repositories/{id}" -> "repositories" channel: writes via: reference
    edge "People API"."POST /repositories/{id}/goals" -> "goals" channel: writes via: reference
    """#

@MainActor let referenceColumnShippedTests = Suite("References in a column beside a shape, shipped", [
    test("three references from one row, in one run or a run each: none is pushed, and no arrow or label is over another's reference") {
        for runs in [[threeEdges.joined(separator: "\n")], threeEdges, threeEdges.reversed(), [threeEdges[0], threeEdges[1...].joined(separator: "\n")]] {
            let editor = emptyEditor()
            _ = try drawnInProcess(threeTables, on: editor)
            for run in runs {
                let result = try drawnInProcess(run, on: editor)
                expectEqual(warnings(result), [], "\(runs.count) runs")
            }
            expectEqual(pills(editor).count, 3)
            try expectClean(editor, "\(runs.count) runs")
            expect(try columns(editor) <= 1, "\(runs.count) runs: one column on a side at most, \(pills(editor).map(\.rect))")
            guard runs.count == 1 else { continue }
            expectEqual(Set(pills(editor).map(\.rect.minX)).count, 1, "one column")
            let first = try require(editor.document.shapes.last { $0.kind == Arrow.kind })
            for arrow in editor.document.shapes where arrow.kind == Arrow.kind {
                let line = try require(editor.shapeContext.geometry(of: arrow.id)).outline
                expect(line.allSatisfy { $0.x <= (pills(editor).first?.rect.minX ?? 0) }, "in by the near side, not over the top: \(line)")
            }
            // Drawn again, nothing moves.
            let before = pills(editor).map(\.rect)
            _ = try drawnInProcess(threeEdges.joined(separator: "\n"), on: editor)
            expectEqual(pills(editor).map(\.rect), before)
            expectEqual(editor.document.shapes.last { $0.kind == Arrow.kind }?.id, first.id)
        }
    },
    test("an endpoint's reference drawn a run each, in any order of the rows: each joins the column on a side, or starts the one on the other, and nothing runs over another") {
        let rows = (1...8).map { "GET /\($0)" }
        for order in [Array(rows.indices), rows.indices.reversed(), [3, 4, 2, 5, 1, 6, 0, 7]] {
            let editor = emptyEditor()
            _ = try drawnInProcess(#"""
                table "a" columns: "id uuid pk"
                table "b" below "a" columns: "id uuid pk"
                api "API" right of "a" (gap: 700) endpoints: "\#(rows.joined(separator: "\\n"))"
                """#, on: editor)
            for row in order { _ = try drawnInProcess(#"edge "API"."\#(rows[row])" -> "\#(row < 4 ? "a" : "b")" channel: reads via: reference"#, on: editor) }
            expect(try columns(editor) <= 1, "\(order): \(pills(editor).map(\.rect))")
            try expectClean(editor, "\(order)")
        }
    },
    test("an API with no room for a column on either side: its references go below it, none under another's arrow") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            table "orders" columns: "id uuid pk"
            table "users" right of "orders" columns: "id uuid pk"
            table "items" right of "users" columns: "id uuid pk"
            api "A" below "orders" (gap: 700) endpoints: "GET /a"
            api "B" right of "A" endpoints: "GET /a\nPOST /a\nGET /b"
            api "C" right of "B" endpoints: "GET /a"
            """#, on: editor)
        _ = try drawnInProcess(#"""
            edge "B"."GET /a" -> "orders" channel: reads via: reference
            edge "B"."POST /a" -> "users" channel: writes via: reference
            edge "B"."GET /b" -> "items" channel: reads via: reference
            """#, on: editor)
        try expectClean(editor, "between two APIs")
    },
    test("one reference of a shape with no room beside it in its frame goes below it there") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            table "t" columns: "id uuid pk"
            frame "F" right of "t" (gap: 600) size: 520x500
            api "A" in "F" endpoints: "GET /a\nGET /b"
            """#, on: editor)
        expectEqual(warnings(try drawnInProcess(#"edge "A"."GET /b" -> "t" channel: reads via: reference"#, on: editor)), [])
        let frame = try require(editor.document.shapes.first { $0.kind == Frame.kind }?.box)
        expect(pills(editor).allSatisfy { frame.contains($0.rect) }, "\(pills(editor).map(\.rect)) in \(frame)")
    },
    test("references of a shape in a frame go in the frame where they fit; where they don't, wholly outside it on the side of what they stand for, said once with the size that holds them, which does") {
        @MainActor func drawn(_ size: String) throws -> (editor: CanvasEditor, warnings: [String], frame: CGRect) {
            let editor = emptyEditor()
            _ = try drawnInProcess(people(size), on: editor)
            let said = warnings(try drawnInProcess(peopleEdges, on: editor))
            try expectClean(editor, size)
            let frame = try require(editor.document.shapes.first { $0.kind == Frame.kind })
            return (editor, said, try require(frame.box))
        }
        let narrow = try drawn("540x260")
        expect(pills(narrow.editor).allSatisfy { $0.rect.maxX < narrow.frame.minX }, "all left of it, where the tables are: \(pills(narrow.editor).map(\.rect)) \(narrow.frame)")
        expectEqual(narrow.warnings.count, 1, "\(narrow.warnings)")
        let said = try require(narrow.warnings.first)
        expect(said.hasPrefix(#"the 2 references from "People API" are outside "People", which has no room for them beside "People API" — frame "People" size: "#), said)
        // The size it names holds them.
        let size = try require(said.components(separatedBy: "size: ").last?.components(separatedBy: ",").first)
        // Done as it says where they are drawn already, they go in.
        let again = ["repositories", "repositories", "goals"].enumerated().map { #"delete edge "People API"."\#(["POST /repositories", "PATCH /repositories/{id}", "POST /repositories/{id}/goals"][$0.offset])" -> "\#($0.element)""# }
        expectEqual(warnings(try drawnInProcess(([#"frame "People" size: \#(size)"#] + again + [peopleEdges]).joined(separator: "\n"), on: narrow.editor)), [])
        let grown = try require(narrow.editor.document.shapes.first { $0.kind == Frame.kind }?.box)
        expect(pills(narrow.editor).allSatisfy { grown.contains($0.rect) }, "\(pills(narrow.editor).map(\.rect)) in \(grown)")
        let wide = try drawn(size)
        expectEqual(wide.warnings, [])
        expect(pills(wide.editor).allSatisfy { wide.frame.contains($0.rect) }, "all in it: \(pills(wide.editor).map(\.rect)) \(wide.frame)")
        // Their container is the frame's, as any shape drawn there.
        let frameID = try require(wide.editor.document.shapes.first { $0.kind == Frame.kind }).id
        expect(wide.editor.document.shapes.filter { $0.kind == Reference.kind }.allSatisfy { $0.container == frameID })
    },
    test("far shapes on both sides: a column on each, each reference on the side its shape is") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            api "C" endpoints: "GET /a\nGET /b\nGET /c\nGET /d"
            table "west" left of "C" (gap: 700) columns: "id uuid pk"
            table "south" below "west" columns: "id uuid pk"
            table "east" right of "C" (gap: 700) columns: "id uuid pk"
            """#, on: editor)
        _ = try drawnInProcess(#"""
            edge "C"."GET /a" -> "west" channel: reads via: reference
            edge "C"."GET /b" -> "east" channel: reads via: reference
            edge "C"."GET /c" -> "south" channel: reads via: reference
            edge "C"."GET /d" -> "east" channel: writes via: reference
            """#, on: editor)
        try expectClean(editor, "both sides")
        let api = try require(editor.document.shapes.first { $0.kind == API.kind }.flatMap { editor.shapeContext.geometry(of: $0.id)?.bounds })
        for (record, rect) in pills(editor) {
            let far = try require(record.props.target.flatMap { editor.shapeContext.geometry(of: $0.id)?.bounds })
            expectEqual(rect.midX < api.midX, far.midX < api.midX, "\(rect) for \(far)")
        }
    },
    test("a row that reads and writes one table, beside another row that does: two arrows into each reference, their labels apart") {
        for share in ["true", nil] {
            let editor = emptyEditor()
            _ = try drawnInProcess(#"""
                api "C" endpoints: "GET /a\nGET /b"
                table "t" right of "C" (gap: 900) columns: "id uuid pk"
                """#, on: editor)
            _ = try drawnInProcess(["GET /a", "GET /b"].map { row in
                #"""
                edge "C"."\#(row)" -> "t" channel: reads via: reference \#(share.map { "share: \($0)" } ?? "")
                edge "C"."\#(row)" -> "t" channel: writes via: reference share: \#(share ?? "\"C\"")
                """#
            }.joined(separator: "\n"), on: editor)
            try expectClean(editor, "share: \(share ?? "\"C\"")")
        }
    },
    test("rows that each reach several shared references: those go where their arrows cross the fewest others, on both sides, with room at a row for all its labels") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            table "workers" columns: "id uuid pk"
            table "assignments" below "workers" columns: "id uuid pk"
            table "members" below "assignments" columns: "id uuid pk"
            api "Dispatch" below "members" (gap: 400) endpoints: "GET /a\nPATCH /b\nPOST /c\nPATCH /d"
            """#, on: editor)
        let edges = ["GET /a", "PATCH /b", "POST /c", "PATCH /d"].flatMap { row in
            ["workers", "assignments", "members"].map { #"edge "Dispatch"."\#(row)" -> "\#($0)" channel: writes via: reference share: true"# }
        }
        _ = try drawnInProcess(edges.joined(separator: "\n"), on: editor)
        expectEqual(pills(editor).count, 3)
        let api = try require(editor.document.shapes.first { $0.kind == API.kind }.flatMap { editor.shapeContext.geometry(of: $0.id)?.bounds })
        expectEqual(pills(editor).filter { $0.rect.midX < api.midX }.count, 1, "one on a side, two on the other")
        try expectClean(editor, "shared by every row")
    },
    test("three keys of one table into one reference each end on it") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"subboard "Far""#, on: editor)
        _ = try drawnInProcess(#"table "people" in "Far" columns: "id uuid pk""#, on: editor)
        _ = try drawnInProcess(#"table "orders" left of "Far" columns: "id uuid pk\nbuyer uuid\nseller uuid\nagent uuid""#, on: editor)
        _ = try drawnInProcess(["buyer", "seller", "agent"].map { #"edge "orders"."\#($0)" -> "people"."id" channel: foreign-key share: true"# }.joined(separator: "\n"), on: editor)
        let pill = try require(pills(editor).first)
        expectEqual(pills(editor).count, 1)
        let arrows = editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }
        expectEqual(arrows.count, 3)
        var ends: Set<CGFloat> = []
        for arrow in arrows {
            let line = try require(editor.shapeContext.geometry(of: arrow.id)).outline
            let end = try require(line.min { $0.x < $1.x })
            expect(pill.rect.insetBy(dx: -1, dy: -1).contains(end), "\(end) is on \(pill.rect)")
            expect(abs(end.y - pill.rect.midY) < pill.rect.height / 2 - 3, "on the flat of its side, not past its round end: \(end) \(pill.rect)")
            ends.insert(end.y)
        }
        expectEqual(ends.count, 3, "each its own place")
    },
    test("a run that deletes rows over the one a reference is drawn from puts it where the row is then, the shape written in the run or not; one deleted and drawn again goes back where it was") {
        let api = #"api "API" endpoints: "GET /a\nGET /b\nGET /c\nGET /d""#, edge = #"edge "API"."GET /d" -> "jobs" channel: reads via: reference"#
        let rows = ["a", "b", "c"].map { #"delete "API"."GET /\#($0)""# }.joined(separator: "\n")
        @MainActor func reference(_ runs: [String]) throws -> CGRect {
            let editor = emptyEditor()
            _ = try drawnInProcess(api + "\n" + #"table "jobs" right of "API" (gap: 700) columns: "id uuid pk""#, on: editor)
            for run in runs { expectEqual(warnings(try drawnInProcess(run, on: editor)), []) }
            return try require(pills(editor).first).rect
        }
        let after = try reference([rows, edge])
        expectEqual(try reference([rows + "\n" + edge]), after, "the API not written")
        expectEqual(try reference([rows + "\n" + #"api "API" endpoints: "GET /d""# + "\n" + edge]), after, "the API written too")
        expectEqual(try reference([rows, edge, #"delete edge "API"."GET /d" -> "jobs""# + "\n" + edge]), after, "drawn again in one run")
    },
    test("one whose edge says where it goes stays there, and the column keeps clear of it") {
        let editor = emptyEditor()
        _ = try drawnInProcess(threeTables, on: editor)
        let result = try drawnInProcess(([threeEdges[0] + #" right of "API" (gap: 120)"#] + threeEdges[1...]).joined(separator: "\n"), on: editor)
        expectEqual(warnings(result), [])
        let api = try require(editor.document.shapes.first { $0.kind == API.kind }.flatMap { editor.shapeContext.geometry(of: $0.id)?.bounds })
        let named = try require(pills(editor).first { $0.record.props.target?.id == editor.document.shapes.first { $0[TitleProperty.self] == "job_assignments" }?.id })
        expectEqual(named.rect.minX, api.maxX + 120)
        let rects = pills(editor).map(\.rect)
        for (index, rect) in rects.enumerated() { expect(!rects[(index + 1)...].contains { $0.intersects(rect) }, "apart: \(rects)") }
        try expectClean(editor, "one placed")
    },
    test("arrows of notes as wholes: where a label has no room at the distance a reference is put, they go farther out, so its words don't wrap onto the next one's") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            sticky-note "Client"
            sticky-note "Server A" right of "Client" (gap: 900)
            sticky-note "Server B" below "Server A"
            sticky-note "Server C" below "Server B"
            """#, on: editor)
        _ = try drawnInProcess(#"""
            edge "Client" -> "Server A" text: "asks for the page" via: reference
            edge "Client" -> "Server B" text: "school_id (API check)" via: reference
            edge "Client" -> "Server C" via: reference
            """#, on: editor)
        try expectClean(editor, "notes")
        let heights = editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }.compactMap { editor.shapeContext.geometry(of: $0.id)?.label?.height }
        expectEqual(heights.count, 2)
        expect(heights.allSatisfy { $0 < 30 }, "one line each: \(heights)")
    },
    test("three endpoints of an API that use one table 1,300 away: one reference, level with their middle, on the table's side, and nothing said but by the rows; nothing moves drawn again") {
        let editor = emptyEditor(), edges = ["GET /a", "POST /a", "DELETE /a"].map { #"edge "API"."\#($0)" -> "jobs" channel: reads"# }.joined(separator: "\n")
        _ = try drawnInProcess(##"""
            api "API" endpoints: "GET /a\nPOST /a\nDELETE /a"
            table "jobs" right of "API" (gap: 1300) columns: "id uuid pk"
            """##, on: editor)
        let result = try drawnInProcess(edges, on: editor)
        expectEqual(warnings(result), [])
        expectEqual(result["changes"]?.arrayValue?.filter { $0["did"] == "connected" }.map { $0["via"] }, ["reference", "reference", "reference"])
        let only = pills(editor)
        expectEqual(only.count, 1)
        let api = try require(editor.document.shapes.first { $0.kind == "api" }?.id), geometry = try require(editor.shapeContext.geometry(of: api))
        let rect = try require(only.first?.rect)
        expect(rect.minX > geometry.bounds.maxX && rect.minX < geometry.bounds.maxX + 500, "\(rect) beside \(geometry.bounds)")
        expect(abs(rect.midY - geometry.bounds.midY) < 60, "\(rect) beside \(geometry.bounds)")
        let before = editor.file
        expectEqual(try drawnInProcess(edges, on: editor)["changes"]?.arrayValue?.map { $0["did"] }, ["unchanged", "unchanged", "unchanged"])
        expectEqual(editor.file, before)
    },
    test("a key to a table 1,300 away, written as an edge or a column, goes into a reference level with its row, the far column kept") {
        for written in [##"""
            table "jobs" columns: "id uuid pk"
            table "runs" right of "jobs" (gap: 1300) columns: "id uuid pk\njob_id uuid → jobs.id"
            """##, ##"""
            table "jobs" columns: "id uuid pk"
            table "runs" right of "jobs" (gap: 1300) columns: "id uuid pk\njob_id uuid"
            edge "runs".job_id -> "jobs".id channel: foreign-key
            """##] {
            let editor = emptyEditor()
            let result = try drawnInProcess(written, on: editor)
            expectEqual(warnings(result), [], written)
            let rect = try require(pills(editor).first?.rect), runs = try require(editor.document.shapes.last { $0.kind == "table" }?.id)
            let geometry = try require(editor.shapeContext.geometry(of: runs))
            expect(rect.maxX < geometry.bounds.minX && rect.maxX > geometry.bounds.minX - 500, "left, where jobs is: \(rect) beside \(geometry.bounds)")
            let row = try require(editor.registry.parts(of: try require(editor.document[runs]))?.first { $0.name == "job_id" }?.id)
            expect(abs(rect.midY - (try require(geometry.parts.frame(row)?.rect)).midY) < 2, "level with its row: \(rect)")
            let rows = try drawnInProcess(#"edge "runs".job_id -> "jobs".id channel: foreign-key"#, on: editor)["changes"]?.arrayValue
            expectEqual(rows?.map { $0["did"] }, ["unchanged"], written)
            expectEqual(rows?.first?["toRow"], "id", written)
        }
    },
    test("a reference beside a line that curves away from its place stands there: what the line is drawn over is kept clear of, not what a straight one would be") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            api "API" endpoints: "GET /a\nGET /b\nGET /c\nGET /d\nGET /e\nGET /f\nGET /g\nGET /h\nGET /i\nGET /j\nGET /k\nGET /l\nGET /m"
            table "near" right of "API" (gap: 850) columns: "id uuid pk\nname text"
            table "ledger" above "API" (gap: 2000) columns: "id uuid pk"
            edge "API"."GET /a" -> "near" channel: reads via: none
            """#, on: editor)
        _ = try drawnInProcess(#"edge "API"."GET /c" -> "ledger" channel: writes"#, on: editor)
        let api = try require(editor.document.shapes.first { $0.kind == API.kind }.flatMap { editor.shapeContext.geometry(of: $0.id)?.bounds })
        let rect = try require(pills(editor).first?.rect)
        expect(rect.minX > api.maxX, "on the side it goes first, under the line as it leaves level: \(rect), \(api)")
        try expectClean(editor, "beside a curve")
    },
    test("the labels of a row's two arrows into one reference are as far apart as a column leaves room for") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            api "API" endpoints: "GET /a"
            table "jobs" right of "API" (gap: 400) columns: "id uuid pk"
            edge "API"."GET /a" -> "jobs" channel: reads look: pill
            edge "API"."GET /a" -> "jobs" channel: writes look: pill
            """#, on: editor)
        let labels = editor.document.shapes.filter { $0.kind == Arrow.kind }.compactMap { editor.shapeContext.geometry(of: $0.id)?.label }
        expectEqual(labels.count, 2)
        expect(abs(abs(labels[0].midY - labels[1].midY) - PlacingStyle.labelBow) < 2, "\(labels)")
    },
    test("references to far tables on both sides of an API, one side taken by its lines, are one column on the other") {
        let editor = emptyEditor()
        _ = try drawnInProcess(##"""
            api "API" endpoints: "GET /a\nPOST /b\nPATCH /c\nDELETE /d\nGET /e"
            table "near" right of "API" (gap: 300) columns: "id uuid pk\nname text"
            table "near2" below "near" columns: "id uuid pk\nname text"
            table "east" right of "near" (gap: 1200) columns: "id uuid pk"
            table "west" left of "API" (gap: 1400) columns: "id uuid pk"
            edge "API"."GET /a" -> "near" channel: reads
            edge "API"."POST /b" -> "east" channel: writes
            edge "API"."DELETE /d" -> "near2" channel: writes
            edge "API"."DELETE /d" -> "west" channel: writes
            """##, on: editor)
        let rects = pills(editor).map(\.rect), api = try require(editor.document.shapes.first { $0.kind == "api" }?.id)
        expectEqual(rects.count, 2)
        expect(rects.allSatisfy { $0.maxX < editor.shapeContext.geometry(of: api)?.bounds.minX ?? 0 }, "left of the API: \(rects)")
        expectEqual(Set(rects.map(\.maxX)).count, 1, "\(rects)")
    },
    test("a far key's reference is on the side the far table is on, but where it would be under the table's other keys, on the other") {
        for (others, isLeft) in [("", true), (#"""

            edge "c".b_id -> "b".id
            edge "c".b2_id -> "b".id
            """#, false)] {
            let editor = emptyEditor()
            let result = try drawnInProcess(##"""
                table "hub" columns: "id uuid pk"
                table "b" right of "hub" (gap: 1300) columns: "id uuid pk\nname text"
                table "c" right of "b" (gap: 300) columns: "id uuid pk\nb_id uuid\nhub_id uuid\nb2_id uuid"
                edge "c".hub_id -> "hub".id
                """## + others, on: editor)
            expectEqual(warnings(result), [], others)
            let pill = try require(pills(editor).first?.rect), c = try require(editor.document.shapes.last { $0.kind == "table" }?.id)
            let bounds = try require(editor.shapeContext.geometry(of: c)?.bounds)
            expectEqual(pill.maxX < bounds.minX, isLeft, "\(pill) beside \(bounds)")
        }
    },
    test("far edges that name the side they leave by stand in a column there, as with via:") {
        for via in ["", " via: reference"] {
            let editor = emptyEditor()
            let result = try drawnInProcess(##"""
                api "API" endpoints: "GET /a\nGET /b\nGET /c"
                table "t1" left of "API" (gap: 1500) columns: "id uuid pk"
                table "t2" below "t1" columns: "id uuid pk"
                table "t3" below "t2" columns: "id uuid pk"
                edge "API"."GET /a" -> "t1" channel: reads from: rightVIA
                edge "API"."GET /b" -> "t2" channel: reads from: rightVIA
                edge "API"."GET /c" -> "t3" channel: reads from: rightVIA
                """##.replacingOccurrences(of: "VIA", with: via), on: editor)
            expectEqual(warnings(result), [], via)
            let rects = pills(editor).map(\.rect), api = try require(editor.document.shapes.first { $0.kind == "api" }?.id)
            expectEqual(Set(rects.map(\.minX)).count, 1, "\(via) \(rects)")
            expect(rects.count == 3 && rects[0].minX > editor.shapeContext.geometry(of: api)?.bounds.maxX ?? .infinity, "\(via) \(rects)")
        }
    },
    test("an edge that says its bend is that line, however far, and goes through no reference") {
        let editor = emptyEditor()
        _ = try drawnInProcess(##"""
            sticky-note "A" text: "a"
            sticky-note "B" right of "A" (gap: 1500) text: "b"
            edge "A" -> "B" bend: 200
            """##, on: editor)
        expectEqual(pills(editor).count, 0)
    },
    test("a frame with no room for a reference the run adds has it outside, unsaid") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            table "repositories" columns: "id uuid pk"
            frame "People" right of "repositories" (gap: 1200) size: 540x260
            api "People API" in "People" endpoints: "POST /repositories"
            """#, on: editor)
        expectEqual(warnings(try drawnInProcess(#"edge "People API"."POST /repositories" -> "repositories" channel: writes"#, on: editor)), [])
        expectEqual(pills(editor).count, 1)
    },
    test("a key more than 300 long that would run over a table goes into a reference level with its row, and over nothing it is a line") {
        func tables(_ middle: String) -> String {
            ##"""
                table "agents" columns: "id uuid pk\nname text"
                \##(middle)
                table "attempts" right of "agents" (gap: 800) columns: "id uuid pk\nagent_id uuid → agents.id"
                """##
        }
        let over = emptyEditor(), clear = emptyEditor()
        expectEqual(warnings(try drawnInProcess(tables(##"table "goals" right of "agents" columns: "id uuid pk\ntitle text\nstatus text""##), on: over)), [])
        let pill = try require(pills(over).first?.rect), attempts = try require(over.document.shapes.last { $0.kind == "table" }?.id)
        let geometry = try require(over.shapeContext.geometry(of: attempts))
        let row = try require(over.registry.parts(of: try require(over.document[attempts]))?.first { $0.name == "agent_id" }?.id)
        expect(abs(pill.midY - (try require(geometry.parts.frame(row)?.rect)).midY) < 2, "level with its row: \(pill)")
        expectEqual(warnings(try drawnInProcess(tables(""), on: clear)), [])
        expectEqual(pills(clear).count, 0)
    },
    test("a frame the script moves takes along the reference beside a table in it, outside the frame as it is") {
        let editor = emptyEditor()
        _ = try drawnInProcess(#"""
            table "repositories" columns: "id uuid pk"
            frame "People" right of "repositories" (gap: 1200) size: 540x260
            api "People API" in "People" endpoints: "POST /repositories"
            edge "People API"."POST /repositories" -> "repositories" channel: writes
            """#, on: editor)
        let before = try require(pills(editor).first?.rect)
        let from = try require(editor.document.shapes.first { $0.kind == "frame" }?.box?.origin)
        let result = try drawnInProcess(#"frame "People" below "repositories" (gap: 1500)"#, on: editor)
        let to = try require(editor.document.shapes.first { $0.kind == "frame" }?.box?.origin)
        expect(to != from)
        expectEqual(pills(editor).map(\.rect), [before.offsetBy(dx: to.x - from.x, dy: to.y - from.y)])
        expectEqual(warnings(result), [])
        expectEqual(result["changes"]?.arrayValue?.map { $0["kind"] }, ["frame", "reference"])
    },
])
