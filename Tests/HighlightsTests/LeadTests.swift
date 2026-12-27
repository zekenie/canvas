import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Highlights
import Neighbors
import Selection
import TestKit
import Topology

// What a highlight leads to, lit with it, and what is on other boards than the one shown: marked by what stands for it there, or led to by a
// label at the view's edge.

extension EditorHarness {
    /// Points `shapes` out with what they lead to, and waits until that is lit.
    fileprivate func lead(_ shapes: ShapeID..., down: Int? = nil, up: Int? = nil, style: HighlightStyle = .marker, waits: Bool = true) throws {
        let editor = editor, places = shapes.map { PartAddress($0) }
        let reach = try awaitResult { try await editor.reach?.reach(of: places, downstream: down, upstream: up) }
        highlights.show(Highlight(shapes.map { HighlightTarget($0) }, style: style, reach: reach))
        if waits { settle() }
    }

    fileprivate var lit: Set<ShapeID> { Set((editor.reach?.toldHops ?? [:]).keys.filter { editor.document[$0]?.kind != Wire.kind }) }
    fileprivate var names: [String] { highlights.labels.map(\.name) }

    /// Whether the marker's loop is round a shape: ink beside each of its sides.
    fileprivate func isMarked(_ id: ShapeID) throws -> Bool {
        let rep = renderBitmap(editor, size: CGSize(width: 1000, height: 700), scale: 2), box = try inView(id), middle = box.insetBy(dx: box.width / 4, dy: box.height / 4)
        func hasInk(_ rect: CGRect) -> Bool {
            stride(from: rect.minY, through: rect.maxY, by: 1).contains { y in
                stride(from: rect.minX, through: rect.maxX, by: 1).contains { x in
                    let color = pixel(rep, at: CGPoint(x: x, y: y), scale: 2)
                    return color[0] > 190 && color[1] > 170 && color[2] < 130
                }
            }
        }
        return [CGRect(x: box.minX - 20, y: middle.minY, width: 20, height: middle.height), CGRect(x: box.maxX, y: middle.minY, width: 20, height: middle.height),
                CGRect(x: middle.minX, y: box.minY - 20, width: middle.width, height: 20), CGRect(x: middle.minX, y: box.maxY, width: middle.width, height: 20)]
            .allSatisfy(hasInk)
    }

    fileprivate func goOn() -> Bool {
        hold(.shift)
        defer { hold([]) }
        return key("H")
    }
}

