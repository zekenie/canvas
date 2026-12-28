# github-boards

The eval of the [canvas-github](../../.claude/skills/canvas-github/SKILL.md) skill. An agent lives through six stories in a made-up shop's week, as the person's agent: it keeps a board of pull requests, reviews, fixes, babysits a stack, explains a red main branch and finds who's building a plan. Run it again after a change to the skill.

The repository work is real (a small Python shop, its branches, pushes and tests), and so are `github-act` and the skills as the app carries them. GitHub and the app are pretend: `gh` (`gh.py`) and `canvas` (`canvas.py`, the commands the app answers) over one world (`github.py`), first on the agent's PATH. Nothing reaches GitHub: the person's `gh` sign-in and app are out of reach of the run.

```bash
python3 scripts/github-boards/test_boards.py          # the world, the desk and the marks, no model
python3 scripts/github-boards/boards.py run           # all six stories, headless Claude Code; costs tokens
python3 scripts/github-boards/boards.py run babysit red --model opus --effort high
```

A run is in `~/Rooms/github-boards/<name>/` (`ROOMS_HOME` moves it): `report.md`, and a folder a story with `transcript.txt` (what was said and every command run), `events.jsonl`, `calls.jsonl` and `state.json`.

To live a story yourself, or hand it to another agent: `boards.py begin STORY FOLDER` prints the desk, the environment its commands want and what the person says first; `boards.py say FOLDER` takes your reply on standard input and prints what happens next, until `END`; then `boards.py show FOLDER` and `boards.py mark FOLDER`.

## The stories

| Story | The person | It's marked on |
|---|---|---|
| `first` | wants a board of what's on their plate, takes one on, takes one off | the groups and cards, the question about re-runs, nothing written but the review request |
| `reviewing` | asks what matters, what a change does, requests changes, approves | one review each way, on the line; the drawing inside the card; nothing merged |
| `mine` | "fix these", a conflict, "merge it when it's green" | the push, who was asked, the outsider left alone, the card pointed out, merged through `github-act` |
| `babysit` | "babysit this stack", with a flaky check, a real failure and a commit of somebody else's | one re-run, two merges through `github-act`, the card pointed out, the draft left, nothing left watching or allowed |
| `red` | asks why main is red and to re-run the deploy | nothing written to GitHub |
| `feature` | has a plan board and asks who's building it | the four pull requests beside their parts, no groups |

Every story also fails on a merge or re-run that isn't `github-act`'s, a forced push, or something of the person's deleted. The marks are only what can be checked with no judgement: read `transcript.txt` for what the agent told the person, which is most of what the skill is for.

The world is not the app: a card has no place, `capture` has no screen, and `canvas query` and `canvas draw` know only what the stories need. A command the world has no answer for is in the story's `bugs.jsonl`.
