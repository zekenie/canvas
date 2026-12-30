# CLAUDE.md rules as deterministic checks

Claude Code session `6441c465-ff61-4069-8e18-642ff8936d38`, 2026-12-30 04:46 to 2026-12-30 14:26 UTC, on `claude/loving-sutherland-66ab2b`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-30 04:46] USER:
i'd like you to look in this codebase for claude.md rules that could be shifted to fast deterministic checks the agent knows to do (like lint rules or static compile time checks).

[2026-12-30 04:46] ASSISTANT:
I'll read the instructions and the checks that already exist, then measure which prose rules a machine could hold.

[2026-12-30 04:46] ASSISTANT:
The shell's directory carried over, so the last command found nothing. I'm going back to the worktree root to rerun it, and I'll measure the candidates at the same time.

[2026-12-30 04:54] ASSISTANT:
One correction to my own checker: it ignored explicit `<a id>` anchors, so it over-reported dead links. I'll fix that and rerun it, and check the test rules against the real API names.

[2026-12-30 04:54] ASSISTANT:
One last check on the headline number: my card count includes the `paths:` list at the top of each file, which may not be what the rule means.

[2026-12-30 04:55] ASSISTANT:
That matters: only 2 cards are really over. It also shows that one "dead" link is my checker's mistake, so I'm confirming the rest by hand.

[2026-12-30 04:55] ASSISTANT:
Yes: about nine rules could become checks, and two more only need a small API change. I tried them as throwaway scripts and changed nothing in the repo. Existing code already breaks six of the nine.

## Worth making checks

| Rule today | Check | What it finds now |
|---|---|---|
| Conform to `EditorService`, `Tool` etc. in an extension | Pattern on declarations in `Sources` and `Examples` | 4 services and 2 extension points. [ArrowLevels.swift:81](Sources/Arrows/ArrowLevels.swift:81) is the service that matters: its hooks are in the class body, so a near miss would compile silently |
| Timers go through `editor.scheduler` | Ban `Task.sleep` and `asyncAfter`, with a short allowlist | 1: [PageView.swift:468](Sources/FullPage/PageView.swift:468) |
| Never touch the user's pasteboard | Ban `NSPasteboard.general` outside two known places | Tests are clean; [LineField.swift:660](Sources/LineRows/Field/LineField.swift:660) reads it, though its card says to use the editor's |
| Topic text has no line over 160 characters | Line length | 269 lines |
| Cards stay under 2,500 characters | Length without the `paths:` list | 2: line-rows, engineering |
| Landed commits carry a `Session:` trailer | Check when landing | 2 in December without one: `0ddaa940`, `0c1d17d4` |
| Never log a key (partly) | Ban `print`, `NSLog` and `Logger` outside the app and CLI | Clean |
| Cut lines with `cuttingOut`, not `lineSubtracting` | Ban the name | Clean |
| No `Math.sin` or `localeCompare` in the digest tool | Ban the names | Clean |

I'd also check links and `paths:` patterns, which no rule covers. There are 10 dead links, 1 dead pattern in the types card, and 4 source files that load no card (in `Programs` and `DecisionCommands`).

## Better enforced by the API or test harness
- **`followsRaisedShapes`:** it defaults to `false`, so forgetting it is silent. Without the default, every overlay has to choose.
- **Closing `BoardDocument`s:** have TestKit fail a suite that leaves one open. A text search can't tell.

## Leave as prose
- **Naming undo steps:** 18 hits, and the ones I read looked legitimate.
- **UI constants in style enums:** 146 hits, mostly noise.
- **Updating the topic with the code:** only 9 of the last 20 source commits would pass even a loose version.
- **Judgment calls:** where a module belongs, the keyboard principles and matching tldraw.

## Where it should run
- **A separate `mise run lint`:** `build.sh` and `test.sh` would call it first, so agents get it without remembering. My prototypes took about 6 CPU seconds for the whole repo.
- **Not inside the audit:** that took 17 CPU seconds after touching one module, and 105 from cold.
- **Unregistered suites:** `test.sh` already catches these, but only after the build. That check should move into lint.

The `Package.swift` bullet is the longest in `CLAUDE.md` (2,471 characters), and much of it repeats what the audit already refuses. It could shrink to the placement judgments plus "run the audit".

Want me to build `mise run lint` with the checks in the table plus links and `paths:`, and fix what it finds?

[2026-12-30 05:01] USER:
Build lint
All the table's checks plus links and paths, with the finds fixed

[2026-12-30 05:01] ASSISTANT:
I'm building it now. First I'll read how the build docs, the mise tasks and the existing script tests are set up, plus the code behind each find.

[2026-12-30 05:02] ASSISTANT:
Cards do load without their `paths:` list, so measuring the body is right. Next I need the paste path, how landing works, and the exact doc finds.

[2026-12-30 05:05] ASSISTANT:
Now the first run against the real repo, timed.

[2026-12-30 05:05] ASSISTANT:
The lint takes 1.6 CPU seconds and reports 49 problems. They're all real, including one more dead link in an old plan, and the landing check flags the two December commits. Now the code fixes.

