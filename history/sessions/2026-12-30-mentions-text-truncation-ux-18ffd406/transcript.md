# Mentions text truncation UX

Claude Code session `18ffd406-7801-4818-a854-a72dfb86f786`, 2026-12-30 04:28 to 2026-12-30 14:09 UTC, on `claude/magical-curie-f77e8c`, `main`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-30 04:28] USER:
ux issue. mentions in text doesn't wrap it ...s which looks weird and you often can't tell what it is easily

[2026-12-30 04:28] ASSISTANT:
I'll look at how mentions are drawn and why they truncate instead of wrapping.

[2026-12-30 04:31] ASSISTANT:
You're right, and it's worst on plain notes. A mention can't break across lines, so a long name gets cut to one line. In a sticky's big letters that leaves about ten characters ("Move billin…").

I haven't changed any code yet. The picture shows the same three notes today and with two ways of wrapping, drawn in a test script with the text engines the canvas and editor use.

**I'd build A, where the name flows with the words.** It reads like a sentence, and a comma after a mention stays attached to it. The text also doesn't shift when you start editing. With B, the taller chip, it moved by a point after each tall chip.

How A would work:
- **Short names:** they look the same as now. Only a name too long for one line breaks, and it breaks between words.
- **Where it applies:** notes, arrow labels and the panel's Description box. Values in a type's rows are one line tall, so they keep the "…".
- **Behavior:** a wrapped mention is still one thing to click, select, delete, copy and hear in VoiceOver. Most of the work is here, because the text will now hold it as several pieces.
- **Letter size:** a sticky's letters may drop a size or two so the whole name fits, as in the picture.
- **Notes already full to the bottom:** they'll need more lines, so I'd make them grow rather than lose their last line.

Should I build A?

[2026-12-30 04:33] USER:
Flow with the words
I build A in notes, arrow labels and the Description box

[2026-12-30 04:35] ASSISTANT:
Building A. I'll start with the parts that treat a mention as exactly one character, since those decide the design.

[2026-12-30 04:39] ASSISTANT:
Those two files changed through my own edit script, so that's expected. Next is the text editor, where a mention in pieces has to act as one thing.

[2026-12-30 04:40] ASSISTANT:
Baseline tests passed before my edits. Now the notes: letters that fit whole names, and full notes that grow.

[2026-12-30 04:41] COMPACTED:
(the context was summarized here)

[2026-12-30 04:42] ASSISTANT:
That was a quick compile error. `test.sh` already runs its executables in parallel, so I'll check whether separate runs can safely share the build folder before splitting anything.

[2026-12-30 04:42] ASSISTANT:
While that builds, I'll write the wrapping tests.

[2026-12-30 04:43] ASSISTANT:
The audit refuses `@testable`, so these tests have to go through the public API. I'll rework the few that don't.

[2026-12-30 04:44] ASSISTANT:
The first run compiles and leaves nine failing tests. Next I'll read each failure in full to separate expectations that should change from real bugs.

[2026-12-30 04:44] ASSISTANT:
Every failure but one is a test asserting the old cut or one character per pill. Before updating them I need to look at the Follow Keys failure at line 102, which may be a real bug.

[2026-12-30 04:48] ASSISTANT:
Mine is still compiling. While it runs I'll re-read the drawing and note changes for mistakes.

[2026-12-30 04:51] ASSISTANT:
Nothing else in the sources assumes a pill is one character. The rest of the work depends on this build, so I'll check it briefly.

[2026-12-30 04:52] ASSISTANT:
Long mention names now wrap with the words in the code, but that isn't tested yet. The build and tests for mentions, notes and arrow labels are running in the background. They're slow because other work has the machine at about 10 times its core count. I'll pick this up when they finish.

