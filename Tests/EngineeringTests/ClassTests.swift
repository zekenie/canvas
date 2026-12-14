import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
@_spi(Host) import CanvasUI
import Engineering
import LineRows
import Mentions
import Selection
import TestKit
import TextEditing
import Titles
import Topology

// A class written a method a line: the kind kept and named, its methods its parts, `/class`, its first minute by the keys on a real
// canvas in an unshown window (no Types here, so a type a method names is its words: the type notes are CompositionTests'), its
// steps, what VoiceOver hears, a method's card, rows moved and taken out, and its look at rest, light and dark, and zoomed out.

extension KitBench {
    /// A class titled `name` holding `lines` (in the method grammar), in a step of its own.
    @discardableResult
    func code(_ name: String?, _ lines: [String] = [], at origin: CGPoint = CGPoint(x: 100, y: 100), width: CGFloat = 260) -> ShapeID {
        let id = h.add(CodeClass(frame: CGRect(origin: origin, size: CGSize(width: width, height: 100)), methods: lines.compactMap { MethodGrammar.read($0) }), titled: name)
        editor.undoHistory.seal()
        return id
    }

    func methods(_ id: ShapeID) -> [ClassMethod] { editor.document[id]?.typed(as: CodeClass.self)?.props.methods ?? [] }
    func methodLines(_ id: ShapeID) -> [String] { methods(id).map(MethodGrammar.print) }
}

/// `RefundsService` with three methods.
private func refunds(_ frame: CGRect = CGRect(x: 100, y: 100, width: 320, height: 100)) -> CodeClass {
    CodeClass(frame: frame, methods: ["create(order, amount: Int) → Refund", "valid?", "cancel(refund)"].compactMap { MethodGrammar.read($0) })
}

