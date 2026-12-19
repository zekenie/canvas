---
paths:
  - "Sources/Canvas/Plugins/Kits.swift"
  - "Sources/Canvas/Editor/CanvasEditor+Kits.swift"
  - "Tests/CanvasTests/KitTests.swift"
  - "Tests/CanvasTesting/Kits.swift"
  - "Tests/CanvasUITests/KitWindowTests.swift"
  - "Tests/CompositionTests/KitsShippedTests.swift"
  - "Tests/KeyboardTests/KitKeyTests.swift"
  - "Tests/SlashCommandsTests/KitTests.swift"
  - "Tests/ContextMenusTests/KitTests.swift"
  - "Tests/SelectionTests/KitTests.swift"
  - "Tests/ClipboardTests/PasteReaderTests.swift"
---

# Kits

A kit is a named set of the plugins the app ships, which a file turns on or off as one (File ▸ Kits ▸ Engineering): joining a kit, the points a kit switches and how they're read, the file value that says which kits are on, File ▸ Kits and an off kit's items in the menu bar, the toolbar's buttons and Insert's submenu for a kit; the kits that ship (Engineering, [engineering](engineering.md)).

Related: [plugins and kinds](plugins-and-kinds.md), [properties and schemas](properties-and-schemas.md), [editor](editor.md), [host slots](host-slots.md), [keyboard](keyboard.md), [slash commands](slash-commands.md), [context menus](context-menus.md), [selection](selection.md), [clipboard](clipboard.md), [boards on disk](boards-on-disk.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Kits](../../docs/plugin-system.md#kits). The design and what the owner decided are the doc "Kits" (https://claude.ai/artifact/8g1EBrRC3bMKUdGkAfL1pc).

Details: [docs/topics/kits.md](../../docs/topics/kits.md), 15k characters. Search it for the names you're changing (`grep -n KitSwitched docs/topics/kits.md`); don't read it whole.

## Don't break

- The registry refuses a plugin that joins two kits or one twice, two kit types of one id, and two kits of one title (`KitMemberships.check`).
- `isOn(_ kit:)`, `isOn(K.self)` and `isOn(plugin:)` (true for a plugin in no kit) read the switch.
- The core knows what a kit is and never which kits exist (`KitSwitched`).
- The registry's `contributions(to:)` still holds every contribution, a kit's too: a point's own `check`, a report and anything about every plugin read it there.

## Sections

[Architecture](../../docs/topics/kits.md#architecture) · [Testing](../../docs/topics/kits.md#testing)
