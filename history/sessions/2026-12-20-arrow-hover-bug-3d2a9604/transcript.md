# Arrow hover bug

Claude Code session `3d2a9604-bca6-4f34-ad30-22198899982b`, 2026-12-20 14:48 to 2026-12-20 17:17 UTC, on `claude/quirky-khorana-a62ae8`.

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

[2026-12-20 16:18] ASSISTANT:
Main hasn't moved, so the rebase should be simple. Writing this session's record, which the commit carries:

[2026-12-20 16:18] GIT:
for s in "struct CubicChain" "levelStub" "landingRoom"; do echo "$s: $(git log -S"$s" --reverse --format='%h %ad %s' --date=short -- Sources | head -1 | cut -c1-110)"; done; echo "lineSubtracting: $(git log -S'lineSubtracting' --reverse --format='%h %ad %s' --date=short -- Sources | head -1 | cut -c1-110)"; git fetch origin 2>&1 | tail -3; echo "local main $(git rev-parse --short main), origin/main $(git rev-parse --short origin/main), my base $(git merge-base HEAD main | cut -c1-8)"; git log --oneline HEAD..main | cat; git log --oneline main..origin/main | cat

[2026-12-20 16:18] ASSISTANT:
Main has moved on by one commit, so the rebase has something to do. Committing first:

[2026-12-20 16:18] GIT:
cat > /private/tmp/claude-501/s/656502387617/scratchpad/message.txt <<'EOF'
A hover follows an arrow with words on it all the way: no stray line from its turn back to its start, and no last stretch left black

The owner, with two photos of a class whose method writes the table under it: "bug: the hover on this arrow is effed up". A line ran
from the arrow's turn back to where it starts, and its last stretch, into the table, stayed black.

Why: what a hover, a selection or a light strokes is the arrow's line less the box its words are in, and that cut was Core Graphics'
`lineSubtracting`, there since arrows first had words (ce8763a9). It gets an open path wrong (macOS 26.6): a last straight stretch the
box doesn't cut comes back running to the path's start, or not at all, and a path that starts inside the box keeps some of what is in
it. That rarely showed until arrows at rows came to end in straight stretches (42edd76e): since then every arrow with words that comes
in straight was lit so, along a landing or as a key with words on it.

What it is:
- Geometry's `CGPath.cuttingOut(_:)`, an open path less a closed one, worked out from the path's own pieces. The arrow's `linePath`, and
  so its outline, takes its words out with it; nothing else in the app cut an open path with Core Graphics.
- `Cubic.intersections(withPolygon:)` passes over the pieces of a curve that are nowhere near an edge: the same crossings (60,000 random
  curves), in 2 microseconds where a label's box took 82. A frame asks this of every lit arrow with words on a curve, so without it the
  cut would have cost 88 microseconds there, where `lineSubtracting` took 5; with it the two cost the same.

Rejected:
- Giving `lineSubtracting` the straight stretches as curves, so that none is last: over 4,000 random arrows with a straight start, 739
  went off the line by more than a unit, where none had.
- A crossing search of its own for the cut, halving the curve near the box: as fast, but a second way to find what
  `Cubic.intersections` finds.

What holds it: ArrowsTests' `bundleTests` read the ink of a lit arrow, with its words by its row, on its turn and on its way in, and of
keys with words: none of its own line shows and nothing off it is lit. It fails on the code before this as the photos do. CanvasTests'
`openPathTests` hold the cut itself, stretch by stretch and against the points of random lines.

Session: history/sessions/2026-12-20-arrow-hover-bug-3d2a9604/
Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
git add .claude/rules/arrows.md Sources/Arrows/ArrowDefinition.swift Sources/Geometry/Cubic.swift Sources/Geometry/OpenPath.swift Tests/ArrowsTests/BundleTests.swift Tests/CanvasTests/GeometryTests.swift Tests/CanvasTests/main.swift docs/plugin-system.md docs/topics/arrows.md docs/topics/editor.md history/sessions/2026-12-20-arrow-hover-bug-3d2a9604 && git commit -q -F /private/tmp/claude-501/s/656502387617/scratchpad/message.txt && git show --stat --format='%h %s' HEAD | cat && git status --short

[2026-12-20 16:18] GIT:
git show --stat --format='%h %s' main | cut -c1-150 | cat && git rebase main 2>&1 | tail -2 && git status -sb | head -5 && git log --oneline -3 | cut -c1-150 && echo "ahead of main by $(git rev-list --count main..HEAD), behind by $(git rev-list --count HEAD..main)" && git range-diff 1dfec41e..56af9f57 main..HEAD | cut -c1-160

[2026-12-20 16:19] ASSISTANT:
The fix is committed and rebased onto the latest main. I'm checking the rebased branch now, tests and then the release app, and will confirm it's ready to land once those finish.

[2026-12-20 16:21] NOTICE:
background task completed: Background command "Run the affected tests on the rebased branch, then build the release app" completed (exit code 0)

[2026-12-20 16:21] ASSISTANT:
It's committed and rebased onto the latest main as one commit, `fc411b59`, with no conflicts, so it's ready to land. Main had moved on by one commit (the Open Recent fix), and my change came through the rebase unchanged.

On the rebased branch, all 1,687 tests in the arrow and canvas suites pass. I didn't rerun the whole suite. The release app builds too, so you can try the fix on your own board before landing: open this copy, then open the board from inside it.

```bash
open /Users/zekenie/code/native-canvas/.claude/worktrees/quirky-khorana-a62ae8/build/InfiniteCanvas.app
```

