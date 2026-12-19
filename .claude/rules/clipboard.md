---
paths:
  - "Sources/Clipboard/**"
  - "Tests/ClipboardTests/**"
  - "Tests/CompositionTests/CopyPasteTests.swift"
  - "Tests/CompositionTests/CopyAsImageShippedTests.swift"
  - "Sources/Canvas/Model/ShapeMeta.swift"
---

# The clipboard

Cut, copy and paste: what a copy takes (boards and containers whole), where a paste lands and settles, cut and paste as a move, and shape metadata.

Related: [shape references](shape-references.md), [containers](containers.md), [boards in a file](boards-in-a-file.md), [mentions](mentions.md), [locking](locking.md), [context menus](context-menus.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The clipboard](../../docs/plugin-system.md#the-clipboard).

Details: [docs/topics/clipboard.md](../../docs/topics/clipboard.md), 26k characters. Search it for the names you're changing (`grep -n ClipboardPlugin docs/topics/clipboard.md`); don't read it whole.

## Don't break

- Never touch the user's pasteboard in a test: give the plugin a private one (`ClipboardPlugin(pasteboard: NSPasteboard.withUniqueName())`, and `releaseGlobally()` it after).
- Roles: `.recognizing` (the default) is asked by ⌘V, ⇧⌘V and the context menu's Paste; `.plain` only by Paste as Note (⌥⇧⌘V).
- A kit switches readers (`KitSwitched`): a reader whose plugin's kit is off in the file is never asked, plain ones too.
- What a copy keeps is the paste's: a typed shape keeps its `is`.

## Sections

[Architecture](../../docs/topics/clipboard.md#architecture) · [Testing](../../docs/topics/clipboard.md#testing)
