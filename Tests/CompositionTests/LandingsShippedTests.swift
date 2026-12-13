import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import CoreGraphics
import Engineering
import Geometry
import LanguageModels
import ShippedTesting
import StickyNotes
import TestKit
import Titles

// Where arrows from several rows come in at one shape, shipped: each at a place of its own down its side, in the order they
// leave, whatever the shape's kind and however many shapes they come from, none across another and none at a row another line
// ends at; worked out, never stored, so it follows what's moved.

@MainActor private func board(_ script: String) throws -> CanvasEditor {
    let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
    editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
    _ = try drawnInProcess(script, on: editor)
    return editor
}

@MainActor private func shape(_ editor: CanvasEditor, _ title: String) throws -> AnyShapeRecord {
    try require(editor.document.shapes.first { $0[TitleProperty.self] == title }, title)
}

/// The arrows that end at the shape titled `title`, as they're drawn, in the order they were drawn on.
@MainActor private func arrows(_ editor: CanvasEditor, into title: String) throws -> [ArrowGeometry] {
    let id = try shape(editor, title).id
    return try editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }.filter { $0.props.end.binding?.shapeID == id }
        .map { try require(editor.arrowGeometry(of: $0.id)) }
}

/// Whether two lines cross, read along what each is drawn as.
private func cross(_ a: ArrowGeometry, _ b: ArrowGeometry) -> Bool {
    guard let a = a.levelBody?.flattened(), let b = b.levelBody?.flattened() else { return true }
    func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
    return zip(a, a.dropFirst()).contains { p, q in
        zip(b, b.dropFirst()).contains { r, s in side(p, q, r) * side(p, q, s) < 0 && side(r, s, p) * side(r, s, q) < 0 }
    }
}

@MainActor private func expectApart(_ lines: [ArrowGeometry], _ what: String) {
    let ends = lines.map(\.end.y).sorted()
    expect(zip(ends, ends.dropFirst()).allSatisfy { $1 - $0 >= 15 }, "\(what): each at a place of its own: \(ends)")
    for (index, line) in lines.enumerated() {
        for other in lines[(index + 1)...] { expect(!cross(line, other), "\(what): no line across another") }
    }
}

private let endpoints = #"endpoints: "GET /a\nPOST /b\nPUT /c\nDELETE /d""#

