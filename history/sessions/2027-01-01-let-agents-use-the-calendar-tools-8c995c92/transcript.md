# Let agents use the calendar tools

Claude Code session `8c995c92-b5fd-47d7-b848-5f3f91f5e7a7`, 2027-01-01 16:38 to 2027-01-01 17:49 UTC, on `claude/agents-use-calendar-tools-646151`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2027-01-01 16:38] USER:
Background (from the session that started this one):
The user builds Infinite Canvas, a native Mac canvas app, and manages this session directly. Separately, they're reworking the skill that teaches agents to draw boards. The trip board was a test of it, and they liked it: each day is a column, each town slept in is a frame around its days, tickets sit in the day they're for, and arrows say what to settle first. A picture is at `/private/tmp/claude-501/s/667283625040/scratchpad/trip/final/[redacted: from a user's report]`, in a temporary folder that a restart can clear. Look at it, but don't change that board or any other board open in their app. They prefer few words, plain language, one picture and one short question at a time, and are often on a phone.

Task:
The user's words: "spawn a new seperate thread I can manage to make it possible for the agent to use these tools". "These tools" are Infinite Canvas's calendar tools. They asked after looking at a board an agent drew for a trip: "This is awesome. Might benefit from calendar tools."

Make it possible for an agent, working through the `canvas` command, to use the calendar tools on a board like that one.

First look at the code and show the user a short plan, in plain words and with one concrete example from a trip. Ask at most one short question. Write code once they're happy with the plan, and ask before landing on main.

What an agent can't do today, checked on 2027-01-01 against the running app (build `3980b9151e3c`, slightly older than main):
- Draw a day: `canvas draw` refuses `calendar-day` with `not_placeable` ("no tool places one").
- Start a calendar file: `canvas new` makes an empty board. Calendar files come only from File ▸ New from Calendar: today, this week, or a sprint of one to four weeks.
- Give a note a time: `time-slot:` belongs to `pull-request` and `subboard` only, and a `sticky-note` refuses it.
- Have hours on an ordinary board: `registrar.hours` has one contributor, `Sources/Calendars/CalendarPlugins.swift`, for boards of a calendar file. A subboard with a `time-slot:` is accepted on an ordinary board in a dry run, but there are no hours there to put it on.
- Put a block on a real calendar: `on-calendar` is read-only to scripts, by design.

According to `docs/topics/calendars.md`, a calendar file's days are also placed by the app and read-only, so a plan can't group them by town or move them. The agent that drew the trip had read `.claude/skills/canvas/reference/calendars.md`, and drew its days as plain frames with a date field.

Decisions to bring to the user in the plan, not to settle alone: whether days and hours should work on any board, or agents should be able to start a calendar file, or both; and whether an agent may ever put something on a person's real calendar. The repository's rule today is that only the person does that by hand, so changing it is their call.

Where to look: `.claude/rules/calendars.md` and `.claude/rules/scheduling.md`, then search their texts in `docs/topics/`; `Sources/Calendars`, `Sources/Scheduling`, and `.claude/rules/command-line.md` for `canvas draw`. Follow the repository's `CLAUDE.md`. Tests never read or write a real calendar: use `PretendCalendar`, or `CANVAS_CALENDAR` with the app.

Done means: what the user agreed to works through `canvas`, it's tested, the topic docs say so, and so does the canvas skill's calendar page. `.claude/skills/canvas/SKILL.md` itself is being reworked in another session, so keep any change there to what the tests require, and tell the user what it should say about calendars.

Shared notes folder for this group of sessions (outside the repo; read siblings' notes there, leave hand-over notes or large findings there instead of pasting them into messages): /Users/zekenie/Library/Application Support/Claude/side-session-notes/local_6065c83d-b722-4908-8e37-83e92eff263a

[2027-01-01 16:38] ASSISTANT:
I'll look at the trip picture, the sibling notes and the calendar code first, then bring you a short plan.

[2027-01-01 16:39] ASSISTANT:
I've read the calendar code and have a likely approach. Next I'm mocking up part of your trip with real day cards, in a scratch copy, so the plan comes with a picture.

[2027-01-01 16:39] ASSISTANT:
The picture tool on this Mac is from an older build that doesn't know calendars, so I'm building this copy of the app to draw the mock properly.

[2027-01-01 16:40] ASSISTANT:
The copy of the app is still building. When it's done I'll draw the picture and send you the plan.

[2027-01-01 16:43] NOTICE:
background task completed: Background command "Build this worktree's copy of the app" completed (exit code 0)

[2027-01-01 16:43] ASSISTANT:
The days draw well. I'll tidy the mock so its colors mean what they do on your board, then crop it for a phone.

[2027-01-01 16:43] WRAP-UP:
The plan is ready: an agent could put real calendar days on any board and give things on them a time, without touching your real calendar. There's a mock of two towns from the trip. No app code is written yet.
Ask: Should I build it this way?

[2027-01-01 16:43] ASSISTANT:
The plan is to let an agent put real calendar days on any board. I haven't written any app code yet. The picture I sent is a mock of [redacted: from a user's report] from your trip: the app drew it, but I made up the times.

