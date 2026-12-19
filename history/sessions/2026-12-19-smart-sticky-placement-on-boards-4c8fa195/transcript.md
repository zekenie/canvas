# Smart sticky placement on boards

Claude Code session `4c8fa195-e44f-4d23-aebd-f38482a2bdca`, 2026-12-19 03:11 to 2026-12-19 13:13 UTC, on `claude/zealous-hodgkin-af66f0`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-19 03:11] USER:
I have an idea for a way to make it slightly easier to create new nodes, or new stickies, I should say. If you're on a fresh board, you double-click, you have a sticky. Then you start typing. And let's say you want to mention something that doesn't exist yet, but it will. I think you should be able to create a new sticky, and it should be placed in a sort of intelligent place proximal to where you are. On a new board, that would just be right next to it, but in a slightly not new board, I think it should just find a place sort of nearby where you notice that it exists. And all you have to do is mention it, and you have it.

[2026-12-19 03:11] ASSISTANT:
I'll read how mentions, the `@` picker and placing work today, so I can come back with a concrete plan.

[2026-12-19 03:11] ASSISTANT:
The rules already describe two close relatives: `/is-a`'s "New type X" and ⌘L's "what isn't there, made and joined". I'll look at the code for those and for the `@` picker.

[2026-12-19 03:11] ASSISTANT:
Now the text view that hosts the picker, Types' "New type X", and how a note is put down today.

[2026-12-19 03:13] ASSISTANT:
Next: the undo rules (a pick happens mid-typing), the placing core (`insert`, `Placement`), and `/bulk-create`, which already makes notes from names.

[2026-12-19 03:19] ASSISTANT:
The pieces are all there. One last check for anything you've already decided about naming things into existence, so I don't re-ask it.

[2026-12-19 03:21] ASSISTANT:
The renderer mis-scales tall pages. I'll render the panels separately and stack them, and fix the caret spacing while I'm at it.

[2026-12-19 03:23] COMPACTED:
(the context was summarized here)

[2026-12-19 03:23] ASSISTANT:
The picture is ready; I'm sending it now, with the short plan right after.

[2026-12-19 03:23] ASSISTANT:
The `@` list would get one more row: **New note “Pricing page”**. Return makes the note nearby, puts the mention in your sentence, and leaves you typing where you were. On a board with nothing to mention yet, typing `@` shows that row faintly, so you can see it's possible.

What I've decided, unless you want it otherwise:
- **The note:** it's blank, titled with what you typed. Names can be several words.
- **Where it lands:** it goes right beside your note if that's free. Otherwise it takes the nearest open spot in any direction, in view if there's room, and inside the same frame if it fits.
- **Noticing it:** it slides out from your note to its place.
- **Existing things first:** anything whose name matches what you typed is listed above the new row, so Return still picks those.
- **Undo:** one ⌘Z removes the note and gives you back the text you typed.
- **Where it works:** in a note, an arrow's label or a subboard's description.

The main new piece is finding the spot. Today, placing something beside a shape only tries four directions. When I simulated that on a crowded board, the note landed out of view, while searching every direction put it close by.

Nothing is built yet; the picture is a mockup.

Want me to build this on this session's branch?

[2026-12-19 03:25] USER:
Build it

[2026-12-19 03:26] ASSISTANT:
I'm re-reading the mention list, text view and placing code so the new row fits how they work today. Next I'll read how matches are ranked and how undo behaves mid-typing.

[2026-12-19 03:26] ASSISTANT:
I'm re-reading the placing code so the new note lands by the same rules everything else does. Next I'm checking my landing simulation against it.

[2026-12-19 03:30] ASSISTANT:
I've worked out where the new row and the placing go. I'm now reading how ⌘Z works while a note is being typed in, since one press has to take back both the note and the mention.

[2026-12-19 03:38] COMPACTED:
(the context was summarized here)

[2026-12-19 03:39] ASSISTANT:
The real code gives the same spots as the drawings. I'll pin those down as tests, and write the list row while they build.

