# Subboards

Subboards, the `subboard` kind: a card that owns a board; its description, its opt-ins, its look and preview, its skeleton, and its fixtures.

Related: [boards](boards.md), [boards in a file](boards-in-a-file.md), [drawing](drawing.md), [titles](titles.md), [mentions](mentions.md),
[detail panel](detail-panel.md), [transform](transform.md), [scheduling](scheduling.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Subboards](../plugin-system.md#subboards).

## Architecture

- Subboards (product, a vertical, on Boards, Colors, Connections, Constraints, DetailPanel, Find, Keyboard, LanguageRules, Mentions, Moving, Scheduling,
  TableOfContents, Titles, Transform and Types; `docs/plugin-system.md` "Subboards"): the `subboard` kind, `Subboard`
  (props: `frame`, required, and `description`, a `MentionText`, empty by default; 240 × 160 placed by the Subboard tool, B,
  `rectangle.stack`, its name typed in its pill as it lands (`NamedAsPlaced`: [titles](titles.md)), one step "Add Subboard"),
  whose `SubboardDefinition` is `BoardOwning`.
  Its description is what it's for, mention text as a note's text is, edited in its panel and drawn nowhere on the canvas (so Find,
  which marks text where it's drawn, doesn't search it); holding mention text makes the kind one of `registry.namingKinds`,
  so with no code of its own its mentions are `mention` edges (slot `description`), listed in its Connections tab's Mentions and in what it mentions' Mentioned
  By with the description quoted (`quote(of:around:)`), lit by a hover, warned of by `MentionValidationPlugin`,
  renamed by a copy that takes their targets along, read by queries (`:mentions`, `[description*=…]`) and written by `canvas draw`'s `description:` (`@[Title]`,
  through Mentions' text format).
  It's all opt-ins: `sub.title(symbolInPill: true)` (Titles keeps its name, shown in its pill above the card after the kind's symbol),
  `sub.opensBoard(placeholder: "Untitled Subboard", systemImage: "rectangle.stack")`,
  `sub.takesDrops()` (a drag let go over the card puts what it moves on its board: [moving](moving.md)),
  `sub.madeOnHours(place)` (a block on a day's hours is a subboard, drawn there, double-clicked, or made of a note let go there:
  [scheduling](scheduling.md); Escape takes back one with no name and nothing on its board, `isTakenBack`),
  `sub.colorable(default: .indigo)` ([palette](palette.md) and Colors:
  the card's color, indigo until it has one of its own), `sub.tint(SubboardStyle.border)` (the kind's color, the core's: system indigo,
  which the colored card's border does not follow), `sub.mentionable(following: .opens)` (by its title, else "Untitled Subboard"; its symbol in that indigo;
  following a mention enters it), a row (`ContentsLabel` with the placeholder, its symbol in the same indigo, named by Titles),
  Types (`sub.typeWords(\.description, drawnIn: { _ in nil })` and `sub.typeable()`: a subboard can be of types, never one; its description is its words,
  drawn nowhere, so it holds `is`, `fieldValues` and `autofill` and its fields are filled from its description as a note's from its text;
  its type chips follow its title's pill, its values are along its foot of the card and all of them in the Types tab of its panel,
  and no rows are drawn on the card; a type's color replaces its default indigo while it holds none of its own; [types](types.md)),
  `sub.checkedByRules()` (LanguageRules: one of a type is checked against the type's rules, `count(inside) <= 3` among them:
  [language rules](language-rules.md)), `sub.constrainable()` (Constraints: the board it owns can say what it accepts, its own list and its types':
  a funnel chip, a Rules tab, `/constrain`; an added property, so the props and the kind's version are as they were: [constraints](constraints.md)),
  its panel (`sub.subboardPanel()`, SubboardPanel.swift, one `details` call, so one `ShapeDetails → subboard` on its report line:
  a `TitleHeader($sub, placeholder:systemImage:)` header, and its own tab, Description (`DescriptionTab`, a kind's own tab, `.first`, before Types,
  Connections and Style, and the tab the panel opens a subboard on), whose one headerless section, `.named("Description")`,
  is `MentionTextArea($sub, \.description, height:placeholder:)`, the panel's mention text box ([mentions](mentions.md)): pills, the `@` picker,
  a pill's click and double-click, slash commands on an empty line, spelling as the app's; Return a new line, no commit; a run of typing one step,
  "Change Description"; two text areas tall, `SubboardStyle.descriptionHeight`, with the placeholder "Add a description" (`descriptionPlaceholder`);
  read-only (a locked subboard), dimmed, no picker) and ports (`sub.subboardLinks()`, SubboardLinks.swift: `ports(SubboardLink.self)`,
  then `portsOnEveryChannel()`, on all four sides, both ways; its own channel is first, so its dots are its indigo (a dot is its first channel's color) and a
  drag to another subboard is a `subboard-link`, while every channel after it lets a note connect to it on its own channel and it to a note on the note's,
  and a frame and it to each other on `frame-link`; the top dot is in its title's pill's row, as a note's is: [connections](connections.md)); and,
  after its shape block, it declares that channel (`registrar.channel(SubboardLink.self)`: `subboard-link`, `NSColor.systemIndigo` as its border is,
  summary "an arrow drawn on the subboard-link channel", before it takes the container channel,
  so that stays last on its report line) and takes Transform's container channel (`registrar.turnable(into: Subboard.self, through: ContainerChannel.self)`),
  so a shape that holds shapes (a frame) turns into a subboard: under its id, 240 × 160 at its top-left corner, holding on its board what it held,
  with Turn into Subboard in its menu and `/turn-into-subboard` (the closure turns it with `transaction.turn` and, only if that took,
  moves what it held with `transaction.move`; Subboards names no kind that offers the channel: [transform](transform.md)).
  Create Subboard (`CreateSubboard.swift`, `editor.createSubboard(for:)`, in a group named "Create Subboard") puts a new subboard down for shapes,
  holding them on its board, through the core's `editor.place(_:taking:)` ([boards in a file](boards-in-a-file.md)): 240 × 160,
  its top-left corner at the top-left corner of the frames they're laid out in (as a turn puts the card at a frame's),
  in the innermost frame they're all in (the gap inside its edge, where it fits there, as a turn keeps the card in its frame),
  where the lowest of them was in the stack, settled as a placement is; they go onto its board where they are, under their ids,
  with what they hold and the arrows between them, an arrow to a shape left out letting go of that end where it's drawn; selected,
  the board shown staying (the owner's call, 2026-11-15: as Create Frame selects its frame, not as `/move-to` follows what it moves); one step,
  both boards put back by its undo; all or nothing, as the turn is: a locked arrow between two of them leaves it all as it was, and shakes.
  It's typed as `/create-subboard` (its name typed as it lands, in the step; `SubboardSlashPlugin`, a plugin value of its own,
  shipped right after `MovingPlugin()`, since a command of `SubboardsPlugin`'s, which is among the kinds before Titles, would head every shape's `/` list,
  before `title` and `lock`: [slash commands](slash-commands.md)), on the kinds whose shapes a board takes (`forShapes(adopting: .box)`), together,
  taking nothing: in the command bar the shapes selected (a locked one, or an arrow, isn't among them, `2 of 3`,
  though an arrow between two of them goes along), or every shape on the board with none selected, and on a line of a shape's text that shape,
  whose editing ends as it leaves the board.
  It goes with `SubboardsPlugin`, whose kind it makes.
  Not built: a menu item or a key for it, and a title typed with it.
  The card (`SubboardStyle`, world units) is the whole frame, its extent its box: a rounded card with the canvas's shadow,
  its border and its empty card's symbol the color's `solid` and the card its `surface` (`context.colors(of: shape)`, in the appearance being drawn;
  the built-in indigo is pinned to system indigo's `#5856D6` light and `#5E5CE6` dark and to the card's old faint indigo over white in the light and raised
  indigo-gray in the dark, so a card with no color looks as it always did: a subboard is a place, not a sheet of paper as a note is),
  showing its board's preview, fitted 12 points in at no more than a tenth of its size (`context.drawBoardPreview(ofBoardOwnedBy:in:maxScale:)`,
  `SubboardStyle.previewMaxScale`; each shape on it in the color it's listed in, quieted toward the muted gray one with none is drawn in,
  a subboard there in its indigo or its color, a note in its yellow or its color; sharp however far in it's zoomed,
  since a preview shown larger than its picture is drawn as paths: [drawing](drawing.md)), or until that's built, says what it holds,
  `context.shapeCount(inBoardOwnedBy:)` ("12 shapes"), and for an empty board the kind's symbol over "Empty" (`SubboardStyle.glyph(in:)`:
  one image a color and appearance, made when first asked for and kept in a cache of 64, since tinting as it draws would remake the symbol's mask every frame).
  Its `indicatorPath` is its rounded edge, so its outline (the selection's, a hover's, the hint) is the core's,
  stood off the edge like every closed shape's (`outlineStandoff`, in [the editor](editor.md)), which keeps the accent line,
  1.5 points and close in hue to the card's indigo border, off it: nothing of the card's own.
  Zoomed out it's its skeleton (`SubboardSkeleton.swift`): fills alone, square (so its outline is its frame's, as every rect's is:
  a ring on the edge over its half-point border, which still reads as selected, filled in ⌘A's one pass; no outline stands off zoomed out,
  since stroking each subboard in view is what ⌘A at 10% on the benchmark's boards, a fifth of them subboards, mustn't pay for), no shadow, symbol or count:
  its border's color (`solid`), at least half a view point, the card (`surface`) inside it, and its board's preview, asked for as the full card asks (its rect,
  a tenth of its board at most; drawn once built, else nothing), at 30% on a titled card (`skeletonPreviewStrength`): its title is Titles' cover, over it,
  and at full strength the preview's boxes run through the words.
  Shipped after StickyNotes (the toolbar's Subboard (B), before Frame (F) and Reference (R)), with its fixtures,
  `Fixtures/kinds/subboard.v0.json` and `subboard.v1.json` (a description with mentions, an escaped `]` and backslash in a label, and an escaped `@[`);
  `Fixtures/files/nested-rows.v4.json` is a whole file, boards two deep, each with notes and a bound arrow (its notes and arrows mention nothing),
  `nested.v4.json` the same file as a build long before wrote it, read with its subboards, notes and arrows brought up to date,
  and `nested-rows-across.v4.json` the same with a note on the root and one two boards down mentioning each other, live opened on either board
  (CompositionTests' `SubboardFileTests`, `NestedFile`).
  A locked subboard locks its board, and every board under it, at any depth: the card opens as any does,
  and what's on its board refuses every change (each try shakes it) and takes nothing new,
  since the core makes a board whose owner is read-only read-only itself (`editor.isBoardReadOnly`, [editor](editor.md), [locking](locking.md));
  the kind does nothing for it (its card's own dots still show on the board it's on, which takes arrows to it),
  and CompositionTests' `LockedShapeTests` hold it as shipped (a locked subboard with a note and a subboard with a note: entered; no tool that places shapes,
  nor its key; no paste; each shape refusing; and unlocked, both boards editable).
  SubboardsTests install `TypesPlugin()` (as every list with `SubboardsPlugin` does) and `ColorsPlugin()` (it needs slash commands and context menus) and
  `PortsPlugin()` (`subboardPlugins()`; the registry refuses a channel or ports without it, and with no connector no dots show),
  and its Subboards suite holds its ports' table (all four sides, its own channel first and then every channel another plugin declares,
  whichever of them is declared first), CompositionTests' `portsShippedTests` its dots and its links to and from a note and a subboard;
  SubboardsTests' The card's color holds the card unset (indigo, both appearances, full and zoomed out), a named and a hex color,
  `setColor` with undo and a name the file lacks; The card's preview holds a card at 8 pixels a point sharp, the picture blurred for the control,
  each shape on its board in its color (a subboard in its indigo, a green one in green's `solid`, a box gray, with `muting` 0,
  and as shipped each quieted toward the box's gray by Palette's formula), and a file's color given another value with no commit to the card's board,
  the card drawing the preview it had the frame after, never its count, then the new value;
  The card and The card zoomed out hold its outline's standoff (`indicatorPath`'s box; the selection's and a hover's pixels clear of the card, a gap between,
  and on its frame zoomed out), its The description (DescriptionTests, the panel beside the canvas in an unshown window, `PanelWindow`,
  over two titled subboards) the tab first and the box (its owner, its placeholder), typing and an `@` pick written as they go, one step "Change Description",
  the mention edge and its quote, a rename shown in the pill and writing nothing, and a frozen subboard's box (CanvasTesting's `FreezingPlugin`) taking no
  typing and opening no picker; CompositionTests' `connectionsShippedTests` a subboard's description in the Connections lists both ways,
  one target on its own board, `drawMentionsTests` `canvas draw`'s `description:` naming a note two boards down, and ShippedTests the panel's tabs,
  and its `TypedContainersShippedTests` a subboard of a type (its chip, Is a ▸, `/is-a` on an empty line of its Description box, the Fields, a needed issue,
  a type's color, filling from its description); and its TurnTests the channel it takes, from CanvasTesting's corrals, which offer it (the report;
  the size and the corner; the title; what the corral held on its board, a corral inside still holding its box; a link inside riding and one across let go;
  undo and redo; its row and its board's rows; Return entering it; `/turn-into-subboard`; corrals selected together; an empty corral);
  and its CreateSubboardTests (`createSubboardTests`, with CanvasTesting's corrals, links and freezing and `SubboardSlashPlugin`) `/create-subboard` headlessly
  through `editor.slashCommands`: for the boxes selected, the card at their top-left corner where the lowest of them was, holding them where they were,
  selected, the board shown staying, one step undone and redone whole, and its board showing them; on a box's line, that box;
  a box listing it alone and a subboard after its own plugins' commands; words not taken; a link between two of them riding along and one to a box left out let
  go, a selected link not among those it acts on, `2 of 3`; in the corral they're all in, in it, the gap inside its near and far edges; a frozen box left out,
  `1 of 2`, nothing shaken, and alone offered none, and a frozen link between two of them leaving it all as it was, shaken, with no step;
  every shape with nothing selected; the report's line.
- **Its values along its foot** (`sub.valuesFoot(edge: SubboardStyle.borderWidth)`, Types'; `SubboardDefinition.render`):
  where the card has something to say of its values (`files = 133   lines = 28,649`) it draws a strip along its foot under the board's small picture
  (`context.valuesFoot(of:in:)`, whose `above(_:)` is what is left of the card and `draw(in:)` draws it; `ValuesFootStyle`: 30 tall inside the card's border,
  12 in from it, 13-point type, 14 between values, in world units, in the canvas's label color, lit by the mark a value has, `+n ›` where they have no room),
  and the picture is fitted above it (`SubboardStyle.preview(in:above:)`, and the caption of a board with no picture ready);
  with nothing to say the card is as it was, and zoomed out, as a skeleton, it says none.
  In a time slot it has a foot only where the card has room for one under all its lines (`SlotLayout.hasFoot(under:in:)`), and otherwise no part or place
  for a value either (`valuesFoot(edge:in:)`, whose closure says the card, or that there is no room).
  Each value is a part of the subboard (⌥Tab) and has a place for whoever lights or writes it ([types](types.md#values-where-a-notes-rows-are-not));
  SubboardsTests hold the card's pixels with and without a foot.
- **With a time** (`SlotCard.swift`, `SlotSheet.swift`; [scheduling](scheduling.md)): `sub.schedulable()` and `SlotSized`, so on a board with a day's hours
  a subboard can be in a slot, and is then as long as its slot and as wide as the lane.
  Its box keeps its own size, which it has again as the time goes; with no time nothing about a subboard is any different, and it has no handles.
  - The card there says its name, its times at the right (`3:15 – 4:30`), and under them a line for each thing on its board: a mark, its words, and at the
    right what it's known by (a pull request's number).
    The lines are the table of contents' (`ContentsState.lines(of:most:)`: [table of contents](table-of-contents.md)), in the order things were put there; where
    they don't all fit, the last that does says `+2 more` in place of its own number.
    With nothing on its board it says "Empty", and with nothing that has a line (loose arrows) how many shapes there are.
    VoiceOver hears the same lines, each with what its mark means.
  - Too short for a line (under 56 units: half an hour, a quarter) it is one row: its name, how many (`3 shapes`), when it starts; a quarter hour is set
    small.
  - It draws no picture of the board, which would be too small there to say anything, and its pill is hidden (`titlePillLook`, `hidesPill`), as it would
    lie over the slot above; with no name the card says "Untitled Subboard", dimmed.
  - Its name is typed on the card where it's drawn (`editingFrame`), and isn't drawn under the field.
  - Where its words begin and end, and their fonts, are a pull request's and a meeting's in a slot (`SlotStyle`), so a day reads as one column.
    Its border, symbol and paper are its color's; every ink is moved as far as it takes to read on that paper (`Swatch.reading`).
  - A card is laid out once for what it says and its size (`SlotCard.sheet`), and a frame of cards as they were lays out none
    (`Subboard.slotCardsLaidOut`); its symbols are kept as pixels (`SlotSymbol`).
  - Zoomed out its name is Titles' cover, and nothing is drawn under that; a slot too short on screen for a cover has a bar for its name and one for each
    line instead (`SlotCovers`, which asks Titles for the render).
  - VoiceOver hears its times, the lines it shows, then how many more.
    ⌘F finds its name by `SubboardFindPlugin` (`subboard-find`, after Titles' in the shipped list), which rings it on the card; Titles' own gives none for a
    hidden pill.
  - `/create-subboard` on a board with hours, for shapes some of which have times, gives the new one the time from the first's start to the last's end, and
    puts it there, wherever the others lay.
  - SubboardsTests' `slotCardTests` hold it, on a day of the tests' own (`SlotSupport.swift`), and CompositionTests' `subboardSlotShippedTests` as shipped.
- VoiceOver reads a subboard by its title and kind ("Plans, Subboard") and what its board holds as its value,
  as its card's caption says it (`SubboardStyle.caption(of:)`: "Empty", "1 shape", "4 shapes"),
  asked only when an assistive app asks ([accessibility](accessibility.md)).
