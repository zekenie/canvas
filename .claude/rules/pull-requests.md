---
paths:
  - ".claude/skills/canvas-pr/**"
  - "scripts/pr-boards/**"
---

# Pull requests as boards

The canvas-pr skill: a pull request, a branch or a commit drawn with the engineering kit as a diff of its contracts (tables, columns, endpoints, public methods, commands), what it adds, removes and changes marked where it stands; and its eval, `scripts/pr-boards`, which has agents draw real pull requests with the skill and without it and marks the boards.

Related: [engineering](engineering.md) (the cards and their marks, which the skill draws with), [command line](command-line.md) (`canvas draw`, and the canvas skill it builds on), [ingest](ingest.md) (a whole commit's code, not only what it changes), [rooms](rooms.md) (the sessions and hidden apps the eval runs in), [build](build.md) (the skills the app carries) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/pull-requests.md](../../docs/topics/pull-requests.md), 9k characters.

## Don't break

- Every pull request the skill draws as an example is invented, a `##` section of `draw` blocks: what was there, then as many again for the change over it (one each, or one a board for a change split into subboards). `SkillTests` draws each section on a board of its own and wants no warning, nothing pushed, and marks from the second half alone.
- A real pull request is never an example, a name or a hint in the skill's pages: the eval's cases are real ones, and would leak.
- A case holds facts and commits, never the pull request's code: the repository is public, and the code isn't ours. What's fetched and what's drawn stay in `~/Rooms/pr-boards` (`ROOMS_HOME`).
- A case's facts come from the code, never from a board an agent drew, and the bars aren't moved to make a run pass.
- A judge isn't told which skills a board was drawn with.
- `./test.sh` never runs the eval: it needs the app, the network and tokens. `python3 scripts/pr-boards/test_grading.py` tests its graders in a second.

## Sections

[Architecture](../../docs/topics/pull-requests.md#architecture) · [Testing](../../docs/topics/pull-requests.md#testing)
