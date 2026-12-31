# Language rules

Rules in English on types: where a type keeps them (`$rules`, a directive Types holds aside), the shapes that are checked (`ignoredRules`,
the property a kind opts into), what a rule sees of a shape (`RuleContext`), the words it is asked in (`Shipped/rule-prompt.txt`), a rule with a formula,
worked out and never asked, written by hand, by an agent or by the model from its sentence, the checks (`RuleChecks`) and their warnings,
the one writer of rules and ignores (`RuleWriter`), the panel (a type's Rules tab, a checked shape's Rules section in the Issues tab,
the light) and the menus that do what its buttons do, and the prototype's evaluations.

Related: [decision models](decision-models.md), [types](types.md), [validation](validation.md), [queries](queries.md), [topology](topology.md),
[command line](command-line.md), [detail panel](detail-panel.md), [context menus](context-menus.md),
[keyboard navigation](keyboard-navigation.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Language rules](../plugin-system.md#language-rules).
The design, with its frames: the doc "Language rules" (its Plan tab).

## Architecture

- LanguageRules (platform, a trait: on Adornments (its chip), Canvas, CanvasRPC, ContextMenus, DecisionModels, DetailPanel, Draw, Formulas, FormulaWords,
  Mentions, Palette, Queries, QueryLanguage, QueryTranslation, Selection, TextEditing, Titles, Topology, Types and Validation) knows no kind.
  `LanguageRulesPlugin` declares `ignoredRules` (`IgnoredRulesProperty`, `[String]`, the sentences a shape ignores, `unlisted()`: no language lists it;
  `Fixtures/added/ignoredRules.v0.json`), holds `$rules` in a type's schema (`registrar.typeDirective("rules")`, [types](types.md)),
  makes the checks (`RuleChecks`, `editor.ruleChecks`) and the writer (`RuleWriter`, `editor.ruleWriter`); `RuleValidationPlugin`,
  a plugin value of its own after it, is their warnings (a Validation rule on every shape holding `ignoredRules`), so a list without Validation leaves them out;
  `RuleDetailsPlugin` (id `rule-details`), another after the panel and the menus, is the panel, the light and the menus (below),
  so a list without them leaves those out.
  A kind opts in with `checkedByRules()`: StickyNotes' note, Arrows' arrow, Frames' frame and Subboards' subboard call it,
  so every list with one of them lists `LanguageRulesPlugin()` (the registry refuses an opt-in to an undeclared property).
- **Where a rule is kept.**
  `"$rules": {"const": [{"says": "…", "find": [{"phrase": "…", "query": "…"}]}]}` in the root's `properties` of a type's schema, beside `$color`.
  Types holds it aside as it holds `$color` and `$autofill`: the sync is never sent it, a schema written whole (draw's `schema:`, the model's answer,
  words that are JSON) keeps it unless it says it, and a change to it alone is no change to the type's fields (`HeldDirectives`, `registry.heldDirectives`).
  `RuleBook.rules(inSchema:)` reads a type's rules (a rule with no words, and anything that isn't a list of them, none; a chip with no phrase none,
  one with no query, or an empty one, words not interpreted yet: `RuleChip.query` nil), `member(_:)` writes them (a chip's query only when it has one),
  `rules(of:in:)` a type's by id, `chain(for:in:)` a shape's: every rule of every type along `TypeIndex.lineage(of:)` (C3,
  a later type in its list the more specific) reversed, so the most general type's first, each type's in the order written (a type is checked by none),
  and `noun(for:in:)` the most general type's name as a noun (`noun(of:)`: Types' `TypeNoun.of(_:)`,
  moved there so Types' constraints can head their section the same way: its first letter lower-case unless the name reads as an acronym, "PR",
  or is written so, "iPhone").
  A type's constraints (`$constraints`, [types](types.md)) are held aside beside `$rules` and come after the rules in the Rules tab ("Inside each sprint" after
  "Each sprint").
