# Arrowheads hide behind card names

Claude Code session `9a345646-5f61-4f2f-9876-7b06f9688fbf`, 2026-12-31 04:11 to 2026-12-31 12:44 UTC, on `claude/inspiring-kepler-848fe7`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-31 04:11] USER:
Background (from the session that started this one):
Seen while checking boards an agent drew: on boards where things flow down the page, almost every arrow looked like a plain line because its head was behind the card's name. It's an app problem, separate from the board-drawing skill work in the session that proposed this. The user asked that anything found broken in passing be raised as its own issue and not fixed as a tangent. The user cares that arrows stay arrows and that boards stay readable zoomed out.

Task:
In Infinite Canvas, when an arrow comes down onto a card from above, its arrowhead can't be seen: a sticky note's title pill sits over the top edge and covers the head, and on a reference shown with its note, the line stops at the reference's pill with no head visible. So the arrow's direction is lost.

Reproduce it headlessly first: draw two notes one above the other with a downward arrow between them, and the same with a reference as the lower end, and render them (see `.claude/rules/arrows.md`, `titles.md`, `references.md`, `testing.md` and the matching files in `docs/topics/`). Then find where an arrow's end is clipped to its bound shape and work out how it should treat the title pill and the reference's pill. Arrows mirror tldraw's arc arrows: check tldraw before changing arrow behavior and call out any deviation. Options to weigh: end the arrow at the pill's outer edge when it would cross the pill, or draw the head above the pill. Show before and after renders before changing more than the minimum.

Done: heads of arrows arriving from above are visible on notes and references at several zooms, tests cover both, `./test.sh` passes, and the arrows topic text says how it works. Land nothing on main without the user's word.

Shared notes folder for this group of sessions (outside the repo; read siblings' notes there, leave hand-over notes or large findings there instead of pasting them into messages): /Users/zekenie/Library/Application Support/Claude/side-session-notes/local_6d0c0991-400a-44e7-95cc-b81d050b289f

[2026-12-31 04:11] ASSISTANT:
I'll start with the sibling notes and the area cards, then reproduce it.

[2026-12-31 04:12] ASSISTANT:
The build is running. While it does, I'm checking how tldraw treats an arrow that meets a frame's heading, the closest thing it has to our title pill.

[2026-12-31 04:17] ASSISTANT:
The repro board now renders, so I'm looking at the "before" pictures at each zoom to see exactly where the heads go.

[2026-12-31 04:23] ASSISTANT:
Now the part that decides when an end is covered and where it goes.

[2026-12-31 04:24] ASSISTANT:
Built clean. I'm rendering the "after" pictures and running the existing arrow, title and parity tests together, since they'll show anything the bigger heads disturb.

[2026-12-31 04:24] COMPACTED:
(the context was summarized here)

[2026-12-31 04:24] ASSISTANT:
Everything passes, including parity. Next I'll check the pictures themselves, before beside after.

[2026-12-31 04:25] ASSISTANT:
Too wide side by side, so I'll stack them, before on top.

[2026-12-31 04:25] ASSISTANT:
Now the tests. First, which APIs the tests can reach.

[2026-12-31 04:26] ASSISTANT:
Writing the tests: the arrow-level ones are done, and I'm on the shipped notes-and-references ones now, which check the drawn pixels at each zoom.

[2026-12-31 04:28] ASSISTANT:
Two small compile slips in the new test, both quick to fix. I'll build, then run the two suites and the renders side by side.

[2026-12-31 04:35] ASSISTANT:
Something in that batch ran on far too long. I suspect a stray line of mine that starts every "shipped" test and then fails to stop it, so I'm checking what's still running.

[2026-12-31 04:38] ASSISTANT:
A real dot-drawn arrow needs the shipped note channel, so the handle check goes in the shipped tests. I'm writing the docs while that builds.

[2026-12-31 04:39] ASSISTANT:
Built. Running all the arrow suites and new shipped tests in parallel, and writing the topic text meanwhile.

[2026-12-31 04:40] ASSISTANT:
One line over the width limit. I'll fix it, add the rule to the arrows card and a pointer from titles. Then I'll put the old behaviour back temporarily, to prove the new tests fail without the fix.

[2026-12-31 04:40] ASSISTANT:
That pass means nothing: the lint stopped the build (the arrows card is over its length), so the old behaviour was never compiled in. I'll shorten the card line and run the check properly.

[2026-12-31 04:42] ASSISTANT:
The fade already goes by the drawn heads, so that's fine. Adding a test for the label slip I just fixed.

[2026-12-31 04:42] ASSISTANT:
The full suite is still going, so I'll use the wait to draft the commit message.

[2026-12-31 04:42] COMMIT MESSAGE FILE commit.txt:
An arrow that comes down onto a card keeps its head in sight: it stops over the card's title, and a short arrow's head is no nub

On boards where things flow down the page, as an agent draws them, almost every arrow read as a plain line. A note's title is a pill over its
top edge, one size on screen and drawn over the whole canvas, and an arrow's tip stops 11.75 off the edge: right under the pill at 100%, and
partly under it down to 35%. Into a reference the head was in the clear but no wider than its line, since a head was a fifth of the line and draw
puts a reference 40 under its note, which leaves a line of 28.

An arrow whose head, or whose line on its way, a title covers is now drawn to end a head's gap off the pill, as it already ended at a
reference's pill, which is part of that shape's outline. Where there isn't room over the pill for a head and as much line again (cards close
together, or zoomed out), the line goes on behind the pill and the head is under it, over the card. It is how the arrow is drawn at this zoom
and nothing else: the kept geometry stays in world units and reads no camera, as one that did would be worked out again for every arrow on
every pan. Hits, the brush, the outline and a handle at a tip go by the drawn line, so an arrow is pressed where it is seen.

