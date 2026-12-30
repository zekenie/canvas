# Calendar Kit unscheduled timeblock feedback

Claude Code session `a0d7a768-010c-451b-842f-8a8e4865b6ca`, 2026-12-30 04:45 to 2026-12-30 14:10 UTC, on `claude/elastic-feistel-8e417e`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-30 04:45] USER:
i have some feedback for calendar kit. 

sometimes i want to be able to throw some content into a timeblock w/o anything actually being on my calendar. like i want to be able to have timed buckets that are just shapes and not actually on my cal. but then i want to be able to PUT them on my calendar if i want. ya dig? mocks please

[2026-12-30 04:45] ASSISTANT:
I'll look at how the Calendar kit and scheduling work today, then draw the mocks in the app's own look.

[2026-12-30 04:45] ASSISTANT:
Blocks with a time already exist (press B, click an hour), so I'm checking how those look and behave before I draw anything new.

[2026-12-30 04:49] ASSISTANT:
The design is settled and I'm drawing it now: one frame you can play with next to a pretend Apple Calendar, plus four stills of the main steps.

[2026-12-30 04:52] ASSISTANT:
The frames look right. Next I'm shooting the other three and driving the playable one with real drags to check it works.

[2026-12-30 04:53] ASSISTANT:
It all works by hand. Two things to tidy: the new button overlaps the loose cards, and the last still should show the block unselected so its calendar color is visible.

[2026-12-30 04:54] ASSISTANT:
The mocks are up. I'm stopping my background build, since it was loading your Mac and the mocks don't need it, then taking one look at the live page.

