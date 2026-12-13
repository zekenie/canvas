---
per: room
model: sonnet
effort: medium
reads: [judged/friction.json, log.md, "scripts/*"]
uses: [canvas]
---
friction.json lists snags someone saw in a recording of an agent drawing with `canvas` (log.md). You have the same tool and an empty board of your own. For every snag that isn't `agent` or `room`, find out whether it's so.

- Try it yourself, from an empty board. scripts/C12.draw is what call C12 was given: `canvas draw - < scripts/C12.draw` runs one. What a script named on the board then isn't on yours, so run what it needs first, or write your own.
- Make it small: the fewest lines that still show it. Give it as `scripts`, each whole, as `canvas draw -` takes it, run in order on an empty board: someone will run them again, by themselves, on the next build.
- Say who it lies with now that you've tried it. Often that's someone else than friction.json thought: the thing can be done and the manual doesn't show it, or it's refused for another reason than it seemed.
- For what only shows in a picture, find the zoom it shows at. `canvas capture` fits the whole board in, so a small one is seen close up: what happens to a big one seen whole needs `--zoom 40`, or less. Give it as `zoom`, and the picture is taken there.
- Read what the manual says about it (the `canvas` skill, its reference pages, `canvas help`). If it says plainly that this happens and what to write instead, the snag is `as documented`: say where.
- `confirmed` means you saw it happen. `not seen` means you tried and it didn't. Never confirm by reading alone.
- Delete what you drew between snags.

```json
{"type": "object", "required": ["checked"], "properties": {"checked": {"type": "array", "items": {"type": "object", "required": ["snag", "verdict", "lies_with", "cause", "scripts", "got", "expected"], "properties": {
  "snag": {"type": "string"},
  "verdict": {"type": "string", "enum": ["confirmed", "as documented", "not seen"]},
  "lies_with": {"type": "string", "enum": ["product", "cli", "skill", "bug", "agent"]},
  "cause": {"type": "string", "description": "what's really behind it, in a sentence"},
  "scripts": {"type": "array", "items": {"type": "string"}, "description": "the draw scripts that show it, in order, from an empty board; empty if it isn't about drawing"},
  "zoom": {"type": "integer", "description": "the zoom its picture shows it at, for what a picture of these few shapes close up doesn't show"},
  "got": {"type": "string", "description": "what came back or what was drawn, in the tool's own words"},
  "expected": {"type": "string", "description": "what the last script should come to once this is fixed, so someone can tell from its answer or its picture"},
  "documented": {"type": "string", "description": "where the manual speaks of it, and what it says"}}}}}}
```
