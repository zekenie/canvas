import Arrows
import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import DrawScript
import Drawings
import Engineering
import Foundation
import Frames
import LanguageModels
import Mentions
import Locking
import References
import ShippedTesting
import StickyNotes
import TestKit
import Subboards
import Titles
import Topology
import Transform

// `canvas apply` and the measure of a document, as connected boards use them: ends at rows, pills for a method, a file's
// frame and a board, a pill shared across frames, one shown at a size, an arrow that bows.

@MainActor private func emptyEditor() -> CanvasEditor {
    ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
}

private func node(_ key: String, _ kind: String, _ title: String, at: [Double], size: [Double]? = nil, in container: String? = nil, methods: String? = nil) -> JSON {
    var props: JSON = ["title": .string(title)]
    if let methods { props["methods"] = .string(methods) }
    var place: JSON = ["at": .array(at.map(JSON.number))]
    if let size { place["size"] = .array(size.map(JSON.number)) }
    var node: JSON = ["key": .string(key), "kind": .string(kind), "props": props, "place": place]
    if let container { node["in"] = .string(container) }
    return node
}

/// An edge from `from` (at `row`) to `to` (at `toRow`) on the `calls` channel; `pill` its pill, `bend` how far it bows.
private func edge(_ from: String, _ row: String?, _ to: String, _ toRow: String?, pill: JSON? = nil, bend: Double? = nil, channel: String = "calls") -> JSON {
    var edge: JSON = ["from": .string(from), "to": .string(to), "props": ["channel": .string(channel)]]
    if let row { edge["fromRow"] = .string(row) }
    if let toRow { edge["toRow"] = .string(toRow) }
    var place: JSON = [:]
    if let pill { place["pill"] = pill }
    if let bend { place["bend"] = .number(bend) }
    if pill != nil || bend != nil { edge["place"] = place }
    return edge
}

private func pill(_ x: Double, _ y: Double, in frame: String, for end: String? = nil, size: [Double]? = nil) -> JSON {
    var pill: JSON = ["at": [.number(x), .number(y)], "in": .string(frame)]
    if let end { pill["for"] = .string(end) }
    if let size { pill["size"] = .array(size.map(JSON.number)) }
    return pill
}

private let nodes: [JSON] = [
    node("app", "subboard", "App", at: [0, 0]),
    node("lib", "subboard", "Lib", at: [600, 0], size: [620, 290]),
    node("file:view", "frame", "View.swift", at: [400, 0], size: [400, 300], in: "app"),
    node("class:View", "class", "View", at: [40, 60], in: "file:view", methods: "draw()\nreload()"),
    node("file:menu", "frame", "Menu.swift", at: [400, 400], size: [400, 200], in: "app"),
    node("class:Menu", "class", "Menu", at: [40, 60], in: "file:menu", methods: "open()"),
    node("side:lib", "frame", "Lib →", at: [1000, 0], size: [500, 700], in: "app"),
    node("file:store", "frame", "Store.swift", at: [400, 0], size: [400, 300], in: "lib"),
    node("class:Store", "class", "Store", at: [40, 60], in: "file:store", methods: "save()\nload()"),
    node("side:app", "frame", "App →", at: [0, 0], size: [340, 500], in: "lib"),
]

private let toStore = "side:lib"

/// Every way a link is drawn: row to row on a board; through a pill for a method, for a file's frame and for a board shown
/// that large; a pill shared across frames; a pill for the start; one link drawn on both boards; and an arrow that bows.
private func edges(bend: Double? = 60, size: [Double]? = [240, 160], load: Bool = true) -> [JSON] {
    var edges = [
        edge("class:View", "draw", "class:Menu", "open", bend: bend),
        edge("class:View", "draw", "class:Store", "save", pill: pill(20, 60, in: toStore)),
        edge("class:Menu", "open", "class:Store", "save", pill: ["share": "class:View"]),
        edge("class:View", "reload", "file:store", nil, pill: pill(20, 180, in: toStore), channel: "none"),
        edge("class:View", nil, "lib", nil, pill: pill(20, 280, in: toStore, size: size), channel: "none"),
        edge("file:view", nil, "class:Store", "save", pill: pill(20, 60, in: "side:app", for: "file:view")),
        edge("class:View", "draw", "class:Store", "save", pill: pill(20, 160, in: "side:app", for: "class:View")),
    ]
    if load { edges.append(edge("class:View", "draw", "class:Store", "load", pill: pill(20, 120, in: toStore))) }
    return edges
}

private func document(_ edges: [JSON]) -> String {
    (["drawing": "Connected", "nodes": .array(nodes), "edges": .array(edges)] as JSON).compactText
}

private func json(_ result: DocumentResult) -> JSON { (try? JSON(encoding: result)) ?? .null }

@MainActor private func applied(_ edges: [JSON], _ editor: CanvasEditor) throws -> JSON {
    json(try apply(document: document(edges), dryRun: false, on: nil, program: "canvas", in: editor))
}

private func dids(_ result: JSON, _ list: String) -> [String] { (result[list]?.arrayValue ?? []).compactMap { $0["did"]?.stringValue } }

/// Holds each pill `measured` says to the one drawn, by its size. Returns how many it says.
@MainActor private func expectPillsDrawn(as measured: JSON, _ editor: CanvasEditor) -> Int {
    let said = measured["pills"]?.arrayValue ?? []
    for one in said {
        let row: String? = one["row"]?.stringValue
        let target = one["target"]?.stringValue.flatMap { recorded($0, editor) }
        let from = one["from"]?.stringValue.flatMap { recorded($0, editor) }
        let part = target.flatMap { editor.file.record($0) }.flatMap { editor.registry.parts(of: $0) }?.first { $0.name == row }?.id
        func isIt(_ pill: ShapeRecord<Reference>) -> Bool {
            guard pill.props.target?.id == target, editor.file.record(pill.id)?.container == from else { return false }
            return row == nil ? pill.props.target?.row == nil : pill.props.target?.row == part
        }
        guard target != nil, from != nil, let pill = pills(editor).first(where: isIt), let room = editor.frame(inFile: pill.id) else {
            expect(false, "no pill drawn for \(one.compactText)")
            continue
        }
        let size = one["size"]?.arrayValue?.compactMap(\.numberValue) ?? []
        expectEqual(size.map { $0.rounded() }, [room.width, room.height].map { Double($0).rounded() }, one.compactText)
    }
    return said.count
}

/// How the shape `id` differs from what the drawing keeps of it.
@MainActor private func changed(_ id: ShapeID, _ editor: CanvasEditor) -> [String] {
    guard let wrote = editor.file[DrawingsProperty.self].drawings["Connected"]?.shapes[id.description]?.wrote,
          let now = DrawnState.of(id, in: editor.file, registry: editor.registry), let shape = editor.file.record(id) else { return [] }
    return now.changes(since: wrote, of: shape, reading: editor.registry.boardCodec)
}

/// The shape the drawing keeps under `key`.
@MainActor private func recorded(_ key: String, _ editor: CanvasEditor) -> ShapeID? {
    let shapes = editor.file[DrawingsProperty.self].drawings["Connected"]?.shapes ?? [:]
    return shapes.first { $0.value.key == key }.flatMap { UUID(uuidString: $0.key).map(ShapeID.init) }
}

/// Every pill in the file, the drawing's or not.
@MainActor private func references(_ editor: CanvasEditor) -> Int {
    ([BoardID.root] + editor.file.children.keys.map { BoardID(owner: $0) }).flatMap { editor.file[$0].shapes }.filter { $0.kind.rawValue == "reference" }.count
}

@MainActor private func pills(_ editor: CanvasEditor) -> [ShapeRecord<Reference>] {
    guard let ids = editor.file[DrawingsProperty.self].drawings["Connected"]?.shapes.keys else { return [] }
    return ids.compactMap { UUID(uuidString: $0).flatMap { editor.file.record(ShapeID($0))?.typed(as: Reference.self) } }
}

/// The pill the arrow of `key` is bound to.
@MainActor private func pill(of key: String, _ editor: CanvasEditor) -> ShapeRecord<Reference>? {
    guard let arrow = recorded(key, editor), let record = editor.file.record(arrow), let board = editor.file.board(containing: arrow) else { return nil }
    let context = ShapeContext(document: editor.file[board], registry: editor.registry)
    return record.boundShapes(in: context).compactMap { editor.file.record($0)?.typed(as: Reference.self) }.first
}

private let link = "edge class:View.draw -> class:Store.save"

private func linked(_ y: Double = 60) -> [JSON] { [edge("class:View", "draw", "class:Store", "save", pill: pill(20, y, in: toStore))] }

private func binding(_ id: ShapeID) -> ArrowTerminal {
    .bound(ArrowBinding(shapeID: id, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))
}

@MainActor private func arrows(_ board: BoardID, _ editor: CanvasEditor) -> [ShapeID] {
    editor.file[board].shapes.filter { $0.kind.rawValue == "arrow" }.map(\.id)
}

@MainActor private func origin(_ id: ShapeID, _ editor: CanvasEditor) -> CGPoint { editor.file.record(id)?.box?.origin ?? .zero }

private func card(_ key: String, _ x: Double, _ y: Double, height: Double = 200, in container: String? = nil) -> JSON {
    node(key, "sticky-note", key, at: [x, y], size: [260, height], in: container)
}

@MainActor private func placed(_ nodes: [JSON], _ editor: CanvasEditor) throws -> JSON {
    json(try apply(document: (["drawing": "Connected", "nodes": .array(nodes)] as JSON).compactText, dryRun: false, on: nil, program: "canvas", in: editor))
}

/// A frame a person draws round `shapes`, or at `box` round none.
@MainActor private func frame(round shapes: [ShapeID], at box: CGRect? = nil, in editor: CanvasEditor) throws -> ShapeID {
    let box = box ?? shapes.compactMap { editor.file.record($0)?.box }.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -32, dy: -32)
    let mine = ShapeRecord(Frame(frame: box))
    editor.transact("Frame") { transaction in
        transaction.insert(mine)
        transaction.setContainer(shapes, to: mine.id)
    }
    return mine.id
}

@MainActor private func boxes(_ editor: CanvasEditor) -> [String: CGRect] {
    Dictionary(editor.file[BoardID.root].shapes.compactMap { shape in shape.box.map { (shape.id.description, $0) } }) { first, _ in first }
}

private let shared = "edge class:Menu.open -> class:Store.save"

