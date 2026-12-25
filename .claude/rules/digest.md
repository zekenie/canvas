---
paths:
  - ".claude/skills/canvas-digest/**"
  - "Sources/Draw/Measure.swift"
  - "Tests/CompositionTests/DigestTests.swift"
  - "Tests/SkillToolsTests/DigestToolTests.swift"
  - "Tests/CompositionTests/MeasureTests.swift"
---

# canvas-digest

The canvas-digest skill: a large body of connected information (a codebase, an org, notes, a plan) laid out as boards by a tool outside the app: it reads a graph document, decides on which boards each link is drawn and how, has `canvas measure` size that, places it, and the app draws it with `canvas apply`. The codebase ingestion built on it is [ingest](ingest.md)'s.

Related: [ingest](ingest.md) (makes a graph document and draws it through this skill), [command line](command-line.md) (`canvas kinds`, `canvas measure` of a document), [drawings](drawings.md) (`canvas apply`, `:drawn-by`), [arrows](arrows.md), [references](references.md) (the pills at a board's sides), [queries](queries.md) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/digest.md](../../docs/topics/digest.md). Search it for the names you're changing (`grep -n layout.stands docs/topics/digest.md`); don't read it whole.

## Don't break

- A link is an arrow on every board it concerns, or another way there says it; none is dropped unsaid (`lost` is 0), and nothing stands on anything else. `tool/test/holds.mjs` holds it of any drawing, with none of the tool's code.
- The driver (`digest`, sh) is the only thing that runs `canvas`; the tool (JavaScript, run by the system `jsc`, else node) reads and writes files, and gives the same bytes in both: no `Math.sin`, no `localeCompare` (`geom.mjs`, `util.mjs`).
- The tool names no kind, attribute or channel (`test/names.js`, which `build.sh` runs): it asks `canvas kinds`; a color is the document's (`layout.look`), else the gray of `tool/looks.json`, which has the sides' titles too.
- Drawn again, a shape moves only for a reason; what a person moved, resized or carried stays, and stays theirs (`place.held`), run after run.
- Keys that begin `digest:` are the tool's, and the same from run to run.

## Sections

[Architecture](../../docs/topics/digest.md#architecture) · [The rule](../../docs/topics/digest.md#the-rule) · [Drawing again](../../docs/topics/digest.md#drawing-again-in-place) · [Testing](../../docs/topics/digest.md#testing) · [Not built](../../docs/topics/digest.md#not-built)