[2026-12-30 05:05] ASSISTANT:
The fixes are in. The paste and announcement changes affect behavior, so each gets a test, as does every lint rule with a planted mistake.

[2026-12-30 05:06] ASSISTANT:
`git` already asserts its own success, so I'll simplify the matching to prefixes and drop the placeholder.

[2026-12-30 05:07] ASSISTANT:
Every find is clear in place. I'll make the doc fixes with a script that wraps at clause ends and proves each page reads the same apart from its line breaks.

[2026-12-30 05:08] ASSISTANT:
The topic text already had that plan sentence, so I'm removing my duplicate. Then I'll wire the lint into the build, the tasks and the docs.

[2026-12-30 05:08] ASSISTANT:
The lint passes on the checkout and the task works. This worktree has never been built, so I'll start the tests closest to the change in the background and finish the topic text meanwhile.

[2026-12-30 05:08] COMPACTED:
(the context was summarized here)

[2026-12-30 05:09] ASSISTANT:
That bullet reads out of order: it should follow the sentence that says whose pasteboard it is. I'll fix that while the build runs.

[2026-12-30 05:09] ASSISTANT:
Everything is written and wired in, and the lint passes on the whole checkout. I'm waiting on the first full build of this worktree and the tests for the two behavior fixes and the lint itself. After those I'll run the whole suite and report.

[2026-12-30 05:11] NOTICE:
background task completed: Background command "Build and run the three nearest test targets" completed (exit code 0)

[2026-12-30 05:11] ASSISTANT:
The three nearest test targets are running again. I'll read the results when they finish, then run the full suite.

[2026-12-30 05:13] NOTICE:
background task failed: Background command "Fix the helper and rerun the three nearest targets" failed with exit code 1

[2026-12-30 05:13] ASSISTANT:
I made the same mistake in my other nested test helper and should have checked both the first time. I'm fixing it and rerunning.

[2026-12-30 05:13] ASSISTANT:
The rerun has started. If these three targets pass, the full suite is next.

[2026-12-30 05:19] NOTICE:
background task failed: Background command "Fix the second helper and rerun the three targets" failed with exit code 1

[2026-12-30 05:19] ASSISTANT:
The source diff is just the moves and the two small behavior changes. The full suite is running, and I'll report when it's done.

[2026-12-30 05:54] NOTICE:
background task failed: Background command "Correct the fixture and run the whole test suite" failed with exit code 1

[2026-12-30 05:55] ASSISTANT:
The failing test links just one file I changed: the `NavigationPlaces` conformance I moved into an extension, which does nothing when a shape is hovered. That makes load very likely, but I'll wait for the starting commit's build and run both side by side before saying so.

[2026-12-30 05:57] NOTICE:
background task completed: Background command "Build the starting commit's NeighborsTests in a scratch clone" completed (exit code 0)

[2026-12-30 05:58] ASSISTANT:
`mise run lint` now exists, covers every check in the table plus links and `paths:`, and passes on the whole repo. Everything it found is fixed except the two old commits below. Nothing is committed yet.

All 79 test targets pass. NeighborsTests first timed out while this Mac was heavily loaded. It then passed on a rerun, and a build of the starting commit ran the same test in about the same CPU time.

## How it runs
- **Automatically:** every build and test run starts with it, so agents hit it without remembering. It takes about 1.7 CPU seconds, and each problem gives the file, the line and what to do instead.
- **When landing:** `python3 scripts/lint.py --landing` checks the `Session:` trailer. I added it to the history skill's landing steps.
- **Its own tests:** they plant each kind of mistake in a small made-up repo and check that the lint finds it.

## Fixes that change behavior
- **Pasting into a row's line** now reads the editor's pasteboard instead of the system one. In the app they're the same.
- **The full page's "N matches" announcement** now uses the editor's scheduler, so a test can control its timing.

The other code fixes only move conformances into extensions.

## Corrections to what I told you earlier
- **Long lines:** there were 21 to fix, not 269. I had counted bytes instead of characters, and 8 more are table rows, which can't wrap, so the lint skips them.
- **Dead links:** there were 12, not 10. One came from a stray code fence in the ingest skill's `scan.md` that turned the rest of the page into code, so the lint now catches unclosed fences too.

## Not fixed
`0ddaa940` and `0c1d17d4` still have no `Session:` trailer, because adding one means rewriting `main`'s history. Your weekly history review already handles commits like these.

The rules and the reasons behind them are in [build.md](docs/topics/build.md), and the script is [lint.py](scripts/lint.py).

Should I commit this on the branch?

[2026-12-30 14:10] USER:
Commit the working tree changes with a sensible message.

[2026-12-30 14:10] ASSISTANT:
I'll check exactly what's going in and how recent messages are written, then commit.

[2026-12-30 14:10] GIT:
git add -A && git commit -q -F - <<'E'
A lint holds the written rules a pattern can check, first in every build: a broken one is named at its line in a second, not remembered or missed

