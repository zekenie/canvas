---
paths:
  - "Sources/Constraints/**"
  - "Sources/DetailPanel/DetailHosted.swift"
  - "Tests/ConstraintsTests/**"
  - "Tests/CompositionTests/ConstraintsShippedTests.swift"
  - "Tests/CompositionTests/ConstraintsFlowsShippedTests.swift"
  - "Tests/CompositionTests/ConstraintsBoardShippedTests.swift"
  - "Tests/CompositionTests/GalleryConstraints*.swift"
  - "Tests/BenchmarkTests/ConstraintBenchmarks.swift"
  - "Tests/CompositionTests/Fixtures/added/constraints.v*.json"
  - "Tests/CompositionTests/Fixtures/file/constraints.v*.json"
  - "Tests/TypesTests/TypeConstraintNamesTests.swift"
---

# Constraints

Constraints: what a place accepts. A container (a frame, a subboard for the board it owns) and the root board hold constraints, each a few words and the stored query they became, and every shape within a constraint's reach must match it: where a list is kept (an added property kinds opt into, the root's file value, one codec), the lists a container has from elsewhere (`InheritedConstraints`) and the shapes that keep a list their own way (`ConstraintHolders`), the one writer (which binds a query's titles to the shapes they name), the index (one standing query a distinct query, judged by the shapes a constraint named so a rename changes nothing, the breakers of each place, what each commit costs), refusing what's moved in (the core's admission), making what's placed fit (the core's placement fit), and the rule (an error, Move Out, Show Constraint, the walk's scope). On this are the faces: the funnel chip.

Related: [host slots](host-slots.md), [detail panel](detail-panel.md), [boards](boards.md), [types](types.md), [containers](containers.md), [queries](queries.md), [validation](validation.md), [topology](topology.md), [editor](editor.md), [properties and schemas](properties-and-schemas.md), [colors](colors.md), [language rules](language-rules.md), [placing](placing.md), [boards on disk](boards-on-disk.md), [plugins and kinds](plugins-and-kinds.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Constraints](../../docs/plugin-system.md#constraints).

Details: [docs/topics/constraints.md](../../docs/topics/constraints.md), 74k characters. Search it for the names you're changing (`grep -n ConstraintFacesPlugin docs/topics/constraints.md`); don't read it whole.

## Don't break

- Constraints need Queries (standing queries, `fit`) and Topology (the containment tree); without either nothing is judged or fitted.
- A shape breaks a constraint when its standing query's last answer is no (`!matches.contains`).
- The index takes each commit in `documentDidChange`'s first round, so what reads it as services take the commit in reads it current.
- Refusing is the core's admission (`judge`, `ConstraintAdmission.swift`, `registrar.admission`); the core announces it for a real refusal only.
- The root's list is `RootConstraintsProperty` (key `constraints`, a file value, the root being no shape); `constraints(of:)` reads it.
- A holder's section and menu need `ConstraintFacesPlugin` listed.
