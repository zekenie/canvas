import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasUI
import Foundation
import Frames
import Locking
import Publishing
import References
import Selection
import ShippedTesting
import SkillTesting
import Subboards
import TestKit
import Titles

// The canvas-digest skill (.claude/skills/canvas-digest), end to end. The tool's own unit tests, which hold what is drawn and where, run under the system jsc:
// SkillToolsTests. Here `digest all` runs as an agent runs it, with `canvas` as built (CANVAS_CLI) against this test's own command server (CANVAS_SOCKET), and the
// board is held to the document the tool gave `canvas apply` (drawing.json): every shape, arrow and pill where it says, and nothing more.

/// Whether to print what `digest` said in each run (DIGEST_DUMP=1).
private let dumpsDigest = ProcessInfo.processInfo.environment["DIGEST_DUMP"] == "1"

private func fixture(_ name: String) -> URL { digestSkill("tool/test/fixtures/\(name).graph.json") }

/// What the driver printed and where it put its files.
private struct DigestRun {
    let process: ProcessOutput
    let out: URL

    var said: String { process.output + process.error }
    var drawing: JSON { get throws { try json(out.appendingPathComponent("drawing.json")) } }
    var report: JSON { get throws { try json(out.appendingPathComponent("report.json")) } }
    var apply: JSON { get throws { try json(out.appendingPathComponent("results/apply.json")) } }
}

/// What a test draws into: a board open in a window, the command server `digest` reaches it by, and a folder for its files.
private struct Scene {
    let board: BoardDocument
    let server: CommandServer
    let folder: URL
    /// The board the drawing's top goes on, and what says so to `digest`.
    let top: BoardID
    let target: [String]

    @MainActor var editor: CanvasEditor { board.editor }
}