**What changes on a board like the trip**
- Each day is a real day card that the agent can put inside a town and move around.
- Things in a day get a time. For example, the agent could put [redacted: from a user's report] on [redacted: from a user's report] from 2:00 to 4:30, still orange for "book now".
- Opening a day shows its hours, and you can drag things to other times.

**What you'd give up**
- Up and down in a day would mean time of day. On your board now it means when to book.
- Prices and "booked" boxes would be inside the day, one click in.

**What I'd leave alone**
- **Your real calendar:** these days wouldn't read it or write to it. Only you can put something on it, by hand, as now.
- **Calendar files:** only you could start one, from the File menu. They show your real meetings and fix where the days go, so they don't suit a trip grouped by town.

Should I build it this way, or should agents also be able to start calendar files, for things like "set up my week"?

[2027-01-01 16:54] USER:
Sorry I'm lost

[2027-01-01 16:54] ASSISTANT:
My fault, that was too much at once.

You said the trip board might benefit from calendar tools. Right now an agent can't use them: the days it drew are plain boxes, with no hours in them.

I'd change that, so an agent can draw real calendar days. In the picture I sent, [redacted: from a user's report] sits in Friday's afternoon because it has a time, 2:00 to 4:30. Nothing would touch your real calendar.

Do you want days on the trip board to look like that picture?

[2027-01-01 16:57] USER:
Yes Claude that is what I asked for

[2027-01-01 16:58] ASSISTANT:
Good, building it now. I'll come back with your trip drawn by an agent on a board of its own, and nothing lands on main until you say so.

[2027-01-01 17:01] ASSISTANT:
The main code is written: an agent can draw a day on any board, and that day gets its own hours. Next I'm compiling it and running the tests it affects, and I'll write the new tests while those run.

[2027-01-01 17:02] ASSISTANT:
Now the test for what you asked for: an agent drawing the trip through `canvas draw` on an ordinary board.

[2027-01-01 17:03] ASSISTANT:
A plugin can already tell formulas what a card stands for, so `parent.day` can work with a small addition. I'll add it.

[2027-01-01 17:04] ASSISTANT:
Tests about days are running. While they go, I'm writing the agent's instructions for drawing days.

[2027-01-01 17:04] COMPACTED:
(the context was summarized here)

[2027-01-01 17:05] ASSISTANT:
No more waiting on a timer: the run will tell me when it's done. I'm writing the instructions page now.

[2027-01-01 17:05] ASSISTANT:
Two fixes: one test used a function wrongly, and I edited a test file while it was compiling. I'll finish all the edits first, then build once.

[2027-01-01 17:06] ASSISTANT:
While that runs, I'm preparing your real trip as an agent would draw it, on a separate scratch file, with its types, colors and arrows.

[2027-01-01 17:06] ASSISTANT:
Everything is in place for the trip. The day tests are still compiling, and I'll pick up when they report.

[2027-01-01 17:07] NOTICE:
background task completed: Background command "Lint, then build and run the tests about days" completed (exit code 0)

[2027-01-01 17:07] ASSISTANT:
Only missing imports. Fixed, and running again.

[2027-01-01 17:08] ASSISTANT:
Reading back through my change, I found three small things to tidy. I'll make them once this run finishes, so I don't disturb the build again.

[2027-01-01 17:10] NOTICE:
background task completed: Background command "Run the day tests in both test sets" completed (exit code 0)

[2027-01-01 17:10] ASSISTANT:
The trip is ready to draw as soon as the tests pass and the app is built.

[2027-01-01 17:20] NOTICE:
background task completed: Background command "Run the affected test sets, whole, in parallel" completed (exit code 0)

[2027-01-01 17:21] ASSISTANT:
Days already work. I'm now letting one script put several timed things on a day at once, as an agent would naturally write it.

[2027-01-01 17:22] ASSISTANT:
Those two are in. Now I'm updating the lists that name every kind and plugin, then rerunning everything.

[2027-01-01 17:22] ASSISTANT:
The full check is running. When it passes I'll build the app and have it draw your trip.

[2027-01-01 17:23] NOTICE:
background task completed: Background command "Write the page of kinds, then run the affected test sets" completed (exit code 0)

[2027-01-01 17:23] ASSISTANT:
Missing imports again, in the two new files. It failed fast, so little was lost. To stop that costing a whole run, I'll compile just those parts first.

[2027-01-01 17:23] ASSISTANT:
That part builds and passes. The full set is running now.

[2027-01-01 17:24] USER:
once this is in, once it's code reviewed, please go ahead and land this

[2027-01-01 17:24] ASSISTANT:
Will do: tests, then the trip drawn for real, a code review, and then it lands on main. I won't need to ask you again unless the review turns up something only you can decide.

[2027-01-01 17:25] ASSISTANT:
Main has moved on by three changes since I started, including a new "inbox" that touches some of the same lists. I'll bring my work up to date with it before the final test run, so what lands is what was tested.

[2027-01-01 17:37] NOTICE:
background task completed: Background command "Write the page of kinds, then run the affected test sets" completed (exit code 0)