[2026-12-19 03:40] USER:
[Request interrupted by user]

[2026-12-19 03:40] USER:
/compact

[2026-12-19 03:40] USER:
in the last transcript there were like some pathological files or something exploding the context window, i think we want a sub-agent to fix that before we complete this task, it's just gonna blow my budget. i have a feeling there's some optimization to be had

[2026-12-19 03:41] ASSISTANT:
You're right. I suspect the project's own topic docs in `.claude/rules/`, which load whole every time I touch a matching source file. I'll measure that first so the sub-agent gets a precise job.

[2026-12-19 03:44] AGENT Slim the auto-loaded topic docs:
You're fixing documentation that blows up every agent's context in this repository (a native macOS app in Swift). Work directly in this worktree: `/Users/zekenie/code/native-canvas/.claude/worktrees/zealous-hodgkin-af66f0`. The owner asked for this fix so that the work going on here can continue cheaply.

## The problem, measured

`.claude/rules/` holds 67 topic docs, 3.1 million characters in all. Each has `paths:` frontmatter, and Claude Code puts every doc whose paths match a file into context, whole, as soon as an agent opens that file: by Read, Edit, Write, or a Bash command that names the file. Opening one Swift file loads a median of 109,000 characters of docs, 362,000 at the 90th percentile, 540,000 at worst. In a real session one command that printed 30,000 characters of source pulled in 370,000 characters of docs. The biggest: types.md 331k, command-line.md 178k, engineering.md 150k, queries.md 101k, editor.md 95k. On top of that, many paragraphs are ONE line of 10,000 to 33,000 characters, so a grep hit in a doc prints a whole one.

`/private/tmp/claude-501/s/693659298832/scratchpad/ctx/rules.py` measures this (run it with `python3 -I`; it prints the sizes and what opening each Swift file loads). Run it again at the end.

## The result wanted

For every topic doc whose text (frontmatter aside) is over 2,500 characters, two files in place of one. A doc already at or under that stays as it is.

1. `docs/topics/<name>.md`: the doc's whole text, word for word, frontmat […7533 more chars]

[2026-12-19 03:45] ASSISTANT:
You were right, and a Sonnet sub-agent is fixing it now.

**The cause:** the repo has 67 topic docs in `.claude/rules/`, 3.1 million characters in all. Opening a source file loads every doc for that area, whole. That was about 63% of everything I read here. One command that showed me 30,000 characters of code brought in 370,000 characters of docs, about 145,000 tokens in that one step.

**The fix:** each doc becomes a short card of at most 2,500 characters, which is all that loads by itself. Its full text moves word for word to `docs/topics/`, broken into short lines so a search returns only what it matches. I'll check that nothing was lost before I carry on.

- **My share:** most of the rest was me reading source files in big pieces, so I'll read narrower from here.
- **When this lands:** any other branch that has edited those docs will hit conflicts there, because the text has moved.

The new note feature is paused until the sub-agent finishes. The code that finds the nearest open spot is written and matches the spots in my drawings. Next is the "New note" row.

[2026-12-19 04:03] ASSISTANT:
The sub-agent reports every check passing. I'll check that with a script of my own, not its scripts.

[2026-12-19 04:04] ASSISTANT:
The docs now load as small cards: two of them came in with that read, at about 2,000 characters each. Next, the parts of the text view I'll change.

[2026-12-19 04:08] ASSISTANT:
Quick update: the docs fix is checked and saved, and I'm building the "New note" row now. I've read the code it touches and am about to write the row, the note-making and the undo.

[2026-12-19 04:11] ASSISTANT:
The row, the note-making and the undo are written, and I'm fixing the first two compile errors.

[2026-12-19 04:11] ASSISTANT:
Both builds are under way, so I'm writing the tests for the row, the note it makes and its undo.

[2026-12-19 04:12] ASSISTANT:
All 388 existing tests still pass. Next I'll pin the nearest-spot rule, measuring it on a full board as well, and run that beside the new mention tests.

