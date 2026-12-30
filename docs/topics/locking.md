# Locking

Locking: the locked property, read-only shapes, the chip and the row's lock, and `/lock` and `/unlock` (the shake is Selection's, the fade Adornments').

Related: [editor](editor.md), [publishing](publishing.md), [adornments](adornments.md), [selection](selection.md), [slash commands](slash-commands.md),
[context menus](context-menus.md), [table of contents](table-of-contents.md), [containers](containers.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Locking](../plugin-system.md#locking).

## Architecture

- Locking (platform, a trait, on Adornments, ContextMenus, Keyboard, SlashCommands and TableOfContents): any shape can be locked,
  from the context menu (Lock, or Unlock once every shape the menu is for is locked, as tldraw's toggle; items for the canvas in Locking's scope,
  so in a menu whose every shape holds `locked` (every kind does), in `StateMenuGroup` (ContextMenus', right before Delete, where Types' Is a ▸ sits too,
  with no line between); they are `MenuItem(command: .lock …)` and `MenuItem(command: .unlock …)`, two commands, each shown by its rule over the menu's shapes,
  and show ⇧L, which runs whichever can; each goes by the shapes' own locks, of those whose lock can change: a shape in a locked frame, at any depth,
  or on a locked subboard's board, is locked with it (the core makes it read-only) and can't change its own lock either, so neither item is for it:
  a menu for only such shapes has neither, and one for some of them and others acts on the others, trying none of them, `isLockedByContainer`,
  which goes by the shape's container if it's in one, else by its board) or with `/lock` (below),
  and unlocked from the menu or with a click on its chip (`LockChip`, a clickable adornment, whose click is a try of the command its face shows,
  `editor.attempt(.unlock, on:)`, or `.lock` on the open lock: [editor](editor.md), Commands).
  On a full page it is the same chip in the title bar (`registrar.pageChip`, [full page](full-page.md)): a click unlocks, except what its container locks,
  and a try at a change shakes it.
  Once a shape is unlocked, however, its chip shows the lock open (Adornments' `ChipFade`: 1.5 s, more while the pointer's on it, then a fade over 0.3 s) ;
  a click on the open lock locks the shape again, so a click by mistake can be taken back.
  Locked is something the shape knows: `LockedProperty` (`locked: true`, nil when unlocked), an added property every kind opts into (`optInEveryShape`),
  read as `record.isLocked`, set with `editor.lock(ids)` and `editor.unlock(ids)`; a locked shape's copy is locked.
  Its rule holds a shape whole, so a locked subboard's board is read-only, unlike a rule that leaves boards open
  (`readOnlyShapes(leavingBoardsOpen:)`: a card something outside the file keeps, a calendar's meeting, whose board stays anybody's).
  A commit from outside the file (`editor.fromOutside`) writes what such a rule holds and never what is locked;
  a shape such a rule holds can't be locked here, since locking it would be a change to it.
  Locking tells the core locked shapes are read-only (`registrar.readOnlyShapes`), so nothing changes, moves, restacks,
  edits or deletes one (a drag moves the rest of the selection, Delete and Cut take the rest, the panel is disabled, there are no handles),
  while it's still selected, copied, listed and bound to.
  Each try shakes it, and Locking does nothing for that: Selection's `RefusalShake` hears every refusal the core reports (`didRefuseChanges`) and plays it,
  whoever made the shape read-only (a click doesn't count, it isn't a try; the shake itself, its curve, a shape whose board holds a locked shape,
  and containers are in [selection](selection.md)).
  A locked shape that owns a board (a subboard) is entered like any other, since entering isn't a change to it, and its board is read-only,
  and every board under it, at any depth (the core's `editor.isBoardReadOnly`, [editor](editor.md), the rule for a locked frame's contents applied to a board:
  Locking adds only what's its own): every shape on it refuses every change, its own lock included, each try shaking the shape tried, nothing goes on it,
  neither Lock nor Unlock is offered for what's on it, and a shape locked on its own there keeps its chip, whose click is refused (it shakes, and stays locked:
  the unlock is a transaction the board refuses); a subboard on it opens, and its board is read-only too though that subboard isn't locked.
  Unlocking the subboard frees them all at once.
  What else notices a read-only board (the toolbar's tools and their keys, Paste, port dots, `canvas draw`, the path) is in [keyboard](keyboard.md),
  [clipboard](clipboard.md), [connections](connections.md), [command line](command-line.md) and [boards](boards.md).
  `LockState` keeps no copy of which shapes are locked: a commit's unlocked shapes are those locked before it (`ChangeSet.before`) and not now,
  so another board shown costs it nothing, and `ChipFade` drops the open locks (and `RefusalShake` the shakes) of the board left.
  A chip (`LockChip`: an 18-point disc with a lock, on the kinds that hold `LockedProperty`, which Locking says once for everything it puts on shapes, the chip,
  the row's lock, the menu's items, `/lock` and `/unlock`:
  `registrar.forShapes(holding: LockedProperty.self) { lock in lock.adornment(LockChip.self) { … }; lock.contentsMark { … };
  lock.contextMenuForCanvas { MenuItem(command: .lock, in: StateMenuGroup.self); MenuItem(command: .unlock, …) };
  lock.slashCommands { SlashCommand("lock", command: .lock, when: { !$0.isLocked }); SlashCommand("unlock", command: .unlock, when: { $0.isLocked }) } }`,
  at the right end of the row above the top edge, `.last` (a state that comes and goes, farthest out), so a title's pill stops 4 points short of it;
  lighter hovered, darker pressed; below 35%, on a shape drawn as a skeleton (a locked shape always is: it can't be edited), none: no adornment is shown there,
  so it can't be clicked) marks it, and so does a lock at the end of its row in the table of contents (a `ContentsMark` with `symbol: "lock.fill"`, "Locked",
  on the kinds that hold `LockedProperty`, read from the record alone), so the list shows which are locked: a shape's own lock,
  so what a locked frame holds shows neither, the frame alone does; its open, fading lock is a label read from `ChipFade` (`LockState.openLockOpacity(of:)`):
  `LockState` shows it (`fade.show(LockChip.self, on:)`) when a commit unlocks a shape and hides it (`hide`) when one locks the shape or deletes it,
  telling Adornments once for all it changes (`editor.adornmentsDidChange`), and a click on it (`isShowing`) locks the shape again.
  `/lock` and `/unlock` are slash commands every kind that holds `LockedProperty` offers
  (`lock.slashCommands { SlashCommand("lock", command: .lock, when: { !$0.isLocked }); SlashCommand("unlock", command: .unlock, when: { $0.isLocked }) }` in
  that scope).
  Each is a declared command, so it acts on all the shapes it reaches together (`SlashReach.together`), as a try,
  in one step named as the menu's item is ("Lock" or "Unlock"), and is offered while its command's rule can act on them;
  `when` makes each reach exactly the shapes it changes, so a selection of a locked shape and an unlocked one lists both, each `1 of 2`,
  and running one leaves the other shape as it is.
  `/lock` is typed on a line of its own in a shape's text (a note's): with Return it takes the line out, locks the shape and ends its editing,
  after the typing that has the line's removal in it.
  `/unlock` is never reached from a shape's text, since a locked shape's text can't be edited and a text offers a read-only shape nothing;
  it is typed in the command bar `/` opens under the shapes selected (`SlashTarget.selection`, [slash commands](slash-commands.md)),
  where SlashCommands offers a read-only shape the declared commands whose rule can act on it alone: a locked note selected lists `unlock` alone.
  A shape whose lock a locked frame holds, or a locked subboard's board, is offered neither, locked on its own or not,
  since its own lock can't change (`isLockedByContainer`), where the frame itself, locked, is offered `/unlock`.
  The report shows them as `/lock /unlock → every shape holding locked`, and the items as `CanvasContextMenu → every shape holding locked`.
  A plugin list with Locking needs `SlashCommandsPlugin()` (the registry refuses a contribution whose owner isn't installed), which the shipped list has.
  Core and horizontal tests use CanvasTesting's `FreezingPlugin` and `Frozen` for read-only shapes, never Locking.
- VoiceOver says a locked shape is "locked", after what it is (`lock.accessibility`, `LockingStyle.accessibleState`: a shape's own lock,
  as its chip and row show it), and a try refused on it "Locked" (Selection's `RefusalShake`, for every read-only rule); the chip is one of the note's parts,
  a button VoiceOver presses ([accessibility](accessibility.md)).
- Lock and Unlock are two commands, each declared once (Locking's own `CanvasCommand`s, `.lock` "Lock" and `.unlock` "Unlock", `runs: .whenIdle`),
  over the shapes they're given: of those whose own lock can change (`isLockedByContainer`), Lock while some aren't locked (it locks them),
  Unlock once every one is (it unlocks them); never both, so one key runs whichever can, ⇧L
  (`registrar.shortcut(KeyChord("l", .shift), "Lock or Unlock", forCommands: [.lock, .unlock])`: the owner kept ⇧L a toggle, tldraw's toggle-lock),
  and both items show it.
  The step is "Lock" or "Unlock", for the key, the items, `/lock`, `/unlock` and the chip alike.
  Run as a try on shapes none of whose locks can change (a chip's click on a shape on a locked subboard's board), each tries them all, which the core refuses,
  and they shake.
  From a key it runs with nothing under way or being edited (the key goes on otherwise, and in a note being edited it is typing: [keyboard](keyboard.md)).
  No menu bar item runs them, so the Shape menu carries both items (dimmed while editing) and the Keyboard Shortcuts window lists ⇧L under Canvas,
  as "Lock or Unlock".

## Testing

- LockingTests' `lockKeyTests` hold ⇧L (locks, unlocks once all are, locks the rest, one step named as the menu's,
  goes on with nothing selected or a note edited, leaves a shape in a locked frame), the two commands over the shapes they're given (each rule, a mix,
  no shapes), the items' keys and titles, the Keyboard Shortcuts window's row and the selection's menu.
- LockingTests' `lockSlashTests` hold `/lock` in a shape's text (offered on every kind that can be locked while it isn't, one step named "Lock",
  undone and redone, no arguments) and `/lock` and `/unlock` for the shapes selected: `/unlock` for a selection of a locked shape and never from its text (one
  step named "Unlock", undone and redone), a locked and an unlocked shape listing both, each `1 of 2` and in the first shape's order,
  running one leaving the other shape as it was, three alike reached together in one step,
  a shape in a locked frame (locked on its own or not) offered neither while the frame is offered `/unlock`,
  and the same for a shape on a locked subboard's board.
- LockingTests hold what Locking adds: a locked shape still shakes (the drag, Delete and edit tests in ShakeTests:
  the shake itself is `RefusalShakeTests` in SelectionTests, on CanvasTesting's `Frozen`), and its open lock still shows, fades and goes (ChipTests:
  the fade machine itself is `ChipFadeTests` in AdornmentsTests, on fixture chips).
  BoardTests hold locking across boards, over CanvasTesting's pockets for subboards: a locked pocket entered, and on its board, and on a pocket's on it, a drag,
  Delete and a double-click each refused and shaking the shape, no Lock or Unlock in the menu,
  a box locked on its own keeping its chip and a click on it refused, and unlocking the pocket freeing both boards;
  CompositionTests' LockedShapeTests hold the same with the shipped plugins (a locked subboard holding a note and a subboard with a note:
  no tool that places shapes, nor its key, no paste, and unlocked, all of it again).
