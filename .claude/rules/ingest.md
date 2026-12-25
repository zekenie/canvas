---
paths:
  - ".claude/skills/canvas-ingest/**"
  - ".canvas/**"
  - "Tests/CompositionTests/IngestTests.swift"
  - "Tests/CompositionTests/IngestExampleTests.swift"
  - "Tests/SkillToolsTests/**"
  - "Tests/SkillTesting/**"
  - "Tests/CompositionTests/Fixtures/ingest-lens/**"
---

# canvas-ingest

The canvas-ingest skill: a git repository drawn as boards in one command, `ingest`. A scanner reads a commit's code into the scan, the repository's lens turns the scan into a graph document keyed by the code, and canvas-digest draws the document. The board is a view of the code that is made again from a commit, never kept up to date in place; the app keeps the drawing's record by its name, so drawing again updates it by key. Nothing is written by hand for a codebase, and nothing is written into the repository but what it keeps for itself: the settings (`.canvas/ingest.json`) and its lens (`.canvas/lens.py`); what a run keeps is in a cache outside it. One fixed picture fits no team, so each repository owns its lens, and a lens must stay deterministic: the same commit, lens, app and macOS draw the same boards.

Related: [digest](digest.md) (the skill that measures, lays out and draws what `ingest` makes: `digest all`, and the graph document's format), [command line](command-line.md) (`canvas`, which the driver runs), [build](build.md) (the audit knows nothing of the skill) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/ingest.md](../../docs/topics/ingest.md), 69k characters. Search it for the names you're changing (`grep -n settings.py docs/topics/ingest.md`); don't read it whole.

## Don't break

- `settings.py` is a program and no module (its `main()` runs only as `__main__`).
- A line, a kind or a property the lens can't place is warned (`lens:`), never guessed.
- Never `git worktree add`, which would show in the user's `git worktree list`.
- What a kind takes is the app's to say (`digest check` and `canvas apply` ask it); `layout` (`rank`, `pill`, `stands`, `look`, `weight`, `quiet`) is the render layer's hints, never placement; which links are drawn is digest's.
- A scanner that says no `cards` leaves the default lens drawing notes.
- The `scip` command's index is removed before it runs, and a command that writes none is refused.

## Sections

[Architecture](../../docs/topics/ingest.md#architecture) · [Testing](../../docs/topics/ingest.md#testing) · [Not built](../../docs/topics/ingest.md#not-built)
