# Full page

A shape opened to fill the window: its parts in a list, all of its contents beside it, read and edited there, and the board found again as it was left.

Related: [host slots](host-slots.md), [line rows](line-rows.md), [selection](selection.md), [keyboard navigation](keyboard-navigation.md),
[find](find.md), [locking](locking.md), [engineering](engineering.md), [benchmarks](benchmarks.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Full pages](../plugin-system.md#full-pages).
The design is the owner's doc "Full page view" (https://claude.ai/artifact/89panDipkaTKRjVNfCuRa9).

## Why it is there

- A card on the board says little of what it holds: an API's endpoint is a line, and the rest is in a pop-up a row at a time.
  A page is where a long thing is read from end to end and written in, without a zoom or a pop-up.
- It is one pattern kinds plug into, not a view of an API's: the list, its filter and keys, the way in and out, Back, the panes, what covers the board
  and what VoiceOver says are FullPage's, the same for every kind.
- Return and a double-click still edit on the board.
  Notes, subboards and frames have no page: a note is read whole where it is, and the others are boards or regions of one.

## What it is made of

- **FullPage** (`Sources/FullPage`, platform, a surface, on Adornments, Canvas, Chrome, Keyboard, Palette, Selection and TextEditing; `FullPagePlugin`,
  id `full-page`) knows no kind and no trait.
- **What a kind gives** (`FullPage.swift`): a `DetailPage`, by `x.fullPage(page)`.
  `parts(of:in:)` are its `PagePart`s, a row of the list each: an id, a `PageLabel` (a chip and words, a count at the row's end, and what VoiceOver
  reads), a group, a depth, and `searchText`, what the filter finds it by besides.
  A part of no group after a group's parts stands apart from it.
  A part's label and search text are autoclosures, worked out once and only when asked: a page of thousands says few of them.
  `makeBody(of:in:)` is the view of its contents, a `PageBody`: `reveal`, `focus`, `mark` (the filter's words), `refresh(_:)`, `spot` and `go(to:)`,
  `onPartAtTop` and `keyboardEntry`.
  A body whose column of words doesn't start at the page's own inset (`PageStyle.inset(in:)`) says where it does (`leading(in:)`),
  and the header starts there too.
  `apply(_:to:in:)` does what the list asks (a `PageListEdit`: delete, move, add), `summary` is what VoiceOver says it holds,
  `startingPart` the part the person was at on the board, and `title` what the title bar and a Back button to it call it where the shape's name won't do
  (a prompt that has run: "commit-message run"); those four have defaults.
- **The point** is `DetailPages` (keyed, one a kind, switched with its kit: `KitSwitched`), read through the editor;
  `ShapeCapability.fullPage` is the kinds that have one.
  A `DetailPageContribution` finds its page in the registry, so another module's sugar can make one of what the kind gave it (LineRows' `fullPage()`),
  and the registry refuses one made of what isn't there.
- **`PageState`** (`editor.pages`, an `EditorService`, observed) is which shape's page shows, from where, and what becomes of it as the file changes.
  `editor.page` is the shape; `editor.openPage(_:at:)`, `closePage()` and `followFromPage(_:)` go in, out and along a link.
  A page opens at the part asked for, else the row last touched on the board (`startingPart`),
  else where it was left (`spots`, kept while the window is open), else the top.
  It leaves by itself when its shape is moved to another board, its kit is turned off, or an undo or redo reaches only what was done elsewhere
  (`reached`), which is shown where it was done; what an agent did on the board while the page showed counts as elsewhere.
  A deleted shape's page says so, with the way back (`PageGoneView`), and is itself again, at the same spot, if the shape comes back.
  It offers Undo only while the step that deleted the shape is the last one, and an undo that doesn't bring it back leaves for the board.
  What else that step commits as it closes (a link that pointed at the shape, written without it) is no other step (`followRemovingStep`).
  Nothing of it is saved: a file reopens on its board.
- **A page whose parts come from outside the file** (an answer being written) isn't heard of by a commit: its kind calls
  `editor.pages?.partsDidChange(of:)`, and where that shape's page shows, its name, chips and list are read again, the part picked and the place kept, and
  the summary is announced if it is another than the one last said.
  It may be called from a service hearing a change (it waits for `onceSettled`).
  The contents aren't told (`PageBody.refresh` is a commit's): the kind keeps its own view up through `editor.pages?.contents`.
- **The window** is told by the host slot `registrar.hostPage(isShown:showsList:setShowsList:keyboardEntry:)` ([host slots](host-slots.md)):
  `BoardChrome` shows the page over everything, with the canvas out of sight under it, and `editor.isBoardCovered` is true.
  A key or the menu bar then runs only a command declared `whileCovered: true`: Undo and Redo, Back and Forward, and Find….
  Every other command is off by default, a plugin's not yet written among them.
  `editor.isOnScreen` is false too, so what is shown once for a person to see, an agent's highlight, waits until they are back on the board.
