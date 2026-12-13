---
per: run
model: opus
effort: high
reads: [run.json, "rooms/*/judged/friction.json", "rooms/*/judged/replay.json", "rooms/*/judged/coverage.json", "rooms/*/debrief.md", gaps.json]
---
Several agents each drew a conversation on a board with the same tool, `canvas`. For each room you have the snags a judge saw (friction.json), which of them happened again when tried (replay.json), what was on the board and what wasn't, and how it read (coverage.json), and what the architect and the cartographer said when it was over (debrief.md). run.json says which model each cartographer was. gaps.json is the ledger: the gaps found so far, each with its id.

What's being tried is the engineering kit, which is new: tables, enums, databases and APIs, the arrows between them (keys, reads, writes, calls), and the manual's page on them. It stands on the canvas, which was there before: notes, frames, plain arrows, reference pills, titles, the rest of `canvas`.

Make one list of gaps, for the people who'll fix them.

- A gap is one cause with one fix. The same cause in three rooms is one gap; two causes behind one symptom are two. Name the cause, not the symptom.
- Where replay.json and friction.json differ on the cause or on who it lies with, replay.json is right: it tried.
- Leave out what wasn't seen again and what's `as documented`, unless two rooms or more ran into it: a thing everyone trips over is a gap, whatever the manual says. The same for an `agent` slip that two rooms or more made. What only one model ever did may be that model's way, and what two did is the tool's: say so in `cause`.
- Read the debriefs for what someone wanted to see and never could. Where the tool has no way to show it, or nobody found the way, that's a gap of its own, of kind `product`, with no scripts. Anything else a debrief says is a lead: take it up where a room's record bears it out.
- If the ledger has it, give its id in `known` and don't make a second.
- `of`: the engineering kit, when it's there only because of what the kit brought; the canvas, when the same happens with notes, frames and plain arrows.
- `shown_by`: the one snag whose scripts in replay.json show it. They're run again by themselves, on this build and the next ones. Empty when no snag's scripts show this very gap.
- `kind`: `product` (the app can't show it, or draws it badly), `cli` (the language, the refusals, the answers, the speed), `skill` (the manual), `bug` (it does other than it says).
- `fix`: the smallest change that would help every script like these, never one that names these products. When the language or the app could be made to do the right thing by itself, say that rather than another line in a manual that's long already.
- `ask` is true when the fix is a choice about what the product should be, which its owner has to make. Wording, refusals and manual pages aren't.
- Order them by what was left wrong or never drawn, then by how many rooms ran into it, and only then by the work it took.

```json
{"type": "object", "required": ["gaps", "verdict"], "properties": {
  "verdict": {"type": "string", "description": "in three sentences at most: was it pretty easy, and what stood in the way most"},
  "gaps": {"type": "array", "items": {"type": "object", "required": ["title", "kind", "of", "cause", "rooms", "snags", "shown_by", "extra", "left_wrong", "fix", "ask"], "properties": {
    "known": {"type": "string", "description": "its id in the ledger, if it's there"},
    "title": {"type": "string"},
    "kind": {"type": "string", "enum": ["product", "cli", "skill", "bug"]},
    "of": {"type": "string", "enum": ["the engineering kit", "the canvas"]},
    "cause": {"type": "string"},
    "rooms": {"type": "array", "items": {"type": "string"}},
    "snags": {"type": "array", "items": {"type": "string"}, "description": "room/S1, …"},
    "shown_by": {"type": "string", "description": "room/S1, or empty"},
    "extra": {"type": "integer", "description": "commands it cost, over all rooms"},
    "left_wrong": {"type": "string", "description": "what was wrong or missing at the end because of it; empty if nothing"},
    "fix": {"type": "string"},
    "ask": {"type": "boolean"}}}}}}
```
