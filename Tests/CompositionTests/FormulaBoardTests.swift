import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import LanguageModels
import Selection
import ShippedTesting
import TestKit
import Types
import Validation

// Formulas with the rest of what ships: what is wrong with one walked as issues and mended, a value typed over on the canvas, a
// board's picture.

/// The rows of the walk through every issue of the file, in its order.
@MainActor private func issues(_ t: FormulaTable) throws -> [IssueRow] {
    let walk = try require(t.editor.issueWalk)
    walk.begin(.all, at: .first)
    spinRunLoop(until: { !walk.isGathering })
    return walk.rows
}

@MainActor let formulaBoardTests = Suite("Formulas with what ships", [
    test("a slip in a type's formula is one issue, at the type, whatever waits for it; mended, the walk has none and every answer is back") {
        let t = try FormulaTable { $0.addOrdersBoard() }
        defer { t.window.close() }
        let customer = try require(t.names["Customer"]), schema = try require(t.editor.document[customer]?[TypeSchemaProperty.self]).text
        t.editor.transact("Formula") {
            $0.update(customer) { $0[TypeSchemaProperty.self] = SchemaText(schema.replacingOccurrences(of: "avg(orders.total)", with: "avg(orders.totl)")) }
        }
        t.wait(0)
        let rows = try issues(t)
        expectEqual(rows.map(\.shape), [customer])
        expectEqual(rows.map(\.message), ["An Order has no “totl”; “total”?"])
        expectEqual(t.editor.selectedShapeIDs, [customer])
        expectEqual(t.editor.formulas?.answer(of: try require(t.names["Acme"]), "averageOrder")?.value, nil)
        t.editor.undo()
        t.wait(0)
        expectEqual(t.editor.issueWalk?.rows.map(\.state), [.holds])
        expectEqual(t.editor.formulas?.answer(of: try require(t.names["Acme"]), "averageOrder")?.value, .number(48.5))
    },
    test("a loop is an issue on each of its steps; Return on an answer in it selects the arrow that closes it, and Delete mends them all in one step") {
        let t = try FormulaTable { editor in
            var names = editor.addPlanBoard()
            names["Design → Test"] = editor.formulaArrow(names["Design"]!, names["Test"]!, of: names["After"])
            editor.selectedShapeIDs = []
            return names
        }
        defer { t.window.close() }
        let loop = ["Design", "Build", "Copy", "Test"], closing = try require(t.names["Design → Test"])
        let rows = try issues(t)
        expectEqual(Set(rows.map(\.shape)), Set(loop.compactMap { t.names[$0] }), "and Launch only waits")
        expectEqual(rows.count, 4)
        expect(rows.allSatisfy { $0.message.hasSuffix("wait for each other.") }, "\(rows.map(\.message))")
        t.editor.issueWalk?.end()

        // By keys alone: the answer is a stop of the note being edited, and Return there goes to the arrow.
        let design = try t.cell("Design", "ends"), driver = KeyDriver(t.window)
        t.editor.selection = design.shape
        t.window.makeFirstResponder(t.canvas)
        driver.send(.return)
        for _ in 0..<6 where t.editor.formulaFaces?.look == nil {
            driver.send(.tab)
            t.wait(200)
        }
        expectEqual(t.editor.formulaFaces?.look?.cell, design)
        expect(t.editor.formulaFaces?.pillInfo?.isMessage == true)
        driver.send(.return)
        t.wait(0)
        expectEqual(t.editor.selectedShapeIDs, [closing])
        expectEqual(t.editor.editingShapeID, nil)
        driver.send(.delete)
        t.wait(0)
        expect(t.editor.document[closing] == nil)
        expectEqual(try issues(t).map(\.message), [])
        t.editor.issueWalk?.end()
        expectEqual(t.editor.formulas?.answer(of: try require(t.names["Launch"]), "ends")?.value, .number(11))
        t.editor.undo()
        t.wait(0)
        expectEqual(try issues(t).count, 4)
    },
    test("an order's total typed over moves its customer's average with it, and one ⌘Z takes both back") {
        let t = try FormulaTable { $0.addOrdersBoard() }
        defer { t.window.close() }
        let order = try t.cell("#1042", "total"), acme = try require(t.names["Acme"]), driver = KeyDriver(t.window)
        let before = renderBitmap(t.editor, size: CGSize(width: 1_180, height: 912)), place = try require(t.editor.formulaPlace(of: FormulaCell(acme, "averageOrder")))
        t.editor.selection = order.shape
        let row = try require(t.editor.rowBook?.rows(of: order.shape).first { $0.name == "total" })
        expect(t.editor.beginEditing(order.shape, at: CGPoint(x: row.valueRect.minX + 6, y: row.rect.midY)))
        t.wait(0)
        try require(t.window.firstResponder as? NSTextView).selectAll(nil)
        t.window.type("87")
        driver.send(.escape)
        driver.send(.escape)
        t.wait(600)
        expectEqual(t.editor.document[order.shape]?[FieldValuesProperty.self]?["total"], 87)
        expectEqual(t.editor.formulas?.answer(of: acme, "averageOrder")?.value, .number(59.5))
        t.editor.selectedShapeIDs = []
        t.h.move(to: CGPoint(x: 760, y: 900))
        t.wait(600)
        let after = renderBitmap(t.editor, size: CGSize(width: 1_180, height: 912))
        expect(changedPixels(before, after, in: t.editor.camera.toView(place)) > 0, "Acme's note says it")
        t.editor.undo()
        t.wait(0)
        expectEqual(t.editor.document[order.shape]?[FieldValuesProperty.self]?["total"], 65)
        expectEqual(t.editor.formulas?.answer(of: acme, "averageOrder")?.value, .number(48.5))
    },
    test("a board's picture writes the numbers of one field one way, the figures worked out as well as those typed") {
        let t = try FormulaTable { editor in
            let module = ShapeID()
            editor.formulaType(module, "Module", "", #"{"type": "object", "properties": {"loc": {"type": "number"}, "lines": {"type": "number", "x-canvas-formula": "loc"}}}"#, at: CGPoint(x: 40, y: 40), width: 250)
            // The rows may differ in height between the two files, so what the picture fits is held by a shape of its own below them.
            editor.formulaNote(of: [], title: "Floor", ["x": 1], at: CGPoint(x: 40, y: 1_400), width: 250)
            return ["Module": module,
                    "big": editor.formulaNote(of: [module], title: "big", ["loc": 10_430], at: CGPoint(x: 400, y: 300), width: 250),
                    "small": editor.formulaNote(of: [module], title: "small", ["loc": 2_164], at: CGPoint(x: 800, y: 300), width: 250)]
        }
        defer { t.window.close() }
        let registry = try ShippedPlugins.registry(pasteboard: NSPasteboard.withUniqueName(), model: ScriptedLanguageModel())
        let worked = t.editor.file
        t.editor.transact("Typed") { $0.update(try! require(t.names["big"])) { $0[FieldValuesProperty.self]?["lines"] = 10_430 } }
        let typed = t.editor.file
        var drawn: [NSBitmapImageRep] = [], origin = CGPoint.zero
        for file in [worked, typed] {
            let picture = BoardPicture(file: file, registry: registry), size = picture.size(within: CGSize(width: 4_000, height: 4_000))
            drawn.append(NSBitmapImageRep(cgImage: try require(picture.image(size: size, scale: 1, appearance: try require(NSAppearance(named: .aqua))))))
            origin = try require(picture.framing(in: size)).region.origin
        }
        let small = try require(t.editor.frame(inFile: try require(t.names["small"]))).offsetBy(dx: -origin.x, dy: -origin.y)
        expectEqual(drawn[0].pixelsWide, drawn[1].pixelsWide)
        expectEqual(changedPixels(drawn[0], drawn[1], in: small), 0, "2,164 beside 10,430, as it is when the big one is typed")
    },
    test("a board's picture has the answers in it, worked out as it is drawn: two files apart by one order's total differ in its customer's note too") {
        let t = try FormulaTable { $0.addOrdersBoard() }
        defer { t.window.close() }
        let registry = try ShippedPlugins.registry(pasteboard: NSPasteboard.withUniqueName(), model: ScriptedLanguageModel())
        let one = t.editor.file, order = try require(t.names["#1042"])
        t.editor.transact("Total") { $0.update(order) { $0[FieldValuesProperty.self]?["total"] = 87 } }
        let other = t.editor.file
        var drawn: [NSBitmapImageRep] = [], origin = CGPoint.zero
        for file in [one, other] {
            let picture = BoardPicture(file: file, registry: registry), size = picture.size(within: CGSize(width: 4_000, height: 4_000))
            drawn.append(NSBitmapImageRep(cgImage: try require(picture.image(size: size, scale: 1, appearance: try require(NSAppearance(named: .aqua))))))
            origin = try require(picture.framing(in: size)).region.origin
        }
        @MainActor func changed(_ name: String) throws -> Int {
            changedPixels(drawn[0], drawn[1], in: try require(t.editor.frame(inFile: try require(t.names[name]))).offsetBy(dx: -origin.x, dy: -origin.y))
        }
        expect(try changed("#1042") > 0)
        expect(try changed("Acme") > 0)
        for name in ["#1041", "#1043", "Globex", "Initech", "Customer", "Order"] { expectEqual(try changed(name), 0, name) }
    },
])
