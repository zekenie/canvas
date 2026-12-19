---
paths:
  - "Sources/SlashCommands/**"
  - "Tests/SlashCommandsTests/**"
  - "Tests/CompositionTests/SlashCommandsShippedTests.swift"
  - "Tests/CompositionTests/SlashBarShippedTests.swift"
  - "Sources/Mentions/MentionSlashBar.swift"
  - "Tests/MentionsTests/SlashBarFieldTests.swift"
  - "Sources/QueryTranslation/QuerySlash.swift"
  - "Sources/Constraints/ConstraintCommands.swift"
  - "Tests/QueryTranslationTests/QuerySlashTests.swift"
  - "Sources/StickyNotes/BulkCreate.swift"
  - "Tests/CompositionTests/BulkCreateShippedTests.swift"
  - "Sources/Frames/CreateFrame.swift"
  - "Sources/Subboards/CreateSubboard.swift"
  - "Tests/SubboardsTests/CreateSubboardTests.swift"
  - "Examples/Reordering/**"
---

# Slash commands

Slash commands: a line of a shape's text that runs a command the shape offers, and the command bar `/` opens under the shapes selected (or for every shape on the board, with none selected); registering and offering them, how a command acts on several shapes, commands about the bar's target as a whole that answer later (`/query`) or run at once (`/bulk-create`), the list at a `/`, Return, undo, and hosting them in a text view.

Related: [fuzzy matching](fuzzy-matching.md), [text editing](text-editing.md), [mentions](mentions.md), [arrows](arrows.md), [titles](titles.md), [locking](locking.md), [transform](transform.md), [moving](moving.md), [context menus](context-menus.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Slash commands](../../docs/plugin-system.md#slash-commands).

Details: [docs/topics/slash-commands.md](../../docs/topics/slash-commands.md), 71k characters. Search it for the names you're changing (`grep -n SlashCommandsPlugin docs/topics/slash-commands.md`); don't read it whole.

## Don't break

- Arguments a command doesn't accept leave the line as text and the command never runs (`/lock foo`).
- What's typed must be exactly one shape, a single `.shape` run and no text, that the rule admits; anything else is arguments it doesn't accept.
- `SlashCommandsPlugin()` is right after `ContextMenusPlugin()` in the shipped list; it contributes nothing and claims no key.
- Running (`run(_:with:)`, `run(_:choosing:)`) is one undo step, each part on the shapes of it still there, `when` not asked again.
- The command bar closes, never acting on shapes it wasn't opened for (`onExit`).

## Sections

[Architecture](../../docs/topics/slash-commands.md#architecture) · [Testing](../../docs/topics/slash-commands.md#testing)
