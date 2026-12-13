import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import TestKit
import Topology

// Whether an edge whose statement says nothing of it goes through a stand-in, and `via: none`, which draws it straight.

/// The harbor with tiles more, each `open` where it may be stood for.
@MainActor private func harbor(_ tiles: [(label: String, x: CGFloat, y: CGFloat, open: Bool)]) throws -> (h: Harbor, editor: CanvasEditor) {
    let h = Harbor(), editor = try h.editor()
    editor.transact { transaction in
        for tile in tiles {
            var record = AnyShapeRecord(ShapeRecord(Tile(CGRect(x: tile.x, y: tile.y, width: 120, height: 80), label: tile.label)))
            if tile.open { record.meta[Open.self] = true }
            transaction.insert(record)
        }
    }
    return (h, editor)
}

/// The same with links that have lines, as Arrows' arrows do: each from the middle of what it joins to the middle of the other.
@MainActor private func lined(_ tiles: [(label: String, x: CGFloat, y: CGFloat, open: Bool)]) throws -> CanvasEditor {
    let editor = try makeEditor([namesPlugin(), edgesPlugin(lines: true), TopologyPlugin(), PocketsPlugin(), namedPockets, relaysPlugin()])
    editor.replaceFile(with: try harbor(tiles).editor.file)
    return editor
}

/// A tile with one between it and the tile `gap` from it, in a row of their own.
private func between(_ gap: CGFloat) -> [(label: String, x: CGFloat, y: CGFloat, open: Bool)] {
    [("A", 400, 900, true), ("Wall", 560, 900, false), ("B", 520 + gap, 900, true)]
}

