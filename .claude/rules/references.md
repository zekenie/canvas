---
paths:
  - "Sources/References/**"
  - "Tests/ReferencesTests/**"
  - "Tests/CompositionTests/ReferencesShippedTests.swift"
  - "Tests/CompositionTests/ReferencePortsTests.swift"
  - "Tests/CompositionTests/Fixtures/kinds/reference.v0.json"
  - "Tests/CompositionTests/Fixtures/kinds/reference.v1.json"
  - "Tests/CompositionTests/Fixtures/kinds/reference.v2.json"
  - "Tests/CompositionTests/MirrorShippedTests.swift"
  - "Tests/CompositionTests/MirrorEngineeringTests.swift"
  - "Tests/CompositionTests/GalleryReferenceMirrors.swift"
  - "Tests/CompositionTests/Fixtures/kinds/reference.v3.json"
  - "Tests/BenchmarkTests/ReferenceBenchmarks.swift"
  - "Tests/CompositionTests/QueryReferenceStory.swift"
  - ".claude/skills/canvas/reference/references.md"
---

# References

References, the `reference` kind: a pill that stands for another shape anywhere in the file; its props and writers, its look in every state, what it stands for, going to the original, its row, its panel and its fixture; and the mirror, the pill expanded into its original drawn again under it.

Related: [publishing](publishing.md), [topology](topology.md), [mentions](mentions.md), [table of contents](table-of-contents.md), [detail panel](detail-panel.md), [selection](selection.md), [shape references](shape-references.md), [editing](editing.md), [connections](connections.md), [command line](command-line.md), [language models](language-models.md), [queries](queries.md), [neighbors](neighbors.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [References](../../docs/plugin-system.md#references).

Details: [docs/topics/references.md](../../docs/topics/references.md), 85k characters. Search it for the names you're changing (`grep -n ReferenceEdits.follow docs/topics/references.md`); don't read it whole.

## Don't break

- Only a public shape can be stood for (`admitting: { registry in registry.publicShapes }`, read on any thread).
- A script can't write `target`, and the pill has no title. It writes `words` only with a `query` (`ReferenceWords.swift`): a query given alone takes the old words off and warns, and a draw asks no model.
- A click on the leading symbol goes as following a mention does (`editor.mentions?.follow`), and so does a double-click on the pill or its row (`goesByDoubleClick`). Return and Edit Reference type into it; a double-click only with nowhere to go, a click on a selected pill never.
- A pill is hit on its capsule or the mat (`ReferenceDefinition.mat(of:in:)`), not beside the pill above the mat.
- A mirror's geometry lists its original's rows where it draws them (`shownParts`): arrows are drawn to them and let go on them by it.
- A pill that follows a taken-out endpoint back into its API (`ReferenceEdits.follow`) becomes a pill for the row, so no mirror is left drawn as a pill.
- With no translator installed (`editor.queryTranslator`) nothing is asked and no Interpret is offered.

## Sections

[Architecture](../../docs/topics/references.md#architecture) · [Testing](../../docs/topics/references.md#testing)
