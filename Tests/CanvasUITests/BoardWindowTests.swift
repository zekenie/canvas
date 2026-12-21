import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import TestKit

/// Text that keeps an undo manager of its own, as a SwiftUI field's editor may.
final class TextWithOwnUndo: NSTextView {
    let ownUndo = UndoManager()
    override var undoManager: UndoManager? { ownUndo }
}

/// A window a board's window keeps beside it (a list a text shows to pick from): its child, as
/// `addChildWindow` makes it, without putting either on screen.
final class ChildPanel: NSPanel {
    weak var board: NSWindow?
    override var parent: NSWindow? {
        get { board }
        set {}
    }
}

/// A board's window, unshown: the canvas above, an editable text view and a button below it.
@MainActor final class BoardWindowFixture {
    let h: EditorHarness
    let window = BoardWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
    let canvas: CanvasView
    let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 400, height: 100))
    let button = NSButton(checkboxWithTitle: "Done", target: nil, action: nil)

    init(plugins: [any CanvasPlugin] = []) throws {
        h = try EditorHarness(plugins: [FixturesPlugin()] + plugins)
        canvas = CanvasView(editor: h.editor)
        canvas.frame = CGRect(x: 0, y: 200, width: 800, height: 400)
        text.allowsUndo = true
        button.frame = CGRect(x: 500, y: 0, width: 100, height: 30)
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        for view in [canvas, text, button] as [NSView] { content.addSubview(view) }
        window.contentView = content
        window.editor = h.editor
        window.makeFirstResponder(canvas)
    }

    /// A box added as a step of its own, "Add Box".
    @discardableResult
    func addBox() -> ShapeID {
        let box = ShapeRecord(Box(CGRect(x: 0, y: 0, width: 100, height: 100)))
        h.editor.transact("Add Box") { $0.insert(box) }
        return box.id
    }

    /// Edit › Undo or Redo as the menu shows it now: its title, and whether it's enabled.
    func menuItem(_ action: String) -> (title: String, enabled: Bool) {
        let item = NSMenuItem(title: "", action: NSSelectorFromString(action), keyEquivalent: "")
        let enabled = window.validateMenuItem(item)
        return (item.title, enabled)
    }

    /// Who answers an action sent to the first responder, up the responder chain as AppKit looks.
    func target(of action: String) -> AnyObject? {
        let selector = NSSelectorFromString(action)
        var responder: NSResponder? = window.firstResponder
        while let current = responder {
            if current.responds(to: selector) { return current }
            responder = current.nextResponder
        }
        return nil
    }
}

