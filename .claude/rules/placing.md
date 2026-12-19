---
paths:
  - "Sources/Draw/Surroundings.swift"
  - "Sources/Draw/PillColumn.swift"
  - "Sources/Draw/DrawPills.swift"
  - "Tests/PlacingTests/**"
---

# Placing

Placing: where a box of shapes lands on a board, beside a shape, in a frame, or anywhere, worked out as `canvas draw` places a shape. It is Moving's solver moved into the draw engine's module (Draw, an engine), so Moving (`/move-to`, `/move-near`, the table of contents' drops) and any plugin that puts a new shape down (the `+` chip, New Shape from Person, New Shape from These) place the same way.

Related: [moving](moving.md), [command line](command-line.md), [editor](editor.md), [build](build.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Moving](../../docs/plugin-system.md#moving).

Details: [docs/topics/placing.md](../../docs/topics/placing.md), 24k characters. Search it for the names you're changing (`grep -n carrying docs/topics/placing.md`); don't read it whole.

## Don't break

- `PlacingStyle.sides(of:facing:)` gives the side of a shape facing a box, then below (facing above: above, left, right), never its far side.
- `carrying` is the shapes making the box (no obstacle on their own board); `held` is what they hold, at any depth: carried, never in their way.
- Placing reads each place through `editor.reading(of:)`, shown or not (nil for one `canShow` refuses).
- Every shape there is filed with a solid (`ShapeContext.solidBounds(of:)`).

## Sections

[Architecture](../../docs/topics/placing.md#architecture) · [Testing](../../docs/topics/placing.md#testing)
