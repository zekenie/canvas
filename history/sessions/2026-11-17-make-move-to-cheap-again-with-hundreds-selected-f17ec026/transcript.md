# Make Move To ▸ cheap again with hundreds selected

Claude Code session `f17ec026-fe8d-4f7a-a4d4-f3f1a59506f8`, 2026-11-17 01:18 to 2026-11-17 13:34 UTC, on `claude/affectionate-bouman-e3e06d`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-11-17 01:18] USER:
Background (from the session that started this one):
Topological constraints landed on main as 3e781da1 on 2026-11-16: frames, subboards' boards, the root and types accept only what their words say, refusing shapes moved in that don't fit. The feature accepted one known cost: each arrival is judged on its own, which makes the move pickers about twice as slow with hundreds of shapes selected. The owner was told this would be offered as its own follow-up. Work in a worktree off main, show the owner the plan before writing code, and land only on their go-ahead after a code review.

Task:
Since Constraints landed on main (3e781da1), offering places to move a large selection to costs about twice what it did. In a debug build, building Move To ▸ for 300 selected notes went from about 1.2 s to 2.5 s, and one note's rule went from 7.0 to 14.2 ms. Release hasn't been measured.

The likely cause: `/move-to`'s picker, Move To ▸ and the table of contents' drops all ask the core's try (`editor.admits(_:on:into:)`, Moving's `Drop`). Constraints answers that try through `registrar.admission` (`judge` in `Sources/Constraints/ConstraintAdmission.swift`), judging each arrival on its own. For each arrival it walks the places that arrival enters (`ReadingPlaces`), then each place's constraints and their answers. So a block of 300 notes going to one place repeats the same walk 300 times, for every place the menu lists.

1. Measure first, in release. Add a benchmark to BenchmarkTests, beside `ConstraintBenchmarks.swift`: build Move To ▸ and the picker's list for a few hundred selected notes, on a board with constrained frames and unconstrained ones. Compare it with the commit before Constraints (e7c62ce0, in a scratch clone) to see what a person would feel. Under the owner's perf rule, a few ms on a benchmark don't matter and only a slowdown a person would feel is worth a change. If release shows nothing a person feels, report the numbers and stop.
2. If it's worth fixing, make the judge share work across a block's arrivals. For example, resolve each destination place's constraints and reading places once per try instead of once per arrival, and reuse what arrivals from the same place share. Behavior must stay exactly as `.claude/rules/constraints.md` ("Refusing") describes. The try, the commit, the drag's hint and the drop must still agree.
3. Done means three things: the new benchmark is held to a budget near the pre-Constraints cost; ConstraintsTests, MovingTests and CompositionTests' constraints and moving suites pass; and `.claude/rules/constraints.md`, `.claude/rules/benchmarks.md` and the guide say what changed.

Read `.claude/rules/constraints.md`, `.claude/rules/moving.md` and `.claude/rules/benchmarks.md` before planning.

