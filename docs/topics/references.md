# References

References, the `reference` kind: a pill that stands for another shape anywhere in the file; its props and writers, its look in every state, what it stands for,
going to the original, its row, its panel and its fixture; and the mirror, the pill expanded into its original drawn again under it.

Related: [publishing](publishing.md), [topology](topology.md), [mentions](mentions.md), [table of contents](table-of-contents.md),
[detail panel](detail-panel.md), [selection](selection.md), [shape references](shape-references.md), [editing](editing.md), [connections](connections.md),
[command line](command-line.md), [language models](language-models.md), [queries](queries.md), [neighbors](neighbors.md), [titles](titles.md)
([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [References](../plugin-system.md#references).

## Architecture

- References (platform, a trait, not a vertical: any public shape can be stood for, a kind written after it too,
  and a pill holds nothing of its own, only another shape shown in a second place; it declares its `ShapeKind` all the same, the one platform module that does;
  what it imports and why are [build](build.md)'s Who builds on whom, and a plugin list with it needs their plugins (but `BoardsPlugin`:
  Boards is only for what a container is called in its row's path, `registry.containerName(of:)`), `PortsPlugin` and `ValidationPlugin` among them:
  the registry refuses a contribution to `ShapePorts` or `ValidationRules` without its owner;
  without `QueriesPlugin` a dynamic reference finds nothing and says so, and without `QueryTranslationPlugin` (and a model) words stay not interpreted:
  nothing is asked and no Interpret is offered) is a pill that stands for a shape, so a shape too many others point at needs no arrow from each:
  an arrow into the pill is, for everything that reads the graph (queries, the table of contents, Topology's readers),
  an arrow into the shape ([topology](topology.md): the kind says `standsIn`; the resolved view does the rest).
  Only a public shape can be stood for ([publishing](publishing.md): `admitting: { registry in registry.publicShapes }`, read on any thread).
  It writes the ids `reference` (kind), `reference` (tool, key R, after Schema in the shipped list, `editingPlacement`:
  a click places an empty 120 by 40 pill and edits it, step "Add Reference"), `references` (plugin), the commands `goToOriginal` and `editReference`
  and `ReferencesMenuGroup`;
  it is not mentionable, not titled, never public (`ReferenceDefinition: NeverPublic`, so it has no `private` property and no chip),
  and as a pill has no handles (its width is its text's) and no opener (Return edits; a double-click goes to the original, below);
  an arrow from a row into one meets the middle of a side,
  left or right first (`ShapeEntry.around`, [arrows](arrows.md)), and it has ports on every channel on its left and right (`portsOnEveryChannel`,
  so it takes what it stands for takes: [connections](connections.md), "Ports at a stand-in").
- The props (`Reference: BoxShapeProps`; fixture `Fixtures/kinds/reference.v3.json` pins all seven, its target a row's, and breaks the mode rule on purpose,
  since a fixture proves only the encoding; the kind is at version 3, its one real step the first, `.change("frame")`,
  which made the pill 40 tall instead of 32, for its place over its name, a pill stored before keeping its center;
  `reference.v0.json`, `reference.v1.json` and `reference.v2.json` stay as the pill was stored):
  `frame` (height 40, the width stored and refitted), `target: ReferenceTarget?` (a `ShapeNaming` leaf, `{id, label}`, and `row` (a `PartID`,
  written only when set) for a pill that stands for one row of its shape (K10): a name, not a binding, so it crosses boards, outlives its shape,
  is renamed by a copy that takes the shape along and kept by a copy that doesn't, by cut and paste, and by a deletion, which writes nothing;
  `label` is what it was called when picked, shown dashed once the shape is gone), `words` (what was typed), `query: String?` (the query those words mean,
  canonical, nil until interpreted; schema format `x-canvas-query`, so `canvas draw` checks it) `all` (every match, or the first),
  `look` and `scale` (version 2; below).
  `target` is `readOnly()` (a script can't write it: `unknown_attribute`), `words`, `query`, `all`,
  `look` and `scale` are drawable (`reference words: "…" query: "…" all: true`, `reference query: "…" look: mirror scale: 0.5`;
  `look: banana` is `invalid_value` listing `pill|mirror`, a `scale` past its schema bounds 0.1 to 4 is drawn and warned about, as every bound is,
  and the render clamps it; a direct pill takes neither: its id is `invalid_value` and an edge takes no `look:`,
  so a mirror of one shape is a reference of its own with `query: "#<id>"`; `Tests/CompositionTests/ReferenceLookShippedTests.swift`;
  a query reads them as `reference[look="mirror"]`, `reference[scale>0.5]`), and `canvas kinds` reports no edges for it (it has no title to name it by).
  `words:` and `query:` (`ReferenceWords.swift`, `ReferenceWordsPlugin`, after the draw engine; Draw's `drawAttribute`, of this kind alone,
  as a search card has a `query` of its own) never disagree unseen: words need a query, in the statement or on the pill
  (else `invalid_value`, its hint `canvas query --keep --ask`); words alone keep the query; a query alone, another than the pill had,
  or `null`, takes its words off and warns. A pill whose words never got a query can't be named by a script (`drawCanName`).
  A draw asks no model: `canvas query --ask`
  is where an agent's words become a query ([queries](queries.md)).
  A later script names one that has a query by its id, which the run's `created` row and a query's row give (Draw's `registry.drawCanName(_:)` of a record takes
  a stand-in that stands for what's provided, [command line](command-line.md), ids as names): an edge into or out of it,
  drawn straight on its own ports (the other end's first channel), a restatement of its `query` or `all`, a placement's target, a group, a delete,
  which takes its arrows; a direct one stays named by the shape it stands for, its id `invalid_value`.
  What it stands for is read by `:edge-from(#<id>, stands-for)`, which waits for its answer as any query that reads edges does (the skill's
  `reference/language.md`, References).
  The mode is derived, never stored: `reference.mode` is `.direct` if `target` is set (it wins), else `.dynamic` for words or a query, else `.empty`;
  `reference.text` is a dynamic one's words, else its query.
  `ReferenceEdits` (`pick`, `find(words:query:)`, `clear`, `width(of:place:)`) is how a reference is written:
  each keeps exactly one mode and refits `frame.width` to what it now says: `ReferenceStyle.padding` (46: the pads,
  the symbol and the gap) and the wider of the label at the wider of its plain and italic setting with what may trail it (a dynamic pill's badge room or a
  direct one's glyph room: `ReferenceStyle`'s) and, for a direct pill, its place's line folded at 234 (`ReferenceStyle.placeRoomMost`, `placeLine`;
  Chrome's `PlaceFold` in SF 11, a board's name semibold), clamped 64 to 280, growing rightward: a long address never pads the pill to the whole of it,
  and `ReferenceDefinition: DerivedProps` fits a reference `canvas draw` makes the same way.
- Made by name (`standsIn(needs: "public", makes:)`): `makes` is `ReferenceEdits.pick` with the shape's id and the name to show,
  so `registry.standIns.make(Reference.kind, standingFor:, label:)` is a direct reference fitted to its label as a picked one is,
  which is how `canvas draw` puts one beside a shape for an edge to a shape on another board ([command line](command-line.md));
  `seats` is `ReferenceEdits.fit(&props, place:)` with what `ReferenceState.place(of:at:in:)` (`ReferencePath.swift`) says of the seat, steps (`PlaceStep`,
  Chrome's): the containers the shape is inside that the seat isn't, outermost first, each with whether it opens a board,
  and the board that leads when the shape is on another board and none of them opens one (`placeSteps(of:seatedIn:on:)` for a seat in the file,
  read through the state's paths as `placeOfTarget` reads the pill's own containers once it sits there; a written one's names compared as written,
  what they share from the top left out (`.written` carries `shared`, the count of leading containers that are the same ones by key:
  when given it decides what is dropped, so two untitled frames both called "Frame" are two containers (a lens can draw two of one name),
  and "the same board" is the same owner index, an owner inside the shared prefix counting as shared; when nil the names are compared as written,
  the longest common prefix), those the seat's `opening`
  places in their board weight (by where each is in the lists, `StandInOpening`, not by name), and, as in the file,
  the board that leads when the shape is on another board than the pill (the last container of its names that opens one,
  else the file's name) and none of the steps opens one), nil for none, so every pill draw puts down is as wide as it then says, as a pick is,
  whatever its title; `fulfilling` is `registry.makePublic(&record)`, so a caller that must stand for a private shape makes it public in its own step
  (`standIns.fulfil`: a person's own pick; `canvas draw` and `canvas apply` never call it and refuse a private shape);
  `calls` gives `registry.standIns.calls(pill)` the label a direct pill keeps (a dynamic one's words), which a dashed pill keeps of a gone note across a reopen;
  `needs` is the word a message says of a shape that can't be stood for ("only a public shape can be stood for").
- A container called exactly as the one it is directly in is said once ("Types › Types › IsA" is "Types › IsA"), the one kept in the board weight
  where either opens a board: in a pill's place, its row in the table of contents and a measure's, all through `ReferenceState.unrepeated`.
  A script still can't write `target`, and the pill has no title.
  Several of a script's edges may run to one pill: `share: true` on an edge reuses a direct reference to the same end in the container of the end that
  stays, `share: "A"` the one A's arrow goes into, wherever on the board A is, and `canvas measure` says how wide a pill for a title is (`standIns.make`'s box,
  280 at most) before one is drawn ([command line](command-line.md)).
- **Where a far pill lands from a row** (UX walk connect 24, wave 8): a pill put down for an arrow from a row (⌘L's far pick,
  a typed `→` or a card's `calls` to another board, rows pasted on another board, and draw's edge,
  in a run that places shapes once they are placed) lands where its line from the row is clean, below the shape the row is in,
  else right or left of it level with the row, so the arrow meets the pill's near side and never runs through a table or ends under the pill
  ([placing](placing.md)'s `landing(of:joinedFrom:of:)`); where nowhere is, it lands as draw lands one, right of a start.
  A key's pill (a line between rows, the far row on the binding: U4) is tried level with its row first, left then right,
  then below slid out past the end mark (T3 panel 4, T6 panel 3); a pill for the same shape there already is reused only where the line to it crosses no shape
  (`Surroundings.joinsClean`), else a fresh pill is put down beside it.
  A paste's and draw's `columns:` keys to one far table share its pill as `share: true` would (U7, review R43);
  rows pasted with a key whose far end is a pill on another board read the pill as what it stands for (straight to the table where it is on the board shown,
  else a pill here: review R10); a move's pills keep their runs and labels off the lines already at the start ([moving](moving.md)).
- **A pill for a row** (K10; the plan's section 3, "Through a pill", decided 12): a row that stands alone (`PartName.standsAlone`: an endpoint;
  none ships until the API kinds) is stood for by a pill of its own, `target.row` set; a row that doesn't (a column) is reached through a pill for its shape,
  the row on the arrow's binding (Connections' `connect`, Draw's routes and moves: [connections](connections.md), [moving](moving.md)).
  It stands for its shape at that row (`Forwarding.row`, so an arrow into it is an edge into the row: [topology](topology.md));
  its condition is the shape's (live, not public, missing, unavailable) with the row's live appearance (`ReferenceCondition.appearance(of:on:)`:
  the row's name from `registry.parts(of:)`, its lead's symbol, else the shape's, its kind word, the shape's tint, and its lead itself,
  `MentionAppearance.lead`); a row whose lead is a chip (`PartLead.chip(word, fill:)`: an endpoint's method in its color, K14) draws it as the row does,
  the word white on a rounded chip of that color (`ReferenceStyle.chipFont`, `chipHeight` 16, `chipPadding`, `chipRadius`, `chipGap`;
  the fill one `NSColor` a color, kept: `ReferenceMemo.chipFill`), the rest of the name after it, in both appearances (E4 panel 4:
  "Stripe API" over a POST chip and "/v1/refunds"), under a place line the chip's top a point below that line's descenders (`ReferenceStyle.chipBelowPlace`;
  UX walk 3 connect-2: POST touched "providers"), and missing, dashed with its stored name,
  once the row is gone from a shape that is there (the skeleton's `standsForNothing` asks the same).
  Its place line ends with the shape it's in (`rowStep(of:)`, the shape called as a path calls a container, after the shape's own place),
  so it always has one ("Stripe API" over "POST /refunds"), in the pill, the popover, the panel's place and VoiceOver ("POST /refunds, Reference, Entry,
  in Stripe API").
  Made by name with `standsIn(makesRow:)` (`ReferenceEdits.pick` with the row: `registry.standIns.make(_:standingFor:row:label:)`),
  seated as a pill for a shape is (`place(of:at:in:)` takes the target).
  A row moved to another shape (`Transaction.moveParts`) takes its pills along in the same step (`registrar.partsMoved` → `ReferenceEdits.follow`,
  through `transaction.standIns(naming:)`, on any board, a read-only pill left as it was; the stored label kept);
  so does a shape moved as a whole (a key with no part): a pill for an endpoint taken out of its API, which stands for the shape as a whole,
  stands for its row once the endpoint is put back (dragged, a cut's paste, `moveRows`), live,
  a pill for that row from then on (its stored name is the row's now, and it is refit to it), and Undo gives it the shape again; a read-only pill (locked,
  in a locked frame, on a read-only board) is left as it was and refuses nothing, and while the endpoint is out a pill for it as a whole shows its row
  (`PartedShape.isAllItsOneRow`), as a mention of it does (U10, review U6-E2; CompositionTests' `takenOutMentionsShippedTests`).
  A row deleted writes nothing to its pills: they dash, keeping their arrows, as a pill for a deleted shape does.
  A row gone from its shape leaves the pill standing for nothing in Topology too (`TopologyIndex.holdsRow`), as the look says (missing):
  no edge is forwarded through it, and it forwards again once the row is back.
- What it stands for (`standsIn`, the kind's contribution): `.row(target.id, row)` for a pill for a row, `.shapes([target.id])` for a direct reference,
  admitted while the shape is public, so the commit that picks, re-points, renames-to-private or deletes changes the graph in that commit;
  `.provided(ReferenceState.key(query:all:))` for one with a query (pending until `ReferenceState` provides what the query found, below;
  meanwhile arrows into it stay at the pill).
  In the Connections tab of the shape it stands for, a pill is among what points to it (the arrows' light names `stands-for`), a plain shape row of its kind,
  with no row of its own to describe, but for a pill that arrows only leave, which ⌥ on the shape doesn't light either ([neighbors](neighbors.md)).
- `ReferenceState` (`editor.references`, a service before the table of contents in the shipped list,
  so it hears a commit first) keeps no index of which references name which shape: Topology does,
  for every board the app can show (`directReferences(naming:)` is `standIns(naming:)`'s references, `target(of:)` `directTarget(of:)`'s,
  a reference being a stand-in of its kind, `standInKind(of:)`: [topology](topology.md)), and a pill on a board the app can't show,
  which has no row and is drawn nowhere, is in none of it; a commit's references are those it touched that Topology says are (`referencesTouched(by:)`:
  those it added, changed but for moves, took off the board shown to put elsewhere, or touched `elsewhere`,
  a dictionary hit a shape and none while the file has no stand-in, never a lookup in the file),
  and those of its shapes that are no reference now but something is kept of (a reference deleted, or taken with its board) are let go of, by id.
  It is the one place the panel, the list and the menu read what a reference stands for, `state(of:)`: a `ReferenceCondition`,
  derived from the props and the file, never stored (`ReferenceCondition.of`, which the render also calls with its own lookups,
  since a render can't ask a service for the editor; a direct pill's is kept from frame to frame, `drawnCondition(of:target:_:)`,
  with the target it was worked out for, let go of by a commit that changes the reference or a shape it names (Topology's `standIns(naming:)`) and by a file put
  in place, so a frame of a thousand pills looks up none of their shapes): its cases and readers are said on it;
  the service's `.live` has the tint the shape has of its own, `editor.mentionAppearance(of:)`, where the pill's, drawn in a render with no editor,
  has the kind's.
  A dynamic one's condition follows `ReferenceState.status(of:)` (a `ReferenceStatus`), which `state(of:id:)` passes to `ReferenceCondition.of(_:status:…)`;
  the render reads `answer(of:)`, the same without observing, through `RenderContext.service`.
- What a dynamic reference finds (`ReferenceAnswers.swift`, `ReferenceState`): each query is asked as `request(_:all:)` makes it (the recorded view,
  public matches alone, `admission`, eight of them for a first-match one and every one for an All one (`QueryMatchRequest.every`: no cap,
  the owner's ask of 2026-10-22, past the 50 it was), and `holdingBack: editor.publishing?.admittable`, so the answer counts apart, as `QueryMatches.heldBack`,
  the matches that would be stood for once made public: the owner's pick of 2026-10-21, after an audit found a query's private matches left out without a word
  while every new shape starts private); `dynamic`, every reference with a query on a board the app can show (Topology takes no answer for one on a board it
  can't; a `Finding`: its key, `all`, the outcome for that key, `applied` per key, the key a batch asked, `dirty`), kept from `ChangeSet` (`added`,
  `changed` but moves, `removed`, `elsewhere`; `boardsAdded`, `boardsRemoved` and `reordered` count as other changes) and read afresh at open or for a file put
  in place (`rebuildDynamic`); the key is `ReferenceState.key(query:all:)`, the forwarding's.
  Triggers: a commit that only moved shapes returns after one test (`documentDidChange`'s first line); a reference whose own key changed (came, went,
  its query or flag: a gesture, an undo) is asked at once from a zero-delay hop of `editor.scheduler` (`answerSoon`),
  which first provides the answer kept for that key (`provideRemembered`: exempt from the stale rule,
  Topology takes it since the key change dropped what it held); any other commit marks every dynamic one dirty and re-arms one wait of `ReferenceStyle.settle`
  (250 ms) (`armDebounce`).
  `ask()` and landing (`land`) do what their doc comments say (`editingDidEnd` asks for the one being edited then);
  a batch's answers are worked out for Topology off the main actor before they land (`providing`, what `land` would hand over, read and changing nothing;
  `prepare(providing:revision:)`, a `TopologyIndex.preparer()` taken as the batch answers and its `prepare` on a detached task,
  which the batch waits for with the static `prepared(by:)`; the batch holds the state across neither wait, checking it between them,
  so the state goes with its editor while a batch is out and its deinit stops the batch and the waits: held across the second,
  it outlived the editor it holds unowned, and its landing and its wait for quiet read the editor gone;
  `land(_:revision:prepared:)` hands both to `provide(_:prepared:)`, [topology](topology.md)), so a landing takes in what came and went, never every match:
  an All reference of 6,086 notes with 100 arrows into it costs the main actor some 0.1 ms a commit (`referenceEveryMatchMain`, [benchmarks](benchmarks.md));
  a landing is kept in the reference's memo (kept past its deletion for its undo, for at most `ReferenceStyle.memosKept` (256) references,
  naming at most `ReferenceStyle.memoIDsKept` (1,000,000, 16 MB of ids) shapes between them, `memoIDs`: each landing or use stamps it with `memoClock`,
  and a memo made past either bound lets go of the least recently landed or used, never the one just landed,
  so a session's deleted references don't pile up and an answer of every shape doesn't hold every one four times over;
  every batch lands every live reference again, so deleted ones' go first; `memoCount` and `isRemembered(_:)`, debug builds), then told,
  when the answer says something new (other matches, count or matches held back, another refusal, a failure:
  every quiet asks every reference again and most answers are what they were, which tells nobody; `says(_:theSameAs:)`):
  `answered` (an `@Observable` per-reference revision the panel and `shownWhile` observe), `editor.setNeedsDisplay()`, `editor.contentsDidChange(for:)`.
  `unknown_title`, `unknown_id`, `cannot_contain` and any other refusal are no matches with the message (an empty provide, so nothing stays pending);
  `too_slow` is `.failed(.tooSlow)` (`retry(_:)` asks again); `cancelled` and `board_closed` are asked again.
  It is a settle source (`topology.keepsSettling { isFinding }`: a wait armed, a hop due, a batch out; `settleSourceChanged()` when it goes idle),
  so `canvas query` after a draw reads through what it found; `.finding(slow: true)` ("Finding…") only once a batch has been out `ReferenceStyle.findingDelay`
  (250 ms).
- The pill (`ReferenceStyle`, world units, 40 tall, colors dynamic; `ReferenceLook` is what a condition draws: leading symbol, label,
  the place over it or the word for a gone original, trailing symbol, dashed, the colors it wears, and the room a dynamic one reserves;
  `ReferenceDefinition.draw`): a capsule filled with its original's wash and edged in its color (Color, below), or, standing for nothing,
  unfilled with a dashed border; a leading symbol (the target's kind's, in the original's `ink` where it is drawn in a color, secondary with none;
  `magnifyingglass` for a dynamic one, in the label's color at 70% (`ReferenceStyle.dynamicTint`; secondary read as faint beside the kinds');
  `square.dashed` for a missing or unavailable one), then the label (one line, tail-truncated;
  italic at 65% for a pill that stands for nothing and the shape's live name when it's not public; words italic at 65% not interpreted, no matches, refused,
  failed or with nothing to ask, at 50% finding; the placeholder "Reference" for an empty one); a not-public pill trails `eye.slash` (`ReferenceStyle.eyeColor`:
  secondary all but vanished on the dashed pill; the label's room shortened by it, and on the name's line when the pill has two,
  so the place keeps the room the pill was fitted for).
  Every dynamic pill leads with the magnifier (at 65% of its strength when it stands for nothing) and reserves the count's room; what trails it:
  an All one's count in a capsule (`ReferenceStyle.badge`: as it is below a thousand, then "1.2k", "12k", "1.2M", cut down and never rounded up;
  the room reserved, `badgeRoom`, 6 + 37, is the widest of those below a hundred thousand, "9.9k"),
  a first-match one's first match's kind symbol in its tint (13), "0" for no matches or a refusal,
  the eye a direct pill trails for a shape that isn't public for one whose query found shapes and none of them public (`ReferenceCondition.privateMatches`,
  its count the matches held back), the warning for a failure (a mismatch's warning takes the place of the count); dashed when it stands for nothing,
  solid and dimmed while finding.
  A pill whose shape is somewhere other than the pill says where it is (a shape's identity is its path, "Alpha › Beta"):
  its steps (`ReferenceState.placeOfTarget`, `[PlaceStep]`: the containers the shape is inside less those the pill is inside too, as the row's path is,
  each with whether it opens a board, Boards' `ContainerName.opensBoard`, and whether it is untitled), and,
  when the shape is on a board other than the pill's and no step opens a board, that board leading (`leadStep(of:)`: the file's name for the root,
  `editor.name(of:)`, "Board" only when the file has none; else its owner's, called as a path calls a container),
  so a shape on an enclosing board in no frame has a line too; folded by Chrome's `PlaceFold` in the room the label has (`PlaceLine`: the width less 46,
  less the count's `badgeRoom` for a dynamic one; the line the pill is fitted for, the fold at 234, wherever it fits in that room, `ReferenceStyle.placeLine`,
  so a fitted pill draws the line its width was made for, where a fold in exactly the width a line came to can cut a name shorter, a cut backing up to a word;
  what trails a direct pill, the eye or a channel's warning, sits on the name's line, `ReferenceLook.layout`, so it takes nothing of the place's room),
  and drawn over the name in two lines: the place in SF 11 regular at the label color's 60%, a board's name semibold,
  the `›` and `…` and an untitled container's name at 30% (`DrawnPlace.string`, built once and kept with the place; baseline 16 of the pill's 40,
  `ReferenceStyle.placeBaseline`), the name SF 14 medium under it (baseline 31, `nameBaseline`), both from the label's x, tail-cut in the label's room.
  A pill with no line to say, a pill in its shape's place (the same frame, or the same board with none),
  an empty line (under 24 points of room) and any pill drawn under 60% (`ReferenceStyle.placeZoom`, read from `context.zoom`,
  down to the skeleton zoom) has its name alone, centered in the 40 as a one-line pill's is;
  the symbol and a dynamic pill's count and first match stay centered whatever the lines, a direct pill's eye and warning centered on the name's line when there
  are two.
  A gone or unavailable original has "Deleted" or "Not available" for its place line (`ReferenceLook.word`, in the place's look: no place of its own to say,
  no board to say); a not-public pill keeps its place line, dashed, its name italic, with the eye;
  a dynamic pill whose answer is its first match says that match's place (`drawnPlace(for:of:)`,
  kept for the width the pill had and let go of with the other places and when the match itself changes: put in another frame or onto another board),
  a finding one, a one for every match and one with no matches have no line.
  `ReferenceState.drawnPlace(of:)` (a `PlaceLine`) and `drawnPlaceSteps(of:)` (the steps whole) keep the place with the condition drawn (`drawnCondition`,
  so a frame looks up no path and folds nothing), for the width the pill had, let go of with it and when a shape it was read from changes (`drawnPlaceSources`:
  the containers of the shape and of the pill, renamed, put elsewhere or deleted, or an owner of a board named;
  every kept condition whose place was worked out goes then, one that came to none too, since a container moved can part a pill from its shape's place),
  and when the file is renamed while the line leads with its name (`DrawnPlace.rootName`: the name changes with no commit); the names are Boards' (`ShapePaths`,
  the state's `paths`: `registry.containerName(of:)`, its title, else its kind's placeholder, "Untitled Subboard", as the path says it);
  the header's "Kind · path" and a match's row say where the shape is from the board shown, as Mentions' lists do (`MentionState.place(ofShape:)`:
  less the containers the board shown is inside, when the shape is inside it too; a shape directly on the board shown says the kind alone, and a match nothing;
  the top board is the file's name, "Board" while it has none).
  The header's line is folded at its width (`ReferenceHeaderContent.lead` and `place`, the steps; `subtitle` is the whole, the line's help), always one line;
  the Reference tab shows the whole place, wrapped, under Go to Original (`ReferencePlaceView`, `panelPlace(of:id:)`: the steps from where the pill sits,
  boards semibold; none for an original in the pill's own place).
  The width is not a function of the board (a note that moves boards writes no pill, and the pill keeps its width and folds the new place into it):
  a pick from the list fits it to the place the pill will say once it names the shape (`ReferenceState.placeOfPick(from:_:)`, `ReferenceEdits.pick(_:_:place:)`,
  `width(of:place:)`: 46 and the wider of the name with its glyph room and the line folded at 234),
  and a pill written without the place (`standIns.make`) is as wide as its name, so the place shows only in what room it has;
  a writer that wants it whole passes `place:`, or seats the pill (`standIns.seat`, Made by name above),
  as `canvas draw` does for a shape whose title another shape has and `canvas measure` for an end written as a path.
  A direct pill's width keeps room for what may trail it (`ReferenceStyle.glyphRoom`, the gap and the 11 pt glyph), so a short name gone private,
  or with a channel's warning, shows whole; widths fit the label at the wider of its plain and italic setting.
  While it's edited the editing view draws the label, and what's typed stands for nothing yet, so it isn't dressed as if it did (no dashes; no symbol,
  but the magnifier once the list has only the words row left).
  Labels and symbols are memoized (`ReferenceMemo`; symbols as bitmaps per appearance and power-of-two scale,
  since drawing a symbol's vector image costs ten times a bitmap's), the capsule is one `fillStroke`,
  and the fill and border colors are worked out once per appearance (`ReferenceStyle.surface`); `referenceLooksBuilt` (debug builds) counts what's been built.
  Zoomed out (`CustomSkeleton`), one square fill with the pill's name on it (G11: 9 points at most, smaller to fit the block's width less 4,
  cut with "…" where that is under 5 points and none on a block under 8 points tall, about 20%; the kept condition's label,
  so nothing is worked out twice between frames, in the label's color on gray and black or white on a color's block, whichever reads, in both appearances;
  none on a pill that stands for nothing or is empty): a block of the color the pill wears (below), else `skeletonFill`,
  and the lighter one (`skeletonMissingFill`, the color's at 65%) for a pill that stands for nothing:
  it asks `ReferenceCondition.standsForNothing(_:registry:lookup:)` (a dictionary hit, mentionable and public checks),
  which PillTests hold to the full condition's answer in every state, and `ReferenceState.skeletonColors(of:)`.
- Color (`PillColors.swift`, `ReferenceState`; the color spec of the reference pills build): a pill wears the color its original is drawn in,
  as the color book says it (Colors' `ColorBook.swatch(of:)`: its own color, else the one a plugin gives it, a type's, for a note,
  a subboard or a frame of a type and a type's own note, else its kind's default; nil for a shape drawn as its kind looks on its own, a frame with no color,
  and a kind with no colors: References imports Colors and knows no kind or type), the roles of that color's `Swatch`: the fill its `wash`,
  the edge its `solid` 1 pt run through `Swatch.reading` against the canvas and the raised frame (so in the dark the indigo's lifts to `#605EE8` and the
  purple's to `#A841C8`, every other built-in as it is), the symbol its `ink` (unblended), the name the label's color, the place the label's at 60%,
  the count's capsule its `solid` at 30% over the fill, zoomed out its `solid` at 50% over the canvas.
  With no color the pill is neutral: today's fill, an edge of the label's color at 45%, a secondary symbol, a count on the label's color at 8%.
  States: not public is no fill, dashes in the edge color and the symbol at 65%; deleted and not available, neutral dashes at 45% (no color is left to wear);
  empty, being typed into and every query pill that stands for nothing (no matches, only private, failed, not interpreted, interpreting), neutral,
  zoomed out too (an answer that fails lets go of the colors kept); a direct pill being edited keeps its color until what is typed changes it;
  the channel's warning is `#B96B00` in light (`ReferenceStyle.warningTint`: the system's orange is 1.7:1 on a wash), the system's in dark.
  A query's first match wears that match's color (and its symbol's `ink` trails the pill), one for every match the color they share, gray with mixed colors,
  a match with none, or past `ReferenceStyle.sharedColorMost` (2,000) matches (`ReferenceState.answerColors`,
  worked out as an answer lands and kept on its `Finding`, with the answer's change told when only the color changed;
  a commit that recolors a match is heard as every commit is, asked again after the wait for quiet);
  a pill looked for again keeps the color of its last answer at half strength (`PillColors.dimmed`, also the fill, edge and count), gray before one.
  `PillColors` is made once a swatch and shared (`pillColors(for:)`, a pure function of the roles, both appearances together, the symbol a dynamic `NSColor`),
  and a direct pill's is kept beside its condition (`drawnColorsKept`, found by `drawnColors(of:_:)` in the render and `skeletonColors(of:)` in the skeleton,
  so a pill never drawn in full has its entry made on its first skeleton frame), let go of exactly when the condition is (a commit to the pill or to a shape it
  names: a recolor is one; a file put in place) and, with the dynamic answers' (`refreshAnswerColors()`), by `shapeTintsDidChange`,
  which the color book calls when the file's colors change or what a plugin gives changes; so a frame of a thousand pills looks up no color.
  The selection's ring and the go button's hover are the core's and Selection's, as they were.
- Resting the pointer on a pill (`ReferenceState.popover(on:)`, Selection's `shapePopovers`; the canvas's popover takes attributed text):
  a pill whose place line is folded or cut, or isn't drawn (zoomed out under 60%), says the whole place, a board's name semibold, then the name, in two lines;
  "Not public" (a pill for a shape that isn't, a query whose matches all aren't) under them or alone; a gone original's word ("Deleted",
  "Not available") where the pill doesn't say it whole (`cutWord`: its width is its name's, fitted while the original was there,
  so a short name's pill cuts "Not available"; or zoomed out under 60%); a line that fits, a pill in its place,
  a gone original whose word is whole on it and words say nothing.
  VoiceOver (`ReferenceState.accessibleTraits(of:)`, `reference.accessibility`, [accessibility](accessibility.md)): the name, the kind,
  and "in" the whole place, never folded, as `placeOfPick(from:_:)` says it ("Acme, Reference, in Shop › Policies"), "not public" after it;
  a gone original "Deleted" or "Not available"; a query its words and what it found ("12 matches", "First of 7" and its first match's place, "No matches").
- Editing (`ReferenceEditor`, `ReferenceTextView`, `Editable`): an `NSView` framed in view points with its bounds in world units, as the arrow-label editor is,
  holding a one-line `EditingTextView` subclass in a clip (the label's room: the pill less its trailing pad and, for words, the count's 36,
  scrolled so the caret is in it when 200 characters outrun a 280-wide pill), in the pill's font from the label's place (the render's label line starts at
  `frame.minY + ReferenceStyle.lineTop(of:in:)`, which centers its capitals in the pill as the symbols are, a point higher than centering the whole line;
  the count's digits are placed by the same rule; the editor's text the same: held to the render by `renderBitmap(editing:)` against the plain render,
  at most one channel step at zoom 1 and 2 and device scale 1 and 2, and on a pill at a fraction of a point,
  where TextKit 2 sets text on the nearest device pixel and string drawing between, its line on the render's row);
  the render draws the capsule and the symbol and no label while it's edited, and a strength-1 label is `labelColor` itself (Palette's `fading(to:)` replaces
  alpha, so black), as the editor's text is.
  It starts with what the pill says (a direct reference's name, the words, a query's text), all selected, and the list open on that text.
  Each change writes `find(words:)` in the editing step, which refits the width as it goes (`ReferenceEdits.width`: the label's width and the pads,
  a count's room for words, 64 to 280, growing rightward); text back to what the field opened with, or blank,
  puts the pill back as it was (so unchanged text makes no step, and an emptied pill that said something is kept);
  the text is at most 200 characters (a paste is cut), pasted line breaks and tabs are spaces, ⇧Return does nothing, quotes and dashes aren't made curly.
  Nothing is picked implicitly: leaving (Return with the list closed, a second Escape, ⌘Return, a click away) keeps the text as the pill's words (`settleWords`,
  before editing ends and as the keyboard leaves, drops the white space at its ends and, for changed text that reads as a query, writes that query),
  and a pick is Return or Tab on a shape's row, or a click on it (`pickTarget`: `ReferenceEdits.pick`, `MentionState.didPick`, editing ends);
  Return on the words row and ⌥Return (any list) commit the words (`commitWords`: nothing written when they're what a dynamic pill says already and it has a
  query or they don't read as one, else `find(words:query:)`, so ⌥Return on a pill that stands for a shape, opened and unchanged, makes it words);
  words that `queries.check` takes are that query, canonical, in the same step (D5: no model is asked; `canonical` of the plan),
  as is the query the model wrote for exactly these words while they rested, if it came (the draft, below); others stay not interpreted (no query,
  `.notInterpreted`) until the model's step (below); ⌘Return leaves as Return with the list closed does,
  the text already the pill's words (a pill that stands for a shape, left unchanged, still does).
  `discardsWhenEditingEnds` is true for an empty pill, so a new one left empty (or typed with white space alone) is deleted inside its step (none left),
  and `editingStepName` is "Edit Reference" (a placement's own "Add Reference" wins).
- The list over the field (`ReferencePicker`, a headless model on TextEditing's `CaretList`; `ReferenceTextView` shows it in a `CaretListWindow`,
  the view's `caretListWindow`, so the base class's keys are every list's: ↑ ↓ wrap, Return and Tab pick, Escape closes, ⌘. too;
  it opens as the view comes into a window and again whenever something is typed, anchored at the whole text, and closes as the keyboard or the window goes):
  `PublicShapes: MentionScope` (admits `registry.isPublic`) asked of `MentionState.candidates(matching:in:for:)`, so ranking,
  recency and nearness are the `@` picker's (a scope's members are kept, [mentions](mentions.md)), size 280 by 24, 8 rows,
  4 off (`ReferenceStyle.pickerMetrics`, Mentions' numbers); nothing typed lists the recent picks and the nearest shapes, with no headers, and,
  when none is recent or near (the board shown has no public shape), the first 50 of the file's, so the list isn't empty while a shape can be picked;
  shapes with no name aren't in the catalog; rows are the kind's symbol in its tint, the label with the matched characters,
  and where the shape is as the detail when that isn't the board shown, directly (the path, "Alpha › Beta", or the board's name for a shape in no container:
  `MentionState.place(ofShape:)`), or, when two rows share a label, "Kind · path" (the kind alone on the board shown,
  cut at the start of the path when it is too long); while the text isn't blank the words row is last (Mentions' `MentionPicker.wordsItem(_:separated:)`,
  the `@` picker's words row: `magnifyingglass` and the text verbatim, `separated` from the shapes above it, none when it's alone),
  the first shape highlighted (but the one a direct pill stands for, while the text is what the field opened with,
  so Return on a pill opened and left alone keeps it though another shape is called alike and nearer: `ReferencePicker`'s `current`), or, with no shape left,
  the words row (`isHandoff`: `ReferenceState.setHandingOff`, and the pill, while edited, leads with the magnifier, `ReferenceLook(editing:handsOff:)`,
  its text moved over for it and the canvas drawn again); with no public shape in the file and nothing typed, one dimmed state row,
  "No public shapes" (nothing highlighted, so Return commits, and an empty new pill is discarded).
- Natural language (`ReferenceInterpreting.swift`; design 7.3, decision D9): what typed words become, by `editor.queryTranslator`,
  with nothing in the document until a step has it.
  The lifecycle is the one every host of words shares, QueryTranslation's `editor.interpretations` ([language models](language-models.md));
  a reference is its host (`ReferenceInterpreter: InterpretationHost`, made and held by the state, its words under `InterpretationKey(shape:slot:)`,
  slot `reference`): it asks in `.stored()`, holds words while the reference still has them with no query and no target,
  asks a draft's matches as the pill asks its own query (`request(_:all:)`), lands a query that came after editing (only if the reference, on any board,
  still has these words, no query and no target and isn't read-only (`editor.isReadOnly(inFile:)`: locked, in a locked frame, or on a locked subboard's board),
  `editor.transact(on: board, "Interpret")` writing `ReferenceEdits.find(words:query:)`, which refits the width; a locked one is dropped with no transact,
  so no shake, status idle, and Interpret is offered once unlocked), asks again as Interpret does, and is told of each change (`tell`: the `answered` revision,
  the canvas drawn again, the row remade).
  `ReferenceEditor.textDidChange` tells it the text after the editing step wrote it (`typed(_:in:interprets:)`, `interprets` once `picker.isHandoff`;
  text back to what the field opened with, or blank, tells it nothing): any keystroke drops what was asked (the wait, the call, the draft);
  text that `queries.check`s is a draft at once (D5: no model); else it rests `Interpretations.restDelay` (600 ms on `editor.scheduler`) and
  `translate(words, about: .stored())` runs, `.interpreting` meanwhile (the panel's status, the pill's look, the row).
  Its answer, while the pill is still typed into, is the draft (`shown(_:id:)` puts its query on the props the header, the Query section and the matches read,
  so the panel shows words, query, status and matches as they arrive; the render never sees it); a failure is `InterpretationStatus`'s,
  as a `ReferenceStatus` (a cancelled task says nothing).
  Commit: `commitWords` and `settleWords` write a landed draft's query for exactly these words in the editing step (`draftQuery(for:words:)`,
  beside D5's `check`), no second call; `committed(words:of:)` (⌥Return, the words row) notes words the list still had shapes for;
  editing ending (`interpretationEditingEnded`, a hop of the scheduler later, so an undo that ended editing has already taken the words away) asks about words
  typed or committed that hadn't rested, leaves a call out alone, and lands a draft that wasn't written.
  `hearInterpretations` (every commit, after the move test, O(1) with none asked about) drops what was asked of a reference gone, a pick,
  one with a query or with other words (an undo, a keystroke), cancelling its call; `editingBegan` (the editing view opening) drops it too,
  and a file put in place drops all (the lifecycle's own).
  The lifecycle going with its editor (a file closed; its `isolated deinit`) cancels every call, wait and draft request out for it,
  and the state going cancels its own (the batch, the debounce, the hop and the finding timer),
  though a batch holds the state across the wait for its answers to be prepared, so the batch's next step,
  a wait the scheduler fires and a match listed for Make Public or Show Matches ask first whether the editor is still there (`isEditorGone`,
  a weak hold beside the unowned one, as the issue walk's) and do nothing once it has gone;
  the editor can go while a call is out because `QueryTranslator` takes what it needs of it at once (`inputs()`) and holds it in no local across the call
  (ClosingTests).
  Never on undo, redo, paste, `canvas draw` or open: only typing, a commit, the panel's Interpret (the command `interpretReference`,
  on the only selected reference: `canInterpret`: words with no query, a translator installed, none asking, nobody typing, not read-only;
  `interpret(_:)`) and Retry ask, and `languageModelSignInDidChange` asks again those that failed with no sign-in or a key rejected.
  With no translator installed nothing is asked and no Interpret is offered; with a translator but no model or queries,
  an attempt says `.unavailable` (the pill as nothing to ask).
  The Query section's lines for words are the words every host says (`InterpretationStatus`, `InterpretationWords`): busy "Interpreting…";
  a failure's ("Not signed in", "Key rejected", the model's own words, "No query for these words", "Unusable answer",
  "No shape is called Plan D" for a title no shape has) with Open Settings… for a key and Retry otherwise (`InterpretationStatus.Action.button(retry:)`;
  `retry(_:)`: live while typed, else as Interpret); the Interpret row (`DetailCommandButton(command: .interpretReference, systemImage: "sparkles")`,
  titled as the command is, "Interpret", borderless, in the status line's place, only for words nobody has asked about and while they aren't typed;
  dimmed while locked); the Match ☐ All row disabled while interpreting.
- Going to the original: the leading symbol is a canvas button (`GoButton`, `registrar.canvasButtons`), in full only, never while the pill is edited,
  and only on the shape the select tool would press there (a shape in front takes the press): the symbol's box and 4 view points all round,
  wherever there's an original (live or not public); hovered it draws the accent's `arrow.up.forward.circle.fill` over the symbol (`ReferenceButtonOverlay`,
  pressed a step darker) and the pointing hand shows.
  A click goes as following a mention does (`editor.mentions?.follow`: to the shape, or into it for a kind that opens, on the next scheduler turn,
  one step back, the pill not selected first).
- A double-click on a pill goes there too (the owner's call, 2026-12-29, reversing the first design's, where it edited), and so does one on its row:
  `reference.goesByDoubleClick(where:)` (Selection's `GoingByDoubleClick`, [selection](selection.md)), whose rule is `ReferenceState.goesByDoubleClick(_:at:)`:
  while there's an original (`hasOriginal`: live, not public, found), locked or not, in full or zoomed out, on a mirror's pill as on a pill,
  and on a mirror's body only where that opens nothing (below).
  A click on the only selected pill only selects it, since it may be the first half of a double-click and the second would land in the text.
  On the leading symbol the first click has gone already, and the second is that click's (`editor.clickGoesElsewhere()`), not a press of what it went to.
  With nowhere to go (empty, deleted, not available, words no one asked about, no matches, refused) a double-click types into the pill.
  Typing into any is Return (a mirror's Return is its original's) and Edit Reference, the command `editReference`, in the menu under Expand and Collapse
  and so in the Shape menu, for one reference, dimmed on a locked one: the only way to retype a mirror's pill but Collapse.
- "Go to Original" is also the context menu's first item (`ReferencesMenuGroup`, `.before(ShapeMenuGroup.self)`,
  `MenuItem(command: .goToOriginal, … when: offered, dims: true)`: dimmed where there's nothing to go to,
  not offered for a reference of words) and the panel's button, both the command `goToOriginal`, declared once,
  and the key ⌘↓, joined to Open Selection's (`registrar.shortcut(chord, "Go to Original", joining: [.goToOriginal])`, [keyboard](keyboard.md)):
  into a thing's content, of a pill or a mirror, is what it stands for, so from a pill reached by its number (⌘ held, [neighbors](neighbors.md#the-numbers))
  one more key is the real thing, and ⌘[ comes back to the pill.
  With no original (empty, gone, no matches) the command can't run and ⌘↓ opens the selection as before; Return is still the pill's words;
  with one rule (`canGoToOriginal`) over the reference it's given (the menu's, the selection's); a locked reference goes all the same.
- A move makes pills too ([moving](moving.md), Draw's `CrossingArrows`): an arrow bound to a shape that moves to another board and one that stays is kept,
  its far end a pill for the shape on the other side (an end at a row keeps the row on its binding, and a row that stands alone gets a pill for the row,
  matched on shape and row: `StandInRoute.existing(for:row:…)`), made as `canvas draw` and ⌘L's pick make one (`StandIns.make`, seated by where it sits,
  landed beside the arrow's start where the arrow ends up), or a pill the board already has for that shape in the start's container,
  or the shape if it is there.
  A pill is only for a shape the kind admits as it is (public): a move never makes a shape public, and an arrow to a private shape lets go.
  The pill that a move leaves with no arrow stays.
  A pill that is itself an end of a crossing arrow is read as the shape it stands for.
- A row of relations picks a note on another board through a reference, as ⌘L's picker does ([connections](connections.md)):
  `editor.relate` ([relationships](relationships.md#relating-from-a-row)), by Draw's `StandInRoute.placePill`,
  reuses the pill the note already has an arrow into for it or makes one the way `canvas draw` does (`StandInRoute`, the same rect,
  and seated as draw seats one where another shape has the note's title, `StandInRoute.seat`),
  made to stand for the far note as picking it would (its label the note's Mentions name, a note's values for an untitled one),
  and a row's delete retires the pill it empties.
- The table of contents' row (`referenceRow`): what it stands for under the symbol of its kind in the shape's tint (its own color where it has one,
  else its kind's; a change to the shape remakes the row, and the file's colors changing remakes every row),
  with the list's stand-in arrow cut into the symbol (`ContentsLabel(standsIn: true)`, the owner's pick of a Finder alias's arrow over an italic or softened
  name: italic on the canvas already means a pill that stands for nothing), so it reads as a pointer to the shape and not the shape;
  a not-public one keeps the symbol and the arrow, and the rows that don't wear the shape's symbol (missing, unavailable, words, a query,
  empty) have none (a not-public or missing or unavailable one, or words not interpreted, the stored text as a dimmed placeholder,
  with `square.dashed` for the first and last; a dynamic one its words under the magnifier, an All one's count as the badge, dimmed when it found nothing,
  was refused or failed), remade when a commit changes a shape it names (`affected`: `ReferenceState.rowsAffected(by:)`, O(changed),
  moves aside) and when an answer lands (`contentsDidChange(for:)`).
  A reference to a shape that's there (live or not public) says where it is before its name,
  `ContentsLabel`'s `path:` ([table of contents](table-of-contents.md)), "Draw › Points › DrawPoints.swift",
  so rows for shapes from the same place read alike (the owner's ask, 2026-10-12: a path on the row, where it first asked for the rows nested by origin;
  relative; folded to first › … › nearest): `ReferenceState.rowPath(of:to:)` (`ReferencePath.swift`), the shapes its original is inside,
  outermost first (Boards' `ShapePaths.containers(of:)`, Topology's `ancestors(of:)` reversed: frames, a board's owner, the frames that one is in, up;
  the root never one), less those the reference is inside too (what the two chains share from the outermost in: `pathBeyond`, which the pill's place uses too),
  each called as every path calls a container (`ShapePaths.node(_:).name`, Boards' `registry.containerName(of:)`: its title, else what its kind is called,
  which the row passes on as a placeholder name, `ContentsPathName(isPlaceholder:)`, drawn fainter); and, as the pill's place does,
  the board the shape is on leading where it is another than the reference's and no container on the way opens one (`leadName(of:)`, `leadStep(of:)`'s:
  the file's name for the root, "Board" while it has none, else its owner's), so nothing for a shape in the reference's frame or on its board,
  the board's name for one above it in no frame, and a missing, unavailable or dynamic one has none.
  The row itself is where the reference is (in a frame, under the frame's row, as any shape), and every reference's row, whatever it stands for,
  gathers at its level under one "References" row after the level's other rows (`contentsSection`, `ReferenceStyle.sectionTitle`, the kind's symbol),
  closed until it's opened, with their count: the owner's ask (2026-11-01), a frame whose four subboards dozens of pills stand beside had its subboards crowded
  out of view ([table of contents](table-of-contents.md), Sections).
  What the path was read from isn't the row's shape, so it's noted as the row is made (`pathSources`, the core's `ReverseIndex`: by reference, both chains,
  and the other way round; a row with no path whose original is inside something too, since a container of the reference's moved out of the original's gives it
  one) and `rowsAffected(by:)` names the readers of every shape a commit changed other than by moving it: a frame or a board's owner renamed,
  put in another frame or on another board, on any board (`elsewhere`).
  Kept until the reference itself changes or goes (every reference a commit touched has it forgotten as the commit is heard,
  and the row made again notes it afresh; a file put in place lets go only of references that went),
  since a row the list keeps for a board not shown is still one to make again.
  `pathsRead` (debug builds) counts the rows that read a path.
  An arrow that starts at a reference is listed under what the reference stands for when that's one shape its record names on the same board,
  else under the reference, as for any shape: that is Arrows' arrow row (`nestedUnder` with a context; `ArrowRowNesting`, an Arrows service,
  follows Topology and tells the list which arrows' rows to make again (`contentsDidChange(for:)`) when a change touches a stand-in they start at),
  generic over stand-ins.
- Ports and the channel mismatch (`ReferenceMismatch.swift`): the kind's ports are `portsOnEveryChannel(sides: [.left, .right])`,
  and what is dragged from a pill or ends on it is decided per pill by Connections from what it stands for,
  its channels in the order of the first shape it stands for (so a pill for a subboard has the subboard's indigo dots and links to a subboard on
  `subboard-link`, as the subboard does, and not on the first channel declared).
  An arrow attached to a pill (the literal edges of the connector's family, `registry.connectorEdgeType`, the `arrow` family as shipped,
  so References names no arrow; into it as a target, out of it as a source) whose declared channel (`ChannelProperty` on the arrow) a shape the pill stands for
  doesn't take (`registry.accepts`) is a `ChannelMismatch` (the channel, and the first shape that doesn't take it),
  read from the kinds the pill stands for (`topology.standingKinds(of:)`, each once: a channel a kind doesn't take, `registry.takes`),
  its shapes walked only once there is one, to the first of such a kind; kept for each reference until `topology.revision(of:)` changes
  (`ReferenceState.channelMismatch(of:)`, which the panel reads, observing the revision; never per frame: the render asks `drawnMismatch(of:)`,
  the channel alone from the kinds (`mismatchedChannel(of:)`, so a frame costs the same for three shapes stood for and ten thousand),
  kept until a change to the edges touches the reference, which the service hears by following Topology,
  so a pill in view costs a dictionary hit and makes no observation's key path; dropped with a deleted reference),
  nil for a pill that stands for nothing (it already says so) and for arrows on no channel.
  The pill draws it as the trailing `exclamationmark.triangle.fill` in `ReferenceStyle.warningTint` (`ReferenceLook(_:mismatch:)`, 11 pt,
  never blended toward the label), in place of a dynamic pill's badge, and a footer line of the kind's own (`DetailStatuses`,
  `for: .kind(Reference.kind)`) says it in the panel as a warning, `“Order” doesn’t take note links.` (`mismatchLine(of:)`,
  the name the target's mention appearance gives, live).
  The arrow is let be, with its binding and channel; `canvas query` still reports its edge typed as the channel.
  A skeleton shows none.
- The panel (`referencePanel`): one tab, "Reference" (`.first`, as a kind's own tab is; no strip, until the pill is expanded into a mirror:
  then the tabs of the original's own panel follow it, bound to the original wherever it is, and a field, color or type changed there changes the original:
  [detail panel](detail-panel.md)), a header `ReferenceHeader` (`DetailHeaderLabel`, the symbol secondary, never tinted:
  the kind's symbol or `magnifyingglass` or `square.dashed`, the name it stands for as the title,
  and under it the kind and where the shape is (its path from the board shown, else its board's name) when that isn't the board shown, or "Deleted",
  "Not available" or "Not public"; for a dynamic one `ReferenceStyle.matchesLine`, "First of 7", "12 matches", "1,284 matches" (the count whole, `formatted()`),
  "1 match" (public matches alone), "No matches" for none or a refusal, or "Not public" for matches none of which is, nothing while finding or failed),
  and for a direct reference one plain "Go to Original" `DetailCommandButton(command: .goToOriginal, …)`, titled as the command is,
  working on a locked reference, dimmed while there's nothing to go to.
  A dynamic one has the Query section (`reference.query`, `ReferenceQueryView`: the query as every host of words shows it,
  QueryTranslation's `InterpretedQueryView`, read-only in a `DetailCodeEditor` colored by `QueryColoring`, a scan: names, strings, numbers,
  `:words` as keywords, an open string as invalid; one line per line, scrolling sideways; a `DetailStatusLine` only when `queryContent(of:id:)` has something to
  say: busy "Finding…", a refusal's message, "Too slow" with Retry, "Unavailable", or, for an answer that held matches back, how many, neutral,
  "12 not public" (`ReferenceStyle.notPublic`), with Make Public (`ReferenceStatusLine.Action.makePublic`: `makeMatchesPublic(of:)`, which asks the query,
  its draft's while typed, for every match Publishing's `admittable` takes, `everyMatch(of:admitting:then:)`, a task per reference cancelled with the service,
  and makes them public in one step, "Make Public", wherever they are, `editor.makePublic`; the reference takes them in when its wait for quiet ends; read-only,
  the line is dimmed with the section); and `LabeledContent("Match") { DetailCheckbox("All", …) }`, which writes `setAll(_:of:)`,
  step "Match All" or "Match First", no refit) and, `shownWhile` it found shapes (`matches(of:)`, observed, the draft's while its words are typed:
  the section's `when` asks only that it be dynamic, since the record's query is nil while typed), the Matches section (`reference.matches`,
  `.enabledWhileReadOnly()`: `matchRows(of:)`, QueryTranslation's `FoundRows`, a `DetailShapeRow` per match up to eight (`InterpretationStyle.foundRows`),
  each a `FoundRow`: the kind's symbol and the shape's tint (`editor.mentionAppearance(of:)`), the name, where the shape is (the path from the board shown,
  else its board's name) where it isn't the board shown, the rows after the first dimmed (`ReferenceMatchRow.place`) in first mode; "and 42 more" under them,
  caption-sized at the names' indent; a click follows it as a mention, `follow(match:)`, the pointer hovers it on the board shown).
  An empty one has only its header.
- The context menu, on a dynamic reference: "Show Matches" (a canvas item, `showMatches(of:)`: their board, every match the header counts selected,
  a first-match one, given eight, asking its query for every one first (`QueryMatchRequest.every`), `everyMatch(of:admitting:then:)`,
  and going to them as it lands; dimmed with none) and the kind's "Match All" or "Match First" (each a step of that name).
  The leading magnifier of a found pill is the go button: what it stands for (the first match as a mention is followed, every match by `goTo`).
- Validation: one rule on references (`validate(ignoringMoves: true)`), a query `queries.checkStored` refuses (one the engine can't read,
  or one that uses a word reading the editor) is a warning in its words on `query`; what it finds or doesn't is the pill's to show, never an issue.
  `checkStored` (Queries') is the one gate of a stored query: the answers' batch (a refused query is no matches with the message), the draft's evaluation,
  this rule, the translator's stored answers (`.stored()`) and `canvas draw`'s check of a `query:` it writes all go through it.
- The go button is a part of its pill (`reference.shapeParts` in `References.swift`; [selection](selection.md#parts-of-a-shape)): "Go to Original",
  role `.link`, on the symbol's box (`ReferenceStyle.goBox`), listed where the button is hit (a pill with an original, in full, not zoomed out),
  and pressed it goes as the click does (`goToOriginal`).
  GoButtonKeysTests hold it.
- Mirrors (`ReferenceMirror.swift`; the owner's design of 2026-11-08, issue 24, look A, wireframes on the Reference Mirrors page): a reference's second look,
  its original drawn again under the pill, quieted, live and typed into there.
  The props' `look` (`ReferenceForm`: `pill`, the default, or `mirror`; a `SchemaCases`) and `scale` (1 the original's own size,
  `ReferenceStyle.mirrorScales` 0.1 to 4, a pill keeping the scale it last had; `Fixtures/kinds/reference.v2.json`) are a mirror's,
  and `frame` stays the pill's whatever the look, so collapsing moves nothing.
  What a mirror shows (`ReferenceState.mirrorOriginal(of:id:)`, read without observing, as a render and a layout ask it): a direct reference's shape,
  or a first-match query's first match as answered, while it's there, public, named (`isMentionable`) and has a box (an arrow has no body to show,
  and a pill for a row, `target.row`, stands for the row, which has none: it stays a pill, never a mirror of the whole shape); else nothing,
  and the mirror is laid out and drawn as its pill (a gone original's dashed pill, a private one's not-public pill, a query for every match),
  so a mirror never shows a private shape and a deletion's undo brings the body back.
  The kind is a `LaidOutBox`, `CustomSizing` and `ShowingShapes` ([plugins and kinds](plugins-and-kinds.md)): its laid-out frame is `MirrorPlan`'s (public,
  `@MainActor`: the pill where it is, the mat from the pill's middle down, `mirrorPillInset` (16) to the pill's left and as wide as the body and `mirrorPadding`
  (10) a side, or the pill and its insets; the body `mirrorGap` (8) under the pill, the original's laid-out size times `scale`;
  the frame the mat and the pill's top half, its anchor the pill's left `mirrorPillInset` in from the frame's, so the pill stays put whatever the body is),
  from the layout input `MirrorLayout.original` (`reference-mirror`, a `MirrorBody`, provided by References: the original's `editor.frame(inFile:)` size,
  mid-transaction its stored size if the transaction changed it), which nothing commits: the state keeps which references are mirrors (`mirrorIDs`,
  with the file's dynamic ones in `rebuildDynamic`'s scan, and from what each commit touched) and what each showed when it was last laid out (`mirrorShows`),
  and lays out again (`editor.shapesDidChangeLayout`) the mirrors showing a shape a commit added, changed other than by moving,
  removed or touched `elsewhere` (`hearMirrors`), a shape laid out again with no commit (`EditorService.shapesDidChangeLayout`: a type that gained a field,
  the original being edited), and a reference whose answer changed or is asked again (`deliver`, `retry`).
  It's drawn (`drawMirror`, under the pill as ever): the mat (`mirrorRadius` 12) filled and edged as the pill is (`PillColors`' fill and edge,
  neutral without a color; zoomed out a fill alone), then, clipped to the body, the original by the core (`context.drawShape(inFile:through:standingIn:)`,
  [drawing](drawing.md): its kind's render or skeleton, a frame with what it holds, scaled to fit), then the one filter (`ReferenceDefinition.quiet`:
  a gray fill in the saturation blend at 55%, to `mirrorSaturation` 45%, then the canvas's color at `mirrorTowardCanvas` 12%; none while it's typed into,
  `context.isEditedThrough`); a mirror drawn through another stand-in is its pill.
  Zoomed out, where its original has its name on it (a cover: a note, a subboard, a class), so has the mirror, as large (Titles', [titles](titles.md)),
  and no pill's block is drawn (`editor.hasTitleCover`): a linked card far out is the card.
  A mirror of a frame, a table or an API, whose name isn't on it, and one too small on screen for a name keep the block with its name.
  Its outline is the laid-out frame's rounded rect, and it's hit on the pill's capsule or the mat (`ReferenceDefinition.mat(of:in:)`, from the kept frame),
  not beside the pill above the mat.
  Expand (the command `expandReference`, "Expand", `ReferenceState.expand`: the pills among the shapes that can show something, one step,
  `expandStep` "Expand Reference", each at `MirrorPlan.firstScale`, its original's size or less to fit `mirrorFirstFit` 480 by 360) and Collapse
  (`collapseReference`, "Collapse", `collapseStep` "Collapse Reference": the look back to pill,
  everything else kept) are the menu's items right under Go to Original (Expand offered while the shapes are references and one is a pill,
  dimmed where none can show its original; Collapse while one is a mirror), so the Shape menu's too,
  and `/expand` and `/collapse` (on a pill that says something, and on a mirror; References imports SlashCommands for them).
  Opening: Selection's faces (`registrar.shapeFaces`, `MirrorFace`: the body at a point; its pill is double-clicked as any pill is)
  make a click on a mirror's body select it only,
  and a double-click there open what's there (`open(mirror:at:clickCount:)`: what the core finds under the point, `editor.shownShape(at:in:)`,
  else the original; a shape that owns a board shows its board, one Back step, `navigate`; an `Editable` one is edited through the mirror,
  `editor.beginEditing(_:through:at:clickCount:)`, [editing](editing.md), its own editor over the body at the mirror's scale,
  writing it where it is (a relationship type's name too: its pill's editor writes `update(inFile:)`),
  a read-only mirror or original refused with the mirror shaking; a kind whose editor reaches only the board shown (`Editable.editsThroughStandIn` false:
  the rows written as lines, a table's, a class's and an API's) is not edited through a mirror at all: `beginEditing(_:through:)` returns false,
  `opens(mirror:)` is false, so Return edits the pill as it does a pill's, and a double-click on its body goes to the original, on its board, where it's
  typed in, as one on the room in a mirrored frame does (`open(mirror:at:)` returns false where what's there opens nothing);
  zoomed out, where the body is no face, a double-click on it opens the original as a whole, or goes to it where that opens nothing;
  a note's ⇧↩ there puts nothing down and shakes the mirror,
  and its Tab and ⇧Tab past the note's stops go to no other note (`NoteHops`), since the note's neighbors are on another board;
  the panel of a read-only mirror is read-only through and through, the original's tabs too); the kind's opener (`opens("Open", where: opens(mirror:))`)
  is Return's and ⌘↓'s, the same with no point.
  A mirror of a shape with parts lends them (`ReferenceDefinition.shownParts`: the original's `PartFrames` and entries from `editor.geometry(inFile:)`,
  or `context.geometry(of:)` on the board shown, through the mirror's transform, each as wide as the mat,
  so a line at one ends at the card's side with its head showing; kept with the mirror's geometry and so worked out again when the original is laid out again),
  so an end bound to (the mirror, a column) meets the card's side level with the row drawn in the body, a level curve;
  an arrow is let go on a row there, or its end moved onto one by hand or by the keys, as on the original's own row,
  and on the pill it's at the original as a whole ([connections](connections.md), "The rows a stand-in shows");
  the original's line of its own (`ShapeGeometry.line`, an API's server) is mapped the same way, so an arrow to the mirror as a whole is level there; a pill,
  and a mirror showing a shape with none, lists none and is met whole at its middle.
  An arrow at a pill is level, whatever its other end (`ShapeGeometry.isMetLevel`, [arrows](arrows.md)), unless it was aimed at a spot of it (⌥)
  or is half of a relationship's one line;
  one at a mirror is drawn as one at its original would be.
  Expand makes room as a table gaining a row does, and Collapse gives it back
  (`ReferenceDefinition` is `MakesRoomAsItGrows`, its mirror what's `opened(_:)`:
  what is below the pill in its container or on its board moves down in the step, and up again as it's collapsed;
  an original that grows later lays the mirror out larger with no commit,
  which pushes nothing).
  A shape drawn as part of another there (`ShapeGeometry.isHidden`: a bundle's member arrow) is neither drawn nor hit through the mirror,
  as on its own board (`shownPaintOrder` leaves `index.hidden` out).
  A shape typed through a mirror is raised, while it is laid out larger than at rest, as the mirror (`liftedWhileEdited`,
  from the mirror's frame as editing began), never the original it shows.
  A pill that follows a taken-out endpoint back into its API (`ReferenceEdits.follow`) becomes a pill for the row and its look `pill`,
  so no mirror is left drawn as a pill.
  Its handles (`resizable(minimumSize: mirrorMinimumSize)`, shown only on a mirror that shows something,
  `isResizable`) scale it in proportion (`size(_:to:giving:in:)`: the larger scale the ways given leave the body, clamped, the pill at the frame's corner),
  never the original.
  VoiceOver says a mirror as its pill with `kind` "Mirror" (`ReferenceStyle.mirrorKind`, the core's `AccessibleTraits.kind`,
  [accessibility](accessibility.md)) and its original's description (label and value) as its value. ⌥Tab reaches its go button and handles;
  the original's own stops (a row's `›`) are reached by Return and then Tab inside its editor, since parts' presses act on the board shown.

## Testing

- Tints (ReferencesTests' `referenceTintTests`): a reference's row has the tint of the shape it stands for,
  its own where it has one (a contributor's `shapeTints`, CanvasTesting's `Frozen` flag standing in for a color) over the box's orange,
  and follows a commit and `shapeTintsDidChange`; the panel's match rows too (the pill's own symbol is the color book's: ColorTests).
- InterpretTests (a scripted model, never the network, and a freezing plugin for a locked pill; the clock is the `ManualScheduler`'s):
  the 599/600 ms rest and the request it sends (the words, the rule line), a keystroke starting the wait again and cancelling a call out,
  the draft in the panel (words, query, status, matches, the Matches section laid out while typed; never in the document, nothing forwarded),
  Return writing the landed draft in the editing step with no second call, words that read as a query a draft at once with no model,
  a wrong title repaired and a `:picked` answer repaired in `.stored()` (the vocabulary without the word), no key, unanswerable, a rate limit, a timeout,
  a network failure and an unusable answer each with its line and action, a call outliving editing landing as "Interpret" (and undo leaving the words,
  asking nothing, redo restoring), editing again and deleting or undoing cancelling it, a landing on a locked pill dropped with no step and no shake and
  Interpret after unlocking, a pill on a locked subboard's board not interpreted (the command dimmed, the row staying,
  nothing asked or written) and asking once the lock goes, the 55 s deadline and Retry, a key saved asking again what wanted one,
  the panel's Interpret and its command, words nobody typed never asked about (undo, redo, a file opened),
  words committed before they rested asked about when editing ends, unchanged text asking nothing, and the interpreting and failed pills drawn.
  ClosingTests (a scripted model holding a translation while the editor, held only by the test, is let go: the call is cancelled,
  takes no answer and leaves no timer, and with a batch out and a wait armed no timer is left and the engine is let go of,
  as with a batch the engine has answered whose answer for Topology is still being worked out (held at `preparingGate`, debug builds),
  the state going with the editor and nothing landing; a state held past its editor, as a batch holds it, reading nothing of it:
  a batch asked before the editor went landing nothing and the wait for quiet asking nothing;
  QueryTranslationTests hold that a held `translate` or `ask` doesn't keep its editor alive).
  ReferencesTests use the shipped Reference over CanvasTesting's boxes and tiles as what it stands for (`TargetsPlugin`: titled, mentionable, public by choice;
  links whose wire is an edge; `targetNames`, their titles as the query engine's names, with `QueriesPlugin`,
  which `referenceHarness(queries: false)` leaves out), and never a shipped kind; `h.answer(after:)` moves the `ManualScheduler` on (0 for a hop,
  250 for the wait) and turns the run loop until no batch is out: ModelTests (the mode, the writers and the fit, the schema, names under a copy,
  and the kind's `makes` through `registry.standIns`: a reference made for a public shape, fitted, standing for it once inserted,
  and for nothing where the shape isn't public), StateTests (each condition, a rename, going private, deletion and its undo, a board the app can't show,
  a kind that can't be mentioned, which references name a shape (Topology's) through commits, undo, boards and a file put in place, the header's content),
  PillTests (every state in light and dark and zoomed out, drawn to bitmaps: the surface or its absence, the dashes, the symbol (gray with no color),
  label and trailing eye, the skeleton's fills), ColorTests (the pill in color: a box's wash, edge and symbol in both appearances,
  each built-in color and the dark lift of the indigo's and the purple's edge, a shape with no color neutral, a recolor,
  a file's own color and its value changing drawn again with no commit to the pill, not public dashed in its color and deleted gray, the count's capsule,
  a first match's color, the shared color of every match, mixed gray, the last answer's at half while finding, past 2,000 gray, the zoomed-out blocks,
  a pill being edited), PlaceLineTests (the place over the name and the name alone centered, the zoom rule at 1, 0.6, 0.59 and 0.4,
  Deleted and Not available in the line's stead, a not-public pill's line, whole where the pill was fitted for it (the eye on the name's line),
  a first match's and none for every match or finding, the popover's whole place and name with a board semibold, and the zoomed-out one, VoiceOver's label),
  ForwardingTests (a link into the pill read as into the shape in each view, what the pill stands for through private, deleted, re-pointed, not available,
  words, a pending query and a pill, and the refused Make Private of a shape a pill stands for), GoingTests (the button's reach, the hover and pressed looks,
  a click, across boards, a locked pill, the menu, the command; a double-click on the symbol, and on a pill, selected before or not, in full and zoomed out,
  locked, not public, a query's first match and every one, with nowhere to go, on a mirror's pill and body, and on its row; Edit Reference),
  PanelTests (headers, one tab, the window's button), RowTests (each state's row,
  every state's in the "References" section and the shape it stands for in none, which rows a rename remakes, a move remaking none, another board's rename),
  PathTests (the board that leads a place: the file's name for the root, renamed with no commit and with none, a pocket's own name for a pocket's inner board,
  none when a step opens a board; a kept line folded at its pill's width less 46 and a pill in its shape's frame saying nothing; a pill made by name and seated,
  in the file and as written: as wide as `width(of:place:)` says for what it will say there, the name's alone with nothing to say,
  and once put down there saying what it was fitted for; the row's path over corrals and pockets named by Titles:
  from a pocket's board to a shape in a corral on the root, nested in a corral of its own; only what the reference isn't inside too,
  in each arrangement of frames and boards, led by the board the shape is on where that is another and nothing on the way opens one;
  a pill and its row inside a frame inside the original's saying nothing, and the original's frame once that frame is taken out;
  a query's first match's place following the match into another frame; an untitled container by its kind, as a placeholder until it's named,
  a shape gone private keeping its path and a deleted one having none; a rename of a container the path names,
  the shape or its frame put somewhere else and undo, each remaking that row and no other by `pathsRead`, a move and a frame no path names remaking none;
  a write to the board above, the reference's own board put in the frame its original is under, and the row under its subboard's row and on going back),
  PlacingTests (the tool, the placement's step, typing and its refit, discarding, editing an existing pill, newlines), PickerTests (the list headless:
  the state row, the hand-off, what's offered and what isn't, ranking, the words row and its line, details and same-name details, keys, recent picks,
  public shapes on other boards), TypingTests (in a window, the keys sent as the keyboard sends them: placing, ranking, Return, Tab and a click picking, ↑ ↓,
  the words row, ⌥Return, ⇧Return, Escape twice and typing reopening, Return with the list closed, leaving as the keyboard goes, discarding,
  never discarding typed text, editing again, unchanged text making no step, the 200 characters, recents, the list's place, what VoiceOver says,
  straight quotes), EditorTests (the width at each keystroke and its clamps and scroll, a pick's fit, what the render draws while it's edited,
  the hand-off's magnifier, the editor against the render), HelpTests (the popover: "Not public", for a query whose matches all aren't too,
  and nothing for a gone original whose word is whole on the pill, a live one or words; "Deleted" and "Not available" for a pill too narrow for them or zoomed
  out; a frame drawn again building nothing), AnswerTests (first and all, eight and every one, what isn't public held back (none public standing for nothing,
  counted; Make Public, one step, then stood for; undone, held back again), the wait for quiet re-armed, a move asking nothing, its own question at once,
  undo and redo and All on, off and undone snapping back from the memo, a deleted reference's undo snapping back,
  the memo bounded at 256 references with the least recently landed let go first, and by the shapes its answers name (`boundMemo(toIDs:)`, debug builds:
  the least recently landed let go first, never the one just landed), a stale and another key's answer dropped, a batch landing after the question changed,
  a refusal as no matches and its heal, the gate (`pickedWord`, a word that reads the editor), a query that can't be read and its warning, no engine,
  the deadline and Retry (`slowNames`: derived names that move the clock 8 s), "Finding…" past 250 ms, a pill being edited held back,
  settling) and typedQueryTests (words that read as a query committed from the words row, by leaving, not by ⌥Return on words that don't,
  no step for a pill left as it was), DynamicPillTests (every answered state in light and dark and zoomed out, the eye where a pill that found nothing says 0,
  the count changing with no refit, finding dimmed, a failure's warning, a direct pill's room for its eye), DynamicPanelTests (each header line,
  "Not public" among them, which sections show, the Query section's lines, the held-back line with Make Public,
  Make Public across boards in one step and its undo, the match rows, dimming, more and board names, the checkbox in the control column and its step,
  the menu's Show Matches (every match the header counts, past eight, and an All one's every match a turn later),
  past a thousand the row's count cut down ("1.2k" for 1,299), the header's whole and every match stood for and Match All and First, the go button,
  the row's count) TellingTests (a landing draws the canvas again and tells what observes the reference whose answer changed,
  and no other) and RebuildTests (seeded commits, undo, redo, a pocket's board and deletions: once settled, every view's edges,
  what each reference stands for and how it was answered equal those of an editor opened afresh on the file).
  CompositionTests' `referencePortTests` (`ReferencePortsTests.swift`; a test of References may not import Arrows:
  a drag from a box ending on a pill for a box and not on one for a tile, the dots following re-pointing, re-aiming onto empty, missing,
  private and non-taking pills, the mismatch glyph, line and arrow kept, undo, an arrow starting at the pill judged as a source; over its own `portHarness`,
  ReferencesTests' `referencePlugins` written again: the beams and rails channels on boxes and tiles with Connections' ports and Arrows' arrows) are the ports'.
  CompositionTests' `referencesShippedTests` hold the shipped pieces: a pill wearing the color its original is drawn in through the color book (a note of a
  type, a plain note, one with a color of its own, a type's own note, a subboard and a frame of a type, a subboard, a frame with and without a color,
  light and dark), R after Frame, the sidebar over a frame of two subboards and three pills (the subboards, then "References · 3", closed, and open,
  the pills front to back), a note's arrow into a pill in the graph and a query (`via`), a port drag from a note ending on a pill for a note and not on one for
  a frame, a pill for a subboard drawn as the subboard is (its dots, and its links from and into it on its channels),
  an arrow drawn by hand into and out of a pill, an arrow from a pill nested under what it stands for and under the pill where that's on another board, copy,
  cut and paste (alone, with the shape, a cut shape healed, into another file), and `canvas draw` of a reference; ShippedTests' report and the guide's copy,
  PersistenceTests' fixtures (`reference.v0.json`, `reference.v1.json`, `reference.v2.json` and `reference.v3.json`:
  the reference of before 40-tall pills read with its center, a mirror's look and scale, and a v3 target's row), SkillTests' kinds tables.
  `ReferenceBenchmarks` hold a frame of 1,000 pills in view at 40% and zoomed out to a frame (`Budget.referencePills`, 16 ms), half for shapes on another board,
  a keystroke in the list over 10,000 shapes of which 20 are public (`Budget.referencePickerKeystroke`),
  and twenty dynamic references answered after a commit (`Budget.referenceAnswersMain`).
  CompositionTests' `referencesShippedTests` also hold a drawn query read through by a `canvas query`-style run that waits for it (real time: `TaskScheduler`),
  a drawn query named by its id in later scripts (its row's `id`, a note's edge into it on `note-link`,
  `:edge-from(#id, stands-for)` and a read-through answering once it has found, a run again `unchanged`, `all: false` restated and its first match,
  a direct pill's id refused, its delete taking the arrow), a query whose notes aren't public (new notes start private) saying so and made public from its
  panel, its arrow then reaching each, and the warning of a query that can't be read.
  `QueryReferenceStory` (CompositionTests) is the board of the skill's `reference/references.md` ([command line](command-line.md)).
- The picker's line (the name, the matched letters, the kind's symbol, where the shape is, the path or the board's name,
  or "Kind · path" for two alike) is Mentions': `ReferenceChoice` is `MentionChoice`, the rows are `MentionChoice.items`,
  and the place is `MentionState.place(ofShape:)` ([mentions](mentions.md)); nothing in References spells it,
  and a pick fits the pill to the place the pill will say (`pickTarget(_:)`, from the state's `placeOfPick(from:_:)`, not the list's text).
  The words typed also find a shape by its path (`beta plan`: the Plan in Beta).
  PickerTests and TypingTests hold the lines for a shape on another board; PathTests hold the rest (the pill's place across a rename, a frame moved and a board,
  the list's "Kind · path", the header and the Matches rows).
- Pills for rows: ReferencesTests' `rowPillTests` (`RowPillTests.swift`, over a ledger fixture whose entries stand alone and lead with a symbol,
  an API's endpoints are such rows, and the kit's tests hold its pills): live with the row's name,
  lead and kind word and following a rename with nothing written, missing once the row or the shape goes,
  the place line ending with the shape and drawn in two lines, VoiceOver, made by name (`makesRow`) and fitted,
  a row moved to another shape followed in the step and undone, and an arrow into one read as an edge into its shape's row,
  and Expand dimmed for one (its row there or gone) while a pill for the shape as a whole expands,
  and a pill that follows an endpoint taken out back into its API a pill again (its look `pill`, the undo bringing the mirror back).
  CompositionTests' `mirrorEngineeringTests` hold a table's mirror: never typed into, a double-click on its body going to the table,
  its columns lent to a key through the pill, room made below as it expands;
  and an arrow let go on a method and on an endpoint that one draws, its edge the row's through Collapse and Expand.
  CompositionTests' `acrossBoardsShippedTests` hold a table's pill as shipped (keys through it: [engineering](engineering.md)).
- Mirrors: ReferencesTests' `mirrorTests` (`MirrorTests.swift`, boxes on a pocket's board: the plan's arithmetic and anchor,
  Expand and Collapse and their steps and undo, what can't be expanded, following the original with no commit of its own through a growth,
  a deletion and its undo and going private, a first match's mirror following the answer, the body drawn quieted and gone with the original,
  hit testing and the handles' proportional scale, the menus' Expand and Collapse and the dimmed Expand, VoiceOver's Mirror, a save and a read);
  CompositionTests' `mirrorShippedTests` (`MirrorShippedTests.swift`, on the gallery's boards, `mirrorCheckout` and `mirrorKinds`:
  a double-click typing into a note on another board, its step undone without leaving; Return; a double-click on its pill going to the note, and Edit Reference;
  one anywhere along a pill and a mirror's, at five zooms, whatever handles and ports the first click brought up;
  a typed note's row typed into through its mirror;
  a locked original refused with the mirror shaking; ⇧↩ through a mirror refused; a relationship type's name typed through its mirror;
  a frame's note typed into through the frame's mirror; a subboard's board opened, one step back;
  every kind shown and zoomed out) and `ReferenceLookShippedTests` (draw's `look:` and `scale:` and the queries);
  the gallery's `Mirror-1` to `Mirror-10` (`GalleryReferenceMirrors.swift`: a note's mirror, every kind's, typing through one, one selected,
  its original deleted, zoomed out, the menus' Expand and Collapse as an outline, the inspector of a typed note's mirror on the note's Types tab,
  and arrows let go on rows of expanded references, one still held over an endpoint).
