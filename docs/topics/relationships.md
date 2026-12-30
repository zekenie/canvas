# Relationships

Relationships: what an arrow between two notes (or any shapes of types: a subboard or a frame is an end and fits by its types) of a relationship type means,
in Types and with Types naming no kind: the mark of a relationship type, an arrow's rule for the end it is,
the ends of a relationship type compiled from the arrows between it and other types, the one function that fits a note to a side,
the rows a type's notes get (shown by [types](types.md#relation-rows)), `RelationshipIndex` (what it keeps and says moved), how an end is read through a pill,
and the check on an arrow (a misfit, an end that cannot be read, a free end).
What a person does with it from a row is [below](#relating-from-a-row); the rows are [types](types.md#relation-rows)'.

Related: [types](types.md), [topology](topology.md), [connections](connections.md), [arrows](arrows.md), [properties and schemas](properties-and-schemas.md),
[boards on disk](boards-on-disk.md), [command line](command-line.md), [benchmarks](benchmarks.md), [testing](testing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Types](../plugin-system.md#types-shapes-that-hold-a-schema).

## The words

- A relationship is an arrow between two notes that is of a relationship type and holds that type's values (its `is` names the type;
  its `fieldValues` are the values).
  A relationship type is a type (a shape that holds `schema`) that also holds the mark `relationship`.
  Its from and to are the types allowed at each end, a type that builds on one counting.
  A relationship type may build on another, as any type may (a Contract is an Employment):
  with no end of its own it takes that one's ends (one that draws any end is its own definition, a side with none taking anything, as for any),
  and an arrow of it is that one's relationship too either way, in its rows and for their Needed and Only one.
  A reference is the pill that stands for a public shape, and only that.
  A related type is two arrows, never a two-headed one.
- Nothing a user or an agent reads says "edge type" or "link" for any of this.
  Topology's own words (an edge, an edge type) stay Topology's.

## What is stored

- Two added properties, both declared by `TypesPlugin`, each with a fixture in `Fixtures/added` (the codec's own bytes,
  never edited) and no kind migration (no kind's props changed): `relationship` (`RelationshipProperty`, `Type/RelationshipMark.swift`: a bare `true`,
  nil while not, `false` is none), opted into by `canBeRelationshipType()` (the note calls it beside `canBeType()`); and `endRule` (`RelationshipEndProperty`,
  `Fields/Relating.swift`: `EndRule { needed, onlyOne }`, an object, nil while both are false),
  opted into by `relating()` (the arrow calls it beside `typeable()`).
  A kind that holds `endRule` is a relating kind (`registry.relates(kind)`); Types finds the kinds by the property and names none.
- `TypeWords.check` holds both: the mark needs `schema` on its kind, and a relating kind holds `is` and `fieldValues` (the keys the Type part names that a
  higher part declares are `RelationshipKeys`).
- A shape is a relationship type exactly while it holds `schema` and the mark; the mark alone is inert; Remove Type clears both in its one update.
  `endRule` on an arrow that is no end is inert.
  On an end it is read into the compiled end (`RelationshipEnd.rule`) and the row (`RelationshipRow.rule`, the union of the ends merged into it).
  `canvas draw` writes both: `relationship: true` on a note, `edge … endRule: {needed: true}` joined member by member (`EndRuleMerge`, in `FieldValuesPlugin`).
  The skill's attribute tables and `canvas kinds` say so (SkillTests).
- Nothing is stored for an end: a relationship type's ends are the arrows between it and other types, read from records.
  An arrow from a type into a relationship type is a from end, an arrow out of it to a type a to end; the arrow's first line of words names the row.

## The values and the fit (`Type/RelationshipGraph.swift`, `Type/ArrowRole.swift`)

- Pure and `Sendable`, every type of `Type/RelationshipGraph.swift`.
  `RelationshipEnds.rows(of:sides:)` is the one place the merge rule lives: ends of one typed name on one type are one row on every side that has one;
  unnamed ends on both sides with the same types are one row, else a row a side; a row's rule is the union of its ends'; it never reads a title.
  `RelationshipRow.name(in:)` reads them: a typed name; else the relationship type's title on a from end or both sides merged (car's row of `owner` is `owner`),
  the one other type's title on a to end (person's row is `car`), each falling back to the other, then `untitled`.