/// Runs `body` with a board open: the drawing goes on the board of a subboard called "Home" on it, or on the board itself.
@MainActor private func withScene(_ name: String, onHome: Bool = true, _ body: (Scene) throws -> Void) throws {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    try configureBoards(pasteboard: pasteboard)
    let board = windowedBoard()
    defer { board.close() }
    let server = try startCommandServer(boards: [board], frontmost: board)
    defer { server.stop() }
    let folder = try scratchFolder(name)
    defer { try? FileManager.default.removeItem(at: folder) }
    var top = BoardID.root, target = ["--board", "\(board.number)"]
    if onHome {
        let made = try canvas(server, ["draw", #"subboard "Home""#] + target)
        expectEqual(made.status, 0, made.error)
        top = BoardID(owner: try require(allRecords(board.editor).first { $0.kind == Subboard.kind }, "the subboard is drawn").id)
        target += ["--on", "Home"]
    }
    try body(Scene(board: board, server: server, folder: folder, top: top, target: target))
}

/// `digest <command> <graph>` as an agent runs it, its files in `run` of the scene's folder; `status`: what it ends with.
@MainActor private func digest(_ graph: URL, _ command: String = "all", in scene: Scene, run name: String = "out", status: Int32 = 0) throws -> DigestRun {
    let out = scene.folder.appendingPathComponent(name)
    let process = try run(digestSkill("digest"), [command, graph.path] + scene.target + ["--out", out.path],
                          environment: ["CANVAS_CLI": builtExecutable("CanvasCLI").path, "CANVAS_SOCKET": scene.server.path], timeout: 280)
    if dumpsDigest { print("── digest \(command) \(graph.lastPathComponent)\n\(process.output)\(process.error)") }
    let ran = DigestRun(process: process, out: out)
    expectEqual(process.status, status, "\(command): \(ran.said)")
    return ran
}

/// A graph document written to a file of the scene's folder.
private func graphFile(_ name: String, _ value: JSON, in scene: Scene) throws -> URL {
    let file = scene.folder.appendingPathComponent("\(name).graph.json")
    try value.compactText.write(to: file, atomically: true, encoding: .utf8)
    return file
}

private func note(_ key: String, in container: String? = nil, _ text: String = "") -> JSON {
    var node: JSON = ["key": .string(key), "kind": "sticky-note", "props": ["title": .string(key), "text": .string(text)]]
    if let container { node["in"] = .string(container) }
    return node
}

private func holder(_ key: String, _ kind: String, in container: String? = nil, stands: Bool = false) -> JSON {
    var node: JSON = ["key": .string(key), "kind": .string(kind), "props": ["title": .string(key)]]
    if let container { node["in"] = .string(container) }
    if stands { node["layout"] = ["stands": true] }
    return node
}

private func classNode(_ key: String, in container: String, _ methods: String) -> JSON {
    ["key": .string(key), "in": .string(container), "kind": "class", "props": ["title": .string(key), "methods": .string(methods)]]
}

/// A call from a method of one type to a method of another.
private func call(_ from: String, _ row: String, _ to: String, _ toRow: String) -> JSON {
    ["from": .string(from), "fromRow": .string(row), "to": .string(to), "toRow": .string(toRow), "props": ["channel": "calls"]]
}

/// Every shape of every board of the file.
@MainActor private func allRecords(_ editor: CanvasEditor) -> [AnyShapeRecord] {
    editor.file.root.shapes + editor.file.children.values.flatMap(\.shapes)
}

/// The whole file, to say a redraw changed nothing: every shape's record.
@MainActor private func snapshot(_ editor: CanvasEditor) -> [ShapeID: AnyShapeRecord] {
    Dictionary(uniqueKeysWithValues: allRecords(editor).map { ($0.id, $0) })
}

private func shapeID(_ value: JSON?) -> ShapeID? { value?.stringValue.flatMap(UUID.init(uuidString:)).map(ShapeID.init) }
private func list(_ value: JSON, _ name: String) -> [JSON] { value[name]?.arrayValue ?? [] }
private func numbers(_ value: JSON?) -> [CGFloat] { (value?.arrayValue ?? []).compactMap(\.numberValue).map { CGFloat($0) } }
private func isNear(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1 && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1 }

/// What the app did of each node, by its key.
private func dids(_ apply: JSON) -> [String: String] {
    Dictionary(uniqueKeysWithValues: list(apply, "nodes").compactMap { verdict in verdict["key"]?.stringValue.map { ($0, verdict["did"]?.stringValue ?? "?") } })
}

/// The one of an edge's ends its pill stands for, as drawing.json says it; nil for an edge with no pill.
private func farEnd(_ edge: JSON) -> String? { edge["place"]?["pill"].flatMap { $0["for"]?.stringValue ?? edge["to"]?.stringValue } }

/// Holds the board to what was given to `canvas apply` (drawing.json) by the ids it answered (results/apply.json): each node a shape in its frame or on its board, where its
/// place says and that large; each edge an arrow from the one end to the other, at their rows, an end that has a pill bound to it, in the frame and where its place says, one for
/// all that share it; and no arrow or pill besides. Nothing is private: that is a person's to say. Returns the shapes' ids by the nodes' keys.
@MainActor @discardableResult private func expectDrawn(_ run: DigestRun, in scene: Scene, _ label: String) throws -> [String: ShapeID] {
    let editor = scene.editor, drawing = try run.drawing, apply = try run.apply, nodes = list(drawing, "nodes"), edges = list(drawing, "edges"), verdicts = list(apply, "edges")
    var ids: [String: ShapeID] = [:], kinds: [String: String] = [:], holders: [String: String] = [:]
    for verdict in list(apply, "nodes") { ids[verdict["key"]?.stringValue ?? ""] = shapeID(verdict["id"]) }
    for node in nodes {
        guard let key = node["key"]?.stringValue else { continue }
        (kinds[key], holders[key]) = (node["kind"]?.stringValue, node["in"]?.stringValue)
    }
    expect(!nodes.isEmpty && ids.count == nodes.count && verdicts.count == edges.count, "\(label): \(ids.count) ids for \(nodes.count) nodes, \(verdicts.count) verdicts for \(edges.count) edges")

    func record(_ key: String) -> AnyShapeRecord? { ids[key].flatMap { editor.file.record($0) } }
    func boardOf(_ key: String) -> BoardID {
        guard let holder = holders[key] else { return scene.top }
        return kinds[holder] == "subboard" ? BoardID(owner: ids[holder] ?? ShapeID()) : boardOf(holder)
    }
    /// Where `place` is, from the top-left of the frame `holder`, else from its board's origin.
    func corner(_ place: JSON?, in holder: String?) -> CGPoint? {
        let at = numbers(place?["at"]), origin = holder.flatMap { kinds[$0] == "frame" ? record($0)?.box?.origin : nil } ?? .zero
        return at.count == 2 ? CGPoint(x: origin.x + at[0], y: origin.y + at[1]) : nil
    }
    for node in nodes {
        guard let key = node["key"]?.stringValue, let shape = record(key), let room = editor.frame(inFile: shape.id), let at = corner(node["place"], in: holders[key]) else {
            expect(false, "\(label): \(node["key"] ?? .null) is on the board")
            continue
        }
        let size = numbers(node["place"]?["size"]), planned = CGRect(origin: at, size: CGSize(width: size.first ?? 0, height: size.last ?? 0))
        expect(isNear(room, planned), "\(label): \(key) is at \(room), planned \(planned)")
        expectEqual(shape.container, holders[key].flatMap { kinds[$0] == "frame" ? ids[$0] : nil }, "\(label): \(key) is in its frame")
        expectEqual(editor.file.board(containing: shape.id), boardOf(key), "\(label): \(key) is on its board")
    }

    var pills: [String: ShapeID] = [:]   // by the node that made it, what it stands for, at which row and at which end of its arrow
    for (edge, verdict) in zip(edges, verdicts) {
        guard let from = edge["from"]?.stringValue, let to = edge["to"]?.stringValue,
              let arrow = shapeID(verdict["id"]).flatMap({ editor.file.record($0)?.typed(as: Arrow.self) }) else {
            expect(false, "\(label): \(edge.compactText) is an arrow")
            continue
        }
        let far = farEnd(edge), pill = edge["place"]?["pill"]
        for (key, row, end) in [(from, edge["fromRow"]?.stringValue, arrow.props.start), (to, edge["toRow"]?.stringValue, arrow.props.end)] {
            let part = row.flatMap { row in record(key).flatMap { editor.registry.parts(of: $0)?.first { $0.name == row }?.id } }
            expect(row == nil || part != nil, "\(label): \(key) has a row \(row ?? "")")
            guard key == far else {
                expect(end.binding?.shapeID == ids[key] && end.binding?.part == part, "\(label): an end of \(from) -> \(to) is at \(key) \(row ?? "")")
                continue
            }
            let shape = end.binding.flatMap { editor.file.record($0.shapeID) }, target = shape?.typed(as: Reference.self)?.props.target
            expect(target?.id == ids[key] && target?.row == part, "\(label): the pill of \(from) -> \(to) stands for \(key) \(row ?? "")")
            let maker = pill?["share"]?.stringValue, names = (key == to ? ["end", "start"] : ["start", "end"]).map { [maker ?? (key == to ? from : to), key, row ?? "", $0].joined(separator: "\n") }
            if maker != nil { expectEqual(shape?.id, names.lazy.compactMap { pills[$0] }.first, "\(label): \(from) -> \(to) shares the pill for \(key)") }
            pills[names[0]] = shape?.id
            if maker == nil {
                let holder = pill?["in"]?.stringValue   // none: a person put it on the board itself
                expectEqual(shape?.container, holder.flatMap { ids[$0] }, "\(label): the pill for \(key) is in \(holder ?? "no frame")")
                let room = shape.flatMap { editor.frame(inFile: $0.id) } ?? .null, at = corner(pill, in: holder) ?? .zero
                expect(abs(room.minX - at.x) <= 1 && abs(room.minY - at.y) <= 1, "\(label): the pill for \(key) is at \(room), planned \(at)")
            }
        }
    }
    let records = allRecords(editor)
    expectEqual(records.filter { $0.kind == Arrow.kind }.count, edges.count, "\(label): no arrow besides")
    expectEqual(Set(records.filter { $0.kind == Reference.kind }.map(\.id)), Set(pills.values), "\(label): no pill besides")
    expectEqual(records.filter { $0[PrivateProperty.self] == true }.count, 0, "\(label): nothing is private")
    return ids
}

/// The arrows of a drawing in words, by the board each is on: `from.row -> to.row`, an end that is a pill in brackets.
private func arrows(_ drawing: JSON, on board: String?) -> [String] {
    var kinds: [String: String] = [:], holders: [String: String] = [:]
    for node in list(drawing, "nodes") { (kinds[node["key"]?.stringValue ?? ""], holders[node["key"]?.stringValue ?? ""]) = (node["kind"]?.stringValue, node["in"]?.stringValue) }
    func boardOf(_ key: String) -> String? { holders[key].flatMap { kinds[$0] == "subboard" ? $0 : boardOf($0) } }
    return list(drawing, "edges").compactMap { edge in
        guard let from = edge["from"]?.stringValue, let to = edge["to"]?.stringValue else { return nil }
        let far = farEnd(edge)
        guard boardOf(far == from ? to : from) == board else { return nil }
        func end(_ key: String, _ row: JSON?) -> String {
            let name = key + (row?.stringValue.map { "." + $0 } ?? "")
            return key == far ? "[\(name)]" : name
        }
        return "\(end(from, edge["fromRow"])) -> \(end(to, edge["toRow"]))"
    }.sorted()
}

@MainActor let digestDrawTests = Suite("canvas-digest: digest all draws what it planned", [
    test("a flat document on the board of a subboard: every shape and arrow where the plan says, all created, no pill, and one undo step takes it back") {
        try withScene("acme") { scene in
            let before = scene.editor.file.shapeCount, run = try digest(fixture("acme"), in: scene), ids = try expectDrawn(run, in: scene, "Acme")
            let document = try json(fixture("acme")), apply = try run.apply
            expectEqual(ids.count, list(document, "nodes").count, "no shape of the tool's own")
            expectEqual(scene.editor.file.shapeCount, before + ids.count + list(document, "edges").count, "every link an arrow, as everything can be seen on the one board")
            expectEqual(Set(list(apply, "nodes").map { $0["did"] } + list(apply, "edges").map { $0["did"] }), ["created"])
            scene.editor.undo()
            expectEqual(scene.editor.file.shapeCount, before, "one undo step takes the drawing back")
            expect(scene.editor.canUndo, "the subboard drawn first is still there to undo")
        }
    },

    test("frames in frames on a board of their own, links across the boards drawn on both, and a text that mentions shapes by their keys") {
        try withScene("tree") { scene in
            let before = scene.editor.file.shapeCount, run = try digest(fixture("tree"), in: scene), ids = try expectDrawn(run, in: scene, "tree")
            expect(try !arrows(run.drawing, on: nil).contains { $0.contains("[") }, "the front board shows both ends of all its links")
            let backend = try arrows(run.drawing, on: "Backend")
            for one in ["Orders -> [Metrics]", "[Gateway] -> Orders", "Login -> Sessions"] { expect(backend.contains(one), "\(one) is on the Backend board: \(backend)") }
            // the subboard's text names two notes by key; the app wrote it as mentions of them
            let description = ids["Backend"].flatMap { scene.editor.file.record($0)?.propertiesJSON?["description"]?.stringValue } ?? ""
            for key in ["Gateway", "Login"] { expect(description.contains(try require(ids[key]).description), "the text mentions \(key) by its id: \(description)") }
            scene.editor.undo()
            expectEqual(scene.editor.file.shapeCount, before, "one undo step takes the drawing back")
        }
    },

    test("a link the app won't draw is left out, saying both keys, in the app's words, and the rest is drawn") {
        try withScene("frames") { scene in
            let run = try digest(fixture("frames"), in: scene)
            try expectDrawn(run, in: scene, "frames")
            let report = try run.report
            expectEqual(report["links"]?["refused"], 1)
            expectEqual(report["links"]?["lost"], 0)
            let warning = try require(list(report, "warnings").first?.stringValue)
            expect(warning.contains("Gateway") && warning.contains("web") && warning.contains("the app refuses it") && run.said.contains(warning), "\(warning): \(run.said)")
        }
    },

    test("two teams whose people work with each other: each team's board shows who the other side is, and the front board who works with whom") {
        try withScene("teams") { scene in
            let teams: JSON = ["drawing": "teams", "nodes": [
                ["key": "Sales", "kind": "subboard", "props": ["title": "Sales"]], note("Ann", in: "Sales"), note("Bo", in: "Sales"),
                ["key": "Support", "kind": "subboard", "props": ["title": "Support"]], note("Cem", in: "Support"), note("Dee", in: "Support")],
                "edges": [["from": "Ann", "to": "Cem", "props": ["text": "hands over to"]], ["from": "Bo", "to": "Cem"], ["from": "Dee", "to": "Bo"], ["from": "Ann", "to": "Bo"]]]
            let run = try digest(try graphFile("teams", teams, in: scene), in: scene), drawing = try run.drawing
            try expectDrawn(run, in: scene, "teams")
            expectEqual(arrows(drawing, on: nil), ["Sales -> Support", "Support -> Sales"])
            expectEqual(arrows(drawing, on: "Sales"), ["Ann -> Bo", "Ann -> [Cem]", "Bo -> [Cem]", "[Dee] -> Bo"])
            expectEqual(arrows(drawing, on: "Support"), ["Dee -> [Bo]", "[Ann] -> Cem", "[Bo] -> Cem"])
            expectEqual(list(drawing, "edges").filter { $0["props"]?["text"] == "hands over to" }.count, 2, "what an arrow says is on both boards")
            // a query follows an arrow through a pill to what it stands for, so each link is one answer wherever it is drawn
            let rows = try JSON(text: canvas(scene.server, ["query", "--board", "\(scene.board.number)", "--brief", #"sticky-note:edge-to("Cem")"#]).output)["rows"]?.arrayValue ?? []
            expectEqual(rows.compactMap { $0["title"]?.stringValue }.sorted(), ["Ann", "Bo"])
        }
    },

    test("two modules of code: a call is an arrow from method to method, to a pill for the method where it is on another board, and the board it is on shows the file that calls") {
        try withScene("code") { scene in
            let code: JSON = ["drawing": "code", "nodes": [
                holder("App", "subboard"), holder("View.swift", "frame", in: "App", stands: true), classNode("View", in: "View.swift", "draw()\nreload()"), classNode("Menu", in: "View.swift", "open()"),
                holder("Core", "subboard"), holder("Store.swift", "frame", in: "Core", stands: true), classNode("Store", in: "Store.swift", "load()\nsave()")],
                "edges": [call("View", "draw", "Store", "load"), call("View", "reload", "Store", "load"), call("View", "reload", "Store", "save"), call("Menu", "open", "View", "reload")]]
            let run = try digest(try graphFile("code", code, in: scene), in: scene), drawing = try run.drawing
            try expectDrawn(run, in: scene, "code")
            expectEqual(arrows(drawing, on: nil), ["App -> Core"])
            expectEqual(arrows(drawing, on: "App"), ["Menu.open -> View.reload", "View.draw -> [Store.load]", "View.reload -> [Store.load]", "View.reload -> [Store.save]"])
            expectEqual(arrows(drawing, on: "Core"), ["[View.swift] -> Store.load", "[View.swift] -> Store.save"])
        }
    },

    test("types, notes of a type, relationships and formulas pass through as the app takes them") {
        try withScene("typed") { scene in
            // a formula on a card and one on an arrow
            var graph = try json(fixture("typed")), nodes = list(graph, "nodes"), edges = list(graph, "edges")
            let card = try require(nodes.firstIndex { $0["key"] == "Checkout" }), arrow = try require(edges.firstIndex { $0["from"] == "OrderWorkflow" && $0["to"] == "orders" })
            var props = nodes[card]["props"] ?? [:], fields = edges[arrow]["props"] ?? [:]
            props["formulas"] = ["workflows": "count({:is-a('Workflow'):inside(:scope)})"]
            fields["formulas"] = ["big": "to.rows > 1000"]
            nodes[card]["props"] = props
            edges[arrow]["props"] = fields
            graph["nodes"] = .array(nodes)
            graph["edges"] = .array(edges)
            let run = try digest(try graphFile("typed", graph, in: scene), in: scene)
            try expectDrawn(run, in: scene, "typed")
            @MainActor func rows(_ query: String) throws -> [JSON] {
                try JSON(text: canvas(scene.server, ["query", "--board", "\(scene.board.number)", "--brief", "--limit", "10000", query]).output)["rows"]?.arrayValue ?? []
            }
            expectEqual(try rows("[fieldValues.workflows], [fieldValues.big]").compactMap { $0["computed"] }, [["workflows": 2], ["big": true]])
            expect(try !rows(":is-a(*)").isEmpty, "notes of a type, as the app reads is: by key")
        }
    },

    test("colors, written in props and read by no one but the app, are on the board as drawn") {
        try withScene("colors", onHome: false) { scene in
            let colors: JSON = ["drawing": "colors", "nodes": [
                ["key": "blue", "kind": "sticky-note", "props": ["title": "Blue note", "text": "Blue", "color": "blue"]],
                ["key": "region", "kind": "frame", "props": ["title": "Region", "color": "green"]],
                note("Inside", in: "region"), note("Plain")],
                "edges": [["from": "blue", "to": "Plain", "props": ["color": "red"]]]]
            try expectDrawn(try digest(try graphFile("colors", colors, in: scene), in: scene), in: scene, "colors")
            let colored = allRecords(scene.editor).compactMap { record in record.propertiesJSON?["color"]?.stringValue.map { "\(record.kind.rawValue) \($0)" } }
            expectEqual(colored.sorted(), ["arrow red", "frame green", "sticky-note blue"], "and nothing else is colored")
        }
    },
])

@MainActor let digestBoardTests = Suite("canvas-digest: digest all onto an empty board itself, and into a new file", [
    test("with no --on the drawing's top is on the board itself, and it is the only step") {
        try withScene("onboard", onHome: false) { scene in
            try expectDrawn(try digest(fixture("acme"), in: scene), in: scene, "Acme on the board")
            scene.editor.undo()
            expectEqual(scene.editor.file.shapeCount, 0, "one undo step takes the drawing back")
            expect(!scene.editor.canUndo, "and it was the only step")
        }
    },

    test("a plan into a new file (canvas new, then --board its id): the other board is as it was") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try configureBoards(pasteboard: pasteboard)
        let first = newBoard()
        defer { first.close() }
        let opened = Opened()
        defer { for board in opened.boards { board.close() } }
        let commands = try require(BoardDocument.configuration).registry.hostCommands
        let server = CommandServer(path: temporarySocketPath(), commands: CommandServer.Commands(specs: commands.specs, run: commands.run),
                                   boards: { [first] + opened.boards }, frontmost: { opened.boards.last ?? first }, show: { opened.boards.append($0) })
        try server.start()
        defer { server.stop() }
        let folder = try scratchFolder("new")
        defer { try? FileManager.default.removeItem(at: folder) }

        let made = try canvas(server, ["new", folder.appendingPathComponent("Kitchen").path])
        expectEqual(made.status, 0, made.error)
        let board = try require(opened.boards.first)
        expectEqual(board.fileURL?.lastPathComponent, "Kitchen.canvasboard")
        let id = try require(JSON(text: made.output)["id"]?.intValue, "canvas new says the board's id")
        let scene = Scene(board: board, server: server, folder: folder, top: .root, target: ["--board", "\(id)"])
        try expectDrawn(try digest(fixture("kitchen"), in: scene), in: scene, "the plan")
        expectEqual(first.editor.file.shapeCount, 0, "the other board is as it was")
    },
])

/// What the app says a person changed of a drawing's shapes, by key: `moved`, `resized`, `frame`, `board`...
@MainActor private func changed(_ drawing: String, in scene: Scene) throws -> [String: [String]] {
    let answer = try JSON(text: canvas(scene.server, ["query", "--board", "\(scene.board.number)", "--brief", #":changed("\#(drawing)")"#]).output)
    return Dictionary(uniqueKeysWithValues: list(answer, "rows").compactMap { row in row["key"]?.stringValue.map { ($0, list(row, "changed").compactMap(\.stringValue)) } })
}

/// Holds a redraw of the same document to have changed nothing: the drawing as `before` had it, to the byte, and the file as it was, `snapshot`.
@MainActor private func expectSame(_ run: DigestRun, as before: DigestRun, _ was: [ShapeID: AnyShapeRecord], in scene: Scene, _ label: String) throws {
    let drawings = try [before, run].map { try Data(contentsOf: $0.out.appendingPathComponent("drawing.json")) }
    expect(drawings[0] == drawings[1], "\(label): the drawing is the same to the byte")
    expect(snapshot(scene.editor) == was, "\(label): nothing on the board changed")
}

/// Where a drawing has its nodes, from what holds each: their places, by key.
private func places(_ drawing: JSON) -> [String: JSON] {
    Dictionary(uniqueKeysWithValues: list(drawing, "nodes").compactMap { node in node["key"]?.stringValue.map { ($0, node["place"] ?? .null) } })
}

@MainActor let digestRedrawTests = Suite("canvas-digest: drawing again", [
    test("the same document changes nothing and makes no step; a text changed updates that note alone; a node gone goes with its links, and what else is on the board stays") {
        try withScene("redraw") { scene in
            let editor = scene.editor
            expectEqual(try canvas(scene.server, ["draw", #"sticky-note "Mine" right of origin (gap: 3000)"#, "--board", "\(scene.board.number)"]).status, 0)
            let baseline = editor.file.shapeCount, ids = try expectDrawn(try digest(fixture("tree"), in: scene, run: "one"), in: scene, "first"), drawn = snapshot(editor)

            let second = try digest(fixture("tree"), in: scene, run: "two").apply
            expectEqual(Set(dids(second).values), ["unchanged"], "every node unchanged")
            expectEqual(Set(list(second, "edges").map { $0["did"] }), ["unchanged"], "every edge unchanged")
            expectEqual(snapshot(editor), drawn, "nothing on the board changed")
            editor.undo()
            expectEqual(editor.file.shapeCount, baseline, "the one step is still the first drawing")
            editor.redo()
            expectEqual(snapshot(editor), drawn, "and redone it is as it was")

            var graph = try json(fixture("tree"))
            let changed = "Sessions", text = "Holds who is signed in, and for how long.", gone = "Passwords"
            graph["nodes"] = .array(list(graph, "nodes").map { node in
                guard node["key"] == .string(changed) else { return node }
                var node = node
                node["props"]?["text"] = .string(text)
                return node
            })
            let third = try digest(try graphFile("changed", graph, in: scene), in: scene, run: "three").apply
            expectEqual(dids(third).filter { $0.value != "unchanged" }, [changed: "updated"], "the note whose text changed, and only it")
            expectEqual(ids[changed].flatMap { editor.file.record($0)?.propertiesJSON?["text"] }, .string(text))

            graph["nodes"] = .array(list(graph, "nodes").filter { $0["key"] != .string(gone) })
            graph["edges"] = .array(list(graph, "edges").filter { $0["from"] != .string(gone) && $0["to"] != .string(gone) })
            let fourth = try digest(try graphFile("removed", graph, in: scene), in: scene, run: "four")
            try expectDrawn(fourth, in: scene, "without \(gone)")
            expect(ids[gone].flatMap { editor.file.record($0) } == nil, "the shape is gone")
            expectEqual(dids(try fourth.apply).filter { !$0.key.hasPrefix("digest:") && $0.value != "unchanged" }, [:], "and no other of the document's moved")
            expect(allRecords(editor).contains { $0.propertiesJSON?["title"] == "Mine" }, "what the drawing didn't make stays")
        }
    },

    test("a whole band's arrow has the color its cards share, and loses it when one of them has another") {
        try withScene("band") { scene in
            // every card of Top leans on Lock, and more on a card of its own
            @MainActor func bandColor(_ last: String, run: String) throws -> JSONValue? {
                var top: JSON = holder("Top", "frame"), low: JSON = holder("Low", "frame")
                top["layout"] = ["rank": 1]
                low["layout"] = ["rank": 2]
                var nodes: [JSON] = [top, low, holder("Lock", "subboard", in: "Low"), note("In Lock", in: "Lock")], edges: [JSON] = []
                for i in 0..<4 {
                    var card = holder("T\(i)", "subboard", in: "Top")
                    let color: JSON = ["color": .string(i == 3 ? last : "red")]
                    card["layout"] = ["look": ["frame": color, "edge": color]]
                    nodes += [card, note("In T\(i)", in: "T\(i)"), holder("W\(i)", "subboard", in: "Low"), note("In W\(i)", in: "W\(i)")]
                    edges += [["from": .string("In T\(i)"), "to": .string("In W\(i)"), "layout": ["weight": 9]], ["from": .string("In T\(i)"), "to": "In Lock"]]
                }
                let graph: JSON = ["drawing": "band", "nodes": .array(nodes), "edges": .array(edges)]
                let ids = try expectDrawn(try digest(try graphFile(run, graph, in: scene), in: scene, run: run), in: scene, run)
                let band = try require(ids["Top"]), lock = try require(ids["Lock"])
                let context = ShapeContext(document: scene.editor.file[scene.top], registry: scene.editor.registry)
                let arrows = scene.editor.file[scene.top].shapes.filter { $0.kind == "arrow" && Set($0.boundShapes(in: context)) == [band, lock] }
                expectEqual(arrows.count, 1, "\(run): one arrow from the band to Lock")
                return arrows.first?.propertiesJSON?["color"]
            }
            expectEqual(try bandColor("red", run: "one"), "red")
            expectEqual(try bandColor("blue", run: "two"), nil, "drawn again over the first")
            expectEqual(try bandColor("red", run: "three"), "red")
        }
    },

    test("a note a person put on another stays where they put it, the note it covers gets out of its way and nothing else moves; drawn again after, nothing changes") {
        try withScene("moved") { scene in
            let editor = scene.editor, ids = try expectDrawn(try digest(fixture("tree"), in: scene, run: "one"), in: scene, "first")
            @MainActor func boxes() -> [String: CGRect] { ids.compactMapValues { editor.file.record($0)?.box } }
            let moved = "Admin console", covered = "Mobile app", start = boxes(), from = try require(start[moved]), onto = try require(start[covered]), id = try require(ids[moved])
            editor.transact(on: scene.top, "Move") { $0.translate([id], by: CGPoint(x: onto.minX - from.minX, y: onto.minY - from.minY)) }

            let second = try digest(fixture("tree"), in: scene, run: "two")
            expect(second.said.contains("a person changed 1 of the drawing's shapes"), "the driver asked what a person changed: \(second.said)")
            try expectDrawn(second, in: scene, "second")
            let now = boxes(), held = try require(now[moved]), away = try require(now[covered])
            expect(isNear(held, CGRect(origin: onto.origin, size: from.size)), "the person's note is where they put it: \(held), put at \(onto.origin)")
            expect(!away.intersects(held), "the note it covered got out of its way: \(away) and \(held)")
            expectEqual(start.filter { key, box in key != moved && key != covered && !(now[key].map { isNear($0, box) } ?? false) }.keys.sorted(), [], "and nothing else moved")
            expectEqual(list(try second.apply, "nodes").compactMap { $0["overrode"] }, [], "nothing a person changed is changed again")
            let redraw = try second.report["boards"]?["root"]?["redraw"]
            expectEqual(redraw?["held"], [.string(moved)], "the report says the person's note is held")
            expectEqual(redraw?["moved"], [.string(covered)], "and that the note it covered moved")

            let drawn = snapshot(editor)
            _ = try digest(fixture("tree"), in: scene, run: "three")
            expectEqual(snapshot(editor), drawn, "nothing on the board changed")
        }
    },

    test("what a person moved, made larger or put in another frame is as they left it run after run, and still said to be theirs, whatever else the document says; drawn again unchanged, the drawing is the same to the byte") {
        try withScene("theirs") { scene in
            let editor = scene.editor, first = try digest(fixture("frames"), in: scene, run: "one"), ids = try expectDrawn(first, in: scene, "first")
            let gateway = try require(ids["Gateway"]), orders = try require(ids["Orders"]), web = try require(ids["web"]), auth = try require(ids["Auth"])
            editor.transact(on: scene.top, "Move") { $0.translate([gateway], by: CGPoint(x: -200, y: 1500)) }
            editor.transact(on: scene.top, "Resize") { transaction in
                transaction.update(orders) { $0.box?.size.width += 90 }
                transaction.update(web) { $0.box?.size.height += 400 }
            }
            let room = try require(editor.file.record(web)?.box), from = try require(editor.file.record(auth)?.box)
            editor.transact(on: scene.top, "Move") {
                $0.translate([auth], by: CGPoint(x: room.minX + 40 - from.minX, y: room.maxY - 40 - from.maxY))
                $0.setContainer(auth, to: web)
            }
            @MainActor func theirs() throws -> [String: String] {
                let said = try changed("shop-folders", in: scene)
                return Dictionary(uniqueKeysWithValues: said.map { key, words in (key, "\(words) \(ids[key].flatMap { editor.file.record($0)?.box } ?? .null)") })
            }
            let left = try theirs()
            expectEqual(left.keys.sorted(), ["Auth", "Gateway", "Orders", "web"])

            // later the document has a note more, in a frame none of it is in, and a longer text there
            var graph = try json(fixture("frames"))
            graph["nodes"] = .array(list(graph, "nodes").map { node in
                guard node["key"] == "Routes" else { return node }
                var node = node
                node["props"]?["text"] = "Which path goes to which handler, and who may call it: read top to bottom, the first that matches wins."
                return node
            } + [note("Limits", in: "api", "How often each caller may ask.")])
            graph["edges"] = .array(list(graph, "edges") + [["from": "Routes", "to": "Limits"]])
            let later = try graphFile("later", graph, in: scene)

            for (name, document) in [("the same document", fixture("frames")), ("a changed one", later)] {
                let run = try digest(document, in: scene, run: name)
                try expectDrawn(run, in: scene, name)
                expectEqual(try theirs(), left, name)
                let was = snapshot(editor)
                try expectSame(try digest(document, in: scene, run: "\(name) again"), as: run, was, in: scene, "\(name), again")
                expectEqual(try theirs(), left, "\(name), again")
            }
        }
    },

    test("a class a person made wider or narrower is that wide still when the document gives it more and longer methods: as tall as they are, what was under it further down; drawn again, nothing changes") {
        for by in [1.3, 0.8] {
            try withScene("wider") { scene in
                let editor = scene.editor
                func code(_ methods: String) -> JSON {
                    let names = ["Top", "Middle", "Bottom"]
                    let nodes = [holder("F.swift", "frame")] + names.map { classNode($0, in: "F.swift", $0 == "Top" ? methods : "one()\ntwo()\nthree()") }
                    return ["drawing": "code", "nodes": .array(nodes), "edges": [call("Top", "one", "Middle", "two"), call("Middle", "one", "Bottom", "two")]]
                }
                let short = try graphFile("short", code("one()\ntwo()\nthree()"), in: scene), ids = try expectDrawn(try digest(short, in: scene, run: "one"), in: scene, "first")
                let top = try require(ids["Top"]), width = ((editor.file.record(top)?.box?.width ?? 0) * by).rounded()
                editor.transact(on: scene.top, "Resize") { $0.update(top) { $0.box?.size.width = width } }
                try expectDrawn(try digest(short, in: scene, run: "two"), in: scene, "as they left it")
                let height = editor.file.record(top)?.box?.height ?? 0
                expectEqual(editor.file.record(top)?.box?.width, width)

                let long = "one()\ntwo()\nthree()\nfour(of: [String: [Int]], by: Int, in: String) -> [String: [String: Int]]\nfive()\nsix()\nseven()\neight()"
                let longer = try graphFile("longer", code(long), in: scene), run = try digest(longer, in: scene, run: "three")
                try expectDrawn(run, in: scene, "longer")
                expectEqual(editor.file.record(top)?.box?.width, width, "as wide as they made it")
                let boxes = try ["Top", "Middle", "Bottom"].map { try require(editor.file.record(try require(ids[$0]))?.box) }
                expect(boxes[0].height > height + 80, "and taller: \(boxes)")
                expect(!boxes[0].intersects(boxes[1]) && !boxes[0].intersects(boxes[2]) && !boxes[1].intersects(boxes[2]), "none on another: \(boxes)")
                expectEqual(try changed("code", in: scene)["Top"], ["resized"])
                let was = snapshot(editor)
                try expectSame(try digest(longer, in: scene, run: "four"), as: run, was, in: scene, "longer, again")
            }
        }
    },
    test("a card a person moved to another board is drawn there with its links, which run between the boards from then on, and drawn again nothing changes") {
        try withScene("carried") { scene in
            let editor = scene.editor, graph = try graphFile("carried", ["drawing": "carried", "nodes": [
                holder("App", "subboard"), classNode("View", in: "App", "draw()"), holder("Core", "subboard"), classNode("Store", in: "Core", "load()"), classNode("Cache", in: "Core", "fill()")],
                "edges": [call("View", "draw", "Store", "load"), call("Cache", "fill", "Store", "load")]], in: scene)
            let ids = try expectDrawn(try digest(graph, in: scene, run: "one"), in: scene, "first")
            let store = try require(ids["Store"]), app = BoardID(owner: try require(ids["App"])), core = BoardID(owner: try require(ids["Core"]))
            editor.transact(on: core, "Move") { _ = $0.move([store], to: app) }
            let box = editor.file.record(store)?.box
            expectEqual(editor.file.board(containing: store), app)

            let second = try digest(graph, in: scene, run: "two"), drawing = try second.drawing
            expectEqual(try expectDrawn(second, in: scene, "second")["Store"], store, "the card is the one it was")
            expectEqual(editor.file.record(store)?.box, box, "where they put it")
            expectEqual(arrows(drawing, on: "App"), ["View.draw -> Store.load", "[Cache.fill] -> Store.load"])
            expectEqual(arrows(drawing, on: "Core"), ["Cache.fill -> [Store.load]"])
            expectEqual(arrows(drawing, on: nil), ["Core -> App"])
            expectEqual(try second.report["carried"], [["key": "Store", "in": "App"]])

            let was = snapshot(editor)
            try expectSame(try digest(graph, in: scene, run: "three"), as: second, was, in: scene, "third")
            expect(try changed("carried", in: scene)["Store"]?.contains("board") == true, "it is still said to be theirs")
        }
    },

    test("a frame a person makes round some of the drawing's shapes stays round them, with all their links; one they move to a board of their own is drawn again where the document has it, which is said") {
        try withScene("framed", onHome: false) { scene in
            let editor = scene.editor, first = try digest(fixture("frames"), in: scene, run: "one"), ids = try expectDrawn(first, in: scene, "first")
            // one in a frame of the drawing's, and one on the board itself
            var frames: [ShapeID: ShapeID] = [:]
            for key in ["Orders", "Gateway"] {
                let id = try require(ids[key])
                editor.selectedShapeIDs = [id]
                expect(editor.perform(.createFrame), "\(key): Create Frame")
                editor.endEditing()
                frames[id] = try require(editor.file.record(id)?.container, "\(key) is in the frame made round it")
            }
            expect(Set(frames.values).isDisjoint(with: ids.values), "frames of their own")
            let boxes = frames.keys.map { editor.file.record($0)?.box }

            let second = try digest(fixture("frames"), in: scene, run: "two"), was = snapshot(editor)
            expectEqual(try arrows(second.drawing, on: nil), try arrows(first.drawing, on: nil), "every link as it was")
            expectEqual(frames.keys.map { editor.file.record($0)?.container }, frames.keys.map { frames[$0] }, "each is in the frame made round it")
            expectEqual(frames.keys.map { editor.file.record($0)?.box }, boxes, "and where it was")
            try expectSame(try digest(fixture("frames"), in: scene, run: "three"), as: second, was, in: scene, "third")

            expectEqual(try canvas(scene.server, ["draw", #"subboard "Mine" right of origin (gap: 5000)"#, "--board", "\(scene.board.number)"]).status, 0)
            let mine = try require(allRecords(editor).first { $0.kind == Subboard.kind && $0[TitleProperty.self] == "Mine" }).id, home = try require(ids["Home"])
            editor.transact("Move") { _ = $0.move([home], to: BoardID(owner: mine)) }
            let fourth = try digest(fixture("frames"), in: scene, run: "four")
            expect(fourth.said.contains(#""Home" is drawn where the document has it"#), fourth.said)
            let again = try require(list(try fourth.apply, "nodes").first { $0["key"] == "Home" }.flatMap { shapeID($0["id"]) })
            expectEqual(editor.file.record(again)?.container, ids["web"], "it is in its frame")
        }
    },

    test("a pill a person moved in its frame, out of it or into another is where they put it, with nothing on it, whatever else the document says from then on; drawn again unchanged, the drawing is the same to the byte") {
        try withScene("pills") { scene in
            let editor = scene.editor
            func code(_ calls: [JSON]) -> JSON {
                ["drawing": "pills", "nodes": [
                    holder("App", "subboard"), holder("View.swift", "frame", in: "App", stands: true), classNode("View", in: "View.swift", "draw()\nreload()\nclose()"), classNode("Menu", in: "View.swift", "open()"),
                    holder("Core", "subboard"), classNode("Store", in: "Core", "load()\nsave()\nfill()\ndrop()"), classNode("Cache", in: "Core", "warm()")], "edges": .array(calls)]
            }
            let calls = [call("View", "draw", "Store", "load"), call("View", "reload", "Store", "save"), call("View", "close", "Cache", "warm"), call("Menu", "open", "Store", "fill")]
            let graph = try graphFile("pills", code(calls), in: scene), ids = try expectDrawn(try digest(graph, in: scene, run: "one"), in: scene, "first")
            let app = BoardID(owner: try require(ids["App"])), file = try require(ids["View.swift"]), side = try require(ids["digest:right|App|b:Core"])
            @MainActor func box(_ id: ShapeID) throws -> CGRect { try require(editor.frame(inFile: id)) }
            /// The pill on App's board for a method.
            @MainActor func pill(_ type: String, _ method: String) throws -> ShapeID {
                let part = try require(ids[type].flatMap { editor.file.record($0) }.flatMap { editor.registry.parts(of: $0)?.first { $0.name == method }?.id })
                let found = allRecords(editor).first { record in
                    let target = record.typed(as: Reference.self)?.props.target
                    return target?.id == ids[type] && target?.row == part && editor.file.board(containing: record.id) == app
                }
                return try require(found?.id, "a pill for \(type).\(method)")
            }
            /// The pills on App's board that something there is on, or under.
            @MainActor func covered() throws -> [String] {
                let shapes = allRecords(editor).filter { $0.box != nil && editor.file.board(containing: $0.id) == app }
                return try shapes.filter { $0.kind == Reference.kind }.flatMap { pill in
                    let room = try box(pill.id).insetBy(dx: 1, dy: 1)
                    return try shapes.filter { try $0.id != pill.id && $0.id != pill.container && box($0.id).intersects(room) }.map { "\($0.kind.rawValue) on \(pill.id)" }
                }
            }
            let load = try pill("Store", "load"), save = try pill("Store", "save"), warm = try pill("Cache", "warm"), out = try box(side), view = try box(file)
            editor.transact(on: app, "Move") { transaction in
                transaction.translate([load], by: CGPoint(x: 150, y: 25))
                transaction.translate([save], by: CGPoint(x: 700, y: 60))
                transaction.setContainer(save, to: nil)
                transaction.setContainer(warm, to: file)
            }
            let from = try box(warm)
            editor.transact(on: app, "Move") { $0.translate([warm], by: CGPoint(x: view.minX + 20 - from.minX, y: view.maxY - 20 - from.maxY)) }
            // where each is: in its side's frame, which goes with its board, from the frame's corner
            @MainActor func put() throws -> [CGPoint] {
                let frame = try box(side), aside = try box(load), out = try box(save), other = try box(warm)
                return [CGPoint(x: aside.minX - frame.minX, y: aside.minY - frame.minY), out.origin, other.origin]
            }
            let left = try put()
            expect(left[0].x > 150 && left[1].x > out.maxX, "one aside in its frame, one out of it: \(left)")

            let later = try graphFile("later", code(calls + [call("Menu", "open", "Store", "drop"), call("Store", "load", "Menu", "open")]), in: scene)
            for (name, document) in [("the same document", graph), ("a changed one", later)] {
                let run = try digest(document, in: scene, run: name)
                expectEqual(try expectDrawn(run, in: scene, name)["App"]?.description, ids["App"]?.description, name)
                expectEqual(try put(), left, "\(name): where the person put them")
                expectEqual([load, save, warm].map { editor.file.record($0)?.container }, [side, nil, file], "\(name): in what they put them in")
                expectEqual(try covered(), [], "\(name): nothing is on a pill")
                let was = snapshot(editor)
                try expectSame(try digest(document, in: scene, run: "\(name) again"), as: run, was, in: scene, "\(name), again")
            }

            // an arrow they locked that the document drops stops the run, which says which it is
            let arrow = try require(allRecords(editor).first { $0.typed(as: Arrow.self)?.props.end.binding?.shapeID == save }).id
            editor.transact(on: app, "Lock") { $0.update(arrow) { $0[LockedProperty.self] = true } }
            let was = snapshot(editor), refused = try digest(try graphFile("less", code(calls.filter { $0["toRow"] != "save" }), in: scene), in: scene, run: "less", status: 1)
            expect(refused.said.contains(#"\#(arrow) (from "View" to "Store", in "#) && refused.said.contains("is read-only"), refused.said)
            expect(snapshot(editor) == was, "nothing on the board changed")
        }
    },

    test("a map that gains a card has what is outside it in the tool's own frames still, wherever those go; drawn again, nothing changes") {
        try withScene("grows", onHome: false) { scene in
            func map(_ cards: Int) throws -> URL {
                var nodes = [holder("M", "subboard"), holder("O", "subboard"), holder("X", "subboard"), note("o", in: "O"), note("x", in: "X")]
                for card in 0..<cards { nodes += [holder("P\(card)", "subboard", in: "M"), note("p\(card)", in: "P\(card)")] }
                let links = (0..<4).map { ("p\($0)", "p\($0 + 1)") } + [("o", "p0"), ("o", "p3"), ("p4", "x")] + (cards > 5 ? [("p5", "p1")] : [])
                return try graphFile("\(cards)", ["drawing": "grows", "nodes": .array(nodes), "edges": .array(links.map { ["from": .string($0.0), "to": .string($0.1)] })], in: scene)
            }
            try expectDrawn(try digest(try map(5), in: scene, run: "five"), in: scene, "five cards")
            try expectDrawn(try digest(try map(6), in: scene, run: "six"), in: scene, "six")
            let drawn = snapshot(scene.editor)
            _ = try digest(try map(6), in: scene, run: "again")
            expectEqual(snapshot(scene.editor), drawn, "drawn again, nothing changes")
        }
    },

    test("a note new in the document goes in its container, and nothing moves but what makes room for it, which the report names") {
        try withScene("added") { scene in
            let first = try digest(fixture("acme"), in: scene, run: "one"), ids = try expectDrawn(first, in: scene, "first")
            var graph = try json(fixture("acme"))
            graph["nodes"] = .array(list(graph, "nodes") + [note("Newcomer", in: "Engineering", "A new team, led by the CTO.")])
            graph["edges"] = .array(list(graph, "edges") + [["from": "CTO", "to": "Newcomer"]])
            let second = try digest(try graphFile("added", graph, in: scene), in: scene, run: "two"), again = try expectDrawn(second, in: scene, "second")
            expectEqual(again.filter { $0.key != "Newcomer" }, ids, "every shape is the one it was")
            let redraw = try second.report["boards"]?["root"]?["redraw"], was = places(try first.drawing), now = places(try second.drawing)
            expectEqual(redraw?["new"], ["Newcomer"])
            let moved = Set(redraw?["moved"]?.arrayValue?.compactMap(\.stringValue) ?? []), elsewhere = Set(was.filter { now[$0.key] != $0.value }.keys)
            expect(elsewhere.subtracting(["Engineering"]).isSubset(of: moved), "only Engineering, which grew, and what made room: \(elsewhere.sorted()), said moved \(moved.sorted())")
            expectEqual(list(try second.apply, "edges").filter { $0["did"] != "unchanged" }.count, 1, "the one link more")
        }
    },
])

@MainActor let digestRefusalTests = Suite("canvas-digest: what is refused by key, with nothing drawn", [
    test("a kind the app doesn't have is refused by check, naming the key; a prop no kind takes, and a value its type refuses, are the app's refusals, printed with the key, exit 1, the board as it was") {
        try withScene("refusals", onHome: false) { scene in
            let editor = scene.editor, before = snapshot(editor)
            func one(_ drawing: String, _ nodes: [JSON]) throws -> URL { try graphFile(drawing, ["drawing": .string(drawing), "nodes": .array(nodes), "edges": []], in: scene) }

            // a kind the app doesn't have: check refuses it, naming the node, and so does all
            let gizmo = try one("gizmo", [["key": "g1", "kind": "gizmo", "props": ["title": "Gadget"]]])
            for command in ["check", "all"] {
                let refused = try digest(gizmo, command, in: scene, run: "gizmo-\(command)", status: 1)
                expect(refused.said.contains("g1") && refused.said.contains("gizmo"), "\(command) names the node and the kind: \(refused.said)")
            }

            // a prop no kind takes, and fieldValues that are no object of values: the app refuses them, by key
            let odd = try digest(try one("sparkle", [["key": "n1", "kind": "sticky-note", "props": ["title": "Shiny", "sparkle": "lots"]]]), in: scene, run: "sparkle", status: 1)
            expect(odd.process.error.contains("n1") && odd.process.error.contains("sparkle"), "the app's refusal, naming the key: \(odd.process.error)")
            let shape = try digest(try one("shape", [["key": "task:two", "kind": "sticky-note", "props": ["title": "Two", "fieldValues": ["points", "many"]]]]), in: scene, run: "shape", status: 1)
            expect(shape.process.error.contains("task:two") && shape.process.error.contains("fieldValues"), "the app's refusal, naming the key: \(shape.process.error)")
            expectEqual(snapshot(editor), before, "the board is as it was")
            expect(!editor.canUndo, "and no step was made")

            // a value its type refuses is the app's to say, as it says it of a note drawn by hand: a warning with the key, the note drawn
            let wrong = try digest(try one("wrong", [
                ["key": "type:Task", "kind": "sticky-note", "props": ["title": "Task", "schema": ["type": "object", "properties": ["points": ["type": "integer"]]]]],
                ["key": "task:one", "kind": "sticky-note", "props": ["title": "One", "is": ["type:Task"], "fieldValues": ["points": "many"]]]]), in: scene, run: "wrong")
            expect(wrong.process.output.contains("task:one") && wrong.process.output.contains("points should be a whole number"), "the app's warning, with the key: \(wrong.process.output)")
            expectEqual(list(try wrong.apply, "warnings").first?["key"], "task:one")
            try expectDrawn(wrong, in: scene, "wrong")
        }
    },

    test("a document with a cycle in `in` is refused by check, naming the keys, and the tool's failure reaches standard error behind the driver's redirects") {
        try withScene("loop", onHome: false) { scene in
            let loop = try graphFile("loop", ["drawing": "loop", "nodes": [["key": "a", "in": "b", "kind": "frame"], ["key": "b", "in": "a", "kind": "frame"]], "edges": []], in: scene)
            for command in ["check", "all", "measure", "plan"] {
                let failed = try digest(loop, command, in: scene, run: "loop-\(command)", status: 1)
                let said = ["check", "all"].contains(command) ? failed.process.output : failed.process.error   // what check finds is its answer; the others stop at it
                expect(said.contains(#""in" runs in a circle: "a" is in "b""#) && !failed.said.contains("Maximum call stack"), "\(command) names the keys: \(failed.said)")
            }
            // check reads the tool's answer, not its words: a note titled with "error: " is no error
            let words = try graphFile("words", ["drawing": "words", "nodes": [note("Parse error: unexpected token"), note("Other")], "edges": [["from": "Other", "to": "Parse error: unexpected token"]]], in: scene)
            _ = try digest(words, "check", in: scene, run: "words")
        }
    },
])

/// The driver as the skill is installed somewhere else: a copy in a folder of its own, three levels down, so that the repository it looks in for `build/canvas` is the
/// folder, which has none, and run from that folder. `canvas` is found only on the PATH, which is `bin` in the folder (with `canvas` linked into it when `canvasOnPath`)
/// and the system's; `CANVAS_CLI` is empty.
@MainActor private func runIsolatedDriver(_ arguments: [String], folder: URL, canvasOnPath: Bool, server: CommandServer) throws -> ProcessOutput {
    let fileManager = FileManager.default
    let home = folder.appendingPathComponent("skill/a/b")
    try fileManager.createDirectory(at: home, withIntermediateDirectories: true)
    let driver = home.appendingPathComponent("digest")
    if !fileManager.fileExists(atPath: driver.path) {
        try fileManager.copyItem(at: digestSkill("digest"), to: driver)
        try fileManager.createSymbolicLink(at: home.appendingPathComponent("tool"), withDestinationURL: digestSkill("tool"))
        let bin = folder.appendingPathComponent("bin")
        try fileManager.createDirectory(at: bin, withIntermediateDirectories: true)
        if canvasOnPath { try fileManager.createSymbolicLink(at: bin.appendingPathComponent("canvas"), withDestinationURL: builtExecutable("CanvasCLI")) }
    }
    let process = try run(URL(fileURLWithPath: "/bin/sh"), ["-c", #"cd "$0" && exec "$@""#, folder.path, driver.path] + arguments,
                          environment: ["PATH": folder.appendingPathComponent("bin").path + ":/usr/bin:/bin", "CANVAS_CLI": "", "CANVAS_SOCKET": server.path])
    if dumpsDigest { print("── isolated digest \(arguments.joined(separator: " "))\n\(process.output)\(process.error)") }
    return process
}

@MainActor let digestReadyTests = Suite("canvas-digest: ready, and no canvas", [
    test("ready is fine with an app answering and a board open; a canvas that doesn't know apply is refused, saying what to do; a canvas that can't be found is said on standard error") {
        try withScene("ready", onHome: false) { scene in
            let folder = scene.folder, server = scene.server
            let ready = try run(digestSkill("digest"), ["ready", "--out", folder.appendingPathComponent("ready").path],
                                environment: ["CANVAS_CLI": builtExecutable("CanvasCLI").path, "CANVAS_SOCKET": server.path])
            expectEqual(ready.status, 0, ready.output + ready.error)
            expect(ready.output.contains("canvas apply is there"), ready.output)

            // a canvas from before apply: `canvas help apply` is not answered
            let stub = folder.appendingPathComponent("canvas-old")
            try ##"""
                #!/bin/sh
                if [ "$1" = help ]; then echo "unknown command: $2" >&2; exit 1; fi
                exec "\##(builtExecutable("CanvasCLI").path)" "$@"

                """##.write(to: stub, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
            let old = try run(digestSkill("digest"), ["ready", "--out", folder.appendingPathComponent("old").path], environment: ["CANVAS_CLI": stub.path, "CANVAS_SOCKET": server.path])
            expectEqual(old.status, 1, old.output + old.error)
            expect(old.error.contains("canvas apply doesn't answer") && old.error.contains("canvas install"), old.error)

            // canvas on the PATH, and nowhere else: found
            let lone = folder.appendingPathComponent("on-path")
            let tiny = try graphFile("tiny", ["drawing": "tiny", "nodes": [note("a"), note("b")], "edges": [["from": "a", "to": "b"]]], in: scene)
            let found = try runIsolatedDriver(["measure", tiny.path, "--out", lone.appendingPathComponent("out").path], folder: lone, canvasOnPath: true, server: server)
            expectEqual(found.status, 0, found.output + found.error)
            expectEqual(try json(lone.appendingPathComponent("out/measure.json"))["nodes"]?.objectValue?.count, 2, "measure.json is the app's answer")

            // and nowhere at all: said on standard error, whatever the failing command's output was going to
            let none = folder.appendingPathComponent("nowhere")
            for command in [["measure", tiny.path], ["check", tiny.path], ["plan", tiny.path], ["all", tiny.path], ["ready"]] {
                let lost = try runIsolatedDriver(command + ["--out", none.appendingPathComponent("out-\(command[0])").path], folder: none, canvasOnPath: false, server: server)
                expectEqual(lost.status, 1, "\(command[0]): \(lost.output) \(lost.error)")
                expect(lost.error.contains("digest: can't find canvas: set CANVAS_CLI"), "\(command[0]): \(lost.error)")
            }
        }
    },
])
