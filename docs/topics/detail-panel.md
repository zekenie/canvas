# The detail panel

The detail panel: sections, tabs and status lines (one tab drawn on its own: `DetailTabView`), headers, bindings, read-only shapes, text boxes,
list rows (a row, a group's header, a search field, the list with a highlight in its caller's binding, pages of its own,
a share of the panel's height and a click of its own), the code editor with its completions, board headings (what a board's shapes list is headed by,
from the plugin that names boards), and its takeovers and bands (what it shows in place of a shape's details or over them, from other plugins,
the shipped ones' contributors, and where Escape and ⌘. go, told apart).

Related: [fuzzy matching](fuzzy-matching.md), [table of contents](table-of-contents.md), [find](find.md), [text editing](text-editing.md), [titles](titles.md),
[validation](validation.md), [mentions](mentions.md), [neighbors](neighbors.md), [boards](boards.md), [types](types.md),
[locking](locking.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The detail panel](../plugin-system.md#the-detail-panel).

## Architecture

- The detail panel (DetailPanel, platform, a surface) lays out a header, tabs, sections and a footer;
  plugins fill them with `x.details { DetailSection("…", in: SomeTab.self) { $x in … } }` and `scope.detailStatus` (on the kinds a scope reaches:
  [plugins and kinds](plugins-and-kinds.md)): status lines, the shape's state rather than its settings, in the footer,
  or with `in: SomeTab.self` in a tab that shows only while the shape has lines there (Validation's Issues tab, `ValidationDetailsPlugin`),
  and whose title in the strip follows its worst line's symbol while that warns or errs (`layout.alert(in:)`); a line may carry buttons (`DetailStatus.actions`,
  `DetailStatusAction`s, drawn under it by `StatusList` as a `DetailStatusLine`'s: Validation's issues' Ignore and Show Rule),
  one of which may open a menu, titled with what is picked in it (`DetailStatusAction(_:of:menu:)` of `DetailMenuItem`s: the Calendar kit's, which calendar a
  block is on),
  and two lines are the same when their text, tone and buttons' titles are, and what their menus list, have picked and are of (`==` and `hash` by hand),
  so the panel draws a shape again for a button that comes or goes and not for a closure made anew.
  A tab is a type (`DetailTab`) any plugin may declare, and its `order` (an `Order`, [plugins and kinds](plugins-and-kinds.md)) says where it goes among a
  shape's tabs: by default where it first appears (a kind's own contributions first, then the rest in plugin order: Types' Types tab,
  then Neighbors' Connections, on every shape, always: [neighbors](neighbors.md)); a kind's own tabs are `.first` (a reference's Reference,
  a subboard's Description, before the Types tab a typed subboard has, so a typed subboard's tabs are Description, Types,
  Connections and Style and a typed frame's open on Types), so a feature's tab that its opt-in brings from the kind's own `register`, saying nothing,
  still goes after them; `StyleTab` is `.last`, as a shared tab trails in Keynote; Types' Schema is `.after(NeighborsTab.self)`,
  so a type's panel opens on what is connected to it ([types](types.md)); Validation's Issues, a tab of the shape's state that comes and goes,
  is `.after(StyleTab.self)`, so the others keep their places.
  The report names the tabs a contribution's sections fill, each with its order if it says one
  (`ShapeDetails in Schema after Connections → every shape holding schema`, `DetailStatuses in Issues after Style → every shape`),
  and the registry refuses tabs placed beside each other in a circle.
  A section with no title, one row whose own label says what it is, names its undo steps with `.named("Color")` ("Change Color";
  without it a headerless section's steps are named for the kind): Colors' row in the Style tab, which so costs the panel one line.
  A section whose showing is the shape's state says when with `.shownWhile { shape, context in … }` (Types' Fields:
  while the shape's types give it a field or it holds a value; a reference's Matches: while its query has found shapes),
  asked on every commit beside the status lines, whatever the commit changed, so it reads a service's cached state, O(1),
  and only the sections that have one are asked (found once per kind); a tab shows only while it has a section shown or status lines,
  and the shape's panel draws again only when its record, whether it can change, its status lines or the sections `shownWhile` hides change (`panelsDrawn`,
  debug builds, counts it drawn).
  A titled section few people need is collapsed until the person opens it (`.collapsedUntilOpened()`, as Finder's Get Info keeps Sharing & Permissions folded:
  Types' Advanced, the box that turns off filling a note's fields from its words), then is as they leave it:
  `DetailPanelState` remembers what the person collapsed and opened by key (`isCollapsed`, `setCollapsed`), a section they haven't touched as it starts,
  and a headerless one never collapses (DetailPanelTests' `stateTests`).
  `scope.details { DetailSection<AnyShapeRecord> … }` puts sections on every shape of the kinds a scope reaches,
  over the whole record (`ShapeBinding<AnyShapeRecord>.record`): `registrar.forShapes(holding: ColorProperty.self) { $0.details { … } }`,
  Colors' row on the kinds that have colors, and `forEveryShape`, Neighbors' Connections; a section that shows only in some state says so with `shownWhile`
  (both `ShapeDetails` and `DetailStatuses` take scopes, so a section or a line for every kind with none is refused).
  Beside it is `detailsForEveryBox`, on the kinds whose shapes are boxes (`.adopting(.box)`).
  `DetailCheckbox(_:isOn:)` (a label-hidden `Toggle` and a `Text` that toggles on click, `smallSpacing` apart, the text hidden from assistive apps,
  which read the title as the toggle's) is a `LabeledContent` row's checkbox that reads "Label [] Title" on macOS 14 and 15;
  `DetailShapeRow(symbol:tint:name:detail:detailTruncation:detailCount:place:lines:dimmed:)` is a list row for a shape on `DetailStyle`'s own internal metrics
  (status icon column, 11 pt name, 10 pt secondary detail, cut at its start when too long (`detailTruncation: .head`, for a path; `detailCount`,
  a count after it as a text of its own that is never cut, "+2", the detail cut before it), or, for an address given as `place` (`PlaceStep`s),
  folded in the room the name leaves it, a share of the row at least (`DetailStyle.placeShare`), as every address is (`PlaceFold`, in `DetailPlaceText`:
  boards semibold, an untitled container's name and the marks fainter; the row's width is read by a `GeometryReader` into its state,
  all of it until then) or at its end (`.tail`, for a value read from its start: the issue list's first value), and up to two lines,
  `dimmed` dims the whole row); `DetailGroupHeader(_:count:tint:isCollapsed:isRow:toggle:)` is the head of a list of rows inside a section,
  which folds it (one borderless button, or with `isRow` a plain line, a row of a `DetailRowList`, at a section header's height: a disclosure triangle,
  a dot in `tint` when the list has a color of its own, the title and, if given, the count;
  the caller keeps whether it's folded and leaves the rows out while it is); `DetailSearchField(_:text:list:)` is a field that searches such a list (a
  magnifying glass, the text typed as keyed, nothing corrected, and once there's text a button that clears it, a list row's height;
  ↓ goes into the list its `DetailListHandle` names, and Escape clears the text first); all of them, and `DetailRowList`,
  in `ListRows.swift` (DetailPanelTests' ListRowTests).
  A horizontal's feature is opt-in sugar on `ShapeRegistrar` that contributes to its own point and may call `details`,
  so opting in can bring a tab (Types' Types tab, over `is`; `x.opensBoard(…)` brings none).
  An added property's sections are over its value: `x.details(of: P.self) { DetailSection(…) { $value in … } }`,
  or on `PluginRegistrar` for every shape that has it (scoped `.holding(P)`: the report's `ShapeDetails → every shape holding schema`, Types' Schema tab);
  a kind's own sections and header read added values through `$x.shape`, the whole record (`$note.shape[TitleProperty.self]`), and bind one,
  nil while the shape has none, with `$x[P.self]` (a `Binding<P.Value?>`, as `TitleHeader($x)` does;
  the bindings one `$x` makes of its added properties read back the last write through any of them; on a kind that doesn't opt in,
  it reads nil and drops writes, and `$x.holds(P.self)` says which, so `TitleHeader($x)` on a kind that doesn't opt into titles stops a debug build).
  `DetailCommandButton(command:title:systemImage:)` (or `command:label:`, a view of its own as the label,
  a band's count) runs a declared command (`editor.perform`, on the selection, which is what the panel shows), dimmed while `editor.canPerform` says no,
  titled as the command is (`registry.title(of:)`) unless `title` says otherwise, its tooltip the title and the command's key (Keyboard's
  `registry.help(_:forCommand:)`, which DetailPanel imports Keyboard for; none for a command with no key, whose label says it all);
  **a button that has the keyboard is never disabled under it**: its command may turn off while the keyboard is on it (End Issue Walk in the update that takes a
  band's Done away, a step when a drag begins on the canvas, Issue List when Find opens), and a disabled control that has the keyboard hands it to the window in
  the middle of that update (an AttributeGraph cycle, and with Keyboard navigation on the keyboard left on the window).
  So while it has the keyboard it stays enabled, its press doing nothing while the command can't run (`perform` refuses),
  drawn at `dimmedRow` strength and spoken with the value "dimmed", and it is dimmed for real once the keyboard leaves it.
  It asks AppKit as its body is made (`ButtonKeyboard.holds`: the window's first responder is the control at the button's own place, rect for rect,
  found through a background probe view; a control that only covers it, a list's table scrolled up under the band,
  is not it) and is made again as the window's `firstResponder` moves (the probe's observation, a turn later),
  so it follows `makeFirstResponder` as Tab and a click do; the header's back button is Selection's `.goBack` the same way,
  called and keyed as the command is and shown while its rule says there's a step back (`canPerform(_:on:)`, the rule alone,
  so a press on the canvas doesn't take it away): the panel's counterpart of a menu item (it reads the editor from the panel's environment, `\.detailEditor`).
  A number being typed is committed in `boardWillChange` (`DraftTracker.commit`), so it lands on its shape before another board is shown.
  Sections write only through `$x.field` or `$x.update` (one transaction each, on the live shape, which the binding reads back until the panel redraws;
  a field's writes, one after another, are one undo step, and `$x.update(\.field) { … }` runs with them for a field written through a method),
  bind the narrowest key path, and use `LabeledContent` and DetailPanel's primitives, never their own layout or fonts (the one exception is Types' `FieldForm`,
  which a section places whole on a line of its own under a field's name, the section's full width: one AppKit view in `DetailStyle.textFont` with a layout,
  a text editor and a JSON box of its own, since a form of nested rows needs keys no SwiftUI control gives: [types](types.md)):
  among them `DetailTextArea` (its words' spelling checked as the app's is, `Spelling.app`; with `placeholder:`, and `onCommit:`, which makes Return commit,
  ⇧↩ a new line, and the keyboard leaving commit too, a turn later if the view left the window with it, so a commit captures its service weakly),
  `DetailCodeEditor` (code typed as keyed: monospaced, every substitution, automatic completion, prediction and Writing Tools off; lines never wrap;
  as tall as its lines, from `DetailStyle.codeEditorHeight`, a text area's 76, to what the panel shows; ⌘↩ and the keyboard leaving commit;
  `coloring:` names its runs, `DetailCodeSpan`, and the panel colors them, red only for `.invalid`; `completions:`, a `DetailCodeCompleting`,
  says what can be typed at the caret, UTF-16 in, a `DetailCodeCompletions` out (TextEditing's `CaretCompletions` by another name,
  which a row written as a line offers too: [text editing](text-editing.md)): the `range` a pick replaces, which holds the caret, the `query` typed so far,
  and every candidate as offered, unfiltered, each a `DetailCodeCompletion`, its `label`, `detail`, `insert`, the `selection` within it a pick leaves,
  `reopens` and `isRelevant`; ⌃Space, and AppKit's `complete:` (⌥⎋, F5), opens it in the app's one caret list (TextEditing's) while the text can be written and
  something's offered, else nothing, no beep: under what's typed, each label in the code's font, matched in its semibold, its detail after it,
  VoiceOver saying both, ranked with `FuzzyMatcher` (FuzzyMatching's, as every list ranks) (nothing typed: as offered; else by tier, then `isRelevant`,
  then as offered; what doesn't match left out); while it's open ↑ ↓ ⌃P ⌃N and Page Up and Down move, Return, Enter and Tab pick, Escape, ⌘., ⌃Space,
  ⌥⎋ and F5 close it, ⌘↩ closes it and commits, and the rest is the text's; it asks again after every keystroke and move of the caret,
  and closes once nothing's listed, the caret leaves the place it opened for (the range starts elsewhere), the text is shown from outside or can't be written,
  the keyboard or the window goes, the window resigns key, or what's typed scrolls out of view;
  a pick is `insertText` over the range between two `breakUndoCoalescing()`, one step of the text's undo that the box writes as typing,
  and one that `reopens` opens it again; `onCompleting:` hears it open and close (a pick that opens it again, not at all),
  for what waits on the person's choosing (a type's sync); without `completions`, F5 does nothing and ⌥⎋ leaves the panel: code gets no dictionary words),
  `.detailUpdating(_:)` (read-only and dimmed while something else writes the box; the words go on a status line where the person is, never over the text),
  and `DetailStatusLine` (a tone's symbol or, `isBusy`, a spinner, one width so the text doesn't move, then the text,
  which takes no tone and can be selected and copied (a line whose selected text has the keyboard as it goes hands it back to the canvas),
  with `DetailStatusAction` buttons under it).
  Text that isn't a string edits in a `DetailTextBox(value, height:placeholder:onCommit:make:update:)` (`update` sets the view up again on each
  update, for what its host may change while it is typed in), a box as a text area's (the panel's own,
  `DetailCodeEditor` and `DetailTextArea`, with `onCommit:` or without, are boxes over `PlainTextView`, on TextKit 1 as they always were:
  a text area's words checked as the app checks spelling, a code editor's code never), over the view `make` returns:
  a subclass of `EditingTextView` (TextEditing's: [text editing](text-editing.md)) that adopts `DetailTextContent` (`value`,
  which the box writes to the binding on every change, and `show(_:)`, which the box calls only when the binding changed from outside,
  an undo or another plugin's write: the storage alone, never `didChangeText`, since the board may be applying a step, and then the box drops typing's undo),
  set in `DetailStyle.textFont` (the panel's text, 11 pt), as Mentions' `MentionTextArea` is.
  A box's first text baseline is its first line's (`DetailStyle.textBaseline`, `codeBaseline` for a code editor:
  the box's padding and the font's baseline in its line, `detailTextBox(height:baseline:)`'s alignment guide, since an AppKit view tells SwiftUI none,
  and SwiftUI then lines a row up on its top edge), so a `LabeledContent` row's label sits on the text's line;
  a box in another font than the panel's text passes its own `baseline`.
  The panel's root hears Escape before the view does, and lets it through only to a view holding keys, and drops a draft first (a number being typed,
  a search field's text: `DraftTracker.pending`; the first Escape reverts it and the field stays, the next leaves),
  and ⌥⎋ to a view that `offersCompletions` (a code editor with completions it can write), list or not;
  ⌘. with no list open goes on up and leaves the panel from its root (`onExitCommand`).
  Disabled (a read-only shape's section, `detailUpdating`), a box is read-only and dimmed by its view (`showEnabled(false)`), never by SwiftUI,
  which would take every click over it: its text is still selected and copied, and its clicks land (a pill followed), but it never commits (`onCommit`):
  nothing was written.
  A section reaches a service of its plugin's with `$x.service(S.self)` (a type's `TypeSync`), never the editor, and `$x.shapeID` is the shape a binding writes,
  whatever its value.
  A read-only shape's panel (a locked one, one in a locked frame, or one on a locked subboard's board) shows everything with its sections' controls and its
  header disabled (`editor.isReadOnly(id)`, asked on every commit where the panel's root reads the shape's record, O(the shape's depth),
  and handed to the shape's panel, which never reads the document and draws again only when it changes: a container locked or unlocked,
  the shape joining or leaving one, a lock landing above its board in a commit on another),
  but a section's that changes nothing of the shape (`DetailSection(…).enabledWhileReadOnly()`: References' Go to Original, Neighbors' Connections lists); Back,
  the tabs and collapsing still work.
  The header is a view made from the shape's binding too, `x.details(header: { $x in DetailHeader("…") }) { … }`: a `DetailHeader`,
  or a view of the kind's own built on `DetailHeaderLabel` (its subtitle may be an address, `place:` and `lead:` ("Note · "):
  folded in the header's width less the symbol's column (`PlaceFold`) and always one line, its help the whole `subtitle` while it is folded or cut,
  and what VoiceOver reads the whole `subtitle` always; `DetailPlaceText(steps:lead:room:size:wraps:)` is the line, public,
  whole and wrapped where a panel shows the place in full) (with `DetailHeaderField` for a title renamed in place, an AppKit field, `HeaderTitleField`,
  drawn pixel for pixel as SwiftUI's plain one was, whose field editor is an `EditingTextView` of its own (`HeaderField.editor`, which its cell hands AppKit,
  keeping nothing itself, since AppKit may copy a cell bit for bit) that checks the title's spelling as the app does, since SwiftUI's fields can't be told to,
  and tests still find it as an `NSTextField`; `isEditable: false` shows it as text at full strength, for a title that can't be written just now),
  so every header looks alike, and as the table of contents' does (the window's look, Chrome's `ChromeStyle`, which `DetailStyle` reads: 44 points tall, 16 in,
  the symbol 15 points and dimmed in a 20-point column, the title 13 semibold, and in the window's inspector the title bar's row (below, the title bar's row);
  a chosen tab on the chrome's selected fill, and tabs and text boxes rounded as an item is, 6 points, a box's padding round its text staying 4,
  `fieldPadding`); the panel hands it the kind's name and symbol through the environment, and tests read it back with `layout.header` or `layout.header(as:)`.
  Keep the sugar's closure types unannotated, and never name `Transaction` in a file that imports SwiftUI.
  The window places it: `DetailPanelPlugin` gives `DetailPanelView(editor:onExit:)` as the window's inspector (`registrar.hostInspector`,
  the host's slot for one: [host slots](host-slots.md)), which CanvasUI's `BoardChrome` puts in its inspector's sheet over the canvas's trailing edge,
  as wide as `registrar.hostInspector(width:)` says (`DetailStyle.minWidth`, `idealWidth`, `maxWidth`: 248, 260, 340; the panel sets no width of its own),
  with `onExit` set to `CanvasFocus.take`, which gives the keyboard back to the canvas.
  It says the inspector has something to show while shapes are selected (`shownWhile: { !$0.selectedShapeIDs.isEmpty }`,
  so with nothing selected the window hides the panel, whatever the person chose), that it is wanted while a takeover is active
  (`registry.activeDetailTakeover(in:)`), and that dismissing it runs that takeover's `onEscape`,
  so the window shows the inspector for a takeover whatever the person chose and whatever is selected,
  leaves it as they chose (and as there is something to show) once the takeover ends, and escapes the takeover when the person hides the inspector meanwhile,
  knowing nothing of what took the panel over ([host slots](host-slots.md) holds the rule).
- What the panel shows in place of everything is a point of its own, in `Sources/DetailPanel/DetailTakeovers.swift` (beside it are two more points, bands,
  which show over the panel, and board headings, both below), which `DetailPanelView(editor:onExit:)` reads from the editor's registry itself (it takes nothing
  else), making each view as it's made (in its `init`, handed its editor and `onExit`), so it never learns what any is.
  **Takeovers** (`DetailTakeovers`, a list in plugin order, the first that's active showing; the report's `detail takeover`):
  `registrar.detailTakeover(isActive:onEscape:) { editor, onExit in … }` (`isActive: (CanvasEditor) -> Bool`, `onEscape: (CanvasEditor) -> Void`, and the view):
  while `isActive` holds the panel shows the view in place of everything else, every selection branch included, with the panel's environment,
  frame and width as ever.
  `isActive` is read in the body, so it reads observable state and the panel redraws only when it flips.
  Escape and ⌘. in the panel run the showing takeover's `onEscape`, then `onExit` (a text view holding keys hears Escape before either, as ever).
  Find gives its panel (`FindPanelPlugin`: `FindPanel`, while `editor.find?.isActive`; `onEscape` closes Find: [find](find.md)),
  and the issue walk its list (`IssueWalkPanelPlugin`, listed after Find's, so Find open wins:
  a `DetailRowList` of the walk's rows by board over the current stop's Issues tab through `DetailTabView`, while `issueWalk.isRunning && isListOpen`;
  `onEscape` closes the list: [validation](validation.md)).
  The point's owner is the panel's plugin, so a contributor is a plugin value of its own after `DetailPanelPlugin` (a face),
  left out of a list without the panel and refused in one with it and no panel (`ownerNotInstalled`).
  With no takeover active the panel shows by the selection: several shapes, their header alone (`SelectionSummary(header:)`: the header and a divider,
  with no list under it and no "Select one shape to see its details" line); one shape, its panel; and none, "No Selection",
  which only a panel hosted alone shows, since the window hides the inspector then (`shownWhile`, above).
  A takeover turning active over a shape's panel removes that panel as it stands, so a number field's uncommitted draft is dropped:
  one that can start while a field is being typed in should end the edit first.

- **Bands** (`DetailBands`, in `DetailTakeovers.swift` beside `DetailTakeovers`; a list in plugin order, the first that's active showing;
  the report's `detail band`, owner `.detailPanel` like the other two, so a contributor is a plugin value of its own after `DetailPanelPlugin`,
  refused where the panel isn't installed): `registrar.detailBand(isActive:onCancel:) { editor, onExit in … }` (`isActive` read in the panel's body,
  on observable state; `onCancel: (CanvasEditor) -> Void`), `Registry.activeDetailBand(in:)`.
  A band is held over the panel, not in place of it: the first active one shows above the takeover or the shape's panel, whichever shows,
  and does not rebuild it (`DetailPanelView`'s body is a `VStack` with the band above, `content` under it, and the modifiers on the stack;
  the band's view is made once in `init`, as a takeover's is, `PlacedBand`, and keyed by its place in the list so two bands are two views).
  It sits in the Tab ring first, being above everything (`WindowBox.controls()` reads by place),
  and the ring is closed again as a band appears or goes (on the active band's index), and as a takeover does (on the active takeover's place,
  once SwiftUI has swapped its views: Escape to the band closes the ring before it has), and a band going with the keyboard in it (Done,
  pressed) hands the keyboard to the canvas if the window or the view hosting the panel is left with it (`reclaimSoon`),
  so Tab from the panel's last control comes round to it and ⇧Tab from it goes to the last.
  It keeps the inspector requested (`DetailPanelPlugin`'s `isRequested` is a takeover or a band),
  and hiding the inspector runs its `onCancel` after the takeover's `onEscape`, both found before either runs.
  The first shipped band is Validation's issue walk (`IssueWalkPanelPlugin`: ‹ 12 of 63 › and Done, active while a walk runs, `onCancel` ending the walk;
  its buttons are `DetailCommandButton`s, standard controls that Keyboard navigation off leaves out of Tab, each with a menu item,
  and the walk's light reads `keyboardPlace` for `.band`: [validation](validation.md)).
  - **Escape and ⌘. differ when a band is over the panel** (`DetailPanelView.exitByKey(_:withOption:)`, `ExitKey`).
    Escape is one level out: the takeover's `onEscape` runs, then the band has the keyboard (`DetailPanelState.focusBand()`,
    the first control of the panel in the band's place, placed alike), else (no band, or a band with nothing the keys reach,
    as a button with Keyboard navigation off) `onExit` gives it to the canvas; from inside the band Escape goes straight to the canvas (`onExit`) and runs
    neither the takeover's `onEscape` nor the band's `onCancel`: the walk goes on, the band staying. ⌘. is all the way out: the takeover's `onEscape`,
    then the active band's `onCancel`, then `onExit`.
    Both reach the panel as `cancelOperation:` from a table (a list) with no key down, so the panel's reader view
    (`WindowReader.ReaderView.performKeyEquivalent`) notes a ⌘. going by as a key equivalent (`WindowBox.noteKeyEquivalent`,
    cleared on the next turn through the editor's scheduler, and by any other key equivalent) and `onExitCommand` asks `takeCommandPeriod()`;
    a text view holding keys and a number being typed still go first, as ever.
  - **`DetailPanelState.keyboardPlace`** (`KeyboardPlace?`: `.band`, `.takeover`, `.content`,
    nil with the keyboard out of the panel) and `focusBand()` sit by `keyboardEntry`: read when asked, from the window's first responder (the responder,
    or its outermost scroll view, with its middle in the band's place is `.band`; placed as `WindowBox.isPlaced` places every control,
    so a table scrolled through the band's strip is not the band's, else `.takeover` while a takeover shows, else `.content`),
    through closures the panel sets as it appears (`keyboardPlaceReader`, `focusesBand`).
    Nothing observes it: whoever lights something while the keyboard is in the band asks again at the moment it draws.
- **The title bar's row.**
  In the window's inspector the panel's sheet hands it the title bar's row (Chrome's `PaneTitleRow`, [host slots](host-slots.md)),
  and the panel's first line is in it: `detailTitleRow(else:height:)` (public, `DetailPanelView.swift`), which the header (`HeaderView`),
  Find's field and Done ([find](find.md)) and the issue walk's band ([validation](validation.md)) use, makes the line as tall as the row,
  its ends clear of the window's buttons (16 in, and ending 60 in, before the Inspector button), with `TitleRowDragArea` behind it, so a press on its words,
  its symbol or the room beside them is the window's; elsewhere the line is padded by its own insets, `height` tall where given;
  one chain of modifiers either way, so its views (the header's field) stay the same as a band comes or goes.
  `DetailPanelView` hands the row to the band while one shows and none to what shows under it, whose header is then a header's height again.
  In the row the header's title is in the window's title's type (`DetailStyle.rowTitle`, 15 semibold; over a subtitle the title's two-line form,
  `rowTitleOverSubtitle`, 13 bold, over `rowSubtitle`, 11: `DetailHeaderTitleType`, which `DetailHeaderLabel` hands its title through the environment for
  `HeaderTitleField`), its symbol and subtitle let a press through, and the field is as wide as its words (the placeholder's while it has none,
  and `DetailStyle.rowFieldSlack` past them) while no one types in it, so the room beside them drags the window; typed in, it's as wide as it's offered.
- **Taking the panel over and giving it back** (`DetailPanelState`).
  `commitDraft()` writes a number being typed, as Return in its field does, for a plugin about to activate a takeover (which removes the shape's panel as it
  stands, and its draft with it); `focusContent()` gives the keyboard to the first control of the shape's panel as a takeover closes over it (the controls there
  are when it is called are left alone, so the band keeps to its own; tried a few times as the panel draws; the canvas gets the keyboard if there is none).
  The panel sets how, as it appears (`focusesContent`).
  `hasTakeover(over: plugin)` says whether a takeover listed before the plugin's own is active (so it shows in place of the plugin's;
  for a plugin with none of its own, whether any is): the issue walk turns its list off while Find's panel covers it.
  `exitToCanvas()` gives the canvas the keyboard as the panel's `onExit` does (set as it appears, `exitsToCanvas`),
  for a plugin that remembers the canvas had it.
  TakeoverTests' `commitDraft` test holds both, and another `focusContent` with a shape whose panel has no control: the window left with the keyboard,
  `onExit` runs once and the canvas has it, and with the keyboard on the canvas already it does not run.
- **A tab chosen for a while.**
  `DetailPanelState.chosenTab(for:)` is the tab chosen for a kind (nil while none has been) and `forgetChoice(for:)` lets it go,
  so a plugin that chooses a tab as it arrives at shapes (Validation's issue walk chooses Issues for each stop's kind:
  [validation](validation.md)) gives each kind back the tab it had, or none.
- **A stand-in's panel** (`DetailPanelState.panelLayout(for:)`, `ShownThrough`, `ResolvedSection.onShown`).
  When the one shape selected shows another in its place (`editor.shown(through:)`: a reference expanded into a mirror; the panel names no kind),
  its panel is its own tabs that shape's panel doesn't have first (a reference's Reference, `.first`, under its own header,
  which stays the header) and then the tabs that shape's own panel would show, its kind's and its scopes' sections in their order,
  each bound to that shape wherever it is in the file; a tab both have (Connections, every shape's) is the shape's alone,
  said once (an arrow into a mirror is an arrow into its original, so the original's list has it), and a stand-in that shows nothing now (a pill,
  a mirror whose original is gone or private) has its own alone.
  The panel's root reads what the stand-in shows beside its own record on every commit (`state.shown(through:)`: the original's record, its status lines,
  the sections `shownWhile` hides and whether it can change, one `ShownThrough`, `Equatable`),
  so `ShapePanel` and `TabContent` draw again for the original's commits and still for no other (`panelsDrawn`),
  its status lines join its tabs' (the footer is the stand-in's), and its sections are read-only by the original's own lock (`isReadOnly(inFile:)`).
  A list of sections is keyed by `ResolvedSection.ID` (the key and `onShown`).
  Every `ShapeBinding` reads `editor.shape(inFile:)` and writes `transaction.update(inFile:)` (`update(inFile:as:)` for props):
  on the board shown the same as before, and elsewhere a write to the original on its board, an undo step made on the board shown,
  which undo takes back without leaving it; so a section needs nothing of its own to edit the original (Types' `FieldWriter`, `TypeSync`,
  `FieldFill` and Rules' writers write by `inFile` or `transact(on:)` already, and the services that hear a commit read `ChangeSet.elsewhere`).
  A command a section runs on the selection would act on the stand-in: none does but the reference's own (Go to Original, Interpret), which belong to it.
  ShownThroughTests (DetailPanelTests, over CanvasTesting's lens) hold the tabs and the writes,
  CompositionTests' `inspectorMirrorTests` a typed note through a reference's mirror.
- **`DetailHosted(editor:focus:close:reclaim:content:)`** (`DetailHosted.swift`) gives the panel's own views what the panel gives them,
  for a plugin that draws some outside a shape's panel (Constraints' popover on a board, [constraints](constraints.md)): the panel's metrics, fonts and styles,
  its one draft (`DraftTracker`, so Escape lets go of words typed in a `DetailTextArea` before it leaves), the editor its command buttons run on,
  and the panel's keys: Tab and ⇧Tab walk the content's controls in reading order and come round (`WindowBox`'s ring, closed as the keyboard comes in),
  Escape and ⌘.
  (a text view holding keys has the key first) drop a draft and then call `close`, a change of `focus` takes the keyboard to the first control once it is drawn
  and in its window (tried a few turns, since SwiftUI makes its views after it asks), and taken out of its window with the keyboard in it the keyboard goes to
  `reclaim`.
  The caller closes what it is in; the content is as tall as it is.
- **`DetailTabView(editor:shape:tab:)`** (`DetailTabView.swift`; the tab as a `DetailTabID` or a `DetailTab` type) draws one tab of a shape's panel on its own:
  the tab's status lines as a headerless block, then its sections under their headers, with the panel's metrics, fold state and read-only rule, live.
  `ShapePanel` draws its tab through the same `TabContent` (inside its own `ScrollView`, keeping the header, tab strip, footer and `contentChanged()`),
  so there is one drawing of a tab: `TabContent` is `Equatable` (the record, whether it can change,
  the tab's lines and its shown sections' keys) and skipped when they are the same, so nothing is drawn more than before (`panelsDrawn` still counts
  `ShapePanel`'s body).
  `DetailTabView` reads the shape, its statuses and the sections `shownWhile` hides on every commit, as the panel's root does,
  and is empty where the shape is gone or has nothing in the tab; it sets `\.detailEditor` itself, and has no scroll view of its own:
  the caller places it (in a `ScrollView` if it is tall), so a plugin can show a tab (Validation's Issues) under something of its own without knowing what is in
  it.
  DetailPanelTests' `tabViewTests`.

- **Board headings** (`Sources/DetailPanel/BoardHeadings.swift`; a point of the panel beside `DetailTakeovers` and `DetailBands`, owner `.detailPanel`):
  what heads a board's rows in a list that groups shapes by board (Find's panel), from the plugin that knows what a board is called.
  `BoardHeadings` is a `KeyedExtensionPoint`, at most one contributor (a second is `RegistryError.conflict`, the key `heading`; the report's `board heading`):
  `registrar.boardHeading { board, editor in BoardHeading(title, systemImage:) }`, a `BoardHeading` a title and an optional symbol.
  Lists read it through `editor.boardHeading(of:)`: the contributor's heading, else "Board" for the root (`DetailStyle.rootBoardHeading`) and no name (`""`,
  no symbol) for any other board; it observes what the contributor reads, so a list redraws when a board is renamed,
  and finds the contributor in the registry on each call (one contributor at most, no cache to go stale).
  Boards gives the path's names (`BoardHeadingsPlugin`, id `board-headings`, listed right after `BoardContentsPlugin`: [boards](boards.md));
  like the others a contributor is a plugin value of its own, refused where the panel isn't installed (`ownerNotInstalled`).
  DetailPanelTests' `boardHeadingTests` hold the default, a contributor's headings read each time and observed, the report line,
  and the conflict and the missing owner; BoardsTests' `headingTests` hold Boards' own.

- View › Focus Inspector (⌥⌘I, the window's, [host slots](host-slots.md)) gives the keyboard to a view in this panel with no help from it:
  with a shape selected its header's title field (`HeaderField`, an `NSTextField`; the back button above it also accepts first responder and is passed over),
  else the first control in the panel.
  It is dimmed with nothing selected, when the inspector has nothing to show, and never gives the keyboard to the sidebar's list (View › Focus Sidebar does:
  [table of contents](table-of-contents.md#the-keyboard)).
  The panel says this itself: `DetailPanelState.keyboardEntry`, set as the panel appears, is the header's field (`WindowBox.entry()`,
  over the panel's own controls: the first editable text field or text view, else the first table),
  and `registrar.hostInspector(keyboardEntry:)` hands it to the window; the window's sniffing is the fallback.
  F6 and ⇧F6 (View › Focus Next Pane, Previous Pane) go to the same entry ([host slots](host-slots.md)).
  Escape in any of them is the panel's own (`onKeyPress(.escape)`, and `.onExitCommand` for ⌘., which comes up the responder chain as `cancelOperation:`),
  which gives the keyboard back to the canvas with the selection as it was; CompositionTests' `inspectorFocusShippedTests` hold both,
  pressing ⌥⌘I through the app's menus (`pressFocusInspector`, a `KeyDriver` with View's items sent to the window's controller).

- **The panel by keys** (P1, P3, P5, P8, P9 of [keyboard navigation](keyboard-navigation.md)).
  Four things, each in the panel with no help from the plugins that fill it:
  - **Tabs.**
    View › Next Inspector Tab (⌥⌘]) and Previous Inspector Tab (⌥⌘[) are commands the panel declares (`.nextInspectorTab`, `.previousInspectorTab`,
    with Keyboard's `command(… shortcut:)`, so DetailPanel needs Keyboard installed; enabled while one shape is selected,
    its panel has two tabs or more and shows them: not under a takeover (Find), which has no tab strip).
    They call `DetailPanelState.stepTab(by:)`, which `choose`s the tab `delta` away among `layout.tabs`, round the ends,
    as a click on the strip does (so it is remembered for the kind), and then gives the keyboard to the first control the new tab shows: `focusesFirstControl`,
    which the view sets as it appears (weakly over the editor: the state is the editor's),
    reads the panel's controls off the window by place (`WindowBox.controls()`: the views of the window that can take the keyboard by Tab and sit inside the
    panel's reader view; the inspector's sheet is the window's content over the canvas, not a subtree of the panel's),
    skips those the tab just left and those above the strip (`ContentReader`, a view that fills the scroll area),
    and tries again every 20 ms up to 12 times while SwiftUI makes its views.
    A tab with no control leaves the keyboard where it was.
    The strip takes ← → through `onMoveCommand` (the same step) and is an accessibility tab bar; a section's fold says "expanded" or "collapsed".
  - **A ring.**
    Tab off the panel's last control goes round to its first, and ⇧Tab off the first to the last (decision d-panelwrap):
    `WindowBox.closeRing()` sets each control's `nextKeyView` to the next in reading order (rows within 8 points of one another are a row, left to right),
    the last to the first, whenever the panel's content may have changed (a tab or fold changes what it shows,
    a status line goes) and as the window's first responder moves into the panel (a KVO on `NSWindow.firstResponder`,
    stopped when the reader that started it leaves its window: a new reader may be in before the old one goes out, so only the box's current reader stops it;
    one leaving its window with the panel, the inspector hidden, hands the keyboard it had back to the canvas, `onHide`).
    A control is the panel's by its place, or by its outermost scroll view's (`WindowBox.isPlaced`): a control scrolled out of the panel's view,
    and a table taller than the panel, are in the ring, which AppKit scrolls into view as Tab reaches it.
    The ring is redone only while the keyboard is in the panel (`hasKeyboard`), so a selection stepping on the canvas costs no walk of the window.
    Escape, ⌘. and the canvas's own keys are how the keyboard leaves it.
  - **`DetailRowList`** (`ListRows.swift`; P1, P3, P4, P9): a list of rows that is one Tab stop, a `List(selection:)`.
    `DetailRowItem` is a line (`id`, `kind` `.row` or `.head(isFolded:)`, the head it is under, its height, what Return does);
    ↑ ↓ Page Up and Down are the table's, Home and End and ← → come by `performKeyEquivalent` on a view in the list's background (the table takes them itself,
    so SwiftUI never hears them), Return and Space by `onKeyPress` (the table leaves them): Return or Space (with Caps Lock on too:
    the modifiers are read through `KeyMeaning.Modifiers`) runs the highlighted line, → unfolds a head and ← folds it (← on a row goes up to its head);
    a click is a borderless, unfocusable button's, as before.
    Entering the list highlights its first line; `onHighlight` hears the highlighted id while the list has the keyboard and nil as it leaves,
    so a list lights what a row stands for as the pointer does (Neighbors calls `hover` and `endHover`).
    **`highlight: Binding<ID?>?`** is the highlight kept by the caller, independent of the keyboard:
    the list reads it (the table shows it) and writes the row a key or a click lands on, and never writes nil,
    as focus leaves or the row folds away (`selection` drops a nil, and the rows-changed clearing is the list's own highlight's only),
    so it stays the caller's place in the list; written from outside, with the keyboard in the list or elsewhere (a walk's key), the list scrolls to the row;
    entering the list highlights the first row only if the highlight is on none of them.
    **`pages: ((Bool) -> ID?)?`** takes Page Up and Page Down (true: Page Down) in `move` and in `ListAnchor`'s key equivalents (116, 121, only when given:
    the table takes them itself): the highlight goes to the row it names, nil leaves it, the key taken either way;
    nil `pages` keeps the table's own paging (a scroll, no highlight).
    Existing callers (Neighbors', LanguageRules') pass neither. ⌘↓, ⌘↑, ⌥Tab and ⌥⇧Tab do nothing in a list that has the keyboard (`ListAnchor`'s key
    equivalents take them, for every list): the rows hold no content to go into and no parts to go between,
    so the table would take the first two as ↓ and ↑ and the key loop the others as Tab; for Neighbors' Connections list and LanguageRules' Shown list that
    drops Open Selection (⌘↓) and Enclosing Board (⌘↑) while the keyboard is in the list, which reach their menu items from anywhere else.
    Doing nothing is within those keys' meaning, so it is no exception of the principle (PanelWalkTests holds it, and ⌘↑ elsewhere still reaching the menu).
    **`maxHeightShare: CGFloat?`** makes the list no taller than that share of the panel's height instead of the panel less 96 points,
    for a list with more under it (the issue walk's list leaves half for the stop's Issues tab); the minimum is the list's own.
    A highlight of the caller's that is on a row that has just appeared (its head unfolded) is scrolled to.
    **`DetailRowItem.click`** (set after the init: a trailing closure is `activate`) is what a click on the line does instead of `activate`,
    which Return and Space always run; nil: a click activates.
    `DetailListHandle.enter()` answers whether the keyboard went in (false while the list has no table in a window yet,
    so a caller that enters as the list appears asks again) and scrolls the table to the highlight (the list's `enter`,
    which also seats the highlight on the first row if it is on none), so a list that opens with its highlight far down shows it;
    nothing else scrolls a list as it appears.
    The list is as tall as its rows and no taller than the panel less 96 points, and scrolls inside that.
    `detailRowAccessibility(label:value:activate:)` makes a row one element (a shape's name, board and caption; a head's title,
    count and "expanded" or "collapsed"), and `label:` names the list.
    `DetailListHandle` is what ↓ in the search field above it goes through.
    Types' rows and the color grid may adopt it later.
  - **A section's title** is fixed, so a section whose heading follows the shape heads itself with `DetailSectionTitle(_:isHeader:)` (the look every section's
    has, bold 11 points, a heading to VoiceOver; `isHeader: false` for a count beside one: Rules' and Constraints' sections use it, never a copy of the font);
    DetailPanelTests' `listRowTests` hold it against the bold words.
  - **What stands in a box, and the keyboard in it.**
    `DetailTextArea` and `DetailTextBox` take `standing:`, drawn in the placeholder's place where nothing is typed (a value that is worked out,
    which is no hint), and `takesKeyboard:`, which puts the keyboard in the box as it becomes true, or as the box comes into its window, the caret at its end.
    `detailDraft(_:)` is `DetailTextArea.draft` for any control: what Escape lets go of before it leaves the panel.
  - **Boxes in one border.**
    `DetailBoxGroup { … }` draws the boxes in it, one under another, as one: one ground and one border round them all, each box its own text,
    its own label and its own stop of Tab (a rule's sentence over the formula that checks it, LanguageRules').
  - **Names and ⌘↩.**
    `DetailTextArea`, `DetailCodeEditor` and `DetailTextBox` take `label:` (else the placeholder), which the host sets as the text view's accessibility label;
    `DetailStatusLine` reads "<Tone>: <text>" (a neutral line its text; the symbol is hidden);
    the header's field is "Name". ⌘↩ in a box with no `onCommit` leaves the panel (`onExit`, through the box's `onKeyDown`), keeping what was typed,
    which is written as it is typed; with one it commits, as ever.
    A number field's Escape reverts its draft (and the field shows what it was) and a second Escape leaves.
  - Keys the panel's text answers to are key hints under Editing Text (⇥ or ⇧⇥ next or previous control, ⌥⇥ types a tab, ⎋ back to the canvas, ⌘↩ commit,
    ⌃Space complete).
    View › Focus Inspector now takes the topmost list, table or text field (a selected shape's title above its Connections list, not the list).
- **A row as the panel's subject** (`RowDetails.swift`).
  One shape selected with exactly one of its rows selected as an item (Selection's `selectedItems`, a `PartID`), or, while the shape is edited,
  the row its editing has the keys on (the core's `editor.editingPart`, which LineRows sets: the caret's row, or the one row selected whole),
  is the subject (`editor.detailRow`, a `PartAddress`), for a kind whose rows some plugin gives tabs: `RowDetails` (keyed by tab and id for the target, scoped,
  owner the panel; `x.rowDetails(in:id:title:when:)` on a kind, the same in a scope: `when` says which rows, as an API's path prefixes have no Endpoint tab),
  each section's content made from a `DetailRow` (the editor, the record, the row's `PartName`, whether the shape can change).
  The panel then shows the row's panel (`RowPanel`, made again for each row, `.id`): its header, `DetailRowHeader` (the row's lead,
  a method in its chip in the row's color, else its lead's symbol, else its kind's; its name, the chip's word apart from it;
  under it its kind word for a row read with its shape, none for one that stands alone, as E6 draws "POST /orders/{id}/refunds"),
  the tabs of its sections in their order (`DetailPanelState.rowLayout(for:part:)`), never the shape's, and no status lines, so no Issues tab (decided 23);
  its chosen tab is kept apart from the shape's (the kind's key with `#row`), and Next Inspector Tab steps a row's.
  The registry refuses a row's tab titled as another tab (`checkTabs` reads the three points).
  The panel claims the keyboard back as the subject changes (`onChange(of: detailRow)`): a row deleted or undone with its Connections list holding the keys
  would otherwise leave them on the window (CompositionTests' `rowPanelShippedTests` delete the row under the list).
  Shipped: the engineering kit's Endpoint and Column tabs, what the row's card holds, read-only ([engineering](engineering.md)),
  and Neighbors' Connections on the rows of every kind with parts ([neighbors](neighbors.md)).
  DetailPanelTests' `rowPanelTests` (`RowPanelTests.swift`, CanvasTesting's rosters, their rows items) hold the subject (one row, two, two shapes,
  a kind with no row tabs), the layout (header, tabs in order, `when`, none of the shape's, no status lines), a row's chosen tab apart from the shape's,
  and the refusal; CompositionTests' `rowPanelShippedTests` E6 panel 1 through the app.

## Testing

- For the detail panel, check layouts and writes headlessly (`editor.detailPanel?.layout(for:)`, a tab's status lines with `layout.statuses(in:)`,
  the footer's with `statuses(for:)`, `editor.shapeBinding`, `editor.propertyBinding(id, P.self)`).
  For its views, host `DetailPanelView` in an `NSHostingView` in an unshown `NSWindow`, beside the canvas when focus matters (DetailPanelTests;
  `Tests/CompositionTests/InspectorTests.swift` uses the app's own wiring), with the real `TaskScheduler`;
  `panelsDrawn` (debug builds) counts a shape's panel drawn, so a test holds a commit to drawing it again only when what it shows changes (ReadOnlyTests:
  a shape in a frozen corral, two corrals down, and one on a frozen pocket's board, the lock landing above in a commit on the root).
  CanvasTesting drives the window: `window.spin { condition }` runs the main run loop until the state a test expects arrives (and fails the test after 2 s),
  `window.settle()` runs it a few turns where there's nothing to wait for, and `focus`, `type`, `press`, `pressCommandPeriod` (the menus' turn,
  then the window's, which sends `cancelOperation:` up the responder chain) and `mouse` send input.
  Call `canvas.mouseDown` directly (`sendEvent` mouse-downs don't reach views in an unshown window).
  A click in the panel goes where the window's hit test from its top view lands (`PanelWindow.hit(_:in:)` and `clickThroughWindow(at:in:)`,
  MentionsTests' `MentionPanel` likewise): SwiftUI takes the clicks over what it disables, which a view's own `mouseDown` called directly never meets.
  Once there's a step back, the header has a back button, an `NSButton` in the panel's top 44 points (the title bar's row,
  where the window's content runs under one), and a kind renamed in its header has a text field there, so tests that count the panel's buttons,
  checkboxes or fields leave the header out (`isInPanelHeader`).
  TitleRowTests (`titleRowPanelTests`, the panel handed the row, `PanelWindow(_:titleRow:)`) hold the header in the row (the field on the row's line in 15
  semibold, ending 60 in, the room beside it a `TitleRowDragView`), the two-line form over a subtitle (13 bold),
  and a band taking the row (the fixture band's own `detailTitleRow`), the header under it in 13 semibold,
  and the same field back in the row once the band goes.
  WindowTests hold the header field to SwiftUI's plain field (set alike, and drawn alike pixel for pixel, with a title,
  one too long for it and its placeholder) and its editor, its own, to the app's spelling; TextViewTests a text area's, with a commit or without, to it,
  and a code editor's to none.
  Render the panel standalone, or with the window's chrome around a canvas (its sheet draws offscreen; the title bar's buttons don't).
  DetailPanelTests hold a plugin's text box with a fixture view (`KeyedTextView`, an `EditingTextView` whose value wraps a string, with a settable `holdsKeys`,
  logging its commands, `didChangeText`s and `show`s; a view that doesn't hold keys never hears Escape in the panel, whose root takes it first),
  and `shownWhile` with a service of their own (`Watchers`); `PanelWindow(inBoardWindow:)` hosts the panel in a `BoardWindow` for Edit › Undo.
  A code editor's completions (Code completions) are the `CodeBoxesPlugin`'s code editor completing fruit (`fruitCompletions`: a basket that reopens,
  a cherry whose count a pick selects, a word after an x whose range is elsewhere; `codeCompleting` logs what `onCompleting` hears) and `BareCodePlugin`'s with
  none, read through the text view's `caretListWindow`, with ⌃Space pressed as `press(" ", code: 49, modifiers: .control)`, ⌥⎋ and F5 likewise;
  TypesTests' `panelCompletionTests` hold a type's, and CompositionTests' `boardWindowTests` the app's menus leaving ⌃Space to the text,
  ⌘↩ with the list open committing, and a mouse pick joining the typing's step (the list made the board window's child first, as showing it would).
- TextViewTests holds a row's label to its box's first line (`LabeledBoxesPlugin`: a mark that says its baseline and a text label in rows of a box of words,
  one typed as keyed and a code editor, empty and with text; SwiftUI's global space starts at the window's top, its title bar included,
  which the test takes off).
- Takeovers are tested in `Tests/DetailPanelTests/TakeoverTests.swift` (suite "Panel takeovers"), given as a plugin gives them, never handed to the view:
  `TakeoverPlugin` (active while its `TakeoverModel` says, a field named for it) goes in the editor's plugins
  (`gadgetEditor([TakeoverPlugin(model: model)], …)`), and `PanelWindow(editor)` hosts the panel as ever.
  They hold: Next and Previous Inspector Tab stepping no tab under a takeover (`canStepTab`);
  a takeover in place of the selection's panel and with nothing selected, and with it inactive and nothing selected the panel showing no field;
  the report's summary, and a list without the panel refusing a takeover; of two takeovers the first active showing, Escape its own;
  Escape and ⌘. in its field running `onEscape`, then `onExit`; and the inspector's `shownWhile` (false with nothing selected,
  true with one shape selected and with several) beside its `isRequested` and `onDismiss`.
  WindowTests hold several shapes showing their header and no field or list under it, and one shape its panel.
  `BandPlugin` (a `BandModel`: active, a field named for it and a button, or with `hasControls: false` text alone; `onCancel` logged,
  with a hook for a test to see what the panel had done by then) holds: a band over the selection's panel and over a takeover (above each by its field's top,
  none rebuilt: the panel's field is the same view), of two the first active showing, the report's `detail band` and a list without the panel refusing it,
  the inspector requested for a band alone and dismissed through the takeover's escape and then the cancel, the Escape ladder (content to band to canvas,
  the band staying and cancelling nothing; under a takeover its `onEscape` once, the band's Escape leaving it be;
  a band with no control straight to the canvas), ⌘. from the takeover and from the band (takeover, cancel, then the exit,
  in that order) and an Escape after it cancelling nothing, and `keyboardPlace` and `focusBand()` through nil, `.content`, `.band`, `.takeover`.
  `hasTakeover(over:)` over two takeovers (none active, its own, one after it, one before it, a plugin with none).
  Each shipped contributor is held in its owner's tests (FindTests' `panelTests`, ValidationTests' `issueBandTests` for the walk's band).
- Types gives an arrow that is an end of a relationship type an End section in the Types tab (`TypeDetailsPlugin`,
  `forShapes(holding: RelationshipEndProperty.self)`, the kinds that relate, with `shownWhile`, an O(1) read of `relationships.end(_:)`):
  two `DetailCheckbox`es, Needed and Only one, each a `setEndRule` ([relationships](relationships.md#setting-the-rule)); the tab shows while it has the section,
  though the arrow holds no `is`.
- `DetailTextArea(asTyped: true)` is for a value, not words (the Types tab's Fields): `PlainTextView.keyed()`,
  the panel's font with every switch `code()` turns off turned off (quotes, dashes, replacement, correction, spelling, grammar, detection, completion,
  smart insert, predictions, math, Writing Tools), not code (Return and Tab are a prose box's) and `spelling` left nil: it must not follow `Spelling.app`,
  which sets autocorrection from the app's setting.
  The default box still follows it.
  DetailPanelTests' `TextViewTests` hold both.
- PanelWalkTests (`Tests/DetailPanelTests/PanelWalkTests.swift`): `WalkedPanel` hosts a panel for a `Walker` kind (a title, a text box, a code editor,
  a `DetailRowList`, a checkbox, and a second and third tab) beside a canvas in one window, walked by `KeyWalk` (`standardControls` lists the checkbox,
  which a cycle expects only with Keyboard navigation on): Tab walks the stops in order and comes round inside the panel, never out to the canvas,
  ⇧Tab undoing each; each stop shows and is named (`expectShows`); Escape leaves with the typed text kept, ⌘↩ too;
  Next and Previous Inspector Tab wrap and land on the new tab's first control (under the strip, not the title);
  the list's ↑ ↓ Home End and Tab and its highlight calls, Return and Space, and ← → on heads and rows; with a band over the panel (`WalkedPanel(band:)`,
  a `BandModel` active; `standardControls` lists its button too): the band the first stop of the ring (Tab from the last control comes round to it,
  ⇧Tab from it goes to the last, its own stops before the panel's) and the ring on the title again once it goes,
  Escape in the list giving the band the keyboard and then the canvas, ⌘. in the list cancelling the band (a table's Escape and ⌘. both `cancelOperation:`,
  told apart), Keyboard navigation off leaving the button out; `PagedPanel` (a `Pager` kind whose panel is a `DetailRowList` of two boards given its highlight
  as a binding and `pages`): the table showing the caller's highlight, the list writing the rows keys land on and never nil as the keyboard leaves or its board
  folds away, written from outside while it has no keyboard, Page Down and Page Up going where `pages` says, each asked once, staying on nil, from a row too,
  and a list with no `pages` leaving them to the table.
  Also held: the ring closing again as a band arrives and as one replaces another (no key moving the keyboard),
  a band that is one button (Escape to it with Keyboard navigation on, to the canvas with it off),
  a table scrolled so its own middle is in the band's strip not being the band, a highlight written from outside scrolling to its row with the keyboard in the
  list or not, a caller's highlight on a row that is not in the list re-seated on the first row as the list is entered,
  the fold keys writing the caller's highlight, and pages answering nil taking the key where no pages leaves it to the table.
  TabViewTests also hold `shownWhile`, a fold, a status line following a commit and a read-only shape's boxes.
  TabViewTests: `DetailTabView` of the second tab drawing its box and its status line's button above it (not the first tab's boxes),
  following the shape's write, the first tab's boxes, a list and a checkbox, and nothing for a tab the shape has nothing in or a shape that is deleted.
  PanelWalkTests also hold a click running a line's own `click` and Return always activating,
  a list given `maxHeightShare` being that share of the panel and the panel less 96 again unset,
  and a highlight on a row that appears as its head unfolds being scrolled to.
  WindowTests: Escape in a number field reverts it, the second leaves.
  CompositionTests' ConnectionsShippedTests hold the Connections list's keys through the shipped window (↓ from the search field enters it,
  Escape clears the search then leaves, the highlighted line hovers its shape, Tab lets go, Return goes to it) and BoardDocumentTests the View menu's items.

- **A text area's draft.**
  `DetailTextArea(draft: DetailDraft(isHeld:discard:))`: words typed that haven't been written yet hold the panel's one draft slot (`DraftTracker`) while
  `isHeld`, so Escape runs `discard` before it leaves the panel, as it clears a search field or reverts a number being typed.
  Constraints' boxes use it ([constraints](constraints.md)).
