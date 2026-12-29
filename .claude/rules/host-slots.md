---
paths:
  - "Sources/Canvas/Plugins/HostSlots.swift"
  - "Tests/CanvasTests/HostSlotsTests.swift"
  - "Sources/CanvasUI/BoardChrome.swift"
  - "Sources/CanvasUI/SettingsWindow.swift"
  - "Sources/CanvasUI/SecondaryWindow.swift"
  - "Sources/CanvasUI/KeyboardShortcutsWindow.swift"
  - "Sources/CanvasUI/CardView.swift"
  - "Sources/LanguageModels/AnthropicSettings.swift"
  - "Sources/LanguageModels/AnthropicSettingsView.swift"
  - "Tests/CanvasUITests/KeyboardShortcutsTests.swift"
  - "Tests/CanvasUITests/CardViewTests.swift"
  - "Tests/LanguageModelsTests/SettingsViewTests.swift"
  - "Sources/DecisionModels/TypeSafeSettings.swift"
  - "Tests/DecisionModelsTests/TypeSafeSettingsTests.swift"
  - "Sources/EmbeddingModels/OpenAISettings.swift"
  - "Tests/EmbeddingModelsTests/SettingsTests.swift"
  - "Tests/CanvasUITests/ChromeTests.swift"
  - "Sources/InfiniteCanvas/**"
  - "Sources/CanvasUI/BoardWindowController.swift"
  - "Sources/CanvasUI/BoardMenus.swift"
  - "Sources/CanvasUI/NewBoards.swift"
  - "Tests/CanvasUITests/NewBoardsTests.swift"
  - "Sources/Chrome/**"
  - "Tests/ChromeTests/**"
---

# Host slots

What a board's window puts around its canvas, and what the app takes from the plugins besides, said by plugins and placed by the host: views over the canvas, the sidebar, the inspector, the covering page, the subtitle, settings panes, tool tips, shortcut rows, the menu bar and its keys, new files, Copy as Image and the server's commands; CanvasUI's `BoardChrome` and windows; and the look around the board (Chrome's `ChromeStyle`).

Related: [build](build.md), [command line](command-line.md), [detail panel](detail-panel.md), [boards](boards.md), [jump to](jump-to.md), [keyboard](keyboard.md), [language models](language-models.md), [decision models](decision-models.md), [embedding models](embedding-models.md), [find](find.md), [full page](full-page.md), [editor](editor.md), [plugins and kinds](plugins-and-kinds.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Host slots](../../docs/plugin-system.md#host-slots).

Details: [docs/topics/host-slots.md](../../docs/topics/host-slots.md), 43k characters. Search it for the names you're changing (`grep -n onExit docs/topics/host-slots.md`); don't read it whole.

## Don't break

- The fourteen slots are all public `Registry` extensions: what a plugin says and what the host reads.
- While a page shows (`registrar.hostPage`, at most one; `editor.isBoardCovered`), a key or the menu bar runs only a command declared `whileCovered: true`.
- A host slot is not a `CanvasOverlay`, which the canvas draws into itself in the world.
- The window's subtitle (`WindowSubtitles`, keyed, at most one) is `registrar.windowSubtitle { editor in … }`, nil for none.
- `registrar.newFile`'s items are there with no board open and whatever kits are on.
- `ToolPicker(editor:)` reads `registry.toolTip(for:)`; it takes no `help:` closure.
- `BoardConfiguration(registry:content:)` has no `coveredTop` or `boardName`: both come with the registry.
- Escape from the sidebar or the inspector gives the keyboard back to the canvas through the view's `onExit`.
- Where no plugin gives any, `registry.hostCommands` has no specs and every name is `unknown_command`.

## Sections

[Architecture](../../docs/topics/host-slots.md#architecture) · [The window's look](../../docs/topics/host-slots.md#the-windows-look) · [Testing](../../docs/topics/host-slots.md#testing)