@MainActor let classTests = Suite("Classes", [
    test("every member of a class round-trips through a board; the types it names are names a copy renames; its methods are its parts, each standing alone and read with its class away from it") {
        let codec = BoardCodec(registry: try Registry(plugins: kitPlugins()))
        let type = ShapeID()
        var code = ShapeRecord(CodeClass(frame: CGRect(x: 0, y: 0, width: 420, height: 100), methods: [
            ClassMethod(name: "create", arguments: [MethodArgument("order"), MethodArgument("dto", type: TypeRef("NewRefund", shape: type))], returns: TypeRef("Promise<Refund>", shape: type),
                        summary: "Gives money back.", unread: "throws"),
            ClassMethod(name: "valid?"),
            ClassMethod(name: "perform", arguments: []),
        ]))
        code[TitleProperty.self] = "RefundsService"
        let file = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(code)]))
        expectEqual(try codec.decode(try codec.encode(file)).file, file)
        let h = try kitHarness()
        h.editor.transact { $0.insert(AnyShapeRecord(code)) }
        let record = try require(h.editor.document[code.id])
        let copy = ShapeID()
        let renamed = try require(record.remappingReferences({ $0 == type ? copy : nil }, in: h.editor.shapeContext)?.typed(as: CodeClass.self))
        expectEqual(renamed.props.methods[0].arguments?[1].type, TypeRef("NewRefund", shape: copy))
        expectEqual(renamed.props.methods[0].returns, TypeRef("Promise<Refund>", shape: copy))
        let parts = try require(h.editor.registry.parts(of: record))
        expectEqual(parts.map(\.name), ["create", "valid?", "perform"])
        expectEqual(Set(parts.map(\.kindWord)), ["Method"])
        expect(parts.allSatisfy { $0.standsAlone && $0.isReadWithShape && $0.isConnectable })
        expectEqual(parts[0].name(in: "RefundsService"), "RefundsService.create", "away from its class, with it")
        expectEqual(h.editor.accessibleDescription(of: record).label, "RefundsService, Class")
        expectEqual(h.editor.accessibleDescription(of: record).value, "3 methods")
    },
    test("a class is as tall as its methods, and a strip under its name with none; its top strip is the class as a whole, and each row is its method") {
        let h = try kitHarness()
        let bare = h.add(CodeClass(frame: CGRect(x: 100, y: 100, width: 260, height: 10)), titled: "ReceiptJob")
        let code = h.add(refunds(CGRect(x: 100, y: 300, width: 320, height: 10)), titled: "RefundsService")
        let context = h.editor.shapeContext
        expectEqual(context.geometry(of: bare)?.bounds, CGRect(x: 100, y: 100, width: 260, height: 32))
        let geometry = try require(context.geometry(of: code))
        expectEqual(geometry.bounds.height, 10 + 8 + 3 * 24 + 12)
        expectEqual(geometry.parts.map(\.rect.minY), [318, 342, 366])
        expectEqual(geometry.line, CGRect(x: 100, y: 300, width: 320, height: 16))
        expect(geometry.entries.allSatisfy { $0.point.y <= 316 || $0.point.y == geometry.bounds.maxY }, "a level line to it meets it at its strip: \(geometry.entries)")
        expectEqual(context.geometry(of: bare)?.line, CGRect(x: 100, y: 100, width: 260, height: 32), "all of it, so a line to it comes in at its middle")
    },
    test("/class RefundsService: so titled, edited at its empty row; with no name its name is typed first; each one step, Add Class") {
        let h = try kitHarness()
        expect(h.offered.contains("class"), "\(h.offered)")
        expect(h.slash("class", "RefundsService"))
        let code = try require(h.shapes(CodeClass.kind).first)
        expectEqual(code[TitleProperty.self], "RefundsService")
        expectEqual(h.editor.editingShapeID, code.id)
        expectEqual((h.editor.makeEditingView()?.view as? LineRowsView)?.focus, .waiting, "the caret on its empty row")
        expectEqual(h.editor.undoHistory.undoName, "Add Class")
        h.editor.endEditing()
        h.editor.selectedShapeIDs = []
        expect(h.slash("class", ""))
        let untitled = try require(h.shapes(CodeClass.kind).last)
        expectEqual(untitled[TitleProperty.self], nil)
        expectEqual((h.editor.makeEditingView()?.view as? LineRowsView)?.focus, .title, "the caret in its name")
        expectEqual(h.editor.undoHistory.undoName, "Add Class")
    },
    test("its first minute by the keys: /class, methods a line each in any language's spelling, Return after each; Return on the empty one ends; one Undo a method") {
        let b = try KitBench()
        let code = b.code("RefundsService")
        b.begin(code)
        let view = try require(b.view)
        expectEqual(view.focus, .waiting)
        expectEqual(view.stops, [.title, .waiting])
        b.type("create(dto: NewRefund): Promise<Refund>")
        b.press(.return)
        expectEqual(b.undoName, "Add Method")
        b.type("valid?")
        b.press(.return)
        b.type("retry(refund, times = 3) -> Integer")
        expectEqual(b.field.string, "retry(refund, times = 3) → Integer", "-> is →")
        b.press(.return)
        expectEqual(b.methodLines(code), ["create(dto: NewRefund) → Promise<Refund>", "valid?", "retry(refund, times = 3) → Integer"])
        expectEqual(b.field.accessibilityLabel(), "New method")
        b.press(.return)
        expectEqual(b.editor.editingShapeID, nil, "Return on the empty row ends")
        expectEqual(b.editor.selectedShapeIDs, [code])
        b.editor.undo()
        expectEqual(b.methodLines(code), ["create(dto: NewRefund) → Promise<Refund>", "valid?"])
    },
    test("each commit says what it did: Rename Method (its name alone), Change Method, Delete Method, Paste Methods, Move Method; the id is kept") {
        let b = try KitBench()
        let code = b.code("RefundsService", ["create(order)", "cancel(refund)"])
        let ids = b.methods(code).map(\.id)
        b.begin(code)
        b.view?.go(to: .row(ids[0]))
        expectEqual(b.field.string, "create(order)")
        expectEqual(b.field.accessibilityLabel(), "Method 1 of 2")
        b.field.setSelectedRange(NSRange(location: 0, length: 6))
        b.type("issue")
        b.press(.down)
        expectEqual(b.undoName, "Rename Method")
        b.type(" → Bool")
        b.press(.up)
        expectEqual(b.undoName, "Change Method")
        expectEqual(b.methodLines(code), ["issue(order)", "cancel(refund) → Bool"])
        expectEqual(b.methods(code).map(\.id), ids)
        b.press(Chord(Key.down, .option))
        expectEqual(b.undoName, "Move Method")
        expectEqual(b.methodLines(code), ["cancel(refund) → Bool", "issue(order)"])
        b.view?.go(to: .waiting)
        b.field.paste(text: "find(id)\nlist(page: 1)\n\nsync")
        expectEqual(b.undoName, "Paste Methods")
        expectEqual(b.methodLines(code).suffix(3), ["find(id)", "list(page: 1)", "sync"])
        b.view?.go(to: .row(b.methods(code)[4].id))
        b.field.selectAll(nil)
        b.press(.delete)
        b.press(.delete)
        expectEqual(b.undoName, "Delete Method")
        expectEqual(b.methodLines(code).count, 4)
        b.press(.escape)
    },
    test("a method's card by ⌘↓: what it does in a line, kept through a commit of its line, and nothing it can't say") {
        let b = try KitBench()
        let code = b.code("RefundsService", ["create(order) → Refund"])
        b.begin(code)
        b.view?.go(to: .row(b.methods(code)[0].id))
        b.press(Chord(Key.down, .command))
        let card = try require(b.card)
        expectEqual(card.stopNames, ["summary", "relations 1"])
        expectEqual(card.header.name, "create")
        b.type("Gives money back.")
        b.press(.escape)
        expectEqual(b.undoName, "Change Method")
        expectEqual(b.methods(code)[0].summary, "Gives money back.")
        b.type(" idempotent")
        b.press(.escape)
        expectEqual(b.methods(code)[0].summary, "Gives money back.", "a line's commit keeps it")
        let shown = try require(b.editor.lineRowCard(of: PartAddress(code, part: b.methods(code)[0].id)))
        expectEqual(shown.lines.map(\.label), ["summary", "relations"])
    },
    test("a commit widens a class to show its methods whole, never narrower; one resized narrower cuts what a method takes, then what it gives back, and its name last") {
        let b = try KitBench()
        let code = b.code("RefundsService")
        b.begin(code)
        b.type("reconcile(charge_id, amount_cents, currency, idempotency_key) → ReconciledRefund")
        b.press(.return)
        let wide = try require(b.editor.document[code]?.box?.width)
        expect(wide > 560 && wide <= 800, "\(wide)")
        b.press(.escape)
        b.editor.undo()
        expectEqual(b.editor.document[code]?.box?.width, 260, "in the method's own step")
        b.editor.redo()
        b.editor.selectedShapeIDs = []
        // The right edge of the ink on the row: what it gives back at the right, then nothing but its name.
        @MainActor func ink(_ width: CGFloat) throws -> (first: Int, last: Int) {
            b.editor.transact { $0.update(code, as: CodeClass.self) { $0.frame.size.width = width } }
            let bitmap = render(b.editor, size: CGSize(width: 1000, height: 300)), y = 100 + 10 + 8 + 12
            let dark = (100..<Int(100 + width)).filter { x in (y - 5...y + 5).contains { pixel(bitmap, at: CGPoint(x: x, y: $0))[0] < 170 } }
            return (try require(dark.first), try require(dark.last))
        }
        let whole = try ink(wide)
        expect(CGFloat(whole.last) > 100 + wide - 20, "what it gives back ends at the right: \(whole)")
        let narrow = try ink(300)
        expect(CGFloat(narrow.last) <= 100 + 300 - 12, "nothing past its edge: \(narrow)")
        let least = try ink(120)
        expectEqual(least.first, whole.first, "its name starts where it did")
        expect(CGFloat(least.last) <= 100 + 120 - 12)
    },
    test("methods copied, cut and taken out: into another class as they were, out on their own a class named at once, one Undo each") {
        let b = try KitBench()
        let code = b.code("RefundsService", ["create(order)", "cancel(refund)", "list"]), other = b.code("Refunds", ["call"], at: CGPoint(x: 600, y: 100))
        let ids = b.methods(code).map(\.id)
        b.editor.moveRows([ids[1]], of: code, to: .into(other, before: nil))
        expectEqual(b.methodLines(other), ["call", "cancel(refund)"])
        expectEqual(b.methods(other)[1].id, ids[1])
        expectEqual(b.undoName, "Move Method")
        b.editor.undo()
        b.editor.moveRows([ids[0], ids[1]], of: code, to: .board(origin: CGPoint(x: 100, y: 500)))
        expectEqual(b.undoName, "Move Methods to New Class")
        let made = try require(b.h.shapes(CodeClass.kind).last)
        expectEqual(b.methodLines(made.id), ["create(order)", "cancel(refund)"])
        expectEqual(b.editor.editingShapeID, made.id, "its name is typed at once")
        b.editor.endEditing()
        expectEqual(b.methodLines(code), ["list"])
        b.editor.undo()
        expectEqual(b.methodLines(code), ["create(order)", "cancel(refund)", "list"])
    },
    test("at rest, light and dark: the paper, a name in ink, what it takes in grey, what it gives back at the right; zoomed out a bar a row, and far out the paper alone") {
        let h = try kitHarness()
        h.add(refunds(), titled: nil)
        for dark in [false, true] {
            let bitmap = render(h.editor, dark: dark)
            expectColor(pixel(bitmap, at: CGPoint(x: 110, y: 110)), paper, "the paper, dark \(dark)")
            let y = 100 + 10 + 8 + 12
            @MainActor func darkest(_ xs: Range<Int>) -> Int { xs.flatMap { x in (y - 6...y + 6).map { pixel(bitmap, at: CGPoint(x: x, y: $0))[0] } }.min() ?? 255 }
            expect(darkest(114..<165) < 60, "its name in ink: \(darkest(114..<165))")
            expect((60..<150).contains(darkest(170..<290)), "what it takes in grey: \(darkest(170..<290))")
            expect((60..<150).contains(darkest(340..<408)), "what it gives back at the right: \(darkest(340..<408))")
        }
        // At 30% the rows are 7 view points apart: a bar for the first method's name and what it takes, one at the right for what it
        // gives back, and one alone for the second.
        h.editor.camera = Camera(origin: .zero, zoom: 0.3)
        expect(h.editor.drawsSkeletons)
        let far = render(h.editor)
        @MainActor func bar(_ rect: CGRect) -> Bool { some(far, in: rect) { $0[0] < 200 } }
        expect(bar(CGRect(x: 36, y: 36, width: 30, height: 6)) && bar(CGRect(x: 105, y: 36, width: 14, height: 6)))
        expect(bar(CGRect(x: 36, y: 43, width: 10, height: 6)) && !bar(CGRect(x: 80, y: 43, width: 40, height: 6)), "valid? says nothing more")
        // At 10% a row is under three view points: the paper alone.
        h.editor.camera = Camera(origin: .zero, zoom: 0.1)
        let least = render(h.editor)
        expect(!some(least, in: CGRect(x: 12, y: 12, width: 28, height: 6)) { $0[0] < 200 }, "the paper alone")
    },
    test("with no methods its one row says method, faint, only while edited; its pill says what it is while it has no name") {
        let b = try KitBench()
        let code = b.code(nil)
        b.begin(code)
        expectEqual(b.view?.focus, .title, "its name first")
        b.view?.go(to: .waiting)
        let waiting = try require(b.view?.rect(of: .waiting))
        expect(waiting.height == 24)
        expectEqual(b.field.accessibilityPlaceholderValue(), "method")
        b.type("call")
        b.press(.return)
        expectEqual(b.field.accessibilityPlaceholderValue(), nil, "a class with a method needs no hint")
        b.press(.escape)
    },
    test("an enum and an API with no rows say what goes in their first, pending and GET /orders, where it will be, from the moment they land with the caret in their name; gone with a row, and at rest") {
        for (kind, example) in [(DatabaseEnum.kind, "pending"), (API.kind, "GET /orders")] {
            let b = try KitBench()
            b.editor.setTool(ToolID(placing: kind))
            b.h.click(at: CGPoint(x: 400, y: 300))
            b.window.settle()
            let made = try require(b.h.shapes(kind).first), view = try require(b.view)
            expectEqual(view.focus, .title)
            /// How much of the first row's line is inked, where its text starts, as the window draws it.
            @MainActor func inked() throws -> Int {
                let line = try require(b.view?.rect(of: .waiting)), start = line.minX + KitStyle.nameInset
                let rep = try require(b.canvas.bitmapImageRepForCachingDisplay(in: b.canvas.bounds))
                b.canvas.cacheDisplay(in: b.canvas.bounds, to: rep)
                let scale = CGFloat(rep.pixelsWide) / b.canvas.bounds.width, origin = try require(b.view).frame.origin
                var count = 0
                for x in Int(start)..<Int(start) + 60 { for y in Int(line.minY) + 5..<Int(line.maxY) - 5 {
                    let color = rep.colorAt(x: Int((CGFloat(x) + origin.x) * scale), y: Int((CGFloat(y) + origin.y) * scale))?.usingColorSpace(.deviceGray)
                    if (color?.whiteComponent ?? 1) < 0.75 { count += 1 }
                } }
                return count
            }
            let shown = try inked()
            expect(shown > 20, "\(example) while its name is typed: \(shown)")
            b.type("orders")
            expectEqual(try inked(), shown, "as it was, whatever the name")
            view.go(to: .waiting)
            b.window.settle()
            expectEqual(b.field.accessibilityPlaceholderValue(), example, "what VoiceOver hears the empty line is for")
            b.press(.escape)
            expectEqual(b.editor.editingShapeID, nil)
            expectEqual(b.editor.document[made.id]?.typed(as: DatabaseEnum.self)?.props.values.count ?? 0, 0, "an example, never a row")
            expectEqual(b.editor.document[made.id]?.typed(as: API.self)?.props.endpoints.count ?? 0, 0)
            b.begin(made.id)
            b.type(kind == API.kind ? "GET /refunds" : "paid")
            b.press(.return)
            expectEqual(b.field.accessibilityPlaceholderValue(), nil, "a row says it")
            b.press(.escape)
        }
    },
])
