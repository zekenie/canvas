# Agent turn checkpoints and rewind

Claude Code session `8d878990-936d-45d2-ad71-f3554083d731`, 2026-12-20 21:30 to 2026-12-20 22:17 UTC, on `claude/suspicious-mirzakhani-f2ea04`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-20 21:30] USER:
when you use this thing with a coding agent, i often find the need to say 'not like that try again like this' but it has no ability to rewind. this is a core capability it needs. i know we have an undo stack in the app, does the cli expose it to the agent? if not it should. it should also be able to checkpoint its turns and rewind to previous turns.

[2026-12-20 21:37] ASSISTANT:
Got what I need from the code; checking where the canvas skill teaches the loop, then I'll write up the answer and a plan.

[2026-12-20 21:39] ASSISTANT:
**No.** Each `canvas draw` or `canvas apply` lands as one step of the app's undo, so you can ⌘Z it. But no `canvas` command can reach the undo history. All the canvas skill tells the agent is that you can undo a run (Edit ▸ Undo Draw).

**Plan** (nothing is built yet):

- **`canvas undo` / `canvas redo`:** the app's own Undo and Redo, on the same history ⌘Z uses, whoever made the step. The answer names the step ("Draw", "Move") and says whether an agent made it. While you're dragging or typing it refuses rather than interrupt you. Otherwise ending your typing would make your typing the step it undoes.
- **`canvas checkpoint "name"`** returns an id, and `canvas checkpoints` lists them. **`canvas rewind <id>`** puts the whole file back as it was at that checkpoint, as one undo step, so ⌘Z or `canvas undo` can take a rewind back. `--dry-run` says what it would take back.
- **Turns:** the skill tells the agent to start every turn that changes a board with `canvas checkpoint "<your request>"`. When you say "not like that", it rewinds to the previous turn's checkpoint and draws again. The attempt you rejected isn't lost: the new turn's checkpoint holds it.

**Decisions I made** (tell me to change any of them):

- **If you edited the board after the checkpoint,** rewind refuses and names what you changed. `--force` takes your edits back too. Keeping your edits while dropping only the agent's would mean merging the two, which is a much bigger build.
- **Checkpoints last while the file is open** and are gone when you quit the app. They're cheap to keep because versions share the shapes that didn't change.
- **The agent marks its own turns,** because the app can't tell where a turn starts. Claude Code's own Esc-Esc rewind won't move the board, because Claude Code has no hook that runs on a rewind. There's an open request for one.
- **Where the code goes:** `undo`/`redo` in Automation, checkpoints in a new platform module, and one general addition to the core. That addition takes the file back to an earlier state as one undo step, the way `canvas apply` takes in its rehearsal.

