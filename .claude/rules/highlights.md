---
paths:
  - "Sources/Highlights/**"
  - "Tests/HighlightsTests/**"
  - "Tests/CompositionTests/HighlightsShippedTests.swift"
  - "Tests/CompositionTests/GalleryHighlight*.swift"
---

# Highlights

An agent pointing something out to the person: `canvas highlight` names a shape, a row, words or an arrow on any board; the view goes there, and it is marked for a moment in one of a few styles, with a few words beside it.

Related: [command line](command-line.md), [find](find.md) (where words are), [neighbors](neighbors.md) (the pill at the view's edge), [selection](selection.md) (canvas buttons, Back), [drawing](drawing.md), [editor](editor.md) (the camera's way, `isTyping`) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Highlights](../../docs/plugin-system.md#highlights), [The command line](../../docs/plugin-system.md#the-command-line).

Details: [docs/topics/highlights.md](../../docs/topics/highlights.md). Search it for the names you're changing (`grep -n HighlightState docs/topics/highlights.md`); don't read it whole.

## Don't break

- It is nobody's selection, writes nothing in the file and is no undo step.
- The view never moves while the person types or drags (`isBusy`): a label at its edge leads there.
- Everything drawn is a function of the time (`HighlightClock`): a look keeps no clock of its own, and no frame is asked for once it is still.
- A style is a case of `HighlightStyle`, one description and a folder with its `HighlightLook`. The description is the same words in the code, `canvas help highlight` and the canvas skill (SKILL.md, "Pointing something out"): SkillTests hold them together.
- It knows no shipped kind: a row, words and a line are told by what the core and Find say of a shape.

## Sections

[The command](../../docs/topics/highlights.md#the-command) · [When it shows](../../docs/topics/highlights.md#when-it-shows) · [The view](../../docs/topics/highlights.md#the-view) · [What it leads to](../../docs/topics/highlights.md#what-it-leads-to) · [The drawing](../../docs/topics/highlights.md#the-drawing) · [The marker](../../docs/topics/highlights.md#the-marker) · [The lift](../../docs/topics/highlights.md#the-lift) · [The pointer](../../docs/topics/highlights.md#the-pointer) · [Testing](../../docs/topics/highlights.md#testing)