A head is now half of a short line, a third with a head at each end, still at most three strokes.

Both depart from tldraw (v5.0.1), on purpose. It leaves a frame's heading out of where an arrow ends and paints the arrow over it: over a pill
that would strike out the title's words, which was the other option. And its arcs give a head a fifth of the line; its elbow arrows give half.
The proof-of-concept fixtures and the parity tests are unchanged.

Not done here: an arrow whose own words are longer than its line still shows neither line nor head.

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>

[2026-12-31 04:43] ASSISTANT:
292 pass. The whole suite is running in the background now (`test.sh` already splits it across the cores).

[2026-12-31 04:43] ASSISTANT:
Docs and pictures read right, dark mode too. The only thing left before benchmarks is the suite's result.

[2026-12-31 05:03] ASSISTANT:
77 test programs passed so far and none failed. Waiting on the rest.

[2026-12-31 05:11] ASSISTANT:
Both are built. These run one at a time on purpose, alternating, because running timings in parallel would skew them.

[2026-12-31 05:13] ASSISTANT:
The machine is at load 44–74, so single runs are noise: the unchanged base fails its own budgets too. The lowest of several short alternating runs is a fairer measure.

[2026-12-31 05:19] ASSISTANT:
All green. One cosmetic thing: the gallery picture crops the last column, so I'll widen it in both copies, re-render, and look before committing.

[2026-12-31 05:21] ASSISTANT:
Before and after are clear on every column, including cards 40 apart. Committing on this branch only.

[2026-12-31 05:21] GIT:
S=/private/tmp/claude-501/s/210415424143/scratchpad; NOTES="/Users/zekenie/Library/Application Support/Claude/side-session-notes/local_6d0c0991-400a-44e7-95cc-b81d050b289f"
python3 scripts/lint.py && git add -A Sources/Arrows Tests/ArrowsTests Tests/CompositionTests docs/topics .claude/rules/arrows.md && git status --short && git commit -q -F $S/commit.txt && git log --stat -1 --format='%h %s' | tail -20
mkdir -p "$NOTES/arrow-heads" && cp $S/pairs/final-100.png $S/pairs/final-60.png $S/pairs/final-35.png "$NOTES/arrow-heads/"; ls "$NOTES"; rm -rf $S/base; git status --short