@MainActor let landingsShippedTests = Suite("Arrows into one shape, shipped", [
    test("four endpoints into one table, note and frame: each comes in at a place of its own, in their order, whatever the kind, and the pills stay at their rows") {
        let into = ["table": #"columns: "id uuid pk\na int\nb int\nc int\nd int""#, "sticky-note": #"text: "words" size: 200x200"#, "frame": "size: 300x300"]
        for (kind, rest) in into.sorted(by: { $0.key < $1.key }) {
            let channel = kind == "table" ? "writes" : "none"
            let editor = try board(#"""
                api "A" \#(endpoints)
                \#(kind) "Into" right of "A" (gap: 300) \#(rest)
                edge "A"."GET /a" -> "Into" channel: \#(channel)
                edge "A"."POST /b" -> "Into" channel: \#(channel)
                edge "A"."PUT /c" -> "Into" channel: \#(channel)
                edge "A"."DELETE /d" -> "Into" channel: \#(channel)
                """#)
            let lines = try arrows(editor, into: "Into")
            expectApart(lines, kind)
            expectEqual(lines.map(\.end.y), lines.map(\.end.y).sorted(), "\(kind): in the order they leave")
            let pills = editor.document.shapes.filter { $0.kind == Arrow.kind }.compactMap { editor.arrowLabelFrame(of: $0.id)?.midY }
            expectEqual(pills.count, kind == "table" ? 4 : 0)
            for y in pills { expect(lines.contains { abs($0.start.y - y) < 1 }, "a pill level with its row") }
        }
    },
    test("two APIs into one table keyed on the same side: their lines are placed together, and the key keeps its row") {
        let editor = try board(#"""
            table "people" columns: "id uuid pk"
            table "orders" right of "people" (gap: 900) columns: "id uuid pk\nperson_id uuid → people.id\nb int\nc int\nd int\ne int\nf int"
            api "A" right of "people" (gap: 200) above "orders" (gap: 40) \#(endpoints)
            api "B" below "A" (gap: 200) \#(endpoints)
            edge "A"."GET /a" -> "orders" channel: reads
            edge "A"."POST /b" -> "orders" channel: writes
            edge "B"."GET /a" -> "orders" channel: reads
            edge "B"."POST /b" -> "orders" channel: writes
            """#)
        let lines = try arrows(editor, into: "orders")
        expectEqual(lines.count, 4)
        expectApart(lines, "two APIs")
        let people = try shape(editor, "people").id
        let key = try require(editor.document.shapes.compactMap { $0.typed(as: Arrow.self) }.first { $0.props.end.binding?.shapeID == people })
        let row = try require(editor.arrowGeometry(of: key.id)?.start.y)
        expect(lines.allSatisfy { abs($0.end.y - row) >= 15 }, "none on the key's row \(row): \(lines.map(\.end.y))")
    },
    test("no line crosses another, at a table beside, below or above the API: one row's reads and writes alone, or with others', which turn together or go round those inside them") {
        let pair = [#"edge "A"."PUT /c" -> "T" channel: reads"#, #"edge "A"."PUT /c" -> "T" channel: writes"#]
        let more = [#"edge "A"."GET /a" -> "T" channel: reads"#, #"edge "A"."POST /b" -> "T" channel: writes"#]
        for place in [#"right of "A" (gap: 300) below "A" top (gap: 160)"#, #"left of "A" (gap: 300)"#, #"below "A" (gap: 200)"#, #"above "A" (gap: 200)"#] {
            for edges in [pair, pair + more] {
                let editor = try board(([#"api "A" \#(endpoints)"#, #"table "T" \#(place) columns: "id uuid pk\na int\nb int\nc int\nd int""#] + edges.map { $0 + " via: none" }).joined(separator: "\n"))
                let lines = try arrows(editor, into: "T")
                expectEqual(lines.count, edges.count)
                expectApart(lines, "\(place), \(edges.count)")
            }
        }
    },
    test("the places follow a table and a note that are moved, with nothing written to the arrows") {
        let editor = try board(#"""
            api "A" \#(endpoints)
            table "T" right of "A" (gap: 300) columns: "id uuid pk\na int\nb int\nc int\nd int\ne int\nf int"
            sticky-note "N" left of "A" (gap: 300) size: 200x300
            edge "A"."GET /a" -> "T" channel: reads
            edge "A"."POST /b" -> "T" channel: writes
            edge "A"."GET /a" -> "N" channel: none
            edge "A"."POST /b" -> "N" channel: none
            """#)
        let stored = editor.document.shapes.compactMap { $0.typed(as: Arrow.self)?.props }
        for (title, into) in [("T", "T"), ("N", "N")] {
            let moved = try shape(editor, title), box = try require(moved.box)
            let was = try arrows(editor, into: into).map(\.end.y)
            editor.transact("Move") { tx in
                tx.update(moved.id, as: DatabaseTable.self) { $0.props.frame.origin.y -= 48 }
                tx.update(moved.id, as: StickyNote.self) { $0.props.frame.origin.y -= 48 }
            }
            let now = try arrows(editor, into: into).map(\.end.y)
            expectApart(try arrows(editor, into: into), title)
            expectEqual(now, was, "\(title): still as level with their rows, so lower down what went up by 48: \(box)")
        }
        expectEqual(editor.document.shapes.compactMap { $0.typed(as: Arrow.self)?.props }, stored)
    },
    test("the places are worked out on a board that isn't shown, the same as once it is") {
        let editor = try board(#"""
            subboard "sub"
            """#)
        _ = try drawnInProcess(#"""
            api "A" in "sub" \#(endpoints)
            table "T" in "sub" right of "A" (gap: 300) columns: "id uuid pk\na int\nb int"
            sticky-note "N" in "sub" left of "A" (gap: 300) size: 200x200
            edge "A"."GET /a" -> "T" channel: reads
            edge "A"."POST /b" -> "T" channel: writes
            edge "A"."GET /a" -> "N" channel: none
            edge "A"."POST /b" -> "N" channel: none
            """#, on: editor)
        let sub = BoardID(owner: try shape(editor, "sub").id)
        let ids = editor.file[sub].shapes.filter { $0.kind == Arrow.kind }.map(\.id)
        let landings = { @MainActor in ids.map { editor.connectionBundle(of: $0)?.landings[.end] } }
        let unshown = landings()
        expect(!unshown.contains(nil) && unshown.count == 4, "\(unshown)")
        expect(editor.showBoard(sub))
        expectEqual(landings(), unshown)
    },
    test("a table of one row has no room for a place each: they come in at one, fanned, as they do at a reference's pill") {
        let editor = try board(#"""
            api "A" \#(endpoints)
            table "T" right of "A" (gap: 300) columns: "id uuid pk"
            edge "A"."GET /a" -> "T" channel: reads
            edge "A"."POST /b" -> "T" channel: writes
            edge "A"."PUT /c" -> "T" channel: writes
            """#)
        let lines = try arrows(editor, into: "T")
        expectEqual(Set(lines.map { $0.endHandle.y.rounded() }).count, 1)
    },
    test("what is moved leaves every line as a board opened there has it: a note brought beside an API from under it, from one side of it to the other, where a row's other lines go, or from between two APIs") {
        let one = #"""
            table "T" right of "A" (gap: 300) above "A" (gap: 40) columns: "id uuid pk\na int"
            edge "A"."GET /a" -> "T" channel: reads
            edge "A"."GET /a" -> "N" channel: none
            edge "A"."POST /b" -> "N" channel: none
            """#
        let two = #"""
            api "B" left of "N" (gap: 300) \#(endpoints)
            edge "A"."GET /a" -> "N" channel: none
            edge "B"."GET /a" -> "N" channel: none
            """#
        for (start, rest, to) in [(#"below "A" (gap: 200)"#, one, CGPoint(x: 700, y: 0)), (#"right of "A" (gap: 300)"#, one, CGPoint(x: 100, y: 500)),
                                  (#"left of "A" (gap: 300)"#, one, CGPoint(x: 700, y: 400)), (#"left of "A" (gap: 300)"#, two, CGPoint(x: 700, y: 0))] {
            let editor = try board("api \"A\" \(endpoints)\nsticky-note \"N\" \(start) size: 200x300\n\(rest)")
            let ids = editor.document.shapes.filter { $0.kind == Arrow.kind }.map(\.id)
            _ = ids.map { editor.connectionBundle(of: $0) }
            let note = try shape(editor, "N").id, api = try require(try shape(editor, "A").box)
            editor.transact("Move") { tx in
                tx.update(note, as: StickyNote.self) { $0.props.frame.origin = CGPoint(x: api.minX + to.x, y: api.minY + to.y) }
            }
            let opened = ShippedPlugins.makeEditor(document: editor.document, scheduler: ManualScheduler(), model: ScriptedLanguageModel())
            for id in ids { expectEqual(editor.connectionBundle(of: id), opened.connectionBundle(of: id), "from \(start)") }
        }
    },
    test("lines that come back to the side they leave by turn out past the far shape's, wherever its edge is, and come in level from there, so none runs down the others' heads or cuts across one whose row is far from its own") {
        let rows = [["GET /a": ["reads"], "POST /b": ["writes"], "PUT /c": ["writes"], "DELETE /d": ["reads"]],
                    ["GET /a": ["reads", "writes"], "DELETE /d": ["reads", "writes"]]]
        for leaving in rows {
            let edges = leaving.sorted { $0.key < $1.key }.flatMap { row, channels in channels.map { #"edge "A"."\#(row)" -> "T" channel: \#($0)"# } }
            let editor = try board(([#"api "A" \#(endpoints)"#, #"table "T" below "A" (gap: 200) columns: "id uuid pk\na int\nb int\nc int\nd int""#] + edges).joined(separator: "\n"))
            let table = try shape(editor, "T"), api = try require(try shape(editor, "A").box), box = try require(table.box)
            for past in stride(from: CGFloat(-100), through: 140, by: 40) {
                for (x, side) in [(api.maxX + past - box.width, "right"), (api.minX - past, "left")] {
                    for y in [api.maxY + 120, api.maxY + 500, api.minY - 400] {
                        editor.transact("Move") { tx in tx.update(table.id, as: DatabaseTable.self) { $0.props.frame.origin = CGPoint(x: x, y: y) } }
                        let lines = try arrows(editor, into: "T")
                        expectApart(lines, "from \(leaving.count) rows, its \(side) edge \(past) past the API's, at \(y - api.minY)")
                        for line in lines {
                            // Straight in at its place, a head's gap short of the side.
                            let last = try require(line.levelBody?.flattened().suffix(2))
                            expect(last.allSatisfy { abs($0.y - line.end.y) < 0.01 }, "level at its place: \(Array(last))")
                            expect((10...14).contains(min(abs(x - line.end.x), abs(line.end.x - x - box.width))), "off the side: \(line.end.x) of \(x)")
                        }
                    }
                }
            }
        }
    },
])
