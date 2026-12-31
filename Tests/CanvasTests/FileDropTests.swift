import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import TestKit

// Files dragged onto the canvas (`registrar.fileDrop`): what a plugin offers, what lights, and the one step it does.

/// Takes `.md` files: onto a box, into it (it grows a box inside); elsewhere, a box each where they're let go.
private struct TakesFiles: CanvasPlugin {
    var kit: (any Kit.Type)?
    var id: PluginID { "takes-files" }
    func register(into r: inout PluginRegistrar) {
        if let kit { r.join(kit) }
        r.fileDrop { editor, files, point in
            guard files.allSatisfy({ $0.pathExtension == "md" }) else { return nil }
            let under = editor.document.shapes.last { $0.box?.contains(point) == true }?.id
            return FileDrop("Add \(files.count)", step: "Add Files", shape: under) { editor in
                for (index, _) in files.enumerated() {
                    editor.transact { $0.insert(ShapeRecord(id: ShapeID(), Box(CGRect(x: point.x + CGFloat(index) * 20, y: point.y, width: 10, height: 10)))) }
                }
            }
        }
    }
}

private let notes = [URL(fileURLWithPath: "/tmp/a.md"), URL(fileURLWithPath: "/tmp/b.md")]

@MainActor private func harness(kit: (any Kit.Type)? = nil, _ more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let h = try EditorHarness(plugins: [FixturesPlugin(), TakesFiles(kit: kit)] + more)
    h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    return h
}

@MainActor let fileDropTests = Suite("Files dragged in", [
    test("files hovering light what would take them, and leaving or a refusal lets it go dark") {
        let h = try harness()
        let id = h.add(Box(CGRect(x: 100, y: 100, width: 100, height: 100)))
        expect(h.editor.filesDragged(notes, to: CGPoint(x: 150, y: 150)))
        expectEqual(h.editor.hintedShapeID, id)
        expect(h.editor.filesDragged(notes, to: CGPoint(x: 400, y: 400)))
        expectEqual(h.editor.hintedShapeID, nil)
        h.editor.filesDragged(notes, to: CGPoint(x: 150, y: 150))
        expect(!h.editor.filesDragged([URL(fileURLWithPath: "/tmp/a.png")], to: CGPoint(x: 150, y: 150)))
        expectEqual(h.editor.hintedShapeID, nil)
        h.editor.filesDragged(notes, to: CGPoint(x: 150, y: 150))
        h.editor.filesDragEnded()
        expectEqual(h.editor.hintedShapeID, nil)
    },
    test("letting them go does it as one step, under the offer's name") {
        let h = try harness()
        expect(h.editor.dropFiles(notes, at: CGPoint(x: 300, y: 200)))
        expectEqual(h.editor.document.shapes.count, 2)
        expectEqual(h.editor.undoHistory.undoName, "Add Files")
        h.editor.undo()
        expectEqual(h.editor.document.shapes.count, 0)
        expect(!h.editor.canUndo)
    },
    test("a read-only shape takes nothing") {
        let h = try harness([FreezingPlugin()])
        let id = h.add(Box(CGRect(x: 100, y: 100, width: 100, height: 100)))
        h.editor.freeze([id])
        expect(!h.editor.filesDragged(notes, to: CGPoint(x: 150, y: 150)))
        expectEqual(h.editor.hintedShapeID, nil)
        expect(!h.editor.dropFiles(notes, at: CGPoint(x: 150, y: 150)))
        expectEqual(h.editor.document.shapes.count, 1)
    },
    test("onto a new shape left empty, which ends as it's let go: asked again, it goes on the board") {
        let slips = Contributor(id: "slips") { r in r.shape(SlipDefinition()) }
        let into = Contributor(id: "into-slips") { r in
            r.fileDrop { editor, _, point in
                let slip = editor.document.shapes.last { $0.kind == Slip.kind && $0.box?.contains(point) == true }?.id
                return FileDrop("Add", step: "Add Files", shape: slip) { editor in
                    if let slip {
                        editor.transact { $0.moveBox(slip, to: .zero) }
                    } else {
                        editor.add(Box(CGRect(origin: point, size: CGSize(width: 10, height: 10))))
                    }
                }
            }
        }
        let h = try EditorHarness(plugins: [slips, into, FixturesPlugin()])
        h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
        let slip = h.add(Slip(CGRect(x: 100, y: 100, width: 100, height: 60)))
        expect(h.editor.beginEditing(slip))
        h.editor.filesDragged(notes, to: CGPoint(x: 150, y: 120))
        expectEqual(h.editor.hintedShapeID, slip)
        expect(h.editor.dropFiles(notes, at: CGPoint(x: 150, y: 120)))
        expectEqual(h.editor.document[slip], nil)
        expectEqual(h.editor.document.shapes.map(\.kind), [Box.kind])
    },
    test("a kit's way is gone while the kit is off") {
        let h = try harness(kit: Workshop.self)
        expect(!h.editor.filesDragged(notes, to: CGPoint(x: 300, y: 200)))
        h.editor.turn(Workshop.self, on: true)
        expect(h.editor.filesDragged(notes, to: CGPoint(x: 300, y: 200)))
    },
    test("the words are drawn by the pointer while the files hover, and not after") {
        let h = try harness()
        let size = CGSize(width: 800, height: 600)
        @MainActor func pixels() throws -> Data {
            let context = try require(CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            h.editor.draw(in: context, bounds: CGRect(origin: .zero, size: size), dirtyRect: CGRect(origin: .zero, size: size))
            return try require(context.makeImage()?.dataProvider?.data) as Data
        }
        let bare = try pixels()
        h.editor.filesDragged(notes, to: CGPoint(x: 300, y: 200))
        expect(try pixels() != bare)
        h.editor.filesDragEnded()
        expect(try pixels() == bare)
    },
])
