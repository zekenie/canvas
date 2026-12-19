---
paths:
  - ".claude/skills/canvas-digest/**"
  - "Sources/Draw/Measure.swift"
  - "Tests/CompositionTests/DigestTests.swift"
  - "Tests/SkillToolsTests/DigestToolTests.swift"
  - "Tests/CompositionTests/MeasureTests.swift"
---

# canvas-digest

The canvas-digest skill: a large body of connected information (a codebase, an org, notes, a plan) laid out as boards by a tool outside the app: it reads a graph document, measures it with `canvas measure`, decides where everything goes, and the app draws the result with `canvas apply`. The driver, the tool, the graph document, the plan, pills and private shapes, drawing again in place, and the tests. The codebase ingestion built on it is [ingest](ingest.md)'s.

Related: [ingest](ingest.md) (the codebase ingestion, which makes a graph document and draws it through this skill), [command line](command-line.md) (`canvas apply`, `canvas measure` of a document, `canvas kinds`, `:drawn-by`, which the skill is built on), [types](types.md) and [relationships](relationships.md) (what a typed document draws), [references](references.md) (the pills it cuts links into), [publishing](publishing.md) (what public means), [queries](queries.md) (what it asks the file for) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/digest.md](../../docs/topics/digest.md), 59k characters. Search it for the names you're changing (`grep -n layout.pill docs/topics/digest.md`); don't read it whole.

## Don't break

- The driver (`.claude/skills/canvas-digest/digest`, sh) is the only thing that runs `canvas`; the tool (JavaScript, run by the system `jsc`, else node) reads and writes files.
- `layout.pill: false` means never a pill target, `layout.pill: true` pins one, `layout.direct: true` that an edge is never a pill.
- A board is laid out afresh only where the file holds none of it (or reading it threw); one the mend can't clear is kept, `stop` not clean.
- A document that has `layout.clustered` is refused; a lens's node may have any key, since the tool makes none.
- `digestReadyTests` hold `ready` against the app, and a `canvas` without `apply` refused with `canvas install`'s hint.

## Sections

[Architecture](../../docs/topics/digest.md#architecture) · [Testing](../../docs/topics/digest.md#testing) · [Not built](../../docs/topics/digest.md#not-built)
