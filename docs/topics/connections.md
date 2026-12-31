# Connections: ports, channels and the connector

Connections: ports and their dots, channels, the one connector, connections made by name, and the port table every question about ports reads.

Related: [relationships](relationships.md), [arrows](arrows.md), [mentions](mentions.md), [topology](topology.md), [references](references.md),
[selection](selection.md), [neighbors](neighbors.md), [command line](command-line.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Ports](../plugin-system.md#ports).

## Architecture

- Connections (platform, a trait, on Draw, Mentions, Selection, TextEditing and Topology: `canvas draw`'s edges,
  Mentions' catalog for ⌘L's picker, the dots as Selection's canvas buttons, the channels' edge types) holds ports, channels and the connector's interface,
  in three plugin values (`PortsPlugin`, `PortEdgesPlugin` and `ConnectPickerPlugin`, below), and names no arrow.
  The connector is Arrows (product, a vertical: [arrows](arrows.md)), the shape a connection is drawn as, on Connections, Colors, Mentions, Neighbors, Palette,
  Publishing, Selection, TableOfContents, TextEditing, Topology and Types (so an arrow can be an instance of a type, and a relating kind:
  `arrow.relating()` beside `typeable()` adds `endRule`, and the arrows between a type and a relationship type are its ends: [relationships](relationships.md)),
  in three plugin values of its own: `ArrowsPlugin` (the kind; an arrow's label is mention text, so Mentions draws, edits and finds it,
  and a list with arrows installs `MentionsPlugin()` and what it stands on), `ArrowPortsPlugin` (arrows as what a port's drag draws, below,
  the only code that knows both arrows and channels) and `ArrowLightsPlugin`, id `arrow-lights`, after Neighbors and `ArrowPortsPlugin` in the shipped list,
  gives Neighbors arrows' two lights, titled Points To and Pointed To By (`ArrowStyle.pointsTo`, `pointedToBy`),
  what a shape points to in green on a plain hover and what points to it in purple with ⌥ held (its `keys`, said as the key hint "⌥ Hover"),
  `ArrowStyle.pointsToLight` and `pointedToByLight`, each with the arrows between as its `between` (outlined, never listed),
  their queries written from `ArrowEdge.id`, which `ArrowPortsPlugin` declares (without it the engine refuses both and nothing lights),
  and Topology's `StandingEdge.id`, and what points to a shape taking in a reference that stands for it, but for one that arrows only leave;
  ArrowPortsTests' `arrowLightTests` hold the two queries, their keys and the hint, and its refusal without Neighbors:
  [neighbors](neighbors.md), so a list can have arrows without ports (ArrowsTests) or ports with a connector of its own (PortsTests).
  The arrow is tldraw's arc arrow ([arrows](arrows.md)), a `StrokedShape`, saying its line is 3.5 wide so a tinted outline covers it,
  and its skeleton's outline holds its heads.
  Ports (data-canvas's) are dots just outside a shape's sides, from which a drag draws a connection (an arrow) that may end only on a shape that takes its
  channel.
  A channel is a kind of connection, a type (`Channel`: `static let id: ChannelID`, `static var color` for its dots, computed, gray by default,
  and `static var summary`, nil by default, its edge type's), declared by the plugin that owns what it means (`registrar.channel(NoteLink.self)`,
  the `Channels` point; one declaration per id), which declares Topology's edge type of the same name too,
  under the connector's family (a root without a connector).
  `ChannelID` is what a connection keeps, so it never changes once shipped, and the id audit holds its literal to the module that declares it.
  A kind has ports on a channel with `x.ports(C.self, sides:role:)` (`registrar.ports(K.self, on: C.self, sides:role:)` for another plugin's kind;
  the `ShapePorts` point, one per kind and channel, and a kind may have ports on several),
  or on every channel there is with `x.portsOnEveryChannel(sides:role:)` (`registrar.portsOnEveryChannel(K.self, …)`: a contribution with no channel,
  which `KindPorts.init(of:in:)` expands to each channel the registry declares, in plugin order, where it stands in the list,
  so the kind names none and imports none of the plugins that own them; a channel the kind has ports on earlier keeps those):
  a dot at the middle of each of `sides` (`PortSide`, all four by default), and a `PortRole`, `.both` (the default), `.source` (dots;
  nothing ends on it) or `.target` (connections end on it; no dots).
  `ShapePorts.check` refuses ports on a channel no installed plugin declares, or on the connector's own kind.
  A kind may also join anything (`x.joinsAnything(sides:)`, below), by plain connections, on no channel.
  One plugin draws connections, the connector (`registrar.connects(K.self, edgeType: F.self, canConnect:make:ends:begin:)`, the `Connectors` point,
  at most one): `F` is the family of edges connections are (an `EdgeType` it declares; with `ends`, a connection bound at both ends is one edge,
  of its channel's type, else `F`'s, and `F`'s too for a channel that names a declared type that isn't a channel's; a free end, none),
  `K` opts into `ChannelProperty` (key `channel`, nil by default, so only a connection drawn on a channel has one;
  one `canvas draw` makes with `channel: none` has none), `canConnect` says which shapes one may start from and end on in a `ShapeContext` (the editor's for the
  dots, a transaction's for a connection made by name: `registry.canConnect(_:in:)`), `begin` gets the `Connection` (`shape`, `side`,
  the dot's `channels` in the port table's order, `origin`, where it was pressed, world units) and returns the session the press hands the drag to (nil:
  nothing), and the optional `make` and `ends` connect shapes without a drag: `registry.connection(_:existing:in:)` makes a `ConnectionRequest` (ends,
  optional sides, channel, both heads, and `beside`: how many connections already join the pair, nil to count,
  which bends a new arrow aimed at both centers apart from them) into a connection, not inserted, or changes `existing` (only named sides and the heads;
  `existing` itself when nothing would change, so `==` tells unchanged), and `registry.connectionEnds(of:)` is which shapes one joins.
  Without a connector no shape shows ports.
  Every question about ports reads one port table per kind (`KindPorts`, PortTable.swift: plugin order,
  a kind's first contribution on a channel its only one there), the registry's lookups too (`connectorKind`, `makesConnections`, `dotChannels(of:side:)`,
  `takes(_:_:as:side:)`, `connectionChannel(from:fromSide:to:toSide:)`, …), so a drag and a connection made by name pick channels alike (an edge `canvas draw`
  draws with no channel written is on `connectionChannel`'s, as a drag's is on `editor.channel(of:endingAt:)`'s).
  Each lookup that asks about a kind takes `standingFor:` too (the kinds of what a stand-in of it stands for, none by default; `hasPorts`, `portChannels(of:)`,
  `dotChannels`, `takes`, `portSides(of:standingFor:on:as:)`, `connectionChannel(from:fromSide:fromStandingFor:to:toSide:toStandingFor:)`,
  and `portSides(of:standingFor:)`, the sides it takes connections on at all): it answers as `PortState.ports(of:)` does for the stand-in
  (`KindPorts.standing(for:)`: its kind's ports as far as every kind stood for takes them, on its own sides),
  for a connection made by name to a stand-in `canvas draw` is about to put down ([command line](command-line.md)), which no editor holds yet.
  `editor.channel(of:endingAt:)` is the first of a connection's channels a shape takes as a target, by `PortState.ports(of:)` (its kind's, but for a stand-in,
  below; the shape it starts from asked as any other, below; nil for one kept aside, and one that holds it or that it holds: `mayConnect`, below);
  `registry.accepts(shape, on:as:)` and `registry.declares(_:)` are what rules for connections already drawn go by.
  The dots are Selection's canvas buttons, dragged (`PortDot`, from `PortState.dot(atViewPoint:)`), shown for one shape, the host:
  the one whose dot the pointer is on (any shape's, so a dot reached straight from empty canvas shows its shape's, as data-canvas's halo does),
  else the shape with dots under the pointer, kept while the pointer stays within reach of its dots (its view bounds grown by 24 points,
  but deeper inside them than 24 only where the shape is under the pointer: `PortState.isNear`, so a hollow shape's, a frame's that holds shapes,
  show near its edge and go as the pointer goes in among what it holds) over empty canvas or a shape without ports;
  none where a kind's own handle is nearer the pointer than the dot is, or as near (`editor.handleHit(atViewPoint:)`, Selection's, with the distance: the hover,
  the press, the drag and the cursor are the handle's, no dot lit, and the dots that showed stay, unlit,
  so the one the pointer heads for doesn't go as it crosses; a handle alone starts none), so a selected arrow's end is dragged by its round handle and the next
  arrow from the same dot is drawn from the dot, whether the first is still selected or not; a resize handle leaves them,
  since a side is one along its whole length and the pointer crosses it on the way out to a dot, and none once the tool changes or the shape is deleted.
  A shape has dots when its kind has a side that isn't `.target`, or joins anything, it isn't kept aside, and `canConnect` allows it.
  They show in the select tool only, on a board that takes shapes (`PortState.isShowing` reads `editor.isBoardReadOnly`: a connection is a shape,
  so a locked subboard's board, and every board under it, has no dots, none is hovered or pressed,
  and a press by where one would be is the canvas's or the shape's; one the pointer was on as a lock landed above goes with the pointer's next move,
  and `beginArrow` returns nil there, for a drag from a dot that began just before the lock landed, since the arrow's insert would be dropped),
  at 25% zoom and up (`PortStyle.minZoom`), while the pointer's over the canvas (`editor.pointerOverCanvas`) and,
  where it is now (`editor.pointerWorldLocation`), within reach of them, and nothing is under way but a dot's press:
  each 12 view points out from the middle of its side of the shape's bounds, a disc 8 points across in its first channel's color at 60% in a white 1.5-point
  ring, and hovered or pressed 10 points across at full color in a halo 24 points across at 24% (`PortStyle`'s radii: 4, 5, 12); constant on screen,
  following the host's drawing offset (a locked shape's shake).
  A dot shows, and is hit, only while no selectable shape painted above its own covers its center (an arrow leaving the shape there, a neighbor on top;
  `PortState.liveDots(of:)`), so a shape lying on a bigger one shows its dots over it; none of a shape something is shown for a part of (`editor.heldSpot`:
  an answer lit, [selection](selection.md)) but the one the pointer is on.
  The nearest showing dot within 12 view points is pressed (none where the select tool hasn't seen the pointer move,
  just after a tool change or a first click into the window, since none shows there), but where the point is on a container (the core's `registry.isContainer`:
  a frame's edge, or its tab) only on its disc (within `PortStyle.litRadius`), so a frame's edge moves and resizes it right up to its own dots and those of what
  it holds near it, and the same on the box of any shape the dot isn't of, and not at all where that box is so small on screen that the disc could
  cover its middle (under 34 points, `PortStyle.offset` and `litRadius` twice over: a half hour's card with another right under it is moved by its middle,
  at half size too);
  the nearest dot within 12 still keeps its shape's dots showing there, so they stay as the pointer crosses the edge to one (frames' first
  follow-up, built with frame ports); past the drag threshold the connector draws, and while it does each shape in view the connection could end on is outlined
  faintly, as a hover (along the core's `editor.outlinePath(of:)`, so on the line a hover's is, stood off the edge; the one it would end on now gets the hint).
  `PortsPlugin` comes after `AdornmentsPlugin` in the shipped list, so a dot is found before a lock chip (a clickable adornment) and draws above it.
  Locked shapes keep their ports: connecting doesn't change them.
  **Ports at a stand-in** are a deliberate departure from ports being per kind.
  A stand-in kind (Topology's `standInKinds`: a reference) has ports on every channel statically (`portsOnEveryChannel(sides: [.left, .right])`,
  so `registry.accepts` is true of it on every channel, an arrow translated onto one keeps its binding, and `ArrowDefinition`'s translate filter,
  which keeps only a binding that already exists, needs nothing more), but every question about one shape (its dots, a drag from one,
  `editor.channel(of:endingAt:)`, the faint outlines while a connection is drawn) goes through `PortState.ports(of: record)`,
  which for a stand-in answers from the kinds it stands for (`topology.standingKinds(of:)`, each once, the first shape's first,
  however many shapes it stands for): one kind stood for, that kind's channels and roles, in its order, on the stand-in's own sides; several,
  the channels every kind takes with the roles all allow, in the order of the first (`KindPorts.standing(for:)`:
  a pill for a subboard has the subboard's channels, `subboard-link` first, so its dots are indigo and a drag from it to a subboard is a `subboard-link`,
  where its own order, the declaration's, would put `note-link` first; a `.source` and a `.target` role share none); none (empty, pending, missing, private,
  unavailable), nil: no dots, and no port drag ends there (an arrow on no channel still binds, as it binds anywhere).
  It is kept for each stand-in until `topology.revision(of:)` changes, and dropped with the shape (`forgetStandingPorts`: a commit's removed shapes,
  and what it names on boards it took or changed, `elsewhere`, a kept one of which is worked out again when next asked;
  every one for a board or file put in place; nothing for a move, and nothing at all while none is kept),
  so a pointer move costs a dictionary hit and a session that deletes stand-ins keeps none of theirs (`editor.standingPortsKept`, debug builds).
  **The rows a stand-in shows**: one that draws what it stands for (a reference expanded, whose geometry lists the rows where it draws them) is let go on as
  that shape is, row for row: a call on an endpoint, a key on a column, a plain arrow on a row that stands alone.
  One that shows none (a pill) has no row to let go on, and a key dropped there would end at none, so what its shape takes on its rows alone is named instead.
  `PortState.dropEntry(of:on:as:)` is the ports a drop, or an end moved, may be at: a stand-in's entry on rows alone only while `showsRowsStoodFor`,
  asked of its geometry each time and never kept with its ports, since it opens and closes with nothing it stands for changing.
  `ShapeContext.takesOnRows` says the same of a connection drawn already.
  `row(of:at:)` reads a row there as the row of the shape stood for (`partName(_:stoodForBy:)`: whether it stands alone), and what is over the rows,
  the stand-in's own name, as that shape as a whole, but one that is all its one row (an endpoint taken out of its API) is that row anywhere on it.
  A row is never joined to itself there, as on its own shape: Arrows' `bindPart` reads both ends' shapes through what they stand for.
  PortsTests' `shownRowsTests` hold it over a `Bay`, a stand-in that opens and closes, with dockets and rosters;
  CompositionTests' `softwarePairsShippedTests` hold an expanded reference to its original, every kind onto a row of every kind with rows.
  A re-aimed arrow end is judged the same way: `ArrowTargeting.filter` adds `editor.portsAllow(_:as:at:)` (Connections' public face of `PortState.allows`,
  which takes the end's role, the start a source and the end a target, so the port side names no arrow) to the plugins' rules and `also` (a stand-in only;
  an arrow on no channel, or one nobody declares, binds anywhere; the arrow's channel must be taken now in that end's role),
  since the static rule would let any channel bind.
  Arrows keep their bindings and channels when a stand-in is re-pointed (tldraw's never let go), so an attached arrow's channel may stop being taken:
  that is References' to show (`ReferenceState.channelMismatch(of:)`, from the literal edges at the pill and `registry.accepts`;
  the pill's trailing warning and a panel line, `“Order” doesn’t take note links.`, with `ChannelID.pluralName`),
  never a Validation rule (Connections has no Validation, and a rule may not read a dynamic reference's provided answers).
  `ArrowPortsPlugin` makes arrows the connector (its family `ArrowEdge`, `arrow`, its id made from `Arrow.kind`; `canConnect` is `shapes.canBindArrow(to:)`,
  `begin` is `editor.beginArrow(from:side:at:canBind:complete:)`, internal to Arrows, `canBind` a shape the connection may end on
  (`editor.ending(of:at:point:)`), `bindsPart` whether it ends at the row at the pointer there,
  and `complete` sets the arrow's `ChannelProperty` (read from the binding: `channel(of:endingAt:part:)`) and bends a second arrow of a pair apart from the
  first when both its ends are imprecise ([arrows](arrows.md): `ArrowPairs.swift`, `pairBend`, `parallels`); `make` binds both ends,
  an unnamed side at the center (imprecise) and a named one at its middle (precise, not exact),
  an existing arrow asked to run the other way between its two shapes turned around where it runs (its bend negated, its label mirrored),
  its channel set before `registry.arrowMayBind` asks the rules), and its `arrowBindingRule` keeps every arrow's ends off a container and what it holds
  (`mayConnect`, over the query's `shapes`, whatever its channel), and an arrow with a channel some installed plugin declares to shapes that take it at that end
  (the start as `.source`, the end as `.target`), re-aimed or moved; one without (`channel: none`'s), or with an undeclared channel,
  binds wherever an arrow can but there.
  Shipped, besides the engineering kit's and `skill-try` (from a skill to a prompt, [prompts](prompts.md)):
  notes have ports on `NoteLink` (`note-link`, a brown amber) on all four sides (`NoteLinks.swift`;
  the top dot is in the row above the shape where a titled shape's pill is, so a title long enough to reach the middle of the top edge runs under it:
  the dot draws above the pill and is pressed before it, as before a lock chip; but a value drawn there (a part of a chip, `editor.drawnPart(at:)`:
  the dot of a color a formula gave) has the place: a port's dot whose middle is on one doesn't show, and beside one it is pressed on its disc alone,
  so the value can be rested on), and subboards on `SubboardLink` (`subboard-link`, the card's indigo) and then on every channel there is,
  on all four sides (`SubboardLinks.swift`: `ports(SubboardLink.self)`, then `portsOnEveryChannel()`; its own channel is first,
  so its dots are indigo and a drag from one is drawn on the first channel the shape it ends on takes: `subboard-link` to a subboard, `note-link` to a note),
  each channel declared by its kind's plugin (Subboards' after its shape block), so a note links to a note or a subboard, and a subboard to either.
  An arrow keeps its channel, so a `note-link` between a note and a subboard is re-aimed onto notes and subboards only,
  and a `subboard-link` onto subboards only.
  Frames have ports on `FrameLink` (`frame-link`, the frame's gray), declared by Frames after its shape block, on their right,
  bottom and left (`FrameLinks.swift`: the top edge is the title's tab, which grabs the frame;
  the arrow leaves by the side that faces where it goes whatever dot it was drawn from, since it starts at the frame's middle),
  so a frame links to a frame or a subboard, and a subboard to a frame on `frame-link`; a note and a frame share no channel (in `canvas draw`,
  an edge between them says `channel: none`).
  **A connection never joins a container and what it holds**, at any depth, either way round (`ShapeContext.mayConnect`, Connections', over the core's `nests`:
  a frame and a note in it, or a frame inside it): drawn, it would run from inside the one (an arrow aims its end at a shape that holds its other end at a point
  inside it, tldraw's nested-shape geometry), and the containment says already what it would.
  A port's drag ends on neither and outlines neither (`channel(of:endingAt:)`), `ArrowPortsPlugin`'s rule keeps a re-aimed or moved end off it and refuses a
  connection made by name (Connect shakes both; `canvas draw` says `cannot_connect`, `"Sprint 3" can't be connected to "Fix the login", which it holds`,
  checked before the channel, so `channel: none` too: `EdgeChannels.connection`).
  **Nor a row and the shape it's a row of** (`mayConnect(_: PartAddress, _: PartAddress)`: a method doesn't call its class, where two rows of one shape join,
  and the shape with itself): ⌘L's list and a card's offers leave the pair out, draw refuses it (`no_channel`, `… is a row of …`;
  `channel: none` draws a plain arrow there, as between any two), and the connector makes none on a channel, whoever asks (`ArrowPorts`' `make`),
  and takes an end dragged there at the nearest row instead.
  An arrow that comes to join them by a move (a note dropped into the frame it's connected to) stays, drawn as tldraw draws it, until it's moved alone,
  when both its ends let go where it's drawn (the rule, asked of each end as it moves).
- Connect (`Connect.swift`, ⌘L, `CanvasCommand.connect`, titled "Connect", declared by `PortsPlugin` with its key, `runs: .betweenPresses`, in `ConnectSection`,
  Insert's section after the shapes': the menu bar item is how the key reaches a note being edited,
  where text has the keyboard and only the menu bar's keys are answered): for two shapes, a connection from the one selected first to the other, at once;
  for one, the picker below when `ConnectPickerPlugin` is installed, in a note's words ending editing first (its words kept),
  else the loop at once (the drag from its dot back onto it, by keys: arrows draw a loop on its right side), and then, as before the picker,
  never while a shape is edited.
  Everything is made by one writer, `editor.connect(_ from: ConnectEnd, to: ConnectEnd, plan: ConnectPlan? = nil, fulfil: Bool = false)`
  (`editor.connect(_ ids:)` is the two-or-one shapes' entry to it), with `registry.drawConnection(from:to:in:)`,
  the `DrawEdges` maker `canvas draw` makes an edge with (its channel, a second of a pair bent apart),
  inserted in one `transactWhole(plan.step)` ("Connect" for none) inside an undo group, the selection kept.
  A stand-in end (a reference pill) is read as what it stands for, as a drag reads its ports (`PortState.standingKinds(of:)` into `drawConnection`'s
  `standingFor:`: a pill for a subboard joined to a subboard is a `subboard-link`), and one that stands for nothing now (empty, pending, missing,
  private) is no end.
  **A target on another board** (not in the document shown) is reached as a script's edge reaches one and as a relationship row does:
  `FarVerdicts` (Draw) judges it, and `StandInRoute.placePill(standingFor:label:beside:edgeIs:sharing: .any, verdicts:in:)` finds the pill of the kind that
  stands for it in the source's container or makes one, seated and landed beside the source where a draw run lands it, claimed (`PlacedPill.claim`:
  the far shape made what the kind needs, asked for its admission again as the step leaves it) and put (`PlacedPill.put`) in the same transaction,
  the arrow's end the pill (read as what it stands for).
  A row of a shape on another board (K10) is reached the same way, the row on the arrow's binding (the arrow meets the pill whole;
  Topology reads the row as the edge's end): through the pill for its shape (a column, through its table's), or,
  for a row that stands alone (`PartName.standsAlone`: an endpoint) where the kind can make one (`standsIn(makesRow:)`),
  a pill for the row (`placePill(standingFor:row:…)`, reused only where a pill stands for that row).
  A far shape that must be made public first (`FarVerdict.fulfils`) is connected only with `fulfil: true`,
  which a person's pick passes and nothing a script runs does.
  Each end is read as a drag ends there (`asJoined`): a shape that is all its one row (an endpoint taken out of its API) and a pill for a row are that row,
  and a row no connection is at (a table's rule) is its shape.
  An expanded reference to a shape that is all its one row isn't read so: here it is that shape as a whole, joined plainly, where a drag ends at its row.
  A pair that shares no channel is made plain where either joins anything (asked again with `channel: none`), also where `canvas draw` has a script write it.
  A pair the maker refuses (no channel both take and neither joins anything, a note and a frame; one holding the other, a frame and a shape in it;
  a glossy fixture tile), such a pill, a far shape that cannot be reached, `plan.prepare` throwing, or an insert the core refuses (a board that takes nothing,
  a locked subboard's) changes nothing: no step, and the shapes shake (a pill before any transaction, with `refuseChanges`; the rest given up whole,
  `shaking:`).
  A locked shape is an end like any other, as its ports are (locking changes nothing it is bound to).
  It knows no arrow and no kind.
  `ConnectMenuPlugin` (id `connect-menu`, shipped after `PortsPlugin`, so after `ContextMenusPlugin`) adds Connect to a right-click on two shapes
  (`MenuItem(command: .connect, when:)`) and "Connect To…" on one (the picker's item, shown while the picker is installed and the shape can be connected to
  something), each with ⌘L; a plugin value of its own so a list with ports and no context menus (PortsTests, PortEdgesTests) keeps the key and has no item.
  Connections imports ContextMenus and Keyboard for these.
  Once the connection is committed, inside the same step (a group around the commit and the release),
  `editor.connect` gives it the release every connection has (`editor.connectionMade`, below), as a port's drag let go does,
  so the keyboard and the pointer give one document.
  Computed after the commit, as the list needs the arrow's rect.
- **⌘L's picker** (`ConnectPicker.swift`, `ConnectPickerHost.swift`, `ConnectPlan.swift`; `ConnectPickerPlugin`, id `connect-picker`,
  after `PortsPlugin` and `MentionsPlugin` in the shipped list, a plugin value of its own so a list without it keeps ⌘L's loop and PortsTests and PortEdgesTests
  do not change): one shape selected and ⌘L opens `editor.connectPicker` (`ConnectPickerHost`, a service),
  a core card about no shape's content (`showsZoomedOut: true`, as the command bar is) hung under the shape out to its outline (brought into view first;
  following the shape when a commit moves it), holding a one-line `EditingTextView` (`ConnectPickerTextView`, "Connect to",
  with a faint `→` lead) and a `CaretListWindow` under it, as Jump To and References show theirs.
  The model, `ConnectPicker`, is headless like `RelationPicker`: each keystroke asks
  `mentions.candidates(matching:in: AnyMentionable.self, for: source, kinds:, listingUnnamed: true, admitting:)`, so the ranking, recency,
  nearness and places are the `@` picker's, over **what a drag from the source could end on** (`ConnectPicker.reach(of:part:in:)` → `Reach`,
  for each kind but the connector's and the stand-ins': those the port table joins it to, or a plain connection where neither has ports where it would start or
  either joins anything; the source must be one the connector can connect, `registry.canConnect`; a pill source is read as what it stands for),
  and `admitting` leaves out the source itself, a pick its kind does not admit (`ConnectPicks`),
  a shape it holds or is held by (`mayConnect`) and a far shape that cannot be reached (`FarVerdict.cannot`);
  the verdicts and the rule are asked once a commit (`editor.revision`).
  Lines are `MentionChoice.items` (the name, and where it is: "Note · Plans" when two are called alike, the board shown's by its own name,
  `MentionState.choicesNamingBoardShown`, and nothing for a name that is alone on the board shown),
  a far shape a pick makes public with `· will be made public` after its place and in what VoiceOver says; the first is highlighted,
  and stays on its shape through a commit that lists again (the first line when that shape is no longer listed),
  **Itself** is last while anything is listed or nothing is typed (the connector can join the kind to itself and the kind admits it),
  and picking it is the loop; the source's own name typed is it too (`isOwn`), after every other shape called so,
  of any kind, and what's wholly named to be made;
  a typed word that finds nothing leaves the list empty (`No matches`), so a Return there makes no loop.
  Return and Tab pick, ↑ ↓ ⌃P ⌃N and the page keys move the highlight (↑ from the first wraps to Itself), ⇧Tab moves it up,
  Escape and ⌘. close it and the canvas has the keyboard with the selection as it was, a click elsewhere, another card, an undo,
  another board and the selection changing close it (the card's reasons); keys it has no use for type or change nothing.
  **Opened on a row** (`open(on: ConnectEnd, returningKeyboardTo:)`, `ConnectPicker(editor:source: ConnectEnd)`, `sourceEnd`): a row being edited,
  ⌘L in its line (LineRows'), the card hangs under the row's rect, VoiceOver calls it "Connect from customer_id in orders",
  and it lists the rows of the shapes it lists too (Mentions' `listingParts`: a row of a shape on the board shown, not the source row,
  of a shape it may be joined to, that the source's kind admits), by their paths (`orders cust`, `orders.cust`);
  a row's line is its name and its shape's place then the shape; a pick is a `ConnectEnd` (`end(row:)`, `pickEnd(row:)`),
  and `ConnectPicks` is asked with the row at the source (`ConnectPick.from.part`) and the row or shape picked.
  The card's `returnsKeyboardTo` (the core's) gives the keyboard back to the line, so the shape stays edited.
  `ConnectKey` (`chord`, `isPressed(by:)`) is ⌘L, the command's and what a line answers before the menu bar, one key one meaning.
  A pick closes it first (the canvas has the keyboard, so the release a connection offers is the canvas's),
  then asks `ConnectPicks` what it means and makes it through `editor.connect(plan.from, to: plan.to, plan:, fulfil: true)`,
  and VoiceOver hears the plan's step; a kind whose plan is nil for it refuses the pick (the source shakes, no step). ⌘L pressed in its field,
  for the shape it is open on, does nothing (the field keeps the keyboard and its words), and for another shape it is taken down first,
  so its field and list go with it; the card is about its shape, so a commit that deletes the shape closes it (`.shapeGone`);
  ⌘L in a note's words is on only for a shape the picker can open on (`canOpen`), else the edit is not ended.
  **`ConnectPicks`** (a `KeyedExtensionPoint`, owner `.ports`, one per source kind: `x.connectPicks(admitting:_:)` on a kind's own registrar,
  `registrar.connectPicks(K.self, admitting:_:)` for another plugin's) is what a kind means by a pick:
  `admitting { ConnectPick, editor in Bool }` says which picks are listed and `plan { ConnectPick, editor in ConnectPlan? }` what one is,
  a `ConnectPlan` (`step`, "Connect" by default; `from` and `to`, `ConnectEnd`s, a shape for now; and an optional `prepare` that writes first, inside the step,
  and returns the ends the arrow then joins, throwing `Transaction.Refused` to refuse the pick; what each end stands for is read again for an end it changed,
  and a pick on another board keeps its far end, the pill: a `prepare` that changes it refuses the pick).
  The engineering kit's table contributes one (`KeyPicks`: a table picked from a row is a key, from a table "Add Key Column";
  any other shape a plain connection; [engineering](engineering.md)); the test fixture is CompositionTests' `ConnectPickerShippedTests`.
  What the picker reaches (`Reach`) goes by the channels a connection would start on there, a row's dots' or a shape's sides': `kinds`,
  joined as wholes (one takes such a channel whole, or the two are joined plainly), and `rowKinds`, joined at their rows:
  every row of one whose rows take such a channel (`takingRows`: from a column, a table's columns; from an endpoint, endpoints), opened on a row,
  and the rows that stand alone (`PartName.standsAlone`: a note's ⌘L lists an API and its endpoints), never a source's own rows from it as a whole,
  nor a row that is no end (`isConnectable`).
  From a row, a kind whose rows take its channel is listed whole too where the source's kind has picks, which make a row of it (a table: its primary key).
  **What a connection could mean something to is first** (`Reach.meant`, `KindPorts.shares(with:)`: the two kinds share a channel by any of their dots,
  either way round; from an endpoint the tables and endpoints, then notes, databases and the rest), between equals: first in an empty query's sections,
  and given a small bonus for a typed one (Mentions' `candidates(…favoring:)`), so a better match is never passed.
  Itself from a row is listed only where the kind's picks say what that is (a column to its table's own key).
  An endpoint taken out of its API (`PartName.isItsShape`) is listed as its row however it is found, by its own name too (`candidates(…ownRows: .row)`;
  the `@` picker's `.shape` lists it as the shape, [mentions](mentions.md)). ⌘L with one row selected as an item of its shape (Selection's items:
  an endpoint's row on the canvas) opens the picker on that row, as one being edited does.
- **A port's drag may end where it starts**: `channel(of:endingAt:)` asks the shape it starts from as any other (a kind whose ports there only start
  connections, `.source`, takes none, there as anywhere), so the faint outlines show it as the drag begins and the hint lights it as the pointer comes back over
  it.
  Let go there, the drag joins the shape to itself, which the connector draws as it says: Arrows, a loop on the side of the dot pulled ([arrows](arrows.md),
  `ArrowLoops.swift`), shown as soon as the end is back on the shape; and the release says what it is (`ArrowConnecting.finished`):
  Types makes a type's loop a relationship type from it to itself ([types](types.md#the-release-of-a-ports-drag)),
  and a note's takes what fits as a drag between two notes does.
  Letting go there no longer abandons a drag: Escape does, and so does a release off every shape.
  Connect (⌘L) on one shape and `canvas draw`'s `edge "A" -> "A"` (on the channel it dots and takes, `EdgeChannels`,
  as any pair) make the same through the connector's maker (on one side: a script's `from:` and `to:` naming two is `invalid_value`).
  PortsTests' `eligibilityTests` (where it starts, on its channel, outlined; a `.source` box taking none) and ArrowPortsTests' `arrowLoopTests` (the loop on
  release, shown mid-drag and let go of on the way to another shape, the same however it arrives, below from a bottom dot, nesting and the slot a delete frees,
  Escape and a free release, a disc on its own channel) hold it, and CompositionTests' `loopWindowTests` the same on plain notes through the app's canvas view,
  with the mouse events its window hands on (from each dot out and back, straight in slowly or held past the precise timer,
  a selected note with a title and several lines, and a release back on the dot, off the note, which draws nothing).
- `PortEdgesPlugin` (`PortEdges.swift`, Connections' own, filling Draw's `DrawEdges`; it names no arrow, only the connector's kind,
  `registry.connectorKind`) makes `canvas draw`'s edges the connector's connections, on the channel both ends take (`EdgeChannels`,
  built on the port table and `canConnect`), and a list without Draw leaves it out ([command line](command-line.md)).
  It names no identity key: what tells two arrows of one pair apart is the arrow's `is`, which Types names (`registrar.drawEdgeIdentity(IsAProperty.key)` in
  `TypeNamesPlugin`, Draw's `DrawEdgeIdentities`), so two arrows of one pair are two edges to `canvas draw`, told apart by the type each is of,
  `edge "A" -> "B"` over two is `ambiguous_edge`, and Connections imports no Types.
- An arrow's row in the table of contents (Arrows' `ArrowRow.swift`) is under the shape it starts from, and,
  where it starts at a stand-in (Topology's `standsIn`: a reference) that stands for exactly one shape its record names on the stand-in's board
  (`forwarding(of:) == .record([a])`, both `end`s live on one board), under that shape, where the arrow reads as starting from; else under the stand-in.
  A stand-in's re-pointing, or what it stands for going private or deleted, moves such a row with no change to the arrow,
  so `ArrowRowNesting` (an `ArrowsPlugin` service; it follows `topology.follow`, and works out nothing on a switch of board) tells the list which arrows' rows
  to make again (`editor.contentsDidChange(for:)`): the arrows that start, as drawn (the literal view), at a stand-in the change touched.
  It knows no reference, only stand-ins; CompositionTests' `referencesShippedTests` hold it.
- The drag that draws or re-aims an arrow (Arrows' `ArrowHandleDragSession`, a `Session`; [arrows](arrows.md),
  [editor](editor.md)) answers `Session.touching` with its arrow, from the press to the release: a service that reads arrows (the relationship index,
  Types) leaves it out while it is still bound and unbound at each hover, and reads it once the drag ends.
  ArrowPortsTests' `arrowTouchingTests` hold it (a port's drag, a re-aim and a bend, the release's commits, a free release and Escape,
  each hearing the session name the arrow).
  Every way the session ends tells Types the arrow is no longer in flight (`editor.connectionReleased(arrowID)`: `end` on a re-aim, a free release's delete,
  `cancel`); a bound release calls `ArrowConnecting.finished` instead, after the transaction that completed the arrow and before the press ends,
  which `ArrowPortsPlugin` fills with the release every connection has (`editor.connectionMade`, above), then `connectionReleased`:
  Types' answer reads what the arrow is (an end of a relationship type, a relationship between two notes,
  a relationship type to be made between two types) and gives it its type in the press's step, then counts it.
  The arrow code learns no kind and no type; ArrowPortsTests' `releaseHookTests` hold it with real arrows and a real press (`Add Arrow` for the one type that
  fits, `New Relationship Type` between two types, the arrow named by `touching` held through a pass, an Escape and a free release).
- A relationship's row in the table of contents is titled by its relationship type, in the type's color (`ArrowRow.swift`; the label stays on the arrow):
  the first marked type in its `is` list, by its live title, else the arrow's own row.
  `ArrowTypeRows` (an `ArrowPortsPlugin` service, registered after Types, whose `onChange` it hears;
  it works out nothing on a switch of board) tells the list which rows to make again (`editor.contentsDidChange(for:)`):
  the arrows `RelationshipChange.arrows` names, and the instances of a relationship type that was renamed; the title is read when a row is next made,
  never in a follower.
  ArrowPortsTests hold it (given at the release, renamed, untitled, taken back).
- **Ports on a kind's rows** (`partPorts`: `x.partPorts(C.self, role:)`, `registrar.partPorts(K.self, on: C.self)`; `PortContribution.onParts`,
  refused by `ShapePorts.check` on a kind that isn't `PartedShape`): the port table keeps them beside side ports (`KindPorts.Entry.onParts`, `partDots`;
  `registry.takesOnParts`, `partDotChannels`, `hasPorts(_:onParts:)`), and a part entry has no sides.
  `PortState` lights the row the pointer is on (`hostPart`, found by halving the rows, the band as wide as the shape and a dot's reach;
  kept while the pointer goes out to its dots) with a dot `PortStyle.offset` out from each end at its middle (`PortDot.part`, its side `.left` or `.right`),
  no other row's, and a faint band in the accent on the row (`PortOverlay`, `PortStyle.rowBand…`),
  which stays on the row a drag from its dot starts at while the drag lasts (T3's payment_id; the row it would end on is the core's `hintedPart`);
  a folded row has none.
  A drag from one is a `Connection` with `part`, its channels the row's; where it may end is `ending(of:at:point:)`, a channel taken on rows or a side alike,
  so the faint outlines are the shapes that take it either way and those it may be joined to plainly (T3: the tables, for a key, and the enum,
  for a plain arrow from the column).
  `ConnectEnd.part`, `ConnectionRequest.fromPart/toPart` and Draw's `EdgeRequest.fromPart/toPart` carry rows by name;
  `registry.drawConnection(…parts:)` and `editor.connect(_:to:)` pass them.
  `PortEdgesPlugin` picks a channel for a row end from the row's dots and checks it is taken on the far end's rows (or sides, for a whole shape),
  so a channel on rows is never a whole shape's.
  The connector's `connects(…parts:)` emits each edge with its ends' parts (Topology's `EdgeParts`).
  PortsTests' `partPortTests` (rosters) hold the dots, the drag and the check.
  A row's dot at rest is not drawn on a side where a connection bound to that row ends already (U4, UX walk 2 structure new-1:
  since keys paint beneath cards the dot sat on the key's mark and read as "optional"): `PortOverlay.isTaken` looks in the paint order along that side of the
  row (`PortStyle.endSlack`, 1.5, across, and the row's height along it) for a connection that names the row and whose outline starts or ends there,
  so an end a fan or a slot moved along the side counts (review R21); nor is a resting dot drawn where another closed shape's face lies under it (`isOverOther`:
  the edited table, lifted above a card its widening overlaps, had its dot on the card's words, UX walk 3 tables-new-1).
  Hovered or pressed it shows, for a drag of another.
  A shape met level (`ShapeGeometry.isMetLevel`, a reference's pill: [arrows](arrows.md)) has the same rule for its sides' dots, as every arrow to it ends
  where one is: its own arrows don't cover the dot, though they are painted above it, so the next is drawn from it,
  and at rest the dot isn't drawn where one ends (CompositionTests' `pillArrowTests`).
  On one of those arrows the dot takes a press on its disc alone (`litRadius`), so one from a card close by is still pressed;
  and `liveDots` asks what a record binds before it hits its line, as a pill many arrows run into has them all there (500: 57 ms a pointer's move, now 3).
  ArrowPortsTests' `rowArrowTests` hold it by pixels at both ends of a row-to-row arrow, with two slotted arrows, and beside another roster.
  While a connection is drawn from a port, the shapes it could end on are outlined faintly, as a hover is,
  and the one it would end on now bold over the core's hint (`hintOutlineWidth` 4), so the hint stands out (connect-10; PortsTests' `eligibilityTests`).
  A shape the host lies on (whose bounds hold it) is its ground, and its dots show over it.
- **A kind that joins anything** (`x.joinsAnything(sides:)`, `registrar.joinsAnything(K.self, sides:)`; `PortContribution.joinsAnything`,
  in the report "ports joining anything"): a connection between one of its shapes and any other, either way round, is **plain**, on no channel,
  where the two share none; a channel they share comes first, as ever, and a pair of which neither opted in (a note and a frame) shares one or isn't joined.
  The kit's kinds opt in ([engineering](engineering.md)): data-canvas had no such thing; the owner asked for it (2026-12:
  "I can't figure out how to draw arrows between APIs and anything else"), and it loosens the October rule that notes join only notes and subboards,
  for software shapes alone.
  The pair rule is `PortState.joinsPlainly` (either joins anything, a stand-in by what every shape it stands for does, one that stands for nothing never;
  neither a connection; `mayConnect`).
  Its **dots** are gray (`PortStyle.plain`), on each of `sides` no channel starts from (`KindPorts.dots`, a side with an empty list; `addPlainDots`,
  after the channels any kind may start, which they don't), their `Connection.channels` empty; on a shape whose rows have dots,
  its left and right ones are at `ShapeGeometry.entries` (an API's server's ends) and give way to a row's while one shows,
  and `.joinsAnything(sides: [.top, .bottom])` leaves a table's sides to its rows.
  `showsAtRest:` shows such a kind's dots with no pointer near, in the accent, while it is true of a shape: where dragging one out is something
  to be told of (an answered prompt's).
  `atParts:` puts the left and right dots at one of the shape's connectable parts (`PartFrame.isConnectable`): the one the pointer is on, else the last
  (`KindPorts.joinsAtParts`, `restingPart(of:)`), and a connection from one leaves from that part (a prompt's answers, any of which is dragged out).
  Such a dot stays where a connection already leaves (`PortState.keepsTakenDots`), as each drag from it is another of what's there, and no band is drawn
  round the part.
  **Where it ends** is `editor.ending(of:at:point:)` → `ConnectionEnding(isAtPart:channel:)`, what the outlines (with no point), `canBind`,
  `bindsPart` and the hint go by: the first of its channels the shape takes, at the row at the point where it's taken on rows,
  but on the line the shape has of its own (`ShapeGeometry.line`: `ShapeContext.row(of:at:)` is nil there) plain, the shape as a whole; else plain,
  at the row there only where rows stand alone (`plainEndIsAtPart(of:at:)`, which `ArrowPortsPlugin`'s part rule asks for a re-aimed plain end),
  and never from a row back onto its own shape.
  **By name** (`EdgeChannels.pick`) such a pair is plain with nothing written, but `no_channel` where it would share a channel named otherwise (`wouldShare`:
  other sides, or a row left out: a column to a table, an endpoint to an API) or the other way round (`sharedTurned`, whose hint says which way it goes),
  and for a row and its own shape.
  PortsTests' `joinsAnythingTests` (dockets: CanvasTesting's `Docket`, rows that stand alone under a line of its own), ArrowPortsTests' `plainArrowTests`,
  PortEdgesTests and CompositionTests' `softwarePairsShippedTests` (every pair of the shipped kinds, by a drag and by ⌘L,
  written out as a table a person reads) hold it.
- **The line a connection runs along** (`registrar.connects(…, line:)`, `registry.connectionLine(of:in:)`): the points along the connection's drawn body,
  its ends included, none for a bundle's member (its lead is drawn for it); `PortEdgesPlugin` hands it, with the properties that shape it (`lineKeys:`,
  an arrow's `bend`) and whether nobody has bent or aimed it (`isUnaimed:`, so a run may send it through a stand-in with others), to Draw's `drawEdges(line:)`,
  which says the arrows that run over shapes ([command line](command-line.md)).
  Arrows gives its visible body's points (`ArrowGeometry.bodyPoints`).
- **While a shape is edited** only its dots show (`PortState.hasDots`): a row's band and dots under a pointer left at rest don't stay on a table the keys went
  on from (⇧↩ in a row, a new table edited beside it: U8, UX walk paste 9), and editing's end lets the dots go until the pointer moves (`editingDidEnd`);
  the overlay asks `hasDots` of the host as it draws, so a host chosen before editing began by keys (Return on another table,
  the pointer resting on a row) shows nothing either.
  A press on another shape's dot ends the editing first (the editor's pointer-down does), then connects from it: the hover shows no dot there,
  and the press is the click-away's (held by PortsTests' `shownTests`, which holds the hover and the drawing).
  Edit › Undo names the board's step while ⌘L's picker's field holds nothing of its own (`ConnectPickerTextView` is `UndoesBoardWhenEmpty`, as a row's line is:
  structure 10).
- A pill put down for a connection from a row (`placePill(onBinding:)`): the far row on the binding (a column through its table's pill,
  or a row its kind makes no pill for) asks Draw for a line between rows, landed level with the row first;
  a pill there already is reused only where its line is clean (U4, [references](references.md)).
  Connect and `reachingFarEnds` pass it.
- **One release list** (`Release.swift`; K14, arrow-look 2.3, a departure from tldraw, which has no list): `ConnectionMade` (owner `.ports`, a list point,
  `registrar.connectionMade { connection, editor -> ConnectionAnswer in … }`, in the report "connection made") is the release of every connection,
  a port's drag let go on a shape (Arrows' `finished`, in the press) and Connect's (inside its step):
  each plugin that owns a meaning a connection may have answers, in plugin order, `.nothing`, `.settled` (it gave the connection what it is:
  no one later is asked, no list) or `.offers([ConnectionChoice], drawnPlain:)`.
  `editor.connectionMade(_:) -> ConnectionRelease` asks them; with offers and nothing settled it opens the one list at the connection
  (`presentConnectionChoices(_:for:below:)`, public, which a plugin's own list opens too: Types' dashed pill): each plugin's offers,
  a rule between two plugins', a rule, a gray `Plain arrow` (`ConnectionsStyle.plainArrow`, moved from TypesStyle), the first highlighted so Return takes it,
  under the connection's adornment row (`adornmentAnchor`, else its bounds; `below:` for a pill clicked), the connection selected while it is open,
  unless it was made from a row being edited (`connectionMade(_:selecting:)`, `presentConnectionChoices(_:for:below:selecting:)`:
  Connect passes `selecting: editingShapeID == nil`): then the list hangs from the arrow without selecting it, the shape edited stays the one selected,
  its row keeps the caret, and Escape is back on that shape (E7 panel 4; UX walk connect 13 to 15); a pointer's drag still selects the arrow it drew.
  A `ConnectionChoice` is a `title` (what type-select and VoiceOver read: the item's `title`, set after its `attributedTitle`, which NSMenuItem keeps:
  the row is the pill and a space, never the title twice), the `pill` a pick would put on the line (an `AdornmentLabel`, drawn as the item's image:
  Adornments' `AdornmentLabel.image`, in the appearance the menu is shown in, its words its accessibility description),
  `isSetOff` (a rule before it inside its plugin's offers: Types' open types after its taken ones) and `pick` (its own step;
  it asks again whether the connection still wants it).
  Connections' own answer (`ChannelRelease`, `PortsPlugin`'s, so first): a connection drawn on a titled channel (`Channel.title`) that two or more titled
  channels fit at both ends (`titledChannels(of:)`: the start's dots' channels in their order, a row's its rows',
  each taken at both ends as `setChannel` checks) is offered, each its pill, with `drawnPlain: true`: the release takes its channel off, in its own step,
  once the list is known to open (no plugin after Connections settles it; one that does, as Types' taking a type, leaves the channel it was drawn on,
  never an arrow plain with nothing offered); one fits, and it's the connection's as drawn, `.settled`; an untitled channel is `.nothing`,
  so Types may answer (a note link) and a subboard to a subboard, whose own untitled channel is drawn first, never asks.
  A plain connection (`joinsAnything`) is offered the titled channels its ends take **the other way round** (`channelsTurned(of:)`:
  those the shape it ends on starts of its own, at the row it ends at or a side, never one any kind may start, that the shape it starts from takes,
  at its row or as a whole, so a column counts as its table): a table drawn to an endpoint lists writes and reads.
  A pick is `turnAround(_:onto:)`, "Change Relation": the ends asked again, the same arrow turned around where it runs (`registry.connection(_:existing:)` with
  the channel set first), one Undo back to the plain one; refused, it shakes.
  Nothing is turned unasked, and nothing offered where it means nothing (an endpoint drawn to a note isn't the note's call).
  The kit answers for a plain arrow between two tables, a `key` ([engineering](engineering.md)).
  A pick of a channel is `editor.setChannel(_:of:)`, its own step "Change Relation" (`ConnectionsStyle.changeRelation`): the ends asked again as a drag's are,
  by the port table (`takes(_:from:part:as:)`: a row on its kind's part ports, a whole shape on its sides', a stand-in by what it stands for,
  either way where it's bound with a row), an end that doesn't take it refusing the change with the shake; one Undo returns to the plain connection,
  a second removes it.
  Plain arrow, Escape (AppKit's), a press elsewhere (which drops a list the host hasn't popped yet) and a stale pick (the connection deleted,
  or given a channel since) change nothing.
  Types' answer is its own plugin value after `PortsPlugin` (`TypeReleasePlugin`, [types](types.md#the-release-of-a-ports-drag)),
  so its relationship types are rows of the same list after the channels', a rule between.
  ArrowPortsTests' `plainArrowTests` hold the offers the other way round, and `releaseListTests` (`ReleaseListTests.swift`: fixture channels feeds and drains,
  titled, and an untitled hook a crate takes before every channel, with real presses) hold the list, its rows and highlight, a pick's step and its two Undos,
  Plain arrow, a press elsewhere and stale picks, a refused pick's shake, one titled channel taken silently with its pill (and said to VoiceOver),
  a plugin after Connections settling the connection so it keeps its channel and no list opens, the attributed title that stays,
  a crate to a crate never asking, Types' types in the same list and Connect's release.
- **A channel's title and tint** (K14, arrow-look 2.2; departures 7 and 9 in [arrows](arrows.md)): `Channel.isSaidOnLine` (true by default;
  false for the kit's `calls`, what an arrow from a method to a method means unless it says otherwise,
  so it would be the same word on every line of a board) is whether one connection alone wears the title's pill;
  several drawn as one say it with their count ("calls · 9"), and the release's list, a card's lines, Connections' lists and VoiceOver say it always.
  `Channel.title` (nil by default: no pill, never offered) and `tint` (the pill's capsule, white words on it, the same in both appearances; nil:
  its dots' `color`), kept on its `ChannelDeclaration`, read with `registry.channelTitle(_:)`, `channelTint(_:)`, `channelColor(_:)`.
  `ConnectionPillsPlugin` (id `connection-pills`, shipped after `ConnectPickerPlugin`, a plugin value of its own so a list without Adornments leaves it out)
  puts a titled channel's pill on its connections: `ChannelPill`, an adornment at the label's lead (`inLabelLead`, as a relationship type's pill),
  scoped `forShapes(holding: ChannelProperty.self)` (the connector's kind), one `AdornmentLabel` kept per channel (a tint is equal to itself only);
  zoomed out the skeleton's capsule is its tint; a pill that says more of the connection takes the lead before it and begins with it,
  `ChannelPill.label(of:in:)` (Types' `ValuesPill`: "writes qty 3").
  A plugin that knows something of a connection starts its pill with a sign (`ConnectionSigns`, a list point, owner `.ports`,
  `registrar.connectionSign { connection, context in … }`, the first answer winning: the kit's `+ writes`, a connection that's new): a `ConnectionSign`'s
  character or two, the tint it has where it is all the pill says (a channel left unsaid, a plain connection), and how strong the pill is.
  `ConnectionSigns.signed(_:of:in:)` puts it before any pill that leads the label, Types' relationship pill too.
  What a sign reads besides the connection is told with `editor.adornmentsDidChange(for:)`.
  For VoiceOver the pill's title is a label part of the connection (a scoped accessibility
  contribution of the same plugin: "Arrow, from Checkout to Payment, writes"; none for a plain one).
  Lines stay ink: a person's own color for the connection colors the line and never the pill.
  `Channel.anyKindMayStart` (false by default; the kit's `calls`) has every kind with dots on its sides start connections on it too, `.source`,
  on its dots' sides, after the channels it has ports on (`KindPorts.init`): a note, a frame or a subboard calls an endpoint, though nothing about it opted in;
  a kind with no side dots on a channel (a table, whose keys are on its rows) starts none, nor do the plain dots of one that joins anything.
- **Parts that are no ends** (K14): a part whose `PartFrame.isConnectable` is false (the core's, true by default;
  an API's path-prefix header) shows no port's dots (`PortState.part(of:atViewPoint:)` finds no host row there) and an end let go on it binds the nearest row
  that is one (the core's `frame(nearestY:)` skips it), as ↑ ↓ on a row end step past it.
  `PartName.isConnectable` (the same, from the kind's `parts(of:)`; `registry.isConnectable(part:of:)`, true for a part the shape doesn't list,
  which a binding through a pill names) is what a name goes by: `registry.connection` makes none at such a part and `canvas draw` refuses an edge naming one
  (`cannot_connect`, "heads rows and is no end of a connection"), ⌘L's picker is nil on one (⌘L on a header item or a header's line shakes,
  as a shape with nothing to pick for does) and the picker reads the same.
- **A connection's far end through a pill, for a caller's step** (`ConnectFar.swift`, K14):
  `editor.reachingFarEnds(of:beside:avoiding:in:)` re-binds a connection about to be inserted on the board shown whose ends are on other boards to pills for
  them there (`placePill`: the board's pill for that shape, or that row where it stands alone, else a new one beside `near`,
  landed by its line from the connection's row of `near` where it has one, as every pill a pick puts down from a row is: [placing](placing.md);
  a row that doesn't stand alone stays on the binding through its shape's pill), put down in the caller's transaction;
  nil where a pill can't stand for an end as it is (a private shape).
  LineRows' landing of rows pasted on another board than the one they were cut or copied from calls it for their arrows ([line rows](line-rows.md)),
  so a key comes back through a pill for its table and an endpoint's call through a pill for the endpoint it calls;
  only an arrow whose far end no pill can reach is still "left out".
- **Connections drawn together** (`ConnectionBundles.swift`, K17, E8): `ConnectionBundle`, a provided layout input (`ConnectionBundle.input`, one provider:
  LineRows, the fold's owner, [line rows](line-rows.md)) the connector reads as it lays a connection out: its `role` (`.alone`; `.lead(count:standing:)`,
  drawn once for `count` with the fold line it stands at, a closed header; `.member(lead:)`, drawn, hit, spoken and selected by its lead),
  its `slot` of `slots` among the connections drawn with the same two ends (each bowed apart, a pill on a line of its own;
  but where others fan in at the far end too, whose pills are slid to their rows, each parts from the row on its own instead, its pill after the other's;
  `sharing` is those, in the board's order), its `fans` (`Fan`: an end it shares with connections from one shape at different lines,
  its index of a count in their order along that shape, each coming in at an angle of its own; a marked end, a key's bars,
  is placed among every marked end at that side of its row, whatever shape it comes from, by the row's shape: `column`, how far out its mark stands, `turn`,
  the column its line turns after, in at most `Fan.mostPlaces` (3) places, more sharing one for each mark) its `entries` (the row an end bound to a shape
  written as lines as a whole comes in at), its `landings` (the place of its own an unmarked end from a row has at a shape met whole, whatever the shape's kind:
  a row it draws, or how far down its side; `abreast`, those from the same shape that come in beside it, and `nest`,
  how many of them it goes round) and its `parting` (`Fan`: an unmarked end at one side of a row it shares with connections that go on to other places,
  a row's writes and reads to two tables, arriving and leaving alike, by where those are top to bottom:
  the order their lines leave the row in) and `parted` (those connections in the order their pills stack out from the row,
  the one whose far end is farthest above or below first; Arrows keeps each pill, and a pill slid to its row with no other connection parting there,
  in the row's band: [arrows](arrows.md)) its `loop` (`Loop`: a connection between two rows of one shape, drawn out of its side and back: `around`,
  the connections it stands out past, and `arriving`, where it comes in among the unmarked ends at its end's row,
  as `parting` is where it leaves) and its `run` (`Fan`: its place among the connections between the same two shapes at rows of both,
  top to bottom by where they meet the one on the right, `end` the end at that shape: what a narrow gap turns each at), and `runMarks`,
  the marks that run's connections end with at each of its shapes (`RunMarks`: `ConnectionLooks`' marks and the most nudges any of them stand out,
  by its place in its fan), which the connector keeps the turns clear of (U13), read over the board the run is on, shown or not (review U13-C3).
  A lead has the connections it is drawn for too, itself first (`bundled`), for a pill that says something of them all.
  Which side of a row an end leaves by is `PartSide` (Connections', `PartSides.swift`, pure): `sides` (rows sided together by the boxes at rest),
  `drawn` (with the far end's facing and a shared container's flip, `containerSideRoom`, `containerClearance`),
  `sideRoom` (how far beside a shape with no rows a line has to come from to meet its side) and `entered` (a whole end joined to a row of a shape whose span
  overlaps): the one rule the connector draws by and the bundles pick entry rows by (review R40).
  Nothing is stored; nil is "drawn as ever" (`isPlain`).
  The channel's pill reads it (`ChannelPill.label(of:in:)` through `AdornmentContext.layoutInput`, Adornments'):
  a lead's says "writes · 9" (`ConnectionsStyle.bundleTitle`); VoiceOver hears "9 arrows" (`bundleKind`, Arrows' `AccessibleTraits.kind`).
  `editor.connectionBundlesDidChange(_:)` lays those connections out again and remakes their pills (`adornmentsDidChange`),
  which the provider calls for the connections whose answer moved; `editor.connectionBundle(of:)` reads one. ⌥Tab's arrows from a shape (`connectionParts`)
  leave out a hidden member and select a lead's whole bundle (`selectionUnit`).
  How the connector draws each answer is [arrows](arrows.md)'. ⌥Tab lists a lead as the arrows it draws for ("9 arrows to orders",
  "9 arrows from /orders in orders API": `ConnectionsStyle.arrowsTo(_:)`), a far end that is the shape folded named by the closed header's line the lead stands
  at, not by its own hidden row.
- **A channel on the rows and on the shape as a whole** (`x.partPorts(C.self)` and `x.ports(C.self, sides:)` on one kind: the kit's class,
  whose `calls` go to a method or to the class): one entry of the port table (`Entry.onParts`, `isWhole`; `registry.takesAsWhole` beside `takesOnParts`),
  in one role (`ShapePorts.check` refuses two, since a connection's end is one or the other by where it's let go).
  A drag, a re-aimed end and a moved arrow end at the row under the point, and at the shape as a whole on the line it has of its own (`ShapeGeometry.line`) or
  where it shows no row (`ShapeContext.channelEndIsAtPart(of:on:as:at:)`, what `ArrowPortsPlugin`'s part rule asks; with no point,
  an end put on a shape by keys, the shape).
  Its own dots left and right are at that line's ends (`entries`) and give way to a row's while one shows, as a plain one's do.
  By name (`EdgeChannels`) each end says which; a stand-in for one takes it both ways, and a drop on that pill is the shape, on a row it shows the row.
  PortsTests' `partPortTests`, ArrowPortsTests' `plainArrowTests`, EngineeringTests' `classTests`.
- **What isn't there, made and joined** (`ConnectMaking.swift`): ⌘L's list offers to make the next thing along,
  so a person names what comes next before it's there.
  A kind says what (`ConnectMakings`, a keyed point of `.ports`, `KitSwitched`: `x.connectMakings { words, from, editor in [ConnectMaking] }`, best first,
  never what is there already by that name, "" while nothing is typed; `connectMakings(called:)` says what such words call of what is there (`ConnectCalled`:
  the shapes called exactly so, case aside, and the row called, whole once the call goes on past its name; `words`,
  where people write a name some other way than the list says it, `RefundsService.create` for `RefundsService::create(order)`, looked for too,
  among the rows alone); a making says whether what's typed is the whole of it (`ConnectMaking.isWhole`: a name as a thing of its kind is called,
  or a call written out), and then leads, unless nothing is called so and the words, a call's those it's called on,
  are only the beginnings of words of what's listed (`isFragment`: `Pay` and `OrdersCon.create` are a search,
  `Order` the singular of `OrdersController`'s first word and whole); each is a title, a detail ("with create"), a symbol, its step ("New Class"),
  what is `made` (`.shape(Placement, at: PartID?)`, or `.row(PartID, of: ShapeID, adding:)`, a row put in a shape that's there, on any board) and `goesOn`,
  what has the keyboard next (a class's method; nil gives it back to where the list was opened from, the row whose next thing is typed after).
  Connections names no such kind.
  A plugin may say it for a kind another registers (`PluginRegistrar.connectMakings(P.self)`, switched off with the saying plugin's kit),
  and may make one from a menu of its own (`editor.make(_:from:)`, public): a prompt's answer kept as a note.
  **In the list** (`ConnectPicker.makings`, `Row.making`; 360 wide and its field with it where its source makes things, else 280,
  so a name of a person's own is read whole: `New class SubscriptionRenewalWorker`): in this order: what is called exactly what's typed (`isCalled`:
  for a call the rows of the shape called so that begin with the row typed, or are called so once it's finished; a name alone, the shape),
  the makings that are all of what's typed, what says each word typed (each starts a word of its name or place, a capital after a small letter starting one:
  `says`), the other makings, the looser matches, each run set off by a line, Itself last,
  so `Order.create` makes the class `Order` before it draws to `OrdersController`'s `create`; with nothing typed after the shapes,
  or first in a list a drag opened.
  **Made** (`editor.make(_:from:letGo:)`): the hover let go of where a key opened the list (the keyboard goes on from what's made,
  and a pointer left on its source would light the chain under what's typed), the shape put down settled and joined by the source's kind's own plan (a table
  from a column is its key, `connectPlan`), the connection's release as any pick's, one step of the making's name;
  where nothing can join it the step comes to nothing.
  A row is written first in the connection's own transaction (`ConnectPlan.adding`, through a pill where its shape is on another board;
  a private shape there is made public by the same step, said on its line, `in Ledger · will be made public`, as picking a row of it would;
  one no pill reaches isn't offered).
  It lands where `Surroundings.landing(joinedFrom:of:meeting:)` says ([placing](placing.md)), else as Insert does,
  `ConnectMaking.reach` from what it's joined to (nil: `pillReach`; a state's is wider, for a move's words);
  one that belongs with its source (`staysWithSource`, a state's) stays in what holds that one, which grows down and to the right for it
  (`transaction.grow(_:toHold:inset:)`, as far in as the source is, 16 to 64), what's beside and below moving along, unless it is read-only;
  all of it in the one step, and put back where nothing could be joined;
  and is brought into view with what it was joined from, at once where the release's list is about to open (the host's `popUpWaitingMenu`:
  menu tracking holds the main queue, so a glide would stand still under it).
- **A drag let go on nothing** (`editor.connectionLetGo(_:drawn:at:)`, which Arrows calls, `ArrowConnecting.letGo`):
  where something could be made from what it starts at, the list opens there, hung under the arrow's head, what could be made first,
  the arrow still drawn (the card's `ghosts`, [editor](editor.md)) and nothing on the board; what's picked or made is joined,
  a shape made lands with its near side there, its line level with the point, and Escape leaves the board as it was.
  Not within `ConnectionsStyle.letGoReach` (40 view points) of the dot it came from, nor on a shape it can't end on, nor on Escape: those are a drag given up,
  as every one from a kind with no makings is (a note's).
  Where the one thing there is to make for it says so (`ConnectMaking(isMadeAtOnce: true)`), the drag makes and joins it there
  with no list, as a pick of it would (`connectMakingTests`); with a second making the list opens as ever.
  A departure from data-canvas, where a drag let go on nothing draws nothing.
  CompositionTests' `classShippedTests` hold all of this with the kit's (`KitMakings`, [engineering](engineering.md)).
- **How a connection looks** (`ConnectionLooks.swift`): `ConnectionLooks`, a list point (owner `.ports`, `registrar.connectionLook { query in … }`,
  in the report "connection look"), asked in plugin order, the first non-nil answer winning;
  the plugin that owns what a connection means answers for its channel and nil for any other.
  The query (`ConnectionLookQuery`) is the connection's record, its channel (`ChannelProperty`), each end's `PartAddress` (a shape and the part a row end is at;
  nil for a free end) and the `ShapeContext` to read through; the answer (`ConnectionLook`) an `EndMark` for each end (`none`, `arrowhead`, `one`, `zeroOrOne`,
  `many`; nil: the connector's own, an arrow's stored head), a line width (nil: the connector's) and whether it is faint (`isFaint`: one that's going;
  how faint is the connector's).
  `registry.connectionLook(of:from:to:in:)` asks it; the connector asks it when it works out a connection's geometry and keeps the answer,
  so a read in the answer is a read of the geometry and a change to what was read (a column made nullable) works it out again,
  never per frame ([arrows](arrows.md)).
  `EndMark.cardinality` and `ConnectionLook.cardinality` are the words a mark says ("many", "zero or one"; "many to one"),
  which Arrows add to the arrow's description.
  A connection being drawn by a port's drag has no channel until the release: `registry.connectionLook(…, channel:)` takes the one it will have,
  which the drag says (`ArrowTargeting.provisionalChannels`, set with the end's binding and cleared at the release, never stored on the arrow,
  since a channel restricts what an end binds to), so the marks show as it is drawn.
  Marks and widths are worked out, never stored.
  The kit's is the one answer that ships ([engineering](engineering.md)): its keys' marks, and any connection that goes with a row marked removed faint;
  writes, reads and calls keep the chevron.
- **A channel says which kinds may be at its ends** as data: `Channel.isOnEveryChannel` (default true) is whether kinds with ports on every channel
  (`portsOnEveryChannel`: a subboard) have ports on it too; false for `foreign-key` (Engineering's), so a subboard takes no keys,
  while a stand-in (a reference) still takes it, since what it stands for decides.
  A channel the shapes a stand-in stands for take on their rows (`partPorts`: a table's keys) it takes on its parts too (`KindPorts.standing(for:asRow:)` keeps
  part entries, K10): a connection made by name that names a row through it (`End.takes` with `isPart`: a key to a column through a pill for its table)
  is taken, and a drag ends on one only where the stand-in shows its rows ("The rows a stand-in shows", above);
  a stand-in that stands for one row (`topology.directPart(of:)`,
  a pill for an endpoint) takes those on its own sides, as the row (`PortState.ports(of:)`). ⌘L's picker lists the rows of a shape on another board a pill can
  reach (`farReaches`).
  The rest of that data is `Channel.anyKindMayStart` (above: any kind with dots starts `calls`).
- A shape's arrows are its ⌥Tab parts (`ConnectionParts.swift`, titled by the far row where its end is one, "Arrow to id in customers";
  registered by `PortsPlugin` for every shape, named "arrows"; [selection](selection.md#parts-of-a-shape)),
  listed after the shape's own parts (Selection orders `.connection` parts last, each group in reading order, so ⌥⇧Tab from a shape is its last arrow at once):
  `editor.connectionParts(of:)` reads the connections bound to the shape from Topology's literal edges whose carrier is the connector's kind
  (`registry.connectorKind`; no arrow is named), so an arrow on a stand-in is the stand-in's.
  A part is titled "Arrow to <title>" or "Arrow from <title>" (the other end's accessible name), has role `.connection`,
  sits on the arrow just outside the shape: the first `ConnectionsStyle.partLength` (48) view points of it from where it leaves, or all of a shorter arrow,
  padded by `partPad` (both over zoom), never the half of a long one up to its middle, and pressing it selects the arrow,
  which Return then labels and Delete deletes.
  Outgoing are listed before incoming, each by the other end's position, but Selection puts the whole list in reading order of the rects,
  so the order ⌥Tab walks is by where the arrows leave the shape.
  Arrows stay off Tab ([keyboard navigation](keyboard-navigation.md)).
  A line the connector draws for several, seen from afar, is a part of what it ends at beside these, said and placed as they are
  (`ConnectionsStyle.arrows(_:to:)`, `arrows(_:from:)`, `editor.connectionPartRect(of:from:around:)`;
  [arrows](arrows.md#arrows-seen-from-afar-and-in-a-crowd)).
  ConnectionPartsTests hold it.
- A connection's part lights its arrow whole while it has the focus (`ShapePart.lights`, U1: T7 panel 4), besides the ring at the end it leaves from.
- The picker's host (`ConnectPickerHost`) also says `isOpen(on: shape)` (⌘L pressed again, in its field, for the shape or one of its rows does nothing:
  Connect returns before it ends editing), `isPicking` (a pick has closed it and not yet made its connection:
  what the keyboard's return can tell a pick from Escape by), `open(on:returningKeyboardTo:didPick:)` (`didPick` hears whether a pick made a connection,
  nothing for Escape) and `connectsEditedRow` (set by an editing view that has rows: Connect, from the menu bar as from the key,
  opens the picker on the row with the caret).
  A shape listed for its rows alone (a table with no primary key, whose columns can be picked and which can't as a whole) is left out of the list but its rows
  are in it, the source's own other rows too (`ConnectPicker.reachesRows(of:)`); a pick of the source as a whole from one of its rows is Itself only where the
  kind admits it.

## Testing

- Looks: ArrowsTests' `endMarkTests` and `lookTests` (`LevelCurveTests.swift`, a fixture's look over rosters: the marks drawn, outlined,
  zoomed out and laid out again by a change to the row; the look's width as the registry's `lineWidth` and a tinted cover),
  EngineeringTests' `keyLookTests` (the kit's answer), CompositionTests' `keyLookShippedTests`.
- ⌘L's picker on a row and the kit's picks (`KeyPicks`) are held in CompositionTests' `typedKeyShippedTests` ([engineering](engineering.md)),
  and its keystroke over 5,000 rows in BenchmarkTests' `rowCatalogBenchmarks`.
- CompositionTests' `connectPickerShippedTests` (`ConnectPickerShippedTests.swift`, over the nested file in a board window with the app's menus:
  `NestedWindow`) hold the picker: ⌘L on one note opens it with the keyboard, named "Connect from Note",
  listing the notes and subboards of every board and Itself last, and on two Connects at once; typing narrows it, two alike say their places,
  a word that finds nothing leaves it empty; Itself is the loop in one step with the hooks heard once; a pick on the board shown draws the arrow with no pill;
  a pick on another board puts a pill beside the note and the arrow in one Undo, and a second reuses the pill;
  a private far note is listed `will be made public`, made public in the step and private again by the Undo;
  a pick refused at the step (a far shape locked and private after the list was drawn) shakes with no step and no pill,
  one Undo and one Redo of a far pick give back the pill, the arrow and the shape made public,
  a locked private far shape and one on a board that takes no writes are not listed, ⌘L pressed in the open picker changes nothing and Escape leaves no card and
  no list, a commit while it is open keeps the highlight and one that deletes its shape closes it, Connect To… from the Shape menu gives the field the keyboard,
  ⌘L in an arrow's words leaves the edit, a plan's changed near end is the arrow's and its changed far end refuses;
  a `ConnectPicks` fixture's refused pick shakes with no step, its plan names the step, writes first and leaves picks out of the list;
  ⌘L in a note's words ends editing and opens it; and the key walk (⌘L in, ↓ and ↑ cycle and undo each other, ⇧Tab and the pages,
  typing and Delete change no board and no tool, the card and field named, Escape and ⌘. back to the canvas and the selection, Tab picks).
  `benchmarks.md`: `connectPickerKeystroke`.
- PortEdgesTests' `connectTests` (`ConnectTests.swift`, over `edgesEditor()`: tiles take the wire, cards dot the pipe) hold Connect: the key and title,
  a tile to a card on the wire from the one selected first, one step, the selection kept, undo; a card to a tile (no channel) and a glossy tile refused,
  shaking, no step; three or none selected and the key going on, and one selected joined to itself,
  on the channel its dots and ports share (a glossy tile refused, shaking, no step), all in a list without the picker.
  CompositionTests' `connectShippedTests`: two notes on `note-link` with ⌘L, a second bent apart, a note to a subboard, a frame refused,
  and Connect with ⌘L in a right-click on two notes and Connect To… on one.
  `connectTests` also holds the hook: it runs once, after the commit and inside the Connect step, and not at all for a refusal.
  CompositionTests' `ConnectParityShippedTests` (over the first minute's notes) hold that with one fitting type ⌘L gives the arrow,
  type and fields a port's drag gives, in one Connect step, and with several the list pops at the arrow with the first highlighted and Escape leaves it plain.
- Containers (frames' rules, over CanvasTesting's `Paddock`, `PaddocksPlugin`: a box that holds shapes, hit as a frame is, only on its edge while it holds any):
  PortsTests' `containerPortTests` (`ContainerTests.swift`, a paddock with ports on the wire on its right,
  bottom and left and a box in it whose left dot is on its edge) hold its dots shown from its edge and near it, none on its top,
  gone deep inside among what it holds (and an empty one's from anywhere inside); a press on its edge 8 points from its own dot or the box's moving the paddock
  with no connection begun, the box's dots kept up meanwhile, the dot's reach whole off the edge, and its disc pressed on the edge;
  and `channel(of:endingAt:)` nil for the paddock from the box and for the box from the paddock, `mayConnect` either way round.
  ArrowPortsTests' `containerEndTests` (`ContainerEndTests.swift`, a paddock right of B holding a box and a disc) hold an end let go in its empty inside or on
  the disc ending on it, clipped at its edge, and on the box on the box; the box's drag let go in the paddock and the paddock's on the box drawing nothing;
  `registry.connection` refusing the pair either way round, on the wire or none; a re-aim into it binding, but for the box's arrow;
  and an arrow a move nested staying bound until moved alone, when both ends let go.
  CompositionTests' `portsShippedTests` hold the shipped frames (dots on the right, bottom and left in the frame's gray, none on top,
  gone in among what it holds; a frame's drag to another frame on `frame-link`, let go in its empty inside or on a note in it; a frame and the frame it holds,
  and a frame and a note, drawing nothing; a subboard's drag outlining a note and a frame, and released over the frame on `frame-link`),
  `connectShippedTests` ⌘L (two frames and a subboard to a frame on `frame-link`, a frame and the frame it holds refused and shaken, no step),
  and `commandLineTests` `canvas draw` (two frames and a subboard to a frame on `frame-link`, a note and a frame `no_channel` saying `a frame on frame-link`,
  a frame and a note in it `cannot_connect` either way round, `channel: none` too).
- For ports, PortsTests use fixtures only, and no arrow: `portsHarness` installs Keyboard, Selection, Topology, the fixtures, Ports,
  `channelsPlugin` (boxes have ports on its `Wire` channel, `sides:` and `role:` as a test asks,
  discs on `Pipe`) and a recording connector over CanvasTesting's `Tag` (`connectorPlugin(ConnectionLog())`: `begun` lists each `Connection`,
  its session records each drag in `drags`, and `canConnect` and `draws` refuse; its family is `Hookup`, and `edgeTests` hold connections as edges).
  A 200 × 100 box at (100, 100) (`boxFrame`) has its dots at `topDot`, `rightDot`, `bottomDot` and `leftDot` at zoom 1.
  Move onto a dot before pressing, as a user does (`h.hoverDot` comes from the shape's middle): dots draw only while `editor.pointerOverCanvas` is set.
  PortsTests' `standInPortTests` hold `portsOnEveryChannel` and the instance ports over `relayHarness` (a `Relay` fixture that stands for the shapes it cites
  and has ports on every channel on its left and right, a `Hub` whose wire only starts connections, and a `Junction`, from `junctionsPlugin()`,
  with ports on the pipe and then on every channel, as a subboard's: one kind, several, none, re-pointing, a deleted target and its undo,
  a connection from a box ending on a relay for a box and not on one for a disc, a relay for a junction having `[pipe, wire]`,
  the pipe's gray dots and a drag ending on another junction on the pipe, several kinds in the first's order, the faint outlines,
  and the registry's lookups by `standingFor:`: one kind's channels on the relay's own sides, a hub's wire that only starts, several kinds' shared channels,
  `connectionChannel` with a stand-in at either end and a side named); ArrowPortsTests' `standInArrowTests` the arrows (`PortBoard(more: [relaysPlugin()])`:
  a port drag ending on a relay or not, an end re-aimed onto one that takes its channel, onto an empty, non-taking or source-only one,
  an arrow on no channel binding anywhere, bindings kept when re-pointed, a moved arrow keeping both ends);
  PortsTests' `standInPortTests` also hold the kept ports' upkeep (`standingPortsKept`: let go of with the shape deleted here,
  with a board taken that isn't shown, and with a file put in place on the board shown or another; a move and leaving a board keep them);
  CompositionTests' `referencePortTests` and `referencesShippedTests` the shipped Reference (drag from a note ending on a pill for a note and not on one for a
  frame, a pill for a subboard drawn with the subboard's dots and its links both ways, re-aiming onto empty, missing, private and non-taking pills,
  the mismatch glyph and panel line, an arrow drawn into a pill reading as into the original in Topology, a query and the table of contents).
  ArrowPortsTests draw real arrows between fixtures on a `PortBoard` (boxes A and B where the POC's first two welcome notes are, taking `Wire`,
  and a disc C below B taking `Pipe`; `board.connect(to:speed:release:)` hovers A and drags from its right dot, `aRightDot`, at `fast` or `slow`),
  and read `board.arrows`, their bindings and their `ChannelProperty` (`arrowEdgeTests`, their edges).
  PortsTests' `portsBoardTests` hold a locked subboard's board (`portsHarness(…, more: [PocketsPlugin(), FreezingPlugin()], file:)`):
  no dot hovered or drawn there and no connection begun by a press where one would be, the dots back once thawed,
  and a lock landing above while the pointer is on a dot (nothing drawn though the pointer hasn't moved, none hovered once it does);
  ArrowPortsTests' `connectionDragTests` the drag that began as the lock landed (no session, no arrow, the board as it was).
  CompositionTests' `portsShippedTests` hold the shipped ports on real notes and subboards: their dots (all four sides, each in its channel's color),
  a drag between each pair (a note to a note or a subboard, a subboard to a note or a subboard, each on the channel the shape it ends on takes;
  a subboard to a frame draws nothing), the shapes that take a link outlined while one is drawn,
  and an arrow's end re-aimed (a `note-link` onto a note or a subboard and not a frame, a `subboard-link` onto a subboard and not a note).
