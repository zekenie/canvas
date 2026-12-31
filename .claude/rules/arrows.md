---
paths:
  - "Sources/Arrows/**"
  - "Tests/ArrowsTests/**"
  - "Tests/ArrowPortsTests/**"
  - "Tests/CompositionTests/ParityTests.swift"
  - "Tests/CompositionTests/TranscriptTests.swift"
  - "Tests/CompositionTests/Replay.swift"
  - "Tests/CompositionTests/Fixtures/arrow-transcript.txt"
  - "Tests/CompositionTests/Fixtures/poc-*.png"
  - "scripts/record-poc-fixtures.sh"
  - "scripts/poc-fixtures/**"
---

# Arrows

Arrows, which mirror tldraw's arc arrows: the intended deviations, labels, moving them, what an end may bind to, a port's drag, one line for several seen from afar, and the proof-of-concept parity tests.

Related: [connections](connections.md), [mentions](mentions.md), [slash commands](slash-commands.md), [find](find.md), [drawing](drawing.md), [editing](editing.md), [selection](selection.md), [palette](palette.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The connector: arrows](../../docs/plugin-system.md#the-connector-arrows), [A shape without a frame](../../docs/plugin-system.md#a-shape-without-a-frame).

Details: [docs/topics/arrows.md](../../docs/topics/arrows.md), 90k characters. Search it for the names you're changing (`grep -n ConnectableShape docs/topics/arrows.md`); don't read it whole.

## Don't break

- Arrows see other shapes only as `ConnectableShape`; the arrow code knows no channel (`ArrowPortsPlugin`'s rule does) and no relationship.
- Read a bound shape's container through `shapes.shape`, never `shapes.document`: reading the document ties every row-bound arrow to every commit (`bundleTests` holds it).
- Layout reads other connections' records and answers (`labelWidth`, `laidOut`), never their geometry, so no arrow's layout waits on another's label.
- On screen an arrow is its `drawnGeometry`, not the kept.
- Far away one line stands for several arrows, and a crowd leading out of the view is thinned; a marked arrow (`editor.isMarked`) is always itself, and a board of `ArrowStyle.closedCrowd` (100) arrows or fewer merges none at any zoom.
- The fixtures come only from the POC, via `scripts/record-poc-fixtures.sh` (re-running it must change nothing, on the macOS that recorded them).
- A request by name (`ConnectionRequest.fromPart`) binds the rows it names; a row to itself is refused.
- Cut a line with Geometry's `cuttingOut(_:)`, never Core Graphics' `lineSubtracting`, which runs an open path's last straight stretch back to its start.
- ArrowsTests hold nothing of relationships: TypesTests' `relationshipDeleteTests` and CompositionTests' `relationshipSelfDrawTests` do.

## Sections

[Architecture](../../docs/topics/arrows.md#architecture) · [Arrows follow tldraw](../../docs/topics/arrows.md#arrows-follow-tldraw) · [Arrows seen from afar, and in a crowd](../../docs/topics/arrows.md#arrows-seen-from-afar-and-in-a-crowd) · [An arrow by the keys](../../docs/topics/arrows.md#an-arrow-by-the-keys)
