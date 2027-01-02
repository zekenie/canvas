# Mentions

Mentions: mentionable kinds, mention text and its stored form, scopes, mention edges, `MentionState`, pills on the canvas and in text,
the `@` picker (its matching by name and by path) and its lines (a candidate and where it is), layout by names (an arrow's label), mention text in the panel,
what mentions a shape (the quote and Show What Mentions), and mentions' warnings.

Related: [fuzzy matching](fuzzy-matching.md), [topology](topology.md), [arrows](arrows.md), [titles](titles.md), [validation](validation.md),
[text editing](text-editing.md), [slash commands](slash-commands.md), [detail panel](detail-panel.md), [table of contents](table-of-contents.md),
[context menus](context-menus.md), [selection](selection.md), [jump to](jump-to.md), [neighbors](neighbors.md), [shape references](shape-references.md),
[boards in a file](boards-in-a-file.md), [queries](queries.md), [command line](command-line.md), [types](types.md),
[connections](connections.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Mentions](../plugin-system.md#mentions), [Mentions across boards](../plugin-system.md#mentions-across-boards).

## Architecture

- Mentions (platform, a trait; what it imports and why: [build](build.md), Who builds on whom) lets text mention shapes,
  each mention an inline pill: the kind's symbol and the shape's name, no "@" (monochrome on a shape's surface
  or in a capsule, tinted on a neutral one, `MentionSurface`).
  A kind opts into being mentioned with `x.mentionable(label:untitled:symbol:detail:tint:following:detailIsName:)`
  (`registrar.mentionable(K.self, …)` for another plugin's
  kind, `mentionableEveryShape(where:)`; the `ShapeMentions` point): its name is `label`, else its title (Titles' `registry.title(of:)`, named or derived),
  else `untitled`, else "Untitled" and the kind's name (`isPlaceholder`: the picker leaves such a shape out, since its kind gives it no name,
  though a mention of it shows it live; the catalog keeps it in a side table, `MentionCatalog.unnamed`, with no keys and no slot,
  and `candidates(…listingUnnamed: true)`, with `among:` or `kinds:`, lists it as a member after the named ones (`MentionCandidates.forgave` says whether the
  matcher's typo pass ran, over the named and the unnamed together, which the typo's tier reads when the other tiers found fewer than `typoPassBelow` shapes of
  both, so a list that ranks a narrowed `among:` set knows when it must rank the whole one; and `MentionCandidates.words` is how many words the query had,
  since a longer query matches fewer shapes only among queries of as many: a second word also names a container,
  so `alpha` matches no Checkout and `alpha c` the one in Alpha, and a caller that narrows (Types' relation picker) does so only with as many words),
  matched when typed by its placeholder label alone: only a row of notes that fit asks, and `@`, `/move-to` and the reference list do not),
  each read from the shape alone (`registry.mentionAppearance(of:)`, a `MentionAppearance`, its tint the kind's;
  the editor's `editor.mentionAppearance(of:)` is the same with the tint the shape has of its own, what a list that shows the shape's symbol takes:
  the state's resolutions and catalog entries, the reference's row and panel; the drawing a shape's surface does asks no tint, so a frame costs none).
  The state hears the file's colors changing (`shapeTintsDidChange`): it resolves what's mentioned again, telling the observers of the pills whose tint changed,
  and reads the catalog's entries again at the next query.
  Arrows hold mention text too (their label, the kind of Arrows', a product that depends on Mentions: `Arrow.text` is a `MentionText`,
  its placement `overCanvas`, centered; an arrow isn't mentionable: a mention of one shows a dashed pill, and validation warns), so its pills,
  `@` picker and slash commands are the editor's of a note's text, found by Find and listed in Neighbors' Connections tab like a note's.
  A subboard's description is mention text too (`Subboard.description`, Subboards'), edited in its panel's Description tab,
  where it's the shipped `MentionTextArea` (below), and placed nowhere (no `mentionText`), so no canvas draws it and Find doesn't search it;
  its mentions are edges like any, listed and quoted in the Connections tab ([subboards](subboards.md)).
  Shipped: notes (`untitled: { $0.props.text.firstLine ?? FieldValues.name(of: $0) }`: the first line with words, each mention in it "@…",
  so no name holds another shape's, which would grow as notes that mention each other are written; else, for a note with no title and no words,
  its values (Types' `FieldValues.name`: [types](types.md#a-note-that-is-one)), so a note with something in it is a named note wherever Mentions names a shape:
  `@`, `/move-to`, the reference list, Referenced In, the table of contents and an Issues sentence), subboards (`following: .opens`:
  following a mention of one enters its board, `editor.goInto`, where every other kind's is `goTo`), each in its kind's tint, the core's (`x.tint`,
  read from `registry.label(of:)`: a note's yellow, `NoteStyle.tint`; a subboard's indigo, `SubboardStyle.border`, the system's, lighter in the dark;
  a shape that has a color of its own is in that, `editor.ownTint(of:)`, first; a mention's `tint:` says one for a shape, over its kind's,
  which no shipped kind does), so a kind has one color in the list, the picker, the Connections tab, Find's rows and Jump To's, declared once;
  the panel's header keeps its symbol neutral.
  Text holds mentions when its type is `ScopedMentionText<Scope>` (`MentionText` is `<AnyMentionable>`),
  stored as one JSON string with inline `@[label](shape:UUID)` tokens (in a label `\]` and `\\`; `\@[` is a literal `@[`;
  backslashes just before one are doubled), so `canvas draw`'s `text: "…"` works (a draw's string spells a backslash `\\`) and an older reader sees text;
  its `runs` (`MentionRun`: `.text`, `.mention(id, label:)`) are parsed once; equality compares `stored`, so a value read writes back byte for byte,
  and one made from runs is canonical (ids in uppercase); a string literal and `init(plain:)` are plain text.
  Its schema is `mentions.text`, a string, which takes no length or pattern (`MentionTextFormat.checkBounds`).
  The label a mention holds is a snapshot, shown only while its shape isn't live.
  A mention is a name (`ShapeNaming`), not a binding: deleting its shape writes nothing, its pills show the name they hold, dashed (`MentionResolution.missing`;
  `.unavailable` for a shape kept aside, not mentionable, or on a board the app can't show), and undoing the deletion makes them live (redoing it,
  missing again); a copy renames the mentions of shapes copied along, and a cut and paste is a move (Clipboard's),
  so a mention from outside what moved shows it missing between the cut and the paste and live again once it's pasted, on whatever board.
  A note's text became `MentionText` in its v3 migration, which escapes what would now read as a mention through a frozen escaper
  (`MentionTextFormat.escapedV1`).
  What a text may mention is its scope (`MentionScope`): `AnyMentionable`, `Only<Kind>` (a vertical's own kind),
  and `DeclaredMentionScope`s any plugin declares (`registrar.mentionScope(S.self)`, the `MentionScopes` point) and kinds join (`x.mentionable(in: S.self)`,
  `registrar.mentionable(K.self, in:)`); a scope limits what the picker offers and says so in the schema (`x-canvas-mentions`),
  and never refuses a mention that's there; no shipped text is restricted now (a schema card's description was; MentionsTests hold `Only`).
  Who mentions whom is Topology's: each mention is a `mention` edge (`MentionEdge`, a root) from the shape whose text holds it, slot the property,
  repeats counted (Mentions' source on the kinds that can name shapes, `forShapes(adopting: .namingShapes)`, the core's capability over `registry.namingKinds`,
  through `forEachNamingLeaf`).
  `MentionState` (`editor.mentions`, a service) reads it (`mentions(in:)`, in text order; `mentioners(of:)`, file-wide: the board shown's in document order,
  then the other boards' in the file's order), Topology's service, looked up as Mentions' is made, taking each commit in before it;
  it keeps how each shape mentioned anywhere in the file shows now, resolved again for what each change to the edges touched (the mention-typed ends of each
  change Topology tells it, `topology.follow`, whatever caused it, and a commit's `elsewhere`; a move costs nothing; an undo or redo is such a commit,
  so a rename undone gives every pill its name back), so a switch of board reads no mention text and resolves nothing, and the catalog the picker searches,
  which is the whole file's, every mentionable shape with a name on every board the editor can show (walked from the root,
  each owner asked `registry.ownsShowableBoard`, `canShow`'s rule), read as the editor opens or a file or board is put in place,
  and kept up to date by each commit, `elsewhere` included, so a switch reads none of it; never transacting; `labels` (`MentionLabels`, `Sendable`,
  taken in O(1): it shares the state's resolutions until their next change copies them once) is what `plainText` reads for every shape the file mentions,
  to read off the main actor (`text.plainText { labels.label(of: $0) }` is `plainText(text)`; a query's mention text,
  through Mentions' `MentionQueriesPlugin` (which gives queries `:mentions` and `:mentioned-by` too), which takes them as a fact of the file, `MentionedNames`:
  they're a function of the records, so a text search reads only the file; its revision, for a standing query, is `MentionState.labelsRevision`,
  which moves with every write of the resolutions (a mentioned shape renamed, a shape mentioned anew or no longer),
  never for words typed beside the same mentions: LabelsTests), as of the last commit the state heard;
  a mention names a shape on any board of the file and shows it live (`resolve` looks through `editor.shape(inFile:)`,
  the canvas through the core's `context.shape(inFile:)`, a render's lookup anywhere in the file; both find only shapes on boards `canShow` allows,
  so one the file keeps without using is unavailable, never followed), so a rename, a deletion with its board,
  and their undo show whatever board is shown when they happen (`rowsAffected` names the mentioners of the `elsewhere` the table of contents hands it on going
  back); following one (`goTo`) shows its board first, one Back step; the picker lists shapes on every board (matches from anywhere,
  the board shown's first on a tie and with nearness; an empty `@` lists what's near on the board shown, then the boards it's inside,
  so a subboard is mentioned from inside itself (on the line of a command that names its kinds, then the rest of those, on every board: below),
  and a shape may mention itself (left out of its own empty `@`'s nearby, and of a typed query's matches while its name, a note's first line,
  holds the `@query` being typed); `docs/plugin-system.md`, "Mentions across boards"): `observe(_:_:)` tells a view which targets changed,
  `labelRevision(of:)` observes one target for SwiftUI, `rowsAffected(by:)` names the mentioners whose rows a rename changes (`MentionRows.affected`,
  with `context.plainText(_:)` in the row: a note's), `candidates(matching:in:for:)` (for one owner, the text's shape, or for several, `for owners: [ShapeID]`:
  the command bar's selection, nearness from the middle of the box around them and each left out of Nearby,
  and of a typed query's matches while its name holds what's typed, one owner exactly as before) ranks with every list's tiers (FuzzyMatching's `FuzzyMatcher`,
  over the catalog's folded names) on the folded query ([fuzzy matching](fuzzy-matching.md)'s tiers, the best 50; then recent picks and nearness),
  over the catalog's shapes the scope admits (and, of several words, by path: below): for a scope but `AnyMentionable` its **members** (`ScopeMembers`,
  made at the scope's first ask in one pass and kept up to date as each catalog entry is read, taken out with it), so a scope that admits few,
  the public shapes a reference names, costs what it admits and an empty query reads a narrow scope's members whole (`MentionRanking.narrowScope`, 512,
  or an eighth of the catalog) for the nearest, never squares grown over a board; `candidates(matching:in:for:kinds:admitting:)` takes what a slash command asks
  of the one shape it takes, besides the scope ([slash commands](slash-commands.md)); what `kinds` and `admitting` do is said on it:
  a shape either refuses counts toward nothing (not the eight that keep the typo pass from running,
  nor the 50) and a typed query's order is what it was less those; the kinds' members (`MemberSet`,
  keyed by the set of kinds) are made at the first ask in one pass, some 0.5 ms at 10,000, and the scope is asked of each,
  so a narrow scope's own members are not the ones ranked then; a rule alone, asked of every shape the squares gather and then of the whole board,
  took some 4.6 ms at 10,000 to find five subboards; the nearest board is the fewest boards apart,
  up the file's tree to where the two paths meet and down again, on a tie in the catalog's order,
  so `/move-to @` inside a subboard lists a subboard on the root with nothing typed; `follow(_:)` goes to a shape on the next scheduler turn (`goTo`,
  no undo step; ⌘[ comes back), and `hover(_:)`/`endHover(_:)` set `editor.hovered`.
  **By path.**
  A query of several words (pieces split on whitespace, as `PathMatcher` splits them: `MentionMatcher.words(in:)`,
  `MentionCandidates.words`) also finds a shape by its path, as Jump To ranks one ([jump to](jump-to.md); [boards](boards.md)'s `ShapePath`):
  the pieces before the last in the containers it is inside, in order, any skipped, the last group in its name.
  The state embeds Boards' `ShapePaths` (`paths`: each container's parent, name and folded label, read as a query goes through it,
  let go of by `forget(_:)` in `hear` and `forgetAll()` as the catalog is read afresh); the last piece is matched against the names in the same two passes
  (`FuzzyMatcher.ranking`, the filters of the first: the scope's members, `kinds`, `among`, `admitting`, the owner left out),
  and only the shapes it matches that have a container (Topology's `parent(of:)`) are scored by their path through `PathMatcher` rows memoized per query
  (`paths.row(after:_:root:memo:)`, with the last container's row remembered before the memo is asked, since the shapes of one container are mostly together;
  `leafScore(after:keys:placingAtLeast: 1)` over the entry's keys in the catalog's buffer, so no `Label` is made for each shape;
  the shape's container is Topology's `parent(of:)`, 1.3 µs, so read once for a shape the first query of several words reaches and kept in its catalog entry,
  `MentionCatalog.parent(at:using:)`, and read again with the entry, which a commit that changes the shape makes stale:
  [benchmarks](benchmarks.md)'s `pickerPathKeystroke`: a placement that puts a piece in a container,
  so a name that holds every word is not "found by its path").
  The matches are three bands, `MatchBand`, ahead of the score and the adjustments: the shapes whose own name has the whole query at a tier from a substring up
  (exact, prefix, word prefixes, substring), as for one word; then the shapes found by their path that are not already listed, by the path's score;
  then the loose name matches (a subsequence, a typo, its words in another order), a loose match that is also found by its path being in the second band.
  The recent pick and nearness adjust within a band (a pick is worth 100, a skipped container 25), never across it.
  A query of one word is one band, ranked as it always was.
  `forgave` is true if either pass ran its typo tier (the whole query's, or the last word's over the shapes the first pass did not list).
  Path matching is for named shapes: the unnamed members (`listingUnnamed`) are matched by their placeholder label alone, as before.
  A path match carries the characters its words took in the name and in each container's name (`PathMatcher.match(path:placingAtLeast:)`),
  set in semibold in the line.
  What mentions a shape is the file's, read from Topology's edges into it: `isMentioned(_:)` (another shape on any board the editor can show mentions it;
  its own mention doesn't count; its edges, never a board's), `quote(of:around:)` (a mentioner's text around its first mention of the shape:
  about 40 characters of it (`MentionStyle.quoteLength`: what the Connections tab's caption line holds; at 60 the line's cut fell on the mention itself, U8,
  W-evolve-14), a third before the mention and the rest after (the room one side lacks goes to the other), as plain text with live names around the mention,
  on one line, cut between words with "…"; nil for a shape that isn't in the file and for one whose text doesn't mention the shape, a pointer, which is no text;
  read from its record wherever it is, in the board shown and the file read unobserved, `editor.withoutObservingDocument { … }`, the core's,
  and never kept) and `showWhatMentions(_:)` (on the scheduler's next turn, since a menu in text is being handled by the view it ends: ends editing,
  then `goTo`s the mentioners, the board shown's first, so it stays if any are here and else shows the first one's board, one Back step; nothing if none).
  The panel lists what mentions a shape in Neighbors' Connections tab, which Mentions' lights fill (below; [neighbors](neighbors.md)),
  and Show What Mentions is in the canvas's context menu (an item for the canvas in `MentionsMenuGroup`, `.after(ShapeMenuGroup.self)`,
  right after a kind's own items, shown when a shape the menu is for is mentioned), so a list with Mentions needs `ContextMenusPlugin()`.
  Drawing: a kind lists where it draws mention text (`x.mentionText { shape in [MentionTextPlacement(text, in: box, style:, lines:, overCanvas:)] }`,
  the `MentionTexts` point; `x.mentionText { shape, shapes in … }` when where the text is depends on the shapes around it,
  through the `ShapeContext` (an arrow's label sits on its body, from its kept geometry's `label`),
  and `registry.mentionTextPlacements(of:in:)` takes the editor's `shapeContext`; `overCanvas` says the text is drawn over the canvas itself and not on the
  shape's surface, which only Find reads, to wash a hit), its render draws exactly those (`context.drawMentionText`: string drawing,
  each built string kept by what it says and how each mention shows, `MentionTextMemo`: the 2,048 used last, and never one the frame being drawn has drawn,
  so it keeps all a frame draws and the next builds none, each frame's end marked by an overlay that draws nothing; a pill's image is never kept as a bitmap,
  `cacheMode` `.never`; a text that is one pill and nothing else, in fixed lines set from the left (a row's pill),
  is drawn straight into the context with no image, `MentionPillLayout.draw(in:of:)` where string drawing would put it (`MentionTextLayout.onlyPill`:
  arithmetic, no layout made; nil for more than one pill, the font's own lines, centered or right-set text, a line taller than the box and a pill wider than it,
  which string drawing draws as ever), since string drawing draws an attachment's image into a bitmap of its own and then draws that bitmap, each frame,
  most of what a pill cost (450 in a frame took 14 ms and take 2: [benchmarks](benchmarks.md)); it is named as its shape is now like any mention,
  looked up and found in the memo at each draw, so a rename shows on the next frame whatever drew it;
  where the pill lies on whole pixels the two draw the same pixels, and elsewhere string drawing's is its bitmap laid a part of a pixel off, so softer,
  its label up to a device pixel from where text set on the device's pixels lands (a see-through pill, the shape surface's or a missing one's,
  may differ by two levels of rounding: an image goes on whole, its parts one by one, which would differ under a context alpha,
  where no render draws mention text); a pill among words still costs an attachment's image; zoomed out a note is its skeleton, which draws no mention text,
  so a frame there builds no string and lays out no pill, and the memo trims back to 2,048 at its end),
  and `editor.mentionPills(of:)` is where each pill is (world units, `isLive`; `lines`, a rect for each line it's on, `frame` the first,
  `contains(_:)` what a click asks); Find's asking for a range's line rects makes the text's layout and keeps it with
  the text (`MentionTextMemo.Entry.lineRects`: TextEditing's `StringDrawingLayout` over the string with its pills' stand-ins, per width),
  so its rects are a lookup; drawing keeps none (`Entry.pills` places the pills with a layout already kept, else with one made for the call and let go,
  as it did before Find: a layout is a text storage and a layout manager, which the canvas would hold for every text with a pill in it;
  debug builds' `MentionDrawingCounts.layoutsKept` counts the kept).
  `MentionLightsPlugin` (Mentions', id `mention-lights`, after Neighbors, Mentions and arrows' lights in the shipped list:
  [neighbors](neighbors.md)) gives Neighbors mentions' two lights, titled Mentions and Mentioned By (`MentionStyle.mentions`, `mentionedBy`),
  what a shape's text mentions in teal and what mentions it in lavender (`MentionStyle.mentionsLight`, `mentionedByLight`),
  both shown with ⌃⌥ held while hovering (`keys`, said once as the key hint "⌃⌥ Hover", "Show Mentions"), their queries written from `MentionEdge.id`;
  the second's caption, the line under a mentioner's name in the Connections tab, is `quote(of:around:)`; a type's pointer (`field-link`,
  a child of `mention`) is in both as it is lit, though `mentioners(of:)`, `isMentioned` and `:mentions` read plain `mention` edges only ([types](types.md));
  MentionsTests' `mentionLightTests` hold the two queries, their titles, their keys and the hint, the caption and its refusal without Neighbors.
  `MentionFindPlugin` (Mentions', after Find and Mentions in the shipped list: [find](find.md)) gives Find every `MentionTexts` placement's text
  (`forShapes(adopting: .mentionText) { $0.findableTexts("mention text", …) }`, the kinds that list placements: Mentions' capability),
  each mention its live name (`MentionState.resolve`), a placement's place in the kind's list its field; the placements `overCanvas` are another contribution,
  "mention text over the canvas", whose hits are washed ([find](find.md)); a hit in a name is its pill, one character of what a reading counts
  (`MentionTextStyle.lineRects` makes that its pieces),
  mapped from the text read to the text drawn (`text.reading(spelling:)`, a `MentionReading`: the text with each mention spelled as its reader says,
  and `drawnRange(of:)`, a spelling or any of it its pill; a type's highlights map the model's words with it too); `affected` is `rowsAffected(by:)`,
  which Find asks before reading any text.
  One `MentionTextStyle` (font, color, fixed line height, surface, and the lines' alignment, natural unless a kind says:
  an arrow's label is centered) is shared by a kind's render and its editor; a pill (`MentionAttachment`, one U+FFFC, and one more for each
  piece after the first where its name is too long for a line, [below](#a-name-too-long-for-its-line),
  which adopts the core's `ReadsAsText` with the name it shows, `writtenLabel`, no "@": a selection across it, which Find's ⌘F seeds its query with,
  reads as that name) is 17 points tall in 16-point text, so a note's lines keep their 19,
  A pill's colors are made from the text's at strengths that stay dynamic (Palette's `NSColor.dimmed(to:)` and `fading(to:)`, never `withAlphaComponent`):
  a pill is built once and kept (`MentionTextMemo`), and its text's ink may follow the appearance (a prompt's is the label color),
  so it takes its fill, outline, symbol and name from the appearance it's drawn in, not the one it was made in.
  A style says what its pills call a shape (`MentionNaming`): its label, or its headline, what else it's called where it has that (a pull request's title,
  the kind's `detail` where it says the detail is one, `detailIsName`: pull requests and stacks, never a meeting's day), for text that's read on
  its own.
  Drawing, the editor, Find, the parts and `mentionLayout(naming:)` go by the style's; what a text stores is the label whichever shows.
  A label's pill is at most 16 em wide, a headline's 24 (`MentionStyle.maxWidth`, `maxHeadlineWidth`), as it's a sentence.
  A style may set a text's first letters in another font (`MentionOpening`, `opening(with:)`: a prompt's `/name` in its card's own letters);
  drawing, measuring, `lineRects` and the editor (`restyle(_:)`) all go by it.
  Its `room` is kept clear after them, by a kern on the last, for a mark that reaches past them.
  A placement's `names` say what a pill was called once, over both (`MentionResolution.called`).
  and its kind's symbol is centered in a slot an em wide (`MentionStyle.symbolSlot`, as wide as the widest shipped symbol; a wider one is drawn smaller),
  so a live pill is as wide as its label makes it whatever its kind: text measured from itself alone,
  where no shape is looked up (`MentionTextStyle.measuredString(_:width:)`: a kind's `DerivedProps`, a note's height, from its text),
  makes each mention a live pill by the name it holds, as wide as it's drawn while its shape is called that (one drawn missing has no symbol, so it's narrower).
  Its faces (Selection's; Types' `RelateOffer` is asked before them on a pill in a type's words that names a type it is not yet related to,
  and takes its single click to open `Relate to <Type>`, keeping the double-click and the hover:
  [relationships](relationships.md#relating-from-the-words-the-offer)): a click on a pill edits its shape from the pill (`beginEditing(_:at:)` at its center,
  unless the shape is read-only), a double-click on a live one of a read-only shape goes to it (an editable shape's text view took the click before),
  and the pointer over a live one hovers what it names, if that's on the board shown; none on a note drawn as a skeleton, zoomed out, where a click selects it,
  a double-click edits it (a read-only one's is refused, going nowhere) and the pointer hovers it.
  The editor is `MentionTextView<Scope>` (an `EditingTextView` on TextKit 2: a note's and the panel's `MentionTextArea`'s;
  `onPointer` hears where the pointer is over it, for a host's own hover, a type note's highlights; on the canvas,
  where nothing of the panel's is set but ⌘↩ (which ends editing there), it's a plain text view;
  its delegate hands its host only the delegate methods `HostlessTextDelegate` answers, which answer as no delegate would once the host is gone,
  since a text view reads what its delegate answers once, and a box's coordinator may go before its view leaves the window):
  a click on a pill selects its characters (the text plane; the note is the shape plane), a double-click on a live one follows it (the press is the view's to
  its release, which never reaches the canvas), Delete, typing and ⌘C/⌘V treat it as text (the stored form under `.mentionText`, "@Label" as plain text;
  a pasted whole token becomes a pill), its menu has Go to “Name”, Show What Mentions “Name” (a live pill,
  unless the text is the target's own and nothing else mentions it; on the scheduler's next turn too) and Remove Mention,
  it keeps its pills live with no edit (each holds the name the board holds for it, shown once its shape goes, as the canvas shows it),
  `placeSelection(at:selectingWord:)` puts the selection where editing began (`EditContext.startPoint`: on a pill, the pill, `selectPill(at:)`; on text,
  the caret, or the word for a double-click, `startClickCount`), and after its own undo or redo, which TextKit 2 tells no delegate,
  it shows the pills put back as their targets are now and calls `didChangeText()` if the text isn't what it last reported,
  in any window (a `BoardWindow`'s `textUndo` tells the text it changed after its undo too, which finds it reported: its host commits only a changed value,
  so each undo writes once), and only its own steps of undo go with it as it leaves its window (a `BoardWindow` forgets them anyway as the text loses the
  keyboard; any other window's undo manager would keep them); editing, with its picks, Remove Mention, pastes and typing, is one board step,
  which the board's Undo, ending editing and closing the picker first, takes back whole: "Typing" when it began on a note already there (a click on a pill
  included), and one with the action that began it when there was one (a note placed and typed into is "Add Note");
  accessibility counts a pill as the characters the text has for it, and reads it once, by name and kind.
  `@` typed where a word starts opens the picker (`textView.picker`, a `MentionPicker`, headless, built on TextEditing's caret list:
  its `CaretList` shown in a `CaretListWindow`, a child window that never takes the keyboard, at Mentions' size): Recent and Nearby for an empty query,
  else the matches, a shape that's read-only wherever it is in the file (`MentionCandidate.isReadOnly`, `editor.isReadOnly(inFile:)`: locked, in a locked frame,
  or on a locked subboard's board, at any depth) listed all the same, marked with a trailing lock (`MentionStyle.readOnlySymbol`:
  MentionsTests' PickerTests hold one on a frozen pocket's board and a pocket's on it, shown or not); "No matches" or "Nothing to mention"; ↑ ↓,
  Return and Tab pick, Escape (or ⌘.) closes, as does a query past 80 characters; a pick replaces `@query` with the pill and a space, one step of undo;
  while it's open the text's substitutions are off (`CaretListSubstitutions`).
  The view also hosts slash commands (`textView.slashCommands`, a `SlashCommandTyping` made when a shape owns the text and the editor has `SlashCommandsPlugin`,
  else nil; [slash commands](slash-commands.md)): a `/` on an empty line lists what the shape offers in the same kind of list,
  Return on a line that is a command runs it and takes the line out of the text, and a pill in a command line is a shape it's given;
  on the line of a command that takes one shape the picker lists only the shapes the command admits (the view passes the kinds and the rule of
  `slashCommands?.admittedShapes(at:)`, a `SlashShapeRule`, for the `@` just typed to `MentionPicker(at:mentions:scope:owners:kinds:admitting:)` with the shapes
  its commands type for, `slashCommands?.target.shapes`, else the owner (`owner:` is that for one), which hands them to `candidates`,
  so what's picked there is a shape the line accepts; any other line lists as ever); what's typed after a `/` finds shapes by name through the view's own search
  (`shapes(matching:)`, the `SlashShapeSearch` it hands the typing: `candidates` for the same owners as the picker on a plain line, no kinds and no rule,
  each with its place, else its kind's detail), whose best few the slash list offers to the commands that take a shape, so `/gro` lists `move-near Groceries`;
  with no owner it hosts them for another target (`hostSlashCommands(for:)`, the command bar's field, typing for the selection),
  and it may be one line (`isOneLine`: Return and line breaks insert nothing, a line break or tab pasted or dropped is a space in place, a pill staying a pill,
  and `onEmptied` hears the text emptied); `caretListWindow` is the `@` picker's or the slash list's, the picker's keys come first while it's open,
  and `show(_:)` closes both.
  In the panel, `MentionTextArea($x, \.field, height:placeholder:onCommit:)` is a `DetailTextBox` over a `MentionTextView` (`MentionStyle.panelText`:
  the panel's font, the label's color and a neutral surface, so pills are tinted; its owner `$x.shapeID`, the shape itself, which its picker may offer): pills,
  the picker, copy and paste, a pill's click and double-click and its words' spelling checked as in a note;
  it writes the field on every change (a run of writes is one step, named for its section, "Change Text", its picks, Remove Mention and pastes included;
  the picker is a board's child window, so a click on it doesn't seal the run), shows what the shape says only when that changed from elsewhere (`show`:
  pills as their targets are now, the picker closed, nothing written back), and redraws a pill whose target is renamed, writing nothing;
  while the picker is open the view holds keys (`holdsKeys`: Return and Tab pick, Escape or ⌘. closes it, a second leaves the panel); read-only (a lock,
  `detailUpdating`) it's dimmed as one, text and pills (`showEnabled`, by `alphaValue`), opens no picker (a lock landing closes it),
  and its menu has no Remove Mention, while a click still selects a pill and a double-click on one still goes.
  Text of which only some takes mentions says so (`takesMentions`: where it doesn't, `@` is a letter and a mention pasted as text is its characters);
  a view made before its text is known is given the shape and the style later (`host(_:owner:style:)`), and a subclass whose text stands for more than its
  characters overrides `mentionText`: Types' row field and its form's cell editor are both ([types](types.md#mentions-in-a-value)).
  A box that grows with its text says how wide a pill may be in it (`widestPill`), as its line is that wide only once the text is, and a host that puts
  an `@` in the text itself, or opens on one that was typed, asks for the picker (`listMentions()`): FormulaFaces' field does both.
  `MentionText(_: SlashArguments)` is what was typed after a command's name with its pills the mentions they are, for a command that writes it in a text.
  A subboard's Description tab is the one shipped kind's ([subboards](subboards.md)); MentionsTests' fixtures hold it: `Jot`'s Text, and `Brief`'s Blocked By,
  which commits.
  `MentionValidationPlugin` (Mentions', on Validation, after `ValidationContentsPlugin` in the shipped list: one rule,
  `forShapes(adopting: .namingShapes) { $0.validate(ignoringMoves: true) { … } }`, on the kinds whose shapes can hold names,
  `namingKinds`) warns in Mentions' words (`registry.mentionProblems(of:lookup:)`, `MentionProblem`: the property the text is in,
  and a sentence) about a mention of a shape that can't be mentioned (“Arrow” can’t be mentioned., named as the mention holds it, else by its kind),
  one outside its text's scope (“Groceries” can’t be mentioned here., only for scoped text, named as it's called now),
  and text that looks like a mention but isn't (`text.lookalikes`: from an unescaped `@[` that starts no mention and has `(shape`, in any case,
  later on its line before the next `@[`, through the first `)` after that, quoted to 30 characters,
  “@[x](shape: 7C1E…” isn’t a mention.; one byte pass tells text without, and text made from runs never has one), each target once per text;
  never for a missing shape (its dashed pill says so), one kept aside, or one on another board (targets are looked up on the board shown,
  the only board Validation checks).
  How a script names a mention: `MentionTextFormat.resolvingNames(in:_:)` (public, generic over the error its `resolve` closure throws) writes each `@[name]`
  that isn't already a whole mention as the whole mention of the shape `resolve` gives for the name, in text order, repeats included (its grammar,
  one with `parse`'s, and its cost, said on it; its output is an array of scalars, a string appended to copying itself whole each time).
  `registry.mentionAdmission(of:scope:)` asks, from what a text's schema says beside its reference (`x-canvas-mentions`, nil for none),
  whether the text may mention a shape: `MentionAdmission.admitted`, `.notMentionable`, or `.outsideScope(admits:)` (the kinds the scope admits:
  a declared scope is found by its title, `joinsScope`); a scope it can't read is none.
  Mentions' own `MentionTextsPlugin` is where `canvas draw` uses both (the text format for `MentionTextFormat.mediaType`, `describes` `@[Title] mentions`,
  whose lookup is Draw's `DrawTextContext.shape(called:admitting:)`: [command line](command-line.md)), so a script writes `@[Owner]` and never an id;
  `@["orders".customer_id]`, a name and a row as a statement names one (DrawScript's `ShapeName.parsingRow`), is a row's mention,
  found by `DrawTextContext.row(written:admitting:)` (its shape as a title is, its row as an edge's end finds one, `Drawing.row(named:among:said:fold:)`,
  among the rows the shape has as the script starts) and written with its row's address and `MentionAppearance.row`'s label
  (`MentionTextFormat.resolvingMentions(in:_:)`), and refused (`invalid_value`) in a text a scope holds to some kinds, whose picker lists no rows;
  a quoted name with no row after it is a title as ever.
  A title that no shape the text may mention has is refused (`unknown_title`, `ambiguous_title`, or `invalid_value` saying why), and `@[]` is refused;
  only the hints of `unknown_title` and of `@[]` add how to write `@[` as text (`\\@[` in a script's string), since a title two shapes have,
  or a shape that can't be mentioned, was meant as a mention and its hint says only how to mend it.
  `MentionsPlugin` comes right after Titles in the shipped list, and needs Selection (so Keyboard) for its faces and ContextMenus for Show What Mentions.
- A pill's name and a list's line (public, for the plugins on Mentions): `MentionResolution.shownLabel(stored:)` is what a pill reads (the live label,
  else the stored name, else "Deleted" or "Not available"), and `MentionAttachment` calls it.
  `MentionChoice` (`MentionChoices.swift`) is a candidate and where it is (`MentionPlace`, `MentionPlaces.swift`: `MentionState.place(ofShape:)`,
  the names of the containers it is inside, outermost first, joined by " › " as a path says them,
  an untitled one by what its kind is called and set fainter (`detailDimmed`), less those the board shown is inside when the shape is inside it too,
  so a shape directly on the board shown has none; for a shape in no container left, the name of the board it is on when that isn't the board shown,
  `MentionState.boardName(ofShape:)`: what Boards calls it, `editor.name(of:)`, its owner's title, else its kind's placeholder, "Untitled Subboard",
  else its kind's name, with the file's name for the root and "Board" only while it has none: Mentions imports Boards for it,
  so the picker's line says what the path, the table of contents and Find say), and `MentionChoice.items` is the lines a list shows for them (the matched
  letters, the kind's symbol and tint, the place at the right, folded in the row's room when it is too long (`MentionPlace.steps`,
  a `PlaceStep` for each container with whether it opens a board, handed to the row as `CaretListItem.place`, a `CaretPlace`: `PlaceFold`,
  as the pill's line and the table of contents' rows fold, the first name, "…", the nearest whole, the names the query matched kept when they fit,
  boards in semibold; Mentions imports Chrome for the steps), "Kind · Alpha › Beta" when two are called alike (the kind is the place's `lead`), spoken "Ann Lee,
  Note, in Alpha › Beta, 1 of 3"); the Reference picker's rows are these (`ReferenceChoice` is `MentionChoice`).
  The `@` picker's own rows (`MentionPicker.listRows`, its `list` public) say the place where the shape has one ("Alpha › Beta", the path,
  in the place of the kind's name: the symbol in its tint already says the kind, and the spoken text does), else the kind's detail, and are spoken "Checkout,
  Note, in Alpha › Beta, 2 of 7", as Jump To says it; a candidate carries its place (`MentionCandidate.place`).
  A detail that is the shape's own and not its kind's name (`MentionAppearance.ownDetail`: a pull request's title) is what else it's called: a typed
  query finds it where the whole query is in the detail (`MentionCatalog.described`), its own name winning a tie, and the picker says the detail even
  of a shape in a container, in the place's stead. A prompt's row and its pill say it too.
  `candidates(…among:)` takes the shapes the caller has found (ids): it does what `kinds` does for a set no kind names, so only those of the catalog are ranked,
  a typed query ranks them alone, and an empty one lists them nearest first on the board shown and then on every other board, as many as a query lists,
  without asking a rule of every shape on the board (a row's list of the notes it may name passes them).
  `MentionSurface.outlined` is the pill of a row or a cell that names a note: white, a hairline outline in the text's color at 20%, no symbol, ends fully round,
  taller than a text pill's and its label as large as the text (`MentionStyle.outlined*`); a pill whose target is gone is dashed as on any surface.
  It is the style's, so `drawMentionText` and `MentionAttachment` draw it as they draw any.
  `MentionSurface.capsule` is the pill of a text on a card that names shapes in capsules of its own (a row's), so the two are one look: ends fully round,
  black at 12% (white at 16% in the dark), its symbol in the text's color, regular, and its label 11/13 of the text (`MentionStyle.capsule`).
  It reaches down to the font's descender and is 16/13 em tall, so a line of 13-point text 18 points tall keeps its height, and those of two lines are apart.
  Each surface's metrics are one `MentionPillMetrics` (`MentionSurface.pill`), in ems: a new surface is a value of it and its colors.
- **Another list of the catalog's: ⌘L's picker** (Connections, `ConnectPicker`, [connections](connections.md)) ranks
  `candidates(matching:in: AnyMentionable.self, for:, kinds:, listingUnnamed: true, admitting:)` over the kinds a connection from the source could end on,
  on every board of the file, with the lines `MentionChoice.items` makes (the place each shape is in) and `didPick` for a recent pick;
  Connections imports Mentions for it.
  `favoring:` (a shape, and so its rows) is what it would sooner list between equals, what a connection to would mean something to:
  first in each section of an empty query (recents, then nearby), and given `MentionRanking.favoredBonus` (45) for a typed one,
  with nearness under the gap between two tiers of a match, so a better match is never passed.
  No other list gives one, and nothing it costs moves.
  MentionsTests' `partCatalogTests` hold it.
- **Rows in the catalog** (`MentionPartCatalog.swift`, read from the core's `PartedShape`, no point of Mentions' own):
  each named entry's parts (a table's columns: `registry.parts(of:)`), their names folded once, the keys back to back in one buffer,
  read with the entry and again only where their names, kind words, leads or order changed, gone with it,
  so a commit costs the rows of the shapes it changed (`listedParts(of:)` says what's held, for tests).
  A list asks for them with `candidates(…listingParts:)`, a rule over each row's `PartAddress`: then, for a typed query,
  a row that stands alone (an endpoint) is matched by its name in the name's band, and every row by its path,
  its shape's containers and then the shape's own name before its name (`paths.row(after: shape)`, `leafScore(…placingAtLeast: 1)`), in the path's band,
  ranked with the shapes by band and score; a row that doesn't stand alone (a column) is never found by its name alone, so `id` doesn't list every table's.
  The query's words split at a dot followed by a letter too (`PathMatcher(_:splittingDots:)`), so `orders.cust` is `orders cust`.
  A row is a `MentionCandidate` with `part` (its `PartName`; `address`), its appearance its own (its name, its lead's symbol else its shape's, its kind word:
  "customer_id, Column") and its place its shape's place and then the shape.
  Only the shapes the list would list have their rows listed, and only those the rule admits.
  A shape that is all its one row is (an endpoint taken out of an API: `PartName.isItsShape`, set by the `endpoint` kind alone,
  never inferred from an API having one endpoint, whose endpoint is listed beside it) is listed once, as `candidates(…ownRows:)` says (`OwnRows`):
  `.row` for the `@` picker and ⌘L's (its row in the shape's place, found by the shape's name too, typed or in Recent and Nearby:
  a mention of it then has one address and one look as the endpoint is taken out and put back, and a taken-out endpoint is joined at its row,
  the shape no end of a connection), `.both` by default (U10, review U6-E2). ⌘L's picker asks,
  and the `@` picker in a shape's own text on a plain line (`MentionPicker(…listingRows: true)`, which the text view passes where what's picked is a mention:
  an owner, no command's kinds or rule, no `onShape` or `onWords` host), whose pick is a mention of the row (below).
- **Mentions of a row.**
  Mention text names a row after its shape: `@[label](shape:UUID/row:ID)`, the row's id the shape's own (`PartID`), and no stored value changes meaning,
  so nothing migrates.
  `MentionRun.mention` carries a `PartAddress` (a shape, and a row or none; `MentionRun.mention(_ shape:label:)` makes a shape's),
  so every reader of runs was found by the compiler; `mentioned` is still the shapes (a row's, its shape), `mentionedTargets` the addresses.
  The grammar reads a row's token in each of its passes (the scalar parse, the byte pass of `plainText(stored:)`, `resolvingNames`' check for a whole mention);
  a `/row:` that isn't a UUID is text, and a look-alike.
  The label a row's mention holds is the name its pill shows when it's written: an endpoint's full name, its method and full path ("POST /orders/{id}/refunds"),
  and a row that doesn't stand alone with its shape's name first ("orders.customer_id", as draw names one and the picker finds one):
  `MentionAppearance.row(_:of:)`, whose symbol is the row's lead's (else its shape's), kind name its kind word, tint its shape's, and `lead` the row's,
  so a pill of an endpoint draws its method in its chip in the symbol's place and the path after it (`MentionPillLayout.chip`, `MentionStyle.chip*`,
  the row's colors on every surface; text measured from itself alone, which knows no lead,
  takes a row's label that opens with a word in capitals and then a path, a space and `/`, for a chip's (`measuredString`),
  so a note's derived height holds an endpoint's pill at the width it is drawn, and a column of a table titled with a word in capitals (`API Keys.id`) keeps its
  symbol's slot, as it is drawn).
  A row's mention resolves (`MentionState.resolve(_: PartAddress)`, `registry.mentionResolution(of: PartAddress, lookup:)`,
  the canvas's `MentionResolver`) to its shape's live record and then the row there (`MentionResolution.row`): live while the shape has it,
  missing once it doesn't (deleted, moved away: dashed, by the name it holds), unavailable with its shape.
  A row's pill costs a look-up on the canvas, not its shape's size: the canvas's resolver finds a row among its shape's parts kept by id (`PartNameCache`,
  `MentionStyle.partNamesKept` shapes, each with the record it was read from and used while the shape is that record:
  `MentionDrawingCounts.partsRead` is how many times a shape's parts were read, held by `RowMentionTests`),
  and the state reads a shape's parts once for all its mentioned rows (`trackRows`, `resolveRows`: at open, on a mention edge change, on a file put in place).
  The state keeps a shape's tracked rows beside it (`rowResolutions`, by shape: every row the file's mention edges name, and those text views observe,
  `observe(_:rows:_:)`), resolved again with their shape, so a commit costs the rows of the shapes it changed (a header retyped re-resolves the API's tracked
  endpoints, E5); an observer of a shape is told when it or one of its tracked rows changes, `labelRevision` bumps for both,
  and `MentionLabels.label(of: PartAddress)` reads a row's name off the main actor.
  Its edge is a `mention` to the row's shape with the row as its target part (`toPart`): what mentions a shape still counts it (`mentioners(of: ShapeID)`,
  `isMentioned`), and `mentioners(of: PartAddress)`, `isMentioned(_: PartAddress)`, `quote(of:around: PartAddress)` and `showWhatMentions(_: [PartAddress])`
  filter on the edge's part (a quote around a shape as a whole is around its first mention of it or a row of it).
  Following one (a double-click, Go to Mention, the menu's Go to, ⌥Tab's part, `follow(_: PartAddress)`) goes to its shape (`goTo`, its board shown first,
  from any board) and selects the row as an item of it (Selection's `selectItems`); a row inside a folded group is selected as the item that stands for it,
  and the shape is not unfolded; the canvas's Show What Mentions, with rows of the one shape selected as items,
  is about those rows (`MentionMenus.rowsOrShapes`), as the panel's Mentioned By is; hovering one hovers its shape.
  A shape that is all its one row (`PartName.isItsShape`: an endpoint taken out of its API) is mentioned as that row however the mention was written:
  draw's `@[createRefund]` writes the row's address and label, as the picker does, and so does a whole mention an agent writes (`@[…](shape:ID)`:
  `ScopedMentionText.rowing(wholes:)` writes it as the row with the row's label), so every mention a writer makes holds the row's address and label and is
  measured as drawn; one made some other way (an old file's) resolves as the row all the same (`MentionResolution.whole`, in `MentionState.resolve`,
  `registry.mentionResolution` and the canvas's resolver, which reads parts only for a kind whose shapes are each one row, `PartedShape.isAllItsOneRow`),
  so its pill is the method's chip and the path wherever the endpoint is, but is measured from itself alone by the label it holds, as a renamed shape's.
  Picking such a shape in the `@` picker is a pick of the shape (Recent lists it, as its row),
  and a query that found it by its shape's name lights that name in the place line.
  A copy renames its shape and keeps its row (`renamingShapes`); a row moved to another shape is named where it went in the step that moves it,
  by the core (`Transaction.moveParts` renames the parts named in the values of the shapes that name the moved rows' shapes: `ShapeNaming.renamingParts`,
  which `ScopedMentionText` implements, through Topology's index of what names a shape, `standInLookup(…namers:)`), a read-only mentioner left as it was,
  its pill dashed; and a shape that was all its one row, gone as the row went into another shape (a taken-out endpoint put back, dragged,
  pasted after a cut or moved by `moveRows`), is named as that row where it went, a mention of it as a whole too (`moveParts` with the shape as a whole for a
  key: `ScopedMentionText.renamingParts` renames a whole mention the move gives an address, keeping its label).
  Types' and LanguageRules' readers take a row's mention for no type (`SchemaReferences`, `RelateOffer`).
  MentionsTests' `rowMentionTests` (`RowMentionTests.swift`, over CanvasTesting's rosters with their rows as items) hold the stored form, a copy and a move,
  a row live, renamed (its own name and its shape's), deleted and undone, its edge and what mentions a row, a move through `moveParts` and a locked mentioner's,
  the picker listing rows (a row picked is no recent pick: recents are shapes), the parts read once for a frame's pills,
  and a row's pill on the canvas followed to its row; `rowFollowTests` (`RowFollowTests.swift`) the ⌥Tab part and Return, a double-click,
  the pill's menu in the text edited, Go to Mention (⌥⌘↩) and how a row's pill is read aloud,
  Show What Mentions of a row and from the canvas's menu with a row selected, and a row followed from another board;
  `rowCrossBoardTests` a move renaming a mention on another board in the step (Undo, a locked one there left as it was);
  the grammar's fuzz (`TextTests`) mixes rows' tokens in.
  CompositionTests' `takenOutMentionsShippedTests` hold a taken-out endpoint's mentions (the picker's, typed on its board and on another; draw's, on each;
  one of the shape as a whole) and pills through put-back by its chip, a cut's paste, take-out again, Undo and Redo, on its board and another,
  drawn alike and measured as drawn; MentionsTests' `partCatalogTests` the listing and the whole mention's look over a fixture kind;
  `rowPanelShippedTests` hold E5 panel 1: a note's pill of an endpoint following its header retyped from /orders to /purchases.
- The words row: a host that takes words as well as shapes sets `MentionTextView.onWords` (`(words, range)`),
  and its `@` picker is made with `wordsRow: true` (`MentionPicker(at:wordsRow:search:)`): while what's typed after the `@` isn't blank,
  the last row is the words (`MentionPickerRow.words`; `MentionPicker.wordsItem(_:separated:)`, the row every list that takes words draws and says:
  `magnifyingglass` and the text verbatim, a line above it when shapes are listed, VoiceOver "Words, …", a reference's list's too),
  highlighted once no shape is left (`isHandoff`); picking it closes the list and hands the host the words and the range they cover, the `@` with them.
  With no `onWords` the picker is as it was ("No matches" when nothing is found).
  A host that puts in something of its own for a shape sets `onShape` (`(candidate, range)`): a pick closes the list,
  notes the pick as recent and hands the host the candidate and where `@query` is, in place of a pill (a rule's box puts the shape's name in as a chip,
  [language rules](language-rules.md)).
  MentionsTests' PickerTests and TextViewTests hold both.
- A name nothing has makes a shape (`MentionMakings`, `MentionMaking.swift`): a kind says `x.madeByMention()` (sticky notes do),
  and the picker of text in a shape's own words offers to make one called what's typed.
  The point is keyed by kind, switched by kits (read through the editor), and refuses a kind that can't be mentioned, holds no title or that no tool places.
  Offered where `openPicker` lists rows (an owner, no slash command's line, no `onShape` or `onWords`),
  while the board takes shapes and the text's scope admits the kind (`MentionState.makings(in:)`).
  The row is `MentionPickerRow.new(making, called:)`, "New note “Pricing page”", its name `TitleProperty.folded` of what's typed.
  It stands after the last match that is **meant** (the substring tier or better, found by its place, or `FuzzyMatcher.isAbbreviation`),
  over those that only have the letters or are a slip away, a line on each side of it; matches are never reordered for it.
  None when a shape listed is called just that (the exact tier; a row of a shape called that doesn't count).
  With nothing recent or nearby the empty query's one quiet row is "New note “…”" in place of "Nothing to mention".
  While the row is first (nothing is called that) the list closes once what's typed reads as a sentence (`Closing.writing`, `readsAsWriting`):
  past `nameWords` (6) words, or a space after `, ; ! ?`, or after a period that ends a word of more than `abbreviationLength` (3) letters.
  Picking it: `MentionState.make(_:called:for:mentioning:)`, one step named "New Note":
  the kind's placement by hand (`placementByHand(for:)`), settled, titled, made as its kind says one beside another is (the registry's `madeBeside`),
  at `Surroundings.nearest(to:put:)` of the shape typed in (or `editingStandIn`, what stands for it on the board shown), else `anywhere(put:)`,
  then the pill where `@query` was, through the same `replace` as any pick.
  Where nothing could be put down the text stays as typed, and where the text refuses the pill the shape goes again.
  It is noted as recent, glides from the middle of the shape typed in, and the step is announced.
  The view moves only where no spot in it was clear, and only where the shape typed in fits in view with the new one
  (`revealTakesAway`): zoomed in too far for both, it stays on the words.
  The text's undo: `registerUndo(of:isThere:)` puts an action in the undo manager's own group with the words' change, which only says what is due (`remade`);
  `undoDidChangeText` then takes the shape away or puts it back (`MentionState.remake`) and tells the host the words, in one group under the step's key
  (`undoHistory.group(_:goingOnWith:_:)`, [undo](undo.md)), so one taken back leaves no step on the board.
  A shape that isn't as it was put down, or that another is joined to (an agent's arrow), is someone's by then, and stays.
  MentionsTests' `makingTests` hold it over a fixture kind, and CompositionTests' `mentionMakingShippedTests` walk it by keys on notes, in a board's window:
  a new board, things round the note, a frame that says what belongs in it, an arrow's label, a subboard's description.
  The gallery's `mention-new-…` states draw its first minute.
- Following a mention by keys (keyboard navigation's principles 1, 3 and 10).
  Three commands, Mentions' own (`MentionCommands.swift`), run in the menu bar and by key while text has the keyboard: Go › Go to Mention (⌥⌘↩;
  ⌘↓ is the text's move to the end, so not Open Selection's), Go › Show What Mentions and Edit › Remove Mention, each `.betweenPresses` (not `.whenIdle`,
  which hands the key to the text) and enabled when the selection of the text with the keyboard is exactly one pill,
  else when the caret touches one (before it first).
  `MentionTextView` tells `MentionState` when it takes and gives up the keyboard (`enter`, `leave`: the note's editor and the panel's `MentionTextArea` alike),
  and the commands act on that text through the state the pill's right-click menu goes through (`follow` on the scheduler's next turn, `showWhatMentions`,
  `removeMention`); so each is dimmed with no pill there, Go to Mention and Show What Mentions with a pill that is not live (Show What Mentions also when
  nothing but its own text mentions the target), Remove Mention in a text that cannot be edited, and the key goes on to the text (Return still types a newline).
  A selected note that is not being edited, and is not drawn as a skeleton (no pill is drawn there), lists one part per live mention (`MentionParts.swift`:
  "Go to <name>", a link, in text order, a target mentioned twice listed once at its first pill, the rect from `mentionPills(of:)`,
  scoped to the kinds that draw mention text), so ⌥Tab reaches them, Return or Space follows and VoiceOver names them.
  Tests: `followKeysTests` (FollowKeysTests: real key events through the window and the menu bar's items, in a note's editor and the panel's box;
  the ⌥Tab walk).
- **The command bar's field** (`MentionSlashBarPlugin`, id `mention-slash-bar`, `MentionSlashBar.swift`; [slash commands](slash-commands.md)):
  Mentions' text as the bar's field, through the bar's point (`registrar.slashBarField(namesShapes: true) { … }`, the report's `slash bar field`),
  so a pill typed there is a shape a command takes and `/move-to @Groceries` moves the shapes selected into it as one block.
  Each time the bar opens it makes a `MentionTextView<AnyMentionable>` with no owner (no shape owns the bar's text, and nothing writes it to the board),
  one line (`isOneLine`), set up as the bar's own field is (`SlashBarField.setUp`), in `MentionStyle.barText` (the bar's font, the label's color,
  a neutral surface, so its pills are tinted as the panel's are), hosting slash commands for the bar's target (`hostSlashCommands(for:)`,
  the shapes selected or every shape on the board, the pill reader as a note's), its Escape, the keyboard leaving, its text emptied and its typing's `willRun`,
  `willAnswer` and `didEdit` the bar's events; its `@` picker lists for the shapes selected (`owners:`): nearest their middle first, each left out of Nearby,
  and on a command's line only what the command takes for all of them (`/move-to`'s rule asks `Drop` for the block);
  opened on every shape it lists for no owners (`MentionTextView.openPicker`: near all of them is near nothing).
  A plugin value of its own, right after `MentionsPlugin()` in the shipped list (after the bar, whose point it fills, and Mentions, whose view it makes),
  so a list with Mentions needs no bar; without it, or with no `MentionState`, the bar types in its own field, which names no shape.

- **A shape that is its words** (`TextCards.swift`): a kind says `x.textCard(words:make:write:)` (`TextCards`, a box kind, once each):
  its words as mention text, one made of words in a rectangle, and others put in their place, each on the shape's own record.
  `registry.words(of:)`, `write(_:to:)` and `append(_:to:)` (what a transaction writes back) and `newTextCard(_:in:)` are what reads, writes and makes,
  naming no kind; `x.makesTextCardsByDefault()` says which kind a new one is (`TextCardByDefault`, one claim, of a text card).
  `MentionText.appending(_:)` puts the added words on a line of their own.
  Sticky notes are the one shipped: a new note keeps the rectangle's height as the least it is and grows past it with its words,
  and words written grow it as typing would (`noteTextCardTests`).

- Mention text a plugin draws on shapes of kinds it doesn't define (Types' rows, under a note's words) is registered by that plugin,
  `registrar.forShapes(…).mentionTexts(in: "values") { record, editor in placements }` (`MentionTextsBeside`), and it draws exactly those placements:
  `mentionPills(of:)` reads the kind's own first and then these, so their pills are faces, parts, lights and stops of ⌥Tab as the kind's own are.
  A leaf of text that stands under a name says it (`CaptionedMentionText`), and the quote of what mentions a shape begins with it (`owner: @Ann`).

## Layout by names

- A geometry measured from mention text (an arrow's label), or letters fitted to it (a plain note's), can't read what a mentioned shape is called now
  (it may be on another board),
  and a rename writes nothing to the text that mentions it, so a kind opts in with `x.mentionLayout { $0.props.text }` (`MentionLayouts`,
  `MentionLayout.swift`) and Mentions hands its geometry the names as a layout input, `MentionLayout.names` (`context.mentionNames(of:)`:
  one name per mention in text order, nil when each is the name the text holds; `MentionTextStyle.measuredString(_:width:names:)` measures with them).
  `MentionState.refreshLayout` sets it, through `editor.setLayoutInput`, for the shapes of those kinds that mention a target whose resolution a commit changed
  (`lastAffected`, file-wide, any board), whose text a commit added or changed (a pure move isn't one, so a drag costs nothing here),
  or that a file opens with (`layOutMentioners`), and takes it back for one removed or a file put in place.
  It costs the shapes named, a lookup each for kinds that didn't opt in, and the editor works out again only those.
  A pill drawn missing or unavailable is still measured by the name it holds.
  Nothing is stored.
  A note's height is a stored prop derived when its text is edited (`DerivedProps`), which a rename never changes: a note that mentions something
  is laid out as tall as its words need by the names they show now, if that is taller than it stores (`NoteLayout.size(of:rows:names:)`,
  [editing](editing.md)), so a rename to a longer name never puts a line past its end.
  ArrowsTests' `LabelMentionTests` hold the arrow's, StickyNotesTests' `noteLayoutTests` the note's.
- <a id="a-name-too-long-for-its-line"></a>A name too long for its line flows with the words (`MentionPieces.swift`; the owner's pick of 2026-12-29,
  over a chip two lines tall, which moved the lines after it by a point between the canvas and the editor).
  A pill is whole while it's no wider than 16 em (`MentionStyle.maxWidth`) and its text's line: short names look as they always did,
  and one that fits a line but not what's left of it goes to the next whole.
  Wider, it's in pieces, one for each of its words as text breaks (`MentionPieces.words`, CFStringTokenizer's line breaks), a word wider than the line
  broken in it, never more than `MentionStyle.mostPieces` (32: past that the shortest side by side are joined).
  Each piece is an attachment, a U+FFFC of its own: the first the mention (`MentionAttachment`), the rest `MentionContinuation`s, which name nothing,
  so whatever reads a text for its mentions still reads each once.
  String drawing and TextKit 2 both break between two attachments as between two words, and the pieces are as tall as the pill was,
  so the lines are where they were and the editor breaks where the canvas does.
  Pieces side by side draw as one pill: round at its two ends, open where a line ends (`MentionPillLayout.shape(of:in:inset:)`, and `outline(of:in:inset:)`,
  whose dashes go on from piece to piece).
  `MentionFlow` says which way: `.words` for the canvas and what's measured; `.cut`, "…", for one line (a row's value, a placement of one line,
  the command bar's field, a pill made by itself); `.edited` for a text view.
  A host with a text of its own (Prompts' pages) makes its pills `wrappingAt:` its column, `.edited`, and puts each on `length(wrapping:)` characters
  with `add(to:at:)`; what such a text counts as one character is `foldingPills`, and its keys go by `steppingOverPills` and `keepingPillsWhole`.
  What else a host makes of several characters (a pull's words, Prompts) is an `AttachmentPiece`, which those keys take as one thing (`thing(at:)`).
  In a text view a pill's count of characters never changes but by an edit, as NSTextView's undo holds places in the text:
  not for a narrower line, bigger letters, or a rename.
  So it's made with as many as its name may ever need there, a word 10 letters long or less one, a longer one more (`MentionStyle.longWord`),
  and a piece with nothing to show is 0 wide.
  Its pills are made again for another width (`fitPills`), but not for a line longer by a pixel: at a zoom between whole pixels AppKit puts the view on
  them as it makes its layer, part way through drawing the text, and TextKit 2 throws where the text changes under it.
  A text view never has the caret, an end of a selection, or a deletion inside a pill (`steppingOverPills`, `keepingPillsWhole`):
  one arrow key steps over it, ⇧→ takes it, Backspace, ⌦ and ⌘⌫ delete it, and undo brings it back, whole.
  A plain note's letters step down rather than break a word of a name (`MentionTextStyle.breaksWordOfName(in:)`, `NoteLetters`).
  A piece has no direction of its own, so a pill's are marked as written from the left (`MentionPieces.fromTheLeft`): in a paragraph in Hebrew, say,
  an English name's words are in their order.
  A name with letters written from the right is never in pieces (`MentionPieces.isFromTheRight`): it's cut, "…", as every long name was.
  ⌃T beside a pill in pieces changes nothing: it would swap a letter with the nearest piece.
  A skeleton's bars count the whole name, over as many lines as it takes.
  MentionsTests' `wrappingTests` hold the pieces, the clicks, the keys, undo, renames, copy and VoiceOver; StickyNotesTests' `noteEditorTests` and
  ArrowsTests' `LabelMentionTests` that the editor's pieces are where the canvas's are.

## Testing

- Tints (MentionsTests' `mentionTintTests`): `editor.mentionAppearance(of:)` has a shape's own tint over what the kind says for it and over its kind's
  (`registry.mentionAppearance(of:)` has the kind's), the state's resolution and its observers follow a commit and `shapeTintsDidChange` (once,
  none when nothing changed), and the picker's rows follow both; CanvasTesting's `Frozen` flag and a contributor's `shapeTints` stand in for a color a shape
  holds.
- For mentions, MentionsTests use fixtures only (`MentionFixturesPlugin`: `Jot`, a box of mention text with a `MentionTextView` editor, `Plate`, `Token`,
  `Endpoint`, `Brief` and the `Blockers` scope; FindTests' `Banner`, a kind whose text is `overCanvas`,
  centered and placed from its geometry through the context, washed where a jot's is marked; `mentionPlugins` lists the detail panel,
  which the panel text's tests host, and the context menu, which Mentions' menu item needs, and `mentionHarness` puts Keyboard, Selection and Topology first):
  the grammar and its escaping (fuzzed), scopes and their registry checks, labels, mention edges (`edgeTests`: slot, count, order, a service before Topology's),
  `MentionState`'s resolutions, observations and rows (counting records read, Topology's `recordsRead`: only Mentions' source reads any in these lists),
  the matcher's tiers, the pill's images (its symbol's slot, the same width whatever the symbol, a wider one drawn within it;
  `measuredString` pill for pill against live ones, and a text of many mentions as tall measured as drawn),
  drawing (`drawMentionText` pixel for pixel against string drawing, drawing keeping no text layout while Find's rects keep one, once,
  and each pill's pixels within its `mentionPills` frame; `MentionDrawingCounts` in debug builds; a text that is one pill drawn straight,
  `pillsDrawnStraight` counting it: on whole pixels the pixels string drawing draws of the same string, at 1× and 2× and at 200%, on the shape's,
  the outlined, the neutral and the capsule surface, live and missing, off them within its `mentionPills` frame at 40% and 137%,
  a rename and its undo and a deletion showing on the next frame, and string drawing's own picture for two pills, a pill and a space, the font's own lines,
  centered text and a box too short; the memo's bound at 20% with `skeletonZoom = 0`, so every text draws in full; zoomed out,
  a skeleton building no string and laying out no pill, and the memo trimming back to 2,048), faces through `EditorHarness` (none on a skeleton at 30%,
  one again at 35%, and a pill's hovered target giving way to its jot as a still pointer's zoom crosses the level),
  the text view in an unshown window (`EditedJot`: typing, the picker's keys, clicks, the menu, tooltips, copy and paste on `NSPasteboard.withUniqueName()`,
  undo in a plain window, which the view writes back itself), the state, pills and rows through `editor.undo()` and `redo()` (never a record inserted again in
  undo's place), the picker's model headlessly, `slashBarFieldTests` (`SlashBarFieldTests.swift`: the command bar's field, [slash commands](slash-commands.md)),
  `admittingTests` (`candidates(…kinds:admitting:)` and the picker with them over a row of plates and tokens; `candidates(…for owners:)`,
  nearest the middle of several owners, each left out of Nearby and matched when typed, and one owner as `for: owner` is:
  an empty query's Recent and Nearby and a typed query's matches only what the rule admits, in the order the rule's absence gives; none admitted,
  "Nothing to mention" and "No matches"; what it refuses not counting toward the eight that keep the typo pass from running, nor the 50;
  a narrow scope's members filtered and the rule asked of them alone, never of what the scope refuses; the boards the text is inside listed only if admitted,
  matches from another board asked of too; a rule that admits everything listing what none does; kinds narrowing what's listed (recent picks, nearby,
  matches) to their shapes whatever the rule says, the rule asked of those alone and an empty query reading them whole for the nearest where a rule alone grew
  squares over 400 plates, and listing every one, not four, on every board (the board shown's nearest first, the boards it's inside, then the others,
  the nearest board first; without kinds only what's near; no more than 50), their members kept as shapes come, are renamed,
  lose their names and go (and as an undo and a file put in place bring them back, and on another board, a deleted board's too),
  and kinds and a scope both asked of each; the text view getting the rule from a command's line is `slashTests`', in [slash commands](slash-commands.md)),
  and mentions across boards on CanvasTesting's pockets (`boardsTests`: live pills, renames on another board and their undo, a pocket deleted,
  a double-click that shows another board, and one that goes into a pocket, a shape on a board the app can't show,
  the picker's whole-file catalog and what keeps it up to date), what mentions a shape (`backlinkTests`: `mentioners(of:)`'s order,
  quotes (`quote(of:around:)`), the canvas's menu item and its one Back step, file-wide (a mentioner on another board listed and quoted after the board shown's,
  the menu item showing its board, a switch putting the new board's first), a drag changing neither what mentions a shape nor its quote,
  a mentioner's text changed on another board, and a quoted name changed on another board, by `transact(on:)`,
  a pocket's deletion and its undo) and mention text in the panel (`panelTests`, `MentionPanel`:
  a `DetailPanelView` in an unshown window with the real `TaskScheduler`, and `MentionFieldsPlugin` giving `Jot` a Text field and `Brief` one that commits:
  a pick as one step, Escape, ⌘., Return and Tab with the picker open, a pill clicked, deleted and double-clicked, copy and paste, a rename redrawn,
  the board's undo shown, Edit › Undo in a `BoardWindow`, read-only (a pill clicked and followed where the window's hit test lands, `MentionPanel.hit`),
  the picker under its `@` as the panel scrolls; in an unshown window the picker has no parent window, so a test clicks its rows, not the window).
  An undo group closes with a turn of the run loop, so a test settles the window (`window.settle()`) between steps it undoes one at a time.
  `nameTests` hold names in text (`NameTests.swift`: `@[name]` written whole, what's left as written and the resolver never asked,
  `\@[` and doubled backslashes, a name read as a label is, a name that doesn't close on its line, what a resolver throws, one pass for text with no `@[`,
  linear time, 20,000 fuzzed texts whose mentions are written as names reading as the texts they came from,
  and 20,000 fuzzed strings against a scan from every `@[`) and `admissionTests` `mentionAdmission` (`Only`'s annotation, a declared scope's by its title,
  a scope it can't read); `mentionFindTests` hold `MentionFindPlugin` (a jot's text with a live name, a rename read again;
  a hit in a name the pill's frame across, a word's rect its ink, marked on the canvas).
  StickyNotesTests hold a note's text (the v3 migration, its row, its label, and a note made from properties with thirty mentions as tall as its editor fits it,
  at three widths) and its editor to its render with pills (`noteEditorTests`); MentionsTests' `MentionValidationTests.swift` hold `MentionValidationPlugin`,
  with fixtures of their own in `MentionValidationFixtures.swift` (`Card` and `Sheet` mentionable, `Blob` not,
  `Letter` holding `MentionText` and `ScopedMentionText<Only<Card>>`, `Postscript` an added property of mention text: each warning and its field,
  missing and kept-aside targets, scope, look-alikes, fuzzed so text made from runs never has one, a locked mentioner, the board shown,
  `mentionProblems`' lookups, and a drag of a target or of its mentioner checking no text while a rename checks it,
  counted by `MentionValidationPlugin.textsChecked`, debug builds); CompositionTests' `mentionsShippedTests` hold the shipped pieces together in a `CanvasView`
  (a titled note picked with `@`, renamed, deleted and undone, the pill clicked and double-clicked on the canvas and in the text, locked, copied, pasted,
  and undone, cut and pasted as the same shapes, and a titled note that mentions an untitled one, copied or cut with it),
  `backlinksShippedTests` Show What Mentions among a subboard's menu items, ShippedTests a `MentionValidationPlugin` warning in Issues and on its row,
  and `mentionsBoardsTests` the shipped notes in a subboard (rows across switches, renames there and their undo, the subboard deleted and undone,
  a pill followed into it, a tree copied, a subboard cut and pasted with every id kept, a note cut in it and pasted on the root, a mention of it live again,
  `canvas draw` naming a note two boards down), and, in a `BoardWindow` (`UndoBoard`), Edit › Undo in the text and on the board:
  a session begun from a pill is one step, one begun by placing a note is part of Add Note, a pick undone gives back its query, each undo writes once,
  the picker closes under either undo, a deletion or rename undone brings pills back as they were, and going to a mention is no step;
  CommandLineTests `draw` notes with mentions.
- An `@` typed on the line of a slash command that takes a choice (`SlashCommandTyping.listsChoices(at:)`,
  `MentionTextView.insertText`) is a letter and opens no picker: a pill would be an argument the command cannot take.
  MentionsTests' `slashTests` hold it over a fixture `choose` command: no picker and the choices stay open,
  while a plain line and a one-shape command's line open it as ever.
- `partCatalogTests` (`PartCatalogTests.swift`, titled rosters, CanvasTesting's, in a corral): a row under its shape's name, `orders cust` and `orders.cust`,
  its place, never by its name alone, none for a list that doesn't ask; a rule leaving rows out with their shape's;
  a commit reading again the rows of the one shape it changed (`entriesRead`), a renamed row by its new name with its id,
  a deleted shape's rows gone and back with Undo; a copy's rows listed with the same ids.
- `choiceTests` (board names, the choices' places, the lines and what they say aloud), `pathMatchingTests` (`PathMatchingTests.swift`, over plates, an endpoint,
  a titled corral and pocket: the three bands and the recent pick, nearness and a skip inside them, one word unchanged, every filter on path matches,
  the unnamed, the typo's tier from either pass, `words`, the rows and their dimmed and matched ranges and spoken text, a frame with no title,
  the board shown's containers left out) and CompositionTests' `mentionPathsShippedTests` (as shipped:
  two Checkouts in two frames and one in a frame inside the first: `@cart checkout`, `@checkout`, a pick),
  `admittingTests`' `among` cases (a typed query ranks the given alone, an empty one lists them on every board,
  nothing given changes nothing) and `labelTests`' shown label.