**Written so far**
- **Wrapping:** a name too long for its line breaks between words in notes, arrow labels and the Description box. Short names are meant to look the same as before, and values in a type's rows still end in "…".
- **Editing:** a wrapped mention should still act as one thing for the arrow keys, selection, delete, undo, clicks, copy and VoiceOver.
- **Notes:** a sticky's letters step down in size so a name doesn't break mid-word. A full note grows if a mentioned name gets longer, and a typed note's rows move down instead of being overlapped.

**Test results:** the only complete run was on an earlier version. All 282 arrow label tests passed, and 9 of the 796 mention and note tests failed. All nine expected the old "…" or counted every mention as a single character, so I've updated them. I also added tests for the new behaviour, which haven't run yet.

**Still to do**
1. Fix anything this run turns up, then run the full test suite.
2. Check the rendered pictures for gaps where a mention breaks, and send you one.
3. Commit on the branch and do a code review.

Nothing is committed yet, and I won't land it on main without your go-ahead.

[2026-12-30 04:53] NOTICE:
background task completed: Background command "Build and run the three targets, with renders" completed (exit code 0)

[2026-12-30 04:53] ASSISTANT:
A missing import in the throwaway file stopped the whole run. The modules themselves compiled, so the rerun only has the test programs to build.

[2026-12-30 04:57] ASSISTANT:
The wrapping looks right at 100%: whole names, no gaps between pieces, and the editor matches the canvas. Now the crash report.

[2026-12-30 04:57] ASSISTANT:
To find out, I'll try the crash with short mentions only (the old code path), long ones only, and several zooms. Each case runs as its own process so one crash can't hide another.

[2026-12-30 05:08] ASSISTANT:
There are faint lines between the words of a wrapped mention at in-between zooms. They're easy to miss, but pinch-zooming usually lands on such a zoom, so I'll measure how strong they are.

[2026-12-30 05:11] ASSISTANT:
Everything rendered. Next, a labeled before/after sheet from the real app code.

[2026-12-30 05:11] ASSISTANT:
Notes and arrow labels look right. The Description box came out as white text on white, because my capture used the system's dark appearance. I'll re-render it in light mode in both copies.

[2026-12-30 05:13] ASSISTANT:
All three places now show the whole name. I'll send the picture, remove my throwaway files, and run the whole suite.

[2026-12-30 05:13] ASSISTANT:
While the suite runs, I'll commit on the branch and start the review. Neither changes the source files being tested.

[2026-12-30 05:13] GIT:
S=/private/tmp/claude-501/s/206851788776/scratchpad
cat > $S/message.txt <<'EOF'
A mention with a long name wraps with the words around it, so the whole name can be read

The owner: "mentions in text doesn't wrap it ...s which looks weird and you often can't tell what it is easily". A pill was one character on one line, so in a note 200 wide "Quarterly planning for the whole design team" read "Quarterly planning…", and in a new note's big letters "Quarterly…".

Two ways were drawn for the owner, who took the first, for notes, arrows' labels and the Description box: the name flows with the words, or the pill is a chip two or more lines tall. The chip also moved the lines after it by a point between the canvas and the editor.

A name too long for its line is now in pieces, one for each word, each a character of its own that text breaks before as it does before a word. Only the first is the mention, so what reads a text for its mentions still finds each once. Short names look as they did. A value in a type's row, which has one line, still ends in "…".

What came with it:

- To the person a pill is still one thing: an arrow key steps over it, one Backspace deletes it, undo brings it back whole, a click on any of its lines selects it, and VoiceOver says it once.
- A plain note's letters step down rather than break a word of a name.
- A note that mentions something is laid out as tall as its words need by the names they show now, and a typed note's rows go down with them. A rename could already put a line past the note's end, and with names that wrap it would have done so far more often. Nothing is stored for it.

What a later change should know of:

