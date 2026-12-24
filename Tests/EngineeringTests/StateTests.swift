import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import Engineering
import Find
import Geometry
import Selection
import TestKit
import TextEditing
import Titles
import Topology

// A state: the kind kept, named, sized by its words and drawn (the dot of a start, the ring of an end), typed in place by the keys, a
// start by the menu and `/start-state`, what VoiceOver and Find have of it, and a column's values drawn as states. Straps stand for arrows
// here; ⌘L's next state and a frame round a column's are CompositionTests' (`stateShippedTests`).

/// Connects a strap's ends, as an arrow's are, over `kitPlugins`.
@MainActor private func machineHarness() throws -> EditorHarness {
    let h = try EditorHarness(plugins: kitPlugins(find: true) + [StrapsPlugin(), strapConnector()])
    h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
    h.editor.turn(EngineeringKit.self, on: true)
    h.editor.undoHistory.seal()
    return h
}

extension EditorHarness {
    @discardableResult
    fileprivate func state(_ name: String?, _ words: String = "", start: Bool = false, at origin: CGPoint = CGPoint(x: 100, y: 100)) -> ShapeID {
        let id = add(MachineState(frame: CGRect(origin: origin, size: CGSize(width: 100, height: 40)), text: words, start: start), titled: name)
        editor.undoHistory.seal()
        return id
    }

    /// An arrow from one shape to another.
    @discardableResult
    fileprivate func move(_ from: ShapeID, _ to: ShapeID) -> ShapeID {
        let strap = ShapeRecord(Strap(from: PartAddress(from), to: PartAddress(to)))
        editor.transact { $0.insert(strap) }
        editor.undoHistory.seal()
        return strap.id
    }

    fileprivate func props(_ id: ShapeID) -> MachineState? { editor.document[id]?.typed(as: MachineState.self)?.props }
    fileprivate func bounds(_ id: ShapeID) -> CGRect { editor.shapeContext.geometry(of: id)?.bounds ?? .zero }
    /// The states VoiceOver says of a state, after its kind.
    fileprivate func said(_ id: ShapeID) -> [String] {
        ((editor.accessibleDescription(of: id)?.label ?? "").components(separatedBy: ", State").last ?? "").components(separatedBy: ", ").filter { !$0.isEmpty }
    }
    fileprivate var states: [String] { shapes(MachineState.kind).map { $0[TitleProperty.self] ?? "" } }
}

/// `orders` with a status its rule lists.
private func statused(_ rules: [String], default value: String? = "'pending'") -> DatabaseTable {
    var table = orders()
    table.columns[2].default = value
    table.rules = rules.map { TableRule(text: $0) }
    return table
}

