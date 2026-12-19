---
paths:
  - "Sources/JumpTo/**"
  - "Tests/JumpToTests/**"
  - "Tests/CompositionTests/JumpToShippedTests.swift"
---

# Jump To

Jump To (⌘K): a palette that goes to a shape by what it's called and where it is; the catalog of titled shapes, its ranking over the containment tree, the palette and its list, picks.

Related: [fuzzy matching](fuzzy-matching.md), [text editing](text-editing.md), [boards](boards.md), [titles](titles.md), [topology](topology.md), [mentions](mentions.md), [selection](selection.md), [keyboard](keyboard.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Jump To](../../docs/plugin-system.md#jump-to).

Details: [docs/topics/jump-to.md](../../docs/topics/jump-to.md), 18k characters. Search it for the names you're changing (`grep -n coveredTop docs/topics/jump-to.md`); don't read it whole.

## Don't break

- Jump To looks at titles and the containment tree (`ancestors(of:)`) and never at contents (Find's job).
- It changes no document, so `perform`'s undo group is empty and leaves no step.
- A row's path is Topology's `ancestors(of:)` reversed (outermost first, the root never one); a placeholder segment is dimmed and never matched (`JumpToSegment.isPlaceholder`).
- The board shown's top is the editor's `coveredTop`, never `unobscuredViewport.minY`.
- Continuous commits (an agent's draw, a sync) never keep the catalog's build from finishing (`Build.touched`); only a file put in place starts it over.
- In a test the list's window is placed (`caretListWindow.frame`), never ordered in.

## Sections

[Architecture](../../docs/topics/jump-to.md#architecture) · [Testing](../../docs/topics/jump-to.md#testing)
