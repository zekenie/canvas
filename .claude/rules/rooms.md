---
paths:
  - "scripts/rooms/**"
  - "docs/evals/**"
---

# Rooms

Rooms: evals that give nobody a task. Agents talk a product through, one of them draws it on a board with `canvas` as it hears them, and judges read the record for what got in the way; each gap they find keeps the scripts that show it, so the next build is tried against them without a model.

Related: [command line](command-line.md), [build](build.md) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/rooms.md](../../docs/topics/rooms.md), 3k characters. Search it for the names you're changing (`grep -n judge docs/topics/rooms.md`); don't read it whole.

## Don't break

- `rooms.py` is the engine (`run`, `replay`, `judge`; tasks `eval:rooms`, `eval:rooms:replay`, `eval:rooms:judge`), never run by `./test.sh`: it needs the app, the network and tokens.
- A role is four lists in `experiment.json` (`hears`, `says`, `sees`, `uses`), and what a role is told of the room's mechanics is written from them (`Experiment.contract`), so no prompt repeats it.
- `judging.py` gives each judge a desk with what its page says it reads and nothing more; a snag that `replay` can't make happen again doesn't count.
- A run is a folder in `~/Rooms/<experiment>` (`ROOMS_HOME`), never in the repository.

## Sections

[Architecture](../../docs/topics/rooms.md#architecture) · [Testing](../../docs/topics/rooms.md#testing)
