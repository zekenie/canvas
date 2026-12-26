# Pull requests as boards

The eval of the [canvas-pr](../../.claude/skills/canvas-pr/SKILL.md) skill. An agent is handed a real pull request and asked to show it on an empty board as a high-level diff; what it draws and says is marked against what the pull request really changes. Each is done twice, by an agent with the skills the app carries (`with`) and by one with canvas-pr taken out of them, and canvas-github, which sends to it (`without`), so the numbers say what the skill adds, not what the model can do anyway.

```
python3 prs.py run   --app build/InfiniteCanvas.app        # drawn, read, judged, marked, and sent to OTel Desktop Viewer
python3 prs.py judge RUN                                   # the boards of a run, read and judged again
python3 prs.py grade RUN                                   # marked again by the graders as they are now: no model
python3 prs.py send  RUN                                   # put into OTel Desktop Viewer again
python3 test_grading.py                                    # the graders on an invented pull request: a second
```

They're tasks too (`mise run eval:pr-boards`, `eval:pr-boards:judge`). A run needs Claude Code signed in, `gh` signed in the first time (the pull requests are kept beside the runs after that), and a worktree's build: the main checkout's is the person's own app. `--skills DIR` tries skills put together by `./build.sh agents DIR`, so a change to a page needs no build. `--cases`, `--arms`, `--repeats`, `--model` and `--effort` say how much of it to do. `--keep RUN` takes over what an earlier run drew with the very same skills, build and model, and only judges it again, among the rest: after a change to canvas-pr's pages that's the whole arm without them.

A run is a folder in `~/Rooms/pr-boards` (`ROOMS_HOME`): `report.md`, and for each drawing its board, pictures, every call of `canvas`, the reply and each mark with why. A drawing's folder has a name that says nothing, since whoever draws or judges one is told where it is; `report.md` says which is which, and names any that weren't drawn or judged. Started again with the same `--name`, a run goes on with what isn't done, and is refused with other settings or another build.

Each drawing has a hidden copy of the app to itself, `--at-once` of them at a time (4), and each has an icon in the Dock. Quit one and its drawing fails; starting the run again by its `--name` draws it again.

## The cases

`cases/<repository>-<number>.json` is a pull request by its commits, and the facts a drawing of it is marked by, in the marks a board has. None of its code is here.

- `must`: what a good board can't leave out, on whichever of its boards. `+ [refunds]` is a new table or class (for a class, a row of a card that lists several will do), `- orders.refund_note` a column that goes, `~ POST /orders` an endpoint that stays and changed. ` | ` parts the names one thing may fairly go by.
- `arrows`: the calls, reads and writes that tell the change. What a method newly calls under a line that didn't change is one of these and not a `must`: it has no mark to have. `not`: private helpers, which are no contract.
- `quiz`: what someone should be able to say after seeing the picture. Ask nothing a board of contracts couldn't show. `none: true` where the right answer is that there's none: a board says that by showing none, so "It doesn't say" is right, whatever the judge makes of it.
- `draws: false`: no contract changes, and the right board is an empty one.
- `held_out: true`: nobody had read it when the skill was written. Its facts were taken from the code by one reader and checked by another. When a page of the skill changes because of what a held-out case showed, the case is known from then on: mark it so, and add another.

To add one, write its `repo`, `number`, `base` (where the branch left main) and `head`, and take the facts from the code, never from what an agent drew. Leave out a pull request two fair readers would answer differently (is a default an operator sets a contract? a method only one class calls?): it marks the reader's taste, not the skill.

## The marks

| | by | passes at |
|---|---|---|
| **contracts** | `grading.py` | 80% of `must` there, with the right mark |
| **marks** | `grading.py` | 95% of the board's marks borne out by the diff, on the side they say, and none private |
| arrows | `grading.py` | 60% of `arrows` there, cut where they're cut |
| **tidy** | `grading.py` | only the kit's shapes (and the pills its arrows may go to), nothing overlapping or with a warning; subboards only for more than 8 cards in all, none of them empty, and 12 at most on each board |
| **reader** | a model that sees only the pictures, a subboard's among them | 75% of the quiz |
| glance | the same, before it opens a subboard | says what the pull request does |
| legible | the same | nothing it couldn't read |
| **reply** | a model with the pull request | says what the change means and what's left out, and nothing false |

A `+` is borne out by its name on an added line, a `-` on a removed one, and a `~` on either, or on a line that a changed one stands under (its method's, its class's). What can't be told is left alone: an endpoint that changed, or a row that shows what it was, by a file that never names it. Only names are held against the diff: a wrong verb or type on a right name is caught where `must` has it, and nowhere else.

`pass`, the first grade, is all the bold ones, and nothing passes that wasn't judged. A case with nothing to draw is marked by its empty board and its reply alone. The bars were set before the first run, and aren't moved to make one pass.

## Someone else at the keyboard

`--by hand` runs no agent: each piece of work is written as a page (`task.md`, then `reader.md` and `judge.md`), and the run goes on once its answer is beside it, as it is then. Drawings go out `--at-once` at a time, since each has an app of its own, and what's to be read and judged all together. That's how to try another agent, or a person. `--agent` says who in the viewer, and what it cost can be put in the job's `result.json`.

## Making the skill better

Read the failures, not the means: `grades.json` says what was missing or wrong, and `board/end.png` shows it (`end-<title>.png`, a subboard's board). Fix the page for the kind of change, never for the pull request, and run the cases it touches and the held-out ones again (`--skills DIR --keep RUN`, and `--note` to say in the viewer what the run tries). A page that got longer and no better goes back.
