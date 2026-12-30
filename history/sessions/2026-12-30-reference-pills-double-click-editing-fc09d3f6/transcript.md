# Reference pills double-click editing

Claude Code session `fc09d3f6-b2be-480f-94f2-2eac488ba625`, 2026-12-30 04:29 to 2026-12-30 14:11 UTC, on `claude/gallant-perlman-1ca96d`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-30 04:29] USER:
ux issue w/ reference pills when you double click into them you're editing text instead of navigating. i keep expecting it to navigate

[2026-12-30 04:29] ASSISTANT:
I'll look at how a double-click on a pill is handled today, and what was decided about it before.

[2026-12-30 04:30] ASSISTANT:
You're right, and ⌘↓ on a pill already goes to its original, so the double-click is the odd one out. It edits because the first design put navigation on the small leading symbol only. I haven't changed any code yet.

**There are two causes**
- A double-click runs the pill's "open", which means editing its text.
- If the pill is already selected, the first click alone starts editing. Changing only the double-click would still leave you in the text.

**Plan**
- **Double-click goes to the original.** It does what the leading symbol and ⌘↓ do, on any board, and ⌘[ brings you back. A query pill goes to whatever it found.
- **It works everywhere you'd double-click a pill:** zoomed out, locked, on the pill at the top of an expanded reference, and on its sidebar row.
- **A single click only selects,** even if the pill is already selected. Expanded references already work this way.
- **You edit with Return, as now,** or with a new right-click item, Edit Reference. That item replaces click-to-edit for the mouse, like Edit Search on GitHub cards.
- **A pill with nowhere to go still edits on double-click:** one that's empty, whose original was deleted, or whose query found nothing.

What you lose is clicking a selected pill to retype it. I considered keeping that with a short delay, as Finder does for renaming, but a slow double-click would still drop you into the text.

I'd add tests for each case and update the docs in the same change.

Should I go ahead and build this?

[2026-12-30 04:30] USER:
mock

[2026-12-30 04:30] ASSISTANT:
I'll mock it as something you can actually double-click, since the change is in how it feels rather than how it looks.

[2026-12-30 04:31] ASSISTANT:
Here's the clickable mock. Double-click the pills, or right-click one, and switch to Today to compare. The drawing follows.

[2026-12-30 04:31] ASSISTANT:
In the mock, double-clicking a pill takes you to its original, and editing moves to Return or right-click.

What to try:
- **Double-click "Pricing rules"**: Proposed goes to the note on the Billing board, and Back returns you to the pill. Today opens the text field with its list.
- **Select the pill first, then double-click it**: in Today, the first click alone starts editing. In Proposed, it still navigates.
- **Right-click a pill**: Edit Reference is the new item. Return on a selected pill also edits, as it does now.
- **Double-click "Old rates"**: its original was deleted, so there's nowhere to go and it edits in both modes.

The colors and pill size come from the app's own values, but the icons are stand-ins and the right-click menu is shortened. I haven't clicked through the mock myself, so if something in it seems off, it may be the mock and not the design. The app's code is still unchanged.

Should I go ahead and build the Proposed version?

[2026-12-30 04:34] USER:
Build it
Double-click navigates everywhere; Return or right-click edits. Tests and docs included

[2026-12-30 04:40] ASSISTANT:
Pills now navigate on double-click, and the existing Selection, sidebar and References tests still pass. Next I'm writing tests for the new behavior.

[2026-12-30 04:43] ASSISTANT:
The docs are written. Two of the new test files don't compile yet, so I'm fixing those and re-running the affected suites.

[2026-12-30 04:43] COMPACTED:
(the context was summarized here)

[2026-12-30 04:54] ASSISTANT:
The build is written, but it isn't verified yet. The first full pass of the affected tests is still running, slowed by other builds on this Mac. I'll carry on when it finishes.

- **Double-click goes to the original.** It works on the pill whether or not it was already selected, and also when it's zoomed out, locked, on top of an expanded reference, or on its sidebar row.
- **Return or the new right-click Edit Reference edits the pill.** A single click only selects it.
- **Tests and docs are written.** They cover each of those cases, plus pills with nowhere to go, which still edit on a double-click.

After this pass I'll fix anything it turns up, then run the whole suite once.

[2026-12-30 05:00] NOTICE:
background task completed: Background command "Fix the test files and run the affected targets together, across the cores" completed (exit code 0)

[2026-12-30 05:01] ASSISTANT:
The gallery stage uses a manual scheduler, which explains the two shipped failures: the test helper never let the scheduled navigation run. I'm fixing that helper and adding the new tests.

[2026-12-30 05:08] ASSISTANT:
The double-click tests you asked for now pass, and the full suite is running. I'll report its result and then check that the app itself builds.

Testing turned up two problems beyond the original plan, both fixed:

- **Small expanded references:** when zoomed out, the first click brought up resize handles that caught the second click, so nothing opened. A double-click on the pill now wins over the handles.
- **The pill's leading symbol:** the first click already navigated, so the second landed on whatever was under the pointer at the destination. That second click is now ignored.

A new test double-clicks at five points along the pill at five zoom levels, both collapsed and expanded, in the full set of shipped plugins. Every one goes to the original.

[2026-12-30 05:39] NOTICE:
background task completed: Background command "Run the full test suite, its executables in parallel across the cores" completed (exit code 0)

[2026-12-30 05:50] ASSISTANT:
The full suite finished with 14,229 passes and 4 failures. None of the four is a double-click or reference test, but I don't know yet whether my change caused any of them.

All four gave up waiting for something to happen, and this Mac is heavily overloaded right now. I re-ran each one alone, three times:

| Test | Re-run alone |
|---|---|
| Jump To fits a big frame | passes every time |
| Back button in the sidebar's inspector restores the view | fails every time |
| Hover lights 10,500 neighbors | fails every time |
| Settings pane saves another key | fails every time |

I'm now running the last three on the commit I started from, in a scratch copy. If they fail there too, my change isn't the cause; if they pass, I'll track down what I broke. The app build is also still running.

[2026-12-30 05:55] NOTICE:
background task completed: Background command "Build the app, warnings as errors" completed (exit code 0)

[2026-12-30 05:55] ASSISTANT:
The app builds cleanly with your change, with no warnings. I'm still waiting for the three failing tests to run on the starting commit, which will show whether my change caused them.

[2026-12-30 05:56] NOTICE:
background task completed: Background command "Run the three tests on the starting commit, for comparison" completed (exit code 0)

[2026-12-30 05:58] ASSISTANT:
Double-clicking a reference pill now takes you to its original, everywhere you asked for. All the double-click and reference tests pass and the app builds without warnings, but I haven't clicked through it on screen myself. Nothing is committed.

- **Double-click:** goes to the original, even on another board, and ⌘[ brings you back. It works zoomed out, on locked pills, on the pill above an expanded reference, and on sidebar rows.
- **Single click:** only selects, even if the pill was already selected.
- **Editing:** use Return or the new right-click **Edit Reference**. On an expanded reference, Return still opens what it shows, so use **Edit Reference** to change its pill.
- **Pills with nowhere to go:** empty pills and deleted originals, for example, still edit on double-click.

**Also fixed**
- On small expanded references, resize handles could catch the second click.
- Double-clicking the pill's leading symbol could send the second click to whatever was under the pointer at the destination.

**My call on expanded references:** double-clicking the body still opens or edits what's shown there. Where that did nothing before, such as on a table, it now goes to the original.

**Tests:** the full suite had 14,229 passes and 4 failures, all waits that timed out while this Mac was overloaded. None of the four is a double-click or reference test:
- The Jump To test passed all three times when re-run alone.
- I ran the other three six times alongside the commit I started from, and both versions did about the same:

| Test | With this change | Starting commit |
|---|---|---|
| Sidebar back button | 6 of 6 passed | 6 of 6 passed |
| Hover lights neighbors | 5 of 6 passed | 5 of 6 passed |
| Settings key pane | 2 of 6 passed | 1 of 6 passed |

So I don't think this change caused them. I haven't had a fully green run of the whole suite, though.

To try it, open this build:

```bash
open "/Users/zekenie/code/native-canvas/.claude/worktrees/gallant-perlman-1ca96d/build/InfiniteCanvas.app"
```

Want me to review the code, then commit this and merge it into main?

[2026-12-30 14:10] USER:
Review and land
Reviews the code, fixes real problems, then commits and merges into main
