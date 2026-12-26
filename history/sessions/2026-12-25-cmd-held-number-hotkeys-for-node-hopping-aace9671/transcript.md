# Cmd-held number hotkeys for node hopping

Claude Code session `aace9671-eab3-46c7-afc5-8d6be3e48133`, 2026-12-25 21:30 to 2026-12-26 02:15 UTC, on `claude/nifty-curie-410f38`, `main`, `hop-follows`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-25 21:30] USER:
if you hold down cmd in claude app you see numbers next to the threads in the left ui. if you then press a number it takes you to that thread. i want to borrow this pattern.

when you hold down cmd the neighbors of your current node should light up with a 1-9. if there are no neighbors by arrows, neighbors by proximity in xy space. this lets you kinda hop around the board without a mouse.

first workup ux and show me a mock, then we execute

[2026-12-25 21:30] ASSISTANT:
I'll read how neighbors, keys and arrow-key walking work today, then design on top of that.

[2026-12-25 21:32] ASSISTANT:
The rules are mostly settled, so I'm now making the mock. I'll have the app's own code draw a real board, then lay the numbers over it so you can try the hopping.

[2026-12-25 21:34] ASSISTANT:
The interactive page is written. It's waiting on the app's build to supply the board pictures, so I'm checking on that now.

[2026-12-25 21:35] ASSISTANT:
Only a missing import. I'll add it and rebuild.

[2026-12-25 21:36] ASSISTANT:
The board script needs more spacing. I'll load it from a file so later layout changes don't need a rebuild.

[2026-12-25 21:38] ASSISTANT:
The app drew the board in full. Looking at it now, then building the page.

[2026-12-25 21:38] ASSISTANT:
That's the real app look. Next I'll capture the key states in parallel.

[2026-12-25 21:39] ASSISTANT:
Titles and numbers no longer overlap. I'll read the live test result and put together the one-image storyboard.

[2026-12-25 21:39] ASSISTANT:
In a real browser the numbers come back after each hop. One case, stepping down to Split, showed none after 350 ms, so I'm checking whether that's a bug or a slow frame in the hidden pane.

[2026-12-25 21:39] ASSISTANT:
No bug: that first frame was just slow while the pictures loaded, and every later hop landed at once. One last check with real key presses, then I'll clean up.

[2026-12-25 21:39] ASSISTANT:
The mock is ready: a four-panel picture and a page you can try. In the page, hold ⌥ instead of ⌘, because Claude takes ⌘-number for itself. The app's own code drew the board, and I laid the numbers on top. Nothing in the repo has changed.

**How it works**
- **Hold ⌘:** the selected shape's arrow neighbors light up with numbers, in the colors hovering already uses. Green means it points to them; purple means they point to it.
- **Press a number:** you land on that shape and its own neighbors are numbered straight away. Keep ⌘ down and you can go 5, 2, 1 across the board.
- **No arrows:** the nearest shapes get white numbers. The closest one in each direction is always included, so you can't get stuck in a cluster.
- **Neighbor off screen:** its number sits at the edge with its name, and pressing it slides the board over.
- **Nothing selected:** the nine shapes nearest the middle of the view get numbers, so you can start without a mouse.

