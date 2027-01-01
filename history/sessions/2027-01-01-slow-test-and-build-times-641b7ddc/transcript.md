# Slow test and build times

Claude Code session `641b7ddc-08cd-403b-8916-f4b48eaeb31d`, 2027-01-01 02:31 to 2027-01-01 04:52 UTC, on `claude/strange-lichterman-209775`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2027-01-01 02:31] USER:
test and build have gotten slow, looking for low hanging fruit to fix. not looking to optimize the fuck out of everything, just looking for some quick wins to fix the worst parts

[2027-01-01 02:31] ASSISTANT:
I'll start by measuring where the time goes, then fix the worst of it.

[2027-01-01 02:31] ASSISTANT:
Two things already stand out. CompositionTests is 1,900 of the 3,435 recorded test seconds, and suites named "live" show 16–44 s each, though they should be skipped. Now a clean run here.

[2027-01-01 02:31] ASSISTANT:
The clean build is still running. Once it's done I'll profile the slow suites.

[2027-01-01 02:42] ASSISTANT:
A clean build takes 217 s, of which 28 s goes before the first compile (lint and audit). Now the no-op cost, then a full test run while the machine is quiet.

[2027-01-01 02:42] ASSISTANT:
Unchanged builds are fast, about 2 s. Now the full test run.

[2027-01-01 02:42] ASSISTANT:
While that runs, I'll read the heaviest suites. That's light enough not to skew the timing.

[2027-01-01 02:49] ASSISTANT:
A full test run takes 7:07 with everything passing, and it used only 6.7 of 10 cores. In October it was about 3 minutes. Now the per-test numbers.

[2027-01-01 02:56] ASSISTANT:
Those are CPU-bound, so the profiles should point at real hot spots. I'll run later checks in parallel to keep them quick.

[2027-01-01 02:56] ASSISTANT:
The census spends 96% of its time painting a 2400×1600 window whose pixels nobody reads. I'll check whether the others do the same.

[2027-01-01 02:59] ASSISTANT:
No test reads a window's own layer pixels, they all draw into bitmaps, so painting windows coarsely is safe. Next, the other executables' profiles and what the audit costs after one edit.

[2027-01-01 03:00] ASSISTANT:
A one-file touch costs 11–17 s of single-threaded audit before anything compiles, on every edit. That's the worst part of the build loop, so I'll find which step it is.

[2027-01-01 03:00] ASSISTANT:
The culprit is `grep` making repeated passes over 67 MB of code: 8 of the 13 s. macOS `grep -E` is slow in UTF-8 locales, so I'll test the C locale, plus a fast path in the awk comment stripper.

[2027-01-01 03:02] ASSISTANT:
Audit after an edit goes from 11.4 to 5.0 s, and cold from 28 to 12.9 s. Next I'll verify the output is identical, check that the audit still catches planted violations, and see what the last 5 s is.

[2027-01-01 03:03] ASSISTANT:
The refusals are identical, word for word. Now the registry and window painting.

[2027-01-01 03:04] ASSISTANT:
Now the same slow tests again, run in parallel this time.

[2027-01-01 03:08] ASSISTANT:
The census hasn't moved, so its layer isn't taking the scale. I'll look at what is actually being painted.

[2027-01-01 03:09] ASSISTANT:
macOS 27 paints through a private content sublayer that keeps the window's full scale. So the coarsening has to reach sublayers, not just the view's own layer.

[2027-01-01 03:11] ASSISTANT:
The full rebuild and test run is going. In the meantime I'll update the docs for what changed.

[2027-01-01 03:19] ASSISTANT:
I'll make the clamp apply only to window-sized layers, then rerun the three failing targets while re-profiling the registry-heavy test.

[2027-01-01 03:19] ASSISTANT:
A doc line was too long, so the lint stopped the build and that was the old binary. Fixing it and rerunning.

[2027-01-01 03:21] ASSISTANT:
All four pass again, and the census still takes 37 s under load against 217. One more cheap one: the three "live" suites build a new registry for every case, when one per suite would do.

[2027-01-01 03:21] ASSISTANT:
I'm leaving those: sharing one saves under 1% of the suite, and it touches eval code. Now the full suite, sampling CPU use as it runs to see whether the extra jobs earn their keep.

[2027-01-01 03:30] ASSISTANT:
Everything passes, at 5:43. The CPU column printed wrong, so I'll re-read it to see what caps the run at about 7 cores.

[2027-01-01 03:30] ASSISTANT:
Now the machine is 0% idle, but the tests account for only 6.7 of 10 cores. Something else uses about 3 cores while they run, so I'll find out what.

[2027-01-01 03:31] ASSISTANT:
Part of that is other work on the machine, so those wall times are pessimistic. It's quiet now, so here's a clean comparison of 10 jobs against 13 on the biggest executable.

[2027-01-01 03:31] ASSISTANT:
The diff reads clean. Waiting on the job comparison.

