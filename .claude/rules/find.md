---
paths:
  - "Sources/Find/**"
  - "Tests/FindTests/**"
  - "Sources/GitHub/CardFind.swift"
  - "Tests/GitHubTests/CardFindTests.swift"
  - "Sources/FuzzyMatching/ReadingPhrase.swift"
  - "Tests/CompositionTests/FindShippedTests.swift"
  - "Sources/Mentions/MentionFind.swift"
  - "Sources/Titles/TitleFind.swift"
  - "Sources/Types/Engines/FieldFind.swift"
  - "Sources/Types/FieldFindPlugin.swift"
  - "Tests/TypesTests/FieldFindTests.swift"
  - "Tests/TypesTests/RelationFindTests.swift"
  - "Sources/Engineering/Tables/RowFind.swift"
---

# Find

Find (⌘F): the `FindableTexts` point and what contributes to it, the index and its upkeep, the search off the main actor, scope and order, the highlights, the panel in the detail panel's place, the commands, and finding given words on one shape (`ShapeWords`).

Related: [fuzzy matching](fuzzy-matching.md), [detail panel](detail-panel.md), [keyboard](keyboard.md), [selection](selection.md), [topology](topology.md), [mentions](mentions.md), [titles](titles.md), [types](types.md), [arrows](arrows.md), [boards](boards.md), [text editing](text-editing.md), [drawing](drawing.md), [benchmarks](benchmarks.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Find](../../docs/plugin-system.md#find).

Details: [docs/topics/find.md](../../docs/topics/find.md), 30k characters. Search it for the names you're changing (`grep -n isIndexing docs/topics/find.md`); don't read it whole.

## Don't break

- `FindIndex` (internal) holds every text every shape shows on every board, folded once (`FoldedText`), by shape, never file order.
- Any commit but a move drops the kept order, whether or not anything's typed; a rebuild (a file put in place) turns the spinner on again (`isIndexing`).
- A scope that can't be shown any more (`editor.canShow`) is scoped again to the board shown, and searched again, nothing retyped.
- The overlay (`FindOverlay`) draws nothing, and asks no `paintOrder(in:)`, while Find is closed or has no hits.
- An arrow's label is mention text, so it is Mentions' and not Connections' (there is no `ArrowFindPlugin`).

## Sections

[Architecture](../../docs/topics/find.md#architecture) · [Testing](../../docs/topics/find.md#testing)
