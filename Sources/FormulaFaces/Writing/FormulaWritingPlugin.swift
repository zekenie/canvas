import Canvas
import ContextMenus
import Formulas
import Keyboard
import Mentions
import Selection
import SlashCommands
import Types

extension PluginID {
    public static let formulaWriting: PluginID = "formula-writing"
}

extension CanvasCommand {
    /// Shape ▸ Add Value (Add Field on a type): the line that gives the shape its next value, with `=` typed on it.
    public static let addValue: CanvasCommand = "addValue"
}

extension CanvasEditor {
    /// Writing a value, a formula or a name where it stands (`InPlaceWriting`); nil without `FormulaWritingPlugin`.
    public var inPlaceWriting: InPlaceWriting? { service(InPlaceWriting.self) }
}

/// The field a value, a formula or a name is written in, wherever it stands: it answers what the plugins that draw values hand to
/// `formulaLight.open`. Also the faint line that adds the next value, the presses on values of a shape, and the ways a shape with none is
/// given its first: `=`, Shape ▸ Add Value and `/value`. After `FormulasPlugin`, whose light it opens through, `TypesPlugin` and
/// `TypeFormulasPlugin`, whose writers it writes by, Selection, whose faces, buttons and parts it is reached by, and Keyboard, ContextMenus
/// and SlashCommands, whose key, menu and command it is.
public struct FormulaWritingPlugin: ListedPlugin {
    public init() {}

    public var id: PluginID { .formulaWriting }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.service { InPlaceWriting(editor: $0) }
        registrar.overlay(NewLineOverlay())
        registrar.overlay(PointingOverlay())
        registrar.outlines { $0.inPlaceWriting?.pointedOutlines ?? Outlines() }
        // Where a name can be written, the value the pointer is on is a spot, asked before those of resting on an answer.
        registrar.shapeSpots { editor, record, point in editor.inPlaceWriting?.pointSpot(on: record, at: point) }
        registrar.shapeFaces(at: { editor, record, point in editor.inPlaceWriting?.face(on: record, at: point) },
                             click: { face, editor in editor.inPlaceWriting?.click(face) })
        registrar.canvasButtons(at: { editor, point in editor.inPlaceWriting?.button(atViewPoint: point) },
                                click: { button, editor in editor.inPlaceWriting?.click(button) })
        registrar.shortcut(KeyChord("="), "Add Value", joining: [.addValue])
        registrar.command(.addValue, title: "Add Value", runs: .whenIdle,
                          menuTitle: { editor in
                              let types = editor.selectedShapeIDs.first.flatMap { editor.shape(inFile: $0) }?[TypeSchemaProperty.self] != nil
                              return types ? "Add Field" : "Add Value"
                          },
                          isEnabled: { subject in subject.editor.inPlaceWriting?.valueTarget(of: subject.shapes) != nil }) { subject in
            // From a key or the menu bar it starts a formula, as `=` does; from a context menu it is the line as it is.
            subject.editor.inPlaceWriting?.addValue(to: subject.shapes, typing: subject.point == nil ? "=" : nil)
        }
        registrar.forShapes(holding: FieldValuesProperty.self) { valued in
            valued.shapeParts { editor, record in editor.inPlaceWriting?.parts(of: record) ?? [] }
            // A type's own note holds fields, which its `add field` line and its words give it.
            valued.slashCommands {
                SlashCommand("value", argument: WritingWords.valueArgument, reach: .one,
                             when: { $0[TypeSchemaProperty.self] == nil }, accepts: { _ in true }, step: "Add Value") { id, arguments, editor in
                    editor.inPlaceWriting?.addValue(to: id, saying: MentionText(arguments).stored)
                }
                .otherWords("add-value", "formula")
            }
            valued.contextMenuForCanvas {
                MenuItem(command: .addValue, title: "Add Value", when: { subject in !(subject.editor.isTypeNote(subject.shapes.first)) })
                MenuItem(command: .addValue, title: "Add Field", when: { subject in subject.editor.isTypeNote(subject.shapes.first) })
            }
        }
    }
}

extension CanvasEditor {
    fileprivate func isTypeNote(_ shape: ShapeID?) -> Bool {
        shape.flatMap { self.shape(inFile: $0) }?[TypeSchemaProperty.self] != nil
    }
}
