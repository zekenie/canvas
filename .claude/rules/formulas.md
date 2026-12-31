---
paths:
  - "Sources/Formulas/**"
  - "Tests/FormulasTests/**"
  - "Sources/FormulaFaces/**"
  - "Tests/FormulaFacesTests/**"
  - "Sources/FormulaWords/**"
  - "Tests/FormulaWordsTests/**"
  - "Shipped/ask-formula.txt"
  - "scripts/formula-prompts/**"
---

# Formulas

Formulas: what a shape's values come to when they are worked out from other shapes: the language, the answers kept as the board changes, and what the plugins that own a meaning tell the engine.

Related: [queries](queries.md) (which finds every shape a formula reads), [topology](topology.md), [types](types.md), [editor](editor.md), [validation](validation.md), [adornments](adornments.md), [drawing](drawing.md), [selection](selection.md), [neighbors](neighbors.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Formulas](../../docs/plugin-system.md#formulas).

Details: [docs/topics/formulas.md](../../docs/topics/formulas.md), 77k characters. Search it for the names you're changing (`grep -n FormulaIndex docs/topics/formulas.md`); don't read it whole.

## Don't break

- A formula always fills a slot: a value's key, or a property's (`$color`, or one of many, `$name:suffix`), no value of the shape.
- Answers are kept by the service (`editor.formulas`, `FormulaIndex`) and never saved: nothing here writes to a document or makes a step.
- Both sides of `and` and `or` are read, only the taken side of `if`.
- A day where a number goes (`round(today)`, `sum(orders.placed)`) is said, never blank.
- Only the formulas that fill a slot and the checks of givers' formulas are worked out for their own sake (`want`).
- A shape with no value says nothing of one (`offersNewValue`): its menu, `=` and `/value` give the first.
- `inside` leaves out what has no box; `incoming`, `outgoing`, `from` and `to` are connections, never an edge with a slot.

## Sections

[Architecture](../../docs/topics/formulas.md#architecture) · [The language](../../docs/topics/formulas.md#the-language) · [The working](../../docs/topics/formulas.md#the-working) · [The functions](../../docs/topics/formulas.md#the-functions) · [The answers](../../docs/topics/formulas.md#the-answers) · [Writing one](../../docs/topics/formulas.md#writing-one) · [Showing one](../../docs/topics/formulas.md#showing-one) · [Agents](../../docs/topics/formulas.md#agents) · [What plugins give it](../../docs/topics/formulas.md#what-plugins-give-it) · [Resting on one](../../docs/topics/formulas.md#resting-on-one) · [Writing in place](../../docs/topics/formulas.md#writing-in-place) · [Suggesting](../../docs/topics/formulas.md#suggesting) · [Words](../../docs/topics/formulas.md#words) · [Issues](../../docs/topics/formulas.md#issues) · [Testing](../../docs/topics/formulas.md#testing)
