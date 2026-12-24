# Context evals

Context evals: what a change to how Claude works here (CLAUDE.md, a plugin, a tool) does to whole threads, measured on real changes from its history.
Related: [testing](testing.md), [rooms](rooms.md) ([every topic](../../CLAUDE.md#map)).

## Running them

- `mise run eval:context ARMS` runs every task three times on each arm (`main,short-map`), the arms interleaved, three runs at a time.
  A run that has a result already is skipped, so a pass that stopped goes on from where it was.
  A run cut short (a timeout, an error such as a usage limit) counts for nothing: the report leaves it out, and the next pass runs it again.
- `mise run eval:context:report` prints, per task and arm, the runs, the median of the tokens over the thread and their range, the requests and the score,
  then each arm against `main`: the change per task in the middle, and how often shuffled labels make a difference as big.
- `mise run eval:context:viewer` sends every run so far to OTel Desktop Viewer's evals (`otel-desktop-viewer import`).
  A pass sends them too when it ends, where the viewer is installed.
  There, each arm is a run, each task a case with its prompt and its key, and each run of ours a result, graded `key_files_found`.
  A result's input tokens are its tokens over the thread, and its steps are each request (the context it sent) and each tool call.
  Ids are stable, so sending again replaces what was sent.
  A task whose prompt or key changes becomes a new case there, and the old one stays, empty, till its run is deleted (`otel-desktop-viewer eval --delete <id>`).
- It's `scripts/context-evals/evals.py` (`run ARMS --runs=N --jobs=N --only=ID,ID --model=M --effort=E`, `report`, `viewer`).
  What it keeps is in `~/Library/Caches/InfiniteCanvas/context-evals`:
  `results/<task>.<arm>.<run>.json`, `logs/` the stream of each run, `viewer.jsonl` what was last sent to the viewer, and `clones/` while they run.
- Runs sign in with the token in `~/.claude-eval-token`, which the person makes with `claude setup-token` and saves themselves; it's never printed.
  A program a Claude app session starts can't use the app's sign-in.
- Every run is a real session at the model and effort the person works at (Opus 5.5 at max), on their subscription:
  a run of these tasks takes about 7 minutes and 4M tokens ($3 at API prices), so say what a pass will use, and wait for a yes, before starting one.

## A run

- A task (`tasks.json`) is a landed commit, picked for a few source files changed.
  Its prompt is the commit's subject as the change wanted, asking where it would be done (source files and functions, and why) without editing anything.
  Its score is how many of the three source files the commit changed most the answer names: coarse, as it can't tell a sharp explanation from a vague one.
- An arm (`arms.json`) is a shell command run in the clone's root (`$EVALS` is this folder),
  or `{setup, args}`: the command, and words added to `claude`'s (`{clone}` is the clone).
  `main` is the commit as it was, and `a+b` is both arms, in order.
  An arm applies on top of each task's old commit, so a change that has landed since is an arm too, joined to the next with `+`:
  after the short map, `short-map+outlines` against `short-map`.
- The run starts from the commit before the task's, cloned outside any checkout (so no other CLAUDE.md is read), with its remote removed,
  and the arm's change amended into that commit (so nothing shows as changed).
- It's `claude -p` with `--setting-sources project` (the clone's CLAUDE.md, rules and skills,
  none of the person's settings, memory or MCP servers), edits refused,
  every permission granted, `CANVAS_SOCKET` pointed at nothing (so no run reaches the person's app), and 25 minutes at most.
- A plugin in `.claude/skills` loads by itself only in a folder the person trusts, which a clone isn't: its arm adds `--plugin-dir`.

## What's measured

- Every request's usage, from the stream (`--output-format stream-json`): the context it carried, its input, cache read and cache write together.
  A request is counted once (by its message id), and a subagent's apart (`subagent_tokens`).
- `tokens` is the contexts summed: what the thread costs, and what fills windows.
  `peak` is the largest, `first` what a session starts with, then `requests`, `compactions`,
  `tools` (each tool's calls) and `returned_chars` (what each gave back), and `cost_usd` at API prices.
- A thread's tokens are mostly its context sent again: these tasks took 17 to 58 requests, from about 35k tokens at the first to 126k to 216k at the last.
  So a change that saves a little in every request saves it many times, and so does one that takes fewer requests.

## Reading the results

- Runs of one task on one version vary by up to two times (3.7M to 8.7M tokens on one): compare the medians of three runs or more, task by task.
- The report's change per task in the middle is the mean, over tasks, of the log of the arm's runs over `main`'s (geometric means), as a percentage.
  Its shuffle swaps which runs count as which arm, within each task, 20,000 times, and says how often a change as big comes out:
  only a small share says the difference is more than noise.
- A run's tools say where its tokens went: Bash's output (grep, sed) was most of what these runs read.

## What it found

- The short map (2026-12-22): CLAUDE.md's map cut from each topic's description to its name and a few words, 42,700 characters to 20,100.
  Over five tasks, three runs each, threads took 22% fewer tokens (shuffled labels made one as big 3% of the time), and found the same files in the same time.
  7,500 fewer tokens in every request is the map itself, about 7% of a thread; the rest was these runs reading less code, which the map doesn't explain.
  Claude opened the docs a little more often (8 times a run against 6), and read about as much of them.
- Outlines (2026-12-22, not landed): Swift's language server as a plugin, and a line in CLAUDE.md asking for a Swift file's outline before reading it.
  Over the same five tasks, three runs each, Claude asked for outlines in 14 of 15 runs, read more through Read and less through Bash,
  and found the same files a little faster; threads took 7% fewer tokens, which shuffled labels match 36% of the time, so no saving is shown.

## Testing

- No test runs it, as it calls Claude: `report` reads only what's kept, so it's tried without a model.
