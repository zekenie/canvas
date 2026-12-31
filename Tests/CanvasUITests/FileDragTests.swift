import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Geometry
import TestKit

// A drag from the Finder over the canvas view (`CanvasView`): the files read off the drag's pasteboard, which is a
// private one here, and handed to the editor.

/// Takes anything, a box where it's let go.
private struct TakesAnything: CanvasPlugin {
    var id: PluginID { "takes-anything" }
    func register(into r: inout PluginRegistrar) {
        r.fileDrop { _, files, point in
            FileDrop("Add", step: "Add Files") { editor in
                for _ in files { editor.add(Box(CGRect(origin: point, size: CGSize(width: 10, height: 10)))) }
            }
        }
    }
}

/// Takes anything as a card, its text being typed.
private struct TakesAsCard: CanvasPlugin {
    var id: PluginID { "takes-as-card" }
    func register(into r: inout PluginRegistrar) {
        r.fileDrop { _, _, point in
            FileDrop("Add", step: "Add Card") { editor in editor.beginEditing(editor.add(Card(CGRect(origin: point, size: CGSize(width: 100, height: 60))))) }
        }
    }
}

/// A drag as AppKit hands one to a destination, as far as the canvas reads it.
private final class FilesDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("FileDragTests-\(UUID().uuidString)"))
    var draggingLocation: NSPoint
    let draggingSequenceNumber = 1
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    init(at point: NSPoint) {
        draggingLocation = point
        super.init()
    }

    func slideDraggedImage(to _: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options _: NSDraggingItemEnumerationOptions, for _: NSView?, classes _: [AnyClass],
                                searchOptions _: [NSPasteboard.ReadingOptionKey: Any],
                                using _: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}

@MainActor let fileDragTests = Suite("Files dragged onto the view", [
    test("the view takes file drags, and lets go of them where they're dropped") {
        let fixture = try BoardWindowFixture(plugins: [TakesAnything()])
        let canvas = fixture.canvas, editor = fixture.h.editor
        expect(canvas.registeredDraggedTypes.contains(.fileURL))
        let drag = FilesDrag(at: canvas.convert(CGPoint(x: 100, y: 50), to: nil))
        drag.draggingPasteboard.clearContents()
        drag.draggingPasteboard.writeObjects([URL(fileURLWithPath: "/tmp/a.md") as NSURL])
        defer { drag.draggingPasteboard.releaseGlobally() }
        fixture.window.makeFirstResponder(fixture.text)
        expectEqual(canvas.draggingEntered(drag), .copy)
        expect(canvas.performDragOperation(drag))
        expectEqual(editor.document.shapes.first?.box?.origin, editor.camera.toWorld(CGPoint(x: 100, y: 50)))
        expect(fixture.window.firstResponder === canvas, "the keyboard comes to it, for Undo")
    },
    test("a drop that begins editing what it made keeps the keyboard there") {
        let fixture = try BoardWindowFixture(plugins: [CardsPlugin(), TakesAsCard()])
        let canvas = fixture.canvas, editor = fixture.h.editor
        let drag = FilesDrag(at: canvas.convert(CGPoint(x: 100, y: 50), to: nil))
        drag.draggingPasteboard.clearContents()
        drag.draggingPasteboard.writeObjects([URL(fileURLWithPath: "/tmp/a.md") as NSURL])
        defer { drag.draggingPasteboard.releaseGlobally() }
        expectEqual(canvas.draggingEntered(drag), .copy)
        expect(canvas.performDragOperation(drag))
        expect(editor.editingShapeID != nil)
        canvas.layoutSubtreeIfNeeded()
        expect((fixture.window.firstResponder as? NSView).map { $0 !== canvas && $0.isDescendant(of: canvas) } == true)
    },
])