**What I decided**
- Numbers run left to right, top to bottom, like Tab. With more than nine neighbors, the nearest nine get them.
- They appear after a quarter second, so ⌘C and ⌘Z never flash them. ⌘5 pressed quickly still works.
- ⌘[ takes you back one hop at a time, with ⌘ still down.
- If a shape has any arrows, only those neighbors are numbered, as you asked. To move to something unconnected, use ⌥⌘ and an arrow key, which already works today.
- No numbers show while you're typing in a note.

**Not in the mock**
- Inside a frame, "nearest" means shapes in that frame. ⌘↑ steps out and ⌘↓ steps in, as now.
- A neighbor on another board shows at the edge with that board's name.

**Building it:** this would go in the Neighbors plugin, which already works out what's connected. ⌘1–9 are free in the app. It would come with keyboard-only tests, VoiceOver names and an entry in the Keyboard Shortcuts window.

Should I build it like this?

[2026-12-25 21:48] USER:
ok this is amazing, one more thing, i want to be able to quickly and easily go from a ref to the thing like with some keyboard command. so i can be on one board, hold command to navigate to a neighbor (a ref) and then do another keyboard command to go from that ref to the real thing

[2026-12-25 21:48] ASSISTANT:
Yes, and with ⌘ still down it should be one more key. First I'll check what the app does today when a ref is selected, then build the whole thing.

[2026-12-25 21:48] ASSISTANT:
Today Return and ⌘↓ on a ref both open it for editing, and "Go to Original" has only a click or a menu item. I'm reading how that's wired, along with the pieces the hop will use.

[2026-12-25 21:49] COMPACTED:
(the context was summarized here)

[2026-12-25 21:49] ASSISTANT:
The pieces are there: Neighbors already asks what an arrow leads to, and `goToOriginal` already does the jump, it just has no key. I'm reading the core hooks I'll build on before writing any code.

[2026-12-25 21:49] ASSISTANT:
The design holds up against the code. I have a few more hooks to check: how ⌘ plus a digit reaches the canvas, the overlay interface, and what counts as one Back step.

[2026-12-25 21:52] ASSISTANT:
Everything I need is public or easy to add. Before writing, I'm pulling the exact look and rules out of the mock you approved, so the app matches it.

[2026-12-25 21:52] ASSISTANT:
I have the look and the rules. Writing the hop state now: Selection gets a public "nearest stops" and "reading order", and Neighbors gets the numbers.

[2026-12-25 21:53] ASSISTANT:
Writing it: Selection's part first, then the light's `hops` query, then the state, layout and overlay.

[2026-12-25 21:55] ASSISTANT:
There's no `debug` mode, so `test.sh` does the debug build. I'll audit the module graph and compile through the Neighbors tests, side by side.

[2026-12-25 21:58] ASSISTANT:
The audit forbids `@testable`, so tests go through the public surface. I'll make a number's color and place public values that the overlay also draws from.

[2026-12-25 21:58] COMPACTED:
(the context was summarized here)

[2026-12-25 21:59] ASSISTANT:
117 pass. Two failures were wrong expectations in my tests: plain names come out lowercase there, and ⌘ went up and down within one turn. Fixing those, then wiring ⌘↓ on refs.

[2026-12-25 22:00] ASSISTANT:
All green, including ⌘↓ across boards. Next is the whole flow you described in a real shipped window: hold ⌘, number to a ref, ⌘↓ to the real thing, ⌘[ back. I'll also render it.

[2026-12-25 22:03] ASSISTANT:
The full flow passes with real keys in a shipped window. The renders failed only because `canvas draw` can't fill a subboard it creates in the same script, so I'll split mine in two.

[2026-12-25 22:04] ASSISTANT:
Six of seven scenes rendered. The seventh needs a pill on the root board, and this script put the crossing link's pill inside Finance. I'll look at what's there, then add a pill to the scene.

[2026-12-25 22:04] ASSISTANT:
The real thing matches the mock in all of these. I'll add a pill to the last two scenes and, alongside, run the other test targets this change reaches.

[2026-12-25 22:08] ASSISTANT:
All seven scenes render. I'll look at the ref pair and rerun the corrected test targets while I do.

[2026-12-25 22:17] ASSISTANT:
One is settled: `UnnamedTests` fails the same way on the untouched base. `relationshipLanding` isn't: it failed twice with my change and passed on the base, so I need to compare it properly.

[2026-12-25 22:17] ASSISTANT:
Neither is mine. Run alternately, the base takes 153/165/164 ms and my branch 164/150/149 ms, both hovering around that test's debug limit, and Neighbors isn't even installed in it. Now the docs.

[2026-12-25 22:17] ASSISTANT:
Before the docs, one thing in my own code needs checking. If you ⌘Tab away, the ⌘ release goes to the other app, so numbers could still be showing when you come back.

[2026-12-25 22:17] ASSISTANT:
The host already releases every held key when the window loses focus, so that case is covered. Now the docs, in the same change as the code.

[2026-12-25 22:19] ASSISTANT:
Docs done and the audit passes. Last step: the whole suite and the app build, plus a review of the diff.

[2026-12-25 22:20] ASSISTANT:
Still on the second review pass: I'm checking the go-to-original path and the docs hunks.

[2026-12-25 22:20] COMPACTED:
(the context was summarized here)

[2026-12-25 22:20] ASSISTANT:
The review's four main findings are real, so I'm fixing them now, starting with a look at the key handler and the suite's results.

[2026-12-25 22:21] ASSISTANT:
The running suite is testing code I'm about to change, so I'll stop it and apply the fixes, each with a test.

[2026-12-25 22:22] ASSISTANT:
The badge did clear the minimap, but upward, away from its shape. It should slide along the shape's own edge instead.

[2026-12-25 22:22] ASSISTANT:
All four fixes are in, and the 123 Neighbors tests pass. The full suite, the app build and the benchmarks are running now, and I'll report when they finish.

[2026-12-25 22:41] NOTICE:
background task completed: Background command "cd /Users/zekenie/code/native-canvas/.claude/worktrees/nifty-curie-410f38
S=/private/tmp/claude-501/s/311266659210/scratchpad
./build.sh audit | tail -1 | cut -c1-120
./test.sh &gt; $S/all.txt 2&gt;&amp;1; echo "all exit $?" &gt;&gt; $S/all.txt
./build.sh &gt; $S/build.txt 2&gt;&amp;1; echo "build exit $?" &gt;&gt; $S/build.txt
./build.sh bench &gt; $S/bench.txt 2&gt;&amp;1; echo "bench exit $?" &gt;&gt; $S/bench.txt" completed (exit code 0)

[2026-12-25 22:48] ASSISTANT:
The untouched base misses 13 budgets by itself on this machine, so most of these aren't mine. I'll add the missing key-table entry, then run my benchmarks again under the same quiet conditions.

[2026-12-25 22:56] ASSISTANT:
Two budgets failed in both of my runs and passed on the base, so I'll compare their actual numbers.

[2026-12-25 22:57] ASSISTANT:
The base shows the same jump between 0.5 and 19 ms, so neither budget failure comes from this change. One last check: the new key-holding must always let go of the keys it holds.

[2026-12-25 22:57] ASSISTANT:
Held keys are always let go: every path that ends a wait passes them on. Here are renders of the finished feature.

[2026-12-25 22:57] ASSISTANT:
You can now hop around a board by holding ⌘ and pressing a number, and ⌘↓ takes you from a reference to the real thing. It's all built in this worktree, and nothing is committed yet. I tested it with real key events in unshown windows, not by hand in the app on screen.

**Hopping**
- **Numbers:** hold ⌘ for a quarter second and the shapes joined to the selected one by arrows get numbers 1–9. Press a digit to go there; the next neighbors are numbered straight away while ⌘ stays down.
- **Fast use:** ⌘3 works without waiting for the numbers to show. ⌘[ and ⌘] go back and forward one hop at a time.
- **No arrows:** the nearest shapes are numbered instead. With nothing selected, it's the ones nearest the middle of the view.
- **Off screen or on another board:** these neighbors appear as named pills along the edge of the view.

**References:** ⌘↓ on a reference goes to its original, even on another board, and ⌘[ brings you back. Return still opens the pill itself.

My code review found four real problems, all fixed. The one you'd have noticed most: ⌘3 then ⌘↓ typed fast could open the shape you were leaving. Keys pressed right after a digit now wait for the hop to land.

**Tests**
- **Suite:** the last full run had three failures. One was mine; it's fixed, and that suite now passes. The other two are a Mentions timing test and a Types timing test, and both also fail without my change.
- **Benchmarks:** 12 speed budgets were missed in my last run, against 13 without my change. I found no slowdown from this work.

To try it:

```bash
open /Users/zekenie/code/native-canvas/.claude/worktrees/nifty-curie-410f38/build/InfiniteCanvas.app
```

`main` has gained two commits since I branched, and one changes the rules for `Package.swift`, which I also edited. I'd merge those in and rebuild before landing.

Want me to commit this and land it on main?

[2026-12-26 00:42] USER:
If it's been reviewed then yeah you can land

[2026-12-26 00:42] ASSISTANT:
Landing it now. I'll bring in main's two commits first, since one of them changes the `Package.swift` rules.

[2026-12-26 00:42] GIT:
git add -A && git commit -qm "WIP: hop to a neighbor by its number" && git merge --no-commit main 2>&1 | tail -15; git status --short | grep -E '^(UU|AA|DU|UD)'; git diff --name-only --diff-filter=U | while read f; do echo "=== $f"; grep -n '<<<<<<<\|=======\|>>>>>>>' "$f"; done; grep -n 'name: "Neighbors"\|name: "Selection"\|name: "Keyboard"\|name: "Arrows"\|name: "References"' Package.swift | cut -c1-330

[2026-12-26 00:42] ASSISTANT:
The three conflicts only come from main moving lines around. I'll keep main's structure and put my changes back in their new places.

[2026-12-26 00:42] ASSISTANT:
The audit passes on the merged code. While the build and the tests this merge touches run, I'll write the session record.

[2026-12-26 00:42] GIT:
git commit -qm "Merge main" ; S=/private/tmp/claude-501/s/311266659210/scratchpad; ./test.sh NeighborsTests ArrowPortsTests ReferencesTests KeyboardTests SkillToolsTests CompositionTests > $S/mt.txt 2>&1; echo "tests exit $?"; grep -n 'error:\|^FAIL\|passed,' -A2 $S/mt.txt | cut -c1-260 | grep -v WARNING; ./build.sh > $S/mb.txt 2>&1; echo "build exit $?"; tail -1 $S/mb.txt | cut -c1-200

[2026-12-26 00:43] ASSISTANT:
The record is clean: it has no keys and nothing from a user's report. I'll write the commit message while the tests finish.

[2026-12-26 00:43] COMMIT MESSAGE FILE msg.txt:
Hold ⌘ and what's beside the selected shape has a number, 1 to 9, and the digit goes there; ⌘↓ on a reference goes to the real thing

The owner wanted to hop around a board without a mouse. The idea is the Claude app's: hold ⌘ there and the threads in its sidebar show numbers,
and a digit goes to one. "When you hold down cmd the neighbors of your current node should light up with a 1-9", and with no neighbors by
arrows, "neighbors by proximity in xy space". They asked for a mock first, approved it ("this is amazing"), and added one thing: from a
reference reached that way, one more key to the shape it stands for.

What it is:
- ⌘ held alone for 250 ms numbers the shapes an arrow joins to the selected one, both ways at once, in the colors a hover lights them. The digit
  selects one and what's beside that is numbered at once, ⌘ still down, so a run of digits walks the board. Each hop is a step back: ⌘[ and ⌘] go
  over them one at a time. ⌘5 pressed quickly goes with no number shown, and ⌘C or ⌘Z flashes none.
- Joined to nothing, the nearest are numbered instead, in white: the nearest each of the four ways first (what ⌥⌘ and an arrow select), so no
  cluster is a trap, then the nearest in view. With nothing selected, the nine nearest the middle of the view.
- A shape with any arrows numbers only what they join it to; a near shape joined to nothing would be noise beside them.
- Nine at most, the nearest nine, in reading order, so a board's numbers are the same each time. The rest are lit with no number.
- One out of view has its number, its name and the way to it at the view's edge. One joined on another board alone comes last, with its board's name.
- ⌘↓ on a reference is Go to Original, on whichever board, and ⌘[ comes back to the pill. With nowhere to go it opens the pill, as Return always
  does. ⌘↓ means "into a thing's content" everywhere, and a pill's content is its original: a named exception in the key table.

How it's built, for whoever changes it:
- It lives in Neighbors (`HopState`, `editor.hops`), which already asks what is joined to what. A light says what it numbers with a query of its
  own, `hops`: Arrows' two do, for arrows alone. A pill is numbered as the pill it is, never as what it stands for, since ⌘↓ is the key for that.
- Selection lends `editor.nearestStops` and `editor.inReadingOrder`, so nearest and reading order are the ones Tab and ⌥⌘ go by.
- Keyboard lends `editor.holdKeys` and `passHeldKeys`. A digit waits for the engine's answer, and ⌘3 then ⌘↓ typed fast acted on the shape being
  left; keys pressed behind a waiting digit now wait their turn. A key held for what it does (Space) never waits.
- While ⌘ is up, only the keys held are observed: the selection moving asks nothing.
- The Keyboard Shortcuts window writes nine such keys as one, "⌘1–9".

Not built: numbers for rows (an endpoint, a column), for mentions or types, and past nine.

The review before landing found, and tests now hold: a badge under the minimap moves along its shape's edge to where it shows, a pill at the edge
keeps clear of the badges, and a quick hop leaves the next ⌘ its 250 ms.

What holds it: NeighborsTests' `hopTests` and `hopLayoutTests`, ReferencesTests' `goingTests`, and CompositionTests' `hopShippedTests`, which sends
real keys to a board's window: a note, the pill its arrow goes into, its original on another board, and back.

Session: history/sessions/2026-12-25-cmd-held-number-hotkeys-for-node-hopping-aace9671/
Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>

[2026-12-26 00:43] ASSISTANT:
The commit message and session record are ready. I'm waiting on the tests and build of the merged code, and I'll land it once they pass.

[2026-12-26 00:48] NOTICE:
background task completed: Background command "Test and build the merged result" completed (exit code 0)

[2026-12-26 00:48] ASSISTANT:
Everything passes on the merged code, and main hasn't moved. The main checkout has two uncommitted items that aren't mine and that this commit doesn't touch, so they'll stay as they are.

[2026-12-26 00:48] GIT:
set -e
T=$(git rev-parse HEAD^{tree})
git reset -q --soft main && git add history/sessions/2026-12-25-cmd-held-number-hotkeys-for-node-hopping-aace9671
git commit -qF /private/tmp/claude-501/s/311266659210/scratchpad/msg.txt
git diff --stat $T HEAD | tail -2
git diff --name-only main HEAD | grep -E '^(\.canvas|dogfood)' || echo "no overlap with main checkout's changes"
git -C /Users/zekenie/code/native-canvas merge --ff-only claude/nifty-curie-410f38 | tail -2
git log -2 --format='%h %an %s' main | cut -c1-150; git rev-parse HEAD main
git -C /Users/zekenie/code/native-canvas status --short
echo "-- worktree leftovers:"; git status --short --ignored

[2026-12-26 00:48] ASSISTANT:
It's on main. The worktree holds only build output now, so I'll clean it up along with its branch, as you've asked for after every merge.

[2026-12-26 00:48] ASSISTANT:
It's on main as `33c91bd0`: ⌘ and a number to hop between shapes, and ⌘↓ to go from a reference to the real thing.

After merging with main's two new commits, I ran the test suites this touches and the app build, and everything passed. It isn't pushed, so main is one commit ahead of GitHub.

I removed the worktree and its branch, so the app path I gave you earlier no longer exists. To try it, build from the main checkout:

```bash
cd /Users/zekenie/code/native-canvas && ./build.sh && open build/InfiniteCanvas.app
```

Your main checkout still has the uncommitted change to `.canvas/ingest.json` and the untracked `dogfood/model/` folder. Neither is from this work, so I left them alone.

[2026-12-26 01:02] USER:
push it

[2026-12-26 01:02] GIT:
git fetch origin && echo "to push:" && git log --oneline origin/main..main | cut -c1-120 && echo "behind:" && git log --oneline main..origin/main && git push origin main 2>&1 | tail -4; git fetch origin; git rev-parse --short main origin/main; git status -sb | head -1

[2026-12-26 01:02] ASSISTANT:
It's pushed: `33c91bd0` is on GitHub, and your local main matches it. That was the only commit to go up.

[2026-12-26 01:38] USER:
ok this is awesome one small additional req, it needs to pan/zoom to the new selected thing and it doesnt

[2026-12-26 01:38] ASSISTANT:
I'll look at how the view moves on a hop today. It only pans when the shape is off screen, and by the least that shows it, which would look like nothing happening.

[2026-12-26 01:38] ASSISTANT:
That's the cause: a hop to a shape already on screen moves nothing, even when you're too far out to read it. I'll start a fresh worktree off main and read the rest of the reveal code there.

[2026-12-26 01:41] ASSISTANT:
All 129 pass. Now the docs, a check that the new test really catches the inspector case, and the before/after renders.

[2026-12-26 01:41] GIT:
python3 - <<'E'
def sub(p, pairs):
    s=open(p).read()
    for a,b in pairs:
        assert s.count(a)==1,(p,s.count(a),a[:90])
        s=s.replace(a,b)
    open(p,'w').write(s)
sub('docs/topics/neighbors.md',[
('''back and forward a hop at a time, where the view goes and at what zoom, the numbers as it glides, the nearest''','''back and forward a hop at a time, where the view goes and at what zoom,
  the numbers as it glides, the nearest''')])
E
sed -n 3133,3142p docs/plugin-system.md
git add -A && git commit -qm "WIP: a hop brings its shape to the middle"
S=/private/tmp/claude-501/s/311266659210/scratchpad; cd $S/clone && git fetch -q /Users/zekenie/code/native-canvas/.claude/worktrees/hop-follows hop-follows && cp Tests/CompositionTests/GalleryHops.swift $S/GalleryHops.swift && git checkout -qf FETCH_HEAD 2>&1 | tail -3; git status --short | head -5; git log --oneline -1
python3 - <<'E'
p='Tests/CompositionTests/GalleryTypesLook.swift'
s=open(p).read(); a=' + paperStates\n'; assert s.count(a)==1
open(p,'w').write(s.replace(a,' + paperStates + hopStates\n'))
p='Tests/CompositionTests/GalleryHops.swift'
s=open(p).read()
i=s.rindex(']')
s=s[:i]+'''    hop("hop-8-far", "far out, before", at: CGPoint(x: -300, y: -300), zoom: 0.3) { stage in
        stage.editor.selection = try named("orders", stage.editor)
        stage.editor.modifiersChanged(held: .command)
    },
    hop("hop-9-far-hopped", "far out, a digit", at: CGPoint(x: -300, y: -300), zoom: 0.3) { stage in
        stage.editor.selection = try named("orders", stage.editor)
        stage.editor.modifiersChanged(held: .command)
        settle(stage)
        press("\\(stage.editor.hops!.shown.first { $0.name == "Nightly report" }!.number)", stage)
    },
]
'''
open(p,'w').write(s)
E
mkdir -p $S/follow; ./test.sh CompositionTests > $S/clone.txt 2>&1 & 
wait; grep -n "error:" -A5 $S/clone.txt | head -20
HOP_SCRIPT=$S/board.draw GALLERY_DIR=$S/follow TEST_FILTER=hop- build/debug/CompositionTests/CompositionTests 2>&1 | cut -c1-300 | tail -14; ls $S/follow

[2026-12-26 01:52] ASSISTANT:
The review found no important issues. The full test suite is still running; I'll report when it finishes.

[2026-12-26 01:57] NOTICE:
background task completed: Background command "Run the full test suite in the worktree" completed (exit code 0)

[2026-12-26 01:59] ASSISTANT:
Every hop now takes the view with it: the shape you jump to glides to the middle of the screen. Before, the view only moved if the shape was off screen, so most hops looked like nothing happened.

- **Zoom:** it stays where you have it as long as the shape is readable. If you're zoomed too far out to read it, the view comes in to 100%. If the shape is too big for the view, it zooms out to fit.
- **Numbers:** they ride along with their shapes during the glide, so you can keep pressing digits.
- **Going back:** ⌘[ returns you to the exact view you had before the hop.

⌘↓ from a reference works as before: it moves the view only when the original isn't already on screen at a readable size.

The full test suite passes, the code review found no important issues, and the app builds. I checked the before and after in renders, but not by hand in the app on screen.

To try it:

```bash
open /Users/zekenie/code/native-canvas/.claude/worktrees/hop-follows/build/InfiniteCanvas.app
```

It's on its own branch, `hop-follows`, and main hasn't moved since.

Want me to land this on main and push it to GitHub?

[2026-12-26 02:14] USER:
Land and push
Squash to one commit on main, push to GitHub, and remove the worktree
