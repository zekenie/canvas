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
  - "Sources/Chrome/**"
  - "Tests/ChromeTests/**"
---

# Host slots

What a board's window puts around its canvas, and what the app takes from the plugins besides, said by plugins and placed by the host: views over the canvas, the sidebar, the inspector, the page that covers the board, the window's subtitle, settings panes, tool tips, the Keyboard Shortcuts window's rows, the menu bar's commands and the keys menus show, what Copy as Image draws and the commands the app's server runs; CanvasUI's `BoardChrome` (the panes as sheets over a canvas that fills the window), the inspector's rule, the panes, the Settings window, the Keyboard Shortcuts window and the menu bar; and the window's look every surface around the board shares (Chrome's `ChromeStyle`).

Related: [build](build.md), [command line](command-line.md), [detail panel](detail-panel.md), [boards](boards.md), [jump to](jump-to.md), [keyboard](keyboard.md), [language models](language-models.md), [decision models](decision-models.md), [embedding models](embedding-models.md), [find](find.md), [full page](full-page.md), [editor](editor.md), [plugins and kinds](plugins-and-kinds.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Host slots](../../docs/plugin-system.md#host-slots).

Details: [docs/topics/host-slots.md](../../docs/topics/host-slots.md), 43k characters. Search it for the names you're changing (`grep -n onExit docs/topics/host-slots.md`); don't read it whole.

## Don't break

- The thirteen slots are all public `Registry` extensions: what a plugin says and what the host reads.
- While a page shows (`registrar.hostPage`, at most one; `editor.isBoardCovered`), a key or the menu bar runs only a command declared `whileCovered: true`.
- A host slot is not a `CanvasOverlay`, which the canvas draws into itself in the world.
- The window's subtitle (`WindowSubtitles`, keyed, at most one) is `registrar.windowSubtitle { editor in … }`, nil for none.
- `ToolPicker(editor:)` reads `registry.toolTip(for:)`; it takes no `help:` closure.
- `BoardConfiguration(registry:content:)` has no `coveredTop` or `boardName`: both come with the registry.
- Escape from the sidebar or the inspector gives the keyboard back to the canvas through the view's `onExit`.
- Where no plugin gives any, `registry.hostCommands` has no specs and every name is `unknown_command`.

## Sections

[Architecture](../../docs/topics/host-slots.md#architecture) · [The window's look](../../docs/topics/host-slots.md#the-windows-look) · [Testing](../../docs/topics/host-slots.md#testing)