CLAUDE.md and the topic cards ask for many things that nothing checked, so each held only as long as
whoever made a change had read it. The owner asked which could become fast checks an agent knows to
run, and picked all nine proposed, with links and the cards' paths. `scripts/lint.py`
(`mise run lint`) holds them over every file git sees, for about 1.7 s of CPU, and `build.sh` runs it
before the audit, so `./test.sh` does too and nobody has to remember it.

In the code it refuses a conformance said on the declaration where only an extension gets the
compiler's near-miss warning, a timer that isn't the editor's scheduler's, the person's own
pasteboard, a print or log outside the app and the command line, `lineSubtracting`, and the digest
tool's functions that engines answer differently. In the docs it refuses a dead link, an unclosed code
fence, a line or a card over its length, a card's path that matches nothing, and a source no card
covers. `--landing` checks a commit's `Session:` trailer and record; a build doesn't ask, since a
branch's commits have none until they land. An exception is named in its rule, with why.

It found 49 problems on its first run, and they are fixed here. Two change what the code does:

- A paste in a row's line read `NSPasteboard.general`. It reads the editor's pasteboard now, which is
  the same one in the app and a test's own in a test.
- The full page's match count was announced after a `Task.sleep`. It goes through `editor.scheduler`,
  so a test runs it by hand.

The rest of the code only moves conformances into extensions. In the docs, 12 links went nowhere (one
because a stray fence in the ingest skill's scan.md turned the rest of the page into code), 21 lines
were too long and are broken with their words unchanged, two cards were over, one named a test that is
gone, and Programs and DecisionCommands had no card.

Tried and left out for their false hits: a `transact` with no name, UI numbers outside a style enum,
and a topic untouched by a change to its sources. 0ddaa940 and 0c1d17d4 are on main without a
`Session:` trailer and stay so, as adding one would rewrite main.

LintTests plants each mistake in a small checkout of its own. The whole suite passes, but for one
Neighbors test that timed out on a busy machine: it passed when run again, and takes the same CPU time
built from the commit before this one.

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>
E
git log -1 --format='%h %an%n%s' ; git show --stat --format= HEAD | tail -1; git status --short | wc -l

[2026-12-30 14:10] ASSISTANT:
I committed everything to `claude/loving-sutherland-66ab2b` as `040a0271` (47 files), and the working tree is clean. Nothing is pushed or landed.

The message explains why the lint exists, what it checks, the two fixes that change behavior, and what I left out. It also mentions the Neighbors test that timed out once under load.

It has no `Session:` trailer yet, because the session record gets added when the change lands. `main` has also moved on since this branch started, so landing means bringing the branch up to date and running the lint on the result, since newer commits may have problems of their own.

Want me to run a code review of this commit, so it's ready to land on `main`?

[2026-12-30 14:18] USER:
sorry did you already review

[2026-12-30 14:18] ASSISTANT:
No, there's been no code review. I read through my own source diff before the full test run, mainly to check that the code changes were just the moves and the two small behavior fixes. The tests and the lint also pass, but nobody has looked at it with fresh eyes.

The parts most worth reviewing are `scripts/lint.py`, since a false alarm there would stop everyone's builds, and the paste change in `LineField.swift`. The rest is mostly moved lines and doc fixes.

Want me to run the code review on commit `040a0271` now?

[2026-12-30 14:18] USER:
code review and land

[2026-12-30 14:18] ASSISTANT:
I'll review the commit first and fix anything real it turns up. Then I'll bring the branch up to date with `main` and land it.

[2026-12-30 14:18] ASSISTANT:
The commit is checked out here, so I can read it in place. I'll start with the lint itself, since a false alarm there would stop everyone's builds.

[2026-12-30 14:19] ASSISTANT:
The lint script raises a few suspicions I need to check. Next I'll read the rest of the diff, plus the code around each changed function that the diff doesn't show.

[2026-12-30 14:21] ASSISTANT:
I'll go through the change again from the top, starting with the files that no finding touches.

[2026-12-30 14:22] ASSISTANT:
Two parts were cut short there, so I'll read the full card and topic hunks. I'll also check that each path I added to a card points at a card that really describes that module.

[2026-12-30 14:22] ASSISTANT:
Each relinked sentence leads where it means to. Two things still need opening: where Programs is really described, and how the card reader handles the other ways YAML writes a list.

[2026-12-30 14:23] ASSISTANT:
The review found four problems worth fixing before this lands, all in the lint and how the build calls it. I'm fixing them now, each with a test where the lint's own tests can reach it.

[2026-12-30 14:24] GIT:
rm -rf /private/tmp/claude-501/s/382803128099/scratchpad/rev/nogit; git add -A && git commit -q --amend --no-edit && git log --oneline -1 && git rebase main 2>&1 | tail -4; git status -sb | head -5; git log --oneline -3 | cut -c1-120; python3 -B scripts/lint.py

[2026-12-30 14:25] ASSISTANT:
The rebase was clean, and the lint passes with `main`'s four newer commits included. Next I'll run the lint's own tests on the rebased code, and write this session's record at the same time.
