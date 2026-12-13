# Rooms

An eval where nobody is given a task. Two agents talk something through, a third listens and works with the tool being tried, and judges read what happened. It finds what's hard about a tool when you're busy with something else, as a list of gaps, each with the scripts that show it, so the next build can be tried against them.

```
python3 rooms.py run    pr-25 --app build/InfiniteCanvas.app   # conversations, held and judged
python3 rooms.py replay RUN   --app NEW                        # what they drew, and each gap, on a new build: no model, seconds
python3 rooms.py judge  RUN   --from friction                  # judged again from that judge on, by the judges as they are now
```

They're tasks too (`mise run eval:rooms`, `eval:rooms:replay`, `eval:rooms:judge`). The build has to be a worktree's: the main checkout's is the person's own app. A run is a folder in `~/Rooms/<experiment>` (`ROOMS_HOME`); start with its `report.md`. Every session is the person's own Claude Code, and it costs: `--rooms one --exchanges 4` is a cheap try. `--set cartographer.model=opus` changes a role for one run.

What the first experiment found, with pictures, is in [docs/evals/pr-25](../../docs/evals/pr-25/README.md).

## Who's in a room

`experiment.json` gives each role four lists, and the engine knows nothing else about it:

| | hears | says | sees | uses |
|---|---|---|---|---|
| idea holder | talk | talk | | |
| architect | talk | talk, notes | board | |
| cartographer | talk, notes | | | canvas, scratchpad |

- **hears**: a line reaches whoever hears its channel as it's said. Someone in the middle of something is handed it between two commands, so lines pile up while they're busy, and nothing more is done about pace.
- **says**: the first channel is out loud. Any other is what a role writes between its tags (`<notes>…</notes>`).
- **sees**: pictures of it before each turn, once those who can change it have gone quiet or `patience` seconds have passed.
- **uses**: the thing itself, in a sandbox that reaches that and nothing else. A `scratchpad` is a file of the role's own, for what doesn't belong in the work: nobody in the room sees it, and it's kept with the room.

A role is a stranger to this repository: none of its CLAUDE.md, memory or files, and no plugins but the app's own skills. An agent that knows the app from the inside would walk past the gaps. Where a role names several models the rooms take turns, since what only one model trips on may be that model's way.

## The judges

Pages in `judges/`, asked in order. Each says on top what it reads, and gets a desk with that and nothing more.

1. **facts** hears the talk alone and lists what was settled. It never sees the board.
2. **coverage** checks the board against that list, and says what stops you reading the board.
3. **friction** goes through the log for snags, each with its calls and the tool's own words, and who it lies with.
4. **replay** tries each snag again on a board of its own. What doesn't happen again doesn't count.
5. **merge** makes one list of gaps for the run, against the ledger (`gaps.json`), where a gap keeps its id from run to run, and says which are the new thing's and which were there before it.

Then no model is asked: each gap's scripts are run once more by themselves, and the report says what they came to, with a picture. `score.py` counts the numbers, and the report names what no room ever tried (`covers`), so silence doesn't read as praise.

## Making it better, round by round

1. `run`, and read the report. A gap marked the owner's to decide goes in a GitHub issue, with its number on the gap in the ledger (`"issue": 27`), and waits for them. One they leave as it is gets `"state": "left"`, and `now` says what there is instead.
2. Fix the worst gaps, one commit each, and build beside the old build.
3. `replay` the run on the new build. A fix stays when its gap's scripts come to what they should (look at the picture when it's about looks), and no script that went in is refused. Put `"state": "fixed"` on the gap in the ledger: a run that meets it again says so.
4. `run` with ideas the last round didn't use. When one finds nothing new worth a fix, stop.

A gap in the manual has no script that could show it fixed: only a room can. `./build.sh agents DIR` puts the skills together without compiling, and `run … --skills DIR` gives them to the rooms in place of the build's own.

The numbers are alarms, not a way to compare two builds: one talk held twice over two builds that answered all its scripts alike came out 0% and 18% only words. What says a build is better is step 3, and a fixed gap that nobody in step 4 meets again.

## Another experiment

Copy `experiments/pr-25` without its `gaps.json`, and change `experiment.json`, `roles/`, `ideas/`, `judges/` and `score.py`. What the engine takes for granted:

- The roles on the `floor` take turns in that order (a name may come twice), and may pass by saying nothing. It's over when all of them say it is in one round. Everyone else works as they hear, and can't speak.
- An idea is one page, put where a role's page says `{{idea}}`. A file beside it with its name is where the room's work starts from (`ideas/homeroom.canvasboard`).
- What's seen is pictures.
- Two judges are known by name. `replay` answers with `scripts` and what they're `expected` to come to for each `snag` (and the `zoom` it shows at, if that matters); `merge` names the snag that shows a gap (`shown_by`), the gap's id if the ledger has it (`known`), and what it's a gap `of`.

One about something other than the app needs a world: a file in `worlds/` with a `World`, as `worlds/canvas.py` has. Its head says what the engine asks of one.