Shared notes folder for this group of sessions (outside the repo; read siblings' notes there, leave hand-over notes or large findings there instead of pasting them into messages): /Users/zekenie/Library/Application Support/Claude/side-session-notes/local_74669061-9dc7-4525-b814-0ed366bc0047

[2026-11-17 01:19] GIT:
git rev-parse HEAD main && git status --short | head && git merge --ff-only main && git log --oneline -2 && uptime

[2026-11-17 01:19] ASSISTANT:
Reading the Constraints, Moving and benchmark rules and the judge's code before I write the benchmark; the worktree is now at main (3e781da1).

[2026-11-17 01:19] ASSISTANT:
Still reading: the judge, the core's try and Moving's `Drop`, so the benchmark exercises the real path.

[2026-11-17 01:20] ASSISTANT:
Still in the reading pass: I've read the judge and the core's try, and I'm now on Move To ▸ and the picker's rule. Then I'll write the benchmark.

[2026-11-17 01:20] ASSISTANT:
Measuring next: I've found where the slowdown was first seen, and now I'm finding the test that timed 300 notes so the benchmark copies its setup.

[2026-11-17 01:22] ASSISTANT:
I understand the judge's cost now: each arrival repeats the same place walk. Next I'm reading the benchmark harness, then writing the new benchmark.

[2026-11-17 01:25] ASSISTANT:
Writing the benchmark now: 300 selected notes, twelve frames (five constrained, one refusing) and two subboards, timing Move To ▸ and `/move-to`'s `@` list.

[2026-11-17 01:26] ASSISTANT:
Writing the benchmark into `ConstraintBenchmarks.swift` as a second test of its suite, so `BENCH_SUITE=33` runs both.

[2026-11-17 01:26] ASSISTANT:
Now the edit itself.

[2026-11-17 01:28] ASSISTANT:
Benchmark written. Now a scratch clone at e7c62ce0 (before Constraints) for the comparison, and a look at how `bench` runs the executable so I can time the two one after the other.

[2026-11-17 01:28] ASSISTANT:
Making the scratch clone at e7c62ce0, with the same benchmark minus the constraints, so both builds can run.

[2026-11-17 01:29] ASSISTANT:
Both trees are ready. Building the two in release one after the other in the background (the run step filtered to nothing, so no timing happens under build load).

[2026-11-17 01:30] ASSISTANT:
While the builds run, reading the guide's Constraints section, which will need a line if the judge changes.

[2026-11-17 01:31] ASSISTANT:
Both release builds are running in the background: this worktree with the new benchmark, and a scratch clone at e7c62ce0 with the same benchmark minus constraints. Once they finish I'll time them one after the other on a quiet machine. The judge's cost is already clear from the code: for every arrival it rebuilds the destination's chain and each place's constraint list, so 300 notes repeat the same work 300 times for every place offered.

[2026-11-17 01:32] NOTICE:
background task completed: Background command "Build both trees' benchmarks in release" completed (exit code 0)

[2026-11-17 01:33] ASSISTANT:
The base clone's file needs `import Selection`; fixing and rebuilding just that.

[2026-11-17 01:33] ASSISTANT:
Both built. Load first, then the worktree's run (main plus the benchmark), then the base's, one after the other.

[2026-11-17 01:34] ASSISTANT:
Main in release: Move To ▸ for 300 notes takes about 29 ms with six constrained places, 22 to 24 ms with none. Now the base clone:

[2026-11-17 01:35] ASSISTANT:
The base's run: 21 ms for Move To ▸ and 20 to 21 ms for the `@`. One more interleaved run of each, at a lower load, before I trust the figures.

[2026-11-17 01:36] WRAP-UP:
In release, Move To ▸ for 300 notes went from about 21 ms before Constraints to about 30 ms with six of fourteen places constrained (1.4×, not 2×), the same on 1,000 and 10,000 shapes. Nothing fixed; the new benchmark sits uncommitted in the worktree.
Ask: Keep the new Move To benchmark as a guard?

[2026-11-17 01:36] ASSISTANT:
I measured it in release and there's nothing a person would feel, so I stopped without changing the judge. Move To ▸ for 300 selected notes went from about 21 ms before Constraints to about 30 ms with six of 14 places constrained: 1.4× slower, not twice. The `@` list on `/move-to`'s line went from about 20 ms to 29 ms. Nothing is committed.

- **Where the 2× came from:** it was measured in a debug build, where this code is slower relative to the rest. In release it adds about 8 ms on top of roughly 21 ms, far below what anyone notices on a menu opening.
- **Board size:** it doesn't grow with the board. The figures are the same at 1,000 and 10,000 shapes. It grows with how many notes are selected and how many places are offered, in the same proportion as the cost that was already there.
- **With no constraints:** on a board where no place is constrained, Constraints adds about 1 ms.
- **The cause is as suspected:** the judge works out each place's chain and constraint list again for every note. Doing that once per try would recover most of the 8 ms, but under your rule that's not worth a change.

The figures come from two quiet interleaved runs of each tree, at load averages of 2 to 4. The new benchmark is uncommitted in `Tests/BenchmarkTests/ConstraintBenchmarks.swift`. It builds the selection's menu and types the `@` for 300 notes beside 12 frames and 2 subboards, with and without constraints. It also checks that both list exactly the places that take the notes, so the frame that refuses them is left out. Its budgets are still placeholders.

[2026-11-17 02:08] USER:
help me understand is this still reasonablly optimized

[2026-11-17 02:08] USER:
[Request interrupted by user]

[2026-11-17 02:08] USER:
just change the benchmark

[2026-11-17 02:09] ASSISTANT:
Setting the new benchmark's budgets to what it measures and writing down why, as your rule says; the judge stays as it is.

[2026-11-17 02:09] ASSISTANT:
Now the docs: the benchmarks topic file's Constraints line, and a clause in constraints.md's Refusing saying the per-arrival cost was measured and accepted.

[2026-11-17 02:09] EDIT .claude/worktrees/affectionate-bouman-e3e06d/.claude/rules/benchmarks.md:
- Constraints' (`ConstraintBenchmarks.swift`, `Budget.constraintCommit`, `constraintCommitOverSmaller`, `constraintCommitSlack`, `constraintHint`, `moveToMenu` and `moveToPicker`, what each holds and its runs said on it;

[2026-11-17 02:09] EDIT .claude/worktrees/affectionate-bouman-e3e06d/.claude/rules/benchmarks.md:
held to 0.2 ms (some 0.03 to 0.05 ms), with the same ratio over the smaller board; and Move To ▸ (the selection's menu) and the `@` on `/move-to`'s line in the command bar, a commit between runs, with 300 notes selected beside twelve frames and two subboards, each place asked of `Drop` for the block (`MoveBoard`: four frames accept only notes and one no subboards anywhere inside, which the notes pass, so each of those places' judge is asked of all 300; one accepts only titled shapes, refusing them, so it is neither listed nor offered; one subboard accepts only notes), the median of 11, held to 50 ms each, and the same board with no place constrained reported beside it (measured 2026-11-16, release, quiet: some 29 to 30 ms constrained and 22 to 24 with none, on 1,000 shapes and on 10,000 alike, where the same board took 21 to 22 before Constraints, e7c62ce0; the judge works out each arrival's places on its own, some 8 ms here, left so since nobody feels it). Run alone: `BENCH_SUITE=33 ./build.sh bench` (its place in `main.swift`'s list).

[2026-11-17 02:09] EDIT .claude/worktrees/affectionate-bouman-e3e06d/.claude/rules/constraints.md:
so a place that would refuse the shapes is not highlighted, listed or offered, as a locked frame isn't (each arrival's places worked out on its own: with 300 notes selected, Move To ▸ beside fourteen places, six constrained, takes some 30 ms in release where it took 21 before Constraints, which nobody feels, so it stays so, BenchmarkTests' `moveToMenu` and `moveToPicker` holding it, [benchmarks](benchmarks.md)); the list's `drop(on:)`

[2026-11-17 02:10] ASSISTANT:
Running it in release with the budgets held:

[2026-11-17 02:10] ASSISTANT:
While the debug build runs, a look at the whole diff before committing:

[2026-11-17 02:11] ASSISTANT:
The diff reads as intended. While the debug run builds, I'm running the review on it now, so any fix goes into the one commit.

[2026-11-17 02:11] ASSISTANT:
Debug passes too. Fixing the four review points, all small:

[2026-11-17 02:11] ASSISTANT:
Rebuilding and running it in release once more, then committing:

[2026-11-17 02:12] GIT:
git add -A .claude/rules/benchmarks.md .claude/rules/constraints.md Tests/BenchmarkTests/ConstraintBenchmarks.swift && git commit -q -F - <<'EOF'
Move To ▸ and /move-to's @ for 300 selected notes beside constrained places are benchmarked and held to 50 ms: about 30 ms in release, where they took 21 before Constraints, and the judge's per-arrival walk stays as it is

When Constraints landed (3e781da1) the owner was told Move To ▸ had become about twice as slow with hundreds of notes selected (a debug build: 1.2 s to 2.5 s for 300 notes), to be offered as its own follow-up. The cause is that the core's try (`editor.admits`, Moving's `Drop`, which the table of contents' drops, `/move-to`'s picker and Move To ▸ ask) reaches Constraints' judge, which works out each arrival's places (`ReadingPlaces.chain`, each place's constraints and sources) on its own, so a block of 300 repeats the same walk 300 times for every place offered.

Measured first, in release, with a new benchmark in ConstraintBenchmarks (`MoveBoard`: 300 notes selected beside twelve frames and two subboards, six of them constrained, one of those refusing the notes; and the same board with none constrained), against the commit before Constraints (e7c62ce0, a scratch clone with the same board and timings), in interleaved quiet runs: Move To ▸ 21 to 22 ms before, 22 to 24 with no place constrained, 29 to 31 with six; the @ 20 to 21, 21 to 23 and 28 to 30. That is 1.4 times, not 2 (the 2 was a debug build's), the same on 1,000 shapes and 10,000.

The owner's rule is that a few ms on a benchmark don't matter and only a slowdown a person would feel is worth a change, and 8 ms on a 21 ms menu is not one. The fix on offer, sharing the judge's work across a block's arrivals (each place's chain and constraints once per try), was not made; the owner: "just change the benchmark". So the benchmark stays as a guard: both boards held to 50 ms each (as the command bar's @ over a block is, `slashBarPickerOpen`), and benchmarks.md and constraints.md's Refusing say the cost was measured and accepted.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
git log --oneline -2

[2026-11-17 02:12] WRAP-UP:
The Move To benchmark is committed on the branch as 7736a55a: 300 selected notes, held to 50 ms with and without constrained places, and the docs record the accepted cost. It's reviewed, with all four points fixed, and passes in release and debug. Nothing is on main.
Ask: Land it on main?

[2026-11-17 02:12] ASSISTANT:
I committed the benchmark change on the branch as 7736a55a and left Constraints' code as it is. Nothing is on main yet.

- **Budgets:** Move To ▸ and the `@` list on `/move-to`'s line are each held to 50 ms, with 300 notes selected beside 14 places. That's the same budget as the existing command-bar benchmark that times the same kind of list for a selection. Both boards are held: the one with six constrained places, which measures about 30 ms, and the same board with none constrained, about 22 ms. That way a slowdown in the move check itself also fails the test.
- **Docs:** `benchmarks.md` describes the benchmark and its numbers. `constraints.md` now says, under Refusing, that checking each note separately costs about 30 ms where it used to be 21, and that this was accepted. The comments on the two budgets say the same, and the commit message records your "just change the benchmark".
- **Checked:** it passes in release (30.7 and 29.9 ms, under 50) and in the debug run that `./test.sh` does. The review raised four small points, all fixed: an out-of-date range in a comment, an unnamed undo step in the setup, setup work repeated four times, and the board with nothing constrained not being held to a budget.

On your half-asked question: yes, this is still reasonably fast. The extra work is repeated per note, but it adds about 8 ms on top of roughly 21, it doesn't grow with board size, and it scales with the selection the same way the work that was already there does.

[2026-11-17 13:34] USER:
Land it

[2026-11-17 13:34] GIT:
git rebase main 2>&1 | tail -2 && git log --oneline -3 && git diff --stat main..HEAD

[2026-11-17 13:34] ASSISTANT:
Clean rebase. Now the session record:
