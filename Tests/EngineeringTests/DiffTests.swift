import AppKit
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import Engineering
import LineRows
import Selection
import TestKit
import TextEditing

// What is to become of a card's rows: the sign a line starts with, in the margin, for every kind of row at once; what a modified row
// said, kept under it; a diff pasted; a fold that shows what changes; and how each is drawn, at rest, typed and zoomed out.

extension KitBench {
    /// A card's rows as a diff writes them: `+ create(order)`, and what a modified one was after it.
    func diff(_ id: ShapeID) -> [String] {
        func line(_ row: some Diffed) -> String { DiffLines.written(row.said, row.diff) + (row.was.map { " (was \($0))" } ?? "") }
        guard let record = editor.document[id] else { return [] }
        if let code = record.typed(as: CodeClass.self)?.props { return code.methods.map(line) }
        if let api = record.typed(as: API.self)?.props { return api.endpoints.map(line) }
        if let table = record.typed(as: DatabaseTable.self)?.props { return table.columns.map(line) + table.rules.map(line) }
        return []
    }

    func row(_ index: Int, of id: ShapeID) -> PartID { editor.registry.parts(of: editor.document[id]!)![index].id }
    func part(_ index: Int, of id: ShapeID) -> PartFrame { editor.shapeContext.geometry(of: id)!.parts.frame(row(index, of: id))! }

    /// The caret on row `index` of a card, editing it.
    func go(toRow index: Int, of id: ShapeID) {
        if editor.editingShapeID != id { begin(id) }
        view?.go(to: .row(row(index, of: id)))
        window.settle()
    }

    /// The caret at `location` of the line.
    func caret(_ location: Int) { field.setSelectedRange(NSRange(location: location, length: 0)) }

    /// Where `location` of the line being typed is across the board.
    func x(of location: Int) -> CGFloat {
        caret(location)
        window.settle()
        let caret = field.caretFrame!, inView = field.convert(CGPoint(x: caret.minX, y: caret.midY), to: view!)
        return inView.x
    }
}

private func sign(_ line: String) -> String? { DiffLines.sign(of: line).map { "\($0.diff.rawValue) \($0.length)" } }

