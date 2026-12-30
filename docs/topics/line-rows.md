# Rows written as lines

LineRows (`Sources/LineRows`, platform, a trait a kind opts into): a shape's rows written a line each (a table's columns, a class's methods,
a type's fields, an API's endpoints and headers), and a fixed first line where a kind has one (an API's server):
the line field and the grammar a role's lines are read and printed in, what fits at the caret, the session's stops, keys and commits, the waiting line,
hops to the next shape of the kind, the light an offer puts on the board, what VoiceOver hears; a row's card (⌘↓: what more a row holds than its line says,
a line each, in a core card hung from the row); folds, the lines a shape shows (⌃⌘↑ to its marked rows, a header closed, Find's hits peeking),
remembered with the file's view on this Mac; and rows as wholes (K8): selected on the canvas as items of their shape (Selection's),
selected whole while the shape is edited (⇧↑ ⇧↓), moved within a shape, into another and out into a new one (`moveRows`),
each through the kind's own changes so a row keeps what it means by its neighbors, a header with the rows it heads, on the pasteboard, and dragged (K9:
`RowDragSession`, from rows selected or a row's lead).

Related: [editing](editing.md), [text editing](text-editing.md), [titles](titles.md), [keyboard navigation](keyboard-navigation.md), [undo](undo.md),
[shape references](shape-references.md), [engineering](engineering.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Rows written as lines](../plugin-system.md#rows-written-as-lines).

The plan is the owner's doc "Engineering kit" (https://claude.ai/artifact/7bkKR1idCbPUmrZT8FVXBf); this landed as its K2, "Write columns", K11, "Fold and find",
K7, "Change in place" (the card), K8, "Rows as items", K12, "Write an API" (the fixed line, action rows, indents, the "›"), K9, "Drag rows", and K16,
"Change and retire an API" (take-outs of another kind, shapes that are their row, leads that act).

## Architecture

- **The module** knows no table: a kind gives its model and its grammars.
  On Canvas, TextEditing (the field, the caret list), FuzzyMatching (the list's ranking), Selection (Tab's hops, the "+N ›" line's face and part,
  rows as items), Titles (the title stop's field), Connections (⌘L in a row: `ConnectKey` and the picker it opens on the row; Connections imports no LineRows),
  Keyboard (⌃⌘↑ ⌃⌘↓), Find (the rows a fold shows while they hold hits), ContextMenus (the take-out in the selection's menu) and Topology (the arrows a row
  starts, which a copy carries).
  Five parts (`Package.swift`'s table): `Field` (the line field and the grammar protocol, readings, looks, offers, the no-loss law),
  `Folds` (the kinds written as lines, erased: `LineRowsKinds`, `LineRowsContribution`, `LineNoun`, `FoldRow`, `.lineRows`; `RowFold`, `RowsShown`,
  `LineRowsLayout`'s keys, the `RowFolds` service), `Moves` (rows as wholes, erased: `LineRowsMoves`, `LineRowsMoving`, `RowPlace`, `moveRows`, `RowSteps`;
  rows on the pasteboard, `RowsPayload`, `RowsPasteboard`; uses Folds), `Session` (`LineModel`, the card's model a kind gives, `LineCard`, the editing view,
  the service; uses Field, Folds and Moves) and `Card` (the card's view and what shows it, `LineCards`; uses Field, Folds, Moves and Session).
  Session names nothing of Card: it asks a `LineCardShowing` the service holds, which the plugin's own source makes (`service.cards = LineCards(editor:)`).
  Its own source is the plugin (`LineRowsPlugin`, `line-rows`, shipped after Draw, Find, Connections, Selection and Titles and before the kinds that opt in):
  the services, the light's outline, the two provided layout inputs, Fold Rows and Unfold Rows, and the fold's lines as a face and parts; and `lineRows(_:)`,
  which makes the kind's erased contribution from its model.
  The keys a row has ("↩ in a Row", "⌥↑ ⌥↓ in a Row", "⌘⌫ then ⌫ in a Row", "⇧↩ in a Row", `.text`) are listed by the kind that opts in (Engineering's plugin),
  so a file with the kit off lists none.
  Engineering imports it, and Clipboard, for rows on the canvas's pasteboard.
- **Opting in.**
  `x.lineRows(model)` (a `LineModel` whose `Props` are the kind's) contributes, besides, its rows as Selection's items (`RowItems.swift`,
  below) and as wholes (`LineRowsMoves`, one a kind: "row moves (columns) → table" in the report, its lines "line rows (columns, rules) → table",
  each block's noun); and to the keyed point `LineRowsKinds`, one a kind, its owner LineRows: what its rows are called,
  each row's id and whether it heads a group (`FoldRow`), the rows its model marks (`marked(_:in:)`,
  as a layout reading reads the file) and where line n is drawn, erased (`LineRowsContribution`);
  `ShapeCapability.lineRows` ("written as lines") scopes LineRows' faces to those kinds, and `registry.lineRows(of:)` gives the contribution.
  The kind's `Editable.makeEditingView` is `LineRowsView.make(shape, context:, model:, title:)`, `title` a `LineTitle` that makes its Titles `TitleField` (nil:
  no title stop).
- **The model** (`LineModel`): what its rows are called (`LineNoun`, "column", "columns"), how its lines look (`LineStyle`: the kind's fonts and inks at rest,
  where a line's text starts, the gutter, the focused row's band), its rows in order (`rows(of:)`, `setRows(_:in:)`, each by its `PartID`, `id(of:)`),
  a role a row (`LineRole`) and a grammar a role, where line n is drawn in a frame (`lineRect(_:in:)`), `merged(_:onto:)` (what a line doesn't say kept:
  a column's on delete), `apply(_:to:in:)` (by default the rows set in order, each change made by `applying(_:to:)`, and each row taken out,
  or that went with one, handed to the core's `removeParts`, so nothing stays bound to it; a refusal shakes the shape;
  a kind whose rows mean something by their neighbors, an API's path prefixes,
  overrides `applying` so a header taken out or moved leaves what's under it saying what it did), `placing(pasted:at:among:)` (the changes a pasted block makes:
  the block at the caret by default, a full path under its header in an API; the step is named for the block),
  `accessibleLabel(of:at:among:)` ("Column 2 of 5" by default; an API counts a header among headers) `marked(_:in:)` (the rows a fold keeps: none by default),
  `isHeader(_:)` (a row that heads the rows after it, which a fold can close: none by default),
  `widestLine` (the widest the shape is laid out while a line is typed in it: nil, no limit, by default), `card(of:in:)` (a row's card, nil by default:
  ⌘↓ does nothing on a row with nothing more, a table's rule), `firstNamed(_:_:after:in:_:)` (nothing by default:
  what else of the file says the name of a shape that had none as its title field was given the keyboard, told of each letter in the write that says it:
  the kit's table calls the columns made to key to it before it was named), `showsCardChevron` (false by default:
  whether the row with the caret shows a "›" a click opens its card by, an endpoint's), `fixedLine` (nil by default: a `LineFixedLine`, below),
  `indent(at:of:isNew:)` (how far past the text inset a row's text starts, or a new line's at an index: a header's members, 0 by default),
  `renaming(_:to:)` (a row under another id: one moved into a shape that holds its id; every kind gives it),
  `takeOut(_:from:)` (the props of a new shape holding rows taken out: by default the shape's own props holding only them; a table's has its `id uuid pk` first,
  an API's its server) and `takeOutEditsTitle` (false by default; the kit's kinds true), `takeOutShape(_:from:)` and `takeOutStep(of:)` (a take-out of another
  kind, and its step: one endpoint is an endpoint of its own, "Take Out Endpoint"; nil by default), `goesWithItsRows` (a shape that is its one row:
  false by default), `takesRows(of:)` and `rows(taken:)` (another kind's rows its shapes take: an API an endpoint's; none by default),
  `leadAction(of:at:among:in:)` (what a lead does besides a click's selecting: an endpoint's chip pops its method menu; nil by default),
  `reordering(_:to:in:)` (rows moved as a block within the shape: a plain block by default;
  an API keeps its endpoints' paths as its line's move does) and `lead(of:at:among:line:in:)` (where a row's lead is in its line's rect: none by default;
  a column's gutter mark when it has one, an endpoint's method chip) and `stepName(of:)` ("Add Column", "Paste Columns",
  "Rename Column" exactly when only the name changed, "Change Column", "Delete Column", "Move Column").
  A step that took rows along it doesn't name, or shapes, is named for them too, rows first ("Delete Column and 1 Arrow", "Delete Column, 1 Rule and 1 Arrow":
  `RowSteps.counted`, over `DeleteSteps`' words), a cut by what was cut ("Cut Column and 1 Rule").
- **A second block** (`LineModel.secondBlock`, a `LineSecondBlock`: a noun and a gap; a table's rules, under its columns: [engineering](engineering.md)).
  A kind whose rows are of two sorts says which row is of the second (`isInSecondBlock(_:)`) and keeps them one list, so stops, folds, items,
  moves and the pasteboard need nothing of their own: every change keeps the second's after the others, each in its order (`applyingPlainly(_:to:)`,
  the default `applying`, which a kind that does more starts from; `reordering`), so a row dropped in the other block goes to the nearest place of its own,
  and one typed above the second goes last of it.
  A line opened by itself is the first block's last (`newLine(among:)`).
  Its lines are the gap further down than `lineRect` says from the line `LineBlocks.gapLine(before:shown:waiting:)` gives (public, so the kind draws by it;
  nil with none shown, or with no line above), which the session, the fold's lines, items, drags and bundles read through one `LinePlaces`.
  What rows are called goes by which they are: the block's noun, or "rows" for both (`LineNoun.naming`: "2 more rules", "3 rows selected", "Move Rules"),
  and VoiceOver counts a row in its own block ("Rule 1 of 2").
  A fold with no marks keeps the first two of the first block, and a connection to the shape as a whole comes in at no row of the second (it would read as drawn
  to it).
  Two more a kind with one needs: `carrying(_:from:)`, what goes with the rows that move, are copied or taken out (by default the rest taken out),
  and `takesOut(_:)`, whether rows may stand in a shape of their own (by default any: a table's rules alone may not,
  so no menu item offers it and one dropped on the board lands nowhere).
- **Words gone over** (`Folds/LineWrapping.swift`; `LineModel.wrapped(_:)`, a `WrappedWords`: a row's words and how they go over; a table's rule:
  [engineering](engineering.md)).
  A row is a line, cut short where its shape is narrower; a kind may say of some rows that their words go over onto more lines instead,
  and the row is as tall as they make it, still one row, one part, one stop.
  `LineWrapping` says how (the font, how far down and in each further line is, what of the shape's width the words never have,
  the widest they make the shape as they're typed) and where they break (`lines(of:in:)`, CoreText's, kept by words and room;
  letters of a fixed-pitch font counted, not set, so a rule of one line costs a multiplication), and `TallLines` where that puts every line:
  the kind lays itself out by it, and `LinePlaces` (stops, folds, items, drops, arrows at a fold) finds lines by the same.
  The field breaks the line in the same room with the same spacing (`LineField.wrap(in:as:)`), so nothing moves as the caret comes onto it,
  the shape keeping its width until the line changes; what's typed lays it out through `LineRowsLayout.extra`,
  how much taller than one line the line with the caret is (provided as `width` is).
  There ↑ and ↓ go through the words' lines before they leave the row, coming onto the first from above and the last from below,
  across from where the caret was, and ⌘⌫ clears to the row's start, whatever line the caret is on.
  A row that isn't gone over is as it was: entered by an arrow or a press,
  its caret lands at its end once the field has been drawn (AppKit hits replaced text by the drawn one's lines until the view lays out again;
  `LineField.placeSelection` does so only for words gone over).
- **A sign in the margin, a line under a row, and rows a fold never hides**: what a row that says something is to become of it needs (the engineering kit's
  added, removed and modified rows, [engineering](engineering.md)), each for any kind.
  A reading may say how much of the line's start is a sign (`LineReading.margin`, a `LineMargin`: its length and ink): the field draws it in the row's margin
  (`LineStyle.signFont`, `signInset`), its words where they are without one, so nothing moves as it's typed.
  The kern that does it is on the sign, never the space (the words sat 1.56 points off with it there).
  ⌫ where the words start takes the sign off whole, and ⌘← stops there first.
  The sign typed is a layout input (`LineRowsLayout.sign`), so the kind draws the row on its mark's paper before anything is written.
  `LineModel.roomUnder(_:)` is room the kind draws in under a row's own line (what it said before): `TallLines` keeps both the whole row and its own line
  (`rect(_:ofLine:)`, `own(_:ofLine:)`), and the core's `PartFrame` has `under` beside its `rect`, so pointing at either line is pointing at the row (`whole`),
  while a connection comes in at its own line, where its words are typed.
  `LineModel.staysShown(_:)` is a row that shows through every fold, as a hit of Find's does, under its header closed.
  `merged(_:onto:in:)` joins a typed line onto its row with the context its words were read in, and `placing(read:at:among:)` is what a pasted block does,
  which may change rows the shape has instead of only putting rows in.
  A card's line may come and go with what its row says (`LineCardLine.shown(when:)`).
- **A fixed first line** (`LineFixedLine<Props>`, a kind's `fixedLine`: an API's server).
  A line above the rows that every shape of the kind has, never a row, so nothing adds or takes it out: its name for VoiceOver ("Server"),
  a placeholder the session draws faint and slanted while it's empty ("server"), its step ("Change Server"), where it's drawn in a frame (`rect`),
  and a grammar of its own with `get` and `set` on the props (erased, as a card's line is: its looks, offers and `->` as `→`).
  It is a stop, `LineStop.fixed`, after the title and before the rows (↓ from the title and ↑ from the first row come to it, Return goes on to the waiting line,
  Tab on); written as it's left, if it changed from what it was shown as, one step, announced, a refusal (a locked shape) shaking.
  While it has the caret the session sets `LineRowsLayout.fixed` on the shape, so the kind leaves it to the field.
  A press on its rect puts the caret there.
  A kind may say what goes in its first row too (`LineModel.firstRowPlaceholder`: a class's "method", an API's `GET /orders`):
  drawn the same way where that row will be while the shape has none, from the moment it's edited,
  so while the keys are still on its title or its fixed line (`firstLineWhileAbove`: one put down says what it's for before its name is typed,
  and nothing moves as the caret gets there; not where the kind keeps no room for a row until it has one, a class's strip),
  and read as the field's placeholder by VoiceOver.
- **Action rows** (`LineOffer.action(_:_:isDefault:)`, a `LineAction`: its step and what it makes, a `PartAddress`).
  An offer can be an action ("New type Problem"): the caret list lists it after every word whatever its score (`CaretCompletions.listed`),
  highlighted though last where the grammar says it's the default (`isDefault`, TextEditing's `CaretCompletion.isDefault`,
  the list's `setRows(_:highlighting:)`: nothing else is called what was typed), Return does it (an `.actionsOnly` list's Return never picks a word) and so does
  Tab, which picks either, the list's rule; the field hands it to its host (`LineField.onAction`, with the range of the words it was offered for),
  which makes the shape and has the words stand for it (`stand(for:at:)`), and writes the line, in one group of the action's name (the session: a row's line,
  the caret kept and the line shown again so Undo is the board's, "Undo New Type"; a card: the card's line, written as it would be left).
  Nothing made, nothing written.
- **The grammar** (`LineGrammar`, `@MainActor`, a primary associated `Row`): `read(_:id:in:)` (a `LineText`,
  the string and the runs that stand for a shape or part by id, `LineReference`, into a `LineReading`: the row, nil for a line with nothing on it, its spans,
  `LineSpan` with a `LineLook`: name, code, keyword, plain, a pill, a dashed pill, a chip, a tint, and its gutter `LineMark`);
  `print(_:in:)` (a reference printed as its shape is called now, carrying the reference); `offers(at:in:reading:context:)` (`LineOffers`:
  the range a pick replaces, what's typed, and `LineOffer`s, each a TextEditing `CaretCompletion` and the shape or row it lights);
  `lines(fromPasted:)` (by default a line each, blanks dropped); `substitutions` (`->` as `→`),
  made in a line `substitutes(in:)` says takes them (by default every one; not a table's rule, where `->` is SQL's); `spoken(_:in:)`.
  `LineContext` lends the editor, the shape and the row.
  The law, `losses(in:unread:in:)` (for a grammar whose rows are `Equatable`): printing what was read reads back as the same row,
  and the words nothing read come out in order; each kind's tests hold their corpus to it.
  It holds the other way too: a row a kind stores by any other writer (a paste, `canvas draw`'s JSON) prints as a line that reads back as that row,
  or an edit of only its name commits a change the person never made,
  so a grammar quotes what its words can't say alone (the engineering kit's column grammar quotes a name, a type or a default of several words,
  and its tests print every column the SQL reader writes and read it back:
  [engineering](engineering.md)).
- **A chip in the line** (U8, apis 8, connect 7): a kind that draws a chip at rest (an endpoint's method) gives its height and corners (`LineStyle.chipHeight`,
  `chipRadius`), so the line with the caret draws the same chip (TextEditing's `TextHighlight.height`, `cornerRadius`),
  its word raised to the line's middle (`chipBaselineOffset`), the field as tall as the chip (`LineStyle.fieldHeight`,
  its text inset by half the difference) so it isn't cut flat.
  It gives the chip's padding too (`LineStyle.chipPadding`, the highlight's `TextHighlight.padding`),
  and the line's clip starts that far before the text (`fieldLead`, the field's text container inset),
  so the line's chip starts and ends where the chip at rest does, its rounded left end drawn whole, and nothing moves as the caret comes onto a row (U11,
  UX walk 4 apis-4-1, connect-7).
- **The field** (`LineField`, an `EditingTextView` on TextKit 2, one line, in a clip that slides to keep the caret in view, flipped as the rows' view is,
  `FlippedClip`): placed down from the line's top so its baseline (`firstBaseline(else:)`, TextKit 2's first line as it lays it out, whole points;
  an empty field is measured with one character put in and taken out unseen, so the waiting line is placed as the line its first character makes is) is where
  the kind sets the row's text at rest, the style's font's middle (half its ascender over its descender) on the row's middle,
  so nothing moves as the caret comes onto a row or leaves it (UX walk 5 connect-7: the focused line sat a point high;
  the chip drawn round a method's word moves with it, still on the row's middle); nothing rewrites what's typed (no autocorrect, quotes, dashes, replacement,
  spelling), `@` and `/` are letters (no mentions, no slash commands), never a line break (⌥↩ and ⌃↩ type none; one dropped in, by drag, Services or dictation,
  is a space, inserted as typing is, so the text's undo holds what went in).
  After each change the grammar reads it: looks are storage attributes, pills and chips highlights (`TextHighlight`, a dashed one stroked),
  the mark drawn in the gutter by the session (and a row's text starts at the style's inset plus the kind's `indent`).
  A run printed or picked carries `LineField.referenceKey` (a `LineField.Reference`, the `PartAddress` it stands for),
  so an unchanged line keeps naming the same shape when two share a name; typing inside it, over it, or onto its ends with a word character drops it,
  and the grammar finds the words by name; undoing the typing puts it back (an undo action registered ahead of the text's own, so it runs after it,
  and is redone as it is: the attribute isn't the text's own undo).
  It holds no keys (`holdsKeys` false), so ⌥↑ ⌥↓, ⇧↩, ⌘↩ (`LineKey.finish`), ⌘↑ (`.end`, as Escape) and ⌘↓ (`.card`) reach it with a list open (`onKeyDown`,
  the list closed first), a held Return is one press, and a held ⌫ that took its row out stops there (`swallowsDeleteRepeats`).
  It is `UndoesBoardWhenEmpty` (Canvas): with no typing of its own to undo, Edit ▸ Undo is the board's ("Undo Add Column"),
  unless it holds a draft (`holdsDraft`: words on the waiting line, a row changed): Undo and Redo are its own then, Redo off,
  since the board's would end editing, write the draft and clear the redo it was to put back.
- **What fits at the caret.**
  After every change the field asks the grammar and shows the one caret list (`CaretList`, `.actionsOnly`: Return never picks a word, it commits the line,
  and does an action row; Tab picks a word) where something is offered and what's typed ranks some (FuzzyMatching's matcher,
  through `CaretCompletions.listed(isBlank:scoring:)`); a caret move asks again while it's open,
  and opens it where the person moves the caret to the end of a dashed highlight (words naming nothing yet: an unmade type,
  so its "New type" is a Return away again; never where the session placed the caret, arriving on a row by Tab, ⇧Tab or ↑ ↓, `LineField.placing`,
  so no walk of the keys makes a type); a list's `LineOffers.anchor` is where the typed word starts where that isn't the caret less the query (a quoted name's
  closing quote is no part of the query); it isn't open over a word typed whole (what's typed is what a pick would put in, so ↑ ↓ go on to the rows:
  T4's `uuid` typed over as `int`, then ↓); Escape closes it until the offers move, then ends editing; a pick closes it in that word until the caret moves.
  The highlighted offer's light (a shape or a row) is outlined on the board through the core's outlines (`LineRowsService.light`); it goes out as the list does.
  A field in no window lists all the same (`offerList`, `listedOffers`, `highlightedOffer`), for tests and benchmarks.
- **A word typed whole that longer offers still extend** (U1, tables 12): the list closes only when every offer listed is the word as typed; otherwise it stays,
  the word itself first and highlighted (`time`: time, timestamp, timestamptz), and ↑ ↓ while that word is highlighted are the line's,
  as with no list (the named exception `line-list-word`), so T4's `uuid` typed over as `int`, then ↓, is still the next row;
  Escape is the list's as any list's (it closes it, the next ends the line, writing it).
- **The session** (`LineRowsView`, the editing view; `LineSession<Model>` within): its stops are the title (a `TitleField` on the pill's row;
  ↓ there goes to the first row, `TitleField.onDown`), each row, and one waiting line, an unstored empty line, last as editing begins,
  or right after the row where ↩ was pressed, back to the end once it's left empty.
  `focus` is a `LineStop` (`.title`, `.row(PartID)`, `.waiting`), `stops` all of them in order, `go(to:)` the caret to one, `line(of:)` a stop's line.
  Where it starts: a press's point (the pill, which Titles draws above the shape, is the title, the caret where it was and a double-click's word selected,
  for a click on it while the shape is edited too, where the title's field takes the press itself; a row the row with the caret where it was;
  any other point outside the shape, none; else the waiting line), else an untitled shape's title, else the waiting line;
  a shape Tab hopped to at its first stop, ⇧Tab at its last.
  While it's edited the session sets two layout inputs on its shape alone (`LineRowsLayout.waiting`, the waiting line's index while it has the caret;
  `LineRowsLayout.focused`, the row the field draws; a commit that moves the caret to another stop, a waiting line becoming its row or an emptied row going,
  sets them again as it writes, for a caller that goes on without showing a stop), so the kind lays itself out a line taller while the waiting line has the
  caret (a row's caret adds no line: the frames draw a table being typed in at its own height,
  T2 and T4) and draws no row the field has (`LineRowsLayout.line(of:waiting:)` maps a row to its line); the service takes them back as editing ends.
  The view draws the band behind the focused line and its mark; presses on the title's chip and the paper's lines are its own, anywhere else the canvas's.
- **Commits.**
  A line is a draft until the caret leaves it (↑ ↓ Tab ⇧Tab ↩ ⌥↑ ⌥↓ ⇧↩, Escape ⌘↩ ⌘↑, the keyboard leaving, asked only while `editor.canTransact`),
  then one step the kind names, an ordinary commit of its own (never the editing session's), announced to VoiceOver:
  a waiting line with words is added ("Add Column"), a row's changed line written ("Rename Column", "Change Column"),
  an emptied row taken out ("Delete Column"), a line as it was shown, nothing:
  what a line reads as can differ from what is stored with nothing typed (a type note
  renamed under an endpoint's body: the line prints its name now), so the session keeps the line it showed and the row it stood for,
  writes nothing while the line is that, and names a changed one against that row ("Rename Column" when the name alone changed).
  A row taken out by another writer under the caret leaves its line a draft on the waiting line, the keyboard kept:
  the line stays where it was until the commit settles (`place` never hides it for a row that's gone,
  which would give up the keyboard and write the draft as a step nobody asked for), then the session's `documentDidSettle` moves it to the waiting line,
  written only as the caret leaves (U8, R5).
  The title is written as it's typed, the editing session's step ("Add Table" where it was placed, else "Rename Table").
- **Keys in a row** (each through `KeyMeaning`): ↩ commits and opens the waiting line below (under the row the line became, wherever the kind put it),
  above with the caret at the very start of a row's line (a text editor's Return, every kind written as lines: UX walk apis 26),
  and on an empty line ends editing (`line-return`); ↑ ↓ the stop above, below, the caret across from where it was, nothing past the ends;
  Home and End the first and last row from any stop (`LineKey.firstRow`, `.lastRow`, the field's `scrollToBeginningOfDocument:` and `scrollToEndOfDocument:`;
  with no rows the waiting line; U8, W-evolve-4); Tab ⇧Tab the next, previous stop, at its line's end,
  past the ends the next or previous shape of the kind in reading order (Selection's `shape(_:from:among:)`, read-only ones passed over, selected, revealed,
  edited), and with none round inside the shape; ⌥↑ ⌥↓ move the row a place (`line-option-arrows`),
  held or repeated one step (coalesced under the shape and row); ⌘⌫ empties the line (the text's) and ⌫ on an empty row takes it out, one step,
  the caret to the end of the row above (else the start of the one below), and on the waiting line goes to the row above;
  a pasted block of several lines is a row a line where the caret's line is (in place of an empty one, after one with words), one step ("Paste Columns"),
  the caret at the end of the last, and one line is typed
  (but pasted on the empty waiting line it changes the row it's about, where `placing(read:)` says one there already: `- cancel` marks `cancel`);
  ⇧↩ writes the line, ends editing and puts a shape of the kind beside it
  (`editor.insert(ToolID(placing:), beside:)`, shaking where it can't); Escape, ⌘↩ and ⌘↑ write the line and end editing (Escape closes a list first); ⌘L,
  Connect's key (Connections' `ConnectKey`, which the field answers as a key equivalent before the menu bar's Connect, which would end editing),
  writes the line and opens ⌘L's picker on the row (`editor.connectPicker?.open(on: ConnectEnd(shape, part: row), returningKeyboardTo: field)`),
  the shape still edited and the keyboard back on the line as it closes; once the pick's commit settles (`LineRowsService.awaitingReprint`,
  told by `documentDidSettle`; `LineField.onFocus`), the row's line is printed again, with the key the pick drew (`LineRowsView.reprint()`,
  nothing written where the line holds a draft); only a pick that made a connection waits for it (`ConnectPickerHost.isPicking` when the keyboard comes back,
  `didPick` after), so Escape, or a refused pick, leaves the line as it was and no later commit prints it again;
  the menu bar's Connect while a row has the caret does the same (`ConnectPickerHost.connectsEditedRow`),
  and ⌘L pressed again in the picker's field does nothing; on the title or an empty waiting line, editing ends and the picker opens on the shape,
  as Connect does.
  LineRows imports Connections for it.
  Return in the title goes to the waiting line, Tab and ⇧Tab on, Escape out.
  A press on the title's chip (or VoiceOver's) from a row writes the row and makes the title the stop (`TitleField.began`), so Tab and ↓ go on from it.
- **Lines of what a row doesn't hold** (K14): `LineCardLine.list(_:grammar:get:writing:)` is a card's list of lines whose values the row doesn't hold (an
  endpoint's connections, each its arrow): `get` reads them (from the board), and when a line of them is left changed the card hands the lines' values to
  `writing`, which writes them in a step of its own it names (the row isn't written, `LineCardText.writesApart`),
  told with them how many lines had words and read to none (`unreadLines`: a name mistyped),
  so a write can refuse rather than take a value out for words that don't read; false refuses (the shape shakes),
  what was typed staying as a refused row's line does.
  The engineering kit's endpoint card's "relations" ([engineering](engineering.md)).
- **A row's card** (`Card`, K7). ⌘↓ in a row writes its line (the waiting line with words becomes its row first) and shows the card the kind gives for it
  (`LineModel.card(of:in:)`, a `LineCard`: a `LineCardHeader`, the row's name and mark, and its lines,
  and a `width` where the kind's values are longer than the usual card's (an endpoint's, 360;
  it hangs under all of the row, what the kind draws under its own line with it (`PartFrame.whole`);
  a card is never narrower than the row it hangs from as the shape is laid out now (`LineCardView.size(in:)`, followed as the row widens: tables 7),
  and a field without the keyboard shows its text from its start, cut short of the card's edge between two characters and ending in "…" where it runs past it,
  as every cut text does, `isCut(_:)`, connect 19 to 21; only the one with the keyboard slides to its caret, whole), `LineCardLine`:
  `.field(label, grammar:, get:, set:)` words in a grammar of its own, one line; `.toggle(label, get:, set:)` said yes or no;
  `.choice(label, options:, get:, set:)` one of several, the first shown faint while none is held; `.list(label, grammar:, get:, set:)` lines, a value each),
  in a core `CanvasCard` hung from the row's rect (`LineCards`; its id `LineCardID`, the shape and row; no step of its own;
  `returnsKeyboardTo` the row's field), its first stop with the keyboard, VoiceOver's popover "Details of customer_id".
  It follows the row as each commit settles (`LineRowsService.documentDidSettle` asks `cards.follow(changes)`: moved under the row's rect now,
  its lines shown as the row holds them, a line with the person's words in it kept, its header asked of the kind again, so its mark,
  its name and the label VoiceOver hears, `editor.setCardLabel`, follow the row; every commit reloads it, since a line reads what other shapes hold,
  and the host lays it out again only when its lines changed in number) and as the session lays itself out with nothing written (a waiting line opened above the
  row, `setInputs` asks `follow(nil)`: moved only), and closes as the row goes, and as every card closes (editing ends, an undo, a press elsewhere).
  Its view (`LineCardView`, the pop-up; its lines a `LineForm`, whose public face, `LineFormView`, tests read: `stopNames`, `focusedStop`, `value(of:)`,
  `field(of:)`, `go(to:)`, `menuPresenter`) is a stop a line, a list's an item each: a `LineField` for words (its looks,
  offers and light as a row's line has them,
  in the card's inks, `LineCardStyle.lineStyle(from:)`), a `LineCardControl` for a toggle (a checkbox to VoiceOver) or a choice (a pop-up button;
  its options a menu, the current checked).
  Keys: Tab and ⇧Tab round its stops; ↑ ↓ between them, staying at the ends; Escape, ⌘↑ and ⌘. write the line and close it,
  the row's line with the keyboard back; ⌘↩ writes it and ends editing; Return in a field is done with it (`text-return`: written,
  the row has the keyboard back), in a list writes it and opens a line below (on an empty one, done: `line-return`), and ⌫ on a list's empty line takes it out;
  Space and Return toggle a toggle and open a choice; ⌥↑ ⌥↓, ⇧↩, ⌘L and ⌘↓ do nothing there.
  Each line commits as its stop is left (a toggle and a pick at once, a line left as it was shown nothing):
  the row the line's `set` makes from the row as stored, written over it as a row's line is (`LineSession.commitCard`, a `CardCommit`:
  one step the kind names by what changed, announced, the row's line printed again), a refusal shaking the shape and keeping what was typed where it is,
  as a row's line keeps its draft (Tab and ↑ ↓ go on with the words still in the line, Return stays; Escape, which the row's own does too, goes).
  A card closed while a commit is being delivered (`canTransact` false) writes its words a turn later (`editor.scheduler`).
  A list's line left empty goes, and so does a line Return opened and nothing was typed in; the keyboard lands on the line it aimed at,
  found again by what went before it.
  A toggle or a pick is spoken after the step's name ("null yes") unless the step's name says it already:
  the kind names the step there and the step back apart ("Deprecate Endpoint", "Undeprecate Endpoint"), so it is said once (U11, UX walk 4 W-evolve-13);
  a choice picked at the option shown while none is held writes nothing.
  VoiceOver reads the lines in the order the keys walk them (`accessibilityChildren` is the stops). ⌘↓ on a line the file refused opens no card:
  the card would write over the draft.
  `LineRowsService.openCard(of:)` is the way in for a "›" drawn elsewhere: the shape edited at the row, its card shown.
  A kind that asks (`showsCardChevron`) gets a "›" the session draws at the right of the row with the caret, whose row has a card (room kept for it,
  `LineRowsStyle.chevronRoom`), a click on it opening the card as ⌘↓ does, and a button for VoiceOver after the line, "Show Details".
- **The form apart from the card** (`Form/`, `LineForm`): a card's lines, their stops, keys, drafts and commits, are one view that knows no pop-up.
  What it is in is its `LineFormHost`: it says what is stored, writes what is changed, and takes a key past the form's ends (`passes(_:)`, where `goesOn`).
  The card on the board is one host, and a full page's rows, its shape's own lines and its waiting line are three more, so a line behaves the same in all.
  Its look (`LineFormLook`) is the host's: on a page the lead line is larger, and the lines with nothing in them are names in one quiet row at the foot.
- **A full page** (`Page/`, [full page](full-page.md)): `x.fullPage()` gives a kind of rows a page, a form a row.
- **The width while typing.**
  After each change to a row's or the waiting line's text the session asks for the shape to be laid out as wide as the line needs (the text,
  the row's text inset and trailing inset, the field's slack),
  never narrower than it stores nor past `widestLine` (past it the line slides in its clip as before; a line whose words go over, above,
  no wider than they make the shape, then taller), through `LineRowsLayout.width`, a layout input `LineRowsService` provides (so a commit mid-session keeps it,
  as a fold is kept): nothing written, no step; nil again on the title and as editing ends.
  The kind reads it in its `laidOutSize` (`max(stored, width)`), so bounds, culling, its row rects and the arrows bound to them follow (T2 panel 3:
  `updated_at timestamptz default now()` whole in products as it's typed).
  A change of that width pans the view by as little as keeps the caret and the rest of its line, to the line's end, in the clear view (`EditContext.keepInView`,
  `keepCaretInView`), as a text editor scrolls to its caret: a long line typed into a table by the inspector's edge is never typed blind under it (U11,
  UX walk 4 tables-4-1).
- **The width at rest** (U1, apis 17, tables 30, paste 03): a kind's definition may say how wide its rows read whole at rest (the core's
  `ReadsWhole.wholeWidth(of:in:)`,
  asked of the shape's record, so a kind may keep more of it whole than its rows; at most its own widest; nil by default).
  A commit that leaves the shape narrower writes that width in the same step (`Transaction.widenToReadWhole`, never narrower,
  held to `widestLine` where the kind has one):
  `write` (a typed line, the card, rows selected on the canvas; public, so a kind's other writers of a row go through it), rows pasted or dropped into a shape,
  and a take-out's new shape before it's placed (`Registry.widened(toReadWhole:in:)`);
  `write` and rows dropped into a shape say so to the transaction (`widenedByWords`),
  so a shape that widens to read what was typed makes room to its right as one that grows taller does below ([containers](containers.md)),
  while a width given by hand moves no neighbor.
  So what was typed reads whole once the caret leaves, and the shape doesn't jump narrower; the width while typing then has nothing left to do.
  While a typed line lays the shape out wider than it stores, or the waiting line taller, the core paints and hits it above what it overlaps and no other
  shape's pill is drawn in its room (U4, [editor](editor.md)), so a shape put down beside it never covers its rows; a wide typed line still moves nothing.
- **Folds** (`Folds`).
  `RowFolds` (a service, `editor.rowFolds`) keeps what the person asked each shape to show, never which rows are hidden,
  so rows added or taken out need nothing done: `RowFold`, `toMarked` (⌃⌘↑) and `closed` (headers shut: an API's path prefixes, K12; ⌃⌘↑ closes every one, K17),
  and, never remembered, peeks (`peek(_:of:)`, `release(of:)`: rows shown in place though folded; rows dragged into a folded shape are dropped with it unfolded,
  the step told what it showed folded (`Transaction.restedAs`) so its push is for all it shows now, and folded back (`restore`) if the move is refused: U7,
  review R9) and Find's peeks (the rows whose texts hold hits while Find is open, `FindState.rangesHit(of:)`, heard through `whenResultsChange`,
  laid out again once the change settles; a kind may keep a row folded whose hits it draws elsewhere, `LineModel.peeks(_:at:of:hitAt:)`, true by default:
  an API's endpoint hit only in its group's prefix, drawn on the header, E8 panel 3).
  The lines a folded shape shows are `RowsShown` (`RowsShown.make(rows:fold:marked:peeked:)`, pure):
  a closed header's rows hidden behind it with their count (`.header`; an open header's rows all shown, whatever the marks), then, folded to its marks,
  the rows under no header that its kind marks, the first two of those (`unmarkedKept`; of the first block's, where there are two) where none is marked,
  each peeked row in its place, and a "+N ›" line last for the rest (`.more`); `line(standingFor:)` is a row's own line,
  its closed header's or the "+N ›" line's; nil where nothing is hidden.
  It is a provided layout input, `LineRowsLayout.shown` (`registrar.layoutInput`, answered by `RowFolds.shown(of:in:)`), never a set one,
  since a set value reads nil for a shape its transaction changed: a commit to a folded table keeps it folded, and a mid-transaction reading lays it out folded.
  Kept per shape for the editor's own reading while `editor.revision` and the folds' generation stay, so a frame reads it once a shape.
  The kind lays itself out (`LaidOutBox`) at the height of its shown lines, draws them, and puts a hidden row's part rect at the line standing for it,
  marked not shown (`PartFrame.isShown` false: a shown part is its own line, so the ports' search by height halves `PartFrames.shownFrames`,
  the shown ones in reading order, never the hidden ones that stand at one line out of row order; ↑ ↓ on a key's end and a drop on "+N ›" meet shown rows only),
  so its ports, an arrow bound to it (drawn together with the others standing there: Bundles, below) and Find's rects follow; bounds,
  culling and the minimap follow the frame.
  A fold settles nothing: unfolding may overlap a neighbor (accepted).
  Editing a folded shape shows every row (the provider answers nil for the shape being edited; the session tells `RowFolds` as it starts, `editingWillBegin`,
  and `editingDidEnd` lays it out folded again).
  A press that began the editing was made against the fold: the session reads the lines the shape showed folded (`foldedLines(of:)`,
  which ignores the editing) and finds the row pressed there, and a press on "+N ›" is the waiting line.
  A key drawn or deleted is a table's mark: the kit's key index tells `marksMayHaveChanged`,
  and a table folded to its marks is laid out again once the commit settles.
  No step, no write, no `ChangeSet`: a fold is a view.
- **Fold Rows and Unfold Rows** (`.foldRows` ⌃⌘↑, `.unfoldRows` ⌃⌘↓, `RowFoldsSection` in View, run when idle so a row's text keeps the keys):
  on the selection's shapes written as lines, or, with nothing selected, every one on the board shown. ⌃⌘↑ folds a shape as far as it goes (`foldAsked(of:)`):
  to its marks and every header closed (E8: an API's groups each a closed header with its count), and ⌃⌘↓ lets the whole fold go;
  Fold Rows is on while one of them isn't folded so (`isFoldedWhole`), Unfold Rows while one is folded.
  Announced by what changed (`fold(_:)` returns the shapes it folded: not those already folded): one that now hides a row by its counts ("products folded,
  2 of 40 columns shown"), or by its groups where it closed headers ("orders API folded, 7 groups closed"), several by their number ("12 shapes folded"),
  none hiding a row "Nothing to fold"; Unfold Rows as much (`unfold(_:)` returns those it unfolded): one by its rows ("products unfolded, 40 columns shown"),
  several by their number ("12 shapes unfolded"), none "Nothing to unfold" (U11, UX walk 4 W-evolve-13: it said a bare "Unfolded").
  The "+N ›" line opens with a click anywhere on it, and a closed header with a click on its chevron only (a face, Selection's `shapeFaces`:
  `LineRowsContribution.opener`, the part of a header's line up to where its words start; a click on a closed header's words selects it as an item,
  and → and Space open it; a drag still moves the shape); both are parts of the shape the keys reach (`forShapes(adopting: .lineRows)`'s `shapeParts`,
  "FoldLines": ⌥Tab, then Return or Space; a part's id carries the fold's `epoch`, +1 for each fold, unfold or line opened,
  so the focus on a "+N ›" the keys opened is not the next one the shape draws; titled "37 more columns", "/orders, 4 endpoints hidden");
  "+N ›" shows every row its marks' fold hid (`openMore`), keeping closed headers.
  A selected row a fold hides shows as the line standing for it selected (an item's `stands`, below), and comes back as itself as it's unfolded.
  What Unfold says counts the rows that are entries, never a header's ("67 endpoints shown"), as a fold's "of N" does.
- **Remembered.**
  `RowFolds` saves its folds as a core view value (`ViewValueKey<SavedFolds>("line-rows.folds")`, [editor](editor.md): the ids folded, the latest last,
  those only headers closed and each one's closed headers, so a thousand encode in a moment): the shapes in the file, the latest `savedLimit` (2,000) folded,
  written at every fold and as a folded shape leaves or comes back to the file (an undo brings a deleted table back folded: what's kept in memory isn't pruned);
  read as it's made and again when the host hands back what an earlier session saved (`viewValuesDidChange`), laying out every shape whose fold that changes.
  `BoardDocument` keeps them in the view memory on this Mac ([boards on disk](boards-on-disk.md)).
- **Bundles** (`RowBundles.swift`, K17, E8; the plan's departure 8): LineRows, which knows what's folded,
  provides Connections' `ConnectionBundle` ([connections](connections.md)) for the connections at shapes written as lines,
  and Selection's `SelectionUnits` from it.
  `RowBundles` (a service) works out each such shape's part from Topology's literal connections at it (`edges(of:view: .literal)`, the connector's carriers),
  the lines its fold shows (`LineRowsLayout.shown`) saying where each end stands: a row's own line, the fold line standing for it,
  or the shape as a whole (a shape not written as lines, a pill among them, is met whole whatever row its binding names,
  unless the pill is a mirror of a shape with rows, which lends them where it draws them: [references](references.md);
  and a shape written as lines is never edited through a mirror, `Editable.editsThroughStandIn`: the editor reads and writes the board shown only).
  Connections with both ends standing at one place share a path, whichever way each runs: those of one channel running one way with an end a fold hides are a
  bundle, the first in the document's order its lead (counting them, standing at the fold's line) and the rest its members; the rest of them, and the leads,
  take a slot each, one running the other way from the path's first the mirror of its slot (its bow is across its own chord: review R23,
  a call and its callback).
  Connections' ends at one side of a row, whichever shapes the other ends are at, are gathered there (`RowGathering`, `RowGatherings.swift`, pure:
  the order their lines leave it in, those that go up and come back nearest first, those that run on to a shape beside by height,
  those that go down and come back farthest first; marked ends take a place each, in a column from the outside in, up to `Fan.mostPlaces`,
  more one place for each mark, and the row's shape says so, never each far shape: no two fans at a row that don't know of each other,
  and each side of a row counts by itself); the unmarked ends of different far ends part there (`parting`, ordered by where those are, top to bottom,
  with `parted`, the stack their pills make out from the row: the one whose far end is farthest above or below the row first, then the rest;
  a fold's rows at one line part as one; kept whether or not a fan slides their pills here, a call and its callback between the same rows are two places,
  in the order their slots bow them (the other way, a head came in where the other line left), and marked ends with no place of their own,
  one alone or many alike, hold the row's middle among them: UX walk 3 evolve-5, walk 4 evolve-1, tables-2;
  a row's height in the stack is where its kind puts its line in its box, never a layout, which only the board shown has,
  so a capture stacks as the window does; a connection parting at both its ends is drawn by the start's, whichever shape was worked out first: review U12-C1,
  C7).
  Connections with both ends at rows of this shape are loops (`ConnectionBundle.loop`, G32; their ends gathered at their rows like any other; one slot,
  never a bow): `around` is the loops whose spans of lines overlap theirs and come first by span length and the board's order,
  and any other connection's end at a row from their first to their last on their side; a loop leaves by its start's place (`parting`) and comes in by
  `arriving`; a closed header's two rows are one line, a loop of one line.
  Connections between the same two shapes at rows of both have a `run`: their order top to bottom at the shape on the right (UX walk 4 tables-1),
  and `runMarks`, the marks the run ends with at each shape (each shape's partial asks `ConnectionLooks` of its runs once and says its own side's,
  where it knows the fans; the join merges both sides), which Arrows turns its narrow gap's columns past (U13, UX walk 5 tables-1).
  Connections with their other end at one place and theirs at different lines of this shape are fanned at that other end, in their lines' order (at a row,
  only the unmarked ones: a marked end is placed by the row's shape).
  Sides are read from the shapes' boxes for every end (`drawnSides`), the one rule for rows and for a whole end's entry.
  Unmarked ends that come from rows to one side of a shape met whole have a place there each (`landings`; `RowLandings`, pure, over Geometry's `Spacing`):
  ordered as they'd leave a row (`RowGathering`), as near level with their rows as they go, at the rows the shape draws (a mirror's,
  its original's) clear of those other lines end at, or down its side where it draws too few, a row (24) apart and never under `least` (16);
  where the side can't hold them all they have none, and come in at one place.
  So a shape not written as lines (a note, a frame, a reference) has a partial too, of landings alone,
  worked out when a shape written as lines that a connection joins to it is (`Partial.meets`) and as it is moved, resized or laid out anew (`reads`,
  `shapesDidChangeLayout`).
  A connection to this shape as a whole comes in at a row (`entries`; a kind with a line of its own, `LineModel.fixedLine`, an API's server, gives none,
  nor `landings`: it is met at that line, `LineRowsContribution.hasOwnLine`; a kind without a fixed line says so itself where it has such a line,
  `LineModel.hasOwnLine`, a class's strip above its methods) clear of the rows other connections end at on its side (sided by Connections' `PartSide`,
  the one rule Arrows draws by: rows by the boxes at rest, the far end's facing, a shared container's flip,
  read as the connector reads it (a shape with parts only, `Connectables`), and a whole end joined to an overlapping shape's row at that row's side,
  the far end's whole shape aimed at as it is drawn, by its bounds laid out: review R40; the shared container and the far ends are `reads`,
  so a database resized or a table moved works the sides out again, review U9-R6).
  Their parting (one row's connections to different far ends) orders those ends by their places, ties by the board's order and then the line,
  never a set's order (review U9-C6): none where the first row is clear already (the kind's own entry), else the first row with no taken row beside it,
  from the end its other shape is toward (the last row first when that shape is below), else the first not taken.
  Each connection's answer joins its ends' parts (`shapesOf`, so a frame asks a dictionary).
  Worked out lazily for the board shown as first asked, then again, once the change has settled (`onceSettled`),
  for the shapes written as lines a change reaches and those at their connections' other ends (a topology change's touched shapes; a commit's changed,
  added and removed shapes; a fold, peek or editing begun or ended, which `RowFolds.whenLinesChange` tells): O(their connections).
  The connections whose answer moved are laid out again (`connectionBundlesDidChange`); mid-transaction the provider answers the committed answer unless the
  transaction changed the connection.
  Another board or file is read afresh as first asked.
  A press on any connection of a bundle selects all of it (`selectionUnits`), so Delete then takes them and names them ("Delete 9 Arrows", Selection's).
  It works on every board of the file a layout reads, not the board shown alone (`BoardState` a board, read when first asked,
  `editor.file[board]` for one not shown; a fold keys by shape id file-wide, so a capture,
  a preview or `--on` of another board draws its bundles as its own does): a commit that reached other boards (`ChangeSet.boardsReached`) drops what is read of
  them and lays their connections out again, a board switch drops all, and a change to the shape at the far end of a whole end's entry (`readers`,
  a shape not written as lines among them, a pill) works the shape out again.
  A connection a fold has just bundled that was selected alone is selected with its bundle (the selection setter takes a member's unit:
  `Selection`'s `holdingUnitsOfMembers`), so what holds the selection is always drawn and spoken.
  Mid-transaction a connection the transaction changed keeps its answer while its ends are the committed ones.
- **Rows as items** (`RowItems.swift`, K8; Selection's `ShapeItems`, [selection](selection.md#items-inside-a-shape)).
  Every kind written as lines lists its rows as items of its shape (`shapeItems(named: "rows")`): the lines it shows, each row, and, folded,
  its closed headers and its "+N ›" line (`MoreLineItem`), each of those an item that `stands` for the rows it hides (`outline` `.closed`;
  a header shown `.open`), so a selected row a fold hides shows as that line selected and an unfold gives it back;
  an item's rect is its part's (`ShapeGeometry.parts`) or its line's, its title the grammar's `spoken`,
  worked out when asked (listing 500 rows costs their rects).
  What the keys do to them is LineRows' (`ShapeItemActions`): ⌫ deletes the rows selected (`LineModel.write`, the kind's counted step,
  "Delete Column and 1 Arrow"; the row after the last is selected next, else the one before), ⌥↑ ⌥↓ move them as a block (`moveRows(_:of:by:)`,
  one step a held key, "Move Columns"; what a key acts on is the selection's `acting` ids: a line that stands for selected rows a fold hides gives those rows,
  never the line, so ⌫ on a selected "+N ›" or closed header does not take rows nobody selected),
  Return and a click on the only selected one edit it (`LineRowsService.edit(_:of:at:)`: from the click's point, else at its line's end; a "+N ›" line opens),
  → ← and Space open and close a header or the "+N ›" line (`RowFolds`), heard as which and how many ("/refunds opened, 6 endpoints", "/refunds closed",
  "37 more columns shown": `Folding.toggled`), the same for a click on the line's face.
  A closed header's item says it's closed and what it hides ("/orders, path prefix, 4 endpoints, closed": the count said once,
  where the kind's words count already), and heads its rows (`ShapeItem.heads`).
  The fold's face on a closed header is only its opener, the line before its words where the kind draws its chevron (`LineRowsContribution.opener`:
  the text inset and the kind's indent); a click on its words is the item ladder's, selecting it (U8, W-evolve-3).
  Return on a row selected as an item, and a click on the only one selected, edit it (`LineRowsService.edit`), and Escape,
  ⌘↑ or ⌘↩ out of a row so entered select the caret's row again (`endsOnRow`; a session begun on the shape ends on the shape, the waiting line too).
  The selection's menu (`RowsMenuGroup`, `.after(ShapeMenuGroup.self)`, a `MenuItems` made as it opens) offers their take-out with rows selected,
  one step ("Move Columns to New Table", "Move Endpoints to New API": `moveRows(_:of:to: .beside(_:))`), named from what moves (a lone header takes its group,
  so its item is "Move Endpoints to New API", as the step is: R38).
  A press on selected rows dragged past the threshold drags them (`drag`: the selection's `acting` rows, below), and a row's lead (`lead`:
  where the kind's `LineModel.lead` says, a column's gutter mark, an endpoint's method chip) is pressed before faces on the shape selected or not: dragged,
  that row at once; clicked, a level at a time (the row selected only on the shape that was the only one selected before the press,
  which itself selects the shape: `RowItems.clickLead`).
- **Rows as wholes** (`Moves`, K8).
  `editor.moveRows(_:of:to:coalescing:)` is the one move: a `RowPlace`, `.into(shape, before:)` (the same shape reorders, the rows a block before `before`,
  a place inside the block no move; another shape of a kind that takes them, `LineRowsMoving.takes`, its own kind),
  `.board(origin:)` or `.beside(shapes)` (the kind's take-out, a new shape under a new id, put down at the point or where Insert puts one,
  the core's `insertionFrame(of:beside:)`).
  One step named from the noun (`RowSteps`: "Move Column", "Move Columns", "Move Columns to New Table"), all or nothing (`transactWhole`:
  a read-only source or target, a container that would take the new shape read-only, a read-only board refuse it, and what was tried shakes).
  A row keeps its id, a new one only where the target holds it already (`LineModel.renaming`);
  between shapes what's bound to a row is bound to it where it went, and `PartsMoved` hears it, through the core's `moveParts` (never `removeParts`:
  nothing bound to a moved row goes); a new shape is settled where it lands (into a database), selected and brought into view,
  its name typed at once where the kind says (`takeOutEditsTitle`), what's typed the same step (an undo group);
  otherwise the rows end selected as items of their shape (unless it's edited).
  `moveRows(_:of:by:)` is ⌥↑ ⌥↓'s: past the row shown before the first or after the last (a folded shape's hidden rows are stepped over,
  so a press changes what it shows, and a row goes past a closed header's rows whole), nothing at the ends and no step there.
  A header goes with the rows it heads in every move, a copy's and a cut's (`rowsPayload`) as a drag's, a take-out's and ⌥↑ ⌥↓'s (`withGroups`:
  those after it up to the next header, open or closed, whatever the fold), and ⌥↑ ⌥↓ with one in the block passes a whole group,
  above the header before it or below the group after it, none past the first or the last (rows under no header above the first group stay above it);
  what stays selected is what the person selected, a header alone, so a held key's presses are one run (`RowMoveRun`).
  A block of only headers (a path prefix with nothing under it) is named by the kind's `headerNoun` in every step ("Move Path Prefix", "Cut Path Prefix",
  "Move Path Prefix to New API"), in the menu's items ("Delete Path Prefix") and in what VoiceOver hears selected, else by its noun (`LineNoun.naming`,
  the one place rows are named).
  Every move goes through the kind's own changes, so what a row says by its neighbors goes with it (an API's endpoint its full path,
  [engineering](engineering.md)): what moves (the carrier: a copy's, a cut's, a take-out's,
  a drag's) is the shape with the rest taken out as `applying(.delete)` takes them, and so is what's left behind;
  rows put into a shape go as `placing(pasted:at:among:)` places a paste, each change through `applying`;
  a reorder is `LineModel.reordering(_:to:in:)` (a plain block by default), and one that changes nothing makes no step.
  A refusal shakes what the transaction heard refused and what the body names (the source, the target, a container that would not take the new shape),
  never the shape not yet there.
- **Rows on the pasteboard** (`RowsPayload.swift`).
  A board file (`BoardCodec`) of the source's record holding only those rows, untitled, under the source's id (the carrier, `LineRowsMoving.carrier`),
  and the arrows that go with them, under `RowsPasteboard.type` (`com.example.InfiniteCanvas.rows`), a cut's token beside it (`cutType`),
  and the rows' lines as text (`.string`, a line each, as typed).
  The pasteboard is the editor's (the core's `editor.pasteboard`, Clipboard's: [host slots](host-slots.md)),
  so the line editor and the canvas share one and a test's is its own; with none, rows go on none.
  Text pasted in a line, and in a line of a row's card, is read from it too (`LineField.pasteboard`, which both hosts set):
  with none (a plugin list without Clipboard) AppKit pastes a line as it does anywhere, and no block becomes rows.
  `copyRows(_:of:)` carries the arrows the rows start (Topology's edges as their carriers emit them, `isConnection`, the source part a row's),
  never those ending there; `cutRows(_:of:)` carries every arrow on the board bound to a row (but read-only ones) and deletes them with the rows,
  one step counting them ("Cut Columns and 2 Arrows", `RowSteps.cut`; the core's take-along for the rest),
  and the keys that reach a row through a pill on another board (`FarArrow`, each with its board,
  `RowsPasteboard.farType` beside the rows) that the core's `removeParts` deletes there (kinds that take bound shapes:
  a far binding of another kind is let go of as a delete lets go of it, bound to the pill as a whole, and a paste cannot give the row back);
  the pasteboard is written only once the cut has committed, so a read-only table or board that refuses it shakes and leaves what was copied;
  `pasteRows(_:to:)` lands a payload as `moveRows` lands rows ("Paste Columns"; out on their own, a cut's "Move Columns to New Table"):
  a cut's paste is a move while neither the shape the rows were cut from nor the one a first paste put them in holds them (`RowCuts.landings`,
  by the cut's token, each shape looked up file-wide, so a cut undone and pasted on another board is a copy (U7, review R3),
  each shape's rows read as its own kind reads them; a `/new-version` twin holding the same row ids is no paste) (`moveParts` from the carrier's addresses,
  so what names a row by its address hears `PartsMoved` (a mention names a row by its path, so it follows by itself;
  a pill for a row that stands alone is References' handler's; tested over the strap fixture's log),
  its arrows back under their ids where the file doesn't use them, the keys from other boards put back on their boards through `Transaction.insert(_:on:)`,
  bound as they were, while that board still holds the pill, and `moveParts` then follows them to where the rows went), else copies (arrows under new ids).
  An arrow bound to a row that is gone since is bound to its shape as a whole (as taking the row out does).
  An arrow whose other end isn't on the board (rows pasted on another board than their arrows') comes back through a pill there for that end,
  in the paste's step (K14: Connections' `reachingFarEnds`, which can place one through Draw where LineRows can't, References being beyond its rung:
  a key through a pill for its table, the column on the binding; a call through a pill for the endpoint itself;
  an end bound to a pill on another board read as what the pill stands for, straight to it where it is on the board shown, else through a pill here: U7,
  review R10), when the rows land in a shape on the board shown; one no pill may stand for as it is (a private shape),
  or rows landed out on their own in a new shape, is left out and said ("2 Arrows left out", `RowSteps.leftOut`, announced with the step).
- **Rows dragged** (`Moves/RowDrag.swift`, K9, T4 panel 3 and T5 panel 3).
  `RowDragSession` is the session `drag` and a lead start (nil for a read-only source, whose rows don't leave: the press then does what it would,
  as a press on a locked shape does: an item's press hands over to the translation, which refuses and shakes,
  and a lead's does the same without selecting its row or clicking on release).
  Each event finds the shape under the pointer of the rows' kind that takes them (`editor.shape(at:where:)`,
  the spatial grid) and the gap among the lines it shows nearest the pointer (found by halves;
  a gap past a closed header's or the "+N ›" line's line is past all it stands for), then works out where the rows would land there through the same closures
  the release runs (`reordering`, `inserting`), kept while the target, the board's revision and the gap stay, so the line is drawn where they go,
  not where the pointer is (an API places an endpoint under its header), and a gap inside the block, or one that changes nothing, is no move.
  Nothing is written until the release.
  While it runs the rows are drawn faded where they are (`LineRowsLayout.faded`, set on the source, a look the kind reads as it reads `focused`,
  at `RowDragStyle.fadedOpacity`), the drop line is 2 view points of the selection's color across the target's line at the gap (`RowDragStyle.lineInset` in from
  its sides), the target is the editor's hint (`hintedShapeID`), and the rows' carrier is a ghost, a card at the pointer's right (`RowDragStyle.ghostGap`),
  its first line level with the pointer (the core's `Session.ghosts`: drawn opaque, as one layer at `Style.ghostOpacity`, bare of overlays,
  laid out where it is), and the drop line ends where the card begins, so it never strikes through the rows in it; it scrolls at the edges (`scrollsAtEdges`),
  and Escape changes nothing.
  Zoomed out (`editor.drawsSkeletons`) the kit's skeleton bars of the rows taken are drawn at the faded opacity too (`KitRows.fillFaded`),
  and a lead is no lead (a press there moves the shape: the marks aren't drawn).
  The release is `moveRows`: into the target before the gap (a folded target unfolded as they land, so they stay in sight), or, off every shape that takes them,
  onto the board, the kind's take-out with its top-left where the ghost's is.
  Over a read-only shape that would take them nothing is hinted or lined, and the release shakes it (`refuseChanges`) and writes nothing.
  Every drag has its keys (keyboard navigation's principle): within a shape ⌥↑ ⌥↓; into another, ⌘X then ⌘V on one of its rows; out on their own,
  ⌘X then ⌘V with a shape or nothing selected, or the selection's menu's take-out as one step.
- **Take-outs of another kind, shapes that are their row, and leads that act** (K16, the `endpoint` kind: [engineering](engineering.md)).
  A kind's take-out may be a shape of another kind (`LineModel.takeOutShape`: one endpoint of an API is an endpoint of its own, under the row's id,
  so `moveParts` binds what was bound to the row to it) named by the kind (`takeOutStep`, "Take Out Endpoint", wherever the take-out is named: `moveRows`,
  the selection's menu, a cut's paste out, `CanvasEditor.takeOutStep(of:noun:count:_:)`); such a shape isn't named at once (`takeOutEditsTitle` holds only for a
  take-out of the kind's own), and a drag's ghost is that shape while the rows would go onto the board (`RowDragSession`'s out ghost,
  its first part level with the pointer).
  A kind may be one row standing alone (`goesWithItsRows`, the erased `LineRowsMoving.goesWithItsRows`): it takes no rows and has no take-out (no board drop,
  no menu item), and when its row goes the shape goes, after what was bound to the row has followed it,
  and what named the shape as a whole follows the row too (`landRows` hands `moveParts` the shape as a whole for a key beside its row's,
  when the shape that goes is of one row, moved out of it there or cut before a paste that moves it,
  so a mention of a taken-out endpoint as a whole names its row in the API, on any board, and a pill for it stands for the row: U10, review U6-E2;
  `landRows` deletes the source once `moveParts` has run; a cut deletes it after `removeParts`; the default `apply` deletes it for a delete,
  so "Delete Endpoint and 3 Arrows" counts the shape's arrows); a take-out lands selected whole, not as its row.
  A kind's shapes may take another kind's rows (`takesRows(of:)`, `rows(taken:)`: an endpoint of its own dropped on an API, or its row pasted in one,
  is a row there, placed as a pasted row is); the drag's target is any shape written as lines whose moves take the rows' kind,
  and `landRows` asks `takes` alone.
  A lead may act (`leadAction`, a `LineLeadAction`: a title and a press given the lead's rect): its click runs it after the click's level at a time,
  Space on its row selected as an item presses it (Selection's `pressLead`), and VoiceOver hears it as a button after the row (`leadTitles`).
- **Rows selected whole while edited** (the session's band, K8, T5 panel 3). ⇧↑ ⇧↓ in a row (`LineKey.extendUp`, `.extendDown`):
  the first writes the line and selects the caret's row whole (⇧↑ on an empty waiting line, the row above it), the next draws the run up or down from it;
  the line is hidden (drawn clear, `alphaValue` 0: a hidden view would give up the keyboard and write its draft) and takes no typing (`LineField.isBanded`,
  not editable), the kind draws every row, and the band (`LineFieldStyle.rowsBand`, the accent at a fifth,
  as the paper is the same in both appearances) is drawn behind them; VoiceOver hears "2 columns selected".
  With rows selected whole: ⌥↑ ⌥↓ move them (one step a held key), ⌫ ⌦ delete them (`.deleteRows`, one step, the caret to the row above),
  ⌘C ⌘X put them on the pasteboard (the field's key equivalents and Edit's items, `LineField.onRows`), Escape,
  ⌘↑ and ⌘↩ end editing with them selected as items on the canvas (`LineRowsService.band`, read as editing ends),
  and ↑ ↓ Return Tab go back to a line at the run's moving end.
  A press on the band goes through to the canvas (`hitTest` nil over it), whose press ends editing first, so the rows are items there;
  the release then does what a release on one of several selected shapes does: it selects the row pressed alone, or, with one row banded,
  edits it there (a real press through the window is tested).
  Rows the band selects that another writer takes out (an agent's draw, a delete elsewhere) end it (`documentDidSettle`): the line is the caret's again,
  shown and typed in.
  Edit ▸ Paste is lit while rows this shape takes are on the pasteboard (`LineField.canPasteRows`), as Cut and Copy are.
  ⌘V with rows on the pasteboard that this shape takes (the field's, `.paste`: rows of another kind, a class's methods in a table's line,
  are text there and the key goes on as text's paste) lands them after the caret's row, in place of an emptied one (one step with it),
  or after the rows selected whole, the caret at the end of the last.
  A cut or a delete of the caret's row writes nothing of its line as it goes.
- **VoiceOver.**
  The editing view is a group, "Columns of orders" (the plural noun, of the title); its children the title's field ("Table name"), the fixed line's ("Server",
  its placeholder said while it's empty), then a text field element a row ("Column 3 of 5", its printed line the value, `spoken` the help,
  pressing it puts the caret there), the one with the caret the field itself, and the waiting line "New column"; a move posts the focus change,
  a commit announces its step.
- A rename is heard (U1, tables 43): as the caret leaves the title's field, a name changed there in the kind's rename step (`Editable.editingStepName`,
  "Rename Table") is announced, once; a name typed into the step that placed the shape ("Add Table", which the core announced as it landed) is not said again.
- **What a panel reads of a row** (K15).
  A session sets the core's `editor.editingPart` to the row the keys are on (the caret's row, or the one row selected whole; nil on the title, the fixed line,
  the waiting line), as it sets its layout inputs, so a panel shows the row ([detail panel](detail-panel.md)).
  `editor.lineRowCard(of:)` (`LineRowCard`: the card's header name and each line's label and value, printed as the card shows them: a field's words,
  a list's lines one under another, "yes"/"no", a choice's option or its first) is a row's card as text for what shows it away from the card (the kit's Endpoint
  and Column tabs), through the kind's `LineRowsContribution.card`, which `lineRows(_:)` builds from the model's `card(of:in:)`; nil for a row with no card.

- **Room below as rows grow** (U3; the core's push, [containers](containers.md)): LineRows knows nothing of it.
  A kind that opts in adopts the core's `MakesRoomAsItGrows` (the kit's three do, and the fixture's `Tally`), and every row a step writes (committed, pasted,
  moved in, cut out of another, dropped) that lays the shape out taller at rest pushes what's below it down in that step.
  The session's layout inputs are set values, so the waiting line, the focused row and a drag's fade push nothing;
  the width while typing and RowFolds' every row for the shape being edited are provided, and answer as at rest (`LayoutReading.isResting`: the width nothing,
  the fold kept), so a long line committed pushes only what is under the table at rest and a row committed into a folded table pushes by what its fold gains;
  a fold is provided, the same before and after a commit, and a fold or an unfold writes nothing, so moves nothing;
  nor does editing a folded shape showing every row.
  A row taken out pulls nothing up.

## Testing

- LineRowsTests' `blockTests` (`BlockTests.swift`, over a tally with totals, `Bench(totals: true)`: rows that start with "=", the second block,
  which goes with the entry it names): the gap at rest, folded and with the waiting line in it; where a new line opens,
  and where a total typed from each place goes; a line the kind keeps as no row; an entry retyped as a total and back; ⌥↑ ⌥↓ and drops held to their block;
  a delete taking the total that names its entry, one step; the take-out; a pasted block of both sorts; the fold; the nouns,
  VoiceOver's counts and `->` left as typed.
- LineRowsTests' `roomTests` (`RoomTests.swift`): a row committed pushing the tally below by its line in its step (the waiting line, and ending editing,
  pushing nothing; one Undo taking the line and the move), a long line typed wider moving nothing and, committed,
  never pushing what is under only its widening (it pushes what is beside it right, by as much as the commit widened it), a fold,
  an unfold and editing a folded tally moving nothing, a row committed into a folded tally pushing by what its fold gains, a row taken out pulling nothing up.
  A tally laid out wider while typed is painted and hit above the tally its widening overlaps, back in its place as editing ends.
- LineRowsTests over a fixture kind of its own, `Tally` (`Tallies.swift`: entries `label [count] [tally] [words]`, a name of another tally a reference,
  offers of numbers and the other tallies, lit; no title stop, so it needs no Titles; it marks the entries with a count, and an entry ending in "/" is a header;
  `TallyFindPlugin` gives Find an entry a text, by its id, for `Bench(find: true)`), on a real canvas in an unshown window (`Bench`):
  `foldTests` (`RowsShown` pure: marks, the first two, peeks, a closed header and its count, `line(standingFor:)`; ⌃⌘↑ and ⌃⌘↓ on the selection,
  heights and part rects from the provided input, no step and nothing written, announced; with nothing selected every tally, Fold Rows off once all are;
  a commit and an undo keeping the fold; editing showing every row and the fold back after; the "+N" line by a click and by ⌥Tab then Space, a header by Return;
  a plugin's peek and Find's hits peeking until Find closes; the view value saved without a deleted shape and handed back to another editor,
  an undo bringing the shape back folded; a long line laying the tally out wider and back),
  `sessionTests` (the waiting line laid out and the focused row not drawn; Return committing, opening and ending; Return on a row; step names; ⌥↑ ⌥↓ one step;
  ⌘⌫ then ⌫ one undo; a held ⌫; an emptied line left; Escape, ⌘↩, ⌘↑ and the keyboard leaving writing the draft; ⌘↓, ⌥↩, ⌃↩, `/` and `@`; a pasted block;
  Tab's hops and wrapping; ⇧↩; a locked shape; a press's start), `offerTests` (offers listed and ranked, Tab picking, Return committing, a word typed whole,
  Escape's two levels, the light, `->`, references with two of one name), `voiceOverTests` and `keyWalkTests` (`KeyWalk`: the cycle and the axis,
  every stop shown and named, Escape one level out, `expectMeanings` with `line-return`, ⌘↓ a level in), `cardTests` (the tally's card: a count, starred,
  a color and its notes, a list; ⌘↓ writing the line first, on the waiting line and on a header; the card hung from the row and following it,
  closing as it goes; each line's step, a toggle and a pick at once, Undo; a line left as shown writing nothing; Escape, ⌘↑, Return and ⌘↩; the list's Return,
  ⌫ and an emptied line; offers in a field; a lock ending editing; the header following a count and a rename, and the label;
  a refused line (the fixture takes no entry noted "refuse") keeping its words and shaking, and ⌘↓ on one; a card closed mid-delivery writing a turn later;
  a list's emptied and untouched lines going; a choice picked at none; the pick spoken; VoiceOver, in the keys' order; a waiting line opened above the row;
  `openCard(of:)`) and `cardKeyWalkTests` (the cycle and the axis inside the card, every line shown and named, Escape card → row → tally,
  `expectMeanings` on a card's line).
  Bench gives a card's menus to `menus`, never on screen (`holdMenus`).
- `actionTests` (`ActionTests.swift`, a bare `LineField` in a window: an action listed after the words, Return doing it with its range,
  the words standing for what it made; Tab doing it as Return does, Return never picking a word).
  The fixed line, indents and the "›" are held by the kit's API tests (EngineeringTests' `apiTests`).
- `moveTests` (`MoveTests.swift`: ⌥↑ ⌥↓ on entries selected as items, a held key one step, Undo restoring them selected; into another tally keeping ids,
  a new one where it holds the id, a strap following and `PartsMoved` hearing; out at a point into a corral, one Undo exact in board-codec bytes;
  a read-only target and source refusing and shaking), `payloadTests` (a copy on the bench's own pasteboard, `PasteboardPlugin`: a board file holding only them,
  the lines beside; pasted with ids kept, and again with new ones; a cut taking the strap bound to the row, "Cut Entry and 1 strap",
  its paste a move with the strap back under its id, again copies; out beside the selection with a strap whose far end is gone left out),
  `bandTests` (⇧↓ ⇧↑ and the hidden, uneditable line; ⌥↓ and Escape to items, Escape again to the tally; ⌫; ⌘X ⌘V by keys, each paste a step;
  a press on the band hitting nothing, and a real press through the window; the band ending when its rows go; Edit ▸ Paste lit;
  each move one Undo exact in bytes; a fold-aware ⌥↑ ⌥↓; a strap bound to a gone row; what a paste could not bring back said) and `rowItemTests` (titles as
  spoken, ⌫ with the next selected, Undo, Return; a fold hiding a selected entry and giving it back, → on "+N ›"; the selection's menu's take-out).
  `dragTests` (`DragTests.swift`, the tally drawing a bar an entry and its entries with a count having a lead:
  the drop at each gap and none inside or beside the block; the faded row, the drop line and the ghost in pixels and the hint;
  into another tally and onto the board where the ghost is; Escape; edge scrolling; a folded target unfolding; a read-only one refusing;
  a lead dragging at once and its click a level at a time; a header moving with its entries by ⌥↑ ⌥↓ and by a drag; a read-only source giving no session,
  by an entry or by its lead; no lead zoomed out).
- The kit's own (EngineeringTests' `lineTests` and `rowItemTests`, CompositionTests' T7 walk, T5 panels 3 and 4,
  first minute and a table's row and rows on the canvas in `keyMeaningsShippedTests`) are [engineering](engineering.md)'s.