- **Back** is Selection's: `registrar.navigationPlace(current:leave:)` makes a page a place, so opening one, following a link and going back are each one step
  ([selection](selection.md)).
  The page goes back to the spot it was at, the board to its camera and selection.
  A body that says where its words are typed in (`PageSpot.typing`) has the keyboard there again, by `focus`; else the list has it.
  A link to a part of the page it is on is a step too (`Page.jump`): ⌘[ returns to the link.
  The back button and Escape in the list go past those, straight to where the page was opened from.
- **Words being typed** are written before the page goes, however it goes: `finishTyping` takes the keyboard out of the contents as it is left, before another
  board shows (`boardWillChange`), and `BoardDocument` does the same before it asks whether to close.
- **The view** (`PageView`, AppKit): the list (`PageList`, a table) where the sidebar is, the back button where the board's name is,
  the shape's symbol and name,
  and the chips other plugins give (`registrar.pageChip`: Locking's, a click on which unlocks as the one on the board does).
  In a window under `PageStyle.widthForBoth` the list is hidden and slides over the contents when asked for.
- **The filter** looks at a part's words, what is in it (`searchText`), then its group's name, folded for case and accents.
  The list keeps the parts that match, with the line that matched under one whose own words don't say it; the contents stay whole, the hits marked.
  While it has words ⌥↑ and ⌥↓ do nothing in the list: a part would pass ones that aren't shown.
  VoiceOver hears how many match once the typing has rested 600 ms, by the editor's clock (`editor.scheduler`), so a test runs it by hand.
  ⌘F on a page is this filter (Find asks `editor.pages?.focusFilter()`).
- **The way in** is `CanvasCommand.openPage` (Go › Open Full Page), on ⌘↓ ahead of Open Selection for a shape that has a page, and the button beside its name
  while it is selected alone (`OpenPageButton`, an adornment).
  With rows of the shape selected ⌘↓ is theirs.

## Its keys

| | In the list | In the contents of a page of rows |
|---|---|---|
| ↑ ↓ | the part before, after, brought to the top | the line before, after |
| Return | into the part | what it does in a row's card: done with a line of words (to the list), a new line in a list |
| ⌘↓ | into the part | |
| Tab, ⇧Tab | into the contents, to the filter | the next, the previous line, on through every part |
| Escape | the filter cleared, then the board (or the page it came from) | the line written, to the list |
| ⌘↑ | back | the line written, to the list |
| ⌥↑ ⌥↓ | the part moved | the row moved |
| ⇧↩ | a new one after it | a new one after it |
| ⌫ | the part deleted | the text's; in a row's own line with nothing in it, the row deleted, as on the board |
| typing | filters | types |
| ⌘[ | straight back | straight back |
| F6 | to the contents | to the list |
| ⌥⌘↩, a double-click | | goes to the link at the caret |

Space does nothing in the list, as in any list of the app ([keyboard navigation](keyboard-navigation.md)).

VoiceOver hears the page open ("Orders API, full page, 11 endpoints"), each part's heading in the contents (those out of view too: they are elements without
views), a change made elsewhere, the shape locked or deleted, and how many the filter found once the typing stops.
The board under it isn't read.

## Pages of rows

- LineRows' part `Page` makes a page of any kind whose rows are written as lines: the kind says `api.fullPage()` and nothing else.
  Its list has a row for each row under its header's words; its contents have the shape's own lines (`LineModel.pageLines`: an API's server and auth),
  then a form a row: its own line, larger, and its card's lines.
- **One form.**
  `LineForm` (`Form/`) is the lines of a row's card without the pop-up round them.
  The card on the board (`LineCard`, `Card/`) and the page hold the same view, each with a host of its own (`LineFormHost`): what is written, how, and
  where a key past its ends goes.
- **What a kind may say more** (all with defaults): `pageHeading(of:in:)`, the row's own line as the page has it (an endpoint's path whole, its header's prefix
  taken off again as it is kept); `LineCardLine.listed`, what the list says of a row where that is less than its heading; `placed(_:at:in:)`, a row typed whole
  as it is kept, and where; `pageLines`.
- An endpoint's path typed on a page is its whole path: one that isn't under its header's prefix puts the endpoint under the header it belongs to, or none.
  Words of its line that nothing reads are in the heading after the path, so they are seen and kept.
- A line with nothing in it is a name in one quiet row at the form's foot ("+ name", "+ summary"), which wraps where the window is narrow
  (`LineFormAdds`); a click, or Return on it, opens the line.
- **Adding** opens a line under the row, and nothing is written until it says something; it becomes the row, and the keyboard goes on to the first thing the row
  doesn't say yet.
  Left empty it is gone.
  It stays after the row it was opened under as others come and go above it.
- A line emptied, or a toggle turned off, stays while the keyboard is on it and goes to the quiet row once it's left.
- A press on a toggle or a choice first writes the line being typed in the same form.
- **What is made**: the forms in view and those just past it, a few milliseconds apart; a row out of view is the room its form would take (`LineFormSize`,
  reckoned without a view, and corrected as it comes into view with the person's place kept).
  A change reads again the rows it changed, all of them only where a header did.
- **A change from elsewhere** lights the lines it changed for a moment, and moves neither the place nor the words being typed (`keepingPlace`, drafts kept).
- An endpoint's whole path is asked for thousands of times by a large API's page: `APIPaths` reads the rows once for as long as they are the same.

## Testing

- FullPageTests hold the module on a kind of the tests' own, a manuscript: one long text whose lines starting with `#` are its parts, in one text view
  (`Manuscript.swift`, which is all it takes to have a page).
  It is nothing like a row of forms on purpose, so what the page asks of a kind stays general.
- CompositionTests' `fullPageShippedTests` hold an API's page in the shipped app's window: the key walks and what each key means
  (`KeyWalk.expectMeanings`, the list and the contents), that no key of the canvas changes the board and which commands run while it's covered,
  undo, locks, links, an agent's change, a narrow window, and VoiceOver's headings.
  `PAGE_RENDER_DIR=DIR` draws each state there as pictures.
- CanvasUITests' `coverTests` hold what the window does while a page shows, and SelectionTests' `placeTests` Back and Forward through places.
- `./build.sh bench` ("Full page benchmarks") holds an API of 2,000 endpoints: [benchmarks](benchmarks.md).
