---
paths:
  - "Sources/Keyboard/**"
  - "Tests/KeyboardTests/**"
  - "Sources/CanvasUI/BoardMenus.swift"
  - "Sources/CanvasUI/BoardWindowController.swift"
  - "Sources/CanvasUI/SwiftUIBridge.swift"
  - "Tests/CanvasUITests/ToolPickerTests.swift"
  - "Tests/CompositionTests/MenuRoutingTests.swift"
  - "Sources/CanvasUI/KeyboardShortcutsWindow.swift"
  - "Tests/CanvasUITests/KeyboardShortcutsTests.swift"
  - "Tests/CompositionTests/KeyboardShortcutsShippedTests.swift"
  - "Tests/CompositionTests/ShapeMenuShippedTests.swift"
  - "Tests/CompositionTests/ToolbarRenderTests.swift"
  - "Tests/CompositionTests/CopyAsImageShippedTests.swift"
  - "Tests/CanvasUITests/MenuBarTests.swift"
  - "Tests/CompositionTests/InsertBesideShippedTests.swift"
  - "Tests/CompositionTests/KeyboardCreationShippedTests.swift"
---

# Keyboard shortcuts

Keyboard: one shortcut per chord, who registers which, how a key reaches the canvas, AppKit's key bindings, the menu bar (made from the commands' declarations), and the Keyboard Shortcuts window, generated from what's registered.

Related: [selection](selection.md), [keyboard navigation](keyboard-navigation.md), [editor](editor.md), [undo](undo.md), [boards](boards.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Keyboard shortcuts](../../docs/plugin-system.md#keyboard-shortcuts).

Details: [docs/topics/keyboard.md](../../docs/topics/keyboard.md), 38k characters. Search it for the names you're changing (`grep -n MenuBar docs/topics/keyboard.md`); don't read it whole.

## Don't break

- One shortcut per chord (`KeyChord`): each command's items show the key, and the Keyboard Shortcuts window lists one row per title said.
- A held key's repeats run a shortcut again only with `repeats:`, and only while the canvas has seen the key go down.
- A key held with ⇧ (a `KeyChord`) answers the chord without it too only for ⇧ alone, punctuation, a symbol or a digit, never for a letter with ⌘, ⌥ or ⌃ (⇧⌘Z isn't ⌘Z).
- A tool's key is taken only while the editor takes the tool (`Shortcut.applies`, `editor.isToolEnabled`).
- `MenuBar` hands a ⇧⌘ letter to the item that names ⇧ (⇧⌘G is Find Previous, not Find Next).
- A shortcut (`registrar.shortcut`) never takes a key without ⌘ from text, where it types.

## Sections

[Architecture](../../docs/topics/keyboard.md#architecture)