[2026-12-19 04:14] ASSISTANT:
My new test file is missing two imports and some actor markers. I'm fixing those and running the four test targets again, with shorter error output from now on.

[2026-12-19 04:18] ASSISTANT:
The undo core change passes its whole suite. Most failures here are wrong expectations in my new tests, but redo not restoring the exact file could be a real bug, so I'm checking that first.

[2026-12-19 04:22] ASSISTANT:
All my new mention tests pass. One timing test I didn't touch, "Listing the unnamed", has failed twice, so I'm running it alone to see whether it's machine load or my change.

[2026-12-19 04:24] ASSISTANT:
The spot rule holds on 30 random boards against a brute-force search of each. Now the arrow ends in the walk, then the real notes.

[2026-12-19 04:30] ASSISTANT:
All 1,708 shipped tests pass except the two that pin the registry report, which now correctly lists notes as something a mention can make. I'll update that report with the docs. Now the pictures.

[2026-12-19 04:30] ASSISTANT:
Each state is its own test, so I can render only mine.

[2026-12-19 04:31] ASSISTANT:
The length check caught one line a character too long. I'm finishing the rest of the docs now.

[2026-12-19 04:33] ASSISTANT:
Docs are done and the registry report tests pass. Now the last step: the whole suite in the background at half the machine's cores, since it's busy, while I review my own source changes line by line.

[2026-12-19 04:34] ASSISTANT:
The editor already has the question I need: whether both fit in view at this zoom. I'll only move the view when they do, and I'll test that along with typing through a reference's mirror.

[2026-12-19 04:37] ASSISTANT:
The whole suite is built and running. While it does, I want one fresh pair of eyes on the undo and placement code, so I'm routing a single reviewer over just those source changes.

[2026-12-19 04:37] AGENT Review the mention-makes-a-note change:
Review one uncommitted Swift change for real defects. It's in this worktree: `/Users/zekenie/code/native-canvas/.claude/worktrees/zealous-hodgkin-af66f0` (a native macOS infinite-canvas app in AppKit, Swift 6, built from compiled-in plugins). Read only: change no file in the repository, don't commit, stash, switch branches or push, and look at no other worktree or session.

**Read the change first:** `/private/tmp/claude-501/s/693659298832/scratchpad/feature-sources.patch` (930 lines). The new files are `Sources/Draw/NearestSpot.swift`, `Sources/Mentions/MentionMaking.swift` and `Sources/FuzzyMatching/Abbreviation.swift`; the main edits are in `Sources/Mentions/MentionPicker.swift`, `Sources/Mentions/MentionTextView.swift` and `Sources/Canvas/Editor/UndoHistory.swift`. Its tests, if you want them, are in `feature-tests.patch` beside it.

**What it must do**
- Typing `@` and a name nothing has, in a shape's own words, offers "New note “name”". Return makes a blank note titled so, puts the mention's pill where `@name` was, and leaves the keyboard, the selection and the tool where they were.
- Anything already called that is listed above the new row, so Return still picks it. The list closes when the typing reads as a sentence.
- The note lands at the clear spot nearest the note typed in, in any direction: in view when there's room, in the same frame while the frame has room, never over a shape or on an arrow's line. The view moves only when no spot in view is clear, and never s […1933 more chars]

[2026-12-19 04:39] ASSISTANT:
Both are running. One doc line needs to match the view fix I just made, so I'm updating that while I wait.

[2026-12-19 04:41] ASSISTANT:
The "New note" row works from end to end. I'm waiting on two last checks, the full test suite and one independent code review, and I'll pick up again when they finish.

- **What works:** type `@Pricing page` and press Return. A note called that slides out beside yours, its mention is in your sentence, and you keep typing. One ⌘Z takes it all back.
- **Tested so far:** it passes with real notes on a new board, a crowded board, a frame that only accepts tasks, an arrow's label and a subboard's description. All 1,708 tests of the app as it ships passed, apart from two that pin a list of features; I've updated that list and they now pass.
- **Fixed on the way:** undoing, redoing and undoing again could have left the note behind. When zoomed far in, the view could have jumped away from the words you were typing. That second fix still needs its test run.
- **Context fix:** my own check found nothing lost from the 67 docs. Opening a source file now loads about 4,300 characters of them instead of 109,000. I also rewrote the loading instructions at the top of `CLAUDE.md` to match.

