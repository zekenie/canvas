---
paths:
  - "Sources/Moving/**"
  - "Sources/Draw/DrawMoves.swift"
  - "Tests/BenchmarkTests/MoveBenchmarks.swift"
  - "Tests/MovingTests/**"
  - "Tests/CompositionTests/MovingShippedTests.swift"
  - "Tests/CompositionTests/CardDropShippedTests.swift"
  - "Tests/CompositionTests/ContentsDragShippedTests.swift"
---

# Moving

Moving: `/move-to` and `/move-near`, slash commands that move the shapes they're typed for (the shape whose text they're typed in, or the shapes selected, several as one block) into a frame, onto a subboard's board, or beside a shape, on any board of the file; Move To ▸, and the table of contents' drops that move shapes into a frame, onto a subboard's board or out of frames (`ContentsMoves`); what each takes, where it lands (`canvas draw`'s placing), the commit, the arrows a move keeps through reference pills, and going where the shapes went. A drag let go over a card that takes drops (`takesDrops()`) puts what it moves on its board (`CardDrop`).

Related: [placing](placing.md), [slash commands](slash-commands.md), [table of contents](table-of-contents.md), [mentions](mentions.md), [command line](command-line.md), [containers](containers.md), [boards in a file](boards-in-a-file.md), [transform](transform.md), [locking](locking.md), [arrows](arrows.md), [references](references.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Moving](../../docs/plugin-system.md#moving).

Details: [docs/topics/moving.md](../../docs/topics/moving.md), 40k characters. Search it for the names you're changing (`grep -n Surroundings docs/topics/moving.md`); don't read it whole.

## Don't break

- The command, Move To ▸ and the table of contents' drops refuse and land alike, for one shape and for several (`Drop`'s refusals).
- Each `perform` asks its rule again (`Move.into` is `Drop`'s own, `Move.near` asks `admitsNear`): a target it no longer takes, or gone, moves nothing.
- A move that lands where the shape is commits nothing: no step, editing goes on, and the editor goes nowhere (`editor.revision` unchanged).
- `Surroundings(on:moving:in:)` (Landing.swift) reads the destination with the block's shapes left out on their own board and what they hold carried.
- A card takes drops only where its kind says so, never because it owns a board.
- As a drag moves `Drop.init` lays nothing out; `commit` does.

## Sections

[Architecture](../../docs/topics/moving.md#architecture) · [Testing](../../docs/topics/moving.md#testing)