@MainActor let applyConnectedShippedTests = Suite("canvas apply, connected boards", [
    test("a pill a person made and aimed an arrow at is never moved, recorded or deleted, and the drawing's own goes") {
        for (isShared, keepsRow) in [(false, true), (true, true), (false, false)] {
            let editor = emptyEditor()
            func edges(_ y: Double) -> [JSON] {
                linked(y) + (isShared ? [edge("class:Menu", "open", "class:Store", "save", pill: ["share": "class:View"])] : [])
            }
            _ = try applied(edges(60), editor)
            guard let drawn = pill(of: link, editor), let arrow = recorded(link, editor), let app = editor.file.board(containing: arrow) else {
                return expect(false, "drawn")
            }
            let mine = ShapeRecord(drawn.props)
            let holder = editor.file.record(drawn.id)?.container
            let other = recorded(shared, editor)
            editor.transact(on: app, "Own pill") { transaction in
                transaction.insert(mine)
                transaction.setContainer(mine.id, to: holder)
                transaction.moveBox(mine.id, to: CGPoint(x: origin(drawn.id, editor).x, y: origin(drawn.id, editor).y + 300))
                // Its end re-aimed, with the row it was at or with none.
                transaction.update(arrow, as: Arrow.self) { arrow in
                    guard var end = arrow.props.end.binding else { return }
                    end.shapeID = mine.id
                    if !keepsRow { end.part = nil }
                    arrow.props.end = .bound(end)
                }
            }
            let at = origin(mine.id, editor)
            for (round, y) in [60.0, 60, 90, 90].enumerated() {
                let result = try applied(edges(y), editor)
                let said = "shared \(isShared), row \(keepsRow), round \(round): \(result.compactText)"
                expectEqual(origin(mine.id, editor), at, said)
                expectEqual(pill(of: link, editor)?.id, mine.id, said)
                expectEqual(recorded(link, editor), arrow, said)
                expectEqual(editor.file[DrawingsProperty.self].drawings["Connected"]?.shapes[mine.id.description] == nil, true, said)
                expectEqual(references(editor), isShared ? 2 : 1, said)
                expectEqual(editor.file.record(drawn.id) != nil, isShared, said)
                if isShared { expectEqual(recorded(shared, editor), other, said) }
            }
            _ = try applied([], editor)
            expect(editor.file.record(mine.id) != nil, "theirs stays when the edge goes")
            expectEqual(references(editor), 1, "and only theirs, shared \(isShared)")
        }
    },
    test("a locked arrow or pill the document drops refuses the run, as a locked node does, and nothing goes") {
        for isPillLocked in [false, true] {
            let editor = emptyEditor()
            _ = try applied(linked(), editor)
            guard let id = pill(of: link, editor)?.id, let arrow = recorded(link, editor), let app = editor.file.board(containing: arrow) else {
                return expect(false, "drawn")
            }
            let locked = isPillLocked ? id : arrow
            editor.transact(on: app, "Lock") { $0.update(locked) { $0[LockedProperty.self] = true } }
            for round in 1...2 {
                expectEqual(dids(try applied(linked(), editor), "edges"), ["unchanged"], "round \(round)")
                for dropped in [[], [edge("class:View", "draw", "class:Store", "load", pill: pill(20, 120, in: toStore))]] {
                    do {
                        let result = try applied(dropped, editor)
                        expect(false, "refused, pill locked \(isPillLocked): \(result.compactText)")
                    } catch let error as DocumentError {
                        expectEqual(error.first.reason, "read_only", error.message)
                        expect(error.message.contains(locked.description), error.message)
                    }
                    expectEqual(arrows(app, editor), [arrow], "the arrow stays")
                    expect(editor.file.record(id) != nil, "and its pill")
                    expectEqual(recorded(link, editor), arrow)
                }
            }
            editor.transact(on: app, "Unlock") { $0.update(locked) { $0[LockedProperty.self] = false } }
            let result = try applied([], editor)
            expectEqual(Set((result["deleted"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue }), [arrow.description, id.description])
            expectEqual(references(editor), 0)
        }
    },
    test("a pill a person drew an arrow into stays when its edge is dropped, and is theirs from then on") {
        let editor = emptyEditor()
        _ = try applied(linked(), editor)
        guard let id = pill(of: link, editor)?.id, let arrow = recorded(link, editor), let app = editor.file.board(containing: arrow),
              let menu = recorded("class:Menu", editor) else { return expect(false, "drawn") }
        let theirs = AnyShapeRecord(ShapeRecord(Arrow(start: binding(menu), end: binding(id))))
        editor.transact(on: app, "Arrow") { $0.insert(theirs) }
        let at = origin(id, editor)
        expectEqual(dids(try applied(linked(), editor), "edges"), ["unchanged"])
        for round in 1...2 {
            let result = try applied([], editor)
            let gone = (result["deleted"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue }
            expectEqual(gone, round == 1 ? [arrow.description] : [], result.compactText)
            expectEqual(arrows(app, editor), [theirs.id], "round \(round)")
            expectEqual(origin(id, editor), at, "round \(round)")
            expectEqual(editor.file[DrawingsProperty.self].drawings["Connected"]?.shapes[id.description] == nil, true, "theirs now")
        }
        for y in [90.0, 90] {
            _ = try applied(linked(y), editor)
            expectEqual(origin(id, editor), at, "not moved again")
            expectEqual(editor.file[DrawingsProperty.self].drawings["Connected"]?.shapes[id.description] == nil, true)
        }
        _ = try applied([], editor)
        expect(editor.file.record(id) != nil && arrows(app, editor) == [theirs.id], "and theirs to keep")
    },
    test("a pill a person moved stays moved until the document says another place, number by number") {
        let editor = emptyEditor()
        _ = try applied(linked(), editor)
        guard let id = pill(of: link, editor)?.id, let app = editor.file.board(containing: id) else { return expect(false, "drawn") }
        let drawn = origin(id, editor)
        editor.transact(on: app, "Move") { $0.moveBox(id, to: CGPoint(x: drawn.x + 30, y: drawn.y + 40)) }
        for (round, y, expected) in [(1, 60.0, 40.0), (2, 60, 40), (3, 90, 30), (4, 90, 30)] {
            let result = try applied(linked(y), editor)
            expectEqual(origin(id, editor), CGPoint(x: drawn.x + 30, y: drawn.y + expected), "round \(round): \(result.compactText)")
            expectEqual(changed(id, editor), ["moved"], "round \(round)")
        }
    },
    test("a locked pill the document moves refuses the run, as a locked node does, and moves once unlocked") {
        for lockFrame in [false, true] {
            let editor = emptyEditor()
            _ = try applied(linked(), editor)
            guard let id = pill(of: link, editor)?.id, let board = editor.file.board(containing: id),
                  let frame = editor.file.record(id)?.container else { return expect(false, "drawn") }
            let locked = lockFrame ? frame : id, drawn = origin(id, editor)
            editor.transact(on: board, "Lock") { $0.update(locked) { $0[LockedProperty.self] = true } }
            expectEqual(dids(try applied(linked(), editor), "edges"), ["unchanged"], "frame \(lockFrame)")
            for round in 1...2 {
                do {
                    let result = try applied(linked(90), editor)
                    expect(false, "refused, frame \(lockFrame): \(result.compactText)")
                } catch let error as DocumentError {
                    expectEqual(error.first.reason, "read_only", error.message)
                }
                expectEqual(origin(id, editor), drawn, "round \(round)")
            }
            editor.transact(on: board, "Unlock") { $0.update(locked) { $0[LockedProperty.self] = false } }
            for round in 1...2 {
                _ = try applied(linked(90), editor)
                expectEqual(origin(id, editor), CGPoint(x: drawn.x, y: drawn.y + 30), "frame \(lockFrame), round \(round)")
            }
        }
    },
    test("a new edge that shares an arrow aimed at a person's pill goes into the drawing's, which follows the document still") {
        let editor = emptyEditor()
        let sharer = edge("class:Menu", "open", "class:Store", "save", pill: ["share": "class:View"])
        _ = try applied(linked() + [sharer], editor)
        guard let drawn = pill(of: link, editor), let arrow = recorded(link, editor), let app = editor.file.board(containing: arrow) else {
            return expect(false, "drawn")
        }
        let mine = ShapeRecord(drawn.props)
        let holder = editor.file.record(drawn.id)?.container, was = origin(drawn.id, editor)
        editor.transact(on: app, "Own pill") { transaction in
            transaction.insert(mine)
            transaction.setContainer(mine.id, to: holder)
            transaction.moveBox(mine.id, to: CGPoint(x: was.x, y: was.y + 300))
            transaction.update(arrow, as: Arrow.self) { arrow in
                guard var end = arrow.props.end.binding else { return }
                end.shapeID = mine.id
                arrow.props.end = .bound(end)
            }
        }
        let at = origin(mine.id, editor)
        let third = edge("file:menu", nil, "class:Store", "save", pill: ["share": "class:View"])
        for (round, y) in [60.0, 60, 400, 400].enumerated() {
            let result = try applied(linked(y) + [sharer, third], editor)
            let said = "round \(round): \(result.compactText)"
            for key in ["edge class:Menu.open -> class:Store.save", "edge file:menu -> class:Store.save"] {
                expectEqual(pill(of: key, editor)?.id, drawn.id, said)
            }
            expectEqual(pill(of: link, editor)?.id, mine.id, said)
            expectEqual(origin(mine.id, editor), at, said)
            expectEqual(origin(drawn.id, editor), CGPoint(x: was.x, y: was.y + y - 60), said)
            expectEqual(references(editor), 2, said)
        }
    },
    test("a note's text a person wrote that the document writes over is named in overrode") {
        let editor = emptyEditor()
        let text = (["drawing": "Connected", "nodes": [["key": "note", "kind": "sticky-note", "props": ["text": "Ours"], "place": ["at": [0, 0]]]]] as JSON).compactText
        _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
        guard let note = recorded("note", editor) else { return expect(false, "drawn") }
        editor.transact("Retype") { $0.update(note, as: StickyNote.self) { $0.props.text = "Theirs" } }
        let result = json(try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor))
        let named = result["nodes"]?.arrayValue?.first?["overrode"]?.arrayValue?.compactMap(\.stringValue)
        expectEqual(named, ["text"], result.compactText)
        expectEqual(result["nodes"]?.arrayValue?.first?["overrode"], ["text"], result.compactText)
    },
    test("a card the document places is never nudged, and a person's frame holding most of it grows round it") {
        let editor = emptyEditor()
        func cards(_ a: Double, more: [JSON] = []) -> [JSON] { [card("a", 0, 0, height: a), card("b", 300, 0)] + more }
        _ = try placed(cards(200), editor)
        guard let a = recorded("a", editor), let b = recorded("b", editor) else { return expect(false, "drawn") }
        let mine = try frame(round: [a, b], in: editor)
        // Taller: most of it is in the frame still, so the frame grows round it.
        _ = try placed(cards(320), editor)
        expectEqual(origin(a, editor), .zero)
        expectEqual(editor.file.record(a)?.container, mine)
        expect(editor.file.record(mine)?.box?.contains(CGRect(x: 0, y: 0, width: 260, height: 320)) == true, "grown: \(boxes(editor))")
        let grown = boxes(editor)
        expectEqual(dids(try placed(cards(320), editor), "nodes"), ["unchanged", "unchanged"])
        expectEqual(boxes(editor), grown)
        // A card more, mostly in it: in it, and it grows again.
        _ = try placed(cards(320, more: [card("c", 300, 220)]), editor)
        guard let c = recorded("c", editor) else { return expect(false, "drawn") }
        expectEqual(origin(c, editor), CGPoint(x: 300, y: 220))
        expectEqual(editor.file.record(c)?.container, mine)
        expect(editor.file.record(mine)?.box?.contains(CGRect(x: 300, y: 220, width: 260, height: 200)) == true, "grown: \(boxes(editor))")
        expectEqual(origin(b, editor), CGPoint(x: 300, y: 0))
        // Far taller: less than half in is out, over the edge, where the document says.
        let before = editor.file.record(mine)?.box
        _ = try placed(cards(2000, more: [card("c", 300, 220)]), editor)
        expectEqual(origin(a, editor), .zero)
        expectEqual(editor.file.record(a)?.container, nil)
        expectEqual(editor.file.record(mine)?.box, before)
    },
    test("a card a person's frame holds, drawn again as they left it and taller, is not put out of the way") {
        let editor = emptyEditor()
        func held(_ key: String, _ x: Double, height: Double) -> JSON {
            var node = card(key, x, 0, height: height)
            node["place"] = ["at": [.number(x), 0], "size": [260, .number(height)], "held": ["at", "in"]]
            return node
        }
        _ = try placed([card("a", 0, 0), card("b", 300, 0)], editor)
        guard let a = recorded("a", editor), let b = recorded("b", editor) else { return expect(false, "drawn") }
        let mine = try frame(round: [a, b], in: editor)
        _ = try placed([held("a", 0, height: 320), held("b", 300, height: 200)], editor)
        expectEqual(origin(a, editor), .zero)
        expectEqual(editor.file.record(a)?.container, mine)
        expect(editor.file.record(mine)?.box?.contains(CGRect(x: 0, y: 0, width: 260, height: 320)) == true, "grown: \(boxes(editor))")
        _ = try placed([held("a", 0, height: 2000), held("b", 300, height: 200)], editor)
        expectEqual(origin(a, editor), .zero)
        expectEqual(editor.file.record(a)?.container, nil)
    },
    test("a card grown out of a person's frame inside a drawing's frame is in the drawing's frame") {
        let editor = emptyEditor()
        func cards(_ height: Double, held: [JSON]) -> [JSON] {
            var n3 = card("n3", 40, 60, height: height, in: "f")
            n3["place"] = ["at": [40, 60], "size": [260, .number(height)], "held": .array(held)]
            return [node("f", "frame", "F", at: [0, 0], size: [700, height + 100]), n3]
        }
        _ = try placed(cards(200, held: []), editor)
        guard let f = recorded("f", editor), let n3 = recorded("n3", editor) else { return expect(false, "drawn") }
        let mine = try frame(round: [n3], in: editor)
        editor.transact("Move In") { $0.setContainer([mine], to: f) }
        _ = try placed(cards(480, held: ["at", "in"]), editor)
        expectEqual(editor.file.record(n3)?.container, f, boxes(editor).description)
        expectEqual(origin(n3, editor), CGPoint(x: 40, y: 60))
        let was = boxes(editor)
        expectEqual(dids(try placed(cards(480, held: ["at", "in"]), editor), "nodes"), ["unchanged", "unchanged"])
        expectEqual(editor.file.record(n3)?.container, f)
        expectEqual(boxes(editor), was)
    },
    test("a person's frame round a drawing's frames grows as one of them does, and a locked one refuses") {
        for isLocked in [false, true] {
            let editor = emptyEditor()
            func framed(_ height: Double, _ more: [JSON]) -> [JSON] {
                [node("f", "frame", "F", at: [0, 0], size: [340, height]), node("g", "frame", "G", at: [400, 0], size: [340, 300]),
                 card("a", 40, 60, in: "f")] + more
            }
            _ = try placed(framed(300, []), editor)
            guard let f = recorded("f", editor), let g = recorded("g", editor), let a = recorded("a", editor) else { return expect(false, "drawn") }
            let mine = try frame(round: [f, g], in: editor)
            if isLocked { editor.transact("Lock") { $0.update(mine) { $0[LockedProperty.self] = true } } }
            let was = boxes(editor)
            do {
                _ = try placed(framed(520, [card("b", 40, 290, in: "f")]), editor)
                expect(!isLocked, "a locked frame takes no more")
            } catch let error as DocumentError {
                expect(isLocked, error.message)
                expectEqual(error.first.reason, "read_only", error.message)
                expectEqual(boxes(editor), was)
                continue
            }
            guard let b = recorded("b", editor) else { return expect(false, "drawn") }
            expectEqual([origin(f, editor), origin(g, editor), origin(a, editor), origin(b, editor)],
                        [.zero, CGPoint(x: 400, y: 0), CGPoint(x: 40, y: 60), CGPoint(x: 40, y: 290)], boxes(editor).description)
            expectEqual([editor.file.record(f)?.container, editor.file.record(g)?.container, editor.file.record(b)?.container], [mine, mine, f])
            expect(editor.file.record(mine)?.box?.contains(CGRect(x: 0, y: 0, width: 340, height: 520)) == true, "grown: \(boxes(editor))")
        }
    },
    test("a person's frame that grows takes in what it then holds most of, so the same document again changes nothing") {
        let editor = emptyEditor()
        func cards(_ a: Double) -> [JSON] { [card("a", 0, 0, height: a), card("b", 300, 250, height: 100), card("z", 700, 0)] }
        _ = try placed(cards(200), editor)
        guard let a = recorded("a", editor), let b = recorded("b", editor), let z = recorded("z", editor) else { return expect(false, "drawn") }
        let mine = try frame(round: [a, z], in: editor)
        expectEqual(editor.file.record(b)?.container, nil)
        _ = try placed(cards(400), editor)
        expectEqual(editor.file.record(b)?.container, mine, boxes(editor).description)
        expect(editor.file.record(mine)?.box?.contains(CGRect(x: 300, y: 250, width: 260, height: 100)) == true, "held: \(boxes(editor))")
        let file = editor.file
        expectEqual(dids(try placed(cards(400), editor), "nodes"), ["unchanged", "unchanged", "unchanged"])
        expectEqual(editor.file, file)
    },
    test("a person's frame in a person's frame both grow round a card the document places") {
        let editor = emptyEditor()
        _ = try placed([card("a", 0, 0)], editor)
        guard let a = recorded("a", editor) else { return expect(false, "drawn") }
        let inner = try frame(round: [a], in: editor)
        let outer = try frame(round: [inner], in: editor)
        _ = try placed([card("a", 0, 0, height: 320)], editor)
        expectEqual([editor.file.record(a)?.container, editor.file.record(inner)?.container], [inner, outer])
        expectEqual(origin(a, editor), .zero)
        let grown = editor.file.record(inner)?.box ?? .null
        expect(grown.contains(CGRect(x: 0, y: 0, width: 260, height: 320)) && editor.file.record(outer)?.box?.contains(grown) == true, "grown: \(boxes(editor))")
        let file = editor.file
        _ = try placed([card("a", 0, 0, height: 320)], editor)
        expectEqual(editor.file, file)
    },
    test("a person's frame that one of the drawing's comes round goes into it with what it holds") {
        // With an arrow behind the cards, the drawing's frames are put under its other shapes.
        for hasArrow in [false, true] {
            let editor = emptyEditor()
            @MainActor func drawn(_ nodes: [JSON]) throws {
                let edges: [JSON] = hasArrow ? [["from": "a", "to": "b", "place": ["behind": true]]] : []
                let text = (["drawing": "Connected", "nodes": .array(nodes), "edges": .array(edges)] as JSON).compactText
                _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
            }
            try drawn([card("a", 0, 0), card("b", 300, 0)])
            guard let a = recorded("a", editor), let b = recorded("b", editor) else { return expect(false, "drawn") }
            let mine = try frame(round: [a, b], in: editor), edge = editor.file.record(mine)?.box
            let banded = [node("band", "frame", "Band", at: [-60, -60], size: [680, 320]), card("a", 60, 60, in: "band"), card("b", 360, 60, in: "band")]
            try drawn(banded)
            guard let band = recorded("band", editor) else { return expect(false, "drawn") }
            expectEqual([a, b, mine].map { editor.file.record($0)?.container }, [mine, mine, band], boxes(editor).description)
            expectEqual([origin(a, editor), origin(b, editor)], [.zero, CGPoint(x: 300, y: 0)])
            expectEqual(editor.file.record(mine)?.box, edge)
            expectEqual(editor.document.shapes.map(\.id).filter { [a, mine, band].contains($0) }, [band, mine, a], "each over what holds it")
            let file = editor.file
            try drawn(banded)
            expectEqual(editor.file, file)
        }
    },
    test("a person's frame goes where the document puts all it holds, as far as they go, with what else is in it, and nothing changes when drawn again") {
        // Three in a column and one beside them, in a frame, theirs round the first `held` of them.
        func column(_ up: String?, _ x: Double, _ y: Double) -> [JSON] {
            [card("a", x, y, in: up), card("b", x, y + 240, in: up), card("c", x, y + 480, in: up), card("d", x + 400, y + 240, in: up)]
        }
        let holder = { (key: String, x: Double, y: Double) in node(key, "frame", key, at: [x, y], size: [760, 800]) }
        let into: [(how: String, nodes: [JSON], up: String?, by: CGPoint)] = [
            ("one with another key", [holder("h", 100, -284)] + column("h", 40, 60), "h", CGPoint(x: 100, y: -284)),
            ("one there already", [holder("f", 0, 0), holder("g", 1000, 0)] + column("g", 60, 80), "g", CGPoint(x: 1020, y: 20)),
            ("the board itself", [holder("f", 0, 0)] + column(nil, 40, 1000), nil, CGPoint(x: 0, y: 940)),
            ("the board, their frame gone", column(nil, 100, 500), nil, CGPoint(x: 60, y: 440)),
        ]
        for held in 1...3 {
            for (how, nodes, up, by) in into {
                let editor = emptyEditor(), label = "\(held) of them, in \(how)"
                _ = try placed([holder("f", 0, 0), holder("g", 1000, 0)] + column("f", 40, 60), editor)
                let ids = ["a", "b", "c", "d"].compactMap { recorded($0, editor) }, inside = Array(ids.prefix(held))
                guard ids.count == 4, let f = recorded("f", editor) else { return expect(false, "drawn") }
                let mine = try frame(round: inside, in: editor), memo = ShapeRecord(Frame(frame: CGRect(x: 250, y: 70, width: 20, height: 20)))
                editor.transact("Memo") { transaction in
                    transaction.setContainer(mine, to: f)
                    transaction.insert(memo)
                    transaction.setContainer(memo.id, to: mine)
                }
                let was = (inside + [mine, memo.id]).compactMap { editor.file.record($0)?.box }
                _ = try placed(nodes, editor)
                expectEqual((inside + [mine, memo.id]).compactMap { editor.file.record($0)?.box }, was.map { $0.offsetBy(dx: by.x, dy: by.y) }, label)
                expectEqual((ids + [memo.id]).map { editor.file.record($0)?.container == mine }, (0..<4).map { $0 < held } + [true], label)
                expectEqual(editor.file.record(mine)?.container, up.flatMap { recorded($0, editor) }, label)
                let file = editor.file
                _ = try placed(nodes, editor)
                expectEqual(editor.file, file, label)
            }
        }
    },
    test("a person's frame that goes along holds nothing put down where it stood: not the new frame it goes into, nor a card on the board") {
        let editor = emptyEditor()
        func column(_ up: String, at y: Double) -> [JSON] {
            [node(up, "frame", up, at: [0, y], size: [340, 800]), card("a", 40, 60, in: up), card("b", 40, 300, in: up), card("c", 40, 540, in: up)]
        }
        _ = try placed(column("f", at: 0), editor)
        let ids = ["a", "b", "c"].compactMap { recorded($0, editor) }
        guard ids.count == 3, let f = recorded("f", editor) else { return expect(false, "drawn") }
        // Over more than half of where the new one goes.
        let mine = try frame(round: ids, in: editor)
        editor.transact("In") { $0.setContainer(mine, to: f) }
        let was = (ids + [mine]).compactMap { editor.file.record($0)?.box }
        let next = column("h", at: -284) + [card("z", 40, 560)]
        _ = try placed(next, editor)
        guard let h = recorded("h", editor), let z = recorded("z", editor) else { return expect(false, "drawn again") }
        expectEqual((ids + [mine]).compactMap { editor.file.record($0)?.box }, was.map { $0.offsetBy(dx: 0, dy: -284) })
        expectEqual((ids + [mine, h, z]).map { editor.file.record($0)?.container }, [mine, mine, mine, h, nil, nil])
        expectEqual([h, z].map { editor.file.record($0)?.box }, [CGRect(x: 0, y: -284, width: 340, height: 800), CGRect(x: 40, y: 560, width: 260, height: 200)])
        let file = editor.file
        _ = try placed(next, editor)
        expectEqual(editor.file, file)
    },
    test("a person's frame is round what it holds where the document puts them otherwise in another frame, and stays where it is when they part") {
        let editor = emptyEditor()
        let f = node("f", "frame", "F", at: [0, 0], size: [760, 800]), h = node("h", "frame", "H", at: [0, 1000], size: [900, 500])
        _ = try placed([f, card("a", 40, 60, in: "f"), card("b", 40, 300, in: "f"), card("c", 40, 540, in: "f")], editor)
        let ids = ["a", "b", "c"].compactMap { recorded($0, editor) }
        guard ids.count == 3, let holder = recorded("f", editor) else { return expect(false, "drawn") }
        let mine = try frame(round: Array(ids.prefix(2)), in: editor)
        editor.transact("In") { $0.setContainer(mine, to: holder) }
        // Beside each other now, no longer one over the other.
        let beside = [f, h, card("a", 60, 80, in: "h"), card("b", 460, 80, in: "h"), card("c", 40, 540, in: "f")]
        _ = try placed(beside, editor)
        expectEqual((ids + [mine]).map { editor.file.record($0)?.container }, [mine, mine, holder, recorded("h", editor)])
        let round = ids.prefix(2).compactMap { editor.file.record($0)?.box }.reduce(CGRect.null) { $0.union($1) }
        expectEqual(editor.file.record(mine)?.box, round.insetBy(dx: -32, dy: -32))
        var file = editor.file
        _ = try placed(beside, editor)
        expectEqual(editor.file, file)
        // One goes back, the other stays: so does theirs, with that one.
        let edge = editor.file.record(mine)?.box
        let parted = [f, h, card("a", 40, 60, in: "f"), card("b", 460, 80, in: "h"), card("c", 40, 540, in: "f")]
        _ = try placed(parted, editor)
        expectEqual((ids + [mine]).map { editor.file.record($0)?.container }, [holder, mine, holder, recorded("h", editor)])
        expectEqual(editor.file.record(mine)?.box, edge)
        file = editor.file
        _ = try placed(parted, editor)
        expectEqual(editor.file, file)
    },
    test("a person's frame that a frame of the drawing's grows over stays out of it, as what it holds does; one with nothing of the drawing's goes in") {
        for isEmpty in [false, true] {
            let editor = emptyEditor()
            func framed(_ width: Double) -> [JSON] { [node("f", "frame", "F", at: [0, 0], size: [width, 400]), card("z", 500, 40)] }
            _ = try placed(framed(300), editor)
            guard let z = recorded("z", editor) else { return expect(false, "drawn") }
            let mine = isEmpty ? try frame(round: [], at: CGRect(x: 560, y: 260, width: 200, height: 100), in: editor) : try frame(round: [z], in: editor)
            _ = try placed(framed(isEmpty ? 900 : 690), editor)
            expectEqual(editor.file.record(mine)?.container, isEmpty ? recorded("f", editor) : nil, boxes(editor).description)
            expectEqual(editor.file.record(z)?.container, isEmpty ? nil : mine)
        }
    },
    test("a locked frame of a person's that one of the drawing's would come round refuses the run, which names both, until it is unlocked") {
        let editor = emptyEditor()
        _ = try placed([card("a", 0, 0), card("b", 300, 0)], editor)
        guard let a = recorded("a", editor), let b = recorded("b", editor) else { return expect(false, "drawn") }
        let mine = try frame(round: [a, b], in: editor)
        editor.transact("Lock") { $0.update(mine) { $0[LockedProperty.self] = true } }
        let banded = [node("band", "frame", "Band", at: [-60, -60], size: [680, 320]), card("a", 60, 60, in: "band"), card("b", 360, 60, in: "band")], file = editor.file
        do {
            _ = try placed(banded, editor)
            expect(false, "refused: it would be left under the band")
        } catch let error as DocumentError {
            expectEqual(error.refusals.map { [$0.key, $0.reason] }, [["band", ScriptError.Reason.readOnly.rawValue]])
            expectEqual(error.message, "the frame #\(mine) is read-only (locked, say), and the document puts what it holds in \"band\"")
        }
        expectEqual(editor.file, file)
        editor.transact("Unlock") { $0.update(mine) { $0[LockedProperty.self] = false } }
        _ = try placed(banded, editor)
        expectEqual([a, b, mine].map { editor.file.record($0)?.container }, [mine, mine, recorded("band", editor)])
    },
    test("a locked card a person gave a size is as they left it when the document says the same of it, and refuses what adds to it") {
        let editor = emptyEditor()
        func document(_ size: CGSize?, _ methods: String) -> String {
            var card: JSON = ["key": "a", "kind": "class", "props": ["title": "Orders", "methods": .string(methods)], "place": ["at": [0, 0]]]
            if let size { card["place"] = ["at": [0, 0], "size": [.number(size.width), .number(size.height)], "held": ["size"]] }
            return (["drawing": "Connected", "nodes": [card]] as JSON).compactText
        }
        _ = try apply(document: document(nil, "one()"), dryRun: false, on: nil, program: "canvas", in: editor)
        guard let a = recorded("a", editor) else { return expect(false, "drawn") }
        editor.transact("Resize") { $0.update(a) { $0.box?.size.width += 90; $0[LockedProperty.self] = true } }
        let file = editor.file, size = file.record(a)?.box?.size
        _ = try apply(document: document(size, "one()"), dryRun: false, on: nil, program: "canvas", in: editor)
        expectEqual(editor.file, file)
        do {
            _ = try apply(document: document(size, "one()\ntwo()"), dryRun: false, on: nil, program: "canvas", in: editor)
            expect(false, "refused")
        } catch let error as DocumentError {
            expectEqual(error.refusals.map { [$0.key, $0.reason] }, [["a", ScriptError.Reason.readOnly.rawValue]])
        }
        expectEqual(editor.file, file)
    },
    test("a person's frame beside one of the drawing's that moves, or mostly out of it, stays where it is") {
        let editor = emptyEditor()
        func framed(_ width: Double) -> [JSON] { [node("f", "frame", "F", at: [0, 0], size: [width, 300]), card("z", 500, 40)] }
        _ = try placed(framed(300), editor)
        guard let z = recorded("z", editor) else { return expect(false, "drawn") }
        let mine = try frame(round: [z], in: editor), edge = editor.file.record(mine)?.box
        _ = try placed(framed(600), editor)
        expectEqual([editor.file.record(mine)?.container, editor.file.record(z)?.container], [nil, mine], boxes(editor).description)
        expectEqual(editor.file.record(mine)?.box, edge)
    },
    test("a person's own draw and drag about a frame are put down as ever") {
        let editor = emptyEditor()
        _ = try draw(script: #"sticky-note "A""#, dryRun: false, reveal: false, program: "canvas", in: editor)
        guard let a = editor.document.shapes.first?.id else { return expect(false, "drawn") }
        let mine = try frame(round: [a], in: editor)
        // Drawn beside what the frame holds: out, clear of the frame, which is as it was.
        _ = try draw(script: #"sticky-note "B" right of "A""#, dryRun: false, reveal: false, program: "canvas", in: editor)
        guard let b = editor.document.shapes.last(where: { $0.kind == "sticky-note" })?.id else { return expect(false, "drawn") }
        let edge = editor.file.record(mine)?.box ?? .null
        expectEqual(editor.file.record(b)?.container, nil)
        expectEqual(editor.file.record(mine)?.box, edge)
        expect(editor.file.record(b)?.box?.intersects(edge) == false, "clear of it: \(boxes(editor))")
        // Dragged mostly in: in, and whole inside, the frame as it was.
        editor.transact("Move") { transaction in
            let box = transaction.document[b]?.box ?? .zero
            transaction.translate([b], by: CGPoint(x: edge.minX + 40 - box.minX, y: edge.minY + 60 - box.minY))
            _ = transaction.settle([b])
        }
        expectEqual(editor.file.record(b)?.container, mine)
        expectEqual(editor.file.record(mine)?.box, edge)
        expect(editor.file.record(b)?.box.map(edge.contains) == true, "nudged in: \(boxes(editor))")
    },
    test("a lock the document gave and gives no longer comes off; one a person put on, or a locked frame's, still refuses") {
        let editor = emptyEditor()
        func said(_ props: [String: JSON], frame: [String: JSON] = [:]) -> [JSON] {
            var f = node("f", "frame", "F", at: [0, 0], size: [400, 400])
            f["props"] = .object(["title": "F"].merging(frame) { $1 })
            return [f, ["key": "a", "kind": "sticky-note", "in": "f", "props": .object(["title": "A"].merging(props) { $1 }), "place": ["at": [40, 60]]]]
        }
        @MainActor func refused(_ nodes: [JSON], _ why: String) {
            let document = (["drawing": "Connected", "nodes": .array(nodes)] as JSON).compactText
            do {
                _ = try apply(document: document, dryRun: false, on: nil, program: "canvas", in: editor)
                expect(false, why)
            } catch {
                expectEqual(error.first.reason, "read_only", error.message)
            }
        }
        _ = try placed(said(["text": "One", "locked": true]), editor)
        guard let a = recorded("a", editor), let f = recorded("f", editor) else { return expect(false, "drawn") }
        _ = try placed(said(["text": "Two"]), editor)
        expectEqual([editor.file.record(a)?.propertiesJSON?["locked"], editor.file.record(a)?.propertiesJSON?["text"]], [nil, "Two"])
        // The frame's and the card's lock together, and the card's text.
        _ = try placed(said(["text": "Two", "locked": true], frame: ["locked": true]), editor)
        _ = try placed(said([:]), editor)
        expectEqual([editor.file.record(a)?.propertiesJSON?["locked"], editor.file.record(f)?.propertiesJSON?["locked"]], [nil, nil])
        expectEqual(editor.file.record(a)?.propertiesJSON?["text"], "")
        // A person's.
        _ = try placed(said(["text": "One"]), editor)
        editor.transact("Lock") { $0.update(a) { $0[LockedProperty.self] = true } }
        refused(said([:]), "a person locked it")
        editor.transact("Unlock") { $0.update(a) { $0[LockedProperty.self] = nil } }
        _ = try placed(said(["text": "One", "locked": true]), editor)
        editor.transact("Lock") { $0.update(f) { $0[LockedProperty.self] = true } }
        refused(said(["text": "One"]), "the frame is locked, so its card's lock stays")
    },
    test("a schema the document stops giving is taken off") {
        let editor = emptyEditor()
        func said(_ props: [String: JSON]) -> [JSON] {
            [["key": "t", "kind": "sticky-note", "props": .object(["title": "Order"].merging(props) { $1 }), "place": ["at": [0, 0]]]]
        }
        _ = try placed(said(["schema": "{\"type\": \"object\"}"]), editor)
        guard let t = recorded("t", editor) else { return expect(false, "drawn") }
        _ = try placed(said([:]), editor)
        expectEqual(editor.file.record(t)?.propertiesJSON?["schema"], nil)
        expectEqual(dids(try placed(said([:]), editor), "nodes"), ["unchanged"])
    },
    test("a property the document stops giving is taken off, unless a person changed it since") {
        let editor = emptyEditor()
        let type = node("t", "sticky-note", "Order", at: [900, 0])
        func said(_ props: [String: JSON]) -> [JSON] {
            var schema = type
            schema["props"] = ["title": "Order", "schema": "{\"type\": \"object\"}"]
            return [schema, ["key": "a", "kind": "sticky-note", "props": .object(["title": "A"].merging(props) { $1 }), "place": ["at": [0, 0]]]]
        }
        let all: [String: JSON] = ["text": .string(String(repeating: "word ", count: 140)), "color": "red", "is": "Order"]
        _ = try placed(said(all), editor)
        guard let a = recorded("a", editor) else { return expect(false, "drawn") }
        let tall = editor.file.record(a)?.box?.height ?? 0
        _ = try placed(said([:]), editor)
        let props = editor.file.record(a)?.propertiesJSON
        expectEqual([props?["text"] ?? "", props?["color"], props?["is"]], ["", nil, nil], "\(String(describing: props))")
        expect((editor.file.record(a)?.box?.height ?? tall) < tall, "as tall as it reads now")
        expectEqual(dids(try placed(said([:]), editor), "nodes"), ["unchanged", "unchanged"])
        // One a person changed since is theirs.
        _ = try placed(said(all), editor)
        editor.transact("Retype") { $0.update(a, as: StickyNote.self) { $0.props.text = "Theirs" } }
        for _ in 1...2 {
            _ = try placed(said([:]), editor)
            expectEqual(editor.file.record(a)?.propertiesJSON?["text"], "Theirs")
            expectEqual(editor.file.record(a)?.propertiesJSON?["color"], nil)
        }
    },
    test("ends at rows, pills for a method, a file and a board, one shared across frames, one shown at a size, an arrow that bows") {
        let editor = emptyEditor()
        let result = try applied(edges(), editor)
        expectEqual(dids(result, "edges"), Array(repeating: "created", count: 8), result.compactText)
        guard let store = recorded("class:Store", editor), let file = recorded("file:store", editor), let lib = recorded("lib", editor) else {
            return expect(false, "drawn: \(result.compactText)")
        }
        // A method's pill is its row's: two calls of one card are two pills.
        let save = pill(of: "edge class:View.draw -> class:Store.save", editor), load = pill(of: "edge class:View.draw -> class:Store.load", editor)
        expectEqual(save?.props.target?.id, store)
        expect(save?.props.target?.row != nil && save?.props.target?.row != load?.props.target?.row, "a pill a method: \(pills(editor).map(\.props))")
        expectEqual(pill(of: shared, editor)?.id, save?.id, "shared from another frame")
        expectEqual(pill(of: "edge class:View.reload -> file:store", editor)?.props.target?.id, file, "a pill for a file's frame")
        let card = pill(of: "edge class:View -> lib", editor)
        expectEqual(card?.props.target?.id, lib)
        expectEqual(card?.props.look, .mirror, "the board, shown")
        let side = recorded("side:lib", editor).flatMap { editor.file.record($0)?.box?.origin } ?? .zero
        let room = card.flatMap { editor.frame(inFile: $0.id) } ?? .null
        expectEqual(room.origin, CGPoint(x: side.x + 20, y: side.y + 280), "its room starts where the document says")
        expectEqual(card.map { ($0.props.scale * 620).rounded() }, 240, "as large as the document says: the board's own card is 620 x 290")
        let bow = recorded("edge class:View.draw -> class:Menu.open", editor).flatMap { editor.file.record($0)?.propertiesJSON?["bend"]?.numberValue }
        expectEqual(bow, 60)
        expectEqual(pills(editor).count, 6, "\(pills(editor).map(\.props))")
        editor.undo()
        expectEqual(editor.file.shapeCount, 0, "one step")
    },
    test("drawn again it is unchanged, with no new step; changed, each change lands and nothing else moves") {
        let editor = emptyEditor()
        _ = try applied(edges(), editor)
        let drawn = editor.file
        let again = try applied(edges(), editor)
        expectEqual(dids(again, "edges"), Array(repeating: "unchanged", count: 8), again.compactText)
        expectEqual(dids(again, "nodes"), Array(repeating: "unchanged", count: nodes.count), again.compactText)
        expectEqual(again["deleted"]?.arrayValue?.count, 0)
        expectEqual(editor.file, drawn)
        guard let card = pill(of: "edge class:View -> lib", editor)?.id, let save = pill(of: shared, editor)?.id,
              let load = pill(of: "edge class:View.draw -> class:Store.load", editor)?.id else { return expect(false, "drawn") }
        let changed = try applied(edges(bend: 0, size: nil, load: false), editor)
        expectEqual(changed["deleted"]?.arrayValue?.count, 2, "the call that is gone, and its pill: \(changed.compactText)")
        expectEqual(editor.file.record(load), nil)
        expectEqual(pill(of: shared, editor)?.id, save)
        expectEqual(editor.file.record(card)?.typed(as: Reference.self)?.props.look, .pill, "its name again, where the document gives no size")
        let straight = recorded("edge class:View.draw -> class:Menu.open", editor).flatMap { editor.file.record($0)?.propertiesJSON?["bend"]?.numberValue }
        expectEqual(straight, 0, "straight again where the document says so")
        editor.undo()
        expectEqual(editor.file, drawn, "one undo")
    },
    test("one link drawn each way, one of them bowed by draw itself, is unchanged drawn again") {
        let editor = emptyEditor()
        let both = [edge("class:Menu", nil, "class:View", nil), edge("class:View", nil, "class:Menu", nil)]
        _ = try applied(both, editor)
        let drawn = editor.file
        expectEqual(dids(try applied(both, editor), "edges"), ["unchanged", "unchanged"])
        expectEqual(editor.file, drawn)
    },
    test("a measure says the size every pill is drawn at: a row's, a file's, a board shown large, one shared and one for the start") {
        let editor = emptyEditor()
        let large = edges(size: [640, 320])
        let measured = try JSON(encoding: measure(document: document(large), program: "canvas", in: editor.registry, namesBeyond: editor))
        _ = try applied(large, editor)
        expectEqual(expectPillsDrawn(as: measured, editor), 6, measured.compactText)
    },
    test("so it does of what has no title, which a pill calls by its words, else by what it is") {
        let editor = emptyEditor()
        func bare(_ key: String, _ kind: String, at: [Double], in container: String? = nil, props: JSON = [:]) -> JSON {
            var node: JSON = ["key": .string(key), "kind": .string(kind), "props": props, "place": ["at": .array(at.map(JSON.number))]]
            if let container { node["in"] = .string(container) }
            return node
        }
        let far = "a far longer key than what the pill says", kinds: [(String, String, JSON)] = [
            ("board", "subboard", [:]), ("words", "sticky-note", ["text": "Ship it\nthen rest"]), ("nothing", "sticky-note", [:]),
            ("file", "frame", [:]), ("class", "class", ["methods": "draw()"]),
        ]
        let nodes = [bare("here", "subboard", at: [0, 0]), bare("start", "sticky-note", at: [0, 0], in: "here"), bare("side", "frame", at: [600, 0], in: "here")]
            + kinds.enumerated().map { bare("\(far) \($1.0)", $1.1, at: [600 + 700 * Double($0), 0], props: $1.2) }
        let edges = kinds.enumerated().map { edge("start", nil, "\(far) \($1.0)", nil, pill: pill(20, 60 + 80 * Double($0), in: "side"), channel: "none") }
            + [edge("start", nil, "\(far) class", "draw", pill: pill(20, 600, in: "side"), channel: "none")]
        let text = (["drawing": "Connected", "nodes": .array(nodes), "edges": .array(edges)] as JSON).compactText
        let measured = try JSON(encoding: measure(document: text, program: "canvas", in: editor.registry, namesBeyond: editor))
        _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
        expectEqual(expectPillsDrawn(as: measured, editor), 6, measured.compactText)
    },
    test("drawing over a drawing puts every pill where drawing into an empty file does, whatever frame it moved to") {
        let before = edges()
        var after = edges()
        // The row's pill goes to another frame of its board, and the board's card elsewhere in its own.
        after[1] = edge("class:View", "draw", "class:Store", "save", pill: pill(20, 400, in: "file:menu"))
        after[4] = edge("class:View", nil, "lib", nil, pill: pill(20, 330, in: toStore, size: [240, 160]), channel: "none")
        let over = emptyEditor(), fresh = emptyEditor()
        _ = try applied(before, over)
        _ = try applied(after, over)
        _ = try applied(after, fresh)
        @MainActor func drawn(_ editor: CanvasEditor) -> [String] {
            pills(editor).map { pill in
                let holder = editor.file.record(pill.id)?.container
                let key = editor.file[DrawingsProperty.self].drawings["Connected"]?.shapes[holder?.description ?? ""]?.key ?? "board"
                return "\(pill.props.target?.label ?? "") in \(key) at \(editor.frame(inFile: pill.id) ?? .null) \(pill.props.look)"
            }.sorted()
        }
        expectEqual(drawn(over), drawn(fresh))
    },
    test("a pill goes with its frame when that gets a row shorter and moves, and when another frame comes where it was") {
        let editor = emptyEditor(), save = edge("class:View", "draw", "class:Store", "save", pill: pill(20, 40, in: toStore))
        @MainActor func drawn(_ edges: [JSON], side at: [Double], tall: Double, menu: [Double] = [400, 400]) throws -> JSON {
            let moved: [JSON: JSON] = [.string(toStore): node(toStore, "frame", "Lib →", at: at, size: [500, tall], in: "app"),
                                       "file:menu": node("file:menu", "frame", "Menu.swift", at: menu, size: [400, 200], in: "app")]
            let nodes = nodes.map { $0["key"].flatMap { moved[$0] } ?? $0 }
            return json(try apply(document: (["drawing": "Connected", "nodes": .array(nodes), "edges": .array(edges)] as JSON).compactText, dryRun: false, on: nil, program: "canvas", in: editor))
        }
        func load(_ y: Double) -> JSON { edge("class:View", "reload", "class:Store", "load", pill: pill(20, y, in: toStore)) }
        _ = try drawn([save, load(80)], side: [1000, 0], tall: 136)
        guard let id = pill(of: "edge class:View.reload -> class:Store.load", editor)?.id, let side = recorded(toStore, editor) else { return expect(false, "drawn") }
        for (said, at, menu) in [("shorter", [1300.0, 50], [400.0, 400]), ("shorter, again", [1300, 50], [400, 400]), ("a frame there", [2000, 50], [1300, 0]), ("a frame there, again", [2000, 50], [1300, 0])] {
            let result = try drawn([load(40)], side: at, tall: 96, menu: menu)
            expectEqual(origin(id, editor), CGPoint(x: at[0] + 20, y: at[1] + 40), "\(said): \(result.compactText)")
            expectEqual(editor.file.record(id)?.container, side, said)
            expectEqual(changed(id, editor), [], said)
        }
    },
    test("a pill a person put in a frame that the document drops, or takes to another board, goes back where the document has it; a locked one stays") {
        let elsewhere = nodes.map { $0["key"] == "file:menu" ? node("file:menu", "frame", "Menu.swift", at: [400, 400], size: [400, 200], in: "lib") : $0 }
        let without = nodes.filter { !["file:menu", "class:Menu"].contains($0["key"]?.stringValue) }
        for (how, nodes, isLocked) in [("dropped", without, false), ("elsewhere", elsewhere, false), ("dropped, locked", without, true)] {
            let editor = emptyEditor()
            _ = try applied(linked(), editor)
            guard let put = pill(of: link, editor)?.id, let app = editor.file.board(containing: put), let side = recorded(toStore, editor),
                  let menu = recorded("file:menu", editor), let room = editor.file.record(menu)?.box else { return expect(false, "drawn") }
            let there = CGPoint(x: room.minX + 20, y: room.minY + 140)
            editor.transact(on: app, "Move") { transaction in
                transaction.moveBox(put, to: there)
                transaction.setContainer(put, to: menu)
                if isLocked { transaction.update(put) { $0[LockedProperty.self] = true } }
            }
            let text = (["drawing": "Connected", "nodes": .array(nodes), "edges": .array(linked())] as JSON).compactText
            for round in 1...2 {
                let result = "\(how), round \(round): \(json(try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)).compactText)"
                guard let pill = pill(of: link, editor)?.id else { return expect(false, result) }
                expectEqual(editor.file.board(containing: pill), app, result)
                expectEqual(editor.file.record(pill)?.container, isLocked ? nil : side, result)
                expectEqual(origin(pill, editor), isLocked ? there : CGPoint(x: 1020, y: 60), result)
                expectEqual(changed(pill, editor).contains("moved"), isLocked, result)
                expectEqual(references(editor), 1, result)
            }
        }
    },
    test("a row the document writes no longer is taken off, a person's row stays, and the shape is as tall as measure says") {
        let editor = emptyEditor()
        func document(_ first: String, _ columns: String, _ endpoints: String) -> String {
            let table: JSON = ["key": "t", "kind": "table", "props": ["title": "t", "columns": .string(columns)], "place": ["at": [400, 0]]]
            let api: JSON = ["key": "a", "kind": "api", "props": ["title": "A", "endpoints": .string(endpoints)], "place": ["at": [900, 0]]]
            return (["drawing": "Connected", "nodes": [node("c", "class", "C", at: [0, 0], methods: first), table, api]] as JSON).compactText
        }
        @MainActor func drawn(_ text: String, on editor: CanvasEditor) throws -> JSON {
            json(try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor))
        }
        @MainActor func rows(_ key: String, _ editor: CanvasEditor) -> [String] {
            recorded(key, editor).flatMap { editor.file.record($0) }.flatMap { editor.registry.parts(of: $0) }?.map(\.name) ?? []
        }
        _ = try drawn(document("first()\nkeep()\nlast()", "id uuid pk\nold text", "GET /old\nGET /keep"), on: editor)
        // A person adds a method of their own.
        guard let id = recorded("c", editor) else { return expect(false, "drawn") }
        _ = try draw(script: "class \(ShapeName.idMark)\(id) methods: \"mine()\"", dryRun: false, reveal: false, program: "canvas", in: editor)
        let next = document("last()\nsecond()\nkeep()", "id uuid pk\nnew text", "GET /new\nGET /keep")
        let result = try drawn(next, on: editor)
        // Mine came after last(), which the document has first now.
        expectEqual(rows("c", editor), ["last", "mine", "second", "keep"], result.compactText)
        expectEqual(rows("t", editor), ["id", "new"])
        expectEqual(rows("a", editor), ["GET /new", "GET /keep"], "moved")
        let height = try JSON(encoding: measure(document: next, program: "canvas", in: editor.registry, namesBeyond: editor))["nodes"]?["t"]?["size"]?.arrayValue?.last?.numberValue
        expectEqual(recorded("t", editor).flatMap { editor.frame(inFile: $0) }.map { Double($0.height) }, height)
        expectEqual(dids(try drawn(next, on: editor), "nodes"), ["unchanged", "unchanged", "unchanged"])
        expectEqual(rows("c", editor), ["last", "mine", "second", "keep"], "and again")
    },
    test("a pill says which of its containers open a board by where each is, so one measures as wide as it is drawn where a frame is called as the card around it is") {
        let editor = emptyEditor()
        let nodes: [JSON] = [node("card", "subboard", "Team", at: [0, 0]), node("outer", "frame", "Tools", at: [0, 0], size: [900, 700], in: "card"),
                             node("inner", "frame", "Team", at: [40, 60], size: [700, 500], in: "outer"), node("far", "class", "Store", at: [80, 120], in: "inner"),
                             node("near", "class", "View", at: [600, 0])]
        let drawn: JSON = ["at": [600, 300], "for": "far"]
        let text = (["drawing": "Connected", "nodes": .array(nodes), "edges": [edge("near", nil, "far", nil, pill: drawn, channel: "none")]] as JSON).compactText
        let measured = try JSON(encoding: measure(document: text, program: "canvas", in: editor.registry, namesBeyond: editor))["pills"]?.arrayValue?.first?["size"]
        _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
        let pill = editor.file[.root].shapes.first { $0.kind == "reference" }
        let box = pill.flatMap { editor.frame(inFile: $0.id) }
        expectEqual(measured, box.map { [.number(Double($0.width)), .number(Double($0.height))] })
    },
    test("a pill for what is in a person's frame names it, and measures as wide as it is drawn") {
        // The document leaves the card on the board, or has a frame of its own round it now: there first, or where it had another.
        for (was, isBanded) in [(nil, false), (nil, true), ("first", true)] as [(String?, Bool)] {
            let editor = emptyEditor()
            func document(_ edges: [JSON], isBanded: Bool = false, _ key: String = "band") -> String {
                let band = node(key, "frame", "Uses", at: [-60, -60], size: [500, 400])
                let y = node("y", "subboard", "Y", at: isBanded ? [60, 60] : [0, 0], in: isBanded ? key : nil), here = node("here", "subboard", "Here", at: [800, 0])
                let nodes = (isBanded ? [band] : []) + [y, here, node("far", "class", "Store", at: [0, 0], in: "y"), node("near", "class", "View", at: [0, 0], in: "here")]
                return (["drawing": "Connected", "nodes": .array(nodes), "edges": .array(edges)] as JSON).compactText
            }
            _ = try apply(document: was.map { document([], isBanded: true, $0) } ?? document([]), dryRun: false, on: nil, program: "canvas", in: editor)
            guard let y = recorded("y", editor) else { return expect(false, "drawn") }
            let mine = try frame(round: [y], in: editor)
            editor.transact("Name") { transaction in
                transaction.update(mine) { $0[TitleProperty.self] = "What the team is proudest of" }
                if let was { transaction.setContainer(mine, to: recorded(was, editor)) }
            }
            let linked = document([edge("near", nil, "far", nil, pill: ["at": [600, 300]], channel: "none")], isBanded: isBanded)
            let measured = try JSON(encoding: measure(document: linked, program: "canvas", in: editor.registry, namesBeyond: editor))["pills"]?.arrayValue?.first?["size"]
            let plain = try JSON(encoding: measure(document: linked, program: "canvas", in: editor.registry, namesBeyond: nil))["pills"]?.arrayValue?.first?["size"]
            _ = try apply(document: linked, dryRun: false, on: nil, program: "canvas", in: editor)
            expectEqual(editor.file.record(y)?.container, mine)
            let box = pills(editor).first.flatMap { editor.frame(inFile: $0.id) }
            expectEqual(measured, box.map { [.number(Double($0.width)), .number(Double($0.height))] })
            expect(measured != plain, "wider for the name of the frame: \(measured?.compactText ?? "") \(plain?.compactText ?? "")")
        }
    },
    test("a pill a person expands stays expanded however often the same document is applied, and reads as changed") {
        let editor = emptyEditor()
        let whole = [edge("class:View", nil, "lib", nil, pill: pill(20, 280, in: toStore), channel: "none")]
        _ = try applied(whole, editor)
        guard let board = recorded("lib", editor), let card = pills(editor).first(where: { $0.props.target?.id == board })?.id else { return expect(false, "a pill for the board") }
        guard let app = editor.file.board(containing: card), var mirrored = editor.file.record(card), let board = editor.file.record(board)?.id,
              let size = editor.frame(inFile: board)?.size else { return expect(false, "drawn") }
        expect(editor.registry.standIns.showCard(&mirrored, of: size, at: .first) != nil, "expanded")
        editor.transact(on: app, "Expand") { transaction in transaction.update(card) { $0 = mirrored } }
        for round in 1...3 {
            let again = try applied(whole, editor)
            expectEqual(editor.file.record(card)?.typed(as: Reference.self)?.props.look, .mirror, "round \(round) \(again.compactText)")
            expect(changed(card, editor).contains("look"), "round \(round) \(changed(card, editor))")
        }
    },
    test("what a person changed reads as changed until the document says the same, and a document that says another thing wins") {
        let editor = emptyEditor()
        func document(_ at: [Double], _ title: String) -> String {
            (["drawing": "Connected", "nodes": [node("c", "class", title, at: at, methods: "a()")]] as JSON).compactText
        }
        @MainActor func drawn(_ text: String) throws { _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor) }
        try drawn(document([0, 0], "C"))
        guard let id = recorded("c", editor) else { return expect(false, "drawn") }
        _ = try draw(script: "class \(ShapeName.idMark)\(id) title: \"Mine\"", dryRun: false, reveal: false, program: "canvas", in: editor)
        editor.transact("Move") { $0.translate([id], by: CGPoint(x: 50, y: 30)) }
        let said = changed(id, editor)
        expect(said.contains("moved") && said.contains("title"), "\(said)")
        // Written where and as the person has it, as a redraw that keeps their shapes writes it.
        for round in 1...2 {
            try drawn(document([50, 30], "Mine"))
            expectEqual(changed(id, editor), [], "round \(round)")
        }
        try drawn(document([400, 0], "Theirs"))
        expectEqual(changed(id, editor), [], "the document's own word again")
    },
    test("a pill whose arrow a person deleted takes the arrow drawn again, expanded or locked as it is, and goes with the link") {
        for locked in [false, true] {
            let editor = emptyEditor()
            let edges = [edge("class:View", nil, "lib", nil, pill: pill(20, 280, in: toStore), channel: "none")]
            _ = try applied(edges, editor)
            guard let id = pills(editor).first?.id, let app = editor.file.board(containing: id), let lib = recorded("lib", editor),
                  var changed = editor.file.record(id), let size = editor.frame(inFile: lib)?.size else { return expect(false, "drawn") }
            expect(editor.registry.standIns.showCard(&changed, of: size, at: .first) != nil, "expanded")
            if locked { changed[LockedProperty.self] = true }
            let arrows = editor.file[app].shapes.filter { $0.kind.rawValue == "arrow" }.map(\.id)
            editor.transact(on: app, "Change") {
                $0.delete(Set(arrows))
                $0.update(id) { $0 = changed }
            }
            for round in 1...2 {
                _ = try applied(edges, editor)
                expectEqual(references(editor), 1, "one all along, locked \(locked) round \(round)")
                expectEqual(editor.file[app].shapes.filter { $0.kind.rawValue == "arrow" }.count, 1, "round \(round)")
            }
            expectEqual(editor.file.record(id)?.typed(as: Reference.self)?.props.look, .mirror, "as the person had it")
            if locked { editor.transact(on: app, "Unlock") { $0.update(id) { $0[LockedProperty.self] = false } } }
            _ = try applied([], editor)
            expectEqual(references(editor), 0, "none left")
        }
    },
    test("a row a person and then the document say the same is the document's to take off, and no longer reads as changed") {
        let editor = emptyEditor()
        func document(_ kind: String, _ props: JSON) -> String {
            (["drawing": "Connected", "nodes": [["key": "c", "kind": .string(kind), "props": props, "place": ["at": [0, 0]]]]] as JSON).compactText
        }
        @MainActor func drawn(_ kind: String, _ props: JSON) throws { _ = try apply(document: document(kind, props), dryRun: false, on: nil, program: "canvas", in: editor) }
        @MainActor func rows(_ id: ShapeID) -> [String] { editor.file.record(id).flatMap { editor.registry.parts(of: $0) }?.map(\.name) ?? [] }
        try drawn("class", ["title": "C", "methods": "a()"])
        guard let id = recorded("c", editor) else { return expect(false, "drawn") }
        _ = try draw(script: "class \(ShapeName.idMark)\(id) methods: \"b()\"", dryRun: false, reveal: false, program: "canvas", in: editor)
        expectEqual(rows(id), ["a", "b"])
        try drawn("class", ["title": "C", "methods": "a()\nb()"])
        try drawn("class", ["title": "C", "methods": "a()\nb()"])
        try drawn("class", ["title": "C", "methods": "a()"])
        expectEqual(rows(id), ["a"])
    },
    test("a table's column a person retyped as the document then does goes when the document drops it") {
        let editor = emptyEditor()
        @MainActor func drawn(_ columns: String) throws {
            let text = (["drawing": "Connected", "nodes": [["key": "t", "kind": "table", "props": ["title": "T", "columns": .string(columns)], "place": ["at": [0, 0]]]]] as JSON).compactText
            _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
        }
        try drawn("id uuid pk\nname text")
        guard let id = recorded("t", editor) else { return expect(false, "drawn") }
        _ = try draw(script: "table \(ShapeName.idMark)\(id) columns: \"name int\"", dryRun: false, reveal: false, program: "canvas", in: editor)
        try drawn("id uuid pk\nname int")
        try drawn("id uuid pk")
        expectEqual(editor.file.record(id).flatMap { editor.registry.parts(of: $0) }?.map(\.name), ["id"])
    },
    test("a title a person wrote that the document then says is no change") {
        let editor = emptyEditor()
        @MainActor func drawn(_ title: String) throws {
            let text = (["drawing": "Connected", "nodes": [node("c", "class", title, at: [0, 0], methods: "a()")]] as JSON).compactText
            _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
        }
        try drawn("Old")
        guard let id = recorded("c", editor) else { return expect(false, "drawn") }
        _ = try draw(script: "class \(ShapeName.idMark)\(id) title: \"New\"", dryRun: false, reveal: false, program: "canvas", in: editor)
        expect(changed(id, editor).contains("title"), "\(changed(id, editor))")
        try drawn("New")
        try drawn("New")
        expectEqual(changed(id, editor), [])
    },
    test("a pill shared by a link into its shape and one out of it: the same document again changes nothing") {
        let editor = emptyEditor()
        let edges = [
            edge("file:view", nil, "class:Store", "save", pill: pill(20, 60, in: "side:app", for: "file:view")),
            edge("class:Store", "load", "file:view", nil, pill: ["share": "class:Store"], channel: "none"),
        ]
        _ = try applied(edges, editor)
        expectEqual(references(editor), 1, "one pill for both")
        for round in 1...2 {
            let again = try applied(edges, editor)
            expect((dids(again, "nodes") + dids(again, "edges")).allSatisfy { $0 == "unchanged" }, "round \(round) \(again.compactText)")
        }
    },
    test("a pill left with no arrow that stands for something else now is not drawn into, and goes") {
        for retargeted in [true, false] {
            let editor = emptyEditor()
            func keyed(_ target: String, _ row: String, _ pill: JSON?) -> JSON {
                var edge = edge("class:View", "draw", target, row, pill: pill)
                if case .object(var members) = edge {
                    members["key"] = "k"
                    edge = .object(members)
                }
                return edge
            }
            let first = [keyed("class:Store", "save", pill(20, 60, in: toStore))]
            _ = try applied(first, editor)
            guard let id = pills(editor).first?.id, let app = editor.file.board(containing: id), let menu = recorded("class:Menu", editor) else {
                return expect(false, "drawn")
            }
            let arrows = editor.file[app].shapes.filter { $0.kind.rawValue == "arrow" }.map(\.id)
            editor.transact(on: app, "Change") {
                if retargeted { $0.update(id, as: Reference.self) { $0.props.target = ReferenceTarget(id: menu, label: "Menu") } }
                $0.delete(Set(arrows))
            }
            let next = retargeted ? first : [keyed("class:Menu", "open", nil)]
            _ = try applied(next, editor)
            let again = try applied(next, editor)
            expect(dids(again, "edges").allSatisfy { $0 == "unchanged" }, "\(retargeted) \(again.compactText)")
            expectEqual(editor.file[app].shapes.filter { $0.kind.rawValue == "arrow" }.count, 1, "retargeted \(retargeted)")
            expectEqual(references(editor), retargeted ? 1 : 0, "retargeted \(retargeted)")
            if retargeted { expectEqual(pills(editor).first?.props.target?.id, recorded("class:Store", editor), "the document's end") }
        }
    },
    test("rows a document puts in another order are recorded in it: the same document again writes nothing") {
        let editor = emptyEditor()
        @MainActor func drawn(_ methods: String) throws {
            let text = (["drawing": "Connected", "nodes": [node("c", "class", "C", at: [0, 0], methods: methods)]] as JSON).compactText
            _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
        }
        try drawn("a()\nb()")
        try drawn("b()\na()")
        let file = editor.file
        try drawn("b()\na()")
        expect(editor.file == file, "nothing written")
    },
    test("a card a person gave a size measures at it as the file has it, and as it is once the document adds to it") {
        let long = "words enough for some lines of it, and then some more of them"
        let cards: [(kind: String, first: JSON, then: JSON)] = [
            ("sticky-note", ["text": .string(long)], ["text": .string(Array(repeating: long, count: 9).joined(separator: "\n"))]),
            ("subboard", [:], ["description": .string(long)]),
            ("class", ["methods": "one()\ntwo(of: Int) -> String"], ["methods": "one()\ntwo(of: Int) -> String\nthree(_ words: [String], by: Int) -> [String: Int]\nfour()\nfive()\nsix()"]),
            ("table", ["columns": "id uuid pk\nname text"], ["columns": "id uuid pk\nname text\nsome_longer_name_of_a_column text\nat date\nby text"]),
            ("api", ["endpoints": "GET /orders\nPOST /orders"], ["endpoints": "GET /orders\nPOST /orders\nDELETE /orders/{id}/lines/{line}\nGET /customers"]),
        ]
        for (kind, first, then) in cards {
            // A card of the kit's is as tall as its rows, whoever made it wide.
            let isRows = ["class", "table", "api"].contains(kind)
            for (wider, taller) in [(1.3, 1), (0.8, 1)] + (isRows ? [] : [(1, 1.4), (1.2, 0.8)]) {
                let editor = emptyEditor(), what = "\(kind), \(wider) by \(taller)"
                func document(_ props: JSON, _ size: CGSize? = nil) -> String {
                    var node: JSON = ["key": "a", "kind": .string(kind), "props": props, "place": ["at": [0, 0]]]
                    node["props"]?["title"] = "Orders"
                    if let size { node["place"] = ["at": [0, 0], "size": [.number(size.width), .number(size.height)], "held": ["size"]] }
                    return (["drawing": "Connected", "nodes": [node]] as JSON).compactText
                }
                @MainActor func measured(_ text: String) throws -> CGSize? {
                    let found: DocumentMeasure = try measure(document: text, program: "canvas", in: editor.registry, namesBeyond: editor)
                    let answer = try JSON(encoding: found)
                    guard let size = answer["nodes"]?["a"]?["size"]?.arrayValue?.compactMap(\.numberValue), size.count == 2 else { return nil }
                    return CGSize(width: size[0], height: size[1])
                }
                _ = try apply(document: document(first), dryRun: false, on: nil, program: "canvas", in: editor)
                guard let a = recorded("a", editor), let was = editor.file.record(a)?.box?.size else { return expect(false, "drawn") }
                editor.transact("Resize") { $0.update(a) { $0.box?.size = CGSize(width: (was.width * wider).rounded(), height: (was.height * taller).rounded()) } }
                let size = editor.file.record(a)?.box?.size ?? .zero
                expectEqual(try measured(document(first, size)), size, what)
                let more = try measured(document(then, size))
                _ = try apply(document: document(then, size), dryRun: false, on: nil, program: "canvas", in: editor)
                expectEqual(more, editor.file.record(a)?.box?.size, "\(what), with more in it")
                expectEqual(more?.width, size.width, "\(what), as wide")
                // (A note made taller alone is as tall as its words by now, as anyone's would be.)
                if wider != 1 { expectEqual(changed(a, editor), ["resized"], what) }
                let file = editor.file
                _ = try apply(document: document(then, more ?? size), dryRun: false, on: nil, program: "canvas", in: editor)
                expectEqual(editor.file, file, "\(what), drawn again")
            }
        }
    },
    test("a width a person set stays theirs when the document adds rows, and each number of a box is weighed alone") {
        let editor = emptyEditor()
        @MainActor func drawn(_ methods: String) throws {
            let text = (["drawing": "Connected", "nodes": [node("c", "class", "C", at: [0, 0], methods: methods)]] as JSON).compactText
            _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
        }
        try drawn("a()")
        guard let id = recorded("c", editor), let box = editor.file.record(id)?.box else { return expect(false, "drawn") }
        editor.transact("Widen") { $0.update(id) { $0.box = CGRect(origin: box.origin, size: CGSize(width: box.width + 90, height: box.height)) } }
        expectEqual(changed(id, editor), ["resized"])
        try drawn("a()\nb()\nc()")
        expectEqual(changed(id, editor), ["resized"])
    },
    test("a person's move of a shape the document doesn't place stays theirs when the document moves its frame") {
        let editor = emptyEditor()
        @MainActor func drawn(_ x: Double) throws {
            let nodes: [JSON] = [
                node("f", "frame", "F", at: [x, 0], size: [500, 400]),
                ["key": "c", "kind": "class", "in": "f", "props": ["title": "C", "methods": "a()"]],
            ]
            _ = try apply(document: (["drawing": "Connected", "nodes": .array(nodes)] as JSON).compactText, dryRun: false, on: nil, program: "canvas", in: editor)
        }
        try drawn(0)
        guard let id = recorded("c", editor) else { return expect(false, "drawn") }
        editor.transact("Move") { $0.translate([id], by: CGPoint(x: 30, y: 20)) }
        try drawn(700)
        expectEqual(changed(id, editor), ["moved"])
    },
    test("a kind a person turned is no change once a document says that kind") {
        let editor = emptyEditor()
        @MainActor func drawn(_ kind: String) throws {
            let text = (["drawing": "Connected", "nodes": [node("f", kind, "F", at: [0, 0], size: [500, 400])]] as JSON).compactText
            _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
        }
        try drawn("frame")
        guard let id = recorded("f", editor) else { return expect(false, "drawn") }
        expect(editor.transforms?.turn([id], into: Subboard.kind) == true, "turned")
        try drawn("subboard")
        try drawn("subboard")
        expectEqual(changed(id, editor), [])
    },
    test("what place.held says a person put somewhere stays there and theirs, run after run, until the document says it unheld") {
        let editor = emptyEditor()
        func document(_ held: [String]?, frames: Bool = true) -> String {
            func kept(_ key: String, _ at: [Double]) -> JSON {
                var place: [String: JSON] = ["at": .array(at.map(JSON.number)), "size": [260, 100]]
                if let held { place["held"] = .array(held.map(JSON.string)) }
                return ["key": .string(key), "kind": "class", "in": "f", "props": ["title": .string(key), "methods": "a()"], "place": .object(place)]
            }
            let nodes: [JSON] = [
                node("f", "frame", "F", at: [0, 0], size: [700, 500]), node("g", "frame", "G", at: [900, 0], size: [700, 500]),
                node("lib", "subboard", "Lib", at: [1800, 0]), node("x", "class", "X", at: [40, 60], in: "lib", methods: "a()"),
                kept("moved", [40, 60]), kept("resized", [40, 200]), kept("carried", [340, 60]), kept("far", [340, 200]),
            ]
            return (["drawing": "Connected", "nodes": .array(nodes)] as JSON).compactText
        }
        @MainActor func drawn(_ held: [String]?) throws -> JSON {
            json(try apply(document: document(held), dryRun: false, on: nil, program: "canvas", in: editor))
        }
        _ = try drawn(nil)
        let keys = ["moved", "resized", "carried", "far"]
        let found = keys.compactMap { recorded($0, editor) }
        guard found.count == 4, let g = recorded("g", editor), let lib = recorded("lib", editor) else { return expect(false, "drawn") }
        let (moved, resized, carried, far) = (found[0], found[1], found[2], found[3])
        editor.transact("Move") { $0.translate([moved], by: CGPoint(x: 30, y: 20)) }
        editor.transact("Resize") { $0.update(resized) { $0.box?.size.width += 90 } }
        editor.transact("Carry") {
            $0.translate([carried], by: CGPoint(x: 900, y: 0))
            $0.setContainer(carried, to: g)
        }
        editor.transact("Carry to a board") { _ = $0.move([far], to: BoardID(owner: lib)) }
        @MainActor func now() -> [String] {
            found.map { id in
                let record = editor.file.record(id)
                return "\(editor.file.board(containing: id)?.description ?? "") \(record?.container?.description ?? "") \(record?.box ?? .null) \(changed(id, editor))"
            }
        }
        let theirs = now()
        _ = try drawn(["at", "size", "in"])
        expectEqual(now(), theirs, "once")
        let file = editor.file
        for round in 2...3 {
            _ = try drawn(["in", "at", "size"])
            expectEqual(now(), theirs, "round \(round)")
            expect(editor.file == file, "nothing written, round \(round)")
        }
        expect(changed(moved, editor).contains("moved") && changed(resized, editor).contains("resized") && changed(carried, editor).contains("frame")
            && changed(far, editor).contains("board"), "\(theirs)")
        _ = try drawn([])
        for key in keys {
            guard let id = recorded(key, editor) else { return expect(false, "\(key) gone") }
            expectEqual(changed(id, editor), [], key)
            expectEqual(editor.file.record(id)?.container, recorded("f", editor), key)
        }
        // One a person deleted is drawn anew where the document says, held or not.
        editor.transact("Delete") { $0.delete([moved]) }
        _ = try drawn(["at", "size", "in"])
        guard let anew = recorded("moved", editor), let frame = recorded("f", editor).flatMap({ editor.file.record($0)?.box }) else { return expect(false, "anew") }
        expect(anew != moved, "another shape")
        expectEqual(editor.file.record(anew)?.box?.origin, CGPoint(x: frame.minX + 40, y: frame.minY + 60))
        expectEqual(editor.file.record(anew)?.box?.width, 260)
    },
    test("place.held takes at, size and in alone, on a node alone, and canvas measure pays it no mind") {
        let editor = emptyEditor()
        @MainActor func refused(_ nodes: JSON, _ edges: JSON) -> [String] {
            let text = (["drawing": "Connected", "nodes": nodes, "edges": edges] as JSON).compactText
            do {
                _ = try apply(document: text, dryRun: true, on: nil, program: "canvas", in: editor)
                expect(false, "refused: \(text)")
                return []
            } catch {
                return error.refusals.map(\.message)
            }
        }
        let odd: JSON = [["key": "c", "kind": "class", "place": ["held": ["at", "color"]]]]
        expectEqual(refused(odd, []), ["\"c\": place's held is a list of \"at\", \"size\" and \"in\", and [\"at\",\"color\"] isn't one"])
        let two: JSON = [["key": "c", "kind": "class"], ["key": "d", "kind": "class"]]
        expectEqual(refused(two, [["from": "c", "to": "d", "place": ["held": ["at"]]]]), ["edges[0]: place's held is a node's, and an edge has none"])
        @MainActor func measured(_ place: JSON) throws -> JSON {
            let text = (["drawing": "Connected", "nodes": [["key": "c", "kind": "class", "place": place]]] as JSON).compactText
            return try JSON(encoding: measure(document: text, program: "canvas", in: editor.registry, namesBeyond: editor))
        }
        expectEqual(try measured(["at": [40, 60], "held": ["at"]]), try measured(["at": [40, 60]]))
    },
    test("canvas draw --drawing on a document's shape keeps which rows the document wrote") {
        let editor = emptyEditor()
        func document(_ methods: String) -> String { (["drawing": "Connected", "nodes": [node("c", "class", "C", at: [0, 0], methods: methods)]] as JSON).compactText }
        _ = try apply(document: document("a()\nb()"), dryRun: false, on: nil, program: "canvas", in: editor)
        guard let id = recorded("c", editor) else { return expect(false, "drawn") }
        _ = try draw(script: "class \(ShapeName.idMark)\(id) title: \"C\"", dryRun: false, reveal: false, program: "canvas", drawing: "Connected", in: editor)
        _ = try apply(document: document("a()"), dryRun: false, on: nil, program: "canvas", in: editor)
        expectEqual(editor.file.record(id).flatMap { editor.registry.parts(of: $0) }?.map(\.name), ["a"])
    },
    test("canvas measure says the edge whose pill has a size nothing shows, in apply's words") {
        let editor = emptyEditor()
        let text = document([edge("class:View", "draw", "class:Store", "save", pill: pill(20, 60, in: toStore, size: [200, 100]))])
        let measured = try JSON(encoding: measure(document: text, program: "canvas", in: editor.registry, namesBeyond: editor))
        let said = measured["edges"]?.arrayValue?.first?["refused"]?["message"]?.stringValue
        do {
            _ = try apply(document: text, dryRun: true, on: nil, program: "canvas", in: editor)
            expect(false, "apply refuses it")
        } catch {
            expectEqual(said, (error as? DocumentError)?.refusals.first?.message)
        }
    },
    test("an edge that gives up making a pill others share leaves them the pill") {
        let editor = emptyEditor()
        _ = try applied(edges(), editor)
        guard let save = pill(of: shared, editor)?.id else { return expect(false, "drawn") }
        // Menu's call makes the pill now, and View's two calls are gone from the side.
        var next = edges().filter { !($0["to"] == "class:Store" && $0["toRow"] == "save" && $0["from"] != "file:view") }
        next.append(edge("class:Menu", "open", "class:Store", "save", pill: pill(20, 60, in: toStore)))
        let result = try applied(next, editor)
        expectEqual(pill(of: shared, editor)?.id, save, "the same pill: \(result.compactText)")
        expect(editor.file.record(save) != nil)
        expectEqual(dids(try applied(next, editor), "edges"), Array(repeating: "unchanged", count: next.count))
    },
    test("a row that isn't there is refused by its node's key, in the app's words, and nothing is drawn") {
        let editor = emptyEditor()
        do {
            _ = try applied([edge("class:View", "draw", "class:Menu", "close")], editor)
            expect(false, "refused")
        } catch let error as DocumentError {
            expectEqual(error.first.key, "class:Menu")
            expectEqual(error.first.edge, 0)
            expectEqual(error.reason, "unknown_row")
            expectEqual(error.message, #""class:Menu" has no row called "close""#)
        }
        expectEqual(editor.file.shapeCount, 0)
    },
    test("a measure refuses an edge through a pill as apply would, and takes an edge at a row whose name isn't a plain word") {
        let editor = emptyEditor()
        let twin = node("class:Twin", "class", "Twin", at: [0, 600], in: "app", methods: "count\u{200B}()\ncount()")
        let toLib = edge("class:View", "draw", "lib", nil, pill: pill(20, 60, in: toStore))
        let odd = edge("class:Twin", "count\u{200B}", "class:Menu", "open")
        let text = (["drawing": "Connected", "nodes": .array(nodes + [twin]), "edges": [toLib, odd]] as JSON).compactText
        let measured = try JSON(encoding: measure(document: text, program: "canvas", in: editor.registry, namesBeyond: editor))
        let refused = measured["edges"]?.arrayValue ?? []
        expectEqual(refused.compactMap { $0["edge"]?.numberValue }, [0], measured.compactText)
        expectEqual(refused.first?["refused"]?["reason"], "no_channel", measured.compactText)
        do {
            _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
            expect(false, "apply refuses it too")
        } catch let error as DocumentError {
            expectEqual(error.first.edge, 0, error.message)
        }
    },
    test("a measure says where an arrow to a shape as a whole comes in, for a kind that has a place for one, and it is drawn there") {
        let editor = emptyEditor()
        func rows(_ key: String, _ kind: String, _ word: String, _ rows: String, at: [Double], in container: String? = nil) -> JSON {
            var node: JSON = ["key": .string(key), "kind": .string(kind), "props": ["title": .string(key), word: .string(rows)], "place": ["at": .array(at.map(JSON.number))]]
            if let container { node["in"] = .string(container) }
            return node
        }
        let whole = ["class", "api", "table", "note", "file"]
        let nodes = [rows("class", "class", "methods", "draw()\nreload()\nclose()", at: [0, 0]), rows("api", "api", "endpoints", "GET /a\nPOST /b", at: [0, 400]),
                     rows("table", "table", "columns", "id uuid pk\nname text", at: [0, 800]), node("note", "sticky-note", "note", at: [0, 1200]),
                     node("file", "frame", "file", at: [0, 1600], size: [400, 200]), node("side", "frame", "Lib", at: [1000, 0], size: [500, 700]),
                     node("lib", "subboard", "Lib", at: [2000, 0]), rows("store", "class", "methods", "save()", at: [0, 0], in: "lib")]
        let edges = whole.map { edge($0, nil, "store", nil, pill: pill(20, 60, in: "side"), channel: "none") }
        let text = (["drawing": "Connected", "nodes": .array(nodes), "edges": .array(edges)] as JSON).compactText
        let measured = try JSON(encoding: measure(document: text, program: "canvas", in: editor.registry, namesBeyond: editor))
        _ = try apply(document: text, dryRun: false, on: nil, program: "canvas", in: editor)
        let level = { (key: String) in measured["nodes"]?[key]?["level"] }
        expectEqual(whole.map { level($0)?["always"] }, [true, true, false, nil, nil], "the line a class or an API has over its rows; a table's first row, for a line that is level")
        for key in whole {
            guard let y = level(key)?["y"]?.numberValue else { continue }
            let frame = try require(recorded(key, editor).flatMap { editor.frame(inFile: $0) })
            let arrow = try require(recorded("edge \(key) -> store", editor).flatMap { editor.shapeContext.geometry(of: $0) }, key)
            expectEqual(arrow.outline.first, CGPoint(x: frame.maxX, y: frame.minY + y), key)
        }
    },
    test("a measure says each row an edge names, the pills where they would sit, a row's among them, and the edges refused") {
        let editor = emptyEditor()
        let text = document(edges())
        let measured = try JSON(encoding: measure(document: text, program: "canvas", in: editor.registry, namesBeyond: editor))
        let view = measured["nodes"]?["class:View"]
        let draw = view?["rows"]?["draw"]?.numberValue ?? 0, reload = view?["rows"]?["reload"]?.numberValue ?? 0
        expectEqual(reload - draw, 24, "a row's height apart: \(view?.compactText ?? "")")
        expect(draw > 0 && draw < 80, "from the top of its room: \(draw)")
        let said = measured["pills"]?.arrayValue ?? []
        func found(_ target: String, _ row: String?, _ from: String) -> JSON? {
            said.first { $0["target"]?.stringValue == target && $0["row"]?.stringValue == row && $0["from"]?.stringValue == from }
        }
        expectEqual(said.count, 6, said.map(\.compactText).joined(separator: "\n"))
        expect(found("class:Store", "save", "side:lib") != nil && found("class:Store", "load", "side:lib") != nil, "a method's: \(said.map(\.compactText))")
        expect(found("file:store", nil, "side:lib") != nil, "a file's")
        expect(found("file:view", nil, "side:app") != nil, "for the start")
        let card = found("lib", nil, "side:lib")?["size"]?.arrayValue?.compactMap(\.numberValue) ?? []
        expect(card.count == 2 && card[0] >= 240 && card[1] > 150, "the room a board shown takes, name and all: \(card)")
        expectEqual(measured["edges"]?.arrayValue?.count, 0, measured["edges"]?.compactText ?? "")
        let missing = try JSON(encoding: measure(document: document([edge("class:View", "close", "class:Menu", "open")]), program: "canvas",
                                                 in: editor.registry, namesBeyond: editor))
        expectEqual(missing["edges"]?.arrayValue?.first?["refused"]?["reason"], "unknown_row", missing.compactText)
        // Without places, as `digest sides` writes it, and of a board that has the drawing on it: the same answer.
        _ = try applied(edges(), editor)
        let again = try JSON(encoding: measure(document: text, program: "canvas", in: editor.registry, namesBeyond: editor))
        expectEqual(again["nodes"], measured["nodes"])
        expectEqual(again["pills"], measured["pills"])
    },
])
