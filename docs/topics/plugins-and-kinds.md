# Plugins, the registry, kinds and capabilities

Plugin values and the frozen registry; a kind, its stateless definition and its capability protocols;
what a translating or placing session does with what it moves.

Related: [properties and schemas](properties-and-schemas.md), [editor](editor.md), [editing](editing.md), [selection](selection.md), [drawing](drawing.md),
[boards in a file](boards-in-a-file.md), [containers](containers.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Four nouns](../plugin-system.md#four-nouns), [Your first plugin](../plugin-system.md#your-first-plugin),
[A vertical plugin](../plugin-system.md#a-vertical-plugin), [Tools and sessions](../plugin-system.md#tools-and-sessions),
[Capabilities](../plugin-system.md#capabilities), [The registry](../plugin-system.md#the-registry).

## Architecture

- A plugin is a value (`CanvasPlugin`; a `ListedPlugin`, one with an `init()`, when the product's list names it, as every shipped plugin is:
  the list is `Package.swift`'s table and each plugin is made by its name, [build](build.md), What ships) that registers into a frozen `Registry`,
  which refuses a plugin list with a duplicate plugin, a contribution whose owner isn't installed or whose kind nobody registers, or two claims to one key.
  A rule spanning a point's contributions that keys can't express goes in that point's `static func check(_ registry:)`,
  which throws `RegistryError.invalid` or any error (reported as `invalid` for the point; the core runs it without knowing what it checks).
  A kind is its props type (`static let kind`, defined by its list of properties); its behavior is a stateless `ShapeDefinition` (only `render` is required for
  box kinds, and `geometry` drives hit testing and outlines); more comes from capability protocols (`Editable`, `CustomTranslation`,
  which moves a kind by its own rules through `beginTranslation` when a `TranslatingSession` moves it, `PaintOrderAnchored`, `DerivedProps`,
  whose `derive` puts what follows from the rest of the props in step, as the kind's setters would, in a shape made from properties,
  `registry.shape(_:properties:)`, or given some of its own, `shape(_:setting:)`, and in one handed to `registry.derived(_:)` with nothing set (`canvas draw`'s
  width alone, `size: 300x`, at the new width): a note's height, from its text, `CustomSkeleton`: `renderSkeleton`,
  drawn in `render`'s place zoomed out (below the editor's `skeletonZoom`, 35%) but for the shape being edited,
  fills and greeked text bars (`context.fillSkeletonText`, as long as their text's columns, `SkeletonText`), no text,
  shadows or pictures of its own (a picture only through `RenderContext`, a subboard's board preview), reading the shape, its kept geometry,
  `context.zoom` and what its plugin already keeps of the shape if it's there, never parsing or laying out text (a paragraph's lines are counted,
  `SkeletonTextBars`), and outlined there by its kept geometry, as a kind without one is (drawn as the default skeleton, its geometry in gray,
  `context.drawSkeleton(of:color:)`), unless it adopts `CustomSkeletonOutline` (`skeletonIndicatorPath`, its outline there, nil for its kept geometry's:
  an arrow's arc and its heads; found once, so no other kind's shape is asked), `StrokedShape`: a kind drawn as a line, an open shape,
  says how wide its line is (`lineWidth(of:in:)`, in world units: an arrow's `ArrowStyle.strokeWidth`), so the core covers a tinted outline of it,
  drawn in full, as wide as the line is on screen and a point more rather than striping it (`Outlines.tinted`, [drawing](drawing.md); found once,
  `registry.strokedShapes`, and `registry.lineWidth(of:in:)` for what decorates along a line), `ShowingShapes`:
  a kind whose shapes show another shape of the file in their place, drawing it with `RenderContext.drawShape(inFile:through:standingIn:)`,
  says what it shows now (`shownShape(of:in:)`) and where (`shownTransform(of:in:)`, from that shape's world units into its own board's),
  so the core finds it under a point (`editor.shownShape(at:in:)`), places it (`editor.shown(through:)`,
  `placement(of:through:)`) and edits it there (`editor.beginEditing(_:through:)`); found once, `registry.showingShapes`;
  References' mirror is the one shipped ([drawing](drawing.md), [editing](editing.md), [references](references.md)); and `BoardOwning`:
  each shape of the kind owns a board, a subboard, with nothing to implement; [boards in a file](boards-in-a-file.md); and `ShapeContaining`:
  each shape of the box kind holds shapes on its own board, a frame, with nothing to implement; [containers](containers.md)).
  Escape on a `TranslatingSession` puts back only what the drag moved (a box's origin; a `CustomTranslation` kind's whole record from before its begin),
  so a plugin's write to a shape while it moves (a model's answer landing) stays.
  A `TranslatingSession` carries what a container it moves holds, read-only or not (in `TranslationStart.ids` too),
  outlines past the drag threshold the container a drop would go into (the hint, never a read-only one),
  and on a release past the threshold settles what was dropped (`Transaction.settle`, a container dropped taking in what it lands on) in the press's step (`end`
  runs before `undoHistory.pressEnded()`), gliding what's nudged; a read-only container refusing the drop sends what was dragged back,
  gliding from where it was dropped, and the press leaves no step.
  A shape just placed (`editor.place`), or shapes placed together (`editor.placeLater`, [editor](editor.md)),
  follows the pointer while the press that placed it lasts, whatever its placement (`place(_:in:)` puts one down with a given frame, as with no press under way,
  never following: what a tool that draws its shape's rect puts down at the release, the Frame tool; nor does one pressed down in a line,
  [containers](containers.md)) (`PlacingSession`, a `TranslatingSession` inside),
  settles on the release (at once, in the same step, placed with no press; refused by a read-only container, it's taken away and the container hears it,
  `didRefuseChanges`), an editing placement's shape is edited on the release, unglided, and Escape before that takes the shape away and puts back what the undo
  participants kept before the press (what was selected), so the press comes to nothing; placed with no press, an editing placement's is edited at once.
  An editing placement says its shapes' least size as any does (`editingPlacement(size:minimumSize:props:)`),
  and `unedited()` is the same one whose shape is left selected, for one with nothing left to type (a database named before it's put down).
  Every kind the app ships a tool for lands with the keyboard in its own words (CompositionTests' `makingShapesShippedTests`, which a kind that doesn't fails):
  a kind with a title and nothing else to type adopts Titles' `NamedAsPlaced` ([titles](titles.md)).
  A placement may be `settled()`: put down with nothing selected or edited, the tool kept,
  settled into the container it lands in as any is (Types' `newType` makes a type note that way beside the shape whose line named it,
  so the line keeps the keyboard; CanvasTests' placement tests hold it).
  A placement may say the smallest its kind's shapes are drawn (`placement(size:minimumSize:props:)`, `Placement.minimumSize`, zero for none),
  the one place a kind says it: a tool that draws its shape's rect keeps to it (the Frame tool's drag),
  the kind hands it to its resizing (`resizable(minimumSize:)`), and `canvas draw`, which places by `registry.placement(for:)`,
  refuses a `size:` under it ([command line](command-line.md)); a note's placement says none, so draw still draws one smaller (a badge in a zone),
  and its resizing has a minimum of its own (`StickyNote.minimumSize`, 80 by 52).
  Selection declares two more: `HandleProviding` (handles on the only selected shape), and `BrushHitTesting`,
  which the marquee asks only when it overlaps a shape without strictly containing it (default: `ShapeGeometry.isHit(byBrush:)`, from `geometry`).
  Behavior intrinsic to a kind is a capability; behavior any plugin can add is an extension point.
  A kind's placing tool (`x.tool(label:systemImage:placing:)`) also gives it an item in the Insert menu (`CanvasCommand.insert`, the core's,
  [editor](editor.md)) and one in a right-click's menu on empty space, put down at the click ([context menus](context-menus.md), New),
  and the kind may say how its shape is made beside one shape by Insert (`x.madeBeside { made, neighbor in … }`, one a kind).
  What a person puts down may be another size than what a program makes (a note's square): the tool says both, `tool(…, placing:, making:)`.
  `registry.placement(for:)` is then the program's (`canvas draw`, a new type), and `registry.placementByHand(for:)` the person's,
  for a plugin that puts one down for a person with no tool (a mention's New note, `/bulk-create`); the same one where the tool gives no `making`.
  A kind with no tool at all may still give a placement, `x.placedWithoutTool(placement)` (`CorePoints.Placements`, one a kind,
  refused for a kind a tool places, switched by a kit as a tool is): no toolbar button and no Insert item, but both lookups answer it,
  so `canvas draw` draws one, a mention can make one, and ⇧↩ beside one of the kind puts one down (`editor.insertBeside`).
  One that is `onlyByPrograms()` is for programs alone: `placement(for:)` answers it, `placementByHand(for:)` doesn't, and ⇧↩ beside one
  goes by the claim as beside a kind nothing places (a calendar's day, which is nothing until it's said which day, with nowhere for a person to say so).
  The other way round, `onlyByHand()` is for people alone: its tool puts one down and `placement(for:)` is nil, so `canvas draw` makes none
  (the GitHub kit's field, where a person says what they want, which an agent names).
  One that is `atOnce()` is put down as its tool is picked, clear of what's there, in the middle of the view (`editor.setTool`), with no press on the canvas:
  the tool that was current stays, and the lock has nothing to hold.
  A tool whose mark no SF Symbol is gives a picture of its own (`image: ToolImage { … }`, a template image), for its button and its menu items
  (`ToolDescriptor.picture`); `systemImage` still stands for it where only a symbol's name goes.
  A plugin that puts down a record it built makes its placement from the kind's: `placement.mapping { record in … }` (the record each shape is made as,
  the kind staying) and `placement.sized(_:)`, beside `setting(_:to:)`, since `Placement.init` is the core's;
  and reads one added value by its key as JSON with `record.addedJSON(for:)` (PlacementHelperTests).
  Where a placed shape lands, a plugin may write it to suit the place (`registrar.placementFit`, in the placement's step, settled again after),
  then the kind itself (`x.placementFit`),
  and a placement says whether that may make it another kind (`Placement.kindIsOpen`, opened by `openingKind()`, kept by `mapping`, `sized` and `setting`:
  a double-click's, never a tool's); a place may refuse what comes into it (`registrar.admission`): [editor](editor.md), [containers](containers.md).
  Conform to `ShapeDefinition` (and capabilities), `Tool`, `Session`, `EditorService`, `MentionScope`,
  `TransformChannel` and any extension point that implements `check` or `summary` (how the registry's report shows a contribution) in an extension:
  only there does the compiler flag a near miss on a defaulted requirement.
  `registry.memo(_:_:)` keeps a value a plugin works out of the registry once per `Hashable` key (the registry never changes; main actor):
  what a per-shape or per-frame question would otherwise rebuild, as `contributions(to:for:)` maps its array afresh on each call.
  It keeps a table for each key type and value type, found by the table's own type, so an ask hashes its key as it is;
  one dictionary of every key boxed as `AnyHashable`, each value cast out of `Any`, cost 0.5 to 1.6 µs an ask,
  more than most of the values took to make (`kindTint(of:)` and Colors' `isColorable` were three quarters of what a board's preview paid a shape for its tint).
  A plugin gives one for a kind another registers as `registrar.placedWithoutTool(Kind.self, size:) { Kind() }` (a skill's files).
- `registrar.insertsBesideByDefault(tool)` (the core's `CorePoints.InsertBesideByDefault`, one claim,
  the tool must place a shape) is the tool ⇧↩ puts a shape down with when the selection is no one kind a tool places (StickyNotes claims its Note tool:
  [editor](editor.md), Insert beside).
- `registrar.enclosesByDefault(tool)` (the core's `CorePoints.EncloseByDefault`, one claim, the tool must place a kind that holds shapes) is the plain region
  a plugin puts round shapes it makes that belong together (Frames claims its Frame tool: [editor](editor.md), Insert beside).
- A contribution is for one kind (`.kind`, what a `ShapeRegistrar` stamps), for every kind (`.any`),
  or for the kinds a scope names (`ShapeTarget.holding(PropertyKey)`: those that hold an added property, opted in however; `.adopting(ShapeCapability)`:
  those a capability picks), which the registry resolves to kinds as it's built (`resolveScopes`, last, once the property table is:
  `.holding` as `optInEveryShape` expands, `.adopting` by asking each capability's test once a kind),
  so `contributions(to:for:)` hands a horizontal only what reaches the kind, its own first, then those for every kind and those whose scope reaches it,
  each in plugin order (`contributions(to:reaching:)` says where each came from), and a horizontal filters nothing.
  `registrar.forShapes(holding: P.self) { scope in … }`, `forShapes(adopting:)` and `forEveryShape` hand a `ScopedRegistrar` (the core's, `ShapeScopes.swift`:
  it stamps its scope as a `ShapeRegistrar` stamps its kind), which each horizontal extends with its face for other kinds' shapes (Adornments' `adornment` and
  `adornments`, TableOfContents' `contentsMark`, Find's `findableTexts`, DetailPanel's `details` and `detailStatus`, Validation's `validate`,
  Topology's `edges`, Titles' `titlePillLook`, SlashCommands' `slashCommands`, ContextMenus' `contextMenu` and `contextMenuForCanvas`,
  the last a scope's items for the canvas, only in a menu whose every shape it reaches), so a feature says once which shapes it's on:
  `registrar.forShapes(holding: LockedProperty.self) { lock in lock.adornment(LockChip.self) { … }; lock.contentsMark { … };
  lock.contextMenuForCanvas { MenuItem(command: .lock, …); MenuItem(command: .unlock, …) }; lock.slashCommands { SlashCommand("lock", command: .lock) } }`.
  `registry.reaches(target, kind)` says whether a contribution's target is for a kind (its own, every kind's, or a scope's that reaches it),
  for a reader that keeps contributions for many kinds together and picks among them for a set of shapes (ContextMenus' items for the canvas).
  A capability (`ShapeCapability`) is a protocol a definition adopts (`ShapeCapability((any BoardOwning).self)`, "adopting BoardOwning",
  or `forShapes(adopting: (any Editable).self)`) or a fact about kinds that the module owning it states once,
  by the phrase the report shows and that names it (the core's `.box`, "with a box", and `.namingShapes`; Titles' `.titled` and `.titlePill`;
  Mentions' `.mentionText`; Types' `.showingFieldValues`; Reordering's `.restackable`, "painted in document order";
  and one Transform's sugar makes for each target, "that can turn into subboard"), its test reading the kind as the registry has it (`RegisteredKind`: `kind`,
  `definition`, `registry`, `holds(_:)`, `adopts(_:)`; `registry.registeredKind(_:)`) but never the contributions to a point that has scoped ones (a
  precondition: those are what's being worked out); `forEveryShape` is `.adopting(.everyKind)`,
  for what every shape has by its nature (Validation's schema rule, its dots and Issues tab, Neighbors' Connections tab), never a feature kinds opt into.
  A point says which targets it takes (`ExtensionPoint.scope`, a `PointScope`: `.anything` by default; `.scoped` for a face on other kinds' shapes,
  which refuses a contribution for every kind with no scope, `.any`; `.kinds` for one kind each, BoardKinds,
  MentionScopeJoins and Transform's TransformSources and TransformTargets, which refuses a scope and every kind),
  and the registry refuses a scope by a property no installed plugin declares and, on a keyed point,
  two contributions that reach one kind and claim one key there (`uniqueKeys` asked as if for that kind; a kind's own may,
  as it takes the place of the rest wherever a point keeps the first).
  The report names each scope: `adornment LockChip last → every shape holding locked`, `/lock /unlock → every shape holding locked`,
  `findable title → every shape with a title`, `ValidationRules → every shape`.
  CanvasTests' `scopeTests` hold it over fixtures (`Gilt`, a property boxes hold; `Faces`, `KeyedFaces` and `PerKind`, a point of each scope; `.round`,
  a test's capability, which counts its asks), `reaches` among it.
- Order (the core's, `Sources/Canvas/Plugins/Order.swift`): where one of a set of things goes among the others shown with it,
  said beside them rather than by a number.
  A point that orders things declares the protocol its things adopt, a type each (`DetailTab`, `MenuGroup`, `Adornment`, `MenuBarSection`,
  each refining `SendableMetatype` so a type's order can be read from any thread), with the requirement `static var order: Order<Self>` (`.natural` by default),
  and gives `Order` the sugar that names another of its things (`extension Order where Subject: DetailTab { static func before(_:), after(_:) }`),
  so a tab is placed only beside a tab, and a thing names only what its module imports.
  A thing says `.first`, `.last`, `.before(X)` or `.after(X)`, or nothing: `OrderRule.arranged(_:by:)` starts from the order the things first appear in (as the
  point gathers them: a kind's own, then the rest in plugin order), puts the first ones before the rest and the last ones after,
  and puts one placed beside another right beside it (several beside one in the order they appear, and so on down);
  one placed beside a thing that isn't among them (its plugin isn't installed, or it isn't shown there) goes where that thing's own order puts it (read lazily
  from its type, `OrderAnchor`), after the things of its kind that are.
  So two things that don't know each other are ordered by where they first appear, or against a thing the point gives for both to name (ContextMenus'
  `ActionsMenuGroup`, which no item is in, so it comes after every group right after a kind's own, and Transform's group after it, after Mentions').
  Each point's `check` refuses things placed beside each other in a circle (`OrderRule.cycle(from:)`, named as each says it, `RegistryError.invalid`),
  and the arrangement never drops one; the report says a thing's order where a contribution names it (`ShapeDetails in Schema after Connections`,
  `adornment LockChip last`, `CanvasContextMenu in StateMenuGroup before SelectionMenuGroup`).
  It replaced the bands of numbers each of the three points had (0 a kind's own, 50 a feature's, 100 shared, 300 a state), and the menu bar's orders,
  whose hundreds were the lines between its sections: a menu bar section is a `MenuBarSection`, and an item is placed by an `Order<CanvasCommand>`,
  which names the item that runs a command (an `OrderAnchor` of a command, whose own place is its declaration's: the registry follows those to refuse a circle,
  `OrderRule.cycle(from:rule:)`), an item that runs none named by nothing (`arranged` takes a nil anchor, a thing of its own) ([keyboard](keyboard.md),
  the menu bar).
  CanvasTests' `orderTests` hold it over fixture tiles; each point's tests hold its sugar, its check and its report.
- A plugin may join a kit (`registrar.join(K.self)`, [kits](kits.md)): a named set of shipped plugins a file turns on or off as one (File ▸ Kits).
  While its kit is off in a file, what it gives a point a kit switches (`KitSwitched`, a marker: the core's tools, commands and key hints, Keyboard's keys,
  SlashCommands' two points, ContextMenus' two, Selection's double-click and Clipboard's paste readers) is left out there,
  those points read through the editor (`editor.contributions(to:)`, `(to:for:)`, `(to:reaching:)`), and everything else it gives stays:
  the registry is still built once with every plugin and frozen.
  A point that adds a new kind of way in conforms to `KitSwitched` and is read through the editor; the report says `kit <id>` first on a member's line.
- A kind's label (`registry.label(of:)`, a `KindLabel`) is what it's called and its symbol (what it declares, `x.label(_:systemImage:)`, one per kind;
  else its placing tool's; else its id, with no symbol), and its tint (`x.tint(_:)`, one per kind, the report's `tint → sticky-note`;
  nil for a kind that declares none): its symbol's color wherever a shape is listed on a neutral surface, so a kind has one color in every list.
  A shape that has a color of its own is listed in that: `registrar.shapeTints { record, editor in NSColor? }` (a list, in plugin order,
  asked of one shape at a time; Colors gives a shape's own color's `solid`, else that of the color it's given (a type's, to its notes),
  as a dynamic color the book keeps, so two asks are the one color, and nothing for a shape drawn in its kind's default:
  a default-yellow note is listed as it was) and `editor.tint(of: record)` (a `ShapeRecord` too) is the first a plugin gives, else the kind's;
  `editor.ownTint(of:)` is the plugins' alone, for a list that works out the kind's once a kind.
  The report says it as `shape tints`.
  It is asked per row shown, never per frame for every shape, and every list asks it as it makes or draws a row (Find's rows, Jump To's, Mentions' appearance,
  so the `@` picker, a pill on a neutral surface and what References and the Connections tab take from it,
  the table of contents' rows through `ContentsContext.color(of:)`, Neighbors' lists, the reference panel's matches);
  a board's preview asks it once a shape as it's built, and draws the shape's silhouette in it, quieted toward the preview's gray (`BoardPreviews.tint`,
  which the editor sets to `tint(of:)`: [drawing](drawing.md)).
  A shape's tint changes by a commit that names the shape, which each list hears as it hears a rename; one that changes with no commit to it (the file's colors,
  a type's color its notes take) is told with `editor.shapeTintsDidChange()` (the plugin that gives tints calls it:
  Colors from `book.onChange` and `inheritedColorsDidChange()`), which every service hears as `EditorService.shapeTintsDidChange(in:)` (defaulted),
  and a list that keeps what it shows makes it again there; the boards' previews hear it first (`boardPreviews.tintsDidChange()`) and are built again as they're
  next drawn, each drawn as it was until then.
  Shipped: a note's yellow (`NoteStyle.tint`), a subboard's indigo (`SubboardStyle.border`), and a frame's gray (`FrameStyle.tint`); a type is a note,
  so its color is the note's.
  A row in the table of contents says its own color (`ContentsLabel(color:)`, from `context.color(of: shape)`).
  CanvasTests' tintTests hold the point (the first plugin that answers, the kind's otherwise, none,
  the services told) with CanvasTesting's `Frozen` flag standing in for a color a shape holds; every reader's tests do the same with a contributor of their own.
  CanvasTests' RegistryTests hold it: with a declared label and with a tool's, none for a kind that declares none, and a second tint for a kind a conflict.
- `LaidOutBox` (a capability of a box kind, `laidOutSize(of:in:)`) is a kind whose shapes are laid out at another size than the box they store,
  larger or smaller, by what their layout inputs say (a note with rows no record holds; a relationship type drawn as a pill): its geometry,
  indicator path and `Editable` editing frame default to `context.frame(of:)`, the stored origin at the laid-out size,
  as the kind answers it (finite and above zero on both sides, else the box); a kind that answers an anchor too (`laidOutAnchor(of:in:)`, default (0,
  0)) has the point of the stored box it names, in unit coordinates, kept where it is as the box takes the size ((0.5, 0.5): drawn about the middle of its box,
  growing and shrinking both ways), kept with the size (`LaidOutSize`), and whatever places a shape by the frame it is laid out in writes the box that puts the
  frame there (draw's `ShapeItem.roomOffset`); conform in an extension, like the rest.
  If Swift calls those defaults ambiguous against the box kinds' own, the kind writes the one-line methods.
  A kind that is one is not resizable unless it takes a frame its own way (`CustomSizing`, next): Selection leaves it out of the kinds that show handles,
  so none shows on its stored box under a larger shape or past a smaller one.
  A kind that holds shapes (`ShapeContaining`) can't be one (the registry refuses the list: `x holds shapes, so it can't be laid out past its box`),
  `registry.isLaidOutBox(kind)`; the layout, what the core keeps and what lets it go are in [the editor](editor.md).
  CanvasTests' `laidOutTests` hold it with CanvasTesting's `StretchesPlugin`.
- `PointedShape` (the core's too) is a kind with places a pointer tells apart that are no rows of its shapes: a skill's page's sections and linking lines.
  `editor.hoveredRow` finds one where the kind's geometry says (`ShapeGeometry.parts`, `isConnectable` false), and `Registry.pointedRows(of:)`,
  `standsAlone(part:of:)` and `accessibleName(of:)` take them with the rows; `parts(of:)` answers nil, so nothing else hears of them
  (no row in a list, a pill, a mention, a script or a port).
- `PartedShape` (a capability, the core's, `Capabilities.swift`; the model in `Model/Parts.swift`) is a kind whose shapes have parts other shapes may one day
  address, its rows: `parts(of:)`, pure, from the record, gives each part's `PartName` (its `PartID`, the shape's own id for it,
  written as a UUID string and kept by a copy; its whole name; its kind word, "Column"; its lead, a symbol,
  a chip's word and its color (`PartLead.chip(_:fill:)`, Palette's `RGB`, white words on it: an endpoint's method,
  which a pill for the row draws as the row does) or none; whether it stands alone, `registry.standsAlone(part:of:)`: what a pill may stand for,
  the pointer hovers as itself and a walk goes from and to, which a kind says to queries too, `registrar.queryPartNames(of:standAlone:_:)`:
  [queries](queries.md); and whether it is read with its shape though it does, `isReadWithShape`,
  for one whose name says little away from it (a class's method): `name(in:)` is what any part is called elsewhere, `RefundsService.create`, `customers.id`,
  `POST /orders`), the one source of rows a picker, a pill, Find and VoiceOver will read; where each is drawn is the kind's geometry's,
  `ShapeGeometry.parts` (`PartFrames`: each `PartFrame`'s id, rect as wide as the shape at the row and whether it's shown,
  a part folded away standing where its fold shows it, and whether it's an end a connection may be bound to, `isConnectable`,
  true but for a part that heads rows (a path prefix's header: no port's dots, and `frame(nearestY:)`, what an end let go on the shape binds, skips it);
  looked up by id and by the nearest shown across a y; `shownFrames`, the shown ones in reading order, is what a search by height halves, `shownFrame(atY:)`,
  since a hidden part's rect is a line another part has), worked out with the rest of the geometry, so a row moving,
  the shape moving or a fold's layout input redoes it.
  `PartAddress` is a shape and maybe one of its parts, which a binding holds (an arrow's end at a row: [arrows](arrows.md)).
  `registry.partedKinds` and `registry.parts(of:)` read it.
  `isAllItsOneRow` (defaulted false: the endpoint kind's shapes are each their one row, `PartName.isItsShape`, so what draws the shape as a whole as that row,
  a mention or a pill, asks the kind and reads no parts of a table's or an API's), `registry.isAllItsOneRow`.
  `removing(_:from:)` (defaulted to nil: a kind that doesn't take its parts out by id) gives the record without those parts, and `registry.removing` reads it,
  for a writer that deletes a row by id (draw's `delete "orders".x`, which hands the parts to `removeParts` after: [shape references](shape-references.md)).
  The engineering kit's table and enum adopt it ([engineering](engineering.md)); CanvasTests' `partTests` hold it over CanvasTesting's `Roster`
  (`RostersPlugin`: a row a name, a crown before the first, a row folded away at the last shown).
- `TakesBoundShapes` (a capability of any kind, the core's, nothing to implement: a kind adopts it in an extension) is a kind whose shapes take the shapes bound
  to them (`ShapeReferencing`: an arrow's ends) along: deleting one deletes them (`Registry.takingBoundKinds`, `Transaction.takeBound`, in the delete's cascade,
  [boards in a file](boards-in-a-file.md)), but a read-only one, which lets go where it is drawn as for any kind,
  and copying one copies what is bound only to shapes copied with it (`ShapeContext.takenAlong(by:)`, the rule `move(_:to:)` has for what rides along,
  which Clipboard's `gather` calls, [clipboard](clipboard.md)).
  No shipped kind adopts it yet; CanvasTesting's `Ledger` (`LedgersPlugin`) does, with `Link` for what is bound, and CanvasTests' `takingTests` hold it.
  A kind that does not keeps tldraw's rule: an arrow bound to a deleted shape stays, free at that end.
- `MakesRoomWhenWritten` (a capability of any kind, the core's, no requirements) is the same push for a kind that grows to fit what's written into it (a sticky
  note's text), only in a step an agent writes (`transaction.byAgent`), never when a person types;
  a draw's overlap warning for such a shape grown where it is is left out, since what's below it moves.
- `MakesRoomAsItGrows` (a capability of any kind, the core's, its requirements with defaults; `registry.roomMakingKinds`,
  `ShapeCapability((any MakesRoomAsItGrows).self)` for a scope) is a kind whose shapes push what's below them down as a step writes them taller at rest (a table
  gaining a row, laid out without the values plugins set for it while it's handled), in the same step: `transaction.makeRoom()`,
  which `editor.transact` runs before each commit ([containers](containers.md) has the rule and its limits).
  A kind whose shapes open in place says what of one is open, `opened(_:)`: closed again, it gives back the room that took.
  The engineering kit's table, enum and API adopt it; a note and every other kind keep growing over what's below.
  Conform in an extension.
- `CustomSizing` (a capability of a box kind, the core's, `size(_:to:giving:in:)`, and `isResizable(_:in:)`,
  default true) is a kind whose shapes take a frame they're given their own way rather than as their box:
  what a resize by hand (Selection's handles and ⌥ with an arrow) and `canvas draw`'s whole `size:` give a shape go through `registry.sized(_:to:giving:in:)`
  (the frame it is to be laid out in, and `SizeAxes`, the ways it gives: a side's handle gives one, the other being as the shape is; draw gives both),
  which writes the box as given for a kind that doesn't adopt it, so the two agree.
  A `LaidOutBox` kind that adopts it is resized on the frame it is laid out in (`context.frame(of:)`),
  and `isResizable` says which of its shapes are (`registry.isResizable(_:in:)`; `registry.takesFramesItsOwnWay(kind)`).
  The note is the one shipped: it takes the width, keeps a height it's given as the least it is (`StickyNote.givenHeight`), and is as tall as its words past it,
  and its relationship type's pill isn't resized ([selection](selection.md), [editing](editing.md)).
  SelectionTests' `sizedResizeTests` hold it with a fixture of their own (`Sheet`, laid out no shorter than it needs).
- `FitsLines` (a capability of a box kind, the core's, `fit(_:to:)`) is a kind whose shapes are another size in a line than anywhere else
  ([containers](containers.md)): what one is as it comes into one, asked through `registry.fitted(_:to:)` by the step that brings it and by `canvas draw`.
  The note is the one shipped ([editing](editing.md)).
- A shape's id (`ShapeID`, Identity.swift) is its UUID kept as two words (`rawValue` gives the UUID back; it's written as the UUID's string):
  a layout every module knows, so a value that holds one (an edge, a record, a set or dictionary key) is copied, compared and hashed as plain words are,
  where Foundation's `UUID`, whose layout is its own to change, goes through witnesses.
  Hashes differ from a `UUID`'s, and nothing keeps one.
- A shape's solid (`ShapeContext.solidBounds(of:)`, on any context: the editor's, a transaction's, a board read in place):
  its bounds where its geometry is closed, finite and not flat; none for a shape kept aside (`isOpaque`), an open one (an arrow, a line), one that isn't there,
  or bounds that are null, not finite or flat.
  It's what shapes placed among others keep clear of: `canvas draw`'s obstacles, which DrawScript's `ObstacleGrid` files ([command line](command-line.md)).
  Both are the core's, so any plugin may place a shape among others the same way (Moving's commands do: [moving](moving.md)).
  ShapeIndexTests hold it, asked of the editor's context and of a plain one.
