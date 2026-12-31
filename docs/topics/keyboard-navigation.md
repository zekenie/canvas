# Keyboard navigation

The principles every surface of the app meets: anything a click does, the keys do; Tab walks every stop in reading order and leaves a thing only after its
parts; the way back is exact; and VoiceOver can name wherever the keyboard is.
Then how the app meets them.

Related: [keyboard](keyboard.md) (shortcuts, chords, the menu bar), [selection](selection.md) (stepping between shapes), [editing](editing.md),
[types](types.md) (a note's rows), [detail panel](detail-panel.md), [table of contents](table-of-contents.md),
[testing](testing.md) ([every topic](../../CLAUDE.md#map)).

The owner's words (2026-10-21): "you should be able to navigate to any interactive element with the keyboard. this should just work by default everywhere as
much as possible, but when needed there should be custom code. there should be tests. this is as much about a11y as it is about pro users."

## The principles

Each is a rule and the check a test makes of it.
A change that adds something a click acts on, a key, a control or a surface meets all twelve, and says so in its tests.

1. **Reach.**
   Everything a click does something on can be reached and done with keys alone: shapes (arrows too), a note's rows, chips, pills, canvas buttons, cards,
   the panel, the table of contents, lists and menus.
   *Check:* for each face, clickable adornment, canvas button and control, a test reaches it and acts on it with key events only.
2. **Shared first.**
   Reach comes from shared machinery (AppKit's key view loop, SwiftUI focus, Keyboard's registry, Selection's stepping),
   so a new element is reachable with no key code of its own.
   Custom keys are written only where nothing shared can see the element, which is what the canvas draws, and then once, as one mechanism plugins hand stops to.
   Standard controls follow macOS's Keyboard navigation setting; what the canvas draws is always reachable.
   Walk tests run with that setting on and off: with it off a standard control may drop out of the Tab order,
   but an action that lives only on such a control also has a menu item or a key.
   *Check:* a test adds a clickable part to a shape, or a row to a list, with no key handling, and it is reachable.
3. **Reading order, parts first.**
   Tab and ⇧Tab follow reading order (top to bottom, then left to right: Selection's order) and wrap.
   Inside a thing being edited, Tab visits its parts before the next thing.
   On the canvas Tab steps between things, and a selected thing's drawn parts (chips, pills, buttons, handles, its arrows) are one level in, reached with ⌥Tab.
   *Check:* in every surface, Tab from the first stop visits every stop once, in reading order, and comes back to the first.
4. **Exact way back.** ⇧Tab undoes Tab, ↑ undoes ↓, ← undoes →, from any stop.
   A step that starts somewhere that is no stop (several shapes selected, an arrow) is undone by the opposite key, back to exactly that.
   *Check:* for every stop, Tab then ⇧Tab lands on it again.
5. **One level at a time.**
   Return or ⌘↓ goes into a thing's content (edits it, opens it, enters its children), ⌥Tab into its drawn parts;
   Escape comes out one level and leaves that thing selected or focused.
   Never two levels at once, never losing what was typed.
   *Check:* from depth n, n Escapes reach the canvas, each landing on the container of the last.
6. **Same key, same meaning.**
   Tab and ⇧Tab move between stops; ↑ ↓ move in a list or column; ← → in a line; Return does or opens the focused thing; Space toggles or presses it;
   Escape backs out; ⌘↩ finishes; typing on a list filters it.
   The named exceptions below are the only others, each held as data in the test with its reason.
   *Check:* a table of surfaces by keys, held by tests, has no cell that means something else.
7. **Focus shows.**
   One place has the keyboard at a time, and it shows: a caret, an accent outline or the selection.
   It comes into view when it moves, and an empty field gets room rather than hiding its caret.
   *Check:* after each key in a walk, the focused thing is drawn with its mark and lies in the visible part of the canvas or panel.
8. **No traps, no leaks.**
   A focused thing keeps the keys it uses and always lets Tab, ⇧Tab and Escape move on.
   A key it has no use for never reaches a shortcut that changes the board (Backspace deleting the note being edited, a letter switching tools).
   *Check:* in each focus state, every unhandled key changes no document, and Tab and Escape always move the focus.
9. **Named for VoiceOver.**
   Whatever can take the keyboard has an accessibility role, label and value, including what the canvas draws, and moving the keyboard announces where it went.
   *Check:* in each focus state, the focused accessibility element has a role and a label.
10. **Nothing pointer-only.**
    Every action in a context menu, a chip's menu or a canvas button has a menu bar item or a key, and every drag has a keyboard way (move, connect, reorder,
    resize).
    *Check:* each pointer-only action has an item or a key listed in the Keyboard Shortcuts window.
11. **Tested by keys.**
    Every surface with stops has a test that walks them forward and back with real key events, through one shared harness that makes it a few lines.
    *Check:* each surface has a walk test in its module's tests.
12. **Pro speed.**
    The common path takes no more key presses than clicks, held keys repeat, and the last thing done can be done again from where you are.
    *Check:* the first-minute tasks (a note, its words, a type, its fields, two notes connected, a frame around them) each take no more key presses than clicks,
    typing aside.

## What each key means

| Key | Meaning everywhere | Named exceptions, with their reason |
| --- | --- | --- |
| Tab, ⇧Tab | the next, the previous stop, in reading order, wrapping | On the canvas, the next and previous shape (landed: shapes are the canvas's stops). In a list that completes typed text (@, /, completions, Jump To) Tab picks the highlighted row, and with none closes the list and moves on; ⇧Tab closes and moves on. In ⌘L's picker Tab picks the highlighted row, and with none moves nothing, and ⇧Tab moves the highlight up: the picker is modal, as the command bar is, and its list stays open whatever is pressed. In a note picker Tab never picks (a pick draws an arrow). In the command bar Tab with nothing to complete moves nothing: the bar is one line for one command, modal as Jump To's palette, and Escape leaves it. |
| ⌥Tab, ⌥⇧Tab | into a selected thing's rows (one stop) and then its drawn parts, and between them | In text (a box of the panel, a row's value) ⌥Tab types a tab, and in the JSON editor indents, since Tab there moves on. |
| ↑ ↓ | the row above, below, in a list or column | On the canvas, nudge the selection; with nothing selected, pan; with a shape's rows selected as items, the row above, below, as a list's (⇧ draws the run). In a row written as a line (a table's column, a class's method), and on rows selected as items on the canvas, ⌥↑ ⌥↓ move the rows one place, and an API's first header, ⌥↑, goes up past the endpoints under no header, taking the nearest its prefix covers a press (`line-option-arrows`): a one-line field has no paragraph to move over, and a row no box to resize, which ⌥ and an arrow do on the canvas with no rows selected. In a line's list over a word typed whole that longer offers still extend, they go on to the rows (`line-list-word`): what's typed is what a pick would put in. |
| ← → | the item before, after, in a line | On the canvas, nudge or pan as ↑ ↓; with rows selected as items, nothing on a row, and on a header or a fold's "+N ›" line → opens it and ← closes it (`item-outline-arrows`): the rows it hides are an outline's children, a level in. In an outline (the table of contents) → opens a row and ← closes it, as macOS's outlines do (`outline-arrows`). |
| Return | do or open the focused thing | In text, a new line where the text takes several (a note's words); in a one-line value (a row's) it ends editing, as a form's field commits; a box row ends editing too (Space toggles it, as macOS checkboxes do). In a row written as a line it commits the row and opens a line below it (above, with the caret at the very start of the row's line, as a text editor's Return does), and on an empty line ends editing (`line-return`): a line is a statement, as a shell's. In a line's list it never picks a word, only an action row ("New type Problem"), Tab picking a word (`line-list-return`): Return after a word must commit the line. On an arrow's end its connection marks (a key's crow's foot or bars), nothing (`marked-end`): the end is drawn as the connection means, never a stored head, so there is no head to toggle. |
| Space | toggle or press the focused thing | On the canvas with nothing focused, held: the Hand. On an arrow's end its connection marks, nothing, as Return (`marked-end`). |
| Escape | back out one level, keeping what was typed | |
| ⌘↩ | finish (end editing, close and commit) | On a shape that runs, selected or its words being typed, it runs it (`run-return`): ⌘↩ sends, as in a prompt or a query box. |
| ⌘↓, ⌘↑ | into a thing's content, out to its container | On a reference ⌘↓ goes to what it stands for, on whichever board, as a double-click does, and ⌘[ comes back: a pill's content is its original. With nowhere to go it opens the pill, as Return always does. |
| Page Up, Page Down | a page: the canvas pans, a list's table scrolls a screenful | In the issue walk's list (a list grouped by board whose rows are a walk's), the first stop of the previous and next board, wrapping: the list is read by board, and a screenful of it is not a place anyone is going. |
| typing | filters a focused list | |

Home and End are not rows of the table, which every surface's key walk (`KeyWalk.expectMeanings`) presses and holds to its meaning:
most lists and boxes of the panel have no first and last to go to, and a row in the table would be a move they must make.
Where they go, they go to the first and last of the surface's stops, as Page Up and Page Down go a page:
the canvas with nothing selected pans to the board's start and end (Keyboard's keys); in a row's line (rows written as lines) they put the caret on the first
and last row, so a header at the top of sixty rows is one key away (`LineKey.firstRow`, `.lastRow`; SessionTests' key walk);
in any other text they are the line's own start and end.

## How the app meets them

- **The canvas.**
  Every key the canvas answers is registered with Keyboard, one shortcut per chord, and listed in the Keyboard Shortcuts window,
  generated ([keyboard](keyboard.md)).
  Tab and ⇧Tab, ⌥⌘ with an arrow, ⌘↓ and ⌘↑ step the selection between shapes in reading order ([selection](selection.md), Moving between shapes);
  arrows are not Tab stops (landed 2026-10-18).
  ⌘ held numbers what the selected shape is joined to (or, joined to nothing, what's nearest), and ⌘1 to ⌘9 go there, each one step back
  ([neighbors](neighbors.md#the-numbers)).
  X keeps the connections of what's hovered, or of what's selected, lit, and ⇧X is the pill that leads back to it ([neighbors](neighbors.md#the-pin));
  Escape lets go of that a level before the selection.
- **A note being edited** is walked words, each row, then the next note: Tab in the words goes to the first row,
  Tab off the last row edits the next note at its words (`RowsHost.tabbedOut`), ⇧Tab from a note's words begins the previous note at its last row
  (`NoteHops.startsAtLastRow`), and with no other note the walk comes round inside the note.
  A value a formula works out is a row that is read: Tab, ↑ and ↓ take it, ← and → step through what it reads,
  Return presses it (a loop's closing arrow is selected) or else opens the field over it, Space does the same,
  a typed character opens the field with that character, and it lights what it read; the pill that says its formula is the stop after it (Tab on to it and the
  next row, ⇧Tab and Escape back to the answer, Return opens the formula over the pill, VoiceOver says `Formula of average order, avg(orders.total)`).
  While a typed note is edited its words keep a line however empty they are, so the caret sits above its rows (`RowsExtent.wordsLine`;
  the core lays the edited shape out afresh as editing begins and ends) ([editing](editing.md), [types](types.md#typing-in-a-row)).
  A value of a note's own is walked by its name, its value and the answer struck out after it;
  the line that adds a value is the last stop of a note of no type that has values (one with none has no such stop: `=` and `/value` give it its first): Return,
  Space or a character on it, on a name, on an answer or on a struck-out answer opens that cell through the formula light and the keyboard comes back where the
  field says as it closes; a type's formulas, the counts beside them and `add field` are walked the same way after its words
  ([types](types.md#rows-on-a-note-that-is-one)).
- **A note's rows** (Types, StickyNotes): `RowsView.keyDown` and `RowField.doCommand` read `KeyMeaning`; Return,
  Space and Backspace act once for a held key (Tab and the arrows repeat), Return follows a focused pill or pops a choice's menu, ⇧Return adds a note beside,
  and VoiceOver reads each row (`Fields` group, a role by row class, the field's name, its value,
  `needed` or `wrong` as help) ([types](types.md#typing-in-a-row)).
- **A row written as a line** (LineRows: a table's columns, a class's methods; P1, P3, P4, P5, P6, P7, P9, P11).
  A shape being edited is walked title, each row, the waiting line (a kind with a fixed first line, an API's server, has it as a stop after the title:
  ↑ from the first row reaches it, Return on it goes to the waiting line; a kind whose rows have cards shows a "›" on the row with the caret that a click opens
  its card by, and VoiceOver a "Show Details" button for it; EngineeringTests' `apiTests` and CompositionTests' `apiShippedTests` walk them):
  Tab and ⇧Tab step them and past the ends edit the next or previous shape of the kind (with none, round inside it), ↑ ↓ are a column staying at its ends,
  Escape (⌘↩, ⌘↑) is one level out with the shape selected and what was typed written; the named exceptions that are its own:
  ↩ commits the row and opens a line below (above, with the caret at the very start of its line), ending on an empty one (`line-return`),
  ⌥↑ ⌥↓ move the row (`line-option-arrows`), and Return in its list does only an action row, Tab picking a word (`line-list-return`);
  the list isn't open over a word typed whole nothing else extends, nor where the caret was placed at the end of a dashed name by arriving on a row (Tab, ⇧Tab,
  ↑ ↓: only the person's own move there opens it), so Tab and ↑ ↓ go on to the rows and no walk makes a type,
  and over one that longer offers still extend (`time`: timestamp, timestamptz) ↑ ↓ are the line's while the word is highlighted,
  a fourth named exception (`line-list-word`: what's typed is what a pick would put in), Escape only closing the list, the next ending the line;
  VoiceOver hears a group, "Columns of orders", a row "Column 3 of 5" (a kind may count a row among its own sort:
  an API's "Path Prefix 1 of 2" and "Endpoint 3 of 7") and each commit's step; LineRowsTests' `keyWalkTests` walk it,
  and `keyMeaningsShippedTests` a table's row ([line rows](line-rows.md)). ⌘↓ in a row goes into its card, a level in (P5): a stop a line,
  Tab and ⇧Tab round them, ↑ ↓ a column staying at its ends, Escape and ⌘↑ out to the row's line, ⌘↩ finishing;
  Return in its field is `text-return` (done with the value: the row has the keyboard back), in its list `line-return`,
  Space and Return toggle a toggle and open a choice's menu; VoiceOver hears a popover, "Details of customer_id", its fields named for their lines, a checkbox,
  a pop-up button; LineRowsTests' `cardKeyWalkTests` walk it.
- **Rows on the canvas** (Selection's items, LineRows' rows; P1, P3, P4, P5, P6, P7, P9). ⌥Tab on a selected shape with rows goes into them first,
  one stop (its first row; ↑ ↓ walk them, ⌥Tab on to its parts, ⌥⇧Tab back to the row left), so no row waits on the pointer (U8, W-evolve-3);
  a click on a closed header's words selects it (its chevron opens it).
  Tab, ⇧Tab and ⌥⌘ arrows from a row come back to it with the opposite key; Return edits a row and Escape,
  ⌘↑ or ⌘↩ come out on the caret's row selected (edited from the shape, they come out on the shape); ⌘↑ with rows selected lets them go before it climbs.
  In a row's line Home and End go to the first and last row (P12: a header at the top of sixty rows is one press).
  A click on a row of the only selected table selects the row (⇧ the run, ⌘ one toggled; a click on the only selected row edits it there),
  a column's keys go to the rows selected: ↑ ↓ a column staying at its ends, ⇧↑ ⇧↓ the run from its anchor and back (the exact inverse),
  ⌥↑ ⌥↓ move them (`line-option-arrows`), ⌫ deletes them (the kind's counted step), Return edits the first, ⌘A every row, ⌘C ⌘X ⌘V cut, copy and paste them,
  and Escape is one level out, to the table, then as the canvas's.
  While a table is edited, ⇧↑ ⇧↓ select rows whole, which Escape leaves selected as items.
  Not in the census: `reachCensusTests` sweep what the select tool's own lookups find (buttons, handles, faces, menus), and a row is none of them,
  so it is held by its own walks (`rowItemsShippedTests`: a click on the only selected row, then ↓ ⇧↑ ⌥↑ ⌫ and Undo; `keyMeaningsShippedTests`,
  the key table on the canvas's rows; ItemsTests' `KeyWalk`): each thing a click on a row does has its key (select: ↑ ↓; extend: ⇧↑ ⇧↓; every row: ⌘A;
  edit the only selected one: Return; drop them: Escape), and the one thing that has none is ⌘ click's subset with holes in it (the keys reach every row alone
  and every run; a run drawn back from either end is ⇧↑ ⇧↓).
  VoiceOver reads them as rows of the table, before its parts, said selected, and a run extended is counted aloud ("3 columns selected");
  the take-out of selected rows is in the selection's menu, so the drag K9 gives has its keys ([selection](selection.md#items-inside-a-shape),
  [line rows](line-rows.md)).
  A row's lead that acts (an endpoint's method chip, its menu: K16) is pressed by Space on its row selected, as Space presses a focused thing,
  and VoiceOver hears it as a button after its row ("Method, PATCH"); the chip's menu, the card's method line and Change Method ▸ in the selection's menu are
  each one step (`apiChangeTests`, `apiChangeShippedTests`).
- **The panel** is AppKit's key view loop and SwiftUI focus; View › Focus Inspector (⌥⌘I, dimmed while it has nothing to show) gives it the keyboard and Escape
  gives it back ([host slots](host-slots.md)).
- **The sidebar** is the table of contents' list (below); View › Focus Sidebar (⌥⌘S) gives it the keyboard, showing the sidebar if it's hidden,
  and Escape gives it back ([host slots](host-slots.md)).
- **The panel's band** (P1, P2, P10).
  A band over the panel (`registrar.detailBand`) is first in the ring, and splits the two keys that leave: Escape is one level out (the takeover closes,
  the band has the keyboard, then from the band the canvas, the band staying), ⌘. all the way (the takeover's escape, the band's cancel, the canvas);
  a band with no control the keys reach (a button, with Keyboard navigation off) lets Escape through to the canvas, so the key is never dead,
  and whatever the band's buttons do also has a menu item or a key (P2, P10) ([detail panel](detail-panel.md)).
  The issue walk's band is the first (‹ 12 of 63 › and Done, Validation's `IssueWalkPanelPlugin`): ‹, › and Done are the buttons of Previous Issue,
  Next Issue and End Issue Walk (Go's items, ⇧⌘', ⌘' and none), the count's click or Return toggles the list state,
  Escape in the content goes to the band when Keyboard navigation is on (its buttons are then stops, walked by Tab and ⇧Tab and named "Previous Issue",
  "12 of 63", "Next Issue", "Done") and straight to the canvas when it is off, Escape in the band to the canvas with the walk going on, and ⌘. in the band,
  in the content, and hiding the inspector end it; with Keyboard navigation off the menus and ⌘' hold everything the buttons do, and the walk's light,
  which shows while the keyboard is in the band, simply never shows ([validation](validation.md)).
  A `DetailRowList` given `pages:` takes Page Up and Page Down itself; without it they are the table's own,
  and it can keep its highlight in a binding of its caller's.
  The walk's list (Go › Issue List, ⌃⌘', Validation's `IssueList`: a takeover over the panel, [validation](validation.md)) is such a list:
  it takes the keyboard as it opens, on the current stop's row, and ↑ ↓ move the walk (a head moves nothing),
  Page Up and Page Down go to the first stop of the previous and next board (the named exception above, `KeyMeanings`' `board-pages`), ← → fold a board,
  Return closes the list on the current stop with the keyboard in the shape's panel and the band staying (P5),
  Escape closes it and gives the band the keyboard (the canvas with Keyboard navigation off),
  and ⌃⌘' closes it giving the keyboard back where it was when it opened, the band if that was a field of the panel the list replaced (P3, P4);
  the list is named "Issue List", a row says its name, board and place, a head its count and fold,
  and the list is one Tab stop of the panel's loop (as the Connections list is; its rows are ↑ ↓'s),
  so Tab and ⇧Tab go on past it to the panel's next and previous stop, no exception (a `KeySurface` says so with `isOneStopOfLoop`).
  Everything the list does has a key and a menu item (Go's Issue List).
- **Panes** (P1, P3, P4).
  F6 and ⇧F6 (View › Focus Next Pane, Previous Pane) move the keyboard round the canvas, the inspector's entry (the panel declares it,
  `HostInspector.keyboardEntry`), the toolbar and the sidebar's entry (the table of contents declares it, `HostSidebar.keyboardEntry`), the exact inverse;
  a hidden inspector, one with nothing to show, a hidden sidebar and a toolbar with nothing that takes the keyboard are out of the cycle;
  Escape returns to the canvas with the selection kept; Focus Inspector with nothing to focus gives the keyboard to the hosting view,
  Focus Sidebar with nothing to focus leaves it where it is ([host slots](host-slots.md), [detail panel](detail-panel.md)).
- **Tested by keys** (P11): one key-walk harness in CanvasTesting, `KeyDriver` (real key events routed as NSApplication routes them), `Focus` and its readers,
  `AccessibilityProbe` and `KeyWalk`, whose checks are P3, P4, P5, P7, P8 and P9 and whose presses count for P12; known P9 gaps are its pending list,
  and standard controls are expected as stops only with Keyboard navigation on ([testing](testing.md#key-walks)).
- **The one key table.**
  `KeyMeaning` (TextEditing) names what a navigation key means, as an event or as a text command, with its modifiers;
  handlers read it instead of matching key codes and selectors twice ([text editing](text-editing.md)).
- **Tab out of text and lists.**
  Every box of the panel moves the keyboard on with Tab and ⇧Tab and types a tab only with ⌥Tab (two spaces in code, ⌥⇧Tab outdents);
  an arrow's label ends editing on Tab; a list at the caret picks on Tab only with a row highlighted and otherwise closes and lets the key go on, ⇧Tab always;
  Jump To's ⇧Tab moves the highlight up; a list's rows are accessibility rows ([text editing](text-editing.md)).
- **The command bar** (P1, P5, P8, P9).
  `/` on the canvas with shapes selected opens the command bar under them, and with none selected at the top of the canvas for every shape on the board
  ([slash commands](slash-commands.md)), so every command reaches every shape by keys, frames, subboards and references too, which have no text to type in,
  and several shapes at once; its field has the keyboard ("Command", the bar a popover "Command for Groceries"), Escape closes its list and then the bar,
  back on the canvas with the selection as it was, one level a press, keys it has no use for type into it and reach no shortcut (no tool, no Delete),
  Tab with nothing to complete moves nothing (the named exception, as Jump To's palette), and VoiceOver hears the step a command made;
  a command that answers later (`/query`) keeps the field the person's while it waits (an edit stops the wait, Escape closes the bar and stops it),
  VoiceOver hearing "Interpreting…" and then its answer; SlashCommandsTests' `slashBarTests` walk it.
  `/bulk-create` (StickyNotes') leaves the notes it makes waiting with the canvas's keyboard,
  where Return puts them down where they're drawn (in the middle of the view with the pointer off the canvas), ⌥↩ in a row,
  the arrows pan the board under them and Escape drops them, VoiceOver hearing how many wait (P1, P10; CompositionTests' `bulkCreateShippedTests`).
- **Move To.**
  The selection's menu (Shape menu) holds Move To ▸, the frames, subboards and enclosing boards the selection can go to, nearest first,
  as an `NSMenu` the keys walk; it moves as the table of contents' drop does, so a drop's pointer-only move has a keyboard way ([moving](moving.md)).
- **A shape's parts** (P1, P2, P3, P5).
  With one shape selected, ⌥Tab and ⌥⇧Tab go into what it draws (its chips, pills, buttons, handles) and round them in reading order,
  Return and Space press the focused part, the arrows adjust a handle (else nudge), Escape goes back to the shape: Selection's `ShapeParts`,
  a scoped list plugins hand parts to with no key code, the ring and the focus Selection's; Adornments lists every clickable adornment by itself, so the lock,
  private and type chips, "+N" and the relationship pills are reached with no code in their plugins;
  one fading a moment is not one ([selection](selection.md#parts-of-a-shape), [adornments](adornments.md)).
- **A mirror** (a reference expanded, [references](references.md)): Return opens its original's own editor over it,
  where Tab walks the original's words and rows as on the original itself, and ⌥Tab reaches its go button and its handles;
  its pill is typed into by Edit Reference, in the Shape menu;
  the original's own drawn parts aren't its parts, since their presses act on the board shown.
- **A shape's arrows and a pill's go button** are parts too, its arrows after its own parts (principle 3's order: ⌥⇧Tab from a shape is its last arrow at once):
  Connections hands every shape its bound connections (read from Topology, titled "Arrow to / from <title>", Return selects the arrow),
  Arrows a line drawn for several seen from afar to each thing it ends at ("12 arrows to Billing", Return selects them all),
  References its go button ([connections](connections.md), [references](references.md)).
- **⌘L's picker** (P1, P5, P6, P8, P9, P10, P12). ⌘L on one shape opens a card under it with the keyboard in its field ("Connect to",
  the card "Connect from <name>"), also from a note's words (⌘L ends editing, its words kept, then opens it: the menu bar's key, Insert › Connect);
  the list under it is every shape of the file it can be connected to, then, from a kind that says so,
  what could be made for the words typed ("New class RefundsService": rows picked as any are, the keyboard then going on in what was made,
  or back to the row it was asked from), Itself last, and its keys are every caret list's (↑ ↓ ⌃P ⌃N and the page keys move, wrapping by one,
  Return and Tab pick, ⇧Tab moves up), the picker's named exception (it is modal); Escape and ⌘. close it,
  the canvas has the keyboard back with the selection as it was; a key it has no use for types or changes nothing; a pick is one step ("Connect",
  or the step a kind's plan names), VoiceOver hears it; ConnectPickerShippedTests' walk holds it ([connections](connections.md)).
  A port's drag let go on empty board opens the same list there, so what the pointer makes so the keys make from the row (P10;
  CompositionTests' `classShippedTests` do both).
- **Connect** (P1, P10). ⌘L on two shapes joins them, and on one opens the picker, whose Itself joins it to itself (a loop: the drag from its dot back onto it,
  by keys); either way it gives its arrow the release a port's drag gives (a relationship type or a titled channel taken, or the one list popped at the arrow:
  Connections' `ConnectionMade`, which every plugin that owns a meaning answers), in the Connect step; the list is AppKit's menu (↑ ↓, Return, Escape,
  type-select by each row's title), each row named for VoiceOver by its pill's words (a menu AppKit tracks, so KeyWalk can't press in it:
  the key walk to it is E7 panels 4 to 7, ↑ ⌘L `ref` ↩ and the pick made through the popped menu's own item, CompositionTests' `apiConnectShippedTests`,
  and ReleaseListTests hold the rows, highlight, picks and refusals; the relation the pill shows is on the arrow for VoiceOver as well, "Arrow, from X to Y,
  writes"); the two shapes stay selected unless a list is offered, when the arrow is the subject while it is open ([connections](connections.md)).
- **VoiceOver on the canvas** (P9).
  The canvas is a layout area named for its board whose children are its shapes (`ShapeElement`s, layout items), each said as plugins describe it,
  its title first ("Checkout, Note"), at most 500 nearest the selection, the selection always among them; the selection is the focus,
  so Tab moves VoiceOver with it, and a press selects.
  Built only when an assistive app asks ([accessibility](accessibility.md)).
- **VoiceOver walks what Tab walks** (P3, P9).
  The canvas's children come in Tab's reading order (Selection claims the order), a shape's ⌥Tab parts are its element's children, each pressing its part,
  and VoiceOver's focus is the part while ⌥Tab has one; Show Menu on a shape pops the selection's menu; a refused try says "Locked" once,
  however long the key is held; notes read their words, locked shapes "locked", shapes with issues their counts,
  frames and subboards what they hold ([accessibility](accessibility.md), [selection](selection.md)).
- **Rules in the panel** (LanguageRules; P1, P2, P3, P4, P9, P10).
  A type's Rules tab is boxes Tab walks ("Rule 1", …, "add rule") with each rule's count a standard control beside its box;
  inside a box Tab walks the sentence and then each chip from the first, selected (VoiceOver hears "Chip, <phrase>"), before leaving it,
  ⇧Tab its exact way back (to where the caret was) and entering from below on the last chip (`EditingTextView.onEnter`),
  then the rule's formula ("Rule 1 formula", a box of its own in the same border; with none,
  the small `=` in the corner is a standard control and `=` on a line under the sentence, or first in "add rule", begins one with that setting off),
  `@` lists shapes and then the words row (↑ ↓, Return picks), and a chip selected is retyped by typing over it (Edit Words' keyboard way);
  under a rule each chip's line is its query (a box edited in place, so no button holds it), the sample (← → step it,
  ‹ › too) and the rows (Return goes to the shape), all walked by `ruleWindowTests`; a checked shape's Issues tab has its line's Ignore and Show Rule,
  Stop Ignoring under an ignored rule, and Shown, one `DetailRowList` that ↑ ↓ walk, lighting what a line names, and Return goes to.
  A rule's count begins the rule's walk (a click, or Return with it focused, at its first stop) and so does the line's "9 of 63" (at that shape):
  both standard controls, which Keyboard navigation off leaves out of Tab, so Walk Flagged ▸ is their menu way (a type's menu: each rule that flags,
  at its first stop; a checked shape's: the rules that flag it, at this shape; a decision, P2 and P10).
  Every button has a menu item, so Keyboard navigation off leaves none of it out: Ignore Rule ▸ (a check by what's ignored),
  Select Flagged ▸ and Walk Flagged ▸ (a type's rules with their counts), and Retry Rules, in the selection's menu and so the Shape menu;
  Show Rule's way by keys is Is a ▸ Go to and ⌥⌘] to the tab ([language rules](language-rules.md)).
- **Constraints** (Constraints; P1, P2, P3, P4, P9, P10).
  The board's funnel (the pill at the canvas's top leading corner, a button named as the chip is, "Constraints, only tasks,
  1 not accepted") is reached by View ▸ Show Board Constraints (no key of its own; also on empty canvas's right-click menu),
  which opens its popover and takes the keyboard to the first box: Tab and ⇧Tab walk the popover's controls in the tab's order and come round (`DetailHosted`),
  Escape lets go of words typed and then closes it with the canvas taking the keyboard, Return on a Not accepted row (or a source's pill) closes it first,
  the canvas has the keyboard, and the shape is selected where the card was; opening Jump To closes it and ⌘K's palette is closed by it,
  one overlay having the canvas at a time; and a board shown, the pill going or the window closing close it the same way.
  The funnel chip on a container is a part (⌥Tab, Return, named "Constraints" or "Constraints, 2 not accepted": `AdornmentLabel.spoken`);
  a container's or a holder's Rules tab is boxes and controls Tab walks in reading order, each named ("Constraint 1" for a row's words, "Remove <words>",
  "Query of <words>", "Reach of <words>", then "add constraint", then the Not accepted list, whose rows ↑ ↓ walk, light their shape and Return goes to);
  every button but a failed interpretation's Retry and Open Settings… has a menu item (Constraints ▸ with each reach, Remove, Interpret Constraint,
  Go to <source>, Remove All Constraints and Show Constraints; a breaker's Move Out of <place> and Show Constraint);
  Escape in a box with words typed lets go of them first and `/constrain` and `/unconstrain` are typed in the command bar ([constraints](constraints.md)).
- **Make Private** (Publishing) is enabled on a public shape, and on one something stands for the key is a try as the open eye's click is:
  it shakes the shape and the panel goes to Connections, rather than a dimmed item with no reason ([publishing](publishing.md); principle 10).
- **Find** (↑ ↓ Page Up Page Down walk the results, ⌘↩ closes on the hit's shape selected, Escape and Done leave the selection; rows named,
  the current one selected, each step announced): [find](find.md).
- **A file's colors by keys.**
  The color grid's dots are stops of its own (arrows, the ringed one first, Return or Space chooses), Escape in the name form goes back to the grid,
  and Edit Colors… (last in Color ▸ and in `/color`'s list) opens a list of the file's colors Up and Down walk, Return renames,
  Delete removes and Change… recolors, so none of it waits on a right-click or on Keyboard navigation ([colors](colors.md); P1, P2, P5, P10).
- **An arrow's handles** (P1, P9, P10). ⌥Tab on a selected arrow walks its start, bend, label and end (Arrows' `ArrowParts`);
  the arrows move each as its drag does (an end a unit, ⇧ ten, but one at a row, which steps to the next, or at a reference's pill, which stays;
  ⌥⌘ binds an end to the nearest shape that way, as a quick drag released there does),
  one step while held; Return toggles an end's head, straightens the bend, edits the label; the Shape menu has Toggle Start Arrowhead and Toggle End Arrowhead;
  on an end its connection marks (a key's), Return and Space do nothing and the menu leaves its item out (`marked-end`: no head to toggle);
  VoiceOver reads "Arrow, from Checkout to Payment" ([arrows](arrows.md#an-arrow-by-the-keys)).
- **The board path.**
  Go › Board Path (⌥⌘P) gives the path over the canvas the keyboard: ← → walk the crumbs and "…", Return goes up,
  ↓ opens a crumb's menu whose rows ↑ ↓ → ← walk and Return picks, Escape backs out a level at a time,
  and a click still hands the keyboard to the canvas ([boards](boards.md#the-path-by-keys)).
- **What Types draws** (P1, P3, P4, P9, P10).
  A type's note's rows and a read-only note's are parts of the shape (⌥Tab; Return opens the read-only card, Escape back to the part, then the note),
  and so are Retry, a relationship type's pill (its card) and the offers in a type's words;
  Open Fields opens an arrow's card or a relationship type's definition, Retry and Relate to ▸ are in the Shape menu (Relate to ▸ lists the type itself too:
  the port's drag from a type back onto it, by keys), Is a ▸ goes to every type; the pill's name, its card and the next note are one walk,
  ⇧Tab undoing each Tab; VoiceOver hears a shape's types and each Types-tab minus's ([types](types.md#rows-on-a-types-note),
  [relationships](relationships.md#the-pills-keys)).
- **The values a frame, a subboard and an arrow say** (P1, P2, P3, P4, P9; Types' `TypeFormulaElsewherePlugin`,
  [types](types.md#values-where-a-notes-rows-are-not)).
  Each value of a frame's tab, of a card's foot and of an arrow's pill is a part of its shape (⌥Tab, in reading order),
  named as its line says it (`points, 24, worked out`), so VoiceOver reads it so; Return opens it where it stands (a loop's pill pressed first),
  Tab out of its field goes on to the next part and ⇧Tab back, ← and → go over the names its formula reads,
  and the part that stands for the values with no room (`+1 ›`, "1 more") opens the panel's values, so nothing the pointer does there is done by it alone.
  The pill that says the formula of the one the keys are on is the part after it (⌥Tab; ⌥⇧Tab and Escape back; Return opens the formula over it),
  `FormulaPillStop`.
  TypesTests' `elsewherePressTests` walk them, and `elsewhereFootTests` the foot's.
- **The table of contents** (P1, P3, P4, P9, P10).
  View › Focus Sidebar (⌥⌘S; F6 coming round the panes), then ↑ ↓ walk the rows, each selecting and revealing its shape,
  which the inspector shows while the list keeps the keyboard (a key's selection keeps it there, a click's gives it to the canvas),
  and scrolled clear of the rows held at the list's top (P7); Tab and ⇧Tab step the rows as ↓ ↑ and stay in the list, → ← turn a row,
  Return opens its shape (a section's row, References, is walked as a row: it selects its rows' shapes, and → ← and Return open and close it),
  Escape (and ⌘↑ and ⌘↩, out and finish) gives the canvas the keyboard with the shape still selected, ⌥Tab does nothing (a row has no drawn parts);
  a click on a row gives the canvas the keyboard a turn on.
  The toolbar's Sidebar button has a menu item and a key, View › Show Sidebar (⌃⌘S) (P10).
  Rows say their kind, each disclosure triangle its row ([table of contents](table-of-contents.md#the-keyboard)).
- **A full page** (FullPage, LineRows' page; P1, P3, P4, P5, P6, P8, P9, P11; [its keys](full-page.md#its-keys)).
  Three levels, the board, the list and the contents: Return, ⌘↓ and Tab go in, Escape and ⌘↑ come out one at a time, and ⌘[ goes straight back.
  Tab walks every line of every part in reading order and comes round to the list; F6 goes between the two; nothing of the board under it is in the loop.
  `fullPageShippedTests` hold the list and the contents to the table above (`KeyWalk.expectMeanings`).
- **Secondary windows and cards** (P1, P5, P8, P9).
  The Keyboard Shortcuts window has a search field focused as it opens (fuzzy, over a row's title and keys),
  rows read as one element and section titles as headers; it and Settings close on Escape (`SecondaryWindow`);
  Settings focuses its first pane's key field (the Claude pane's, on the key's way), Tab goes down to the next pane's,
  Save is the default action while its field has the keyboard, Sign In… is the default action on Claude Code's way while signed out,
  and a status change is announced; a card whose content takes no Escape closes on it and gives the canvas the keyboard, and Tab and ⇧Tab walk its stops,
  wrapping inside it ([host slots](host-slots.md), [editor](editor.md)).

Each slice of the 2026-10-21 keyboard plan (the doc "Keyboard navigation") adds its part here as it lands: the shape parts behind ⌥Tab, the one key table,
the key-walk harness, what VoiceOver reads on the canvas.
- **The canvas's drags by keys** (P1, P10, P12).
  With nothing selected the arrows pan, ⇧ a page, and Page Up, Page Down, Home and End page and go to the board's start and end (the core's eased `pan`,
  Keyboard's keys); ⌥ and an arrow resize the selected box from its top left (⇧ ten, one "Resize" step), and its resize handles are ⌥Tab parts the arrows move;
  Return with N or F picked places at the pointer or the view's middle and edits (`placeAtKeyboard`), ⇧↩ is Insert › New (kind) Beside,
  a shape of the selection's kind beside it (a note for nothing selected, an arrow or mixed kinds) or, with none, somewhere clear in the middle of the view,
  edited, and every placing tool's shape has its Insert item, so making a thing never waits on the pointer or on knowing a tool's letter is followed by Return
  (`editor.insert`; a right-click's New runs the same command at the click, so the census reads "New Note" as Insert ▸ Note),
  and whichever way it's made it lands with the keyboard in its own words, a frame's,
  a subboard's or a database's in its name (Titles' `NamedAsPlaced`; CompositionTests' `makingShapesShippedTests` hold every tool that ships to it);
  a nudge or key resize settles into or out of a frame as the key is let go (`undoHistory.finishing`),
  a nudge partway across an edge going the rest of the way so single presses get across; the first minute (a note, its words, a second, connected,
  framed) is six presses, no more than clicks ([selection](selection.md), [editor](editor.md), [undo](undo.md)).
- **Following a mention** (Mentions; P1, P3, P10).
  Go to Mention (⌥⌘↩), Show What Mentions and Remove Mention are commands that run while text has the keyboard,
  on the pill the selection is or the caret touches, in a note's editor and the panel's box; a selected note's live mentions are ⌥Tab parts, "Go to X",
  that Return follows ([mentions](mentions.md)).
- **Canvas stepping** (P4, P5, P7).
  Escape climbs one level a press as ⌘↑ steps out (a part, a group, a frame, then nothing) and never leaves the board; the opposite of Tab, ⌥⌘ and an arrow,
  or ⇧⌥⌘ and an arrow undoes the step exactly (`StepTrail`), and Tab from an arrow goes on from its middle in reading order; Go › Forward (⌘],
  ⌃⇧-) undoes Back (⌘[, ⌃-), which goes to the last place gone from, a link followed, a move the view followed or a selection out of view,
  not every click ([selection](selection.md)); a nudge or Delete brings an offscreen selection into view first;
  the selection is outlined in the accent only while the canvas has the keyboard (`editor.hasKeyboard`),
  gray otherwise ([selection](selection.md#moving-between-shapes)).
- **Show Menu and no leaks** (P1, P8, P9, P10).
  Shape › Show Context Menu (⌃↩, the Menu key) pops the selection's menu under the selection, and VoiceOver's Show Menu gets it from `CanvasView.menu(for:)`;
  Edit's Cut, Copy, Paste, Delete and Select All are off while a shape is edited and no text has the keyboard (a box row), and the plain-key items (`]`, `[`,
  ⌥ of them, ⇧1, ⇧2) answer only the canvas, the window and a list ([context menus](context-menus.md), [keyboard](keyboard.md)).
- **The two forms of a card** (Types' `FieldFormView`, `DefinitionView`; P1, P4, P5, P6, P9, P10).
  Both read `KeyMeaning`; ← and → on a stop that is no text go to the stop before and after on the line, Backspace or Delete on a removable line (a table's,
  a list's, a field's kind) and ⌘⌫ in one of its cells take it out in one step, once for a held key (`HeldKey`), ⌘↩ is Esc at the top,
  a locked type's card is walked with its mark and shakes the type on Return, Space and typing,
  the stops inside a nested level are the one stated exception to the exact way back (Tab out of a level, ⇧Tab lands on the opener),
  and a card is a popover named "Fields of <title>" whose stops are accessibility elements with a role,
  a label from the field and a value ([types](types.md#cards-and-the-form), [editor](editor.md)).
- **The panel's tabs, lists and names** (P1, P3, P4, P5, P9).
  View › Next and Previous Inspector Tab (⌥⌘], ⌥⌘[) wrap round a shape's tabs and put the keyboard on the new tab's first control;
  Tab off the panel's last control comes round to its first (and ⇧Tab the other way); the Connections list is one Tab stop walked with ↑ ↓ Home End,
  Return and Space, ← → on its heads, lighting the canvas as hover does, entered by ↓ from its search field, whose Escape clears it first;
  a number field's Escape reverts it before the next leaves; ⌘↩ in a box with nothing to commit leaves; boxes, folds,
  status lines and the title field are named ([detail panel](detail-panel.md), [neighbors](neighbors.md)).
- **The census** (P1, P2, P6, P10, P12).
  CompositionTests' `reachCensusTests` sweep a board of every shipped kind through the select tool's own lookups and hold every button,
  handle and face to a part ⌥Tab reaches and Return presses to the click's effect (or a click that only selects or edits),
  and every item of a context or chip menu to the menu bar or a key; `keyMeaningsShippedTests` press every key of the P6 table (CanvasTesting's `KeyMeanings`,
  test data only) on the canvas, a shape's parts, a note's rows and the table of contents;
  `firstMinuteKeysTests` count each first-minute task's presses against its clicks.
  What they find open is their pending lists, each entry with the slice it is the lead's call for ([testing](testing.md#key-walks)).
