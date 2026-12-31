# Undo

The core's undo: steps, groups and coalescing, `DocumentDelta`, one history across a file's boards, whether a step is an agent's,
a state of the file put back as one step, and testing it.

Related: [editor](editor.md), [boards in a file](boards-in-a-file.md), [boards on disk](boards-on-disk.md), [selection](selection.md),
[editing](editing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Undo](../plugin-system.md#undo).

## Architecture

- Undo (the core's, `editor.undoHistory`, `docs/plugin-system.md` "Undo") records every commit into steps, tldraw's model, not `NSUndoManager`'s:
  a step is an action (a press to its release, a key on the canvas with its repeats while it's held, until it's let go (`editor.keyUp`,
  `keysReleased`) or anything else happens, so a held arrow key's nudges are one step, a command, `undoHistory.group("Name") { … }`; nested,
  the outermost counts), an editing session (with the action that began it: placing a note and typing is one step),
  a run of `transact(coalescing: key)` commits at no action's depth (a panel field typed into, until another commit, an action or `undoHistory.seal()`;
  `undoHistory.resume(key)` goes on with one sealed since, while its step is the newest and nothing was saved: how what a step asked for and waited on,
  a rule's formula, lands in it;
  `undoHistory.group(name, goingOnWith: key) { … }` is a group that goes on with the last one under `key` while that is the newest step,
  nothing was saved, and the step open since, if any, came to nothing:
  what takes back what the group did by other means than Undo, a text's own undo of words that made a shape, comes to nothing with it and leaves no step;
  else a step of its own), a card's commits (`transact(coalescing: card.id)` while a card with a `stepName` shows, `editor.showCard`;
  from the card showing until it closes: `undoHistory.keep(_:named:)` and `letGo()`, the editor's alone,
  and `willCommit`'s branch for the kept key between editing's and the run's; a card made with `adoptsPress` and shown inside an action
  (`keep(_:named:adopting:)` remembers `depth > 0`) has `actionEnded` turn the open `.action` step's holder into `.kept(key)`, a branch after editing's,
  so the step stays open past the release with the action's own name (the card's where the action named nothing) and the card's commits join it,
  and `letGo()` (the card closing, an undo, another card) clears the flag and closes the step; an action beginning, a save,
  a commit from elsewhere end it as they end any kept step, and the card's next commit opens another;
  `seal()` and `BoardWindow`'s mouse-downs and key moves do not end it, an action beginning, any other commit, a save (`breakStep`) and the card closing do,
  and undo closes the card first, so the step undone is the card's; a keyed commit inside a press or a group is that action's step), or else one commit.
  `undoHistory.joiningNewest { … }` puts what follows from the newest step, worked out later than it closed, in that step (the room that lines pulled
  into a page take once they're found: [prompts](prompts.md)); it answers false and runs nothing in an action, with something to redo,
  or after an undo, a redo or a save, so it never makes a step or takes one away; whose the step is (`byAgent`) stays.
  `undoHistory.follow(mark, as: name) { … }` puts what follows from one particular step in it: `mark` is that step's `stepMark`, read while it was
  being done. It joins the step while that's the open one or the newest, and else is a step of its own called `name` (an answer's room, after
  something else was done: [prompts](prompts.md)). Under a step somebody has under way (words typed, a run of nudges) it goes beneath that, which
  stays open; the body must write none of its shapes (`shapesUnderWay`). It answers the mark of the step it went into; nil in an action or with
  something to redo.
  What had to wait for that step names it (`follow(_:beneath:)`): once it has closed, still newest and over `mark`'s, the body's moves and resizes
  go into `mark`'s step under it, and what the newest had written too is moved as far from where that step found it, so undoing the newest
  leaves it where the body put it.
  A step open for more of the same (an editing session's own, a run of nudges) is the newest and goes on after; one closed before the editing's end is too.
  What a step finishes with: `undoHistory.finishing(key) { … }` (public; `willFinish(key)` asks) runs a body as the step open now closes,
  whatever closes it (a held key let go, another action, Undo, another board shown, a save),
  as an action of that step (`close()` makes the holder `.action` and the depth one deeper around it), so its commits are the step's last;
  one a key a step (asked again, the later body replaces it), nothing with no step open (it answers false),
  what a service asks for as it hears one of those commits run after it, a few times round at most,
  and dropped where the step closes inside a commit (`editor.canTransact` false, or `willCommit` under way: the transaction has built its document,
  and its commit would write over what the finish committed).
  So a transaction on the board shown whose commit would close a step with something to finish (`willCommit`'s `opening(coalescing:origin:)`,
  the one rule for what a commit opens) closes it before its body reads the document (`undoHistory.willTransact`):
  a commit from elsewhere while a key is held (`canvas draw` waits only for a press) settles the nudges first, in their step, and is a step after them.
  Selection's nudges and key resizes settle so, once, as the key is let go, never between its repeats ([selection](selection.md)).
  It is also how a service writes what follows from a commit into that commit's step, though nothing may transact while it hears one:
  it asks `finishing` in `documentDidSettle`, and where the commit is a step of its own the body runs once every service has it (`didCommit`), else as the run,
  the group or the typing it is in ends (a type's formulas are kept with the shapes they name so: [types](types.md#formulas-on-a-type)).
  A commit on a board that isn't shown (`recordStep`) is a step there by itself, or with the last its action made there (below),
  and takes finishes too (`recorded`): the body commits on the step's board, `transact(on: undoHistory.openBoard ?? editor.board)`, which is right for either;
  and a transaction on such a board first closes a step on the one shown that reached it and has something to finish (`willTransact(on:)`).
  A step that ends where it began, or whose changes were all refused, is dropped; opening one clears redo.
  It's named by its outermost group, else its first named transaction (`transact("Move")`), else, for an editing session,
  what its kind's `Editable.editingStepName` says, else "Typing".
  A transaction's body may name its step once it sees what it did (`transaction.stepName`, nil until set;
  `transact(_:)` and `transact(on:_:)` hand it to the step in place of their own `name`, and a group's name still wins):
  Delete and Cut name theirs for what went along ("Delete Note and 2 Arrows": [selection](selection.md), [clipboard](clipboard.md)),
  so Edit › Undo says what an Undo brings back.
  `editor.undo()`/`redo()` (`canUndo`, `canRedo`: not while a session runs) end editing, close the open step,
  and apply its `DocumentDelta` (each touched record before and after, exact: keys, meta, added and kept values,
  opaque records) as an ordinary commit with an exact `ChangeSet` (whose `before(_:)` reads the board shown and the boards the step holds as they were before
  it's applied), below the read-only rule (undoing Lock unlocks, no shake), never through a transaction (no service may transact while it hears any commit:
  [editor](editor.md)); `UndoParticipant` services get back their snapshot (Selection's selection: undoing Delete reselects);
  the camera never moves (a board shown for a step has the camera it was left with).
  The core claims `.undo`/`.redo`, Keyboard gives them ⌘Z/⇧⌘Z.
  A file has one history, whatever board is shown: a step is made on the board shown (`DocumentDelta.board`; a switch closes the one under way and is no step,
  nor is entering or leaving a board), and undoing or redoing one from another board shows its board first (`showBoard`), then applies it there,
  its selection with it.
  A step holds every other board it reached whole, before and after (`DocumentDelta.boards`, and `unreadableBoards`;
  a board is a value that shares what a commit did not write, so holding it costs the chunks that commit wrote: [editor](editor.md)):
  the boards a deletion took under a shape, a paste brought (`insert(_:contents:)`), a move took shapes onto or settled them on (`move(_:to:)`, `settle(_:on:)`,
  the root too), a write changed shapes on (`transaction.update(_:on:_:)`, `translate(_:by:on:)`: a `willDelete` handler that takes back, on other boards,
  what the deleted shape gave does it in the delete's own step, so one undo, and one redo, put every board back exactly and services hear each one's change;
  `transaction.delete(_:on:)`, a delete on a board that isn't shown, in the step of the board that is),
  or Delete Hidden Shapes deleted from (`ChangeSet.boardsChanged`), so undoing a deletion brings back every board under the shape with every id,
  and undoing a paste takes its boards out; each board a step changes gets a new revision, so nothing kept of it is taken back stale.
  `DocumentDelta` is the one before/after type and `CanvasEditor.apply(_:restoring:)` the one place a step is applied.
  `replaceFile` (and `replaceDocument`) clears the history.

- A commit on a board that isn't shown (`recordStep(on:)`) is a step of its own, pushed at once; while one action is under way,
  its next commit on the same board goes into that step while it is the newest (`far`), so a draw on a board not shown,
  which commits twice in one `group` (what it drew, then the attributes it writes again), is one Undo there.
  CanvasTests' `undoAcrossBoardsTests`.

- A rehearsal's changes taken in (`editor.adopt(_:named:byAgent:)`, `CanvasEditor+Rehearsal.swift`; [editor](editor.md)):
  everything a rehearsal of the editor committed, on every board and to the file's values, is one commit and one new step named as asked:
  `DocumentDelta(from:to:on:)` (the board shown shape by shape, every other board that differs whole, the entries that didn't read as boards,
  the file's values that differ) applied as undo applies a step (`commit(_:changes:applying:)`, its `ChangeSet(delta)` marked `byAgent`, not `restoredStep`),
  recorded as a commit is (`willCommit`, `didCommit`: a single step, which clears redo), the participants keeping what they hold;
  a step that finishes with something closes first (`willTransact`); refused, changing nothing, for a rehearsal of another editor,
  a file changed since it was made, or while nothing may commit.
  `canvas apply` is its caller ([drawings](drawings.md)).
  CanvasTests' `adoptTests`.
- What the app writes by itself, later than what it answers (a model's answer: a sync's, a fill's, a rule's formula, words' query),
  it writes inside `editor.byItself { }`: each commit in it says so (`ChangeSet.byItself`), and so does what its step finishes with (`finishing`).
  It changes nothing of the step; what goes by the person's acts (a highlight, which their next edit takes down) doesn't take it for one.
  CanvasTests' `undoByAgentTests`.
- Whose a step is: each records whether every commit in it was an agent's (`Step.byAgent`, from each commit's `ChangeSet.byAgent`, in `willCommit`
  and `recordStep`; one commit of a person's makes the step theirs).
  `editor.undo(byAgent:)` and `redo(byAgent:)` return what they took back or put back (`UndoStep`: the step's name, the board it was made on and that),
  nil with none; with `byAgent` (the command line's `undo` and `redo`, [command line](command-line.md)) their commit says so too, beside `restoredStep`.
  Their commit says whether the step was an agent's (`ChangeSet.restoredAgentStep`), whoever ran it: what it changes was the agent's, not the person's.
  CanvasTests' `undoByAgentTests`.
- A state of the file put back (`CanvasEditor+FileStates.swift`): `editor.fileState()` keeps the file as it is now (`FileState`, its boards shared with the
  file until either is written, so keeping one costs what changes after it), `isAt(_:)` says whether the file is as one has it,
  `changes(restoring:)` what putting one back would change, as its commit would say it, and `restore(_:named:byAgent:)` puts it back as one commit and one
  new step, an agent's unless said: `DocumentDelta(from:to:on:)` from the file now to the state's, applied and recorded as `adopt`'s is.
  A state that hasn't the board shown (a subboard made since) is put back from the deepest board on the way down to it that it has, shown first;
  another editor's state, or a time nothing may commit, or a press that keeps that board from being shown, puts back nothing.
  Checkpoints' `canvas rewind` is its caller ([checkpoints](checkpoints.md)).
  CanvasTests' `fileStateTests`.
- A file value ([properties and schemas](properties-and-schemas.md), File values) set in a transaction (`setFileValue`) is in that commit's step with whatever
  else it changed: `DocumentDelta.fileValues` holds each one a step changed, before and after (`DocumentDelta.FileValue`, nil where the file held none),
  the builder noting it from before the first commit that names it (`ChangeSet.fileValues`), and `CanvasFile.apply` puts it back or again.
  A step of file values alone names no shape and reaches no board; it is still made on the board shown (or `transact(on:)`'s),
  so undoing it from another board shows that board first.
  A run of commits that ends with the value it began with is dropped like any step that ends where it began,
  and undo and redo say `fileValues` in their `ChangeSet` with `restoredStep`.

- A file value that says `isUndone` false (`FileProperty.isUndone`: what the app was answered, which no one typed) is set the same way, and is no step's.
  The builder passes it over (`DocumentDelta.Builder(board:outsideUndo:)`, the registry's `fileValuesOutsideUndo`), so a step it was set in with other
  changes holds those and not it, and a transaction that changed nothing else calls neither `willCommit` nor `didCommit`:
  no step opens or is added to (a typing step, a run under a key and what there is to redo all stay).
  Its one trace in the history is what any transaction leaves: a step that finishes with something (`finishing`) closes first (`willTransact`),
  so a held arrow key's nudges written across are two steps.
  A service asking `finishing` as it hears such a commit has no step of it to take what it asks.
  `isAt`, `changes(restoring:)`, `restore` and `adopt` go by the file as the state has it with these values as they are now
  (`keepingValuesOutsideUndo`), except those a rehearsal itself wrote, which `adopt` takes in, again as no step's.
  Every commit that changes one says `UndoEvent.keptOutside` to the host, which counts the board edited (`BoardDocument`).
  Until a save that took it is over, an undo or a redo there counts as another change, never as one taken back:
  saved, written, then a step from before the save undone would else count to nothing, and neither would be saved.
  CanvasTests' "File values outside undo" and CanvasUITests' "Documents and values outside undo" hold it.
- A row typed in a note that is one (Types' rows editor) commits through the field writer, `transact(name, coalescing: FieldRunKey)`,
  which is no editing view's commit: it ends the words' `Typing` step (the editing session's step) and opens a run named for the field (`Change Email`),
  which Tab to another row, `seal()` (a click, the keyboard changing owner) or any other commit ends; the next word typed opens another `Typing` step.
  So words, a row, words are three steps, and typing in one row is one.
  Typing a value in and deleting it all nets to nothing (no step); ⌘Z with the caret in a row is the field's own text undo first, as in the words.

- What comes from outside the file (`editor.fromOutside { }`, a calendar's meetings): its commits (`ChangeSet.fromOutside`, `byItself` too)
  make no step, clear no redo and mark nothing edited (`worthSaving:` saves the file for them all the same, [boards on disk](boards-on-disk.md)),
  and only run while `editor.canTakeFromOutside` (a precondition).
  The history takes each in (`UndoHistory.takeIn`, `OutsideNews`, `DocumentDelta.swift`): every step, the open one, the last run and what
  `joiningNewest` and `follow` go on with are rebased
  as though the file had always been so.
  A step is what differs between two moments of the file, so the file is taken back through the steps to undo and on through those to redo,
  has the news put in it at each moment (`OutsideNews.taken(into:)`), and each step is made again of what differs then
  (`DocumentDelta.takingIn(_:from:to:)`).
  Never patch a step's records by themselves: a step holds a shape on the board it was on then, and the outside may have it on another now,
  so a step patched alone puts it on two boards, which traps as it is undone.
  In a file of some moment a shape goes to the board the outside took it to, whichever that file has it on; one the outside brought back
  after somebody deleted it is there before and after the deletion, whose undo brings back only what else was on its board;
  and one the outside only wrote stays on the board that file has it on, as does one taken to a board that file hasn't.
  `AnyShapeRecord.takingIn(_:over:)` does it part by part: the box's x, y, width and height each, the other props whole, each added value,
  meta, the stacking key and the container. A part a step had as the commit found it becomes what the commit left; one somebody changed stays.
  So a card a meeting's move carried along still undoes to the slot it was given, and a step left with nothing is dropped (`lastRun` and the newest with it).
  What stays on a board lets go of what the outside takes from it, and what is taken of what stays: a binding, or a container.
  What's kept of the room open shapes took (`RoomTaken`) is each moment's own, less what the news moved or took ([containers](containers.md)).
  A commit that would take out of the file a board a step was made on or reached commits nothing; `undoHistory.needsBoard(of:)` asks ahead,
  for the card's board and every board under it, an empty one too.
  A kept `FileState` takes it in too (`editor.takingIn(changes, into:)`, by the same `taken(into:)`):
  one somebody made since the state was kept stays out of it, one the commit made goes in, and one it took out goes, its boards with it.
  CanvasTests' `fromOutsideTests`, whose last test has somebody and the outside at a file in any order, from seeds, and undoes and redoes it all.

## Testing

- While text has the keyboard, Edit › Undo and Redo are the text's own (`BoardWindow.validateMenuItem`, `undo(_:)`),
  but for text that says the board's are its while it has nothing of its own that way (Canvas's `UndoesBoardWhenEmpty`, a marker with `holdsDraft`,
  false unless a text says it has words not yet written, whose Undo and Redo then stay its own: the board's would end editing and write the draft,
  clearing the redo it was to put back): a row's line ([line rows](line-rows.md)), whose draft commits as the caret leaves it and whose typing is forgotten
  then, and a title's field, which has no undo (each change is a step's), so ⌘Z after a row's commit or a title typed is "Undo Add Column", "Undo Add Table",
  and ends editing as any undo does.
  CompositionTests' T7 walk (`engineeringShippedTests`) holds each step's title so.
- CanvasTests' `takingTests` hold `stepName` (the step takes it in place of the transaction's name, a group's name wins, none leaves the name,
  on a board that is not shown too), the cascade's undo and redo as whole files and `BoardCodec` bytes,
  and CompositionTests' `undoTests` Edit › Undo's title through `BoardWindow.validateMenuItem` ("Undo Delete Note and 2 Arrows" for a relationship type,
  "Undo Delete" for a note).

- CanvasTests' `CardTests` hold the card's step (`CardProbe`, CanvasTesting's, is the card's view): three commits under the key are one step named by the card,
  `seal()` between them changes nothing, a commit from elsewhere (no key, another key) ends it and the card's next commit starts another by the same name,
  a card with no step name holds nothing, `setCardStep`, `breakStep`, a group, a card shown inside a press,
  a card that adopts the press (one step for the press and the card after the release, named for the press, or for the card where the press named nothing,
  and what it asked `finishing` to put back not run at the release; one Undo after the card closes, or an Undo that closes it; a group is an action too;
  `breakStep`, a commit from elsewhere and a new press split it as they split a kept step; a press that changed nothing holds nothing;
  a card a service moves out of the view as it settles a commit, which closes once the delivery is over and writes what it took in: two steps,
  the move and that; not adopting, shown outside a press, or closed before the release, as without it), a commit on another board,
  an editing session's typing around the card's commits.

- A step recorded on a board that isn't shown (`recordStep(on:)`, `transact(on:)`) closes the open step first when its builder holds that board or any board the
  commit reaches (`Builder.holds(_:)` of the board and of `changes.boardsReached`, changed, added or removed: a card's kept step that reached it whole),
  so a step recorded on a board meanwhile is never inside the open one's before and after; CardTests hold it (undo, undo, redo, redo, for a write,
  a delete and an owner taken on a third board), and the far delete under a card's key (one undo).
  CanvasTests' `DeletingAcrossBoardsTests` and `AcrossBoardsCommitTests` hold `delete(_:on:)`: what the commit says (`added`, `changed`, `removed`,
  the boards) and undo and redo as whole files and `BoardCodec` bytes, however the boards cross.

- CanvasTests' `WritesAcrossBoardsTests` hold a `willDelete` handler's writes on other boards in the delete's step (one undo and one redo,
  round trips with `BoardCodec` bytes, what services hear, a board shown before, a board that goes with the delete, read-only), and any transaction's.
- CanvasTests' `fileValueTests` hold a file value's steps: alone, with shapes in the same transaction, coalesced under a key,
  from a board that isn't the root and from `transact(on:)`, a throw, a write that changes nothing, and the delta built and applied by hand.
- For undo, `h.editor.undo()`/`redo()` and `undoHistory.undoName` headlessly, `undoHistory.seal()` between panel writes where a user would click elsewhere;
  compare round trips with `==` and `BoardCodec` bytes.
  Change counts are synchronous (no run-loop spin for `isDocumentEdited`).
  For Edit › Undo, use a `BoardWindow` with `window.editor` set: `validateMenuItem` for the title,
  `window.undo(nil)` to run it (CanvasUITests' BoardWindowTests, CompositionTests' UndoTests).
