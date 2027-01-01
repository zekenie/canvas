# Titles

Titles: named and derived titles, the pill and the looks other plugins give it (a type's, one a field hides),
the tab a kind that holds shapes takes in its place, the cover zoomed out (or a bar where the pill is, for a kind that asks),
a title typed in its pill or its tab (`TitleField`), shapes named as they're put down (`NamedAsPlaced`), `TitleHeader`, `/title`.
The warning about two shapes called one thing is Boards' now, of a path two shapes share
([boards](boards.md#a-shapes-path-and-the-warning-of-one-two-shapes-share)).

Related: [adornments](adornments.md), [validation](validation.md), [slash commands](slash-commands.md), [detail panel](detail-panel.md),
[table of contents](table-of-contents.md), [mentions](mentions.md), [jump to](jump-to.md), [queries](queries.md), [command line](command-line.md),
[types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [A horizontal plugin](../plugin-system.md#a-horizontal-plugin),
[Renaming in the header: TitleHeader](../plugin-system.md#renaming-in-the-header-titleheader).

## Architecture

- Titles (platform, a trait) is what a shape is called; a kind opts into it.
  A title someone names is Titles' to keep: `x.title()` opts the kind into `TitleProperty` (key `title`, nil until named),
  so the kind's schema has it with its bounds, 1 to 80 characters (`TitleProperty.maxLength`),
  and a longer title is kept and warned about (Validation's schema rule).
  No kind keeps a title of its own: notes handed theirs over.
  A blank title is none (`TitleProperty.isNone`), so no shape holds one: naming a shape " " leaves it untitled, and a board's empty title reads as none.
  A title can instead be derived from what the kind keeps (`x.title { ... }`), and isn't in its schema; a kind may be both,
  named and derived for the shapes nobody named (TitlesTests' discs; no shipped kind is), which `registry.titleIsDerived(kind)` tells from only named;
  every kind a tool places can be named (a type's name is its note's title): a kind opts in with `x.title()` (another plugin's kind with
  `registrar.title(K.self)`) and puts `TitleHeader` in its detail header (`x.details(header: …)`,
  or for another plugin's kind `registrar.details(K.self, header: Self.header) {}`, a function, since a closure needs SwiftUI's `ViewBuilder`),
  so a person renames or clears a name a script gave.
  A derived title that is somebody else's to give, and that two shapes may well have (the meetings of a day), says `repeats: true`
  (`registry.titlesRepeat(kind)`), and no rule warns of two called alike.
- A title can also be which thing the shape stands for, kept in a property of the kind's own: `x.title(writtenTo: "repo") { … }`,
  which `registry.titleProperty(kind)` names. `TitleNamesPlugin` has `canvas draw` write a statement's title there,
  and says the kind has one shape of a name on a board (`isOneOnBoard`, [command line](command-line.md)).
  What is written needn't be what the shape is then called: a day is written `2027-06-13` and called `Sun 13 Jun`.
  Its case is nothing, unless the kind says `keepsCase: true` (`registry.titleKeepsCase(kind)`): a search's `OR` and `or` are two things.
  Any shape may have none, and whatever shows or matches a title folds it as `TitleProperty.folded` does (one line; nil for what `isNone` calls none;
  an ASCII title that reads as written already, checked a byte at a time, comes back as it is, so a query reading every title splits none).
  A titled shape shows a pill just outside its top-left corner (`TitlePill`, an adornment Titles places on the kinds whose title shows one,
  `forShapes(adopting: .titlePill)`, Titles' capability: the row above the top edge, from its left end,
  as long as the title and no longer than the row leaves it, less what's at its right end, a lock,
  and with nothing there running on past the shape's right edge as far as the board is free, to the next shape ([adornments](adornments.md));
  after the kind's symbol, `registry.label(of:)`, small, where the kind asks, `symbolInPill: true`, as a subboard does, whose look alone doesn't say what it is;
  none below 35% on a shape drawn as a skeleton (no adornment is shown there: the title is said on the shape, as a cover, below),
  and in full on the shape being edited; `pill: false` for a kind that draws its own: no pill, and no cover); an untitled shape shows none,
  unless its kind gives it one to grab (`x.title(placeholderInPill: "Frame")`, on every form of the sugar): the placeholder in the title's place,
  laid out as a title is, after the symbol where the kind asks, its text dimmed (`AdornmentLabel(placeholder:)`, Adornments', white at 55%,
  secondary text on a dark surface), none zoomed out as any pill (nor a cover: a placeholder is for grabbing a shape by), and its shape's for the select tool,
  hover and the context menu as any adornment (`DecorationHits`), but never a title (`registry.title(of:)` stays nil, the row stays the kind's;
  a blank placeholder is none); and its title names its row in the table of contents (`contents: false` keeps the kind's row).
  Zoomed out, where shapes are skeletons and show no adornments, a titled shape says its title on itself, large: a cover (`TitleCoverStyle`,
  drawn by Titles' `TitleCoverOverlay` over every shape drawn as a skeleton, back to front, so a container's can't be hidden by what it holds,
  and after them over the shapes waiting to be placed (`editor.placeLater`: `OverlayContext.pendingShapes`, laid out in `pendingContext`), faint,
  inside `drawingPending`; `editor.titleCover(of:)` says where one is, in world units, what it says and how large).
  It's plain text on the shape, no plate: in a dark ink on a light surface and a light one on a dark one,
  by the surface the kind says its skeleton is drawn on (`x.title(coverSurface:)`, `registrar.title(K.self, coverSurface:)`:
  a note's yellow (every color's paper is about as light as it, so its cover's ink reads on any), a subboard's colors, which follow the appearance;
  the default skeleton's gray without one; and where the surface is each shape's own and not the kind's, the kind says it shape by shape,
  `x.titleCoverSurface { shape, context in … }` (the `TitleCoverSurfaces` point, one a kind,
  asked for every titled skeleton of the kind in view with the editor's services, so it answers from what a service keeps: a note's paper,
  a colored subboard's surface, [colors](colors.md)'s `book.color(\.paper, of: shape)`, the color it's drawn in (its own, else its type's,
  else its kind's default); a look's own `coverSurface` still wins, so a type's note is white whatever its color),
  with a halo of that surface around the glyphs, so it stays clear over what lies under it (the notes a container holds, a note's greeked lines);
  centered on the shape, or at the top left of a container (`registry.isContainer`), where its pill goes.
  Its size follows the shape's, not the title's, so equal shapes have equal titles (0.22 of the shorter side, 9 to 28 view points, to half points),
  made smaller only as far as the title needs: where it wouldn't fill the room (the room the shape less a 4-point inset,
  which gives way where the shape is short, so a shape 15 points tall still has one), where a line would be taller than it, and until the widest word,
  as it's measured, fits a line, so a word is never broken (a word over 16 columns with no joint, or text with no spaces, breaks where the line does;
  a word that doesn't fit at 9 points sets the title on one line, truncated); wrapped on whole words,
  and a name out of code that would come out under 90% of its shape's size for that (`wholeWord`), cut, or broken anywhere, is broken at its joints instead
  ("Slash" over "Commands", "Editor/" over "Model": `TitleCoverStyle.parted`, a zero-width space before the capital that starts a part and after a mark
  between two, three characters at least on each side, so "iPhone" stays whole; `TitleCover.text` is the title as it's written),
  and nowhere else: one whose parts don't fit at 9 points either is on one line, truncated, however long it is
  (a part over 16 columns counts where it is a word, all cased letters; Japanese, or an id with digits in it, breaks anywhere, a mark in it or not);
  its last line truncated by AppKit with an "…" where the title goes on past the room (the string cut to 120 characters first, with an "…" of its own,
  so a title of thousands costs what one of a hundred does).
  A shape under 40 × 15 view points on screen, an untitled one, a kind with `pill: false` or a tab (below), and the shape being edited get none,
  and it goes where its shape is drawn (a shake).
  A shape that shows another in its place (`ShowingShapes`: a mirror, [references](references.md)) has that one's cover, where it draws it
  (`TitleCoverStyle.said(of:in:editor:)`, by `editor.shown(through:)`), so a card reads the same wherever it's shown;
  `editor.hasTitleCover(_:)` says whether a shape has a cover without laying it out, for one that says a title another way where it has none.
  **A tab, for a kind that holds shapes**: `x.titleTab { shape, context in TitleTabLook(surface:edge:) }` (or `registrar.titleTab(K.self) { … }`;
  the `TitleTabs` point, one a kind, the report's `title tab → frame`) puts the title in `TitleTab`, Adornments' `onTopEdge` ([adornments](adornments.md),
  **The tab on the top edge**), in place of the pill (`.titlePill` leaves the kind out, `.titleTab` takes it: titled, not `pill: false`,
  and a tab given) and of the cover (`titleCover` is nil for it): on the top edge, the same size on screen at every zoom and shown zoomed out too,
  giving way to other shapes' tabs (titles before placeholders, then the outermost's first),
  with the row of chips above the edge lifted over it ([adornments](adornments.md)), turned down the left edge on a column;
  its label is the pill's (`titleLabel(of:in:)`: title or placeholder, symbol, a look's tint) tinted in the shape's colors (`TitleTabStyle.tint`:
  solid in the surface, its `edge` the line inside, the ink the cover's dark or light as the surface resolves in the appearance drawn,
  a dynamic color made off the main actor, `inkProvider`, since AppKit may resolve it on any thread; tints and inks kept by their colors,
  so the same colors make the same tint), unless a look gives a tint, which wins; asked where the label is made (a commit naming the shape) with the editor's
  services, so a colored frame answers from Colors' book.
  Its placeholder shows in full and not zoomed out, and it's its shape's for the pointer at every zoom.
  The cover grew with its shape as the board shrank, so a frame's was the biggest text far out and printed over its frames' own: the owner's call (2026-10-22),
  from wireframes, was a tab on the edge.
  Frames is the one shipped kind with one.
  TitlesTests' `pendingCoverTests` hold a plaque waiting to be placed: zoomed out, its title on it where an untitled one's has none,
  fainter than a placed one's, gone with Escape; in full, its pill above it.
  TitlesTests' `titleTabTests` hold it on CanvasTesting's corrals (a tab and no pill at 100%, 30% and 5%, the pill's rect its tab's, no cover, the report;
  the colors and the ink on a light and a dark surface, the same tint again; the placeholder in full and none zoomed out; a look's tint winning).
  A shape is passed over by its kept bounds alone before its title is looked up, so a frame of thousands zoomed out costs a look at each shape in view;
  only the shapes big enough lay text out.
  It's no face and no decoration for the pointer (a frame zoomed out is pressed on its border, as always).
  What follows the title in a tab is a plugin's to say (`TitleTabFollowers`, Titles' scoped extension point;
  `registrar.forShapes(holding: P.self) { $0.titleTabFollowers { shape, context in AdornmentValues? } }`: the first contribution that answers is the one shown,
  and the label is made as for a tab, `label.following(_:)`; [adornments](adornments.md)): Titles puts it after the tab's words, as parts of their own,
  and knows no value (Types' `TypeFormulaElsewherePlugin` says a shape's values, [types](types.md));
  `registry.titleTabIsFollowed(kind)` says whether a kind has a tab and a follower.
  TitlesTests' `titleTabTests` hold it (the parts after the title, the placeholder's tab followed too, never asked of a kind with a pill, the report).
  A plugin that is not the kind's gives the pills of some shapes a look (`TitlePillLooks`, Titles' extension point, any number of contributions, unkeyed):
  `registrar.forShapes(holding: P.self) { $0.titlePillLook { shape, title in TitlePillLook(...) } }` is asked of the shapes of the kinds that hold `P` and of no
  other kind (`TitlePillLooks` takes scopes: [plugins and kinds](plugins-and-kinds.md)), `x.titlePillLook { … }` of a kind's own,
  and the fields of what they answer merge in plugin order, a kind's own first (the first non-nil of `symbol`, `tint`, `placeholder`, `coverSurface`;
  `hidesPill` if any): the symbol is first in the pill (in place of the kind's), the tint is Adornments' (`tinted(_:)`),
  the placeholder is what an untitled shape's pill says, dimmed, where the kind gave none (the pill then shows),
  the cover surface is what the cover's ink is chosen for, and `hidesPill` removes the pill (the cover stays).
  It is asked where the pill's label is made (a commit that names the shape; the label is kept, `registry.titlePill(of:in:)`),
  where Find reads the title (`TitleFindPlugin`) and for a titled skeleton's cover in view (`registry.titleCover(of:)`),
  after the shape is found big enough to say its title, never per frame otherwise.
  A look may take a third argument, `TitleLookContext`, which gives the editor's services (`context.service(S.self)`) where an editor is asking (the pill's
  label, with the adornment's context; Find's texts, with its editor) and none for a cover, which a frame asks for every titled skeleton in view:
  a look that needs a service answers nil there, and the cover wants only its `coverSurface` (so a cover stays for a pill a look hides).
  The two-argument forms are the same look that ignores the context; the report shows `title pill look → every shape holding schema` or `→ note`,
  and a list with a look needs `TitlesPlugin()`.
  TitlesTests' `pillLookTests` hold it, the context included.
  `TitleHeader($x)` renames the title Titles keeps in the detail panel (`TitleHeader($card.text)` renames a derived one at its source),
  in the panel's `DetailHeaderField`, which checks the title's spelling as the app does ([detail panel](detail-panel.md));
  a kind places it in its own header (`note.details(header: { $note in TitleHeader($note) }) {}`), since Titles contributes no header.
  `/title` is a slash command every kind that holds `TitleProperty` offers (`registrar.forShapes(holding: TitleProperty.self) { $0.slashCommands { … } }`,
  in `TitlesPlugin` after its pill, offered always, so on a titled shape it renames, running an `edit` over the record that sets what the arguments read as
  text, a pill in the line "@Label"): typed on a line of its own in a shape's text (a note's), with Return, it takes the line out and names the shape,
  one step named "Title" after the typing that has the line's removal in it, and editing goes on; with nothing after its name it isn't entered,
  and Return is a new line.
  So it's on notes, subboards and frames.
  It is one shape's (`reach: .one`, SlashCommands' word for how a command acts on several shapes): a title is how a shape is told apart,
  and several shapes given one title would be several paths alike, which Boards warns of, so for the shapes selected it is listed for a selection of one shape
  and not for two or more, whatever they are.
  TitlesTests' `titleSlashTests` hold it in a shape's text and for a selection (listed for one titled shape, not for two, and run for one).
  Titles depends on SlashCommands for it, so a plugin list with Titles needs `SlashCommandsPlugin()` (the registry refuses a contribution whose owner isn't
  installed), which the shipped list has, and a shape's list shows `title` before `lock` (the scopes' commands are offered in plugin order,
  Titles before Locking); the report shows it as `/title → every shape holding title`.
  Nothing refuses two shapes one title, and Titles warns of none: a shape is told apart by its path (its containers' names, then its title),
  and the warning of a path two shapes share, which for a shape in no container is its title, is Boards' (`PathValidationPlugin` and its `PathIndex`,
  which took the place of Titles' `TitleValidationPlugin` and `TitleIndex`: [boards](boards.md#a-shapes-path-and-the-warning-of-one-two-shapes-share));
  Titles imports no Validation.
  `TitleFindPlugin` (Titles', after Find and Titles in the shipped list: [find](find.md)) gives Find each title (`registry.title(of:)`,
  field `title`) on every kind that took a title (`.titled`: one that holds `TitleProperty` or derives one);
  a hit rings the pill's whole capsule (it may cut the title short), its frame Adornments' (`adornmentFrames(of:)`, `followsZoom`: in view points),
  and zoomed out it's tinted where the cover is (`titleCover(of:)`), else where the tab is (`titlePillRect(of:)`); a shape whose pill a look hides (`hidesPill`,
  asked with the editor's context) gives no title text, since there is no pill to ring and the look's plugin says the name elsewhere,
  and its text is back as soon as a commit on the shape makes the look stop hiding; TitlesTests' `titleFindTests` hold it.
  A kind's title contribution and the pill-look contributions that apply to it (its own, and a horizontal's whose property it holds) are found once per kind
  (`registry.memo`), not per shape: a cover asks for every titled skeleton in view on every frame.
  `TitleQueriesPlugin` gives queries a shape's name, `"Checkout"` and the `title` attribute, named or derived ([queries](queries.md)).
- `TitleNamesPlugin` (`TitleNames.swift`, Titles' own, filling Draw's `DrawNames`) gives `canvas draw` what a shape is called,
  the property a title is written to, whether a kind derives its names, and how a written title is folded ([command line](command-line.md));
  a list without Draw leaves it out.
- An arrow that comes down onto a shape's pill stops over it, or, with no room there, has its head under it, over the shape: the arrow's doing
  (`CoveredEnds`, [arrows](arrows.md)), which goes by `adornmentFrames(of:)` and knows no title.
- `editor.titlePillRect(of:)` (Titles.swift, beside `TitlePill`) is the rect of a shape's pill, or its tab without what follows the title there, in world units,
  at the zoom now, where the shape is (not where a shake draws it): the `textRect` of the `TitlePill` or `TitleTab` among `adornmentFrames(of:)`,
  nil where the shape shows none (a plain untitled one, a look that hides the pill, a shape drawn as a skeleton with no tab, where its title is its cover,
  a pill left out for want of room, one not on the board).
  Find's ring is the one reader of the frame, now through it; a card that hangs from a shape's title pill hangs from it,
  and Types cannot name `TitlePill`'s id without importing Adornments, so the wrapper is Titles'.
  TitlesTests' `pillRectTests` hold it.
- `editor.titleRect(of:)` (TitleCovers.swift) is where a shape's title is drawn whatever says it at the zoom now, in world units:
  its pill or tab, else its cover, else the name plate or bar of a kind with `bars: true`, or nil.
  What keeps clear of names goes by it: a highlight's words, which stood on the plates of tables zoomed out while only pills and covers were asked.
  `editor.titleRect(of:atZoom:)` is about where that will be with the view at another zoom, for what is placed before the view gets there:
  a tab as large on screen as it is, or else the room of a pill, which a cover or a plate stays within.
- **A title typed in its pill, or in its tab** (`TitleField.swift`): `TitleField` is the line a shape's name is typed in, laid over its pill,
  for a kind whose shapes are named as they land (the engineering kit's table and API: "the caret in its name", T1), or over its tab (`overTab:`,
  the tab's corners and a ring of them): Adornments' chip with no text (`AdornmentLabel.drawChip(width:at:scale:as:in:)`, its capsule and symbol,
  in the pill's tint or the tab's, as wide as what's typed needs, `chipWidth`) and over it one line of text (`EditingTextView`, nothing substituted,
  no undo of its own) in the pill's font and ink at the pill's size in world units (`AdornmentLabel.rowFont`, `textStart`, `textInk`:
  a tab's follows its surface, dark words on a light frame), a focus ring round the chip while its text has the keyboard (`hasKeys`:
  a host that moves the keys to a row under it shows none, and the text view redraws the chip as the keys come and go); presses only on the chip,
  and `began` tells a host the field took the keyboard (a press, VoiceOver's), so a host with rows follows it.
  Each change is the title, a blank one none, in the editing session's step (`EditContext.transact`):
  the placing step where the shape was put down by an editing placement ("Add Table"), else the kind's `editingStepName` ("Rename Table"); Return, Escape,
  Tab and ⇧Tab end it (`Ending`, read through `KeyMeaning`), and ↓ is a host's where it says (`onDown`: a table's first row).
  Its text has no undo of its own, so Edit › Undo is the board's while it has the keyboard (`UndoesBoardWhenEmpty`, [undo](undo.md)).
  A kind hosts it in its `Editable` conformance: `editingFrame` is `TitleField.editingFrame(around:zoom:)` (its laid-out frame and the pill's row above it,
  `pillRow(above:zoom:)`: from its left end, where the pill is, a container's tab having given way to it, so nothing moves as typing starts,
  as tall as the pill at the zoom, `AdornmentLayout.scale(atZoom:)`, 200 points past its right edge), and `makeEditingView` LineRows' editing view,
  whose first stop the field is ([line rows](line-rows.md)); a kind with nothing else to type adopts `NamedAsPlaced` (below).
  The pill under it is drawn as ever; the chip over it is the same chip, so nothing moves as typing starts.
  Where the pill goes on saying what it did until the typing is done, as a search's does ([GitHub](github.md#a-search)), the host gives the chip that width
  as its least (`leastWidth`), or a shorter text would let the pill show past it.
  TitlesTests' `titleFieldTests` hold it on a sign of the test's own (the field on the pill's row at 100%, 200% and 50%, the font the pill's in world units,
  presses only on the chip; each change the title in the session's step, Return, Escape and Tab, a blank title none, the chip growing; put down by its tool,
  named in "Add Sign").
- **A double-click on the pill types the title** (`PillNaming.swift`), on every kind that holds `TitleProperty`, the dim placeholder of one with no name
  included: it's how a person names a shape, so it never opens the shape or its words, which a double-click on the shape itself does.
  Titles takes it through Selection's `DecorationDoubleClicks` point.
  Where the kind's own editor reaches the point (`editor.editingFrame(of:)` of a `NamedAsPlaced` kind, or of one that types its rows under its name),
  that editor begins, from the point; else the field is a card over the pill (`CanvasCard`, the pill's size at the zoom), each change the title,
  one step "Rename Note" until Return, Escape, Tab or a press elsewhere closes it.
  A kind whose own editor takes its pill without covering it says so itself, asked before Titles' (a skill's page: its path, `SKILL.md`'s the skill's name).
  A shape that can't change takes no name, and the double-click is the shape's.
  A derived title isn't typed, so a kind with one has none of this.
  Keys have `/title` and the panel's header.
  TitlesTests' `pillNamingTests` hold it.
- **Named as it's put down** (`NamedAsPlaced.swift`, 2026-12).
  A titled box kind with nothing else to type on the canvas lands with the caret in its name, as a table does,
  rather than with a placeholder a person must find the panel to fill: a frame, a subboard and the engineering kit's database,
  and any kind like them added later.
  It adopts the capability (`extension FrameDefinition: NamedAsPlaced { var kindName: String { "Frame" } }`, which is `Editable` with the rest given),
  its tool's placement is an editing one (`editingPlacement(size:minimumSize:props:)`), and a command that puts one down around shapes or taking them passes
  `editing: true` (the core's `place(_:around:…)`, `place(_:taking:)`: Create Frame, Create Subboard, Create Database).
  The field is the whole editing view, over the pill's row or, where the kind's title is a tab, over the tab wherever it stands (off its edge,
  slid past another's; where one would start on a shape with no room for one: `TitleField.tabRow(at:on:zoom:)`, from `ShapeContext.adornmentFrames(of:)`),
  no more of the shape than that, so the pointer over the rest of it is over the canvas.
  It wears what the pill or the tab wears (`registry.titleDress(of:in:)`: its symbol, its tint, its placeholder, else "Untitled Subboard"),
  and its chip is kept in view as it's typed in.
  What's typed is the title, in the step that put the shape down; Return, Escape, Tab or a click anywhere else leaves it selected, typed in or not.
  A tall shape's tab lies flat while its name is typed and turns once it's done ([adornments](adornments.md)).
  It's edited then and no other time (`opensByEditing` false, [editing](editing.md)): Return still goes into a frame and a double-click still opens a subboard's
  board, and a shape made from another (Turn into Subboard) asks for no name.
  Renamed later it's the panel's header, `/title`, or a step "Rename Frame" where something begins its editing.
  TitlesTests' `titleFieldTests` hold it on the sign and on a yard, whose title is a tab; CompositionTests' `makingShapesShippedTests` on every kind that ships.
  `fixedName` holds what's typed to a shape of name as it's typed (a skill's), and `didName` is told how typing ended.
  The caret stays after what was typed, wherever in the name that is, and what an input method is still composing isn't fixed until it's done.
- The title's text in Find names its shape (`TitleFindPlugin`'s `names: true`, U1): Find's row for a hit elsewhere in a titled shape leads with it
  ([find](find.md)).
  A `TitleField`'s `placeholder` ("Table", "Enum", "API") is readable; each kit kind passes its own, so a new enum's pill reads "Enum" dimmed,
  never a caret over half the word.
  Its `left` fires as it gives up the keyboard, whatever took it (a click away, editing ended):
  the host's rename announcement ([accessibility](accessibility.md)).
- **Titles as bars zoomed out** (`title(bars: true)`, and a derived title's `title(bars: true) { … }`, the engineering kit's endpoint's; `TitleBar`,
  `TitleBars`): for a kind drawn zoomed out as a card of bars (the engineering kit's), its title is, from 20% zoom (`TitleBar.wordsZoom`),
  a **name plate** just above its card from its left edge, 14 view points tall (`plateHeight`, scaled as the rows are below 25%: the list step is 64 units,
  which a 14-point plate clears down to about 24%), its words in 10-point medium with 5 points of padding (`SkeletonNames`, the core's,
  which a reference's block writes its name with too: a line kept for each title, drawn after the batched fills with the context scaled, never the text matrix:
  that draws large glyphs at unscaled advances), as long as the words need and the board is free (Adornments' `adornmentRoom(of:over:)`,
  the room a pill runs on in, kept for the shape until a commit, over the card too, told that the shapes around have plates and not rows above them,
  so a card of no rows has its name with another close under it; whole where there is room, cut with "…" down to 30 view points; with less,
  or below 20%, a bar), the ink of the look's tint or white; the bar is as long as its title's columns read at the pill's 11 points (a column 0.52 em,
  and the pill's padding and symbol), no wider than the shape (a shape under 8 view points wide has none, `TitleBar.narrowest`: a bar needs no room for words,
  so a table of usual width at 10% has its bar, below a cover's 40-point floor), 40% of the pill's height, in the pill's gray (lighter on the dark canvas)
  or a look's tint (a type's color; a light tint's fill), with no cover (`titleCover` is nil for such a kind);
  the overlay gathers every skeleton's bar in view and fills them a color at a time (a bar under 4 view points thick, `TitleBar.squareBelow`, as a plain rect,
  the whole color in one call: a path each cost a board of 10,000 tables 28 ms at 10%; a plate costs some 24 µs of the thread's CPU,
  `TableBenchmarks` holds a frame at 34% and 26%).
  E8's 30%: the cover printed a name over the rows.
  `titleFieldTests` holds it (a bar where the pill is, thinner than it, as long as the title, no cover, a look's tint, none untitled).
  A bar sits just above its own shape's top edge (`TitleBar.gap`, 1.5 view points; a selected shape's, `selectedGap`, 6.5: clear of its outline,
  4 off its edge and 1.5 wide, and of its corner handles, so a handle never sits on the bar's start, U12, UX walk 4 apis-2; review U12-E1;
  Titles uses Selection for which shapes are selected), not in the middle of the pill's row, which zoomed out reaches most of the way to the shape above,
  so it never reads as the footer of the card above (U9, UX walk 3 evolve-8, structure-8, apis-3 at 30%).
  It starts at its shape's left edge, as the pill does, and a container's tab gives way to it, up off the database's edge at every zoom:
  Titles answers Adornments' `RowZoomedOut` for the shapes with a pill (`scope.rowZoomedOut`, `TitleBar.kept(of:in:)`: the bar's rect as a selected one sits,
  so selecting never brings the tab onto it), as the tab gives way to the pill in full ([adornments](adornments.md); U13, UX walk 5 structure-3:
  inside its card below the tab, the bar read as a row of the table's).
  EngineeringTests' `lookTests` and `tabTests` hold both, TitlesTests' `titleFieldTests` the gap.
- VoiceOver says a titled shape's title first, before its kind ("Checkout, Note"): Titles contributes it as the name of every kind with a title
  (`forShapes(adopting: .titled) { $0.accessibility { … AccessibleTraits(name:) } }`, [accessibility](accessibility.md)); an untitled shape is its kind.

- A pill look may carry a dot after the pill's words (`TitlePillLook.dot`: a part's id and what VoiceOver calls it; asked for the pill alone,
  a tab says what follows it by `titleTabFollowers`), shown as the label's note (`AdornmentLabel.dotNote`):
  Types gives the shape whose own formula gives its color one, inked in the color ([types](types.md#a-color-that-is-a-formula)).
