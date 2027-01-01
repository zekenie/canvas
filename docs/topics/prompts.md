# The Prompt kit

The Prompt kit (`Sources/Prompts`, product): a skill as something you see and change on a board, and prompts that try it.
The module and its parts, its plugins, what a board keeps of a skill, its files and a prompt, how a page's text is read, drawn and typed in, what the
rest of the app knows of them, and how it's tested.

Related: [kits](kits.md), [containers](containers.md), [titles](titles.md), [find](find.md), [detail panel](detail-panel.md),
[table of contents](table-of-contents.md), [queries](queries.md), [command line](command-line.md), [boards on disk](boards-on-disk.md)
([every topic](../../CLAUDE.md#map)).
In the guide: [the Prompt kit](../plugin-system.md#the-prompt-kit).

## Architecture

- **The module** is one product, in parts (`Package.swift`'s table): `Model` (the kinds' props, names and paths, a page's text, a skill's files, what one
  part tells or asks another, an edit to a skill), `Look` (what the kinds' cards share), `Page` (a file's card), `Folder` (where skills are saved),
  `Pull` (lines a formula puts in a page), `Prompt` (a prompt's card: its thread, its box, and what it sends), `Run` (running it and keeping its
  answers), `Container` (the skill) and `Full` (what of them fills the window).
- **Four plugins** (`PromptsPlugins.swift`), which only list what the parts give.
  `PromptKitPlugin` joins the kit (`PromptKit`, File ▸ Kits ▸ Prompt, `prompt-kit`): the three kinds with their looks, and the Skill (L) and Prompt (M)
  tools, which go with the kit; a skill on a board stays drawn with it off.
  The kinds are registered there because a tool is given to its kind's own registrar.
  `PromptsPlugin` is in no kit, so what it does holds with the kit off, and is an `OutwardPlugin`: it's made with the folders skills are saved in.
  `PromptFindPlugin` finds words in files and answers; a prompt's own words are mention text, which Mentions' Find reads.
  `PromptAgentsPlugin` declares the query words that say how a prompt stands ([below](#the-rest-of-the-app)).
- **A skill** (`skill`) is a region that holds its files, as a frame holds shapes, pressed hollow.
  Unlike a frame's, its files are deleted with it (`skillRules`).
- **A file** (`skill-file`) has no tool: it's placed without one (`placedWithoutTool`), so `canvas draw` makes one and no toolbar button does.
  Its path is its title, and the main page is the file at `SKILL.md`: there's no flag that could disagree.
  A file that isn't a page is a `FileAsset`, its bytes on the board up to 256 KB and only their hash past that.
- **A prompt** (`prompt-card`) is a thread: `turns`, each what the person said and what was in its blanks (`PromptTurn`), then the reply being written
  (`text` and `blanks`), and the words over a turn that's changed and not yet asked (`edit`). It keeps its models and its effort too.
  What was answered isn't on the card: the file keeps it by the turn's id (`KeptAnswers`), so no answer that comes is a step of undo.
  What the person wrote over an answer is (`PromptTurn.edited`: which of the turn's runs, and all of its words): it's theirs, so it goes with the card,
  in a copy, a paste and Undo ([An answer typed in](#an-answer-typed-in)).
  `PromptValue` keeps a card's name beside its id, so a row can say what was in it once the card is deleted.
- **Where a skill is saved** is a `SkillTie`: the place, and the skill it was made for.
  The core renames what a copy names in itself only where a type is `ShapeNaming`; the tie's `owner` isn't, so a copy's tie names the skill it's of and
  `ShapeRecord.tie` says it's saved nowhere.

### Text

- **`PageText`** reads a page's source once: a paragraph a line, headings with GitHub's anchors, links to files, `{{blanks}}` and the lines Claude Code
  would run, every range UTF-16 of the source.
- **`FrontMatter`** reads the part of YAML that skills use, and says where it can't.
  `setting(_:to:in:)` writes one field and leaves every other byte; one that can't be read is never written.
- **A pull's marker** is `<!--pull:<id>-->` in the text.
  `PulledText` writes a page out without markers: alone on a line, a marker takes its line with it, so a pull that finds nothing leaves no gap.
- **A marker is nobody's to read**, a person's, VoiceOver's or an agent's: whatever shows a page's words, or says them, asks `ShownPulls`
  (`editor.shownPulls`, or `PageReading.shown(on:)` for a page being laid out), kept by the `PromptBoard` as pulls are answered.
  It has each pull as the page shows it: its lines, the last ones of a note that's gone, `{{name}}` for one with nothing to say, and "reading…" until
  it's answered.
  `written(_:of:)` is a page's text so, `said(_:of:)` words out of one of its lines (a heading's, a field's), where a marker is in a sentence whatever is
  round it.
  Both are a `WrittenPulls`, which knows where the words are and maps a place in what's shown back to the source, so what's found or typed over the words
  is the page's.
  `PromptSaid.words` says that what a page's pulls say changed, which no commit does: the full page's headings, the panel, Find and queries read again by it.
  What a folder and Claude are given is `PulledLines` through `GuardedPulls`, which has nothing for a pull with no words.
- **What's kept of a heading** is its own words (`Heading.typed`), its pulls left out, since a note's words change with nothing to rename after them:
  its anchor, a link's label (the file's name alone for a heading that's only a pull, whose anchor is `pulled`) and the file moved lines are put in.
  A pull written into `name:` is the note's words from then on (`SkillKeeper`), as the folder and the tab are called by them.
- **`CardWords`** is what any shape says, for a prompt's row, an `@` card and a note pulled into a page: `editor.cardWords(of:)`.
  A text card is its words and a `name: value` line for each value, a file its text with its pulls written out, a prompt its latest answer, a frame each
  shape in it in reading order under its title, a reference what its original says, and anything else what ⌘F would find in it.
  Its title is apart from its text, `titled` puts them together, and what can't be said says why (`Refusal`).
- **A reference** is followed through Topology (`CanvasEditor.standing(of:)`: what it names, and what it stands for now), on any board, with no edge to
  References.
  One for a row says the row's name, one whose answer is several shapes says each under its title, and a row or an `@` calls it as its original is called.
  It is gone when its original is, and has no words when it stands for nothing: empty, not public, or a query with no answer yet.
  A query's answer lands with no commit, so what reads one keeps what it stood for and reads again when that changed (`standsAsRead`).
  A page's pulls hear the answer from Topology instead (below).
- **A card with nothing but white space** and no title keeps a prompt from being sent, as one that can't be said does (`sentWords(of:)`): an empty note, a
  frame of nothing, an arrow.
  An empty note is still dragged into a row, to be typed in, and `cardWords` still gives it to what turns a note into a file.
- **`SkillContents`** is a skill's files in the order they're read, and **`SkillSnapshot`** what its folder would hold; two files at one path (capitals
  aside, as on the Mac's disk) are one place, the first's.

### Edits to a skill

- **`SkillEdits`** are functions of a transaction, so what asks names the step, and one Undo takes all of it back: `addFile`, `turnIntoFile` (a card
  becomes a file and is the same shape, so what's joined to it stays), `turnIntoNote` (a new shape,
  titled with the file's name without its ending: links to the file say it's missing), `renameFile`,
  `removeFile`, `append(_:toPage:)` and `keepAsText` (a pull's lines typed in its marker's place).
  A path that's taken gets the next number, capitals aside, and `SKILL.md` is never renamed, taken out or made twice.
  `turnIntoFile` puts the card in the skill before it changes its kind, so a locked skill leaves it the card it was.
  A note's words and an answer are taken into a page through these with a space where they'd run a command (`CommandGuard.defused`):
  text from the board never runs, and nothing of it is left out.
  What comes from a pull or goes to a note has its lines ended as the text it goes in has.
  `freeSpot` says where a new file's card or note goes: beside the one it's from (`SkillSpace.across`, the room its arrow turns in, as in a skill
  opened from its folder), or lower where anything the skill holds is there, a note or a frame too (`SkillSpace.gap`); the skill grows to it
  (`grow(_:toHoldCard:)`).
  Under a card there's as much clear however the skill grew, for a card put in it or for one typed longer, and between it and the next one
  below: one gap under every card that grows, a page's and a prompt's (`SkillSpace.gap`, which `PromptStyle.roomKeptBelow` is), and under the skill
  itself as it grows (`ContentSpacing.below`), so no name's pill lies on a border at 50% and up.
  Each leaves every other byte of the text as it was, and renaming doesn't rewrite the links to a file.
- **`FileAsset(bytes:mode:holding:)`** and `SkillFile(bytes:at:mode:holding:)` make a file from bytes, and `FileAsset.hash(of:)` is the one hash a
  board and a folder are compared by.
- **`SkillLinks`** is which files name which, read from the text of the pages by path alone, and which no page names, followed from `SKILL.md`: two
  pages that name only each other aren't linked, and a script is never said not to be.

### The skill on its board

- `Container/SkillKeeper.swift` follows each commit and writes what follows from it in the same step (`undoHistory.finishing`), never for an undo or redo.
  It reads the whole file, as a skill changes on boards that aren't shown (`changes.elsewhere`): what it writes there goes through the open step's own
  transaction (`update(_:on:)`), since a transaction on another board would end the step.
  A step that was an agent's stays an agent's.
  It puts `SKILL.md` in a skill as it's placed, or as an agent draws one, keeps the tab's title and the front
  matter's `name:` one (whichever changed last wins), numbers a copy of a skill (a second file of a path is `PageLinks`'),
  turns a file that left a skill back into a note (a note that comes into one stays a note),
  and takes a prompt's older try arrow away when another is joined to it.
- A plugin's skill (`origin`, the folder it was opened from) is only read: `readOnlyShapes(mayBeDeleted: true)`, so it's still taken off the board.
  It has a lock in its tab and Make a Copy on its foot and in its menu; a copy made any way has no `origin`.
- What may be in a skill is `SkillRules.swift`: an admission (files, text cards and references to them; `SKILL.md` leaves no skill),
  `keepsOnDelete`, a drop target that refuses what it won't take (which goes back and shakes), and a fit that makes a double-click's note a file.
- A double-click on a skill with no room for a note makes a file in it all the same, and no arrow is drawn by hand between two files.
- Return or Tab after a new skill's name goes on to its description, and after a new file's name into its page.
- A skill's foot (`SkillFoot.swift`) is its folder's notice (`promptBoard.notice`, which `FolderService` says of every skill but a plugin's),
  or that it's a plugin's with Make a Copy, and Try It at the far end once the skill has a name to be tried by.
  While a first name is being typed it hasn't: Try It comes once, with the name in `SKILL.md`.
  The dot on its edge, let go on the board, does what Try It does, there: both leave the prompt being typed in.
- A new skill is just bigger than its empty `SKILL.md` and grows with it; `SkillSpace.top` keeps a file's pill clear of the tab and the token count.
- The token count (`SkillTokens.swift`) is drawn over the top edge in view points, unless the tab reaches it; it is a decoration part.
  A double-click on the tab names the skill, as one on any title does ([titles](titles.md)).
  It counts as a run reads: pulls written out, `SKILL.md` without its front matter, and of the other pages only those a page names.
  Its card closes with one Escape, wherever the keys are on the skill, and with the selection.
- A skill's parts are its files too, each a press away, in reading order before the foot's buttons.
- Opening a folder (`SkillOpening.swift`) is here: `/skill`, a folder dropped from the Finder, and `SkillKeeping.open`.
  A dropped file whose bytes the board wouldn't hold is left out, and named by the pointer as the rest is taken: a page over 1 MB, anything else over
  256 KB, or past the 2 MB a skill's board keeps of those, a dropped folder's files among them.
  What a drag was read as is kept for that drag alone (`editor.fileDrag`).
  A card of a file the board holds no bytes of says `Not on the board` where its skill has no folder, or one found not to have it (`SavedSkill.lacked`).
  That's worked out from the record and its skill as it's asked (`PromptBoard.notice(of:)`), never kept: so it's said of a copy, after a reopening and
  once a folder is let go, and not where an Undo put the card back. Nothing reads the disk for it.
  `/skill` ends with Open Folder…, a panel (`SkillSaving.chooseToOpen`), for a skill in none of the places listed.
  With no point given it lands clear of what's on the board, where a new shape goes, once it's laid out and its size is known, and is shown whole.
  `SKILL.md` is a full card; every other file is one line (`SkillFile.fold`, `FileFold.line`: `SkillSpace.line`), in a column beside it, twenty to a column,
  in the order `SKILL.md` and then the pages it names name them, the rest after by path.
  A line opens to its headings (`.opened`, `PageHooks.fold`) by its disclosure, Return, or a click on its name once selected; no arrow leaves a line.
  A file made on the board is a full card (`.card`, the default), and so is every file of a plugin's skill: only read, it couldn't open a line.
- The corner's token count is all its files together, amber only where `SKILL.md` alone is over what Claude Code asks; its delete says how many files go.
- With the kit off a skill keeps every rule and loses Try It, `/skill`, the file drop and the double-click.

### A prompt's skill and its rows

- **The skills a prompt tries** are its arrows, one from each skill or pill for one (`SkillTry`, the `skill-try` channel: from a skill's right edge
  to a prompt's left), and the prompt keeps nothing of which they are.
  `editor.joinedSkills(of:)` reads them by Topology, through a reference to a skill on another board too, top to bottom by where each arrow starts;
  `skills(triedBy:)` is their ids.
  `Transaction.join(_:to:by:)` adds one beside those there; a second arrow from the same one goes (`SkillKeeper`).
- **Their arrows** come into the card one under another, the first `ThreadStyle.arrowDepth` under its top and each next `PromptStyle.arrowStep` lower, in the
  skills' order, so they never cross: the card's geometry says where (`ShapeGeometry.entriesFrom`, by the shape at the other end), as of the
  commit before (`PromptState.followArrivals`, read once Topology has the commit).
  A skill is met level at the middle of a side, where its dot is.
- **Joining** is the dot, Try It with a prompt and skills selected, a skill or pill dropped on the card ("Add Skill", the row saying so while it's there),
  `/name` typed first in the words, and the skill row's list (`PromptPicking.skillItems`): this board's skills, then each other board's under its name,
  a tick on those joined, with their listing's tokens, and Claude picks.
  A skill's name before the words is in the card's own letters, tinted, typed and at rest alike and in a turn that was sent (`PromptWords.command`):
  only while it's one of the card's skills. It and a `{{name}}` are never checked for spelling (`TextHighlight.isName`).
  Its tint reaches `PromptStyle.nameRoom` past it at both ends, at the start into the card's margin: the editor's frame is that much wider than the words.
  One of another board comes as a pill beside the card, its arrow made from a skill put down and taken up again in the step (`join(_:to:)`), since a
  connector only joins what's on the board.
- **Claude picks** (`PromptCard.picks`, on by itself with two or more) is whether the model is offered them or given each.
- **`PromptCard.names`** are the `{{names}}` its words have, a row each, and a card goes in with `Transaction.put(_:called:in:at:)`: in the row named,
  else the first empty one, else as an `@` after the words. Never the prompt itself, nor twice in a row.
  Braces in code, a backtick span or a fenced block, are only characters (`PageText.blanks`), here as on a page.
  A prompt placed beside one that tries skills tries them too, however it was asked for (⇧↩, the Insert menu).
- **Where another goes** (`PromptPlacing`): skills on the left with their prompts in a column, so no arrow of a skill runs through a card.
  Beside a prompt it stays to the right only where none is crossed, or lain over; else it's under that one, left sides in line.
  Try It puts it right of the skill, level with it, and that taken, or on an arrow's way, under the topmost prompt there; Continue on New Card, under the card.
  Under a card it's below whatever is in the way, with the room `clearSpot` keeps; where that's `PromptStyle.placedWithin` away, at the nearest clear place.
  An arrow is worked out before there is one, by making it on a board of its two ends (`PromptPlacing.line(from:to:)`); one that tries no skill goes where any
  shape would.
  The shipped tests ("Where another prompt goes") measure each arrow's line against each card.
- **Cards carried over a prompt** that would take them are raised small by the pointer (`CarriedCards`), and the row they'd go in says so.
  The row's ring and tint are the canvas's one (`editor.hintedPart`), as wide on screen at any zoom, so the card changes only its words (`landing(on:among:)`).
  Small is a share of the card they're over as it shows (`PromptStyle.carriedShare`), their longer side, so most of it is read however far out.
  So are notes carried over a page's words, lower, under what the pointer says.

### A prompt's thread and what it sends

- **`PromptMetrics`** says where everything on a prompt is, turned to its thread or to what's sent: the card is drawn, pressed, lit under a drag and
  measured from it.
  It's the thread (`Thread`), a rule, the box with its rows, one line of settings (the skill, then the model and its effort) and the foot.
  Its parts in `ShapeGeometry` are its answers, which a line can leave from, and its rows, none connectable, so a dragged card lights the row it would
  go in (`PromptDrop`).
- **A turn** (`LaidTurn`) is a band of what you said, then what came of it: each skill it was offered or loaded
  and each file it read (a row each), the answer in the
  mono font, and one line of how it stands with one thing to do about it.
  It's laid out again only when its `Source` differs (`PromptState.turn`), so a word that comes costs the last turn and not the talk.
  A blank is its card's pill in the sentence once it's asked, the capsule its row has (`MentionSurface.capsule`);
  with several cards in it the words keep their `{{name}}`, as each run had its own.
  **A turn that was asked says what was sent, always** (`PromptTurn.heard`: each card it held, the name it went by, a note's words as they went):
  the card, the full page, Copy Turn, Keep Thread as Note, Find and queries read that, and no board.
  Only the reply in the box and a turn being changed read the board as it is.
  A skill that's loaded by itself and that the turn before had isn't said to be loaded again: a change to it is said by itself, on a `changed` line.
  Where Claude picks, or `/name` asks for one (`FileRead.forced`), every turn says how it stands.
  A skill offered and not read is dim; one hidden by another of its name says so (`hidden`, amber).
  Skills are said as the request goes, before anything comes back, and one that never got through (busy, offline) says none.
  The files a prompt lights are those its card's rows say were given: of the last turn on the side shown, or of the turn the keys are on.
- **Only the foot moves**: the card grows downward from its frame's corner, and nothing over what changed does.
- **A card has one name on a prompt**, its headline (a pull request's title) or else its name, `MentionAppearance.promptName`: a row, a pill in the words
  (`PromptFront.style` is `.headline`), a folded line, a run's line, what's measured, Find and VoiceOver. The words still store the label.
- **What's under a card goes down as it grows** (`PromptRoom`), its title's pill clear of the foot (`PromptStyle.roomKeptBelow`): typing makes its room
  in the core (`Transaction.makeRoom`), and what makes the card taller with nothing written is measured as its layout changes and made room for here.
  What the person did to it (turned it over, opened a fold, a turn or the other side) has its room at once, in the press's step or one of its own
  ("Turn Over"), and Undo of that step puts how the card was looked at back too (`UndoParticipant`; a look that made no room is no step's, and
  Undo of an earlier step leaves it be).
  A run's turn, the side it shows and its first room are one step ("Run", "Reply").
  What comes by itself (an answer's words, a line that says what changed) has it four times a second at most (`ThreadStyle.roomWait`), in the step it
  follows from (`undoHistory.follow`): the run's for an answer, the change's that brought a line. Where that isn't the newest it's a step of its own
  ("Make Room"), which more of it goes on with, so undoing something done since never takes room back. Under words being typed or a run of nudges
  it goes beneath their step, and waits where it would move what's in it; once that step has closed it still goes under it, into the run's
  (`follow(_:beneath:)`), so the first Undo takes back what was typed. Never while there's something to redo.
  What came while another board was shown has it as its own is shown again.
  **What a person opens and closes gives back what it took**: a card turned over and back, a fold, a turn or the other side opened and closed,
  leaves what's below where it was, in the press's step ("Close"), in any order, whatever came meanwhile
  (`Transaction.turnedInPlace`, [containers](containers.md): giving room back; its record is the file's).
  **What a person types in an answer is given back as far as leaving it makes the card shorter**: a turn before it that was kept open so that the words
  don't move folds then, and what the typing pushed goes back up by as much, in the typing's step (`PromptRoom.include`, `leave`; on its page,
  where the turn folds as it's typed, the same). A sent turn opened by its words, and left as it was, gives back its rows' room as the card is let go,
  in the step that took it, which is then none.
  With nothing of a card open any more, all it had pushed that it's shorter than goes back, words typed and taken out again too.
  **What comes by itself pulls nothing up**: an answer shorter than the one it takes the place of, a line that's gone. The room stands, and what the
  card grows by back into it moves nothing: a run again (`Height.spare`, which goes back and forth with each step's looks).
  Which are open is a session's, so a file opens with all of them closed and gives back then what they had taken as it was left, in no step
  (`giveBackLeft`).
  What's put in that room meanwhile takes it: the card grows back only as far as there.
  A card put down under another, or beside a skill, goes where it's as clear of all that's there (`clearSpot`).
  Past `ThreadStyle.mostLines` the oldest turns are a line each, and past `mostFolds` of those one line for the rest; the last turn is never folded.
  A turn is laid out again only when it changed, its folded line is made once, and only the turns in view are drawn.
  Which are open is a session's (`ThreadLook`). A card never scrolls.
- **A line to the card** meets it `ThreadStyle.arrowDepth` under its top, not at its middle (`ShapeGeometry.entries`), so an answer that comes moves no
  arrow; one out of an answer leaves from that answer (`PartFrame.isConnectable`, `joinsAnything(_:sides:atParts:)`).
- **Its one button** is `PromptState.press(of:)`, in this order: the turn that's typed in is asked from there; else what's written in the box is run, or
  replied; else the first turn whose words were changed is asked; else the last turn is asked again, or retried where it failed.
  The count beside it is of what that press would send.
  A retry where some runs of the turn worked asks only those that failed, where they stand (`PromptPress.places`): the same turn, on each one's
  model, with the message as it went, and nothing of the card written.
  Every way of asking a turn narrows to the opened thread the same way.
  Once the last answer is from before a change, it asks from the first turn that is, and pointing at it or the keys on it light that turn (`RunSpot`,
  `PromptState.lit`).
  While Before shows it asks the turn where the two part.
  What it says is by the press's `Kind`, never by the running alone: one of several runs that's over is asked again beside the rest.
- **A turn's words are typed in where they are** (`PromptSurface.turn`), by a press on them, Return with the keys on it, or Edit.
  They're kept in `edits`, one for each turn that was changed, and the turn as it was said, so Escape takes them back and clicking away keeps them;
  asked, they're a turn with an id of its own and what followed goes to Before, in the press's step.
  A reply leaves them as they are. So nothing that runs ever writes over an answer, and Undo has the old talk back with its answers.
  `PromptState.opening` says which place an editing session is for, until it ends.
- **What's changed since** (`PromptSince`) is worked out from what each run was sent (its message, skill, files read and carried) against the file
  as it is: nothing of it is stored and no dates are read, so it can't disagree with a page, and undoing an edit takes it back.
  An answer that's old says "from before your change" in place of how it finished.
  So is every turn after an answer the person wrote over since: each run says which edits it was sent (`PromptAnswer.went`, each turn's by its id), held
  against the edits there are now (`PromptSince.isOld`), so putting one back has the turns after it as they were.
  After a turn, each file of the skill that was other words for the next, or is now, is a `changed` line (+ and −), and so is each card the turn held
  that says something else now (`changed tone`, against the words or the pill as that turn held it); pressed, a page's new lines are marked
  (`PromptBoard.say(newLines:)`), and the view goes to the page or the card only where it's out of sight or too small to read: not picked, which
  would take the marks off.
  How much changed is said one way everywhere (`PromptChange.counts`: a count for what was put in and one for what was taken out, each only where
  there is some), and the change keeps the lines themselves (`shown`), a full page's to show.
  A card is taller by those lines, so `PromptState.since` is worked out again in the change that could move them, and kept (`sinces`) until then.
  It writes out only the files a run was sent: it's asked on every keystroke typed in a skill that was tried.
  What's no longer kept of a run (past `trim`) says nothing.
- **Before and Now** (`PromptCard.before`, a `PromptBranch`: how many turns the two share, and what followed).
  `PromptCard.ask(_:after:onBefore:kept:)` is the one place a press parts them: what the new turn takes the place of is Before, but a side with no good
  answer never pushes out one that has one, so a failed or stopped run costs nothing.
  `sided(_:)` is the card with the side that's looked at as its `turns` (`ThreadLook.showsBefore`, a session's): the card, the press, what's sent and
  the turn's commands read that, so a reply to Before goes on from it and makes it Now.
  `everyTurn` is both, what answers are kept and found by.
  Before | Now stands over the turn where they part, which is never folded away, and neither is a turn asked anew: neither has a fold to press.
  It changes the side alone: an opened thread is open on the other side too, found by its cards and model, and only where that side has none is it the list.
  ↑ in the empty box brings what was said next last time (`PromptState.saidNext`).
- **A turn that's opened** to be asked anew shows as it would be asked, its rows under it (`PromptState.opened`), and stays so once it isn't typed in
  while its card is the one selected, or a drag is under way: its rows are pressed, reached with Tab and let go on as the reply's are.
  Escape folds it, and so does leaving the card or writing a reply; one that was changed stays as it is, folded or not.
- **One turn's commands** (`TurnCommands.swift`) are of the turn the keys are on (`editor.focusedPart`) or the menu was opened over
  (`CommandSubject.turn`): Run Again, Edit, Revert to Original (there only where an answer of it was written over, and what came is kept),
  Continue on New Card (⇧⏎), Delete from Here, and ⌘C for its words.
  Delete from Here takes the turn and what followed on the side that's looked at, and the other side stays:
  Now's first own turn gives way to what was before it. Where the turn being answered is among them, its run is stopped.
  Over a turn the menu is what the turn can do and nothing of the card's (`contextMenu(_:overPart:)`): what asks it again first, then what's kept of its
  answer (`TurnKeepMenuGroup`), then what takes it away (`TurnDeleteMenuGroup`). The card's own opens off its turns, and on its back.
  Continue on New Card puts the talk up to that half of the turn on a card under this one, on the same skill, in one step: the turns keep their ids,
  and so their answers.
  Each half of a turn is a `ShapePart` with `isStretch`: lit whole and ringed inside, being as wide as the card.
- **The words** are a mention text, `PromptEditor` laid over their box alone, so the rows stay under it to be pressed.
  Escape ends the typing, here as everywhere: the text view answers it, since the canvas's own Cancel leaves editing as it is.
  A press on the words being written, a new card's ask box or the reply box, puts the caret there at once, on a card that isn't selected too
  (`WordsFace`): what's typed next is words, not tools. The card is selected and dragged by its other parts, and a drag from the words moves it too.
  Words the keys opened from a part of the card (a turn, an answer) give the keys back to that part as they're left (`PromptState.goBack`), and ⇧Tab
  from the row that Tab left words for goes back into those words (`walkedOutOf`), whichever turn's blanks stand between.
  ⌘. in the words, or in an answer's, stops a run and leaves both (`PromptState.stop`): the canvas's Cancel would end the typing and the selection.
  One of several runs, opened, is a level: the keys go to the line that goes back, and Escape goes back to them all, onto the row it was opened from,
  before it lets the card go (`allPromptRuns`, joined to Escape).
  A `{{name}}` typed over between its braces is one renamed, and keeps its cards; one taken out with its braces isn't.
  The row of the blank the caret is in is lit.
  `{{` there lists the other blanks' names, then the notes by name and first words (`NoteChoices`, as a page's does; nothing new is made from it);
  they're read once as the name is begun, there, in a page and in a row's own list, so a letter costs the names and never the file;
  a pick closes the braces and puts the note in the row.
  A name just closed that two notes are as near by keeps the list open with those two, and the pick keeps the name as it was typed.
  ⌘↩ runs from the editor; leaving it never does (`commitsOnLeaving` false), and ⌘↩ with no words stays in them.
  On the canvas ⌘↩ is one shortcut with the core's New (kind) Inside: a prompt or a skill selected runs, in an [inbox](inboxes.md) too.
- **A row** opens a list of cards (`PromptPickView`, `@`'s candidates) or a menu; each pick is a step.
  `@` on an empty row of cards opens its list. A card with a detail of its own (a pull request's title) is called by it in the row and found by it.
  The list is one panel, its field over its rows (`CaretListPane`), under the whole of its row and as wide as the card is shown (260 points at the least),
  and the row is lit while it's open (`PromptPicks.open`).
  A skill joined has a tick (`CaretListItem.isTicked`), and one that isn't has the room for it.
  Nothing that doesn't match what's typed is lit, `Claude picks` among them, so Return picks only a match.
  `PromptFront.says` is what a row says, for the card, its panel and VoiceOver.
- **How skills are given** (`PromptRequest.Skills`, the same on both sign-ins; the app does it, and Claude Code's own skills stay off): offered,
  each one's name and description go in the system prompt with how to load one, and its `SKILL.md` is a file under `name/`; a read of it is what
  `loaded` means (`PromptRunner.loadSkill`), and a turn after replays it.
  Not offered (one skill, or Claude picks off), each is sent whole in the system prompt.
  `/name` first in a turn puts that one before the turn's words.
  Of two of one name only the upper is offered. With several, other files are named `name/path`.
- **What's sent** is `editor.promptRequest(of:at:catalog:method:)`, pure, the one place that says what a model gets; `at` is the turn asked anew.
  Each run is the skills' system prompt, pulls written out by `GuardedPulls`, the turns
  before it (`earlier`), and the words asked now (`message`); `files` are the folders' other files, linked or not.
  A turn before goes as it was said (`PromptAnswer.message`, the text it was sent), with what was answered, as the person has it where they wrote over it;
  the files read for it go again as they are now,
  and the skill is the one there is now.
  A file read is its skill's (`FileRead.home`): it goes only while that skill is joined, found by the file it was, else at its path in the same skill,
  and one that's gone goes as it was read. What's old is worked out by the same rule, so what's carried from the record never counts as changed.
  Several runs of a turn each go on by themselves (`PromptAnswer.from` is which), and one picked is replied to alone.
  The others are passed over for that turn (`PromptAnswer.passed`, no words, `from` their own place), so a reply to all still goes to each, and among
  them one that went on says how many turns it has (`ThreadRuns`).
  A message is the words with each blank and `@` card in: a card of one line in the sentence, any other apart under its title.
  A note is its words alone, never its title (`NoteNames.swift`, `rowNotes`): in the sentence its lines run together, and on a line of their own
  they're kept (`NamedNote.standing`). A frame of notes is a run each; a note with no words refuses as a card with no text does.
  The app adds no words of its own to these.
  A script, and a file that isn't text or isn't held, is listed with a refusal in place of its words.
- **The card's back is what's sent** (`PromptSent`, `SentSide`): a row for each part, in order, with its tokens, opened to its first lines, and
  the files it may read after them. It's there before anything ran, and is turned to by the count, Turn Over and O; nothing else turns the card.
  A full page has the parts whole (`PromptSent.words(of:method:width:)`).
  A file it may read says how many of the board's cards its pulled lines come from ("with 3 notes from the board").
  Runs go on each from their own answer, so a turn before is listed for every way it goes, what they share once, and what only some are sent says
  whose it is, by card or model, as a row of runs does.
  The turns are lined up by which they are (`Exchange.turn`): a thread passed over for some has fewer than another.
- **Run** says how many runs only when they can be sent, and signed out, the foot says so with Settings… where Run stood (`CardNotice.isSignedOut`).
- **`PromptState`** is the `PromptSending` the runner asks: it keeps the models last listed, by way of the sign-in there is now, and which rows Run
  found empty.
  `pressed(_:)` and `request(of:at:)` read the file afresh each time, so what's sent is what's there.
  `front(of:)` is what the card draws, kept until something it was read from changes: a card's words or name, one mentioned in them, a file of the
  skill, what a container holds, an answer, a pull's lines.
  A picture and a rehearsal (`editor.answersAtOnce`) never ask who's signed in.
  `show(_:of:)` puts the keys on the first thing in the way; a card of the words that can't be sent is named in a caption under the prompt.
  A run is refused past nine tenths of a model's input, Claude Code's own words counted where that's the sign-in.
- **The files read for the turns before** go with a run again, and are kept with its answer (`PromptAnswer.carried`), to be compared later.
- **From another file** a prompt comes without what was answered, so in the paste's own step it goes back to what was first asked, ready to run
  (`startStrangers`, `PromptCard.startOver`); a copy in the file has the same turns, and so the same answers, until either goes on.
  An answer the person wrote over comes with its card: the turns stay as far as each has one, counted from the first, and the question after those is
  in the box (never a turn with no answer; of a turn's several runs, those written over are what stays).
  It says "edited" and nothing of a run, as there was none here, and has nothing to go back to.
  One of several there is called by its place ("Answer 2"), as nothing says what it was, and one asked again alone leaves the others in theirs.
- **The models and effort** of a prompt are `PromptSettings`, a layout input, since the effort row comes and goes with them.
  A prompt naming none runs on the app's default.
  One placed by hand takes the last picked in the file, kept as view values on this Mac, never in the file.

### Running a prompt

- **`PromptRunner`** (`Run`) is one editor's `PromptRunning`: it takes `PromptRequest`'s runs as they are at the press, asks the model who is signed in,
  and streams each; `RunLine`, one for the app, says how many are before one that waits (`ModelTurns.runs` lets four go).
  What the model says is heard on the main actor from the start, so nothing said on the way keeps the runner past its editor.
- A press takes what's in the box as a turn (`PromptPress`), in one step named for its button; the runs go on whatever is undone, edited or shown after.
- A run under way of either side of the talk is the prompt's (`PromptStanding`): its button, the sidebar and `:running` say so, on Now too,
  and no press asks anything until it's over but one of several runs that's done.
  An answer that runs has its own Stop by how it stands, and under several rows there's Stop All: there the button waits, greyed.
  Where what shows has neither (the other side of the talk, the back) the button is Stop, and stops all of it; the panel's follows the card's.
  A full page has both sides and every run's Stop, so its button only waits.
  A run turns its card to the front and to the side it's on, so the button never turns to Stop under the hand that ran it;
  a run's own Stop does come there, and neither a double click's second click (`CardPress.once()`) nor a held Return or Space presses it.
  A press that takes another's place stops what it doesn't carry on (`PromptRunner.replace`), so nothing runs that Stop can't reach.
- What's under way is said on the `PromptBoard` (`TurnRuns`); what comes is written to `prompt-answers` every few seconds and at each run's end, never
  a word at a time, and a run that's stopped is written as stopped with what came.
  Written while something is typed it goes into the typing's step (`editor.keepByItself`), as a note's lines do: a commit of its own would end it.
- Stop, the run's turn leaving its card however it goes (Delete from Here, Undo, the card deleted), the editor going (the board closed) and the app
  quitting stop a run; showing another board doesn't. Redo brings an undone turn back stopped, with what had come and Run Again.
  Only a busy service is asked again, inside `LanguageModel.stream`.
- **A board made by hand holds any number** (a width, `PromptBranch.from`, a file's size or mode): each is bounded where it's counted from
  (`PromptBranch.parting(among:)`), and a mode written is a file's permissions and no more.
  A row's name gives way to what's wrong with its card, and the row's label with it (`CardPiece.fitted`).
- **What names a prompt gets** its last turn's first answer that finished, else one cut off, else the same of the turn before, else of what's Before
  (`KeptAnswers.latest`), so a run that was stopped changes nothing that uses it. One the person wrote over counts as finished, however it ended.
- **Each text is kept once** (`KeptAnswers.texts`, by a hash), however many turns were sent it, and goes with the last turn that names it.
  `trim` keeps one prompt's to about a megabyte, dropping what the oldest turns read first.
- **What a run was sent is kept with it**: the words (`PromptAnswer.message`), what filled its blanks, and each file's text as it was read
  (`FileRead.text`), the skill among them (`FileRead.skill`), to be compared with what would be sent now.
- **Turning over** is `raisesShapes` squashing the card and changing sides half way (`CardTurning.swift`), at once with Reduce Motion.
- **Keeping** (`Keeping.swift`): the dot on a prompt's right, level with an answer, joins anything: the last answer's always shows (`showsAtRest`), another's
  where the pointer is,
  and the words are copied once, in `ConnectionMade`, as an arrow from an
  answered prompt is drawn to a text card (added at its end, after a blank line), a page (at the file's end)
  or a prompt (`tx.put`). The words are those of the answer it was drawn from.
  A prompt is sent the latest answer from the last turn's dot, whatever that comes to say; from an earlier one the row keeps which
  (`PromptValue.turn` and `run`), and with no row for it the words get an `{{answer}}` blank, as a mention can't say which.
  Where the words can't go the arrow is taken back.
  Keep as Note is a connect making (`ConnectMaking`, `isMadeAtOnce`), so a drag let go on the board and the menu make the same note.
  ⌘L's list has it too, found by its own words (`keep`).
- **Keep Thread as Note** keeps every turn of the side that's looked at (`PromptRunner.thread`): yours quoted with `> ` as the card shows it (an
  opened thread's cards in its blanks), then its answer as it is, a blank line between, the arrow from the last answer.
  ⌥ held where a drag is let go does the same into whatever it lands on, and the caption says which, drawn again as ⌥ goes down or up.
  A command says which itself (`keepingThread`), so ⌥ has no say there.
  A note keeps the pills of your turns, but says the name of a card that's called something else now; a page gets what they say, by a prompt's name.
  The drag says what it will do while the session under way is still moving that arrow (`Session.touching`).
- Copy Answer and Copy Turn go through the editor's pasteboard (`editor.pasteboard`, which Clipboard lends), and aren't offered without one.

### An answer typed in

- **An answer is typed in where it is**, with no mode: `AnswerEditor`, a page's own editor (`PageEditorView`) over an `AnswerSurface`, the answer's
  source its text, on the card's own `PageSheet`, so no word moves as it's opened.
  A press in the words puts the caret there, a double-click takes the word, and Return with the keys on Claude's half of the turn types from the end.
  The card leaves the part that's typed in undrawn (`AnswerEditor.isOver`); of a folded answer it's one part at a time, as on a page.
  Escape, Tab and ⇧Tab leave it with the keys on that half; ⌘⏎ is the card's button.
  An answer's words are set in the mono font (`PageLine.isMono`), read or typed in, and nothing in them is a page's: front matter, a pull's marker, a link
  and `@` are their source (`PageSurface.isPage`).
- **What's typed is `PromptTurn.edited`**, on the card, over what came, which stays as it came in `prompt-answers`: one place puts the one over the other
  (`PromptTurn.edited(over:)`), and everything that reads an answer reads it there, by its turn (`kept[turn]`, `file.answers(to: turn)`, `promptRuns(of:on:)`).
  By a turn's id alone the file says what came: only what writes answers, and Revert, reads that.
- **A typing is one step, "Edit Answer"**, until it's left; `finishing` settles it: left with nothing but white space it says what came again, or, with
  none of that in the file, what it said before; typed back to what came it's no edit. Either leaves no step.
  An empty one is never read as empty while it's typed (`EditedAnswer.isBlank`).
  What's under the card moves in that step too (`PromptRoom.include`, inside the write): the typing lays the card out before it's written, so the write alone
  would find nothing grown, and the room would come after it, as a step of its own that one Undo would take back without the words.
  Not while a run of the card comes in, or what one brought waits for its room: that room goes to the run's step, under the typing's, and in the
  typing's, Undo would leave the card's answer over what's below.
- **How it stands says "edited"** (`PromptRun.Word.edited`), in its line, its row among several, its folded line and its part's name.
  One that was stopped or failed and was then written over is an answer: the button is Run Again, never Retry, which would ask in its place.
- **Nothing that runs writes over one**: one that's coming in is read and copied there, and is typed in once it's over (`CanvasEditor.canType`), in the
  view that's open; Run Again asks a new turn, and the one that's edited goes to Before, where it's typed in too.
  One of several asked again by itself takes the others' edits to its new turn with them.
- The thread folds no more turns while one is typed in (`PromptState.folded(on:)`): a longer answer would move the words under the caret.
- **On a locked card** its words are opened by a click as anyone's are, selected and copied, and not typed in: `opensToRead`
  ([editing](editing.md)), for a press on an answer alone.

### The pieces of a card

- **`CardPiece`** (`Look`) is something drawn on a card that isn't its page: words, a row, a button, a chip, a rule, a notice.
  It knows its size, draws itself at a corner and says what of it is pressed (`CardPress`), so a card is a `column` of `line`s and where each is comes from
  one place. Its colors, sizes and fonts are all `PromptStyle`'s.
- **`registrar.cardPresses(on:named:)`** makes a kind's `CardPress`es faces for the pointer and parts for ⌥Tab, both from the one list; the page's
  headings and pills are its too.
- **`CardNotice`** is what a card says of itself, with choices: said on the `PromptBoard`, drawn by `CardPiece.notice` with the choices as buttons.
  About a pull (`PullChange`) it carries the folder's lines and which of them changed, for the page to show in the pull's place.
- **`CardPiece.markdown`** is words that are no file's, an answer's, laid out as a page is and folded as one (`PageSheet(words:)`), for `Run` and
  `Full`: a link in them is words, no pill, and nothing says Claude Code runs a command in them.
- **`CardNotes`** draws words outside a card, in view points over the board: a caption while something's dragged (`say(_:at:)`, one at a time) and a
  question under a card (`ask(_:under:choose:)`), pressed through `canvasButtons` and the card's parts.

### A page's card

- **`PageSheet`** (`Look`) composes a card once from its record and `PageReading`: the fields above `SKILL.md`'s page, a folded page's heading rows,
  what's drawn under the words, and each line of the words with where it is.
  Its height is the card's, and the card draws it; the last few of each page are kept in `PageLooks` (a step measures the page before and after by
  turns), so what changes a pill or a pull's lines from outside the record calls `PageLooks.changed`.
- **A line** (`PageLine`) is laid out by TextKit 2 (`LaidLine`), which lays out the editor too, and drawn by its line fragments.
  String drawing puts a heading's words a point off the text view's, so a card never draws a page's words with it.
  Its marks stay in it, quieter: a heading's, code's, and those of strong and slanted words (`PageEmphasis`), which look as they'll read.
  Every line's height is a whole number of points (a pill's block sits a whole number under the baseline): a fraction moves what's below off the pixels.
  A pill's colors are fixed when its attachment is made, so a line with one is laid out once for each appearance.
  Whether a pill is selected is its attachment's, so in a page typed in each place has one of its own, kept as the line is styled again
  (`PageTextView`'s `pillKey`); the cards share one for all that look alike.
- **A pill** is a `MentionAttachment` standing for a link's source, in the system's colors, a missing one in the kit's red.
  A link typed by hand is one once the caret has left it;
  a path typed by hand, only where `props.links` has a target for it.
  A link with a pull in its words stays words, since one character can't stand for both.
  A long name wraps with the words, as a mention's does (Mentions' pieces): the pill is `MentionAttachment.length(wrapping:)` characters of what's shown
  (`PageLine.Pill.length`), by its name alone, so a card and the page typed in have the same, and it breaks to `PageLine.width`.
- **A pull's lines** are one attachment as wide as the line, standing for its marker.
  What draws them may say what of them is pressed (`PageBlock.presses`: a line, lighting its card); with none said, they're pressed as one.
- **A long page** (past 60 lines of body) is folded to its preamble and headings; which are open is `props.open`, and pressing a row is a step
  ("Open Section"). Rows and pills are `shapeFaces` for the pointer and `shapeParts` for ⌥Tab.
  Folded, only the outermost sections are rows, under the one `#` title where there's one (`PageText.titleHeading`), and a deeper heading shows once those
  above it are open (`PageText.parents(of:)`): what would open a heading opens those too.
  A description over two lines is cut with a disclosure, open while typed in (`PageSheet.descriptionKey`, kept with the open headings).
  A section, a description and a file's card (its line opened to a page) are what's `opened(_:)` of it: closed, each gives back the room it took,
  and what was typed in it while it was open with it, so the files under it, the skill's region and what's under that are where they were
  ([containers](containers.md), giving room back; PromptsTests' `pageRoomTests`).
  A pull in a field is the note's words in a sentence, as in the page, and pressed as they are there; in a cut description they're plain words.
  A description is counted, cut and laid out by the words shown, and a heading's tokens count its pulls' lines.
  On a page that can't be written (locked, a plugin's) a section still opens to be read: `PageReading.turned` says which, kept for the window alone.

### A page's links

- **`PageLinks`** (`Page`) is who keeps `props.links`: after any commit that changed a page's words, the reading of them is written in that commit's step
  (`undoHistory.finishing`), resolved by path from the page's own folder, never one that leaves the skill's.
  A file or a heading renamed rewrites every link to it in the same step, a label kept where it was typed otherwise.
  Of headings with one title, a link follows the one it named as it's renamed, and is numbered again where that shifts the others.
  A name that can't be is put right first, however it was given: `SKILL.md` keeps its own, one that's no path has the path it had, a page named
  without an ending has `.md`, and one that's another's, capitals aside, takes the next number, whether it was renamed or came from elsewhere.
  Only a page that changed is read again (`SkillLinks(_:since:)`), unless a file came, went or was renamed.
  A step restored (Undo, Redo) or a file replaced is taken as it is: nothing is written in answer to it.
- **The arrows** (`PageArrows`) are drawn from those links by an overlay on the skill's floor and are never shapes: from the line that names a file to
  the file. `PageRoute` is the way they go, plain geometry with tests of its own (`PageRouteTests`).
  Each is level out of its line, up or down at a column, and level into the file at the middle of its first line's letters (`PageSheet.entry`), its
  head 10 short of the card, as a drawn arrow's is, so a selected card's outline and handles are clear of it.
  A page's arrows to one file share a column and a head, so where lines join they go to one file, and the columns are in the order that crosses the
  fewest. In a crowd they're nearer each other and their turns are smaller.
  A card in the way is gone round by another column, or by two and a level run over or under it; where no such way is clear it's behind the card.
  Of two cards one over the other the arrow leaves by the right side and comes back in at it.
  At rest they're one solid gray, so what lies on each other is no darker, and those lit are drawn over the rest.
  Those as faint as each other are stroked as one path, so where they run together is no stronger while the board recedes either.
  One on the way of what a hover, a pin, ⌘'s numbers or a told light shows is drawn in that light's color (`CanvasEditor.lineTint`,
  [neighbors](neighbors.md)), and in the accent while the keys or the pointer are on the arrow itself; the others recede as the board does.
  The head is solid: an open one beside a folded file reads as its disclosure twice. Nothing marks the start, which would be half under the card.
  A press selects the link nearest to it, a part of the page; Delete takes the link out, leaving its words.
  What lies over an arrow has the press there.
- **What lights** is Neighbors' hover, as anywhere: the links and pulls are edges (`page-link`, Topology's `LinkEdge`), and a page's places are told apart
  under a pointer (`PointedShape`, [plugins and kinds](plugins-and-kinds.md)) with no rows of the card's: nothing lists, names, binds or mentions them.
  `PageRows` (`Model`, read from the record alone, off the main thread too) says which: every heading but the title, standing for its section and all under it,
  and every other line that names a file or holds a pull, standing for itself; an id is a hash of what it says, so a link's `#anchor` finds its heading's.
  A link to the file's title, or to a heading it hasn't got, is to none of its places, so to the file (`PageRows.has`, for a query).
  A line is called what it reads as on the card, its links by their labels: what a pin out of the view says.
  An edge goes from each place its words are in, and from none as the whole page alone, or every row would say it.
  Where each is on the card is `PageSheet.pointed`: a folded page's heading rows (an open section's lines under its own) and the linking lines above them,
  a page shown whole, those lines and headings; a file shut to a line has none. The one under the pointer is banded (`PageRowOverlay`), as a table's row is.
  What follows a linking line in a section of a page shown whole is the section's again: a further frame of its, the first being its heading's.
  A page's places are read once for its words (`PageSheet.rows(of:)`), as its lines are: the pointer asks for them at every point it passes on the card.
  Each place is as low as its letters are in it (`PageStyle.low`), so the band, and the core's ring at a light's far end, have them in the middle,
  and the band is as far inside the place as that ring (2 points): a row looks the same whichever end of a light it's at.
  A heading's press says its place (`CardPress.row`), so X with the keys on it pins that section (`ShapePart.row`).
- **A missing link's pill** is pressed, on the card or in the page typed in, for its fixes (`PageChoices`): make the file, name another, take the link out.
  A double-click on any other in a page typed in goes to its file.
- **`@`** (`PageLinkList`) lists the skill's files, then the board's notes (picked: its words are put in, as `{{name}}` does), then a new file;
  `name#` lists its headings, by the words they show. A pick is its own step. With the kit off only files are listed.
- **Move to New File** (`PageMoving`) is the lines selected, in a file named by their first heading or words, and a link where they were, in one step;
  a pull's formula goes with its marker.
- **What a card says beside its words** is `PageMarks`': "not linked" (followed from `SKILL.md`; never a script), a folded page's tokens, a script's size,
  and a folder's new lines, green until the card is selected.
  How many tokens a page is comes from `PageCost` wherever it's said (the skill's corner, the card, the side panel, a run), so the counts add up:
  its pulls written out, and `SKILL.md` without its front matter, which counts as the skill's name and description.
  A card that joins what a pull finds has its line marked the same way (`PullService.joiners`, `PromptBoard.joined`), for the same formula only:
  opening a board and changing the formula mark nothing, and an answer whose cards are still the last one's is not judged (`isAttributed`).
  A notice said of a file is drawn under its words by the card, and pressed while it's typed in too.
  A question (a notice with choices) passes, so the card is no taller for it (`PageSheet.add(notice:of:isWhole:)`), and nothing of its skill is moved
  or cut: it hangs over what's under it, past the card's foot where it must, with an edge of its own, under the changed words or at the foot.
  While one asks, the card is drawn over the cards it reaches, with a shadow that says so, and the question is pressed over them and past the card
  (`AskingCards`, `PageAsking.swift`; `PromptBoard.asking`).
  The question is in front of the card's own selection (`RaisedShape.front`): selected, hovered, lit or typed in, no outline runs through it and no handle
  is drawn over it, and a press on it is the question's, never a resize.
  Typed in, the editing view reaches the question (`SkillFileDefinition.editingFrame`), and past the card only the question is the view's.
  On the full page, which has no skill to cut and nowhere to hang from, the question takes room.
- A script, a picture and any other file are looks of `SkillFile`. One that isn't a page isn't typed in: beginning to opens the person's editor.
- A double-click on a file's pill types its name there, a script's too; `SKILL.md`'s is the skill's, so that's what's typed.
- A field other than the name and description left empty goes from the file in the typing's step.
- A value the file has on several lines keeps them as a letter is typed in it, and a block (`|`) is written as a block again.

### Typing in a page

- **The editor** (`PageEditorView`, `Page`) covers the card: a `PageTextView` on each slot of the sheet (each field, and the part of the page typed
  in), over the card, which draws everything else.
  Each text view stands at the card's corner and moves its words by `textContainerOrigin`: AppKit puts a view on whole pixels.
  It lays out all its words before what's in view (`layout()`): TextKit 2 guesses how tall what it hasn't shown is, so far down a long page
  the words stood off the sheet's code boxes and headings, and a heading picked in the list was off the window.
  Where a world unit is a whole number of pixels the two are the same picture; else a row may be up to a point off (`EditorParityTests`).
- **What it types in** is a `PageEdits.Chunk` of the source (the whole page, a folded page's preamble or one section), and writing splices it back,
  every other byte as it was.
  An empty last line typed in a page is there when the typing ends: where the file ended with no line end it's given one more (`Chunk.last`).
  On a folded page it's the part pressed, or else the section opened last, which is how the keys say which; ↓ and ↑ past its ends go to the next open one.
  A section with nothing in it may have no line in the source to type on: `PageEditing.lines` is 0 and the card draws one.
  `PageEditing`, said on the `PromptBoard`, tells the card which part that is and how long it is now.
  At rest (`LayoutReading.isResting`) a page is laid out as if nobody typed in it, so each line typed makes its room: the skill grows and what's under
  goes down as the page does, but for one typed past where it would fold, which is short again once it's left.
- **The view's text is the source** but for each pill and pull, a stand-in that keeps the source it stands for; copying, pasting and searching go
  by the source.
  A pull is one character and a pill one or a few: the first has the source and the rest "" (`standIns`), and the keys and the selection take them
  together (`NSAttributedString.steppingOverPills`, `keepingPillsWhole`), as `ReadText` on a full page does with your words.
  Where words are counted with a pill as one character (a blank on a prompt, a place a card is dropped at), they're `foldingPills`.
  Its lines end as the page's do, `\r\n` kept, and what's typed or pasted takes the page's ending.
  What a pill or a pull shows is changed in place (`settle`), never by loading the text again: that would move the caret and leave steps of undo for
  other offsets, which throw.
  Only a text written from outside is loaded again, and typing's undo goes with it; the section typed in is found again by its heading.
  A list open at its caret is shut as it's loaded, and words being composed are left as they are.
  Undo and redo change a text view without telling its delegate, so the editor listens to the undo manager.
- **A field** is written by `FrontMatter.setting`, one line of the file.
  Fields come and go with the front matter while the page is typed in: a whole `SKILL.md` pasted into an empty one becomes its fields and its page.
- **A new file** (no name, no text) is edited as its path instead, in its pill (`SkillFileNaming`).
- **What another part adds** it gives `PageHooks` (the list `@` opens, the list `=` opens, a pill's press, a pull's, Escape, menu items)
  and `PageLooks` (a pill's look and target, what stands for a marker).

### Pulled lines

- A pull's formula opens in a row above its lines, so they're read as it's changed.
- **A pull's formula** is its page's, in slot `$pull:<id>` (`PullFormulas`), so Formulas answers it, renames follow and `HoldsPulls` kinds take one.
- **`PullService`** keeps every page's pulls answered, on every board, and says them on the `PromptBoard`.
  A page is read again where a commit named it or a shape whose words are in its lines: a card, what's in it, and what those mention.
  A prompt's new answer, another page's new lines and a value a note works out are heard as that too.
  A reference's answer lands with no commit, so it follows Topology (`.provide`) and reads again the pages whose lines come from the references told.
  A pull that reads one still looking (`pendingStandIns`) waits, its kept lines and the folder's left as they are.
  A note alone on a line comes as its words right under its title (`CardWords.pulled`, `### Title`), so several read as one list of examples;
  its values are pulled by name, and are there only for a note that says nothing else. In a sentence it comes as its title.
  Several `.title`s are a list item each, and one found by a query that may find more (any but a quoted name's) is as well.
  Which note a `.title` was read off is Formulas' working, asked again once any of those notes changed, since two may be called the same.
  Lines that would come from the page itself, however far round, are a mistake, and the last lines stay; a page round a loop is looked at again as
  any page in it changes.
- **The kept lines** are written half a second after answers rest, by itself: no step of undo, nothing while something is still being worked out or a key
  is held. Only pages answered since are looked at.
  In the middle of typing they're written in the typing's step (`editor.keepByItself`), which holds none of them: a commit of its own would end it,
  and one Undo would take back only what was typed since.
  Lines that made the page taller make their room then, in the step that brought them, the typing's with the rest
  (`undoHistory.joiningNewest`), so a page typed in keeps as much of its skill clear under it as one a note was dropped on;
  lines an undo or a redo brought back make none, as the board came back with them.
- **A marker and its formula go together:** one taken out drops the formula when typing ends, in that step and on its board, and a marker that arrives
  without one takes the one a page losing it had in the same step, or else any page's under its id.
  A page's copied text carries its formulas on a private pasteboard type, and its plain text is the lines, which is all a field takes.
  A paste is one step, or the formula would go again before its marker came.
- **`=`** at a line's start or after a space opens `PullList`: `PullSuggestion`s from the board's types and their yes-or-no fields, then the words as a
  formula or a request (`formulaWords`). Its counts are the lines that come, blanks left out.
- **Words being worked out** are a `PullQuestion` each, so several may be at once, and `PullMark` is on its words by where they are, not by what they say:
  it follows the text's edits, draws the box, `reading…` and the line under words that couldn't be read.
  Why is a remark on the `PromptBoard` (`say(remarks:of:)`), a caption under the line.
  A formula lands without moving the caret, and waits for letters being put together.
  Changed, the words open the list again; Escape with the caret on them leaves them as text (`PageHooks.escapes`), and elsewhere ends typing.
  After typing has ended a formula lands in the page, by what stood before its words.
- **On a card** (`PulledRows`) the first eight lines show, then how many more; in a sentence it's one run with commas, and what's wrong is said under the
  line (`PageBlock.caption`).
  In a sentence it's as tall as a line of words, so the line is no taller for it and its words stand on the line's own baseline, in any heading.
  There the words flow with the sentence (`FlowedSentence`, `PageFlow`): they start where they stand, break between words at the page's edge,
  go on at the next line's start (a list item's hang), and what's after them follows on.
  The fill is behind each line's part, round at the first one's start and the last one's end (the radius a pill in a line has), as a name too long for
  its line is (`docs/topics/mentions.md`), so the two read as one design.
  In the text a pull is `PullStyle.flowCharacters` (64) attachment characters (`PulledPiece`), however many words it says: one a word, the rest 0 wide,
  and past 64 words the shortest side by side share one.
  The number never changes but by an edit, as undo in a text view holds places in it: a reworded note changes their widths only.
  `thing(at:)` (Mentions) makes them one thing to the keys, as a pill's pieces are (`AttachmentPiece`).
  The characters draw nothing: each line's words are drawn as one run over their fill (by `LaidLine` on the card, `FlowedWords` over the text view),
  so words that fit their line are set as one run of letters, right to left ones in their order.
  The spare characters stand after the first word (before an only one), so a comma after the words never starts a line by itself.
  It's one press with a row for each line (`PageSheet.blockPresses`): hover lights every line, a click on any acts, and VoiceOver says it once.
  The purple has room of its own over and under the lines (`PageBlock.face` is where it is in the block), and the formula's field stands over it by its
  size on screen, the same at every zoom.
  A line that's new or changed is green or amber in place of the purple, never over it.
  Each line is a part (`PulledRow`) that lights its note: a press or Return opens the formula (a note's words: its name), ⌘↓ goes to the note
  and ⌫ takes the pull out.
  A right click on one, typing or not, has Edit Formula (or Use Another Note…), Go to Note, Keep as Text and Remove; off them there are none.
  A block's key names its editor and page: laid out lines are kept for every window, and what's lit is one window's.

### A note's words

- A page has a note's words by the note's **name**: its title, or else its first line (`NoteNames.swift`); a frame goes by its title alone.
  Of two called the same the nearest is meant (in the skill, on its board, elsewhere in the file), and two as near stay listed with nothing filled.
  Names are the same as a title reads (`NamedNote.key`): capitals aside, and a run of spaces for one.
  A reference counts as its note, and a note that's a reference's is as near as the reference.
- A use is a pull whose formula is `{"tone"}` or `{"house style"}.limit` (`NoteUse`), names bound, so it keeps to the note and not the name.
  It's read off the page's formulas: there's no other kind of marker, and the folder is given the words as any pull's lines.
  A use is no formula place (`formulaPlaces`), so Formulas neither lights it nor offers to write over it.
- **Its words** are its own, not `.title`: in a sentence several lines run together, alone on a line they're kept, and a frame is each of its notes
  (a list item each, or commas).
  Nothing to say is `{{name}}`, dim but read at 4.5 to 1 in either appearance (in ink once it's lit), and nothing in the file.
  A note deleted leaves its last words, with "tone was deleted" under them, until a new note of them, another note or plain text is chosen.
  They're by the pull and its note (`LastWords`, a property of the page), so never another note's, and are what the page said last: written on each
  page that used it in the delete's own step (`finishing`), with the note's own lines and last name, and on a copy of the page whatever becomes of
  the note (`takesWhenCopied`, and the pulls' own copy and paste, and Move to New File).
  A copy in a file that never had the note says "tone isn't in this file".
  What the page saw of the note since, its words, its name and that it was deleted, is over what came with the copy (`PullService.lastWords(of:on:)`):
  a locked copy can't be written on, so its words are kept with the file's (`PulledLinesProperty`) and read back from there.
  The property is the app's own record (`unlisted`): `canvas kinds` doesn't say it and no script reads or writes it.
  "New note “tone” with these words" is made of the note's own lines, not of how a place shows them, and leaves uses of a field as they are;
  a use of a field offers no such row, as its value is no note's words.
  What's asked of them in the folder goes by what was used: Keep Note for a note that's gone too.
  What's wrong with any pull is said there and not by a ring round the page too (`PullFormulas.isTroubleSaid`), but for a page folded to a line or
  too far out for it to be read.
- **`{{`** in a page opens `NoteList` (not in code, nor in a backtick not yet closed): notes and frames nearest first, fields after a dot,
  New note.
  A row is a name, then the first words beside it (`wordsBesideName(of:)`: a note that goes by its first line goes on from there, never saying it
  twice), and another board's name before those.
  The list is as wide as its longest row, up to 400; past that the words go first, then the name's end, and the board's name stays.
  Where a sentence names a note by its first line, the line is quoted and cut (`NamedNote.said`).
  `}}` typed after a name that means one note uses it, and that step's undo puts the typed braces back.
- **The words** show no name, but it's in what VoiceOver says of them, so a note renamed lays its uses out again (`PageReading.names`).
  Pointed at or on the keys, the name is said under them (`NamePill`) and the note is lit, or its board's card.
  They're darker everywhere they're used while anything that stands for their note is pointed at (`pointedShapes`): the note, its board's card,
  a reference to it, or the keys on them.
  A page with words lit, and its skill, are left as they are by whatever dims the board (`Outlines.undimmed`).
  A press or Return types another name over them (`openNameField`), for every use of the note in the skill in one step (a field's, for that use).
  Its list is level with the field's left edge, under the words and what's said of them, so both are read while a name is picked.
  A double-click or ⌘↓ goes to the note.
  Going to one from words being typed, or into one just made there, is a step from them (`PageHooks.leave(for:)`): ⌘[ is back at the caret,
  on the card (`PagePlace.caret`) or its full page (`PageSpot.typing`).
- **A prompt's blank is filled by the note of its name** (`PromptEditor.fillClosed`, `NoteFilling.fillRows`): as its braces are closed, and as a note
  on its board is given that name, in the box and in the reply alike.
  Nearest wins (skill, board, file), capitals aside; two as near fill nothing.
  Never on opening a file, and never a row that was emptied: the row is kept with no values, which says so.
  A note let go on a prompt's words does what it does on a page's (below), and becomes `{{its name}}` with its row filled (`PromptDrop`).
  On a blank it fills it; on one that holds one card, or on a card's pill, it takes that one's place. On a row it goes in the row, beside what's there,
  and anywhere else on the card in the first row with nothing in it, which is lit, or after the words. Any other card goes in as its pill.
- **A note dragged over words** is one thing on a page and on a prompt (`NoteAiming`, in Look): a caret stands between two words, never inside one,
  a blank or a pill, or the blanks it would fill are lit.
  The caret stands on its line's baseline, as tall as that line's own letters, a heading's too (`NoteAiming.caret(at:on:in:)`).
  Under a page's last line there's only its margin, so the mark there is a line across its foot.
  The pointer says which (`NoteAimMark`): `Use tone here`, `Fill limit`,
  `Swap tone for warmer`. Those are the drag's steps too: Use Note, Fill limit, Swap Note.
  Put in, it's spaced as words are, with no space before punctuation; several in a sentence have commas, and on a line of their own are a list
  (`NoteAiming.round`). A note with no title takes the name of the blank it's let go on (`Transaction.name(_:by:in:)`).
  A row with one note shows its words (`ChipLook.note`); VoiceOver says the words, then "from" its name and "note" (`PromptFront.spoken`).
  A reference counts as its note while it stands for exactly one, and a turn's answer is from before a change once the note's words are others.
- **A blank** is a `{{name}}` no note has filled (`PageText.blanks`): drawn in a dashed box, said by `BlankChip` and to VoiceOver.
  The box has room of its own in the line (`PageStyler.rooms`, a kern on each side; an indent where it starts the line), so it's clear of a comma after it.
  `LaidLine.boxes(of:on:)` is that box, for the dashes, the pointer and the fill of one that's aimed at.
  It fills when a note on its board is given that name (`PullEntry.followNames`): once the typing rests or is left, or in an agent's own step.
  An agent's writing of a page fills its blanks too.
  All that one naming fills on a board is one step, and the file's names are read once for each place they're asked from, however many ask.
  A page or a prompt typed in as the name is given fills once it's left (`waiting`, tried each `namingRest`: a full page's typing ends with no hook).
  A note moved to another board keeps its name and names nothing: a title is forgotten only for a shape gone from the file.
  Never on opening, pasting or undo, so one emptied stays empty.
  In a prompt's words one has a tint as wide as it and a little shorter than its line, so it starts at the margin and is clear of what's round it.
- **Dragged onto a page** (`NoteDropping.swift`, a drop target), notes and references go back where they were: on a line they're used there (a list on
  a line of their own, commas in a sentence, after a block of code), in a blank they fill every one of its name in the skill, an unnamed one
  taking it, and on another note's words they take its place in every use in the skill. A caret and a caption at the pointer say which before it's
  let go, and everything it would change is marked, on every page in view: each blank of the name filled in, each use of the note drawn lit
  (`NoteDrag.takes`). On their own words nothing happens. One step each: Use Note, Fill limit, Swap Note.
- **A note says where it's used** (`NoteMarks.swift`), and so does a frame of them and a reference: a purple chip with the first page's file, `+1` for
  the rest (a menu of them), pressed to go there. The note's own skill comes first, then its board, then `SKILL.md`, then down the board.
  On a frame the chips stand on the line of its name's tab, after it (`standsByTab`, [adornments](adornments.md)), as after a note's pill.
  One a skill holds that no page takes says `not used`, and with no name its pill says `Name` in its place (`titlePillLook`).
  Out of a skill a note with no name has that pill while it's the one shape selected, on a board with a skill or a prompt on it (`NoteNaming`):
  there a name is what puts its words in one. On any other board it has none.
  Which pages take a note is what `PullService` says of each page (`PromptBoard.say(uses:of:)`), kept both ways round.
- **Nothing put down in a skill covers a page or a note of it** (`contentSpacing`, `SkillSpace.kept`; [containers](containers.md)), nor does its
  name's pill: let go clear of them it stays there, under a page's foot too, and else it goes to the nearest clear place; the skill grows where that's past it.
- **A skill holds notes** that are dragged into it, which stay notes: they're copied and deleted with it, and in its folder are only their words.
  **Turn into File** (`NoteFile.swift`) makes one a file where it is, called by its name; a page of that skill that said its words links to it, and
  one that said a field keeps that as text. A page of another skill keeps its pull, as of any card.
- With the kit off `{{` asks nothing, no blank fills and nothing is taken by a drag; what's there keeps up.

### Full pages

- **A file and a prompt open to fill the window** (`Full`, `registrar.fullPages()`), whether or not the kit is on: `FilePage` and `RunPage` are the two
  `DetailPage`s, and "Open Full Page" is in each one's menu. ⌘↓ on a skill goes to its `SKILL.md` instead.
- **Keys leave every page:** Tab walks a run's parts and an asset page's, and past either end, ⌘↑ or Escape goes to the list.
- **A file's page is the card's editor** (`PageEditorView`) over a `PageSurface` of its own: the whole text unfolded in one chunk, written with the card's
  steps (`PageFileStep`), and the board is never told it is being typed in (`PromptBoard.typedInFull` says so to the folder's saving alone).
  It holds its editor weakly, as a thread's `RunSurface` does: the view may be there for a moment after its window closed.
  Read-only and locked files are read and not typed in; a script is its text, a picture itself (`AssetPane`).
  However its card is folded, the page has all of it (`PageReading.isWhole`): no name line, and a long description whole.
- **A thread's page** (`RunBody`, read as `RunReading`) does what the card does, at the window's width: your words on their band with their pills,
  what was loaded and read, the answer formatted as the card draws it and whole (`PageSheet(whole:width:)` under a `ReadText`), how it stands with its
  time, with Stop while it runs, and after a turn what changed, as the card says it.
  The list has a row for each turn (and one for each run of a turn with several), then what changed, the files as they were read (`FileRead.text`; one
  whose words went with `trim` says "No longer kept") and what's sent, each with its tokens.
  What changed has a section of its lines, taken out and put in, and a changed line or row goes there.
  Of a card that isn't a note only its name was kept, so it has no section, and its line goes to the card.
  A turn says its cards as the card does (`PromptTurn.heard`); words typed over one and not asked show in it, the answers under them faint.
  The reply's box, its rows and its button are the card's own, fixed at the foot (`RunFoot`), so a reply is typed there however far the thread scrolls.
  Words stay text views, to be selected and copied; a row or a button is the card's piece with a button over each press (`PieceView`), which Tab walks.
  `PromptRunner.page` (`AnswerPage`) tells the open page of a run as it comes, with no commit.
  A turn sent or asked again (Reply, Run Again, a retry) takes the page to where its answer will be, however far it was scrolled (`AnswerPage.asked`),
  once: an answer that grows after moves nothing, so someone who has scrolled away is left there.
  A page hears of a commit before the prompts have taken it in, so it asks them to read the prompt anew (`PromptState.readAnew`).
- **A turn's keys and menu are on its words and its answer** (`ReadText`): Run Again (⌘⏎), Edit (↩ on your words), Revert to Original, Continue on New
  Card (⇧⏎), Keep as Note, Keep Thread as Note, Copy Answer, and Delete from Here (⌫), which ends the menu; ⌘C with nothing selected copies that half,
  to the plugin's pasteboard.
  They act on the side the turn is of, and Continue goes on to the new card's page. The card on the board stays as it was looked at: what's done is
  said to be of another side or run for as long as it takes (`PromptBoard.meaning`, which `shownCard` and `aimed(at:)` go by), with nothing laid out
  or made room for by it.
  Edit types in the turn where it stands, by the card's own editor over a `RunSurface` of that turn; Escape takes the change back and puts the keys on
  the words.
  A turn closed on the page folds on the card behind too.
  An answer is typed in from where it's pressed, or with ↩ from its end (`RunBody.type(in:)`): the editor its card has, over a `PageAnswerSurface`, takes
  the place of the `ReadText` at the same lines, on either side of the talk; code has the fill it has on a card in both (`CodeGrounds`).
  Escape has the keys on it as it reads, Tab walks on, and its step closes as the keys leave it. Where it can't be typed in it stays a `ReadText`.
  The menu over a half is the card's, item for item (`FullPageTests` holds the two together).
- **What had the keys may go** (Stop pressed, a run over with them on it): they go to the nearest thing left that Tab walks, else the list.
- **Laid out in blocks** (`RunBlock`: a turn, a side's name, a change, a file, what's sent), each kept with what it was laid from and laid again only
  where that differs, so a word come or a letter typed costs one block and the moving of those under it (`PromptBenchmarks`).
  A `ReadText` puts in only the paragraphs that differ, which keeps what's selected before them; it compares with the words it was given, not its
  storage's, which adds attributes of its own.
- **Where Before and Now part** the page is two columns, Before at the left with its answers gray and their times (not "finished", nor that they're from
  before), and the header starting over the first (`PageBody.leading(in:)`).
  The words asked of both are said once, over the two.
  What changed is then what Before was given against what Now was (`promptChanges(from:to:)`).
- **Ways in from a card**: "+N lines" of a folded page or a long answer and "+4 more" of a pull are presses that open the page there
  (`PagePlaces.swift`).

### Folders

The disk side (`Folder`) needs no editor: it's given values and says what the board is to do.

- **`BoardSkill`** is a skill as its board has it: its `SkillSnapshot` written out with `GuardedPulls`, and every file card it holds.
- **`SkillFolders`** is the app's one of them, and `link` holds a skill and its folder together (`FolderLink`).
  It touches only what it was made with: made from a home alone it has no Trash, no watcher and records in memory.
  `standard()` is the app's, and `CANVAS_SKILLS_HOME` and `CANVAS_SKILLS_FOLDER` move it for a second app.
  A link never touches the board: it reports `FolderEdit`s (take, remove, ask), and whoever holds it makes them and says so (`took`).
  Without `took`, a card the folder removed is asked to go again, so Undo would be undone.
  At a board's opening it stays the older one until all of the takes are made: what's left out is told again, and nothing is written over it.
- **When it writes:** two seconds after the board's last change (`board`), at once on `flush` and `close`; the folder is read half a second
  after it's last heard from, when the app comes to the front and on wake.
  A write that failed is heard from the folder as well, so hearing alone never makes the same try again; a change on either side does, and `look()`.
- **`FolderPlan`** is the comparison, of values: the board's render, the folder's files, and the record of what was last written, one step a file.
  At a board's opening the board may be the older one, so nothing is trashed then, and a file the board has as it was before is taken.
  A file gone from the folder and a new one with its bytes are one file renamed there: its card is kept and called what the folder calls it.
- **The record** (`links.json`, by the folder's `realpath`) is the permission to write, and is this Mac's alone.
  With none, a folder that matches the whole skill is adopted and any other is asked about, so a board from elsewhere writes nothing.
  Another board file that's still there keeps its folder until this one claims it, so a copy of a board that's renamed or disconnected leaves the
  first board's folder and record as they were.
- **A skill's folder may be a link** to one elsewhere: it's written where it goes, but it's named (`place(of:)`) and renamed as the link.
- **A board may say any folder.** None among a repository's own files is one (`folder(at:)`, by where it really is): git runs what's in `.git/hooks`.
  A card whose buttons write names the folder, unless it's this project's own `.claude/skills/<name>`, really there.
  A missing folder is written again (Save Again) where this Mac wrote it or in a skills folder; any other is picked here (Find…, Save To…).
- **`FolderWriter`** changes a file only if it's still what was read, through no link, by one rename; `SKILL.md` is written last.
  Renames go by drafts, so two may swap names. One whose new name won't be free isn't started, nor those waiting for its name, and one that
  still can't take it goes back, or to the next free name: a file is never left under a hidden one.
  Nothing is deleted: a file goes to the Trash (`Trashing`), only if the record has it and it's unchanged.
  `SKILL.md`, hidden files, links and names too long to be titles are never touched.
- **`FolderContents`** is a folder read, within its caps (200 files, 8 deep, 1 MB a page, 20 MB); over one, it's only read.
  A board's skill over one isn't written either, or its folder could never be read again to put it right.
- **`CommandGuard`** leaves a pulled line out of what's written when Claude Code would run it, or it opens or closes a fence, or it's a line of front
  matter (`hooks` there runs commands). A value may be pulled into front matter, in a line that was typed.
  It goes by the lines as they're read, not by a pull's values: of a note of several, only the line that would run stays out (a list item whose
  first line does is an item still). Its words are in ink on the page as the others are: the red sentence under them says it, once.
  A block of code that one value of a block pull both opens and closes is written whole, but for one that runs (```` ```! ````) and where the
  page is inside a block there already; `` !` `` is left out wherever it is.
  Keep as Text writes what the folder has.
- **`FrontValues`** quotes a value of the front matter that pulled words would make YAML read as something else, the folder's and a model's alike.
  "Something else" is by the older readers' rules as well (a number with `_`, `1:30`, a date), and a character YAML won't have is written escaped.
  A field already quoted has only the words escaped, and one that reads as it is stays as it was, so a file with no such words keeps every byte.
  The values are found by the page, whose markers have nothing YAML reads in them, never by the words.
  `PulledBack` reads them without the quotes, so a pull's lines and `PulledSpan` are of the words as they are, and writes the page back with its own.
  A quoted value of several lines keeps its lines.
  A pull alone on its line is no part of a value, and neither is why the front matter wouldn't be read: it's stepped over,
  and a place inside a line that was left out is where the line was, so the closing `---` is never written over.
  Read back (`PulledBack`), its marker is on its line again with the blanks it had, and two that came to nothing keep the page's order.
  What the person typed stays.
- **`skills(near:)`** lists the project's skills, the person's and plugins'; it reads the disk, so it's called off the main thread.

### A saved skill on its board

- **`FolderService`** is an editor's one: it holds every tied skill of the file to its folder, whichever board it's on (`SavedSkill`, one each).
  A change only tells the link that there was one: the skill's side is read when the link comes to compare, never on a key, and never in a rehearsal.
  A card is a file of the skill only while the skill holds it.
  A link lives with the editor: closing it writes what waited, and so does deleting the skill, whose folder stays.
- **Where a skill stands** (`SavedSkill.Standing`) is one notice (`CardNotice`) with its choices (`FolderChoice`), all of whose words are `FolderStyle`'s.
  A choice is a button on the card, a command (`skillFolder.<choice>`) and, where the notice offers it, a line of the right-click menu.
- **What the folder did** goes on the board as one step, "Folder Changes" (`Transaction.make`), which Undo takes back in both.
  It waits (`isIdle`) while a session, a press or a key is going on, and while the skill or the file is locked, and goes on once that's over.
  What the folder reported is put on the board only while the board is as it was compared (`FolderLink.isCurrent`); after a change it's compared again.
  Text being typed is never changed: the file is asked about (`FolderEdit.Kind.ask`) till one side is kept.
  A file only renamed in the folder is renamed on the board even then, as no text of it changes.
- **A skill renamed** renames its folder as the step closes (`followName`, `undoHistory.finishing`), so the new tie is in the step that renamed it.
  Where the name is taken nothing is renamed, and it's asked under the card (`askOfTaken`).
- **Pulled lines** come back from a folder's text as their markers (`PulledBack`), which knows what was written and where each pull's lines began and ended
  (`PulledSpan`, one for every marker, empty for one that came to nothing).
  Unchanged or moved whole, a pull keeps its marker; gone, its formula goes in the same step; reworded or with a line put in it, it's asked about.
  In a sentence, one that came to nothing (an empty note, a line left out) is found by the words on each side of it, however the spaces went,
  and its marker gets its own spaces back; words written where it goes are asked about.
  Until every one that's asked about is answered nothing of that file is taken or written.
  The question is under the words it's about, over what follows (`PageSheet`), and their name isn't said under them while it's there.
  What the folder changed is orange (`PullStyle.changedFill`), and the question, which floats, is lighter than the page in the dark, with an edge.
  Keep Formula takes the rest of the file and writes what the formula comes to back; Keep Text makes the folder's words typed and drops the formula.
  Where the lines are a note's (`noteBehind`) it's Keep Note instead, and Change Note, which puts the folder's words on the note
  (`Registry.write`) in the same step, named Change Note. That isn't offered for a locked note, a frame or a field, or where the folder doesn't have
  the note's words as the note has them (a line left out, or words that are more than typed: a mention, a value).
  A note takes one new wording in a step: once Change Note is picked for it, its other places that say the same are answered with it,
  and one that says something else isn't offered it.
- **Marks** (`PromptBoard.newLines`) are lines the board didn't have: one that only moved isn't new, and an empty one never is.
  They're off once the text is another, by typing or Undo; a second change in the folder keeps the marks of the first (`LineMatch.carry`).
- **A board that comes from elsewhere** (opened, or its file put in place under the app) writes a project's folder, which is the repository's with it.
  Outside a project, by where the folder really is (a link out of it too), it asks first (`askingFirst`):
  Keep Mine or Keep Theirs, for the whole skill, since every project of the person's would be changed.
  A skill already held in this session asks nothing: it was the person here who changed it.
- **One folder, one skill**: a second skill tied to it in the file says so and writes nothing, and so does the same file open in a second window.
  Another board file's skill offers Use This Board, which asks about what differs before it writes.
- **`FolderHands`** is what reaches the person: the open panel, the Finder and an app that edits the file, each handed in, so a test never opens one.
  A script is opened in a text editor and never run.

### What one part tells another

- **`PromptBoard`** is the editor's service the parts say things on: what each pull comes to, what a skill, a file or a prompt says of itself
  (`CardNotice`), the lines a folder changed, a prompt's runs, how its card is looked at (`ThreadLook`: its side, what's open of it), where a
  thread's Before and Now part (`PromptParting`) and which files are being read.
  A page is laid out by them through the layout input `PageReading.key`, which also says what's being typed in it, and a prompt through `PromptReading.key`.
  What's said of a shape that's deleted stays, for undo, and a rehearsal takes it all, so its pages are as tall.
  `whenSaid` tells what keeps something of its own (the sidebar's rows, Find, the panel, the query words) which shape and what (`PromptSaid`).
  The board keeps those closures and the editor keeps the board, so one holds the editor weakly, never as a parameter it was made with.
- **`PromptParts`** is what one asks another to do: a protocol for each part (`SkillSaving`, `SkillKeeping`, `SkillLinking`, `PromptSending`,
  `PromptRunning`), which the part's own service puts itself behind, weakly. One that isn't there is nil, and nothing is done.
- **A run costs the person money**, so only what they press reaches `PromptRunning`: no `canvas` command, script, Undo or opening of a file does.
  `ContractTests` holds that the kit declares no command line and that Undo and what an agent writes start none.
- **`PromptRequest`** is what a prompt would send, as its runs, and what keeps it from being sent (`Obstacle`).
  Its `count` is what the rows and the models multiply to, worked out without making the runs: past `mostRuns` it's an obstacle (`tooMany`) and
  only those of each row's first card are made, so rows full of cards cost no more than one.
- **Answers and pulled lines** (`PromptAnswersProperty`, `prompt-answers`; `PulledLinesProperty`, `pulled-lines`) are the file's, outside undo, written
  with `Transaction.keep`, one turn's or one page's entry at a time.
  What's kept of a shape that was deleted stays for Undo, and is dropped a turn after the file is next opened, which edits it only if there was any.
  `TurnOwners` says whose a turn is, a copy's as well as its own.

### The rest of the app

- **The side panel** (`Container/SkillPanel.swift`): a skill's Skill tab has its Description, Folder, Files and Notes (those it holds and those
  its files take words from, on any board: `editor.skillNotes(of:)`), a file's File tab its tokens or size and "not linked".
  The name is the header's. The description is `SKILL.md`'s front matter, read and written there
  (`FrontMatter.setting`), a run of typing one step named Change Description; one that can't be read says its line and is never written over.
  A file's or a note's row goes to it. A prompt's rows are its own tab (`Prompt`).
- **The sidebar** (`Prompt/PromptContents.swift`): a prompt's row has a mark while running, finished or failed, and none else.
  It's a `ContentsMark` for kinds adopting `PromptStandingMarked`, kept up by `PromptRows` as runs are said, with nothing committed.
- **VoiceOver** says "commit-message, skill, 2 files, 1 note", "trailers, note, used in SKILL.md", "notes.md, page, not linked" and
  "Prompt, 2 turns, finished, commit-message"; a run that ends is announced, "finished" or "failed".
  Each turn is an element of its own, "You: …" and "Claude: …", with how it ended where it didn't finish ("Claude: Half, stopped"), so a failed turn
  has a half for the keys to stop on; turned over, the card's value is the list of what's sent.
- **Find** (`PromptFind.swift`): a file's words are found as it shows them, its pulls' words `borrowed`: words that run into them are found on the page,
  and ones all in them where they're written; and a prompt's answers as `answer text`, with your words of a turn that's folded or turned over.
  `PromptFound` opens the sections that hold a hit (`PageReading.found`, a session's, over what the person folded), and a prompt's folded turn, and
  turns a card back to its thread, once per query and to the hit Find is at; closing puts both back unless the person changed them since.
  It goes through the files and prompts Find has read, never every result: a keystroke's main-actor time doesn't grow with the board's hits.
  A section Find holds open stays open while Find is, and the file Find is at is drawn over what such a section reaches (`PromptBoard.foundAt`).
  A card of one line with a hit is laid out as an opened one while Find holds it (`PageSheet.fold`), with no write.
- **Queries** (`PromptAgents.swift`): `:running`, `:finished`, `:failed` and `:answered`, over `PromptStandings` (a `QueryFileFact`: the runs going
  and the answers the file keeps), so they read the file and not the editor, and formulas can count by them.
  `:answered`'s rows say the latest answer as `answer`, `answers` when the last run had several, and `turns` for a thread of more than one:
  `you`, what was asked, and `claude`, what was answered.
  `PromptStandingsRevision` tells formulas (`FormulaIndex.factsDidChange`) when a run starts or ends, which no commit says.
  A formula counts and lists skills, files and prompts, and can't read an answer's words: there is no computed value of a kind's.
  A page's `text` reads as the page shows it (`PullMarker.mediaType`, a `queryTextFormat` over `PulledPages`), so `:contains`, `[text*=…]` and a row have the
  words of its pulls and no marker.
  An agent that writes such a text back keeps the pulls of the lines it left alone, in its step (`SkillKeeper.putBackPulls`, by `PulledBack`, as a folder's
  change does), and what it reworded is its own words.
- **The command line** draws skills, files and prompts, queries them and reads answers, as the person has them. No command runs a prompt or writes one.
  The canvas skill's `reference/skills.md` teaches it, and quotes no pull marker: a file that does loses it on its way to a folder.
- **Elsewhere**: Quick Look and Copy as Image draw the board from the file, each card turned to its thread.
- **Kit off**: what's there stays drawn, follows its folder, runs and is found and queried; the tools, Insert items, `/skill`, Try It and dropping a
  folder in go.
- **What a drag costs**: a shape only moved is read by none of the kit's services (`ChangeSet.moved`), and a board with nothing of theirs kept
  costs them nothing, so a frame dragged over thousands of shapes costs what it does without the kit.
  A page with pulls is the exception: it is read again when it moves.

## Testing

- `Tests/PromptsTests`: the model (`ModelTests`), a page's text (`PageTests`), edits to a skill and its links (`SkillEditTests`), what the file keeps
  (`KeptValueTests`), what a card says (`CardWordTests`), what parts say and ask (`ContractTests`), the pieces of a card (`LookTests`), the kinds on a
  board (`KindTests`), typing in a page
  (`PageEditorTests`, in an unshown window), the editor against the card (`EditorParityTests`), links, the ways of their arrows, the `@` list and moving
  lines out (`PageLinkTests`, `PageRouteTests`, `PageListTests`, `PageMoveTests`), what a person may do to them (`PageEdgeTests`),
  what's said of a file and its menu (`PageMarkTests`, `PageMenuTests`, `PageLeftTests`).
  One of `PageEditorTests` types, pastes, undoes and writes from outside at random, seeded, and holds the page to the view: a new way to change the text
  goes in it.
  `promptHarness()` is a board with the kit on and folders under a home that isn't there.
  A prompt's front is `PromptCardTests` (keys, drops and typing, with a runner that stands in) and what it sends `PromptRequestTests`.
- Pulled lines are `PullTests`, with other things going on `PullEdgeTests`,
  and the shipped keys and formula field over them CompositionTests' `PullShippedTests`.
- What says a page's words without a marker is `ShownPullTests` (the words, and places in them), `PulledWordTests` (each place of the kit) and
  `PulledWordShippedTests` of CompositionTests, whose first test walks every place in the app's window and on the command line together, over a note with
  words, one that's gone, an empty one and one on another board: a new place that says a page's words goes in it.
- Runs are tested with `ScriptedLanguageModel` and its holds (`RunTests`, `RunHoldsTests`, `ReadingTests`, `KeepingTests`; `Desk` is a
  board that runs); an answer typed in, on its card and on its page, is `AnswerEditTests`;
  the thread is `ThreadTests` (what a reply sends, one turn's commands, folding, copies); keeping by the product's arrows and notes is
  `PromptKeepingShippedTests` of CompositionTests.
- `PromptKitShippedTests` of CompositionTests is the parts together on the shipped board, none a stand-in: a skill made, linked, fed by a formula, saved,
  tried, and asked again once a note changes.
- `PromptWalkTests` of CompositionTests plays the kit's design from its first step to its last on one board, in the app's own window, never shown
  (`PromptWalk`: keys, clicks and drags as a person's, a scripted model, folders in a temporary home).
  It's played with the pointer, with the keys alone, and with each step undone and redone, the board and the folder compared after each.
  With `PROMPT_SHOTS=<folder>` the pointer's play writes the window after each step as `<folder>/walk/NN-<step>.png`.
  A new step of the design goes in it.
- `PromptAroundShippedTests` of CompositionTests is the command line (draw, query, calculate, that nothing there starts a run), and
  `PromptAroundWindowTests` the rest of the app in the window: panel, sidebar, VoiceOver, Find, ⌘K, kit off, and a board pictured and opened
  elsewhere.
- `PROMPT_SHOTS=<folder> ./test.sh PromptsTests` writes the pictures of what the kit draws there, to be looked at (`shoot`, `Shots.swift`).
- The folders' tests (`FolderTests`, `DiskTests`, `Rig` in `DiskSupport`) use a temporary home, records folder and Trash and a watcher they
  fire themselves; one test hears the real file events, and one reads this repository's own skills onto a board and writes them back.
  `finish()` waits for the queue and leaves the timers; `flush()` runs them too.
- A skill on a board against its folder is `SavedTests`, on a `SavedBoard`: an editor whose folders are a `FakeMac`'s, with a home, a project, a Trash and a
  watcher in a temporary folder and `FolderHands` that only note what they were asked. `PulledBackTests` is a table of a page's texts.
  `SavedFuzz` does things to both sides at random, seeded, and holds that they end the same and that nothing goes unasked; `SKILL_SEEDS=400` runs
  more of it. A new thing a person or a folder can do goes in it.
- CompositionTests hold the kinds to what boards store (`Fixtures/schemas/kinds`) and to the canvas skill's page of kinds.