- In a text being edited a pill's number of characters never changes but by an edit, as the text view's undo holds places in the text: not for a narrower line, bigger letters or a rename. So it is made with as many as its name may need, and those with nothing to show are 0 wide.
- Editing a plain note with a mention at a zoom between whole pixels crashed when it was drawn from a window with no layers yet, as the tests draw one. It did before this too. AppKit puts the view on whole pixels as it makes its layer, and the pills were made again part way through the drawing. A line longer by a pixel no longer makes them again.
- At such a zoom a line one pixel wide can be seen between two words of a wrapped name, about 2% off its fill. It is left: closing it means laying the text out twice.

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>
EOF
git add -A Sources Tests docs && git status --short && git commit -q -F $S/message.txt && git log -1 --stat | tail -30; grep -c "^──" $S/full.log; uptime

[2026-12-30 05:14] COMPACTED:
(the context was summarized here)

[2026-12-30 05:15] ASSISTANT:
I've finished reviewing the wrapped-mention change. Next I'm fixing the two problems it found, once I've checked how far the full test run has got.

[2026-12-30 05:16] ASSISTANT:
The full run is still compiling, and a build fails if its sources change under it. So I'm making the fixes in a scratch clone and leaving the worktree alone.

[2026-12-30 05:16] ASSISTANT:
Before changing anything, I'll check what AppKit really does in both cases with a small stand-alone program.

[2026-12-30 05:16] ASSISTANT:
`transposeWords` isn't implemented by the text view, so I'm dropping it from the program.

[2026-12-30 05:17] ASSISTANT:
I've fixed both problems from the review in a scratch copy, but the fixes aren't tested yet. Two test runs are going in the background: the full suite on the committed version, and the affected suites on the fixed copy. Other work is keeping this Mac busy, so they're slow.

- **⌃T beside a wrapped mention:** this could delete the mention, because macOS tried to swap a letter with just one piece of it. Now it does nothing there, and still swaps letters everywhere else.
- **Right-to-left text:** an English name wrapped inside a Hebrew or Arabic paragraph would have shown its words in reverse order. They now stay in order. Names that are themselves in Hebrew or Arabic don't wrap yet and still end in "…", as they did before.

When both runs finish, I'll fix anything that fails, add the fixes to the commit on this branch and report back. Nothing has landed on main.

[2026-12-30 05:30] NOTICE:
background task completed: Background command "Fix both findings in the clone and run the affected tests" completed (exit code 0)

[2026-12-30 05:30] ASSISTANT:
The affected suites all pass on the fixed copy. The full run has stopped writing to its log, so I'm looking at why.

[2026-12-30 05:30] ASSISTANT:
The full run is fine: it's running its tests now, just slowly on a busy machine. While it finishes, I'll check the diff of the fixes and commit them in the copy, so they're ready to bring over.

[2026-12-30 05:30] ASSISTANT:
The run I took for mine belongs to a different worktree. I'll find mine by its folder.

[2026-12-30 05:30] GIT:
S=/private/tmp/claude-501/s/206851788776/scratchpad; cd $S/fix && python3 - <<'EOF'
import subprocess
m=subprocess.run(['git','log','-1','--format=%B'],capture_output=True,text=True).stdout.rstrip()
a="- At such a zoom a line one pixel wide"
assert m.count(a)==1
m=m.replace(a,"- A name in Hebrew or Arabic still ends in \"…\": a piece is a character with no direction, its symbol at its left. The pieces of any other name are marked as written from the left, so in a Hebrew paragraph they keep their order.\n- ⌃T beside a pill in pieces changes nothing. AppKit swaps the letter with the nearest piece, which would have taken the mention away.\n"+a)
open('../message.txt','w').write(m+"\n")
EOF
git commit -qa --amend -F ../message.txt && git log --oneline -1 && git diff HEAD~1 --stat | tail -1

[2026-12-30 05:31] ASSISTANT:
My run is testing code the fixes have now replaced, and the final version needs the whole suite anyway. I'll stop it, bring the fixes over and run the suite once on the finished code.