**Before this goes public:** the GitHub repository is public, and the commit includes this session's record, as every landing does. That record mentions two names from the board in your photos, [redacted: from a user's report]. Nothing has been pushed yet.

Should I land it on main as is, or take those two names out of the record first?

[2026-12-20 16:24] USER:
DO NOT COMMIT ABYTHING LIKE [redacted: from a user's report] THATS IMPORTANT THATS A USER REPORT REDACT THAT OMG

[2026-12-20 16:25] ASSISTANT:
You're right, and it's coming out now: from the record, from the commit itself, and from anywhere else I find it. Nothing has been pushed.

[2026-12-20 16:25] GIT:
R=history/sessions/2026-12-20-arrow-hover-bug-3d2a9604/transcript.md && python3 - "$R" <<'EOF'
import re, sys
p = sys.argv[1]
s = open(p).read()
pairs = [
    [redacted: from a user's report]
]
for old, new in pairs:
    assert s.count(old) == 1, old
    s = s.replace(old, new)
open(p, 'w').write(s)
EOF
python3 - <<'EOF'
p = '/private/tmp/claude-501/s/656502387617/scratchpad/message.txt'
s = open(p).read()
old = '''The owner, with two photos of a class whose method writes the table under it: "bug: the hover on this arrow is effed up". A line ran
from the arrow's turn back to where it starts, and its last stretch, into the table, stayed black.
'''
new = '''The owner, with two photos: "bug: the hover on this arrow is effed up". A line ran from the arrow's turn back to where it starts, and
its last stretch stayed black.
'''
assert s.count(old) == 1
open(p, 'w').write(s.replace(old, new))
EOF
OLD1=56af9f57; OLD2=$(git rev-parse --short HEAD); git add "$R" && git commit -q --amend -F /private/tmp/claude-501/s/656502387617/scratchpad/message.txt && echo "was $OLD2, now $(git rev-parse --short HEAD), $(git rev-list --count main..HEAD) commit on main"
P='[redacted: from a user's report]'
echo "in the new commit (message, code, tests, docs, record), lines added that match:"; git show --format='%B' HEAD | grep -niE "^\+.*($P)|^[^+-].*($P)" | cut -c1-200 || true; git show HEAD | grep -E '^\+' | grep -niE "$P" | cut -c1-200; echo "(end)"; git status --short

[2026-12-20 16:27] ASSISTANT:
Those names are out, and they never reached GitHub. I should have taken them out before committing, not asked you afterwards.

- **The commit:** it's now `62dac3c8`. I checked its message, code, tests, docs and session record, and none of the names from the report are in it. The record says "[redacted: from a user's report]" where they were.
- **The old copies:** I erased the two earlier commits that held them from your local `.git`, so they can't be pushed or recovered from there. The repository checks out clean.
- **What's already public:** I searched main's files, commit messages and whole history for the names in those photos and found nothing.
- **The comparison picture:** it shows that board, but it's only in this chat and my temp folder, not in the repository.

The branch is still one commit on top of the latest main, and the fix itself is unchanged. When it lands I'll use this redacted record as it is, because generating a new one would bring the names back.

This could happen again in another session: the step that writes these records only strips out things that look like keys. I can add a rule that anything from a user's report is taken out before committing.

Want me to land this commit on main and push it to GitHub?

[2026-12-20 16:58] USER:
Yes

[2026-12-20 16:58] ASSISTANT:
The hover fix is on main and pushed to GitHub as `62dac3c8`. None of the names from the user's report are in it; I checked the commit on GitHub too. Your uncommitted files in the main checkout weren't touched.

To get the fix in your app, quit it, then run:

```bash
cd /Users/zekenie/code/native-canvas && ./build.sh && open build/InfiniteCanvas.app
```

I also deleted my temp renders of that board. The only one left is the comparison picture I sent you here, which isn't in the repository.

The step that writes session records still only strips out things that look like keys, so another session could commit details from a user's report the same way.

Want me to add a rule to the history skill that anything from a user's report is taken out before a commit?

[2026-12-20 17:13] USER:
yes, add that rule

[2026-12-20 17:14] ASSISTANT:
Two other paths make records as well: the backfill, and the weekly review, which condenses sessions itself. Checking how the review commits them, so the rule lands where someone can still act on it:

[2026-12-20 17:15] ASSISTANT:
Tests pass (35 in the suite that covers the history tools). One gap in my own wording: searching what's staged misses the commit message, so the rule should name both:

[2026-12-20 17:15] ASSISTANT:
The rule is written in the [history skill](.claude/skills/history/SKILL.md:26), but not committed yet. Taking out a user's report is now its own step of landing, before anything is added to the commit, and a new section spells it out:

- **What counts:** anything a user sent, such as a photo of their board, the board itself, a log or their own words. That covers every name on it. If it isn't clear whose board it is, it's treated as a user's, which is the mistake I made today.
- **Where it applies:** the whole commit: the session record (your own messages included), the commit message, code, tests, docs and pictures. Bugs get reproduced with made-up names.
- **If it slips through:** the commit is rewritten before anything is pushed. If it was already pushed, you're told at once.

I also added one sentence to [CLAUDE.md](CLAUDE.md:35), because that's where every session sees the command that writes the record, and many never open the skill.

**Weekly history review:** its tool writes and commits records by itself, so there the rule can only say to read them before landing, and to stop and tell you if anything is in them.

Landing this will write this session's record again, which brings the names back, so I'll redact it before I commit.

Want me to commit this, land it on main and push it to GitHub?

[2026-12-20 17:17] USER:
yes, redact the record, then land and push