Sources: [Claude Code hooks reference](https://code.claude.com/docs/en/hooks), [PostRewind hook request](https://github.com/anthropics/claude-code/issues/95722)

Build it as planned?

[2026-12-20 21:42] USER:
Yes

[2026-12-20 21:43] ASSISTANT:
Reading how an existing command module (`canvas decide`) is put together, so the new Checkpoints module follows the same pattern.

[2026-12-20 21:44] ASSISTANT:
Checking which background commits follow an agent's write and whether they're marked as the agent's, so a rewind won't mistake them for your edits.

[2026-12-20 21:47] ASSISTANT:
Still mapping the test harness before writing code: how command tests build an editor and run a command.

[2026-12-20 21:47] ASSISTANT:
Now writing the core changes: recording whether each undo step was an agent's, and a way to put the file back to an earlier state as one step.

[2026-12-20 21:48] ASSISTANT:
Now the recorded-step path and where steps go on the stack.

[2026-12-20 21:48] ASSISTANT:
Now the editor's undo and redo: an agent can ask for them, and they say what step they took back.

[2026-12-20 21:50] ASSISTANT:
The core build caught an exclusive-access error in my undo-history change; fixing it.

[2026-12-20 21:50] ASSISTANT:
The core builds. Registering `canvas undo` and `canvas redo` in Automation's command list.

[2026-12-20 21:52] ASSISTANT:
Core and undo commands are in. Now writing the new Checkpoints module: the per-file book of checkpoints and the `checkpoint`, `checkpoints` and `rewind` commands.

[2026-12-20 21:54] ASSISTANT:
Now wiring the module into `Package.swift`: its target line, its place in what ships, and a test target.

[2026-12-20 21:54] ASSISTANT:
The canvas skill's main page is at 496 of its 499-line limit, so I'll fold "going back" into the existing undo paragraph rather than add a section. First, the package lines.

[2026-12-20 21:55] ASSISTANT:
Writing the tests now, starting with the core: undo saying whose step it took back, and file states put back as one step.

[2026-12-20 21:56] ASSISTANT:
Now registering the core suites, then the Automation tests for `canvas undo` and `canvas redo`.

[2026-12-20 21:58] ASSISTANT:
Writing the Checkpoints tests: checkpoints listed, a rewind as one step, refusing to take back your edits, `--force`, dry run, busy, and the cap.

[2026-12-20 22:00] ASSISTANT:
Everything compiles, including the audit of the module graph. Running the three suites.

[2026-12-20 22:00] ASSISTANT:
Core (1,291) and Checkpoints (14) pass. Two Automation tests pin the list of commands and the registry's report; updating them for `undo` and `redo`.

[2026-12-20 22:01] ASSISTANT:
Core, Automation and Checkpoints tests all pass. Now the canvas skill and the docs.

[2026-12-20 22:02] ASSISTANT:
Skill updated (no new lines, so its line limit holds). Now the command-line and undo topic texts.

[2026-12-20 22:02] ASSISTANT:
Adding the undo commands to the command-line topic, and a bullet pointing at Checkpoints.

[2026-12-20 22:03] ASSISTANT:
Undo topic updated. Fixing one awkward phrase, then the undo card and the new Checkpoints topic.

[2026-12-20 22:04] WRITE .claude/worktrees/suspicious-mirzakhani-f2ea04/docs/topics/checkpoints.md:
# Checkpoints

An agent going back to where a turn of its began: `canvas checkpoint` keeps the file as it is, `canvas checkpoints` lists what's kept,
and `canvas rewind` puts the whole file back as one undo step, unless that would take back what the person changed since.

Related: [command line](command-line.md) (the commands' home, and `canvas undo`), [undo](undo.md) (`FileState` and `restore`, whether a step is an agent's),
[boards in a file](boards-in-a-file.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The command line](../plugin-system.md#the-command-line), [Undo](../plugin-system.md#undo).

## Architecture

- **Why**: told "not like that, try again like this", an agent has to take its last turn back, and a turn is several runs, each an undo step,
  with the person's steps among them and background commits after them.
  `canvas undo` walks the history a step at a time; a checkpoint names a moment instead, and a rewind is to that moment, whatever came between.
- **The module** (`Sources/Checkpoints`, platform, for agents; on Automation, Canvas, CanvasRPC and Draw; `CheckpointsPlugin`, id `checkpoints`,
  shipped after `FormulaCommandsPlugin`): a service and three commands; it declares no point, and knows no shipped kind.
- **The book** (`CheckpointBook`, the editor's service, `editor.checkpoints`): the file's checkpoints, oldest first, the newest 50 (`CheckpointStyle.kept`),
  each an id, a name, when it was made and a `FileState` (the […4372 more chars]

[2026-12-20 22:04] WRITE .claude/worktrees/suspicious-mirzakhani-f2ea04/.claude/rules/checkpoints.md:
---
paths:
  - "Sources/Checkpoints/**"
  - "Tests/CheckpointsTests/**"
---

# Checkpoints

An agent going back to where a turn of its began: `canvas checkpoint` keeps the file as it is, `canvas checkpoints` lists what's kept, and `canvas rewind` puts the whole file back as one undo step (Rewind), unless that would take back what the person changed since.

Related: [command line](command-line.md), [undo](undo.md) (`FileState`, `restore`, whether a step is an agent's) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The command line](../../docs/plugin-system.md#the-command-line), [Undo](../../docs/plugin-system.md#undo).

Details: [docs/topics/checkpoints.md](../../docs/topics/checkpoints.md). Search it for the names you're changing (`grep -n theirs docs/topics/checkpoints.md`); don't read it whole.

## Don't break

- Checkpoints are kept while the file is open, in memory, the newest 50: never in the file.
- Every commit an agent didn't make (`ChangeSet.byAgent` false) is the person's: a service that writes in an agent's wake marks its commit `byAgent`, or a rewind reads it as the person's and is refused.
- A rewind refuses (`changed_since`) and changes nothing when it would take back a shape the person changed since that the checkpoint has, one they brought in, or a file value they set; `--force` takes them back. A shape an agent made goes, whatever the person did to it.
- A rewind is one commit and one step, an agent's (`editor.restore`), which  […318 more chars]

[2026-12-20 22:04] ASSISTANT:
Now the map line in CLAUDE.md, and the guide.

[2026-12-20 22:05] ASSISTANT:
The guide carries a copy of the registry report that a test pins; updating it the same way.

[2026-12-20 22:05] ASSISTANT:
Docs done. Running the whole test suite in the background (it builds every module and runs every test executable).

[2026-12-20 22:06] ASSISTANT:
While the suite runs, re-reading my source diff.

[2026-12-20 22:06] ASSISTANT:
Source diff reads correctly. Waiting on the full suite before touching more files, since a run reads the skill and guide while it goes.

[2026-12-20 22:07] ASSISTANT:
Starting the code review on the working-tree diff while the suite runs; it only reads.

[2026-12-20 22:08] ASSISTANT:
That review found one real problem: when you ⌘Z or ⇧⌘Z one of the agent's steps, a later rewind can count that as your edit and refuse it. Fixing that once the full test run finishes.

[2026-12-20 22:09] ASSISTANT:
Rewrapping that doc comment, then adding tests for the fix.

[2026-12-20 22:09] ASSISTANT:
While the run finishes, recording the fix in the topic texts.

[2026-12-20 22:10] ASSISTANT:
The whole suite passed before the fix. Rebuilding and rerunning; test.sh reruns only what the fix reaches.

[2026-12-20 22:15] ASSISTANT:
Committing the work on the branch, with a message that says why.

[2026-12-20 22:15] GIT:
git add -A && git commit -q -F - <<'EOF'
An agent can take its work back: canvas undo and redo, and checkpoints it rewinds the file to by turn

Working with a coding agent, the owner kept needing "not like that, try again like this", and the agent
had no way back: each run was a step of the app's undo that only the person could ⌘Z. So `canvas undo`
and `canvas redo` now run the app's own Undo and Redo for an agent, on the one history the person shares
(the newest step whoever made it, as ⌘Z; the answer says whose), refused while someone presses or types,
since ending their typing would make it the step the undo takes back.

Steps alone don't serve a turn: a turn is several runs, the person's steps may come between, so going back
is to a moment. `canvas checkpoint` keeps the whole file as it is (a core FileState, which costs what changes
after it), `canvas checkpoints` lists them, and `canvas rewind` puts the file back as one undo step, Rewind,
so ⌘Z takes a rewind back and the attempt it took back stays a rewind away. Decided with the owner: a rewind
that would take back what the person changed since is refused, naming it, and `--force` takes it back too
(a merge that keeps their edits is a much bigger build); checkpoints live while the file is open, the newest
50; the agent marks its turns, as the canvas skill now teaches, since the app can't see turns and Claude
Code runs no hook on its own rewind. A shape an agent made goes whatever the person did to it; an undo or
redo of an agent's step is the agent's change still (found in review).

The core gains what this needs and nothing of checkpoints: a step records whether every commit in it was an
agent's, undo and redo return the step and can be an agent's, and a FileState is put back as one step from
a board it has (Checkpoints, a platform module, is its caller).

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
git log --oneline -1

[2026-12-20 22:15] ASSISTANT:
I built it: an agent can now undo its own steps and rewind to a checkpoint it made at the start of a turn. The whole test suite passes and a code review ran; it's committed on this worktree's branch (`83126704`), not on main.

- **`canvas undo` / `canvas redo`:** the app's own Edit ▸ Undo and Redo, on the same history you use. Each answer names the step ("Draw", "Move") and says whether an agent made it. While you're dragging or typing it refuses rather than interrupt you.
- **`canvas checkpoint "name"`** keeps the whole file as it is and returns an id. **`canvas checkpoints`** lists them, newest first. **`canvas rewind <id>`** puts the file back as it was then, as one undo step called "Rewind", so ⌘Z takes a rewind back. `--dry-run` says what it would take back.
- **Your own edits:** if you changed something since the checkpoint that a rewind would undo, the rewind refuses and names those shapes; `--force` takes them back too. If you moved or edited a shape the agent made after the checkpoint, the rewind still removes it.
- **Turns:** the canvas skill now tells the agent to make a checkpoint at the start of each turn that changes a board. On "not like that", it rewinds to the previous turn's checkpoint and draws again. The attempt you rejected is kept by the new turn's checkpoint, so you can still go back to it.

The review found one real bug, now fixed and tested. If you pressed ⌘Z or ⇧⌘Z on one of the agent's steps, a later rewind counted that as your edit and refused.

Limits:
- Checkpoints last only while the file is open in the app.
- Changes from a second agent working on the same file aren't protected: one agent's rewind takes them back without asking.
- Claude Code's own Esc-Esc rewind still doesn't move the board.

The code is in [Undo.swift](Sources/Automation/Undo.swift), [CanvasEditor+FileStates.swift](Sources/Canvas/Editor/CanvasEditor+FileStates.swift) and the new Checkpoints module ([Rewind.swift](Sources/Checkpoints/Rewind.swift), [CheckpointBook.swift](Sources/Checkpoints/CheckpointBook.swift)).

Shall I land it on main?

[2026-12-20 22:17] USER:
Land on main and push