- **A rule with a formula** (`RuleFormulas.swift`; `RuleFormulasPlugin`, id `rule-formulas`, a plugin value of its own after the rules,
  Formulas and the draw engine, so a list without Formulas leaves it out and checks nothing by one) is worked out and no model judges it:
  `{"says": "At least 25 years old.", "formula": "year(today) - year >= 25", "names": {…}, "draft": "…"}`, the formula saying when the rule holds.
  `says` may be missing: the rule is then called by its formula (`Rule.key` is what it goes by everywhere a rule is told from another, a walk, an ignore,
  a count; `editor.ruleWords(_:of:)` what a person reads, `= ` and the formula as its names are called now).
  Two rules of one type that go by the same words are one, the first (`RuleBook.distinct`, as rules are read and written).
  `draft` is a formula left half written, beside the last that read: with words and no formula the rule is the model's still,
  with neither it checks nothing (`Rule.isJudged`).
  **The engine keeps it** as any answer of a giver's ([formulas](formulas.md)): `registrar.formulaChecks` gives the rules of every type on a shape's chain as
  `FormulaNames.Check`s in slots `$rule:` and the rule's key, so it follows the board and is worked out where nothing lands later;
  `RuleChecks.answer(of:on:)` reads it as it is asked and no verdict is kept of it.
  No flags the shape with the rule's words, a blank nothing; anything else is the rule's slip, "A rule is yes or no." (`RulesStyle.yesOrNo`),
  told on the type by FormulaFaces' rule as a field's is, its shapes' standing "waits for Vintage".
  `RuleFormulas` tells the engine as a type's formulas change, or the words they are kept under (`namesDidChange`),
  binds a formula to the shapes it names as the step that wrote it ends, whoever wrote it (`finishing`;
  tried again at each step's end while something is wrong), and tells `RuleChecks` what the answers moved (`answersMoved`).
  **Everything that reads a verdict reads both kinds alike** (`flaggingRules(of:)`: those worked out first, in the chain's order, then the model's): warnings,
  counts, Ignore, the walk, rings, `:warned`.
  **What is asked of the model** leaves them out and is told what they came to (`rules worked out already, true where it meets them`) and the answers among the
  shape's `values`; a pass waits while formulas are being worked out, and a shape whose rules all have formulas is never asked: no key, no network.
  `shown(of:)` is what each formula read on a shape (the engine's workings, asked once and let go when a commit changes more than where shapes are,
  and when an answer moves that is the shape's or one of what it read), a group for each under the rule's words.
- **The words** (`RulePrompts`, from `Shipped/rule-prompt.txt`, the product's, in sections after `## <name>` lines: `preface`, `rule`, `together` and `each`,
  each question's text then `true:`, `false:` and `flags when:`): `request(state:rules:noun:)` is the preface naming the noun and the rules' lines,
  most general first, each `(on <type>)`, then the question for the rules read together (`all`: "Read together, does this car meet them?",
  "It meets them" or "It breaks one", a no flags) and one for each rule (`r0`, `r1`…: "Read with the others, does this car fail rule 1?", a yes flags);
  `flagging(_:yes:)` turns an answer into how likely it flags.
  The words are the prototype's composed, "should hold" wording word for word (round 1 found rules that qualify others need both).
  `LanguageRulesPlugin()` reads them through the core's `ShippedText`: an executable that isn't the product has none,
  and asks nothing (a test of notes lists the plugin for the property); a test that checks passes its own (`init(prompts:)`).
- **Chips** (`RuleChips`, `editor.ruleChips`, a service of `LanguageRulesPlugin`'s): a chip is a phrase of a rule's sentence with a stored query bound to the
  shape checked (`:scope`, `:scope-start`, `:scope-end`, Queries' words: [queries](queries.md));
  where it is in the sentence is found from the text (`Rule.chipRanges`: each phrase after the one before, else from the start, as words of its own,
  `Rule.range(of:in:from:)`, never inside a longer word; a chip whose phrase isn't there has none),
  `Rule.saying(_:)` keeps the chips whose phrase is still in new words, and `Rule.bracketed` is the sentence with each phrase in brackets, as a request says it.
  A chip is made in a rule's box with `@` (below): a shape picked is a chip of its name whose query is its title in quotes where no other shape has that title,
  else its id (`#…`), and nothing is asked; words taken that `checkStored(_:binding: .scope)` reads are that query, canonical, no model asked;
  any other words go to the model at once through the lifecycle every host of words shares (`editor.interpretations`, [language models](language-models.md)),
  `RuleChips` its host: the words keyed `InterpretationKey(shape: type, slot: "rule chip: " + phrase)`, asked as `.stored(binding:sentence:)` (`StoredBinding`:
  the type's name, "notes" or "arrows", arrows for a relationship type, whose shapes have ends; the sentence `bracketed`),
  `isEditing` while a box of the type holds a draft with those words (so an answer is a draft),
  `land` writing the query into the stored chip that still has those words and no query, one step, "Interpret" (`RuleWriter.setQuery(_:ofChip:in:of:step:)`),
  a commit that takes the chip away letting the words go.
  While a box is typed into its rule is a draft (`rule(in:stored:)`, `typed(_:in:stored:)`), and `commit(_:)` writes it as the type's rule (emptied, it goes),
  its chips' answers that came while it was typed with it, in the same step, "Change Rules", and what's still asked lands later.
  What a chip finds for the line under its rule (`preview(of:type:)`, a `QueryPreview.Content`): its query (the draft's while typed),
  the words' state (`InterpretationStatus`), and, for a query that uses the scope words, the sample,
  the type's shapes in file order one at a time (`step(_:by:)`, round the ends; an arrow named by its ends, "Lloyd Smucker → Limit, Save, Grow Act"),
  then what it found for it by name (one request, `QueryMatchRequest(query, scope: sample)`, kept until a commit that writes anything),
  each container followed by what it holds ("13 inside"), at most `RulesStyle.foundRows` (4) rows and how many more;
  `write(_:forChip:of:type:)` writes a query typed by hand if the engine reads it bound, else gives back its refusal;
  `editWords` puts the keyboard in the rule's box on the phrase.
- **What a rule sees** (`RuleContext.build(for:in:finds:)`, off the main actor, over a `RuleWorld` one turn takes:
  Topology's snapshot through every stand-in (`.resolved`), the types' `TypeGraph`, Mentions' labels (words read as plain text with live names),
  each kind's reading (`RuleKindReading`: its label lower-case as the noun, "type" for a shape that holds a schema, and its mention-text property,
  by the kind's schema's `contentMediaType`) and the day): the prototype's state under its labels (`today`; `shape`, in full: kind, title, `is`, words, values;
  `its types`, most specific first, each with its words and what it builds on; `in`, the board's top level or the container and its path;
  for an arrow `starts at`, `ends at` in full and `beside it at its start (other <types> arrows at <title>)` and at its end; else `along its edges`,
  each arrow's far end by name and its values; those arrows by their far end's title and then their id,
  never the order Topology filed them in (a commit's in any order, an edited arrow last, a file opened again in its boards' order: `Reader.ordered`),
  so a shape's state is the same in every session and a file opened again asks nothing it asked today; `inside it`, for a shape that holds any: each in full,
  lines left out, its container asked again as one is put in, taken out or changed; `beside it, in the same place`,
  the container's other shapes but lines (a kind drawn as one, `StrokedShape`: `RuleKindReading.isLine`), by name; and for each chip with a query,
  `found by "<phrase>"`, what it found with the shape bound, in full, each container followed by what it holds, past the budget `{"and": "N more"}`,
  the prototype's form, and a Shown group of the same label: a chip refused, or with no query, says nothing),
  a group past `RuleContext.budget` (40) counted by type.
  Its footprint is every shape it read, and its place the container whose shapes it lists.
- **The checks** (`RuleChecks`, an `EditorService`): a shape is checked when its kind holds `ignoredRules`, it is of a type, it is no type,
  and its chain has rules.
  Every commit is heard once services have it (`documentDidSettle`): a shape a commit wrote (`added`, `removed`, `changed` but `moved`, `elsewhere`),
  the shapes whose states read one (the footprint index: every shape a state names, the types it names and the shapes its words mention among them,
  so a rename asks again), a type's instances when it changed (its rules, its words, what it builds on: `TypeIndex.allInstances(of:)`),
  a shape moved or written into or out of a container and the shapes that listed it or now would beside them (each check's place, the container it lists,
  kept as `readPlaces` until its answer lands), those beside a shape put down, and those whose edges changed (`topology.follow`; a stand-in's answer,
  which comes with no commit, the next turn) are marked; a commit that only moved shapes where they were marks none.
  The day turning over (`NSCalendarDayChanged`, a state says the day) marks every shape.
  What a chip finds may change with any write, however far away, so a commit that wrote anything (not one that only moved shapes) while a type's rules have a
  chip with a query (`typesWithChips`) has the next pass ask the chips of every other checked shape whose rules have one in the same batch,
  and check again only those whose finds changed (`chipFinds`, what each shape's last state was built with), so an unrelated write asks the model nothing;
  a change to the edges with no commit (a stand-in's answer) does the same.
  Two rules' chips of one phrase are both asked, their finds one.
  The file is quiet `RuleChecks.quiet` (3 s) after the last mark, or editing ends (`editingDidEnd`, the next turn),
  or an agent wrote the commit (`ChangeSet.byAgent`, `canvas draw`'s: the next turn, as it may ask straight after and no one is typing),
  and a pass asks every chip of the marked shapes in one batch (`queries.matches`, each request bound to its shape, at most the budget),
  then builds the marked shapes' contexts off the main actor from one snapshot, the board shown first, a shape being edited waiting for its editing to end,
  and asks through `editor.decisions` (which answers what it asked today from memory, [decision models](decision-models.md)),
  at most `RuleChecks.inFlight` (8) at once.
  An answer to an older check is dropped (each shape's generation).
  As the file opens (the next turn) and when another is put in its place, every shape a rule may check is marked,
  so a file reopened asks nothing it asked today, and a picture (Quick Look's) is gone before the wait is out: it asks nothing.
- **A shape's state for any question**: `states(of:)` builds what a rule sees of each of some shapes (its free context:
  no chip's finds) from one snapshot off the main actor, the state `canvas decide` asks its question with ([command line](command-line.md)).
- **Where a check stands** (`check(of:)`, a `RuleCheck`: `.checking(last)`, `.checked(RuleVerdict)`, `.failed(error, last)`; `allChecks`):
  a `RuleVerdict` is the rules asked, how likely the rules read together flag the shape (`together`), each rule's (`each`),
  the model that answered and what it was sent (`sent`: the state and the questions).
  While a shape is checked again its last answer counts.
  A failure for want of a key fails every call waiting, none is made, and the key saved (`.decisionModelKeyDidChange`) asks again;
  `retry()` asks again what failed.
  `isBusy` while a pass is coming with shapes marked, contexts are built or calls are out; Topology settles while it is,
  though no edge does (`keepsSettling(edges: false)`), and the checks tell it when they're done (`settleSourceChanged`),
  so a query that holds a word that waits for answers (Validation's three) waits for them, and one that reads only edges doesn't ([topology](topology.md),
  [queries](queries.md)).
  An editor let go cancels its calls (`isolated deinit`).
- **A chip that can't be read** warns on its type: `RuleValidationPlugin`'s rule on every shape holding `schema` (`unreadableChips(in:queries:)`:
  each chip whose query `checkStored(_:binding: .scope)` refuses, "“the member's district” can’t be read: " and the engine's words,
  its `path` `/properties/$rules/const/<r>/find/<c>/query` on `schema`; checked again whenever a commit writes a type or deletes anything, `affected`,
  since what the engine reads, a relationship type's edge type among it, is the file's), which reads the committed engine through
  `ValidationContext.committedService(_:)`, so `canvas draw` reports it on the type's line when it writes such a schema ([validation](validation.md),
  [command line](command-line.md)).
- **The warnings** (`issues(of:)`, `RuleValidationPlugin`'s rule, `ignoringMoves`): nothing unless the rules read together flag the shape
  (`cutoffs.verdict(together) == .yes`, the model's cutoffs); then a `.warning` for each rule whose own answer flags it, highest first,
  less those the shape ignores (by sentence: an ignore lapses when its sentence changes); where none flags alone, the rule answered highest that isn't ignored,
  unless an ignored one flags (that was the one) (`flaggingRules(of:in:)`, the one function the warnings and the counts read).
  Each warning carries an `IssueSource(plugin: RuleValidationPlugin.id, key:)` made from its `RuleKey` (`RuleKey.source`, the type's id and the sentence,
  the key `refreshFlags` files by), and `RuleKey(source:)` leads back, nil for another plugin's or a key no rule made,
  so `flagged(by:)` is asked by a warning's source; a reworded rule is a new key; the unreadable-chip warnings carry none.
  The warning is the rule's sentence word for word, with two actions (`IssueAction`, [validation](validation.md)): Ignore (`ruleWriter.ignore`,
  with the `.ignore` role) and Show Rule (`editor.showRule`: the type selected on its board, one step back, the next turn, and its Rules tab chosen);
  Validation adds a third button after them on the warning's line, "9 of 63" (the shape's place among the shapes the rule flags,
  a click beginning the rule's walk at this shape: the scope's `candidates` make it a line that has one; [validation](validation.md)).
  As answers land the checks ask Validation to check the shape again (`recheck`): an orange ring, the Issues line, the table of contents' dot,
  `:warned` and its row's `problems` (`class` `warning`), with nothing of their own.
- **What the panel reads** (`RuleChecks` is `@Observable`, its state `@ObservationIgnored`, observed by key as `TypeSync` is): `check(of:)`,
  `isChecking(_:)` (marked or asked again: the panel's "checking") and `hasCheck(_:)` (O(1), a check or a first mark: the Issues section's `shownWhile`,
  so the section comes with no commit) are observed by the shape (`\.[observed: id]`, told as its check is set, `setCheck`, and as it's marked);
  `flagged(by: RuleKey)` (a rule by its type and sentence: the shapes whose warnings are for it,
  kept by `refreshFlags` as a check lands or goes and as a commit names a checked shape, what it ignores perhaps changed) and `failure` (the want of a key
  first, else the first failure) are observed by one count (`flagsCount`).
  `verdicts(of:)` is each rule of the shape's chain now (`RuleStanding`, `RuleState`): checking while it's marked or asked again,
  and for a rule its last answer didn't ask; else ignored, flags (a warning's), holds (its own answer's no, or its yes while the rules read together hold:
  qualified by another), unsure (its answer between the cutoffs).
  `sent(for:)` is the last answer's state and its groups (`RuleShownGroup`: a label of the state, the shapes in it by id,
  every one though the model was told how many past forty, and what is no shape, "the board's top level"; `RuleContext` makes them beside the state).
  `rules(ofType:)` and `currentChain(for:)` are what the tab and the menus read.
- **A rule's walk** (`RuleWalk.swift`; Validation owns walking issues, so a rule gets no walker of its own: [validation](validation.md),
  the guide's [Walking issues](../plugin-system.md#walking-issues-validations-issue-walk)).
  `RuleValidationPlugin` gives Validation's `IssueScopes` point the scope of a rule's warnings for its own sources (`registrar.issueScopes`,
  found by `registry.issueScope(for: key.source, in: editor)`; nil for a source that is no rule's, a sentence the type no longer holds, or another plugin's):
  `includes` the warnings of the rule's key, `candidates` the shapes `flagged(by:)` the key (so the walk is read at once, nothing asked of the query engine),
  and a label of "Rule n" (n the rule's place among the type's own rules, `RulesStyle.rule`) with the type as `owner` and its chip (`IssueScopeChip`:
  the type's name and the swatch of Types' `look(of:)`, the color its pill and chips are drawn in, none in a list without Types),
  which the band draws beside "Rule n", spoken "Rule n of <type's name>" (`RulesStyle.ruleOf`).
  The walk's stops are the shapes whose warning shows, in board order; a shape the rules are unsure of has no warning, so is never one.
  A rule is named by its type and sentence, and a reworded sentence is another key (the warnings and `flagged(by:)` carry it),
  so the scope follows the rule (`RuleFollow`, `isChanged`): the sentence wherever the type moved it (the label's number follows), else,
  when the type has as many rules as it did, the one now at the old rule's place; the walk is made again from the new words with its place kept on its shape,
  and the stops come back as the model answers (an undo of the reword follows it back).
  A rule deleted (or its type) has no label, which ends the walk.
  Ignore on a stop is the warning's Ignore (`.ignore` role): `ruleWriter.ignore`, one step, "Ignore Rule", the row reading ignored.
  The scope says why a row's warning is gone (`isSetAside`: the rule's sentence is in the shape's `IgnoredRulesProperty`),
  so the row reads ignored however the ignore was written (the walk's, the line's, Ignore Rule ▸, a redo), in an All Issues walk as in the rule's,
  and a fix reads holds.
  The scope's `id` is the type and the sentence as the walk began.
- **The list in a rule's walk** (Go › Issue List, ⌃⌘', Validation's: [validation](validation.md); LanguageRules draws none of it).
  A rule's count, "9 of 63" and Walk Flagged ▸ begin the walk and ⌃⌘' (or the band's count) opens its list over the current stop's Issues tab,
  so a rule's whole set and what the model was shown are one screen: the rows are the rule's flagged shapes by board,
  each ending in its first value from Types (`IssueRowValuesPlugin`, [types](types.md): a listing's make, "Toyota"),
  the heads the boards' names with their open stops, an ignored row dimmed and reading "ignored" and one a fix made hold reading "holds".
  The evidence under the list is the stop's Issues tab as its panel draws it, through the panel's `DetailTabView`: the warning line (Ignore, Show Rule;
  the current stop's line says no place, the band does) and LanguageRules' own sections in the tab, Rules (each rule read together,
  its state) and Shown (the shapes the model was shown), following each step; Ignore there is the walk's, one step, the list staying.
  Return closes the list on the stop with the band staying, ⌃⌘' and the count toggle it, and with no walk running ⌃⌘' begins All Issues with the list open.
- **The writer** (`RuleWriter`, the one way a type's rules and a shape's ignores change): `setRules(_:of:)` writes the member through Types'
  `HeldDirective(name:)` (`text(_:setting:)`: the `const` replaced or the member put first, none taking it away, the rest of the JSON as typed;
  `RuleBook.literal(_:)` writes the list a person would type, a rule a line of JSON), one step "Change Rules"; `ignore(_:on:)` and `stopIgnoring(_:on:)`,
  "Ignore Rule" and "Stop Ignoring Rule" (the property off with the last; a type ignores none, being checked by none);
  each false and no step for what changes nothing, and a shape that can't change refused before any transaction (`refuseChanges`: it shakes).
- **The panel** (`RulesPanel.swift`, `RuleBoxes.swift`).
  A type's Rules tab (`RulesTab`, declared in Validation, [validation](validation.md), `.before(StyleTab.self)`, so after Schema;
  LanguageRules' section `rules` on every shape holding `schema`, shown while it holds one; the section has no title of its own, since a section's is fixed,
  so `TypeRulesView` heads itself in the look of a section's title (DetailPanel's `DetailSectionTitle`,
  which Constraints' section uses too) with the type's noun, "Each sprint", `RulesStyle.each(RuleBook.noun(of:))`, and no heading for an unnamed type,
  `RulesStyle.heading(of:in:)`, which a test holds since the panel's accessibility tree isn't built without an assistive app.
  A section of another plugin meant to follow it (Constraints', a type's "Inside each sprint",
  [constraints](constraints.md)) must come from a plugin listed after `RuleDetailsPlugin` in the ships list,
  since sections come in plugin order and have no order of their own): its own rules, each a `RuleTextArea` ("Rule 1": what Tab and VoiceOver call it;
  a `DetailTextBox` over a `MentionTextView` with no owner, so no `/` list, its sentence plain text) that writes on Return or as the keyboard leaves
  (`RuleChips.commit`; emptied, the rule goes; a sentence changed keeps the chips whose phrase is still in it),
  where `@` lists shapes and then the words typed (`onShape`, `onWords`: [mentions](mentions.md)) and a pick makes a chip,
  drawn as one (TextEditing's highlights derived from the text, `highlighting`: a magnifier in room a kern makes, on the light's cyan once it has a query,
  gray while its words are asked about, orange where they're no query, `RulesStyle.chipFill`, each made once and faded as it's drawn, Palette's `fading(to:)`,
  so it follows the appearance); Tab walks the sentence and then each chip from the first (selected, VoiceOver hearing "Chip, <phrase>"), then leaves the box,
  ⇧Tab its exact way back (from the first chip to where the caret was, `caretBeforeChips`), entering from below on the last chip (`onEnter`);
  a draft is written over the rule it began from wherever that is by then (`bases`: a rule above it gone, an undo), and added when that rule is gone,
  so typing never writes over another rule; under the rule a line for each chip (`RuleChipLines`, QueryTranslation's `QueryPreview`: the query,
  colored and edited in place as code, with completions of the words (their colon and all) and kinds,
  QueryTranslation's `QueryCompletions.completer(for:extraWords:)` (shared with Constraints' query boxes; the chips add `:scope`'s words),
  written as the keyboard leaves it if the engine reads it bound, else its refusal under it ("Not written" for a type that can't change);
  the sample with ‹ › and ← →; what it found, a row each, a click going to it; Edit Words; a failure's line with Open Settings… or Retry,
  or Edit Words where the words are no query; Interpret for words nobody is asking about, a file reopened while they were asked),
  which lights what it found while the pointer is over it; with its count beside it (`FlagCount`, nothing while it flags none: a button, orange, "flags 5",
  whose click, or Return with it focused, begins the rule's walk at its first stop (`RuleLights.walk(_:at:orGoTo:)`:
  `registry.issueScope(for: key.source, in:)` then `walk.begin(scope, at: .first)`, on the next turn as `go(to:)` is,
  since the walk chooses the Issues tab and takes the Rules tab's button with it; with no `IssueWalkPlugin` in the list it selects the shapes as it did) and no
  longer selects them (Select Flagged ▸ does), and lights them while under the pointer or with the keyboard); then the rules it inherits, dimmed,
  "from Car" (`InheritedRule`, a button that goes to that type); then the `add rule` box (a `RuleTextArea` too, its chips' lines under it while it's typed);
  and a line while checks fail and one of those rules is the model's to judge (`failure`: Open Settings… for want of a key, else Retry).
  A checked shape's Issues tab has a section "Rules" (`ShapeRulesView`, `enabledWhileReadOnly`, `shownWhile` `hasCheck`): the failure's line with its button,
  each rule (`RuleLine`: a triangle where it flags, a spinner while checking, its sentence, its type's chip in its color, its state at the right,
  and Stop Ignoring under an ignored one), then Shown (`ShownList`: one `DetailRowList`, a head a group with its count, folded by ← →,
  a row a shape by its title, its kind's symbol and its types, a type with its words under it; a highlighted line lights its shapes,
  Return on a row goes to its shape).
- **`rules:` in `canvas draw`** (`RuleDraw.swift`, registered by `RuleFormulasPlugin`; Draw's `drawAttribute` and `drawLateReports`,
  [command line](command-line.md)): `rules: {"At least 25 years old.": "year(today) - year >= 25"}` on a type,
  over the statement's own `schema:` and `formulas:`.
  Each rule goes by its sentence exactly as it stands (one with none by its formula, with the `=` or without): a formula is given to it,
  `true` takes its formula off (refused of a formula alone, which has no words to judge), `null` takes it away, a sentence no rule says is a new rule, last,
  and the rest stay.
  A formula in the place of the words, the same as the one given, is a rule of a formula alone; one given another goes by that one from then on,
  and the script run again finds it so.
  So a script run twice changes nothing the second time.
  A name in a formula means what it meant where the rule had one, else what the file with the run in it gives it.
  Every formula that can't be read is a `bad_formula` of its own, with its column; one that reads and names nothing is a warning.
  The type's row has `rules`, for each rule with a formula the shapes it was worked out for, how many it flags, how many it is blank for,
  and the first five flagged, called as its answers' rows call them (`FormulaDraw.called`: a title, or an arrow's `from` and `to`);
  a slip that only shows on a shape (it isn't yes or no) is a warning on the type's line.
- **A sentence made into a formula** (`RuleFormulaWriter.swift`, `editor.ruleFormulaWriter`, a service `RuleFormulasPlugin` makes).
  As a rule's sentence is written in the panel (`RuleChips.commit`, never one that is drawn or typed in the Schema tab),
  `write(_:of:asking:)` writes it and asks the model for the formula that checks it, in a call of its own: FormulaWords' `ask(_:for:as:on:)`,
  a `FormulaWordsTest` of `Shipped/ask-rule-calc.txt` (`RuleFormulasPlugin.promptFile`, added after `ask-formula.txt`), what it fills, the formula the rule had,
  taking a yes or no alone (`accepts: .yesNo`),
  and the first of the type's shapes as the sample.
  The answer lands in the step that wrote the sentence, the run `Step(rule)` gone on with ([undo](undo.md)'s `resume`), so one ⌘Z takes both back;
  where anything else was written since, it is a step of its own, "Change Rules".
  The model answers `CANNOT` where any part of the rule has to be judged, which takes off a formula the rule had under another sentence.
  Every other failure leaves the rule as it is: one with no formula is judged as any is, and nothing is said;
  one that goes on being checked by the formula its sentence had before says why under its box (`problem(of:in:)`), with Retry or Open Settings…,
  until it has another, is typed over or is asked about again.
  A phrase that finds shapes put in a sentence that has a formula takes the formula off in the same step, since such a phrase is there to be judged by.
  Not asked: a rule with such a phrase, with a draft, or whose formula was typed with it; words given to a rule that was a formula alone;
  and a sentence its formula was taken off, by ⌘Z or emptied with Return, for as long as the file is open (`declined`; a redo takes that back;
  a formula that went as the rule was rewritten or taken away was not taken off).
  An answer lands only on the rule it was asked about, as it was (its words, its formula, its type writable).
  A list whose executable holds no prompt asks nothing.
  It has no interpretation's lifecycle ([language models](language-models.md)): nothing waits for it and it shows no state while it asks.
- **A formula in the panel** (`RuleFormulaBox.swift`).
  Each of a type's own rules is a `RuleRow`: the sentence's box and, in the one border with it (DetailPanel's `DetailBoxGroup`),
  the formula after a quiet `=` (`RuleFormulaArea`, "Rule 2 formula" to Tab and VoiceOver: a box of the panel's over `RuleFormulaTextView`,
  what it reads in full ink, the rest quiet, what is wrong underlined: Formulas' `FormulaPiece`), always there to be typed over, so there is nothing to open.
  Typed, it is written on Return or as the keyboard leaves, one step, "Change Rules" (`RuleFormulas.write(_:of:in:isDone:)`,
  over the rule that went by the key typing began with): one that reads is kept (`FormulaEntry.kept`, Types', as a field's is),
  one that doesn't is a draft beside the last that did, which goes on checking; emptied and left it is as it was, emptied with Return it goes,
  the sentence a model's again and a rule of a formula alone gone.
  What is wrong is said under the box once nobody types in it (`problem(of:in:)`).
  A rule with none has a small `=` in the corner of its box ("Check rule 2 with a formula"), drawn under the pointer or with the keyboard on it,
  which begins one; `=` typed on a line of its own under a sentence (⇧↩), or first in `add rule`, does the same with no control to reach (`RuleTyped`,
  read as the sentence's box commits), and is the way with Keyboard navigation off.
  A sentence changed keeps its formula; one emptied leaves the formula to be the rule, its box saying "in words" faintly.
  While the pointer is over the formula or the keyboard is in it, `formulaLight.focused` is the type's cell for the rule,
  so whoever lights the board (FormulaFaces) lights what it read on every shape of the type.
  Where rules are read (an inherited one, a checked shape's section) the formula stands under the sentence (`RuleWords`, Types' `FormulaCaption`),
  and Shown ends with what each formula read there.
- **The chip** (`RulesChip`, `RulesChip.swift`, `RuleDetailsPlugin`'s, on every shape holding `schema`): a type's rules on the board as a count,
  "Rules 2" (`AdornmentLabel("Rules").counted(n)`, neutral), in the row above its top-left corner after its pill and the chips of what it builds on
  (`.aboveTopLeft`, `.after(TypeChips.self)`), counting the rules it holds itself as the checks keep them read (`rules(ofType:)`);
  none for a type with none of its own, and none on a skeleton (no adornment is drawn on one).
  Nothing to click: each rule and what it flags are in the Rules tab (the owner's pick of the plan's two ways, B:
  no new point in Types and no line on the note), so it is no part ⌥Tab reaches.
- **The light** (`RuleLights`, `editor.ruleLights`, `RuleDetailsPlugin`'s service, and its `outlines`): the shapes a view lights (`light(_:by:)`,
  by a name of its own, so only what lit them lets them go), in one cyan (`IssueWalkStyle.light`, Validation's, `#0B7BB5` light and `#64D2FF` dark:
  4.6 and 9.9 to 1 against the canvases, clear of Validation's orange and red, the accent and Neighbors' lights' hues), the same cyan the issue walk's light is,
  so there is one (`RulesStyle.light` is gone; the chip fills and a group head's dot read the walk's); the two never show at once,
  and the rules' yields (held by CompositionTests: the walk's group alone with the keyboard in the band, the rules' back with it on the canvas):
  `RuleDetailsPlugin`'s outlines source gives nothing while the walk's `IssueLights` is lit (the walk's is lit by the keyboard being in its band,
  the rules' by a pointer passing over a count: [validation](validation.md)), each on the board shown as itself, else as the shape there that holds it;
  placed again for a commit that removes shapes or reaches another board, and a board shown; `setNeedsDisplay` only when what's outlined changed.
  `go(to:)` is `editor.goTo` on the next turn (the click's view goes with the panel).
- **The menus** (`RuleMenus.swift`; P2 of [keyboard navigation](keyboard-navigation.md): the panel's buttons are standard controls,
  which Keyboard navigation off leaves out of Tab, so each has a menu item): Ignore Rule ▸ in a checked shape's menu (one shape: each rule of its chain,
  cut to a line, a check by those it ignores; a pick ignores it or stops, its step), Select Flagged ▸ in a type's (each of its rules that flags shapes, "… (5)";
  a pick selects them), Walk Flagged ▸ beside Select Flagged ▸ in a type's menu, in the same form (each rule that flags shapes, "… (5)",
  `RulesStyle.walkFlagged`; a pick begins that rule's walk at its first stop), and in a checked shape's menu beside Ignore Rule ▸ (each rule of its chain that
  flags it, in the chain's order, "… (5)", the rule's count; a pick begins that rule's walk at this shape, `.shape(id)`):
  the menu way of the line's "9 of 63" and of the count, so Keyboard navigation off, which leaves those standard controls out of Tab (P2, P10),
  leaves no way to begin a rule's walk out; neither is in a list without Validation's walk (`issueWalk` nil), and Retry Rules (`retryRuleChecks`,
  a command in a checked shape's menu, shown while a check failed for a reason trying again may mend).
  The Shape menu has them as it has every item of the selection's menu ([context menus](context-menus.md)).

## Testing

- LanguageRulesTests' `ruleWalkTests` (`RuleWalkTests.swift`, over a lot of four listings the scripted model answers by title: one flagging the first rule,
  one the rules read together are unsure of, one flagging both, one the second): a rule's stops are the shapes it flags in board order, none for the unsure one,
  and a shape with both rules a stop in each; the scope's label, owner and spoken words, found by source for a rule that exists and for no other plugin's,
  a gone sentence or a type with no rules; the scope including its rule's warnings alone; Ignore as one step named "Ignore Rule" that keeps the place,
  the row reading ignored through the model answering again, undone by one step; a reworded rule followed in place and back by an undo;
  a moved rule the same walk under its new number, keeping the stop it ignored (exact rows and states);
  a redone Ignore and Ignore Rule ▸ from the shape's menu reading ignored, a fix holds; the model's answers changing mid-walk (a shape no longer flagged reads
  holds, one newly flagged joins in board order with the place kept, one gone unsure keeps its row); a step announced by the shape's title; a rule deleted,
  and a type losing its rules, ending the walk.
  CompositionTests' `languageRulesShippedTests` do it over the shipped list (draw, the scope by source, ⌘' and Ignore Issue through the editor's commands,
  End Issue Walk, and ⌘' with no walk beginning All Issues at the first stop).
- LanguageRulesTests, over `Card` (a box of words that can be a type, of one, and is checked: the tests' own kind),
  the product's words read from `Shipped/rule-prompt.txt` and a `ScriptedDecisionModel` (`answering(_:)` answers by question id) on a `ManualScheduler`
  (`RuleScene.settle()`: the open's turn, the quiet, the calls landing): the rule book (reading, writing, the chain's order, the noun),
  the words (the file read, a request the prototype's, a section missing refused), what a rule sees (a note's state whole; past forty counted),
  the checks (asked once quiet, the warning word for word, read together holding, every flagging rule and the highest, ignoring and its lapse,
  a commit asking again and a move not, the memory, a type's rules changing, a shape put beside, a shape put in a container (it and those it left asked again,
  the container moved asking none), a type a state names renamed, the day turning over, a type losing its rules, no key and the key saved,
  a query of `:warned` waiting while a call is out and listing the warning, an editor let go cancelling, no words asking nothing) and `$rules` held (stripped,
  carried, the same but held; the sync asked nothing for a change to them alone).
- LanguageRulesTests' `ruleFormulaTests` (`RuleFormulaTests.swift`, `Vintages`: a type of cars with a rule worked out beside one judged):
  the literal and its reading; a car from 2005 flagged with no prompts, no key and nothing asked; a year typed, taken away, undone, the type left; Ignore,
  and a rule given another formula being the same rule; a formula that isn't yes or no; a rule of a formula alone, and one sentence on two types;
  the request leaving a worked-out rule out, told what it came to and the answers; what a formula read; names bound as the step ends, through a rename,
  an undo and a copy.
  `ruleFormulaWriterTests` (`RuleFormulaWriterTests.swift`, a scripted model): a formula in the sentence's step and one ⌘Z, a sentence changed,
  one that has to be judged, what isn't asked, an answer let go of, one taken off by hand, a formula kept because nothing answered and its Retry,
  a phrase that finds shapes put in.
  `ruleMixedTests` (`RuleMixedTests.swift`): both kinds on one type, warned, counted, walked and ignored alike; an ignore's lapse; no key; each step undone;
  a formula whose shape is deleted, words, blanks, loops; and what asks the model again.
  `ruleWanderingTests` (`RuleWanderingTests.swift`): forty cars, three types and rules of both kinds changed at random, every verdict,
  warning and count held to what is read off the file by hand (`RULE_CHANGES=2000 RULE_SEED=7` goes further).
  `ruleDrawTests`: `rules:` beside the type's other rules and a statement's `formulas:`, unchanged again, `true` and `null`, a formula alone,
  scripts run twice in every order, the refusals, and the row, in a dry run too.
  `ruleFormulaPanelTests`, in a window: the `=` begun and typed, one step and its count; `=` in `add rule` and under a sentence;
  a slip kept beside the formula that reads, and said; emptied by Return and by leaving; a sentence changed and emptied;
  Tab through sentence and formula and back, the light asked for and let go; a checked shape's Shown.
- LanguageRulesTests' chips (`ChipTests.swift`, `ChippedListings`: listings whose rule's chip finds the other listings, beside a lineup corral,
  and a translator with the product's bound words, `shippedBound`): `chipCheckTests` (each chip's finds in the state under `found by` and in Shown;
  a container found bringing what it holds; a write anywhere asking the chips again and only the shapes whose finds changed the model;
  a chip with no query saying nothing, one the engine can't read warning on its type) and `chipWordsTests` (a shape picked, its title quoted or, shared, its id,
  nothing asked; words that read as a bound query that query; words asked bound, the type and the sentence in brackets in the request, the phrase the question,
  the `:scope` words in the vocabulary, a draft while the box is typed, written with the rule in one step and no second call;
  an answer after the box landing as Interpret, undone asking nothing; a failure's words and Retry; the line's sample, rows and ‹ › round the ends;
  a query typed by hand refused in the engine's words or written).
- LanguageRulesTests' `rulePanelTests` hold the chip too: "Rules" and the count after the type's pill and its Car chip,
  none on a type with no rules of its own or a shape that is no type, counted again as rules are written, none zoomed out.
- LanguageRulesTests' `ruleWriterTests` (the member written with the rest as typed, one step, none taking it away and the undo; a chip written with its rule;
  Ignore and Stop Ignoring one step each, the warning gone and back, a type refused), `rulePanelTests` (headless:
  a type's Rules tab after Schema and none on a shape that is no type; the Issues section on a checked shape flagged or not and none on one no rule checks;
  the line's Ignore and Show Rule doing what they say; each rule's state through a first mark, an answer, a commit and a fresh answer,
  the day's memory answering what isn't sent; Shown's groups by shape; a count less an ignore and after a delete;
  the light let go only by what lit it and a shape gone unlit; Select Flagged ▸, Ignore Rule ▸ Walk Flagged ▸ (a type's: the rule's walk at its first stop;
  a checked shape's: at this shape, the rule's second stop for the second flagged shape, none for a shape no rule flags) and Retry Rules from a click's menu,
  `RuleScene.h.secondaryClick`) and `ruleWindowTests` (the panel alone in an unshown window, `RulesPanelWindow`,
  the scene's `ManualScheduler` advanced for the editor's waits; buttons told apart by place, SwiftUI drawing their titles:
  a rule typed in `add rule` and Return, one edited, one emptied; a count's click and, with Keyboard navigation on (SwiftUI focus reaches it only then;
  `FlagCount` answers Return with `onKeyPress`), Return beginning the rule's walk at its first stop (the first flagged shape in board order selected,
  the walk's scope that rule's, the count no longer selecting all of them) and Select Flagged ▸ still selecting them;
  in a list without Validation's walk (`RuleScene(walk: false)`) no Walk Flagged ▸ and the count selecting the shapes; an inherited rule's click; a chip's tint,
  found or asked about, darker drawn in the light than in the dark at its opacity; the Rules tab's key walk, the counts standard controls;
  Shown entered by the keyboard lighting its first head, ↓ a row, Return going to it, and the line's Ignore button).
  `ruleCheckTests` hold a warning's source (its rule's key, back to `flagged(by:)`, two rules two keys, a reworded rule's new key), its Ignore's role,
  and the chip warning's none.
  ValidationTests' Issues tab test holds an issue's actions on its line and the equality by titles; DetailPanelTests' a tab line's button pressed in a window.
- The gallery's `languageRuleStates` (`GalleryLanguageRules.swift`, [testing](testing.md)) draw the panel and the board as the plan's frames do: the Rules tab,
  a flagged listing's Issues tab, an ignored and an unsure rule, no key, the rings, and a rule's walk (`Walk1-band`:
  the band over the Issues tab at the first stop, "Rule 1" beside Listing's chip; `Walk2-ignored`: after an Ignore, the number kept and dimmed; `Walk3-list`:
  the list open over the evidence mid-walk, two boards' heads one folded, rows ending in the listing's make, the ignored row dimmed).
- CompositionTests' `ruleFormulasShippedTests`: an agent's rule, its row and `:warned`, no model asked; a car flagged and let go as its year is written;
  a frame and a subboard of a type checked by `count(inside) <= 3`; what that costs the main thread with a thousand inside; a flagged arrow named by its ends;
  two types' rules of one sentence, what is wrong with either said; a sentence asked about in the product's words.
  `ruleFormulasLiveTests`: the cases of `scripts/language-rules/calc-cases.tsv`, held to draw and to read; with `RULE_FORMULAS_LIVE=1`,
  asked of the real model (`mise run eval:rules:calc`).
  The gallery's `Rules14` to `Rules17` are the panel and the board.
- CompositionTests' `languageRulesShippedTests`: the count's click beginning the walk in the shipped window (`InspectorWindow(decisions:)`:
  the band's four buttons, the label's chip the type's, › ‹ stepping, a flagged note's line saying "2 of 2" and its click beginning the walk at the note,
  Done ending it); the list in a rule's walk over two boards (`ListWalk`: a Listing with a `make` field and four listings, two on a subboard's board;
  Issue List opening the list, its heads the boards' names and its rows each listing's make from Types,
  the evidence's warning line with Ignore and Show Rule and the Rules section, the walk's step unfolding the board it reaches,
  Return closing the list on the stop with the band staying, Issue List closing it and opening it again,
  and with no walk beginning All Issues with the list open at the first stop); draw writing `$rules`, a schema drawn again keeping them,
  a note of the type checked and warned (orange) in the product's words, its Issues line's Ignore and Show Rule, its Rules section and the type's Rules tab;
  an agent's draw asked the next turn while a person's edit waits for the quiet; a note being edited asked once its editing ends;
  a board's picture asking nothing; what a rule sees of an arrow the same in the session that drew it and in an editor that opens the file again,
  the arrows beside it by their far end's name.
  `Fixtures/added/ignoredRules.v0.json`, the sticky note's schema and the registry report pin the rest.
- The live evaluations are `scripts/language-rules` (the decision models' and the rules' words: `decide_eval.py`, `rules_eval.py`), never run by `./test.sh`:
  README rounds 4 and 5.
