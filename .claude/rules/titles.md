---
paths:
  - "Sources/Titles/**"
  - "Tests/TitlesTests/**"
  - "Tests/TitleNamesTests/**"
  - "Tests/CompositionTests/TabGiveWayShippedTests.swift"
---

# Titles

Titles: named and derived titles, the pill and the looks other plugins give it (a type's, one a field hides), the tab a kind that holds shapes takes in its place, the cover zoomed out (or a bar where the pill is, for a kind that asks), a title typed in its pill or its tab (`TitleField`), shapes named as they're put down (`NamedAsPlaced`), `TitleHeader`, `/title`. The warning about two shapes called one thing is Boards' now, of a path two shapes share ([boards](../../docs/topics/boards.md#a-shapes-path-and-the-warning-of-one-two-shapes-share)).

Related: [adornments](adornments.md), [validation](validation.md), [slash commands](slash-commands.md), [detail panel](detail-panel.md), [table of contents](table-of-contents.md), [mentions](mentions.md), [jump to](jump-to.md), [queries](queries.md), [command line](command-line.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [A horizontal plugin](../../docs/plugin-system.md#a-horizontal-plugin), [Renaming in the header: TitleHeader](../../docs/plugin-system.md#renaming-in-the-header-titleheader).

Details: [docs/topics/titles.md](../../docs/topics/titles.md), 26k characters. Search it for the names you're changing (`grep -n TitleField docs/topics/titles.md`); don't read it whole.

## Don't break

- A double-click on a title's pill or tab types the title (`PillNaming`), for every kind holding `TitleProperty`; it never opens the shape or its words.
- A blank title is none (`TitleProperty.isNone`), so no shape holds one: naming a shape "  " leaves it untitled.
- A shape under 40 × 15 view points on screen, an untitled one, a kind with `pill: false` or a tab, and the shape being edited get no pill.
- A title's text has no undo of its own, so Edit › Undo is the board's while it has the keyboard (`UndoesBoardWhenEmpty`).
- A `TitleField`'s `placeholder` ("Table", "API") is readable; each kit kind passes its own, so a new API's pill reads "API" dimmed, never a caret over half the word.

## Sections

[Architecture](../../docs/topics/titles.md#architecture)
