# Constraints

Constraints: what a place accepts.
A container (a frame, a subboard for the board it owns) and the root board hold constraints, each a few words and the stored query they became,
and every shape within a constraint's reach must match it: where a list is kept (an added property kinds opt into, the root's file value, one codec),
the lists a container has from elsewhere (`InheritedConstraints`) and the shapes that keep a list their own way (`ConstraintHolders`),
the one writer (which binds a query's titles to the shapes they name), the index (one standing query a distinct query,
judged by the shapes a constraint named so a rename changes nothing, the breakers of each place, what each commit costs),
refusing what's moved in (the core's admission), making what's placed fit (the core's placement fit), and the rule (an error, Move Out, Show Constraint,
the walk's scope).
On this are the faces: the funnel chip, the board's funnel (the pill over the canvas and its popover), the Rules tab's sections, `/constrain`,
`/unconstrain` and the menus.
Types gives a type's lists to the containers of it (`TypeConstraintsPlugin`, [types](types.md)).

Related: [host slots](host-slots.md), [detail panel](detail-panel.md), [boards](boards.md), [types](types.md), [containers](containers.md),
[queries](queries.md), [validation](validation.md), [topology](topology.md), [editor](editor.md), [properties and schemas](properties-and-schemas.md),
[colors](colors.md), [language rules](language-rules.md), [placing](placing.md), [boards on disk](boards-on-disk.md),
[plugins and kinds](plugins-and-kinds.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Constraints](../plugin-system.md#constraints).

## Architecture

- Constraints (platform, a trait: on Canvas, DetailPanel, Draw, Palette, Queries, QueryLanguage, Selection, Titles,
  Topology and Validation; plugin id `constraints`) knows no kind and imports no Types.
  `ConstraintsPlugin` declares the property and the file value, makes the index (`ConstraintIndex`,
  `editor.constraintIndex`) and the writer (`ConstraintWriter`, `editor.constraintWriter`), and answers the core's `admission` and `placementFit`;
  `ConstraintValidationPlugin` (id `constraint-validation`), a plugin value of its own after it and Validation, is the rule and the walk's scope,
  so a list without Validation leaves them out.
  It needs Queries (the standing queries, `fit`) and Topology (the one containment tree); without either it judges and fits nothing.
  All four plugin values ship (`ConstraintsPlugin`, `ConstraintValidationPlugin`, `ConstraintFacesPlugin`, `TypeConstraintsPlugin`,
  one after another in `Package.swift`, before `/query`'s: after the queries, the translator, Topology, Validation, the panel, the menus, the bar,
  the adornments, Types (whose chips the funnel follows) and LanguageRules (whose Rules-tab section a type's constraints follow);
  so `/constrain` comes before `/query` in the bar), and the kinds that opt in with `constrainable()` are Frames' frame and Subboards' subboard
  ([frames](frames.md), [subboards](subboards.md)).
  Words and steps are `ConstraintsStyle`'s, the reach's two names among them (`directlyInside`, `anywhereInside`, nonisolated:
  `ConstraintReach.schemaTitle` reads them, and the panel's pop-up will), and the refusal every query gets in a list with no Queries (`noQueries`,
  `unsupported`).
- **The faces** (`ConstraintFacesPlugin`, id `constraint-faces`, a plugin value of its own after Constraints, Validation, the detail panel, the adornments,
  the context menus, the slash commands and the query translation, so a list without them leaves it out;
  listed after the plugin that gives a container its types, whose chips come first) are below: the funnel chip, the panel, the commands, the menus.
  Constraints now depends on Adornments, ContextMenus, SlashCommands and QueryTranslation as well, and still on no Types.
  Words are `ConstraintsStyle`'s (the chip's, the panel's, the commands', the menus').
- **A constraint** (`Constraint`, `SchemaDefined`, definition `constraints.constraint`): `says` (the words, folded to one line), `query` (the stored query,
  trimmed; nil, never empty, for words not interpreted: it checks nothing and refuses nothing), `reach` (`ConstraintReach`: `children`, the default,
  a missing member's, or `descendants`) and `names` (`[String: ShapeID]`, the shapes the titles in the query named when it was written,
  by the head as the query writes it: below).
  JSON `{"says": "only tasks", "query": ":is-a(\"Task\")", "reach": "children", "names": {"Task": "7C1E…"}}`,
  `names` left out while empty (so a constraint with none is written as it always was; a constraint with no query has none),
  coded by hand in `Constraint` (the listed property makes the schema).
  Named by its value everywhere (the writer, the index, an issue's source), never by its place in a list, so what lands later for one finds it or nothing.
  **A list** (`ConstraintList`, the one codec): read leniently (a member with no words, or that equals one before it, by its words,
  is dropped, never the list: a list holds each words once, whatever their reach or query; what doesn't read as a constraint, an id in `names`
  that isn't one, or a member this build doesn't know, is stepped over, and a board then keeps the list aside as it was written:
  [boards on disk](boards-on-disk.md)),
  written in order with each member's keys sorted (the board encoder's), as an array; and as the text a person reads in a type's schema
  (`ConstraintList.jsonText`, the one writer for it: `Constraint`'s `members` says which members it has and when they're left out,
  and the codec and the text both write that, the text in the order `says`, `query`, `reach`, `names`, spaced as typed, `names`' keys sorted, slashes unescaped;
  `codecTests` round-trips every member).
  A list names shapes (`extension ConstraintList: ShapeNaming`, a leaf coded by hand, the registry can't look inside),
  so a container's own list is walked and a copy of a frame or subboard pasted with the shapes its constraints name holds the copies' ids,
  as `is` does (`TypeLink`), and a name of a shape not copied stays; a pasted list whose ids the file lacks is judged by its titles as written (the fallback
  below).
  It makes frames and subboards `registry.namingKinds`.
- **Where lists are kept**: a container's own, `ConstraintsProperty` (key `constraints`, an added property, `unlisted()`: no language lists it;
  none until one is added, an empty list none; `record.ownConstraints`), which a kind opts into with `x.constrainable()` (`registrar.constrainable(K.self)` for
  another plugin's kind): the opt-in and one contribution to `ConstrainableKinds` (keyed, one a kind, the report's `constrainable → frame`),
  whose `check` refuses a kind that neither holds shapes (`ShapeContaining`) nor owns a board (`BoardOwning`), since a constraint is a place's;
  `registry.isConstrainable(kind)`.
  The root's, `RootConstraintsProperty` (key `constraints`, a file value, the root being no shape).
  The value is at version 1 for both (`ConstraintList.migrations`, one step that rewrites nothing, from when a new member, `names`, took one):
  fixtures `Fixtures/added/constraints.v0.json` and `v1.json` (a constraint with names), `Fixtures/file/constraints.v0.json` and `v1.json`,
  held by ConstraintsTests' `codecTests` and, now that Constraints ships, by PersistenceTests with every shipped property.
  The v0 fixtures are never edited.
- **Places and reach.**
  A frame F's place is `.container(F)`; a subboard S's is its board's top level, `.board(B)`; the root's is the root's top level.
  The index keys each by its holder (`ConstraintTarget`: `.shape(F)`, `.shape(S)`, `.root`; `ConstraintTarget(_: ShapePlace)`).
  `children` reaches the shapes directly in the place (in F directly; on B in no container),
  `descendants` every shape under it in Topology's one containment tree, boards included (the root's: the file).
  A shape is under each of its ancestors (`topology.ancestors(of:)`, nearest first) and then the root: depth 0 is the place it's directly in,
  so a shape in a frame on S's board is at depth 1 under S and only S's `descendants` constraints reach it.
  Only shapes with a box are judged (arrows never), a place's holder is never inside itself, and a holder of the point below has no place.
- **A place's constraints** (`PlacedConstraint`: `place`, `origin` (`ConstraintOrigin`: `.own`,
  or `.inherited(holder)` for a list given from elsewhere) and the constraint; the key of everything below): the lists it has from elsewhere,
  each source in the order given, then its own, each once (`constraints(of:)`, a row each).
  It is judged by each constraint value once, where it first comes (`Place.judged`, `judged(of:)`): the same words from a type and the type it builds on,
  or from a type and the place's own list, are one issue, from the first source, and the repeat has no breakers; with the first gone, the next judges.
