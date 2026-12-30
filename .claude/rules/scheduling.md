---
paths:
  - "Sources/Scheduling/**"
  - "Tests/SchedulingTests/**"
  - "Sources/Selection/ArrowSteps.swift"
  - "Sources/GitHub/PullRequests/SlotCard.swift"
  - "Tests/GitHubTests/CardSlotTests.swift"
  - "Sources/Subboards/SlotCard.swift"
---

# Scheduling

Scheduling (`Sources/Scheduling`, platform, a trait): a shape planned for a time of a day. A kind opts in (`schedulable()`, `SlotSized`), a plugin that draws a day says where its hours are (`registrar.hours`), and a shape put on them holds a `Slot` (`time-slot`), is as long as it, and moves and resizes by the quarter hour, by pointer, arrows, `/schedule` and its panel.

Related: [keyboard](keyboard.md), [slash commands](slash-commands.md), [detail panel](detail-panel.md), [selection](selection.md), [GitHub](github.md) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/scheduling.md](../../docs/topics/scheduling.md). Search it for the names you're changing; don't read it whole.

## Don't break

- A commit's shapes are only noted as it lands and worked out as its step closes, so a drag writes nothing till its release and is one undo step.
- A step put back and a commit from outside the file give no time and take none.
- Whoever changes what is taken on a board's hours writes `Transaction.placeScheduled(on:in:)` in the same commit.
- A time goes by where a person put the shape, never by where a frame's edge or a grown shape moved it on to (`ChangeSet.displaced`).
- What a drag outlines and what its release writes come from one function (`verdicts`), and a tool's from `put`.
- A tool's shape has its time as it lands (`placementFit`), so nothing judges it again from where it lies.
- A block (`Blocks.swift`) is made on the lane's empty places alone; how long anything new there is is one rule, `Hours.upToNext`.
- A shape's size follows from its record alone: nothing about the board it is on.
- `SchedulingPlugin` needs only the core; its keys, commands and panel row are plugins of their own.

## Sections

[Architecture](../../docs/topics/scheduling.md#architecture) · [Testing](../../docs/topics/scheduling.md#testing)
