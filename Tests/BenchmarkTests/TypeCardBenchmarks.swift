import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Engineering
import Foundation
import Geometry
import LanguageModels
import ShippedTesting
import TestKit
import Titles
import Types

// The engineering kit's types: a frame of a screenful of them, read whole, and a field's line committed, which writes the type's schema
// from its fields and has the file's types read it again, on a board where half the types name the one that changes.

extension Budget {
    /// What a commit of a field's line costs, its schema written and the file's types hearing it: a line's keystroke, since each Return is one.
    static let fieldCommit = pickerKeystroke * 2
}

@MainActor let typeCardBenchmarks = Suite("Type card benchmarks", [
    test("a screenful of types drawn, and a field changed in one that 250 others name, over a board of 10,000 shapes and 500 types of 12 fields") {
        let viewport = CGSize(width: 1200, height: 800)
        let context = try bitmapContext(viewport)
        for size in sizes {
            let registry = try ShippedPlugins.registry(model: ScriptedLanguageModel())
            let board = generatedBoard(shapes: size)
            let lines = "// What an order holds\nid uuid\ntotal number ≥ 0 = 0\nstate \"open\" | \"paid\" | \"sent\"\naddress object\n.city string\n.zip? string\ntags string[]\nextra? Record<string, unknown>\nof? Type0\nmade Date\nnote? string ≤ 80"
            var types: [AnyShapeRecord] = []
            for index in 0..<500 {
                var fields = FieldGrammar.read(lines: lines)
                if index == 0 || index > 250 { fields.removeAll { $0.name == "of" } }
                if let first = types.first?.id { for at in fields.indices where fields[at].name == "of" { fields[at].names = [TypeRef("Type0", shape: first)] } }
                var type = ShapeRecord(TypeCard(frame: CGRect(x: CGFloat(index % 25) * 320, y: 40_000 + CGFloat(index / 25) * 380, width: 300, height: 308), fields: fields))
                type[TitleProperty.self] = "Type\(index)"
                type[TypeSchemaProperty.self] = SchemaText(TypeCardSchema.written(fields, onto: nil).pretty)
                types.append(AnyShapeRecord(type))
            }
            let editor = CanvasEditor(registry: registry, file: CanvasFile(root: CanvasDocument(shapes: board.shapes + types)), scheduler: ManualScheduler())
            editor.viewportDidResize(to: viewport)
            editor.camera = Camera(origin: CGPoint(x: 0, y: 39_960), zoom: 1)
            draw(editor, into: context, size: viewport)
            let frame = median(runs: 11, onThread: true) {
                editor.camera.origin.x += 0.5
                draw(editor, into: context, size: viewport)
            }
            let changed = types[0].id
            var count = 0
            _ = editor.types?.name(of: changed)
            let commit = median(runs: 21, onThread: true) {
                count += 1
                editor.transact("Change Field") { $0.update(changed, as: TypeCard.self) { $0.props.fields[2].default = "\(count)" } }
                _ = editor.types?.name(of: changed)
            }
            expect(editor.document[changed]?[TypeSchemaProperty.self]?.text.contains("\(count)") == true, "its schema with it")
            report(String(format: "%6d shapes and 500 types: a frame of a screenful %5.1f ms (budget %.0f), a field changed %6.3f ms (budget %.0f)", size, frame, Budget.frame, commit, Budget.fieldCommit))
            if holdsToBudgets {
                expect(frame < Budget.frame, "a frame of a screenful of types took \(frame) ms")
                expect(commit < Budget.fieldCommit, "a field changed over \(size) shapes and 500 types took \(commit) ms")
            }
        }
    },
])
