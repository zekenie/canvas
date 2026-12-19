---
paths:
  - "Sources/Grouping/**"
  - "Tests/GroupingTests/**"
  - "Tests/CompositionTests/GroupingShippedTests.swift"
  - "Tests/ClipboardTests/GroupCopyTests.swift"
---

# Grouping

Grouping: shapes grouped together, selected as one: the groups a shape is in (`groups`), what counts as a group on a board (`BoardGroups`), Group and Ungroup (their keys, the context menu, Arrange), copies, and what agents write and read of groups.

Related: [selection](selection.md) (what a click, the marquee, the hover, Escape, Tab and ⌘↓ and ⌘↑ do with groups), [clipboard](clipboard.md), [context menus](context-menus.md), [keyboard](keyboard.md), [locking](locking.md), [properties and schemas](properties-and-schemas.md), [command line](command-line.md), [queries](queries.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Grouping](../../docs/plugin-system.md#grouping), [Groups selected as one](../../docs/plugin-system.md#groups-selected-as-one).

Details: [docs/topics/grouping.md](../../docs/topics/grouping.md), 9k characters. Search it for the names you're changing (`grep -n GroupsFixture docs/topics/grouping.md`); don't read it whole.

## Don't break

- Grouping writes through `editor.transactWhole`, all or nothing: a read-only shape refuses, nothing commits, no step, the refused shake.
- `ungroup` takes each shape out of every group, `unchanged` for a shape in none that counts; a read-only shape is `read_only`.
- `:grouped-with(*)` is every grouped shape, file-wide: a shape is related to the shapes of its outermost group that counts, never itself.
- Selection's group rules are SelectionTests' `groupSelectionTests`, over a fixture source of its own (`GroupsFixture`), never Grouping.

## Sections

[Architecture](../../docs/topics/grouping.md#architecture) · [Testing](../../docs/topics/grouping.md#testing)
