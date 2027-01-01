---
paths:
  - "Sources/QueryLanguage/**"
  - "Sources/Queries/**"
  - "Sources/Titles/TitleQueries.swift"
  - "Sources/Boards/BoardQueries.swift"
  - "Sources/Mentions/MentionQueries.swift"
  - "Sources/Validation/ValidationQueries.swift"
  - "Sources/QueryCommands/**"
  - "Sources/QueryTranslation/**"
  - "Tests/QueryTranslationTests/**"
  - "Shipped/**"
  - "Tests/Query*Tests/**"
  - "Tests/*QueriesTests/**"
  - "Tests/CompositionTests/Query*.swift"
  - "Tests/BenchmarkTests/QueryBenchmarks.swift"
  - "Tests/CanvasTesting/Chores.swift"
  - "scripts/query-prompts/**"
---

# Queries

Queries: the query language, what a query sees, where it runs, what plugins add to it (`:invalid`, `:warned`, `:incomplete`, `:is-a`, `:misfit`, a path into a note's values, what `--ask` is told of the file's types and which shapes are of each), `canvas query`, `query-vocabulary`, `--ask`, and `/query`, the command bar's question.

Related: [topology](topology.md) (stand-ins, the edge views and settling the engine reads), [command line](command-line.md), [language models](language-models.md), [titles](titles.md), [mentions](mentions.md), [validation](validation.md), [boards](boards.md), [selection](selection.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Queries](../../docs/plugin-system.md#queries), [query](../../docs/plugin-system.md#query).

Details: [docs/topics/queries.md](../../docs/topics/queries.md), 102k characters. Search it for the names you're changing (`grep -n QueryPromptTests docs/topics/queries.md`); don't read it whole.

## Don't break

- The engine knows no stand-in kind: standing in is Topology's mechanism (`EdgeForwarding`).
- A place (`PartAddress`) is a shape as a whole, or one of its rows that stands alone (an API's endpoint), so a walk follows one request row to row.
- `ids` is nearest hop first and in no order within a hop; `hops`, `ways` and `shares` are aligned with it.
- `prepare` is a table its plugin keeps, taken in O(1) with the snapshot.
- A live value (`registrar.liveValues`) that isn't known is `unanswered`, never read as nothing.
- A caller that keeps names (`Constraint.names`) binds as it writes and judges by `.ids`.
- A change to the query words or edge types changes `docs/query-language.md` and the `--ask` prompt too (`SkillTests`, `QueryPromptTests`); the skill has agents ask in English, with a few queries by example; what each form does is in `docs/query-*.md`.

## Sections

[Architecture](../../docs/topics/queries.md#architecture) · [Testing](../../docs/topics/queries.md#testing)
