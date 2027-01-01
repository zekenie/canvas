---
paths:
  - "Sources/Mentions/**"
  - "Tests/MentionsTests/**"
  - "Tests/CompositionTests/MentionsShippedTests.swift"
  - "Tests/CompositionTests/MentionsBoardsTests.swift"
  - "Tests/CompositionTests/MentionPathsShippedTests.swift"
  - "Tests/CompositionTests/BacklinksShippedTests.swift"
  - "Tests/CompositionTests/DrawMentionsTests.swift"
  - "Tests/MentionTextsTests/**"
---

# Mentions

Mentions: mentionable kinds, mention text and its stored form, scopes, mention edges, `MentionState`, pills on the canvas and in text, the `@` picker (its matching by name and by path), its lines (a candidate and where it is) and the note a name nothing has makes, layout by names (an arrow's label), mention text in the panel, what mentions a shape (the quote and Show What Mentions), and mentions' warnings.

Related: [fuzzy matching](fuzzy-matching.md), [topology](topology.md), [arrows](arrows.md), [titles](titles.md), [validation](validation.md), [text editing](text-editing.md), [slash commands](slash-commands.md), [detail panel](detail-panel.md), [table of contents](table-of-contents.md), [context menus](context-menus.md), [selection](selection.md), [jump to](jump-to.md), [neighbors](neighbors.md), [shape references](shape-references.md), [boards in a file](boards-in-a-file.md), [queries](queries.md), [command line](command-line.md), [types](types.md), [connections](connections.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Mentions](../../docs/plugin-system.md#mentions), [Mentions across boards](../../docs/plugin-system.md#mentions-across-boards).

Details: [docs/topics/mentions.md](../../docs/topics/mentions.md), 66k characters. Search it for the names you're changing (`grep -n RelateOffer docs/topics/mentions.md`); don't read it whole.

## Don't break

- Mention text names a row after its shape: `@[label]`, the row's id the shape's own (`PartID`), and no stored value changes meaning, so nothing migrates.
- The mention text's schema is `mentions.text`, a string, which takes no length or pattern (`MentionTextFormat.checkBounds`).
- Types' and LanguageRules' readers take a row's mention for no type (`SchemaReferences`, `RelateOffer`).
- Mention text a plugin draws on kinds it doesn't define (Types' rows) is registered (`mentionTexts(in:)`), so its pills are faces and parts as a kind's own are.
- `forgave` is true if either pass ran its typo tier (the whole query's, or the last word's over the shapes the first pass did not list).
- A name nothing has is made by its kind's `madeByMention()`, near the shape typed in; its undo is the text's (`MentionMade`), and must leave no step on the board.

## Sections

[Architecture](../../docs/topics/mentions.md#architecture) · [Layout by names](../../docs/topics/mentions.md#layout-by-names) · [Testing](../../docs/topics/mentions.md#testing)
