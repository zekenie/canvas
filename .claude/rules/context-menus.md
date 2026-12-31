---
paths:
  - "Sources/ContextMenus/**"
  - "Tests/ContextMenusTests/**"
  - "Tests/CanvasTesting/Menus.swift"
  - "Sources/Constraints/ConstraintMenus.swift"
  - "Examples/**"
---

# Context menus

Context menus: a shape's items and groups, the canvas's items, New on empty space (every shape the toolbar makes, put down at the click), and what a right-click or a Control-click does.

Related: [selection](selection.md), [clipboard](clipboard.md), [locking](locking.md), [mentions](mentions.md), [boards](boards.md), [transform](transform.md), [slash commands](slash-commands.md), [colors](colors.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Context menus](../../docs/plugin-system.md#context-menus).

Details: [docs/topics/context-menus.md](../../docs/topics/context-menus.md), 21k characters. Search it for the names you're changing (`grep -n MenuItem docs/topics/context-menus.md`); don't read it whole.

## Don't break

- `when` leaves an item out (prefer it to `isEnabled`, which dims); nothing left, and the right-click does nothing.
- A menu over a part of a shape is the part's alone: `contextMenu(_:overPart:)`.
- `MenuItem`'s `perform` form takes `stepName:` for an item whose title only makes sense in its submenu.
- New's items are read off the tools (`editor.toolGroups`) and run each tool's Insert command at the click: never add one by hand for a kind.
- The core only lends `registrar.menuForSecondaryClick`, which ContextMenus claims (and `registrar.menuForSelection`); `CanvasView.menu(for:)` asks it.
- `CanvasView.menu(for:)` answers an event that is no mouse event (VoiceOver's Show Menu) with the selection's menu (`menuForSelection(omitting: [])`).

## Sections

[Architecture](../../docs/topics/context-menus.md#architecture) · [Testing](../../docs/topics/context-menus.md#testing)
