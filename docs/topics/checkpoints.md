# Checkpoints

An agent going back to where a turn of its began: `canvas checkpoint` keeps the file as it is, `canvas checkpoints` lists what's kept,
and `canvas rewind` puts the whole file back as one undo step, unless that would take back what the person changed since.

Related: [command line](command-line.md) (the commands' home, and `canvas undo`), [undo](undo.md) (`FileState` and `restore`, whether a step is an agent's),
[boards in a file](boards-in-a-file.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The command line](../plugin-system.md#the-command-line), [Undo](../plugin-system.md#undo).

## Architecture

- **Why**: told "not like that, try again like this", an agent has to take its last turn back, and a turn is several runs, each an undo step,
  with the person's steps among them and background commits after them.
  `canvas undo` walks the history a step at a time; a checkpoint names a moment instead, and a rewind is to that moment, whatever came between.
- **The module** (`Sources/Checkpoints`, platform, an agent command; on Automation, Canvas, CanvasRPC and Draw; `CheckpointsPlugin`, id `checkpoints`,
  shipped after `FormulaCommandsPlugin`): a service and three commands; it declares no point, and knows no shipped kind.
- **The book** (`CheckpointBook`, the editor's service, `editor.checkpoints`): the file's checkpoints, oldest first, the newest 50 (`CheckpointStyle.kept`),
  each an id, a name, when it was made and a `FileState` (the core's: [undo](undo.md)), which costs what the file changes after it.
  An id is six hex digits from a UUID, unique in the book, so one kept from before the app last opened the file names nothing rather than another.
  It's kept while the file is open: in memory, never in the file.
- **The person's changes** (`documentDidChange`): every commit an agent didn't make (`ChangeSet.byAgent` false: a stroke, a drag, the person's ⌘Z) is theirs,
  but an undo or a redo of an agent's step (`restoredAgentStep`), whoever runs it, which changes only what was the agent's;
  counted, and the book keeps the last of them that touched each shape (`shapeIDs` and `elsewhere`), that brought each into the file (`before(_:)` nil),
  and that set each file value; a checkpoint keeps the count as it's made (`mark`).
  What follows an agent's write is the agent's: Types' formula binder and the rule writer carry `byAgent`, and a fill or a sync never starts from one.
  With no checkpoint it counts nothing, and as the oldest goes it lets go of what came before the next.
- **Theirs** (`theirs(_:changes:)`): what a rewind would change (the core's `changes(restoring:)`) that the person changed since the checkpoint:
  a shape the checkpoint has, when they touched it since; one it hasn't, only when they brought it in (one an agent made goes, whatever they did to it);
  and the file values they set since.
  A change of theirs that's gone again (their ⌘Z) is nothing a rewind would change, so it holds nothing back.
- **`canvas checkpoint [<name>]`** (`CheckpointParams`, the name at most 200 characters, blank as none): `{id, name?, kept, dropped?}`,
  `dropped` the oldest's id when the 51st let it go.
  Nothing changes and no step opens.
- **`canvas checkpoints`**: `{checkpoints: [{id, name?, made, changes, byPerson}]}`, newest first; `made` in ISO 8601,
  `changes` the shapes and file values a rewind would change (0: the file is as it was), `byPerson` how many of those are theirs.
- **`canvas rewind <checkpoint> [--force] [--dry-run]`**: refused `unknown_checkpoint` for an id the book hasn't,
  `busy` while a press is held or a session runs and while a shape is edited (`editingShapeID`), as `undo` is;
  unless `--force`, `changed_since` when any of it is theirs, naming the shapes by title (Draw's `drawNaming`, else `#id`; ten in the message,
  every one in `details.shapes`, each `{id, title?}`) and the file values by key (`details.fileValues`), changing nothing, on a dry run too.
  Else `editor.restore(state, named: "Rewind")`: one commit and one step, an agent's, which `canvas undo` or ⌘Z takes back,
  the window going up to the deepest board on its path the checkpoint has when it hasn't the board shown.
  The answer: `{rewound: {id, name?}, removed, restored, reverted, board: {shows, showsPath}, dryRun?}`,
  the shapes taken out (made since), put back (deleted since) and put back as they were (changed since), counted from the two files.
  Every checkpoint stays, so an attempt a rewind took back is a rewind to a checkpoint made after it away; a rewind, an agent's, holds no later one back.
- **The skill** (SKILL.md's loop, and `reference/redrawing.md`, "Going back"): a checkpoint as every turn that changes a board begins, named for what was asked;
  on "not like that", this turn's checkpoint, then a rewind to the last turn's, then the drawing again; ask before `--force`.
  Turns are the agent's to mark: the app can't see them, and Claude Code's own rewind runs no hook the app could follow.

## Testing

- CheckpointsTests (`Support.swift`: an editor with Draw, Automation, Checkpoints, tiles named by their labels, pockets, cards and `Letterhead`;
  the commands run as the server runs them): `checkpointTests` (an id and a name, the list newest first with its counts, none named, no step,
  the newest 50 and the 51st's `dropped`) and `rewindTests` (every board and the file's values put back in one step, Rewind, that undo takes back;
  a dry run; a rewind to a checkpoint made after an attempt brings it back, a rewind holding nothing back; nothing to change, no step;
  a shape the person changed refused and forced; what they did to an agent's shape holding nothing back; a shape they brought in holding it back
  until their ⌘Z; their ⌘Z and ⇧⌘Z of an agent's step holding nothing back; a file value of theirs; an unknown id; a press and typing;
  a board shown the checkpoint hasn't).
- CanvasTests' `fileStateTests` and `undoByAgentTests` hold the core's part ([undo](undo.md)); CompositionTests' `ShippedTests` the commands' order.
