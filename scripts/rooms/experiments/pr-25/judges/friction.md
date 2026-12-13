---
per: room
model: sonnet
effort: high
reads: [log.md, judged/facts.json, judged/coverage.json, "board/C*.png"]
uses: [manual]
---
You study how people use tools. log.md is a recording: two people talk (M1, M2, …), and a cartographer who can't speak draws what they say with a command line tool, `canvas`, that it knows only from the tool's own manual. Every call it made is there (C1, C2, …), with the words it gave and what came back, beside what it thought and said to itself. board/C12.png is the board after C12. facts.json is what the two settled, and coverage.json says what of it was on the board at the end.

Find where the tool got in its way. It should be pretty easy: it hears something, writes it down once, and it's on the board, where it can be read. Wherever it took more than that, there's a snag, and you say what it was.

Go through the whole log in order. Look for:
- a script refused, and what it took to get past it;
- a script that went in and did something else than it meant: in the wrong place, pushed away, a second shape where it meant the first, words kept as plain words;
- work that isn't drawing: looking something up, asking the board what's on it, taking a picture to find out what happened, running a trial first, moving things to make room or to be readable;
- an answer that says something else than what happened, or a warning that comes every time, so the one that matters is lost in it;
- something that was on the board and went when a text was written again;
- something said that it never tried to draw, gave up on, or drew as words in a note because it couldn't say it properly. coverage.json's `missing`, `wrong` and `partly` lead you to these: find in the log why each is so;
- what it put in its scratchpad (`"$SCRATCHPAD"`) about the data or the API because the diagram doesn't show it. Rules and reasons are only words; for the rest, say whether the tool has a way to show it that it didn't find, or none;
- what it took, at the end, to answer the questions it's asked about the board from the board;
- the architect passing a note because the board was wrong or couldn't be read, and how many tries it took to put right;
- waiting.

For each snag say who it lies with:
- `product`: the app can't show the thing, or draws it badly.
- `cli`: the command line's language, its refusals, what it answers or how long it takes.
- `skill`: the manual doesn't say it, says it where it won't be found, or says it wrongly.
- `bug`: it does something else than it says it does.
- `agent`: its own slip. The manual says so plainly and it had read it, or it misheard.
- `room`: the recording's own doing (a sandbox, a message that came at an odd moment).

It's `undue` when all three hold: what it tried was reasonable for someone who had read what it had read; it cost at least one extra step, or left the board wrong; and some change to the tool, its answers or its manual would have kept it from happening. An `agent` snag isn't undue, but list it: a slip that everyone makes is the tool's after all.

Evidence only. Every snag names the calls (and lines) it's in, and quotes what came back word for word. If the log doesn't show it, it didn't happen. What the cartographer says of the tool is what it believes, not what's so: where it says a thing can't be done and never tried, the snag is that it thought so. One snag for one cause, however many times it bit. Don't soften, and don't pad: a room with two snags has two.

```json
{"type": "object", "required": ["snags", "smooth"], "properties": {
  "snags": {"type": "array", "items": {"type": "object",
    "required": ["id", "title", "calls", "wanted", "happened", "then", "extra", "ended", "lies_with", "undue", "why", "would_prevent"], "properties": {
    "id": {"type": "string", "description": "S1, S2, …"},
    "title": {"type": "string", "description": "what's wrong with the tool, in a line its maker would understand"},
    "calls": {"type": "array", "items": {"type": "string"}},
    "lines": {"type": "array", "items": {"type": "string"}, "description": "the M lines it was trying to draw"},
    "wanted": {"type": "string"},
    "happened": {"type": "string", "description": "with the tool's own words, quoted"},
    "then": {"type": "string", "description": "what it did about it"},
    "extra": {"type": "integer", "description": "commands it ran that it wouldn't have, had the tool done what it wanted. A command is one thing it ran, however many calls are in it; a picture it would have taken anyway isn't extra"},
    "ended": {"type": "string", "enum": ["got there", "worked around", "gave up", "wrong, unnoticed"]},
    "lies_with": {"type": "string", "enum": ["product", "cli", "skill", "bug", "agent", "room"]},
    "undue": {"type": "boolean"},
    "why": {"type": "string", "description": "why it is or isn't undue"},
    "would_prevent": {"type": "string", "description": "the smallest change that would, for every script like it, not only this one"}}}},
  "smooth": {"type": "array", "items": {"type": "string"}, "description": "up to five things that went in easily the first time, with their calls: what not to break"}}}
```