@MainActor let stateTests = Suite("States", [
    test("every member round-trips through a board; one with nothing said has neither member; it has a name, no rows, and holds nothing") {
        let codec = BoardCodec(registry: try Registry(plugins: kitPlugins()))
        var paid = ShapeRecord(MachineState(frame: CGRect(x: 0, y: 0, width: 100, height: 55), text: "Card charged", start: true))
        paid[TitleProperty.self] = "paid"
        let bare = ShapeRecord(MachineState(frame: CGRect(x: 200, y: 0, width: 63, height: 39)))
        let file = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(paid), AnyShapeRecord(bare)]))
        expectEqual(try codec.decode(try codec.encode(file)).file, file)
        let h = try kitHarness()
        h.editor.transact { $0.insert(paid) }
        let record = try require(h.editor.document[paid.id])
        expectEqual(h.editor.registry.title(of: record), "paid")
        expectEqual(h.editor.registry.parts(of: record)?.count ?? 0, 0)
        expect(!h.editor.registry.containingKinds.contains(MachineState.kind))
    },
    test("a state is as wide as its longest line and as tall as its lines, from its top left; words past the widest go over; a sign gets room at its left") {
        let h = try kitHarness()
        let bare = h.bounds(h.state("paid")), worded = h.bounds(h.state("paid", "Card charged, receipt sent")), long = h.bounds(h.state("paid", String(repeating: "Waits for the courier. ", count: 6)))
        expectEqual(bare.origin, CGPoint(x: 100, y: 100))
        expect(worded.width > bare.width && worded.height > bare.height, "\(bare) \(worded)")
        expect(long.width <= 220 + 2 * 26 + 1, "no wider than its words go: \(long)")
        expect(long.height > worded.height + 16, "over onto more lines: \(long)")
        let id = h.state("partially refunded"), unmarked = h.bounds(id).width
        h.editor.transact { $0.update(id, as: MachineState.self) { $0[DiffProperty.self] = .added } }
        expect(h.bounds(id).width > unmarked, "room for its +")
        expect(h.bounds(h.state(nil)).width >= 56, "an untitled one is no sliver")
    },
    test("an end is one that's come to and not left: by an arrow from another state, with none to another; one to itself, a table or a note is no way out") {
        let h = try machineHarness()
        let pending = h.state("pending", start: true), paid = h.state("paid", at: CGPoint(x: 400, y: 100)), table = h.add(orders(CGRect(x: 100, y: 400, width: 260, height: 100)), titled: "orders")
        expectEqual([h.said(pending), h.said(paid)], [["start"], []], "nothing joined: no end")
        h.move(pending, paid)
        expectEqual([h.said(pending), h.said(paid)], [["start"], ["end"]])
        h.move(paid, paid)
        h.move(paid, table)
        expectEqual(h.said(paid), ["end"], "to itself and to a table is no way out")
        let refunded = h.state("refunded", at: CGPoint(x: 700, y: 100)), on = h.move(paid, refunded)
        expectEqual([h.said(paid), h.said(refunded)], [[], ["end"]])
        h.editor.transact { $0.delete([on]) }
        expectEqual([h.said(paid), h.said(refunded)], [["end"], []])
        let alone = h.state("draft", at: CGPoint(x: 700, y: 400))
        h.move(table, alone)
        expectEqual(h.said(alone), [], "a table is no state it's come to from")
    },
    test("drawn: a dot at the left of a start, a ring round an end, none round one with a way out, in light and dark") {
        let h = try machineHarness()
        let first = h.state("pending", start: true, at: CGPoint(x: 100, y: 100)), last = h.state("paid", at: CGPoint(x: 340, y: 100))
        h.move(first, last)
        for dark in [false, true] {
            let ground = pixel(render(h.editor, dark: dark), at: CGPoint(x: 20, y: 300))
            let bitmap = render(h.editor, dark: dark), a = h.bounds(first), b = h.bounds(last)
            @MainActor func inked(_ rect: CGRect) -> Bool {
                stride(from: rect.minX, through: rect.maxX, by: 1).contains { x in
                    let seen = pixel(bitmap, at: CGPoint(x: x, y: rect.midY))
                    return zip(seen, ground).contains { abs($0 - $1) > 60 }
                }
            }
            expect(inked(CGRect(x: a.minX - 32, y: a.midY, width: 11, height: 0)), "the start's dot, dark \(dark)")
            expect(!inked(CGRect(x: b.minX - 32, y: b.midY, width: 11, height: 0)), "none on the other, dark \(dark)")
            expect(inked(CGRect(x: b.maxX + 3, y: b.midY, width: 5, height: 0)), "the end's ring, dark \(dark)")
            expect(!inked(CGRect(x: a.maxX + 3, y: a.midY + 8, width: 5, height: 0)), "none on the first, dark \(dark)")
        }
    },
    test("its text doesn't move as editing starts: the editor's lines fall on the render's, at 1× and 2×, zoomed in and out") {
        for (scale, zoom) in [(1, 1), (2, 1), (1, 2), (2, 0.6)] as [(CGFloat, CGFloat)] {
            let h = try kitHarness(), editor = h.editor
            editor.camera.setZoom(zoom, around: .zero)
            let id = h.state("refunded", "Money back to the card, all or part of what was paid", at: CGPoint(x: 20, y: 15))
            let size = CGSize(width: 300 * zoom, height: 120 * zoom), inView = editor.camera.toView(h.bounds(id)).insetBy(dx: 4, dy: 4)
            editor.selectedShapeIDs = []
            let drawn = renderBitmap(editor, size: size, scale: scale)
            expect(editor.beginEditing(id))
            editor.selectedShapeIDs = []
            let fill = renderBitmap(editor, size: size, scale: scale)
            let edited = renderBitmap(editor, size: size, scale: scale, editing: try require(editor.makeEditingView()))
            let tops = lineTops(drawn, over: fill, in: inView, scale: scale)
            expect(tops.count >= 2, "at \(scale)×, zoom \(zoom): the render's lines, \(tops)")
            let typed = lineTops(edited, over: fill, in: inView, scale: scale)
            expect(typed.count == tops.count && zip(typed, tops).allSatisfy { abs($0 - $1) <= 1 }, "at \(scale)×, zoom \(zoom): \(typed) \(tops)")
        }
    },
    test("typed by the keys: S and a click, its name, ↩ its words, ↩ done, one step; ⌥↩ breaks a line of its words; blank words are none") {
        let b = try KitBench()
        b.window.makeFirstResponder(b.canvas)
        b.press(Chord("s"))
        expectEqual(b.editor.currentToolID, ToolID(placing: MachineState.kind))
        b.press(.return)
        let id = try require(b.h.shapes(MachineState.kind).first?.id)
        expectEqual(b.editor.editingShapeID, id, "its name is typed at once")
        b.type("paid")
        b.press(.return)
        expectEqual(b.h.props(id)?.text, "")
        let waiting = b.h.bounds(id).height
        b.type("Card charged")
        expectEqual(b.h.bounds(id).height, waiting, "the line kept for its words is where they go")
        b.press(Chord(Key.return, .option))
        b.type("receipt sent")
        b.press(.return)
        expectEqual(b.editor.editingShapeID, nil)
        expectEqual(b.editor.selectedShapeIDs, [id])
        expectEqual(b.editor.document[id]?[TitleProperty.self], "paid")
        expectEqual(b.h.props(id)?.text, "Card charged\nreceipt sent")
        expectEqual(b.undoName, "Add State")
        b.editor.undo()
        expect(b.h.shapes(MachineState.kind).isEmpty, "one step")
        b.editor.redo()
        b.begin(id)
        try require(b.window.firstResponder as? NSTextView).selectAll(nil)
        b.type("void")
        b.press(.return)
        expect(b.h.bounds(id).height > 45, "a line waits for its words")
        b.press(.escape)
        expectEqual(b.h.props(id)?.text, "")
        expect(b.h.bounds(id).height < 45, "and goes with the caret: \(b.h.bounds(id))")
        expectEqual(b.undoName, "Edit State")
    },
    test("⇧↩ makes another beside it, typed in its turn; Tab and ⇧Tab the next and the one before; each its own step") {
        let b = try KitBench()
        let first = b.h.state("pending", at: CGPoint(x: 300, y: 300))
        b.begin(first)
        b.press(Chord(Key.return, .shift))
        let second = try require(b.h.shapes(MachineState.kind).last?.id)
        expect(second != first)
        expectEqual(b.editor.editingShapeID, second)
        expect(!b.h.bounds(second).intersects(b.h.bounds(first)))
        b.type("paid")
        expectEqual(b.undoName, "Add State")
        b.press(Chord(Key.tab, .shift))
        expectEqual(b.editor.editingShapeID, first)
        b.press(.tab)
        expectEqual(b.editor.editingShapeID, second)
        b.press(.escape)
        expectEqual(b.h.states, ["pending", "paid"])
    },
    test("Start State: checked where it is one, on for all that aren't, off where all are, one step; a read-only one stays; /start-state; no pill on any") {
        let refusals = RefusalLog(), h = try kitHarness(refusals)
        let a = h.state("pending"), b = h.state("draft", at: CGPoint(x: 400, y: 100)), table = h.add(orders(CGRect(x: 100, y: 400, width: 260, height: 100)), titled: "orders")
        @MainActor func menu() -> [String] { h.secondaryClick(at: h.bounds(a).center)?.outline ?? [] }
        h.editor.selectedShapeIDs = [a]
        expect(menu().contains("Start State"), "\(menu())")
        expect(h.editor.toggleStart([a]))
        expectEqual(h.editor.undoHistory.undoName, "Make Start State")
        expect(menu().contains("✓ Start State"), "\(menu())")
        h.editor.selectedShapeIDs = [a, b, table]
        expect(h.slash("start-state", ""))
        expectEqual([a, b].map { h.props($0)?.start }, [true, true], "one that isn't makes all of them")
        expectEqual(h.editor.undoHistory.undoName, "Make Start State")
        expect(!h.offered.contains("start-state"), "they all are")
        expect(h.slash("clear-start-state", ""))
        expectEqual([a, b].map { h.props($0)?.start }, [false, false])
        expectEqual(h.editor.undoHistory.undoName, "Clear Start State")
        h.editor.selectedShapeIDs = [table]
        expect(!h.offered.contains { $0.hasSuffix("start-state") })
        expect(!menuOutline(h, at: h.bounds(table).center).contains("Start State"))
        h.editor.freeze([a])
        expect(!h.editor.toggleStart([a]), "read-only")
        expectEqual(h.props(a)?.start, false)
        expect(!h.editor.toggleStart([table]))
    },
    test("/state paid: so titled, sized to it; said by VoiceOver with its words; found by its name and by its words") {
        let h = try machineHarness()
        expect(h.offered.contains("state"), "\(h.offered)")
        expect(h.slash("state", "paid"))
        let paid = try require(h.shapes(MachineState.kind).first)
        expectEqual(paid[TitleProperty.self], "paid")
        expectEqual(h.editor.undoHistory.undoName, "Add State")
        h.editor.endEditing()
        h.editor.transact { $0.update(paid.id, as: MachineState.self) { $0.props.text = "Card charged" } }
        let said = try require(h.editor.accessibleDescription(of: paid.id))
        expectEqual(said.label, "paid, State")
        expectEqual(said.value, "Card charged")
        let find = try require(h.editor.find)
        find.open()
        find.query = "charged"
        var turns = 0
        while find.isIndexing, turns < 10_000 {
            h.wait(0)
            turns += 1
        }
        _ = try awaitResult { await find.settled() }
        expectEqual(Set(find.texts(of: paid.id)), ["paid", "Card charged"])
        expectEqual(find.results.map(\.id), [paid.id])
        find.close()
        expect(h.slash("state", ""), "with no name, its own is typed on it")
        expectEqual(h.editor.editingShapeID, h.shapes(MachineState.kind).last?.id)
    },
    test("a column's values, as a rule lists them: strings out of their quotes, numbers, as SQL and as a dump write them; none of any other rule") {
        @MainActor func listed(_ rule: String) -> String { RuleGrammar.listed(in: rule).map { "\($0.column): \($0.values.joined(separator: " | "))" } ?? "none" }
        for (rule, says) in [
            ("check (status in ('pending', 'paid'))", "status: pending | paid"),
            ("check (Status IN ('it''s off'))", "status: it's off"),
            ("check (level in (1, 2, 30))", "level: 1 | 2 | 30"),
            ("check (status = any (array['pending'::text, 'paid'::text]))", "status: pending | paid"),
            ("check ((status)::text = ANY ((ARRAY['pending'::character varying, 'paid'::character varying])::text[]))", "status: pending | paid"),
            ("check (tags <@ array['new', 'sale'])", "tags: new | sale"),
            ("check (total >= 0)", "none"),
            ("check (status in ('pending', 'paid') and total > 0)", "none"),
            ("check (status in (select name from statuses))", "none"),
            ("unique (status, number)", "none"),
        ] { expectEqual(listed(rule), says, rule) }
    },
    test("Create States: a state for each value, in order, clear of its table, the default the start, in one step; offered on the column, its rule or the table, and nowhere else") {
        let h = try kitHarness()
        let table = h.add(statused(["check (total >= 0)", "check (status in ('pending', 'paid', 'it''s off'))"]), titled: "orders")
        h.editor.undoHistory.seal()
        h.editor.selectedShapeIDs = [table]
        expect(h.editor.canPerform(.createStates), "the only column listed")
        expect(h.offered.contains("create-states"))
        let props = try require(h.editor.document[table]?.typed(as: DatabaseTable.self)?.props)
        let offers: [(PartID, Bool)] = [(props.columns[2].id, true), (props.rules[1].id, true), (props.columns[0].id, false), (props.rules[0].id, false)]
        for (row, isOffered) in offers {
            h.editor.selectItems([AnyHashable(row)], of: table)
            expectEqual(h.editor.canPerform(.createStates), isOffered, "\(row)")
        }
        h.editor.selectItems([AnyHashable(props.columns[2].id)], of: table)
        h.editor.perform(.createStates)
        expectEqual(h.states, ["pending", "paid", "it's off"])
        expectEqual(h.shapes(MachineState.kind).map { $0.typed(as: MachineState.self)?.props.start }, [true, false, false])
        expectEqual(h.editor.undoHistory.undoName, "Create States")
        let boxes = h.shapes(MachineState.kind).map { h.bounds($0.id) }
        expectEqual(Set(boxes.map(\.minY)).count, 1, "in a row")
        expect(zip(boxes, boxes.dropFirst()).allSatisfy { $1.minX - $0.maxX >= 170 }, "room for an arrow and its words: \(boxes)")
        expect(boxes.allSatisfy { !$0.intersects(h.bounds(table)) })
        expectEqual(h.editor.selectedShapeIDs, h.shapes(MachineState.kind).map(\.id), "no plugin here claims a region, so they are bare, and selected")
        h.editor.undo()
        expect(h.states.isEmpty, "one step")
    },
    test("Create States, many values in rows; a default that isn't listed starts none; nothing for two listed columns, or a rule being removed") {
        let h = try kitHarness()
        let many = h.add(statused(["check (status in (" + (1...12).map { "'step \($0)'" }.joined(separator: ", ") + "))"], default: "now()"), titled: "orders")
        expectEqual(h.editor.createStates(of: [many]).count, 12)
        let boxes = h.shapes(MachineState.kind).map { h.bounds($0.id) }
        expect(Set(boxes.map(\.minY)).count > 1 && Set(boxes.map(\.minX)).count > 2, "rows: \(boxes)")
        expect(boxes.indices.allSatisfy { a in boxes.indices.allSatisfy { a == $0 || !boxes[a].intersects(boxes[$0]) } })
        expect(h.shapes(MachineState.kind).allSatisfy { $0.typed(as: MachineState.self)?.props.start == false })
        var two = statused(["check (status in ('a', 'b'))", "check (customer_id in ('c', 'd'))"])
        two.frame.origin.y = 900
        let both = h.add(two, titled: "both")
        expect(h.editor.createStates(of: [both]).isEmpty, "which one, it can't say")
        var going = statused(["check (status in ('a', 'b'))"])
        going.rules[0].diff = .removed
        going.frame.origin.y = 1300
        expect(h.editor.createStates(of: [h.add(going, titled: "going")]).isEmpty)
        expect(h.editor.createStates(of: [ShapeID()]).isEmpty)
    },
])

@MainActor private func menuOutline(_ h: EditorHarness, at point: CGPoint) -> [String] { h.secondaryClick(at: point)?.outline ?? [] }