// Edit › Undo and Redo in a board's window: the text's own while text has the keyboard, the board's
// anywhere else; and the window's part in ending runs of panel writes.
@MainActor let boardWindowTests = Suite("Board window", [
    test("with the canvas or a control first responder, Undo and Redo reach the window and run the board's steps, named") {
        let f = try BoardWindowFixture()
        expect(f.target(of: "undo:") === f.window)
        expect(f.target(of: "redo:") === f.window)
        expect(f.menuItem("undo:") == ("Undo", false), "\(f.menuItem("undo:"))")
        let box = f.addBox()
        expect(f.menuItem("undo:") == ("Undo Add Box", true), "\(f.menuItem("undo:"))")
        f.window.makeFirstResponder(f.button)
        expect(f.target(of: "undo:") === f.window)
        f.window.undo(nil)
        expect(f.h.editor.document[box] == nil)
        expect(f.menuItem("undo:") == ("Undo", false), "\(f.menuItem("undo:"))")
        expect(f.menuItem("redo:") == ("Redo Add Box", true), "\(f.menuItem("redo:"))")
        f.window.redo(nil)
        expect(f.h.editor.document[box] != nil)
        expect(f.menuItem("redo:") == ("Redo", false), "\(f.menuItem("redo:"))")
    },
    test("the menu bar's ⇧⌘Z runs Redo, and ⌘Z Undo, whatever else shares their letter") {
        let f = try BoardWindowFixture()
        let menus = BoardMenus.make(appName: "Infinite Canvas", registry: f.h.editor.registry)
        let edit = try require(menus.main.item(withTitle: "Edit")?.submenu)
        for item in edit.items where item.action == NSSelectorFromString("undo:") || item.action == NSSelectorFromString("redo:") { item.target = f.window }
        let box = f.addBox()
        expect(menus.main.performKeyEquivalent(with: f.window.keyEvent("z", code: 6, modifiers: .command)), "⌘Z")
        expect(f.h.editor.document[box] == nil)
        expect(menus.main.performKeyEquivalent(with: f.window.keyEvent("Z", ignoringModifiers: "z", code: 6, modifiers: [.command, .shift])), "⇧⌘Z")
        expect(f.h.editor.document[box] != nil, "redone")
    },
    test("with text first responder, Undo and Redo are the text's own, and never reach the board") {
        let f = try BoardWindowFixture()
        let box = f.addBox()
        f.window.makeFirstResponder(f.text)
        expect(f.window.undoManager === f.window.textUndo)
        expect(f.text.undoManager === f.window.textUndo, "the only undo manager text sees")
        expect(f.menuItem("undo:") == ("Undo", false), "nothing typed yet: \(f.menuItem("undo:"))")
        f.window.type("hi")
        f.window.settle()
        expectEqual(f.text.string, "hi")
        expect(f.menuItem("undo:") == ("Undo Typing", true), "\(f.menuItem("undo:"))")
        f.window.undo(nil)
        expectEqual(f.text.string, "")
        expect(f.h.editor.document[box] != nil, "the board's step is still there")
        expect(f.menuItem("redo:") == ("Redo Typing", true), "\(f.menuItem("redo:"))")
        f.window.redo(nil)
        expectEqual(f.text.string, "hi")
        f.window.undo(nil)
        f.window.undo(nil)
        expect(f.h.editor.document[box] != nil, "text's undo doesn't fall through to the board")
        expect(f.h.editor.canUndo)
    },
    test("text that loses the keyboard forgets what it could undo") {
        let f = try BoardWindowFixture()
        f.window.makeFirstResponder(f.text)
        f.window.type("abc")
        f.window.settle()
        expect(f.window.textUndo.canUndo)
        f.window.makeFirstResponder(f.canvas)
        expect(!f.window.textUndo.canUndo)
        expect(f.menuItem("undo:") == ("Undo", false), "\(f.menuItem("undo:"))")
    },
    test("text with an undo manager of its own forgets what it could undo too, once it loses the keyboard") {
        let f = try BoardWindowFixture()
        let text = TextWithOwnUndo(frame: CGRect(x: 0, y: 100, width: 400, height: 100))
        f.window.contentView?.addSubview(text)
        f.window.makeFirstResponder(text)
        text.ownUndo.groupsByEvent = false
        text.ownUndo.beginUndoGrouping()
        text.ownUndo.registerUndo(withTarget: text) { _ in }
        text.ownUndo.endUndoGrouping()
        expect(text.ownUndo.canUndo)
        expect(f.menuItem("undo:").enabled, "Undo is the text's own")
        f.window.makeFirstResponder(f.canvas)
        expect(!text.ownUndo.canUndo, "its own undo, forgotten")
    },
    test("a click in a window that isn't a board's (the color panel) ends every board's run of writes") {
        let f = try BoardWindowFixture()
        let box = f.addBox()
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled, .utilityWindow], backing: .buffered, defer: false)
        defer { panel.close() }
        @MainActor func write(_ x: CGFloat) {
            f.h.editor.transact("Change Color", coalescing: "x") { $0.update(box, as: Box.self) { $0.frame.origin.x = x } }
        }
        write(1)
        write(2)
        NSApp.sendEvent(panel.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 100), time: 1))
        NSApp.sendEvent(panel.mouse(.leftMouseUp, at: CGPoint(x: 100, y: 100), time: 1.1))
        write(3)
        f.h.editor.undo()
        expectEqual(f.h.editor.document[box]?.box?.origin.x, 2, "the pick after the click is a step of its own")
        f.h.editor.undo()
        expectEqual(f.h.editor.document[box]?.box?.origin.x, 0)
    },
    test("a click in a board's child window (a list of picks beside text) doesn't end its run of writes; one in another's child does") {
        let f = try BoardWindowFixture()
        let box = f.addBox()
        let picks = ChildPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        picks.board = f.window
        let other = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        let otherPicks = ChildPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        otherPicks.board = other
        for window in [picks, other, otherPicks] { window.isReleasedWhenClosed = false }
        defer { for window in [picks, other, otherPicks] { window.close() } }
        @MainActor func write(_ x: CGFloat) {
            f.h.editor.transact("Change Notes", coalescing: "x") { $0.update(box, as: Box.self) { $0.frame.origin.x = x } }
        }
        @MainActor func click(_ window: NSWindow) {
            NSApp.sendEvent(window.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 100), time: 1))
            NSApp.sendEvent(window.mouse(.leftMouseUp, at: CGPoint(x: 100, y: 100), time: 1.1))
        }
        write(1)
        click(picks)
        write(2)
        click(otherPicks)
        write(3)
        f.h.editor.undo()
        expectEqual(f.h.editor.document[box]?.box?.origin.x, 2, "a click in another window's child ended the run")
        f.h.editor.undo()
        expectEqual(f.h.editor.document[box]?.box?.origin.x, 0, "the pick with the mouse is part of the typing's step")
    },
    test("a click anywhere, or a key where neither text nor the canvas has the keyboard, ends a run of writes; the keyboard moving does too") {
        let f = try BoardWindowFixture()
        let box = f.addBox()
        @MainActor func write(_ x: CGFloat) {
            f.h.editor.transact("Change Box", coalescing: "x") { $0.update(box, as: Box.self) { $0.frame.origin.x = x } }
        }
        @MainActor func steps() -> Int {
            var n = 0
            while f.h.editor.canUndo { f.h.editor.undo(); n += 1 }
            while f.h.editor.canRedo { f.h.editor.redo() }
            return n
        }
        write(1)
        write(2)
        expectEqual(steps(), 2, "the add, and one run")
        write(3)
        f.window.sendEvent(f.window.mouse(.leftMouseDown, at: CGPoint(x: 450, y: 450), time: 1))
        write(4)
        expectEqual(steps(), 4, "a click ended the run")
        f.window.makeFirstResponder(f.button)
        write(5)
        f.window.press(" ")
        write(6)
        expectEqual(steps(), 6, "a key on a control ended it; so did the keyboard moving to the control")
        f.window.makeFirstResponder(f.text)
        write(7)
        f.window.type("a")
        write(8)
        expectEqual(steps(), 7, "typing in text doesn't end it")
    },
    test("a mouse's Back and Forward buttons run the commands that answer them, wherever the pointer is and whatever has the keyboard, once, as the button goes down; no other button does") {
        let log = PointerLog()
        let f = try BoardWindowFixture(plugins: [travelling(log)])
        @MainActor func press(_ button: Int, at point: CGPoint) throws -> [String] {
            log.events = []
            f.window.sendEvent(try f.window.mouse(.otherMouseDown, at: point, time: 1).asButton(button))
            let ran = log.events
            f.window.sendEvent(try f.window.mouse(.otherMouseUp, at: point, time: 1.1).asButton(button))
            expectEqual(log.events, ran, "button \(button)'s release runs nothing")
            return ran
        }
        // The canvas, the text and the checkbox, each with the pointer on it.
        let places = [CGPoint(x: 400, y: 200), CGPoint(x: 200, y: 550), CGPoint(x: 550, y: 585)]
        for responder in [f.canvas, f.text, f.button] as [NSView] {
            f.window.makeFirstResponder(responder)
            for place in places {
                expectEqual(try press(3, at: place), ["back"])
                expectEqual(try press(4, at: place), ["forward"])
            }
        }
        for other in [2, 5] { expectEqual(try press(other, at: places[0]), [], "button \(other)") }
    },
    test("a swipe between pages runs them too, to the left Back and to the right Forward, as a mouse's own software sends its buttons; one up or down runs neither") {
        let log = PointerLog()
        let f = try BoardWindowFixture(plugins: [travelling(log)])
        for direction in [.left, .right, .up, .down, .left] as [NSEvent.SwipeDirection] { f.window.sendEvent(try .swipe(direction)) }
        expectEqual(log.events, ["back", "forward", "back"])
    },
    test("a card's step stays open through a click in the window and the keyboard moving between the views of the card") {
        let f = try BoardWindowFixture()
        let box = f.addBox()
        let probe = CardProbe(frame: .zero)
        let first = Stop(frame: CGRect(x: 0, y: 0, width: 50, height: 20)), second = Stop(frame: CGRect(x: 60, y: 0, width: 50, height: 20))
        probe.addSubview(first)
        probe.addSubview(second)
        let log = ClosingLog()
        expect(f.h.editor.showCard(probeCard("c", about: box, anchor: CGRect(x: 0, y: 0, width: 100, height: 20), stepName: "Change Fields", probe: probe, closings: log)))
        @MainActor func write(_ x: CGFloat) {
            f.h.editor.transact(nil, coalescing: "c") { $0.update(box, as: Box.self) { $0.frame.origin.x = x } }
        }
        expect(f.window.firstResponder === probe)
        write(1)
        f.window.sendEvent(f.window.mouse(.leftMouseDown, at: CGPoint(x: 450, y: 450), time: 1))
        f.window.makeFirstResponder(first)
        write(2)
        f.window.makeFirstResponder(second)
        f.window.sendEvent(f.window.mouse(.leftMouseDown, at: CGPoint(x: 450, y: 450), time: 1.1))
        f.window.press(" ")
        write(3)
        expectEqual(f.h.editor.document[box]?.box?.origin.x, 3)
        f.h.editor.undo()
        expectEqual(f.h.editor.document[box]?.box?.origin.x, 0, "one step put all three back")
        expectEqual(log.closings, [.undo])
    },
    test("Edit › Undo is named for a card's step while the keyboard is on a view of the card that is not text") {
        let f = try BoardWindowFixture()
        let box = f.addBox()
        let probe = CardProbe(frame: .zero)
        let log = ClosingLog()
        expect(f.h.editor.showCard(probeCard("c", about: box, anchor: CGRect(x: 0, y: 0, width: 100, height: 20), stepName: "Change Tags", probe: probe, closings: log)))
        expect(f.window.firstResponder === probe)
        f.h.editor.transact(nil, coalescing: "c") { $0.update(box, as: Box.self) { $0.frame.origin.x = 5 } }
        expect(f.menuItem("undo:") == ("Undo Change Tags", true), "\(f.menuItem("undo:"))")
        expect(f.target(of: "undo:") === f.window)
        f.window.undo(nil)
        expectEqual(f.h.editor.document[box]?.box?.origin.x, 0)
        expectEqual(log.closings, [.undo])
    },
])

/// Commands that answer a mouse's Back and Forward buttons, logged as they run.
private func travelling(_ log: PointerLog) -> Contributor {
    Contributor(id: "travelling") { r in
        r.command("back", title: "Back", answering: .goBack) { _ in log.events.append("back") }
        r.command("forward", title: "Forward", answering: .goForward) { _ in log.events.append("forward") }
    }
}

/// A view of a card that takes the keyboard: one of its fields.
private final class Stop: NSView {
    override var acceptsFirstResponder: Bool { true }
}
