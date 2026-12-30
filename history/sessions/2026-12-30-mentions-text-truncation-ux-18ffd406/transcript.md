# Mentions text truncation UX

Claude Code session `18ffd406-7801-4818-a854-a72dfb86f786`, 2026-12-30 04:28 to 2026-12-30 05:33 UTC, on `claude/magical-curie-f77e8c`.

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
