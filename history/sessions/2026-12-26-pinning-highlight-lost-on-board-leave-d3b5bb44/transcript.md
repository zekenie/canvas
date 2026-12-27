# Pinning highlight lost on board leave

Claude Code session `d3b5bb44-abc3-42d8-9d01-3aaf0e600dc8`, 2026-12-26 19:59 to 2026-12-27 01:27 UTC, on `claude/jovial-heisenberg-e08874`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-26 19:59] USER:
ux issue with the pinning that was recently introduced (by pressing x while hovering)

when you leave the board you're on, nothing stays highlighted. one advantage of pinning is that you can explore everywhere, and also see by reference what lights up _everywhere_

[2026-12-26 19:59] ASSISTANT:
I'll look at how pinning works now and what clears it when you change boards.

[2026-12-26 19:59] ASSISTANT:
The pin itself does survive a board change, by design, so the gap is in what gets lit there. I'll check how reference pills are treated on other boards.

[2026-12-26 20:00] ASSISTANT:
The pin is asked for again on each board, so I need to see what really lights there. I'll check the shipped test, the ways of leaving a board, and whether there's a real board to measure on.

[2026-12-26 20:06] ASSISTANT:
The pin does survive when you leave the board, but reference pills never light, so most boards have nothing to show. On other boards, what you pinned and what it leads to mostly appear as pills. Today a pill lights only if one of the lit arrows runs into it.

I pinned `CanvasDocument.swift` on a copy of your "system 10-31" board and visited every board:
- **Dark boards:** 62 of the 68 showed nothing lit.
- **Pills on them:** 54 of those 62 have pills for it, or for something it lights.

The two pictures I sent show your Draw board with that pin, as it is today and as a mock of the fix.

**What I'd change, only while something is pinned:**
- **Its own pills:** on every other board, pills for the pinned shape get the same blue ring it has.
- **Pills for what it lights:** these light in the same color and strength as the real thing, and the rest of the board dims. The minimap shows them too.
- **The board you pinned on:** it stays exactly as the hover shows it. Lighting every pill there looked like noise when we tried it for hover.
- **Boards that show the real shape:** the shape lights, and its extra pills stay as they are now.
- **Subboard cards:** a card won't light just because there's a lit pill somewhere inside it, or nearly every card would be lit.

A board with nothing related on it will still look normal, with only the pill at the bottom that leads back.

The change stays inside Neighbors, and plain hovering doesn't change. Nothing is built yet, and I've taken my test code back out of the worktree.

Should I build it this way?

[2026-12-26 20:29] USER:
Build it
Its pills and pills for what it lights, on other boards; the pinned board stays as is

[2026-12-26 20:30] ASSISTANT:
Building it as agreed. First I'll check what the graph can tell the landing about pills, including pills for a single row and mirrors.

[2026-12-26 20:31] ASSISTANT:
Now the tests: the headless ones on a small file of boards, then the shipped kinds, including a pill for one endpoint and a mirror.

[2026-12-26 20:33] ASSISTANT:
The name was already taken in that test target. I'll rename it and write the shipped test now, so both build in one pass.

[2026-12-26 20:34] ASSISTANT:
macOS's `sed` ignores `\b`, so nothing was renamed. I'll use `perl` instead.

[2026-12-26 20:35] COMPACTED:
(the context was summarized here)

[2026-12-26 20:36] ASSISTANT:
The shipped test passes. The two failures are my expectations, not the code: in this harness the ⌥ light already follows bare pills. I'll correct those and run the whole Neighbors target.

[2026-12-26 20:36] ASSISTANT:
Neighbors passes in full (155). Next I'll update the docs, card and guide, and start the full suite alongside.

[2026-12-26 20:38] ASSISTANT:
I'll fix that helper. In the same build I'll put the probe back temporarily, so the real implementation gets measured and rendered on your board this time, not a mock.

[2026-12-26 20:40] ASSISTANT:
On your board, the pinned `CanvasDocument.swift` now shows on 60 of 68 boards, up from 6, and the other 8 have nothing related on them. I'll check the actual renders.

[2026-12-26 20:40] ASSISTANT:
The built version matches the mock you approved, and the minimap lights too. I'll take the probe out, then run the full suite and review the diff while it goes.

[2026-12-26 20:40] ASSISTANT:
While the full suite runs, I'll review the landing code and the new tests.

[2026-12-26 20:40] ASSISTANT:
The code holds up on review. One sentence I put in the docs, dating the earlier spike to 2026-11, needs checking against the record before I leave it in.

[2026-12-26 20:41] ASSISTANT:
The pin now carries across boards, but the full test suite is still running, so I'm not calling it done yet. I'll pick up again when it finishes.

