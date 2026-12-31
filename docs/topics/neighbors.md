# Neighbors

Neighbors: hover a shape, on the canvas or by its row in the table of contents, and everything a light's step leads to from it is outlined in a color that says
how: downstream on a plain hover, upstream with ⌥ (what points to it), its mentions both ways with ⌃⌥, each shape fading with its hop and its share,
and the rest of the board dimmed once the pointer rests, the reach coming in a hop at a time (the hover is the whole reach, [The hover](#the-hover) below);
hover one row of a shape whose rows stand alone (an API's endpoint) and only its own chain lights, row to row.
X keeps what's lit lit while the pointer goes elsewhere, and a pill at the view's edge leads back to it ([The pin](#the-pin)).
Hold ⌘ and what's beside the selected shape has a number, 1 to 9, whose digit goes there ([The numbers](#the-numbers)).
Select one, and its panel's Connections tab lists what's one step away by the same ways, then what it's inside and what it holds; the lights (a title, a color,
the keys that show it and a query), the keys held, the subject, asking and asking again, where what's matched is drawn,
the core's tinted outlines and the minimap's fills it hands, and the lists (folding, searching, their rows).

Related: [detail panel](detail-panel.md), [table of contents](table-of-contents.md), [fuzzy matching](fuzzy-matching.md), [publishing](publishing.md),
[queries](queries.md), [topology](topology.md), [selection](selection.md), [table of contents](table-of-contents.md), [drawing](drawing.md),
[editor](editor.md), [mentions](mentions.md), [connections](connections.md), [references](references.md), [jump to](jump-to.md), [moving](moving.md),
[benchmarks](benchmarks.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Neighbors](../plugin-system.md#neighbors), [Outlines](../plugin-system.md#outlines),
[The table of contents](../plugin-system.md#the-table-of-contents).

## Architecture

- Neighbors (platform, an engine: what an edge's owner shows its edges on; plugin id `neighbors`) is on Canvas, Chrome, DetailPanel, FuzzyMatching, Geometry,
  Keyboard, Palette, Queries, Selection, TableOfContents and Topology, and knows no kind, edge type or concern.
  It shows a shape's edges three ways, from the same lights: outlined on the canvas for the shape hovered (`NeighborsPlugin`, The hover, below)
  or pinned (`NeighborPinPlugin`, a plugin value of its own: The pin, below),
  numbered there for the shape selected while ⌘ is held (`HopState`, The numbers, below),
  and listed in the panel for the shape selected (`NeighborDetailsPlugin`, a plugin value of its own: The lists, below).
  `NeighborsPlugin()` (with `NeighborLight`, its point `NeighborLights`, `registrar.neighborLight(_:color:keys:direction:query:between:caption:hops:)`,
  `registry.neighborLights`) registers a service, `ReachState` (`editor.reach`, a `@MainActor` class and an `EditorService` in an extension,
  made with the registry's lights and its settings, `ReachState(editor:lights:settings:)`), which follows the hover,
  asks the engine and hands the core its outlines, a second, `HopState` (`editor.hops`), with its overlay and its nine keys,
  and one `registrar.outlines` for both: the numbers' in the hover's place while they show, but the reach's while it is held (a pin's),
  between `query-commands` and `neighbor-pin`, then the lights' three (`arrow-lights`, `mention-lights` and `type-lights`,
  each `neighbor light · neighbor light` and its key hint, and the first two the key that pins what theirs shows),
  since it comes right after the query plugins in the shipped list.
  The report's line is `neighbors service ReachState · service HopState · outlines · overlay HopOverlay`, its nine shortcuts and its key hint.
  Its keys are Keyboard's to register, so a list with it needs `KeyboardPlugin()`.
  It contributes to no other point whose owner a list might lack (the pin does, to Selection's buttons, which is why it is a plugin value of its own),
  so a list without Queries, Topology or Selection isn't refused:
  it lights nothing (no engine or no Topology, nothing is asked; no Selection, nothing is hovered; no light, nothing to ask).
- **The point** (`NeighborLights`, an `ExtensionPoint` in an extension, owner `neighbors`, its `summary` "neighbor light"):
  a plugin that owns a kind of edge gives a light with `registrar.neighborLight(_:color:keys:query:between:caption:hops:)`,
  in a plugin value of its own (a face),
  after Neighbors and the plugin that declares the edges, so a list without Neighbors leaves it out and one with the face and no Neighbors is refused
  (`ownerNotInstalled`).
  The registry keeps them in plugin order, and a plugin's in the order it gives them (`registry.neighborLights`).
  Shipped: Arrows' `ArrowLightsPlugin` (id `arrow-lights`, `Sources/Arrows/ArrowLights.swift`: points to,
  points to it) then Mentions' `MentionLightsPlugin` (id `mention-lights`, `Sources/Mentions/MentionLights.swift`: mentions, mentioned by),
  and then Types' `TypeLightsPlugin` (id `type-lights`, `Sources/Types/Engines/TypeLights.swift`: instances, subtypes), so Arrows,
  Mentions and Types import Neighbors, and nothing writes a light for them: the list of what ships names the four plugins, in that order,
  and then the tab's (`NeighborDetailsPlugin`, below).
- **A light** (`NeighborLight`, `Sendable`): a `title` (what the panel heads its list with), a `color: NSColor`,
  `keys: Modifiers` (the keys held while hovering that show it, `[]` by default: a plain hover; the panel lists every light whatever is held),
  and three closures.
  `query: @Sendable (String) -> String` is given the selector that names what it is asked of (`:scope` for the shape or the row hovered,
  and for each the reach steps from; `#` and its id for the one the panel lists) and returns the query that finds the shapes at the other end:
  outlined in the color, and listed.
  An edge word anchored at the selector alone (`:edge-from(X, …)`) reads a row's own edges and those of its shape as a whole, so a light says nothing of rows.
  `between`, optional, finds what runs between the shape and those (the arrows): outlined with them, never listed.
  `caption`, optional and `@MainActor`, is a line under a listed shape's name, from the editor, the shape the list is of and the listed one,
  asked of the rows in view as each is drawn.
  `lit(_:)` is what a hover asks: the query, then `, ` and `between`'s, one query a light.
  `hops`, optional, is the query for what ⌘ numbers, in the light's color; a light with none numbers nothing.
  Arrows' two have it and it is their arrows alone, with no `stands-for`: a pill is not numbered for what it stands for,
  which ⌘↓ goes to ([references](references.md)); mentions' and types' have none.
  Arrows' two follow `page-link` as they do an arrow (a skill's page to the files and notes its words name, [prompts](prompts.md)).
  A third light of Arrows', unlisted (`NeighborLight.isListed` false), has no keys and Pointed To By's color: `:edge-to(X, page-link)`,
  so a plain hover of a file or a note also lights what links to it.
  No list and no told light takes an unlisted one.
  `registry.neighborLights` has unlisted ones after the rest; what counts the shipped lights filters by `isListed`.
  **A line that is no shape** (a skill's arrows) takes its light by asking: `editor.lineTint(from:at:to:at:)` (`LineTint.swift`),
  with the rows its two ends are in.
  It's lit where an end is a hop past the other along a light's `direction`, by what the reach, the pin, the told light
  or ⌘'s numbers show, in the color of the farther end's step; where rows were come in at, only those are on the way.
  A line that is in several rows at once (a section, and the line in it) has all that they divided among them, no stronger than its hop is.
  It is worked out once for each thing shown, and only when asked.
  The shipped six, by their keys a plain hover what a shape points to, ⌥ what points to it (and what is of a type, whose `is-a` edges run to it),
  ⌃⌥ its mentions both ways: Points To (green, `ArrowStyle.pointsToLight`, no keys: `:edge-from(X, arrow|stands-for), :end-of(X, arrow)`,
  between `:starts-at(X, arrow)`), Pointed To By (purple, `ArrowStyle.pointedToByLight`, ⌥:
  `:edge-to(X, arrow), :edge-to(X, stands-for):as-drawn(:edge-from(*, arrow), :not(:edge-to(*, arrow))), :start-of(X, arrow)`,
  between `:ends-at(X, arrow)`), Mentions (teal, `MentionStyle.mentionsLight`, ⌃⌥: `:edge-from(X, mention)`), Mentioned By (lavender,
  `MentionStyle.mentionedByLight`, ⌃⌥: `:edge-to(X, mention)`, its caption the mentioner's text around its mention, `MentionState.quote(of:around:)`),
  Instances (pink, `TypesStyle.instancesLight`, ⌥: `:is-a(X[schema]):not([schema])`, what is of it however far while it is a type,
  never a type (a shape whose schema was taken away lists none, though shapes still name it); a relationship type's are its arrows) and Subtypes (the same pink,
  ⌥: `[schema]:is-a(X[schema])`, the types built on it however far; a shape is one or the other,
  so the two share the color and their lists' titles tell them apart; no reverse light, since a shape's chips and Types tab say what it is),
  their titles in `ArrowStyle`, `MentionStyle` and `TypesStyle`, their queries written from `ArrowEdge.id`, `StandingEdge.id`,
  `MentionEdge.id` and `IsAEdge.id`, never as literals (the audit holds that).
  The colors were chosen together in a design audit, from renders of the lights over both canvases,
  as fixed sRGB values for each appearance (`NeighborLight.color(light:dark:)`, two `0xRRGGBB` values in [Palette](palette.md)'s `NSColor(light:dark:)`),
  never system colors (system pink read as Validation's error red, system purple as the selection's blue, and light-mode green and teal were under 3:1):
  green #07933B light and #2FD359 dark, purple #8C21A4 and #B851FD, teal #0E97B0 and #329AB4, lavender #A76FE2 and #D0B0FE.
  Each is clear of Validation's red and orange and Find's orange, at least 3:1 against the canvas it's drawn over in both appearances, and not the accent;
  two of the four, the purples, are close for some color-vision deficiencies.
  Types' pink, #C2307A light and #F07AB5 dark (4.9:1 and 6.6:1), came after the audit, by the same rules,
  from renders of the hover beside the four and an orange warning ring: gold, the other hue the four leave,
  read as a yellow note's own edge on the dark canvas and sat beside Validation's orange; pink is the nearest of the five to Validation's red.
  The engineering kit's relations (writes, reads, calls: the colors their pills and dots wear, and their lights, which serve rows alone: A row as the subject,
  below) were audited by the same rules as fixed sRGB values for both appearances (K14, EngineeringTests' `relationTests`):
  each reads at 3:1 on both canvases and is clear of Find's orange; the frames' calls blue sat on the accent's own hue,
  so it was turned 16° toward cyan ([engineering](engineering.md)).
  The words are the language's own (`:edge-from(S, types)`: the shapes the anchor has an edge to, `:starts-at(S, types)`: the connections that start at it,
  `:end-of(S, types)` and `:start-of(S, types)`: where a connection the anchor matches ends and starts,
  so an arrow hovered lights the shape it ends at as what it points to and the one it starts at as what points to it; a type takes in those under it).
  **Which references point to what they stand for** is Arrows' to say, in its light, so the hover, its reach at every step and the panel's list say it alike:
  one an arrow comes into (it is on the way from where that arrow starts), whatever starts at it too, and one with no arrows (it only names the shape),
  never one that arrows only leave: those are the shape's own arrows, drawn from there, and lead away from it.
  With that one counted too, hovering a caller with ⌥ lit every card whose board draws the caller as a reference,
  so a caller lit what it calls both ways, as if each called the other.
  It is asked `:as-drawn` ([queries](queries.md)) because where a reference stands for a shape its arrows are the shape's, and it has none of its own;
  and it is a test of the references that stand for the shape, so it costs those references' own arrows and walks no shape.
  The arrows between are matched too, as carriers, so they take their light's color.
  Order matters: a shape's first light shown is its first ring.
  Each owner says its keys beside its lights with `registrar.keyHint(…, while: .pointer)`, once for its keys (the Keyboard Shortcuts window lists a key once):
  Arrows' "⌥ Hover", "Show What Points to It"; Mentions' "⌃⌥ Hover", "Show Mentions"; Types' "⌥ Hover a Type", "Show Its Instances and Subtypes".
- **The lists** (`NeighborList`, `editor.neighborList`, a `@MainActor @Observable` service `NeighborDetailsPlugin` registers;
  `Sources/Neighbors/NeighborList.swift`): what's connected to the shape a panel shows, in lists (`groups`, `NeighborGroup`: a title, a color or none),
  one for each light in the lights' order, each holding its light's `query` (not `between`: the arrows aren't listed),
  then two it gives itself in the language's own words for Topology's one tree: Inside (`:has(#id)`: what the shape is in, outermost first,
  since file order is) and Contains (`#id > *:not(:starts-at(*))`: what's directly in it, a frame's shapes or a subboard's board's in no frame,
  less the connections among them, since no list has what runs between; an arrow bound at one end is no connection, so it's a shape the board holds).
  So it lists what hovering the shape lights at hop 1 (the same lights' queries), less what runs between, and knows no kind, edge type or concern.
  **The subject** is the shape whose lists are on screen: the panel's view says so as it appears and goes (`watch(_:)`, `unwatch(_:)`),
  so nothing is asked while no list shows (another tab, a hidden inspector, a takeover).
  **Asking** (`ask`): one `Task` for the subject, an ask under way cancelled; every folded list counted in one `queries.matches` batch of ids (`admitting`
  leaves the subject out), every open one run for its rows with `queries.run(QueryRequest(text, limit: QueryRequest.every, properties: .none, edges: view))`
  (id, kind, title, board, inside: the engine's names, so Neighbors imports no Titles), all at once in a task group, each in `.resolved` and,
  where `topology.hasStandIns`, `.literal` too, the views' rows merged a shape once, resolved first, as the hover's are,
  and a stand-in the literal view lists for what the resolved view lists already folded into it (`standsForListed`,
  over a Topology snapshot taken as the ask begins: a key's pill is the far table's way, one row "customers", counted once; a pill standing for nothing listed,
  an end that can't be read, keeps its row; U8, W-connect-1; the hover still outlines both, as both are drawn); the subject is never listed.
  A request the engine refuses (a note asked what it holds: `cannot_contain`) is an empty list.
  The answer lands whole (`listing`, a `NeighborListing`: the subject, each list's `count` and `rows`, nil for a folded one, and a `stamp`);
  until it does the shape before's stays and the view shows nothing of it (`hasLanded`).
  No list is cut: an open one has every row, however many (99,999 for the hub of a board of 100,000); the rows are made,
  joined and compared with the lists shown (`readsAsShown`) off the main actor (`@concurrent`), which only the engine's own turns and the landing take,
  so a list of 100,000 costs the main actor what a list of ten does; a folded list is counted without asking for an id (with one view, the answer's own count).
  **Asking again**: `documentDidChange` re-arms one wait of `NeighborStyle.settle` (100 ms,
  on `editor.scheduler`) for any commit that did more than move shapes (a name, an edge, a container joined or left: a resize's every event is a commit,
  so they're one ask), and `topology.follow` asks at once for a change no commit made (a provide).
  A drag costs a look at its change set.
  An answer that reads as the one shown shows nothing (`land`: a shape watched again), unless a change to the file asked for it (`followsChange`):
  then the stamp moves, the names kept are let go of and every row is drawn again, since what a row is called and what its caption quotes are read as it's
  drawn, from shapes the commit may have changed (an untitled note's words, a name its text mentions).
  `boardDidChange` is overridden with nothing (a row says which board it's on as it's drawn).
  A row's place is `NeighborLine.place`, steps (`PlaceStep`s: the containers it is inside, a subboard's name a board,
  the board's name leading for a row on another board in none), which `DetailShapeRow` folds in the room the row has (`PlaceFold`, as every address is:
  the first, "…", the nearest whole, boards semibold); `detail` is the same as plain text, and what VoiceOver hears whole.
  **Folding** (`isFolded`, `setFolded`): by a list's place in `groups`, kept while the editor lives, for every shape; a folded list is only counted,
  and unfolding one whose rows weren't read asks.
  **Searching** (`search`, `setSearch`): typed text keeps, in every list, folded or not (their rows are asked for), the rows whose names it matches,
  ranked as every list ranks what's typed (`FuzzyMatcher.matches`, the best first, ties in the list's order);
  of several words (`PathMatcher`'s pieces) also the rows whose containers the words before the last name,
  as the `@` picker and Jump To match a path ([mentions](mentions.md)): the row's `inside` and its name are the path (`matcher.match(path:placingAtLeast: 1)`,
  an untitled container matched by what the engine calls it), in three bands, the rows whose name has the whole text from a substring up first,
  then those found by their path, then the loose name matches, each by score and then the list's order; a new subject clears it.
  `shown(in:)` is a list as shown (count and rows: all it has, none while folded, or the matches); `total` is of all, searched or not;
  `line(for:in:)` is a row as drawn (`NeighborLine`: the kind's symbol, in the tint the shape has, `editor.tint(of:)`, its own color where it has one,
  else its kind's, read as the row is drawn; the file's colors changing bumps the listing's `stamp`, which draws every row again; its name;
  where it is (`place(of:isElsewhere:)`): its path, the containers it is inside, outermost first, joined by " › " as every path says them (the row's `inside`,
  as the engine named them: a shape's identity is its path, so two called alike are told apart),
  less those the board shown is inside and the subject is when the row is inside them (`topology.ancestors(of:)` of the row,
  compared by id with the chain of each: so what a subboard or a frame holds, and what is directly on the board shown, say nothing); else,
  for a shape in no container left but on another board, that board's name (read from the row's `inside` at its board's owner's depth,
  the root `editor.rootName` else "Board"); and its light's caption; spoken as it draws: the name, where it is, the caption),
  reading the file without observing it (`withoutObservingDocument`), so a row is drawn again as an answer lands and never on every commit.
  **A row's name** is its title, as the engine names it; for a shape with none, what the table of contents calls it (`ContentsState.name(of:)`:
  an untitled note's text on one line, "Empty Note", a pill by what it stands for), read once for an answer (`names`) as the row is drawn,
  and for every row by a search's first keystroke; else, with no table of contents, its kind's name.
  `go(to:)` is `editor.goTo` on the scheduler's next turn (its board first, one step back); `hover(_:)` and `endHover(_:)` set `editor.hovered`,
  or `hoveredElsewhere` for a shape the canvas doesn't show, and let go only of the hover the row set, as the table of contents' rows do:
  so the pointer on a row lights that shape's own neighbors.
  Debug builds count `asked`, `shown` and `linesDrawn`.
  **Costs** (release, `./build.sh bench`): the main actor's time from a shape's lists being asked for to their landing is some 0.4 ms with 1,000 neighbors and
  1.3 with 10,000 (0.2 with ten, whatever the board; folded, 0.2 and 0.7), the engine's answers off it some 3 and 47 ms (every row is made, none cut);
  with 99,999 neighbors the same 1.5 ms (folded, 0.6), the engine's answers off the main actor some 0.8 s; a keystroke searching 10,000 rows some 7 ms,
  and the first, which reads every untitled row's name, some 45 ms once, and over 99,999 rows some 100 ms and, the first, some 1.2 s,
  all on the main actor ([benchmarks](benchmarks.md)).
- **The tab** (`NeighborDetailsPlugin`, id `neighbor-details`, `Sources/Neighbors/NeighborDetails.swift`):
  a plugin value of its own after Neighbors and `DetailPanelPlugin` (last of Neighbors' four lines in the shipped list),
  so a list without the panel leaves it out and keeps the lights, and one with it and no panel is refused (`ownerNotInstalled`);
  it needs no light and no `NeighborsPlugin` (its lists are then Inside and Contains).
  It registers the service and one headerless section on every shape (`forEveryShape { $0.details { … } }`,
  `enabledWhileReadOnly`) in `NeighborsTab` ("Connections", which says no order: it goes where it first appears,
  after a kind's own tabs and the feature tabs of the plugins before it, before Style, which is last, and a type's Schema, which is after it), always there:
  a tab that came with its lists would come a turn late, so with nothing connected it says "No Connections" once the answer is in.
  It replaced Mentions' Mentioned In and Publishing's Referenced In: a pill that stands for a public shape is among what points to it (arrows' light names
  `stands-for`), but for one that arrows only leave (the light's rule, above), and this is the tab Publishing sends the panel to when Make Private is refused
  ([publishing](publishing.md)).
  The view (`NeighborLists`): a search field once the lists hold `NeighborStyle.searchFrom` (20) shapes in all, more than a panel shows without scrolling,
  or while something's typed (`DetailSearchField`), then, in one `LazyVStack`, each list that has shapes: its head (`DetailGroupHeader`: a disclosure triangle,
  a dot in the light's color, the title, the count), which folds it, and its rows (`DetailShapeRow` in a borderless button,
  a row with a caption 4 points clear of the next, `captionedRowBottom`), made as they scroll into view, so a list of thousands draws the rows in view;
  "No Matches" for a search that finds none.
  The group header and the search field are DetailPanel's ([detail panel](detail-panel.md)).

- **A row as the subject** (a row of a table or an API selected as the panel's subject: [detail panel](detail-panel.md)'s `editor.detailRow`):
  a light says what it's asked about (`NeighborLight.serves`, a `NeighborSubjects`: `.shapes`, the default, `.rows` or `.both`);
  hovering asks only those that serve shapes, of the shape or of the row of it under the pointer (`NeighborsPlugin` makes `ReachState` with the others left
  out), and the lists watch a subject that is a shape or a row (`NeighborList.watch(_: PartAddress)`, `subject` a `PartAddress`;
  `watch(_: ShapeID)` is a shape's).
  A row's lists ask only the lights that serve rows, each given `#S::part(R)` (`NeighborLight.selector(of:)`, the query language's anchor at a row:
  [queries](queries.md)), and not Inside or Contains (they serve shapes); the lists that don't serve the subject are asked nothing and are empty,
  so a shape's panel never shows a row's lists.
  Nothing is left out of a row's answer (a key from one column of a table to another lists its own table).
  `order` is the order the panel shows them: a row's lights that serve rows alone first (its own relations), then those that serve both (what mentions it),
  then the rest; a shape's, `groups`' own.
  A light's `caption` is given the subject's address, so Mentions' quote of a row's mentioner is around that row;
  a row that heads others (a path prefix) has its rows' lists, and a caption is around the first of the header, then its rows,
  that the mentioner mentions (`NeighborList.caption(of:in:for:)`).
  Shipped: Mentions' Mentioned By serves both; the engineering kit's six serve rows alone (`EngineeringLightsPlugin`, id `engineering-lights`,
  after Types' lights in the shipped list so the six shapes' keep their places: Calls It, Calls, Writes and Reads for an endpoint or a class's method,
  Keys To and Keyed By for a column, each in its relation's tint, a key's the link's blue, their queries written from the channels' edge type ids,
  each shape listed with the rows of it the arrows are at under its name, its `caption`: [engineering](engineering.md)); arrows' and Types' serve shapes.
  The tab: `NeighborDetailsPlugin` puts its Connections on the rows of every kind with parts
  (`forShapes(adopting: .parts) { $0.rowDetails(in: NeighborsTab.self, …) }`, DetailPanel's `RowDetails`), the list watching the row.
  NeighborsTests' `rowSubjectTests` (`RowSubjectTests.swift`, rosters and straps bound at rows,
  a light for rows and one for both) hold a row asking only the lights that serve rows, the shape only those that serve shapes, and the row's tab.
  A row that heads others (Selection's `ShapeItem.heads`: an API's path prefix, open or closed, read while the shape is edited too) has nothing of its own,
  so its lists are its rows', each light's query asked for the header and each row it heads at once (a selector list),
  as a bundle's lead speaks for its members (U8, W-evolve-7); CompositionTests' `rowPanelShippedTests` E6 panel 1's lists in E6's order and a row's list walked
  by keys in the app's window, and `neighborsShippedTests` the kit's lights after the six.

- **The list by keys** (P1, P3, P4, P9 of [keyboard navigation](keyboard-navigation.md)): the lists are one `DetailRowList` ([detail panel](detail-panel.md)),
  a stop of Tab, each list's head (`DetailGroupHeader(isRow: true)`, folded with ← → Return Space like a click) and its rows (`NeighborRowView`,
  a `DetailShapeRow`) lines of it, ↑ ↓ Home End walking them.
  The line the keys are on lights its shape as the pointer on its row does (`onHighlight` calls `list.hover` and the line before's `endHover`),
  and the keyboard leaving lets go; Return goes to the shape (`list.go(to:)`).
  The search field's ↓ enters the list and its Escape clears the text first.
  A row reads `NeighborLine.spoken` (name, the board when it isn't the one shown, caption), a head its title, count and "expanded" or "collapsed".
  A row's height is a line, and a caption's more (`DetailRowItem.height(captionLines:)`), so the list sizes itself; only the rows in view are made,
  as before (`linesDrawn`).
  AppKit logs "a reentrant operation in its NSTableView delegate" for the 3,000-row test (the table of contents' list does the same:
  [table of contents](table-of-contents.md)).

## The hover

- **What it is** (the owner's approved doc "Reach on hover", 2026-11): the one hover, with no switch and no user default.
  It lights everything each light's step leads to from the shape, and on from there: downstream on a plain hover, upstream with ⌥,
  mentions' and types' lights the same, each following its own query; Neighbors knows no edge type.
  It goes row to row by Queries' one walk (`LayeredWalk`, [queries](queries.md)), where a kind's rows stand alone: from a row hovered,
  its own arrows and those of its shape as a whole, and on from the row each comes in at; from a shape as a whole, every such row's;
  and an arrow at a row read with its shape (a column's key) only from the shape hovered, and from one come to along another such.
  So one request is followed (the owner: hover an endpoint's row and see only its own chain):
  `POST /refunds` lights the Stripe endpoint it calls and the `refunds` table it writes, and not `orders`,
  which `refunds` keys to and which lights from `refunds` hovered.
  The engine says which rows it came in at, and Neighbors marks them; it names no kind and no key.
  Hop 1 is the one step, what a hover has always lit, shown at once; the rest comes once the pointer rests.
  The hover is `ReachState` (`editor.reach`), the service `NeighborsPlugin` registers.
  The View menu has no item for it, and the panel's lists stay one step (The lists, above).
- **The settings** (`ReachSettings`, `Sources/Neighbors/Reach/ReachSettings.swift`, `@MainActor`): one setting, `reducesMotion`,
  the system's Reduce Motion (`ReachSettings.systemReducesMotion()`, `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`) unless a test gives its own
  (`ReachSettings(reducesMotion:)`).
  `ReachSettings.app` is the app's and `NeighborsPlugin()` reads it; `NeighborsPlugin(reach:)` takes a caller's.
  ShippedTesting's `ShippedPlugins` supplies one for each call (`ShippedPlugins.reach`, a new one each time, the pulse on whatever the system says),
  and every test that builds `NeighborsPlugin` by hand, or the list through `ShippedList.plugins(supplying:)`,
  passes one of its own (`NeighborsPlugin(reach: ReachSettings(reducesMotion: { false }))`), since `NeighborsPlugin()`'s editors read the app's.
- **The keys** (the user's ask, 2026-10-25: "when you _just_ hover, you should just see things the shape points _to_. when you press option and hover you should
  see things pointing _at it_. ctrl + option should show mentions"): the lights shown are those whose `keys` are exactly the held keys (`editor.modifiersHeld`,
  the core's, [editor](editor.md)) of the keys some light names (`choosing`, the union of the lights' keys, made once: ⌃ and ⌥ as shipped),
  so ⇧ (a click that adds to the selection) and ⌘ change nothing, ⌃ alone shows no light, and a list whose lights name no key shows them all whatever is held.
  The keys are read in the same tracking as the subject (`watch()` returns both; `keys` is the last look's);
  a look with the same subject and other keys restarts the reach (`restart()`: the dim's rest and the pulse begin again,
  and what has landed is worked out again for the keys: `compose()`), asking nothing, and keys changing with nothing hovered ask nothing.
  Every light is still asked once a hover whatever is held (a key's switch is at once, and the hover costs what it did),
  and the upkeep follows every light's matches, shown or not (the `matched` of both answers).
  `editor.modifiersHeld` hears the keys wherever the keyboard is in the window (the canvas's `flagsChanged`, CanvasView's window monitor,
  `modifiersChangedInWindow`, and every pointer event's), so ⌥ works over a table of contents' row and with a panel's field focused,
  and a key let go is let go at once.
- **The subject**: nothing while `editor.isHoverHeld` is set (a formula being written: its light is the only one),
  nor while the pointer is on a part of a shape something else answers to (`editor.hoveredSpot`, Selection's: a worked-out value lights what it came from,
  and the reach gives way), else `editor.hovered`, else `editor.hoveredElsewhere` (Selection's:
  the shape the pointer is on where a plugin shows a shape the canvas doesn't, which the table of contents' row of a board nested under its owner's sets;
  [selection](selection.md), [table of contents](table-of-contents.md)); and where the pointer is on a row of the shape that stands alone (`editor.hoveredRow`,
  Selection's, which says when it is on none: off the rows, on a column, on a prefix or an API's server line, zoomed out to skeletons), that row.
  So the subject is a `PartAddress`, and going from row to row in one shape is going from subject to subject: the next row's hop 1 at once,
  its rest and its pulse after 150 ms, the dim staying.
  Something typed lets go of it, as the pointer leaving would, and there is none where the pointer rests until it moves (`typedUnder`), as the system hides
  the pointer itself while a person types: else a card written in dims, and what it's joined to is ringed, under a pointer nobody sees.
  What was typed is a commit made while `editor.isTyping`, with no session, that is no agent's, no undo's and none the app made by itself,
  so what a command makes and opens to be written in lets go at once, before a letter;
  the move is heard through `editor.observedPointerOverCanvas` (Selection's), read only while one is waited for, or off the canvas is another row.
  A pin, a light an agent told and the numbers stay as they are.
  Where the pointer is on what is drawn for several shapes (a line for twelve arrows, seen from afar), they are the subject together,
  named by the first (`editor.hoveredShapes`): what is lit is what any of them joins, none of them is lit itself, and the dim keeps them all at 1.
  So are a container and all it holds where it is seen as them (`editor.shapesSeen(as:)`: a frame from afar, whose cards' arrows end at its border),
  asked as the pointer comes to it, not as the camera moves; close up the container is its own subject, as any shape is.
  NeighborsTests' `mergedHoverTests` hold it.
  All are read in one `withObservationTracking` (so a change of either tells it, not only the one that's used now),
  re-armed by every look (the tracking fires once): its `onChange`, told as the property is about to change (`willSet`),
  only schedules a look on `editor.scheduler` at zero delay (`hoverWillChange`, one at a time: `turn`), never reading or asking inside it.
  `look()` reads the subject and arms the next.
  A new subject begins (`begin`): its hop 1 is asked for at once, and the rest after the rest (`ReachStyle.rest`, 150 ms).
  No subject lets go after `ReachStyle.release` (150 ms: `stop()`), and the shape left, hovered again meanwhile, keeps what it showed;
  a change that would ask about it meanwhile is asked only then (`changedWhileLeaving`), so an arrow drawn by keys from under a pointer that is let go of never
  flashes.
  `subject` is public (the shape hovered, or the row of it, as the last look found it); `showing` is what the reach shown is of,
  the subject or the one left while the release waits.
  `isAsking` is whether an answer is on its way or a look is due, and `landed()` (async) waits until none is (a benchmark's wait,
  which leaves the main thread idle, never polling).
  Debug builds count `asked`, `requested` (the one-hop queries the asks batched), `reachRequested` (the reach requests), `landed`,
  `landedOnMain` (none should be) and `composed` (the times what shows was worked out into new outlines).
- **Asking** (`ReachState.ask(about:)`): a new subject asks twice at once, two tasks: the lights' one hop (`light.lit(":scope")` bound to the subject,
  `QueryMatchRequest(text, steppingFrom:)`, so it reads the edges a walk follows from there and says the rows they come in at; in one `queries.matches` batch,
  in `.resolved` and, where `topology.hasStandIns`, `.literal`, each shape once, the first view's first),
  which shows as hop 1 as soon as it lands (the walk costs some 9 µs a shape off the main actor, 180 ms for a reach of 20,000, so hop 1 can't wait for it);
  and each light's reach (`queries.reaches`, one `QueryReachRequest` a light from the subject, or,
  where the subject is several shapes hovered as one, or the line drawn for several connections (a closed prefix's calls), from each of them at once
  (`starts(of:)`, by `editor.shapesDrawnByOthers`; the one hop asks each too): `light.query(":scope")`, `light.between?(":scope")`, `.resolved`,
  `strength: ReachStyle.strength` so a pill or an arrow that leads to several shapes is at the strongest of them,
  the engine reading both views and adding a pill the reach goes into at what it stands for), which the rest and the pulse show (its hop 1 the same shapes).
  A new subject or another board cancels both.
  A layout said to have changed for a shape or a connection it found (`shapesDidChangeLayout`: a prefix opened or closed,
  so a line is drawn for other connections) asks again as a commit does.
  A pill hovered: the reach's first step is taken in the literal view too (the engine does it for a start that is a stand-in: [queries](queries.md)),
  so its own arrows' far ends are hop 1 in the reach as in the one hop, and the walk goes on from them.
  A reach that fails (too slow, a refusal) shows the one hop in its place and no pulse when every light's failed,
  and a failed light's one hop beside the others' reach otherwise (`oneHopFound`); the reach waits for the one hop's answer to have it.
- **The landing** (`ReachLanding`, `Sources/Neighbors/Reach/ReachLanding.swift`, pure `Sendable` values):
  each answer is made into `ReachFound`s (a reach's shapes, then its carriers at their far ends' hops and shares, its spared with their fade and tier;
  a one-hop answer's all hop 1, share 1) and landed off the main actor (`@concurrent`) from `editor.file` and `editor.board` as the answer came:
  each match drawn as itself on the board shown, or, a connection drawn as part of another (a closed prefix's, one line with a count),
  as the line drawn for them all (`editor.shapesDrawnByOthers`, read with the file: [selection](selection.md)), lit or spared,
  else the card that holds it (`file.shape(on:holding:)`, a walk a board), at the nearest hop and strongest strength of what it holds, none on a board above;
  the subject and its card never lit; the rows come in at (`ReachFound.parts`), each at its own hop and strength,
  only on the board shown (a shape on another board has its card lit and no row marked), never the row hovered nor any row of a shape hovered as a whole,
  and once, by the first light shown that came in there (`Group.parts`: a row has no ring); for each set of keys some light has,
  the lights shown together in light order, a shape's ring how many of them it was in before, its rings in groups by tier (hop 1, 2, 3, and 4 and on),
  ring step and ring, and the dim's focus for each step of the pulse (`focus[0...3]`: the subject as drawn at 1, each shape of the tiers shown at its fade,
  the spared).
  The main actor swaps the landing in and builds the outlines from its groups (a `TintedOutlines` a group,
  its color and width from its step) and the focus (`Dimming(focus:)`, a dictionary handed over as it is), so a pulse step picks groups and costs O(groups),
  never O(lit).
  Neither task holds the state across an `await` (each takes it again, `self?`, as it resumes, and reads the file and the board as values before it lands),
  so a window closed while an answer is on its way lets the editor and its services go and what resumes lands nothing.
  Debug builds count `landed` and `landedOnMain` (a landing made on the main thread: none).
- **Asking again**: a change to the edges (`topology.follow`) that touches the shape shown or a shape either answer matched,
  and a commit that names the shape other than by moving it, adds a shape, names a shape matched or drawn as a card other than by moving it,
  reaches another board or replaces the document, ask again once commits have stopped for 100 ms (`ReachStyle.settle`, re-armed by each:
  one ask for a run of them, as the panel's lists wait), keeping the pulse at its step (a reach settled stays settled).
  An edge change of any kind while an ask is out asks again once both answers have landed (`changedWhileAsking`),
  so an answer older than the edges doesn't stay, though nothing it touched was matched.
  A drag's moves ask nothing.
  A change lists the ends of the edges it changed, never the arrow that carries one, so an arrow hovered is asked about again by its ends:
  the end it's re-aimed away from, or the pill a provide re-points at its end.
  `boardDidChange` lets go of everything (`subject = nil`, `stop()`), keeping nothing per board, but for what the reach is held on, asked again there (The pin).
- **What shows** (`compose()`): from what landed for the shape: its reach once it has rested, at the pulse's step, else its hop 1, whichever answer landed.
  The dim is drawn while the board dims, and only when something is lit (a shape that reaches nothing leaves the board as it is).
  What each answer draws is worked out when it lands, off the main actor (the landing above),
  so `compose()` only picks groups and works out the same outlines once (`Composed`: the landing, the keys, the step and the dim); it runs for a landing,
  a pulse step, the rest and a change of keys, never per frame, and a drag's events work out nothing (a session's outlines are empty).
- **What the core gets** (`outlines`, internal): empty while `editor.session != nil` (a drag; what was lit shows again when it ends,
  and an answer that lands meanwhile is kept), else `shown`, the `Outlines(tinted:dim:)` made by `compose()` (`Outlines()` when nothing is lit),
  handed over as it is: a frame costs a copy of four array references and nothing is allocated,
  and the core strokes only what's in view ([drawing](drawing.md)); the core's tinted groups are under every other outline,
  so a selected or hovered shape's line shows over its tint, ring 0 where the selection's line stands (a line 2 wide,
  4 off a closed shape) and each ring after it a line (2) and a gap (2) further out, so a ring's center is 4, 8, 12 off: whole pixels at 1× and 2×.
  The rows come in at are groups of their own beside the rings' (`TintedOutlines.parts`, [drawing](drawing.md)), a tier's arriving with its shapes.
  The core does the rest of how it looks, for any group, knowing no light: a shape that's selected too has its tint one ring further out,
  clear of the selection's line, which would cover most of ring 0 (a note both lit and selected shows its green at 8); an arrow lit is covered,
  its outline as wide as its line is on screen and a point more (an arrow says its width, `StrokedShape`) rather than a stripe along it,
  so a lit arrow is its light's color, heads and all; and the hovered shape, whose faint outline Selection draws, reads above the lights: 85%, not 60%,
  while any is drawn.
  Validation's ring stands outside the lit rings (`OverlayContext.tintedOutset(of:)`), so a warned neighbor's ring isn't drawn over its tint.
  The canvas is asked to draw (`editor.setNeedsDisplay()`) only when a new `shown` differs from the old (`Outlines` and `TintedOutlines` are `Equatable`):
  an answer that lights nothing, after one that lit nothing, draws nothing.
  The minimap fills the same shapes in the same colors, so shapes off screen show there: a shape in several lights shows each, one inset inside the other,
  and while any is lit the rest of the picture dims and the lit fills are over the viewport's veil ([drawing](drawing.md)).
  Neighbors never outlines a shape faintly itself: `faintShapes` are Selection's alone (the hover, and the shape that holds the one hovered elsewhere).
- **Strength** (`ReachStyle`, `Sources/Neighbors/Reach/ReachStyle.swift`: every number of the look and the timing): 1 at hop 1; past it 0.6^(hop−1) × min(1,
  share), the share being the engine's (what reaches a shape splits among the shapes it reaches next, and adds up where paths meet: [queries](queries.md)).
  From a row it is 0.6^(hop−1) alone (`ReachStyle.counted`): a request doesn't divide among what each step of it does,
  and a service's method that calls a gateway, writes two tables and enqueues a job left each of them at 15%, the path hardest to see where it was asked about;
  a shape as a whole keeps its share, so a hub's reach thins out as it spreads.
  A ring is drawn at its strength in steps of 1/40 (`ringStep`), 1 + 2.5 × strength view points wide (`TintedOutlines.width`, [drawing](drawing.md)),
  in its light's color mixed toward the canvas (`Swatch.canvas`, each appearance's) by the step's strength, opaque,
  so an arrow's line doesn't show through its cover (`ReachStyle.color`, made once a light and step: `colors`); none under 4%, whose shape sinks into the dim.
  A row's mark is its light's color translucent instead (`ReachStyle.rowColor`), from half opaque at no strength (`rowFaintest`) to whole at 1:
  it lies on its shape's paper, light on the dark canvas too, where a color mixed toward the canvas stood out the more the fainter it was,
  and as faint as its ring it was lost on a shape the dim had faded, though a path is followed by its rows (from renders in both appearances).
  The dim keeps each lit shape at 1 for hop 1, else the nearest of 0.65, 0.35 and 0.12 (`fade`: people tell three or four ordered steps apart,
  and each step the core draws is a transparency layer, some 3.5 ms a frame offscreen).
- **The arrows.**
  One the reach travels (from a hop to the next: the answer's `carriers`) is lit at the strength of the shape it reaches; one between two shapes of the reach,
  or one and the shape hovered, that it didn't travel (`spared`: a cycle's, two at one hop) is kept by the dim, untinted,
  at its weaker end's strength (the start's 1) and never above the second step (`ReachStyle.sparedMost`, 0.35: it isn't the reach's path,
  and at full strength on a dense board such arrows read as patches of noise beside the lit ones), arriving with its later end; every other arrow dims.
  **The shapes an arrow joins never fade while the arrow is pointed at** (`ReachState.joined(by:)`, `ReachLanding.joinedDrawn`):
  the dim keeps both ends at 1, whichever one the keys light, and all that a container of them holds on the board shown (a frame's shapes, a skill's pages),
  as they're drawn (a reference's pill, or the card holding an end on another board).
  What lights, and in which color, is the lights' to say as before: without this the other end faded while you decided whether to delete the arrow.
  A cycle never lights the shape hovered, though another row of it that the reach of one of its rows comes back in at is marked;
  an arrow between two rows of a shape hovered as a whole is one the reach didn't travel (`spared`).
- **The timing** (all on `editor.scheduler`): the subject and the keys are watched as above.
  A new shape shows its hop 1 at once, with no dim; once the pointer has rested on it 150 ms (`ReachStyle.rest`) the board dims (`dims`;
  a shape that lights nothing leaves the board as it is: there is nothing to pick out) and, once its reach has landed, the pulse begins:
  each 80 ms (`pulseStep`) a tier arrives at its own strength, so a shape only ever brightens as the reach comes in (a tier drawn at full for its step and at
  its own from the next read as a flicker before it settled: the owner, 2026-11-16), hops 4 and on together at 240 ms, settled as they arrive (`pulseStep` 3,
  `ReachStyle.settledStep`); with `ReachStyle.pulses` off or `reducesMotion`, settled at once.
  The dim stays as the pointer goes from shape to shape (each showing its hop 1 until it rests: the pulse waits for the rest, so a sweep never pulses).
  Other keys on the same shape (⌥ held or let go) show the other pole's hop 1 at once and its pulse after a new rest, asking nothing (every light was asked).
  With nothing hovered the dim and the lights stay 150 ms (`release`), then go (`stop()`); the shape left, hovered again meanwhile,
  keeps what it showed and asks nothing.
  A drag hides everything (`outlines` is empty while `editor.session` is set, and the core hides a dim then), and what was shown comes back with the drag's end;
  held, it stays through one (The pin).
  While the camera moves (a pan, a pinch, a slide, an animation) the core leaves the dim out and draws the board as the hover alone does,
  the rings and every other outline as ever, and draws it again 150 ms after the camera last changed (`Style.dimCameraRest`, the core's, [drawing](drawing.md)):
  ReachState keeps offering its dim the whole while and knows nothing of the camera; the dim's transparency layers had a pan on a reach under 60 frames a second
  on screen (about 41 around a card with ⌥ held).
  Another board lets go of everything but a pin.
- **What it costs.**
  The main actor's part of a hover is reading the subject, building the two batches and swapping each landing in;
  the engine's batches and the landing run off it; a pulse step is O(groups), a few hundred at most.
  The engine's walk is some 5 to 9 µs a shape, or a row, with between (Queries').
  The dim's frame cost grows with the populated strength steps (three and full), some 3.5 ms a layer offscreen, not with what's lit ([drawing](drawing.md)).
  `ReachBenchmarks.swift` holds the hover, the walk, the landing, a pulse step and the frame ([benchmarks](benchmarks.md)); a fan-out, all hop 1,
  lands at some 0.1 µs a lit shape on the main actor, which the chain's 200,000 lit (1.2 ms) does not.
- **An answer's light is its own.**
  While the pointer is on a part of a shape that another plugin answers to (`editor.hoveredSpot`:
  a worked-out value) the subject is none and this module's light is dark; what was shown goes 50 ms later than it would have (`ReachStyle.handOver`,
  over `release`), so the light that comes as the rest ends (FormulaFaces', 150 ms too) finds the board dimmed and takes its dim from there (`editor.boardDim`);
  one that takes longer than that to be worked out comes from a whole board.
  While that light holds, the rest of its shape is a part too (`LitShape`), so nothing is asked or lit here until the pointer is on another shape,
  whose hop 1 shows at once and whose dim comes after its rest, as the answer's light, let go after 150 ms, begins to fade.

## The pin

- **What it is** (the owner's ask, 2026-12: something lights up the minimap, "and I'd like to go see what else is being activated, but I can't because when I
  navigate, I move my mouse away"; "it should be subtle. It should probably be keyboard first").
  X while something is lit keeps it lit, so the pointer is free; X again, or Escape, lets go.
  The owner tried it as a mock first and approved that; the ring, the pill and the keys are the mock's.
  It lives in `Sources/Neighbors/Pin`: `PinState` (`editor.pin`: what X does, Escape, the way back), `PinOverlay`, `PinStyle`, and `Pins.swift`,
  the plugin (`NeighborPinPlugin`, id `neighbor-pin`) with its two commands; the lights themselves stay `ReachState`'s.
- **One reach, held.**
  A pin is the reach held on a subject and its keys (`ReachState.Held`, `hold(_:)`, `letGo()`): the held subject stands where the hovered one would,
  so what shows, asking again and the pulse are the hover's own code, and `held` is the only record of what's pinned (`editor.pin?.pinned` reads it).
  Pinning what's shown asks nothing.
  What's hovered meanwhile is only outlined faintly, as Selection does; it asks nothing.
- **What X pins** (`pinnable(with:)`).
  What's lit: the shape hovered, the row, or several hovered as one, also in the 150 ms its lights stay after the pointer leaves.
  Where that is known to lead nowhere, or nothing is hovered, the selection: a row that stands alone selected as an item, else the shapes selected, as one.
  So with no mouse: Tab, X, then ⌘ and digits with the lights staying (The numbers' badges come over them, and their outlines give way).
  While nothing can be pinned the key goes on.
- **The keys.**
  X pins a plain hover's lights.
  A light's keys with X pin that light's: ⌥X what points to it, ⌃⌥X mentions, each registered once by the plugin that says those keys' hint
  (`registrar.pinsLights(with:_:)`: `ArrowLightsPlugin`, `MentionLightsPlugin`), so this module names no light.
  With a pin, X alone or the pin's own keys let go, and other keys turn the pin to theirs, unless they'd show nothing:
  pressed before an answer says so, the pin goes back to the keys it was turned from (`turnedFrom`).
  Keys held with no X show their lights on what's pinned for as long as they're held, but not with ⌘ too (⌥⌘ and an arrow is Selection's).
  The commands are `.pinConnections` (View › Pin Connections, titled Unpin Connections while there is one)
  and `.goToPinned` (Go › Go to Pinned Shape, ⇧X).
- **A pin always lights something.**
  `ReachLanding.found` is the keys whose lights found anything on any board, and `finds(_:)` reads it, nil until an answer says.
  A pin found to light nothing (pinned before its answer, its last arrow deleted, its row gone) is let go of,
  since nothing hovered lights while there is one and it would look like hovering had stopped working.
  Lit on another board alone it stays, with nothing dimmed here.
  Its shape deleted, it goes (`documentDidSettle`), and an undo doesn't bring it back; it is in no file and no step.
  One of several pinned as one deleted, the rest stay pinned.
- **What it stays through.**
  Presses, marquees, pans, the Hand, other tools, zooms.
  While a drag changes the board (a commit with a session under way, `changing`) or a shape is edited only the dim waits,
  so what's dragged, what it's dropped on and what's typed in are seen as they are.
  A formula being written (`editor.isHoverHeld`) is the only light, and hides it.
- **Another board.**
  `boardDidChange` keeps the held subject and drops every answer; it is asked for once every service has settled (`boardDidSettle`)
  and comes in whole, at rest and dimmed, with no pulse: the person asked nothing new.
- **By reference** (the owner, 2026-12-26: "when you leave the board you're on, nothing stays highlighted",
  where a pin's point is to "explore everywhere, and also see by reference what lights up everywhere").
  A board of a codebase shows what is on other boards as pills: with one file of the owner's board pinned, 62 of its 68 boards showed nothing,
  and 54 of those had a pill for it or for what it lights.
  So on every board but the one it was pinned on, a pill for the shape pinned is ringed as the shape is (`ReachLanding.subjectPills`),
  and a pill for a shape lit is lit as that shape is, in its light's color, at its hop and strength, on the minimap too, the rest dimmed.
  The landing reads what stands for what from a snapshot of Topology (`land(…, standIns:)`, given only while held from another board:
  `isHeldFromElsewhere`), off the main actor, as the rest of it; a hover's landing is what it was.
  One pinned from its row in a list, on a board that isn't its own, is asked about again as it is held, and as it is let go of (`hold`, `letGo`):
  the hover's landing has no pills, and a hover is to have none.
  Of a frame pinned as it is seen from afar only its own pills are ringed; those for the shapes in it are neither ringed nor dimmed (`seenPills`).
  A board with nothing but a pill for the shape pinned dims round that; one with nothing of it at all isn't dimmed.
  Not so on the board it was pinned on, which looks as the hover did: there every pill of a reached shape read as noise (the reach's spike, 2026-11).
  Nor for a shape that is on the board shown, which is lit itself, its pills beside it only where the reach goes into them;
  nor is a card lit for a pill on the board it holds, or nearly every card would be.
  A pill for a row (`TopologySnapshot.directPart(of:)`) goes by the row: the row pinned, a row the reach came in at, or any of a shape pinned or come to whole.
  One that draws its shape's rows (a mirror) has the row pinned, and those come in at, marked in it, as the shape itself has.
  The pills lit are among what a commit is held against (`ReachLanding.cards`), so one deleted, put down or re-pointed asks again.
- **Escape** (`cancelWasPressed`) lets go of the pin before the selection, and after what is nearer: a session, a tool that isn't the default,
  a part with the keyboard, a row selected.
- **The look.**
  What's pinned has a ring in the accent, as wide as the strongest light's (`ReachStyle.pinned`), and its row is marked the same;
  it is the last tinted group, so the minimap has it in the accent among the lights.
  What's hovered meanwhile keeps its light outline, 60%, not the 85% of a shape the lights are of (`Outlines.outlinesSubject`),
  so the two blues are told apart.
  One on a board under the board shown is ringed as its card there, and one on any other board as each pill for it (By reference, above).
- **The way back** (`PinState.mark`).
  Nothing while it's in view.
  With less than 30 points of it in, a pill at the edge it's past: a pin, its name (a row's, `accessibleName`), an arrow the way to it.
  One held on a board below is pointed to where its card is, and one on a board this one isn't over is named with its board, bottom middle, with no arrow.
  While the view glides it isn't drawn, as the numbers' aren't.
  A click on it, a canvas button with help, or ⇧X goes there: selected (a row as an item), in the middle, one step back.
  The click waits a turn, since `editor.goTo` does nothing in the middle of a press.
  Its shape, place and drawing are the numbers' pills' too (`Sources/Neighbors/Edge`: `EdgePill`, `EdgeLayout`, `EdgeStyle`), and theirs keep clear of it.
  `EdgePill` and `EdgeLayout` are public: another plugin's label at the edge is the same one, with a lead it draws itself (`.drawn`), or none
  ([highlights](highlights.md)).
- **VoiceOver** hears "Pinned" and the name once it's known to light something, "Unpinned", or "No Connections".
- **Not built**: several pins at once, a pin kept in the file, and pinning from a row of the table of contents by keys (hovered, its row pins as a shape does).

## The told light

A light a caller asks for, of shapes nobody is hovering, so many steps each way: `canvas highlight` lights what a thing leads to with it
([highlights](highlights.md#what-it-leads-to)).
It is the hover's light: the same walk, landing, rings, colors, pulse, arrows, rows, minimap and stand-ins.
There is no second way of lighting; a change to how a hover looks changes it too.

- **Which lights.**
  `NeighborLight.direction` (`NeighborDirection`: `.downstream`, `.upstream`, or nil) says which way a light runs, said where it is registered.
  Arrows' Points To is downstream and Pointed To By upstream; mentions', types' and the kit's are neither.
  So upstream leaves out a type's instances, which ⌥ on a hover does show.
  `NeighborLights.check` refuses two lights that serve shapes and claim one direction; the lights for rows alone aren't asked.
- **Asking first** (`ReachState.reach(of:downstream:upstream:)`, `ToldReach.swift`): the subjects are shapes or rows (`PartAddress`) on any board,
  and each way's steps are nil (none) or a count, `Int.max` for all.
  It asks `queries.reaches`, one request a way, from every subject at once, so several reaches are joined at the nearest hop.
  The answer is cut at the steps (a step is an arrow; the walk carries each shape's, row's and arrow's hop), with no second walk.
  A shape may be reached both ways; a subject never is (its own rows neither), and an arrow from one subject into another isn't lit.
  From a row the first step is the hover's: the row's own arrows and those of its shape as a whole.
  `ToldReach` says what was asked and, for each way (`down`, `up`), the shapes, arrows and rows found, each with its hop,
  and `things`: the shapes once each, the nearest first, without the references that only stand for others of them or for a subject.
  It is put together off the main actor, as it may be of thousands.
  It throws what the engine refuses (a subject that is gone) and `ToldReachUnavailable` without the engine or Topology.
  So does a file closed while it waits.
  The told light asks by `asking(of:downstream:upstream:)`, whose wait holds neither the reach nor the editor; the command holds its editor while it waits.
  Nothing is lit yet, so the caller can decide where the view goes and answer from it.
- **Lighting** (`light(_:landed:)`, `darken()`, `told`, `toldHops`; `ToldLight.swift`): the reach's third source, beside the hover and the pin.
  It keeps the question, the landing and the pulse step of its own, so it changes nothing the pointer or the pin keeps.
  Hop 1 shows as it lands and each further tier `ReachStyle.pulseStep` later, with no rest to wait for; at once with Reduce Motion.
  It never dims, and it is nobody's selection, no commit and no step.
  `darken` leaves it up for `ReachStyle.release`, as a hover's lights stay; lighting another replaces it.
- **What shows** (`ReachState.outlines`): the told light, over a pin's light and ring, which are back when it goes (the pin's pill stays).
  A hover that lights something shows in its place, dimmed as ever, and the told light again as the pointer moves off.
  With a pin held a hover lights nothing, as always, so the told light stays.
  A drag doesn't hide it (as a pin's), a formula being written does, and ⌘'s numbers don't take its place.
- **The subject** has no ring from it, nor has what stands for one: the card that holds it and the references to it are left to whoever told the light,
  who marks them in a way of its own.
  Where no subject is on the board shown, the pills for what was reached are lit by the pin's landing (By reference, above).
- **All of it is to be seen** (`ReachStyle.told`): strength goes by the hop alone and is never under 30%.
  A hover's falls with how many each step leads to, down to nothing, as it says what matters most to the shape under the pointer;
  this one was asked for by name.
  `toldHops` is what is ringed on the board shown, shapes and arrows, from when it lands.
- **What can't be seen from here** (`ToldReach.elsewhere(from:in:_:)`, `ToldElsewhere.swift`): what was found that isn't on a board, is held by no card there
  and has no reference there that is lit for it, by the board it is on (`Elsewhere`), the nearest board first and the nearest thing first in each.
  `light`'s `landed` hears it each time the light lands: once, on each board shown after, and again when the file changes.
  `color(of:)` is what the light that runs one way is drawn in, for whoever leads there.
- **Kept current.**
  A change to the edges or a commit that would ask a hover's reach again asks the same question again after `ReachStyle.settle`.
  A commit between asking and lighting asks again too.
  A subject deleted goes from the question and an undo doesn't bring it back; with none left the light goes at once.
  Another board lands it again, whole, with no pulse.

## The numbers

- **What it is** (the owner's ask, 2026-12: the numbers the Claude app shows beside its threads while ⌘ is held, "to hop around the board without a mouse").
  ⌘ held alone numbers what's beside the selected shape, 1 to 9, and the digit selects it; what's beside that is numbered at once, ⌘ still held,
  so a chain of digits walks the board, ⌘[ goes back along it a hop at a time and ⌘] forward.
  It lives in `Sources/Neighbors/Hops`: `HopState` (what's numbered and when), `HopLayout` (where each number is drawn, pure),
  `HopOverlay` (its look) and `HopStyle`; the pills at the edge are the pin's too (`Sources/Neighbors/Edge`).
- **What's numbered.**
  What the lights with `hops` find one step from the shape selected last (each shape of a group selected whole), both ways at once, each in its first light's
  color, with what runs between lit as a hover lights it.
  Any joined at all, and only those are numbered: a near shape joined to nothing is noise beside them.
  With none on the board, the nearest: `editor.nearestStops` ([selection](selection.md)), the nearest each of the four ways (what ⌥⌘ and an arrow select)
  wherever it is, then the nearest in view, in white rings (`HopStyle.nearest`, near black in the light).
  With nothing selected, the nine in view nearest its middle; with none in view, the nine nearest that.
  Never more than nine: of more joined, the nine with the least space between them and the shape, and the rest are lit with no number.
  In reading order (`editor.inReadingOrder`), as Tab reads the board, so a board's numbers are the same each time.
- **Stand-ins and other boards.**
  The edges are asked for in the literal view and then, once the file has a stand-in, in the resolved one, in one batch (`queries.matches`).
  An arrow into a pill goes to the pill, there on the board, and what the pill stands for is left out of the second answer (`joined`).
  What's left there is joined on another board alone: it comes last, its name with its board's ("Ledger · Finance"), and going to it is `editor.goTo`.
  Where nothing on the board shown is joined, three of the nine are kept for those (`HopStyle.mostKeptElsewhere`).
- **When.**
  `HopStyle.delay`, 250 ms, of ⌘ alone, so ⌘C and ⌘Z flash nothing; the canvas has the keyboard, nothing is edited and no press is under way
  (`editor.canStepSelection`).
  It's asked as ⌘ goes down, so ⌘5 pressed at once goes with no number shown; digits pressed before their answer wait for it in turn (`waiting`),
  also past ⌘ let go.
  The canvas's other shortcuts pressed meanwhile wait behind them (`editor.holdKeys`, [keyboard](keyboard.md)), so ⌘3 then ⌘↓, however fast, is into what 3 is.
  A press, or a zoom by hand (⌘ and a scroll), puts them away until ⌘ is held again (`isSpent`), since ⌘ was for that.
  A commit asks again once commits have stopped for 100 ms, and a number whose shape is gone meanwhile goes nowhere.
  While ⌘ is up only the keys held are observed: the selection moving asks nothing.
- **Going.**
  Each is a step back of its own (`editor.navigate`), even to a shape in view, where Tab's is none: a hop is a jump, and ⌘[ is how it's undone.
  The view goes with it (the owner's ask on using it: "it needs to pan/zoom to the new selected thing"): the shape comes to the middle, in view
  already or not (`editor.goTo(_:centering:)`, [selection](selection.md)), at the zoom there is where it reads, so a walk doesn't zoom at each hop;
  from too far out to read it, to 100%; one too big for the view is fitted.
  At first it moved only for a shape out of view, by the least pan, which on a board seen from far out looked like nothing.
  Neither that zoom nor the core's fitting the shape again as the inspector slides in (`viewWasKept`) is one by hand, which would put the numbers away.
  While the view glides the numbers ride with their shapes, laid out for where it's headed; the pills at the edge come once it stops.
- **The look.**
  A 24-point badge at the shape's top left corner, standing off it, so it covers neither the title's pill nor the first row (`HopStyle.badgeOut`).
  A shape out of view, or with less than 30 points of it in, has a pill at the edge it's past: its number, its name and an arrow the way to it.
  Those keep clear of one another, of the badges and of the corners the host covers (`editor.clearView`);
  a badge under such a corner is moved along its shape's edge to where it shows; another board's are at the bottom middle, with no arrow.
  The numbers' outlines are drawn in place of a hover's, so two sets of lights are never on together, and nothing dims;
  with a pin its lights stay, and only the numbers come over them.
- **VoiceOver** is told them as they show, at low priority, "1 customers, 2 orders", and again as a hop brings others; the same again isn't said.
- **Not built**: rows (a number for an endpoint or a column), mentions' and types' hops, and a number beyond nine.

## Testing

- The pin (PinTests.swift: `h.rest(on:)`, `h.leave()`, `h.pressX()`, and `h.pinRing`, `h.pinnedRows` and `h.litShapes`; the harness adds
  `NeighborPinPlugin()` and the keyed lights' `pinsLights`): kept and let go, ⌥ held and ⌥X, what leads nowhere, the keys alone, several as one,
  what it stays through, Escape's order, edges and the shape going, a row, the pill at each edge and its click, other boards, a card, the numbers beside it.
  PinStandInTests (`County`, `h.go(to:)`): the pills on other boards, ringed, lit and dimmed round, the board it was pinned on as it was,
  a shape beside its own pill, ⌥, a pill put down, deleted, undone and re-pointed, and a row's pills with the rows marked.
  PinShippedTests sends the real keys to a board's window and has an endpoint pinned lit by reference (its pill, a mirror of its API, its table's pill),
  RequestPathShippedTests pins an endpoint, and the gallery has `reach-6` to `reach-9`.
- The numbers (HopTests.swift, keys alone: `h.holdCommand()`, `h.showNumbers()`, `h.digit(1)`, `h.numbered`): both ways and the delay,
  a digit before any answer and two in turn, back and forward a hop at a time, where the view goes and at what zoom,
  the numbers as it glides, the nearest and the four ways, nothing selected, more than nine,
  a stand-in and another board, a container, what puts them away, a commit under ⌘, the hover giving way, VoiceOver, the shortcuts window's rows,
  10,000 shapes; and where they're drawn, from `editor.hops.marks`.
  HopShippedTests (CompositionTests) sends the real keys to a board's window: a note, the pill its arrow goes into, ⌘↓ to the original on another board,
  and ⌘[ twice back.
- Rows' tints (`tintListTests`, `listHarness(…, more:)`): a row's `NeighborLine.tint` is the shape's own where a contributor's `shapeTints` gives one
  (CanvasTesting's `Frozen` flag standing in for a color a shape holds), the kind's otherwise,
  and follows a commit and `shapeTintsDidChange` (the listing's `stamp` moves).
- NeighborsTests use fixtures only (CanvasTesting's boxes, links, which are wires, memos, whose lead is a quote, pockets, corrals, `NamingPlugin`;
  a `Pill` that stands for the shapes it cites and a `Lens` for what's provided, over `standsIn`; the edge types `wire` and `quote` declared by `graphPlugin()`;
  `testLights()`, four lights of the tests' own in pure colors (`Light`), titled Wired To, Wired From, Quotes and Quoted By and written as the shipped ones are,
  an arrow's ends included, the links their `between`, the last with a caption, all on a plain hover, and `keyedLights()`, the same with the shipped keys (none,
  ⌥, ⌃⌥, ⌃⌥), and `lightsPlugin(_:)`, a contributor that gives them as a plugin does; `neighborHarness(file, lights:, queries:, settings:, more:)`:
  `KeyboardPlugin`, `SelectionPlugin`, `TopologyPlugin`, the fixtures, `QueriesPlugin`, then `NeighborsPlugin(reach: settings)` (`reachSettings(pulse:)` by
  default, whose Reduce Motion is the test's own: the reach settles once the pointer rests unless `pulse`) and `lightsPlugin(lights)`,
  with no table of contents, so a shape hovered elsewhere is set as a list would), driven with `h.editor.hovered = id`,
  `h.editor.hoveredElsewhere = id` and `h.move(to:)` over a shape, and read as `h.lit` (the groups of `editor.outlines.tinted` in a light's own unmixed color,
  hop 1 at full strength, as `Lit(light, ring, shapes)`: a rested reach's fainter rings are not in it) and `h.faint` after `h.settle()` (a turn of the
  scheduler, then the run loop until `isAsking` is false); `Redraws` counts what the editor tells its view.
  The scenarios: `Star` (S, a memo quoting Q; B, which S has a wire to; C, which has one to S; M, a memo quoting S; and U,
  which touches nothing S does) and `Nest` (S; pocket P, holding X, Z, a wire from X to Z and pocket Q, whose board holds Y; wires from S to X and to Y).
  LightTests: each light's matches in its color and the arrows with them, two batches for four lights,
  the one hop and the reach (`captures` 2) in the one view when nothing stands in and in two once a pill does (`requested`),
  an arrow hovered lighting where it ends and starts, a shape in two and in three lights (rings 0, 1, 2) and the subject never lit though it matches itself,
  a pocket lit once for what's on its board and two boards down, nothing from a board above, a frame's shape lighting the pocket,
  a reference's pill and what it stands for (all three hovers), a pill that wires only start at never lit, nor the pocket that holds it
  (one a wire comes into, one with both and one with none are, on the board shown and in a pocket each),
  a wire drawn into such a pill and taken from it while its shape is hovered, a refused light lighting nothing while the others do,
  the lights in plugin order and each plugin's own (none from Neighbors alone, and a list with a light and no Neighbors refused),
  and a shape deleted dropping out once commits have settled, and back with its undo, each asking again.
  SubjectTests: the pointer on a shape, a shape hovered elsewhere (its card faint, never lit; two boards down; one on the board shown isn't one),
  the canvas's hover winning over it, the lights before staying until the next answer lands and going with the release,
  `landed()` returning once the answer is in (at once with none on its way, and after a re-ask), a changed hover cancelling the ask (`captures` 2),
  an answer for a shape that isn't the subject cancelled when the release passes or kept as hop 1 until it does, a board switch (with an ask under way,
  and with a shape hovered elsewhere), a session hiding the lights and an answer meanwhile kept, and no engine or no light.
  UpkeepTests: asking again for a wire added, deleted and undone and for a change to the edges of a lit shape, a shape added that no answer matched asking too,
  and none for others' edges or moves (`asked`, once for a commit whose change to the edges asked already); an arrow hovered re-aimed and undone,
  an end let go of and bound again, and an end deleted and undone; a provide, and a commit, that re-point a lens or a pill at an arrow's end;
  a shape deleted before the hover and back after it, lit when it comes back (on this board and on another);
  a commit in the middle of an ask asking again once commits have settled; a shape deleted while its reach shows leaving nothing drawn once the commit settles;
  a lit shape moved onto a pocket's board and back, drawn as the pocket and then as itself,
  each once the answer after the commit lands (a drag's moves ask nothing; an edit or a restack of a shape that isn't lit asks nothing);
  a pocket deleted and undone; a provide changing what a lens stands for (and one that changes nothing asking nothing);
  the canvas asked to draw again only when what's outlined changed (`Redraws`); and nothing worked out with nothing hovered.
  KeyTests (`keyTests`, over `keyedLights()`, keys held with `h.hold`): a plain hover, ⌥ and ⌃⌥ each showing their lights and back with nothing asked (`asked`
  1, `composed` once a switch); ⇧ and ⌘ changing nothing, ⌃ alone showing none, and plain lights shown whatever is held; keys held before the hover,
  from the window (`modifiersChangedInWindow`) and in a pointer event; rings counting the lights shown (a shape in a light not shown takes none;
  two memos quoting each other, a ring each with ⌃⌥); a commit with a key held; keys with nothing hovered placing nothing;
  a redraw only when a key changes what's shown; a light's keys kept in plugin order.
- The lists: NeighborsTests' `listTests` (`ListTests.swift`) over `listHarness(file)`, the hover's plugins, with `DetailPanelPlugin()`,
  `TableOfContentsPlugin()`, `memoRowsPlugin()` (a memo's row is its text; in `Rows.swift`, apart from the fixtures that name CanvasTesting's `Link`,
  which SwiftUI has one of too), `NeighborDetailsPlugin()` and, with the engine, `namesPlugin()` (a `Caption` every fixture kind holds,
  which names shapes in the engine's rows), on `Town` (Square, a memo quoting Quay, wired to Bank and wired from Cafe, quoted by Mill; an uncaptioned box;
  the pocket Park, whose board holds Xyst and the corral Ring holding Yard, both wired from Square, a wire between the two and a link bound at one end;
  the corral Kennel holding Gate), driven with `h.watch(_:)` (as a list appearing does), `h.settleList(after:)` (the `ManualScheduler`'s 100 ms,
  then the run loop until `!isAsking`) and read with `h.rows(_:)`, `h.count(_:)`, `h.line(_:in:)` and `Lists`' places.
  They hold: each light's shapes under its title with the links left out, in file order across boards, one ask for the six lists,
  and nothing asked before a list is on screen; a link's lists (where it ends and starts);
  Inside outermost first and Contains a corral's shapes and a pocket's board, not what a corral there holds nor the wire between two of its shapes,
  and with no board said for what's on its own; a row's symbol, name (its kind's for an uncaptioned shape),
  board (the board's name for a shape in a corral there; "Board" and then the file's name for the root, seen from a pocket's board) and its light's caption;
  a folded list counted with no rows read, for the next shape too, unfolding asking once and not when its rows were read; searching (the best first,
  a folded list searched, counts of what matched, the total of all, cleared with the text and by another shape); upkeep (two commits 60 ms apart one ask,
  a rename in the row, moves asking nothing, an answer a commit asked for shown though it reads the same and one for a shape watched again not,
  a deletion and its undo); a shape put in a corral; a memo with no caption called its text,
  read again after an edit that leaves the lists as they were (`stamp`) and found by a search; the shape itself never listed nor counted, folded or not;
  a stand-in listed with what it stands for (a `Pill`, each of the three subjects), but not one that wires only start at, until one comes into it,
  and a provide for a `Lens` asking again with no commit;
  a list that went asking nothing and landing nothing; a row's `go(to:)` (the next turn, across boards, one Back step) and hover (the canvas's, elsewhere,
  and only its own let go of); empty lists landing with no engine; the tab on every kind's layout, the lists of a registry with no light (Inside and Contains),
  and the refusal without the panel; and, in a `DetailPanelView` in an unshown window, a selected shape watched as its list appears and let go of with the
  selection, the search field from twenty shapes, a shape selected again drawing its rows,
  and a list of 3,000 all there with under 300 rows drawn (`linesDrawn`).
  DetailPanelTests' `listRowTests` hold `DetailGroupHeader` (a section header's height, one button whose click folds,
  a dot only with a tint) and `DetailSearchField` (typed text as typed, the clear button).
- CompositionTests' `connectionsShippedTests` (`ConnectionsShippedTests.swift`, the shipped editor on a private pasteboard with a scripted model;
  `connections(of:)` watches a shape afresh and reads its lists as shown, `NeighborList.panel`) hold the tab on the shipped kinds:
  the Connections tab on every kind's layout (a note's first, a type note's first too, before its Schema); a note's arrows out and in (the notes, no arrow,
  a note with no title called its text on one line and an empty one "Empty Note"); an arrow's end and start; Mentions, and Mentioned By with the quote;
  Inside and Contains on a subboard's board with a frame; a row's board (none on the board shown, "Board" and then the file's name for the root);
  the lists' order and colors, and none for a lone note; a type's Instances and Subtypes (after Pointed To By, before Inside:
  one on a subboard's board with that board's name, what is of a type built on it, and that type under Subtypes, which lists only what is of it),
  a relationship type's arrows, and an instance listing no Instances; a note listed two ways, itself never, a mentioner on another board, a delete and its undo;
  a pill and the public note it stands for, an arrow into the pill; which references are under Pointed To By, the ones the hover lights
  (one with no arrows and one an arrow comes into, not one that only starts arrows);
  Make Private refused on a held shape turning the panel to the tab; folding and searching;
  upkeep after the 100 ms (an arrow, a rename, a move into a frame, a delete) and a drag asking nothing; hover and `go(to:)` across boards;
  and in a `BoardWindow` (`InspectorWindow`) a row's click and Back, a locked note's rows working,
  and the search field from twenty shapes narrowing as it's typed in.
  `backlinksShippedTests` hold Show What Mentions and a mentioner's row with its quote in the app's panel.
  The gallery's `connectionStates` (`GalleryConnections.swift`, `GalleryStage.connectionsPicture(of:size:prepare:)`:
  the registry's inspector on the Connections tab, drawn once the lists have landed) are the tab's look; the gallery's `reachStates` (`GalleryReach.swift`,
  whose stages hover Orders and run the pulse) are the whole reach's cold first minute on one board of notes and arrows four hops deep with a fan-out,
  a diamond and a cycle: a hover before the rest, after it, with ⌥, the pulse at 0, 80, 160 and 240 ms, and a sweep to another shape.
  The tab's: a note, a subboard, an arrow, a type (its instances, one on a subboard's board), two lists folded, notes with no titles, none, a long list,
  and it searched ([testing](testing.md)).
  BenchmarkTests' Neighbor list benchmarks (`NeighborListBenchmarks.swift`) hold `Budget.neighborList` (1.5 ms at 1,000 neighbors, 5 at 10,000),
  `neighborListFew` (1 ms), `neighborListFolded` (1 and 3) and `neighborListSearch` (2.5 and 16), and report the first keystroke.
- CompositionTests' NeighborsShippedTests hold the six shipped lights, read from the shipped registry (`registry.neighborLights`, the test's `Lights`:
  their queries from the edge types' ids, their keys (none, ⌥, ⌃⌥, ⌃⌥, ⌥, ⌥), the order in the list, Neighbors then arrows' lights then mentions' then types',
  none in a list without the four and a list without Neighbors alone refused, the colors: each appearance's sRGB value,
  and 3:1 against the canvas it's drawn over) and what they light on the shipped editor, each with its keys held (`h.hold`,
  or `modifiersChangedInWindow` as the window hears them): a note's arrows out, and with ⌥ in (a plain one and a note-link, under `arrow`;
  a note both pointed to and pointing back in ring 0 of the one light shown), with ⌃⌥ what it and a note on a subboard's board mention (the subboard's card) and
  what mentions it, the table of contents' `hover` on a row of the board shown and of the subboard's board (hovered elsewhere, the card faint, ⌃⌥),
  a reference's pill and the public note it stands for, in all three hovers, which of a note's references ⌥ lights,
  a card whose board draws its caller as a reference (the caller hovered lights it, and with ⌥ doesn't, until an arrow comes into the reference;
  the reach the same at every step),
  a type hovered (`Kinds`: pink on a note that is one,
  what is of a type built on it and the subboard whose board holds one, and the type built on it as Subtypes, which lights only what is of it;
  a note given the type while it's hovered and the undo; an instance hovered lighting no type), an arrow hovered (its end green, and with ⌥ its start purple;
  a note-link's too), re-aimed and undone while it is (its end follows), a lit arrow covered in its light's color (four whole pixels of it across a line 3.5
  wide, none of the line), and the rings in the app's own editor (no harness, which draws on the edge):
  with ⌃⌥ on a note that another mentions and is mentioned by, teal and lavender whole pixels in the first and second ring (3.5 points wide,
  2.25 and 6.25 points off the edge; the canvas past the second).
  ShippedTests' registry report (and the guide's copy) pins the plugin's line and the three faces'.
  Each face's own queries, its keys and its key hint (`registry.keyboardHelp`), and its refusal in a list without Neighbors, are in its owner's tests:
  ArrowPortsTests' `arrowLightTests` and MentionsTests' `mentionLightTests` (each `LightTests.swift`) and TypesTests' `typeLightTests` (`TypeLightTests.swift`),
  over a registry of Neighbors and the face alone, with no engine.
- For what the core and the minimap do with the groups, CanvasTests' Outlines and CanvasUITests' Minimap ([drawing](drawing.md));
  for `editor.hoveredElsewhere` and the faint outline of its holder, SelectionTests' HoverElsewhereTests ([selection](selection.md)),
  and for the row setting it, TableOfContentsTests' Hover ([table of contents](table-of-contents.md)); for `file.shape(on:holding:)`,
  CanvasTests' FileTests ([boards in a file](boards-in-a-file.md)); BenchmarkTests' Neighbor benchmarks ([benchmarks](benchmarks.md),
  their hubs' neighbors shown with the keys held: ⌥ for a type's instances): a hover on a type with 9,999 instances and on one of its instances
  (`Budget.neighborHover`, `neighborHoverFew`), a frame with the lights out of view (`neighborFrameOffscreen`),
  with every shape selected too (`neighborFrameSelected`) and the minimap's drawing (`neighborMinimap`).
- The list by keys: ConnectionsShippedTests (`the Connections list is one Tab stop…`, `a search field heads the lists…`: ↓ into the list,
  Escape clearing the search then leaving, ↑ ↓ lighting the canvas as hover does, Tab letting go,
  Return going to the shape) over `InspectorWindow` and `KeyDriver`; ListTests holds `NeighborLine.spoken`; `DetailGroupHeader.spoken` is what a head reads.
  SwiftUI builds its accessibility elements only when an assistive app asks, so a test reads the strings, not the tree.

- NeighborsTests' `reachTests` (`ReachTests.swift`, the suite "Neighbors: the whole reach"),
  over `neighborHarness(file, lights:, settings:)` with `reachSettings(pulse:)`, driven by `h.editor.hovered`, `h.hold` and the `ManualScheduler` (`h.wait`),
  settled with `h.settle()` (a turn, then the run loop until nothing is asked) or `h.settleCommits()` (100 ms, then the same),
  and read as `h.rings` (each group's light, from which channels of its color stand above the canvas's gray, its ring, and its strength from its width:
  `Ring`) and `h.focus` (the dim's, nil undimmed), on `Chain` (A to F wired in a row, and U to V apart).
  They hold: a chain's hop 1 at once at full strength with no dim, then once rested each hop at 60% of the one before, the arrows at what they reach,
  and the focus's steps; a ring's color mixed toward each canvas, opaque; a fan's split shares and a diamond's summed and held at 1;
  a ring under 4% left out and its shape out of the focus; a travelled, a spared and an unrelated arrow,
  and a spared arrow between two shapes of hop 1 held at the second step; a shape that reaches nothing leaving the board undimmed, rested or not;
  an editor let go while its answers are on their way going, its state with it; a card at the strongest of what it holds,
  and the card of a shape hovered elsewhere kept by the dim and never lit; a pill gone into lit, and one that only stands for a lit shape not;
  a pill that wires only start at lit at no step upstream, nor its pocket, and taking no share from what leads to the shape;
  a sweep keeping the dim, each shape's hop 1 until it rests, and the release; a shape hovered again before the release keeping what it showed, asking nothing;
  the pulse's four steps, no shape brighter at one than at the next; Reduce Motion settling it once rested; ⌥ switching pole, asking nothing; two lights' rings;
  commits that touch the reach asking once, 100 ms after they stop, the pulse kept; every landing off the main actor; a drag hiding it,
  and showing again when it ends; another board letting go of everything; a reach that fails showing the one hop in its place;
  a pill hovered lighting its own arrows' far ends at hop 1 and the reach on from them; an edge change while an ask is out asking again once it lands.
  The camera's rule (the dim left out while it moves) is CanvasTests' DimTests', not here: see The timing, above.
- CompositionTests' `reachShippedTests` (in `NeighborsShippedTests.swift`, "Neighbors' whole reach, as shipped", the shipped editor with the pulse on,
  read as each ring's light and strength from its color and width): arrows downstream with a pill gone into and its note at hop 3, and upstream with ⌥;
  mentions both ways with ⌃⌥ and a subboard's card at hop 2; a type's instances with ⌥, all at hop 1 (one relation).
  `connectionsShippedTests`' last test walks the Connections list in an `InspectorWindow`: the line the keys are on lights its shape's reach, dimmed,
  and leaving the list lets it go.
  ShippedTests' registry report pins the plugin's line (`neighbors service ReachState · outlines`).
- The told light: NeighborsTests' `toldTests` (`ToldTests.swift`, on the reach's chain with the keyed lights, asked with `awaitResult`).
- Rows hovered: NeighborsTests' `rowHoverTests` (`RowHoverTests.swift`, over `neighborHarness(…, more: rowWires())`: dockets,
  whose rows stand alone as an API's endpoints do, rosters, whose rows are read with them as a table's columns are, and boxes,
  joined by straps that emit wires at rows; driven with `h.move(to:)` over each row, read as `h.rings`, `h.marks`, each row marked with its light and strength,
  and `h.focus`) hold a row's own chain, hop 1 at once and the rest once the pointer rests, the rows come in at marked,
  another row another subject with the dim staying, and the shape as a whole off its rows; what it leads to by its hop alone however many each step leads to,
  where the shape as a whole leads to them by their shares; from a shape come to at a row, that row's chain, and ⌥'s the other way;
  the shape hovered not lit nor its row marked, its other rows the reach comes in at marked, and none of its own when it is hovered as a whole;
  a row two lights come in at marked once; a row on another board its card; and a commit that takes the row's arrow elsewhere,
  or the row from under the pointer.
  CompositionTests' `requestPathShippedTests` ("One request, row to row, shipped") hold the same on the shipped kinds: a shop API, Stripe,
  `refunds` keyed to `orders` and a note, hovered at each endpoint, each API's server line, each table and the note, and with ⌥, with exactly what is lit,
  each arrow and each row; the words `:downstream-of` and `:upstream-of` the same; skeletons, a prefix closed under the pointer and an endpoint on its own;
  a request through rows closed prefixes hide, lit along the one line drawn for them both ways, that line hovered following every request it stands for,
  and each its own once opened; and every shipped parted kind saying which of its rows stand alone alike to the pointer and to queries.
