# Arrow hover bug

Claude Code session `3d2a9604-bca6-4f34-ad30-22198899982b`, 2026-12-20 14:48 to 2026-12-20 16:18 UTC, on `claude/quirky-khorana-a62ae8`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-20 14:48] USER:
[image attached]

[2026-12-20 14:48] USER:
bug: the hover on this arrow is effed up

[2026-12-20 14:48] ASSISTANT:
I'll start with how the hover light draws an arrow's path, since the photos show a stray diagonal and a dark straight stretch that don't belong to the line.

[2026-12-20 14:49] ASSISTANT:
The arrow is three pieces, a straight stub, a curve and another straight stub, which matches where the light goes wrong. Reproducing CoreGraphics' part alone:

[2026-12-20 14:50] USER:
[Request interrupted by user]

[2026-12-20 15:36] ASSISTANT:
No response requested.

[2026-12-20 15:36] USER:
The app was quit while you were working. Please continue from where you left off.

[2026-12-20 15:36] ASSISTANT:
Picking up where I was: the cause is found (CoreGraphics' `lineSubtracting` sends an open path's last straight stretch back to its start). I'll check that nothing changed underneath me, then test candidate fixes on many random arrows before choosing one.

[2026-12-20 15:43] ASSISTANT:
Let me look at how the gallery renders a hover, so I can recreate the photo's board [redacted: from a user's report] with the real plugins, before and after.

[2026-12-20 15:44] ASSISTANT:
I have what I need. First the failing test: the photo's arrow (words by its row, back to a landing), plus the other shapes that end straight, each lit and checked by what's actually drawn.

[2026-12-20 15:44] ASSISTANT:
Now a scratch-only copy of the photo's board for the before and after pictures. Checking how a draw script puts words on an arrow:

[2026-12-20 15:45] ASSISTANT:
While that builds, the fix itself. First the quicker crossing search, then the cut, then the one call in the arrow:

[2026-12-20 15:45] ASSISTANT:
Checking the real file against the same 28,000 random arrows, against CoreGraphics' cost, and for identical crossings:

[2026-12-20 15:46] ASSISTANT:
The unfixed build took 68 seconds. Now running against it: the new arrow test, which should fail, and the photo's board rendered. The fixed build starts alongside.

[2026-12-20 15:47] ASSISTANT:
That edit is mine. One sentence for plugin authors in the guide too, since a line kind with words on it would hit the same trap:

[2026-12-20 15:49] ASSISTANT:
Both pass in about 0.2 seconds each. Now the after pictures: the same fix in the scratch clone, rendering the same board.

[2026-12-20 15:49] ASSISTANT:
The change reads right. Tightening one clumsy comment while the render finishes:

[2026-12-20 15:50] ASSISTANT:
Rendered. Starting the whole suite in the background now that the scratch build is done, and looking at the pictures:

[2026-12-20 15:50] ASSISTANT:
Both hovers now follow the arrow all the way: out, round and into the table, with no diagonal and no black stretch. Putting before and after side by side for you while the suite runs:

[2026-12-20 15:50] ASSISTANT:
Dark mode and the selected state are right too. Sending you the comparison, then checking on the suite:

[2026-12-20 15:51] ASSISTANT:
The suite is still going (it already runs its parts in parallel). Meanwhile, one check on the rest of the app: does anything else cut open paths with CoreGraphics, and is the new doc text consistent?

[2026-12-20 15:51] ASSISTANT:
The hover now follows the whole arrow. The full test suite is still building and running in the background. I'll give you the result, and how to land this, as soon as it finishes.

[2026-12-20 15:59] NOTICE:
background task completed: Background command "Run the whole test suite" completed (exit code 0)

[2026-12-20 15:59] ASSISTANT:
The main checkout's test build is from October, so it's no use as a baseline. I'll build the unfixed code's version in the scratch clone and run the two turn about, under the same load:

[2026-12-20 15:59] ASSISTANT:
None of the three modules calls the code I changed. The side-by-side run is building now, and it settles the last question. I'll report as soon as it's done.

[2026-12-20 16:00] NOTICE:
background task completed: Background command "Build the unfixed tests in scratch and run the slow one turn about" completed (exit code 0)

[2026-12-20 16:01] ASSISTANT:
The hover is fixed: it now follows the whole arrow, out of [redacted: from a user's report], around, and into the table. I recreated your board, got the same stray diagonal and black stretch as in your photos, and both are gone after the fix. The before and after picture is above. It isn't in the app you have open yet.

**Cause:** to light an arrow that has words on it, the app cuts the words' box out of the line using a macOS graphics function, `lineSubtracting`. That function gets lines that end in a straight stretch wrong: it draws the last stretch back to the line's start. That was your diagonal, and the real last stretch was left black.

**What it affected:** any arrow with words that comes in straight, including keys between tables. It showed when you hovered or selected the arrow, or when something else lit it up.

**Fix:** the app now works out that cut itself, in [OpenPath.swift](Sources/Geometry/OpenPath.swift), used at [ArrowDefinition.swift:188](Sources/Arrows/ArrowDefinition.swift:188). It was right on all 28,000 random arrows I tried and costs about the same per frame.

**Tests:** I added one that failed on the old code the same way your photos do, plus two for the cut itself. The full suite had 12,265 passes and 5 failures. All five were speed limits missed while the machine was heavily loaded, and each passed when rerun. I also timed three of them against the old code and found no slowdown.

Nothing is committed yet. Want me to commit this and land it on main?

[2026-12-20 16:17] USER:
Commit, then rebase in advance of landing
