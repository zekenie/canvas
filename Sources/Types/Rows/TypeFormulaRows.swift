import Canvas
import Formulas

extension PluginID {
    public static let typeFormulaRows: PluginID = "type-formula-rows"
}

/// What a note's rows do for formulas: they stand where the values and the formulas of a type's note are, for whoever lights what an
/// answer read (`FormulaPlaces`), and are drawn again as answers land. A plugin value of its own, after Types and Formulas, so a list
/// without Formulas leaves it out.
public struct TypeFormulaRowsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .typeFormulaRows }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.forShapes(holding: IsAProperty.self) { typeable in
            // A note that is a type and one both is a type's: its formulas stand in the other scope, and its values nowhere.
            typeable.formulaPlaces { editor, record in record[TypeSchemaProperty.self] != nil ? [] : editor.rowBook?.places(of: record) ?? [] }
        }
        registrar.forShapes(holding: TypeSchemaProperty.self) { typeKinds in
            typeKinds.formulaPlaces { editor, record in record[TypeSchemaProperty.self] == nil ? [] : editor.rowBook?.places(of: record) ?? [] }
        }
        registrar.service { TypeFormulaRows(editor: $0) }
    }
}

/// Tells what draws values when answers land, the notes whose answers moved are drawn again and the numbers' way of writing is asked, and
/// when a formula is written over a type's row, which gives its field the room.
@MainActor
final class TypeFormulaRows {
    init(editor: CanvasEditor) {
        editor.formulas?.onChange { [weak editor] change in
            editor?.fieldNumbers?.answersDidLand(change)
            editor?.rowBook?.answersDidLand(change)
        }
        editor.formulaLight?.onWriting { [weak editor] shape in editor?.rowBook?.writingDidChange(on: shape) }
        editor.fieldNumbers?.onTurn { [weak editor] ids in editor?.rowBook?.numbersDidChange(for: ids) }
    }
}

extension TypeFormulaRows: EditorService {}
