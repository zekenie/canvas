# Fix the crash when a window closes mid-formula

Claude Code session `b7bc7983-9faf-4ef7-ac4f-8fa03c233f47`, 2026-12-14 18:27 to 2026-12-14 18:55 UTC, on `claude/formula-window-close-crash-9e7b71`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-14 18:27] USER:
Background (from the session that started this one):
Infinite Canvas is a native macOS canvas app (Swift 6, AppKit), built with `./build.sh` and tested with `./test.sh`. Read `CLAUDE.md` first, then `.claude/rules/formulas.md` and `.claude/rules/testing.md`: they set the rules for tests (never touch the person's pasteboard, the app's socket, the network or their Claude Code, and close the boards a test edits) and for changes. If a build says "this SDK is not supported by the compiler", prefix the command with `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`.

The crash was found while testing a different change, on the branch `claude/intelligent-edison-e61192`. That change doesn't touch `Sources/FormulaFaces`, and the crash happens on `main` without it, so the user wants it fixed on its own, from `main`. Don't use or build on that branch. Other sessions are working in other worktrees of this repository: leave their files, branches and running processes alone.

The user likes short reports in plain words, and wants the actual cause fixed, not only the one spot that happened to crash.

Task:
Fix a crash that is on `main` (`9db600b9`): closing a window while a formula is being typed in it can crash the app with "Fatal error: Attempted to read an unowned reference but object … was already destroyed".

**What's known**
- The stack, from `~/Library/Logs/DiagnosticReports/CompositionTests-2026-12-14-121230.ips`: the task in `InPlaceWriting.titles(for:)` (`Sources/FormulaFaces/Suggesting/SuggestingNames.swift:172`) → `refresh(_:)` (`Sources/FormulaFaces/Writing/WritingShow.swift:29`) → `label(_:)` (line 53) → `words(of:on:)` (`Sources/FormulaFaces/Writing/InPlaceWriting.swift:74`), which reads `editor`.
- `InPlaceWriting` holds `unowned let editor: CanvasEditor`. The task takes a strong `self`, awaits `FileTitles.read`, then checks that the session is still the current one and carries on. If the window closed during the await, the editor is freed while the session still looks current. I read this from the code and the stack; I haven't confirmed why the session isn't ended first.
- Other tasks in the same service resume after an await in the same way, so check each: `readFacts` and the `evaluating` task in `Suggesting/Suggesting.swift`, `aim(at:byKeys:in:)` in `Suggesting/Pointing.swift` (and what `wouldSay` awaits), `answering` in `Suggesting/SuggestionAnswers.swift`, the `words` task in `Suggesting/SuggestingTake.swift`, and the `asking` task in `Writing/WritingNew.swift`.
- `FormulaLooking` in the same module already handles this with `weak var editorIfOpen`, checked after each await (`Looking/FormulaLooking.swift:30`, `:98`, `:301`; `Looking/LookingWork.swift:24`, `:36`).

**Reproducing it**
It never crashed run alone, only on a busy machine. Build once with `./test.sh CompositionTests`, then start 12 copies of `build/debug/CompositionTests/CompositionTests` at the same time with `TEST_FILTER="Pictures of the field"` (the suite is in `Tests/CompositionTests/FieldShippedTests.swift`). On `main`, three such rounds crashed 6, 1 and 1 of the 12.

**How to go about it**
Look for the root first: whether the writing session should end when its window or editor goes, so that one place covers every task. If that can't be made certain, use the `editorIfOpen` pattern that's already in the module. Either way, keep it to one rule that a task added later will follow, not six separate patches.

**Done means**
- A test that needs no load and fails on `main`: the editor goes while one of these awaits is still pending. Cover each place that resumes after an await.
- Three or more rounds of the loaded run above with no crash.
- The whole `./test.sh` passes. One timing test in MentionsTests ("listing the unnamed costs…") can fail on a busy machine and passes when run alone.
- If the fix sets a rule that later code must follow, `.claude/rules/formulas.md` says it.
- The work is committed on your branch. Don't merge or push: the user decides when it lands, after a code review. Finish with a short, plain report: what caused it, what you changed, and what you ran.

