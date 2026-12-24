import Canvas
import CanvasTesting
import Colors
import CoreGraphics
import Foundation
import Palette
import TestKit
import Titles
import Types

// A kind whose shapes are always types (`isAlwaysType(color:)`): each is one from when it's made, its own props saying its schema, in the
// kind's color until it has one of its own; nothing makes it a type or takes that back.

/// A deed: the names it holds are its schema's fields. No words, and no tool but its own.
private struct Deed: BoxShapeProps {
    static let kind: ShapeKind = "deed"
    static let properties = Properties<Deed> {
        Property("frame", \.frame).required()
        Property("names", \.names)
    }
    var frame = CGRect(x: 0, y: 0, width: 200, height: 80)
    var names: [String] = []
}

@MainActor private struct DeedDefinition {}

extension DeedDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Deed>, in context: RenderContext) {}
}

private struct DeedsPlugin: CanvasPlugin {
    var id: PluginID { "deeds" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(DeedDefinition()) { deed in
            deed.tool(label: "Deed", systemImage: "scroll", placing: deed.placement(size: CGSize(width: 200, height: 80)) { Deed() })
            deed.title()
            deed.keepsPropsInStep { before, record, _ in
                guard let names = record.typed(as: Deed.self)?.props.names, before == nil || before?.typed(as: Deed.self)?.props.names != names else { return }
                let fields = names.map { "\"\($0)\": {\"type\": \"string\"}" }.joined(separator: ", ")
                record[TypeSchemaProperty.self] = SchemaText("{\"type\": \"object\", \"properties\": {\(fields)}}")
            }
            deed.isAlwaysType(color: BuiltInColors.blue.color)
            deed.buildsOnTypes()
        }
    }
}

@MainActor private func deedEditor() throws -> CanvasEditor { try typeEditor(more: [ColorsPlugin(), DeedsPlugin()]) }

extension CanvasEditor {
    @MainActor fileprivate func addDeed(_ title: String?, _ names: [String] = [], at origin: CGPoint = .zero) -> ShapeID {
        var record = ShapeRecord(Deed(frame: CGRect(origin: origin, size: CGSize(width: 200, height: 80)), names: names))
        if let title { record[TitleProperty.self] = title }
        transact("Add") { $0.insert(AnyShapeRecord(record)) }
        return record.id
    }
}

@MainActor let alwaysTypeTests = Suite("A kind that is always a type", [
    test("it holds a schema from when it is made, with no typeWords, and the file has it as a type by its name") {
        let editor = try deedEditor()
        let id = editor.addDeed("Lease", ["tenant"])
        expect(editor.registry.isAlwaysType(Deed.kind) && !editor.registry.isAlwaysType(Memo.kind))
        expect(editor.registry.canBeType(Deed.kind) && editor.registry.isTypeable(Deed.kind), "a type, and may be built on others")
        expect(!editor.registry.properties(for: Deed.kind).contains(FieldValuesProperty.key), "with no values of its own")
        expect(editor.registry.report.contains("always a type → deed"), editor.registry.report)
        let types = try require(editor.types)
        expectEqual(types.types(named: "Lease"), [id])
        editor.transact("Name") { $0.update(id, as: Deed.self) { $0.props.names.append("rent") } }
        expect(editor.document[id]?[TypeSchemaProperty.self]?.text.contains("rent") == true, "its props written, its schema with them")
        let note = editor.addInstance("12 Elm St", of: [id])
        expectEqual(types.types(named: "Lease"), [id])
        expectEqual(editor.document[note]?[IsAProperty.self]?.map(\.shape), [id], "a note may be one")
    },
    test("it is in its kind's color until it has one of its own, and so is what is one of it") {
        let editor = try deedEditor()
        let id = editor.addDeed("Lease"), other = editor.addDeed("Loan", at: CGPoint(x: 0, y: 200))
        let types = try require(editor.types), blue = try require(TypeColors.look(in: BuiltInColors.blue.color))
        expect(!types.hasOwnColor(id))
        expectEqual(types.look(of: id).swatch, blue.swatch)
        expectEqual(types.look(of: other).swatch, blue.swatch, "every one of them, where a memo's is its id's")
        expectEqual(types.color(inheritedBy: editor.addInstance("12 Elm St", of: [id])), BuiltInColors.blue.color)
    },
    test("Remove Type leaves it a type and takes the memo's beside it, and nothing says it is one again") {
        let editor = try deedEditor()
        let id = editor.addDeed("Lease"), memo = editor.addType(TypeSchemaProperty.starter, title: "Person", at: CGPoint(x: 400, y: 0))
        editor.removeTypes([id, memo])
        expect(editor.document[id]?[TypeSchemaProperty.self] != nil)
        expectEqual(editor.document[memo]?[TypeSchemaProperty.self], nil)
        expect(!editor.accessibleDescription(of: try require(editor.document[id])).label.contains("Type"), "VoiceOver hears what it is, once")
    },
    test("New Type makes one where it is asked for by its kind, and a memo where none is") {
        let editor = try deedEditor()
        let owner = editor.addInstance("12 Elm St", of: [])
        let deed = try require(editor.newType(named: "Lease", of: Deed.kind, besides: [owner], givingType: false, editing: false))
        expectEqual(editor.document[deed]?.kind, Deed.kind)
        expectEqual(editor.document[deed]?[TitleProperty.self], "Lease")
        expect(editor.document[deed]?[TypeSchemaProperty.self] != nil)
        let memo = try require(editor.newType(named: "Person", besides: [owner], givingType: false, editing: false))
        expectEqual(editor.document[memo]?.kind, Memo.kind)
    },
])
