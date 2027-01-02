# Queries

Queries: the query language, what a query sees, where it runs, what plugins add to it (`:invalid`, `:warned`, `:incomplete`, `:is-a`, `:misfit`,
a path into a note's values, what `--ask` is told of the file's types and which shapes are of each), `canvas query`, `query-vocabulary`, `--ask`, and `/query`,
the command bar's question.

Related: [topology](topology.md) (stand-ins, the edge views and settling the engine reads), [command line](command-line.md),
[language models](language-models.md), [titles](titles.md), [mentions](mentions.md), [validation](validation.md), [boards](boards.md),
[selection](selection.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Queries](../plugin-system.md#queries), [query](../plugin-system.md#query).

## Architecture

- Queries (platform, an engine, on Selection and Topology, the engine any plugin may run: the language agents write is `canvas query` and the words their owners
  give; `docs/plugin-system.md`, "Queries") finds the shapes of a file a query matches.
  The language is QueryLanguage's (a core module that knows no canvas, registry or plugin: `SelectorList(parsing:)`, a tree whose parts know their places,
  `QuerySpan`s in characters of the query as sent, and `canonical`, the one form it prints, which an answer says ran), CSS's where CSS has a meaning:
  a compound is at most one head (a kind, `*`, a title in quotes, a kind with a title right after it, `sticky-note"Checkout"`,
  the kind's shapes with that title, refused as a title head is, or `#` and an id) and tests with no space (`[a]`, `[a=v]`, `^= $= *= ~= |=`, `< <= > >=`,
  `i` and `s`; `:not`, `:is`, `:where`, `:has`), a space is inside at any depth, `>` directly inside (a container's own shapes,
  an owner's board's in no container), a comma either; its own words (`Word`) are those, `:inside`, `:top-level`, `:current-board`, the edge words (`:edge-to`,
  `:edge-from`, `:connected-to`, one edge either way, `:downstream-of`, `:upstream-of`, `:component-of`, any number either way, `:starts-at`,
  `:ends-at` (the connections, shapes that carry an edge in slot "", that start and end at a shape), `:start-of`,
  `:end-of` (the shapes where such a connection starts and ends), `:between`, each taking edge types after a comma, `a|b`, `only t` for a type alone,
  a type taking in those under it), `:dangling`, `:as-drawn(S)` (what S matches with the edges inside it read as they were drawn, below)
  and `:contains("x")`; `QueryLimits`: 8,192 characters, 1,024 in a string, 32 levels, 256 compounds, 20 problems said.
  It refuses, never passes over, each refusal saying where, with the one like it and a hint, most often the query to write: `empty_query`, `syntax`,
  `stray_space` (a compound after a space starts with a head), `too_long`, `too_complex`, `unsupported` (`+ ~ ||`, `:nth-*`, `:root`, `:hover`,
  a combinator in `:has`, whose hint nests `:has(> …)`; `.Name`, whose hint is the word that finds a type's shapes, `:is-a("Name")`,
  when a relation is declared `namesTypes` and a shape is titled so, else `:contains("Name")`, a plain refusal that says neither "class" nor "schemas"),
  `not_built` (where shapes sit; the words people invent that are planned), `not_an_id` and `bad_argument` (what the text shows, QueryLanguage's,
  stopping at the first, as are the words people invent, `KnownInventions`: `:parent-of`, `:source-of`, `:neighbor-of` (the old `:connected-to`), `:near`,
  the spatial ones `not_built`); `unknown_kind`, `unknown_attribute` (the words people write in brackets, `[kind=…]`, `[board=…]`, with what to write),
  `unknown_pseudo_class`, `unknown_edge_type`, `invalid_value`, `unsupported_operator`, `cannot_contain` (a container side that can only be kinds whose shapes
  hold no shapes, `containerKinds`), `no_names`, and `not_built` for an attribute that holds a place or `=` on an object (what the app hasn't,
  Queries' resolution, every independent one at once), and `[class=…]`, `unsupported` as `.Name` is; and a title or id no shape has (`unknown_title`,
  `unknown_id`), rather than answering none (a title standing for an anchor whose edges point at shapes that aren't there hints the `:dangling` that finds their
  carriers).
  A kind's word is its name, or one it had (`ShapeProps.formerly`), which a query kept on a shape may still say (`QueryVocabulary.called(_:)`).
  `docs/query-language.md` is the whole of it, every block run by SkillTests; agents ask in English (`canvas query --ask`),
  which is all the canvas skill teaches (`reference/query.md`), and `canvas query-guide` says the language as the model is told it.
  `--keep` beside `--ask` asks for a query to keep on the board (`QueryTranslator.ask(_:about: .stored())`, the path a reference's typed words take):
  one that reads the editor is sent back for a second try; without `--ask` it is `invalid_params`.
  A query ranges over every shape on every board the app can show, none kept aside, in file order (the root's shapes in no container back to front,
  each container followed at once by what it holds and each owner by its board's shapes: the snapshot's `forEachShape(inFileOrder:)`, `fileOrderKey(of:)`),
  so without `TopologyPlugin` every query is `no_topology`; containment is Topology's one tree, boards and containers alike (`A B` and `:inside` at any depth,
  `:has`, `:top-level` inside nothing: on the top board in no container, `:current-board` the board shown, in a container or not;
  each candidate's ancestors are its container's, `container(of:on:)`, then its board's, each container's and each board's worked out once);
  titles are the names point's, folded, case and all, named or derived; attributes are the kinds' schemas' properties, own and added (read with `KindSchema`),
  but those that hold a place, with the names point's word (`title`), each test typed by its schema (a quoted number is a number, a lone day a UTC day,
  `i` on text and choices, `~=` a list's item, an absent true|false its default else false, `[a]` a value that says something, `[a=""]` on text, choices,
  dates and titles no value, absent or empty, `!=` is `:not(=)`; with no kind named, each kind reads the literal its own way); `[a.b.c]` (`AttributeTest.path`,
  identifier members, QueryLanguage's) goes inside an attribute whose schema is an object or any JSON, or a list of them however deep (`pathTest`,
  `Resolver.holdsMembers`; any other is `unknown_attribute`, "is text, so it has no members", a list of text too),
  so `table[columns.name="email"]` searches the list an item at a time;
  where the path ends at an object whose schema names the member it reads as (`KindSchema.readsAs(_:at:)`,
  the keyword `x-canvas-reads-as` that `Properties(readsAs:)` writes: the kit's column reads as its `name`, a `TypeRef` as its `words`,
  a table's rule as its `text`) a comparison compares that member (`[endpoints.body="NewRefund"]` is `[endpoints.body.words="NewRefund"]`),
  and a comparison with no path on a list (or an object) of such objects is a path test by that member (`Resolver.readsItems`: `[values="paid"]`, any item),
  the canonical form as written; untyped: a `PathTest` (`.path` comparison, Queries) walks the members on each shape (`reached(in:)`),
  a list met at any step or at the end giving each of its items, lists in lists too, and holds when any value reached does, each typed by the JSON found:
  string by the text operators and `i`, number by `=` and the orderings when the literal reads as a decimal number,
  a date string by the orderings when the literal reads as a date or date-time (`QueryDates`, tried only when it is no number: a day is its whole UTC day,
  `TypedTest.ordering`, the rule a date attribute's orderings share; a string that is no date matches no ordering,
  `=` stays text) (an ordering with a literal that is neither is `invalid_value`, `"Oct 1" isn't a number or a date`, with `i` `unsupported_operator`),
  a boolean by `true`/`false`, `~=` a string's word or, on an item of a list, a number's or boolean's value, any other sort matching nothing,
  and a member that is missing, null, or inside something that is neither an object nor a list is no value (`[a.b]` holds when any value reached says something,
  `[a.b=""]` when none does, `!=` the `:not` of `=`); text reads through its media type's format (mention text as plain text, live names),
  text inside an object or a list
  too (`AttributeEntry.texts`, the core's `TextPlaces`: a note's values), so no row, test or group shows a mention's stored form;
  a row's `inside` names the shapes it's inside, outermost first: boards as Boards names them, containers by their names, else their kinds' labels.
  Its points, each filled by the module that owns the meaning (Titles, Boards, Mentions and Validation, and Queries itself for the selection,
  Selection being below it; Queries knows no trait; QueriesTests fill them with words of their own):
  `QueryNames` (`registrar.queryNames(attribute:source:named:derived:fold:)`, at most one: `TitleQueriesPlugin`, `.derived` for a kind both named and derived,
  `named` read off the record anywhere), `QueryBoardNames` (`queryBoardNames(placeholder:)`, at most one: `BoardQueriesPlugin`,
  `registry.boardPlaceholder(of:)`), `QueryPartNames` (`queryPartNames(of: kind, _:)`, contributed for that kind, one plugin a kind,
  report line `query part names of <kind>`: a part's whole name read off the record anywhere, `(AnyShapeRecord, PartID) -> String?`,
  since the registry's `parts(of:)` is the main actor's; kept by the vocabulary as `partNames`, and what a connection's end bound to a row says, `QueryEnd.row`;
  shipped: `EngineeringAgentsPlugin`'s for `table`, `api` and `endpoint`, a taken-out endpoint's row named as its API named it), `QueryWords` (by word,
  never the language's or a known invention: `queryPseudoClass(_:_:example:prepare:seeds:matches:onMain:problems:)`,
  whose `prepare` runs in the turn the query takes up the file, `matches` anywhere, `.yes`, `.no` or `.onMain`, `onMain` in slices with a `QueryMainContext`,
  and `problems` (`[ShapeProblem]`, the form with an editor only), what a row it matched has to answer for,
  asked in the same kind of slices of only the rows returned (`MainFacts.problems`, after the rows are made: `Evaluation.listProblems`,
  for the words the plan names that have one, in the order of their names, each shape's problems once however many words give them; none for `countOnly`,
  `limit`'s rows for a limited query; `problemsAsked`) and set on each row that has any; and every word and text format says what it reads (`QueryReads`,
  `.file` or `.editor`): the form above, whose `prepare` takes a `QueryPreparation` (the editor), reads the editor, and the form with `reads:
  .file` takes a `QueryFilePreparation` (`snapshot`, Topology's in the request's view, and `registry`, never the editor, and no `onMain`)
  so the claim is compiler-held; what a plugin keeps that is a function of the records alone reaches a file word as a fact of the file,
  a type adopting `QueryFileFact` (`current(in:)`, on the main actor in the capture's turn, O(1)) read by `fact(_:)`,
  the claim made once where the fact type is declared; a relation reads the file;
  `queryRelation(_:_:example:reads:transitive:namesTypes:prepare:seeds:related:)` (`.fileRelation`, `reads: .file`),
  a relation answered from a `QueryFileFact` instead of edges: `related(shape, prepared)` lists the shapes a shape is related to directly,
  `seeds` every shape that has any, and `transitive` follows them through each other;
  the evaluation reads it forward once per query and word (`reversedRelations`) and works backward from the anchors, breadth first, each shape once,
  so a cycle ends where it began (a shape in one is related to itself), a plan that holds it is `readsEdges` (it waits for answers still arriving,
  as an edge word does) and `readsOnlyTheFile`, and it can start a compound as a one-step edge word does; `namesTypes: true` (at most one word)
  is the word `.Name` is refused toward (`HintPremise.Claim.typeWord`, settled by `Hints` once a shape is titled so); `querySelection(_:_:example:selected:)`,
  the person's selection, at most one, which `--ask` sends; `queryRelation(_:_:example:types:direction:)` over exactly some declared edge types; shipped:
  `MentionQueriesPlugin`'s relations `:mentions` and `:mentioned-by`, over `MentionEdge.id` alone,
  `ValidationQueriesPlugin`'s `:invalid` (its rows list each error as a `problem`, `class` `wrong`, a field's with its `path`) and `:warned` (each warning,
  `class` `warning`), `SelectionQueriesPlugin`'s `:selected`, `GroupQueriesPlugin`'s `:grouped-with` (a `reads: .file` relation, Grouping's:
  [grouping](grouping.md)), `EngineeringAgentsPlugin`'s `:route("…")` (a `reads: .file` text word, members `routes`: [engineering](engineering.md))),
  `QueryAskFacts` (`registrar.queryAskFact(tag:_:)`, one plugin a tag, report line `ask fact fields`:
  a block `--ask` sends about the file after `<titles>` under the tag, `text(editor, question)` on the main actor,
  asked once a question by `QueryTranslator.inputs(for:)` in the registry's order and kept for a second try, left out when empty;
  `check` refuses a tag that is no lower-case word or one of the request's own, `AskFacts.reservedTags`, which are `AskFacts.Tag`'s cases,
  `AskRequest.Tag` the same; shipped: `TypeQueriesPlugin`'s `<fields>`, `<instances>` (which shapes are of each type, by title,
  and `Of no type:` the titled notes of none, so a note of no type is told apart from one that is) and `<connections>` (how arrows join the file's shapes,
  a line for each pair of ends: `Person → Company: 2 Employment arrows`), [types](types.md); Queries and QueryTranslation know no field),
  `QueryPathChecks` (`registrar.queryPathCheck(attribute:_:)`, one plugin an attribute, report line `query path fieldValues`:
  `check(members, editor)` on the main actor says the first member of a path a query tests (`QueryPlan.paths`,
  noted as `pathTest` resolves it) that no shape of the file can hold, a `QueryPathUnknown(index:known:)`;
  `QueryState.run` asks each distinct path once and appends `unknown_field` to the result's warnings,
  its message `No type in the file has fieldValues.stauts.` and `Did you mean fieldValues.status?` when a known member is near (`Suggestions.closest`);
  a batch and `translate` ask nothing; shipped: `TypeQueriesPlugin` over `FileFields`, [types](types.md)) and `QueryTextFormats` (by media type,
  `queryTextFormat(mediaType:describes:prepare:read:)`, and the same with `reads: .file`, whose `readOf:` is told whose text it is too, for text that reads
  by its shape (a page's pulls, `PromptAgentsPlugin`): `MentionQueriesPlugin`'s reads the file,
  through `MentionState.labels` as the fact `MentionedNames`, so `[text*=…]` and `:contains` are `readsOnlyTheFile`) and `QueryEngines` (`QueriesPlugin`'s mark,
  `registry.answersQueries`); report lines `query names`, `query board names`, `query word :x`, `query text <type>`, `query engine`.
  `editor.queries` (a `QueryState`, nil without `QueriesPlugin`): `vocabulary` (a `QueryVocabulary`, `Sendable`, made on the first query,
  also from a registry alone, each word's `readsEditor`, `textForStoredQueries`, the `<vocabulary>` block with those words left out,
  for a query stored to be run later ([language models](language-models.md): `translate`), each kind's `holdsShapes`, whether shapes can be inside its shapes,
  `containerKinds`, and `holdsBoard`, whether by a board of their own; its `text` is the `<vocabulary>` block, "holds a board of shapes" or "holds shapes"),
  `check(_:)` (a `Sendable` `QueryPlan`, `description` a tree, and `editorWords`, the words in it that read the editor in the order the query uses them,
  `readsOnlyTheFile`, `editorWords` empty, `readsEdges`, an edge word in it, and `usesScope`, a word bound per request (below),
  which `check(_:binding:)` refuses unless bound), `checkStored(_:binding:)` (`check` for a query stored to run later,
  refused `unsupported` for the first word that reads the editor, `QueryError.cantBeUsed`, “`:selected`” can’t be used here.,
  hint `A stored query reads only the file, never who is looking or what is selected.`: the one gate a reference's answers, draft and warning,
  the translator's stored answers and `canvas draw`'s `x-canvas-query` check go through),
  `matches([QueryMatchRequest(text, scope:edges:limit:admitting:holdingBack:)])` (the ids-only batch, `limit` at least 1 and held to no number,
  `QueryMatchRequest.every` its default: every match, as a reference that stands for all of them asks, and the lights a hover shows and a shape's lists,
  `[Result<QueryMatches, QueryError>]` in order: each text checked once however many requests carry it (`checks`: a query asked in two views),
  over the edge types read once, one capture, one snapshot of Topology read in the view each request asks for,
  every request evaluated in one `Evaluation` that shares the walk, the title index and the names memo,
  so a derived name is asked of the main actor once per batch;
  `admitting` asked off the main actor of each match before `limit`, and `holdingBack` of each it turned away; `QueryMatches`: `canonical`, `ids`,
  `count` of all admitted, `heldBack`, how many of those turned away `holdingBack` took (what a step of the caller's could admit:
  References' count of what isn't public), `revision`; no rows built, a refusal one request's, a cancellation every request's),
  `checkNames(_:)` (the names pass `run` makes, `unknown_title`, `unknown_id`, `cannot_contain`, and nothing else;
  nothing taken up for a plan that names no shape), `run(QueryRequest(text, limit:countOnly:properties:edges:settle:))` (`limit` at least 1,
  `QueryBudget.rows` (100) unless it says, and held to no most: `QueryRequest.every` lists every row, and `canvas query --limit` takes any number) (`edges`,
  an `EdgeView`, `.resolved` unless it says: the view of Topology's edges the query's edge words and a row's connection see,
  `capture` taking `topology.snapshot(request.edges)`; `settle`, a `Duration?`: a plan that `waitsForAnswers` (it `readsEdges`,
  or holds a word that says it waits as edges do, `queryPseudoClass(…, settles: true)`, `PlanUses.settles`: Validation's three) waits,
  before it takes up the file and holding up no other query, at most that long, and never past the deadline (`QueryBudget.settleWait`, 2 s,
  which `canvas query` and `--ask`'s query pass): one that holds a word that waits while `topology.isSettling`,
  one that only reads edges while `topology.isSettlingEdges` (a source of no edges, a rule's verdicts, holds up no query of edges: `SettleWait`,
  `.everything` or `.edges`); then it runs with a `pending` warning if answers are still arriving (`QueryWarning.pending(_:ofEdges:)`,
  of edges with the stand-ins unanswered counted when only edges were waited for, else uncounted, `Answers are still arriving`); a `QueryResult`: `query`,
  `count`, `rows` in file order, `QueryRow`s of id (which names the shape in a later query, `#<id>`, and in a later `canvas draw` if it has no title:
  [command line](command-line.md), ids as names), kind, title, board, inside, properties as they read, cut at 500 unless named, connection,
  editing and `problems` (each end of a connection names the row of its shape the edge reaches, `row`,
  where the edge has a part there and the shape's kind names its parts (`QueryPartNames`), a key's `customer_id`, an endpoint's `POST /orders/{id}/refunds`;
  `via`'s ends none; a connection that went through a stand-in in the request's view says `via`, a `QueryVia` of the stand-in at each end that was one,
  and `more`, its other `QueryPair`s: `from` and `to` are the first pair in file order; both nil as drawn, and written by `QueryOutput` member by member),
  `warnings` `limited`, `editing`, `no_title_match`, `pending`, `unknown_field`, `shown` and `shownPath`, the board shown as it took up the file,
  and `timings`), `titles(for:limit:)` and `whereThePersonIs(selectedLimit:)`.
  The main actor reads and resolves it (some 0.02 ms) and takes up the file in one turn, O(1) (`withoutObservingDocument { editor.file }`,
  `topology.snapshot(request.edges)`, the board shown and its path, the revision, the shape being typed into, then each word's and text format's `prepare`);
  a detached `@concurrent` evaluation answers it off the main actor, a set at a time (a compound's tests cheapest first, but it starts,
  when its first test finds nothing of its own, from a word whose matches are found from its anchors, never a walk of every shape:
  first a word anchored at `:scope`, `:scope-start` or `:scope-end` (a one-step edge word, a relation, or a containment word), the one whose anchors are fewest,
  then the first one-step edge word with fewer than 1,024 anchors, then a containment word (a space, `>`, `:inside`) whose places are as few,
  its shapes listed from the tree (`children(of:)`, `descendants(of:)`) while they are fewer than a share of the file's shapes, `QueryBudget.seedListsOneIn`,
  so a place that holds nearly every shape is not listed to test a few; `Evaluation.seed`; debug counters `seededFromAnchors` and `seededFromPlaces`),
  over that snapshot, handed over whole (`Handover`) and freed there (some 24 ms for every note's text at 10,000 shapes); nothing in it waits:
  every function of `Evaluation` is synchronous and throws `EvaluationStop`, a refusal (`QueryError`) or `.needsMain`,
  which is what only the main actor can say (a derived name, an `onMain` verdict, a word's `problems` for rows) not told yet:
  the step notes all it needs at once (`MainAsk`, in file order) and stops, and a driver answers it and runs the evaluation again from the start over what it
  kept (a node matched among every shape in `sets`, the names, verdicts and problems told,
  a batch's finished requests and a reach's finished steps and its walk, so a request or a step that stopped goes on, never over;
  a counter that would count a run again, as `seeded`, is counted when the compound is done, and an empty-name test once);
  `Evaluation.drive` (off the main actor, inside `perform`) awaits the main actor, `Evaluation.driveNow` (`@MainActor`, `performNow`,
  `QueryState.runAtOnce` in debug builds) asks at once in this turn, a slice after a slice with nothing between them, for a reader that cannot wait;
  nothing recurses by the size of the board (the plan's depth and the nesting of boards bound the stack); what is asked is asked in slices (`MainFacts`),
  each a main-actor job of 2 ms of thread CPU plus at most the record that crosses it (the clock read after the first record,
  every 16 while the pace leaves room before 1.5 ms, then after every record), the next asked for only once the last has answered (a query's own:
  other queries' slices take their places among them), about the shape as the app has it then (its live record and board;
  one gone since has no name and fails the word), so derived titles and validity can be newer than the rest of an answer, never older,
  and no main-actor code is handed a record the app has since replaced; the answer is written as JSON off the main actor too.
  `:invalid` and `:warned` take Validation's `cachedResult(for:)` only on the board shown with nothing committed since the query started,
  else run the kind's rules over the live board (`context.shapes(on:)`), so a query never makes Validation read a board.
  Queries on one editor run at once: each takes up the file as soon as it's asked and is answered alongside the others, over a snapshot of its own,
  none waiting for another; a query's deadline is a scheduled action on `editor.scheduler`, armed before a query waits for answers to settle (`too_slow`,
  its message saying the whole seconds: the settle wait counts against it, so a query that waited 2 s has 6 s of evaluation,
  and a slow one is refused with its hint rather than dying as `canvas`'s client timeout).
  The file sets it, as the query starts (`QueryBudget.deadline(forShapes:)` of `file.shapeCount`, O(1), every board's):
  8 s (`QueryBudget.deadline`) for a file of up to 10,000 shapes (`deadlineFrom`) and 50 µs (`deadlinePerShape`) more for each shape past that,
  12.5 s at 100,000 (a walk of every shape off the main actor is some 3 µs of each), counted from when the query started or the main actor last answered a slice
  it asked for (`MainFacts.onSlice`, `QueryRun.answered`), so it is a time without a sign of life, not a total: a query that the main actor serves,
  a slice a frame between the frames of a drag (`:invalid` over 200,000 shapes, a drag's frames at 60 a second in between,
  takes 4,000 slices and more than a minute), is not refused, and one that runs on without an answer is;
  a request may also cap the total (`QueryRequest.deadline`), and `canvas query` does, for `QueryBudget.commandDeadline`,
  `RPC.defaultWait` (the 10 s `canvas` waits when nothing says otherwise, one constant for both) less 2 s,
  so its refusal arrives before the client gives up whatever the file (the message says the seconds that ran out);
  the caller's cancellation reaches the evaluation (`cancelled`, looked for every 256 shapes and before each slice), and stops that query alone,
  as its deadline does; an editor gone is `board_closed` (`QueryState` and `MainFacts` hold it weakly).
  Zero upkeep: no `documentDidChange`, `boardDidChange` overridden with nothing, and nothing kept past a query but the vocabulary (a snapshot held makes a
  commit copy each table it changes once, however many are held, so queries at once cost it no more than one, and none outlives its query;
  `liveSnapshots` is 0 whenever none runs).
  Debug counters: `liveSnapshots`, `captures`, `checks`, `mainSlices`, `recordsEncoded`, `derivedTitlesAsked`, `verdictsAsked`, `universeWalks`,
  `seededFromAnchors`.
  The engine knows no stand-in kind: standing in is Topology's mechanism (`EdgeForwarding`), and what these views,
  the batch and `reads` give a plugin that keeps answers is generic.
  `canvas query`, `query-vocabulary` and `--ask` are QueryCommands' ([the command line](command-line.md) and [language models](language-models.md)).
  The shipped list has
  `QueriesPlugin(), TitleQueriesPlugin(), BoardQueriesPlugin(), MentionQueriesPlugin(), ValidationQueriesPlugin(), TypeQueriesPlugin(),
  SelectionQueriesPlugin()`
  (`TypeQueriesPlugin` adds `:is-a(S)`, the word `namesTypes` points `.Name` at, reads a type in `is` as its title, and adds `:misfit` (below);
  `ValidationQueriesPlugin` adds `:invalid`, `:warned` and `:incomplete`, each a shape with an issue of one of Validation's three levels,
  read the same way (Validation's cache while it is current, else the rules over the shape's board as the app has it), an `.onMain` word reading the editor,
  asked of every shape of the file in slices, whose `problems` list that level's issues (`:invalid`'s, `class` `wrong`; `:warned`'s, `class` `warning`,
  a language rule's its sentence; `:incomplete`'s, `class` `needed`, what a shape still needs, a field's with its path or a relationship row's name),
  and each says it waits for answers still arriving (`settles: true`), as a rule may answer later than its commit: `:incomplete` is not an error,
  so a shape can be both `:incomplete` and `:invalid`, and the summary, `it still needs something`,
  is true of any rule's issue of that level (Types' rule says a field its types need left empty, a needed yes or no never counting,
  and a Needed relationship row left empty: [types](types.md#checks)); `--ask`'s prompt teaches `:incomplete` beside `:invalid` and a request's vocabulary,
  which is generated, lists: [types](types.md); its prompt example, the story's Person, Employee card and Ann,
  and the skill's rows are held by QueryPromptTests, QueryShippedTests and SkillTests) (the last six their owners', the last of them Queries' own,
  Selection being below it) after draw's words, then `QueryCommandsPlugin()` (`QueryTranslationPlugin()` follows `QueriesPlugin()`,
  made with the product's text files, `Shipped/ask-prompt.txt`, `ask-rule.txt`, `ask-bound.txt` and `ask-accepts.txt`:
  the translator is [language models](language-models.md)' English-to-query, `editor.queryTranslator`, which `--ask` calls and the app may too);
  each of the six owners' needs `QueriesPlugin()` and its owner's plugin (`MentionQueriesPlugin` is refused without Mentions, whose edge type it follows;
  the others find nothing without theirs).
- `/query <question>` (QueryTranslation's `QuerySlashPlugin`, QuerySlash.swift, id `query-slash`, shipped after `QueryCommandsPlugin()`;
  the owner's ask of 2026-10-25): the command bar's question, a command about the bar's target as a whole ([slash commands](slash-commands.md):
  `SelectionSlashCommand`, offered on several shapes selected or on every shape with none, never one shape nor a shape's text; `argument` "question",
  `waiting` "Interpreting…", `InterpretationWords.interpreting`).
  Its task (`QuerySlash.answer`, holding the translator and the engine, which hold the editor weakly,
  and the editor weakly) translates the words (`translate(_:about:)`: `.person` with nothing selected, as `--ask` asks; `.selection` on a selection,
  whose `<board>` adds that the question picks out some of the selected shapes and only those the query matches are kept, since `/query` narrows a selection:
  "the ones with a beta fish" with three students selected is those of the three; a pill in the words is the name it shows in quotes),
  finds every match (`matches`, `QueryMatchRequest.every`, `admitting` the selection's shapes on a selection), and selects them with `editor.goTo`:
  those on the board shown if any are, else those on the first board in the file's order that has some, which it shows (as following a mention does,
  one step back); VoiceOver hears `4 shapes selected`, and `, 5 more on other boards` where the selection can't hold them all (`QuerySlashStyle`).
  None found is `.failed("No matches")`; the model's failures are the words every host of words says (`InterpretationStatus(_:)`'s `words`:
  "Unavailable" with no model or engine, "Needs an API key", "Key rejected", the model's own words, a deadline "Timed out",
  "No query for these words" for a question a query can't ask, "Unusable answer", "No shape is called Task" for one the engine refused for a title no shape has:
  `QueryError.unknownTitle`, Retry mending it once the shape exists); cancelled (the bar closed, the line edited), it says and selects nothing.
  QueryTranslationTests' `querySlashTests` hold it headless (captioned chores, a pocket's board, a scripted model).
- `ShapeProblem` (Queries' `QueryResult.swift`, `Sendable, Hashable, Encodable`: `field` (a field's name,
  or `from` or `to` for an end of an arrow of a relationship type, or a relationship row's name), `path` (a JSON Pointer), `class`,
  `message`) is something a shape's values still need or have wrong, as a result lists it: `canvas draw`'s rows carry them as `problems` (Draw's `DrawReports`;
  [command line](command-line.md)), and so do the rows of a query that names `:invalid` or `:incomplete`,
  both Validation's words (`:incomplete` also lists a note with a Needed relationship row left empty,
  its `problems` saying the row's name and `layer is needed`, `class` `needed`) (`QueryRow.problems`, written by `QueryOutput.row`).

- `:running`, `:finished`, `:failed` and `:answered` (the Prompt kit's `PromptAgentsPlugin`, `PromptAgents.swift`): `reads: .file` words over
  `PromptStandings: QueryFileFact`, the runs going and the answers the file keeps; `:answered`'s rows say `answer` ([prompts](prompts.md#the-rest-of-the-app)).
- `:misfit` (Types' `TypeQueriesPlugin`, `Engines/TypeQueries.swift`): an arrow whose ends do not fit its relationship type,
  a `reads: .file` word over `RelationshipFacts: QueryFileFact { graph }` (`editor.relationships.graph`, taken in O(1) in the turn the query takes up the file,
  with the kinds that relate and the kinds that are pills), seeded by the shapes that list types, judged off the main actor by `MisfitFacts.isMisfit`:
  the arrow's connection edge(s) in the snapshot (the request's view), each end alone, `.note` for the shape it is or the one shape a pill resolves to,
  unjudged for a pill the snapshot leaves as it was (not admitted, stands for nothing), for ends that differ across several edges (a pill that finds several
  shapes) and for a shape the file cannot show, and `graph.fit(of:from:to:)?.isMisfit` for each marked type in the arrow's `is`:
  the one `fit` the check on an arrow calls, so the app's verdict, Validation's kept issues and `:misfit` are the same set (`relationshipAgreementTests` holds
  it after every step of its typed seeded runs).
  An arrow with no connection (an end free) has no verdict.
  It lists the arrows and has no `problems` of its own (the file form of a word takes none): `arrow:misfit:invalid` gives each row the check's `problems`.
  A pill that finds one shape by a question it asks is read as that shape here; the check calls it a query and judges nothing.
  TypesTests' `misfitWordTests`.

- A title where an edge word takes edge types (`:edge-to("Bo", "Friendship")`, a relationship type's title, always quoted when it is more than a word;
  or the bare word) is a type and not an edge type: the parser's `bad_argument` (the comma after the shape starts edge types,
  so the title parsed as a second shape alone) and the resolver's `unknown_edge_type` carry the claim `HintPremise.Claim.titledArgument(word:anchors:title:)`,
  settled by `run` with the titles (`QueryVocabulary.settled`, `titlesAwaited`; `check` and `translate` leave it unsettled,
  so `--ask`'s second try and `canvas query` get it and a reference's check does not): where a word names types (`namesTypes`),
  a type is titled so (a relation says which shapes its argument names with `argumentShapes:`, `:is-a`'s the types;
  a shape that is no type keeps the refusal's own hint; a relation that does not say takes any titled shape) and no edge type is called so,
  the hint is `Friendship is a type, not an edge type: write ` and the query for the word (`:edge-to(S, T)` is `:start-of(:is-a("T"):ends-at(S))`,
  `:edge-from` `:end-of(…:starts-at(S))`, `:connected-to` both, `:starts-at` and `:ends-at` `:is-a("T"):starts-at(S)`,
  `:between(S, S2, T)` `:is-a("T"):between(S, S2)`), and for `:downstream-of`, `:upstream-of` and `:component-of` a sentence that a relationship is one hop;
  else the refusal's own hint.
  QueriesTests' `typeArgumentHintTests`.
- A bare name no kind has (`[lines > 10000]`, `No kind has an attribute lines.`), where an attribute's members are known to a plugin
  (`registrar.queryPathCheck`, `QueryVocabulary.memberOwners`) carries the claim `HintPremise.Claim.hasMember(attribute:member:)` with the path as its hint
  (`lines is a member of fieldValues: [fieldValues.lines>10000].`), settled by `QueryState.check` where that plugin says some shape of the file has the member
  (Types: a field of a type or a value of a shape's own); the engine names no attribute of its own.
  The reader leaves it unsettled, and a formula's braces (`WritingWorld.problem(asking:)`) settle it by the names the file's values go by,
  and hint the test after the braces: `{:is-a('Module')}[lines > 10000]`.

- Words bound per request (`QueryBinding.swift`; a rule's phrases are stored queries that find shapes relative to the shape the rule checks,
  and every phrase of every shape runs in one `matches` batch, each request bound to its own shape): `:scope` is `#<the bound id>` (that exact shape,
  never forwarded through a stand-in; a scope that holds nothing has nothing inside it, where `#id` is `cannot_contain`),
  `:scope-start` is `:start-of(:scope)` and `:scope-end` is `:end-of(:scope)` (every edge type, in the request's edge view;
  none for a shape that carries no connection), each a compound's test (`sticky-note:is-a("Listing"):not(:scope)`) or an edge word's anchor
  (`subboard:edge-from(:scope-start, arrow)`), printed as written in the canonical form, never the id.
  They are Queries' own (`ScopeWord`): no `Word`, since `query-vocabulary`, `--ask`'s prompt and the skill would list words `canvas query` always refuses,
  and no plugin's, since a plugin's word is prepared once per batch (`QueryWords.check` refuses one called so); the vocabulary is unchanged.
  The plan holds the word and where it stands (`PlanOp.scope`, `PlanUses.scope`, `QueryPlan.usesScope`; cost `.found`,
  so a compound starts from them and walks no shape): none is an `editorWord`, only the ends are `readsEdges`,
  and a text asked of many shapes is checked once while `Evaluation.admitted` sets `scope` and clears what each node that mentions one matched for every request
  (`PlanNode.mentionsScope` and `PlanList.mentionsScope`, worked out as the plan is made);
  what the nodes that mention none matched among every shape is kept for the requests of the same text in the same edge view, so a word under a scope word,
  read for one request, is read once for a thousand.
  `QueryMatchRequest(text, scope: id, …)` binds a request; `check(_:binding:)` and `checkStored(_:binding:)` take a `QueryBinding?` (`.scope`; nil,
  every caller's default, binds nothing) and refuse a query that uses a bound word nothing is bound to, `unsupported`, “:scope-end” can’t be used here.
  (`QueryError.cantBeUsed`), hint `` `:scope` is the shape a query is asked about, and this one is asked about none. ``, a problem for each use where it stands,
  ahead of `checkStored`'s word that reads the editor; `run` binds nothing, so `canvas query`, `--ask` and a stored query refuse them so;
  in a batch a request without a scope whose query uses them is refused alone, and a scope no shape the query ranges over has is that request's `unknown_id` as
  `#<id>` is (not read by a request whose query uses none).
- Readers (`QueryReader.swift`, `QueryState+Reader.swift`, `EvaluationReading.swift`, `MainFacts.swift`'s `WordPreparer`; the guide's "A reader"):
  `queries.reader(edges:)` (main actor, `throws(QueryError)`, `sending`) takes the file up in one turn as `capture` does, and prepares,
  each with a `QueryFactsRead` of its own (`QueryReader.factMarks(of:)` compares what each word took, kept by word since two may take one fact at two times;
  a fact with no revision counts as moved always, and so does a `prepare` that reads `file.snapshot`, for a standing query too: `QueryFactsRead.noteSnapshot`),
  every word that reads the file alone and takes no text, and every text format that does (O(1) each: the plugins' facts are values they keep),
  and with `noting:` a `QueryFactsRead` of the caller's notes every fact any of them takes, so one that keeps answers from reader to reader asks `moved(in:)`,
  a few integers, before it compares plans; a word that takes a text is prepared in the turn a call is answered for it (`Evaluation.unprepared`,
  `MainFacts.prepare`), as the app has the file then.
  The reader is a class that is not `Sendable` and holds one `Evaluation` for its whole life, so what that keeps across asks (the universe, every name,
  a node matched among every shape that mentions no scope word: `sharing`, by plan text and view; the chains of containers) is shared by every ask,
  and answers in one thread at a time: `plan(_:binding:)` is `checkStored` over the reader's own snapshot (`kindOf` from Topology's records,
  the edge types the file has), made wherever it's asked and kept by text and binding; `terms(of:scope:)` is `Evaluation.terms`,
  one text asked of one shape (its names checked once a text, a scope no shape has refused `unknown_id` each ask, one that is unbound `unsupported`),
  the answer in file order and what it went by; `recheck` is a standing query's ask of a commit's shapes (`Evaluation.recheck`: each anchor of the plan,
  those the last answer worked out kept in `QueryTerms.anchors`, is asked of the shapes alone, one that has gone matching nothing,
  and must match what it did among them, else nil; nil too when another shape, of a kind a word of the plan judges (`QueryPlan.judgedKinds`),
  carries an edge at one of them, as a word may read the records at the ends of the edges a shape carries);
  `plan(_:names:binding:)` reads each title head `names` has a shape for as that shape while it is there (`TitleHeads.bound`,
  `.ids`' rule over the reader's own file), and a refusal about one says the title that was written (`QueryError.saying`), never the id;
  `check(_:)` is the names' check alone (`Evaluation.checkNames`), for a plan with no shape yet to ask it of;
  `name(of:)`/`names(of:)` read what the names point says, a derived one noted for the main actor; `shapes(named:)` is who is called each title now,
  in file order (the title index); `answerNow()` (`Evaluation.answerAskedNow`) and `answer()` (`answerAsked`,
  resumes the clock on whichever thread it runs on) ask for what a call stopped for, derived names in `MainFacts` slices, and words to prepare first.
  What an answer went by is a `Reading` (a class, `met`, `edged` and `isWide`): `Evaluation.entry(_:)` notes every shape looked up,
  a shape's containers are noted with it (`ancestors(_:)`, because the chains are cached across asks), the shapes whose edges are listed (`topology.edges(of:)`,
  `hasEdges`: noted with `noteEdges(of:)`, which makes them `edged` too), the holders whose contents are listed (`held(by:)`),
  and the candidates a node tests (`related`, `topLevel`, `onBoard`, the edge words' `.only` branches, every one a pseudo-class is asked of, its seeds or not),
  the container a record names, held by it or not (`notePlace`), and, wherever the edges a shape carries are read (`connections`, `ends`,
  a pseudo-class's `QueryShape`), their ends as they read and as drawn (`noteEnds`, `:dangling` too, `edged` as well),
  since Topology tells a changed edge by its ends and never by its carrier: a stand-in retargeted changes what an arrow ends at with nothing written of the
  arrow; `terms` notes first what keeps the text from being refused (the scope, the ids, a container for each title that stands for one: `witnesses`);
  whatever walks every shape (`pool(.all)`, `members(.all)`, a file relation, a pseudo-class, `:dangling`,
  `:top-level` and the board shown asked of every shape) says `noteEveryShape()`, as does the count passing `QueryBudget.met`.
  A node or list matched among every shape is worked out under a reading of its own (`beginReading`, `endReading`), kept with its set (`settings`,
  `sharingSettings`) and absorbed by every use of the set (`kept`), so what a node that mentions no scope word went by is what each ask that uses it went by,
  and `seeded` discards the reading of a listing it gave up.
  What the answer goes by beyond the shapes (the edge types, containment, the names a title head goes by, the ids, the words and formats read,
  `everyShape`) is `QueryPlan.reads` (`QueryPlanReads`, StandingPlan.swift, what a standing query reads too).
  The promise is `QueryTerms.met`'s (the guide has it in full): for a plan that is not wide,
  an answer that differs after a change was told of by a shape it met written, added, removed or moved, a container it met gaining or losing a shape directly,
  an edge of a type it reads changing at an end that is `edged` (a shape met for its record alone, the type three arrows were each asked of, is no such end,
  so ten thousand others may come to it), a fact of its words moving, a title it looks shapes up by coming or going, or a shape it names by id coming or going;
  a word is judged by the shape's own record, edges and place, the records at the ends of the edges it carries, and its facts,
  and what it reads beyond goes through a fact (`:is-a`'s lineage: `TypeIndex.graphRevision`), which must move when it changes.
  An edge word between some candidates and some anchors reads the side with fewer edges (`isCheaper`, by Topology's `carrierCount(at:)`,
  costing no more of the larger side than the smaller comes to), which both bounds what it costs and leaves a shape that ten thousand arrows lead to out of
  `edged`.
  A compound whose word follows edges as far as they go and is anchored at a word bound per request (`:downstream-of(:scope)`) starts from it too
  (`Evaluation.reachAnchor`), so `chore:downstream-of(:scope)` walks no shape.
  A title head reads the title index (every shape's name, once a reader, 4 ms at 11,000 shapes in release), an id none:
  `QueryBenchmarks`' reader case asks both.
  A reader is a snapshot taken once: ask a new one of a newer file, and keep nothing of an old one but what it said.
- Standing queries (`StandingQuery.swift`, `StandingPlan.swift`; a stored query's matches kept current over the whole file, the engine's one upkeep,
  and only while one is held): `queries.stand(text)` checks `text` once with `checkStored` and nothing bound (a word that reads the editor and `:scope` are
  `unsupported`) and returns a `StandingQuery` (`@MainActor`, a class: its identity is the subscription, which lasts while it's held, until `stop()`,
  or until the editor goes: `QueryState`'s isolated deinit stops every one, and an ask that lands on an editor gone stops it):
  `matches` (as of its last answers), `isAnswered` (the first whole answer has landed), `pending` (the shapes commits named whose answer is still to come,
  and those whose ask failed), `isAskingWholeFile`, `isPending(_:)` (every shape while the whole file is asked or before the first answer),
  `answer(for:) -> Bool?` (nil while pending), `lastAnswer(for:) -> Bool?` (the last answer it had for a shape while it asks again,
  which a plugin that must decide at once goes by: nil for a shape it never answered, new to the file or its ask not landed,
  for every shape before the first whole answer and for every shape after a document is put in place until the whole file answers again;
  `unseen` and `answersAreStale` keep that), `isSettled` (answered, and nothing out), `failure`, `canonical`, and `onChange` (`StandingQueryChange`: `flipped`,
  `isSettled`; told on the main actor when answers apply, a shape gone leaves or it settles or stops being settled, maybe inside a delivery's `onceSettled`,
  so it never transacts).
  Its first answer is asked of the whole file at once (`onceSettled`); then `QueryState` hears each commit in the second round (`documentDidSettle`,
  and `boardDidSettle` for a file put in place), and each standing query, once every service has settled it,
  takes up the file in that turn and asks off the main actor what the commit changed, as any query is asked (`QueryState.ask(standing:noting:done:)`:
  the file's deadline, slices, cancellation; `Evaluation.standing`): nothing for a commit that only moved shapes on their board (the moved shapes for a plan
  with a plugin's pseudo-class, which is handed the record, box and all); a shape gone leaves `matches` at once and is asked nothing;
  else the shapes the commit added, changed but for moving, took off its board still in the file (moved to another) or named elsewhere, with,
  for a plan with a plugin's pseudo-class, the shapes of the kinds it judges that carry an edge at one of those (`judgedFromAfar`:
  a word may read the records at the ends of the edges a shape carries, as `:misfit` does; as they were drawn too where one is inside an `:as-drawn()`,
  `JudgedKinds.isAsDrawn`), and, for a plan with `:has`,
  the shapes each that changed container was inside before and is inside now (`holdersReached`: its old container and what that's in, and what it's in now;
  a plugin's pseudo-class is taken to judge a shape by its own place), each answered alone (`matches(root, among: .only(shapes))`: a compound's tests on them,
  a title read of those shapes alone, a file relation followed forward from each when they're fewer than `QueryBudget.relatedForward`, 64),
  so no other shape is walked.
  A shape's answer is a function of its record, its place in the tree, its edges, the names of the shapes its values name, the facts the words take,
  and what the plan's anchors match among every shape (`StandingAnchor`: the lists and nodes evaluated among every shape whatever the candidates: `:inside`'s,
  a space's and `>`'s left side, `:has`'s items, an edge word's and a relation's anchors, each saying whether it stands inside an `:as-drawn()`,
  `isAsDrawn`, since it is worked out here by itself), kept from the last whole answer:
  an ask of a commit's shapes first checks, inside anchors first, that its shapes and the shapes of the asks still out leave each anchor as kept,
  and answers the whole file over the same snapshot when one moved (`escalated`: a type renamed, a shape given an anchor's title, a frame that became one).
  The whole file is asked again, one request, when the commit changed what the plan reads beyond a shape (`StandingReads`):
  a fact a word took (`QueryFileFact.revision(in:)`, `@MainActor static`, `Int?`, nil by default:
  a fact that can't say counts as moved at every commit but a move; noted with its revision as each ask takes up the file, `QueryFactsRead`; the owners':
  Types' `TypeIndex.graphRevision` and `RelationshipIndex.graphRevision`, Mentions' `MentionState.labelsRevision`, Grouping's `GroupIndex.fileRevision`,
  Drawings' `DrawingsRevision`), Topology's edges of a type the plan reads (an edge word's or relation's types, those under them taken in;
  every type for one with none and for a plugin's pseudo-class; heard through one `topology.follow` the standing queries share while any is held:
  a commit's with the commit, a stand-in's answer, which no commit carries, at once), containment for a plan that reads it (`:inside`, a space, `>`, `:has`,
  `:top-level`, a plugin's pseudo-class: a container's or a board owner's container changed, one gone or moved across boards, one named on another board,
  a board come or gone with its owner; and for a plan with `:has`, whose answer for a shape is what's inside it,
  any shape that existing before the commit was taken to or brought from another board or touched on one, where it was isn't said),
  for a plan that reads a value as the name of the shape it names (`QueryPlanReads.namesInValues`, a path test with `namedBy`: `[endpoints.body="NewRefund"]`,
  the type note's title now), a shape the commit named that is called another name now, or came or went with one (`namesMoved`),
  a shape gone that an anchor matched, any removal for `:dangling`, and a document or file put in place.
  Titles need no other trigger: a title is a function of its shape's record, and an anchor's titles are checked.
  Names are not checked: a title or id no shape has matches nothing (`:not(:is-a("Bug"))` holds of every shape while no type is called Bug).
  Each ask is numbered and carries the generation of the anchors it checked against: an answer about a shape applies only from the newest ask out about it,
  an ask whose anchors a whole answer has since replaced asks its shapes again, a whole answer keeps the answers of the shapes asked since and drops those gone
  since, a newer whole-file ask cancels every ask out, and a commit while the whole file is asked is owed and asked as it lands.
  A failed ask leaves its shapes pending (the whole file's, every shape) until the next commit, whatever it is (a drag's every event too),
  asks them again with what it names, `failure` saying why; `board_closed` stops it.
  None held, `documentDidSettle` returns at its first line, nothing follows Topology and nothing is kept (`liveSnapshots` 0 between asks either way); held,
  a commit of a few shapes costs each the turn that takes up the file and an ask of those shapes off the main actor, and a frame nothing.
  Debug counters: `standingWholeAsks`, `standingShapeAsks`, `standingShapesAsked` (an escalated ask counts as a shape ask; its walk is in `universeWalks`).
  Constraints holds one for each distinct constraint query, and keeps a shape's verdict while its answer is pending ([constraints](constraints.md)).
- Values shapes show and don't hold (`QueryShownValues.swift`, the point `QueryShown`, one plugin,
  `registrar.queryShownValues(of:member:prepare:members:properties:property:isArriving:)`; the guide's points): under members of one attribute (`fieldValues`),
  off the document, and in the properties a plugin says a shape shows where it holds none (`properties`: by attribute the name its moves are told under,
  `color` is `$color`; `property` one shape's value, from what `prepare` took): a test of such an attribute (`[color="red"]`,
  the bare `[color]`) reads what is shown where nothing is held (`Evaluation.attribute`), the plan goes by the shown values for it (`QueryPlan.shownNames`,
  in `goesByShownValues`, `heardShown` and `shownValuesMoved`), and what is held always wins.
  A path test finds one wherever none is typed (`Evaluation.readShown`), a row says them all in `member` whatever `--brief` or `--fields` say (`addShown`),
  and the bare attribute, `:contains` and `properties` read what is held.
  A `QueryReader` reads what is held too; `shownMembers(testedBy:)` is what a plan tests of them.
  `prepare` is a table its plugin keeps, taken in O(1) with the snapshot.
  `queries.shownValuesMoved(_:)` is told which moved, with no commit: `StandingQuery.heardShown` asks again only the shapes whose tested members moved,
  and `onShownValuesMoved` tells whoever keeps answers of its own (References asks its pills again, a few times at most between commits,
  since an arrow into one can feed what it goes by).
  A query that tests them or lists rows waits (`SettleWait.everything`) while `isArriving`.
  Readers aren't handed them, so a formula's braces read what is typed.
- Values a kind's shapes have and no board keeps (`LiveValues.swift`, the point `LiveValues`, `registrar.liveValues(of:from:_:prepare:read:)`, the kind's own
  plugin): attributes of the kind beside its properties, added to its schema as the vocabulary reads it (`JSONSchema.adding`), never to what `draw` writes.
  `prepare` runs in the turn a query takes up the file, O(1) (`QueryVocabulary.takeLive`), and `read` says one shape's anywhere (`LiveReading`).
  `Evaluation.properties` puts them over what the record holds, and one the kind keeps too (`isKept`) stands in where the live one isn't known.
  What isn't known (`LiveReading.why`: `missing`, or `partly` for one value) is noted as a test or a row reads it (`passOver`), and the answer warns
  `unanswered` with how many shapes and why.
  A command that lists what a query found and leaves its other warnings out (`canvas calculate`, `decide`) passes those on (`QueryResult.unanswered`).
  `queries.liveValuesMoved(_:)` says which moved, with no commit: a standing query that goes by those names asks those shapes again
  (`TestedValues.goesBy(live:)`), and `onLiveValuesMoved` tells whoever keeps answers of its own (formulas, References' pills).
- One shape by itself (`ShapeQuestions.swift`): `question(_:)` takes a text whose plan holds only kinds, attributes, `:contains`, `:not` and `:is`
  (`unsupported` otherwise), and `judge(_:of:)` answers for a record on a board or on none, on the main actor, nil for a value that isn't known.
  It tests with the plan's own `TypedTest`s, so it can't mean another thing by one than a query does.
- Groups and sums (`Grouping.swift`): `QueryRequest.grouping` is resolved with the query, each name through a `[name]` test, so a path, a plugin's
  reading and a live value group as they test, and a bad name is refused with the one like it.
  `--ask` checks it before the model is asked (`check(_ grouping:)`), as no query would mend it.
  `Evaluation.groups(of:by:limit:)` tallies what matched, off the main actor: a list's shape in the group of each thing in it, once; a date by its UTC day, as
  tests compare one; `kind` and `inside` for every shape.
  The largest group is first, but numbers and days are in their own order, and the shapes with nothing there last; a measure says how many had no value.
  `limit` is of groups. `canvas query` writes them as `grouped`, flat, so a table reads.
- An attribute that isn't read as it is kept (`QueryReadings.swift`, the point `QueryReadings`, one plugin an attribute, `registrar.queryReading(of:_:)`):
  `formulas` is kept with the ids its names mean and reads as each one's text.
  `Evaluation.properties(of:)` makes it once a shape, so paths, `:contains` and rows go by it; its shape is the schema's still (an object stays one),
  and a shape made to fit a query is never given it (`QueryFit`).
- What a stored query's check reads of the file (`QueryError.readsEdgeTypes`, `queries.presentEdgeTypes`, `QueryError.shapesNamed`):
  the edge types a shape brings, and the kind of a shape the query names by id where a container goes (`check` hands the resolver `kind(of:)`), nothing else,
  so a holder of a refused stored query (Constraints' index) asks it again only when `presentEdgeTypes` changed and the refusal is an `unknown_edge_type` (a
  commit on any board), or when a commit adds, removes or rewrites a shape a `cannot_contain` names (`QueryError.subject`, `.shape(id)`:
  a refusal says what it is about as data, the title an `unknown_title` names too, `.title(written)`,
  so `QueryError.unknownTitle` reads it and nothing parses the message back; `QueryError.noShapeTitled` is the one owner of the words,
  and the warning for a name no shape has uses it); every other refusal is of the registry's words, which a commit doesn't change.

- One transitive walk (`LayeredWalk.swift`): `:downstream-of` and `:upstream-of` (`Evaluation.reached`) and a reach (below) go by the same breadth-first walk by
  layers, each place stepped from once, its hop its shortest distance from the anchors or start (at 0), a cycle ending where it began.
  **A place** (a `PartAddress`) is a shape as a whole, or one of its rows that stands alone (an API's endpoint),
  so a walk follows one request row to row and not everything the shapes on its way do.
  The rule, stated once at the head of `LayeredWalk`: from a row, the edges at it and at its shape as a whole (said of each of its rows);
  from a shape as a whole, the edges at it and at any of its rows that stand alone; an edge at a row read with its shape (a column's key) only from a start,
  and from a shape come to along another such edge, so a table hovered walks its keys, table to table, and a request that writes a table ends there.
  A shape come to some other way first and along such an edge later is stepped from again then, for those alone (`followsReadRows(of:)`;
  its hop stays the shortest way to it at all), and a row of a shape come to as a whole in a layer before was met with it.
  `Evaluation.follows(_:from:readRows:)` says which edges a place follows, `place(_:at:)` which place an edge's end is,
  and `forEachStep` where each leads (a stand-in is what it stands for: its edge to that leads to the row it stands for,
  and on along read rows' edges if they would be followed from it); a shape's edges are sorted by row once for all of its rows (`edges(around:_:types:)`),
  so a walk through each of an API's endpoints doesn't read all its edges each time.
  Which rows stand alone is the kind's to say off the main actor, with its rows' names (`registrar.queryPartNames(of:standAlone:_:)`, none unless it says;
  `QueryVocabulary.standsAlone(part:of:)`), as `PartName.standsAlone` is on it: a new kind whose rows stand alone says both (CompositionTests'
  `requestPathShippedTests` hold every shipped kind's two answers alike).
  The caller says what a place steps to and drives the walk, so the walk itself awaits nothing.
  For the words every shape an edge leads to is reached (an anchor only if a path leads back to it), the hops unused; QueriesTests' `edgeTests`,
  `semanticsTests`, `scopeBatchTests` and `rowReachTests` hold it.

- A reach (`QueryReach.swift`, `Evaluation.reaches`, `QueryState.reaches(_:)`): what a one-step query leads to from a shape, or from one of its rows,
  or from several at once, one walk (`starts`, `PartAddress`es: the connections drawn as one line; no start's shape is in the answer), and from there,
  until nothing new is found, for a hover's lights (Neighbors' reach mode; the engine knows no light or edge type).
  `QueryReachRequest(step:between:starts:edges:strength:)` (`start:` for one) carries a light's own query and between,
  written with `:scope` (`light.query(":scope")`, `light.between?(":scope")`), and, if the caller has one,
  a `strength(hop, share)` it measures a candidate by (the engine knows no 60%: Neighbors passes `ReachStyle.strength`);
  `reaches(_:)` answers a batch as `matches` does (one capture, one evaluation off the main actor, each text checked once, a refusal one request's: the texts,
  `unknown_id` for a start no shape has; cancellation, the deadline and a closed file the batch's).
  The walk is `LayeredWalk`'s, from the start: each place of the frontier binds `:scope` and evaluates the step (the per-request scope machinery,
  what each node matched cleared between the step and the between, whose nodes are numbered alike).
  `:scope` is the place's shape, and an edge word anchored at it and nothing else reads the edges a walk follows from the place (`Evaluation.steppedFrom`,
  `QueryMatchRequest.scope`), noting where each comes in (`arrivals`): so the step is any query text, with no case for arrows,
  and a shape it matches is come to at the places those edges lead to, as a whole where none does (`:is-a(:scope)`).
  A shape's **hop** is the shortest distance to it, at any of its places, its **ways** the distinct shapes of the hop before whose step leads to it there,
  its **share** 1 at hop 1 and past it the sum over its ways in of their share divided by how many places of the next hop each leads to.
  The rows come in at, of those that stand alone, are `parts`, nearest hop first, with `partHops` and `partShares` (none for a shape come to as a whole;
  a pill gone into for a row has it too).
  One step of it, with the rows it comes in at, is `QueryMatchRequest(text, steppingFrom:)` (`findsParts`, `QueryMatches.parts`).
  An arrow within a hop, back to an earlier one or to the start is not followed, so a cycle ends where it began and the start is never in the answer.
  `between` is evaluated for each place stepped from, and each connection it finds (an edge in the empty slot that a walk follows from that place) is
  **travelled** when it runs from hop d-1 to hop d (`carriers`, with `carrierHops` and `carrierShares`, the far end's; the strongest of them,
  if found more than once: by `strength`, a tie or none going to the nearest hop, then the greatest share) and **spared** when it runs between two shapes of the
  reach or from one to the start and isn't (`spared`, each with both ends' hop and share, so a caller can fade it by the weaker, one a connection:
  the run whose weaker end is the strongest, if it has several; never one that is also travelled).
  A travelled connection whose far end, as its carrier emitted it, was a stand-in for the shape it leads to (`Edge.literalSource` and `literalTarget`,
  which the resolved view's forwarded edges keep: no second snapshot in the literal view is needed) adds that stand-in to `ids` at the hop and share of what it
  stands for (the strongest, if it stands for several, as a carrier is), unless the reach met it already: the pill the reach goes into is in the answer,
  a pill that only stands for a reached shape elsewhere is not, and a stand-in at the near end isn't either.
  A walk that starts at a stand-in (a pill hovered) takes its first step in the literal view as well as the one asked for,
  where the pill's own arrows are its own, so their far ends are hop 1 as a one-hop ask of both views finds them (the original it stands for is hop 1 too if the
  step names the edge to it), and goes on from there in the asked view; the one snapshot is read in either (`QuerySnapshot.reading(_:)`, O(1)).
  A step that is one transitive relation of `:scope` alone (`:is-a(:scope)`, any `queryRelation(… transitive: true …)`) is evaluated once, from the start:
  all it finds is at hop 1 and none is expanded (expanding what is already found finds nothing new), the between of the start only;
  anything around it (`note:is-a(:scope)`) is walked.
  `ids` is nearest hop first and in no order within a hop; `hops`, `ways` and `shares` are aligned with it.
  No shortest-path counts, no fast path off the plan: every step is the plan evaluated.
  Debug builds count `QueryState.reachSteps`, the steps evaluated.
  A reach of 20,000 shapes costs the main actor 0.15 ms (the capture) and about 100 ms off it (180 with the between), release.

- A row says where its shape is (`QueryRow.at`, a `CGRect?`: the stored box `record.box`, read off the main actor;
  `canvas query` puts the frame its shape is laid out in in its place once the engine has answered, on the main actor,
  for the rows of a `LaidOutBox` kind (QueryCommands' `laidOut`, `editor.frame(inFile:)`: a note with rows is as tall as it is drawn,
  a relationship type's pill where it is drawn about the middle of its box), so it is what a draw's and an apply's rows say and what canvas-digest's warm start
  reads; written `[[x, y], [width, height]]` in world units as a draw's `at` is, after `inside` and before `properties`, by both writers (`QueryRow.encode`,
  `QueryOutput.row`); none for a shape with no box, an arrow; on every row whatever `--brief` or `--fields` say, as `inside` and `connection` are,
  so it is no property: where a shape is stays `not_built` as an attribute).
  `--fields computed` alone is no attribute either (`QueryVocabulary.shownMember`, the member `registrar.queryShownValues` gives every row: `computed`):
  rows say `id`, `title` and that and nothing else (`QueryOutput.only(_:of:)`, `QueryParams.memberOnly(in:)`),
  and with an attribute beside it the rows are as they are.
  An answer says `"pending": true` beside its `pending` warning when the wait for answers (`settle`) ran out.
- A reference's look reads as any property does (`reference[look="mirror"]`, `reference[look="pill"]`, `reference[scale>0.5]`):
  `look` is a string and `scale` a number in `QueryRow` properties, with no word of the engine's own and nothing in Queries;
  `ReferenceLookShippedTests` runs each over drawn references.
  The `--ask` prompt takes `look` and `scale` from the kinds' attribute list like any other (QueryPromptTests hold it).

- A word that takes one quoted text (`registrar.queryPseudoClass(_:_:example:argument:reads:refusing:prepare:seeds:matches:members:rowMembers:absent:)`,
  and an editor form with `argument:` and no members; `refusing` is `bad_argument` with the word's example for a text that can't be the word's without reading
  the file: `:route("POST")`): `:drawn-by("Plans")`.
  With `optionalArgument:` in place of `argument:` it means something without the text too (`prepare` is given nil; `:typed-over` and `:typed-over("total")`,
  `form` `:word[("…")]`; `:word()` is refused as ever).
  The parser keeps the argument raw as for any word it does not know; `PseudoClass.text(argument:example:)` (QueryLanguage,
  `TextArgument.swift`) reads it as exactly one string (the empty one is a string) or refuses `bad_argument` where the argument is (none, not a string, two:
  hinted `:is(…)`), and `Resolver.contributed` makes the plan node `PlanOp.textPseudo(key:word:text:)` for a word declared with an argument (`:x("…")` on a word
  that takes none stays refused).
  The canonical form is the language's own (`Printer.raw` prints a lone string as one, escaped as strings are).
  The plan, the capture (`QuerySnapshot.words`), `MainFacts` and the evaluation keep such a word by its `key` (`WordKey`: the word and the text,
  joined by a character no word holds, never shown), so two texts of one word in a query are two entries, each prepared once,
  with its text (`ContributedPseudoClass.prepare` is given it), and `QueryVocabulary.declaration(forKey:)` finds the declaration.
  The vocabulary's `form` is `:word("…")` and its `takes` the argument's name, so `query-vocabulary` and `--ask`'s `<vocabulary>` list it as any word.

- Members a word adds to rows (`members:` names, `rowMembers: (QueryShape, Prepared) -> [String: JSON]`, a `reads: .file` word's, no-argument or text):
  worked out off the main actor by `Evaluation.addMembers` for the rows a query returns, for the words the plan names in the order of their keys,
  a key the word did not declare dropped and a key an earlier word gave never overwritten (a word returns none for a shape it has nothing to say of),
  kept in `QueryRow.members` and written flat after the row's own members; `--count` has no rows, `--brief` and `--fields` keep them.
  `QueryWords.check` refuses a name that is a row's own key (`QueryRow.ownKeys`: `id`, `kind`, `title`, `board`, `inside`, `at`, `properties`, `cut`,
  `connection`, `editing`, `problems`), blank or with a space, `:` or `"`, a repeat, and members without a function or a function without names;
  the registry report says them (`query word :tagged("…") members tag, count`), as `drawReports(members:)` does for draw.

- What a word names that the file no longer holds (`absent: (Prepared) -> [QueryAbsent]`, `QueryAbsent { id, members }`):
  `QueryResult.absent` lists them for the words the plan names, each id once (the first word to say it gives its members), in the order of the words' keys,
  off the main actor, whatever the rows and with `--count`; `QueryOutput` writes `"absent": [{"id": …, …members}]` only when not empty, as `warnings` is.
  `QueryResult`'s other users (QueryTranslator's empty result) leave it empty by default.
- **A part of a query read as drawn** (`:as-drawn(S)`, the language's, `Word.asDrawn`; `PlanOp.asDrawn`): what S matches, commas either as in `:is`,
  with every edge inside it at the shape it was drawn to (the literal view), whatever view the query is asked in.
  It is the one way for a query that reads edges resolved to ask about a stand-in's own arrows, which are otherwise those of what it stands for:
  `reference:as-drawn(:edge-from(*, arrow))` is the pills an arrow comes into, `reference:not(:as-drawn(:connected-to(*, arrow)))` those with none.
  What is beside it and round it reads the query's view, so `:edge-to(X, stands-for):as-drawn(:edge-from(*, arrow))` is what stands for X and has an arrow in;
  `stands-for` inside it matches nothing, as the literal view has no such edge.
  Arrows' Pointed To By light is written with it ([neighbors](neighbors.md)), and asks the same of both views the hover does.
  `Evaluation.readingAsDrawn` reads the snapshot in the literal view while it answers the list (`QuerySnapshot.reading(_:)`, O(1),
  Topology's tables being one for every view) and puts it back, however the list ends; so no word knows it is inside one, a plugin's `matches`,
  handed the snapshot, among them, and what a node there matched is kept by that node's id, which is read in no other view.
  Its anchors are worked out as drawn wherever they are worked out by themselves (`StandingAnchor.isAsDrawn`: a standing query's, a reader's `recheck`),
  and a word there that judges a carrier by its ends has the shapes drawn to a changed one asked too (`JudgedKinds.isAsDrawn`).
  It `readsEdges` when something in it does, and the types it reads are the plan's.
  It is no prompt's: `--ask`'s teaches the language's words it needs, and this isn't among them.
- An edge word to or from any shape at all (`:edge-from(*, arrow)`) asked of a few shapes asks each for an edge of its own (`Evaluation.adjacent`):
  every shape is walked for none of them, which it was, to find what `*` is.
  A reader's is worked out as ever, since its answer goes by what its anchors matched.
- **A row as an edge word's anchor** (`::part`, QueryLanguage's `Compound.part`, a `PartSelector`; Queries' `PlanOp.edges(…, part:)`): `#<shape>::part(<row>)`,
  CSS's own pseudo-element, names one row of a shape by its id (the shape's own, `PartID`: a table's column, an API's endpoint).
  The parser reads it last in a compound (`Parser.part()`: the row's UUID between the parentheses, any case, spaces trimmed;
  `::name` for any other name is `unsupported`, "shapes have none", as before) and refuses it anywhere but as the whole anchor of an edge word that reads one
  edge's end at its anchor (`Word.anchorsRow`: `:edge-to`, `:edge-from`, `:starts-at`, `:ends-at`, `:start-of`, `:end-of`,
  or that follows edges one way from it: `:downstream-of`, `:upstream-of`; `Parser.placeParts`, after the whole query and over a plugin relation's argument,
  into every compound, a `:has(…)` item's words and its own row too; the plan attaches a row only to those words):
  elsewhere `unsupported` ("names a row of a shape, and only an edge word's anchor names one", hint `:edge-to(#<shape>::part(<row>))`),
  after anything but a shape's id alone `bad_argument`, a row that isn't a UUID `bad_argument`, a filter after it `syntax`.
  It prints canonically, the ids in capitals (`#7C1E…::part(5A1E…)`).
  The engine counts only the edges whose end at the anchor is that row (`Edge.targetPart` for `:edge-to` and `:ends-at`,
  `sourcePart` for `:edge-from` and `:starts-at`; for `:start-of` and `:end-of`, whose anchor is a connection, the end it reads),
  on either of its paths (the candidates' own edges, or the anchor's); `:downstream-of` and `:upstream-of` start at the row,
  as the walk above does from one (the edges at it, and at its shape as a whole).
  Results stay shapes.
  Neighbors gives a row's lights `#S::part(R)` (`NeighborLight.selector(of:)`: [neighbors](neighbors.md)).
  QueryLanguageTests' `partTests` (`PartTests.swift`) hold it read, printed and refused; QueriesTests' `partAnchorTests` (`PartAnchorTests.swift`,
  rosters and straps bound at rows) the edges each word counts at a row, on both paths.
  The canvas skill's query reference says it.

- Writes that make a shape match (`QueryState.fit(_:toMatch:kindIsOpen:)`, Queries' `QueryFit.swift`; the guide's "A query says what a shape is"):
  a record written to be what a stored query says a shape is, so a shape made where only shapes of that query are accepted is one (Constraints' placement fit
  calls it, outermost place first and a place's given lists before its own: [constraints](constraints.md)).
  Synchronous, on the main actor, and never an evaluation: it reads the query's tree (`SelectorList(parsing:)`, not the plan,
  whose nodes lose the compounds' shape), the vocabulary's attributes (`KindEntry.attribute`, typed by `KindSchema`) and a word's own writer;
  nil when the text doesn't read or nothing is written (the record otherwise, the same id, container and metadata, of its own kind unless `kindIsOpen`).
  Of a list the first alternative that can be written is used, even one that writes nothing; of a complex selector only the subject compound (the last),
  the compounds before it being where the shape sits.
  A head: a kind is the record's kind, else with `kindIsOpen` the record turns into a shape of that kind (`registry.placement(for:)` sized as the record's frame
  and centered where it is, made again under the record's id and container with its metadata and the added values both kinds hold;
  none for a kind with no placement or a record with no box), else the alternative can't be written; `*` or none, any kind; a title, a kind and title,
  or an id names one shape and is never written.
  `[a=v]` sets the property by its schema through `registry.shape(_:setting:)` (text; a choice, spelled as the property spells it with `i`;
  a number (a whole one for an integer; quoted or not, as a query reads it); `true|false`; a date (a day is its midnight UTC;
  an instant in any form the language reads, the minute form, no zone (UTC) or an offset, is written in full with `Z`); any JSON;
  the name attribute where the kind holds it as a property), `[a]` on a `true|false` sets true, `[a.b.c=v]` sets a member of an object or any-JSON property,
  making the objects on the way and keeping the members already there (blocked, nothing written, where a value that is no object is in the way).
  Who types the member is the attribute's owner when it has one (`registrar.queryPathCheck(attribute:_:makes:)`, handed the path's members,
  the value as a `QueryMemberLiteral`: text, whether quoted, whether `i`, the record with the subject's words already written, and the editor;
  the JSON to put there, or nil for nothing: an owner with no writer has no member written; Types' is `FieldFit`, [types](types.md));
  with no owner the quoting types it (a bare number or `true|false` is read as one, a quoted value is text).
  So a compound's words are written before its attributes; a value the schema refuses (a bound, a type, a choice) is skipped,
  as is a property whose text a format reads (`contentMediaType`), a list, an object, an empty value and `[a=""]`.
  `:is` and `:where` write the first of their alternatives that writes something; every other word and operator is skipped,
  since nothing can be sure of it (`:not`, `:has`, `:inside`, `:top-level`, `:current-board`, `:contains`, the edge words, `:dangling`, `:as-drawn`,
  `!=`, `^=`, `$=`, `*=`, `~=`, `|=` and orderings); what is skipped never stops the rest of a compound being written.
  A plugin's word is written by its owner (`makes:` on `registrar.queryPseudoClass(…)`, in all four forms, and on the file form of `registrar.queryRelation(…)`;
  none by default, so the word is skipped): a no-text word is given the record and the editor, a text word its text too,
  a relation its argument as `[QueryAnchor]` (`QueryAnchor`: the alternative's canonical `text`, and the `title`,
  `kind` or `id` it names when it names one shape alone), each returning the record changed or nil.
  Types' is `:is-a` (`IsAFit`, `Engines/TypeQueries.swift`; [types](types.md)).
  Nothing is held: no service, no snapshot.

## Testing

- Live values are QueriesTests' `liveTests` on a fixture kind, and groups its `groupingTests`; the flags and the JSON are QueryCommandsTests' `commandTests`.
  One shape by itself is tested by its one user (GitHubTests' `GroupTests` and `ReadTests`).
- Rows at a connection's ends and tests inside lists: QueriesTests' `rowEndTests` (rosters' rows named by a fixture's `queryPartNames`,
  straps wired from row to row: an end at a row names it, a whole shape's, a muster's (no names) and an unnamed row's say none, `row` in the JSON;
  one plugin a kind and its report line; chores' `crew`, a list of `Hand`s read as their name, and a `badge` read as its label:
  a test inside the list an item at a time, `[crew="Ann"]` and `[badge="gold"]` by the member they read as, the canonical form as written;
  a list of text still has no members and an object compared whole is still `not_built`; an ordering on such a list is refused as on any list;
  a member the closed schema doesn't have, `[crew.nam=…]`, `[badge.lable=…]`, is `unknown_attribute` with the nearest and the members
  (`KindSchema.unknownMember`; PathTests' `meta.nope` and `meta.onwer` the same on a struct); an object that names a shape,
  `Properties(readsAs:namedBy:)` (the fixture's `Kind`), reads as that shape's name now: the shapes it names have their names read before the test holds
  (`PathTest.namedShapes`, `Evaluation.attribute`), so a rename changes what `[kindOf="Omega"]` finds and the words answer only where the shape is gone).
  CanvasTests' KindSchemaTests hold the keywords, `readsAs`, `namedBy` and `unknownMember`, and the refusal of a member that isn't a property.
  The kit's `:route`, its row names and its ask facts are EngineeringTests' `agentTests` and CompositionTests' `queryKitBoardTests` (`QueryKitBoard`,
  the fifth file: `canvas` as built, the rows at keys', writes' and calls' ends, `:route` and its `routes`, tests inside its lists,
  and `--ask`'s `<tables>` and `<apis>` in the request) and the cases k01 to k12 of `scripts/query-prompts` (file `kit`, category `engineering`;
  their references offline in 'the cases' test, the live round the owner's).
  What a machine drawn as states says is asked of it with two on it (`QueryKitBoard.machines`, file `machines`, cases w01 to w06).
  What a proposed change marks is asked of the same board with one on it (`QueryKitBoard.proposal`, file `proposal`, cases p01 to p10):
  the prompt says `diff` in a bullet of its own, and the blocks say a row's or a card's after it (`(added)`).
- A stored query's title heads, by identity (`QueryNamed.swift`; the guide's "A stored query names its shapes by id"):
  a query written from words names shapes by their titles (`:is-a("Task")`), and a title is only what a shape is called today,
  so a module that keeps a stored query can remember which shapes the titles named, and judge by those.
  Two functions on the service, synchronous, on the main actor, nothing for a query with no title head.
  **`queries.bindNames(in: text) -> [String: ShapeID]`**: each title head the text holds, mapped to the one shape of the file the engine matches that head to
  now; a head that names none, or several, is left out, and so is a text that doesn't read.
  A title head is a compound's `"Task"` or `kind"Task"` at any depth: in a complex selector's compounds (the container's side too), `:not`, `:is`, `:where`,
  `:inside`, `:has`, the edge words' anchors, and the argument of a plugin's relation (`:is-a("Task")`, `.relation` and `.fileRelation`,
  read as selectors by `SelectorList(argumentOf:)` as `Resolution.contributed` reads it); never a word's text argument (`:drawn-by("Plans")`, `:contains("…")`),
  an attribute's value (`[title="Task"]`) or an edge type.
  Keyed by what the head says: a title by its text, escapes undone (`Task`), a kind and a title by the head as the language prints it (`note"Task"`).
  Matched as the engine matches a title head: the names point's `fold` of the title against each shape's name (`named`, or `derived` on the main actor,
  by the kind's `names`), over the shapes on boards the app can show that aren't kept aside;
  the file's names are read once a call (the shapes whose name is among the heads wanted), which is why it is for a write, never a frame or a commit.
  **`queries.named(text, by: names, as:)`** writes the query by those shapes, canonical as `checkStored` stores it;
  a text that doesn't read comes back as it was.
  `QueryNameForm.ids`: each bound head is `#7C1E…` while its shape is in the file (a kind and a title as the id alone, the language having one head),
  else as written (what is judged: a shape deleted is judged by the title as written, and by id again once it is back); `.titles`:
  each written with its shape's title now (what a person reads: a renamed type shows its new name; a kind and a title keeps the kind), else as written,
  observing nothing (a view that shows it watches the shapes it names itself: Constraints' `observeNames`).
  The tree is rewritten (`TitleHeads`, one walk for both) and printed, so a relation's argument is read and printed as shapes and any other raw argument is left
  as it is.
  A caller that keeps names (Constraints' `Constraint.names`) binds as it writes and judges by `.ids`: [constraints](constraints.md).
  `queries.title(of:)` is what one shape is called as a title head matches it.
  The heads are read by the vocabulary alone (`QueryVocabulary.titleHeads`), so a reader binds them off the main actor too.
- Row `at`, text words, members and absent: QueryLanguageTests' `textArgumentTests` (canonical form a fixed point, the one string, every refusal),
  QueriesTests' `textWordTests` (fixture words `:tagged("x")` over a `QueryFileFact` of `Tags`, and `:marked`: the text reaching prepare, seeds and matches,
  two texts in one query, refusals, the vocabulary, members' order and registry errors and report line, absent once and with `--count`, `at`),
  QueryCommandsTests' `wordAnswerTests` (the JSON of `canvas query`).
- TypesTests' `misfitWordTests` (the word over bonds: a misfit, a type that builds on an end, an open side, each end judged alone,
  a free end and an unadmitted pill giving no verdict, `readsOnlyTheFile`, `bond:misfit:invalid`) and `relationshipAgreementTests` (after every step of the
  typed seeded runs the app's verdict, Validation's kept issues and `:misfit` are one set); QueriesTests' `typeArgumentHintTests`;
  CompositionTests' `QueryFieldsBoard` (two relationship types, four arrows and one misfit,
  held by `queryFieldsBoardTests`) and the cases r01 to r10 of `scripts/query-prompts` (their references offline in 'the cases' test;
  the live round is the owner's: `QUERY_LIVE=1 TEST_FILTER="Query prompt, live" build/debug/CompositionTests/CompositionTests`, the bar 95% after repair,
  85% first try, no category under 90%).
- Readers: QueriesTests' ReaderTests (`readerTests`, fixtures only: a relationship's row, the orders a customer placed, meeting the customer,
  the arrows to it and what they start at; `:scope > chore`, `chore:inside(:scope)` and a fact's word inside it meeting the place and what it holds,
  never a walk; `:edge-to(:scope)`, `:downstream-of(:scope)` and the ends of a connection, a shape with no edges met;
  an edge looked for at the end with fewer to read, and a shape only named not `edged`; a title head and an id head and what each goes by; what is wide,
  and a customer past `QueryBudget.met`; facts marked and moved; a derived name stopping the reader, answered at once and from off the main actor in slices,
  noted once for two calls; refusals; `recheck`, an anchor that moved and a word that judges a carrier by its ends; what a connection is drawn to met with it,
  a shape a word's seeds leave out, a container that is no shape, a container no part of the answer read; two words that took one fact at two times;
  a `prepare` that reads the snapshot; a cancelled task; a reader handed to another thread) and ReaderPropertyTests:
  `readsPropertyTests` (random files of places in places, boards, links of three kinds, proxies that turn a flagged chore away and a lens told what it stands
  for, named and derived names, nicknames no record shows, and words with facts and without, seeded by what a record says,
  and judging a link by its ends' records, each asked random queries (`randomQuery` of StartTests, and the grammar here: attributes, the words of the world,
  titles, ids, the transitive words, `:has`, `:dangling`, `:as-drawn`, and queries that start from `:scope`) of random shapes; then one random edit,
  biased to what the answers met (a kind turned into another, an end freed, a stand-in cited, emptied, admitted or told with no commit among them),
  and the same asked again: an answer that differs, or is a refusal now, must be told of by the sense of the guide's promise,
  `Difference` computed from the two readers alone (an edge by an end whose edges were read, as it reads or, for a query with `:as-drawn`, as it was drawn,
  a place by the container a shape is directly in),
  else the test fails with the seed, the query and the edit; what an answer is not wide of is counted,
  and `recheck` of what changed is held to the answer asked whole), `readsExhaustiveTests` (a small file, every edit of it made in turn: each shape deleted,
  written, renamed, restacked, moved into every container and onto every board, every link retargeted at every shape, a link added between several pairs,
  a stand-in cited, a fact moved, in both edge views, asked every query the named cases are about, among them the words found by names),
  `readerParityTests` (a reader answers what a batch of the same requests does, in the same order).
  To know a test can fail, take a `reading?.note` out of `Evaluation.swift` (the notes are a `Reading` call in each place the engine reads a shape's record,
  edges or place: removing one of those in `adjacent`'s anchors, `held`, `ancestors`, `topLevel`, `reached`,
  `component` or `entry` or a `noteEnds` or a `notePlace`, makes one of these suites fail).
  Benchmarks: `a reader asked one customer at a time` (`Budget.queryReaderScopes`, `queryReaderTakeUpMain`, `queryReaderAskedAgain`).
- Where a compound starts: QueriesTests' StartTests (`startTests`: random files, places in places, boards of pockets, links with a free end, stand-ins,
  asked random compounds with the scope words, `:inside`, `:has`, `>`, a space, three places in a row, `:not`, `:is`, lists with commas, `:top-level`,
  the edge words with types and without, `:between` and the words that follow edges as far as they go, each of many shapes in both edge views in one batch,
  compared with testing every shape one at a time from Topology's edges and containment, with the starts counted; a place that holds most of the file is tested,
  not listed; what a word read for one request is not read for the next of its text).
  A stop and its run again: StopTests (`stopTests`: derived names in several branches, a verdict under `:has` and under `:not`, problems on rows,
  each equal to the answer that never stops, and each thing told asked once; a run wholly on the main actor with no turn of the run loop between its slices;
  a batch whose fifth request stops, with nothing before it done again; a cancellation between two stops; 5,000 derived names and what a stop asks again;
  a request refused after a stop; a word that asks queries of its own as the main actor answers one; the walk of every shape,
  a compound's start and a reach's steps counted once).
  Benchmarks: `a batch of requests, each bound to a shape` (QueryBenchmarks, `Budget.queryScopeBatchOffMain`).
- Words bound per request: QueriesTests' ScopeTests (`scopeBatchTests`: one text asked of every shape of the wires in one batch,
  each request answering what the query with `#id`, `:start-of(#id)` or `:end-of(#id)` written in answers, from one capture and one check a text;
  through the relay's stand-ins in the three edge views; containers on the yard; nothing for a shape with no connection; no walk of every shape;
  `scopeRefusalTests`: an unbound request refused alone, a scope that is gone, kept aside or on a board the app can't show `unknown_id`, `check`,
  `checkStored` and `run` refusing each use unbound and accepting `.scope`; `scopePlanTests`: `usesScope`, `readsEdges`, `editorWords`, the plan's tree,
  the vocabulary unchanged, a plugin word called so refused) and QueryCommandsTests' `canvas query ':scope'`, refused with that message and hint.
- Standing queries: QueriesTests' `standingQueryTests` (StandingQueryTests.swift; read off the debug counters: the first answer, pending until it lands;
  a word that reads the editor and `:scope` refused; a shape flipping in and out, asked alone, no walk; a move asking nothing, the file not taken up;
  two commits under seven plans of anchors, kinds and titles walking no other shape; a fact that moved (`Kin`'s `KinFact`,
  with a revision) asking the whole file, one as it was the shape alone, one that can't say (`VagueKinFact`) the whole file at every commit but a move;
  a renamed anchor title, a rewired link, a stand-in's answer (the relay's lens) and a corral moved out of Pen each asking the whole file for a plan that reads
  it and not for one that doesn't; a chore put in and taken out of corrals under `corral:has(…)` and `chore:inside(:has(chore))` asking the corrals it left and
  joined, agreeing with a query stood afresh, and the whole file for a move to another board; removed shapes leaving at once, an anchor's asking the whole file,
  and undone; `:gated`, whose asks the test holds at a `Gate` (a ticket a capture, held on a semaphore off the main actor): pending while out,
  a commit while the whole file is asked owed until it lands, an older answer dropped when a newer lands first;
  an ask past its deadline (`too_slow`) asked again by the next commit, and a whole file's by a drag; `stop()`, let go of, an editor gone,
  and its queries going; none held, no upkeep), TypesTests' `typeFactRevisionTests` (what moves `graphRevision` and what doesn't;
  a standing `:is-a` asking a retyped note alone and the whole file for a type's own list, and for the list of a shape that is no type but another's list names,
  or its going), MentionsTests' LabelsTests (what moves `labelsRevision`), and BenchmarkTests' standing benchmark (three held on the generated board,
  a commit of three notes' words: `Budget.standingCommitMain` and `standingCommitOffMain`, and in a debug build no whole file asked and no walk).
- Values shapes show: QueriesTests' `shownTests` (`ShownTests.swift`: what reads them and what doesn't, rows, names, the wait, what a standing query asks again,
  by the debug counters, and over seeds, that it finds what a query asked afresh does); ReferencesTests' `answerTests` a pill that goes by one.
- Reaches: QueriesTests' ReachTests (`reachTests`, over chores joined by wires and the relay's stand-ins: a chain; a diamond's ways and summed shares;
  a fan-out's split shares; a cycle back to the start; an arrow within a hop; an arrow back; travelled and spared connections, none both;
  a pill gone into at its original's hop and share, a pill that only stands elsewhere, a lens's answer, a pill the reach leaves on the near side;
  a transitive relation evaluated once, counted by `reachSteps`, and the direct one walked;
  `:downstream-of` and `:upstream-of` matching what a reach meets but for the start, on five graphs from every shape; a pill hovered,
  its own arrows' far ends at hop 1 and the walk on from them; a pill into a connection that leads to several shapes at the strongest by the request's
  `strength`, else the nearest, and a connection with several spared runs spared once; one capture and one check a text for a batch; a refusal one request's;
  cancelled and too slow mid-walk, each leaving no snapshot held; no main-actor slice); `rowReachTests` (`RowReachTests.swift`, "A reach, row to row": dockets,
  whose rows stand alone, rosters, whose rows are read with them, and chores, joined by straps bound at rows):
  from a row its own chain and what leaves the shape as a whole, from a shape every row's; a key followed from its table and from one come to along another,
  and not from one come to any other way, one found both ways stepped from again at its shortest hop; upstream the mirror; the rows come in at,
  and the connections travelled and spared; a pill for a row; one step of it (`steppingFrom`); the words at a row;
  and random files asked of every place both ways against a walk written out the long way (`LongWay`).
- For queries, QueryLanguageTests use fixture words only (card, box, disc; rank, status, due; wire, hot-wire, pipe; the unknown words glows and stacked):
  trees and spans, the canonical form (a fixed point), every refusal (reason, message, hint, offset, length, line, column), the limits at their edges,
  the words and the inventions, and seeded fuzz (generated trees round-trip; random edits never crash, reprint as their canonical form,
  keep every span inside the text).
  QueriesTests use fixtures only (PathTests: chores that hold `facts`, an object of any JSON, an added property (its lists,
  dates and `factsCheckPlugin`'s path check among them), and `meta`; FileRelationTests: `:descends-from(S)` and `:sprung-from(S)` over `Lines`,
  a service's parents as a `QueryFileFact`): CanvasTesting's `Chore` (`ChoresPlugin`: kind `chore`, labelled "Task", every schema type, and the added `Flagged`,
  key `flag`), pockets, tiles and links graded as wires, a `caption` names point, board names, the words `:starred` (seeded), `:heavy` (off the main actor,
  counted by `Tally`), `:audited` (on it, `MainCalls`) and `:wired-to(S)`, and a `text/x-shout` format (`queryPlugins`; `shelf()`, `hiddenShelf()`, `yard()`,
  CanvasTesting's corrals captioned on boards and pockets, containers nested two boards down, `choresHarness`, `storyHarness` with `citesPlugin`,
  `pickedPlugin` and `faultyPlugin`, `wiresHarness`, `danglingHarness`); `answer`, `matched`,
  `refusedAnswer` and `expectMatches` run a query through `awaitResult`, which turns the main run loop for its slices,
  and `plan(_:on:)` reads a plan (`description`).
  What runs where is held by `QueryState`'s debug counters (`liveSnapshots`, `captures`, `checks`, `mainSlices`, `recordsEncoded`, `derivedTitlesAsked`,
  `verdictsAsked`, `universeWalks`, `seededFromAnchors`) and `threadsPlugin` (names, a text format's `read` and a word's `matches`, each off the main thread);
  `SlowWord`, with `burn(_:)`, makes a record cost what a test says: a slice's bound and its costliest record, one slice queued at a time,
  a run-loop `Timer` firing between slices (the run loop's sources run between them, not only queue order), cancellation mid-slice,
  the deadline reached with `h.wait(8_000)` inside a slice on the `ManualScheduler`, queries at once (a quick query, and a batch,
  taking up the file and answering while a slow one is mid-slices, each over a snapshot of its own; a cancelled one, or one out of time, stopping alone),
  and a closed file (an editor held only in a box a word empties); a word whose `prepare` commits lands a commit in the turn the query takes up the file
  (attributes the capture's, a derived name the live record's).
  The owners' query tests use fixtures only: TitleQueriesTests title CanvasTesting's kinds as TitleNamesTests do; BoardQueriesTests a `drawer`,
  which opens its board, and a `crate`, which doesn't (and titled corrals between them, `cellarHarness()`, named in `inside` where the path names none);
  MentionQueriesTests a `scribble` of mention text and a `strand` edge type the words ignore;
  ValidationQueriesTests card and tag rules that count their runs (never Validation made to read a board); SelectionQueriesTests a `:shifting` word;
  BoardQueriesTests and MentionQueriesTests name shapes with a names contribution of their own over `TitleProperty`.
  Stand-ins, batches, reads and settling are fixtures too (QueriesTests' StandIns.swift: a `Proxy` standing for the shapes its record cites,
  a `Lens` for what was provided with `topology.provide`, `relay()`, wires into them, and `fileReadsPlugin`: a `reads: .file` word, `:linked`, and text format,
  hushes): `edgeViewTests`, `asDrawnTests` (`:as-drawn` in the three views, each as its words with nothing round them in the literal one;
  beside and round other words; in a batch, each request after it in its own view, and across a stop for the main actor; an edge to `*` walking no shape;
  a reach whose step tells the stand-ins that lead to a shape from those that don't; a reader told of a wire moved from a stand-in to what it stands for,
  and a standing query asked again by it, where no resolved edge changed, and by a record written at the drawn end of a link a word judges;
  an anchor inside it that the first answer never came to), `connectionViaTests`, `matchesBatchTests`, `checkNamesTests`, `readsTests` (and a fact of the file:
  `glossaryPlugin`'s `GlossaryFact`, a service's value read by a file format) and `settleTests` (a `Working` source of busy work on `topology.keepsSettling`,
  the `ManualScheduler` ending the wait, and the deadline counting it: 2 s of waiting then an evaluation that runs to 8 s in all is refused `too_slow`,
  a millisecond short answers; a source of no edges holding up only a query with a word that waits, `:checked`; the deadline following the file,
  8 s to 10,000 shapes and 50 µs a shape past that, a request's cap on the total, and a query whose slices are answered going on for 30 s while one slice that
  goes 8 s unanswered is refused, `SlowWord`'s cost making each record a slice of its own; QueryCommandsTests' CommandTests the same for `canvas query`,
  refused at 8 s over a file of 20,000 shapes that the engine alone gives 8.5); QueryCommandsTests' StandInTests write `via` and `more` and wait;
  CompositionTests' QueryShippedTests pin what each shipped word reads, and MentionQueriesTests that mention text reads only the file and answers as it did.
  QueryTranslationTests hold the translator (`editor.queryTranslator`) on fixture chores and a `ScriptedLanguageModel` without the command line (and `/query`,
  `querySlashTests`: offered where it is, as `--ask` asks with nothing selected and narrowing on a selection, No matches, the model's failures,
  what's found on another board shown and selected there, one step back, a pill quoted, an editor left to go while a question is out):
  how an answer is read (`AskAnswer.parse`), what it answers and asked, each failure's `reason` and `message`, no model or no queries,
  and the deadline in a model call; and `translate` (TranslateTests, over captioned chores, a `:picked` selection word and a scripted model):
  the canonical query returned and nothing run, a wrong title and a word that reads the editor each repaired once and refused twice an unusable answer,
  the 40 s mark, the 55 s deadline, a cancelled task, the stored request (`.stored()`: no selection, no word that reads the editor, the rule line; bound,
  the bound line and the `:scope` words) against the `.person` one, and each failure as `ask`'s.
  QueryPromptTests hold the shipped rule line and the filtered vocabulary for `.stored()`, and the bound words for a bound one.
  QueryCommandsTests run the commands as the server does (`start`, `finish`, `run`, `answered`, `refused`) over chores, pockets and links (and corrals,
  for `holdsShapes` and `inside`), captions naming them, "Untitled Pocket" boards and a `Desk` (`:picked`, the selection word; `:slow`,
  asked on the main actor), with a `ScriptedLanguageModel` (`queue`, `holdsAnswers`, `requests`),
  the deadline and the repair mark reached with `h.wait(…)` on the `ManualScheduler` (from inside `:slow`, or `onPicked` for the request's assembly),
  and `QueryOutput.lastBuiltOnMainThread` (debug builds) says where an answer was built.
  CompositionTests hold the shipped pieces on the story file, `QueryStory` (the design's "Roadmap": ids `00000000-0000-4000-8000-0000000000NN` by letter,
  `ids("C, Y")`, `fileOrder`, `file(in:)`, `harness(pasteboard:model:)`, `document(windowed:)`; never mend V's JSON, `{"type": "object" "title": "Invoice"}`:
  a card's reading as an object is kept by id for the whole process, so V would be titled in every story after; mend a copy): "Query story";
  QueryShippedTests (`StoryQuery.table`, the design's table of every construct, row for row: shapes in file order, count, canonical form, reasons);
  QueryCommandLineTests (`canvas` as built against `CommandServer` on the story in a `BoardDocument`: `configureQueryBoards(pasteboard:model:)`,
  `startQueryServer(for:)`, which holds the board weakly so a closed file's editor can be seen to go, and `RunningCanvas`, a `canvas` left running,
  a held `--ask`, while the test does something else); BoardsTests' `:current-board` across a switch;
  QueryPromptTests (the prompt and the rule line in this executable as their files are written, `ShippedText`;
  each of `runnableExamples` (the tests' own `QueryPrompt`, `Tests/CompositionTests/QueryPrompt.swift`) answered on the story,
  each of `illustrativeExamples` refused there with its reason, every query after "→" listed, nothing query-shaped left out of the lists,
  every `:word` the language's, a shipped plugin's or one the prompt says not to invent, the kinds, edge types and words it assumes the shipped vocabulary's,
  and `canvas query-guide` the prompt itself:
  a prompt change lists each new query-like example in one of the two lists: the prompt teaches `<fields>`,
  a field written `[fieldValues.key]` by the key `<fields>` spells (a quoted date, a group's or list's members a dot each, a list searched),
  `:incomplete` against `:invalid`, UNANSWERABLE for a field neither block has, and the story's Person (a required name), Employee card (started,
  teams) and Ann (their values) are what its field examples run on); "Query eval board" (`QueryEvalBoard`, 59 shapes on six boards);
  "Query fields board" (`QueryFieldsBoard`, the third file, nine cases `f01` to `f09`: two types and six notes by `is` and `fieldValues` on their records,
  a customer's name as text, one note incomplete, one wrong, and a mention beside them); "Query school board" (`QuerySchoolBoard`, the fourth file,
  nineteen cases `c01` to `c19`: Teacher, Student and Pet, Teaches and Has pet, a question across both relationships to a field at the far end (`c01`,
  the owner's "all teachers who have students who have a blue pet beta fish"), and a subboard of plain notes and arrows about animals no Pet's species names
  (`c14`, `c15`, `c19`: answered from words and arrows, never a type's field); `/query` in a case's selection column asks it as the bar's `/query` does
  (`askAsSlash`: from the case's board and selection, scored by what it leaves selected, "No matches" none: `c16`, narrowing three students;
  `c18` and `c19` with nothing selected)); and "Query prompt, live" (each case's reference query, offline; with `QUERY_LIVE=1`, the model itself:
  `QUERY_LIVE=1 TEST_FILTER="Query prompt, live" build/debug/CompositionTests/CompositionTests`, with `QUERY_RUNS`, `QUERY_MODEL`, `QUERY_EFFORT`,
  `QUERY_CASES`, `QUERY_JOBS` and `QUERY_EVAL_OUT=<round>`; a run the API fails asked again up to 4 times, a timeout not; `scripts/query-prompts/README.md`).
  BenchmarkTests' Query benchmarks: `cpu {}` sums a command's main-actor jobs without polling the run loop,
  and `FrameDriver` times each frame from the first fire of a strict main-queue dispatch timer it answers.
  The owners' readers are held where they live: CanvasTests' KindSchemaTests (every CanvasTesting kind's compact types and the properties that hold a place,
  with `Gauge` and the `Latch` added property, each refusal and hand-written `$ref`s, read on a detached task; draw's words stay AutomationTests',
  SkillTests' and CommandLineTests'), MentionsTests' LabelsTests, ValidationTests' CachedResultTests (counting rule runs,
  with a service that hears of each commit before the engine and asks it as it does, which has the engine hear the commit first),
  LanguageModelsTests' UnwrapTests and the request body's `model` and `effort`, and BoardsTests' "A board's placeholder".
- NamedTests (QueriesTests, `namedTests`, fixtures only, the shelf's titles): the binding at every depth listed above (a head alone, a kind and a title, `:not`,
  `:is` as a list, `:where`, `:inside`, `:has`, a space and `>`, an edge word's anchors but not its edge types,
  an edge relation's and a file relation's argument, nested), none for a word's text, `:contains` or an attribute's value,
  none for a title that names none or several (a kind makes one), a title folded as the engine folds it, a title the names point derives,
  no read of the file for a text with no head, both forms (every head by id, canonical; a head the binding lacks as written;
  a bound shape deleted written as the query had it, and by id again once undone; the title now after a rename and an untitled shape as written; escapes),
  a shape the engine can't see (another board the app can't show, kept aside) not written by id, and a text that doesn't read as it was.
- FitTests (QueriesTests, `fitTests`, fixtures only: chores and tiles, a word of each form with a `makes:`, the flag a chore holds,
  `facts` an object of any JSON): every operation written or skipped (a property of each schema sort, a refused value, text a format reads,
  a path making and keeping members and blocked, `:is` and a list's first writable alternative, only the subject, every skipped word and operator),
  each head (a closed kind skipped to the next alternative, an open one turning the shape: its id, container,
  the added values both kinds hold and its place kept, a title or an id never), an attribute owner's member writer (what it is handed, nothing without one),
  dates in the minute and offset forms, a word's `makes:` in each form and the anchors a relation's writer is given, a text that doesn't read,
  and that no snapshot is taken.
  TypeQueriesTests' `isAFitTests` (`:is-a`'s writer over the memos: by title, kind and title and id; at the end of a list;
  nothing for a shape already of it however far, a kind with no `is`, a shape that is no type, a gone type, the shape itself or a cycle,
  and a title two types share; the first of a choice that names a type).
