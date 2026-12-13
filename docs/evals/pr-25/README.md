# Rooms: an eval for PR 25

2026-12-12, updated 2026-12-13. A copy of [the living doc](https://claude.ai/artifact/Lurij6U1BAQuDWnN6MLyzp) (private).

Two agents talk a product through. A third can only listen, and draws what they decide with PR 25's command line. Judges then read everything that happened and list where the tool got in the way.

**Where it stands:** the first four rooms turned up 45 gaps, and 39 are fixed in [pull request 33](https://github.com/zekenie/canvas/pull/33), on main with PR 25. The other six were the owner's to decide, each an issue below: the manual now shows how to draw three of them, one is built, one is left as it is, and one is open. The rooms themselves are in [pull request 34](https://github.com/zekenie/canvas/pull/34). The next run hasn't been held.

## How a round works

![The room, the judges and the climb: who hears, says, sees and uses what](how-a-round-works.png)

- **The talk is live.** Each line reaches the cartographer as it's said, even in the middle of a command. If it falls behind, lines pile up until it looks again.
- **The architect looks before speaking.** They get a picture of the board before each turn, and can pass the cartographer a private note. The cartographer can only answer by drawing.
- **The cartographer is a stranger.** It has the app, the `canvas` command and the skill that ships with them, in a sandbox. It knows nothing of this repository, so it trips where anyone's agent would.
- **Two models take turns drawing**, Sonnet and Haiku, so one model's habit isn't blamed on the tool.
- **Everything is kept:** the talk, every command and its answer, what the cartographer was thinking, and a picture of the board after every change.
- **The judges check each other.** One lists what was agreed without seeing the board, so the next can check the board against it. Another tries every complaint again on an empty board, so most gaps come with the scripts that show them.

## What the first four rooms found

Getting it all down was easy: 89% to 99% of what was agreed ended up on the board, and right. Drawing the API was harder, and so was making the board readable. They found 39 gaps, 12 of them in both runs and in different rooms. Six more came up while those were being fixed. All 45 are in [the ledger](../../../scripts/rooms/experiments/pr-25/gaps.json).

These were the worst of PR 25's own:

| Gap | What happened | Now |
| --- | --- | --- |
| G33 An endpoint couldn't both read and write a table | The second arrow was refused, though the manual said it draws another | Two arrows, told apart |
| G35 Words leaked into the route | `→ run id` drew the route as `/sync id`, with no warning | The answer says which words it didn't read |
| G26 A long body hid the route | The row showed `POST` and its fields, and no path | An API is as wide as its rows |
| G27 The manual read as if an API needs a server | Haiku didn't have one, so it drew every endpoint as a sticky note | The manual's example has no server |
| G5 Reference pills got in each other's way | An arrow ran through another arrow's pill, and a script couldn't move a pill once it was drawn | They stand in a column in the order of the rows, and a script can move one |
| G20 Deleting an endpoint left its pills behind | No script could name one to delete it | They go with the endpoint |
| G4 Keys into one column shared a single point | Their ends were drawn on top of each other | Each has its own line and end |
| G14 A rule over two columns had nowhere to go | `unique (job_id, number)` became a column called "unique" | A rule of the table, under its columns |

![Six of the gaps as the app drew them, before the fixes](what-it-found.png)

The canvas itself got in the way too. Arrows ran through cards and nothing said so, zoomed-out titles were cut short or vanished, and a frame couldn't be filled by the script that drew it. Those are fixed too.

Six gaps were choices about the product, so each went to the owner as an issue:

| Question | Where it stands |
| --- | --- |
| [#27](https://github.com/zekenie/canvas/issues/27) Should arrows go round the shapes in their way? | Left as it is. Long ones go to reference pills now, and a warning names what any other runs over |
| [#28](https://github.com/zekenie/canvas/issues/28) Should a column show its enum's values where it stands? | Open. The issue recommends showing them while the pointer is on the column's type |
| [#29](https://github.com/zekenie/canvas/issues/29) How does a board show which status follows which? | In the manual: a note for each status, and an arrow for each move |
| [#30](https://github.com/zekenie/canvas/issues/30) Can a table, database or API say it's kept, changed or new? | In the manual: a frame says it, titled New or Changes, with the tables in it |
| [#31](https://github.com/zekenie/canvas/issues/31) Can a table state a rule over several columns? | Yes. A line like `unique (job_id, number)` or `check (…)` is a rule, shown under the table's columns, and pasted SQL keeps its own |
| [#32](https://github.com/zekenie/canvas/issues/32) How does a board show the order of steps across endpoints and tables? | In the manual: the arrows of a story are numbered in their words |

## Making PR 25 better, round by round

1. **Hold the rooms and read the report.** It lists the gaps, worst first, with PR 25's own kept apart from the canvas's.
2. **Fix the worst few,** one commit each. A gap that's really a product choice waits for the owner.
3. **Run the old scripts on the new build.** No model is asked, so it takes seconds. A fixed gap should now answer as it ought to, and nothing that worked before should be refused.
4. **Hold rooms with ideas not used yet.** This is also the only way to test a fix to the manual. A fixed gap that comes back is called out, and when a round finds nothing worth fixing, stop.

The scores are alarms, not a way to compare two builds. One talk held twice, over two builds that answered every script the same, came out at 0% and 18% on the same measure. Step 3 is the proof that a build got better.

That step came out well for the first round. Of the rooms' 160 scripts, four that used to be refused now go in. Two that went in are now refused, and both were a cartographer's way round two of those four. Arrows over 1,000 long went from 18 to none.

![Slack for schools, drawn by the same scripts before and after the fixes: the long arrows across the board are now short ones to reference pills](before-and-after.png)

## The next run

Four rooms, each talking for twelve exchanges, on the fixed build: about 45 minutes and $30 of Claude usage. So far no room has tried a subboard, an API's server, a retired endpoint or what a deletion takes with it, and these ideas lead there. Two of them were tried briefly already; now they run in full, with the other model drawing.

| Idea | Who draws | What it should reach |
| --- | --- | --- |
| Appointments for a clinic that runs late | Sonnet | Another team's part on a board of its own, and an old API version kept working |
| A street's tool library, from someone who knows no software | Haiku | A rename that goes down to the last column |
| A market for small fishing boats, in full | Sonnet | One API calling another, and tracing what wrote a refund |
| Slack for schools, in full | Haiku | Two databases, and what goes when a student is deleted |

Build it from main, which has PR 25 and the fixes.

## What it can't see

- **The app used by hand.** Rooms only touch the command line. Pasting SQL or an OpenAPI file, New Version, dragging a key and folding a table are never tried.
- **Whether people would like it.** Everyone in the room is an agent. This says whether the tool keeps up with a design conversation, not whether a person would enjoy it.
- **What nobody happened to try.** Each report names the parts of PR 25 that no room touched, so silence isn't read as praise.

## Using it for something other than PR 25

An experiment is a folder: who is in the room, what each of them hears, says, sees and uses, the ideas, the judges' pages, and what to count. The engine knows nothing about boards or PR 25.

Two others were set up to check that: a retro with four people talking, and a design talk over a SQLite database in place of the canvas. Both ran on the same engine.

It lives in `scripts/rooms`, and [its README](../../../scripts/rooms/README.md) says how to start another.
