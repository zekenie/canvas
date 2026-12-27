import AppKit
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import Geometry
import TestKit

/// The probe tool's log, and on a double-click it begins editing the shape under the press, as the
/// select tool does.
final class EditingProbeTool {
    let log: PointerLog
    init(log: PointerLog) { self.log = log }
}

extension EditingProbeTool: Tool {
    func pointerDown(_ pointer: Pointer, in editor: CanvasEditor) {
        log.events.append("down")
        if pointer.clickCount == 2, let id = editor.shape(at: pointer.world) { _ = editor.beginEditing(id) }
    }
    func pointerMoved(_ pointer: Pointer, in editor: CanvasEditor) { log.events.append("moved") }
    func pointerExited(in editor: CanvasEditor) { log.events.append("exited") }
}

/// Puts a view over the canvas's top middle, as the host puts the path there: 200 points wide, 60
/// tall, from x 300. The canvas fills the window.
@MainActor func cover(_ canvas: CanvasView) throws {
    let window = try require(canvas.window)
    let container = NSView(frame: window.contentLayoutRect)
    canvas.frame = container.bounds
    let cover = NSView(frame: CGRect(x: 300, y: container.bounds.height - 60, width: 200, height: 60))
    container.addSubview(canvas)
    container.addSubview(cover)
    window.contentView = container
}

/// A canvas 800 × 600 in an unshown window, a 200 × 100 card at (100, 100) on it, and the probe
/// tool, which logs what it hears.
@MainActor func cardCanvas() throws -> (h: EditorHarness, canvas: CanvasView, card: ShapeID, log: PointerLog) {
    let log = PointerLog()
    let h = try EditorHarness(plugins: [FixturesPlugin(), CardsPlugin(), Contributor(id: "probe") {
        $0.tool(ToolDescriptor(id: .probe, label: "Probe", systemImage: "circle")) { _ in EditingProbeTool(log: log) }
        $0.defaultTool(.probe)
    }])
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
    let canvas = CanvasView(editor: h.editor)
    window.contentView = canvas
    let card = h.add(Card(CGRect(x: 100, y: 100, width: 200, height: 100)))
    return (h, canvas, card, log)
}

/// A window that says whether it has the keys, as an unshown one never does.
final class KeyedWindow: NSWindow {
    var hasKeys = true
    override var isKeyWindow: Bool { hasKeys }
}

/// A modifier change in a window: the keys held now, ⌥ by default.
@MainActor func flags(_ modifiers: NSEvent.ModifierFlags = .option, in window: NSWindow) throws -> NSEvent {
    try require(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: modifiers, timestamp: 1, windowNumber: window.windowNumber,
                                 context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 58))
}

