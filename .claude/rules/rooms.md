---
paths:
  - "scripts/rooms/**"
  - "docs/evals/**"
---

# Rooms

Rooms: evals that give nobody a task. Agents talk a product through, one of them draws it on a board with `canvas` as it hears them, and judges read the record for what got in the way; each gap they find keeps the scripts that show it, so the next build is tried against them without a model.

Related: [command line](command-line.md), [build](build.md) ([every topic](../../CLAUDE.md#map)).

How to hold one, who is in a room, the judges and the round (run, fix, replay, run) are in [scripts/rooms/README.md](../../scripts/rooms/README.md). What an experiment found is written up for people in `docs/evals/<name>/README.md`, its pictures beside it ([the engineering kit's](../../docs/evals/pr-25/README.md)): a copy of a doc, so change both.

## Architecture

- `rooms.py` is the engine (`run`, `replay`, `judge`; tasks `eval:rooms`, `eval:rooms:replay`, `eval:rooms:judge`, never run by `./test.sh`). It knows no role, board or product. A role is four lists in `experiment.json` (`hears`, `says`, `sees`, `uses`), and what a role is told of the room's mechanics is written from them (`Experiment.contract`), so no prompt repeats it.
- `sessions.py` is one live Claude Code session (`Session`, what's heard goes in between two tool calls) and one question with an answer held to a schema (`ask_once`). Every session is a stranger: none of the person's CLAUDE.md, memory, settings, hooks, plugins or MCP servers, and a clean environment. Keep it that way: an agent that knows the app from the inside walks past the gaps.
- `worlds/canvas.py` is all that knows the app: a hidden copy of the build for each room, with a board and a socket of its own, `canvas` on the PATH recorded (`worlds/recorded/canvas`), a sandbox that reaches that socket alone, and pictures by `canvas capture`. It refuses the main checkout's build, which is the person's own app. Another thing to try is another file in `worlds/`.
- `judging.py` gives each judge a desk with what its page says it reads and nothing more; a snag that `replay` can't make happen again doesn't count.
- A run is a folder in `~/Rooms/<experiment>` (`ROOMS_HOME`), never in the repository. What is kept here of the runs is the ledger, `experiments/<name>/gaps.json`: a gap's id, title, what it's a gap `of`, its cause, scripts and what they should come to, the runs that met it, and once it's closed `state`, `now`, `fixed_in` and `commits` (a pull request's own commits: main has them squashed). A gap the owner decides has `ask` and, once filed, its `issue`; one they leave as it is has the `state` `left`, its `now` saying what there is instead.
- Python 3.9 and the standard library, as the skills' tools are.

## Testing

Nothing runs it in `./test.sh`: it needs the app, the network and tokens. After changing it, hold a short room (`--rooms tideline --exchanges 4`) and read its `report.md`; after changing a judge's page, `judge RUN --from <judge>` on a run that's there.
