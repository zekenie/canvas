import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import CoreGraphics
import Keyboard
import Selection
import TestKit

// New: a right-click on empty space offers every shape the toolbar makes, put down where it was clicked. The menu on empty
// board; in a submenu, New, where the menu is some shapes'. The fixtures' tools: Card (it's edited as it lands) and Disc in no
// kit, Plank in the workshop and Peg in the studio. The camera is at the origin at 100%, so view points are world units.

/// A peg: the studio's kind, a box.
private struct Peg: BoxShapeProps {
    static let kind: ShapeKind = "peg"
    static let properties = Properties<Peg> { Property("frame", \.frame).required() }
    var frame: CGRect
}

extension Peg {
    init() { self.init(frame: .zero) }
}

private struct PegDefinition {}

extension PegDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Peg>, in context: RenderContext) {}
}

@MainActor private let discs = Contributor(id: "discs") { r in
    r.shape(DiscDefinitionForTests()) { disc in
        disc.tool(label: "Disc", systemImage: "circle", placing: disc.placement(size: CGSize(width: 40, height: 40)) { Disc(.zero) })
    }
}

@MainActor private let pegs = Contributor(id: "pegs") { r in
    r.join(Studio.self)
    r.shape(PegDefinition()) { peg in
        peg.tool(label: "Peg", systemImage: "pin", placing: peg.placement(size: CGSize(width: 20, height: 20)) { Peg() })
    }
}

@MainActor private func toolsHarness(_ more: [any CanvasPlugin] = [], log: RefusalLog = RefusalLog(), file: CanvasFile = CanvasFile()) throws -> EditorHarness {
    let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), ContextMenusPlugin(), CardsPlugin(), discs, WorkshopPlugin(), pegs,
                                        PaddocksPlugin(), PocketsPlugin(), FreezingPlugin(log: log)] + more, file: file)
    h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    return h
}

private let spot = CGPoint(x: 300, y: 200)

extension NSMenu {
    /// Each item's title with whether it has a symbol, as a test reads them: "New Card ◆", "Select All".
    fileprivate var withSymbols: [String] { items.filter { !$0.isSeparatorItem }.map { $0.image == nil ? $0.title : "\($0.title) ◆" } }
}

@MainActor let newShapesTests = Suite("New shapes", [
    test("a right-click on empty board offers each shape the toolbar makes, in its order: a kit's after a line, while the kit is on; with its button's symbol; before what else the menu has") {
        let h = try toolsHarness()
        expectEqual(try require(h.secondaryClick(at: spot), "an empty board has a menu").outline, ["New Card", "New Disc"], "every kit off; the Hand and Select make nothing")
        h.editor.turn(Studio.self, on: true)
        expectEqual(try require(h.secondaryClick(at: spot)).outline, ["New Card", "New Disc", "—", "New Peg"])
        h.editor.turn(Workshop.self, on: true)
        h.add(Disc(CGRect(x: 0, y: 0, width: 40, height: 40)))
        let menu = try require(h.secondaryClick(at: spot))
        expectEqual(menu.outline, ["New Card", "New Disc", "—", "New Plank", "—", "New Peg", "—", "Select All"], "kits in the order they're joined, as the toolbar has them")
        expectEqual(menu.withSymbols, ["New Card ◆", "New Disc ◆", "New Plank ◆", "New Peg ◆", "Select All"])
        let button = try require(NSImage(systemSymbolName: "circle", accessibilityDescription: nil))
        expectEqual(menu.item(withTitle: "New Disc")?.image?.tiffRepresentation, button.tiffRepresentation, "the tool's")
        expect(menu.items.allSatisfy { $0.keyEquivalent.isEmpty || $0.title == "Select All" }, "Insert's commands have no key")
        h.editor.turn(Workshop.self, on: false)
        h.editor.turn(Studio.self, on: false)
        expectEqual(try require(h.secondaryClick(at: spot)).outline, ["New Card", "New Disc", "—", "Select All"], "off again")
    },
    test("one chosen is put down centered on the click and selected, in one step named for it, whatever was selected; one that's edited as it lands is edited") {
        let h = try toolsHarness()
        let before = h.add(Disc(CGRect(x: 0, y: 0, width: 40, height: 40)))
        h.editor.selection = before
        try require(h.secondaryClick(at: spot)).choose("New Disc")
        let disc = try require(h.editor.selection)
        expect(disc != before)
        expectEqual(h.editor.document[disc]?.box, CGRect(x: 280, y: 180, width: 40, height: 40))
        expectEqual(h.editor.undoHistory.undoName, "Add Disc")
        h.editor.undo()
        expectEqual(h.editor.document.shapes.map(\.id), [before], "one step")
        try require(h.secondaryClick(at: CGPoint(x: 400, y: 300))).choose("New Card")
        let card = try require(h.editor.editingShapeID)
        expectEqual(h.editor.document[card]?.box, CGRect(x: 350, y: 270, width: 100, height: 60))
    },
    test("in an empty container the menu is the container's, with New first; what's chosen goes in it. Once it holds something its hollow inside is the canvas's, and its edge has no New") {
        let h = try toolsHarness()
        h.editor.turn(Workshop.self, on: true)
        let paddock = h.add(Paddock(CGRect(x: 100, y: 100, width: 400, height: 300)))
        let menu = try require(h.secondaryClick(at: spot))
        expectEqual(menu.outline, ["New ▸", "  Card", "  Disc", "  —", "  Plank", "—", "Delete"])
        expectEqual(menu.items.first?.image == nil, true, "New itself has no symbol")
        expectEqual(menu.items.first?.submenu?.withSymbols, ["Card ◆", "Disc ◆", "Plank ◆"])
        expectEqual(h.editor.selectedShapeIDs, [paddock], "as a right-click on it selects it")
        try menu.choose("New", "Plank")
        let plank = try require(h.editor.selection)
        expectEqual(h.editor.document[plank]?.box, CGRect(x: 240, y: 185, width: 120, height: 30))
        expectEqual(h.editor.holder(of: plank), paddock)
        expectEqual(h.editor.undoHistory.undoName, "Add Plank")
        // It holds a plank now: hollow.
        try require(h.secondaryClick(at: CGPoint(x: 450, y: 350))).choose("New Disc")
        let disc = try require(h.editor.selection)
        expectEqual(h.editor.holder(of: disc), paddock)
        expectEqual(try require(h.secondaryClick(at: CGPoint(x: 100, y: 250))).outline, ["Delete"], "its edge")
        expectEqual(h.editor.selectedShapeIDs, [paddock])
    },
    test("in empty space in the box of what's selected, the selection's menu has New first, put down at the click") {
        let h = try toolsHarness()
        let a = h.add(Disc(CGRect(x: 0, y: 0, width: 40, height: 40))), b = h.add(Disc(CGRect(x: 400, y: 0, width: 40, height: 40)))
        h.editor.selectedShapeIDs = [a, b]
        let menu = try require(h.secondaryClick(at: CGPoint(x: 200, y: 20)))
        expectEqual(menu.outline, ["New ▸", "  Card", "  Disc", "—", "Delete"])
        expectEqual(h.editor.selectedShapeIDs, [a, b])
        try menu.choose("New", "Disc")
        expectEqual(h.editor.document.shapes.last?.box, CGRect(x: 180, y: 0, width: 40, height: 40))
        // A hollow container selected: its empty inside is the selection's, and empty space.
        let paddock = h.add(Paddock(CGRect(x: 100, y: 100, width: 400, height: 300)))
        h.editor.put([h.add(Disc(CGRect(x: 120, y: 120, width: 40, height: 40)))], in: paddock)
        h.editor.selectedShapeIDs = [paddock]
        expectEqual(try require(h.secondaryClick(at: spot)).outline, ["New ▸", "  Card", "  Disc", "—", "Delete"])
    },
    test("not on a shape, in the selection's menu (the menu bar has Insert), or in a locked container") {
        let h = try toolsHarness()
        let disc = h.add(Disc(CGRect(x: 0, y: 0, width: 40, height: 40)))
        expectEqual(try require(h.secondaryClick(at: CGPoint(x: 20, y: 20))).outline, ["Delete"])
        let paddock = h.add(Paddock(CGRect(x: 100, y: 100, width: 400, height: 300)))
        for id in [disc, paddock] {
            h.editor.selectedShapeIDs = [id]
            expectEqual(try require(h.editor.menuForSelection(omitting: [])).outline.filter { $0.contains("New") }, [])
            expectEqual(try require(h.editor.menuForPoppedSelection()).outline.filter { $0.contains("New") }, [])
        }
        h.editor.transact { $0.update(paddock) { $0[Frozen.self] = true } }
        expectEqual(try require(h.secondaryClick(at: spot)).outline, ["Delete"])
    },
    test("on a board that takes nothing there are none, and no menu where nothing else is; nor while shapes wait to be placed") {
        let p = ShapeID()
        var pocket = AnyShapeRecord(ShapeRecord(id: p, Pocket(CGRect(x: 0, y: 0, width: 100, height: 100))))
        pocket[Frozen.self] = true
        let shut = try toolsHarness(file: CanvasFile(root: CanvasDocument(shapes: [pocket])))
        expect(shut.enter(p))
        expect(shut.editor.isBoardReadOnly)
        expect(shut.secondaryClick(at: spot) == nil)
        let h = try toolsHarness()
        let waiting = AnyShapeRecord(ShapeRecord(Disc(CGRect(x: 0, y: 0, width: 40, height: 40))))
        expect(h.editor.placeLater(PendingPlacement([waiting], stepName: "Add Discs") { _ in [CGPoint(x: -20, y: -20)] }))
        expect(h.secondaryClick(at: spot) == nil)
        expect(h.editor.isPlacingLater, "still waiting")
    },
    test("in a locked container that holds something, whose inside is the canvas, one chosen is refused: the container is heard, and no step is left") {
        let log = RefusalLog()
        let h = try toolsHarness(log: log)
        let paddock = h.add(Paddock(CGRect(x: 100, y: 100, width: 400, height: 300)))
        h.editor.put([h.add(Disc(CGRect(x: 120, y: 120, width: 40, height: 40)))], in: paddock)
        h.editor.transact { $0.update(paddock) { $0[Frozen.self] = true } }
        let revision = h.editor.revision, menu = try require(h.secondaryClick(at: spot))
        expectEqual(menu.outline, ["New Card", "New Disc", "—", "Select All"])
        try menu.choose("New Disc")
        expectEqual(h.editor.revision, revision)
        expectEqual(log.refusals, [[paddock]])
    },
    test("a Control-click offers them too, and a right-click with a placing tool picked, which gives way to the default tool as after a click with it") {
        let h = try toolsHarness()
        h.hold(.control)
        expectEqual(try require(h.secondaryClick(at: spot)).outline, ["New Card", "New Disc"])
        h.hold([])
        h.editor.setTool(ToolID(placing: Card.kind))
        try require(h.secondaryClick(at: spot)).choose("New Disc")
        expectEqual(h.editor.document.shapes.map(\.kind), [Disc.kind], "the disc, not a card")
        expectEqual(h.editor.currentToolID, .select)
    },
    test("the report says the group: first, before a shape's own items") {
        let h = try toolsHarness()
        let line = try require(h.editor.registry.report.split(separator: "\n").first { $0.hasPrefix("context-menus") })
        expect(line.contains("CanvasContextMenu in NewMenuGroup before ShapeMenuGroup, SelectionMenuGroup last"), String(line))
    },
])