[2026-12-30 04:54] ASSISTANT:
Yep, I dig it. I made a mock you can play with: [try it here](https://claude.ai/artifact/SDQ8sdjTbyv4c6vikFRjw8#play-Main), or look at the four steps in the picture above. It puts a day board next to a pretend Apple Calendar.

Part of this already works today: press B, click an hour and name it, and you get a timed block that isn't on your calendar. It's hard to find, though, and there's no way to put it on your calendar.

**What's new in the mock**
- **Throw stuff in:** drop a note on an empty hour and a block forms around it, ready to name. You can also double-click an empty hour to make an empty block.
- **Put on Calendar:** select a block and a button appears beside it. Pick Work or Home and it shows up in Apple Calendar. The side panel has the same control.
- **Telling them apart:** a colored bar down the left means it's on your calendar. A tinted card is a meeting, which you can't move. A plain card with a bar is your own block.

**How I'd have it behave**
- **Moving:** move or rename the block here, or move it in Apple Calendar, and the other follows.
- **Taking it off:** if you take it off, or delete the event in Apple Calendar, the block and everything in it stay on your board.
- **Privacy:** only the title and time go to your calendar, never what's inside. On a shared work calendar, other people could see that title.
- **Pull requests:** one dropped on an empty hour still takes the time itself, as it does now. It gets the same button.

This would be the first time the app writes to your calendar; until now it has only read it. It would only ever touch events you put there from a board, never your meetings.

I tested the main drags and clicks on a local copy, and only checked that the live page draws correctly. Colors and card sizes come from the app's code, but the side panel and the new button are approximate.

Should I plan the build from this mock?

[2026-12-30 05:02] USER:
/compact

[2026-12-30 05:03] COMPACTED:
(the context was summarized here)

[2026-12-30 05:03] USER:
ok this is a great start, i should also be able to click and drag on a day and make one of these unscheduled blocks

[2026-12-30 05:03] ASSISTANT:
Dragging down the empty hours will now make a block of that length. I'll add it to the mock.

[2026-12-30 05:05] ASSISTANT:
The drags all work. Now I'll look at the pictures themselves.

[2026-12-30 05:06] ASSISTANT:
Everything passes. Next I'll put the three moments of the drag into one picture and check the screens I moved things on.

[2026-12-30 05:06] ASSISTANT:
The pictures look right, so I'll update the shared mock.

[2026-12-30 05:07] ASSISTANT:
You can now click and drag on the day to make a block. [Try it here](https://claude.ai/artifact/SDQ8sdjTbyv4c6vikFRjw8#play-Main), or see the three steps in the picture above.

- **Dragging:** press on an empty hour and drag down or up. An outline shows the times as you go, in 15-minute steps.
- **Letting go:** you get a block of exactly that length, ready to name and not on your calendar. Escape while naming removes it.
- **Dragging over a meeting:** the block keeps the times you dragged and sits beside the meeting, as overlapping things already do in the app.
- **After that:** it works like any other block, so you can drop things in, stretch it or put it on your calendar.

**The tradeoff:** today, dragging on empty hours draws a selection box. That drag would now make a block, so to select several things you'd start the drag outside the hours. Nothing changes on the rest of the board.

I also moved the pull request in the mock and made the Put on Calendar button shift when there's no room, because they were getting in each other's way.

I tested all of this with real mouse drags on a local copy, and checked that the updated page draws correctly. It's still only a mock; nothing in the app has changed.

Should I plan the build from this mock?

[2026-12-30 05:11] USER:
Plan the build
I'll plan all of it, including Put on Calendar, and write no code yet

[2026-12-30 05:11] ASSISTANT:
I'll plan the whole thing from the code as it stands. No code gets written this turn.

[2026-12-30 05:14] ASSISTANT:
I'm reading the last few pieces of code: how copies behave and how Apple identifies an event. After that I'll write the plan.

[2026-12-30 05:15] ASSISTANT:
Here's the plan, in two parts that land separately. Part 1 is useful without part 2, and no code is written yet.

## Part 1: Making blocks
- **Drag:** dragging on a day's empty hours makes a block of that length. Hold ⌘ or ⇧ to draw a selection box instead.
- **Double-click:** on an empty hour, this makes a block; today it makes a note.
- **Drop:** a note dropped on an empty hour gets a block around it. Hold ⌘ to just lay it there. Pull requests still take the time themselves, and frames behave as they do now.
- **Length:** a new block is an hour, or shorter if something is next. This also changes B and dropped pull requests, which today always take a full hour.
- **Keys:** `/schedule 2-3:30` will work on a note too.

In a week file, you still open a day first.

**In the code:** Selection gets a general hook for presses on empty canvas, Moving gets one for drops on empty space, and Scheduling uses both. Subboards supplies the block, so Scheduling never needs to know about subboards.

## Part 2: Put on Calendar
- **Where:** a button beside the block, a row in the panel, the right-click menu and a slash command. Finished days don't offer it.
- **Staying in step:** the file remembers what it last agreed with the calendar, so it can tell which side changed. If both changed the same thing, the calendar wins.
- **When it can't follow:** if the event becomes all-day or moves to a day this file doesn't have, the block stays put and comes off the calendar.
- **Deleting and undo:** deleting a block deletes its event, and undo puts it back. Copies start off the calendar.
- **Pull requests:** the event is named once, when you put it on.
- **Agents:** they can't put anything on your calendar. If one moves, renames or deletes a block that's already there, the event follows.

**New since the mock:** if you invite people to the event, the block locks in place like a meeting, and its board stays open. Otherwise, nudging a block could email your guests.

**In the code:** this all lives in Calendars. The app only changes events it created, and checks each one is unchanged before writing. Scheduling gets a small hook so subboard and pull request cards can both show the color bar.

## Checks
- **Tests:** they use the pretend calendar, never yours. One runs random edits from both sides, with undo, to prove a block never ends up with two events.
- **Your help:** I can't test the real Apple Calendar connection. Before part 2 lands, I'd ask you to try it for a few minutes on a throwaway calendar. The main risk is Exchange, which may rename events as they sync.
- **Permission text:** it currently promises "Never changes your calendar", so I'll rewrite it, along with the project rule that says the same. You've already granted access, so macOS probably won't ask again.

I'd build part 1 first, review it and show it to you before starting part 2.

Should I start building part 1?

[2026-12-30 05:15] COMPACTED:
(the context was summarized here)

[2026-12-30 05:21] USER:
Build both parts
I'll go on to Put on Calendar too, stopping for your throwaway calendar test

[2026-12-30 05:22] ASSISTANT:
Building both, starting with part 1. First I'll read the exact code each piece hooks into.

[2026-12-30 05:23] ASSISTANT:
I have the core's side of it. Next I'm reading Scheduling and Subboards in full, since most of part 1 goes there.

[2026-12-30 05:25] ASSISTANT:
The shape of part 1 is clear now. I need a few exact details first: the mock's own snapping rules, the Frame tool's session as a precedent, and how a name field ends on Escape.

[2026-12-30 05:26] ASSISTANT:
I have everything for part 1. Writing it now, starting with the core: a hook for a drop that makes something, and a way for a name field to take a new shape back.

[2026-12-30 05:33] ASSISTANT:
That was only a typo-level error: I called the editor's kit-aware reader where the registry's is right. I'll fix it and write the new tests while the build runs.

[2026-12-30 05:34] ASSISTANT:
While that builds, I'll write the core and shipped-app tests and the docs for part 1.

[2026-12-30 05:35] ASSISTANT:
Still compiling. Docs for part 1 meanwhile.

[2026-12-30 05:35] COMPACTED:
(the context was summarized here)

[2026-12-30 05:36] ASSISTANT:
Part 1 is fully written and compiling. While it builds, I'm reading the calendar code closely for part 2.

[2026-12-30 05:36] ASSISTANT:
The calendar side is clear to me now. Checking on the build before I start part 2's model.

[2026-12-30 05:42] ASSISTANT:
Rerunning part 1's tests with those mistakes fixed, and starting on part 2's model: what a file remembers about a block's event, and the comparison between the two.

[2026-12-30 05:44] COMPACTED:
(the context was summarized here)

[2026-12-30 05:45] ASSISTANT:
Next I'm teaching each open file to run the comparison, write its blocks, and send its changes to the calendar.

[2026-12-30 05:46] ASSISTANT:
The writing side is in place. Next are the button, panel row, menu and slash commands, and I'm checking part 1's test run too.

[2026-12-30 05:47] ASSISTANT:
Checking that two asks for the same block can never overlap, since that's how a block could end up with two events.

[2026-12-30 05:48] ASSISTANT:
Part 1's run finished and it has failures. I'll read those first, before going further with part 2.

[2026-12-30 05:49] ASSISTANT:
Fixing these five now: one is a real gap (a click beside a later meeting should still go beside it), and the rest are mistakes in my tests.

[2026-12-30 05:50] COMPACTED:
(the context was summarized here)

[2026-12-30 05:54] ASSISTANT:
All the modules Calendars needs are already built, so I can check its code on its own instead of waiting for a full build.

[2026-12-30 05:55] ASSISTANT:
SchedulingTests still fails somewhere, so I'll read that first, along with the Calendar kit's first compile errors.

[2026-12-30 05:58] ASSISTANT:
The compile errors are nearly gone. One test still puzzles me: a drag from beside the hours reaches a shape but doesn't select it. I'm checking whether that's a real bug.

[2026-12-30 06:02] ASSISTANT:
The first real build of the Calendar kit is still going, so I'm writing part 2's tests outside the repository until it finishes.

[2026-12-30 06:04] ASSISTANT:
Each part of the kit now compiles alone. Next come the board-level tests, including the one that makes random edits from both sides, with undo, to check that a block never ends up with two events.

[2026-12-30 06:06] ASSISTANT:
While that runs, I'll write the calendar docs. They still say the app never writes to a calendar.

[2026-12-30 06:10] ASSISTANT:
The kit's tests are building. Meanwhile I'm writing the tests for what you see: the pill, the panel line, the menus and the color bar.

[2026-12-30 06:13] ASSISTANT:
The random case was the test fixture holding an old title, not a double event. I'll keep the title in step in the plan itself, and give the test's blocks a proper place on the hours.

[2026-12-30 06:17] COMPACTED:
(the context was summarized here)

[2026-12-30 06:17] ASSISTANT:
Still waiting on the build of the kit's tests. The machine is busy, so I'm checking that it's making progress.

[2026-12-30 06:17] ASSISTANT:
Mine is moving: it has built and is starting the tests. The rest of the load comes from other sessions, so I'll leave those alone.

[2026-12-30 06:18] ASSISTANT:
All the behaviour tests pass, including the random two-sided ones: 201 of 205. The four failures are in the pill's click and the context menu. I'm checking how those two are wired.

[2026-12-30 06:20] ASSISTANT:
Part 2 is being tested as shipped, with every list the repository pins. Meanwhile I'm adding the panel's new menu line to its doc.

[2026-12-30 06:21] ASSISTANT:
The kit's name lives outside the parts, so this part couldn't see it. I'll move it to the model part and check each part on its own before running again.

[2026-12-30 06:22] ASSISTANT:
The kit's tests and the shipped-app tests are running with that fixed. Meanwhile I'm reviewing the code that writes to your calendar, since that's where a mistake would cost most.

[2026-12-30 06:25] ASSISTANT:
Everything I've read so far holds up. The build still has many modules to go, so I'll use the wait for the code review you ask for before any landing.

[2026-12-30 06:27] ASSISTANT:
I'm going over the change a second time, starting with the files the first pass had nothing on.

[2026-12-30 06:29] ASSISTANT:
The review turned up four things worth acting on, so I'm fixing those before the shipped tests run again.

[2026-12-30 06:31] ASSISTANT:
The nested helper functions in one shipped test need marking as main-actor. That's quick to fix, and then both suites run.

[2026-12-30 06:36] ASSISTANT:
The shared checker is slow on this big target, so I'll stop it and go straight to the real run, which has to happen anyway.

[2026-12-30 06:36] ASSISTANT:
Put on Calendar is built, but not finished: its shipped-app tests haven't run yet. They're building now, along with the kit's and the detail panel's tests, and I'll carry on when they finish.

- **Kit tests:** 201 of 205 passed in the last full run. That included random edits from both the board and the calendar, with undo, and no block ever ended up with two events. The four failures came from the tests not turning the kit on. I've fixed that, and this run will confirm it.
- **Code review:** I fixed two problems in the feature:
  - A block could take over an event of your own if it had the same title and time.
  - The panel's calendar menu could act on the block you had selected before.
- **Known limit:** if you copy a board file in the Finder, both copies share the same calendar events. Deleting a block in the copy deletes its event and takes the block off the calendar in the original too. Board files have no identity to tell them apart, so I've written this into the docs and left it as is.

Still to do are the stored-format records, pictures of the button and panel, the whole test suite and the app build. Then I'll stop for your throwaway calendar test. Nothing is committed or landed.

[2026-12-30 06:40] NOTICE:
background task completed: Background command "Build and run the kit's, the panel's and the shipped tests" completed (exit code 0)

[2026-12-30 06:41] ASSISTANT:
The one-line helper trips the compiler's module pass, though the code is valid. I'll move it onto the test's desk, where the same line already compiles.

[2026-12-30 06:41] ASSISTANT:
The three suites are building again. It takes several minutes on this busy Mac, and I'll carry on with the results when they're in.

[2026-12-30 06:44] NOTICE:
background task completed: Background command "Move the helper, then build and run the three suites" completed (exit code 0)

[2026-12-30 06:44] ASSISTANT:
Found a real one: while the pill is pressed, a press is under way, and I'd told the pill to hide whenever anything is. So releasing on it found no pill, and clicking it did nothing.

[2026-12-30 06:45] ASSISTANT:
Selection already treats a button press as "nothing under way" for its own handles. I'll make that answer public and use it for the pill.

[2026-12-30 06:45] ASSISTANT:
The tests caught two real bugs in Put on Calendar, and I've fixed both:

- **The app wouldn't have started.** `/put-on-calendar` also answered to "schedule", which is already a command, so the app refused to load its plugins.
- **Clicking the button did nothing.** It hid itself as soon as you pressed it, so letting go never counted as a click.

The kit's, the shipped app's and Selection's tests are now rebuilding with both fixes. I'll pick up from their results.

[2026-12-30 06:45] COMPACTED:
(the context was summarized here)

[2026-12-30 06:59] NOTICE:
background task completed: Background command "Let the pill show through its own press, then build and run the suites" completed (exit code 0)

[2026-12-30 06:59] ASSISTANT:
The app loads now, the button works, and the kit's and Selection's tests all pass. In the shipped app's tests, 1,974 passed and 5 failed. I'm looking at those five, and at the first pictures.

[2026-12-30 06:59] ASSISTANT:
The drawing and the button match the mock. Of the five failures, four are the repository's pinned lists wanting the new entries, and one is an expectation in my own test. I'll fix them all now.

[2026-12-30 07:00] ASSISTANT:
The pictures match the mock in light and dark: the button beside the block, then the calendar's color down its side once it's on one. The grey pull request in the dark picture is only the test's blank card with no GitHub details.

The shipped-app and skill tests are running again with the pinned lists updated. Once they pass, the whole suite and the app build are all that's left before I hand over.

[2026-12-30 07:00] NOTICE:
background task completed: Background command "Bring the pinned lists up to date, then rerun the shipped and skill tests" completed (exit code 0)

[2026-12-30 07:00] ASSISTANT:
The run left no results at all, so it stopped before any test ran. I'm reading the log to see why.

[2026-12-30 07:00] ASSISTANT:
`SkillTests` is a suite inside another test program, not a program of its own, so the script refused the name. I'll find which one holds it and rerun.

[2026-12-30 07:01] ASSISTANT:
The skill tests turn out to be part of the shipped app's test program, so one run covers both. It's going now. When it passes, I'll run the whole suite and build the app.

[2026-12-30 07:07] NOTICE:
background task completed: Background command "Find the skill tests' program and rerun the shipped app's tests" completed (exit code 0)

[2026-12-30 07:08] ASSISTANT:
The only change to that file is my temporary entry. I'm removing it and the pictures' code, keeping a copy in my scratch folder, then running every test, the app build and the speed checks in one go.

[2026-12-30 07:08] ASSISTANT:
The remaining pictures look right too, zoomed out included. While that runs, I'll mark the code review's findings with what became of each, using their original wording.

[2026-12-30 07:08] ASSISTANT:
The code review is closed out: three of its four findings are fixed. The fourth stays as a known limit: if you duplicate a board file, both copies own the same calendar events, so deleting a block in one also deletes its event for the other.

Every test, the app build and the speed checks are running now. When they pass, I'll hand over for your calendar test.

[2026-12-30 07:42] NOTICE:
background task completed: Background command "Run every test, build the app, then the speed checks" completed (exit code 0)

[2026-12-30 07:43] ASSISTANT:
Every test passes and the app builds, with nothing temporary left in the code. One thing is still open: the speed checks failed on many things my change doesn't touch. They're running again on the code before my change and then on mine, so I can tell whether I slowed anything down. I'll hand over once I've compared the two.

[2026-12-30 08:14] NOTICE:
background task completed: Background command "Run the speed checks on the code before my change and on mine, and compare" completed (exit code 0)

[2026-12-30 08:15] ASSISTANT:
The pull request cards cost the same with and without my change. The other two filters matched nothing, so I'll give the zoomed-in and highlight checks the same treatment under their real names.

[2026-12-30 08:22] ASSISTANT:
No slowdown: timed side by side, the two versions come out the same, so the failed speed checks are just this busy Mac. I'll clean up my comparison copy and hand over.

[2026-12-30 08:22] ASSISTANT:
Both parts are built and ready for you to try, and nothing has landed. You can drag, double-click or drop a note on a day's empty hours to make a block, then put it on your calendar if you want. Every test passes and nothing got slower, but the tests only use a pretend calendar, so your real one is still untested.

Open this build:

```bash
open /Users/zekenie/code/native-canvas/.claude/worktrees/elastic-feistel-8e417e/build/InfiniteCanvas.app
```

1. In Apple's Calendar, make a calendar called "Throwaway". Put it on an Exchange account if you have one, because Exchange can rename events as they sync, and that's the main risk.
2. In the app, choose File ▸ New from Calendar ▸ Today and allow calendar access.
3. Drag out a block, name it, click **Put on Calendar** and pick Throwaway. One event should appear.
4. Move and rename the block, then move and rename the event in Calendar. Each should follow the other.
5. Wait a minute or two for it to sync, then move the block again. There should still be only one event.
6. Delete the block and its event should go. Press ⌘Z and both should come back.

**Known limit:** don't duplicate a board file that has blocks on your calendar. Both copies own the same events, so deleting a block in one deletes the event for both.

Did every block keep exactly one event on your throwaway calendar?

[2026-12-30 09:16] COMPACTED:
(the context was summarized here)

[2026-12-30 14:10] USER:
Yes, land both parts
I'll merge making blocks and Put on Calendar to main

[2026-12-30 14:10] ASSISTANT:
I'll commit both parts with the session record and merge them to main.

[2026-12-30 14:10] ASSISTANT:
Main has moved on by two commits, both about mentions. I'll write the record and then check what overlaps.
