# TextEditing

TextEditing, the core library under every editable text: `EditingTextView`, how the app checks the spelling of what's typed (`Spelling`),
and the app's one caret list (`CaretList`, `CaretListWindow`).

Related: [fuzzy matching](fuzzy-matching.md), [mentions](mentions.md), [slash commands](slash-commands.md), [detail panel](detail-panel.md),
[editing](editing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [TextEditing](../plugin-system.md#textediting).

## Architecture

- TextEditing (a core module that depends on no other of the project's but Chrome, the window's look, whose float corners and item corners its caret list takes,
  so it knows no canvas, registry, plugin or panel; `docs/plugin-system.md`, "TextEditing") is the text under every editable text in the app (and
  `StringDrawingLayout`, where string drawing, `draw(with:options: .usesLineFragmentOrigin)`, puts a string's characters in a box:
  an offscreen `NSLayoutManager` with the 10.2 typesetter, lines stacked as string drawing stacks them, at least `minimumLineHeight`, `lines(fitting:)`,
  and `lineRects(of:height:)`, a rect a line per range, across from where a selection of it would be, `enumerateEnclosingRects`,
  since `boundingRect(forGlyphRange:)` misplaces part of a centered line with that typesetter, down from string drawing's lines; laid out once as it's made,
  so one kept per text and width makes a range a lookup: Mentions' memo keeps one per text for its pills and Find, Connections one per label) (a note's editor,
  an arrow's label, the detail panel's boxes) and the one list shown at a caret.
  `EditingTextView` is an open `NSTextView` with what a host needs and `TextEditor` doesn't give,
  which a plugin subclasses for text of its own (the panel's `DetailTextContent`s, Mentions' `MentionTextView`): `onCommit`, `commitsOnReturn`, `onExit`,
  `onLeave` (the keyboard leaving, whatever for), `onKeyDown` (asked of each key first, before the view's own keys and AppKit's bindings,
  unless the view `holdsKeys` or is composing marked text: true keeps the key, so a host takes a key with no subclass;
  a note's editor's ⇧↩ and Tab) and `placeholder` do nothing until set (`standing`, an attributed string,
  is drawn in the placeholder's place in inks of its own: what stands where nothing is typed, as a worked-out value does; `placeholderIsEnabled` false,
  which the panel's box says while it is disabled or read-only, draws either dimmer, as the text is), so without them it's a plain text view,
  and `commitsOnLeaving` off leaves only ⌘↩ to `onCommit`, as a note's editor on the canvas, whose ⌘↩ ends editing;
  `commitsWhileReadOnly` lets ⌘↩ commit read-only text, for a commit that only ends editing (a type note's words while the model writes them);
  it draws its placeholder in `drawBackground`, since AppKit gives a class that overrides `draw(_:)` TextKit 1,
  in the view's font or else `TextEditingStyle.placeholderFont` (the system's, 11 pt); `highlights` (`TextHighlight`: an `NSRange`,
  a fill and an optional `symbol`) are drawn there too, under the text, as rounded rects a mention's pill tall that reach 2 points past the text,
  a rect a line (`frames(of:)`, TextKit 2 only, as the caret's frame is), and are let go of when the view is made read-only,
  so an owner marks text with nothing for a host to forward; a highlight with a symbol (a rule's chip's magnifier) reaches back over room the view makes for it
  before its text, attributes only, so the characters stay as they are (`makeRoomForSymbols`: a kern on the character before it,
  an indent of its line where it starts one (the text's start or after a line break), each marked as the view's own and taken back when its highlight goes),
  the symbol drawn there at 10/16 of an em in the text's color at 70% (`TextEditingStyle.highlightSymbol*`); `highlighting`, set,
  derives them from the text after every change, as it's set and on `refreshHighlights()` (which a subclass calls after showing text it was handed:
  `MentionTextView.show`), and they're kept while the text is read-only, since they say what it means;
  `onEnter` hears the keyboard arrive and from which way (`window.keyViewSelectionDirection`: ⇧Tab from the next stop is `.selectingPrevious`),
  for a host whose text has stops of its own; `takeKeyboard()` gives the view the keyboard once the update it is asked in is over,
  or once the view comes into a window; `typeAsKeyed()` turns off all that changes or marks what is typed, for a value or a formula; `showEnabled(_:)` dims it,
  by default by its text's color, the label's or the secondary label's.
  Set, `spelling` (`Spelling`: Edit › Spelling and Grammar's three settings, one for every text that's words and kept in the user defaults,
  Check Spelling While Typing on until it's turned off, Check Grammar With Spelling off until it's turned on,
  Correct Spelling Automatically as System Settings has it until it's turned either way) checks the words typed as the app does (`.app`: a note's editor,
  an arrow's label's, the header's title field's editor, the panel's `DetailTextArea` and `MentionTextArea`):
  the view follows the settings as they change (each change setting that one alone, so what a caret list turned off stays off), its own toggles (the menu bar's,
  sent to the text with the keyboard, and its context menu's) change them for every follower at once, each turning over what the view shows,
  and the words it's told to ignore (Ignore Spelling, kept by AppKit in a spell document of the view's own,
  which an override of `spellCheckerDocumentTag` doesn't change for its checking: an ignored word came back underlined at the next check,
  so it's never overridden) come back to the settings as the keyboard leaves it or it leaves its window,
  and go into each follower's document as it starts following, before its text is checked (`Spelling.ignoredWords`, until the app quits),
  since an editor on the canvas is made for one editing; nil (code, Find's and Jump To's fields, a reference's search),
  it checks as AppKit has a text view check, marking no words as they're typed.
  A subclass that shows a list at its caret keeps its window, `caretListWindow` (a `MentionTextView`'s `@` picker or slash commands' list,
  a code editor's completions), and `EditingTextView` does the rest for every such list alike: while one's open it `holdsKeys`,
  so the list's commands (`CaretList.perform`) are the list's, before the delegate's turn (through the window's `pickHighlighted()` and `closeList()`,
  which run the owner's), and Return and Escape are never `onCommit`'s nor `onExit`'s, while ⌘↩, where the text commits, closes the list and commits,
  as with none; the keyboard leaving, the view leaving its window and its being made read-only close it; what's left to the subclass is when it opens,
  what it lists and what a pick puts in (a subclass may `holdsKeys` for something else too). ⌘.,
  which the window sends up the responder chain as `cancelOperation:`, closes an open list (the view's `cancelOperation(_:)`, answered only while one is open,
  so with none it goes on up the chain as though the view weren't there).
  Tests read a list through `caretListWindow`.
  Such a list is the app's one caret list, whatever text it's over (Mentions' `@` picker; slash commands' list; a code editor's completions): `CaretList`,
  the model, headless (`CaretListRow`s: headers, items and one empty state; a `CaretListItem` is a title with its `matched` characters semibold,
  in an optional `font`, an optional symbol and `tint` before it, a `trailingSymbol` after it, a `detail` at the trailing end (its `detailMatched` characters,
  `Character` ranges of the detail, semibold too, its `detailDimmed` ones fainter, neither said; or, for an address, a `place`: a `CaretPlace`,
  the steps outermost first with the characters matched in each and a lead ("Note · "), which the row folds in the room its detail has (`PlaceFold`, Chrome's,
  in the detail's font, boards semibold, the names matched kept when they fit (a name the fold cuts where the query matched counts as left out),
  measured with their matched characters semibold as they're drawn (`placeWidth`), so the line is never wider than its room;
  `CaretPlace.text(in:)` says it as text) in place of `detail`, which is still what is said), which takes what the title leaves,
  or `TextEditingStyle.caretListDetailShare` of the row where both are long, `chip` (a color: the symbol and title are drawn in a capsule of it, in `chipInk`,
  white unless the item says another (a yellow chip takes black), `TextEditingStyle.caretListChipHeight` 20 tall (less 4 than the row where it is shorter),
  12-point text with the matched characters semibold, the symbol 10-point semibold inside it, 8 points in from its ends;
  the highlight is then the accent at 0.15 behind the capsule, not the accent with white text; the detail and trailing symbol are as for any row;
  spoken as ever; a row without one is drawn as before; hit testing and keys are unchanged), `separated` (a line one point thick across the top of its row,
  drawn under the highlight: what sets a last row of another kind, the words a reference's list ends with, off from the rest), and what VoiceOver says,
  `spoken`, the title and detail by default; the first item highlighted, ↑ ↓ wrapping and a page, `rowsShown`, stopping at the ends;
  `perform(_:)` takes the text view's commands: ↑ ↓ ⌃P ⌃N, Page Up and Down, Return and Tab pick, but not with nothing highlighted, Escape, ⌥⎋ and F5 close),
  sized by its owner's `CaretListMetrics` (width, row height, rows shown, offset below the anchor; its look is `TextEditingStyle`'s;
  with a `widest` it grows from its width to its longest row, up to that, and never narrows while it's open),
  and shown in a `CaretListWindow(list, accessibilityLabel:over:anchor:pick:close:post:)`,
  a borderless child window that never takes the keyboard (not deferred: a click's events name it, shown or not,
  and a board's window leaves clicks in its children alone, so a pick with the mouse is part of the typing),
  placed under the anchor range's `firstRect` (its rows' text under the anchor's start, above the line where there's no room below, on screen), or,
  made with `anchorRect:` (a closure giving a rect in screen coordinates, nil to stay put), centered under that rect at its metrics' width,
  or with `centered: false` level with its left edge (the names over a page's words) (centered is Jump To's palette's,
  whose field is the text view: it follows the view's ancestors and closes when the window resigns key, but never for the anchor leaving the text),
  following every ancestor's frame and bounds, asking its owner to `close` once the anchor leaves the text's visible rect (a range anchor only) or the window
  resigns key, and telling VoiceOver through `post` (Mentions routes it through `MentionAccessibility`);
  its owner calls `listDidChange()` after each change and `dismiss()` as it closes, and decides when it opens and closes,
  what the query is and what a pick inserts.
  Where the list is narrowed in a field of its own, the two can be one panel: a `CaretListPane` is the rows alone, a view the owner puts under its field
  and frames (`wantedHeight`), and the field says it's the list its keys act on (`EditingTextView.openCaretList`, which is `caretListWindow` by default).
  Its keys, picks and what VoiceOver hears are the window's: both are `CaretListShowing`. A prompt's rows open one ([prompts](prompts.md)).
  A detail keeps its share of a row too long for both; with `detailKeeps` only that many of its first characters do, and the title has the rest.
  A list over text that its own substitutions would rewrite (an `@query`, a `/name`) takes them as it opens,
  turns them off while it's open and puts them back as they were once it closes: `CaretListSubstitutions` (spelling correction, text replacement,
  smart quotes and smart dashes: `init(of: view)` takes the view's, `off` is all four off, `apply(to:)` sets a view's).
  Every list ranks typed text with one matcher, FuzzyMatching's `FuzzyMatcher`, not TextEditing's ([fuzzy matching](fuzzy-matching.md));
  TextEditing stays free of it.
- **Tab policy** (`EditingTextView.tabBehavior`, read through `KeyMeaning`): `.insertsTab` is the default,
  so text on the canvas never moves the keyboard off it silently; `.movesKeyView` makes Tab and ⇧Tab call the window's `selectNextKeyView` and
  `selectPreviousKeyView`, and ⌥Tab (`insertTabIgnoringFieldEditor`) type a tab (`DetailPanel`'s `DetailTextHost` sets it on every box,
  and its code editor makes ⌥Tab two spaces and ⌥⇧Tab an outdent of the lines selected, keeping Return's indent); `.host` types no tab and moves nothing,
  for a host whose text view delegate answers Tab (an arrow's label editor ends editing).
  A list at the caret follows one rule: Tab picks the highlighted row; with nothing highlighted the list closes (`CaretList.Action.closeAndPass`) and the key
  goes on; ⇧Tab always closes and goes on.
  `EditingTextView.keyDown` closes the list, then offers the key to `onKeyDown` (a note's hop to the next note), then the text;
  `doCommand` closes it for a command sent with no key; a subclass whose commands are its host's offers each to the list first (`listTakes(_:)`).
  `closesListOnTab` is false for a list that stays open whatever is pressed (Jump To's palette, where ⇧Tab moves the highlight up):
  `.closeAndPass` then leaves the list open and the key still goes on to the text view (Tab always moves on), unless the view answers the key first,
  as the palette's field does.
  Note pickers (`NotePicking`) never pick on Tab: they close the list and let the key go on.
  A list's rows are accessibility rows (role row, the highlighted one selected, `selectedChildrenChanged` posted through `CaretListPost`).
  Tests: TextViewTests (Tab through the panel's boxes and back, ⌥Tab), CaretListTests (closeAndPass, rows), CompletionTests, NoteHopsTests, LabelTests,
  PaletteTests.

- The one key table (`KeyMeaning`, `Sources/TextEditing/KeyMeaning.swift`): what a navigation key means,
  whether it arrives as a key event (`KeyMeaning(event:)`) or as the command a text view's key bindings send (`KeyMeaning(command:)`),
  so a handler asks `.next` and never matches key codes and selectors twice.
  The meanings are `next`, `previous`, `up`, `down`, `left`, `right`, `activate` (Return, keypad Enter), `toggle` (Space), `back` (Escape),
  `finish` (⌘Return) and `delete` (Delete, Forward Delete).
  `KeyMeaning.Reading` keeps the modifiers beside the meaning (`Modifiers`: shift, control, option, command;
  Caps Lock and the arrows' keypad and function flags are dropped; a SwiftUI `KeyPress.modifiers` reads the same way, `Modifiers(_: EventModifiers)`),
  which tells ⇧Return from Return, and back-tab (typed `\u{19}`, command `insertBacktab:`) reads as `previous` with shift.
  Tab and Return with ⌥ or ⌃, Space with ⌘, ⌃ or ⌥, and every key that types read as nil: ⌥Tab, ⌥Return and ⌃Return are not navigation,
  and what they do is their handler's.
  A command read stands for the key the standard bindings send it for (`insertNewlineIgnoringFieldEditor:` is ⌥Return, `insertLineBreak:` ⌃Return).
  Pure: no view knowledge and no behaviour; a view decides what a meaning does.
  The canonical table of what each key means in each place is test data in CanvasTesting ([keyboard navigation](keyboard-navigation.md), P6), not here.
  Handlers move onto it a slice at a time; none has yet.
- **A switch row** (`CaretListItem.isSwitchOn`) draws a switch where its detail would be; picking it is its host's to flip, and its `spoken` says on
  or off.
- **A row that's one of several to choose** (`CaretListItem.isTicked`) has a tick where a symbol would be, in the title's color.
  Off, nothing is drawn there, highlighted or not, and its room is kept, so the titles line up; its `spoken` says which is chosen.
  Never hide a mark by its color: a highlighted row's marks are drawn in the highlight's.
- **What can be typed at a caret** (`CaretCompletions.swift`): `CaretCompletions` (the range a pick replaces, holding the caret; what's typed;
  the candidates as offered, unfiltered) of `CaretCompletion`s (label, detail, the `insert` a pick puts in, the `selection` it leaves, `reopens`, `isRelevant`,
  `isAction`, and a `chip` color for its row), lifted from DetailPanel, whose `DetailCodeCompletions` and `DetailCodeCompletion` are names for them now (its
  code editor's ⌃Space unchanged), so a row written as a line offers in the same terms ([line rows](line-rows.md)).
  `listed(isBlank:scoring:)` ranks them by a matcher the host passes in (FuzzyMatching's, which TextEditing stays free of):
  every item as offered while nothing's typed, else what matches, the best score first, then those that matter, then as offered,
  and an action ("New type Problem") after every word, whatever its score; an item `isDefault` is still listed where that puts it but is the one highlighted
  (`CaretList.setRows(_:highlighting:)`, the owner passing its index: an action nothing else listed is called so, which Return then does),
  else the first item is, but that where Return does only actions an action nobody said is the default is never lit by itself:
  a list of nothing else opens with none lit, Return stays the text's, and ↓ (the last, ↑) or the pointer goes to it.
  A switch (`isSwitchOn`) is never lit by itself in any list: it's set beside what's listed and matches nothing typed,
  so Return on a name that isn't there turns nothing over.
  A `CaretListItem` says `isAction` too, and a list says what Return does (`CaretList.returnPicks`): `.always`, every list's, or `.actionsOnly`, a line's list,
  where Return on a word isn't taken (it goes on to the text, which commits the line) and on an action row picks it;
  Tab picks either way (the named exception `line-list-return`, [keyboard navigation](keyboard-navigation.md)).
- **A highlight's line** (`TextHighlight.stroke`, `isDashed`): a line round the fill, inside its edge, one point wide (`TextEditingStyle.highlightStrokeWidth`),
  dashed 3 on 2 where it's dashed (`highlightDash`): a pill named but standing for nothing yet.
  `TextHighlight.height` and `cornerRadius` (nil: a pill's, from the font) draw the mark as a shape of the owner's own draws it at rest (an endpoint's method
  chip, 18 tall with corners of 3), so nothing moves as editing starts; `drop` is how far under the line's middle that is (a tint round a
  prompt's `{{name}}`, whose braces hang low).
  A highlight with none of these is drawn as it was.
  Room an owner keeps after a name's last letter, by a kern, is outside its mark; any other mark takes the half TextKit gives that letter.
- **A name among the words** (`TextHighlight.isName`: a prompt's `{{name}}`, a skill's `/name`) isn't prose:
  what the spelling checker finds of it is dropped (`handleTextCheckingResults`), and what was marked while it was being typed is taken off as it's one.
- Types' `RowField` is a one-line `EditingTextView` (TextKit 2, so `placeSelection` and `caretFrame` work) for the value of a row:
  a container that never wraps (a clip view slides it), the substitutions off (`CaretListSubstitutions.off`), `commitsOnLeaving` off,
  and its keys (`insertTab:`, `insertBacktab:`, `moveUp:`, `moveDown:`, `insertNewline:`, `cancelOperation:`) handed to the rows editor.
  A line break is held as one space carrying an attribute (`RowField.lineBreak`), `typingAttributes` pinned so nothing typed takes it ([types](types.md)).

## Testing

- For text editing, TextEditingTests (the caret list's Suite, Caret lists, and Caret list chip rows: the capsule's color and height, white text,
  the symbol inside it, the pale highlight against the accent of a row without a chip, in both appearances,
  read back beside a swatch of the color drawn in the same capture, since the window's bitmap has a color space of its own;
  over TestKit and CanvasTesting alone) hold the model headlessly (the matcher's tests are FuzzyMatchingTests'),
  the window over a plain `EditingTextView` in an unshown window (`ListedText`), where it's placed but never ordered in: read its `frame`,
  and call the rows view's mouse methods for a click, and a subclass's list's keys and closing, `EditingTextView`'s (`ListingTextView`);
  a list under a rect of its own is read the same way (centered on it at its width, below it or above, on screen, following a moved rect,
  never closing for the text scrolling away), and a detail's matched characters are drawn semibold and its dimmed ones fainter, neither said.
  Its String drawing layout suite holds `StringDrawingLayout`'s rects to the ink string drawing leaves, left-aligned and centered, a range over two lines,
  one past the box, an empty one.
  Its Highlights' lines suite holds a stroke round the fill in both appearances, a dashed one broken and a solid one not, and none without one;
  Caret lists holds `returnPicks` (Return passing a word on, doing an action, Tab picking both).
  Its Highlights suite holds `frames(of:)` (a rect a line, centered, padded, none for a range that isn't in the text), the redraw when they change,
  the fill drawn in the view's coordinates, a symbol's room (a kern before it, an indent at a line's start, taken back, the text unchanged),
  highlights derived from the text following typing and kept read-only, and `onEnter`'s direction.
  Its standing suite holds `standing`, `typeAsKeyed` and `takeKeyboard`.
  Caret lists hold `onKeyDown` over `ListingTextView` (asked first, true keeping Tab, false letting Return type, not asked while a list holds the keys).
  Its Spelling suite holds `Spelling` over a defaults suite of its own, never the app's (`Spelling(defaults:)`, removed after): its defaults,
  a view without settings checking as AppKit has it with toggles of its own, a toggle changing the settings for every follower and kept for the next launch,
  a change setting that one alone (correction a caret list turned off stays off), Edit › Spelling and Grammar's marks, a view that stops following,
  and a word one follower was told to ignore taken in as the keyboard leaves it or it leaves its window, then ignored in followers there already and made after,
  never in a text without settings or following others; never `learnWord`, which writes the person's own dictionary.
  Each host's editor following `Spelling.app` is held in its own tests (StickyNotesTests, ArrowsTests, DetailPanelTests, MentionsTests),
  and the menu's items going to the text with the keyboard (a note's, the title's field editor), none on the canvas, in CompositionTests' BoardWindowTests;
  no test toggles `.app`, which would write the test's own defaults.
  The view with a box's value and keys is held where the box is, DetailPanelTests'.
