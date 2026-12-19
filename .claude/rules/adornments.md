---
paths:
  - "Sources/Adornments/**"
  - "Tests/AdornmentsTests/**"
  - "Tests/CompositionTests/AdornmentTests.swift"
  - "Tests/CompositionTests/TabGiveWayShippedTests.swift"
  - "Sources/Constraints/ConstraintFunnel.swift"
---

# Adornments

Adornments, the small things shown on a shape (Titles' pill and tab, Locking's chip): placing one, its places, layout, the tab on the top edge and how tabs give way across shapes, drawing, pointing, reaching a clickable one with the keys, and cost, and how to test them.

Related: [titles](titles.md), [locking](locking.md), [selection](selection.md), [keyboard navigation](keyboard-navigation.md), [drawing](drawing.md), [validation](validation.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Adornments](../../docs/plugin-system.md#adornments).

Details: [docs/topics/adornments.md](../../docs/topics/adornments.md), 59k characters. Search it for the names you're changing (`grep -n AdornmentButton docs/topics/adornments.md`); don't read it whole.

## Don't break

- Adornments read only their shape, the registry, and services that call `editor.adornmentsDidChange(for:)` when what they keep changes.
- Tabs never count in `AdornmentLayout.leastWidth(of:)`, so a tab never makes its frame's least width more.
- `extent` and `leastWidth` take no run: `canvas measure` and draw's fitting read them, so no shape drawn changes size.
- A clickable adornment's identity is `AdornmentButton(A.self, on: id)`; hover and pressed compare tag and overflow, so only the chip under the pointer lights.
- A kind's own adornment and a scoped one of the same type both list; `shapeParts(of:)` keeps one per id.
- AdornmentsTests use fixtures only: declare a test's adornment types internal, not private, so a conflict key names one as `Module.Name`.

## Sections

[Architecture](../../docs/topics/adornments.md#architecture) · [Testing](../../docs/topics/adornments.md#testing)
