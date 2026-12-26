# Fix two gallery pictures that fail on main

Claude Code session `b762cfa7-59b7-4a84-981c-9622bbe027c3`, 2026-12-26 19:58 to 2026-12-26 20:29 UTC, on `claude/agitated-dubinsky-0f6727`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-26 19:58] USER:
Background (from the session that started this one):
This is Infinite Canvas, a native macOS canvas app built from plugins; read `CLAUDE.md` first. The failures were noticed while building an unrelated feature (pinning a shape's lit connections). Both were reproduced on the unmodified commit 80a0156f in a clean clone, so they come from main and not from that feature. The gallery draws UI states to PNGs for design review, so a failing state means nobody can review that look.

Task:
Two gallery states fail when rendered, and nobody sees it because the gallery only runs with `GALLERY_DIR` set:

- `relations-pills` in `Tests/CompositionTests/GalleryRelations.swift` throws "two pills in name order and the rest counted" (it expects 2 pills, Foundation and Integration, and 4 more).
- `Rel5-p2-unread-end` in `Tests/CompositionTests/GalleryArrows.swift` throws "an unread end is one warning: []" (it expects an issue that contains "isn’t public").

Find out for each whether the scene is out of date or the app has regressed. A suspect, not confirmed: commit 91284937, which made every shape public until a person makes it private, so a scene that relied on a shape not being public would no longer have one. Fix the scene if it is out of date; if the app is wrong, fix the app and say so.

Reproduce one with `GALLERY_DIR=<a scratch folder> TEST_FILTER="Rel5-p2-unread-end" ./test.sh CompositionTests`. Always pass the filter: with none, the whole gallery renders and takes minutes.

Done when both states pass, their pictures have been looked at and show what their captions say, and `./test.sh CompositionTests` still passes. Do not land on main without the user's go-ahead.

Shared notes folder for this group of sessions (outside the repo; read siblings' notes there, leave hand-over notes or large findings there instead of pasting them into messages): /Users/zekenie/Library/Application Support/Claude/side-session-notes/local_b8975bab-0407-40ef-9a11-139728f582fa

[2026-12-26 19:58] ASSISTANT:
The unread-end scene never makes Acme private, which fits the suspect. I'll check what that commit changed in these files, and how pill rows are fitted.

[2026-12-26 19:59] ASSISTANT:
The pills count depends on the row's width, and `d196a0e5` (2026-10-22, "Every note is 260 wide and a type's rows never widen it") is a strong candidate. I'll read that commit and the fitting code.

[2026-12-26 19:59] ASSISTANT:
The app's sources don't contain "isn’t public" anywhere, so making Acme private may not be enough. I need to see what the warning says today.

[2026-12-26 19:59] ASSISTANT:
Worth noting: the shared helper `instance(of:)` makes notes 200 wide. Before `d196a0e5` the rows widened such a note to 320, and now it stays at 200. The repro output will say more.

[2026-12-26 20:00] ASSISTANT:
Both failures reproduce. To find the cause of the pills one, I'll temporarily print what the row holds at 200 (the helper's width), 260 (the app's default) and 320 (the width before `d196a0e5`).

[2026-12-26 20:01] ASSISTANT:
Next: one build, then both states. The full `CompositionTests` run, which test.sh already splits across cores, starts right after the build and runs in the background while I look at the pictures.

[2026-12-26 20:02] ASSISTANT:
Both pass. I'll start the full target in the background and look at the pictures.

[2026-12-26 20:05] ASSISTANT:
The full target passes: 1854 passed, 0 failed. To compare the ring, I'll render its two sibling states, which this change doesn't touch.

[2026-12-26 20:05] ASSISTANT:
The double outline isn't from my scenes: any arrow with a pill gets it, because the ring is stroked on both sides of the pill's box. That's an app look to raise separately. I'll commit now.

[2026-12-26 20:05] GIT:
git add Tests/CompositionTests/GalleryArrows.swift Tests/CompositionTests/GalleryRelations.swift && git commit -q -F - <<'E'
Two gallery states draw again: a pills row on a note wide enough for two, and an arrow's end on a note that is private

Both threw before drawing anything, so nobody could review either look, and nobody saw it: the gallery's states are made only with GALLERY_DIR set. The app is right in both; each scene leaned on something the app has since changed on purpose.

- `relations-pills` expects two pills and `+4`. It was drawn when a type's rows widened their note to 320. Since d196a0e5 a note's width is its own, so the scene's 200-wide note has room for one pill and `+5`, as a new note's 260 does. The scene now widens the note to 320 itself, as a person would, and its caption says so: with one pill it would no longer show name order, or a cut after more than the first.
- `Rel5-p2-unread-end` expects a warning that Acme "isn't public". It never said Acme was private, since every shape was until made public. 91284937 turned that round and gave the gallery's other scenes a private shape where they needed one, but missed this one, as nothing in it named the property. It now makes Acme private.

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>
E
git log -1 --stat | tail -5; git status --short

[2026-12-26 20:05] STARTED SESSION:
{"initiation": "own_initiative", "title": "Draw the gallery's typed notes at today's size", "name": "gallery-note-size", "context": "fresh", "prompt": "The gallery's shared helper `instance(of:words:_:at:id:)` in `Tests/CompositionTests/GalleryValues.swift` makes every typed note 200 x 200. A new note in the app is `StickyNote.defaultSize`, 260 x 200 (`Sources/StickyNotes/StickyNotes.swift`). So the design-review pictures show typed notes narrower than a person gets: in `Rel5-p2-unread-end` the row name `employment` is cut to `employm…`.\n\nMake the helper use `StickyNote.defaultSize`, then go through the scenes that call it (`grep -n \"instance(of:\" Tests/CompositionTests/Gallery*.swift`). Fix the ones whose layout assumed another width: `GalleryArrows.swift` sizes stages and places shapes for notes 320 wide (`armSize`, `40 + 320 + 229`), and `relations-pills` in `GalleryRelations.swift` widens its note to 320 on purpose, which should stay.\n\nRender with `GALLERY_DIR=<a scratch folder> TEST_FILTER=<state or prefix> ./test.sh CompositionTests`, a filtered group at a time: the whole gallery takes minutes. After one build, `build/debug/CompositionTests/CompositionTests` can be run directly with the same variables, several filters at once.\n\nDone when every state that uses the helper renders without throwing, the changed pictures have been looked at and show what their captions say, and `./test.sh CompositionTests` passes. Do not land on main without the user's go-ahead.", "b […596 more chars]

[2026-12-26 20:05] STARTED SESSION:
{"initiation": "own_initiative", "title": "One warning ring around an arrow's pill, not two", "name": "arrow-pill-ring", "context": "fresh", "prompt": "When a curved relationship arrow has an issue, its validation ring draws two outlines around the pill in the line: a rounded outer one, and a square-cornered one inside it, tight against the pill. See it with `GALLERY_DIR=<a scratch folder> TEST_FILTER=\"Rel5-p2-unread-end\" ./test.sh CompositionTests` (always pass the filter).\n\nLikely cause, read from the code and not proven: an arrow's `indicatorPath` includes the box around its label, and `CGPath.grownOutward(by:isClosed:)` in `Sources/Canvas/Rendering/OutlineStandoff.swift` handles an open shape by taking the band stroked along the path, so the closed label box gets an edge on both sides. `docs/topics/arrows.md` (search `indicatorPath`) says the ring goes round the pill and its padding; `docs/topics/validation.md` (search `ring`) describes the ring.\n\nFirst check whether the inner outline is intended, in those docs, the tests and the history. If it is not, make the ring go round the pill once, for the red ring and the orange one, and for an arrow with words as well as one with a pill, keeping within the drawing budgets. Show the user before and after pictures.\n\nDone when the pictures show one outline around the pill, a test holds it, the topic text is updated if the rule changed, and the affected test targets pass. If it turns out to be intended, say so and change not […586 more chars]

[2026-12-26 20:05] WRAP-UP:
Both gallery states draw again, and their pictures match their captions. The scenes were out of date; the app was right in both. All 1,854 CompositionTests pass. It's committed on claude/agitated-dubinsky-0f6727, not on main.
Ask: Land the two gallery fixes on main?

[2026-12-26 20:06] ASSISTANT:
Both gallery states draw again, committed on `claude/agitated-dubinsky-0f6727` and not on main. In both cases the scene was out of date and the app was right, so I changed no app code.

- **`relations-pills`:** your suspect commit wasn't the cause. The scene relied on a type's rows widening its note to 320, which `d196a0e5` stopped on purpose. Its note stayed 200 wide, with room for one pill and `+5`; at a new note's 260 it is the same. The scene now widens the note to 320 itself, and its caption says so.
- **`Rel5-p2-unread-end`:** your suspect was right. The scene never made Acme private, because shapes used to start that way, and `91284937` flipped the default. It now makes Acme private, and the "isn’t public" warning is back.

I looked at both states in light and dark, and they show what their captions say. All of `./test.sh CompositionTests` passes (1,854 tests). The session record that a commit on main needs isn't written yet; I'd add it when landing.

I noticed two other things, left them alone, and put each on a card you can start:
- **Note size in the gallery:** the shared helper still makes typed notes 200 wide, so other gallery pictures show them narrower than the app's 260.
- **Double warning ring:** on the curved arrow in `Rel5-p2-unread-end`, the ring draws a second, square outline inside the first, around the pill. I haven't confirmed whether that's intended.

You can have me land this now or leave it on the branch.

Land the two gallery fixes on main?

[2026-12-26 20:29] USER:
Land it