// Where the pointer is over a view the canvas hosts, it isn't over the canvas.
@MainActor let pointerTests = Suite("Pointer", [
    test("the keys held anywhere in the canvas's window reach the editor, with a field holding the keyboard too; another window's don't, and none are held once it stops being key") {
        let (h, canvas, _, _) = try cardCanvas()
        let window = try require(canvas.window)
        let container = NSView(frame: window.contentLayoutRect)
        canvas.frame = container.bounds
        let field = NSTextField(frame: CGRect(x: 10, y: 10, width: 120, height: 22))
        container.addSubview(canvas)
        container.addSubview(field)
        window.contentView = container
        window.makeFirstResponder(field)
        expect(window.firstResponder !== canvas, "the field's editor has the keyboard: the canvas's own flagsChanged hears nothing")
        // The window's monitor, as the app runs it.
        NSApp.sendEvent(try flags([.control, .option], in: window))
        expectEqual(h.editor.modifiersHeld, [.control, .option])
        canvas.modifiersChangedInWindow(try flags([], in: window))
        expectEqual(h.editor.modifiersHeld, [])
        // Another window's change is that window's.
        let other = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        canvas.modifiersChangedInWindow(try flags(in: other))
        expectEqual(h.editor.modifiersHeld, [])
        // The canvas's own, and the window resigning key.
        canvas.flagsChanged(with: try flags(in: window))
        expectEqual(h.editor.modifiersHeld, .option)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        expectEqual(h.editor.modifiersHeld, [])
        // Gone from the window, the canvas watches nothing.
        window.contentView = NSView()
        NSApp.sendEvent(try flags(in: window))
        expectEqual(h.editor.modifiersHeld, [])
    },
    test("the canvas is on screen while its window says any of it can be seen, asked each time: one never shown, or opened behind others, isn't, though nothing was told") {
        let hearer = ScreenHearer()
        let h = try EditorHarness(plugins: [Contributor(id: "screen") { r in r.service { _ in hearer } }])
        expect(h.editor.isOnScreen, "with no view it is taken to be")
        let canvas = CanvasView(editor: h.editor)
        expect(!h.editor.isOnScreen, "in no window")
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = canvas
        expect(!h.editor.isOnScreen, "none of an unshown window can be seen")
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        expectEqual(hearer.heard, 1)
        window.contentView = NSView()
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        expectEqual(hearer.heard, 1, "and it stops listening once it has left the window")
    },
    test("the person is typing while a text of the window with the keys takes what they type: a field's, or the shape's being edited") {
        let h = try EditorHarness(plugins: [FixturesPlugin(), CardsPlugin()])
        let card = h.add(Card(CGRect(x: 100, y: 100, width: 200, height: 100)))
        expect(!h.editor.isTyping)
        expect(h.editor.beginEditing(card))
        expect(h.editor.isTyping, "with no view, a shape being edited says so")
        h.editor.endEditing()
        let window = KeyedWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        let content = NSView(frame: window.contentLayoutRect), canvas = CanvasView(editor: h.editor), field = NSTextField(string: "")
        content.addSubview(canvas)
        content.addSubview(field)
        window.contentView = content
        window.makeFirstResponder(canvas)
        expect(!h.editor.isTyping)
        window.makeFirstResponder(field)
        expect(h.editor.isTyping, "a panel's field")
        window.hasKeys = false
        expect(!h.editor.isTyping, "another app has the keys")
        window.hasKeys = true
        window.makeFirstResponder(canvas)
        expect(h.editor.beginEditing(card))
        expect(h.editor.isTyping)
        window.hasKeys = false
        expect(!h.editor.isTyping)
    },
    test("over the editing view the pointer is off the canvas: the tool hears it leave, once, and move again back on the canvas") {
        let (h, canvas, card, log) = try cardCanvas()
        expect(h.editor.beginEditing(card))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 50, y: 50), in: canvas))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 200, y: 150), in: canvas, time: 1.1))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 210, y: 150), in: canvas, time: 1.2))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 50, y: 50), in: canvas, time: 1.3))
        expectEqual(log.events, ["moved", "exited", "moved"])
    },
    test("once editing ends, where the editing view was is the canvas again") {
        let (h, canvas, card, log) = try cardCanvas()
        expect(h.editor.beginEditing(card))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 200, y: 150), in: canvas))
        h.editor.endEditing()
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 210, y: 150), in: canvas, time: 1.1))
        expectEqual(log.events, ["exited", "moved"])
    },
    test("a press that began editing, released over the editing view, leaves the pointer there, off the canvas") {
        let (h, canvas, card, log) = try cardCanvas()
        canvas.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 200, y: 150), in: canvas, clicks: 2))
        expectEqual(h.editor.editingShapeID, card)
        canvas.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 200, y: 150), in: canvas, clicks: 2, time: 1.05))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 210, y: 150), in: canvas, time: 1.1))
        expectEqual(log.events, ["down", "moved", "exited"], "the release hovers what's there, then leaves; the move stays off")
    },
    test("under a view the host puts over the canvas (the path) the pointer is off the canvas: the tool hears it leave, once, and move again back on the canvas") {
        let (_, canvas, _, log) = try cardCanvas()
        try cover(canvas)
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 50, y: 30), in: canvas))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 400, y: 30), in: canvas, time: 1.1))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 410, y: 30), in: canvas, time: 1.2))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 400, y: 90), in: canvas, time: 1.3))
        expectEqual(log.events, ["moved", "exited", "moved"])
        canvas.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 400, y: 90), in: canvas, time: 1.4))
        canvas.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 400, y: 30), in: canvas, time: 1.5))
        expectEqual(log.events.suffix(3), ["down", "moved", "exited"], "a press released under it hovers what's there, then leaves: the pointer's off the canvas")
    },
    test("under a view over the canvas the cursor is the arrow, moved there or released there after a press; back on the canvas, the tool's") {
        let (_, canvas, _, _) = try cardCanvas()        // the probe's cursor is a tool's default, the crosshair
        try cover(canvas)
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 400, y: 90), in: canvas))
        NSCursor.crosshair.set()
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 400, y: 30), in: canvas, time: 1.1))
        expect(NSCursor.current === NSCursor.arrow, "moved under it")
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 400, y: 90), in: canvas, time: 1.2))
        expect(NSCursor.current === NSCursor.crosshair, "back on the canvas")
        canvas.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 400, y: 90), in: canvas, time: 1.3))
        canvas.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 400, y: 30), in: canvas, time: 1.4))
        expect(NSCursor.current === NSCursor.arrow, "released under it")
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 410, y: 30), in: canvas, time: 1.5))
        expect(NSCursor.current === NSCursor.arrow, "and moved on there")
    },
    test("a release on the canvas stays on it, and the editing view is where its shape is at any zoom") {
        let (h, canvas, card, log) = try cardCanvas()
        canvas.mouseDown(with: mouse(.leftMouseDown, at: CGPoint(x: 50, y: 50), in: canvas))
        canvas.mouseUp(with: mouse(.leftMouseUp, at: CGPoint(x: 50, y: 50), in: canvas, time: 1.05))
        h.editor.camera.setZoom(2, around: .zero)
        expect(h.editor.beginEditing(card))
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 350, y: 150), in: canvas, time: 1.1))    // (175, 75): above the card
        canvas.mouseMoved(with: mouse(.mouseMoved, at: CGPoint(x: 350, y: 250), in: canvas, time: 1.2))    // (175, 125): on it
        expectEqual(log.events, ["down", "moved", "moved", "exited"])
    },
])

/// How often the canvas said it came on screen or went off it.
@MainActor private final class ScreenHearer {
    var heard = 0
}

extension ScreenHearer: EditorService {
    func onScreenDidChange(in editor: CanvasEditor) { heard += 1 }
}
