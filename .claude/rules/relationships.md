---
paths:
  - "Sources/Types/Type/RelationshipMark.swift"
  - "Sources/Types/Type/RelationshipGraph.swift"
  - "Sources/Types/Type/ArrowRole.swift"
  - "Sources/Types/Fields/Relating.swift"
  - "Sources/Types/Fields/RelationshipIndex.swift"
  - "Sources/Types/Fields/RelationshipFar.swift"
  - "Sources/Types/Fields/RelationshipRun.swift"
  - "Sources/Types/Engines/RelationshipDraw.swift"
  - "Sources/Types/Checks/RelationChecks.swift"
  - "Sources/Types/Checks/RelationWords.swift"
  - "Sources/Types/Checks/RunTouches.swift"
  - "Tests/TypesTests/RunTouchesTests.swift"
  - "Tests/TypesTests/Relation*.swift"
  - "Sources/Types/IsA/TypeChoices.swift"
  - "Sources/Types/IsA/TypeLinks.swift"
  - "Tests/TypesTests/Relationship*.swift"
  - "Sources/Types/IsA/FarNotes.swift"
  - "Sources/Types/IsA/RelateOffer.swift"
  - "Sources/Types/IsA/RelationshipDeletes.swift"
  - "Sources/Types/IsA/EndRules.swift"
  - "Tests/TypesTests/RelateOfferTests.swift"
  - "Tests/TypesTests/MentionedTypeTests.swift"
  - "Tests/CompositionTests/RelateWordsShippedTests.swift"
  - "Tests/CompositionTests/RelateOfferShippedTests.swift"
  - "Tests/CompositionTests/RelationshipSelfShippedTests.swift"
  - "Tests/CompositionTests/RelationRulesShippedTests.swift"
  - "Tests/BenchmarkTests/RelateOfferBenchmarks.swift"
  - "Sources/Types/Form/RelationPicker.swift"
  - "Tests/TypesTests/RelationPickTests.swift"
  - "Tests/TypesTests/RelationPickEdgeTests.swift"
  - "Tests/TypesTests/RelationFirstMinuteTests.swift"
  - "Tests/TypesTests/FarCostTests.swift"
  - "Tests/CompositionTests/RelationshipPickShippedTests.swift"
  - "Tests/CompositionTests/RelationshipPickEdgeShippedTests.swift"
  - "Tests/CompositionTests/RelationshipsFarShippedTests.swift"
  - "Tests/BenchmarkTests/RelationPickBenchmarks.swift"
  - "Tests/ArrowPortsTests/ReleaseHookTests.swift"
  - "Tests/TypesTests/NewRelationshipTypeTests.swift"
  - "Tests/CompositionTests/RelationshipReleaseShippedTests.swift"
  - "Tests/TypesTests/TypeChangeTests.swift"
  - "Tests/ArrowsTests/RelationshipKindTests.swift"
  - "Tests/BenchmarkTests/RelationshipBenchmarks.swift"
  - "Tests/BenchmarkTests/RelationshipRuleBenchmarks.swift"
  - "Tests/CompositionTests/GalleryRules.swift"
  - "Tests/CompositionTests/Fixtures/added/relationship.v0.json"
  - "Tests/CompositionTests/Fixtures/added/endRule.v0.json"
---

# Relationships

Relationships: what an arrow between two notes (or any shapes of types: a subboard or a frame is an end and fits by its types) of a relationship type means, in Types and with Types naming no kind: the mark of a relationship type, an arrow's rule for the end it is, the ends of a relationship type compiled from the arrows between it and other types, the one function that fits a note to a side, the rows a type's notes get (shown by [types](../../docs/topics/types.md#relation-rows)), `RelationshipIndex` (what it keeps and says moved), how an end is read through a pill, and the check on an arrow (a misfit, an end that cannot be read, a free end). What a person does with it from a row is [below](../../docs/topics/relationships.md#relating-from-a-row); the rows are [types](../../docs/topics/types.md#relation-rows)'.

Related: [types](types.md), [topology](topology.md), [connections](connections.md), [arrows](arrows.md), [properties and schemas](properties-and-schemas.md), [boards on disk](boards-on-disk.md), [command line](command-line.md), [benchmarks](benchmarks.md), [testing](testing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Types](../../docs/plugin-system.md#types-shapes-that-hold-a-schema).

Details: [docs/topics/relationships.md](../../docs/topics/relationships.md), 77k characters. Search it for the names you're changing (`grep -n endRule docs/topics/relationships.md`); don't read it whole.

## Don't break

- A relationship type is a type (a shape that holds `schema`) that also holds the mark `relationship`.
- `endRule` on an arrow that is no end is inert.
- Every sentence is `RelationWords`; "edge type" and "link" are never in them.
- `FieldCheck.mark(at: RelationshipRowKey)` is the row's mark; a reader of a field's path never sees a row.
- The name a gone, unavailable or query pill keeps is `registry.standIns.calls(pill)`, which outlives the shape.
- A nil from the writer shakes the type (`refuseChanges`).
