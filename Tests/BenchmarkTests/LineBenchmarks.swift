import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Engineering
import LanguageModels
import LineRows
import ShippedTesting
import TestKit
import Titles

// A keystroke in a table's line (LineRows' field and the column grammar): after `total_cents i`, the `n` that makes it
// `total_cents in`, over a board of thousands of shapes, 500 of them tables: the line read again (its spans), what fits at the
// caret offered (SQL's types) and ranked. A keystroke never reads the board.

extension Budget {
    /// A keystroke in a table's line over 10,000 shapes, 500 of them tables: read, offers and their ranking. The thread's
    /// CPU time. Never measured before the line: set from what a release build did on 2026-11-07, 0.25 ms at 1,000 shapes and
    /// 0.31 at 10,000, with room for a busy machine.
    static let lineKeystroke = 1.0
}

@MainActor let lineBenchmarks = Suite("Line benchmarks", [
    test("a keystroke in a table's line costs the line and what's offered, not the board: 10,000 shapes, 500 tables") {
        for size in sizes {
            let registry = try ShippedPlugins.registry(model: ScriptedLanguageModel())
            var board = generatedBoard(shapes: size)
            var added: [AnyShapeRecord] = []
            for index in 0..<500 {
                var table = ShapeRecord(DatabaseTable(frame: CGRect(x: CGFloat(index % 25) * 320, y: 40_000 + CGFloat(index / 25) * 200, width: 300, height: 116),
                                                      columns: ["id uuid pk", "customer_id uuid", "status order_status", "placed_at timestamptz?"].compactMap { ColumnGrammar.read($0) }))
                table[TitleProperty.self] = "table_\(index)"
                added.append(AnyShapeRecord(table))
            }
            board = CanvasDocument(shapes: board.shapes + added)
            let editor = CanvasEditor(registry: registry, file: CanvasFile(root: board), scheduler: ManualScheduler())
            editor.turn(EngineeringKit.self, on: true)
            let table = try require(added.first).id
            editor.beginEditing(table)
            let view = try require(editor.makeEditingView()?.view as? LineRowsView)
            let field = view.field
            let first = median(runs: 1, onThread: true) {
                field.show(LineText("total_cents i"))
                field.insertText("n", replacementRange: NSRange(location: 13, length: 0))
            }
            let keystroke = median(runs: 21, prepare: { field.show(LineText("total_cents i")) }, onThread: true) {
                field.insertText("n", replacementRange: NSRange(location: 13, length: 0))
            }
            expectEqual(Array(field.listedOffers.prefix(5)), ["int", "int8", "integer", "interval", "inet"])
            report(String(format: "%6d shapes, 500 tables, a keystroke in a table's line: first %6.3f ms, then %6.3f ms (budget %.0f)",
                          size, first, keystroke, Budget.lineKeystroke))
            if holdsToBudgets {
                expect(keystroke < Budget.lineKeystroke, "a keystroke in a table's line over \(size) shapes took \(keystroke) ms")
            }
            editor.endEditing()
        }
    },
])
