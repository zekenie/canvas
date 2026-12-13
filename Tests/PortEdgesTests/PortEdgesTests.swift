@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Connections
import CoreGraphics
import TestKit

@MainActor let channelTests = Suite("An edge's channel", [
    test("unwritten, it's the first of the start's dot channels the end takes: a tile's wire, a card's pipe; the row says which") {
        let requests = Requests()
        let editor = try edgesEditor(requests)
        _ = try drawn(board, on: editor)
        let result = try drawn("""
            edge "A" -> "B"
            edge "C" -> "D"
            edge "A" -> "C"
            """, on: editor)
        expectEqual(links(in: editor), ["A -> B on wire", "C -> D on pipe", "A -> C on wire"])
        expectEqual(edgeRows(result).map { $0["channel"] }, ["wire", "pipe", "wire"])
        expectEqual(edgeRows(result).map { $0["did"] }, ["connected", "connected", "connected"])
        // A run with no shape to lay out lays out no arrows: asked once an edge, to draw it.
        expectEqual(requests.made.map(\.channel), [Wire.id, Pipe.id, Wire.id])
        // A run that draws a shape asks twice an edge: once to lay the run out with the arrow (`Drawing.provisionalConnections()`), once to draw it.
        requests.made = []
        _ = try drawn("""
            tile "E" right of "B"
            edge "E" -> "B"
            """, on: editor)
        expectEqual(requests.made.map(\.channel), [Wire.id, Wire.id])
    },
    test("with none shared it's no_channel, saying what each end connects on; channel: none draws a plain one anyway") {
        let editor = try edgesEditor()
        _ = try drawn(board, on: editor)
        let error = try refused(#"edge "C" -> "A""#, on: editor)
        expectEqual(error["reason"], "no_channel")
        expectEqual(error["message"], #""C" and "A" share no channel: a card connects on pipe and wire, a tile on wire"#)
        expectEqual(error["hint"], "channel: none draws a plain arrow between them anyway")
        expectEqual(error["line"], 1)
        let plain = try drawn(#"edge "C" -> "A" channel: none"#, on: editor)
        expectEqual(links(in: editor), ["C -> A"])
        expectEqual(edgeRows(plain).first?["channel"], nil, "no channel to say")
    },
    test("where one of the two joins anything and they share no channel, it's plain without asking; a channel they share is picked as ever") {
        let editor = try edgesEditor(more: [joiningCards()])
        _ = try drawn(board, on: editor)
        let result = try drawn("""
            edge "C" -> "A"
            edge "A" -> "C"
            """, on: editor)
        expectEqual(links(in: editor), ["C -> A", "A -> C on wire"])
        expectEqual(edgeRows(result).map { $0["channel"] }, [nil, "wire"])
    },
    test("written the way round a titled channel of theirs doesn't go, it's no_channel, saying which way it goes; channel: none draws it as written") {
        let editor = try edgesEditor(more: [joiningCards(), tugs])
        _ = try drawn(board, on: editor)
        let error = try refused(#"edge "C" -> "A""#, on: editor)
        expectEqual(error["reason"], "no_channel")
        expectEqual(error["hint"], #"tug goes from "A" to "C": write the edge that way, or channel: none draws a plain arrow between them anyway"#)
        _ = try drawn(#"edge "A" -> "C" channel: tug"#, on: editor)
        _ = try drawn(#"edge "C" -> "B" channel: none"#, on: editor)
        expectEqual(links(in: editor), ["A -> C on tug", "C -> B"])
    },
    test("between kinds with no ports at all, an edge is plain without asking") {
        let editor = try edgesEditor(cards: false)
        _ = try drawn(board, on: editor)
        _ = try drawn(#"edge "C" -> "D""#, on: editor)
        expectEqual(links(in: editor), ["C -> D"])
        expectEqual(try refused(#"edge "C" -> "A""#, on: editor)["reason"], "no_channel", "a tile has ports, so it isn't plain by itself")
    },
    test("written, the channel must be declared, dotted on the start's kind and taken by the end's") {
        let editor = try edgesEditor()
        _ = try drawn(board, on: editor)
        let undeclared = try refused(#"edge "A" -> "B" channel: gas"#, on: editor)
        expectEqual(undeclared["reason"], "invalid_value")
        expectEqual(undeclared["hint"], "channel: takes wire|pipe|none")
        let pipe = try refused(#"edge "A" -> "B" channel: pipe"#, on: editor)
        expectEqual(pipe["reason"], "no_channel")
        expectEqual(pipe["message"], #""A" -> "B" can't be on pipe: a tile has wire ports on its top, right, bottom and left"#)
        let backwards = try refused(#"edge "C" -> "A" channel: wire"#, on: editor)
        expectEqual(backwards["reason"], "no_channel", "a card takes the wire, but has no dot on it to start one")
        _ = try drawn(#"edge "A" -> "C" channel: wire"#, on: editor)
        expectEqual(links(in: editor), ["A -> C on wire"])
    },
    test("a side named where the kind has no port: invalid_value with the channel written, no_channel with it worked out") {
        let editor = try edgesEditor()
        _ = try drawn(board, on: editor)
        let written = try refused(#"edge "C" -> "D" channel: pipe from: left"#, on: editor)
        expectEqual(written["reason"], "invalid_value")
        expectEqual(written["message"], "from: left: a card has pipe ports on its right and bottom")
        expectEqual(written["hint"], "from: takes right|bottom")
        let worked = try refused(#"edge "C" -> "D" from: left"#, on: editor)
        expectEqual(worked["reason"], "no_channel")
        expect(worked["message"]?.stringValue?.hasPrefix(#""C" and "D" (from: left) share no channel: a card has pipe ports on its right and bottom"#) == true,
               "\(worked)")
        let target = try refused(#"edge "A" -> "C" to: right"#, on: editor)
        expectEqual(target["reason"], "no_channel", "a card takes the wire only on its left")
        _ = try drawn(#"edge "A" -> "C" from: bottom to: left"#, on: editor)
        expectEqual(links(in: editor), ["A -> C on wire aimed bottom left"])
    },
    test("a side named narrows the channels: the first left that the end takes") {
        let editor = try edgesEditor()
        _ = try drawn(board, on: editor)
        _ = try drawn(#"edge "C" -> "D" from: bottom to: right"#, on: editor)
        expectEqual(links(in: editor), ["C -> D on pipe aimed bottom right"])
    },
    test("an edge from a shape to itself is on a channel as any edge is: the first it dots and takes, on the side named, or none") {
        let editor = try edgesEditor()
        _ = try drawn(board, on: editor)
        _ = try drawn(#"edge "A" -> "A""#, on: editor)
        _ = try drawn(#"edge "C" -> "C" from: bottom"#, on: editor)
        _ = try drawn(#"edge "D" -> "D" channel: none"#, on: editor)
        expectEqual(links(in: editor), ["A -> A on wire", "C -> C on pipe aimed bottom -", "D -> D"])
        // It is joined on one side: two named are two answers.
        _ = try drawn(#"edge "B" -> "B" from: top to: top"#, on: editor)
        let two = try refused(#"edge "A" -> "A" from: top to: bottom"#, on: editor)
        expectEqual(two["reason"], "invalid_value")
        expectEqual(two["message"], #""A" -> "A" names two sides, from: top and to: bottom, and an edge from a shape to itself is on one"#)
        expectEqual(two["hint"], "name one: from: top, or to: bottom")
    },
    test("an end the connector can't connect is cannot_connect, naming it") {
        let editor = try edgesEditor()
        _ = try drawn(board, on: editor)
        _ = try drawn(#"tile "B" finish: glossy"#, on: editor)
        let error = try refused(#"edge "A" -> "B""#, on: editor)
        expectEqual(error["reason"], "cannot_connect")
        expect(error["message"]?.stringValue?.hasPrefix(#""B" can't be connected"#) == true, "\(error)")
        expectEqual(links(in: editor), [])
    },
    test("either end may be new in the script: the connector asks of the board as the script leaves it") {
        let editor = try edgesEditor()
        _ = try drawn(board, on: editor)
        _ = try drawn("""
            tile "E" right of "B"
            edge "B" -> "E"
            """, on: editor)
        expectEqual(links(in: editor), ["B -> E on wire"])
    },
])

@MainActor let upsertTests = Suite("An edge drawn again", [
    test("a run asks the connector for each edge with the connections that already join its pair, either way: a new arrow of a pair is the connector's to bend") {
        let requests = Requests()
        let editor = try edgesEditor(requests)
        _ = try drawn(board, on: editor)
        _ = try drawn("""
            edge "A" -> "B"
            edge "B" -> "A"
            edge "A" -> "C"
            """, on: editor)
        let told: [Int?] = requests.made.map { $0.beside?.count }
        expectEqual(told, [0, 1, 0])
    },
    test("written again as it is, it's unchanged; named sides or other heads change it, and nothing else") {
        let requests = Requests()
        let editor = try edgesEditor(requests)
        _ = try drawn(board, on: editor)
        _ = try drawn(#"edge "A" -> "B""#, on: editor)
        let again = try drawn(#"edge "A" -> "B""#, on: editor)
        expectEqual(edgeRows(again).map { $0["did"] }, ["unchanged"])
        let aimed = try drawn(#"edge "A" -> "B" from: right"#, on: editor)
        expectEqual(edgeRows(aimed).map { $0["did"] }, ["reconnected"])
        expectEqual(links(in: editor), ["A -> B on wire aimed right -"])
        let both = try drawn(#"edge "A" <-> "B" to: left"#, on: editor)
        expectEqual(edgeRows(both).map { $0["did"] }, ["reconnected"])
        expectEqual(links(in: editor), ["A -> B on wire aimed right left both heads"])
        expectEqual(requests.made.last?.channel, Wire.id, "asked on the channel it's on")
        let one = try drawn(#"edge "A" -> "B""#, on: editor)
        expectEqual(edgeRows(one).map { $0["did"] }, ["reconnected"], "-> takes the start's head away")
        expectEqual(links(in: editor), ["A -> B on wire aimed right left"])
    },
    test("it keeps its channel: another written is invalid_value, with the hint to delete it first; the same is fine") {
        let editor = try edgesEditor()
        _ = try drawn(board, on: editor)
        _ = try drawn(#"edge "A" -> "B""#, on: editor)
        let other = try refused(#"edge "A" -> "B" channel: none"#, on: editor)
        expectEqual(other["reason"], "invalid_value")
        expectEqual(other["message"], #"the edge from "A" to "B" is on wire, not plain, on no channel"#)
        expectEqual(other["hint"], #"delete edge "A" -> "B" above this line to draw it plain, on no channel"#)
        expectEqual(edgeRows(try drawn(#"edge "A" -> "B" channel: wire"#, on: editor)).map { $0["did"] }, ["unchanged"])
        _ = try drawn("""
            delete edge "A" -> "B"
            edge "A" -> "B" channel: none
            """, on: editor)
        expectEqual(links(in: editor), ["A -> B"])
        let plain = try refused(#"edge "A" -> "B" from: top channel: wire"#, on: editor)
        expectEqual(plain["reason"], "invalid_value", "a plain one stays plain")
        _ = try drawn(#"edge "A" -> "B" from: top"#, on: editor)
        expectEqual(links(in: editor), ["A -> B aimed top -"], "a plain edge leaves by any side")
    },
    test("a side it names must have a port on its channel") {
        let editor = try edgesEditor()
        _ = try drawn(board, on: editor)
        _ = try drawn(#"edge "C" -> "D""#, on: editor)
        expectEqual(try refused(#"edge "C" -> "D" from: top"#, on: editor)["reason"], "no_channel")
        expectEqual(try refused(#"edge "C" -> "D" from: top channel: pipe"#, on: editor)["reason"], "invalid_value")
    },
    test("<-> finds an edge drawn the other way, and asks in its direction") {
        let requests = Requests()
        let editor = try edgesEditor(requests)
        _ = try drawn(board, on: editor)
        _ = try drawn(#"edge "B" -> "A""#, on: editor)
        let result = try drawn(#"edge "A" <-> "B""#, on: editor)
        expectEqual(edgeRows(result).map { $0["did"] }, ["reconnected"])
        expectEqual(links(in: editor), ["B -> A on wire both heads"])
    },
    test("another channel written is another arrow of the pair, in two runs or one; each is unchanged written again, a bare edge is ambiguous, and delete edge takes one by its channel") {
        let editor = try edgesEditor(more: [tilePipes])
        _ = try drawn(board, on: editor)
        _ = try drawn(#"edge "A" -> "B" channel: wire"#, on: editor)
        let second = try drawn(#"edge "A" -> "B" channel: pipe"#, on: editor)
        expectEqual(edgeRows(second).map { $0["did"] }, ["connected"])
        expectEqual(links(in: editor), ["A -> B on wire", "A -> B on pipe"])
        let both = #"""
            edge "A" -> "B" channel: pipe
            edge "A" -> "B" channel: wire
            """#
        expectEqual(edgeRows(try drawn(both, on: editor)).map { $0["did"] }, ["unchanged", "unchanged"])
        let bare = try refused(#"edge "A" -> "B""#, on: editor)
        expectEqual(bare["reason"], "ambiguous_edge")
        expect(bare["hint"]?.stringValue?.contains("channel:") == true, "\(bare)")
        // A channel on an arrow that has one is still the same arrow, and none is not another one.
        expectEqual(try refused(#"edge "A" -> "B" channel: none"#, on: editor)["reason"], "ambiguous_edge")
        expectEqual(try refused(#"delete edge "A" -> "B" channel: none"#, on: editor)["reason"], "nothing_to_delete", "neither is plain")
        _ = try drawn(#"delete edge "A" -> "B" channel: pipe"#, on: editor)
        expectEqual(links(in: editor), ["A -> B on wire"])
        expectEqual(try refused(#"edge "A" -> "B" channel: none"#, on: editor)["reason"], "invalid_value", "one arrow again: its channel stays")
        let together = try edgesEditor(more: [tilePipes])
        _ = try drawn(board, on: together)
        let one = try drawn(both, on: together)
        expectEqual(edgeRows(one).map { $0["did"] }, ["connected", "connected"], "two lines of one run: not written twice")
        expectEqual(Set(links(in: together)), ["A -> B on wire", "A -> B on pipe"])
        let twice = try refused("edge \"A\" -> \"B\" channel: wire\nedge \"A\" -> \"B\" channel: wire", on: together)
        expectEqual(twice["reason"], "duplicate", "the same channel twice in one run is still the same edge")
    },
    test("a plain arrow and an arrow on a channel are one edge of the pair: a channel written over a plain one, and none over a channel, are refused") {
        let editor = try edgesEditor(more: [tilePipes])
        _ = try drawn(board, on: editor)
        _ = try drawn(#"edge "A" -> "B" channel: none"#, on: editor)
        let over = try refused(#"edge "A" -> "B" channel: pipe"#, on: editor)
        expectEqual(over["reason"], "invalid_value")
        expectEqual(over["message"], #"the edge from "A" to "B" is plain, on no channel, not on pipe"#)
        expectEqual(links(in: editor), ["A -> B"])
        expectEqual(try refused(#"delete edge "A" -> "B" channel: pipe"#, on: editor)["reason"], "nothing_to_delete")
        _ = try drawn(#"delete edge "A" -> "B" channel: none"#, on: editor)
        expectEqual(links(in: editor), [], "none names the plain one")
    },
])

/// Tiles with ports on the pipe as well as the wire: two channels a pair of tiles share.
private let tilePipes = Contributor(id: "tile-pipes") { registrar in
    registrar.ports(Tile.self, on: Pipe.self)
}

@MainActor let edgesPointTests = Suite("What PortEdgesPlugin tells canvas draw", [
    test("canvas kinds lists the channels an edge may leave each kind by, side by side") {
        let editor = try edgesEditor()
        let kinds = try kindsListed(in: editor.registry).arrayValue ?? []
        func edges(_ kind: ShapeKind) -> JSON? { kinds.first { $0["kind"]?.stringValue == kind.rawValue }?["edges"] }
        expectEqual(edges(Tile.kind), ["top": ["wire"], "right": ["wire"], "bottom": ["wire"], "left": ["wire"]])
        expectEqual(edges(Card.kind), ["right": ["pipe"], "bottom": ["pipe"]], "no dot where it only takes the wire")
        expectEqual(edges(Box.kind), nil)
        let link = kinds.first { $0["kind"]?.stringValue == Link.kind.rawValue }
        expectEqual(link?["drawable"], false)
        expect(link?["why"]?.stringValue?.contains("edge") == true, "links are edges")
    },
    test("a kind draw can't name at all has no edges to list, though it has ports; one whose title is worked out keeps them") {
        @MainActor func edges(_ editor: CanvasEditor, _ kind: ShapeKind) throws -> JSON? {
            try kindsListed(in: editor.registry).arrayValue?.first { $0["kind"]?.stringValue == kind.rawValue }?["edges"]
        }
        let unnamed = try edgesEditor(names: namesOnlyTiles())
        expectEqual(try edges(unnamed, Card.kind), nil, "no naming property, no derived title")
        expectEqual(try edges(unnamed, Tile.kind), ["top": ["wire"], "right": ["wire"], "bottom": ["wire"], "left": ["wire"]])
        let derived = try edgesEditor(names: namesOnlyTiles(derived: true))
        expectEqual(try edges(derived, Card.kind), ["right": ["pipe"], "bottom": ["pipe"]], "a derived title names it")
    },
    test("with a connector that only draws from a port, or without PortEdgesPlugin, there are no edges") {
        let dragOnly = try edgesEditor(makes: false)
        _ = try drawn(board, on: dragOnly)
        expectEqual(try refused(#"edge "A" -> "B""#, on: dragOnly)["reason"], "no_edges")
        let none = try edgesEditor(withPlugin: false)
        _ = try drawn(board, on: none)
        expectEqual(try refused(#"edge "A" -> "B""#, on: none)["reason"], "no_edges")
    },
    test("deleting a shape deletes the connections the connector says end on it") {
        let editor = try edgesEditor()
        _ = try drawn(board, on: editor)
        _ = try drawn("""
            edge "A" -> "B"
            edge "C" -> "D"
            """, on: editor)
        let result = try drawn(#"delete "B""#, on: editor)
        expectEqual(links(in: editor), ["C -> D on pipe"])
        expectEqual(result["changes"]?.arrayValue?.map { $0["did"] }, ["deleted", "deleted"])
    },
])

@MainActor let standInChannelTests = Suite("An edge's channel through a stand-in", [
    test("the channel is what a stand-in for the far shape takes, as a drag onto one would find it: a tile's wire to a far tile, to a far card") {
        let requests = Requests()
        let h = Harbor(), editor = try h.editor(requests)
        let result = try drawn("""
            edge "A" -> "Z"
            edge "B" -> "Y"
            """, on: editor)
        expectEqual(links(in: editor), ["A -> relay Z on wire", "B -> relay Y on wire"])
        expectEqual(edgeRows(result).map { $0["channel"] }, ["wire", "wire"])
        expectEqual(edgeRows(result).map { $0["via"] }, ["relay", "relay"])
        expectEqual(editor.relays().count, 2)
        expectEqual(requests.made.map(\.channel), [Wire.id, Wire.id, Wire.id, Wire.id], "each asked to lay the run out and again to draw it")
    },
    test("not what a relay takes by itself, on every channel: from a card, whose pipe a far tile doesn't take, there's none, saying what each connects on") {
        let editor = try Harbor().editor()
        let error = try refused(#"edge "C" -> "Z""#, on: editor)
        expectEqual(error["reason"], "no_channel")
        expectEqual(error["message"], #""C" and "Z" share no channel: a card connects on pipe and wire, a tile on wire"#)
        expectEqual(error["hint"], "channel: none draws a plain arrow between them anyway")
        expectEqual(error["line"], 1)
        expectEqual(editor.relays().count, 0, "nothing drawn, the relay with it")
        // A card to a far card: the pipe, which a relay for a card takes.
        let cards = try drawn(#"edge "C" -> "Y""#, on: editor)
        expectEqual(links(in: editor), ["C -> relay Y on pipe"])
        expectEqual(edgeRows(cards).map { $0["channel"] }, ["pipe"])
        // Plain, a relay for a tile is joined from a card all the same.
        let plain = try drawn(#"edge "D" -> "Z" channel: none"#, on: editor)
        expectEqual(links(in: editor).last, "D -> relay Z")
        expectEqual(edgeRows(plain).first?["channel"], nil)
        expectEqual(edgeRows(plain).first?["via"], "relay")
    },
    test("the far shape may start the connection: the relay for it has its dots, or none where it has none") {
        let editor = try Harbor().editor()
        _ = try drawn(#"edge "Z" -> "B""#, on: editor)
        expectEqual(links(in: editor), ["relay Z -> B on wire"])
        // A card's wire is one it only takes, with no dot to start one from, so a relay for it has none.
        let card = try refused(#"edge "Y" -> "A""#, on: editor)
        expectEqual(card["reason"], "no_channel")
        expectEqual(card["message"], #""Y" and "A" share no channel: a card connects on pipe and wire, a tile on wire"#,
                    "the channels a relay for a card takes, in the order a card has them")
    },
    test("a channel written is held to what the relay takes: the start's dot, the relay's port on the channel, and its sides") {
        let editor = try Harbor().editor()
        let pipe = try refused(#"edge "A" -> "Z" channel: pipe"#, on: editor)
        expectEqual(pipe["reason"], "no_channel")
        expectEqual(pipe["message"], #""A" -> "Z" can't be on pipe: a tile has wire ports on its top, right, bottom and left, a relay for a tile has wire ports on its left and right"#)
        _ = try drawn(#"edge "A" -> "Z" channel: wire"#, on: editor)
        expectEqual(links(in: editor), ["A -> relay Z on wire"])
        // A card's side for a relay for a card: its pipe is on the relay's left and right.
        let side = try refused(#"edge "C" -> "Y" channel: pipe to: top"#, on: editor)
        expectEqual(side["reason"], "invalid_value")
        expectEqual(side["message"], "to: top: a relay has no ports on its top")
    },
    test("a side named for the far end is the relay's: its left and right, never its top or bottom, whatever it stands for") {
        let requests = Requests()
        let editor = try Harbor().editor(requests)
        let top = try refused(#"edge "A" -> "Z" to: top"#, on: editor)
        expectEqual(top["reason"], "invalid_value")
        expectEqual(top["message"], "to: top: a relay has no ports on its top")
        expectEqual(top["hint"], "a relay takes arrows on its left and right: to: takes left|right")
        expectEqual(top["line"], 1)
        expectEqual(try refused(#"edge "Z" -> "B" from: bottom"#, on: editor)["hint"], "a relay takes arrows on its left and right: from: takes left|right")
        expectEqual(editor.relays().count, 0)
        // Left and right are its ports; the near end's side is the shape's own and says where the relay goes.
        _ = try drawn(#"edge "A" -> "Z" from: bottom to: left"#, on: editor)
        expectEqual(links(in: editor), ["A -> relay Z on wire aimed bottom left"])
        let relay = try require(editor.relays().first), a = try require(editor.document.shapes.first { $0.typed(as: Tile.self)?.props.label == "A" }?.box)
        expect(relay.props.frame.minY >= a.maxY, "below A, as from: bottom says: \(relay.props.frame)")
        // A plain arrow leaves and arrives by any side.
        _ = try drawn(#"edge "B" -> "Z" channel: none to: top"#, on: editor)
        expectEqual(links(in: editor).last, "B -> relay Z aimed - top")
    },
    test("a relay for a shape with no ports is joined plain without asking, or by channel: none, never on a channel") {
        let editor = try Harbor().editor(cards: false)
        // Tiles have the wire, cards nothing: a card to a far tile has no channel, a card to a far card has none to ask.
        expectEqual(try refused(#"edge "C" -> "Z""#, on: editor)["reason"], "no_channel", "a tile has ports, so the join isn't plain by itself")
        _ = try drawn(#"edge "C" -> "Y""#, on: editor)
        expectEqual(links(in: editor), ["C -> relay Y"])
        expectEqual(edgeRows(try drawn(#"edge "C" -> "Y" to: top"#, on: editor)).map { $0["did"] }, ["reconnected"], "drawn already, and a plain arrow arrives by any side")
        expectEqual(editor.relays().count, 1)
    },
    test("drawn again, an edge through a relay keeps its channel: unchanged, or changed in what it names; another channel is refused as for any edge") {
        let requests = Requests()
        let editor = try Harbor().editor(requests)
        _ = try drawn(#"edge "A" -> "Z""#, on: editor)
        let again = try drawn(#"edge "A" -> "Z""#, on: editor)
        expectEqual(edgeRows(again).map { $0["did"] }, ["unchanged"])
        expectEqual(edgeRows(again).map { $0["via"] }, ["relay"])
        let aimed = try drawn(#"edge "A" -> "Z" from: right to: left"#, on: editor)
        expectEqual(edgeRows(aimed).map { $0["did"] }, ["reconnected"])
        expectEqual(links(in: editor), ["A -> relay Z on wire aimed right left"])
        expectEqual(editor.relays().count, 1)
        expectEqual(requests.made.last?.channel, Wire.id, "asked on the channel it's on")
        expectEqual(requests.made.last?.fromSide, .right)
        let other = try refused(#"edge "A" -> "Z" channel: none"#, on: editor)
        expectEqual(other["reason"], "invalid_value")
        expectEqual(other["message"], #"the edge from "A" to "Z" is on wire, not plain, on no channel"#)
        expectEqual(other["hint"], #"delete edge "A" -> "Z" above this line to draw it plain, on no channel"#)
        // The side it names for the relay must be its own: top isn't.
        expectEqual(try refused(#"edge "A" -> "Z" to: top"#, on: editor)["reason"], "invalid_value")
    },
])
