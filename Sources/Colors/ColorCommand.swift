import AppKit
import Canvas
import Palette
import SlashCommands

/// `/color`'s rows: the named colors, each a chip in its color, and what is typed as a hex value.
@MainActor
enum ColorCommandRows {
    /// The row of `None`: no name or value reads as an empty text.
    static let noneID = ""
    /// The row of Edit Colors…: no name has a line break, so it is none's.
    static let editID = "\n"
    /// The row of Formula…, likewise.
    static let formulaID = "\t"

    /// A color's chip: its line color, following the appearance it's drawn in.
    static func chip(_ swatch: Swatch) -> NSColor { NSColor(swatch.solid) }
    /// What reads on its chip: white on most, black on a yellow.
    static func chipInk(_ swatch: Swatch) -> NSColor { NSColor(swatch.onSolid) }

    /// The built-in colors in one group, the file's in the next, then `None` while any of the shapes has
    /// a color of its own (taking it away from those that have one, and leaving the rest), then Edit
    /// Colors…. For one shape these are the rows its text lists.
    static func rows(for owners: [ShapeID], in editor: CanvasEditor) -> [SlashChoice] {
        guard let book = editor.colors else { return [] }
        var rows = book.names.map { named in
            SlashChoice(named.name, title: named.name, group: named.isBuiltIn ? 0 : 1, chip: chip(named.swatch), chipInk: chipInk(named.swatch))
        }
        if owners.contains(where: { editor.document[$0]?.ownColor != nil }) {
            rows.append(SlashChoice(noneID, title: ColorsStyle.none, group: 2))
        }
        if owners.count == 1, let only = owners.first, editor.canWriteColorFormula(of: only) {
            rows.append(SlashChoice(formulaID, title: ColorsStyle.formula, group: 3))
        }
        rows.append(SlashChoice(editID, title: ColorsStyle.editColors, group: 4))
        return rows
    }

    /// For text that reads as a hex value, a row titled with the value as it is stored.
    static func valueRow(typed: String, in editor: CanvasEditor) -> SlashChoice? {
        guard case .value(let value)? = ShapeColor(typed), let book = editor.colors,
              let swatch = book.swatch(for: .value(value)) else { return nil }
        let text = ShapeColor.value(value).text
        return SlashChoice(text, title: text, chip: chip(swatch), chipInk: chipInk(swatch))
    }
}

/// `/color`, on the kinds that have colors (`scope`): a list of the named colors, each row a chip in
/// its color, and a typed hex value as a row of its own. `None` is in the list while any of the shapes
/// it acts on has a color of its own. Edit Colors… is its last row, opening the list of the file's
/// colors. A pick runs at once ("Change Color"), on every shape the command acts on together, in one
/// step: a text's line is one shape, a selection's the selected shapes that have colors (a shape of a
/// kind with none isn't among them: the list says "2 of 3"). A read-only shape is offered nothing.
@MainActor
func registerColorCommand(into scope: inout ScopedRegistrar) {
    scope.slashCommands {
        SlashCommand.together("color", argument: ColorsStyle.colorArgument,
                              choices: { owners, editor in ColorCommandRows.rows(for: owners, in: editor) },
                              otherwise: { typed, _, editor in ColorCommandRows.valueRow(typed: typed, in: editor) },
                              step: ColorsStyle.changeColor) { owners, choice, editor in
            if choice.id == ColorCommandRows.editID {
                ColorListPanel.show(for: editor)
            } else if choice.id == ColorCommandRows.formulaID {
                if let only = owners.first { editor.writeColorFormula(of: only) }
            } else {
                editor.setColor(ShapeColor(choice.id), of: owners)
            }
        }
    }
}
