import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Engineering
import Frames
import Geometry
import Highlights
import Keyboard
import LanguageModels
import Neighbors
import Selection
import ShippedTesting
import TestKit
import Titles

// Arrows seen from afar (`ArrowLevels`) over the shipped plugins: the keys between two frames' tables are one line, and what a person
// asks of one table still has its own keys, drawn as they are: the pointer on it (Neighbors), and ⌥Tab from it (Connections' parts).

/// Two frames of three tables each, 5,000 apart, and a key from each of 36 rows of each table of the one to a row of one of the other's,
/// seen at 10%.
@MainActor private struct TwoDatabases {
    let h: EditorHarness
    let left: [ShapeID], right: [ShapeID]
    /// The keys from each table of the left frame.
    let keys: [[ShapeID]]
    var editor: CanvasEditor { h.editor }

    init(_ pasteboard: NSPasteboard) throws {
        h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: pasteboard, model: ScriptedLanguageModel()) }
        let editor = h.editor, columns = (0..<36).map { Column(name: "column_\($0)", type: "text", primaryKey: $0 == 0) }
        editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        let size = CGSize(width: 240, height: KitStyle.height(rows: columns.count))
        let sides = [("Left", 0), ("Right", 6000)].map { title, x -> [ShapeRecord<DatabaseTable>] in
            let frame = editor.add(Frame(frame: CGRect(x: x, y: 0, width: 1000, height: Int(size.height) + 100)), title: title)
            let tables = (0..<3).map { index -> ShapeRecord<DatabaseTable> in
                // Each table's rows are its own.
                let own = columns.map { Column(name: $0.name, type: $0.type, primaryKey: $0.primaryKey) }
                var table = ShapeRecord(DatabaseTable(frame: CGRect(origin: CGPoint(x: x + 50 + index * 320, y: 50), size: size), columns: own))
                table[TitleProperty.self] = "\(title) \(index + 1)"
                return table
            }
            editor.transact { transaction in for table in tables { transaction.insert(table) } }
            editor.put(tables.map(\.id), in: frame)
            return tables
        }
        func end(_ table: ShapeRecord<DatabaseTable>, _ row: Int, isStart: Bool) -> ArrowTerminal {
            .bound(ArrowBinding(shapeID: table.id, normalizedAnchor: CGPoint(x: isStart ? 1 : 0, y: 0.5), isPrecise: true, isExact: true, part: table.props.columns[row].id))
        }
        let made = sides[0].map { from in
            (0..<36).map { ShapeRecord(Arrow(start: end(from, $0, isStart: true), end: end(sides[1][$0 % 3], $0, isStart: false), behind: true)) }
        }
        editor.transact { transaction in for key in made.joined() { transaction.insert(key) } }
        (left, right, keys) = (sides[0].map(\.id), sides[1].map(\.id), made.map { $0.map(\.id) })
        h.zoom(to: 0.1)
    }

    /// The arrows drawn as themselves, and how many each line stands for.
    var drawn: Set<ShapeID> { Set(editor.paintOrder(in: everywhere).filter { $0.kind == Arrow.kind }.map(\.id)) }
    var lines: [Int] { editor.mergedShapes(in: everywhere).map(\.shapes.count) }
    private var everywhere: CGRect { CGRect(x: -20_000, y: -20_000, width: 60_000, height: 60_000) }

    func hover(_ id: ShapeID) throws {
        let box = try require(editor.document[id]?.box)
        h.move(to: h.view(CGPoint(x: box.midX, y: box.midY)))
        h.wait(0)
        let reach = try require(editor.reach)
        spinRunLoop(until: { !reach.isAsking })
    }
}

@MainActor let farArrowsShippedTests = Suite("Arrows seen from afar, shipped", [
    test("the pointer on a table lights what it points to and draws its own keys as they are, over the one line for them and the others'") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let two = try TwoDatabases(pasteboard)
        expectEqual(two.lines, [108])
        expectEqual(two.drawn, [])
        for (table, keys) in zip(two.left, two.keys) {
            try two.hover(table)
            expectEqual(two.drawn, Set(keys))
            expectEqual(Set(two.editor.outlines.tinted.flatMap(\.shapes)), Set(keys + two.right))
            expectEqual(two.lines, [108])
        }
        two.h.move(to: CGPoint(x: 900, y: 700))
        two.h.wait(200)
        expectEqual(two.drawn, [])
    },
    test("⌥Tab from a table goes to each of its keys, drawn while it has the keyboard, and Return selects it") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let two = try TwoDatabases(pasteboard), editor = two.editor, own = Set(two.keys[1])
        editor.selection = two.left[1]
        expectEqual(Set(editor.shapeParts(of: two.left[1]).filter { $0.role == .connection }.compactMap { $0.id.base as? ShapeID }), own)
        expect(two.h.key(.optionBackTab))
        let last = try require(editor.focusedPart?.id.base as? ShapeID)
        expect(editor.focusedPart?.title.hasPrefix("Arrow to column_") == true, "\(editor.focusedPart?.title ?? "none")")
        expect(own.contains(last))
        expectEqual(two.drawn, [last])
        expect(two.h.key(.optionBackTab))
        let before = try require(editor.focusedPart?.id.base as? ShapeID)
        expect(before != last && own.contains(before))
        expectEqual(two.drawn, [before])
        expect(two.h.key("\r"))
        expectEqual(editor.selectedShapeIDs, [before])
        expectEqual(two.drawn, [before])
    },
    test("a table pointed out stays marked as they zoom out until the keys are one line, whatever the style; a key pointed out is drawn as itself there") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let two = try TwoDatabases(pasteboard), editor = two.editor, highlights = try require(editor.highlights), size = CGSize(width: 1000, height: 800)
        editor.setOnScreen(true)
        let table = two.left[1], key = two.keys[1][0]
        for style in HighlightStyle.allCases {
            for target in [table, key] {
                highlights.show(Highlight([HighlightTarget(target)], style: style))
                two.h.wait(4000)
                two.h.zoom(to: 0.1)
                two.h.wait(1000)
                expectEqual(two.lines, [108], "\(style)")
                expectEqual(two.drawn, target == key ? [key] : [], "\(style)")
                expect(editor.isMarked(target), "\(style)")
                let during = renderBitmap(editor, size: size)
                highlights.dismiss()
                two.h.wait(1000)
                expectEqual(two.drawn, [], "\(style)")
                expect(!differingPixelPositions(during, renderBitmap(editor, size: size)).isEmpty, "\(style)")
            }
        }
    },
])