[2027-01-01 17:37] ASSISTANT:
Everything passes: 4,384 tests across those six sets. Next I'm bringing in the latest main, then building the app.

[2027-01-01 17:37] GIT:
git add -A && git commit -q -m "wip: days on any board" && git rebase main 2>&1 | tail -8; git status --short | grep -E "^(UU|AA|U|.U)"

[2027-01-01 17:38] ASSISTANT:
Just lists that both sides added to. Taking main's version of each and adding days to it.

[2027-01-01 17:38] GIT:
python3 - <<'E'
import re
def ours(p, edits):
    s=open(p).read()
    s=re.sub(r'<<<<<<< [^\n]*\n(.*?)=======\n.*?>>>>>>> [^\n]*\n',lambda m:m.group(1),s,flags=re.S)
    for a,b,n in edits:
        assert s.count(a)==n,(p,a,s.count(a)); s=s.replace(a,b)
    open(p,'w').write(s)
ours('Tests/CompositionTests/CommandLineTests.swift',[('the kinds drawn here: api, class,','the kinds drawn here: api, calendar-day, class,',2)])
ours('Tests/CompositionTests/MeasureTests.swift',[('["database", "frame", "github-search", "inbox"','["calendar-day", "database", "frame", "github-search", "inbox"',1),('"smallest": ["database": [96, 64]','"smallest": ["calendar-day": [96, 96], "database": [96, 64]',1)])
ours('Tests/CompositionTests/main.swift',[('calendarShippedTests, cardDropShippedTests','calendarShippedTests, drawnDayShippedTests, cardDropShippedTests',1)])
E
grep -rln "^<<<<<<<\|^>>>>>>>" Tests Sources docs Package.swift .claude | head; git add -A && GIT_EDITOR=true git rebase --continue 2>&1 | tail -2; git log --oneline -3; grep -c "inbox" .claude/skills/canvas/reference/kinds.md; python3 scripts/lint.py | tail -4
S=/private/tmp/claude-501/s/152707909135/scratchpad; (./build.sh > $S/build.log 2>&1; tail -4 $S/build.log)

[2027-01-01 17:38] AGENT Code review of days on any board:
Review one change for correctness bugs. Work read-only in /Users/zekenie/code/native-canvas/.claude/worktrees/agents-use-calendar-tools-646151 (a git worktree; the branch's tip is one commit on top of local `main`). See it with `git diff main...HEAD` (start with `-- Sources Package.swift`, then `-- Tests`, then `-- docs .claude`). Edit nothing, run no build or test (another process is building there), start no app, commit nothing.

What the change is for: an agent using `canvas draw` can now draw a real day card (`calendar-day "2027-06-15"`) on any board, with hours on the day's own board, and give subboards a `time-slot:` there. Before, only a calendar file (made by a person from the File menu, which follows their real macOS calendar) had days.

Invariants it must hold:
1. A drawn day never reads or writes the person's real calendar: no lease/reading asked for it, no meeting put on it, nothing on its board can be put on a calendar, and a block carried onto it from a calendar file's own day comes off the calendar (its event deleted, as when a block leaves the hours). `CalendarBoard.keeps(_:)` vs `day(of:)` in Sources/Calendars/Board is the distinction; check every caller of `day(of:)` across Sources/Calendars asks the right one, including Hours/, Cards/ (PutOnCalendar.swift), Files/ and any menu, overlay or commit follow-up.
2. `CalendarBoard.drawnDays` is right after every kind of commit: added, changed, deleted, moved between boards, deleted with an owning board (cascade),  […2004 more chars]

[2027-01-01 17:38] ASSISTANT:
The code review has started, and the app is still building. Next comes your trip.

[2027-01-01 17:41] ASSISTANT:
The review found three real problems, and I agree with all of them:

1. A note placed next to one timed thing can land on top of another.
2. Changing a day's date to one that's already on the board leaves two days with the same name.
3. A day drawn after midnight, on a board left open overnight, might not know it's today.

Fixing them now.

[2027-01-01 17:43] ASSISTANT:
The calendar fixes pass. Now the drawing tests for the other two fixes, and the app build right after, in the background.

[2027-01-01 17:43] ASSISTANT:
The tests and the build are running. Once the app is ready, it draws your trip.

[2027-01-01 17:44] USER:
please land this asap

[2027-01-01 17:44] ASSISTANT:
On it. I'm preparing the commit while the last checks finish, and I'll land the moment they pass.

[2027-01-01 17:44] ASSISTANT:
Swapped. Now the final run on exactly what will land, while I clean the record and write the commit.

[2027-01-01 17:45] ASSISTANT:
The commit message is written and main hasn't moved. I'll land it as soon as this test run passes.

[2027-01-01 17:49] NOTICE:
background task completed: Background command "Final test run on what will land" completed (exit code 0)

[2027-01-01 17:49] ASSISTANT:
All 5,018 tests pass. Committing and landing now.

[2027-01-01 17:49] GIT:
python3 .claude/skills/history/condense.py --self; git add -A && git commit -q --amend -F msg.txt; python3 scripts/lint.py --landing