Shared notes folder for this group of sessions (outside the repo; read siblings' notes there, leave hand-over notes or large findings there instead of pasting them into messages): /Users/zekenie/Library/Application Support/Claude/side-session-notes/local_39e9ebd6-694d-4df0-8f02-040f6bd120ab

[2026-12-14 18:35] ASSISTANT:
None of them freed the editor at all, so something in the test's setup is holding it. I'm finding out what.

[2026-12-14 18:36] ASSISTANT:
The test's own autorelease pool was holding the windows. I'll do each test's setup in its own pool, as Neighbors' closing test does, and run again.

[2026-12-14 18:36] ASSISTANT:
On `main` it fails with exactly the reported fatal error. Running each case on its own shows which ones do:

[2026-12-14 18:37] ASSISTANT:
The engine has a public hook that cuts its runs short (`formulas.cutsRuns`), so every ask has to come back later, as on a busy machine or a big board. I'm turning it on just before each trigger.

[2026-12-14 18:40] ASSISTANT:
Cutting every run means nothing ever comes back, so the hook has to cut only the run on the main actor, once, and let the rest finish:

[2026-12-14 18:41] ASSISTANT:
With every run cut, nothing comes back until the hook is taken off, which the close can do itself just before the window goes. That makes each engine wait certain. Rewriting the test cleanly:

[2026-12-14 18:43] ASSISTANT:
The "rows of the list" case didn't ask the engine anything new: `sum(` offers names it had already worked out. A quick probe for text that does ask:

[2026-12-14 18:47] ASSISTANT:
The diff is what I intended. Now the rule goes into `.claude/rules/formulas.md`:

[2026-12-14 18:52] ASSISTANT:
One failure, in LanguageModelsTests, which this change doesn't touch. It looks load-sensitive, so I'm running it alone and checking the rest of the log.

[2026-12-14 18:53] ASSISTANT:
It fails when run alone too. Reading the test to see why:

[2026-12-14 18:53] ASSISTANT:
`git diff main` shows far more than my change, so `main` has moved since this branch was made. Checking what landed, and whether it touches this.

[2026-12-14 18:53] GIT:
cd /Users/zekenie/code/native-canvas/.claude/worktrees/formula-window-close-crash-9e7b71; git merge-base HEAD main; git log --oneline HEAD..main | cut -c1-160; git diff --stat HEAD main -- Sources/FormulaFaces Tests/FormulaFacesTests .claude/rules/formulas.md Sources/LanguageModels Tests/LanguageModelsTests | tail; git status --short

[2026-12-14 18:53] ASSISTANT:
It's intermittent: it passed on two of three runs like that, and on three of three without the session's environment variables. A plain `./test.sh` reruns what hasn't passed, so I'm running it again:

[2026-12-14 18:53] ASSISTANT:
Everything passes on this run. Now the loaded reproduction: rounds of 12 copies at once.

[2026-12-14 18:55] ASSISTANT:
60 loaded runs, no crash. Before committing, a quick scan of the other modules for the same mistake, so I can tell you whether it's only here:

[2026-12-14 18:55] ASSISTANT:
The looking side of the module checks for a closed window after each of its waits, and the other two hits hold their editor weakly, so nothing else needs the same fix. Committing.

[2026-12-14 18:55] GIT:
cd /Users/zekenie/code/native-canvas/.claude/worktrees/formula-window-close-crash-9e7b71; git diff Tests/FormulaFacesTests/main.swift | grep "^[+-]run"; git add Sources/FormulaFaces Tests/FormulaFacesTests .claude/rules/formulas.md && git commit -q -F - <<'EOF'
Closing a window while a formula is typed no longer crashes: the field waits for everything through one method, which holds nothing of it meanwhile

The field's service holds its editor unowned, and three of its seven waits (what
the shape answers to, the file's titles, the name of a value pointed at) kept
the service across the wait. A window closed then left the service alive over a
freed editor, and it, or any other wait of the field coming back to it, read the
editor gone. EditorService's doc already says a task holds its service weakly and
across no await.

Ending the writing session as the window goes was looked at and left: the app
does close the card as it asks to close, but an editor can be let go without
being told, and nothing can be read of it by then. So the rule is in how the
field waits: InPlaceWriting.waiting(for:on:then:). Working out a pointed value's
name waits again and again, so it is static now and takes what it reads of the
board up front.

WritingClosingTests close the window at each wait, with no load.

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>
EOF
git log --stat --oneline -1 | cat; git status --short

[2026-12-14 18:55] WRAP-UP:
Fixed in a17e851f on this branch, not merged or pushed: the writing field no longer outlives its editor during a wait. 60 loaded runs had no crash; `./test.sh` passed on the second run, after one LanguageModels test failed on the first. No code review yet.
Ask: Want a code review of the fix before it lands?

[2026-12-14 18:55] ASSISTANT:
**Fixed in `a17e851f`** on this branch; not merged or pushed.

**Cause.** The writing field relies on its editor staying alive but doesn't keep it alive itself. Three of its seven waits held on to the field while waiting: what the shape answers to, the file's titles, and the name of a value you point at. If the window went during one of them, the field outlived its editor and then read it. The other four waits were fine on their own, but would crash the same way once one of those three had kept the field alive. The code already had a rule against this; these three broke it.

**Ending the writing session instead.** The app already closes the field when a window is asked to close, which cancels these waits. From reading the code, a normal window close in the app shouldn't hit the crash; I didn't try it in the running app. But an editor can also be released with no notice, as the tests do, so ending the session can't be relied on.

**Change.**
- The field now waits for everything through one method, `waiting(for:on:then:)`, which doesn't hold the field while it waits.
- Naming a pointed-at value waits several times, so I restructured it to stop holding the field too.
- `.claude/rules/formulas.md` now says new waits go through that method and get a test.

**What I ran.**
- **New tests (`WritingClosingTests`):** 11 cases that close the window during each wait, with no load needed. On `main`'s code the six that go through the three broken waits crash with your error. The other five pass there, and guard the waits that were already right.
- **Loaded run:** 5 rounds of 12 copies, no crashes.
- **`./test.sh`:** the first full run had one failure in `LanguageModelsTests` ("at most as many calls run at once…", a 10 s timeout). It also failed some of the times I ran it alone, then passed when I reran the suite. This change doesn't touch that module, so it looks like a flaky test worth a separate look.

`main` has gained two commits since this branch started; neither touches these files.

Do you want a code review of the fix before it lands? (Review it, or leave it for now.)