- **The two points.**
  `InheritedConstraints` (`.scoped`, unkeyed, mirroring Colors' `InheritedColors`):
  `forShapes(holding: P.self) { $0.inheritedConstraints({ id, editor in [ConstraintSource] }, readers: { holder, editor in Set<ShapeID> }) }` (`readers` is
  optional: of a holder, the containers that read through it as the file has them, for `canvas draw` to reach the members of a place that has no list of its own
  yet, which no table keeps), asked of shapes of a constrainable kind, as a shape is first read and again whenever a commit writes it (a frame retyped),
  and of a holder as it is (`sources(of:)` for a shape that is no place: a type note's, the types it is built on,
  so one point reaches containers and holders alike); a `ConstraintSource` is the shape that holds the list (`holder`, to go to),
  the `swatch` its pill is drawn in (a Palette `Swatch`, as Validation's `IssueScopeChip` is; none: a plain pill) and the constraints;
  what the holder is called is no part of it, so a rename changes nothing the container is given:
  the panel and the menu read the holder's title as it is (`editor.constraintSourceName(of:)`, its Titles' title or "Untitled", observed,
  so a view that shows it draws again on a rename).
  When what it gives changes with no commit to the shape (a type's list written), the giver calls
  `editor.constraintIndex?.inheritedConstraintsDidChange(of: ids)`: those shapes are asked again once the change being delivered has settled (at once outside
  one), so a giver may call it from its own hook.
  `ConstraintHolders` (`.scoped`, keyed, one a kind): shapes that keep a list their own way and are no place (a type note keeps `$constraints` in its schema:
  Types' `TypeConstraintsPlugin`, which gives both points and is listed after LanguageRules' `RuleDetailsPlugin`,
  so the holder's Rules-tab section follows the type's English rules, [types](types.md)): `scope.constraintHolder(read:write:name:reason:)`,
  `read` the list (nil for a shape of the kind that holds none now: a note that isn't a type),
  `write` it within a transaction it's handed (false for nothing written), `name` what each of its places is called ("each sprint": the noun is the holder's;
  `editor.constraintPlaces(of:)`), which Constraints composes the section's heading from (`ConstraintsStyle.inside`, "Inside each sprint",
  `editor.constraintHeading(of:)`) and tells the model (`.accepting(holder:)`), so no module parses another's heading,
  and `reason` (optional) why it can't take a list now (a type whose schema isn't JSON yet: "Schema isn't JSON yet."), short,
  which `ConstraintWriter.refusal(of:)` gives where a refusal is said: the bar for `/constrain`, the panel's line under the add box while the words wait there,
  and VoiceOver (Constraints' own "Can't add a constraint to Sprint." where the holder has none).
- **The writer** (`ConstraintWriter`, `ConstraintWriter.swift`): the one way a list changes,
  a target being `.shape(id)` (the holder's list where its kind has one and the shape holds one now,
  else its own property where its kind is constrainable) or `.root`.
  `constraints(of:)` reads it (nil where there's none to write).
  `add(_:to:)` ("Add Constraint", false for one with the words of one there), `remove(_:from:)` ("Remove Constraint"),
  `removeAll(from:)` ("Remove Constraints"), `replace(_:with:in:)` (words, query and reach at once: what an interpretation lands; "Change Constraint";
  one equal to the new one elsewhere goes, as a list holds each once), `setReach(_:of:in:)` and `setQuery(_:of:in:)` (both "Change Constraint").
  Each is one step, false and no step for what changes nothing, and a read-only shape is refused before any transaction (`refuseChanges`: it shakes,
  and `write` says `.refused`, which a box that holds words keeps them for; the Bool writers say false).
  **It binds**: a constraint it writes with a query its list didn't have (one whose query the list already holds, as `setReach` or new words for the same query,
  is left as it is; a new constraint with the query of a bound one takes its names, of an unbound one stays unbound) and no names,
  gets `names` from `queries.bindNames(in: query)` as the file is then (add, replace, `setQuery`, `edit`: the panel's add box and query box,
  `/constrain`'s landing, an interpretation landing, a holder's list through `ConstraintHolders.write`, the root's file value, with no code in Types:
  `jsonText` writes `names` among a constraint's members); one it leaves as it was keeps its own, so a write to another constraint binds nothing again.
  A change that keeps a constraint's query keeps its names (`setReach`, `replace` with the query as it was, `setQuery` with the same text);
  `setQuery(_:of:in:rebinding: true)` is what a person writing the query in the box does: bound again as written (a title the box showed for a shape the
  constraint named, and the person left alone, keeps that shape even if another is called the same now),
  so a title a shape was renamed from names what it names now.
  A write finds its constraint by value, else by its words, query and reach (a caller that built the value without the names finds the one the writer bound).
  **A holder that won't take a list** (`write` false for a list that should have changed: a type whose schema isn't JSON yet) is `ConstraintEdit.refused`
  (`tryAdd`, `tryReplace`, `attempt(_:in:_:)`; `written` and `unchanged` the rest; the Bool writers say false):
  the writer shakes the holder (`refuseChanges`) and announces why (`refusal(of:)`: the holder's `reason`, else "Can't add a constraint to Sprint.",
  `ConstraintsStyle.cantAdd(to:)`, the holder by its title, else its kind), once, with no step.
  `edit(_:in:_:)` changes a list inside a transaction it's handed, for several targets in one step (`/constrain` on a selection),
  passing a read-only one over (false, `.unchanged` from `attempt`) for its caller to refuse; the static `adding`,
  `removing` and `replacing` are the changes by value it and the steps share.
- **The index** (`ConstraintIndex`, an `EditorService`, `@Observable`, its state `@ObservationIgnored` and observed by key as `RuleChecks` is,
  through one subscript over what is observed (`Observed`: a place, a shape, a name) and never a subscript each:
  an optimized build gives getters with one body one address, two key paths are then equal and hashed apart, and Observation stops the app as it draws).
  **It judges by identity**: what it stands and fits for a constraint is `text(of:)`, its query as written while it names no shape,
  else the `.ids` form (`queries.named(query, by: names, as: .ids)`: each bound title written as its shape's id while the shape is in the file,
  else the title as written), kept once a constraint with names (`judging`, with its users and the places that have it) and found by the ids it names
  (`binders`); every lookup of an answer, a refusal, a state, a fit, `judge(only:)` and the whole-file narrowing goes by it.
  A rename is no commit it reads: the id is the same text, so nothing is asked again (the standing query's plan reads no title).
  The text changes only when a bound shape comes or goes: a commit that adds, removes or moves onto another board a shape in `binders` (a lookup per such id,
  nothing on any other commit); `watched`, the ids views show, only grows (a commit's cost is its changes' size,
  not its) reads those constraints again (`rebind`): its places move to the query that is the text now, the new one held before the old is let go of,
  and the members of just the places that have the constraint are judged by it (`placesWalked` per place; `constraintsRebound` counts them, debug builds).
  A shape deleted is judged by the title as written, by id again once it is back; a file put in place reads every place afresh.
  Constraints equal but for their names (bound at two times) are one issue (`distinct` goes by words, query and reach).
  It keeps each constrained place (`Place`: its own list, its sources, the placed constraints, and each constraint's breakers),
  what each shape breaks (`broken`), and one standing query per distinct non-empty query (`Held`: the `StandingQuery`,
  or the `QueryError` `stand` refused it with, and its users), stood as a list gains a constraint with that query and stopped when the last goes;
  a refused one checks nothing and refuses nothing, and is tried again (`checkStored`) only when a commit could undo it:
  the file's edge types (`queries.presentEdgeTypes`) are not what they were when it was last asked (`QueryError.readsEdgeTypes`: an `unknown_edge_type`;
  any commit, on another board too), or a commit added, removed or rewrote a shape the refusal names (`QueryError.shapesNamed`, from the refusal's data:
  a `cannot_contain` of a container named by id whose kind holds none, `Held.named`); every other refusal is of the registry's words, which no commit changes,
  so a commit costs it nothing: one that reads now is stood and judges the members of the places that use it.
  It's built as it's made (every shape of a constrainable kind on a board the app can show, read once,
  and the root's) and again when a document or a file is put in place.
  - **What each commit costs** (`documentDidChange`, the first round, so whatever reads the index as services take the commit in reads it current;
    [editor](editor.md)'s delivery).
    A commit that only moved shapes on their board, nothing.
    A shape written (added, changed beyond moving, or touched elsewhere) of a constrainable kind: its lists read again (its own,
    and its sources from the point), and nothing more unless they changed; one turned into a kind that isn't constrainable is a place gone.
    A list that changed holds what it gained before it lets go of what it lost (`read`), so a constraint changed but for its query (its reach, its words:
    `setReach`, a `replace`, their undo) keeps its standing query and the answers it has, asking no whole file again;
    it lets go of the shapes that broke what it lost and judges the members within reach of what it gained by those answers (`judgeMembers`:
    `topology.children(of:)` or `descendants(of:)`; the root's top level, its shapes in no container, or the file), costing those members;
    and a written place's breakers are named, as its title is in their issues.
    The root's list, when `ChangeSet.fileValues` names it.
    A shape that came into another place (added, on another board, or its `container` changed: a container change is a change, never a move) or left the file:
    judged where it is now (`judge`, by `committedChain`: its ancestors and the root, O(its depth)), and, when any constraint reaches anywhere inside (`deep`,
    a count), what it carries (`topology.descendants(of:)`), so a container moved carries its shapes into what reaches them; a shape gone breaks nothing.
    A shape moved within its place, a list unchanged, a commit of shapes no place holds: nothing walked,
    and no set of what the commit wrote built (`forEachWritten` goes through them as they are; the set of the shapes it wrote beyond where they are,
    `unheardWritten`, is built the first time a shape is judged while the commit is heard, once:
    a 50,000-shape edit in a file with no constrained places builds none).
    Debug counters `shapesJudged`, `placesWalked`, `constraintsRebound`, `constraintsRead` and `writtenSetsBuilt`.
  - **Verdicts and pending answers.**
    A shape breaks a constraint when its standing query's last answer is no (`!matches.contains`).
    While its answer is still to come (`isPending`, or the commit being heard wrote it beyond its box and container, and the queries,
    which hear it as it settles, haven't yet: `unheard`, let go in `onceSettled`), it keeps the verdict it had (none for one new to the place) and waits
    (`Held.awaiting`), so a ring doesn't blink while a query asks again, a whole-file ask included; the next thing that query says (`onChange`:
    the flipped shapes and the waiting ones) judges them by it (`judge(_:only:)`).
    So a shape new to a place breaks nothing until its answer lands.
    A few flips (what a commit wrote, at most `flipsJudgedAlone`, 32) are each judged; more (a whole file answered: a query's first answer, a file put in place,
    an edge change its plan reads) only those within reach of a place whose constraints use that query, and those breaking one now (`judgeable`),
    so a first answer of `:not(tile)` over 5,000 shapes costs the places' members; the root's anywhere-inside reach is the file, and then every flip is judged.
  - **Telling.**
    What changed for the commit being heard is the rule's `affected` (`changed(by:)`, by revision: Validation asks it in the second round);
    what changes otherwise (an answer landing, a given list heard changed) is `validation.recheck` at once.
    The root's name is in its breakers' issues and a rename is no commit: the index watches `editor.rootName` (`withObservationTracking`,
    told as it's about to change) and rechecks the root's breakers then (Validation checks them when next read, by the new name),
    and again a turn later as it arms the watch again.
    Observers: `constraints(of:)`, `sources(of:)`, `breakers(of:)` (a place's, or one constraint's) are observed by the place, `breaches(of:)` by the shape,
    told as they change.
    A holder's `sources(of:)` (a shape that is no place: a type note) is read with the document unobserved and observed by the holder's own key alone,
    which `inheritedConstraintsDidChange(of:)` tells (a holder is told, not read: no table keeps it),
    so its section is told by what gives it lists and by no other commit (not an unrelated retitle, nor a drag's every move).
    A file put in place (`replaceFile`, a revert, a reload) tells every holder `sources(of:)` was asked of that the file still has (the index keeps them,
    `asked`, observation ignored; `tellHolders`, once every service has settled the change, as `readInherited` waits: what gives a holder its lists, Types,
    hears the file in a round after the index's, so telling at the index's own round would be read stale) and lets go of the ones it has none of;
    the places are read again by `rebuild` and need no telling.
  - **Settling.**
    It keeps Topology settling while a standing query it holds is asking (`keepsSettling(edges: false, feedsChecks: true)`, `isBusy`:
    the one source whose answers Draw's report of a run waits for), and says `settleSourceChanged()` as each settles or stops,
    so `:invalid` and whatever waits for verdicts waits for its answers ([topology](topology.md)).
  - **What the faces read** (P8): `constraints(of:)` (each `PlacedConstraint` with its origin), `sources(of:)` (swatches and holders; for a holder,
    the point's as it is now), `state(of:)` (`ConstraintQueryState`: `.notInterpreted`, `.refused(QueryError)`, `.standing`), `standingQuery(of:)`,
    `breakers(of:)` (the chip's count, Not accepted), `breaches(of:)` (a shape's, the place it's directly in first, each place's in order), `has(_:)`,
    `name(of:)` (a place as the rule names it), `isBusy`/`isSettled`.
- **Refusing** (`judge`, `ConstraintAdmission.swift`, the answer to `registrar.admission`).
  For each arrival that is moved (`!isNew`: a shape made here always goes in), the places it enters:
  from `arrival.to` up through the transaction's reading (`ReadingPlaces`: a record's container, of a kind that holds shapes, on its board,
  else its board's owner; Topology's answers would be of the file before), each place's constraints with its own list as the transaction has it and its sources
  as kept.
  A `children` constraint applies at depth 0, unless the arrival's `from` has the same holder as the place it's judged at (a frame turned into a subboard keeps
  its id and moves what it held from `.container(frame)` onto `.board(owned by frame)`: the holder is the same, so what it held is no arrival,
  flagged there as it was and the turn refused for none); a `descendants` one when its place isn't among those the shape was under as committed (`from`'s holder
  and its ancestors, and the root; a nil `from`, a cut's paste, is under none).
  A `descendants` constraint also judges what the arrival carries (`carried`, as the transaction has it, and what the boards it and they own hold,
  as committed).
  A judged shape is refused on an answer of no: its standing query's, or, while the query asks it again (an edit does, at every keystroke,
  so a note typed in a `/move-to` line is one), the last it had (`StandingQuery.lastAnswer(for:)`, `standingAnswer`), the same in a try and in a commit,
  so the drag's hint, the table of contents, `/move-to`'s picker, Move To ▸ and the drop agree,
  and a shape edited and dragged at once into a place that refused it is refused; with none ever (new to the file or to the query, its first answer not landed,
  a file put in place, a refused query, words not interpreted) it goes in, and so does one whose record the transaction changed beyond its box and container
  (`AnyShapeRecord.isSame(asIgnoringPlace:)` against the committed record: its answer is of what it was).
  A shape back in the file from where nothing says (a cut's, pasted) has left its queries: it's judged by what they last answered as it left (`remember`,
  kept by the commit that removed it, with the last answer a query that was asking it again had, at most `goneLimit`, 4,096,
  past which the older half is let go of, and a shape forgotten comes back in; debug builds let a test lower it, while it comes back as it went).
  The refusal shakes the place's frame or subboard (the root's: none, so the arrivals shake) and says the first constraint broken, "Backlog accepts only tasks."
  (`ConstraintsStyle.accepts`, the place by `name(of:)`); the core announces it for a real refusal only.
  Leaving is never asked; undo and redo never reach here.
  A drag's hint costs its arrivals' places a container change.
  The table of contents' drops, `/move-to`'s picker and Move To ▸ ask the same try (`editor.admits(_:on:into:)`, Moving's `Drop`),
  so a place that would refuse the shapes is not highlighted, listed or offered, as a locked frame isn't (each arrival's places worked out on its own:
  with 300 notes selected, Move To ▸ beside fourteen places, six constrained, takes some 30 ms in release where it took 21 before Constraints,
  which nobody feels, so it stays so, BenchmarkTests' `moveToMenu` and `moveToPicker` holding it, [benchmarks](benchmarks.md));
  the list's `drop(on:)` says it moved them only if the mover did (`ContentsMoves`' move answers whether), so a shape the try let in for want of any answer,
  refused by the commit once one landed, is no drop.
  A rehearsal asks the same (`canvas apply` and `canvas rehearse` draw on `editor.rehearsal()`, whose clock is stopped, so its queries never answer):
  `rehearsalDidBegin(from:in:)` gives the index the source's, and a shape the rehearsal holds as the source does (`sourceAnswer`: the same record,
  place aside) is judged by the source's answer, so a move into a place that refuses is refused there as in the live editor (`cannot_contain`,
  naming the node) and a shape the rehearsal made is new, going in.
  A dropped ⌥-drag that is refused takes its copies away (Selection's `CopyDraggingSession`), the press coming to nothing.
- **Fitting** (`fit`, the answer to `registrar.placementFit`).
  For each constraint that reaches the placed shape's place (directly for `children`; from any place at or above it for `descendants`),
  the outermost place first and at each its sources (in order) before its own, `queries.fit(record, toMatch: text(of: constraint), kindIsOpen:)` (the id form:
  `:is-a(#id)`, which a type's writer reads as the type by id, so a renamed type is the one a shape is made) over what the call before wrote.
  An open kind is spent by the first constraint that names the kind the shape is once that call is done (`kinds(namedBy:)`: the subjects' kind heads,
  through `:is` and `:where`), whether it turned the shape into that kind or the shape was of it already,
  so a later constraint never turns it out of a kind an earlier one asked for (a tile placed open into "only tiles", "only cards" stays a tile);
  one that names only kinds it can't be made into leaves it open.
  Words not interpreted and queries the index doesn't hold standing (refused) are passed over.
  Made another kind, it is the size a person's is of that kind (`registry.placementByHand(for:)`), where the placement puts one that size.
  Nil when nothing was written.
  The core asks only for person-made placements (never paste, duplicate or draw), and a shape that still doesn't fit goes in and is flagged.
- **The rule** (`ConstraintValidationPlugin`, `ConstraintValidation.swift`): on every kind with a box (`forShapes(adopting: .box)`:
  a constraint is a place's and any shape with a box can be in a place, so this is what being a box means, as Moving's commands are,
  never a feature kinds opt into), `ignoringMoves: true` (a container change is a change).
  It reads the index (`context.service`, else `committedService`): an `.error` for each constraint the shape breaks, "<place> accepts <words>.",
  the place by its holder's title (Titles' `registry.title(of:)`), else "This " and its kind's label for a container ("This frame"),
  "This board" for a board's top level, and the root by `editor.rootName` or "This board".
  In a run's check before it commits (a reading not committed), it climbs the reading and answers only for a shape the run left as it was,
  so what the run wrote is judged once its answers land, and `canvas draw` says it then: a real run waits for the file's answers and asks the check again over
  the committed file (`laterIssues`, [command line](command-line.md#a-real-run-waits-for-the-answers)),
  so a shape it wrote or looked at that breaks a constraint is a warning on its statement's line (a dry run and `rehearse` can't: nothing commits).
  Each issue's `source` is its `PlacedConstraint` (`.source`, a key of sorted JSON; `PlacedConstraint(source:)` back), and it has two actions,
  the root's one (there is nowhere out of the root): **Move Out** (`moveOut(_:of:)`: out of the place, beside its frame or subboard on the level that's on,
  through Draw's `Surroundings.near(_:within:)` and the core's `move`, `translate` and `settle(_:on:)` in one `transactWhole`, "Move Out",
  so a level that refuses it too refuses it, nothing changing; in a container that keeps a line, right under it, `Surroundings.inLine(_:)` and
  `stand(_:at:on:)` in place of `near` and `settle`) and **Show Constraint** (`show(_:)`: for the place the board shown is,
  the root on the root or a subboard from inside it, the board's popover opened (`board.open()`), not out to the board above where the subboard's card is;
  the root's from another board, the root shown first (`goUp(to: .root)`, one step back) and its popover opened on the next turn; any other place's,
  the Rules tab chosen for the holder's kind and the holder selected the next turn, `goTo`, one step back).
  `affected` is the index's `changed(by:)`; `touches` (a run's writes) names the members within reach of a list a run wrote (a container's own; a holder's,
  the places that read through it: the places that keep it among their sources, and the containers `InheritedConstraints`' optional `readers` names,
  a type's instances, since a place with no list yet is in no table: `ConstraintIndex.membersReading(through:deeper:topology:)`, the members directly inside,
  or anywhere inside when the holder's list or the place's reaches so, a topology lookup for each holder written whose list changed (one restated as it is
  reaches no one) and a scan of the kept places and of the readers, nothing for a run that writes none;
  a shape given lists from elsewhere (a frame's type) that a run writes beyond where it is has its members looked at too, since it may have been retyped,
  and a holder so written (a type made a subtype) the places that read through it; the root's top level,
  or the file while the root's list as it was or is reaches anywhere inside) and what a container it put in another place or on another board carries (a
  subboard moved takes its board along unwritten; what's moved off the board shown is `removed` in the pending changes though still in the file).
- **The walk's scope** (`registrar.issueScopes`, `walkScope(of:)`): for a source of the rule's, while the place has the constraint, `includes` its issues,
  `candidates` its breakers, a label "Backlog: no discs" (`ConstraintsStyle.walkLabel`) with the holder as `owner`.
  Its `id` (`ConstraintScopeID`) is the place, the origin and the words as it began, and a `ConstraintFollow` finds the constraint with those at the place as it
  is now, so a walk follows it through a change of its reach or its query (`isChanged` says so once,
  and the walk gathers again with the issues of the constraint as it is); reworded or gone, the label is nil, which ends the walk.

## The faces

- **The funnel chip** (`ConstraintFunnel`, ConstraintFunnel.swift: `.aboveTopLeft`, `.after(TitlePill.self)`, a `ClickableAdornment`;
  registered `forShapes(holding: ConstraintsProperty.self)`, so none on a type note, which is no place, and none zoomed out, on a skeleton).
  Nothing until a constraint applies to the container (its own, or from elsewhere: `constraintIndex.constraints(of:)`);
  then `ConstraintsStyle.funnelSymbol` (`line.3.horizontal.decrease`) alone in a disc while every shape inside fits,
  and while some break one the symbol and how many (`breakers(of:)`, shapes, not constraints) in Validation's error red, a light tint (`Severity.error.color`,
  which Validation owns, no wavy line: the red is the count's).
  It is a part (⌥Tab, Return) named by `AdornmentLabel.spoken` with what it accepts, the first constraint's words and "and 2 more" for others: "Constraints,
  only tasks", "Constraints, only tasks and 2 more, 2 not accepted" (`ConstraintsStyle.chipSpoken`; [adornments](adornments.md)).
  The container itself says what it accepts after what it is, as Locking says "locked"
  (`forShapes(holding: ConstraintsProperty.self) { $0.accessibility { … } }` in the funnel's registration; [accessibility](accessibility.md)): "Backlog, Frame,
  accepts only tasks and 2 more" (`ConstraintsStyle.acceptsSpoken`; the words are `index.acceptedWords(of:)`, each once, the tooltip's too).
  Its tooltip (`help(for:in:)`, [adornments](adornments.md)) is "Accepts: " and each constraint's words as typed, each once, joined by "; ",
  and a line "2 not accepted" while some break one.
  A click selects the container and chooses its Rules tab (`constraintIndex.showRules(of:)`: the tab chosen, `goTo` on the next turn,
  since a click is a gesture under way, one step back).
  The index tells Adornments when a container's chip may have changed (`adornmentsDidChange(for:)` from `tell`: a list read again,
  a place whose breakers changed), since the label reads the index, which is no commit to the container.
- **The board's funnel** (ConstraintBoard.swift): the same funnel said of the board shown, over the canvas.
  `ConstraintBoard` (`editor.constraintBoard`, an `@Observable` `EditorService` of `ConstraintFacesPlugin`) is the board's place: the root's (`.root`),
  on the root, or the board's owner's (`.shape(owner)`), inside a subboard, whatever `index.constraints(of:)` gives that place (its own and the lists it has
  from elsewhere); `place` and `pill` are nil while there is none, so a board with none has no pill, and observed by the board shown and by the place,
  never per frame (`BENCH_SUITE=33`).
  `pill` (a `ConstraintPill`: words, count, spoken, help) says it as the chip does: "Accepts only tasks" (`ConstraintsStyle.pillWords`:
  the first constraint's words, "and 2 more" for several, `acceptedWords(of:)`), the shapes that break one counted after the words in the funnel chip's red
  (`Severity.error.color`, the light tint's `lightFill` and `lightLine` from Adornments) while some do;
  VoiceOver hears a button named as the chip is (`chipSpoken`: "Constraints, only tasks, 1 not accepted"), the tooltip the chip's.
  The view is `BoardFunnel`, a host overlay (`registrar.hostOverlay(alignment: .topLeading)`, [host slots](host-slots.md)), nothing where there is no pill.
  **The pill's look is the zoom pill's**, from Chrome and not copied: `floatingSurface(in: Capsule())`, `ChromeStyle.floatPillHeight` (22), `floatPillPadding`,
  `floatPillFont` (11 medium), `floatMargin` (12 in from the canvas's leading edge, as the minimap's);
  its top is where its middle is on the middle of Boards' path pill (`BoardPath.rowMidline`, which the path's own height gives,
  so the two share a row with the path shown and where it isn't, on the root).
  In less room the words are cut at the end (`FunnelFit.cut`, found by halving and kept by words and room,
  the cut and measured forms in a cache that drops its oldest past 256 and keeps the full and symbol-only widths apart,
  so a live resize costs a few measures a width; by characters to the room, so the count follows the cut words and the pill is as wide as it shows,
  never past its room), then only the symbol and the count remain (`FunnelFit.of(words:count:in:)`, `ConstraintsStyle.pillMinWords`),
  the room being what the path's pill leaves (`BoardCrumbs.pillWidth`, which the path tells as it is laid out, zero where it shows nothing,
  less `pillClearance`) or the canvas's width.
  The forms are measured as SwiftUI lays them out (the one `FunnelPillLabel` is measured by a hosting view, cached by words and count,
  and drawn) and the width said is whole points and the width drawn (`.frame(width:)`), so the clearance kept is the clearance there is, at every width.
  When not even the symbol and the count fit beside the path (long names in the narrowest window, or with the panes shown),
  `FunnelFit.placed` lowers the pill to a row of its own under the path (`BoardPath.coveredHeight`), at the same margin and with the canvas's width to itself,
  the popover under it: never over the path.
  A click, or Show Board Constraints, opens **the popover** (`board.open()`): a card of the chrome's surface under the pill, 320 wide (`popoverWidth`),
  its arrow at the pill, its rows in a `ScrollView` once taller than the canvas has room for.
  It holds the Rules tab's own views over the place (`BoardConstraintsContent`): the lists from elsewhere read-only under their source's pill (`SourceRows`),
  then Own (headed "Accepts" with none from elsewhere: `ownHeading`), its rows and the add box (`ConstraintRows`, `ConstraintBox(place:)`),
  then "Not accepted" (`NotAcceptedView(place:)`) while some shape breaks one; a place that can't change (a locked subboard,
  or one in a locked frame or under one: `editor.isBoardReadOnly`, observed, so a lock or an unlock while the popover is open dims or undims the rows) has its
  rows read-only, as the tab does.
  The root's words are asked of the model as a refusal names the board (`holderName(of: .root)`: the file's name, else "this board"),
  under an id no shape has (`interpretationShape`).
  In the panel's way (`DetailHosted`, DetailPanel: the panel's metrics and fonts, its one draft, the panel's keys):
  Tab and ⇧Tab walk the popover's controls in reading order and come round (the stops the tab has, in the tab's order and under its names),
  the keyboard goes to the first control as it opens (every time Show Board Constraints runs),
  Escape lets go of words typed that haven't landed and the next closes it with the canvas taking the keyboard, a click outside (a scrim that goes no further,
  as Jump To's) closes it and gives the canvas the keyboard, Return or a click on a Not accepted row, or on a source's pill,
  closes it first (`onGo` of `NotAcceptedView` and `SourceRows`, which the panel leaves nil and goes to the shape as it did) with the canvas having the
  keyboard, and then goes to the shape on the next turn, since the card is over the shapes it lists (as a pick in Jump To leaves the palette),
  **one overlay has the canvas at a time**: opening the popover is `editor.presentModalOverlay(ConstraintFacesPlugin.id)`,
  which closes Jump To's palette if it had the canvas (and ⌘K with the popover open closes the popover: the palette's `presentModalOverlay` is the same call),
  and while Jump To has it the pill is not drawn (`editor.modalOverlay`), nor while a card that hangs from no shape shows (`editor.showsBoardCard`, observed:
  the command bar opened with nothing selected, which hangs on the pill's row; the pill comes back as it closes),
  since in a canvas under about 860 wide the pill is where the palette's field is and the funnel is over the palette in the shipped list,
  another board shown (`boardDidChange`), the pill going (its last constraint taken away, an undo: the overlay's `onDisappear`) and the window closing close it,
  and the keyboard it had goes to the canvas.
  **Show Board Constraints** (`.showBoardConstraints`, View ▸ beside the panes' items, `runs: .betweenPresses`, no key of its own; enabled while the pill shows,
  ends editing, opens the popover) is the pill's click for the keyboard (P1, P10), and is in the canvas's right-click menu on empty canvas
  (`contextMenuForCanvas`, `when: { $0.shapes.isEmpty }`).
  It asks no room of a fit (`coveredTop`: the overlay slot's is by board, and whether the pill shows is the editor's);
  on a subboard's board the path's reach already covers its row.
  A type note is no place, so the root's constraint judges it too: a root that accepts only tasks and holds the Task type note flags it.
- **The Rules tab** (Validation's `RulesTab`, ConstraintPanel.swift).
  A container's two sections, ids `constraints` (shown while any constraint applies, `index.constraints(of:)`) and `not-accepted` (while some shape breaks one,
  `.enabledWhileReadOnly()`: its rows only go to shapes), each untitled and heading itself in the look of a title as LanguageRules' type section does (a title
  is fixed per section).
  `constraints`: the lists the container has from elsewhere, each under its source's pill (the holder's name as it is now on the source's swatch's wash,
  a button that goes to the holder, on the next turn) with each constraint read-only (words, query, reach as text);
  then "Own" (headed "Accepts" when no list from elsewhere is shown above it, `ConstraintsStyle.ownHeading`):
  a row for each of its own constraints and the box that adds one.
  A holder's section, id `holder-constraints`, is registered by `scope.constraintHolder(read:write:name:)` itself, in its scope,
  so a kind that keeps a list its own way has it in the panel with no second call and in the order of the plugin that registers the holder:
  its heading (`editor.constraintHeading(of:)`, "Inside each sprint"), the lists it has from elsewhere (`index.sources(of:)`,
  the `InheritedConstraints` point's; most general first, above its own, as a frame's section has them), its own rows and the add box.
  **One look for a list from elsewhere** (`SourceRows`, `InheritedRow`), in a frame's section and a holder's:
  under its source's pill (a button that goes to the holder) each constraint's words, its query in a read-only box (a Tab stop named "Query of <words>",
  shown as a person reads it) and its reach as text; a holder's are the same, dimmed (the words quieter, the box at `ConstraintsStyle.dimmedOpacity`;
  the reach caption stays `.secondary` so it reads in both appearances); shown while its kind keeps a list for the shape (`index.isHolder`).
  The rows, the query box, the reach pop-up and Not accepted take a place (`ConstraintTarget`: a frame, a subboard or the root; `ConstraintBox(place:)`,
  with `ConstraintBox(holder:)` for a shape) so the tab and the board's popover share them, and the root has an add box.
  A row (`ConstraintRow`): the words in a two-line box (`DetailTextArea`, `ConstraintsStyle.boxHeight`,
  40 points) that writes on Return or as the keyboard leaves, the remove ×, the query under it, the reach pop-up (a `Picker`,
  Directly inside and Anywhere inside, "Change Constraint").
  The query line (`ConstraintQueryLines`): while words are being asked about, `StatusLines` (a spinner and "Interpreting…", or the draft's query read-only,
  or why not in the words every host says with its button: Retry, Open Settings…); else the stored query as code,
  **as a person reads it** (`ConstraintBoxes.shown(_:)`: `queries.named(query, by: names, as: .titles)`, each bound title as the shape is called now,
  so a renamed type shows its new name, observed so the box follows a rename of a shape it names (`ConstraintIndex.observeNames`:
  told of an edit to those shapes and no other commit); a given list's rows the same, read-only) (`StoredQueryBox`: `QueryColoring`,
  completions from `QueryCompletions`, written as the keyboard leaves it or on ⌘↩ if `checkStored` reads it and it differs from what the box showed (so focusing
  and leaving it writes nothing, a rename included; the engine's canonical form is stored, bound again as written, `setQuery(…, rebinding: true)`;
  `:scope` is refused: decided call 5), else the engine's refusal under it and nothing written);
  a constraint whose words were never interpreted and that nobody is asking about gets Interpret (`ConstraintBoxes.interpret`);
  a query the index's engine refuses, stored (`state(of:)` `.refused`), says why under the box.
  "Not accepted N" (`NotAcceptedView`): a `DetailRowList` of the breakers, each row the kind's symbol in its tint (`registry.label(of:)`, `editor.tint(of:)`),
  its title or its kind's name, and at the right the words of the first constraint it breaks of this place and "+2" for how many others,
  a text of its own that is never cut (the words, bare of a full stop, are cut at the end before it: `DetailShapeRow(detailCount:)`;
  `ConstraintsStyle.breakDetail(_:more:)` gives both, one pure function with `breaks(_:_:more:)`, VoiceOver's,
  which also goes bare) (`index.breakSummary(of:in:)`; VoiceOver: "Fix login, breaks only work and 2 more"; the Issues tab has each),
  ordered by name then id so the list holds still; a click or Return goes to the shape (`goTo` on the next turn),
  the pointer or the keyboard on a row lights the shape on the board (`editor.hovered`).
- **The words in a box** (`ConstraintBoxes`, `editor.constraintBoxes`, ConstraintBoxes.swift; an `@Observable` `EditorService`,
  read by the panel through its `revision`) are the host of the one lifecycle every host of words shares (`editor.interpretations`,
  [language models](language-models.md); an `InterpretationHost`): a `ConstraintBox` is a holder and the constraint a row edits as stored (nil:
  the box that adds one), its `InterpretationKey` the holder and a slot of the constraint's value or "add".
  Typing (`typed(_:in:)`) keeps the words as a draft (the box shows it until it lands; words equal to the constraint's are no draft) and hands them to
  `Interpretations.typed(interprets: true)`: words that read as a stored query are that query at once, others rest and are asked of the model,
  in the accepts context (`TranslationContext.accepting(holder:)`, the holder as `ConstraintIndex.holderName(of:)` says it:
  a container as `name(of:)` ("Backlog"), a holder as its heading without "Inside": "each sprint").
  Return or the keyboard leaving (`commit`) ends the editing and the lifecycle asks (or lands a draft that has come):
  `land` writes the constraint as the step ("Change Constraint": `replace(old, with: …)` keeping its reach; "Add Constraint"),
  if the draft is still those words; words emptied remove the constraint ("Remove Constraint").
  **Words the list holds already** (the add box only; folded as the list compares them, `alreadyHeld`) are no draft to ask about:
  `status` is `.held("Backlog already accepts only tasks.")`, a warning line under the box (`ConstraintsStyle.alreadyAccepts`),
  the model is not asked and nothing is written, and the words stay until Escape or other words are typed.
  A failure keeps the draft in the box under the failure's words and Retry (`retry`, live while typing, else `interpretAgain`),
  and a key saved in Settings asks again what wanted one.
  A commit that removes a row's constraint (an undo, a removal) lets go of its draft; a file put in place lets go of every one.
  Escape lets go of a draft (the panel's own draft protocol, as it clears a search field: `DetailTextArea(draft: DetailDraft(isHeld:discard:))` holds the
  panel's one draft slot while a box has words typed that haven't landed, and the panel's Escape runs `ConstraintBoxes.discard` before it leaves):
  the add box empties, a row's words come back as they were, an interpretation still out lands nothing, and the next Escape leaves.
  The panel has one draft slot, the box last typed in: Escape reaches that one, and a row's draft left behind when the keyboard moved on is already committed
  (landing as its interpretation comes).
  A box's draft and what is asked of its words are by its holder and its words (`ConstraintBox` is equal by them, not by its reach or query),
  so a write to the row (its reach from the pop-up or the menu, its query) leaves the draft where it is,
  and what lands is written to the row as the list has it then (its reach as it is then); words whose row is gone from the list let go.
  A landing a list refuses (`ConstraintEdit.refused`: a holder that won't take a list, or a list that turned read-only while the model was out:
  a frame locked after the words were typed) keeps the words in the box with the query that came (`refusedLandings`:
  a read-only list is shaken and nothing more is said than the shake's own, a holder says why too), and `status` is `.refused(why)`,
  the holder's reason (or Constraints' words, "Can't add a constraint to Backlog.") in a warning line under the box,
  for as long as the list still refuses (`ConstraintWriter.stillRefuses`: the shape is read-only; a holder's `reason` has words, or it has none to say it by;
  any other shape, a frame, once it can change); once it can change (a schema fixed, a frame thawed) the line goes,
  the words wait in the box and nothing is asked or written until Return: committing the words again writes them as the step ("Add Constraint",
  "Change Constraint"); typing again or Escape lets them go.
  The keyboard leaving a box with words in it still commits them (asks the model and adds), as LanguageRules' boxes do;
  Escape or emptying the box is how to abandon them.
- **A row keeps its views** across its own writes: rows are keyed by position, so a reach changed or words landed leave the keyboard in the row (key-walk
  tested); a row is given the constraint as the list has it (`ConstraintRow.constraint`, which SwiftUI compares) since a box is its place and its words only,
  else a row whose reach or query was written would keep drawing, and acting on, the constraint it began with (× and the reach did nothing).
  A row's words box is "Constraint 1", "Constraint 2" (the words are its value), two lines tall;
  an inherited constraint's read-only query box is labelled "Query of <words>" like the editable one.
- **`/constrain <words>`** (`ConstraintCommands`, ConstraintCommands.swift: a `SelectionSlashCommand` that answers later, argument "words",
  waiting "Interpreting…"; `/constraints` finds it too).
  Offered where the bar's target is about lists (`lists(of:in:)`): every shape selected keeps one (a container or a holder:
  `constraintWriter.constraints(of:)` is non-nil), or with nothing selected the board shown (a subboard's owner if it is constrainable,
  else the root's file value), and at least one can change (with nothing selected the bar names that board, "Plans", the root by the file's name,
  for both commands: `boardName(in:)`, `SelectionSlashCommand.naming(everything:)`); never a line of text, a selection with a shape that keeps none,
  or lists that are all read-only.
  Words every list that can change holds already (`alreadyHeld`, folded as a list compares them) fail at once,
  `.failed("Backlog already accepts only tasks.")` (the first list's place for several), with no model asked and nothing written;
  where only some lists hold them the rest are written as below.
  The words as typed (a pill as its name in quotes) that already pass `checkStored` skip the model; else the translator is asked once in the accepts context,
  for the place's name or "each of these" for several.
  Then one step, "Add Constraint", adds the constraint (never replacing) to every list that can change (`ConstraintWriter.edit`),
  a list that can't shakes (`refuseChanges`) and is passed over, and a holder that won't take it (a type whose schema isn't JSON yet) shakes too and is said in
  the bar, `.failed(why)` with the holder's own reason ("Schema isn't JSON yet.") or "Can't add a constraint to Sprint.",
  and "Can't add a constraint to 2 of the shapes." for several (`cantAdd(toEach:)`; the other lists are written).
  A failure is `.failed` in the words every host says (`InterpretationStatus.answer`: "Needs an API key" with Set up…, "No query for these words", "No shape
  is called Task",
  …) with nothing written; stopped (the bar closed, the line changed), nothing more is done.
- **`/unconstrain`** (`SelectionSlashCommand.choosing`, a command about the target that takes one choice: [slash commands](slash-commands.md),
  argument "constraint").
  Offered where some list that can change has constraints of its own (a holder's, a container's, the root's, never what a container is given).
  Its list is each of the target's own constraints once, by its words cut to a line, its reach beside it (for several lists, in how many: "in 2 of 3"),
  then "all" with how many it takes away, in a group of its own, only when there are two or more different constraints to tell apart (with one,
  its row does the same); a pick removes the constraint from every list that has it ("Remove Constraint") or every constraint from every list ("Remove
  Constraints"), one step, a list that can't change shaking.
- **The menus** (ConstraintMenus.swift).
  `scope.contextMenuForCanvas` items, so the Shape menu has them too: Constraints ▸ on a container with a constraint applying and on a holder with a list of its
  own or one from elsewhere (a bare type has no submenu: its Rules tab is the way to its first constraint; `registerConstraintsMenu`,
  registered with `forShapes(holding: ConstraintsProperty.self)` and by `constraintHolder`): a submenu for each own constraint (its words,
  cut to 60) with Directly Inside and Anywhere Inside, the one it has checked ("Change Constraint"), and Remove ("Remove Constraint");
  then Remove All Constraints (while it has some of its own), and Show Constraints (`showRules(of:)`).
  On a shape that breaks a constraint, whatever its kind (`forShapes(adopting: .box)`, as the rule is),
  Move Out of <place> for each place it breaks one of (nearest first; `moveOut`, "Move Out") and Show Constraint (`show`; the root's too,
  which has no Move Out), a submenu of "<place>: <words>" where it breaks several; the same actions its issue offers.
  Only for one shape selected.
- **By keys** ([keyboard navigation](keyboard-navigation.md), all twelve): the chip is a part; the panel's boxes, the remove button, the query box,
  the reach pop-up and the add box are Tab stops in reading order ("only tiles", "Remove only tiles", "Query of only tiles", "Reach of only tiles", …,
  "add constraint", then the Not accepted list, ↑ ↓ Return); every button has a menu item or a command,
  except Retry and Open Settings… on a failed interpretation (the one every host of words shows: Retry is `LanguageRules`' too, and ⌘, opens Settings): Remove,
  the reach, Interpret Constraint (for words with no query), Go to <source> (the pill's), Remove All Constraints (the command `.removeAllConstraints`) and Show
  Constraints (`.showConstraints`, also the chip's click) in Constraints ▸, Move Out and Show Constraint on a breaker, or `/constrain` and `/unconstrain`.
  The menu's surfaces call the commands above (declared once, `CanvasCommand`); the per-row items (reach, Remove,
  Interpret) take their constraint as an argument and call the writer or the boxes directly.
  A holder's section and menu need `ConstraintFacesPlugin` listed (they show only while `ConstraintBoxes` is a service),
  so a list with a holder and without the faces has neither.
  The chip is left out, with the rest of the chips, where the container is too narrow for its title and it; its tab, its menu and its rings stay (tested).

## Testing

- **A rename changes nothing, and a list nobody bound is judged by its titles as written.**
  What a person writes names shapes by title and a title is only what a shape is called today,
  so a constraint keeps the shapes its titles named (`names`) and is judged by them (above): renaming Task to Chore flags no chore and refuses none,
  writes nothing, opens no step (an undo of the rename is exact), and the panel shows `:is-a("Chore")`.
  What binds a list: the writer, as it writes a query.
  What doesn't: a list `canvas draw` writes into a type's schema (`$constraints`, the canvas skill's line on it is another piece's),
  a list typed by hand in a schema, and one whose ids the file lacks (a paste into a file without the shapes): each has no names, or names nothing the file has,
  and is judged by its titles as written (a rename then flags, as an edit to the query would) until a person writes that constraint's query again (the box,
  `setQuery`, `replace` with another query), which binds it by what it names then; writing another constraint beside it, or a box left unchanged, binds nothing.
  A title two shapes share binds none (the same fallback).
  [Types](types.md) has the same note for its lists.
- BoardFunnelTests.swift (ConstraintsTests, with `BoardsPlugin` beside the fixtures: `boardFunnelTests`,
  the cost of cutting long words and of a sweep of widths (CPU time), the board's place and what the pill says (root, a pocket's board inside,
  a list given from elsewhere, gone with the last constraint, the count and the spoken words,
  `FunnelFit`'s cuts) and the menu item (enabled while the pill shows, the keyboard coming back each time, another board closing the popover,
  the empty canvas's menu); `boardFunnelWindowTests` (`FunnelWindow`: the host's overlays over a stand-in canvas in an unshown window:
  the pill 12 in and centered on the path's row, the popover's rows over the root's list, the add box writing the root's list as "Add Constraint" in the board's
  name and an undo, a row's query, reach and × each one step and acting on the constraint as it is now, read-only lists and a locked subboard's rows,
  a key walk over the popover (Tab and ⇧Tab round the tab's stops, every stop shown with a mark and a name, Escape to the canvas),
  Escape letting go of words typed first, and the popover closing with the board, the undo and the overlay going, the keyboard going to the canvas);
  `boardFunnelRoomTests` (the pill's clearance from the path's at 480, 600, 700 and 900 wide with long names, under the path when nothing fits,
  the popover under it; one overlay with the canvas at a time, with a stand-in overlay; Return on a Not accepted row and a click on a source's pill closing the
  popover with the canvas having the keyboard; a lock and an unlock of the subboard while its board's popover is open);
  CompositionTests' `constraintsBoardShippedTests` (`ConstraintsBoardShippedTests.swift`: `/constrain` on the root, a subboard of a type,
  the shipped overlays and the pill's clearance, Jump To's palette and the pill: the pill leaves the field,
  ⌘K closes the popover and the popover closes the palette); `boardFunnelIssueTests` (Show Constraint of the root's issues, of a subboard's own from inside,
  of the root's from a subboard's board, a frame's as it was, the canvas's menu).
- ConstraintsTests (`Support.swift`; fixtures only, no Types; `ReviewTests.swift` holds what review of the faces found: the keyboard staying in a row, Escape,
  a write to a row's reach while its words are out, a holder without the faces, a holder's lists from elsewhere (a `Ward` holder that is given them through
  `inheritedConstraints`) and one key walk over a panel with a list from elsewhere, own rows (one with no query), the add box and Not accepted,
  every stop checked for its mark, view and name; the walk runs in whichever Keyboard navigation mode the machine is in (`walk.keyboardNavigation`),
  leaving the standard controls out when it is off): CanvasTesting's corrals and pockets made constrainable and titled by the tests,
  tiles (`finish` matte or glossy, a tool that places them) and discs inside them, `:urgent` (a file word of the tests' own, `makes:` writing `urgent`),
  `Charter` (a holder that keeps its list as JSON in its text while it has a name: a type's stand-in, scoped by a property it holds),
  and `Given` (a giver of lists from elsewhere the test sets, and `readers`: the containers that read through a holder).
  `drawReportTests` (`DrawReportTests.swift`, with `DrawPlugin`, `TitleNamesPlugin` and `ValidationChecksPlugin`) hold `canvas draw`'s second look:
  a tile drawn into a corral that accepts only glossy tiles is an error on its statement's line,
  a tile restated into a misfit the same and one that fits is not said, a dry run says nothing, only the breaker is said and on its own line,
  and a holder written in a run reaches the members of the places that read through it (through `readers`, and through the sources a place keeps).
  The constraints: `onlyTiles` (`tile`), `onlyGlossy` (`tile[finish="glossy"]`), `onlyUrgent` (`:urgent`), `noDiscs` (`:not(disc)`).
  `h.settle()` spins the run loop until the index is settled.
  Suites: `codecTests` (lenient reading, defaults, the encoding, the property and the file value, the opt-in refused for a box and the report, the fixtures),
  `namesTests` (NamesTests.swift: the codec (coded as an object of ids, left out while empty, part of the value, read leniently),
  the writer binding by each path (add, replace, `setQuery`, `edit`, the root's, a holder's) an interpretation landing from the add box and `/constrain` bound,
  a pocket's board's shape bound and read again when the pocket is deleted and undone, and keeping a constraint's names while another is written and a query is
  kept, a title that names none or two unbound, a rename changing no verdict (no step, no place walked, no shape judged, no standing query asked anew,
  undo and redo), the same rename flagging a list with no names, a shape dropped in judged by the shape named,
  a deleted shape judged by its title as written with one constraint read again, one standing query asked and only the places that have it walked,
  and undone by id again, a commit that adds or removes a shape no constraint names reading none again, a file put in place,
  the panel's box showing the new title and writing nothing as it is focused and left, written as the box has it bound again as written,
  a given list's row the same, a copy renaming the ids of shapes copied along (`remappingReferences`), and a holder that refuses: the writer's refusal,
  the panel's (the box keeps the words, written once the list can take them) and `/constrain`'s (the bar's words, the other lists written)),
  `writerTests` (each step and its name and undo, what changes nothing, by value after the list changed, a read-only corral refused and heard, the root's,
  a holder's and its heading, several in one step), `indexTests` (children and descendants, nested places, a pocket's board, the root,
  a flip kept until its answer lands, a constraint added to a full place, a new shape breaking nothing until answered,
  words not interpreted and a refused query, `:invalid` waiting for answers, a shape moved deep judged alone with no whole-file ask and a container's contents
  judged with it, given lists before own and heard with no commit, a place never judging itself, observation, a rename's words, a deletion and its undo;
  the root's name and its list's top level judged at once by a query standing already; a reach changed and a constraint reworded keeping the same standing
  query, its answers and a refusal in the same turn, no whole file asked; a first answer over 3,000 shapes judging the members;
  the same constraint from two lists, and from a list and its own, judged once; a place turned into a kind that holds none;
  a refused query standing once an added or an edited shape brings its edge type (`tethers()`, a test edge source of an undeclared type);
  the remembered shapes bounded, the oldest let go), `admissionTests` (a drop refused with no step, the hint, the words once;
  a misfit made inside moving within and out; a mixed drop; a corral and what it carries, children and descendants; the root shaking the arrivals;
  an insert's and a paste's copy in, a cut's paste refused; a move onto a pocket's board and `setContainer` refused; a pending shape let in then flagged;
  a shape the move itself rewrote let in; a shape under a place already), `fitTests` (a word's and an attribute's writes,
  an outer place's before an inner's and a given list before its own, held by writes that conflict, an open kind turned once,
  an open kind of the kind the first names kept, of a choice the first alternative, what's passed over, nothing outside) and `ruleTests` (the place's names,
  the source and its key, the root's issue with no actions, Move Out out of a corral, refused above, off a pocket's board, Show Constraint and Back,
  the walk's scope, the walk followed through a reach and a query changed and ended by a rewording,
  `touches` inside a transaction (`registry.validationTouched`: a container moved out, a subboard moved onto another board, the root's list's top level only),
  and `canvas draw`: a move into a refusing corral `cannot_contain` in the constraint's words, a shape drawn there in and flagged).
- The faces' tests (over the fixtures above, `LanguageModelsPlugin` over a `ScriptedLanguageModel` (`constraintHarness(model:)`; `translatorPrompt`,
  `translatorRule` and `translatorAccepts` are the tests' own words), `ContextMenusPlugin`, `QueryTranslationPlugin` and `ConstraintFacesPlugin`):
  `funnelTests` (none without a constraint, none on a shape that holds none, the symbol alone and neutral after the title's pill,
  red with the count as shapes come and go and in the error red, a pocket's, one from a given list, the tooltip's words and count,
  the click selecting the container on its Rules tab with one step back, ⌥Tab and Return with the part's name "Constraints, no discs" and "Constraints,
  no discs, 1 not accepted", and VoiceOver's "accepts only tiles and 2 more" on the container, none zoomed out and no part),
  `panelTests` (a Rules tab once a constraint applies with its sections, Not accepted while some break one, a pocket's, a holder's section and heading,
  none for a shape of its kind that keeps no list), `panelWindowTests` (the panel in an unshown window: a row's words and query;
  words typed in the add box and Return asking the model once in the place's name and landing as "Add Constraint", undone;
  words that read as a query skipping the model; a row's words edited landing as "Change Constraint" with its reach kept; a row emptied and × removing;
  the query edited in place written, `:scope` refused with nothing written; the reach pop-up;
  the interpreting and failed states in the words every host says and Retry landing; a given list read-only under its pill that goes to the holder;
  Not accepted rows by name lit and gone to with Return; a holder's tab writing through the holder; and `KeyWalk` over a container's tab: each row's words,
  remove, query and reach, then the add box, Shift-Tab back), `constrainTests` and `unconstrainTests` (`CommandTests.swift`: where each is offered,
  one container, several in one step and one call named "each of these", words that skip the model, a frozen one passed over and shaking,
  the board shown (the root's, a pocket's), each failure's words with no step, stopping while the model answers, a holder; the list `/unconstrain` offers, one,
  all, several and in how many, a holder's and the root's) and `wordsTests` (`WordsTests.swift`:
  words the add box's list holds kept with their line and nothing asked, a holder's reason in the panel, the bar and VoiceOver,
  a shape that breaks several as "only discs +2"), `menuTests` (Constraints ▸ and each item's effect and step name, a given list's only Show Constraints,
  a holder's, a breaker's Move Out of its place and Show Constraint and the same in the Shape menu through `BoardMenus`).
  SlashCommandsTests hold the choice form of a command about the target (`TakePlugin`), AdornmentsTests the spoken name (`spoken(_:)`).
- CompositionTests' `constraintsShippedTests` (`ConstraintsShippedTests.swift`: the shipped list with a scripted model and a private pasteboard;
  four frames side by side, Tasks of the type Sprint whose `$constraints` say only tasks, Bugs and People with lists of their own,
  Archive accepting only subboards, and the types Task, Bug and Person with a field each): a note made with the Note tool in each arrives a Task,
  a Bug and a Person with its fields (rows), outside them a plain note; a double-click in Archive makes a subboard, in Tasks a note that is a Task,
  and the Note tool in Archive still a note, flagged; a bug dragged into Tasks glides back with no step, no outline while dragging,
  the frame shaking and the words announced once, a task made outside going in; a task retyped as a bug a red ring, the sidebar's mark,
  the Issues line "Tasks accepts only tasks." with Move Out, Show Constraint and the walk's "1 of 1", `:invalid`,
  Move Out one step and its undo flagging it again; `canvas draw` writing a type's `$constraints` through `schema:` and reaching a frame of it,
  a shape drawn there in and flagged and said by the run's report once the answers have come (`laterIssues`: an error on the statement's line),
  a bug drawn into Tasks said the same, a type's list written by a run saying what it brings to a task already in a frame of the type (no line;
  a dry run says neither), and a loose shape moved into Tasks `cannot_contain` in the frame's words; a subboard of Sprint judging its board;
  `/constrain only tasks` with the scripted model answering `:is-a("Task")` (one step, the model asked once in the place's name,
  a note made there a Task) and `/unconstrain`; a typed, locked, constrained frame's chips in the order type chips, funnel, lock,
  ⌥Tab reaching the funnel and Escape going back; a saved file reopened keeping a frame's list, a type's and the root's and judging by them.
  The reach census's board has a frame that accepts no subboards with one in it, so the funnel and its menus are swept with no pending entry.
  ShippedTests pins the registry report (and the guide's copy of it), CompositionTests' ColorsShippedTests the file value,
  LanguageRulesShippedTests a type's Rules tab ("rules", then "holder-constraints"), and the slash-list tests where `/constrain` sits.
  TypesTests' `typeConstraintPanelTests` hold a type's Rules tab showing the lists of the types it builds on under their pills.
- The gallery (`GalleryConstraints.swift`, `constraintStates`, files `Cons-*`; [testing](testing.md)): three frames quiet and with a breaker,
  a type's Rules tab (its rules, then "Inside each sprint" with a supertype's list), a frame's (inherited, own, Not accepted), a breaker's Issues tab,
  and the cold first minute from each way in (`GalleryConstraintsBoard.swift`, `constraintBoardStates`,
  the board's funnel with the host's real overlays drawn over the canvas's picture (`pictureWithOverlays`): `Cons-board-quiet`, `-red`, `-open`,
  `-open-several`, `-narrow`, `-narrower`, `-open-narrow`, `-open-type` and `-open-locked`, inside the subboard Sprint 12 with the path beside the pill,
  and `Cons-minute-root-1` to `-5`, the root's first minute: nothing, `/constrain only tasks` typed with nothing selected, the pill,
  its popover and the empty canvas's menu; `Cons-not-accepted-long` and `-stop`, the Not accepted rows with long words and with words ending in a full stop,
  and `Cons-minute-*`: an empty frame, `/constrain only tasks` typed and waiting and landed, a note made by the Note tool and by a double-click,
  a plain note dragged over and glided back, a shape retyped inside, the type's tab, zoomed out; `Cons-turned-board` and `-inside`,
  a frame that accepts only tasks holding a bug turned into a subboard: its funnel red with 1, and its board shown with the ring):
  `GALLERY_DIR=/some/dir TEST_FILTER=Cons- ./test.sh CompositionTests`.