@MainActor let diffTests = Suite("Rows marked added, removed and modified", [
    test("a sign is +, - or ~ and a space at a line's start; with no space, or anywhere else, it's the line's own") {
        expectEqual(sign("+ create(order)"), "added 2")
        expectEqual(sign("- create(order)"), "removed 2")
        expectEqual(sign("~ create(order)"), "modified 2")
        expectEqual(sign("  +\t create"), "added 5", "space round it goes with it")
        expectEqual(sign("\u{2212} create"), "removed 2", "a typeset minus")
        expectEqual(sign("\u{2013} create"), "removed 2", "a dash")
        for line in ["+create(order)", "-create", "~Refund()", "+", "create + cancel", "", "→ x", "* create", "+(other)"] { expectEqual(sign(line), nil, line) }
        expect(DiffLines.apart("+ create(order)") == (.added, "create(order)"))
        expectEqual(DiffLines.written("create(order)", .removed), "- create(order)", "a plain hyphen, so it pastes as a diff anywhere")
        expectEqual(DiffLines.written("create(order)", nil), "create(order)")
    },
    test("a block's lines are marked as their signs say; one removed and one added of a name are one row, modified; a line only moved stays as it is") {
        func read(_ text: String) -> [String] {
            MethodGrammar.read(lines: text).map { DiffLines.written($0.said, $0.diff) + ($0.was.map { " (was \($0))" } ?? "") }
        }
        expectEqual(read("find(id)\n+ list(page)\n- refundAll(order)\n~ create(order, reason)"), ["find(id)", "+ list(page)", "- refundAll(order)", "~ create(order, reason)"])
        expectEqual(read("- create(order)\n- cancel(id)\n+ create(order, reason)\n+ list"), ["~ create(order, reason) (was create(order))", "- cancel(id)", "+ list"],
                    "in the place of the first of the two")
        expectEqual(read("+ find(id)\ncreate\n- find(id)"), ["find(id)", "create"], "moved, saying the same")
        expectEqual(read("- find(id)\n- find(name)\n+ find(id, page)\n+ find(name, page)"), ["~ find(id, page) (was find(id))", "~ find(name, page) (was find(name))"],
                    "two of a name by their order")
        expectEqual(EndpointGrammar.read(lines: "/orders\n- POST /{id}/refunds → 201\n+ POST /{id}/refunds (NewRefund) → 201\n/payments\n+ POST /{id}/refunds").map(\.diff),
                    [nil, .modified, nil, .added], "an endpoint is told apart by its whole path")
    },
    test("a diff as git writes one, its sign in the first column: its headers left out, its context rows with no mark") {
        let text = """
            diff --git a/refunds.txt b/refunds.txt
            index 3f1c2aa..91bb02c 100644
            --- a/refunds.txt
            +++ b/refunds.txt
            @@ -1,3 +1,4 @@ RefundsService
             find(id)
            -create(order)
            +create(order, reason)
            +list(page)
            \\ No newline at end of file
            """
        expectEqual(MethodGrammar.read(lines: text).map { DiffLines.written($0.said, $0.diff) }, ["find(id)", "~ create(order, reason)", "+ list(page)"])
        expectEqual(DiffLines.lines(of: "+create()\n-cancel()"), ["+create()", "-cancel()"], "UML's public and private, with no hunk")
        let plain = "--- a.txt\n+++ b.txt\n@@ -1 +1 @@\n-find(id)\n--- gone\n--- c.txt\n+++ d.txt\n@@ -1 +1 @@\n+list(page)"
        expectEqual(DiffLines.lines(of: plain), ["- find(id)", "- -- gone", "+ list(page)"], "two files' by diff -u: the second's names aren't lines of it")
    },
    test("every grammar of the kit keeps the law with a sign before its lines: printing what was read loses nothing, and the spans are where the words are") {
        let b = try KitBench()
        let code = b.code("RefundsService"), api = b.api("orders API", []), table = b.table("orders", ["id uuid pk"])
        let signs = ["+ ", "- ", "~ "]
        func signed(_ lines: [String]) -> [String] { lines.flatMap { line in signs.map { $0 + line } } }
        let methods = EngineeringClassLines.methods, rows = EngineeringAPILines.rows, columns = EngineeringLines.table
        expect(methods.losses(in: signed(["create(order, amount: Int) → Refund", "valid?", "perform()"]), unread: { _ in [] }, in: LineContext(editor: b.editor, shape: code)).isEmpty)
        expect(rows.losses(in: signed(["/orders", "GET /orders/{id} → 200 Order", "POST /orders (NewOrder) → 201"]), unread: { _ in [] }, in: LineContext(editor: b.editor, shape: api)).isEmpty)
        expect(columns.losses(in: signed(columnCorpus.filter { !$0.contains("customers") } + ["unique (a, b)", "check (total >= 0)"]), unread: { _ in [] },
                              in: LineContext(editor: b.editor, shape: table)).isEmpty)
        let reading = methods.read(LineText("- create(order) → Refund"), id: PartID(), in: LineContext(editor: b.editor, shape: code))
        expectEqual(reading.spans.first?.range, NSRange(location: 2, length: 6), "the name, past its sign")
        expectEqual(reading.margin?.length, 2)
        expectEqual(reading.row?.diff, .removed)
        expectEqual(reading.spans.last?.look, reading.spans.last.map(\.look).flatMap { if case .struck = $0 { $0 } else { nil } }, "a line through it")
        expectEqual(methods.read(LineText("+ "), id: PartID(), in: LineContext(editor: b.editor, shape: code)).row == nil, true, "a sign alone says nothing")
    },
    test("+ and a space at a row's start marks it added: its words stay where they were, one step, Mark as Added; ⌫ where they start takes the sign off, Clear Mark") {
        let b = try KitBench()
        let code = b.code("RefundsService", ["create(order)", "cancel(refund)"], width: 320)
        b.go(toRow: 0, of: code)
        let before = b.x(of: 0)
        b.caret(0)
        b.type("+ ")
        expectEqual(b.field.string, "+ create(order)")
        expectEqual(b.field.marginLength, 2)
        expect(abs(b.x(of: 2) - before) < 0.01, "the name at \(b.x(of: 2)), was at \(before)")
        expect(abs(b.x(of: 0) - signStart(b, code)) < 0.5, "its sign in the margin, at \(b.x(of: 0)), drawn at \(signStart(b, code))")
        b.press(.down)
        expectEqual(b.diff(code), ["+ create(order)", "cancel(refund)"])
        expectEqual(b.undoName, "Mark as Added")
        b.press(.up)
        expectEqual(b.field.string, "+ create(order)")
        b.caret(2)
        b.press(.delete)
        expectEqual(b.field.string, "create(order)", "the sign and its space in one press")
        expect(abs(b.x(of: 0) - before) < 0.01)
        b.press(.down)
        expectEqual(b.diff(code), ["create(order)", "cancel(refund)"])
        expectEqual(b.undoName, "Clear Mark")
        b.press(.escape)
        b.editor.undo()
        expectEqual(b.diff(code), ["+ create(order)", "cancel(refund)"], "one Undo a mark")
        b.editor.undo()
        expectEqual(b.diff(code), ["create(order)", "cancel(refund)"])
    },
    test("a new row typed with its sign comes in marked, Add Method; with no space the sign is the name's; another sign typed where the words start takes the first's place; ⌘← stops there first") {
        let b = try KitBench()
        let code = b.code("RefundsService", ["create(order)"])
        b.begin(code)
        b.type("+ list(page)")
        b.press(.return)
        expectEqual(b.undoName, "Add Method")
        b.type("+validate()")
        b.press(.return)
        expectEqual(b.diff(code), ["create(order)", "+ list(page)", "+validate()"], "+validate() as UML writes it")
        b.go(toRow: 1, of: code)
        b.press(Chord(Key.left, .command))
        expectEqual(b.field.selectedRange(), NSRange(location: 2, length: 0), "where the words start")
        b.type("- ")
        expectEqual(b.field.string, "- list(page)")
        expectEqual(b.field.selectedRange(), NSRange(location: 2, length: 0))
        b.press(Chord(Key.left, .command))
        expectEqual(b.field.selectedRange().location, 0, "pressed again, the sign's left")
        b.press(Chord(Key.right, .command))
        b.press(Chord(Key.left, [.command, .shift]))
        expectEqual(b.field.selectedRange(), NSRange(location: 2, length: 10), "the words, without their sign")
        b.press(.down)
        expectEqual(b.diff(code), ["create(order)", "- list(page)", "+validate()"])
        expectEqual(b.undoName, "Mark as Removed")
        b.go(toRow: 1, of: code)
        b.press(Chord(Key.right, .command))
        b.press(Chord(Key.delete, .command))
        expectEqual(b.field.string, "", "⌘⌫ empties the line, its sign with it")
        b.press(.delete)
        expectEqual(b.diff(code), ["create(order)", "+validate()"], "then ⌫ deletes the row, as on any")
        b.go(toRow: 0, of: code)
        b.field.setSelectedRange(NSRange(location: 0, length: 13))
        b.type("+ ")
        b.press(.down)
        expectEqual(b.diff(code), ["+validate()"], "a sign with nothing after it is an empty line")
    },
    test("a row marked ~ keeps what it said under it once it says otherwise: the first it was, through every edit; nothing once it says that again, or takes another mark") {
        let b = try KitBench()
        let code = b.code("RefundsService", ["create(order)", "cancel(refund)"])
        let height = b.editor.shapeContext.geometry(of: code)!.bounds.height
        b.go(toRow: 0, of: code)
        b.caret(0)
        b.type("~ ")
        b.press(.down)
        expectEqual(b.diff(code), ["~ create(order)", "cancel(refund)"], "marked, nothing it says changed yet")
        expectEqual(b.editor.shapeContext.geometry(of: code)!.bounds.height, height)
        b.press(.up)
        b.caret(14)
        b.type(", reason")
        b.press(.down)
        expectEqual(b.diff(code), ["~ create(order, reason) (was create(order))", "cancel(refund)"])
        expectEqual(b.undoName, "Change Method")
        expectEqual(b.editor.shapeContext.geometry(of: code)!.bounds.height, height + 20, "a line more for it")
        b.press(.up)
        b.caret(22)
        b.type(", note")
        b.press(.down)
        expectEqual(b.diff(code)[0], "~ create(order, reason, note) (was create(order))", "what it was at first")
        b.press(.up)
        b.field.setSelectedRange(NSRange(location: 2, length: 27))
        b.type("create(order)")
        b.press(.down)
        expectEqual(b.diff(code)[0], "~ create(order)", "as it was: nothing under it")
        b.press(.escape)
        b.editor.undo()
        expectEqual(b.diff(code)[0], "~ create(order, reason, note) (was create(order))")
        b.go(toRow: 0, of: code)
        b.caret(2)
        b.type("- ")
        b.press(.down)
        expectEqual(b.diff(code)[0], "- create(order, reason, note)", "another mark has no before")
        b.press(.escape)
    },
    test("one edit that marks a row and changes it keeps what it said; an unmarked row's edits keep nothing") {
        let b = try KitBench()
        let table = b.table("refunds", ["id uuid pk", "reason text", "amount int"], rules: ["check (amount > 0)"])
        b.go(toRow: 1, of: table)
        b.field.setSelectedRange(NSRange(location: 0, length: 11))
        b.type("~ reason refund_reason null")
        b.press(.down)
        expectEqual(b.diff(table)[1], "~ reason refund_reason null (was reason text)")
        b.field.setSelectedRange(NSRange(location: 0, length: 10))
        b.type("amount bigint")
        b.press(.down)
        expectEqual(b.diff(table)[2], "amount bigint")
        b.go(toRow: 3, of: table)
        b.field.setSelectedRange(NSRange(location: 0, length: 18))
        b.type("~ check (amount >= 0)")
        b.press(.up)
        expectEqual(b.diff(table)[3], "~ check (amount >= 0) (was check (amount > 0))", "a rule's the same")
        b.press(.escape)
    },
    test("a modified row is as tall as both its lines: pointing at either is pointing at it, a connection comes in at its own line, the rows under it move down, and its words are typed in its own line") {
        let b = try KitBench()
        let code = b.h.add(CodeClass(frame: CGRect(x: 100, y: 100, width: 400, height: 10), methods: [
            ClassMethod(name: "find"), ClassMethod(name: "create", diff: .modified, was: "issue"), ClassMethod(name: "cancel"),
        ]), titled: "RefundsService")
        let parts = b.editor.shapeContext.geometry(of: code)!.parts
        expectEqual(parts.map(\.rect.minY), [118, 142, 186])
        expectEqual(parts.map(\.rect.height), [24, 24, 24])
        expectEqual(parts.map(\.whole.height), [24, 44, 24])
        expectEqual(parts.shownFrame(atY: 170)?.id, parts[1].id, "on the line under it")
        expectEqual(parts.frame(nearestY: 180)?.id, parts[1].id)
        b.editor.selectedShapeIDs = [code]
        b.editor.selectItems([AnyHashable(parts[1].id)], of: code)
        expectEqual(b.editor.shapeItems(of: code).map(\.rect.height), [24, 44, 24], "selected, all of it is outlined")
        b.editor.beginEditing(code, at: CGPoint(x: 300, y: 172))
        b.window.settle()
        expectEqual(b.view?.focus, .row(parts[1].id), "a click on what it was is on it")
        let line = b.field.superview!.frame
        expectEqual(line.height, 24, "typed in its own line")
        b.press(.escape)
    },
    test("a fold hides what stays as it is and shows every row that changes, under its header; with none marked it keeps what it kept") {
        let b = try KitBench()
        let code = b.code("RefundsService", (1...8).map { "method\($0)()" })
        b.editor.transact { $0.update(code, as: CodeClass.self) { $0.props.methods[4].diff = .added; $0.props.methods[6].diff = .removed } }
        b.editor.rowFolds?.fold([code])
        @MainActor func shown(_ id: ShapeID) -> [Int] { b.editor.shapeContext.geometry(of: id)!.parts.enumerated().filter(\.element.isShown).map(\.offset) }
        expectEqual(shown(code), [4, 6], "not its first two besides")
        b.editor.rowFolds?.unfold([code])
        b.editor.transact { $0.update(code, as: CodeClass.self) { $0.props.methods[4].diff = nil; $0.props.methods[6].diff = nil } }
        b.editor.rowFolds?.fold([code])
        expectEqual(shown(code), [0, 1])
        let api = b.api("orders API", ["/orders", "GET /", "POST /{id}/refunds", "/payments", "GET /", "POST /"], at: CGPoint(x: 100, y: 400))
        b.editor.transact { $0.update(api, as: API.self) { $0.props.endpoints[2].diff = .modified; $0.props.endpoints[2].was = "POST /{id}/refund" } }
        b.editor.rowFolds?.fold([api])
        expectEqual(shown(api), [0, 2, 3], "its header, the one that changes, and the other header closed")
        expectEqual(b.editor.shapeContext.geometry(of: api)!.parts[2].whole.height, 44, "with what it was")
    },
    test("a diff pasted into a card is about the rows its lines name: one it changes keeps its id and what its card says, one it takes out stays to be taken out, one it adds comes in, and a line it leaves is nothing to do; one step") {
        let b = try KitBench()
        let code = b.code("RefundsService", ["find(id)", "create(order)", "cancel(refund)"]), id = b.row(1, of: code)
        b.editor.transact { $0.update(code, as: CodeClass.self) { $0.props.methods[1].summary = "Refunds an order." } }
        b.editor.undoHistory.seal()
        b.begin(code)
        b.field.paste(text: "@@ -1,3 +1,4 @@\n find(id)\n-create(order)\n+create(order, reason)\n+list(page)\n-cancel(refund)\n")
        b.window.settle()
        expectEqual(b.diff(code), ["find(id)", "~ create(order, reason) (was create(order))", "- cancel(refund)", "+ list(page)"])
        expectEqual([b.row(1, of: code) == id, b.methods(code)[1].summary == "Refunds an order."], [true, true])
        b.press(.escape)
        b.editor.undo()
        expectEqual(b.diff(code), ["find(id)", "create(order)", "cancel(refund)"], "one step")
        // Signs with a space after them, as rows copied here say them; a block with none is rows pasted.
        b.begin(code)
        b.field.paste(text: "+ list(page)\n- find")
        b.window.settle()
        expectEqual(b.diff(code), ["- find(id)", "create(order)", "cancel(refund)", "+ list(page)"], "taken out by its name alone")
        b.press(.escape)
        b.begin(code)
        b.field.paste(text: "- cancel(refund)")
        b.window.settle()
        expectEqual(b.diff(code), ["- find(id)", "create(order)", "- cancel(refund)", "+ list(page)"], "one line alone marks its row too")
        expectEqual(b.undoName, "Mark as Removed")
        b.press(.escape)
        b.editor.undo()
        b.begin(code)
        b.field.paste(text: "find(id)\nsync()")
        b.window.settle()
        expectEqual(b.diff(code).count, 6, "no sign, so two more rows")
        b.press(.escape)
        let api = b.api("orders API", ["/orders", "GET /", "POST /{id}/refunds", "/payments", "GET /"], at: CGPoint(x: 100, y: 500))
        b.begin(api)
        b.field.paste(text: "- POST /orders/{id}/refunds\n+ POST /orders/{id}/refunds (NewRefund) → 201\n+ GET /orders/{id}/refunds")
        b.window.settle()
        expectEqual(b.diff(api), ["/orders", "GET /", "~ POST /{id}/refunds (NewRefund) → 201 (was POST /{id}/refunds)", "+ GET /{id}/refunds", "/payments", "GET /"],
                    "found by their whole paths, the new one under its prefix")
        let table = b.table("orders", ["id uuid pk", "total int"], rules: ["check (total >= 0)"])
        b.begin(table)
        b.field.paste(text: "- total int\n+ total bigint\n+ note text null\n- check (total >= 0)\n+ check (total > 0)")
        b.window.settle()
        expectEqual(b.diff(table), ["id uuid pk", "~ total bigint (was total int)", "+ note text null", "- check (total >= 0)", "+ check (total > 0)"], "a rule is what it says: another is another")
        b.press(.escape)
    },
    test("rows copied as text go out as a diff, which pasted elsewhere comes in marked; pasted as rows they keep their marks and what they were") {
        let b = try KitBench()
        let code = b.h.add(CodeClass(frame: CGRect(x: 100, y: 100, width: 420, height: 100), methods: MethodGrammar.read(lines: "find(id)\n+ list(page)\n- create(order)\n+ create(order, reason)\n- cancel(refund)")),
                           titled: "RefundsService")
        expect(b.editor.copyRows((0..<4).map { b.row($0, of: code) }, of: code))
        let text = b.editor.pasteboard?.string(forType: .string)
        expectEqual(text, "find(id)\n+ list(page)\n~ create(order, reason)\n- cancel(refund)")
        let other = b.code("Other", ["run()"], at: CGPoint(x: 100, y: 500))
        b.begin(other)
        b.window.press(Chord("v", .command))
        b.window.settle()
        expectEqual(b.diff(other), ["run()", "find(id)", "+ list(page)", "~ create(order, reason) (was create(order))", "- cancel(refund)"], "as rows")
        b.press(.escape)
        let third = b.code("Third", ["run()"], at: CGPoint(x: 600, y: 500))
        b.begin(third)
        b.field.paste(text: text ?? "")
        b.window.settle()
        expectEqual(b.diff(third), ["run()", "find(id)", "+ list(page)", "~ create(order, reason)", "- cancel(refund)"], "as text")
        b.press(.escape)
    },
    test("a row's card has its mark on a line, no change or one of the three, and while it's modified what it was on the next, to write by hand") {
        let b = try KitBench()
        let code = b.code("RefundsService", ["create(order)"])
        b.go(toRow: 0, of: code)
        b.press(Chord(Key.down, .command))
        let card = try require(b.card, "the card shows")
        expectEqual(card.value(of: "diff"), "no change")
        expect(!card.stopNames.contains("was"))
        card.go(to: "diff")
        b.press(.space)
        let menu = try require(b.menus.last)
        expectEqual(menu.outline, ["✓ no change", "added", "removed", "modified"])
        try menu.choose("modified")
        b.window.settle()
        expectEqual(b.diff(code), ["~ create(order)"])
        expectEqual(b.undoName, "Mark as Modified")
        expectEqual(card.stopNames, ["summary", "diff", "was", "relations 1"], "a line more")
        card.go(to: "was")
        b.type("issue(order)")
        b.press(.tab)
        expectEqual(b.diff(code), ["~ create(order) (was issue(order))"])
        card.go(to: "diff")
        b.press(.space)
        try require(b.menus.last).choose("added")
        b.window.settle()
        expectEqual(b.diff(code), ["+ create(order)"])
        expect(!card.stopNames.contains("was"), "and a line less")
        b.press(.escape)
    },
    test("drawn at rest a row is on its mark's paper from edge to edge, its sign in the margin and nothing on it moved; typed, its paper is as its sign says now; the same in dark") {
        let b = try KitBench()
        let code = b.h.add(CodeClass(frame: CGRect(x: 100, y: 100, width: 320, height: 100), methods: MethodGrammar.read(lines: "find(id)\n+ list(page)\n- cancel(refund)\n~ create(order)")), titled: "RefundsService")
        let papers: [[Int]] = [paper, [207, 245, 213], [255, 229, 227], [252, 235, 182]]
        for dark in [false, true] {
            let rep = render(b.editor, dark: dark)
            for (index, expected) in papers.enumerated() {
                let row = b.part(index, of: code).rect
                for x in [row.minX + 1.5, row.midX + 40, row.maxX - 2] { expectColor(pixel(rep, at: CGPoint(x: x, y: row.maxY - 2)), expected, "row \(index) at \(x), dark \(dark)") }
            }
            let sign = b.part(1, of: code).rect
            expect(some(rep, in: CGRect(x: sign.minX + 3, y: sign.midY - 5, width: 10, height: 10)) { $0[1] > $0[0] + 50 && $0[0] < 90 }, "a green sign")
            expect(!some(rep, in: CGRect(x: sign.minX + 2, y: b.part(0, of: code).rect.midY - 5, width: 10, height: 10)) { $0[0] < 150 }, "none on a row that stays")
        }
        // Its words are where an unmarked row's are.
        let plain = b.h.add(CodeClass(frame: CGRect(x: 100, y: 300, width: 320, height: 100), methods: MethodGrammar.read(lines: "list(page)\nlist(page)")), titled: "Plain")
        b.editor.transact { $0.update(plain, as: CodeClass.self) { $0.props.methods[1].diff = .added } }
        let rep = render(b.editor)
        @MainActor func ink(_ index: Int) -> [Int] {
            let row = b.part(index, of: plain).rect
            return stride(from: Int(row.minX) + 14, to: Int(row.maxX), by: 1).filter { x in (Int(row.minY)..<Int(row.maxY)).contains { y in pixel(rep, at: CGPoint(x: x, y: y))[0] < 90 } }
        }
        let inks = [ink(0), ink(1)]
        expect(abs(inks[0].first! - inks[1].first!) <= 1 && abs(inks[0].last! - inks[1].last!) <= 1, "\(inks), on another paper")
        b.go(toRow: 0, of: code)
        b.caret(0)
        b.type("- ")
        let typed = render(b.editor), row = b.part(0, of: code).rect
        expectColor(pixel(typed, at: CGPoint(x: row.maxX - 2, y: row.maxY - 2)), papers[2], "as the sign says, before it's written")
        expectEqual(b.diff(code)[0], "find(id)")
        b.press(.escape)
    },
    test("typed signs on an API's rows and a table's: a path prefix, an endpoint whose method is offered after its sign, a column, a rule") {
        let b = try KitBench()
        let api = b.api("orders API", ["/orders", "GET /{id}"])
        b.begin(api)
        b.type("+ PO")
        expectEqual(b.field.listedOffers.first, "POST", "\(b.field.listedOffers)")
        b.type("ST /{id}/refunds")
        b.press(.return)
        b.press(.escape)
        expectEqual(b.diff(api), ["/orders", "GET /{id}", "+ POST /{id}/refunds"])
        b.go(toRow: 0, of: api)
        b.caret(0)
        b.type("- ")
        expectEqual(b.field.listedOffers, [], "its words are there already: ↓ goes on to the next row")
        b.press(.down)
        expectEqual(b.diff(api)[0], "- /orders", "the prefix alone, its endpoints as they were")
        b.caret(0)
        b.type("~ ")
        expectEqual(b.field.listedOffers, [])
        b.press(.escape)
        expectEqual(b.diff(api)[1], "~ GET /{id}")
        let table = b.table("orders", ["id uuid pk", "total int"], rules: ["check (total >= 0)"], at: CGPoint(x: 600, y: 100))
        b.begin(table)
        b.type("+ currency ch")
        expectEqual(b.field.listedOffers.first, "char", "\(b.field.listedOffers)")
        b.press(.escape)
        b.field.setSelectedRange(NSRange(location: 0, length: (b.field.string as NSString).length))
        b.type("+ currency char(3)")
        b.press(.return)
        b.type("- check (total >= 0)")
        b.press(.return)
        b.press(.escape)
        expectEqual(b.diff(table), ["id uuid pk", "total int", "+ currency char(3)", "check (total >= 0)", "- check (total >= 0)"], "a rule typed is a rule of its own")
    },
    test("VoiceOver hears a row's mark after what it says, and what it was") {
        let b = try KitBench()
        let code = b.h.add(CodeClass(frame: CGRect(x: 100, y: 100, width: 400, height: 10), methods: [
            ClassMethod(name: "create", arguments: [MethodArgument("order")], diff: .modified, was: "issue(order)"), ClassMethod(name: "cancel", diff: .removed),
        ]), titled: "RefundsService")
        let context = LineContext(editor: b.editor, shape: code), grammar = EngineeringClassLines.methods, methods = b.methods(code)
        expectEqual(grammar.spoken(methods[0], in: context), "create, takes order, modified, was issue(order)")
        expectEqual(grammar.spoken(methods[1], in: context), "cancel, removed")
    },
])

/// How far in from a card's left edge the sign of a line being typed starts: as it's drawn at rest.
@MainActor private func signStart(_ b: KitBench, _ id: ShapeID) -> CGFloat {
    let frame = b.editor.shapeContext.geometry(of: id)!.bounds, width = ("+" as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .heavy)]).width
    return b.view!.bounds.minX + (frame.minX - b.view!.frame.minX) + 6.5 - width / 2
}
