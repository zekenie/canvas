---
paths:
  - "Sources/Colors/**"
  - "Tests/ColorsTests/**"
  - "Tests/CompositionTests/ColorsShippedTests.swift"
  - "Tests/CompositionTests/GalleryColors.swift"
  - "Tests/CompositionTests/Fixtures/added/color.v0.json"
  - "Tests/CompositionTests/Fixtures/file/**"
---

# Colors

Colors: the color a shape of a kind that opted in holds (`color`: a named color or a hex value), the color another plugin gives a shape that holds none (`InheritedColors`: a type's, to its notes), the built-in names and a file's own, the book that says what every color looks like (`editor.colors`), how a kind draws its color, where one is picked (the panel's row, `/color`, Color ▸), what `canvas draw` and `canvas query` say of it, and what each shipped kind does with its color.

Related: [palette](palette.md), [properties and schemas](properties-and-schemas.md), [detail panel](detail-panel.md), [slash commands](slash-commands.md), [context menus](context-menus.md), [validation](validation.md), [command line](command-line.md), [queries](queries.md), [types](types.md), [subboards](subboards.md), [frames](frames.md), [arrows](arrows.md), [plugins and kinds](plugins-and-kinds.md), [boards on disk](boards-on-disk.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Colors](../../docs/plugin-system.md#colors).

Details: [docs/topics/colors.md](../../docs/topics/colors.md), 30k characters. Search it for the names you're changing (`grep -n ColorRowModel docs/topics/colors.md`); don't read it whole.

## Don't break

- A list with a kind that opts in needs `ColorsPlugin` (the registry refuses a contribution whose owner isn't installed), and `ColorsPlugin` needs `SlashCommandsPlugin` and `ContextMenusPlugin`.
- Every write goes through `ColorRowModel.apply`; `ColorRowModel` has no view, so tests drive it.
- A kind draws the role that suits each part: `paper` for a note's sheet, `solid` for a line or a border, `surface` for what holds shapes, `ink` for text in the color.
- `onChange` is called when the file's colors change, for a plugin that keeps something made from a color.

## Sections

[Architecture](../../docs/topics/colors.md#architecture) · [A color that is a formula](../../docs/topics/colors.md#a-color-that-is-a-formula) · [Testing](../../docs/topics/colors.md#testing)