Nothing is committed yet.

[2026-12-19 04:44] ASSISTANT:
The review found three real bugs, the worst being that a redo in the text could throw away another board's undo step. I've traced that one and agree with it. Before fixing all three, I'm checking where the full test run got to.

[2026-12-19 04:46] ASSISTANT:
The full run did finish after all. It shows one real consequence of my change, about Tab, plus three timing budgets that missed under heavy load. I'm reading the Tab test before deciding.

[2026-12-19 04:51] ASSISTANT:
The many-field note only grows 30 points, well inside the clearance, so the reviewer's unsure case isn't a problem. One mirror check fails, and the timing test still flickers, so I'm looking at both.

[2026-12-19 04:52] ASSISTANT:
The timing test passes six out of six alone, so that one is machine load. For the mirror check, I'll print what the words actually are after the undo.

[2026-12-19 04:54] ASSISTANT:
Built in a minute, and the machine is quieter now. I'm running all 73 test programs in the background and checking the dark look while they go.

[2026-12-19 04:56] ASSISTANT:
The feature is finished. The last full test run is going now, and I'll report when it's done.

The review found three real bugs. All three are fixed, each with its own test:

1. **Lost undo:** redoing a new note could have thrown away an undo step that belonged to another board.
2. **Wrong side of the frame:** if your note had grown past its frame's edge, the new note landed outside the frame even when there was room inside.
3. **Note removed too eagerly:** ⌘Z could take away a new note that an agent had already drawn an arrow to. Now that note stays.

**One change to know about:** Tab picks the highlighted row in every list, so typing `@` and a new name and then pressing Tab also makes the note. Before, Tab moved you on to the next note.

[2026-12-19 04:58] NOTICE:
background task completed: Background command "Run the whole suite, already built" completed (exit code 0)

[2026-12-19 04:58] ASSISTANT:
All 10,673 tests pass and the module audit is clean. One check left: those were debug builds, so I'm building the real app too, so you can try it.

[2026-12-19 05:00] ASSISTANT:
Both the context fix and the new note feature are finished. The full test suite passes (10,673 tests, no failures) and the app builds. Nothing is committed yet.

**New note from a mention**
- Type `@` and a name nothing has yet, then press Return. The note slides out nearby, its mention is in your sentence, and you keep typing. One ⌘Z takes it all back.
- If something already matches what you typed, it's listed first, so Return still picks it.
- Tab makes the note too, because Tab picks the highlighted row in every list.
- In a default-size window the side panel covers the space on the right, so the note can land on the left or below. In a wider window it goes on the right.

To try it, open this branch's copy of the app, which is separate from your usual one:

```bash
open /Users/zekenie/code/native-canvas/.claude/worktrees/zealous-hodgkin-af66f0/build/InfiniteCanvas.app
```

**Context fix**
- Opening a source file now typically loads about 4,300 characters of docs instead of 109,000. The worst case is 12,500, down from 540,000.
- Each of the 67 docs is now a short card that loads by itself, with its full text in `docs/topics/`. I compared all 67 with the originals, and nothing was lost.
- I rewrote the loading instructions at the top of `CLAUDE.md` to match. They set the size limit for cards, but nothing enforces it yet.
- Any other branch that has edited those docs will hit conflicts once this lands, because the text moved.

Want me to land this on main as two commits, the context fix first and then the new note feature?

[2026-12-19 13:13] USER:
Land it on main

[2026-12-19 13:13] ASSISTANT:
Landing it now, starting with how this repo records a landing and whether main has moved.

[2026-12-19 13:13] ASSISTANT:
Main hasn't moved, so both commits will sit directly on top of it. Before merging, I'm checking two uncommitted files in the main checkout, and whether landings here are usually pushed.
