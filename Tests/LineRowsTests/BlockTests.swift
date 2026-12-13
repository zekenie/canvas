import AppKit
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import Geometry
import LineRows
import Selection
import TestKit
import TextEditing

// A kind whose rows are of two sorts (`LineModel.secondBlock`), over tallies with totals: the totals are drawn under the entries
// after a gap, a new line opens under the last entry, a row goes in its own block wherever it is typed, pasted, moved or dropped,
// one the kind keeps as no row leaves its line empty, and each sort is called what it is.

extension Bench {
    /// Entry `label`'s rect in tally `id`, from the tally's top.
    func top(of label: String, in id: ShapeID) -> CGFloat? {
        guard let record = editor.document[id], let frame = editor.shapeContext.frame(of: record), let part = ids(id, label).first else { return nil }
        return editor.shapeContext.geometry(of: id)?.parts.frame(part).map { $0.rect.minY - frame.minY }
    }

    func height(_ id: ShapeID) -> CGFloat? { editor.document[id].flatMap { editor.shapeContext.frame(of: $0)?.height } }
}

@MainActor let blockTests = Suite("Rows in two blocks", [
    test("The gap is before the second block's first line: the waiting line counted, a fold's shown lines, none where nothing is above it or none of it shows") {
        expectEqual(LineBlocks.gapLine(before: nil, shown: nil, waiting: nil), nil, "no such rows")
        expectEqual(LineBlocks.gapLine(before: 2, shown: nil, waiting: nil), 2)
        expectEqual(LineBlocks.gapLine(before: 2, shown: nil, waiting: 2), 3, "the waiting line is under the first block's last row")
        expectEqual(LineBlocks.gapLine(before: 2, shown: nil, waiting: 3), 2, "or among the second's")
        expectEqual(LineBlocks.gapLine(before: 0, shown: nil, waiting: nil), nil, "nothing above it")
        expectEqual(LineBlocks.gapLine(before: 0, shown: nil, waiting: 0), 1, "but the waiting line")
        let rows = (0..<6).map { FoldRow(id: PartID(), isSecond: $0 > 3) }
        let hidden = try require(RowsShown.make(rows: rows, fold: RowFold(toMarked: true), marked: [rows[1].id]))
        expectEqual(LineBlocks.gapLine(before: 4, shown: hidden, waiting: nil), nil, "folded: none of them shows")
        let peeked = try require(RowsShown.make(rows: rows, fold: RowFold(toMarked: true), marked: [rows[1].id], peeked: [rows[5].id]))
        expectEqual(peeked.lines, [.row(1), .row(5), .more(4)])
        expectEqual(LineBlocks.gapLine(before: 4, shown: peeked, waiting: nil), 1, "one Find peeks")
    },
    test("At rest the totals are under the entries after the gap, their items where their parts are; a press edits the row it is on") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red", "blue", "=max", "=min"])
        expectEqual(b.top(of: "blue", in: id), 30)
        expectEqual(b.top(of: "=max", in: id), 56, "the gap above it")
        expectEqual(b.top(of: "=min", in: id), 76)
        expectEqual(b.height(id), 106)
        expectEqual(b.drawn(), ["red", "blue", "=max", "=min"])
        b.editor.selectedShapeIDs = [id]
        b.editor.selectItems(b.ids(id, "=min").map(AnyHashable.init), of: id)
        b.press(.up)
        b.press(.up)
        expectEqual(b.itemLabels, ["blue"], "the keys walk through both")
        b.press(.escape)
        b.begin(id, at: CGPoint(x: 150, y: 186))
        expectEqual(b.focus, "row =min", "pressed where it is drawn")
        expectEqual(b.field.string, "=min")
    },
    test("Editing begins under the last entry, above the gap; what's typed there as a total goes last among them, the line open under the entries again; an entry goes where it is typed") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red", "blue", "=max"])
        b.begin(id)
        expectEqual(b.focus, "waiting")
        expectEqual(b.view?.stops.firstIndex(of: .waiting), 2)
        expectEqual(b.top(of: "=max", in: id), 76, "a line further down while the waiting line has the caret")
        expectEqual(b.height(id), 106)
        expectEqual(b.field.accessibilityLabel(), "New entry")
        b.type("=min 2")
        b.press(.return)
        expectEqual(b.labels(id), ["red", "blue", "=max", "=min"], "last among the totals")
        expectEqual(b.undoName, "Add Total")
        expectEqual(b.focus, "waiting")
        expectEqual(b.view?.stops.firstIndex(of: .waiting), 2, "the next line under the entries")
        b.type("green")
        b.press(.return)
        expectEqual(b.labels(id), ["red", "blue", "green", "=max", "=min"])
        expectEqual(b.undoName, "Add Entry")
        b.press(.down)
        expectEqual(b.focus, "row =max", "↓ goes on past the gap")
        expectEqual(b.top(of: "=max", in: id), 76, "the waiting line gone, the totals back up")
        b.press(.up)
        expectEqual(b.focus, "waiting", "the waiting line between them while it's open")
        b.press(.up)
        expectEqual(b.focus, "row green")
        b.press(.tab, times: 3)
        expectEqual(b.focus, "row =min")
        b.press(.escape)
        expectEqual(b.labels(id), ["red", "blue", "green", "=max", "=min"])
        expectEqual(b.height(id), 126, "as it rests")
    },
    test("Return on a total opens a line under it: a total typed there stays there, an entry goes last among the entries, the next line under it") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red", "=max", "=min"])
        b.begin(id)
        b.press(.down)
        expectEqual(b.focus, "row =max")
        b.press(.return)
        expectEqual(b.view?.stops.firstIndex(of: .waiting), 2, "under =max")
        expectEqual(b.top(of: "=max", in: id), 36, "the gap still above the first total")
        b.type("=avg")
        b.press(.return)
        expectEqual(b.labels(id), ["red", "=max", "=avg", "=min"])
        expectEqual(b.view?.stops.firstIndex(of: .waiting), 3)
        b.type("blue")
        b.press(.return)
        expectEqual(b.labels(id), ["red", "blue", "=max", "=avg", "=min"])
        expectEqual(b.view?.stops.firstIndex(of: .waiting), 2, "under blue")
    },
    test("A line the kind keeps as no row: nothing added, the line empty where it was, one step; on a row's own line, the row goes") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red", "blue", "=max"])
        b.begin(id)
        b.type("=star red")
        b.press(.return)
        expectEqual(b.labels(id), ["red", "blue", "=max"])
        expectEqual(b.rows(id).map(\.starred), [true, false, false])
        expectEqual(b.focus, "waiting")
        expectEqual(b.field.string, "")
        expectEqual(b.view?.stops.firstIndex(of: .waiting), 2, "where it was")
        b.type("green")
        b.press(.return)
        expectEqual(b.labels(id), ["red", "blue", "green", "=max"], "and typing goes on")
        b.editor.undo()
        b.editor.undo()
        expectEqual(b.rows(id).map(\.starred), [false, false, false], "a step of its own")
        b.begin(id)
        b.press(.up)
        expectEqual(b.focus, "row blue")
        b.press(.commandDelete)
        b.type("=star red")
        b.press(.escape)
        expectEqual(b.labels(id), ["red", "=max"], "blue's line says no row now")
        expectEqual(b.rows(id).map(\.starred), [true, false])
        expectEqual(b.editor.editingShapeID, nil)
    },
    test("An entry retyped as a total keeps its id and goes last among them, the caret with it; a total retyped as an entry, last among the entries") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red", "blue", "=max"])
        let red = b.ids(id, "red"), max = b.ids(id, "=max")
        b.begin(id)
        b.press(.up, times: 2)
        b.press(.commandDelete)
        b.type("=red")
        b.press(.down)
        expectEqual(b.labels(id), ["blue", "=max", "=red"])
        expectEqual(b.ids(id, "=red"), red)
        expectEqual(b.focus, "row blue", "↓ to the line that was under it")
        b.press(.down, times: 2)
        expectEqual(b.focus, "row =max")
        b.press(.commandDelete)
        b.type("max")
        b.press(.down)
        expectEqual(b.labels(id), ["blue", "max", "=red"])
        expectEqual(b.ids(id, "max"), max)
        expectEqual(b.focus, "row =red")
    },
    test("⌥↑ ⌥↓ move a row within its block: nothing, and no step, at the gap, by the caret or with items selected") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red", "blue", "=max", "=min"])
        b.begin(id)
        b.press(.up)
        let steps = b.undoName, heard = b.editor.announcements.count
        b.press(.optionDown)
        expectEqual(b.labels(id), ["red", "blue", "=max", "=min"])
        expectEqual(b.undoName, steps)
        expectEqual(b.editor.announcements.count, heard, "nothing said")
        b.press(.down, times: 2)
        expectEqual(b.focus, "row =max", "past the waiting line, under the last entry")
        b.press(.optionUp)
        expectEqual(b.undoName, steps)
        b.press(.optionDown)
        expectEqual(b.labels(id), ["red", "blue", "=min", "=max"])
        b.press(.escape)
        b.editor.undo()
        b.editor.selectItems(b.ids(id, "blue").map(AnyHashable.init), of: id)
        b.editor.undoHistory.seal()
        b.press(.optionDown)
        expectEqual(b.labels(id), ["red", "blue", "=max", "=min"])
        expectEqual(b.undoName, steps)
        b.press(.optionUp)
        expectEqual(b.labels(id), ["blue", "red", "=max", "=min"])
        expectEqual(b.undoName, "Move Entry")
    },
    test("⌫ on an entry takes the total that names it, in one step; the next selected is one of its own block that is still there") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red", "blue", "=of blue", "=max"])
        b.editor.selectItems(b.ids(id, "blue").map(AnyHashable.init), of: id)
        b.press(.delete)
        expectEqual(b.labels(id), ["red", "=max"])
        expectEqual(b.itemLabels, ["red"], "never the total under the gap")
        b.editor.undo()
        expectEqual(b.labels(id), ["red", "blue", "=of", "=max"], "one Undo brings both back")
        b.editor.selectItems(b.ids(id, "red", "blue").map(AnyHashable.init), of: id)
        b.press(.delete)
        expectEqual(b.itemLabels, ["=max"], "no entry left: the first total that is there")
    },
    test("A total alone has no take-out: none in the menu, nothing as it's dropped on the board; with an entry it goes along, and it goes into another tally") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red", "blue", "=max"])
        let other = b.tally("veg", ["leek", "=min"], at: CGPoint(x: 450, y: 100))
        b.editor.selectedShapeIDs = [id]
        b.editor.selectItems(b.ids(id, "=max").map(AnyHashable.init), of: id)
        let menu = try require(b.h.secondaryClick(at: b.editor.camera.toView(CGPoint(x: 150, y: 160))))
        expectEqual(menu.items.filter { $0.title.hasPrefix("Move") }.map(\.title), [])
        b.selectItems(id, "=max")
        b.editor.undoHistory.seal()
        let steps = b.undoName, shapes = b.editor.document.shapes.count
        b.startDrag(at: b.middle(of: "=max", in: id), to: CGPoint(x: 300, y: 400))
        b.h.release()
        expectEqual(b.editor.document.shapes.count, shapes)
        expectEqual(b.undoName, steps, "no step")
        b.selectItems(id, "=max")
        b.startDrag(at: b.middle(of: "=max", in: id), to: b.gap(0, of: other))
        b.h.release()
        expectEqual(b.labels(other), ["leek", "=max", "=min"], "dropped among the entries: the nearest place in its own block")
        expectEqual(b.labels(id), ["red", "blue"])
        expectEqual(b.undoName, "Move Total")
        b.editor.undo()
        b.editor.cutRows(b.ids(id, "blue", "=max"), of: id)
        expectEqual(b.undoName, "Cut Rows", "of both sorts: rows")
        expectEqual(b.labels(id), ["red"])
        b.begin(other)
        b.press(.up)
        b.press(.commandV)
        expectEqual(b.labels(other), ["leek", "blue", "=max", "=min"])
        expectEqual(b.undoName, "Paste Rows")
    },
    test("Dragged to the gap: an entry's line is drawn under the last entry, a total's above the first total") {
        let b = try Bench(totals: true)
        let a = b.tally("a", ["one", "=of one"])
        let c = b.tally("c", ["x", "y", "=max"], at: CGPoint(x: 450, y: 100))
        b.selectItems(a, "one")
        b.startDrag(at: b.middle(of: "one", in: a), to: CGPoint(x: 560, y: 152))
        @MainActor func line(_ y: CGFloat) -> Bool {
            let rgba = pixel(b.picture(), at: CGPoint(x: 540, y: y))
            return rgba[2] > rgba[0] + 60
        }
        expect(line(150) && !line(156), "under y, above the gap")
        b.h.release()
        expectEqual(b.labels(c), ["x", "y", "one", "=max"])
        b.editor.undo()
        b.selectItems(a, "=of")
        b.startDrag(at: b.middle(of: "=of", in: a), to: CGPoint(x: 560, y: 158))
        expect(line(156), "above the first total, under the gap")
    },
    test("A block pasted of both sorts: entries where the caret is, totals last; the caret after the last of them") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red", "blue", "=max"])
        b.begin(id)
        b.press(.up, times: 2)
        b.field.paste(text: "green\n=min\npink")
        expectEqual(b.labels(id), ["red", "green", "pink", "blue", "=max", "=min"])
        expectEqual(b.focus, "row pink")
    },
    test("Folded, the +N line is under the rows shown with no gap, and what it hides is called by what it is; unfolding shows every row") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red 1", "blue 1", "=max", "=min"])
        b.editor.selectedShapeIDs = [id]
        b.press(.controlCommandUp)
        expectEqual(b.editor.announcements.last, "Folded, 2 of 4 rows shown")
        expectEqual(b.height(id), 80, "no total shows: no gap")
        expectEqual(b.editor.shapeParts(of: id).map(\.title).filter { $0.contains("more") }, ["2 more totals"])
        b.editor.rowFolds?.peek(Set(b.ids(id, "=min")), of: id)
        b.window.settle()
        expectEqual(b.top(of: "=min", in: id), 56, "a total peeked keeps the gap")
        expectEqual(b.height(id), 106)
        b.editor.rowFolds?.release(of: id)
        b.press(.controlCommandDown)
        expectEqual(b.editor.announcements.last, "Unfolded, 4 rows shown")
    },
    test("Each sort is counted among its own and named for itself: VoiceOver's rows, rows selected, the band; -> stays as typed in a total's line") {
        let b = try Bench(totals: true)
        let id = b.tally("fruit", ["red", "blue", "=max"])
        b.begin(id)
        let labels = (b.view?.accessibilityChildren() ?? []).compactMap { ($0 as? any NSAccessibilityProtocol)?.accessibilityLabel() }
        expectEqual(labels, ["Entry 1 of 2", "Entry 2 of 2", "New entry", "Total 1 of 1"])
        b.press(.down)
        b.press(.shiftDown)
        expectEqual(b.editor.announcements.last, "1 total selected")
        b.press(.shiftUp)
        expectEqual(b.editor.announcements.last, "2 rows selected")
        b.press(.escape)
        b.press(.escape)
        b.begin(id)
        b.type("=x ->")
        expectEqual(b.field.string, "=x ->")
        b.press(.commandDelete)
        b.type("x ->")
        expectEqual(b.field.string, "x →")
        b.press(.escape)
    },
])