- `RelationshipGraph.sides(of:)` is a relationship type's ends as its arrows are judged by them: its own (`ownSides(of:)`,
  what gives rows and what its definition card edits and `--ask`'s `; rows:` clause tells); or, for one with no end of its own,
  those of the first relationship type it builds on that has some, in the order its chain reads them, through types alone (all or nothing:
  one that draws an end on one side is judged by its own, the other side open, so its rows and its judging never disagree); one that draws ends,
  or builds on none, costs one lookup.
  `counts(_:as:)` is the one place an arrow's relationship type is matched to a row's: the same type,
  or one built on it however far through types (`TypeGraph.chained`), so a Contract arrow is in an Employment row and counts for its rule;
  a relationship type built on another gives no rows of its own from ends it takes, only from ends drawn at it.
  `RelationshipGraph.side(_:at:of:)` is THE rule: an end that is not a note is unjudged; a side with no end drawn is open;
  an end that is itself a type is a misfit (a type's own note is never an instance); else the end fits when what its types lead to (`TypeGraph.ancestors`) meets
  the side's types.
  `fit`, `fitting` (taken: both sides hold and one fits by a drawn end; open: no end on either side, offered after and never taken;
  neither when an end is a type's own note or not a note), `rows(for:isType:)` (a shape's types' and their ancestors' rows, the general type's block first,
  the list read as the chain reads it, `TypeOrder.heads(of:)`: each type once, the first, latest first;
  nothing for a relationship type's own note or from a relationship type in the list), `fits(_:otherEndOf:)` and `relationshipTypes(joining:and:)` all call it.
- `ArrowRole.of(from:to:registry:)` is what an arrow is by its two end records alone: an end joins a marked type and an unmarked one; a free end says nothing.
  It reads `schema`, the mark and `canBeType` and no graph, so a run that has written types the file does not hold yet can ask it.
  A pill is no type to it; reading through one is the index's.

## The service (`Fields/RelationshipIndex.swift`)

- `RelationshipIndex` (`editor.relationships`, an `EditorService`) is registered right after `TypeIndex`.
  Each member is said on it: `graph`, `revision`, `stamp(of:)`, `end(_:)` and `rows(for:isType:)` (memoised by the list while the revision stands) are kept;
  `ruledRows(for:)`, `relations(of:)`, `relations(of:in:)`, `candidates(for:of:)`, `fits(of:)` and `subjects(of:)` are read when asked and kept nowhere.
  `isActive` is whether a marked type exists now: every path's first test.
  It never transacts, never calls `topology.provide` and never calls Validation.
- An end is found by the connection (`Edge.isConnection`: the empty slot) of a relating kind, read in the literal view: each end is the shape if it is a type,
  or what a direct pill's record names if that is one shape and still a type, whether or not the pill reads through; a pill that finds shapes,
  stands for nothing, or for a shape that is no type, is no end.
  A connection with a relationship type at one end and an unmarked type at the other is an end of that type, on the side its direction says.
  A relationship type is rebuilt from its end arrows' records, never by scanning the edges at it; it is read from its edges when it is marked, unmarked,
  comes or goes as a type, or is touched with no carrier to explain it.
  The connections at a shape are its recorded edges in the empty slot and those at a pill whose record names it (`topology.standIns(naming:)`:
  the recorded view keeps a not admitted pill's edge at the pill), so the same arrow is an end when it is drawn, when the file is opened,
  when its type is marked later and when its type is deleted and the delete undone.
- A commit reaches the index in this order, by construction: Topology's follower only collects the ends touched by edges other than the `is-a` and mention
  edges; `TypeIndex` tells `onChange`, which the index only collects; then the index's own `documentDidChange` (in its turn, or first,
  when something looks the index up as services hear the commit ([editor](editor.md)); a cheap return when no marked type exists before or after or nothing but
  a move happened), Types' index and Topology, looked up as it was made, having taken the commit in before it and told what they collect,
  then drains the change set (the kind first), the follower's collection and the `TypeChange`, recompiles each dirty relationship type,
  moves the stamps and the revision, and delivers one `RelationshipChange { arrows, notes, layout, rows, everything }`,
  which its observers hear once it has the commit (`editor.onceHeard`).
  A board switch changes nothing and works out no change set; a file put in place compiles everything again.
- What each change names: an end drawn, deleted or re-aimed names its instances, however far (`arrows`, `TypeIndex.allInstances`:
  the arrows of a relationship type built on it read a side from it) and the end types whose notes gain or lose a row (`layout`);
  an end's words or rule names the end and redraws (`rows`), never the instances; a mark flip, in both directions, names the type's instances,
  however far and the relating shapes bound to it (a loose end is a function of the mark; one pass over each board for all the marks of a commit),
  and the relationship types with an end at it; a note that becomes or stops being a type rereads the connections at it,
  and its instances (a type deleted that notes still name) are in `notes` and `layout`, with the shown rows of a list moved by it; a lineage change,
  or a list changed on a shape that is no type but has instances (a type taken away that they still name),
  names the instances in `notes` and the shape and the types whose notes read rows from another place in `layout`, and of a relationship type,
  its arrows however far in `arrows` and the notes at their ends in `notes` (an arrow of a type that stops building on Employment leaves Employment's rows),
  as a type in a chain coming or going as a type does (`membership`: a plain Agreement between Contract and Employment made no type);
  a row renamed to a row the type's builders or the type builds on already have lays out the types whose merged row count changed;
  a ruled row's verdict depends on its partition (the carriers in it, its sides and its rule: `RuledPart`, never its label),
  so when the ruled rows of an end type differ in that before and after a recompile (a row came, went, merged with another by name, split from one,
  changed rule or sides) `notes` gains the end type's notes, near and far (`TypeIndex.affected(by:)`, less the types),
  a row of the same key at another end type (a type that builds on this one, a note's second type) is the one the note reads where the later block's stands,
  so a row that came, went or changed at an end type while another end type has a row of its key, either ruled, names the end type's notes too (`changesMerge`,
  over every end type's rows made first), and a rename that leaves every ruled row's partition equal announces `rows: true` alone (RelationRuledRowsTests),
  and `FieldChecks` then has Validation check again the notes whose Only one issue says the old name,
  and only mark stale (`ValidationEngine.recheckWords`) the words of those whose Needed issue says it,
  checking none (a benchmark holds a keystroke in a Needed end's label with 1,000 empty notes to making no note's check again, on a board that was read);
  `rows: true` is told whenever the rows differ, a change of count included; a shape's `is` list moves its stamp and its connections';
  a pill a commit changed is read again where it is an end, though no edge changed.
  Missing a name is a correctness bug, not a cost: Validation keeps each shape's issues until told.
- A pill a commit changed names the relating arrows drawn at it (`arrows`, and the notes at their ends),
  and so does a commit that touched one whose shape went private, public or away: what an arrow runs to changes with its pill, though no end and no type moved.
  A mark flip names the notes at the ends of the arrows of the type too, since a relationship is an arrow of a marked type and their relations come and go with
  it.
- A drag session's arrow is not counted until the drag ends: `Session.touching` names the arrow a port's drag draws or a re-aim moves,
  from the press to the release, and the index leaves a connection the session names as it was before the drag (`held`, `isHeld`):
  a commit whose only changed shapes are such connections (every hover) reads nothing and names nothing (`holdsOnly`: no followers' touched ends, no stamp,
  no `RelationshipChange`), a connection named among other changes is left out of the drain, a relationship type's recompile keeps a held end as it was,
  and a held connection no session names any more is counted by the next commit.
  `release(_:)` (`editor.connectionReleased(_:)`, once on every way a drag ends; `connectionDrawn` calls it) counts the connection as a commit that named it
  would have, with it exempt from the `touching` test since `editor.session` is cleared only when the press ends: its end is read,
  the relationship type recompiled, the instances laid out, the arrow and the notes at its ends announced, all in the press and so the press's step.
  The release names the notes the arrow left as well as the ones it reached (`noteEndsOf`: the shapes at its ends when it was last counted,
  types included since one may stop being a type while the arrow is held), so a note a re-aim leaves is checked again.
  A pass over a relationship type therefore names no instance until the release, and Escape (the arrow deleted) leaves nothing held (`heldConnections`,
  debug builds).
  RelationshipHoldTests.
- `graph(in: reading)` is the committed graph for the editor's own reading, and, for a transaction's,
  the committed graph with what the run has written put back (`Fields/RelationshipRun.swift`, `RunGraph`):
  the types it made or took the schema or the mark from, the lists it wrote (`TypeIndex.links(of:)`, the record's list as the type index reads a committed one,
  each type once, the first), the arrows it drew as ends (read from `registry.edges(of:)` and `standIns.forwarding(of:)`, as the index reads a committed one),
  and the rows they give.
  It is kept up from the reading's log (`LayoutReading.changes`, [editor](editor.md)), as `RelationshipRun.swift`'s head comment says.
  A reading older than what the graph has read (or another run, or another commit) makes it again.
  The arrows at a shape are found literally (an arrow drawn at a pill is found at the pill, whatever the committed pill forwards it to,
  so a pill the run re-pointed re-reads its arrows), a side's ends are put in the file's order (the arrows the file has by `fileOrderKey`,
  those the run drew after them in the order it drew them), and the rows an end type gets from each relationship type the run compiled again are kept for the
  run and ranked by the file order of each type's first end, as a compile of the file gives them.
  `subjects(of:in:)` and `reading(ofEnd:in:)` read an arrow's ends over the reading (a pill that stands for a shape the run has, admitted or not;
  a gone one asks Topology whether the board is unavailable), and `relations(of:in:)` is a note's relations over it (the committed ones less those the run
  changed, and the run's own; a note is an end of an arrow into a pill as the recorded edges have it,
  so a pill that stands for two admitted notes gives each the relation), kept by the reading's `writeCount`.

## Reading an end (`Fields/RelationshipFar.swift`)

- `reading(ofEnd:)` is one classification from records and the file, an `EndReading` (each case said on it);
  a pill's one shape is the one its record names (`Forwarding.onlyShape`, Topology's one rule, which `typeAt` reads as `StandIns.directTarget(of:)`,
  over the run's records too).
  The name a gone, unavailable or query pill keeps is `registry.standIns.calls(pill)`, which outlives the shape.

## The check on an arrow (`Checks/RelationChecks.swift`, `Checks/RelationWords.swift`, `FieldChecks`)

- `RelationChecks.arrow(types:ends:graph:naming:)` is pure (handed the graph, the arrow's two ends as the index read them,
  and the names the sentences use) and says, for each marked type in the arrow's `is` list, in list order, each side from first:
  a misfit is one error at `.end(side)`, `Employment runs to a Company. “foundation” is a Layer.` (the arrow's type, the side's types,
  then the end's name and what it is: its types, `a type`, `no type`, or the kind it is); an end that cannot be read (`EndReading` a pill that is gone,
  not admitted, finds shapes or stands for nothing) is one warning there (`Employment runs to “Acme”, which isn’t public.`:
  the word is the stand-in kind's own); one the app cannot show says nothing; an arrow of a relationship type that is not bound at both ends is one warning at
  `.end(nil)` (`Employment isn’t attached at both ends.`), once for all its types.
  Equal problems are said once.
  Nothing is refused.
  `ArrowVerdict` also names the notes whose labels the sentences quote.
  Every sentence is `RelationWords`; "edge type" and "link" are never in them.
- `FieldProblem` has a `locus` (`FieldLocus`: `.field(path)`, `.end(side?)`, `.row(key)`; the default is the field's,
  so every call of the validator's is unchanged) and one mapping, `placeName` and `pointer`, that Validation's rule,
  draw's rows and the queries' `problems` all use: `field: "email"`, `"from"`, `"to"`, or a row's name.
  A reader of a field's path (`mark(at:)`, `problems(at:)`, `leaving(out:)`) sees `.field` problems only, so a row named like a field never marks it;
  `endMark(_:)`, `worstEnd`, `isMisfit` and `removingRelations()` read the ends.
- `FieldChecks` keeps the part with each answer, apart from the validator's (`Answer.base`),
  made with the index's `stamp(of: arrow)` and `revision` and the rename count when its words name a title.
  It is current while those hold; the validator's part is not asked again when only it is stale.
  While no relationship type exists a kept part is current only if it is empty (`relationCurrent`), so unmarking or deleting the file's last one,
  and the undo of its first, clear and bring back what it said.
  The part is made only for a relating kind with a marked type in its list.
  It is told by `RelationshipIndex.onChange` once the index has the commit (`validation.recheck(arrows ∪ notes)`, never inside a follower;
  the release of a drag tells it outside any commit, so these stay `recheck`s).
- Nothing tells an arrow that the note it quotes was renamed, so `FieldChecks.quotes` keeps the label each sentence quoted by the note and the arrows that quote
  it; a commit that names such a note compares its label now (one dictionary miss for any other; with no misfit in the file the table is empty).
  A keystroke below a note's first line leaves its label, and every part, alone; a rename makes the kept label the new one, however many arrows quote the note.
  A commit that changes the chain also checks again every arrow whose sentence names a type or a note (a type of an end that went or lost its schema,
  or was renamed with it), and a type that leaves the file while notes still list it is a lineage change for them (the arrows of their relationship types are
  checked again).
  A pick from Is a ▸ or `/is-a` reaches only the shapes whose role offers the type: relationship types the arrows, plain types the rest.
- A relating arrow with no `is` that is bound to a marked type and has no connection carries one warning at `.end(nil)`:
  a function of the arrow's record and the marks, so it is right after a reopen and an undo; with no relationship type in the file it is not reached.
  (An arrow left bound to a type's note with a label or a rule on it is a loose end too, below.)
- A run says what an arrow's ends say, over the run's own graph: `FieldChecks.check(of:reading:)` (and `drawn`) makes the relation part of an arrow of a
  relating kind whose list has a marked type in `graph(in: reading)`, from `subjects(of:in:)`, `RelationChecks.arrow` and names read from the reading,
  and puts it in place of the committed answer's (which it strips): a misfit, an unread end and a free end for an arrow the script draws,
  a type or note the script draws or changes, an end it deletes.
  Nothing is kept for it.
  The commit's rings say the same, which the run's tests hold (`relationshipRunTests`).
- Validation re-runs the rule for the shapes `recheck` names; the agreement test (`relationshipAgreementTests`,
  typed runs) holds that Validation's kept issues for every arrow on the board shown are the pure verdict of a fresh read of the file after every step of a
  seeded run: drags of an arrow's end with their hovers and release, mark flips and their undo, lineage edits, a relationship type moved alone,
  moves across boards, re-aims, retypes, pills made private.
  A change that can move a verdict and names nobody is a bug there.
  The typed runs also hold what a run would say: each step is made again as writes not yet committed over the file as it was before the step (a second editor,
  the step's changed records written in one transaction that is thrown away), and the shapes those writes bring an issue to,
  among the shapes they do not write (asked as `canvas draw` asks: `validationTouched`, each one's issues before and after),
  are exactly the shapes not written whose kept issues gained one in the commit.

## The check on a note's rows (`Checks/RelationChecks.swift`, `FieldChecks`)

- `RelationChecks.note(rows:count:graph:)` is pure, handed a note's ruled rows (`RelationshipIndex.ruledRows(for:)`),
  how many relationships it has in each (`relations(of:in:)`, each arrow once; a misfit, an end that cannot be read and a relationship through a pill all count,
  a free-ended arrow is in no row) and the graph, and says for each ruled row, in the rows' order:
  a Needed row with none is one `needed` problem (`layer is needed`, keyword `required`, at `.row(key)`: amber on the row and `:incomplete`,
  an issue of Validation's third level: valid, no ring, no Issues line, not `:invalid`, as a needed field is),
  and more than one where Only one is set is one `wrong` (`layer has 2 notes, and should have at most 1`, keyword `onlyOne`: red on the row,
  an error on the note and none on the arrows, `RelationWords.onlyOne`).
  A row is called by `RelationshipRow.name(in:)` (the table's `company · Employment` for the later of two relationship types' rows of one name is the table's
  alone).
  A relationship's own wrong or needed value marks its arrow only.
  `FieldCheck.mark(at: RelationshipRowKey)` is the row's mark; a reader of a field's path never sees a row.
- `FieldChecks` makes the part for a shape of a kind that is typeable and does not relate (`endKinds`, handed in by `TypesPlugin`: a note, a subboard, a frame;
  the rows are drawn on a note alone, so a subboard's or a frame's Needed and Only one are issues on the shape with no row to show them) in the arrow part's
  seat, with `(stamp, revision)`: every end, mark or lineage change moves the revision, so a part is made again by the next ask (cheap: no ruled row, no work).
  What names the notes whose verdict moved is the index: `notes` for a relationship drawn or deleted at the note, an end's rule or partition,
  a lineage or a membership change.
  A part names a title only for a row with no name typed (`RelationChecks.namesATitle`), so a rename of a type makes again only the notes whose words say one;
  a rename of a ruled row that keeps the partition names no note, and `rows: true` makes again the notes whose kept Only one issue says a row name the row is
  not called now (`rowErrors`: by row, each note with the name its issue says) and marks stale the words of those whose Needed issue says it (`rowNeeded`,
  `recheckWords`), for the words of Validation's issue (a Needed row's issue is kept like any, and its words went stale until the agreement test found it);
  a keystroke in an end of another relationship type makes none.
  A run says the same over its own graph (`noteProblems`, `relations(of:in: reading)`): a note the script draws or restates carries `problems` for a row it
  breaks (`field` is the row's name, `class` `needed` or `wrong`), and the error is among the run's warnings like any.

## What a run's writes reach

- **A run says what it breaks on a shape it did not write** ([command line](command-line.md#what-a-run-brings-to-shapes-it-did-not-write),
  [validation](validation.md)): `canvas draw` asks Validation which shapes its writes touch, checks each before and after, and warns of what is new.
  Types' answer is `FieldChecks.touched(by:reading:)` (`Checks/RunTouches.swift`, the `touches` of the rule over values and relationships):
  the reach of "What each change names" above and of `TypeIndex.onChange`, before a commit, read from the committed index,
  the reading's records and the run's own graph.
  It may over-name (the run compares the check before and after) and must not miss, and names nothing that is cheaper to leave out:
  - **A relationship** (a relating shape whose list has a marked type, in the committed graph for the record as it was,
    in the run's graph for the record as it is) drawn, deleted, re-aimed or retyped: the shapes at its ends,
    as they were and as they are (`shapesAtEnds(of:named:)`: each end as the record names it and, at a pill, every shape the pill names, admitted or not,
    so a note on another board is reached through the pill the run draws beside its start; what an end names is read once a question,
    so 2,500 relationships between a hundred notes read a hundred ends).
    An arrow that is no relationship before or after names nothing, and in a file with no relationship type committed or written a relating shape costs its
    record alone.
  - **An end** drawn, deleted, renamed or given a rule, **a mark** that comes or goes, and **a type at an end** that comes or goes:
    the run's graph has compiled its relationship type again (`RunGraph.recompiled`, `relationshipTypesCompiled(in:)`;
    walked only when the writes asked of include a type or an arrow bound to one, so a statement beside an end given a rule, asked alone for its line,
    names nothing of it, and in a run that compiled none no arrow is asked whether it is bound to one, most of what an arrow would cost);
    for each such type, the notes near and far of every end type whose rows differ between the committed graph and the run's
    (`TypeIndex.affected(by:)`, less the types: a rename is a difference, since an Only one issue says the row's name),
    its arrows where the types at its ends or its mark differ, and for a mark the shapes at those arrows' ends and the arrows drawn at the type (its loose
    ends).
  - **A type** whose text, title, own list, mark or being a type moved: what `typesChanged` reaches after a commit (`FieldChecks.reached(byTypes:)`:
    its instances and the types whose JSON refers to it, over and over) and the shapes whose answer says a type's name.
    A lineage or a membership change (and a list changed on a shape that is no type and that notes still name) reaches its instances near and far
    (`affected(by:)`) and, with a relationship type in the file, the arrows at each (they fit by another lineage).
  - **Any other shape** that came, went, changed its own types, became or stopped being a type, is a pill,
    or that a stand-in kind admits now and did not (or the other way): the arrows drawn at it and at the pills that name it,
    with those left bound to it at one end alone (`RelationshipIndex.arrows(at:in:)`: the committed connections and halves, and those the run drew); a pill,
    also the shapes it named and names and the shapes at the ends of the arrows drawn at it.
    And the arrows whose sentence quotes the shape by its label (`arrowsQuoting`).
- **The check of a shape the run reaches is the run's.**
  `FieldChecks.check(of:reading:)` makes a note's relationship part and an arrow's over the run's graph whether or not the shape itself changed in the reading
  (`relationProblems`, `noteProblems`), so a note the run touches is judged as one it draws;
  and it now says a loose end over a reading too (`looseEnd(of:reading:)`: the marks from the run's graph,
  which notes are types and what a pill names from the reading's records, whether the arrow is bound at both ends from its own record),
  which the run's check never said before (an arrow with no type answered clean, committed or not).
  A type's own warnings are said over a reading as well (`typeWarnings(of:reading:)`, [types](types.md#checks)).
- A subboard deleted puts every shape of its board in the writes (`Transaction.pending`'s `elsewhere`),
  so a relationship that ran through a pill to a note on that board is reached as the delete of the note itself is.
  CompositionTests' `drawBroughtFarShippedTests` hold it through `canvas`.
- TypesTests' `runTouchesTests` hold it: the owner's example through draw (one warning naming Ann on the edge's line, dry and real, nothing on the run again),
  the note's part over the run's graph for a note whose record is as committed, and, each made in a transaction thrown away (asked as draw asks:
  `validationTouched`, each shape's issues before and after over its own board) and then made for real and held against what Validation keeps:
  a relationship drawn, deleted, retyped and re-aimed; an end given a rule, renamed, made needed, deleted and drawn again; the mark taken off and put back;
  a type that comes to build on an end's type; a type restated (a value its fields now refuse, a field made needed:
  each instance warned of at the third level) near and far, an end made Needed (the notes at it with none warned of, `incomplete`), by hand and by a run;
  a relationship into a pill for a note on another board, a pill re-pointed, and the note behind two pills made private (each arrow into one warned of,
  as the board then says); a type deleted that another refers to; a loose end said in a run and reached by a mark;
  a rule set at a type with 1,000 instances (twenty said, 980 counted: the whole run 120 ms of the test thread's CPU in a debug build, held to 600);
  and 2,500 arrows that are no relationship naming nothing, with a relationship type in the file and with none (the question alone about 10 ms and
  7 ms, held to 60 and 40).
  Unit tests, not benchmarks: measured on a busy machine, and nothing here is in `./build.sh bench`.
  The seeded `relationshipAgreementTests` hold the same after every step of their typed runs (below), and,
  for the shapes Validation keeps an issue of the third level for, that they are exactly the shapes the fresh check calls incomplete,
  in the check's words (`verdictDifference`); TypesTests' `neededFieldAgreementTests` hold it for fields, over seeded steps of values typed and cleared,
  a field made needed and not, a type added, taken off, lost and made again, a note moved to another board and back, deleted and undone.

## The pair, for the select tool

- The two arrows at a relationship type are one line, so for the select tool the line is the type (`Sources/Types/IsA/EndSelection.swift`):
  Types gives Selection's `DecorationHits` a point on an end arrow (the front-most selectable shape there, `shape(at:)`, is an end by the index) as the type,
  so hover, a press and a right-click there are the type's, unless the type is selected or the half is: then the press is the half's (re-aim by its end handles;
  the first click of a double-click selects the type, the second is the half's and runs the open, which opens the card and so selects the type).
  Types' own `registrar.outlines` outlines the end arrows of every selected type in full and of the hovered one faintly, so no new point was needed.
  Delete, cut and copy of the type are as ever.
  RelationshipPairShippedTests hold it, over real presses.
- Find finds a relationship type by its name (`FieldFindPlugin`, "relationship type name", `look: .ring`): its title pill is hidden,
  so Titles gives Find nothing, and the hit rings the capsule (the whole box of the shape).

## Deleting a relationship type, and what is left behind

- **The delete takes the end arrows** (`IsA/RelationshipDeletes.swift`, Types' `willDelete`, registered by `registerRelationshipDeletes`):
  for each deleted id that holds the mark (`transaction.document[id]?[RelationshipProperty.self]`, one added-value lookup an id,
  and nothing else for a delete of shapes that are none: `endDeleteIdle`) it takes the type's end arrows (`RelationshipIndex.endArrows(of:reading:)`;
  the handler reaches the index through the transaction's `shapes.service(_:)`): the arrows the index knows (`endArrows(of:)`,
  O(its ends)) and every relating shape on the type's own board bound to it, each read again from the transaction's own record (`boundShapes(in:)`) so an end
  the same transaction drew counts, one it re-aimed at a note that is no type does not, and one whose other end was freed earlier goes (one pass over the type's
  board for the delete of a relationship type, which the core's own letting go makes for every delete); and deletes them with `transaction.delete(inFile:)`,
  whichever board each is on, in the delete's own step: one Undo brings the type and its end arrows back on every board,
  as whole files and as `BoardCodec` bytes.
  An end arrow is bound to the type (or a pill that names it) and, at its other end, to a type's note, a pill that names a type, or nothing;
  an arrow between the type and a note that is no type is a plain arrow and stays, let go of the type where it was drawn,
  and so is one between two relationship types.
  A delete from a board not shown by the core's `delete(_:on:)` or `delete(inFile:)` in a step on the board shown runs the same handler on the type's board.
  A step on a board that is not shown (`transact(on:)`, which `canvas draw` commits in when its board is not the one on show) cannot reach the board shown,
  and a commit that did would be dropped whole (`Transaction.mayReachBoardShown` is false there),
  so the handler leaves the end arrows on the board shown where they are, let go of the type, and the type is deleted; those ends say nothing,
  bound to a pill for a gone shape.
  Its ends on any other board go.
  **A locked arrow stays**: a handler runs where the core's refusal checks are off, so it asks `RelationshipIndex.isLocked(_:)` (`editor.isReadOnly(inFile:)`:
  a lock on the arrow, a frame that holds it, or its board) itself and leaves such an arrow, which the core lets go of the type where it was drawn.
  The delete of the type is never refused.
  A deviation from tldraw, written in [arrows](arrows.md).
  The step is named for what went ("Delete Note and 2 Arrows": the core counts what a `willDelete` handler deletes, `Transaction.deletedAlong`,
  and Selection's Delete names its step from it, app-wide: [selection](selection.md), [undo](undo.md);
  CompositionTests' `relationshipPairShippedTests` and `undoTests` hold the Undo item's title; a Cut of the type is named the same way,
  "Cut Note and 2 Arrows").
  Remove Type, the mark taken off, a type at an end deleted and a pill deleted take nothing along.
  Cut is a delete, so cutting a relationship type alone takes its end arrows, and pasting it back puts the type under its id with no ends (a `/move-to` of it
  leaves them).
  A subboard deleted with a relationship type on its board runs no handler for it (the board goes whole), so ends drawn at a pill for it on other boards stay,
  silent.
  Not taken: an end drawn at a pill on another board that is bound to the pill alone (free at its other end).
- **The loose end** (`FieldChecks.looseEnd(of:)`): one orange line, `This arrow isn’t attached at both ends.` (with the type's title for the first case),
  on an arrow of a relating kind that holds no `is` and no connection (it is not bound at both ends) and is bound either to a relationship type (the type's end
  of an arrow whose other end was freed) or, once its relationship type is gone (deleted, or moved to another board alone, which lets go of its bindings),
  to a type's note at its one end, with a name on it or a rule (`endRule`, only whether it holds one).
  An end with neither is indistinguishable from a plain arrow that lost an end, and says nothing; so does one left at a note that is no type.
  It is a function of the arrow's record, the marks and which notes are types, so it is right after a reopen and after an undo.
  A pill that names a type counts as the type at an end (`RelationshipIndex.typeAt`), so a locked end left at a pill with a name is orange too.
  In a file with a type and no relationship type ever, a named arrow that lost an end at a type's note says the line too: the arrow cannot say which it is,
  and the line is the one a deleted relationship type needs.
  The index names these arrows: when a mark flips (`relatingShapes(boundToAny:)`, one pass over the board's arrows) and when a note comes or goes as a type,
  or a pill is changed or its shape is (a note that stops being a type clears the line, one that becomes a type earns it), from `halvesAt`,
  the relating shapes bound to one shape and to nothing else, kept by the commits that name them (one pass over the file when it is compiled,
  then O(the shapes a commit names)), so no pass over a board is made for a type made, in a file with no relationship type too (the index does not return early
  for a membership change or for a change at a pill with such an arrow drawn at it).
  The cheap tests come first, so an arrow that says nothing of itself in a file with no relationship type reads only its own record.
- **A type related to itself** is two arrows, never one two-headed arrow, by each way in: two port drags (a type to the relationship type,
  and the relationship type back to the type: each an end, in its own step, the second stored bent apart from the first, `ArrowConnections.parallels`),
  one port drag from the type back onto itself, which makes the relationship type and both arrows in one step, "New Relationship Type",
  as a drag between two types does (and ⌘L on the type alone, the drag by keys, in the step Connect), `Relate to ▸ Person` on the type,
  and `Relate to Person` from the type's words (all three `newRelationshipType(from:to:)` with `from == to`),
  and one `canvas draw` script (`edge "Person" -> "Friendship"` and `edge "Friendship" -> "Person"`, the second bent by `EdgeRequest.beside`,
  run again `unchanged`).
  A relationship between two notes of the type then fits in either direction and a drag between them takes the relationship type at once.
  A note shows the relation in one row where the two ends are named alike (or unnamed on both sides, named for the type:
  `feature`) and in two where they are not; a row lists the far note of every arrow of its side.
  The type's own note says `↔` for the one row and `→` and `←` for two.
  **An arrow from a note to itself is a loop** ([arrows](arrows.md)), made as any arrow between two notes: a port's drag let go back on its own note,
  ⌘L on the note alone, and a script's `edge "Ann" -> "Ann"`; its release takes the one relationship type that fits it,
  as a drag between two notes does (a Feature's loop takes Feature to Feature), and a relationship type's own loop is plain.
  A type's is replaced by a relationship type from it to itself (the arrows above, through a new relationship type, the loop drawn deleted in the same step),
  and where that can't be made (a type in a locked frame) the loop is kept plain, as a drag between two types keeps its arrow.
  A row's pick still lists and takes no note itself (`relate` answers nil and the note shakes): a row is a list of other notes.
  CompositionTests' `relationshipSelfShippedTests` and `relationshipSelfDrawTests`.
  Each end arrow keeps its own `endRule`, and a row merged from both ends takes the union of the rules (`RelationshipEnds.rows(of:sides:)`).
## The mark and the lists (IsA: see [types](types.md#what-a-shape-is))

- Making and unmaking a relationship type by hand (`makeRelationshipTypes`, `makePlainTypes`),
  the pill's symbol and `editor.typeChoices(for:)` with its role partition and `ChoiceFit` are described with `/is-a` and Is a ▸ in
  [types](types.md#what-a-shape-is); they read `editor.relationships` for an arrow's fit (`fitting`) and for whether an arrow is an end (`end(_:)`),
  and write nothing of an end.

## What agents are told

- `canvas draw` writes a relationship type as `relationship: true` on a note with a `schema:`,
  an end as an `edge` between a type and it (its `text:` names the row, `endRule:` the rule), and a relationship as an `edge` with `is:` and `fieldValues:`;
  an edge is its pair and its `is:`, so two relationships between one pair are two arrows.
  Reading is today's words: `sticky-note[relationship]`, `arrow:is-a("Employment")`, `:start-of`, `:end-of`.
  The skill's first page for it is `.claude/skills/canvas/reference/relationships.md`, one story drawn in order on a board of its own that SkillTests run,
  which draws the types, the ends and the notes in the order a person would; a run sees the ends it draws (below), so they may be one script.
  SkillTests also hold the language reference's table of an edge's keys to `EdgeKey` and the arrow's attributes as `canvas kinds` says them.
  A note with no title is related by its id (`edge #<id> -> #<id> is: "T"`, the ids a query's row gave; [command line](command-line.md), ids as names):
  the page's section "A note with no title" does it with two untitled notes, and CompositionTests' `agentFirstMinuteTests` does board 1's,
  and a far one with no title through its pill (called what Mentions calls it, so its values);
  a relationship type with no title is named so as an end of an edge only, since `is:` names a type by its title.
- `canvas measure` of a document names the pairs of edges that are one line through a relationship type (`lines`,
  Types' `RelationshipLines` through Draw's `DrawLines`) as `EndArrows` makes them: one end on each side and two different shapes at the far ends,
  read from the end records alone (`ArrowRole`, so the types and relationship types the document draws count),
  so a render layer sees the arc the app will draw ([drawings](drawings.md); canvas-digest's check measures it: [digest](digest.md)).
- A run is laid out with the ends it draws ([command line](command-line.md): `Drawing.layOut()` lays the run's connections in beside its shapes,
  `provisionalConnections()`, and `apply` makes the edges before it settles).
  `graph(in: reading)` over that layout's reading and over the transaction's holds the run's ends,
  so a note drawn in the same script as the end that gives it a row is laid out at the size it will have: the row's `at` is the board's frame a moment later,
  a dry run says the same, and `canvas measure` of the script (laid over the open file's own context when it is given a board) says the same sizes.
  The rows are the ones the commit's `RelationshipChange.layout` lays out; a note of a type the script does not restate keeps the size it had before the run
  until the commit lays it out (a shape placed against it in that run is placed against the old size, and the same script again says `moved`: pinned,
  and said in the skill's "What will bite you"); a measure given a board keeps "every shape is new",
  so a relationship type it restates has none of the board's ends (the ends restated with it, or the type left out, measure as the run draws).
  A run of edges alone makes no arrows for the layout (`layOut()` returns at once with no shape to lay out).
  The arrow laid in for an edge through a reference to a shape the same script draws is made with that shape read from the run's items (`standsForShape`),
  so it is the arrow `connect` draws.
  CompositionTests' `drawOwnEndsTests`.
- What a run says of an arrow (`Engines/RelationshipDraw.swift`, `RelationshipDrawReport`, added to Types' one `drawReports` closure,
  which declares the members `is`, `endOf`, `fits` and `relates`): the row of an arrow has `is` (the titles of its types, an untitled or gone one as its id),
  and, by `ArrowRole.of` over its two end records as the run has them, `endOf` for an end (`{type, side, row?, needed?, onlyOne?}`:
  the relationship type's title, `from` or `to`, the end's typed name, the flags that are true) or, for a plain arrow between two notes,
  `fits` (the titles of the relationship types that would take it, `fitting(...).taken`, only when it has no `is`; `canvas draw` never picks one,
  the script writes `is:`).
  A relationship type's own row has `relates` (`{from, to}`, each the titles of the types on that side, or `"anything"` for a side with no end;
  the ends its arrows are judged by, `sides(of:)`, so one built on another with none of its own says that one's).
  Warnings, only on a row the statement changed: an arrow between two types, or two relationship types, that says nothing;
  an arrow from a relationship type to a note, which is no end of it; `endRule` on an arrow that is no end;
  a type on an arrow that is not a relationship type (found from the reading's own record of the type,
  so a type drawn in the same script on a file with no relationship type is warned of too);
  `relationship: true` on a note with no schema (the mark does nothing there); a two-headed arrow (`<->`) at an end,
  read from its start to its end (the report closure is handed whether the statement wrote `<->`).
  A misfit is drawn: its `problems` (`field: "from"` or `"to"`) and the run's error warning come from the check over the run's graph,
  and Validation's issue says the same after the commit.
  A connection a run deletes is reported on too, with the record as it was (gone from the transaction's shapes): its row has `is`,
  and a `delete edge` that names no `is:` warns when it took a typed arrow.
  Nothing here writes: draw never makes a note public, and never picks a type.

## Testing

- `Bond` (TypesTests, `RelationshipFixtures.swift`) is an arrow of the tests' own: words, two bindings, an edge in the empty slot of `BondEdge`, `typeable()`,
  `relating()`; `BondEdgesPlugin` fills Draw's `DrawEdges` with it (so TypesTests depend on Draw) and `Relay` is a pill over memos and slips with `calls:` and
  `fulfilling:`, admitting what a test marks open.
  No test of Types has an arrow or a reference.
- Rows: [types](types.md#relation-rows) holds what a note and a type note show of these ends (relation rows, pills, the dashed line,
  `RowBook.relationsChanged`).
- The gallery's `wordsStates` (`GalleryWords.swift`, appended to `relationStates`): board 6's "They offer it" frame as `Rel6-p1-words` (the Feature type
  selected, its words and a pill of Layer, one row, Layer apart), `Rel6-p2-offer` (the menu under the pill after a click, as its outline in a `.txt`: one item,
  highlighted, the type selected and not edited) and `Rel6-p3-related` (the board after choosing it: the relationship type small between the two, both arrows,
  the rows).
  A menu is not drawn offscreen, so how it looks popped up is seen in the app.
- The offer: `relateOfferTests` (when it is offered and when not, the click, the double-click and the hover, one step and its undo with the model not asked,
  the context-menu item, the self case, a type on another board, a type built on an end), `mentionedTypeTests` (a mention of a relationship type is plain words
  to the sync and the highlights and is left out of the `$ref` completion) and CompositionTests' `relateWordsShippedTests` (the acceptance steps W1 to W10 on
  the shipped notes: the model writes `purpose` only for "is in a" and a pill; the click, the item, the three shapes and the model not asked;
  the pill Mentions' again; Undo and Redo; both sides edited with the pill kept; the relationship type deleted and the offer back;
  a `$ref` to Layer and no offer; CompositionTests' `relateOfferShippedTests` (a double-click on an unlocked type begins editing and drops the menu;
  the self case with its arrows, rows and exact undo; a locked frame round both types refusing the choice; the type on a subboard made public and joined,
  one Undo across both boards; the name typed in the pill from the click and from the context menu, one step, the model not asked);
  the sync's answers are told from the highlights' by `SyncAnswers`, since a type drawn in full is asked about once as it comes into step).
- The deletes and the loose end: `relationshipDeleteTests` and `relationshipDeleteEdgeTests` (a relationship type deleted takes its end arrows in one step and
  one Undo is exact, as files and as bytes; a locked end arrow stays, orange with a name or a rule and silent with neither;
  an end on another board and one into a pill; a relationship type on a board not shown, by the core's delete across boards and by a step on its own board,
  which leaves an end on the board shown; an end freed earlier, one drawn or re-aimed in the deleting transaction,
  one re-aimed at another type after its end type is deleted; a locked end left at a pill; a type moved alone;
  what a type made costs in a file with no relationship type, at 10,000 arrows and at 100;
  CompositionTests' `relationshipDeleteShippedTests` (a script's delete on a board not shown, refused for a locked end, taking an end on another board;
  Cut and Paste); two types that share an end type; a delete of other shapes reads no ends, `RelationshipIndex.endDeletes` in debug builds;
  Remove Type and the mark taken off take nothing), `relationCheckerTests`' loose-end case (a name or a rule at a type's note; neither, a note that is no type,
  both ends, nothing: silent; the type stops being one and comes back; no relationship type left in the file) and the agreement test's runs with relationship
  types deleted and arrows locked, which must judge arrows left behind (`leftBehind`).
- `relationshipMarkTests` (the two properties and their guards), `typeChangeTests` (what `TypeIndex` tells),
  `relationshipRowsTests` (the merge and `ArrowRole` over hand-made values), `relationshipEndsTests` (ends, the fit, rows, names,
  relations and candidates over bonds), `relationshipIndexTests` (every way a commit changes the ends, undo included: a mark flip with no drawn ends,
  a type unmarked and the last relationship type gone, a lineage edit, an end edited on a board not shown, a relationship type moved alone, a pill re-pointed,
  a note that becomes a type, a drag and a switch telling nobody, a pill that is not admitted found as drawn, as opened and after its note becomes a type,
  a stamp dropped with its shape, and the cost of many marks in one commit), `relationshipAgreementTests` (a seeded run of edits and undos:
  after every step a second editor opened on the same file reads the same ends and rows, and whatever moved was named; with typed arrows also the verdict,
  above; the long runs are suites of their own so that a shard runs them at once: `relationshipAgreementPillsTests`, `relationshipRuleReplayTests`,
  `relationshipRuleFirstTests`, `relationshipRuleSecondTests`, `relationshipRuleThirdTests`, and `relationshipRuleKeptTests`,
  which makes the same thirty-eight seeds' steps again with nothing compared, to count how often Validation kept what a shape still needs across all of them;
  a second editor, and the main one of a run, are made over a registry the tests share, `sharedBondRegistry`,
  since a registry is frozen and registering the plugins cost more than reading a board), `relationshipFarTests` (every reading of a pill) and `bondDrawTests`
  (a script's edge), `relationCheckerTests` and `relationWordsTests` (the pure check and its sentences),
  `relationshipChoicesTests` and `relationshipMenuTests` (the mark by `/is-a` and Is a ▸, the pill's symbol, the role partition,
  a relationship type replaced in one step, a new type from an arrow's label), `relationChecksServiceTests` (each far change flips the verdict with no commit to
  the arrow and its undo flips it back, through a pill and across boards, a run, the counts of parts made),
  `relationChecksChangesTests` and `relationChecksBoardsTests` (a type between a note and a side's type deleted, the sentence kept after a type removed,
  deleted or renamed with its schema, two arrows quoting one note, the order trap, a board kept and taken back),
  `relationshipHandTests` (the mark and the lists by hand, read-only shapes, a mixed selection) and CompositionTests' `relationChecksShippedTests` (the check
  over real arrows, and the skill page's prose).
  ArrowsTests' `endsKindTests` hold the arrow itself: it relates, an arrow between a type and a relationship type is an end and one between two types is plain,
  whatever its heads.
- The release ([types](types.md#the-release-of-a-ports-drag)): the types that fit an arrow are Types' answer to Connections' one release list
  (`TypeReleasePlugin`, K14), rows after the channels' with a rule between, unchanged in what they give and when.
  `releaseTests` and `endDrawTests` (over bonds: the outcomes, the list and its picks, an arrow of a type, a pill, a query),
  `relationshipHoldTests` (a drag session of the tests' own, `Dragging`: a pass across a relationship type names no instance until the release,
  a released re-aim does, Escape and a free release leave nothing held, a held arrow no session names is counted by the next commit),
  ArrowPortsTests' `releaseHookTests` (real arrows and a real press), `newRelationshipTypeTests` and `nameCardTests` (the drag between two types and its name
  card: three shapes and no arrow between the types, the step, the card shown inside it, one Undo after it is dismissed, the kept step and what splits it).
- A run's graph: `relationshipRunTests` (a type, its ends, notes and arrows written in one transaction judged by each other with nothing committed;
  a committed type edited in the run; an end read through a pill, a free end and a pill that is gone; the log read once, n writes n applications;
  a note's relations over the run; a graph made again for another run or an older reading) and CanvasTests' `layoutReadingTests` (the log and the run number).
  `misfitWordTests` and `relationshipReportTests` are in [queries](queries.md) and [command line](command-line.md).
- A run against the commit (TypesTests' `relationshipRunAgreesTests`, `relationshipRunDetailTests`, `relationshipRunPillTests`, `relationshipRunFarWriteTests`,
  `misfitPillTests`, `relationshipRunFuzzTests`): scripts run dry, for real and again with each row held against the check,
  Validation and `:misfit` a moment later; 400 seeded runs of arbitrary writes (a pill re-pointed, a type unmarked, an end re-aimed,
  a deletion) held to a fresh compile of the file (types, marks, ends, rows, each arrow's check, a note's relations);
  a pill an end is drawn at re-pointed by the run; a write or a deletion on another board (CanvasTests' `layoutReadingTests` holds the log of it);
  `:misfit` with no relationship type and on a board not shown.
  `relationshipReportWarningsTests` holds the mark with no schema, `<->` at an end and the class `warning` of a row's problem.
- Where the chip (a plain type's, and `from`, `to`) sits on an arrow with no words (the relationship type's own pill is in the line,
  [types](types.md#what-a-shape-is)): the row centred on the arrow's middle, and on one that is not level then slid along the anchor clear of the arrow's body,
  only as far as it must; nothing here knows it ([adornments](adornments.md), Slanted open shapes).
- The arrow's card and the click on a chip (`chipClickTests`, `arrowCardTests`, over bonds with a canvas in an unshown window:
  the card a chip with fields opens, the arrow selected, no step, the menu for every other chip; its lines, its place,
  a step a field named for it that coalesces, Return and Esc, following the arrow, a type that loses or gains a field, a locked arrow,
  a card refused among skeletons).
  `relationCardTests` (a row's card: its lines, owners, stops and blank line; cells on two arrows,
  a pick and a removal as one step named for the row and one Undo; a commit from elsewhere splitting it; following the file;
  a far arrow's values in the same step; a locked arrow and a locked note; Return on a pill; a type with no fields; a row that is gone),
  `relationFaceTests`' `›` (after the pills and the count, room left, the card of a read-only note, the session of any other),
  FieldWriterTests' board that isn't shown, and CompositionTests' `relationCardShippedTests` (the shipped list:
  the arrow's menu has Go to its relationship type in Is a, the pill says the name and opens the arrow's card,
  the value typed there shows in the row's card and, the first, in the pill, and nowhere else on the board, a value typed in that is the arrow's,
  one Undo takes the session back).
  `chipCountTests` (the pill between notes: the name alone, then the first filled value in the chain's order and no number,
  following a rename or a change to the type's fields with no commit to the arrow and its undo, red on a misfit and keeping its value,
  a plain type's chip above it, none on a note's, a relationship type a script put on a note a plain chip, never red),
  `pillOfferTests` (the dashed pill and its list).
  `endArrowTests` (what an end is told of the line through its pill, [types](types.md#what-a-shape-is)) and ArrowsTests' `endLineTests` (how it is drawn,
  [arrows](arrows.md)).
  The chip and the pill of a misfit (`chipToneTests`, over bonds in `RelationScene`'s editor: red while an end is a misfit, plain once it fits or is free,
  turning with no commit to the arrow, only the relationship type's chip among several, plain with no check, and the pill in the row of the end that fits).
  On the arrow: [types](types.md#what-a-shape-is).
- Needed and Only one: `relationRuledRowsTests` (`ruledRows`, and what a commit names: a rule set or cleared, a rename that leaves the partition equal,
  a merge and a split by name, an end drawn or re-aimed, a type related to itself with a rule on one end),
  `relationCheckerTests`' note cases (the pure verdict for 0 to 3 relationships, Needed and Only one together, two ruled rows, a row named by its other type,
  the row's mark), `relationRuleVerdictTests` (Validation's kept issues against a fresh read after a re-aim by a drag,
  a row that a type's own end or a second type's replaces, a rename with a change of count, far changes of every kind, a rule set at 10,000 notes,
  a keystroke at a hub that breaks Only one) and `relationRulesDragShippedTests` (a real press re-aiming a relationship off a note in error),
  `relationRuleTests` (as the service and Validation hold it: amber with no issue and no ring, the error on the note and none on the arrows,
  every far change flipping a ruled note with no commit to it and its undo flipping it back, a rename of the row or of its type, a subtype's note,
  a note of two types) and `relationRowMarksTests` (the dot on a type's note, the amber `add layer`, the red pills and wave, drawn into a bitmap).
- Setting the rule: `endRuleTests` (the writer: the members named, the step names, both off, nothing for a rule already so or an arrow that is no end,
  several arrows in one step, a locked end; the menu's items, their checks, a pick and its undo, several ends, none on a plain arrow or a note,
  gone with the mark), `endRulePanelTests` (the End section for an end only, the boxes following the rule) and `selfRelatedRuleTests` (a type related to itself:
  Needed and Only one on the `from` end are not the `to` end's, through a rename of either, an undo and a `canvas draw` restatement).
  TypesTests' arrow is a bond with no box, so its menu is opened on a selection of two ends;
  a press on one sets the rule (the writer is held by `endRuleTests`).
- The gallery's `ruleStates` (`GalleryRules.swift`, appended to `relationStates`): `Rel2-p6-needed-type-row` (the amber dot on the type's row),
  `Rel2-p6-needed-empty-row` (a note's empty Needed row, amber), `Rel2-p6-only-one-broken` (the red pills with the wave and the ring),
  `Rel2-p6-only-one-issues` (the Issues sentence) and `Rel2-p6-end-menu` (the end arrow's menu as an outline, Needed unchecked and checked).
  Budgets: `ruleFanOut10k`, `endLabelRuled`, `incompleteRelations10k` ([benchmarks](benchmarks.md)); none has been run on a quiet machine.
- ⌘F: `relationFindTests` (an arrow's values found on the arrow and the hit on the relationship's pill, an edit, a field added to the type,
  a row's pills not searched; [find](find.md)).
- Only one replacing: `relationOnlyOneTests` (near and far, a rule taken off adding again, a second arrow by hand kept and the note's issue,
  byte-for-byte Undo across boards, a locked old arrow refusing the pick, the row's card) and CompositionTests' `relationRulesShippedTests` (real notes and
  arrows: an end marked Needed turns every empty row amber and lists the notes in `:incomplete`, a pick clears it, each Undo;
  with Only one a second pick replaces the first and a second arrow made without a pick is red on the note, the pills and Issues and none on the arrows).
- `Fixtures/added/relationship.v0.json` and `endRule.v0.json` are the properties' fixtures ([boards on disk](boards-on-disk.md)).
- The data on the arrow and in the card's costs ([benchmarks](benchmarks.md)): `relationshipChipsFrame` (the pills' values),
  `arrowCardKeystroke` and `relationCardKeystroke`, and the unit test `relationCardOpen`; none has been run on a quiet machine.
- Benchmarks ([benchmarks](benchmarks.md)): the release's `endLabelKeystroke`, `endReach`, `relationshipPassIdle`,
  `relationshipTitleKeystroke` and `pillLayout`, and the unit tests `releaseFit` and `relationshipLanding` (`releaseCostTests`);
  `relationshipIdle` (a keystroke in a file with no relationship), `relationshipDragIdle` (a drag event of every shape of a file that holds 2,500 relationships)
  and `relationshipIndex10k` (the index as the file opens, by difference).

## Setting the rule

`editor.setEndRule(_:needed:onlyOne:)` (IsA, `EndRules.swift`) is the one writer of `endRule`: it passes by an arrow that is no end (`relationships.end(_:)`),
writes the members named and keeps the rest (both false take the property off), and makes one step named for the first change (`Make Needed`, `Make Optional`,
`Allow Only One`, `Allow Several`; several arrows at once are one step).
A read-only arrow is refused by the core and shakes while the rest change; nothing is written, and no step is made, for a rule already so,
and it answers true only when a commit was made (false for an end the core refused whole).
The arrow's context menu (`Needed`, `Only one`, checked by what every selected end has, shown only while every selected shape is an end) and its panel (an End
section in the Types tab, two checkboxes) call it; `canvas draw` writes the property (`endRule:`), merged member by member.
A type related to itself has two end arrows between one pair of notes, and each keeps its own rule.
Setting a rule at a type with many instances names them in `notes` and so rechecks them in its commit, like a schema edit ([benchmarks](benchmarks.md):
`ruleFanOut10k`).

## Relating from a row

What a person does with a relation row (the keys and the list are in [types](types.md#typing-in-a-row)):
`editor.relate(note, to: other, in: row, step:)` and `editor.unrelate(arrows, shaking:, step:)` (IsA, `FarNotes.swift`), `RelationStep` (`.own`, a plain step;
`.card(key:)`, joined to an open card's), and `farVerdict(of:)` (Draw's, `DrawFar.swift`).

- `relate` makes one arrow of the row's relationship type through `registry.drawConnection` and writes the `is` on it in the same transaction ("Add
  Relationship"; two picks are two steps).
  The arrow runs by the row's side (`drawSide`): from the note where the row is on the `from` side, else into it;
  a row on both sides takes the side the picked note does not fit (`RelationshipGraph.drawSide(of:picking:)`), so the arrow fits.
  Nothing is written to either note.
  A row whose rule is Only one (`row.rule.onlyOne`) and in which the note already has a relationship is replaced by the pick:
  the arrows it holds there (`relations(of:in:)`, near or far) are deleted in the same transaction by the delete `unrelate` uses,
  with the pills they empty (except one the new arrow is drawn to), and a locked one refuses the whole pick,
  so the step is still the one `Add Relationship` (or the card's) and one Undo returns the old arrow.
  By hand nothing is replaced or refused: a second arrow drawn at a port is the note's issue.
  It answers nil, with nothing changed and no step, for a note that is read-only or on a read-only board (the core refuses it and the note shakes),
  a note not on the board shown, the note itself, a row whose type is no relationship type, nothing that draws connections, a pick that cannot be made,
  or a step the core refused.
- A note on another board is related through a pill on the board shown (`FarVerdict`: `here` an arrow straight to it; `reads` a pill can stand for it as it is;
  `fulfils(needs:)` it is made what the pill's kind needs, `public`, in the same step, and the list says so first;
  `cannot` it is private and its board is read-only or it is locked, no kind can stand for it, or it is on no board).
  The far half is Draw's, written once for whatever picks a far shape (`DrawFar.swift`: `FarVerdict`, `FarVerdicts`, `StandInRoute.placePill`,
  and the `PlacedPill` it returns, which `claim`s and `put`s the pill in a transaction; Connections' ⌘L picker and `newRelationshipType` call it too,
  [connections](connections.md)), and `relate` calls it with `.host(note)`.
  One transaction: `standIns.fulfil` on the far record (`update(inFile:)`), admission asked again as the step leaves the far note,
  the pill reused (`StandInRoute.existing`, `.host(note)`: the one this note already has an arrow into for it) or made as a run makes it (told where it sits
  where another shape has the far note's title, `StandInRoute.seat`, so it says where the note is) and inserted at `StandInRoute.landing` (the rect a
  `canvas draw` run gives the same pill) and settled, the arrow made with `standingFor:`, and a throw on any refusal, so nothing changes and no step opens.
  Types learns no pill kind and no publicness: the kind, the word and the making are the stand-in kind's.
  One Undo returns both boards byte for byte.
- `unrelate` groups the arrows by the board they are on, adds the pills each board's delete leaves with no arrow (`StandInRoute.emptied`;
  a pill another arrow still runs to stays), and deletes with the core's `delete(inFile:)`, whichever board,
  in one step on the board shown (a delete from the far note's own row does not switch boards, and its Undo does not either).
  A locked or read-only arrow or pill, or a board that cannot change, refuses the whole delete: nothing goes, no step opens, the note whose row asked shakes.
- `newRelationshipType(from:to:)` takes `from == to`: a type related to itself is two arrows (one into the new type and one out of it, never a two-headed one),
  the second asked of the connection maker beside the first (`beside:` names it, so the two are stored bent apart: [arrows](arrows.md)),
  and the new type lands beside the type.
  Three ways reach it: a port's drag from a type back onto it (its release, [types](types.md#the-release-of-a-ports-drag)),
  `Relate to ▸` and the type's own name (`relateToItself`, below), and the words' offer of a type that mentions itself.
  It accepts one end on another board: the far type is related through a pill as above, the new type lands beside the near one (`Surroundings.near`) and the
  pill beyond it.
- `RelationPicker` (Form, [types](types.md#the-list-of-notes-a-row-or-a-cell-hosts)) lists the notes: `relationships.instances(for:)` (the instances,
  near and far, of the row's other types through the chain, less types and relationship types), less the note and the notes its row shows,
  less the notes `farVerdict` says `cannot`; an open side lists any note of a kind that draws rows.
  A note with no title or words is in it, named by its values (`FieldValues.name`), and one with nothing in it (`listingUnnamed`).

## Relating from the words (the offer)

Words never draw, and one click does.
`RelateOffer.swift` (IsA) is Types' face (Selection's `shapeFaces`, registered by `registerRelateOffer` beside the rows' faces),
asking `RelateOffers.find(at:on:in:)`, and each offer is a part of the type (⌥Tab, `RelateFace`, its press the click's menu; its id is the offer,
`RelateFace.Offer`, shape and target, never the pill's frame, so the focus stays when the type moves) and an item of `Relate to ▸` in the canvas's context menu
wherever on the type and the selection's (so the Shape menu: `TypeMenus.swift`, no point needed, one item per type its words offer, titled by the type),
both asking `RelateOffers.offers(on:in:)`, the same test over every pill; the menu and the item are `RelateOffers.menu(for:in:)` and `title(for:in:)`,
and what the item does is `editor.acceptRelateOffer(_:)`.

- **Where it is offered.**
  A pill in the words of a type (a shape that holds `schema`, and no relationship type) that names a type that is no relationship type
  (`TypeIndex.canBeEmbedded`: a mention of a relationship type, a plain note or a dead pill is Mentions' and nothing else), live,
  on the board shown or on another that a pill can stand for (`farVerdict` is not `cannot`),
  where the type does not hold a `$ref` to it (the words say a part) and no relationship type already joins the two types in either direction
  (`RelationshipGraph.relationshipTypes(joining:and:)`, a type that builds on an end's type counting as it).
  A type that mentions itself ("friends with another @Person") is offered `Relate to Person`, until a relationship type joins it to itself.
  Not on a read-only board, not while the type's words are edited, not drawn as a skeleton (a face is never asked there, and the context-menu item is left out),
  not with no engine that draws connections (`registry.drawsConnections`).
  A locked type is offered: the click changes no record of its own, and its ports draw arrows as any.
- **The cost of being asked.**
  The face is asked on every pointer move over a shape ([benchmarks](benchmarks.md): `relateOfferMove`):
  it returns after one lookup of an added value on a note that is no type, then a few tests, then the pill under the pointer (`mentionPills`,
  a memo hit the second face to ask shares with Mentions'), and only on a pill the schema's bytes and the file's relationship types.
- **The click.**
  Types is listed after Mentions, and a face source is asked last plugin first, so Types' is asked before Mentions' and Mentions' handles every pill this one
  answers nil for, exactly as before.
  A click pops one menu under the pill (`editor.popUpMenu(_:below:highlighting:)`, so Return takes it), the item `Relate to Layer` (`TypesStyle.relate(to:)`;
  for a type on another board whose pill would make it public, `Relate to Company · will be made public`, as the row's list says it).
  The click does not begin editing; a double-click does what a click on a pill did before (`beginEditing` at the pill, or,
  on a type that cannot be edited because it is read-only or its kind has no editing view, follows the pill, `mentions.follow`),
  the second press dropping the menu the first queued; the pointer over the pill hovers the type it names while that type is on the board shown.
  Only the single click changes.
- **The item.**
  `newRelationshipType(from: the type whose words mention, to: the type mentioned)`: the writer the drag between two types calls,
  one step "New Relationship Type" with the name typed in the pill inside it, the direction the words' ("Feature is in a Layer" gives Feature `layer → Layer`
  and Layer `feature ← Feature`).
  Neither side of either type is written, so the sync hears no change and no model is asked.
  A nil from the writer shakes the type (`refuseChanges`).
  A choice that is stale (the two were related, or one stopped being a type, after the menu was made) changes nothing and shakes nothing.
  A type on another board is related through a pill, as a row's far pick does.
  A type related to itself is two arrows (`from == to`, above).
  One Undo takes the type, both arrows and the name back, and the offer returns.
- **The type itself.**
  `Relate to ▸` on one type also lists the type itself, by its name, last, whatever its words say (unless they offer it already,
  and not while its words are edited, when theirs are not listed either), while it relates (`RelateOffers.offersItself`: Types' `canRelateToItself`,
  a type and no relationship type, and the offer's own conditions: a board that can change, something that draws connections),
  and lists it again once it is related to itself, since a type may be more than once: the drag from a type back onto it, by keys.
  Its pick is `editor.relateToItself(_:)`, `newRelationshipType(from: type, to: type)`, one step "New Relationship Type", a nil shaking the type.
  It is no ⌥Tab part, having no pill: the menu is its way (the Shape menu, Show Context Menu).
  CompositionTests' `relationshipSelfShippedTests` hold it beside the drag.
- A mention of a relationship type, in another type's words or in a schema, is never what a mention embeds: `TypeIndex.canBeEmbedded` is asked by the sync,
  the highlights and the `$ref` completion ([types](types.md#the-model)).

## The pill's keys

- The pill is walked as a typed note is, its words, its rows, then the next note: its name, then the card that defines it (its parts), then the next note.
  Tab in the name ends it and opens the card at its first line past the name (the name is the pill's own stop, so the card's Name stop is passed both ways:
  `DefinitionView.passesTitle`; Open Fields starts at it and walks it), remembering the stop a key brought the keyboard in at (`DefinitionView.entry`),
  so ⇧Tab there goes straight back to the name (P4), and every field and option line between is visited once each way (P3);
  Tab off the card's last stop goes on to what the pill's kind says (`DefinitionWalks`, a Form point a kind fills with `definitionWalk`:
  a note's is `NoteHops.editNote(.next)`, the next note at its words), else round to the name;
  ⇧Tab off the card's first line past the name comes back to the name (`beginEditing`); ⇧Tab in the name ends it and edits the previous note at its last stop
  (`NoteHops.editNote(.previous)`, `startsAtLastRow`), never the card, or with no other note comes round to the card's last stop;
  and ⇧Tab from the next note's words comes back into the card at its last stop (`NoteHops` opens it `fromEnd` for a pill).
  Escape and Return on a blank `add field` close it leaving the type selected and the canvas with the keyboard.
  The card also opens from the pill's part (⌥Tab, "Fields") and Open Fields, at the name.
- Open Fields (`FieldsCommand.swift`, Rows, `openFields`; in the selection's menu, so the Shape menu; no key):
  enabled when the only selected shape is an arrow of a kind that relates (`registry.relates`, naming no kind) whose relationship types give it fields,
  which opens its card (`openRelationshipCard`), or a relationship type drawn as a pill, which opens its definition at its name;
  with that card open already it is off (a click on an open card's row closes it, the command does not).
  The arrow's card closing by keys (Escape, Return on the blank line, Tab off its last stop, ⇧Tab off its first) leaves the arrow selected,
  the canvas having the keyboard (`ArrowCards.swift`'s `closed` and `tabbedOut`).
- CompositionTests' `notePillWalkTests` walk it with `KeyWalk` (the cycle note, name, the card's lines, next note, each step's inverse;
  into the card from the next note and out of its first stop; alone on its board) and `typesKeysShippedTests` hold Open Fields and the arrow's card.

## Not built

A move that re-binds a crossing end is not built.
