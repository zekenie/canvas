---
paths:
  - "Sources/ProseMaps/**"
  - "Tests/ProseMapsTests/**"
---

# Prose maps

Prose maps: which words of a text in plain words say which part of a text in a lower language (a JSON Schema, code, a query, data), asked of the model; targets, maps, the service, the request, and their tests.

Related: [language models](language-models.md), [types](types.md), [drawing](drawing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Prose maps](../../docs/plugin-system.md#prose-maps).

Details: [docs/topics/prose-maps.md](../../docs/topics/prose-maps.md), 8k characters. Search it for the names you're changing (`grep -n LinkRole docs/topics/prose-maps.md`); don't read it whole.

## Don't break

- One legend for every target: `LinkRole` `.element` (something the target has: a field, a function) or `.rule` (something it keeps: a bound, a condition).
- Give the model the texts as it reads them; a reader that draws other text moves the ranges itself (`MentionReading.drawnRange`).
- A reader whose readiness changes without a commit (a sync's `NO_CHANGE`) calls `editor.setNeedsDisplay()`, so its frame asks.
- `scripts/schema-prompts/highlight_evals.py` reads the frame and the settings out of ProseMapPrompt.swift and the schema's guide out of SchemaPrompts.swift, so the evals ask what ships.

## Sections

[Architecture](../../docs/topics/prose-maps.md#architecture) · [Testing](../../docs/topics/prose-maps.md#testing)
