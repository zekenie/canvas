@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Draw
import Drawings
import Foundation
import TestKit

// Whether one shape is as its drawing left it (`editor.drawing(of:)`, Drawings'), over fixtures and the shipped keeper.

/// Tiles named by their labels, which is all a script here needs.
@MainActor private let names = Contributor(id: "names") { registrar in
    registrar.drawNames(name: { record, _ in record.typed(as: Tile.self).flatMap { $0.props.label.isEmpty ? nil : $0.props.label } },
                        namingProperty: { kind, _ in kind == Tile.kind ? "label" : nil },
                        isDerived: { _, _ in false },
                        fold: { $0.isEmpty ? nil : $0 })
}

@MainActor private func shape(_ label: String, in editor: CanvasEditor) -> AnyShapeRecord? {
    editor.document.shapes.first { $0.typed(as: Tile.self)?.props.label == label }
}

@MainActor private func drawnEditor() throws -> CanvasEditor {
    let editor = CanvasEditor(registry: try Registry(plugins: [DrawPlugin(), DrawingsPlugin(), FixturesPlugin(), TilesPlugin(), names]))
    editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    _ = try draw(script: "tile \"One\"\ntile \"Two\" right of \"One\"", dryRun: false, reveal: false, program: "canvas", drawing: "Plan", in: editor)
    return editor
}

@MainActor let shapeDrawingTests = Suite("Whether a shape is as its drawing left it", [
    test("a shape a drawing made is as drawn, with that drawing's name and record; one moved says how") {
        let editor = try drawnEditor()
        let one = try require(shape("One", in: editor))
        let drawn = try require(editor.drawing(of: one.id))
        expectEqual(drawn.name, "Plan")
        expectEqual(drawn.record.shapes.count, 2)
        expect(drawn.isAsDrawn)
        editor.transact("Move") { $0.update(one.id, as: Tile.self) { $0.frame.origin.x += 300 } }
        expectEqual(editor.drawing(of: one.id)?.changes, ["moved"])
        expectEqual(editor.drawing(of: one.id)?.isAsDrawn, false)
        expectEqual(editor.drawing(of: try require(shape("Two", in: editor)).id)?.isAsDrawn, true)
    },
    test("a person's shape, a copy of a drawn one and a shape that is gone are no drawing's") {
        let editor = try drawnEditor()
        let one = try require(shape("One", in: editor))
        let copy = one.copy(as: ShapeID())
        editor.transact("Duplicate") { $0.insert(copy) }
        _ = try draw(script: "tile \"Three\"", dryRun: false, reveal: false, program: "canvas", in: editor)
        expectEqual(editor.drawing(of: copy.id), nil)
        expectEqual(editor.drawing(of: try require(shape("Three", in: editor)).id), nil)
        editor.transact("Delete") { $0.delete([one.id]) }
        expectEqual(editor.drawing(of: one.id), nil)
    },
    test("of two drawings that wrote it, it is as drawn while it is as either left it") {
        let editor = try drawnEditor()
        _ = try draw(script: "tile \"One\" size: 300x200", dryRun: false, reveal: false, program: "canvas", drawing: "Second", in: editor)
        let one = try require(shape("One", in: editor))
        expectEqual(editor.drawing(of: one.id)?.name, "Second")
        expectEqual(editor.drawing(of: one.id)?.isAsDrawn, true)
    },
])
