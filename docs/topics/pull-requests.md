# Pull requests as boards

The canvas-pr skill draws a pull request, a branch or a commit as a diff of its contracts, and `scripts/pr-boards` is its eval.
The skill is pages alone, with no tool of its own: an agent reads the change with `gh` or `git` and draws it with `canvas draw`.

Related: [engineering](engineering.md) (the cards and their marks, which the skill draws with),
[command line](command-line.md) (`canvas draw`, `canvas capture`, and the canvas skill it builds on),
[ingest](ingest.md) (`ingest --commit` draws a whole commit's code; this draws only what a change does to it),
[rooms](rooms.md) (the sessions and the hidden copies of the app the eval runs in), [build](build.md) (the skills the app carries)
([every topic](../../CLAUDE.md#map)).

## Architecture

- **What is drawn** is a contract: what something else relies on, a caller, a client, a script, rows already stored.
  Tables, columns and a status's values are a `table`, HTTP endpoints an `api`, and what other code calls a `class`:
  public methods, jobs, GraphQL operations, a command line's commands.
  How a method works inside, private helpers, tests, docs, copy, styling and generated files are left out, however many lines they take.
  A pull request that changes no contract gets an empty board and a reply that says so.
- **Two scripts for a board, never one**: a script says a card once, and a row's `~` keeps what it was only when it was there before,
  so the skill draws what was there and then the change over it.
  A row that changed is one `~` line (`- name` and `+ line` would show only the old name as what it was).
- **A big pull request is split into subboards.**
  Over twelve cards, the board keeps the few its parts share and has a subboard for each part, with an arrow to what it uses.
  Ten is what someone takes in at once, and what fits on one board stays there: a subboard hides what's in it, and its card shows none of the marks inside,
  so its arrow's words say what changes there.
  The cards are counted in a step of their own, before anything is left off:
  told only that ten is the most, agents cut every big pull request to ten, a feature's new jobs among what they dropped.
  Told to count, two in seven still did, one of them over an eleventh card (so twelve is the most),
  and each said in its reply what it hadn't drawn (so the reply's line on that is held to the same rule).
  The page asks for the list in a file. Nineteen in 46 wrote one, and the others' boards were as complete: it's the counting that does it.
  The number is a choice, not where a board stops being read: five of 13 to 17 cards were read as well as any.
  What one card is is said too: an agent had folded eight jobs into one, a row each, to stay under ten, and a reader couldn't say what they did.
  An arrow out of a part is drawn twice, on top from the subboard and inside from the card that does it,
  where it goes to a pill, as any arrow across boards does ([command line](command-line.md)).
  Told of the one inside in an aside, agents left it out 10 times in 38, and nothing then said which card it was;
  told that the arrow is drawn twice, and to look for both, once in 67.
  A pill cuts a name of more than thirty letters or so, so a card that parts point to is titled without its modules.
  One into a part goes to its subboard, and its words name the card it reaches there, which nothing else on either board says.
  An arrow between a part and a card that stays says `diff: added` itself, as neither end has a mark to give it: of 16 drawn before the page said so, one did.
- **Marks are what changed for a caller.**
  A method whose body changed and whose line didn't has none: the arrow it gained or lost is what changed.
- **The reply holds what a board can't**: what the change means, what to look at twice (with `file:line`), and what isn't drawn.
  The meaning comes first: on split boards, six replies in ten opened with where things are, and one in 16 since the page says so.
  It's two hundred words at most, as each sentence is one more that can be wrong: in eight of the ten pull requests
  that had both, the replies with something false in them were the longer ones.
  It's read back against the code it points to, and for each "only", "always", "until" and number, which claim there's no other case:
  two in three of what a judge found false were one of those. On the same ten pull requests, 42 replies in 56 had nothing false in them before that,
  and 12 in 14 since.
  The skill puts no note, legend, frame or color on the board.
- The pages are `.claude/skills/canvas-pr/SKILL.md` and `reference/examples.md` (the shapes a change comes in),
  written for any agent, so they name no one agent's tools, and carried by the app with the others (`AGENT_SKILLS`, [build](build.md)).
- **The eval** (`scripts/pr-boards/prs.py`; tasks `eval:pr-boards`, `eval:pr-boards:judge`, `eval:pr-boards:test`; its README says how to run one)
  hands an agent a real pull request, by its commits, and asks for it on an empty board, in the words a person would use.
  It does so twice, with the skills the app carries and with canvas-pr taken out of them, so the numbers are what the skill adds.
- A case (`scripts/pr-boards/cases`) is the pull request's commits and the facts of it: what a board can't leave out, the arrows that tell the change,
  the private helpers that are no contract, and a quiz.
  `held_out` cases were read by nobody before the skill was written; one a page was changed for is known from then on.
  A question whose right answer is that there's none says so (`none`), and there "It doesn't say" is right by the code:
  a board says there's none by showing none, and judges left to decide went both ways.
- `grading.py` marks a board with no model, from `canvas query '*'`, the case and the diff: contracts, marks, arrows, tidy.
  A subboard's cards count as the board's own; tidy holds each board by itself, and refuses subboards for as few cards as one board holds.
  An arrow into a part is one to the card its words name.
  Two names whose modules differ are two things (`Invoices::SyncService`, `Refunds::SyncService`), though a board may leave a module out.
  A class or a job counts where it's a row of a card that lists several, as on a card of its own, and a card that stays is changed where a row of it is.
  A value a status may have now is added where the rule that lists its values says it and didn't before.
  A mark is borne out when its name is on an added line (`+`), on a removed one (`-`), or, for one that says changed (`~`),
  on either or on a line that a changed one stands under (`over`: the method it's in, the class).
  An endpoint that changed, or a row that shows what it was, is left alone when the diff never names it: the change is in a file far from it.
- Two judges read what code can't: one sees the pictures alone, says what the pull request does from the board that opens (`glance`: a subboard hides),
  then answers the quiz from all of them, a subboard's too. The other has the pull request and marks what the first said, and the reply.
  Neither is told which skills the board was drawn with, and a drawing's folder has a name that says nothing (`nameless`): `report.md` says which is which.
  A drawing that wasn't judged can't pass, and a run is gone on with only as it began: the same settings, the same build.
  `--keep RUN` takes over what another run drew where the agent read the very same pages (`digest`), so a change to canvas-pr draws one arm;
  what's kept is judged again among the rest, by the judges as they are now.
- It borrows rooms' `sessions.py` and `worlds/canvas.py`: a stranger of a session, and a hidden copy of a worktree's build with a board and a socket of its own.
- **Results go to OTel Desktop Viewer** as an eval run for each arm (`evaluation` `pr-boards`, `prompt_variant` with or without canvas-pr):
  each drawing's marks, reply, board as text, tokens and cost, with every call of `canvas` as a step.
  Its session exports its own traces there too, under a trace id the run chooses (`TRACEPARENT`), so a result opens on what the agent did.
  A result's first grade is what the viewer counts as passed: `pass`.

## Testing

- `SkillTests` draws every example of the skill's pages, a section on a board of its own: nothing warned of, nothing pushed.
  The first half of a section's scripts is what was there and leaves no mark; each of the others, the change, adds some.
- `python3 scripts/pr-boards/test_grading.py` holds the graders to an invented pull request:
  a good board gets full marks, and each way of being wrong loses its own.
  It also refuses a name of any case's in the skill's pages, which would hand an agent its answer.
- The eval itself is never run by `./test.sh`: it needs the app, the network and tokens.
  `--by hand --no-send` runs all of it but the agents, whose answers can be written by a script, which is how to try a change to `prs.py`.