[2026-12-31 05:21] ASSISTANT:
The words-hide-a-short-arrow problem I found along the way is a separate issue, so I'm raising it as its own task rather than fixing it here.

[2026-12-31 05:21] ASSISTANT:
**Keep a labelled short arrow visible**
Proposes a session to fix arrows whose own words hide both the line and the head when the arrow is short.

[2026-12-31 05:22] STARTED SESSION:
{"initiation": "own_initiative", "title": "Keep a labelled short arrow visible", "name": "short-labelled-arrows", "context": "fresh", "prompt": "In Infinite Canvas, an arrow with a text label on a short line can't be seen as an arrow: the body is cut where the label is (`ArrowDefinition.render`, `ArrowLabels.cut`), so when the label is taller (or, on a level arrow, wider) than the line, only a dot of line and a speck of head are left at each end. It happens in any direction.\n\nReproduce it headlessly first: draw two notes 40 apart (`gap: tight`) with `edge \"A\" -> \"B\" text: \"asks for\"`, one above the other and side by side, and the same with a reference as the lower end (`via: reference below \"A\" (gap: tight) text: \"asks for\"`). Render them with the gallery harness (`Tests/CompositionTests/GalleryKit.swift`; `GalleryArrowHeads.swift` is a close example if commit a3ff483c7 has landed). Read `.claude/rules/arrows.md` and search `docs/topics/arrows.md` for how labels are placed and cut.\n\nThen weigh the options and show before and after renders before changing more than the minimum: set the label beside a line too short for it, keep the head and a stretch of line clear of the label, or have draw leave more room for a labelled edge. Arrows mirror tldraw's arc arrows: check what tldraw does with a label longer than its arrow, and call out any deviation.\n\nDone: a labelled short arrow shows which way it points at several zooms, on notes and references, vertical and hori […1005 more chars]

[2026-12-31 05:22] WRAP-UP:
Committed a3ff483c7 on claude/inspiring-kepler-848fe7: arrows coming down onto notes and references now show their heads at 200% to 25%. The full test suite passed. Not landed, no separate code review yet, and not checked in the app on screen.
Ask: Land the arrowhead fix on main?

[2026-12-31 05:22] ASSISTANT:
Arrows coming down onto notes and references now show their heads, from 200% down to 25% zoom, in light and dark. It's committed as `a3ff483c7` on `claude/inspiring-kepler-848fe7` and not landed. The full `./test.sh` run passed. I haven't looked at it in the app on screen, only in headless renders, and it hasn't had a separate code review.

**There were two causes**
- **Notes:** the title pill is drawn over everything, exactly where an arrow's head stops.
- **References:** the line already stopped above the pill, but heads were a fifth of the line's length. On a short line that left a nub hardly wider than the line. I worked this cause out from renders of short arrows, not from the board you saw.

**What changed**
- **Title in the way:** the arrow now stops just above the title pill.
- **No room above the title:** when cards are close together, the line passes behind the pill and the head shows between the pill and the card. At 100% with cards 40 apart, the top of the head is still slightly under the pill, but it reads as an arrow.
- **Short arrows:** a head is now half the line's length, up to the same maximum size as before.
- **Clicking and dragging:** these follow the arrow as drawn.

**Two deliberate differences from tldraw**
- tldraw ignores a frame's heading and paints the arrow over it. Here that would strike through the title, so I didn't draw the head on top of the pill.
- tldraw's arc arrows keep heads at a fifth of the line. Its elbow arrows use half.

The proof-of-concept fixtures are untouched. Drawing speed showed no measurable change against the base commit, though the machine was busy and no benchmark covers a board full of arrows under titles.

**Found in passing, not fixed**
- A text label on a short arrow hides both the line and the head. I've proposed that as its own task.
- Zoomed out, the name bars on tables and APIs and the tabs on frames may still cover heads. I haven't checked that.

The before and after pictures are in the shared notes folder under `arrow-heads`. The behaviour is written up in [arrows.md](docs/topics/arrows.md).

You can land it now or hold off; landing would include a code review and the session record first.

Land the arrowhead fix on main?

[2026-12-31 06:16] COMPACTED:
(the context was summarized here)

[2026-12-31 12:30] USER:
i want to land this idk what your proposed additional session is you haven't done a good job of describing it

[2026-12-31 12:30] ASSISTANT:
I'll land it now, starting with the code review.

The other session I proposed is a small separate bug. When an arrow has a text label (say "calls") and its two cards are close together, the label covers the whole arrow, so you see a word floating between two cards with no line and no head. It was like that before this fix. Nothing has started on it, and landing doesn't depend on it.

[2026-12-31 12:30] GIT:
git status --short | head; git fetch origin 2>&1 | tail -2; echo "--- branches"; git log --oneline -1 HEAD; git log --oneline -1 main; git log --oneline -1 origin/main; echo "--- base"; git merge-base HEAD main; echo "--- main since base"; git log --oneline HEAD..main | head -40; echo "--- overlap"; comm -12 <(git diff --name-only $(git merge-base HEAD main) HEAD | sort) <(git diff --name-only $(git merge-base HEAD main) main | sort)

[2026-12-31 12:30] ASSISTANT:
Main hasn't moved since I branched, so there's nothing to reconcile. Next, the review.

[2026-12-31 12:32] ASSISTANT:
The second look found nothing more. Now a test for each fix.

[2026-12-31 12:33] ASSISTANT:
Both pass. Now I'll check that the new tests really fail without the fixes. That includes the label-typing test, which I'd never proven. One build covers all three.

[2026-12-31 12:34] GIT:
git add -A && git commit -qm "WIP review fixes" && python3 - <<'E'
def r(p,a,b,n=1):
    s=open(p).read(); assert s.count(a)>=1,a
    i=s.rfind(a); s=s[:i]+b+s[i+len(a):]; open(p,'w').write(s)
r('Sources/Arrows/ArrowDefinition.swift','HitMargin(world: ArrowGeometry.boundGap + ArrowStyle.strokeWidth / 2','HitMargin(world: ArrowStyle.strokeWidth / 2')
r('Sources/Arrows/ArrowDefinition.swift','editedLabel(of: shape, on: arrowGeometry(of: shape, in: context.shapes), in: context.shapes)','editedLabel(of: shape, on: geometry, in: context.shapes)')
r('Sources/Validation/Validation.swift',', ring.line == line','')
E
git diff --stat; TEST_ALL=1 ./test.sh ArrowsTests ValidationTests 2>&1 | grep -iE "fail|expected|✗|error|passed" | cut -c1-260 | head -30; git checkout -- Sources && git status --short

[2026-12-31 12:34] ASSISTANT:
All three fail without the fixes, and the fixes are back in place. I'll run the full suite on the final code while I draft the commit message.

[2026-12-31 12:34] ASSISTANT:
Main moved while I was reviewing: another change landed. A full run on my old base would prove less, so I'll stop it, put my change on top of the new main and test the two together.

[2026-12-31 12:34] GIT:
B=00ec5bcdb; echo "overlap:"; comm -12 <(git diff --name-only $B HEAD | sort) <(git diff --name-only $B main | sort); echo "--- main's changes near arrows/adornments/validation"; git diff --stat $B main -- Sources/Arrows Sources/Adornments Sources/Validation Sources/Titles Sources/Canvas | tail -30; git merge-tree --write-tree main HEAD | tail -8

[2026-12-31 12:34] ASSISTANT:
The only clash is the one-line list of test suites. I'll take main's list and add mine.

[2026-12-31 12:34] GIT:
git reset -q --soft 00ec5bcdb && git commit -qm "WIP arrowheads" && git rebase main 2>&1 | tail -2; git diff --name-only --diff-filter=U; git checkout --ours -- Tests/CompositionTests/main.swift && python3 - <<'E'
import subprocess,re
p='Tests/CompositionTests/main.swift'; s=open(p).read()
mine=subprocess.run(['git','show','REBASE_HEAD:'+p],capture_output=True,text=True).stdout
l=re.search(r'(\w+), arrowHeadsShippedTests',mine).group(1)
print("after",l,s.count(l+','))
assert s.count(l+',')==1 and 'arrowHeadsShippedTests' not in s and '<<<<' not in s
open(p,'w').write(s.replace(l+',',l+', arrowHeadsShippedTests,'))
E
git add Tests/CompositionTests/main.swift && GIT_EDITOR=true git rebase --continue 2>&1 | tail -1
git status --short; git log --oneline -2; echo "--- list differs from main's only by mine"; git diff main --word-diff=porcelain -- Tests/CompositionTests/main.swift | grep '^[+-]' ; echo "--- main's arrow changes"; git diff 00ec5bcdb main -- Sources/Arrows/ArrowLights.swift Sources/Canvas/Shapes/Erasure.swift Sources/Canvas/Rendering/Overlay.swift; python3 scripts/lint.py

[2026-12-31 12:34] ASSISTANT:
Main's new commit only changes what lights up on hover, not how arrows are drawn, so the two changes fit together. Now the full suite on the combined code.

[2026-12-31 12:34] COMMIT MESSAGE FILE land-msg.txt:
An arrow that comes down onto a card keeps its head in sight: it stops over the card's title, and a short arrow's head is no nub

On boards where things flow down the page, as an agent draws them, almost every arrow read as a plain line. A note's title is a pill over its
top edge, one size on screen and drawn over the whole canvas, and an arrow's tip stops 11.75 off the edge: right under the pill at 100%, and
partly under it down to 35%. Into a reference the head was in the clear but hardly wider than its line, since a head was a fifth of the line and draw
puts a reference 40 under its note, which leaves a line of 28.

An arrow whose head, or whose line on its way, a title covers is now drawn to end a head's gap off the pill, as it already ended at a
reference's pill, which is part of that shape's outline. Where there isn't room over the pill for a head and as much line again (cards close
together, or zoomed out), the line goes on behind the pill and the head is under it, over the card. It is how the arrow is drawn at this zoom
and nothing else: the kept geometry stays in world units and reads no camera, as one that did would be worked out again for every arrow on
every pan. Hits, the brush, the outline and a handle at a tip go by the drawn line, so an arrow is pressed where it is seen.

A head is now half of a short line, a third with a head at each end, still at most three strokes.

Both depart from tldraw (v5.0.1), on purpose. It leaves a frame's heading out of where an arrow ends and paints the arrow over it: over a pill
that would strike out the title's words, which was the other option. And its arcs give a head a fifth of the line; its elbow arrows give half.
The proof-of-concept fixtures and the parity tests are unchanged.

A review before landing found two things that still went by where the arrow is kept to end, both fixed and held by tests: the point of a head
under a title couldn't be clicked, and Validation's ring round an arrow kept the old end when a title came or went over what it points at.

Not known to be right: nobody has looked at it in the running app, only at pictures drawn by the tests. Zoomed out, a kind's name plate or a
frame's tab may still cover a head, as skeletons are left alone. An arrow whose own words are longer than its line still shows neither line nor
head, as before.

docs/topics/arrows.md has how it works.

[2026-12-31 12:35] ASSISTANT:
The full suite is running on the change combined with the latest main. Nothing has landed yet. When it passes, I'll add the session record and move main; if anything fails, I'll stop and tell you.

[2026-12-31 12:44] NOTICE:
background task completed: Background command "Run the full test suite on the change combined with main" completed (exit code 0)