[2026-12-30 05:31] GIT:
S=/private/tmp/claude-501/s/206851788776/scratchpad; sleep 3
for p in $(pgrep -f "test\.sh|build/debug/"); do d=$(lsof -a -p $p -d cwd -Fn 2>/dev/null | tail -1); [ "$d" = "n$PWD" ] && ps -o pid=,ppid=,etime=,command= -p $p | cut -c1-110; done; echo "left over: above"
git status --short; git fetch -q $S/fix HEAD && git reset --keep FETCH_HEAD && git log --oneline -2 && git status --short && git diff 116a5b57 --stat | tail -8

[2026-12-30 05:31] ASSISTANT:
Both fixes are now in the commit on this branch, and the seven test suites they affect pass, including new tests for ⌃T and right-to-left text.

The full suite is now running on the finished code. I stopped the earlier full run before it finished, because it was testing the version without these fixes. I'll report the result when this one is done; nothing has landed on main.

[2026-12-30 05:33] USER:
get on main and push

[2026-12-30 05:33] ASSISTANT:
Landing it now. First I'm checking what main looks like and how this repo wants a landing done.

[2026-12-30 05:34] ASSISTANT:
The repo is public, so I'm reading the record before committing it.

[2026-12-30 05:34] ASSISTANT:
The record holds no secrets and nothing from a user's report. Now I'm committing it with the change, merging to main and pushing.

[2026-12-30 05:34] GIT:
set -e
S=/private/tmp/claude-501/s/206851788776/scratchpad; M=/Users/zekenie/code/native-canvas; R=history/sessions/2026-12-30-mentions-text-truncation-ux-18ffd406/
python3 - "$S/message.txt" "$R" <<'EOF'
import sys
p,r=sys.argv[1:]; m=open(p).read(); a="Co-Authored-By: Claude Opus 5.6"
assert m.count(a)==1 and "Session:" not in m
open(p,'w').write(m.replace(a,f"Session: {r}\n{a}"))
EOF
git add $R && git commit -q --amend -F $S/message.txt
git log -1 --format=%B | tail -4; git show --stat --format=%h HEAD | tail -3
git fetch -q origin
[ "$(git rev-parse main)" = "$(git rev-parse HEAD~1)" ] && [ "$(git rev-parse origin/main)" = "$(git rev-parse HEAD~1)" ]
git -C $M merge --ff-only claude/magical-curie-f77e8c | tail -2
git -C $M push origin main 2>&1 | tail -3
git fetch -q origin; echo "main $(git rev-parse --short main) origin/main $(git rev-parse --short origin/main)"; git -C $M status --short

[2026-12-30 05:34] GIT:
S=/private/tmp/claude-501/s/206851788776/scratchpad; cd $S/fix && git fetch -q origin && git reset --keep -q origin/claude/magical-curie-f77e8c && git log --oneline -1 && unset SDKROOT && ./test.sh > $S/full3.log 2>&1; echo exit $?; grep -E "^FAIL|^FAILED|error:|failed$|expectation" $S/full3.log | grep -v " 0 failed" | cut -c1-400 | head -60; tail -3 $S/full3.log | cut -c1-600

[2026-12-30 05:34] ASSISTANT:
Nothing is running or unsaved here. The only thing git ignores is the build folder, so the worktree is safe to remove.

[2026-12-30 05:34] ASSISTANT:
It's on main and pushed as `8a5a5824`. Long mention names now wrap with the words in notes, arrow labels and the Description box.

**The full test suite hasn't finished on this commit yet.** The seven suites closest to the change passed with this same code. The full run is going now in a scratch copy, and I'll tell you how it comes out.

I haven't run the benchmarks or tried this in the app on screen. There are two things you might notice:
- **Hebrew and Arabic names:** long ones still end in "…".
- **In-between zoom levels:** a very faint line can show between the words of a wrapped name.

I removed this session's worktree and branch. Your main checkout still has the uncommitted `.canvas/ingest.json` and `dogfood/model/`, which I left alone.

[2026-12-30 06:06] NOTICE:
background task completed: Background command "Run the whole suite on the landed commit in the scratch clone" completed (exit code 0)

