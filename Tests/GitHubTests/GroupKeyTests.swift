import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import DetailPanel
import GitHub
import Selection
import SwiftUI
import TestKit

// A group's chip and its panel's row with keys alone, in a window.

/// The canvas and the panel over a board with a group that's missing one, the hub having read what it asks.
@MainActor
private struct Bench {
    let desk = GroupDesk()
    let editor: CanvasEditor
    let group = ShapeID()
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
    let canvas: CanvasView
    let hosting: NSView

    init() throws {
        desk.there(desk.asked("acme/shop#1"))
        desk.plate(asked: ["acme/shop#1"])
        // What GitHub says is in before the window's board is made, which reads the same hub.
        let first = try desk.open()
        first.group("reviews for zed")
        desk.pass()

        let file = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: group, Corral(CGRect(x: 100, y: 100, width: 420, height: 300))))]))
        editor = try CanvasEditor(registry: Registry(plugins: desk.plugins()), file: file, scheduler: TaskScheduler())
        let group = group
        editor.transact { $0.update(group) { $0[GroupAsks.self] = GroupQuestion("reviews for zed") } }
        editor.undoHistory.seal()
        window.isReleasedWhenClosed = false
        canvas = CanvasView(editor: editor)
        canvas.frame = CGRect(x: 0, y: 0, width: 1000 - DetailStyle.idealWidth, height: 600)
        let canvas = canvas, window = window
        hosting = NSHostingView(rootView: DetailPanelView(editor: editor, onExit: { [weak window, weak canvas] in
            if let canvas { window?.makeFirstResponder(canvas) }
        }))
        hosting.frame = CGRect(x: 1000 - DetailStyle.idealWidth, y: 0, width: DetailStyle.idealWidth, height: 600)
        let root = NSView(frame: CGRect(x: 0, y: 0, width: 1000, height: 600))
        root.addSubview(canvas)
        root.addSubview(hosting)
        window.contentView = root
        window.makeFirstResponder(canvas)
        window.settle()
    }

    func walk() -> KeyWalk {
        let window = window, editor = editor, group = group, canvas = canvas
        return KeyWalk(window, editor: editor, readers: [.canvas(canvas, selection: { editor.selectedShapeIDs.map { $0 == group ? "group" : "card" } },
                                                                 part: { editor.focusedPart?.title },
                                                                 frame: {
                                                                     guard let rect = editor.focusedPart?.rect ?? editor.selectionBounds else { return nil }
                                                                     return editor.shownFrame(ofWorld: rect, in: canvas)
                                                                 })], settle: .runLoop)
    }

    var added: [String?] { editor.document.shapes.compactMap { $0.typed(as: PullRequestCard.self)?.props.pull?.text } }
}

@MainActor let groupKeyTests = Suite("A group's chip and row with keys alone", [
    test("Tab to the group, ⌥Tab to its chip, named for what it does, and Return or Space adds what's missing") {
        for key in [Chord.return, .space] {
            let b = try Bench()
            defer { b.window.close() }
            let walk = b.walk()
            walk.press(.tab)
            expectEqual(walk.focus.id, "canvas/group")
            walk.go("canvas/group/Add 1 from GitHub", by: .optionTab)
            expectEqual(walk.focus.id, "canvas/group/Add 1 from GitHub")
            walk.press(key)
            expectEqual(b.added, ["acme/shop#1"])
            expectEqual(b.editor.undoHistory.undoName, "Add from GitHub")
            expect(b.window.firstResponder === b.canvas, "the canvas keeps the keyboard")
            b.editor.undo()
            expectEqual(b.added, [])
        }
    },
    test("its panel says what it asks, and Clear, reached with Tab and pressed with Space, stops it asking in one step") {
        let b = try Bench()
        defer { b.window.close() }
        b.editor.selectedShapeIDs = [b.group]
        b.window.settle()
        expect(b.hosting.controls(.staticText).contains { ($0.label ?? $0.title) == "Reviews for zed" })
        let button = try require(b.hosting.controls(.button).first { $0.label == "Stop asking GitHub" })
        expect(button.isEnabled)
        let question = { b.editor.file.record(b.group)?[GroupAsks.self]?.text }
        // Tab stops at buttons only where macOS's Keyboard navigation is on.
        if NSApplication.shared.isFullKeyboardAccessEnabled {
            let walk = b.walk()
            b.window.selectKeyView(following: b.canvas)
            walk.go("window/Stop asking GitHub")
            walk.press(.space)
        } else {
            button.press()
        }
        b.window.settle()
        expectEqual(question(), nil)
        expectEqual(b.editor.undoHistory.undoName, "Stop Asking GitHub")
        b.editor.undo()
        expectEqual(question(), "reviews for zed")
        b.editor.redo()
        expectEqual(question(), nil)
    },
])