[2027-01-01 03:42] ASSISTANT:
All green at 5:34, down from 7:07. Before I stop: what moved, what's biggest now, and whether any cheap win is left.

[2027-01-01 03:57] ASSISTANT:
The full test run now takes 5:34 instead of 7:07, and the checks before each build take about 5 s instead of 11 after a one-file edit. All tests pass, and nothing is committed yet.

| | Before | After |
|---|---|---|
| Full test run | 7:07 | 5:34 |
| Checks before compiling, after a small edit | 11.4 s | 4.8 s |
| Same, after an edit in CompositionTests | 16.6 s | 7.3 s |
| Same, clean checkout | 28 s | 13 s |
| Slowest single test (reach census, in a full run) | 153 s | 63 s |

**What was slow:**
- **Audit before every build:** it ran slow regexes over all 67 MB of code. It now narrows to likely lines first. Its output is identical to the old one, including on violations I planted.
- **Painting windows nobody sees:** tests repainted the whole canvas window at full resolution on every run-loop turn. Window-sized layers now paint at a tenth of a pixel per point in tests; small controls are unchanged.
- **Plugin registry setup:** it rescanned every contribution once per plugin, in nearly every shipped test. It now groups them once.
- **Highlight shadow blur:** this was very slow in debug builds. It now uses Apple's vector library.

The last two are small changes to app code. I also tried running more tests in parallel, but it didn't help, so I took that out.

**Still slow, left alone:**
- **Waiting in `settle()`:** about 15% of CompositionTests is this fixed 10 ms wait. Shortening it could make tests flaky.
- **Debug benchmarks:** `test.sh` runs the benchmarks in debug, where their budgets don't count. That's about 185 s of test time, spread across the cores.

**Already broken on main:** 16 `./build.sh bench` budgets fail even on a quiet machine, with the same numbers with and without my changes. Examples are undoing a 10,000-shape delete and Find's index.

Want me to run a code review on this and then land it on main?

[2027-01-01 04:23] USER:
Yes

[2027-01-01 04:24] COMPACTED:
(the context was summarized here)

[2027-01-01 04:43] ASSISTANT:
The stale SDK problem CLAUDE.md describes; I'll name the SDK. While that compares, I'm rebasing onto main, which has moved: a WIP commit now, squashed later.

[2027-01-01 04:43] GIT:
python3 - <<'E'
def ed(p, pairs):
    s=open(p).read()
    for a,b in pairs:
        assert s.count(a)==1,(p,a); s=s.replace(a,b)
    open(p,'w').write(s)
ed('Tests/TestKit/TestKit.swift',[
 ('    if paintsCoarsely, ProcessInfo.processInfo.environment["TEST_PAINT"] != "full" { paintWindowsCoarsely() }\n','    if paintsCoarsely { paintWindowsCoarsely() }\n'),
 ('/// (BenchmarkTests in a debug build) says `holdsBudgets: false`.\n','/// (BenchmarkTests in a debug build) says `holdsBudgets: false`, and one that measures what painting\n/// a window costs (BenchmarkTests) `paintsCoarsely: false`.\n')])
ed('Sources/Highlights/Lift/SoftShadow.swift',[
 ('        guard let values = values.baseAddress, let sums = sums.baseAddress else { return }\n','        assert(start >= 0 && start + count <= values.count && first >= 0 && first + count <= sums.count, "a row past the picture\'s")\n        guard let values = values.baseAddress, let sums = sums.baseAddress else { return }\n')])
ed('docs/topics/testing.md',[
 ('  The views draw as often as they would, and `backingScaleFactor` is the screen\'s.\n','  The views draw as often as they would, and `backingScaleFactor` is the screen\'s.\n  The benchmarks paint in full, as they measure it (`paintsCoarsely: false`, `runTests`).\n')])
E
git add -u && git commit -qm "WIP test and build speed" && git rebase main 2>&1 | tail -2; git status --short; git log --oneline -3
grep -rn "paintsCoarsely" Tests docs | cut -c1-170
python3 scripts/lint.py | tail -3

[2027-01-01 04:44] ASSISTANT:
The review found one issue, the benchmarks painting windows coarsely, and that fix is in. The branch is now rebased on today's main, so I'm running the whole suite once on the result.

[2027-01-01 04:44] ASSISTANT:
The record holds nothing from a user's report and no keys, and the commit message is drafted. I'll land it once the full test run passes.

[2027-01-01 04:46] NOTICE:
background task completed: Background command "Trace the stray pictures and rerun full painting as a control" completed (exit code 0)

[2027-01-01 04:46] ASSISTANT:
The full-against-full control has now finished too: 166 of 1,022 gallery pictures differ between two full-painting runs, against 159 between coarse and full. So coarse painting isn't what makes them differ. The test run is still going, and I'll land this when it passes.

[2027-01-01 04:51] NOTICE:
background task completed: Background command "Build and run the whole test suite on the rebased branch" completed (exit code 0)
