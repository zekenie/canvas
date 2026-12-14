import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import SwiftUI
import TestKit

// A kit in the window (Kits.swift): File ▸ Kits, an item for each kit, the core's; the menu bar showing the items
// of the key window's file's commands, an off kit's hidden with the lines and submenus left with nothing; and the
// toolbar's control for a kit that's on, a button a tool. Fixtures only: CanvasTesting's workshop, and pegs of the test's own.

/// A peg: a kind with two tools, so a kit's control has more than one tool of a kind to show.
private struct Peg: BoxShapeProps {
    static let kind: ShapeKind = "peg"
    static let properties = Properties<Peg> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

private struct PegDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Peg>, in context: RenderContext) {}
}

/// Pegs, in the workshop: Peg and Big Peg, two tools.
@MainActor private let pegs = Contributor(id: "pegs") { r in
    r.join(Workshop.self)
    r.shape(PegDefinition()) { peg in
        peg.tool(label: "Peg", systemImage: "circle", placing: peg.placement(size: CGSize(width: 20, height: 20)) { Peg() })
        peg.tool(ToolID("big-peg"), label: "Big Peg", systemImage: "circle.fill", placing: peg.placement(size: CGSize(width: 60, height: 60)) { Peg() })
    }
}

/// The titles of a menu's items that show.
private func shown(_ menu: NSMenu) -> [String] {
    menu.items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? "—" : $0.title }
}

/// The toolbar hosted as the app hosts it, over the workshop and its pegs.
@MainActor private final class KitBar {
    let h: EditorHarness
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 40), styleMask: [.titled], backing: .buffered, defer: false)

    init() throws {
        h = try EditorHarness(plugins: [FixturesPlugin(), TilesPlugin(), WorkshopPlugin(), pegs])
        window.contentView = NSHostingView(rootView: ToolPicker(editor: h.editor))
        window.settle()
    }

    /// The controls, left to right: the tools in no kit, then one for each kit that's on.
    var controls: [NSSegmentedControl] {
        window.contentView!.descendants(NSSegmentedControl.self).sorted { $0.convert(CGPoint.zero, to: nil).x < $1.convert(CGPoint.zero, to: nil).x }
    }

    /// What a control's segments are called, to VoiceOver.
    func said(_ control: NSSegmentedControl) -> [String?] {
        (0..<control.segmentCount).map { control.image(forSegment: $0)?.accessibilityDescription }
    }

    /// A click on a segment: its action sent, as AppKit sends it once the segment is selected.
    func click(_ segment: Int, of control: NSSegmentedControl) {
        control.selectedSegment = segment
        _ = (control.target as? NSObject)?.perform(control.action, with: control)
        window.settle()
    }
}

/// The tools in a window's toolbar, as the app puts them there (`ToolPickerItems`), over the workshop and its pegs.
@MainActor private final class ToolbarWindow {
    let h: EditorHarness
    let window: NSWindow

    init() throws {
        h = try EditorHarness(plugins: [FixturesPlugin(), TilesPlugin(), WorkshopPlugin(), pegs])
        let editor = h.editor
        let host = NSHostingController(rootView: Color.clear.frame(minWidth: 200, maxWidth: .infinity, minHeight: 100, maxHeight: .infinity)
            .toolbar { ToolPickerItems(editor: editor) })
        host.sceneBridgingOptions = [.toolbars]
        window = NSWindow(contentViewController: host)
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        resize(to: 900)
    }

    func resize(to width: CGFloat) {
        window.setContentSize(CGSize(width: width, height: 200))
        for _ in 0..<3 { window.settle() }
    }

    /// The controls that show, left to right, by how many tools each has.
    var shown: [Int] {
        let visible = window.toolbar?.visibleItems?.compactMap(\.view) ?? []
        return visible.flatMap { $0.descendants(NSSegmentedControl.self) + ($0 as? NSSegmentedControl).map { [$0] }.orEmpty }.map(\.segmentCount)
    }
}

extension Optional where Wrapped == [NSSegmentedControl] {
    fileprivate var orEmpty: [NSSegmentedControl] { self ?? [] }
}

@MainActor let kitWindowTests = Suite("A kit in the window", [
    test("by keys: Tab goes from every board's tools to the kit's, an arrow and Space there take a tool, and ⇧Tab goes back") {
        let w = try ToolbarWindow(), editor = w.h.editor
        editor.turn(Workshop.self, on: true)
        w.resize(to: 900)
        let controls = (w.window.toolbar?.visibleItems?.compactMap(\.view) ?? []).flatMap { $0.descendants(NSSegmentedControl.self) }
        let boards = try require(controls.first), kits = try require(controls.last)
        expectEqual(controls.count, 2)
        w.window.makeFirstResponder(boards)
        w.window.sendEvent(w.window.keyEvent("\t", code: 48))
        expect(w.window.firstResponder === kits, "Tab: \(String(describing: w.window.firstResponder))")
        w.window.sendEvent(w.window.keyEvent("\u{f703}", code: 124))
        w.window.sendEvent(w.window.keyEvent(" ", code: 49))
        expect(editor.registry.kit(ofTool: editor.currentToolID) == Workshop.id, "taken by keys: \(editor.currentToolID)")
        w.window.sendEvent(w.window.keyEvent("\u{19}", code: 48, modifiers: .shift))
        expect(w.window.firstResponder === boards, "⇧Tab: \(String(describing: w.window.firstResponder))")
    },
    test("File ▸ Kits has an item for each kit, the core's command; the menu bar shows an off kit's items hidden, lines and submenus with them, and an on kit's back") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), WorkshopPlugin(), pegs])
        let menus = BoardMenus.make(appName: "Canvas", registry: h.editor.registry, editor: { h.editor })
        let file = try require(menus.main.item(withTitle: "File")?.submenu)
        let kits = try require(file.item(withTitle: "Kits")?.submenu)
        expectEqual(kits.items.map(\.title), ["Workshop"])
        expectEqual(kits.items.compactMap(BoardMenus.command(of:)), [.kit(Workshop.id)])
        let insert = try require(menus.main.item(withTitle: "Insert")?.submenu)
        let edit = try require(menus.main.item(withTitle: "Edit")?.submenu)
        expectEqual(try require(insert.item(withTitle: "Workshop")?.submenu).items.map(\.title), ["Plank", "Peg", "Big Peg"], "the kit's tools in its submenu")
        expect(shown(edit).contains("Carve"), "as made, everything shows")
        BoardMenus.showCommands(of: h.editor, in: menus.main, registry: h.editor.registry)
        expect(menus.main.item(withTitle: "Insert")?.isHidden == false, "Insert keeps the core's New Shape Beside")
        expectEqual(shown(insert), ["New Shape Beside"], "the kit's submenu goes")
        expect(!shown(edit).contains("Carve"), "\(shown(edit))")
        expect(shown(edit).first != "—" && shown(edit).last != "—" && !zip(shown(edit), shown(edit).dropFirst()).contains { $0 == "—" && $1 == "—" },
               "no line left at an end or beside another: \(shown(edit))")
        expectEqual(shown(kits), ["Workshop"], "File ▸ Kits stays")
        h.editor.turn(Workshop.self, on: true)
        BoardMenus.showCommands(of: h.editor, in: menus.main, registry: h.editor.registry)
        expectEqual(shown(insert), ["New Shape Beside", "Workshop"], "and comes back")
        expect(shown(edit).contains("Carve"))
        BoardMenus.showCommands(of: nil, in: menus.main, registry: h.editor.registry)
        expect(!shown(edit).contains("Carve"), "with no board's window every kit is off")
    },
    test("the toolbar has nothing of a kit that's off; on, a control of its own after the others, a button each of its tools, one picked in the two") {
        let bar = try KitBar(), editor = bar.h.editor
        let loose = editor.registry.tools.filter { editor.registry.kit(ofTool: $0.id) == nil }
        expectEqual(bar.controls.map(\.segmentCount), [loose.count], "one control, a button a tool in no kit")
        editor.turn(Workshop.self, on: true)
        bar.window.settle()
        expectEqual(bar.controls.map(\.segmentCount), [loose.count, 3], "and the kit's")
        let kit = try require(bar.controls.last), others = try require(bar.controls.first)
        expectEqual(bar.said(kit), ["Plank", "Peg", "Big Peg"], "each tool by its name")
        expectEqual(kit.accessibilityLabel(), "Workshop")
        expectEqual((0..<3).map { kit.menu(forSegment: $0) == nil }, [true, true, true], "nothing behind another")
        expect(kit.convert(kit.bounds, to: nil).minX >= others.convert(others.bounds, to: nil).maxX + 8, "a gap between the two")
        bar.click(2, of: kit)
        expectEqual(editor.currentToolID, "big-peg", "a click takes its tool")
        expectEqual(kit.selectedSegment, 2)
        expectEqual(others.selectedSegment, -1, "and no tool of the others shows picked")
        bar.click(0, of: others)
        expectEqual(editor.currentToolID, loose[0].id)
        expectEqual([others.selectedSegment, kit.selectedSegment], [0, -1], "nor the kit's with another's")
        bar.click(1, of: kit)
        editor.turn(Workshop.self, on: false)
        bar.window.settle()
        expectEqual(bar.controls.map(\.segmentCount), [loose.count], "off, its control goes")
        expectEqual(editor.currentToolID, .hand, "and its tool")
    },
    test("in a window's toolbar a kit's tools are an item of their own, there while it's on; in a window too narrow for both, they give way and every board's tools stay") {
        let w = try ToolbarWindow(), editor = w.h.editor
        let loose = editor.registry.tools.filter { editor.registry.kit(ofTool: $0.id) == nil }.count
        expectEqual(w.shown, [loose], "one item, every board's tools")
        editor.turn(Workshop.self, on: true)
        w.resize(to: 900)
        expectEqual(w.shown, [loose, 3], "and the kit's, after them")
        var seen: [[Int]] = []
        for width in stride(from: 900 as CGFloat, through: 260, by: -40) {
            w.resize(to: width)
            if seen.last != w.shown { seen.append(w.shown) }
        }
        expectEqual(Array(seen.prefix(2)), [[loose, 3], [loose]], "narrower, the kit's go first: \(seen)")
        w.resize(to: 900)
        expectEqual(w.shown, [loose, 3], "wide again, they're back")
        editor.turn(Workshop.self, on: false)
        w.resize(to: 900)
        expectEqual(w.shown, [loose])
    },
])