@MainActor let drawFarTests = Suite("draw: an edge whose ends are far apart goes through a stand-in", [
    test("via: none is an edge drawn straight: never through a stand-in, and refused across boards and over one drawn through a stand-in") {
        let h = Harbor(), editor = try h.editor()
        expectEqual(rows(try drawn(#"edge "Hub" -> "Dock" via: none"#, on: editor)), [["line": 1, "did": "connected", "kind": "link", "from": "Hub", "to": "Dock"]])
        expectEqual(editor.linkNames(), ["Hub -> Dock"])
        expectEqual(rows(try drawn(#"edge "Hub" -> "Dock" via: none"#, on: editor)).first?["did"], "unchanged")

        let away = try refused(#"edge "Hub" -> "Deep" via: none"#, on: editor)
        expectEqual(away.reason, "several_boards")
        expectEqual(away.hint, "an arrow can't leave its board: leave via: none out")
        expectEqual(try refused(#"edge "Deep" -> "Hub" via: none"#, on: editor).hint, away.hint, "either end")
        expectEqual(editor.relays().count, 0)

        // Drawn through one already: on two boards it can't be a line; on one, deleted above, it is.
        _ = try drawn(#"edge "Hub" -> "Deep""#, on: editor)
        let across = try refused(#"edge "Hub" -> "Deep" via: none"#, on: editor)
        expectEqual(across.message, #"the edge "Hub" -> "Deep" is drawn through a relay to "Deep""#)
        expectEqual(across.hint, away.hint)
        _ = try drawn(#"edge "Gate" -> "Dock" via: relay"#, on: editor)
        expectEqual(try refused(#"edge "Gate" -> "Dock" via: none"#, on: editor).hint, #"write delete edge "Gate" -> "Dock" above this line to draw it straight"#)
        expectEqual(editor.relays().count, 2)
    },
    test("via: none makes no stand-in, so it has none to share or to place") {
        let h = Harbor(), editor = try h.editor()
        for more in ["share: true", #"right of "Gate""#] {
            expectEqual(try refused(#"edge "Hub" -> "Dock" via: none \#(more)"#, on: editor).reason, "invalid_value", more)
        }
    },
    test("ends more than 1,000 apart, box to box, go through a relay beside the start, said by the rows alone; 1,000 apart is a line") {
        // Hub's right edge is at 520, Gate's at 920.
        let (h, editor) = try harbor([("Edge", 1520, 150, true), ("Far", 1921, 300, true)])
        expectEqual(rows(try drawn(#"edge "Hub" -> "Edge""#, on: editor)), [["line": 1, "did": "connected", "kind": "link", "from": "Hub", "to": "Edge"]])
        let result = try drawn(#"edge "Gate" -> "Far""#, on: editor, ["--dry-run"])
        let real = try drawn(#"edge "Gate" -> "Far""#, on: editor)
        expectEqual(withoutIDs(rows(result)), withoutIDs(rows(real)), "a dry run says the same")
        expectEqual(rows(real).map { $0["did"] }, ["created", "connected"])
        expectEqual(rows(real).last, ["line": 1, "did": "connected", "kind": "link", "from": "Gate", "to": "Far", "via": "relay"])
        expectEqual(messages(real), [])
        expectEqual(editor.linkNames(), ["Hub -> Edge", "Gate -> relay Far"])
        let relay = try require(editor.relays().first), gate = try require(editor.file.record(h.gate)?.box)
        expect(relay.frame.minX > gate.maxX && relay.frame.maxX < gate.maxX + 300, "on the side Far is, beside Gate: \(relay.frame)")

        // The same edge, whatever the script says of it; and one drawn straight stays, however far its end goes after.
        expectEqual(rows(try drawn(#"edge "Gate" -> "Far""#, on: editor)), [["line": 1, "did": "unchanged", "kind": "link", "from": "Gate", "to": "Far", "via": "relay"]])
        editor.transact { transaction in
            for shape in editor.document.shapes where shape.typed(as: Tile.self)?.props.label == "Edge" { transaction.update(shape.id) { $0.box?.origin.x = 5000 } }
        }
        expectEqual(rows(try drawn(#"edge "Hub" -> "Edge""#, on: editor)), [["line": 1, "did": "unchanged", "kind": "link", "from": "Hub", "to": "Edge"]])
        expectEqual(editor.relays().count, 1)
    },
    test("via: none is straight however far, and so, with nothing said, is an edge whose end nothing can stand for") {
        let (_, editor) = try harbor([("Far", 5520, 150, true), ("Shy", 5520, 400, false)])
        expectEqual(messages(try drawn("edge \"Hub\" -> \"Far\" via: none\nedge \"Hub\" -> \"Shy\"", on: editor)), [])
        expectEqual(editor.linkNames(), ["Hub -> Far", "Hub -> Shy"])
        // What reads only where the edge is far says so of the statement, not of the line.
        expectEqual(try refused(#"edge "Gate" -> "Far" share: true"#, on: editor).message,
                    #"edge "Gate" -> "Far": share: is for an edge that goes through a relay, and this one doesn't say via:"#)
    },
    test("shapes a run makes land where they do without the edge between them, and the relay is beside the start") {
        let script = "tile \"A\" below \"Gate\"\ntile \"B\" right of \"Dock\" (gap: 2000)\n"
        @MainActor func boxes(_ editor: CanvasEditor) -> [String: CGRect] {
            Dictionary(editor.document.shapes.compactMap { $0.typed(as: Tile.self).map { ($0.props.label, $0.frame) } }, uniquingKeysWith: { first, _ in first })
        }
        let bare = try harbor([]).editor, joined = try harbor([]).editor
        _ = try drawn(script, on: bare)
        _ = try drawn(script + #"edge "B" -> "Dock""#, on: joined)
        expectEqual(boxes(bare), boxes(joined))
        let relay = try require(joined.relays().first), b = try require(boxes(joined)["B"])
        expect(relay.frame.maxX < b.minX && relay.frame.minX > b.minX - 1000, "left of B, where Dock is: \(relay.frame)")
    },
    test("on the other side of the start when the side the far end is on is taken; an edge that names a side has it there") {
        let (h, editor) = try harbor([("Far", 3000, 150, true), ("Wall", 560, 100, false), ("Wall 2", 700, 100, false), ("Wall 3", 560, 200, false), ("Wall 4", 700, 200, false)])
        _ = try drawn(#"edge "Hub" -> "Far""#, on: editor)
        let hub = try require(editor.file.record(h.hub)?.box)
        expect(try require(editor.relays().first).frame.maxX < hub.minX, "left of Hub")
        let (g, other) = try harbor([("Far", 3000, 150, true)])
        _ = try drawn(#"edge "Hub" -> "Far" from: bottom"#, on: other)
        expect(try require(other.relays().first).frame.minY > (try require(other.file.record(g.hub)?.box)).maxY, "below Hub")
    },
    test("two arrows of one shape to one far end go into one relay, in a later run too; another shape's has its own") {
        let (_, editor) = try harbor([("Far", 3000, 150, true), ("Low", 400, 900, false)])
        _ = try drawn("edge \"Hub\" -> \"Far\"\nedge \"Low\" -> \"Far\"", on: editor)
        _ = try drawn(#"edge "Far" -> "Hub""#, on: editor)
        expectEqual(editor.relays().count, 2, "\(editor.linkNames())")
    },
    test("ends more than 300 apart go through a relay where the line between them runs over a shape, and nearer ones are a line") {
        let editor = try lined(between(301))
        let result = try drawn(#"edge "A" -> "B""#, on: editor)
        expectEqual(editor.linkNames(), ["A -> relay B"])
        expectEqual(messages(result), [], "the relay is left of A, where nothing is")
        expectEqual(rows(result).last, ["line": 1, "did": "connected", "kind": "link", "from": "A", "to": "B", "via": "relay"])
        expectEqual(rows(try drawn(#"edge "A" -> "B""#, on: editor)).map { $0["did"] }, ["unchanged"])

        let near = try lined(between(300))
        expectEqual(messages(try drawn(#"edge "A" -> "B""#, on: near)).count, 1)
        expectEqual(near.linkNames(), ["A -> B"])

        let clear = try lined([("A", 400, 900, true), ("B", 1400, 900, true)])
        expectEqual(messages(try drawn(#"edge "A" -> "B""#, on: clear)), [], "over nothing, as far apart as it likes up to 1,000")
        expectEqual(clear.linkNames(), ["A -> B"])

        let straight = try lined(between(600))
        expectEqual(messages(try drawn(#"edge "A" -> "B" via: none"#, on: straight)).count, 1)
        expectEqual(straight.linkNames(), ["A -> B"])
    },
    test("the line stays, and is warned of, where the relay would land no better: its own line over a shape, or it under another's") {
        // Walls all round A, as far out as one is looked for.
        let around = [-4, -3, -2, -1, 0, 1, 2, 3, 4], walls = around.flatMap { column in
            around.compactMap { row -> (label: String, x: CGFloat, y: CGFloat, open: Bool)? in
                column == 0 && row == 0 ? nil : ("W\(column) \(row)", 400 + 130 * CGFloat(column), 900 + 90 * CGFloat(row), false)
            }
        }
        let shut = try lined([("A", 400, 900, true), ("B", 1400, 900, true)] + walls), before = shut.document.shapes.count
        let result = try drawn(#"edge "A" -> "B""#, on: shut)
        expectEqual(shut.linkNames(), ["A -> B"])
        expectEqual(shut.document.shapes.count, before + 1, "no relay is left behind")
        expectEqual(rows(result), [["line": 1, "did": "connected", "kind": "link", "from": "A", "to": "B"]])
        expectEqual(messages(result).count, 1)

        // With the only room for one left of A, it lands there, and not under a line the board has.
        let room = walls.filter { !["W-1 0", "W-2 0"].contains($0.label) }, ends = [("A", 400, 900, true), ("B", 1400, 900, true)] as [(String, CGFloat, CGFloat, Bool)]
        let spot = try lined(ends + room)
        _ = try drawn(#"edge "A" -> "B""#, on: spot)
        expectEqual(spot.linkNames(), ["A -> relay B"])
        let relay = try require(spot.relays().first).frame
        let under = try lined(ends + room + [("Top", relay.midX - 60, 300, false), ("Foot", relay.midX - 60, 1400, false)])
        _ = try drawn(#"edge "Top" -> "Foot" via: none"#, on: under)
        _ = try drawn(#"edge "A" -> "B""#, on: under)
        expectEqual(under.linkNames(), ["Top -> Foot", "A -> B"], "\(relay) \(under.relays().map(\.frame))")
    },
    test("share: true takes the nearest relay for the end, not the first the board has") {
        let (_, editor) = try harbor([("Far", 3000, 150, true), ("Low", 400, 900, false), ("Beside", 400, 1100, false)])
        _ = try drawn(#"edge "Hub" -> "Far""#, on: editor)
        _ = try drawn(#"edge "Low" -> "Far""#, on: editor)
        _ = try drawn(#"edge "Beside" -> "Far" via: relay share: true"#, on: editor)
        let ends = editor.linkEnds().map(\.to)
        expectEqual(ends.count, 3)
        expect(ends[2] == ends[1] && ends[2] != ends[0], "Low's, not Hub's: \(editor.linkNames())")
    },
])