[2026-12-30 06:06] ASSISTANT:
The full suite finished, and five tests fail on what I pushed to main. From what I've read, the wrapping itself is fine. I should have caught these before landing: I'd only run the seven suites closest to the change.

- **Three mention tests in CompositionTests:** they still expect a mention to be exactly one character in the editor. A wrapped name now takes one per word, and each test found the whole mention selected, as it should be.
- **One layout benchmark test:** it counts how many notes get measured. Notes with mentions now count too, 74 instead of 26, but each is still measured only once, not on every frame.
- **One Neighbors test:** hovering a shape with 10,500 neighbours timed out after 2 seconds. I suspect the busy machine rather than my change.

I've updated the first four tests in a scratch copy, and nothing new is on main. Those three suites are now running with the updated tests, and also on the commit before mine, which should show whether the Neighbors failure was already there. I'll report back when both finish.

[2026-12-30 06:25] NOTICE:
background task completed: Background command "Run the three failing suites on the commit before mine" completed (exit code 0)

[2026-12-30 06:25] ASSISTANT:
The run on the commit before mine settles the Neighbors failure: the same test times out there too, so my change didn't cause it. The other two suites pass there, which confirms the other four failures came from my change.

The updated tests are still running. When they pass, I'll correct one line in the benchmark docs that describes the old count.

[2026-12-30 06:39] NOTICE:
background task completed: Background command "Fix the four tests in the clone and rerun the three suites" completed (exit code 0)

[2026-12-30 06:39] GIT:
python3 - <<'EOF'
p='docs/topics/benchmarks.md'; s=open(p).read()
a="  In `./test.sh` (debug, small) it also holds that each note with rows and words had its words measured exactly once,\n"
assert s.count(a)==1
open(p,'w').write(s.replace(a,"  In `./test.sh` (debug, small) it also holds that each note with words, and rows or a mention, had its words measured exactly once,\n"))
EOF
cat > ../message2.txt <<'EOF'
Four tests know a mention may be several characters, and that a note with one is measured

8a5a5824 put a mention with a long name in pieces, a character each, and landed before the whole suite had run on it. The suite then failed four tests that held what it had changed on purpose; the app does as that commit says.

- Three of CompositionTests' "Mentions, as shipped" took a mention for one character of the note's editor. They now ask the mention how many it takes, and hold that a click selects them all.
- The layout benchmark counted only notes with rows as measured. A note that mentions something is measured too, since it is never too short for the names it shows: once each, and not again on the second frame or after a field is added to a type, which the test still holds.

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>
EOF
git add Tests docs && git commit -q -F ../message2.txt && git show --stat --format='%h %s' && git status --short
git -C /Users/zekenie/code/native-canvas fetch -q "$PWD" HEAD:claude/wrapped-mention-tests && git -C /Users/zekenie/code/native-canvas log --oneline main..claude/wrapped-mention-tests

[2026-12-30 06:39] ASSISTANT:
The full suite failed five tests on the version now on main. Four came from my change, and I've fixed those on a branch. None of them was a fault in how mentions wrap.

- **Three mention tests** expected a mention to be exactly one character in the editor. They now check that a click selects the whole mention, however many characters it takes.
- **One benchmark test** didn't expect notes with mentions to be measured. They are now, once each and not on every frame. I corrected the matching line in the docs too.
- **One Neighbors test isn't from my change.** Hovering a shape with 10,500 neighbours times out after 2 seconds, and it does the same on the commit before mine. This Mac is heavily loaded right now, which is probably why, but I haven't been able to run it on a quiet machine.

With the fix, CompositionTests and the benchmark tests pass in full, and everything else had already passed. Until it lands, those four tests will keep failing on main for anyone who runs the suite.

The fix is one commit, `333fb482`, on the branch `claude/wrapped-mention-tests`. It changes only tests and that line in the docs, and it hasn't had a separate code review.

Should I land the test fix on main and push it?

[2026-12-30 14:09] USER:
Land and push
Puts 333fb482 on main and pushes; the Neighbors timeout stays as it is