- **On your board:** with `CanvasDocument.swift` pinned, 60 of the 68 boards now show something, up from 6. The other 8 have nothing related to it.
- **What you'll see:** on any other board, its own pills get the blue ring. Pills for what it lights glow in the same color and strength as the real thing, and everything else dims, on the minimap too. The board you pinned on looks the same as before, and so does plain hovering.
- **Pinning an endpoint:** on other boards, only pills for that endpoint or its whole API get the ring. If a pill is expanded to show the API's rows, that row is marked too.
- **Outside Neighbors:** I had said the change would stay inside Neighbors, but it needed one small lookup added to Topology: which row a pill stands for.

**Checks so far:** all 155 Neighbors tests pass, including 8 new ones. So does a new test with the real shapes: an API endpoint, its table and an expanded pill. I've also read through the code changes and updated the docs.

**Still to do:** the rest of the full suite, then the release build and the hover benchmarks. I'm holding those two back because running them now could skew the suite's timing tests. Nothing is committed.

[2026-12-26 20:52] NOTICE:
background task completed: Background command "rm Tests/CompositionTests/ZZProbeTests.swift &amp;&amp; git checkout -- Tests/CompositionTests/main.swift &amp;&amp; git status --short; ./test.sh &gt; /private/tmp/claude-501/s/195510857161/scratchpad/full.log 2&gt;&amp;1; echo "exit $?"; tail -5 /private/tmp/claude-501/s/195510857161/scratchpad/full.log | cut -c1-600" completed (exit code 0)

[2026-12-26 21:03] ASSISTANT:
One hover benchmark went over: 3.9 ms against a 3 ms budget, for 20,000 lit shapes. That's the code I changed, so I'll run it against the starting commit as well.

[2026-12-26 21:07] ASSISTANT:
There's no slowdown: about 1 ms for both versions, well under the 3 ms budget. The machine has calmed down, so I'll rerun the three failing test targets in full and then delete my scratch clone.

[2026-12-26 21:07] ASSISTANT:
A pin now follows you to every board. The full test suite's only failures were timing limits, and those tests have since passed on rerun. Nothing is committed yet.

**What changed**
- **On other boards:** the pinned shape's pills get its blue ring. Pills for what it lights glow in the same color and strength as the real thing, and everything else dims, on the minimap too.
- **Unchanged:** the board you pinned on and plain hovering look as they did. A board with nothing related looks normal, apart from the pill that leads back.
- **On a copy of your board:** with `CanvasDocument.swift` pinned, 60 of the 68 boards show something, up from 6. The other 8 have nothing related to it.
- **Outside Neighbors:** I had said the change would stay inside Neighbors, but it needed one small lookup in Topology: which row a pill stands for.

**Checks**
- **Tests:** the full run had 4 failures out of about 13,300, all timing limits in code I didn't touch, and a rerun added a fifth. The machine was very busy, and the version I started from failed the same five tests under that load.
- **Hover speed:** one benchmark went over its limit once. Run side by side, old and new both take about 1 ms, against a 3 ms limit.
- **Release build:** it builds cleanly. I checked the look in rendered pictures, not in the running app.

To try it, open this build, press X on something, then go to another board:

```bash
open /Users/zekenie/code/native-canvas/.claude/worktrees/jovial-heisenberg-e08874/build/InfiniteCanvas.app
```

Your board files open in the main build by default, so open them from inside this one.

Want me to commit this and merge it into main?

[2026-12-27 00:09] USER:
Yes

[2026-12-27 00:09] GIT:
cat /Users/zekenie/.claude/projects/-Users-zekenie-code-native-canvas/memory/work-in-worktree.md /Users/zekenie/.claude/projects/-Users-zekenie-code-native-canvas/memory/commit-messages-carry-intent.md; git log --oneline -5 main; git merge-base HEAD main; git -C /Users/zekenie/code/native-canvas status --short | head; git -C /Users/zekenie/code/native-canvas branch --show-current; git remote -v; git rev-parse --short origin/main; git log -1 --format=%B 21d639fe

[2026-12-27 00:35] ASSISTANT:
Before merging: you've asked for a real code review ahead of anything reaching main, and so far I've only read the diff myself. I'll run that review now, then land.

[2026-12-27 00:50] ASSISTANT:
API Error: Your computer went to sleep mid-response. The response above may be incomplete.

[2026-12-27 00:58] ASSISTANT:
The review found two real bugs in this change, so I'm fixing and testing both before I merge.

[2026-12-27 01:08] ASSISTANT:
Adding a test for each bug, then running the whole Neighbors target plus the shipped tests for pins, reach and connections.

[2026-12-27 01:27] ASSISTANT:
The tests pass. While the release build finishes, I'll write the session record and read it for anything that shouldn't go public.
