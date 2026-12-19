---
paths:
  - "Sources/Publishing/**"
  - "Tests/PublishingTests/**"
  - "Tests/CompositionTests/PublishingShippedTests.swift"
  - "Tests/CompositionTests/Fixtures/added/private.v0.json"
---

# Publishing

Publishing: which shapes are public (the only ones another shape may stand for: every shape, until a person makes it private), the two dials, the crossed-eye chip a private shape wears, refusing to go private while something stands for a shape and where the panel then goes (Neighbors' Connections tab), and `/public` and `/private`.

Related: [topology](topology.md), [locking](locking.md), [adornments](adornments.md), [selection](selection.md), [slash commands](slash-commands.md), [context menus](context-menus.md), [detail panel](detail-panel.md), [table of contents](table-of-contents.md), [titles](titles.md), [mentions](mentions.md), [neighbors](neighbors.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Publishing](../../docs/plugin-system.md#publishing).

Details: [docs/topics/publishing.md](../../docs/topics/publishing.md), 14k characters. Search it for the names you're changing (`grep -n NeverPublic docs/topics/publishing.md`); don't read it whole.

## Don't break

- Old boards' `public` values are kept aside (no user data yet, so no migration): their shapes are public.
- A shape of a kind that holds no property (`NeverPublic`: an arrow, a reference; or `AlwaysPublic`) may be among the shapes selected but is reached by neither command.
- `/private` and the open eye's click send shapes nothing stands for private in one step; the held ones are refused with `refuseChanges(to:)`.
- Nothing else fulfils: `canvas draw` and `canvas apply` refuse a pill for a private shape, and the digest makes nothing public or private.

## Sections

[Architecture](../../docs/topics/publishing.md#architecture) · [Testing](../../docs/topics/publishing.md#testing)
