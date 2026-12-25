import Canvas
import CanvasTesting
import Foundation
import Queries
import TestKit
import Topology
import os

// What the engine does with stand-ins it knows nothing of: the edges a query reads in the view its
// request names (`QueryRequest.edges`), those a part of it reads as they were drawn, whatever view
// that is (`:as-drawn`), and a connection's row, which says what it went through
// (`QueryConnection.via`, `more`). Over the relay of StandIns.swift: a proxy for chore 1, a lens
// answered with chore 2, and wires into them.

/// A query's answer on `h`'s editor in the edge view, as a query is asked (every row, no attributes).
@MainActor func ran(_ text: String, edges: EdgeView = .resolved, on h: EditorHarness, file: StaticString = #fileID,
                    line: UInt = #line) throws -> QueryResult {
    let queries = try require(h.editor.queries, file: file, line: line)
    return try awaitResult(file: file, line: line) {
        try await queries.run(QueryRequest(text, limit: QueryRequest.every, properties: .none, edges: edges))
    }
}

/// The relay with the lens answered "q" with chore 2.
@MainActor func answeredRelay() throws -> EditorHarness {
    let h = try relay()
    try require(h.editor.topology).provide([id(6): provided("q", [id(2)])])
    return h
}

@MainActor let edgeViewTests = Suite("Edge views", [
    test("a request reads the resolved view unless it says otherwise") {
        expectEqual(QueryRequest("*").edges, .resolved)
        expectEqual(QueryRequest("*").settle, nil)
        expectEqual(QueryRequest("*", edges: .literal, settle: .seconds(1)).edges, .literal)
        expectEqual(QueryMatchRequest("*").edges, .resolved)
    },
    test("resolved: an arrow into a stand-in is an arrow into what it stands for; recorded: only for what its record names; literal: as drawn") {
        let h = try answeredRelay()
        let lens = "#\(uuid(6))", proxy = "#\(uuid(5))"
        let cases: [(query: String, resolved: [Int], recorded: [Int], literal: [Int])] = [
            // The lens's answer is Beta: the wire 8 from Gamma reads 3 to Beta, and the wire 10 from the proxy (Alpha) 1 to Beta;
            // the recorded view leaves the lens's end where it is.
            (#"chore:connected-to("Beta")"#, [1, 3], [], []),
            // The lens itself: nothing is left at it resolved; recorded, the wire 8 from Gamma and the wire 10 from what the
            // proxy stands for; as drawn, the wire 8 (the wire 10 is from the proxy, which isn't a chore).
            ("chore:connected-to(\(lens), wire)", [], [1, 3], [3]),
            // The proxy's record names Alpha: every view but the literal sees through it.
            ("chore:connected-to(\(proxy), wire)", [], [], [3]),
            (#"chore:connected-to("Alpha")"#, [2, 3], [3], [3]),
            // The standing edges, resolved, and recorded for what a stand-in's record names; never as drawn.
            (#"proxy:edge-to("Alpha", stands-for)"#, [5], [5], []),
            (#"lens:edge-to("Beta", stands-for)"#, [6], [], []),
            // Where a connection ends or starts is read the same way: the wire 7 from Gamma ends at what the proxy stands for, or
            // at the proxy as drawn; the wire 8 at what the lens was answered with, resolved only; the wire 10 runs from the
            // proxy's Alpha, or the proxy, to the lens's Beta, or the lens.
            (":end-of(#\(uuid(7)))", [1], [1], [5]),
            (":start-of(#\(uuid(7)))", [3], [3], [3]),
            (":end-of(#\(uuid(8)))", [2], [6], [6]),
            (":start-of(#\(uuid(10)))", [1], [1], [5]),
            (":end-of(#\(uuid(10)))", [2], [6], [6]),
            (":end-of(link)", [1, 2], [1, 6], [1, 5, 6]),
            (":start-of(link)", [1, 3], [1, 3], [3, 5]),
            ("chore:end-of(link)", [1, 2], [1], [1]),
        ]
        for (query, resolved, recorded, literal) in cases {
            expectEqual(try ran(query, on: h).rows.map(\.id), resolved.map(id), "\(query), resolved")
            expectEqual(try ran(query, edges: .resolved, on: h).rows.map(\.id), resolved.map(id), "\(query), asked for the resolved view")
            expectEqual(try ran(query, edges: .recorded, on: h).rows.map(\.id), recorded.map(id), "\(query), recorded")
            expectEqual(try ran(query, edges: .literal, on: h).rows.map(\.id), literal.map(id), "\(query), literal")
        }
    },
    test("a stand-in with nothing to stand for leaves its arrows where they are: the lens, before an answer, and what is forwarded from the proxy") {
        let h = try relay()
        // The wire 8 stays at the lens in every view; the wire 10 runs from the proxy's Alpha to the lens, but as drawn from the proxy.
        for (view, found) in [(EdgeView.resolved, [1, 3]), (.recorded, [1, 3]), (.literal, [3])] {
            expectEqual(try ran("chore:connected-to(#\(uuid(6)), wire)", edges: view, on: h).rows.map(\.id), found.map(id), "pending lens, \(view)")
            expectEqual(try ran(#"chore:connected-to("Beta")"#, edges: view, on: h).rows.map(\.id), [], "\(view)")
            // The connections that end there end at the lens, in every view.
            expectEqual(try ran(":end-of(#\(uuid(8)))", edges: view, on: h).rows.map(\.id), [id(6)], "the wire 8 ends at the pending lens, \(view)")
        }
    },
])

@MainActor let connectionViaTests = Suite("A connection that went through a stand-in", [
    test("as drawn, a connection has no via and no more") {
        let h = try answeredRelay()
        let rows = try ran("link", edges: .literal, on: h).rows
        expectEqual(rows.count, 4)
        for row in rows {
            expectEqual(row.connection?.via, nil, "\(row.id)")
            expectEqual(row.connection?.more, nil, "\(row.id)")
        }
        let direct = try require(try ran("#\(uuid(9))", on: h).rows.first?.connection)
        expectEqual(direct, QueryConnection(type: "wire", from: QueryEnd(id: id(3), title: "Gamma"), to: QueryEnd(id: id(1), title: "Alpha")))
    },
    test("an end that was a stand-in: the first pair in file order, the stand-in it went through, and the others") {
        let proxied = CanvasFile(root: CanvasDocument(shapes: [chore(id(1), caption: "Alpha"), chore(id(2), caption: "Beta"), chore(id(3), caption: "Gamma"),
                                                               // Cited out of file order: the pairs are in the file's.
                                                               proxy(id(5), [id(2), id(1)]), link(id(7), id(3), id(5))]))
        let h = try relay(file: proxied)
        let connection = try require(try ran("#\(uuid(7))", on: h).rows.first?.connection)
        expectEqual(connection.from, QueryEnd(id: id(3), title: "Gamma"))
        expectEqual(connection.to, QueryEnd(id: id(1), title: "Alpha"), "the first in file order, not the first the proxy cites")
        expectEqual(connection.via, QueryVia(from: nil, to: QueryEnd(id: id(5))), "a stand-in has no title: its id alone")
        expectEqual(connection.more, [QueryPair(from: QueryEnd(id: id(3), title: "Gamma"), to: QueryEnd(id: id(2), title: "Beta"))])
        // Each pair's end is where the connection ends, in file order: both shapes, resolved; the stand-in, as drawn.
        expectEqual(try ran(":end-of(#\(uuid(7)))", on: h).rows.map(\.id), [id(1), id(2)])
        expectEqual(try ran(":start-of(#\(uuid(7)))", on: h).rows.map(\.id), [id(3)])
        expectEqual(try ran(":end-of(#\(uuid(7)))", edges: .literal, on: h).rows.map(\.id), [id(5)])
    },
    test("an end that was one and stood for one shape has a via and no more; both ends: a pair for each combination") {
        let h = try answeredRelay()
        let one = try require(try ran("#\(uuid(8))", on: h).rows.first?.connection)
        expectEqual(one, QueryConnection(type: "wire", from: QueryEnd(id: id(3), title: "Gamma"), to: QueryEnd(id: id(2), title: "Beta"),
                                         via: QueryVia(to: QueryEnd(id: id(6)))))
        // The wire 10 runs from the proxy (for Alpha) to the lens (for Beta).
        let both = try require(try ran("#\(uuid(10))", on: h).rows.first?.connection)
        expectEqual(both, QueryConnection(type: "wire", from: QueryEnd(id: id(1), title: "Alpha"), to: QueryEnd(id: id(2), title: "Beta"),
                                          via: QueryVia(from: QueryEnd(id: id(5)), to: QueryEnd(id: id(6)))))
    },
    test("the view decides what a connection went through: recorded leaves a lens's end at the lens, as a stand-in with nothing to stand for does") {
        let h = try answeredRelay()
        let recorded = try require(try ran("#\(uuid(8))", edges: .recorded, on: h).rows.first?.connection)
        expectEqual(recorded, QueryConnection(type: "wire", from: QueryEnd(id: id(3), title: "Gamma"), to: QueryEnd(id: id(6))))
        let pending = try relay()
        let waiting = try require(try ran("#\(uuid(8))", on: pending).rows.first?.connection)
        expectEqual(waiting, recorded, "as drawn: nothing was provided")
        let literal = try require(try ran("#\(uuid(7))", edges: .literal, on: h).rows.first?.connection)
        expectEqual(literal, QueryConnection(type: "wire", from: QueryEnd(id: id(3), title: "Gamma"), to: QueryEnd(id: id(5))))
    },
    test("pairs are in the file's order, whatever order what a stand-in stands for is answered in") {
        let h = try answeredRelay()
        try require(h.editor.topology).provide([id(6): provided("q", [id(3), id(2), id(1)], 2)])
        let connection = try require(try ran("#\(uuid(8))", on: h).rows.first?.connection)
        expectEqual(connection.to, QueryEnd(id: id(1), title: "Alpha"))
        expectEqual(connection.more?.map(\.to.id), [id(2), id(3)])
        expectEqual(connection.via?.to, QueryEnd(id: id(6)))
    },
])

/// A link into a shape that has a caption (`:into-captioned`), a word that judges a link by the record at its end; and proxies hold
/// captions, so a stand-in's record can change and what it stands for not.
private func captionedEndsPlugin() -> Contributor {
    Contributor(id: "captioned-ends") { registrar in
        registrar.optIn(Proxy.self, to: Caption.self)
        registrar.queryPseudoClass("into-captioned", "a link into a shape with a caption", example: "link:into-captioned", reads: .file,
                                   prepare: { (_: QueryFilePreparation) in () },
                                   matches: { shape, _ in
                                       let topology = shape.topology
                                       return topology.edges(carriedBy: shape.record.id).contains { topology.shape($0.target)?[Caption.self] != nil } ? .yes : .no
                                   })
    }
}

/// What leads to a shape: what has a wire to it, and a stand-in for it that a wire comes into, or none leaves.
private let leadsTo = ":edge-to(:scope, wire), :edge-to(:scope, stands-for):as-drawn(:edge-from(*, wire), :not(:edge-to(*, wire)))"

@MainActor let asDrawnTests = Suite("Edges read as they were drawn (:as-drawn)", [
    test("what its list matches with every edge at the shape it was drawn to, whatever view the query is asked in: a stand-in's edges are its own") {
        let h = try answeredRelay()
        let lens = "#\(uuid(6))", proxy = "#\(uuid(5))"
        // As drawn: 3 to the proxy (7), 3 to the lens (8), 3 to 1 (9), the proxy to the lens (10).
        let cases: [(query: String, found: [Int])] = [
            ("chore:as-drawn(:edge-to(\(proxy)))", [3]),
            (#"chore:as-drawn(:edge-to("Alpha"))"#, [3]),
            (#"chore:as-drawn(:edge-to("Beta"))"#, []),
            ("chore:as-drawn(:connected-to(*))", [1, 3]),
            ("chore:not(:as-drawn(:connected-to(*)))", [2]),
            // Which stand-ins an arrow comes into, which one leaves, and which none does.
            ("proxy:as-drawn(:edge-from(*, wire))", [5]),
            ("proxy:as-drawn(:edge-to(*, wire))", [5]),
            ("lens:as-drawn(:edge-from(*, wire))", [6]),
            ("lens:as-drawn(:edge-to(*, wire))", []),
            ("lens:as-drawn(:not(:edge-to(*, wire)))", [6]),
            // A list matches what any of its items does.
            ("chore:as-drawn(:edge-to(lens), :edge-from(*))", [1, 3]),
            // Connections by their drawn ends, and what they start and end at.
            ("link:as-drawn(:ends-at(proxy))", [7]),
            ("link:as-drawn(:starts-at(proxy), :ends-at(lens))", [8, 10]),
            ("link:as-drawn(:between(chore, lens))", [8]),
            (":as-drawn(:end-of(link))", [1, 5, 6]),
            (":as-drawn(:start-of(link))", [3, 5]),
            // As far as they go: from Gamma to the proxy, the lens and Alpha; the lens is what the proxy leads to.
            (#":as-drawn(:downstream-of("Gamma"))"#, [1, 5, 6]),
            (":as-drawn(:upstream-of(\(lens)))", [3, 5]),
            (#"chore:as-drawn(:component-of("Alpha"))"#, [3]),
            // Nothing stands for anything as drawn, and one inside another reads as it does alone.
            (":as-drawn(:edge-to(*, stands-for), :edge-from(*, stands-for))", []),
            ("chore:as-drawn(:edge-to(:as-drawn(proxy:edge-to(lens))))", [3]),
        ]
        for (query, found) in cases {
            for view: EdgeView in [.resolved, .recorded, .literal] {
                expectEqual(try ran(query, edges: view, on: h).rows.map(\.id), found.map(id), "\(query), \(view)")
            }
            // As the same words with nothing round them, asked in the literal view.
            let bare = query.replacingOccurrences(of: ":as-drawn(", with: ":is(")
            expectEqual(try ran(bare, edges: .literal, on: h).rows.map(\.id), found.map(id), "\(bare), literal")
        }
    },
    test("it reads what is inside it alone so: what is beside it, and round it, reads the view the query is asked in") {
        let h = try answeredRelay()
        let cases: [(query: String, resolved: [Int], recorded: [Int], literal: [Int])] = [
            (#"proxy:edge-to("Alpha", stands-for):as-drawn(:edge-from(*, wire))"#, [5], [5], []),
            (#"proxy:as-drawn(:edge-from(*, wire)):edge-to("Alpha", stands-for)"#, [5], [5], []),
            // What has an edge to the lens as drawn is Gamma and the proxy; what Gamma has an edge to is read in the view asked.
            ("chore:edge-from(:as-drawn(:edge-to(lens)))", [1, 2], [1], [1]),
            (#"chore:as-drawn(:edge-to(proxy)), chore:edge-to("Beta")"#, [1, 3], [3], [3]),
        ]
        for (query, resolved, recorded, literal) in cases {
            for (view, found) in [(EdgeView.resolved, resolved), (.recorded, recorded), (.literal, literal)] {
                expectEqual(try ran(query, edges: view, on: h).rows.map(\.id), found.map(id), "\(query), \(view)")
            }
        }
    },
    test("in a batch, each request after one reads its own view, and so does the rest of one that stopped inside it for the main actor") {
        let h = try answeredRelay()
        h.editor.transact("Flag") { $0.update(id(1)) { $0[Flagged.self] = true } }
        let into = "chore:as-drawn(:edge-to(proxy))", beta = #"chore:connected-to("Beta")"#
        // Only the main actor says what is audited: it is asked from inside, and the answer goes on where it was.
        let audited = #"chore:as-drawn(:edge-to(:audited)):connected-to("Beta")"#
        let answers = try batched([QueryMatchRequest(into), QueryMatchRequest(beta), QueryMatchRequest(audited), QueryMatchRequest(beta), QueryMatchRequest(into, edges: .literal),
                                   QueryMatchRequest(beta, edges: .literal), QueryMatchRequest(audited, edges: .literal), QueryMatchRequest(beta)], on: h)
        expectEqual(answers.compactMap { found($0)?.ids }, [[3], [1, 3], [3], [1, 3], [3], [], [], [1, 3]].map { $0.map(id) })
    },
    test("an edge to any shape at all is asked of a few shapes alone: every shape is walked for none of them, whichever way the edge goes") {
        let h = try answeredRelay()
        let queries = try require(h.editor.queries), proxy = "#\(uuid(5))"
        let before = queries.universeWalks
        for (query, found) in [("\(proxy):as-drawn(:edge-from(*, wire))", [5]), ("\(proxy):as-drawn(:edge-to(*, wire))", [5]), ("\(proxy):connected-to(*, wire)", []),
                               ("#\(uuid(3)):edge-to(*)", [3]), ("#\(uuid(3)):edge-from(*)", []), ("#\(uuid(3)):not(:edge-from(*))", [3]),
                               ("chore:edge-from(#\(uuid(3))):edge-from(*)", [1, 2])] {
            expectEqual(try matched(query, on: h), found.map(id), query)
        }
        expectEqual(queries.universeWalks - before, 0)
        // An end that is gone is no shape: an edge to it is to nothing.
        h.editor.transact("Delete") { $0.delete([id(6)]) }
        expectEqual(try matched("\(proxy):as-drawn(:edge-to(*, wire))", on: h), [], "the lens is gone, and the wire to it leads nowhere")
        expectEqual(try matched("\(proxy):as-drawn(:edge-from(*, wire))", on: h), [id(5)])
    },
    test("a walk steps through it at every hop: a stand-in that arrows only leave is on no way to what it stands for") {
        // Alpha 1, Beta 2, Gamma 3, Delta 4 and Eve 5: Delta to Gamma to Alpha. Stand-ins for Alpha: 11, with a wire to Beta alone; 12, with one from
        // Eve; 13, with one from Eve and one to Beta; 14, with none. For Gamma: 15, with a wire to Beta alone, and 16, with none.
        let names = ["Alpha", "Beta", "Gamma", "Delta", "Eve"]
        let file = CanvasFile(root: CanvasDocument(shapes: names.enumerated().map { chore(id($0.offset + 1), caption: $0.element) }
            + (11...14).map { proxy(id($0), [id(1)]) } + (15...16).map { proxy(id($0), [id(3)]) }
            + [link(id(100), id(4), id(3)), link(id(101), id(3), id(1)), link(id(102), id(11), id(2)), link(id(103), id(5), id(12)), link(id(104), id(5), id(13)),
               link(id(105), id(13), id(2)), link(id(106), id(15), id(2))]))
        let h = try relay(file: file)
        let reach = try reached(from: 1, step: leadsTo, between: upBetween, on: h)
        expectEqual(reach.met.mapValues(\.hop), hops([3: 1, 5: 1, 12: 1, 13: 1, 14: 1, 4: 2, 16: 2]), "neither 11 nor 15")
        expectEqual(reach.met[4], Met(hop: 2, ways: 1, share: 0.5), "Gamma's way on splits between Delta and the stand-in with no wires")
        // The one hop alone, as a batch answers it, is what the walk finds first.
        let one = try batched([QueryMatchRequest(leadsTo, scope: id(1)), QueryMatchRequest(leadsTo, scope: id(3))], on: h)
        expectEqual(one.compactMap { found($0)?.ids }, [[3, 5, 12, 13, 14], [4, 16]].map { $0.map(id) })
    },
    test("a reader goes by the edges as drawn: an answer is told of a wire moved from a stand-in to what it stands for, where every resolved edge is as it was") {
        let h = try relay(more: [captionedEndsPlugin()])
        let first = try takeUp(h)
        let text = "#\(uuid(5)):as-drawn(:edge-from(#\(uuid(3))))", ends = "#\(uuid(7)):as-drawn(:ends-at(#\(uuid(5))))"
        let into = try terms(text, in: first), drawn = try terms(ends, in: first)
        expectEqual(into.ids, [id(5)])
        expectEqual(drawn.ids, [id(7)])
        expect(Set(into.edged).contains(id(5)), "the proxy's own edges are read")
        expect(Set(drawn.met).isSuperset(of: ids([7, 5])), "the link, and the proxy it is drawn to")
        var touched: Set<ShapeID> = []
        let following = try require(h.editor.topology).follow { change in touched.formUnion(change.touchedByType[WireEdge.id] ?? []) }
        defer { following.cancel() }
        h.editor.transact("Retarget") { $0.update(id(7), as: Link.self) { $0.props.to = id(1) } }
        expect(!touched.isDisjoint(with: into.edged), "Topology tells the end the wire was drawn to: \(touched)")
        let second = try takeUp(h)
        expectEqual(try terms(text, in: second).ids, [])
        expectEqual(try terms(ends, in: second).ids, [])
        expectEqual(try terms(#"#\#(uuid(3)):edge-to("Alpha", wire)"#, in: second).ids, [id(3)], "and as it reads, the wire is where it was")
        // A word that judges a link by what it is drawn to: written, that says to ask whole, though no resolved edge is at it.
        let word = "link:as-drawn(:into-captioned)", before = try terms(word, in: second)
        expectEqual(before.ids, [id(7), id(9)], "both end at Alpha now")
        h.editor.transact("Retarget") { $0.update(id(7), as: Link.self) { $0.props.to = id(5) } }
        let third = try takeUp(h), was = try terms(word, in: third), plan = try planned(word, scope: false, in: third)
        expectEqual(was.ids, [id(9)], "a proxy with no caption")
        h.editor.transact("Caption") { $0.update(id(5)) { $0[Caption.self] = "Ay" } }
        let fourth = try takeUp(h)
        expectEqual(try fourth.recheck([id(5)], of: plan, scope: nil, since: was), nil)
        expectEqual(try terms(word, in: fourth).ids, [id(7), id(9)])
        expectEqual(try terms("link:into-captioned", in: fourth).ids, [id(7), id(9)], "resolved, the link ends at Alpha, captioned all along")
    },
    test("a standing query keeps what each part inside it matched as drawn, one its first answer never came to among them") {
        // Beta has a wire to the proxy; what Gamma has one to is the proxy, the lens and Alpha as drawn, and Alpha and Beta as it reads.
        let file = CanvasFile(root: CanvasDocument(shapes: Relay().file.root.shapes + [link(id(11), id(2), id(5))]))
        let h = try relay(file: file)
        try require(h.editor.topology).provide([id(6): provided("q", [id(2)])])
        // The file has no tile yet, so nothing asks what Gamma has a wire to: that is worked out by itself, for later.
        let text = "tile:as-drawn(:edge-to(:edge-from(#\(uuid(3)), wire), wire))"
        let query = try standing(text, on: h)
        expectEqual(query.matches, [])
        let before = asked(on: h)
        h.editor.transact("Turn") { $0.turn(id(2), into: Tile(unit)) }
        settle(query)
        expectEqual(query.matches, ids([2]), "its wire is drawn to the proxy, as one of Gamma's is")
        expectEqual(query.matches, try afresh(text, on: h))
        expectEqual(asked(on: h)[1], before[1] + 1, "the new tile asked alone")
        expectEqual(asked(on: h)[0], before[0] + 1, "and the whole file only by the one that stands afresh")
    },
    test("a standing query is asked again when a wire is drawn to another shape, though it reads as it did, and when what it is drawn to is written") {
        let h = try relay(more: [captionedEndsPlugin()])
        let texts = ["chore:as-drawn(:edge-to(proxy))", "proxy:as-drawn(:edge-from(*, wire))", "proxy:as-drawn(:not(:edge-from(*, wire)))", #"chore:edge-to("Alpha")"#,
                     "link:as-drawn(:into-captioned)"]
        let queries = try texts.map { try standing($0, on: h) }
        @MainActor func agree(_ expected: [[Int]], _ why: String) throws {
            for query in queries { settle(query) }
            expectEqual(queries.map(\.matches), expected.map { ids($0) }, why)
            for (text, query) in zip(texts, queries) { expectEqual(query.matches, try afresh(text, on: h), "\(text): \(why)") }
        }
        try agree([[3], [5], [], [3], [9]], "7 is drawn from Gamma to the proxy")
        h.editor.transact("Retarget") { $0.update(id(7), as: Link.self) { $0.props.to = id(1) } }
        try agree([[], [], [5], [3], [7, 9]], "7 is drawn to Alpha")
        h.editor.undo()
        try agree([[3], [5], [], [3], [9]], "and back")
        let before = asked(on: h)
        h.editor.transact("Caption") { $0.update(id(5)) { $0[Caption.self] = "Ay" } }
        for query in queries { settle(query) }
        expectEqual(asked(on: h)[0], before[0], "no edge moved: no whole file asked")
        try agree([[3], [5], [], [3], [7, 9]], "the proxy that 7 is drawn to has a caption")
    },
])