@MainActor let leadTests = Suite("Highlights: what it leads to, and other boards", [
    test("what it leads to is lit once the mark is nearly drawn, with nothing dimmed, and goes with the highlight") {
        let t = Town(), h = try highlightHarness(t.file)
        h.enter(t.data)
        try h.lead(t.payments, down: 1, up: 1, waits: false)
        h.play(64)
        expect(h.editor.reach?.told == nil, "first the thing, then where it goes")
        h.settle()
        expectEqual(h.lit, [t.orders, t.ledger])
        expectEqual(h.editor.selection, nil)
        expect(try h.isMarked(t.payments))
        h.highlights.dismiss()
        h.play(400)
        expect(h.editor.reach?.told == nil)
        expectEqual(h.lit, [])
    },
    test("the view makes room for what is one step away, where that fits") {
        let a = ShapeID(), b = ShapeID(), c = ShapeID()
        let file = CanvasFile(root: CanvasDocument(shapes: [
            leaf("a", at: CGPoint(x: 5000, y: 0), id: a), leaf("b", at: CGPoint(x: 5500, y: 0), id: b), leaf("c", at: CGPoint(x: 9000, y: 0), id: c), wire(a, b), wire(b, c),
        ]))
        let h = try highlightHarness(file)
        try h.lead(a, down: .max)
        expect(CGRect(origin: .zero, size: view).contains(try h.inView(a).union(try h.inView(b))))
        expectEqual(h.lit, [b, c])
        expect(h.names.isEmpty, "what is lit further along on this board has none: the minimap has it")
    },
    test("each other board that holds some of it has a label, the nearest first, named by the nearest there; one a card here holds, or that a reference here stands for, has none") {
        let t = Town(), h = try highlightHarness(t.file)
        h.enter(t.data)
        try h.lead(t.payments, up: .max)
        expectEqual(h.names, ["audit · Board", "charge + 2 · Billing", "receipt · Mail"])
        expect(h.highlights.labels.allSatisfy { $0.angle == nil })
        let rects = h.highlights.labels.map(\.rect)
        for (one, next) in zip(rects, rects.dropFirst()) { expect(one.maxX < next.minX && one.maxY == next.maxY, "read as the key goes round them: \(rects)") }
        expectClose((rects[0].minX + rects[2].maxX) / 2, view.width / 2)
        h.editor.showBoard(.root)
        h.settle()
        expectEqual(h.lit, [t.audit, t.billing, t.mail])
        expectEqual(h.names, [], "all of it is here, or held by a card here")
    },
    test("a click on one shows that board, at what is there with the reference to what was pointed out, marked and lit; Back comes away, and ⇧H goes round them") {
        let t = Town(), h = try highlightHarness(t.file)
        h.enter(t.data)
        try h.lead(t.payments, up: .max)
        let label = try require(h.highlights.labels.first { $0.name.hasPrefix("charge") })
        h.click(at: CGPoint(x: label.rect.midX, y: label.rect.midY))
        h.settle()
        expectEqual(h.editor.board, BoardID(owner: t.billing))
        expectEqual(h.shown, [t.payments], "a press on it is no answer to the highlight")
        for id in [t.charge, t.refund, t.onBilling] { expect(CGRect(origin: .zero, size: view).contains(try h.inView(id))) }
        expectEqual(h.lit, [t.charge, t.refund, t.retry])
        expect(try h.isMarked(t.onBilling))
        expect(!h.names.contains { $0.contains("payments") }, "it is stood for here")
        h.editor.goBack()
        h.settle()
        expectEqual(h.editor.board, BoardID(owner: t.data))
        // The next after the one last gone to, then round again from what was pointed out.
        var met: [BoardID] = []
        for _ in 0..<3 {
            expect(h.goOn())
            h.settle()
            met.append(h.editor.board)
        }
        expectEqual(met, [BoardID(owner: t.mail), BoardID(owner: t.data), .root])
        expect(!h.highlights.canGo, "all of it shows on that one")
    },
    test("no label over another, however long the names: as many as there is room for, and the key reaches the rest") {
        let boards = (0..<6).map { _ in ShapeID() }, hub = ShapeID(), home = ShapeID(), users = (0..<6).map { _ in ShapeID() }
        let long = "a name that takes all the room a label has for one"
        var children = [home: CanvasDocument(shapes: [leaf("hub", at: CGPoint(x: 400, y: 300), id: hub)])]
        for (board, user) in zip(boards, users) {
            let stand = ShapeID()
            children[board] = CanvasDocument(shapes: [leaf(long, at: .zero, id: user), proxy(for: hub, at: CGPoint(x: 300, y: 0), id: stand), wire(user, stand)])
        }
        let cards = ([home] + boards).enumerated().map { pocket("p\($0)", at: CGPoint(x: CGFloat($0) * 200, y: 0), id: $1) }
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: cards), children: children))
        h.enter(home)
        h.editor.coveredCorners.bottomLeft = CGSize(width: 220, height: 150)
        try h.lead(hub, up: 1)
        let rects = h.highlights.labels.map(\.rect)
        expect((1...3).contains(rects.count), "\(rects.count)")
        for (at, rect) in rects.enumerated() { for other in rects[(at + 1)...] { expect(!rect.intersects(other)) } }
        var met: Set<BoardID> = []
        for _ in 0..<6 {
            expect(h.goOn())
            h.settle()
            met.insert(h.editor.board)
        }
        expectEqual(met, Set(boards.map { BoardID(owner: $0) }))
    },
    test("one asked for as they were busy isn't lit before they get to it") {
        let t = Town(), h = try highlightHarness(t.file)
        h.press(at: h.view(CGPoint(x: 300, y: 450)))
        h.drag(to: h.view(CGPoint(x: 320, y: 460)))
        try h.lead(t.payments, up: 1)
        h.release()
        expect(h.editor.reach?.told == nil)
        expectEqual(h.names, ["payments · Data"], "though what stands for it is in view, and marked")
        expect(try h.isMarked(t.onTop))
        expect(h.goOn())
        h.settle()
        expectEqual(h.editor.board, BoardID(owner: t.data))
        expectEqual(h.lit, [t.orders])
    },
    test("asked for as they were busy and come upon by hand, it plays from then, and what it leads to is lit; what stands for it on another board is no such") {
        let t = Town(), h = try highlightHarness(t.file)
        h.enter(t.data)
        h.editor.camera = Camera(origin: CGPoint(x: 3000, y: 0), zoom: 1)
        h.press(at: CGPoint(x: 200, y: 600))
        h.drag(to: CGPoint(x: 260, y: 640))
        expect(h.editor.session != nil)
        try h.lead(t.payments, up: 1)
        h.release()
        h.settle()
        expectEqual(h.names, ["payments"])
        expectEqual(h.lit, [])
        // They scroll there.
        h.editor.camera = Camera(origin: .zero, zoom: 1)
        expect(try !h.isMarked(t.payments), "it is drawn from now")
        h.settle()
        expect(try h.isMarked(t.payments))
        expectEqual(h.lit, [t.orders])
        expect(!h.names.contains("payments"), "none for what they see: \(h.names)")
    },
    test("one on another board is marked by the reference near what is pointed at here, before the card that holds it, and by that one however the view moves") {
        let home = ShapeID(), first = ShapeID(), thing = ShapeID(), near = ShapeID(), far = ShapeID()
        let file = CanvasFile(root: CanvasDocument(shapes: [
            leaf("first", at: CGPoint(x: 400, y: 300), id: first), pocket("home", at: CGPoint(x: 300, y: 500), id: home),
            proxy(for: thing, at: CGPoint(x: 750, y: 320), id: near), proxy(for: thing, at: CGPoint(x: 1800, y: 320), id: far),
        ]), children: [home: CanvasDocument(shapes: [leaf("thing", at: .zero, id: thing)])])
        let h = try highlightHarness(file)
        h.show(first, thing)
        h.play(1500)
        expect(try h.isMarked(near) && h.isMarked(first))
        expect(try !h.isMarked(home))
        h.editor.camera.pan(by: CGSize(width: -1000, height: 0))
        h.play(100)
        expect(try !h.isMarked(far))
        expect(h.names.contains("thing"), "\(h.names)")
        h.editor.transact("Delete") {
            $0.byAgent = true
            $0.delete([near])
        }
        h.play(100)
        expect(try !h.isMarked(far), "that is far from the first of them, and the card isn't")
        h.editor.camera.pan(by: CGSize(width: 1000, height: 0))
        h.play(100)
        expect(try h.isMarked(home))
        h.editor.transact("Delete") {
            $0.byAgent = true
            $0.delete([home])
        }
        h.play(100)
        expect(h.names.isEmpty && h.shown == [first, thing], "gone with its board")
    },
    test("gone to by a label, a board's mark is on the reference by the nearest thing lit there, wherever the view was on it; come to by hand, on the one they look at") {
        let home = ShapeID(), away = ShapeID(), hub = ShapeID(), users = [ShapeID(), ShapeID(), ShapeID()], stands = [ShapeID(), ShapeID(), ShapeID()]
        let shapes = zip(users, stands).enumerated().flatMap { at, pair in
            [leaf("user \(at)", at: CGPoint(x: 0, y: CGFloat(at) * 300), id: pair.0), proxy(for: hub, at: CGPoint(x: 300, y: CGFloat(at) * 300), id: pair.1), wire(pair.0, pair.1)]
        }
        let file = CanvasFile(root: CanvasDocument(shapes: [pocket("home", at: .zero, id: home), pocket("away", at: CGPoint(x: 300, y: 0), id: away)]),
                              children: [home: CanvasDocument(shapes: [leaf("hub", at: CGPoint(x: 400, y: 300), id: hub)]), away: CanvasDocument(shapes: shapes)])
        for byHand in [false, true] {
            let h = try highlightHarness(file)
            h.enter(away)
            h.editor.camera = Camera(origin: CGPoint(x: -200, y: 300), zoom: 1)
            h.enter(home)
            try h.lead(hub, up: 1)
            if byHand { h.enter(away) } else { expect(h.goOn()) }
            h.settle()
            expectEqual(try stands.map(h.isMarked), byHand ? [false, false, true] : [true, false, false])
        }
    },
    test("a row is marked by a reference to that row, never by one to another; without one by one to its shape") {
        let home = ShapeID(), table = ShapeID(), first = ShapeID(), own = ShapeID(), other = ShapeID(), whole = ShapeID()
        let made = roster("orders", at: .zero, rows: ["id", "total"], id: table), rows = try require(made.typed(as: Roster.self)).props.rows
        let file = CanvasFile(root: CanvasDocument(shapes: [
            leaf("first", at: CGPoint(x: 400, y: 100), id: first), pocket("home", at: CGPoint(x: 100, y: 500), id: home), proxy(for: table, row: rows[0].id, at: CGPoint(x: 400, y: 300), id: other),
            proxy(for: table, at: CGPoint(x: 600, y: 300), id: whole), proxy(for: table, row: rows[1].id, at: CGPoint(x: 800, y: 300), id: own),
        ]), children: [home: CanvasDocument(shapes: [made])])
        let h = try highlightHarness(file), total = HighlightTarget(table, .row(rows[1].id))
        h.highlights.show(Highlight([HighlightTarget(first), total]))
        h.play(1500)
        expectEqual(try [own, whole, other, home].map(h.isMarked), [true, false, false, false])
        h.editor.transact("Delete") {
            $0.byAgent = true
            $0.delete([own])
        }
        h.play(100)
        expectEqual(try [whole, other, home].map(h.isMarked), [true, false, false])
        h.editor.transact("Delete") {
            $0.byAgent = true
            $0.delete([whole])
        }
        h.play(100)
        expectEqual(try [other, home].map(h.isMarked), [false, true])
    },
    test("what VoiceOver hears says how many there are each way") {
        let t = Town(), h = try highlightHarness(t.file)
        h.enter(t.data)
        try h.lead(t.payments, down: 1, up: .max)
        expect(h.editor.announcements.contains("Highlighted payments. Points to 1, pointed to by 6"), "\(h.editor.announcements)")
    },
])
