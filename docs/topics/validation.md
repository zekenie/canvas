# Validation

Validation: rules and their issues, the schema rule, what each commit re-checks, rings on the canvas,
a rule's place in a value and rechecking shapes no commit named, where issues show, and the issue walk (one issue at a time through the file, across boards,
with scopes the owners of sources give; its band over the panel, its light, the "9 of 63" on a warning line,
and its list by board over the current stop's Issues tab).

Related: [properties and schemas](properties-and-schemas.md), [titles](titles.md), [boards](boards.md), [mentions](mentions.md),
[detail panel](detail-panel.md), [table of contents](table-of-contents.md), [queries](queries.md), [command line](command-line.md), [adornments](adornments.md),
[drawing](drawing.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [A tab of status lines: Validation's Issues tab](../plugin-system.md#a-tab-of-status-lines-validations-issues-tab),
[Walking issues](../plugin-system.md#walking-issues-validations-issue-walk), [Marks: Validation's dots](../plugin-system.md#marks-validations-dots).

## Architecture

- Validation (platform, a trait) is ESLint's model: rules (`x.validate { shape, context in … }`, `registrar.validate(P.self)`,
  and `scope.validate` on the kinds a scope reaches: `registrar.forShapes(holding: ColorProperty.self) { $0.validate { … } }`,
  Colors' on the kinds that hold a color, and `forEveryShape` for the schema rule every shape has; `ValidationRules` takes scopes,
  so a rule for every kind with none is refused, [plugins and kinds](plugins-and-kinds.md)) find issues on a shape, each `.error`,
  `.warning` or `.incomplete` (`Severity`, in that order of worth): an error makes a shape invalid, a warning only flags it, and the third, under a warning,
  says the shape still needs something (a value its type calls needed, left empty; any rule may say it) and **shows nowhere on the board** (below).
  Validation's own rule, for every kind, checks each shape against its kind's schema (`registry.schemaViolations(of:)`):
  each violation is a warning about the property it's in ("Title is 95 characters long, and should be at most 80.", `field: "title"`).
  The overlay outlines a shape red with an error, orange with warnings alone, and not at all without issues that show (an `.incomplete` one is not among them),
  nor while it's being edited (`editingShapeID`: what it says is still being written), at every zoom.
  In full it isn't outlined for what it says itself, where it's about (`shapes.issuesSaid { shape, issue, editor in … }`, the `IssuesSaid` point, asked of
  the issues of a shape in view as it's drawn: a page with a mistake under the words it's in): the ring is the worst of the others'.
  Every other face of such an issue is as ever: the tab, the dot, VoiceOver, `:invalid`, and the map zoomed out.
  A shape with a ring is drawn as itself however far away it is seen from (`registrar.marksShapes`, [drawing](drawing.md#shapes-drawn-for-the-distance)),
  so an arrow with an issue isn't lost in a line for several.
  In full, each ring is stroked alone and follows the shape's outline, 3 view points outside where the canvas strokes that:
  a closed shape's outline stands off its edge `editor.outlineGap` (4) view points ([the editor](editor.md)),
  so its ring is 7 out of the edge and clear of a selected shape's accent line, the same for every kind,
  and outside the rings of tinted outlines the core draws round it (Neighbors' lights: `OverlayContext.tintedOutset(of:)`,
  4 view points for each ring past the first, counting a selected shape's tint a ring further out and none for an open shape,
  so a shape two lights outline has its ring 7 + 4 = 11 out, and the overlay grows what it culls by `greatestTintedOutset`),
  and an open shape's (an arrow's) is on its line, so its ring is 3 out of it, both sides of the line and once round what is closed in it
  (the box its pill or its words are in: no second ring inside that one, over the pill's padding) (its kind's `indicatorPath`,
  read through the core's `registry.indicatorPath(of:in:)`, grown by `CGPath.grownOutward(by:isClosed:)`, the core's path arithmetic,
  which also stands any outline that isn't a rect off its shape, and kept per shape until the shape or its outline changes,
  or an open shape's line as it is drawn (an arrow stops over a title that wasn't there: [arrows](arrows.md)), or the zoom by more than a tenth,
  or the standoff, or the tinted outset, `ValidationRings`), and is a rounded rect around the bounds, grown the same, for a shape under 32 points on screen;
  zoomed out (`OverlayContext.drawsSkeletons`), a map of where the problems are among thousands,
  each closed shape's is a ring around the bounds with square corners, grown from no outline (an open shape's, an arrow's, follows its line as in full,
  stroked alone after the run before it: a long slanted arrow's bounds were a box over what's beside it) (and by the tinted outset,
  3 + 4 out of the frame for a shape two lights outline), a run of one color filled as one path in paint order,
  so a front shape's still covers a back one's (rects in one path cost a fraction of stroking each, 4,800 at 10% in 2.7 ms against 21,
  while rounded outlines in one path cost ten times each stroked alone); `ValidationResult.worst` allocates nothing,
  since the overlay reads it for every shape in view; it and `worstFirst` (the lists' order) are of the issues that show (`Severity.shows`:
  an error or a warning), so a shape whose issues are all `.incomplete` has no `worst` and an empty `worstFirst`, and `isValid` is true of it.
  The engine keeps such a shape's issues like any (its cache, its lookups, what a commit re-checks, `recheck`, `affected`, `touches`, `cachedResult`),
  and whoever asks for them reads `ValidationResult.issues`.
  A `ValidationIssue` may say where in its field's value it is (`path`, a JSON Pointer, `.error(_:field:path:)`; nil for the field as a whole),
  which the engine keeps with the issue and `validationIssues(of:in:)` returns, and what can be done about it (`actions`, `IssueAction`:
  a title and what it does, `@MainActor @Sendable`; two the same when their titles are, so a verdict checked again with the same issues is the same verdict),
  the buttons of its line in the Issues tab (LanguageRules' Ignore and Show Rule); an action may carry a `role` (`IssueActionRole`, `.ignore` for now:
  what it is for, for a reader that must find it other than by title; equality and hash stay by title).
  An issue may carry a `source` (`IssueSource(plugin:key:)`, `Hashable, Sendable`: an opaque key for where it comes from,
  so a plugin's issues are found by key and never by matching their sentence; nil unless the rule says, and defaulted nil on the init, `.error` and `.warning`;
  part of the issue's equality, kept by the engine and returned by `validationIssues(of:in:editor:)`; a sourceless issue is told apart by its shape,
  field and path, and the occurrence among equal ones, never by its words, which may carry figures a fix changes).
  LanguageRules' warnings carry one ([language rules](language-rules.md)).
  Rules see other shapes only through `ValidationContext` (`context.shape(_:)`, a lookup it notes, `context.reading`, the file as the shapes read it:
  the editor's committed one, a transaction's mid-way, nil where nothing is laid out, for a rule that answers from a service's kept state and must not where the
  file isn't the committed one (`reading.isChanged`), no lookup noted, and `context.registry`, for a rule over every kind that asks about kinds,
  which is no lookup; `context.service(_:)` for a rule over what a plugin keeps across the file, nil where shapes are checked without an editor;
  `context.committedService(_:)` for a rule that asks a plugin what it knows of the file as committed, the editor's,
  else the one lent to what checks the shapes (a transaction's, `canvas draw`'s check before it commits), never of what the shapes being checked change:
  whether a type's chip's query reads, [language rules](language-rules.md)); `ValidationEngine` re-checks the shapes each commit's `ChangeSet` names,
  those whose rules looked one up, and those a rule's `affected` names (`affected: { changes, editor in … }` on the same three and `ValidationRule`:
  for a rule that reads a service, the shapes a commit may change the issues of without changing them, on any board, O(changed),
  asked once every service has the commit (`documentDidSettle`, so a rule's answer may read any service's: Types' check, the colors),
  or first by a read of what it affected; on a board it keeps, they're checked once it's taken back).
  `engine.recheck(ids)` checks shapes again though no commit named them, for a rule that reads state outside the shape and the shapes it looks up that changed
  with no commit to say so (a service's: a field's caret left, a relationship's verdict moved; what a commit reaches is the rule's `affected`):
  on the board shown they are unchecked now and the ring redrawn, on a board it keeps they are filed for when it is taken back;
  it tells the table of contents itself (`contentsDidChange(for:)`, a no-op where there is none: a recheck may come with no commit at all),
  and adds the ids to what `affected(by:)` names for the current revision, which the table of contents asks once every service has the commit; nothing for none.
  `engine.affected(by:)` is what a commit may change the issues of beyond what it changed (`dependents(on:)`: those whose rules looked up a shape it changed,
  and, for a shape it only moved, only those whose rules read where shapes are; and what the rules named; given `elsewhere`,
  the table of contents' catch-up on going back, what they named there meanwhile): what `ValidationContentsPlugin`'s marks read again.
  A rule whose issues follow from what shapes are, never where, says so (`ignoringMoves: true`, on `x.validate`, `registrar.validate(P.self, …)`,
  `scope.validate` and `ValidationRule`; never a rule that measures distances or finds overlaps): a commit that only moves shapes (`ChangeSet.moved`,
  the shapes a commit only moved with `Transaction.moveBox`, which a drag and `translate` use: a drag moves every shape it drags,
  every event) runs it for none of them, neither those it moved nor those whose rule looked one of them up,
  each keeping what it found (kept per shape and per rule, so issues stay in the rules' order), while the other rules run as ever.
  Validation's schema rule ignores moves (and keeps each shape's verdict until the shape changes other than by moving, for the re-checks a lookup brings),
  and so does Mentions' (`MentionValidationPlugin`), so a drag of a subboard 100 notes mention re-checks none of them.
  It checks the board shown (a board never shown isn't checked: its issues show once you enter it), and keeps what it found (issues, lookups,
  what's left to check) per board in a `BoardStash`, so going back to a board checks nothing.
  `registry.validationIssues(of:in:editor:)` runs a shape's rules against any `ShapeContext` (a transaction's), with schema verdicts of its own,
  and the editor's services if given one (Validation's `ValidationQueriesPlugin` passes it).
  `engine.cachedResult(for:)` is a verdict as the engine holds it, checking nothing (`CachedVerdict`: `.current(result)`, nil for no issues,
  for a shape on the board shown once the engine has read that board, while the shape isn't waiting to be checked again (the rules' `affected` for the last
  commit asked first, if they haven't been); else `.unknown`): it never runs a rule, for a reader that mustn't make the engine read a board (a query's
  `:invalid` and `:warned`, through Validation's `ValidationQueriesPlugin`, which runs the rules itself where it's unknown).
  Validation shows the issues itself, in plugin values of its own that a list may leave out (it imports DetailPanel and TableOfContents for them):
  `ValidationDetailsPlugin` in the panel's Issues tab (worst first, each issue's `actions` its line's buttons, `DetailStatus.actions`; the footer stays empty),
  `ValidationContentsPlugin` as the dot on a row in the table of contents; and a module that imports Validation may add rules,
  as Mentions' `MentionValidationPlugin` warns about mentions that can't work ([mentions](mentions.md)) and Boards' `PathValidationPlugin` about paths two
  shapes share ([boards](boards.md#a-shapes-path-and-the-warning-of-one-two-shapes-share)).
  Its callers are Types': the caret coming to a field or leaving it, or the shape's editing ending (`FieldChecks.typing`,
  which Types' wrong-value rule leaves out while it is set), a board switch while a field has the caret,
  and a change of relationships (`RelationshipIndex.onChange`: the arrows and notes whose ends, fit or marks moved,
  so an arrow that no commit touched is a misfit or fits again, a drag's release among them, which is no commit);
  what a type's edit reaches is the rule's `affected` (`FieldChecks.affected(by:)`).
  A file put in place with a switch of board keeps nothing found on any board, as the table of contents keeps no rows:
  a board as it was may hold shapes whose rules read what the new file changed elsewhere (a type, a color's name, a title), which the switch names none of.
  The rule over added values (`TypeValidationPlugin`, [types](types.md#checks)) makes a wrong value an error and a needed one an issue of the third level
  (`.incomplete`: no ring, no Issues line, no dot, not `:invalid`, valid, and `:incomplete`); the Issues tab is made when the panel is,
  so it shows a caret's leaving the next time, and the ring waits for editing to end, as for any shape.
- **The Rules tab is declared here** (`RulesTab`, `Sources/Validation/RulesTab.swift`, `.before(StyleTab.self)`, so a type's tabs run Connections, Schema,
  Rules, Style, then Issues): the rules a shape is held to, whichever plugin's.
  Validation puts no section in it, and a tab no section is shown in is not in the panel; LanguageRules' English rules on a type are a section,
  Constraints' are others (a container's constraints and the shapes inside that break one, a holder's list: [constraints](constraints.md)),
  and it is declared here so that a module below LanguageRules can put a section in it without importing LanguageRules.
  A tab's sections come in plugin order (a section has no order of its own), so a section meant to follow the type's rules must come from a plugin listed after
  `LanguageRules.RuleDetailsPlugin` in `Package.swift`'s ships list.
  Its title is `ValidationStyle.rulesTab`.
- VoiceOver says the issues that show of a shape on the board shown as states, after what it is: "Checkout, Note, 1 error,
  2 warnings" (`ValidationPlugin.accessibleIssues`, `forEveryShape`, since every shape is checked; `ValidationStyle.errors`, `.warnings`);
  the third level says nothing, as it shows nowhere ([accessibility](accessibility.md)).
- Types' value rule also says a note's relationship rows: more than one where a row allows one is an error on the note (`field` the row's name),
  a Needed row left empty one of the third level,
  at the row's name ([relationships](relationships.md#the-check-on-a-notes-rows-checksrelationchecksswift-fieldchecks));
  the index names the notes whose verdict moved and the check's `recheck` reaches them, and the check makes again the notes whose kept Only one issue says a row
  name the row is not called now (`rowErrors`), and marks stale the words of those whose kept Needed issue says it (`rowNeeded`, `recheckWords` below),
  since Validation keeps the words of each issue it holds.
- **What writes touch before they commit.**
  A rule's `affected` is asked of a commit; a run (`canvas draw`'s, which may never commit) is asked the same of writes still in a transaction:
  `touches: { changes, shapes in … }` (beside `affected:` on `x.validate`, `registrar.validate(P.self, …)`, `scope.validate` and `ValidationRule`),
  given what the writes did (`transaction.pending`, a `ChangeSet`: added, changed, `moved`, removed,
  and `elsewhere` for other boards) and the shapes as the writer has them (`transaction.shapes`: its `reading` is the file mid-way,
  `reading.service(_:)` and `shapes.service(_:)` the editor's services, committed), answers the other shapes, on any board of the file,
  whose issues the rule may now find differently.
  It may name more shapes than change (whoever asks compares each one's issues before and after) and never fewer,
  and it costs what was written and what that reaches, never the board.
  `registry.validationTouched(by:in:)` is the one function that answers for every rule: each rule's `touches`, and,
  where the context is an editor's or a transaction's and the engine has checked the board shown,
  the shapes whose rules looked a written shape up (`engine.dependents(on: changes)`: what the commit would check again,
  a shape that only moved counting for the rules that don't ignore moves alone), never one of the written shapes themselves.
  `transaction.pending` is what the commit would hand services, so a board the transaction takes (a subboard's delete) puts every shape the board held in
  `elsewhere`: a rule reaches what those shapes' going breaks (a relationship that ran to a note on the board, a type root notes were of).
  A rule that reads which shapes the run leaves (Boards' count of holders of a path) reads them through `reading.shape(inFile:)`,
  which has none of a board taken.
  So a rule that reaches other shapes through `context.shape(_:)` alone needs no `touches` (Mentions':
  a target a run changes so that it cannot be mentioned where it is reaches its mentioners through the kept lookups; a target deleted is no issue,
  its pill says so); one that reads a service does (Types' and Boards', below).
  Its caller is `ValidationChecksPlugin`, for `canvas draw`.
  ValidationTests' `touchesTests` hold it over fixture rules: what a rule names, the engine's lookups (none before it has checked the board,
  a move reaching only rules that read where shapes are, a shape the delete wrote too left to the writer),
  a board not shown both ways with its shape checked over `shapes.over(document)`, nothing for a write that reaches nothing, a part of the writes asked alone,
  and each rule asked once whatever the board holds.
- **Every shipped rule, and what a run can bring to a shape it did not write.**
  Validation's schema rule: nothing (a shape's own properties against its kind's schema).
  Types' schema-text rule (`SchemaReadings.issues`): nothing (the type's own text).
  Types' rule over values and relationships: `touches` is `FieldChecks.touched(by:reading:)` ([types](types.md#checks),
  [relationships](relationships.md#what-a-runs-writes-reach)): a type restated reaches its instances, a relationship drawn or deleted the notes at its ends,
  an end drawn or ruled its end types' notes.
  Types' rule over a type's own warnings (a `$ref` to a type that is gone, a `$title` that titles nothing):
  it answers over a run's reading (`FieldChecks.typeWarnings(of:reading:)`), and the types it reaches (those that refer to or build on a type written) are named
  by the rule over values.
  Mentions' rule: the kept lookups, above.
  Boards' rule (a path two shapes share): `touches` names the other holders of a path a run's writes give a shape or take from one,
  and what is inside a container a run renames or puts elsewhere, and the rule answers over the run's reading (`PathIndex.sharedKey(of:in:)`,
  a written shape's path worked out from the reading's records and `reading.board(containing:)`:
  [boards](boards.md#a-shapes-path-and-the-warning-of-one-two-shapes-share)).
  References' rule (a pill's query the engine cannot read): nothing (the pill's own query;
  a shape deleted or made private that a pill stands for is no issue of the pill's, which shows it;
  an arrow of a relationship type drawn at such a pill is Types').
- `ValidationChecksPlugin` (`ValidationChecks.swift`, Validation's own, filling Draw's `DrawChecks`) gives `canvas draw` the issues a shape it drew would show,
  checked with no editor, and, of what a run wrote, the other shapes to look at (`validationTouched(by:in:)`) with the command that lists what a run brought to
  more shapes than it says (`canvas query ":invalid, :warned, :incomplete"`: an error, a warning or what a shape still needs,
  since a run's count is of all three).
  A rule whose answer comes after a commit (Constraints': a standing query's) can't be judged by a run before it commits;
  a real run asks the same check again over the committed file once Topology has settled (Draw's `laterIssues`),
  so what its writes break is said then ([command line](command-line.md#a-real-run-waits-for-the-answers));
  a list without Draw leaves it out ([command line](command-line.md)).
- **Who reads a level, and what each does with `.incomplete`.**
  The rule is that an issue of the third level does what no issue does, everywhere a person looks, and is read where an agent asks.
  The overlay's ring and its color (`worst`; a shape's ring is let go once only such issues are left) and the zoomed-out ring: none.
  The Issues tab (`ValidationDetailsPlugin`: `worstFirst`, and `DetailStatus.Tone.init?(_:)`, nil for it) and so the tab's alert in the strip: no line, no tab.
  The table of contents' dot (`ValidationContentsPlugin`: `worst`, `worstFirst` for its tooltip): none, and a shape with a warning too lists the warning alone.
  `Severity.color`: clear, never asked.
  `isValid`: true.
  Draw's check (`ValidationChecksPlugin`, `DrawIssue.Level`): carried as `.incomplete`; Draw says it only of a shape its run did not write
  ([command line](command-line.md#what-a-run-brings-to-shapes-it-did-not-write)).
  The query words (`ValidationQueriesPlugin`): `:invalid`, `:warned` and `:incomplete` are each of their own level alone,
  so a shape that only needs something is neither of the first two, and each row lists its issues of that level as `problems` (`:invalid`'s `class` `wrong`,
  `:warned`'s `warning`, `:incomplete`'s `needed`); a query of any of the three waits while answers are still arriving (`queryPseudoClass(settles:)`,
  [queries](queries.md)), since a rule may answer later than its commit (LanguageRules' warnings, which the decision model answers:
  [language rules](language-rules.md)).
  A reader of `results` for the words of an issue of the third level (it may say a name that was just changed: a Needed row's end renamed,
  a keystroke a key) asks `result(for:)`, which has them current; `recheckWords(_:)` (Types calls it for the notes whose Needed row was renamed) marks a shape's
  words stale and checks nothing, so a keystroke in an end's label costs no frame the check of every empty note,
  `cachedResult(for:)` is unknown for it (a query runs the rules) and the shape is checked again by the next commit that names it, by `result(for:)`,
  or by a commit that only moves it (which checks it with every rule once, as a commit to a stale shape does, so the old words never come back as current).
  Types' own sources of issues for a type (the Schema tab's status lines read `SchemaReadings.issues`, not this engine) never make one.
  ValidationTests' `validationDetailsTests` hold a source and a role carried through `validationIssues(of:in:editor:)`, the engine and the Issues tab,
  equality by title, and an issue with no source.
  ValidationTests' `incompleteTests` hold each over a fixture rule of a plugin that is not Types, and AutomationTests' `drawIncompleteTests` Draw's part.
- **The issue walk** (`Sources/Validation/IssueWalk.swift`, `IssueScopes.swift`, `IssueWalkStyle.swift`; `IssueWalkPlugin`, id `issue-walk`,
  listed right after `ValidationDetailsPlugin`; it needs Topology, whose order the stops are listed in; Validation imports Selection, Keyboard,
  Topology and Titles for it).
  `editor.issueWalk` (`IssueWalk`, `@Observable`, an `EditorService` and a `ShapeWalkSource`,
  made in extensions as the plugin rules want) is a `ShapeWalk` (Selection's, arrival `.selects`) over its rows: `scope` (nil while no walk runs, `isRunning`),
  `rows` (`IssueRow`s: `key`, `shape`, `board`, `message`, `severity`, `state`), `openCount`/`total`, `number`, `currentRow`, `isListOpen` (state only:
  views of the walk read it), `isGathering` and `answers` (+1 each time an answer has been used, the first or one asked again:
  a reader that waits for an answer that does not set `isGathering`, a scope reworded, waits on it), `begin(_:at:forward:)` (`IssueEntry`: `.first`,
  `.afterSelection`, `.shape(id)`; a walk running is ended and begun anew; a scope with no stop is no walk), `step(forward:)` (with no walk,
  begins `IssueScope.all` at the first stop after the selection, or before it going back), `ignoreCurrent()` (whether the stop was set aside:
  an Ignore that writes nothing, a locked shape's, leaves it open, says nothing and answers false), `end()`, `place(of:source:)` (an `IssuePlace`:
  the number and total of the issue of a source, for a line that says "9 of 63") and `scopeDidChange(from:to:)`.
  - **A scope** (`IssueScope`: `id`, `includes(issue)`, `label(editor)` an `IssueScopeLabel` of title, owner shape and spoken words,
    nil once the scope no longer exists, `candidates(editor)` the shapes that may have an issue in it,
    `isChanged(changes, editor)` whether a commit changed what it is made of, `isSetAside(shape, editor)` whether a gone issue was set aside rather than fixed)
    is Validation's `.all` or what a plugin gives for the issues of a source it owns (`IssueScopes`, an `ExtensionPoint` Validation owns:
    `registrar.issueScopes { source, editor in IssueScope? }`; `registry.issueScope(for:in:)` asks the contributions of the source's plugin).
    Validation knows no source.
  - **Stops.**
    The issues that show (`Severity.shows`) that the scope includes; an `.incomplete` issue is never one.
    They are gathered from the scope's `candidates` at once, else from `queries.matches([QueryMatchRequest(":invalid, :warned")])` (ids in file order, no rows,
    awaited on the main actor: `isGathering`), and read with the engine's `cachedResult(for:)` while it is current on the board shown,
    else `registry.validationIssues(of:in:editor:)` over one `ShapeContext` a board, under `withoutObservingDocument`.
    A stop is named by an `IssueKey`: the shape and the issue's `source`, else (an issue with none) its field and path (never its words:
    a message that counts characters is the same stop as it is fixed, its row's words following), and the occurrence among equal ones, the worse first,
    so a shape with two issues is two stops; the Issues tab's line tells the walk its issue's place among the shape's (`willPerform(_:onIssueAt:among:of:)`),
    so an Ignore run from the second of two equal lines marks the second row.
    Rows are sorted by Topology's `boardOrderKey` (the order Find steps in), and `walkPlace(of:forward:)` places a selection by the same key:
    of several selected shapes, the walk goes on after the last of them in walk order (before the first, going back),
    a shape that holds rows counting as its last (first) row and one that holds none by where the key puts it (a binary search).
  - **Updates.**
    `ValidationEngine.recheck`, `recheckWords` and the shapes a rule's `affected` named (`askRules`,
    before `mark` files the ones on other boards away) tell the walk the ids as a set (`shapesMayHaveChanged`),
    read again on the next turn of `editor.scheduler`; the walk's `documentDidSettle` reads the commit (the shapes it added or changed but by moving,
    which it reads whatever a scope's candidates say, since the candidates are another service's and may not have heard the commit yet (a shape that stops
    ignoring a rule is a candidate by this very commit) unless more than `readLimit` were added; those it removed and those on other boards;
    a shape it only moved only when `engine.rulesReadPlacement(of: kind)` says a rule of its kind reads where shapes are,
    since a box moved has the same issues and the same place in board order; and `engine.affected(by:)`;
    more than `IssueWalkStyle.readLimit` shapes with a scope that has no candidates are found again by the query instead of read one by one;
    of the shapes a rule affected or a `recheck` named, a scope that has candidates reads only those among them or with a row,
    since no other can have an issue to arrive or change; what the engine told `shapesMayHaveChanged` while the commit was being read is read with it, once;
    what commits and rechecks name while the first answer is on its way (`isGathering`) is kept (`missed`) and read with it,
    since the answer may be older than they).
    Each shape's rows are brought to what is found: an issue still there is updated; one that is gone keeps its row with no stop,
    `.ignored` when the plugin that owns the issue's source says it was set aside (`IssueScope.isSetAside`,
    asked of `registry.issueScope(for: the row's source, in:)`, so in an All Issues walk as in a rule's: LanguageRules answers from `IgnoredRulesProperty`,
    so a redone Ignore and Ignore Rule ▸ read ignored as the walk's own Ignore does), else, for an issue whose owner gives none,
    `.ignored` if the last action run on it had role `.ignore` (from `ignoreCurrent`, or from its line in the Issues tab, which tells the walk before it runs:
    `willPerform`), else `.holds`; one that is back (undo) is open again; a shape that left the file loses its rows; an arrival joins in order.
    `ShapeWalk.rowsDidChange(keeping:)` keeps the current stop, and when its row went the place falls to the first row after it that stayed
    (`keeping(_:across:)`, found by the rows' keys, never by an index or a stale key the same commit shifted), none left wrapping as the walk does.
    A row whose issue is found again is changed where it stands (`merge`): the rows, their index (`placeByKey`,
    `byShape`) and the stops counted before each are made again only when a row arrives, leaves or is put elsewhere,
    and a row that becomes a stop or stops being one has the counts redone from it (`recount(from:)`);
    a message that changes tells only the observers of `rows`.
    **Board order**: a row keeps its `BoardOrderKey`, which holds places in the stack, so a commit that may have shifted them for shapes it did not name
    (`ChangeSet.mayHaveChangedBoardOrder(in:)`, Topology's, [topology](topology.md): shapes added, removed or restacked, another board reached,
    the document replaced, a shape put in another container) has every row's key taken again from one snapshot first (`retakeKeys`: O(rows × depth),
    some 0.2 µs a row measured; a row whose shape the commit named is also put on the board it is on now,
    so a shape moved onto another board (Move To ▸) has its key and its board agree before the runs are made) and the rows sorted again only if that put them in
    another order, the place kept; a row whose shape has no key now (gone, or on a board that cannot be shown:
    a pocket deleted with its board) is taken out there, as `read` counts such a shape, so a stale key is never compared with a fresh one,
    in the sort or in a board's run, and the current stop's successor is found across the rows as they were before the commit;
    `IssueLinePlaces` lets go of its lists by the same predicate.
    A task or a turn of the scheduler the walk waits on holds neither the walk nor the editor (`weak`) and gives up when the editor is gone (`isEditorGone`)
    before touching either; `end()` cancels the task.
    A board has one run in `boards` whatever the rows' order does (`setRows` leaves out a board met again after another's run,
    so the list never makes two heads with one id, and a debug build stops on it: a fault of the rows' order, which retaking the keys prevents).
    A scope that says it changed (`isChanged`: a rule reworded, in the type's schema, whether by the Schema tab, an undo or a redo) is followed in place:
    the rows are made again from the new scope, those of an issue the new scope still includes (a rule that only moved) kept as they were,
    ignored and holds ones too, and the place is kept on the shape it was on (`placeHint`, until that shape has a row again,
    or the selection is moved elsewhere), as the walk has it when the answer comes, not as it had it when the answer was asked for:
    a commit during the wait that deleted the current stop has moved the walk to the stop after it, which the rows made again keep);
    a scope whose `label` is nil (its rule deleted) ends the walk, and so does a file put in place.
  - **Arriving.**
    At each stop (`walkDidMove`) the Issues tab is chosen for the stop's kind (`DetailPanelState.choose`,
    the kind's earlier choice kept to give back by `end()`: `chosenTab(for:)`, `forgetChoice(for:)`), and `editor.announce` says "Issue 12 of 63, Texas,
    Roger Williams → Laken Riley Act, In line with the member's record."
    (the board from `editor.boardHeading(of:)` only when it changes; the name from `registry.title(of:)`, an arrow by the ends of the connection it carries,
    else the kind's label; worked out for this stop only).
    An ignore says "Ignored, 62".
    All the words are in `IssueWalkStyle`.
  - **Go's items** (`IssuesSection`, in Go, `.after(NavigationSection.self)`, so after Navigation's items and Mentions' that join them,
    before Boards' `PathSection`): Next Issue (`.nextIssue`, ⌘'), Previous Issue (`.previousIssue`, ⇧⌘', `KeyChord("\"", .command)`, the ⌘? convention),
    both repeating while held and running between presses, and not during a gesture (`canStep`: no `editor.session`) nor while shapes wait to be placed;
    Issue List (`.issueList`, ⌃⌘', `KeyChord("'", [.command, .control])`, between Previous Issue and Ignore Issue, enabled by `canToggleList`:
    while the list is open always (closing is never refused: it needs no step, and an open list is never covered),
    else `canStep` like the steps and no other takeover over the list (below); it is the panel plugin's, since a list without the panel has no list,
    and Ignore Issue, placed after it, falls to where it would without it when it isn't there); Ignore Issue (`.ignoreIssue`, ⌥⌘',
    enabled on an open stop whose issue has an action with role `.ignore`); End Issue Walk (`.endIssueWalk`, no key, enabled while a walk runs).
  - **The band, the light and the line's place** (`IssueWalkPanelPlugin`, id `issue-walk-panel`, listed right after `IssueWalkPlugin`: `IssueBand.swift`,
    `IssueLights.swift`, `IssueWalkPanel.swift`; it needs the detail panel, whose band point it fills, so a list without the panel refuses it;
    Validation imports Palette for the light and the chip).
    - **The band** (`registrar.detailBand(isActive:onCancel:)`, [detail panel](detail-panel.md)'s first shipped one):
      active while `editor.issueWalk?.isRunning`, `onCancel` is `issueWalk.end()`, so ⌘. in the panel or the band, Done and hiding the inspector end the walk,
      and Escape goes from the band to the canvas with the walk going on.
      One row (`IssueBand`; in the window's title bar's row while it shows, the panel's first line, through the panel's `detailTitleRow`,
      the shape's header under it: [detail panel](detail-panel.md)): the scope's name, then ‹, the count "12 of 63", › and Done,
      and a spinner (hidden from VoiceOver) while `isGathering`.
      The name is `scope.label(editor)`: an `IssueScopeLabel`, whose `chip` (`IssueScopeChip`: a name and a Palette `Swatch`, given by the scope's owner,
      which knows the look: Validation knows no type) is drawn as the Rules tab draws a type's chip (caption type,
      the swatch's `ink` on a capsule of its `wash`) before the title; a label with none draws its title alone ("All Issues"); VoiceOver hears `spoken`,
      else the title. ‹, › and Done are `DetailCommandButton`s of `.previousIssue`, `.nextIssue` and `.endIssueWalk` (so each is its menu item,
      with its key in the tooltip, and is dimmed when the command is, except while it has the keyboard: `DetailCommandButton`'s rule,
      [detail panel](detail-panel.md), so Done, whose command turns off in the update that takes it away,
      ‹ and › when a gesture begins and the count when Find opens over the list never hand the keyboard to the window),
      the count a `DetailCommandButton` of `.issueList` with the place as its label, whose click, or Return (`onKeyPress`, since a button answers Space),
      runs Issue List (`editor.perform(.issueList)`, so the click, the menu item and the key share one enabled rule, and it is dimmed with the others,
      `canPerform`, once the keyboard is off it; the list is below); it is drawn secondary while the current row is not open (ignored, or holds),
      the kept number against the dropped total ("12 of 62"), and is absent while `number` is nil.
      VoiceOver names: the label's `spoken` or the title, "Previous Issue", "12 of 63", "Next Issue", "Done".
      The words and sizes are in `IssueWalkStyle` (`bandInset`, `bandSpacing`, `chipPadding`, `previousSymbol`, `nextSymbol`).
    - **The light** (`IssueLights`, `editor.issueLights`, a service of the plugin's and its `registrar.outlines`):
      while the keyboard is in the band (`DetailPanelState.keyboardPlace` is `.band`, or `.takeover` while `isListShown`: the list on show,
      which the list view's appearance sets and `end()` clears, since another takeover listed before the walk's, Find's, may cover an open list),
      the walk's other open stops whose row's board is the board shown (each shape once; not the current stop's shape, not a row that is ignored or holds,
      not a stop on another board) are outlined in `IssueWalkStyle.light` through one `TintedOutlines` group;
      one `Outlines` is kept and `setNeedsDisplay` runs only when it changed.
      `keyboardPlace` is read when asked and observed by nothing, so the light asks when it places:
      when the window's first responder moves (a `KeyboardWatch` view in the band's background observes `NSWindow.firstResponder`,
      and tells `keyboardMayHaveMoved()`, which places at once and again a turn later; band buttons take the keyboard only with Keyboard navigation on,
      and the watch sees whatever does), when the walk's `isRunning`, `rows`, current row or `isListShown` change (`withObservationTracking`,
      re-armed each time, placed a turn of `editor.scheduler` later), and in `boardDidChange`.
      **One light**: `IssueWalkStyle.light` (public, `#0B7BB5` light and `#64D2FF` dark) is also the rules' (`RulesStyle.light` is gone),
      and the two never show at once: LanguageRules' outlines source yields (`issueLights?.isLit`),
      since the walk's is lit by the keyboard being in the band and the rules' by a pointer passing over a count ([language rules](language-rules.md)).
    - **"9 of 63" on a warning line** (`ValidationDetailsPlugin`'s status contributor, `IssueLinePlaces.swift`):
      an issue whose `source` has a scope that gives its `candidates` (`registry.issueScope(for:in:)`) gets one more `DetailStatusAction` after its own,
      titled with the place and the count (a `DetailStatus` is equal by its buttons' titles,
      so the title is what makes the line draw again as the place changes).
      It decides what to do when it is clicked, since a line whose title is unchanged keeps the closure it drew first:
      it begins that scope's walk at this shape (`begin(scope, at: .shape(id))`), or, with that scope's walk running,
      goes to the shape's stop (`go(to:source:)`, `ShapeWalk.pick(row:)`); the walk running is that scope's by `id`, or,
      a rule reworded keeping the id it began with, any walk but `IssueScope.all`'s whose scope includes the issue;
      it is not on the line of the walk's current stop whichever scope's walk runs (the band says it, and a click would replace the walk),
      nor when the running walk has no open row for it.
      The place is the walk's (`place(of:source:)`) while the scope's walk runs, else the shape's place among the scope's candidates in board order
      (`boardOrderKey`), kept per scope (`IssueLinePlaces`): against the candidate set it was made from (the set itself:
      a candidate that comes or goes makes it again), and let go in `documentDidSettle` by a commit that may have changed board order
      (`ChangeSet.mayHaveChangedBoardOrder`, the predicate the walk's rows go by: a move or an edit changes none, a shape put in another container does),
      and by a file put in place.
      Candidates not on a board the app can show have no key and no place.
    - **The list** (`IssueList.swift`; the takeover and Go › Issue List are `IssueWalkPanelPlugin`'s).
      `IssueWalk.toggleList()` (⌃⌘' and the band's count, through the command): with a walk running opens or closes the list; with none, and `canToggleList`,
      begins All Issues at the first stop after the selection and opens it.
      `openList()` ends editing first (`editor.endEditing()`) and writes a number being typed (`DetailPanelState.commitDraft()`),
      since a takeover turning active removes the shape's panel as it stands, and keeps where the keyboard was (`IssueListKeyboard`:
      the band's `KeyboardWatch` view tells it the window, which the editor has not; the responder is kept weak; and whether the canvas had it,
      `editor.hasKeyboard`, for a walk begun by ⌃⌘' itself, when the band is not mounted yet to tell the window:
      the canvas is then given the keyboard back by the panel's `onExit`, as `DetailPanelState.exitToCanvas()`).
      `closeList()` (⌃⌘', the count) gives the keyboard back to that responder if it is still in the window (the canvas, a band control),
      else to the band (`focusBand()`), else to the shape's panel (`focusContent()`): the exact way back (P3),
      the band when the panel field it was in is gone with the panel the list replaced.
      `closeListOnStop()` (Return) closes without that and puts the keyboard in the shape's panel (`focusContent()`,
      which gives the canvas the keyboard if the panel has no control), the band staying (P5).
      Escape and ⌘. are the panel's (the takeover's `onEscape` is `closeListOnEscape()`, which closes the list and forgets where the keyboard was,
      so Escape then gives the band the keyboard, and ⌘. also runs the band's `onCancel`, ending the walk).
      `end()` closes the list.
      The walk's light lights for a takeover only while the walk's own list is what the panel shows (`isListShown`,
      told by the list's view as it appears and goes), so Find's panel opened over the open list closes it and takes the light with it.
      - **The takeover** (`registrar.detailTakeover(isActive:)`, active while `isRunning && isListOpen`,
        so the walk's list is below Find's panel in plugin order: Find open wins, and then the list is closed, not left open behind it:
        the list's view going with `isListOpen` still true is only that, since the ways the list closes itself set it false first (`listShown(_:)`),
        so `isListOpen` is true only while the list is the takeover that shows; the keyboard is not moved, Find's field has it, and where it was is forgotten.
        While another takeover covers the list `canToggleList` is false (`DetailPanelState.hasTakeover(over:)`, asked of the walk's plugin), so Issue List,
        its key and the band's count are dimmed and `openList()` does nothing, and when Find closes the shape's panel shows, not the list) shows `IssueList`:
        a `DetailRowList` named "Issue List" over `ScrollView { DetailTabView(editor:shape:tab: IssuesTab.self) }` of the current stop's shape (its warning line
        with Ignore and Show Rule, and whatever other plugins put in the tab, LanguageRules' Rules and Shown among them, following each step),
        the list at most `IssueWalkStyle.listShare` (half) of the panel's height (`DetailRowList(maxHeightShare:)`).
        Lines come from `walk.boards` (`IssueBoard`: board, row range, `open` count, `firstOpen`, set with the rows in one pass, so a step costs no scan):
        a head per board, `DetailGroupHeader(isRow: true)` titled `editor.boardHeading(of:)` with the board's open stops ("Texas 9"),
        and the rows of the boards unfolded, built by the caller and drawn by an equatable `IssueRowView` as Neighbors' are;
        the folded boards' rows are never made, so a file with thousands of stops costs the rows shown.
        As it opens every board is folded but the current stop's (`started`: until `onAppear` has run, the current board is the unfolded one,
        so the first thing drawn already holds the current row); a step that reaches a folded board unfolds it,
        and a step to the stop the walk is at unfolds its board too, and so does the stop's shape landing on another board (Move To ▸,
        a drop onto a subboard's card: the row's board changes in place, its key the same) (`follow`, from `onChange` of the current row's key,
        of its board and of `moveRevision`), and the board the walk leaves folds unless the person unfolded it (`unfoldedByPerson`: ← → on a head, Return,
        a click), so a walk through the file builds the rows of the board it is in and those the person opened, never the file's stops.
        The evidence is keyed by the current stop's shape (`.id(shape)`, as `ShapePanel` is), so each stop's starts at its top.
      - **The highlight** is the walk's current row (a `Binding` handed to the list: the walk stepping moves it and the list scrolls to it,
        also to a row that appears as its head unfolds).
        A selection that leaves the current stop (nonempty, not holding its shape: the evidence's Show Rule selects the rule's type) closes the list
        (`closeListOnSelectionMoved()`, the keyboard left where the person put it), so the type's Rules tab shows under the band and ⌘' goes on with the walk.
        A key or click landing on a row that is a stop goes to it (`IssueWalk.go(toRow:)`: `ShapeWalk.pick(row:)`, the stop's shape selected, its board shown,
        the whole walk still one Back step); landing on a head or on a row that is no stop moves nothing and takes the highlight for a while (`detour`,
        until the walk next steps, even to the stop it is at: `moveRevision`, or the line is gone:
        a `onChange` of `walk.boards` drops a detour on a head whose board has no rows left,
        and Page Up and Page Down start from the current stop's board when it is).
        Page Up and Page Down (`pages:`) go to the first stop of the previous or next board that has one, wrapping, from the highlight's board;
        the walk moves itself, since the board may be folded and its row no line yet.
        A click on a row is only that (`DetailRowItem.click` is a no-op); Return and Space on a row run its `activate`: go to its stop if it is another,
        then `closeListOnStop()`.
        On a head they fold or unfold.
        Opening puts the keyboard in the list on the current stop's row, and the table scrolls to it,
        a stop deep in a long board included (`DetailListHandle.enter()`, tried again every 20 ms while the table is not in the window yet).
      - **A row** (`IssueWalk.line(of:)`, an `IssueRowLine`: `name`, `detail`, `isDimmed`, `spoken`): the kind's symbol in the shape's tint (`editor.tint(of:)`,
        drawn again as `shapeTintsDidChange` bumps `tintRevision`, and as a commit that wrote more than moves bumps `textRevision`,
        since a name or a first value may change with no row changing; the row view is equatable by key, state, board, place and those two,
        and reads the file unobserved, as `IssueWalk.line(of:place:)` and the head's `boardHeading` are wrapped in `editor.withoutObservingDocument` like
        Neighbors' lines, so a commit that changes none of those draws no row; `textRevision` is broad on purpose,
        since a row's name and first value can come from other shapes (an arrow's ends' titles,
        a type's fields) and a bump for each shape would need every contributor to say what it read,
        and it costs the unfolded boards' items and the rows drawn once a commit that wrote more than moves, held by BenchmarkTests' `issueListCommit`;
        `rowTextsDidChange()` bumps it for a first value that changed with no commit, as a formula's answer lands), the walk's name for the shape (`name(of:)`,
        an arrow by its ends), and at its end `detail`: the first value plugins give (below), or for a row that is no stop "ignored" or "holds", the row dimmed.
        VoiceOver: the list is "Issue List"; a row is its name with "Texas, 12 of 63" (board and place, or "Texas, ignored"); a head "Texas, 9,
        collapsed" (`DetailGroupHeader.spoken`).
        The light (`IssueLights`) shows with the keyboard in the list, as it does in the band (`keyboardPlace` is `.takeover` while `isListOpen`).
      - **The first value** (`IssueRowValues.swift`): `IssueRowValues`, an `ExtensionPoint` Validation owns (declared bare and conformed in an extension,
        owner `.validation`, `scope: .scoped`, so a contribution with no scope is refused as `RegistryError.invalid`;
        the report line is `IssueRowValues → every shape holding fieldValues`, say).
        `scope.issueRowValue { record, editor in String? }` is the sugar on `ScopedRegistrar`
        (`registrar.forShapes(holding: P.self) { $0.issueRowValue { … } }`), and `registry.issueRowValue(of:in:)` asks the contributions for the record's kind
        in plugin order for the first that answers something (nil, empty and blank answers give way to the next), folded to one line (`IssueRowValues.line`:
        runs of whitespace and line breaks to a space, as `TitleProperty.folded`) and cut at `IssueRowValues.maxLength` (60) characters with an ellipsis,
        so every contribution reads as one line, on screen and to VoiceOver.
        The list's `DetailShapeRow` passes `detailTruncation: .tail`, keeping the start of a value (its default `.head` is for paths).
        It is asked only for the rows the list draws (the unfolded boards' that are in view) and for open stops only.
        Validation knows no value; Types fills it for a note's first field ([types](types.md)).
  - ValidationTests' `issueBandTests` host the band over the panel with a canvas in an unshown window (`walkBandEditor`, the real scheduler;
    SwiftUI gives an unshown window's buttons no accessibility element unless Keyboard navigation is on,
    so the buttons are found by place and the tests that need the keyboard in the band put it there by AppKit): the band coming and going with the walk,
    its four buttons in reading order and the commands behind them, › ‹ and Done working and giving the tabs back,
    the count's number kept and drawn dimmer after an Ignore and strong again at the next stop,
    the count's click toggling the list (and Return with Keyboard navigation on, when SwiftUI focus reaches the band) and doing nothing while Issue List is
    disabled (shapes waiting to be placed), Done pressed with the keyboard on it, ‹ with the keyboard on it as a gesture begins on the canvas
    (`editor.session`), and (IssueListTests) the count with the keyboard on it as another takeover opens over the list:
    in each the keyboard stays on the button or goes where the panel sends it, never the window, the button is not dimmed while it has it and is once it leaves,
    and no "AttributeGraph: cycle detected" line was written to standard error (CanvasTesting's `standardError(during:)` reads the lines;
    with the rule taken out of `DetailCommandButton` all three fail), ‹ and › dimmed all the same as a gesture begins while the keyboard is in the list scrolled
    up under the band (the table covers them, but the keyboard is not theirs), the band while the first answer comes (no number),
    the light off while the content has the keyboard, a chip drawn in its color and none for All Issues, the Escape ladder (with Keyboard navigation on:
    content, band, canvas, then ⌘. in the band; off: content straight to the canvas), ⌘. in the content and hiding the inspector ending the walk,
    a Tab cycle of the band's stops, the count among them, named for VoiceOver (on) or no stop (off), the light (cyan on the board's other stops,
    by pixels and by the model; none on the current stop, none once the keyboard leaves, the walk stepping moving it, none for a stop on another board,
    an ignored row never lit and an undo lighting it, a deleted shape's stop going), the report line, and the line's action (its title after the line's own,
    the place in board order, absent on a rule that does not know its shapes and on an issue with no source,
    a click beginning the walk at its shape or going to its stop (a closure drawn before the walk began, or while it ran,
    acting on the walk as it is when clicked; a walk under the id a reworded rule began with still that rule's),
    the current stop's line with no button under an All Issues walk too, the place made again by a restack or a file put in place,
    none on the current stop's line, another scope's walk replaced, and the place following a new, an ignored, a deleted and an undone candidate and not a move,
    and a frame put in a frame changing the places of the flagged shapes in it).
  - ValidationTests' `issueListTests` (`IssueListTests.swift`) host the list in `issueBandTests`' `BandScene` (made with `more:` for a fixture contributor of
    the value, which opts every shape in), the lines read from the table (`numberOfRows`) and what a row says from `line(of:)`:
    the heads and rows in board order with every board folded but the current one's, a step to a folded board unfolding it and ← → folding and unfolding,
    ↑ ↓ moving the walk (the shape selected, its board shown) with a head moving nothing and ↑ undoing ↓,
    a click on a row going to its stop with the list staying and a click on a head folding it, Page Up and Down by board and wrapping (also from a head),
    a row that is no stop (ignored, holds: dimmed words, the heads' counts) taking the highlight without moving the walk,
    the first value with and without a contributor, the highlight following ⌘' and ⇧⌘', Return closing on the current stop with the keyboard in the shape's
    panel and the band staying, Return on a head folding it, Escape to the band (the canvas with Keyboard navigation off) and then the canvas,
    ⌘. ending the walk, Issue List toggling with a walk and beginning All Issues from the selection with the list open without one (the command, the count,
    and the key through the menu bar), the command absent without the panel plugin and refused mid-gesture, the exact way back (the canvas, a band control,
    the band when the panel field is gone), opening ending an edit, the evidence (the current stop's Issues tab buttons following a step,
    the Ignore under the list ignoring the stop and ⌘Z bringing it back), the list's share of the panel (a list of forty cards over a panel,
    within a point of `IssueWalkStyle.listShare`, which is public for the test, with the evidence's button in view under it),
    a number being typed in the stop's panel written, as one undo step, as the list opens,
    a row drawn again as the table shows it (a picture of the row before and after a value changes and a tint does, not the model's `line(of:)`),
    Tab round the band, the list, the evidence's buttons and the Notes field in reading order with each stop shown and named (the standard controls among them
    only with Keyboard navigation on; the table's rows' own accessibility labels are not read, since SwiftUI makes no element of them in an unshown window),
    Page Down and Up on a walk's only board staying with no Back step of their own, the light with the keyboard in the list and none once it leaves,
    another takeover (a stand-in for Find's) opened over the open list closing it with the keyboard staying in its field,
    Issue List and the band's count dimmed and the key doing nothing while it shows, and the shape's panel, not the list, once it closes,
    the walk ended with the keyboard in the list on an ignored stop (whose Issues tab has no line to take the keyboard back) leaving the canvas the keyboard,
    which the panel's reclaim as the band goes holds, the VoiceOver names, a walk by keys (↓ then ↑ lands on the same stop,
    Tab leaves the list and ⇧Tab is its exact way back), a step across a board folding the one it leaves unless the person unfolded it,
    a step to the stop the walk is at unfolding its board, a list opened on a stop deep in a long board showing its row,
    each stop's evidence starting at its top, one head a board after a delete before the stops,
    a restack of an owner and a later edit (Page Down through every board), a head gone with its board's rows dropping the detour,
    no row drawn again by a commit that only moves a shape (a counting contributor of the value) and the rows drawn again by one that writes words,
    and the point's report line and its refusal with no scope.
    The `KeyWalk` runs with Keyboard navigation on or off: the band is a stop only with it on,
    so Escape's second level and the band as the way back are checked only with it on (off on this machine, where the canvas has the keyboard instead),
    and the shipped `KeySurface` for the P6 table is `keyMeaningsShippedTests`'.
    BenchmarkTests' `issueListStep` hosts the panel in a window over three boards (stops on all) and holds a step with the list open and a step across a board
    (`issueListCrossing`), and `issueListCommit` a commit with the list open ([benchmarks](benchmarks.md)).
  - ValidationTests' `issueWalkTests` hold it over cards, pockets and links with rules of their own (a source, an Ignore that rewrites the text,
    a rule read from outside that `recheck` brings): the order across boards and a shape with two issues being two stops, incomplete issues never stops,
    wrap and next then previous, one Back step for the whole walk, a step with no walk running from a shape that is no stop, a scope with candidates,
    Ignore keeping its row (ignored, the count dropping, the number kept, undo), the line's Ignore and a fix reading holds,
    a stop going with its shape and coming back, a recheck arrival off the board shown, the announcements, the Issues tab chosen and given back,
    a scope reworded or gone (also with the current stop deleted before the answer, the new scope's rows differing before its successor), the keys,
    several shapes selected, no step mid-gesture, a file put in place (with a pocket's board shown too), and `place(of:source:)`;
    and an Ignore that writes nothing, no step while shapes wait to be placed, the current stop's shape or board deleted, a commit past the read limit,
    a rule that reads another shape (the link's row reads holds), a rule's `affected` naming a shape on a board kept aside, `recheckWords`,
    a commit that lands after the query has read a shape and before its answer is used (made from inside a rule's check,
    so the query's answer lacks what the commit made), an editor let go with an answer on its way (in a pool of its own,
    the run loop turned before the editor goes, so the task is waiting: the old continuation read the editor and died; a scope reworded asks again, the same),
    shapes deleted before the stops and a stop edited, a restack past another stop, a frame put in a frame (nothing restacked or named),
    a commit that only moves shapes reading none (the rule's check counted, the rows and counts not told) while the engine says which kinds read placement,
    the place falling to the stop after one that went with the stops before it, (also with a stop's shape before it that is no stop,
    and a pocket deleted with its board and a shape before it: each board still one run), a closed row (ignored,
    or holding after a fix) whose shape is moved onto another board by Move To's transaction taking that board with it, in an All Issues walk and a rule's,
    and back on undo, a shape that stops being ignored joining by its own commit though the candidates have not heard it,
    rows changed in place with the counts following a stop that flips, a sourceless issue whose words change and two that read alike (an Ignore from the
    second's line), every stop ignored, a step back over an ignored row and a walk begun back with nothing selected.
    LanguageRules gives the scope of a rule's warnings (`RuleValidationPlugin`, [language rules](language-rules.md)),
    held by LanguageRulesTests' `ruleWalkTests`, and the ways into it besides the line's "9 of 63": the rule's count in the Rules tab (a click or Return,
    `begin(scope, at: .first)`) and Shape › Walk Flagged ▸ (LanguageRules' menu items, at the first stop, or at this shape from a checked shape's menu);
    the scope's label carries the type's chip, filled from Types' look of the type; BenchmarkTests' `issueWalkGather10k` and `issueWalkStep` hold the cost
    ([benchmarks](benchmarks.md)).
