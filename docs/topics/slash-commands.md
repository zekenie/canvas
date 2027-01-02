# Slash commands

Slash commands: a line of a shape's text that runs a command the shape offers, and the command bar `/` opens under the shapes selected (or for every shape on
the board, with none selected); registering and offering them, how a command acts on several shapes,
commands about the bar's target as a whole that answer later (`/query`) or run at once (`/bulk-create`), the list at a `/`, Return, undo,
and hosting them in a text view.

Related: [fuzzy matching](fuzzy-matching.md), [text editing](text-editing.md), [mentions](mentions.md), [arrows](arrows.md), [titles](titles.md),
[locking](locking.md), [transform](transform.md), [moving](moving.md), [context menus](context-menus.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Slash commands](../plugin-system.md#slash-commands).

## Architecture

- Slash commands (SlashCommands, platform, a surface, on FuzzyMatching, Geometry, Keyboard, Selection (the bar's) and TextEditing;
  `docs/plugin-system.md`, "Slash commands") let a line of a shape's text run a command the shape offers: a `/` typed on an empty line lists them,
  and a line that is `/name` and what the command takes, entered with Return, runs the command and goes from the text, leaving only what the command did.
  A command is contributed as a context menu item is (the `ShapeSlashCommands` point, keyed by target and name):
  `x.slashCommands { SlashCommand("turn-on", when: { !$0.isOn }) { lamp, _ in lamp.isOn = true } }` over the kind's props,
  `x.slashCommands(of: P.self) { … }` over an added property's value on the kind's shapes that hold one,
  `registrar.slashCommands(K.self) { … }` for another plugin's kind, `registrar.slashCommands(of: P.self) { … }` on the shapes of every kind that holds the
  property (its scope, `.holding`: `/x → every shape holding <key>` in the report), and a scope's, over the record:
  `registrar.forShapes(holding: LockedProperty.self) { $0.slashCommands { … } }` (or `forShapes(adopting:)`, `forEveryShape`:
  [plugins and kinds](plugins-and-kinds.md)), which the registry resolves to the kinds it reaches,
  so a feature's command goes only on the kinds that opted into it, and `ShapeSlashCommands` refuses one for every kind with no scope (its `scope`, `.scoped`);
  a horizontal's opt-in sugar may call these, so opting in brings its commands; the builder is `MenuBuilder`'s.
  A `SlashCommand<Value>` is a name, an `argument` (the hint beside the name in the list, `"title"` or `"@shape"`, which also says it takes one; nil for none),
  `when:` (the shapes that offer it, always by default), `accepts:` (which arguments it can run with:
  by default none for a command without an `argument` and anything but nothing for one with; given,
  it replaces that rule entirely) and an action in the forms of `MenuItem`'s: `edit: { value, arguments in … }` on the shape's live value in one transaction
  (setting what's there commits nothing), or `perform: { id, arguments, editor in … }` for what editing can't do (moving, putting somewhere),
  which changes the document only through `editor.transact`.
  A command a plugin declared (`registrar.command`, [editor](editor.md)) is typed as one: `SlashCommand("lock", command: .lock)` takes no arguments,
  is offered while the command can act on the shape (its rule, asked with the shape alone, `editor.canPerform(_:on:)`;
  the line is typed in the shape's own text, so its moment isn't asked) and `when` holds of its value, runs it on the shape as a try (`editor.attempt`:
  the line is gone by then and the offer isn't asked again), and names its step as the command is called (`registry.title(of:)`);
  `tries: true` offers it by `when` alone, so where the command can't act it runs all the same, which refuses, and the shape shakes,
  as a chip's click does (Publishing's `/private` on a shape something stands for).
  A name is lowercase ASCII letters and digits, words joined by single hyphens (`set-title`, `h2`: `SlashCommandLine.isName`, what can be typed and completed),
  else `ShapeSlashCommands.check` refuses the plugin list (`invalid`); two claims to one name for one target (a kind, or a scope),
  or by two scopes that reach one kind, are a `conflict`, and a kind's own command takes the place of a scope's of the same name, offered or not.
  A command may have other words it is found by (`.otherWords("service", "controller")` on a `SlashCommand` or a `SelectionSlashCommand`,
  `OfferedSlashCommand.otherWords`, `isCalled(_:)`): typed from their beginning, three letters or more (`SlashCommandStyle.otherWordsFrom`:
  `/ser` finds `class` by service, `/se` and `/co` don't, nor `/ice`), one of two words with a space for its hyphen too
  (`/add value` finds `value` by add-value), or, where no command is found,
  whole with one typo, the first letter right (`/controler`, `/jobs`; `/move` is no slip of model:
  `isSlip`), they find it, listed once by its own name (no explanation) after every name that matches
  as well, typed whole and followed by a space they are the command (`SlashCommandState.command(named:for:)`, the typing's Return, the choices' list),
  in the bar and on a line of a shape's text alike; a word that isn't typable as a name, is any command's name or is another command's other word refuses the
  plugin list (`invalid`).
  `SlashArguments` is what's typed after the name, trimmed at both ends, adjacent text merged:
  `runs` (`.text`, `.shape(id, part:, label:)`, a row of a shape its `part`),
  `text` (each shape "@" and its label: "near @Groceries"), `shapes` (in order, each once) and `isEmpty`; the module knows no mention,
  so a pill is a shape only because the host reads it so.
  Arguments a command doesn't accept leave the line as text and the command never runs (`/lock foo`, `/set-title` given none).
  A command that takes one shape (`SlashCommand(_:argument:when:kinds:shapes:step:perform:)`: perform only,
  `argument` `"@shape"` unless it says more) has a rule for which, `shapes: { target, owner, editor in … }`, asked with the shape,
  the shape the line is on and the editor, which `accepts` can't say: it sees only what was typed, and a pill is a shape of any kind.
  What's typed must be exactly one shape, a single `.shape` run and no text, that the rule admits; anything else (nothing, text, text and a shape, two shapes,
  a shape it refuses) is arguments it doesn't accept.
  It may name the most kinds of shape it takes, `kinds: { registry in … }` (just before `shapes:`;
  `{ $0.containingKinds.union($0.boardOwningKinds) }` is a command that takes a shape that holds shapes or owns a board; asked of the registry once,
  `ErasedSlashCommand.kinds(in:)`): a shape of another kind is never admitted, even where the rule would say yes,
  the rule is asked of shapes of those kinds alone, and a list that ranks the shapes it takes ranks only those (Mentions', below),
  so a command that takes few of a big board's shapes costs what they are.
  `ErasedSlashCommand` carries the rule, and the `OfferedSlashCommand` that `commands(for:)` makes, for the shape and the editor it knows,
  binds it (the editor held weakly: the state holds its own `unowned`, and a list and a text view keep the command),
  so its `accepts(_:)` has the rule in it and `run`, the typing object's Return and its marks honor it with nothing more; `takesShape`, `admittedKinds` (nil:
  any kind, or no shape taken) and `admits(_:)` (false for a command that takes no shape) say which shapes a pick may use,
  for a command that names kinds `admits(_:)` and `accepts(_:)` ask a shape's kind first, from its record anywhere in the file (`editor.shape(inFile:)`:
  a pill may name a shape on another board; one that isn't there is of no kind).
  `SlashCommandState` (`editor.slashCommands`, a service; nil without `SlashCommandsPlugin`) says what a target offers now (`commands(for:)`, below;
  for a shape's text, `commands(for: id)`, which is `.text(id)`: its kind's own in builder order, those over a property it holds among them,
  then those of the scopes that reach its kind, in plugin order, each whose `when` holds for the shape as it is, an `OfferedSlashCommand`;
  none for a shape that isn't on the board shown, is kept aside or is read-only: its text can't be edited,
  so nothing could be typed) and runs one (`run(_:with:)` on the shapes it reaches, `run(_:on:with:)` on a text's owner, or by name folded to lowercase,
  `run(_:for:with:)`, `run(_:on:with:)`): in `undoHistory.group(stepName)`, one step named for the command in words,
  in title case as a macOS menu has it (`/set-title` is "Set Title", `/turn-into-subboard` "Turn into Subboard": articles,
  coordinating conjunctions and prepositions of four letters or fewer stay lowercase unless first or last, `OfferedSlashCommand.title`),
  by the command's own `step:`, or, typed for a declared command, as that command is called (Publishing's `/public` is "Make Public"),
  none if it commits nothing; false, doing nothing, with none of its shapes left (gone or kept aside), for a name the target doesn't offer now,
  and for arguments it doesn't accept (an `OfferedSlashCommand` is run as it was found, `when` not asked again, on the shapes of its reach still there;
  `run(_:on:with:)` refuses a command found for other shapes).
  It keeps nothing per shape (each kind's commands gathered once, the registry being frozen);
  what a selection listed last is kept by `editor.revision` and `layoutRevision`, and `boardDidChange` lets it go.
  A text view takes part by hosting `SlashCommandTyping(over:owner:commands:arguments:shapes:)`, which holds the view and the state weakly,
  types for one shape's text (`owner`: its `target` is `.text(owner)`; `init(over:target:commands:arguments:shapes:takesShapes:)` types for any target,
  the command bar's field for `.selection`, `takesShapes: false` leaving the commands that take a shape out of its lists, marks and Return,
  and its `willRun` is called once a command's line is out of the text and before the command or a pick runs,
  so the bar closes first) and writes the text only through the view: the host tells it what's typed (`didType`),
  where the text and the caret go (`didChange(isEdit:)`) and asks it first about each key (`takesKey(_:)`, a plain Return),
  and shows its list as its own (`caretListWindow` returns its `window`), so the list's keys and its closing as the keyboard or the window goes are every caret
  list's (TextEditing's); `arguments` reads a range of the text as runs (default: plain text); `shapes`, a `SlashShapeSearch` (`(query) -> [SlashShapeMatch]`:
  an id, the label, what's typed matched in it, a detail and how it's said), finds shapes by name for what's typed after a `/`, best first,
  asked once a query and never with a command's rule, so the list offers the best few to the commands that take a shape (nil: none;
  ignored with `takesShapes: false`); `admittedShapes(at:)`, asked with the index of an `@` just typed,
  is a `SlashShapeRule` when the line is a command line (`SlashCommandLine`, read with the caret at the `@`) whose command the shape offers now and which takes
  a shape, else nil (a plain line, a command that takes none, one not offered): the command's `kinds` (nil: any),
  its `rule` alone (for a shape already known to be of those kinds, as a list that ranks only them asks it) and `admits(_:)` (the kind, then the rule);
  the host hands the kinds and the rule to the `@` picker.
  It marks the command as it's typed, as a mention's pill is marked (`EditingTextView.highlights`, in the text's own color so it follows the surface,
  `SlashCommandStyle.commandFill` 18% and `argumentsFill` 8%, a pill's being 10%): the `/name` on the line the caret is on,
  while the list lists a command for it (not "No matches") and, with it closed, while the shape offers the command now (`SlashCommandLine.nameRange`),
  and what it's given in the lighter shade, only if the command accepts it (`/lock now`, which stays text, marks `/lock` alone);
  so a line Return would run looks unlike one that is only text; nothing is marked in a view that can't be written.
  What the view marks of its own text (`highlighting`: a prompt's blanks) stays marked, the command's marks laid over it.
  A `/` typed (not pasted, not composed, not an undo) on an empty line, at the text's start or right after a line break and with nothing after it,
  opens the list while the view is editable, no other caret list is open and the shape offers a command;
  at the start of a line that has text (the line is evaluated whole, so a command chosen there would take that text with it), mid-line,
  or where nothing is offered, a slash is a slash.
  The list is `SlashCommandPicker`, headless, built on `CaretList` as Mentions' picker is and shown in a `CaretListWindow` under the `/` (240 wide,
  rows 24 tall, 8 shown, 4 below, "Commands" to VoiceOver): what's typed after the `/` is the query;
  an empty one lists every offered command in the order offered, else those whose names it matches and what the commands take that it matches (the owner's ask,
  2026-10-30: "you should be able to type 'idea' and see all the commands that have that... all the things you can do with idea (move near, is a, etc)"),
  ranked with `FuzzyMatcher` (FuzzyMatching's) (best tier first; a name before an argument of the same tier, a choice before a shape;
  the choices by command and then their own order, the shapes in the host's order, each shape's rows together in the commands' order: `move-near Idea`,
  `send-behind Idea`, then the next shape's), or the one row "No matches" with nothing highlighted; the first is highlighted.
  A command's row is the name with its matched characters semibold and the `argument` as its detail.
  What a command takes (`SlashCommandPicker.Entry`'s `argument`, `.choice` or `.shape`; `entries`, row for row, `listed` their commands, `highlightedEntry`):
  a choice command's rows matched by title (`choices()` asked once a list, when a query is first typed; never `otherwise`'s row),
  and for the commands that take one shape the best few shapes the host's search finds by name (`SlashCommandStyle.shapesListed`, 4),
  each offered to every such command, which lists it where it admits it (`admits(_:)`: its kinds, then its rule,
  asked of those four alone and kept by `RuleAnswers`), ranked by their labels' tier (one the host found by its path or a typo below every tier):
  a keystroke costs one search and a few rules, never a command's rule asked of every shape the letters match (each command searching with its rule took 165 ms
  a key in a note on 10,000 notes and 29 seconds for the first key in the bar for every shape,
  `/move-to`'s rule dropping all 10,000 into each frame it was asked of; one search and four took 25 ms and some 570 ms, debug build,
  CompositionTests' budget test); a command that takes words would match any query, so it lists none (`/title`, `/query`, `/bulk-create`).
  Choices read late (from disk) are asked again when their plugin says `editor.slashCommands?.choicesDidChange()`: an open list fills in,
  the row picked staying picked (`SlashCommandState.watch`).
  Such a row reads as the line it stands for, `is-a Idea` (`SlashCommandStyle.item`), what's typed matched in the argument, its detail the choice's ("2 of 3"),
  else how many shapes it acts on where fewer than the target's, or the shape's (where it is, else its kind) and that count after a `·`, spoken "move-near Idea,
  Note, in Alpha › Beta".
  It closes when the caret leaves the query (before the `/`, past what was typed, or a selection), the `/` is deleted,
  what's typed holds a line break or a pill, holds whitespace or punctuation and nothing matches it (`/big idea` stays open while Big Idea matches),
  is a command's name and whitespace after it (the line is the command's: a choice command's own list opens there, as ever), or is past 80 characters,
  a title's longest (`SlashCommandStyle.queryLimit`; `SlashCommandPicker.Closing`), and on Escape or ⌘., leaving the `/` as typed;
  the text's substitutions are off while it's open (`CaretListSubstitutions`).
  A name is ASCII letters, digits and hyphens, matched folded, and is typed with spaces as well (`SlashCommandPicker.names(matching:)`):
  `/create sub`, `/move to` and `/subboard create` find `create-subboard` and `move-to`.
  Each word typed is then a word of the name from its beginning, in any order, a typo forgiven, never letters scattered through it,
  so `/and so on` is a line and Return on it a new line.
  All that was typed is the name (`nameRange`, to the query's end, which an edit in its middle moves), so a pick leaves none of it behind.
  The keys are every caret list's.
  Tab, Return or a click on a row with what its command takes runs it at once (`take`): the whole line (from its `/` to its end) out of the text,
  then the command with the choice, as a pick of the choices' list does (`choose`), or with the shape as a pill on its line would give it (`run`,
  `.shape(id, label:)`), its step the row's or the command's.
  Tab, or a click on a command's row, completes: the `/` and the whole name token it is in (the caret may be in the middle of one) become `/` and the command's
  name, and a space if it takes an argument and no whitespace follows on its line (a line break doesn't count), one step of the text's undo, running nothing.
  Return is the list's own: a highlighted command that accepts nothing runs at once if nothing but whitespace follows its name on the line and something is
  typed after the `/` or it's the list's only row (a locked note's lone `unlock`), else Return completes it as Tab does,
  so its argument can be typed or Return pressed again to run the line (the owner's call, 2026-11-15:
  with nothing typed the list is every command and its highlight only where it starts, or where ↓ or the pointer left it,
  so `/` and Return ran a command no one named, the bar for every shape locking the board, and on a frame turning it into a subboard);
  with nothing highlighted it's a new line, which closes the list.
  A held Return acts once (a held key is one press, as in a note's rows): its repeats are taken and do nothing while the list or the choices' list is open or
  the caret is on a command line the target offers (`takesKey`, `isARepeat`), so what a press completed (a line,
  the choices it opened) waits for a press of its own.
  A plain Return (⇧↩, ⌥↩ and ⌘↩ are not) with the list closed, no selection, no text being composed and the caret after the `/` on a line that is `/name` and
  what follows, where the shape offers a command of that name now (folded to lowercase) and it accepts what follows (trimmed),
  takes the line's text out of the text, from its `/` to its end but not its line break, leaving the caret at its start on the now empty line,
  and runs the command; anything else (not a command, one not offered, arguments not accepted) is Return as ever,
  a new line or a box's commit (a command line runs and doesn't commit; anywhere else commits).
  The line goes first, as an edit of the person's (undoable, heard by the host through `shouldChangeText` and `didChangeText`, its own steps of the text's undo,
  its list closed before), because a command that makes the shape read-only (`/lock`) would refuse the text's write after it;
  the command is asked of the shape when Return is pressed (one not offered by then, or not accepting what was typed, takes nothing out),
  then run as it was found once the line is gone (`when` isn't asked again, so a command that reads the text still runs).
  While the shape is edited the line's removal is in the editing session's step and the command's commit closes it,
  so the command is a step between the typing before and after: the board's Undo takes it back by its name ("Undo Lock"), the typing next,
  and typing after it is a step of its own; the text's own undo (⌘Z while typing) brings the line's text back and leaves the command done;
  a command that ends editing (a lock) ends it as the core does.
  Mentions' `MentionTextView` hosts it (`slashCommands`, made for a view with an owner when the editor has `SlashCommandState`, else nil;
  its `caretListWindow` is the `@` picker's or the slash list's), so every text where mentions are typed takes slash commands (a note's editor,
  an arrow's label's (`ArrowLabelEditor`: Return on a command line runs it, where in tldraw it's a new line; an arrow offers `/lock`, Locking's, `/is-a`,
  Types', `/color`, Colors', and `/value`, FormulaFaces', and nothing else of the shipped commands:
  it has no title, is never public and Moving takes no arrow), the panel's `MentionTextArea`),
  a pill in a command line is a shape it's given, the `@` picker opened on a line of a command that takes one shape lists only the shapes the command admits,
  ranking only those of the kinds it names and, with nothing typed, listing every one of those it admits,
  on every board (`MentionTextView` asks `admittedShapes(at:)` as it opens it: [mentions](mentions.md)),
  the `@` picker's keys come first while it's open (Return picks the shape; Return then runs the line), opening the picker closes the slash list,
  and `show(_:)` closes both.
  Mentions contributes no command and needs no `SlashCommandsPlugin()`: the plugins that offer commands do,
  since the registry refuses a contribution whose owner isn't installed.
  `SlashCommandsPlugin()` is right after `ContextMenusPlugin()` in the shipped list; it contributes nothing and claims no key.
  The commands that ship are Titles' `/title` ([titles](titles.md)), Locking's `/lock` and `/unlock` (its `.lock` and `.unlock` commands,
  [locking](locking.md)), Publishing's `/public` and `/private` (its `.makePublic` and `.makePrivate`, `/private` a try,
  [publishing](publishing.md)) and Transform's `/turn-into-<kind>` for each kind a plugin lets shapes turn into ([transform](transform.md)):
  Subboards' `/turn-into-subboard`, offered on the kinds that offer the container channel (a frame), which have no text to type it in,
  so it's typed in the command bar; Types' `/is-a` ([types](types.md)), on the kinds that hold `is` (a note, an arrow in its label,
  a subboard in its description's text, a frame in the command bar alone), taking one choice: `Type` (while the shape can be a type and isn't one:
  "Make Type") or one of the file's types the shape may be (`TypeIndex.admits`: never the shape itself, one it is already, one that is it in turn, or a pill:
  "Add Type"); Colors' `/color` ([colors](colors.md)), on the kinds that have colors, taking one choice (a named color, a hex typed, `None`, Edit Colors…);
  FormulaFaces' `/value` ([formulas](formulas.md#writing-in-place)), on the kinds that hold values (those of `/is-a`), never on a type, which holds fields:
  `/value cost 1480` gives the shape the value at once, and whatever can't be added as it stands, nothing typed among it,
  opens the line a value is typed on with what was typed there;
  Moving's `/move-to` and `/move-near` ([moving](moving.md)), on every kind with a box, each taking one shape (a frame or a subboard, by `kinds`; any shape),
  so the `@` picker on their line lists what they take; Frames' `/create-frame` and Subboards' `/create-subboard` ([frames](frames.md),
  [subboards](subboards.md)), on every kind with a box, taking nothing: Create Frame around the shapes (`editor.perform(.createFrame, on:)`,
  run as the command and not typed as it, since its rule takes a locked shape; typed in the text of the shape it frames, that shape is put down,
  the frame selected and its name typed), and a new subboard, its name typed too, holding them on its board where they were (`editor.place(_:taking:editing:)`,
  the core's: [boards in a file](boards-in-a-file.md)), its top-left at theirs, selected, the board shown staying,
  each from a plugin value of its own (`FrameSlashPlugin`, `SubboardSlashPlugin`, right after `MovingPlugin()`: the kinds' own plugins come before Titles,
  and a command of theirs would head every list, before `title` and `lock`); and Reordering's four, on the kinds painted in document order (`.restackable`,
  where Arrange is: [context menus](context-menus.md)): `/bring-to-front` and `/send-to-back`,
  which run its `.bringToFront` and `.sendToBack` on the shapes (`editor.perform(_:on:)`, a `.together` command offered as any is, never on a read-only shape:
  typed as the declared commands, whose rule takes a locked shape since Arrange's item shakes it, the bar would list a row that can only be refused there),
  and `/bring-in-front-of` and `/send-behind`, each taking one shape, of a kind painted in document order (by `kinds`, so never an arrow) on the board shown,
  that one of the shapes would go past: one below it (above it) that isn't it, doesn't hold it and, going behind,
  isn't in a container the shape named isn't above, since what a container holds paints above it,
  and so in front of a container is in front of what it holds too (a shape between a frame and its notes may go in front of the frame,
  and one the frame holds may not); run as the core's `bring(_:inFrontOf:)` and `send(_:behind:)` ([containers](containers.md)),
  which put the shapes just above it and what it holds (just below it) in their order, those there already staying, steps "Bring in Front" and "Send Behind";
  and the bar lists QueryTranslation's `/query` and StickyNotes' `/bulk-create`, commands about its target as a whole (below).
  On several shapes (the command bar) `/title` stays one shape's (`.one`: ten shapes of one title would be ten paths alike), and `/value`, whose line is
  on one shape; the declared ones (`/lock`,
  `/unlock`, `/public`, `/private`) act on all they reach together, and `/turn-into-<kind>`, `/is-a`, `/color`, `/move-to`, `/move-near`, `/create-frame`,
  `/create-subboard` and Reordering's four are `together`: one turn of all, one type given to all that may take it (its rows the types some would gain,
  `2 of 3`, and New type beside them all), one color, one block moved, one frame around them all, one subboard holding them all;
  the scopes' commands are offered in the order of the plugins that contribute them, so where a turnable kind has text it lists before `title` and `lock`,
  Subboards being before Titles and Locking in the shipped list, and Moving's come next, then `/create-frame` and `/create-subboard`,
  and Reordering's last (`MovingPlugin()`, `FrameSlashPlugin()` and `SubboardSlashPlugin()` are right before `ReorderingPlugin()`): a note lists `title`,
  `lock`, `private` (or `public`), `is-a`, `color`, `value`, `move-to`, `move-near`, `create-frame`, `create-subboard`, `bring-to-front`, `send-to-back`,
  `bring-in-front-of`, `send-behind`, an arrow in its label `lock`, `is-a`, `color`, `value`,
  a subboard `title`, `lock`, `private`, `is-a`, `color`, `value`, `move-to`, `move-near`,
  `create-frame`, `create-subboard` and Reordering's four, and a frame `turn-into-subboard` before the same.
- A kit switches both points (`ShapeSlashCommands` and `SelectionSlashCommands` are `KitSwitched`, [kits](kits.md)):
  `SlashCommandState` reads them through the editor (a kind's candidates kept by the kits they were gathered for,
  the commands about the bar's target read as asked), so while a plugin's kit is off in the file `/` lists none of its commands and none runs,
  and a command typed for a declared command is offered only while a plugin claims it in the file (`tries:` asks `editor.claims`; the rest `canPerform(_:on:)`,
  which an off kit's command fails).
- A command that takes one choice from a list (`SlashCommand(_:argument:when:choices:otherwise:step:perform:)`,
  told from the other forms by its `choices:` label; `argument` is a `String` with no default, the hint beside the name,
  and what makes completing write the space; its `accepts` is never true, so the names' list's Return completes it and never runs it):
  `choices: { owner, editor in [SlashChoice] }` makes the rows when asked (a `SlashChoice` is an opaque `id`, a `title` matched against what is typed and shown,
  an optional `symbol` and `detail`, a `group` (a line sets off a row whose group differs from the row above it, in the list before anything is typed;
  a ranked list is one group), a `step` (the undo step the pick makes, else the command's) and `isPreferred`, `chip`: a color,
  passed to the row's `CaretListItem.chip` so the row is a capsule of it, and `chipInk`, what its title and symbol are drawn in there,
  white unless it says (a yellow chip's is black: Colors' `/color` and Types' `/is-a` pass the color's `onSolid`), [text editing](text-editing.md)),
  `otherwise: { typed, owner, editor in SlashChoice? }` the one row to offer for what is typed (below; nil offers none),
  and `perform: { owner, choice, editor in … }` runs a pick.
  `OfferedSlashCommand` has `takesChoice`, `choices()` and `choice(otherwise:)` (bound to the owner and the editor held weakly, as `rule` is);
  `SlashCommandState.run(_:on:choosing:)` (and by name) runs a pick in `undoHistory.group(choice.step ?? stepName)`,
  false for a gone or opaque shape and for a command that takes no choice (`run(_:on:with:)` is false for a choice command).
  The list is `SlashChoicePicker` (SlashChoices.swift, headless, over a `CaretList` with `SlashCommandStyle.choiceMetrics`: 240 wide, rows 28 tall, 8 shown,
  "Choices" to VoiceOver), and `SlashCommandTyping.choices` is the open one, never together with `picker`, shown in the same `window`, anchored on the `/`.
  It opens when the name is done and for no other reason: Tab, Return or a click on the command in the names' list writes `/name ` (where a space follows the
  name already `complete` writes none and puts the caret after it) and opens it, and a whitespace typed after a complete name with nothing but whitespace after
  it opens it (`didType`); a click into an old line or typing after Escape does not.
  It asks `choices()` once, when it opens, and keeps the rows while it is open; the query is what is typed from the space to the line's end, trimmed,
  and an empty one lists every row in the command's order (and no `otherwise` row), else `FuzzyMatcher` ranks them (score, then the command's order),
  the matched letters semibold, and `otherwise`'s row (asked with what is typed, on every change of it) comes last, after the matches,
  unless some row is titled what was typed (a match of `FuzzyRanking.exact`, the compare the closed line's Return makes: case aside, spaces folded),
  and is lit where the best match is only a guess (`FuzzyRanking.typo` or under: `/is-a Reviewer` beside Review, `Line Order` beside Order Line),
  since what was typed is what's meant;
  none matching is that row alone, or "No matches" with nothing highlighted where it gives none, and an empty list with nothing typed is "None".
  With nothing typed the highlight is on the first `isPreferred` row, else the first; with something typed, the first row, the best match,
  or `otherwise`'s row where it is the only one or the rest are guesses.
  It closes (`SlashChoicePicker.Closing`) when the `/` and the name are not as they were or no whitespace follows the name (`nameChanged`) and when the
  selection is not a caret or the caret leaves the text from the space to the line's end (`caretLeft`, which is also what a line break typed in it does),
  and on Escape.
  Its keys are every caret list's, and `takesReturn()` is false while it is open, so Return, Tab and a click are the window's `pick:`,
  and `choose` takes the whole line (from the `/` to the line's end, not its break) out of the text as an edit of the person's, then runs the pick:
  it touches nothing of the view or itself after, since a pick may end this editing (as `/lock` does).
  With only a quiet row nothing is highlighted, the list takes no key and Return is a new line, which closes it.
  With the list closed, a plain Return on a choice command's line the shape offers runs the first row whose title is the typed text (folded as `FuzzyMatcher`
  folds: `FuzzyRanking.exact`), asking `choices()` once, at that Return; none, a new line (`otherwise` is the open list's alone:
  a closed line is never asked for it); only the `/name` of such a line is marked, never what follows it (marking the argument would ask for the rows at every
  keystroke).
  `listsChoices(at:)` says whether the line a location is on is a choice command's line the shape offers: where an `@` is a letter,
  since a pill would be an argument the command cannot take (the host asks it before opening the picker; Mentions does).

- A command line is typed for a target (`SlashTarget`, SlashTarget.swift): `.text(owner)`, a line of one shape's text, what every text view types for,
  `.selection(ids)`, the shapes selected (in selection order), which the command bar types for, or `.everything(ids)`, the bar with nothing selected:
  every shape on the board shown as Select All selects them (`document.shapes`, document order: arrows and what frames hold too),
  which the shapes' commands treat as a selection of them all (the owner's ask, 2026-10-25:
  "when you have nothing selected and you do a slash command i want you to be sort of acting as if you're selecting everything"),
  so `/color red` with nothing selected colors every shape on the board that holds a color, in one step; `shapes` lists them,
  `isText` tells a text's line from the bar's.
  Each command says how it acts on several shapes, its reach (`SlashReach`, SlashCommand.swift, said where it's registered,
  so nothing becomes plural without its author saying so): `.one` (listed only where the target is one shape: a `perform:`,
  `shapes:` or `choices:` command as written for one shape, since running one on each is no plural: `/move-near` on each of five lands them one by one,
  `/turn-into-subboard` on an outer frame first finds the inner one gone to the subboard's board), `.each` (run on each shape it reaches,
  in one transaction and one step: an `edit:` command by default, `reach: .one` keeping it to one,
  and a `perform:` with `reach: .each`) and `.together` (handed every shape it reaches, once: a declared command, whose rule and run take many,
  and the plural forms, `SlashCommand.together(_:argument:when:accepts:step:perform:)` over `[ShapeID]`,
  its `shapes:` form whose rule is asked with the shape and all the owners, and its `choices:` form whose rows and `otherwise` row are made for them all;
  static, so their closures never collide with a one-shape form's in a trailing closure).
  `ErasedSlashCommand` keeps only plural closures and the reach: below it nothing knows how many shapes a form was written for (a one-shape form is handed its
  one shape; an edit is one `transact` writing each shape in turn; a declared command `attempt(command, on: ids)`).
  `commands(for: SlashTarget)` is the one place a target's list is decided: for each shape of the target in order (gone or kept aside:
  skipped) the candidates of its kind whose `when` holds; a read-only shape offers nothing in its text,
  and in the selection only a declared command whose rule can act on it alone (`canPerform(_:on: [id])`, a try's too: Unlock on a locked shape,
  so no row there can only be refused); a command is its name, the shapes that offer it its reach (`OfferedSlashCommand.shapes`, in target order,
  with `targetCount`, `isPartial` and `reach`), and it's listed when the reach isn't empty (any of the shapes: the owner's call, 2026-10-24),
  a `.one` command only where the target has one shape (its shapes there to act on), a declared one while its rule can act on its reach (`canPerform(_:on:)`),
  or by `when` alone with `tries:`; two kinds' own commands of one name are one row whose parts (`OfferedSlashCommand.Part`) run each on its kind's shapes,
  in one step, unless either takes a shape or a choice or they take different arguments, when the name is left out; in the first shape's order,
  then what only later shapes offer, as each lists it.
  The list's row of a partial command says its reach after its hint, `type · 4 of 5`, and VoiceOver `is-a, takes type, acts on 4 of 5 shapes`
  (`SlashCommandStyle.detail(of:)`, `spoken(of:)`, `reach(_:of:)`); a text's line is never partial, so no row in a note changed.
  Running (`run(_:with:)`, `run(_:choosing:)`) is one undo step named as before, each part on the shapes of it still there, `when` not asked again,
  false with none left.
  The context menu keeps its own rule for a selection, only what every shape takes ([context menus](context-menus.md)): a menu shows what applies to all,
  unasked, where a typed command says what you want.

- A command about the bar's target as a whole, not about each of its shapes (`SelectionSlashCommand`, SelectionSlashCommands.swift;
  `registrar.selectionSlashCommand(_:)`, the `SelectionSlashCommands` point, keyed by name, its report line `/query → the command bar's target`;
  `check` refuses a name that can't be typed as one and a name a shape's command (`ShapeSlashCommands`) also has): a name, an `argument` hint,
  `waiting` (what VoiceOver hears while the bar waits: `/query`'s "Interpreting…", the words every host of words says),
  `when:` over the target and the editor (which targets offer it: `/query`'s says several shapes or everything, never one),
  `accepts:` (as a shape's command's by default) and `answer:`, asked with the target, what was typed and the editor,
  which hands back a `Task<SlashAnswer, Never>`, the work it takes time to do (`SlashAnswer.done`, or `.failed(words, remedy:)`);
  the task holds nothing that keeps the editor alive (what it needs taken at once, as `QueryTranslator` takes it, the editor weakly),
  so a file closed while it waits goes.
  One that makes something new says so (`makingNew()`: the engineering kit's five, StickyNotes' `/bulk-create`):
  with nothing selected (`.everything`) those are listed first of all, in plugin order, before what the shapes there offer,
  since with nothing picked out to act on, making the next thing is what `/` is for; for a selection they come where the others do.
  `commands(for:)` lists those whose `when` holds after what the shapes offer (but those that make something, with nothing selected),
  for the bar's targets alone (never `.text`), each an `OfferedSlashCommand` on every shape of the target there to act on,
  a read-only one too (it changes none of them by being offered), never partial, `reach` `.together`, `answersLater` true;
  `ErasedSlashCommand` keeps its `isOfferedFor`, `answer` and `waiting` (nil for a shape's command),
  and `OfferedSlashCommand` binds the answer to the target it was found for and the editor, weakly (`answering`).
  It is never run: `run(_:with:)` is false for one, and `SlashCommandState.answer(_:with:)` (and by name, `answer(_:for:with:)`) starts it,
  nil for any other command, arguments it doesn't accept or an editor gone; the caller cancels the task when it stops waiting.
  `SlashCommandTyping` hands one to its host in place of running it (`willAnswer(command, arguments)`, the line left in the text as typed; with no `willAnswer`,
  its line is text and Return as ever), and tells the host of every edit that isn't its own writing, and of a name it completed (`didEdit`:
  the bar reads off the line which command is typed, so `/` and Tab on a command about the board says the board at once).
  Shipped: QueryTranslation's `/query` ([queries](queries.md), [language models](language-models.md)).
  One that runs at once instead (`SelectionSlashCommand.atOnce(_:argument:step:when:accepts:run:)`,
  `step` the undo step it makes where its name isn't what a person calls what it does (the engineering kit's `/table` is "Add Table",
  `/database` "Create Database"; nil, the command's title), static, so its trailing closure never collides with the other form's;
  a `SelectionSlashCommand.Action`, `.answer` or `.run`, erased as `runAbout`, bound by `OfferedSlashCommand` to its target and the editor, weakly,
  as `acting`) isn't `answersLater`: the typing runs it as a shape's command (`willRun`, the bar closing first),
  and `run(_:with:)` runs it with the target it was found for, shapes or none (an empty board's `.everything([])`), in `undoHistory.group(stepName)`,
  none if it commits nothing (so the bar announces nothing then), false only for arguments it doesn't accept.
  Shipped: the engineering kit's `/table`, `/api`, `/class`, `/database` and `/type` ([engineering](engineering.md)) and StickyNotes' `/bulk-create`
  (`BulkCreate.swift`:
  `.atOnce`, offered for `.everything` on a board that can change, `editor.isBoardReadOnly`, and about that board, which the bar names; its `argument` hint "A,
  B, C"; it accepts text with at least one title between its commas, each trimmed, the empty ones left out, and no pill;
  its run makes a note a title, the size one put down by hand is (`registry.placementByHand(for:)`, `setting(TitleProperty.self, to:)`, its words empty)
  and hands them to the core to place later (`editor.placeLater`, [editor](editor.md)), each its top-left corner from where they go down:
  the first's middle there and the rest below it, 80 apart (`BulkCreateStyle.gap`, draw's normal gap,
  room for each title's pill above its note once zoomed out), or to its right in a row while ⌥ is held; one step, "Add Notes" ("Add Note" for one),
  all selected; VoiceOver hears "3 notes to place" as they wait; Selection's ⌥↩, Return with ⌥, puts them down with ⌥ as Return does without,
  and StickyNotes' key hint lists "⌥ Click or ⌥↩" for the Keyboard Shortcuts window; an undo, a redo, editing or any card shown, the bar included,
  lets them go).
  One that takes one choice from a list (`SelectionSlashCommand.choosing(_:argument:when:choices:perform:)`, static; an `Action.choose`,
  erased as `choicesAbout` and `chooseAbout`, bound by `OfferedSlashCommand` to its target and the editor weakly: `takesChoice` is true,
  `choices()` asks `choices` with the target and the editor, and its `accepts` is never true) opens the choices' list after its name as a shape's choice command
  does, and `SlashCommandState.run(_:choosing:)` runs a pick with the target it was found for, shapes or none (an empty board's),
  in `undoHistory.group(choice.step ?? stepName)`; there is no `otherwise` row.
  Shipped: Constraints' `/constrain` (answers later: words turned into a stored query, added to every container selected, a type,
  or the board shown) and `/unconstrain` (the target's own constraints and all: [constraints](constraints.md)).

- The command bar (`SlashBarPlugin`, SlashBar.swift and SlashBarTextView.swift; a plugin value of its own beside `SlashCommandsPlugin()`,
  so a list that has SlashCommands for Titles' or Locking's commands needs neither Keyboard nor Selection, which SlashCommands imports for it):
  `/` on the canvas (the command `.runSlashCommand`, "Run a Command", Keyboard's `KeyChord("/")`, `.whenIdle`: no press under way and nothing edited,
  so in a note being edited `/` is its text's own; a German keyboard's ⇧7, which types `/`, answers it too,
  since Keyboard takes ⇧ held with punctuation as what may have typed it) opens the bar while what it would type for offers a command its field can give what it
  takes (`SlashBar.canOpen(on:)`): the shapes selected, or with none every shape on the board (`target(for:)`, `.everything`,
  so an empty board with no command about the target lets the key pass, and with one, StickyNotes' `/bulk-create`, opens the bar for it alone);
  otherwise the key passes.
  `SlashBar` (`editor.slashBar`, a service) brings the shapes selected into view first if they aren't (`revealIfOffscreen`, as a nudge does),
  then shows a core card (`SlashBarCard`, `showsZoomedOut: true`, so it works among skeletons:
  [editor](editor.md)) hung from the shapes' bounds grown by the outline's standoff (`outlineGap` over the zoom where the camera is headed; none zoomed out,
  where outlines stand off nothing), so it sits 4 points under the selection's line, left edges together,
  or over the selection where there's no room below (the card's rule), 280 × 28 at every zoom (`SlashBarStyle`);
  opened on every shape it moves no camera and hangs from a rect at the top of the canvas's clear part, the bar's width, in the middle (`unobscuredViewport`,
  `SlashBarStyle.topInset` 8, so the bar is 12 points under it), where it stays (a commit moves it under nothing).
  Its view is `SlashBarView`: the field at its left and, at its right, what it acts on, quieter (one shape as VoiceOver calls it, its title else its kind;
  several, "5 shapes"; every shape, "All shapes", the bar "Command for all shapes", unless the command typed names the board it acts on,
  `SelectionSlashCommand.naming(everything:)`, which the bar reads off the line as it is edited (`SlashCommandTyping.typedCommand`) and says in the label and to
  VoiceOver, "Plans", "Command for Plans" (a card view says its own label as it changes: `CardAccessibilityLabeling`;
  Constraints' `/constrain` and `/unconstrain` do, by the board's name as a refusal names it); an empty board's none, nothing, the bar "Command").
  The field is the one a plugin gives (`SlashBarFields`, a point of the bar's own, `slash-bar`'s, at most one contribution, the report's `slash bar field`:
  `registrar.slashBarField(namesShapes:_:)`, a `SlashBarFieldMaker` made each time the bar opens for its target, handed `SlashBarFieldEvents` (`escape`, `left`,
  `emptied`, `willRun`) so a field of another plugin's closes the bar as the bar's own does, giving back a `SlashBarField`,
  its view and the `SlashCommandTyping` it hosts; nil leaves the bar its own, which opens only if the selection offers something it can type;
  `namesShapes` says a pill can name a shape, so the commands that take one are listed and `canOpen` counts them),
  shipped as Mentions' (`MentionSlashBarPlugin`, [mentions](mentions.md): its text, of one line,
  so `/move-to @Groceries` moves the selection into it as one block), else the bar's own (`SlashBarTextView`),
  which reads what's typed as text and names no shape (`SlashCommandTyping(over:target: .selection(shapes)…, takesShapes: false)`),
  so the commands that take one (`/move-to`, `/move-near`) aren't listed there.
  Either is set up alike (`SlashBarField.setUp`: one line, as Jump To's is, line breaks pasted as spaces, Return and line breaks inserting nothing, Tab `.host`,
  so with nothing to complete it does nothing (modal, as Jump To's palette), ⇧Tab closing an open list, substitutions and spelling off, "Command" to VoiceOver;
  the bar's font, `SlashBarField.font`) and has the keyboard; a `/` is typed into it as it opens, which opens the list a note's `/` opens,
  its rows counted where a command reaches fewer than all.
  Return runs as in a note (a highlighted command that takes nothing, once something is typed after the `/` or as the list's only row,
  so `/` and Return for every shape writes the first command, StickyNotes' `/bulk-create ` or the engineering kit's `/table `, and runs nothing;
  a whole line with the list closed; a pick of a choice); the typing's `willRun` closes the bar first,
  so the canvas has the keyboard back and the selection is kept, then the command runs on its reach in one step,
  and on the scheduler's next turn VoiceOver hears the step's name, ", on 3 of 5 shapes" after it where it reached fewer (`editor.announce`,
  `SlashBarStyle.acted`), only if the run changed the file (a refused move, or Edit Colors…, says nothing).
  A command that answers later keeps the bar open (`willAnswer`): the bar starts it (`commands.answer`), its line stays in the field,
  a small spinner takes the label's place (`SlashBarView.State`: `.acting`, `.waiting`, `.failed`) and VoiceOver hears the command's `waiting` words;
  `isWaiting` says so.
  Its answer: done, the bar closes (if what the command did, a selection changed, hasn't closed it); failed, the label's place says why (`failure`, `label`;
  tail-cut, its tooltip whole, up to `SlashBarStyle.failureShare` of the bar: `SlashBarStyle` is public with `labelFont` and `failureRoom`, the width in points,
  so a plugin's test measures the words it gives a failure against it) and VoiceOver hears it, the field still the person's, Return asking again.
  A failure one thing puts right, which isn't on the line, carries a `SlashRemedy` (`title`, `symbol`, `run`, `mended`): `/query`'s and `/constrain`'s
  "Needs an API key" has "Set up…", which opens Settings (`InterpretationStatus.answer`, [language models](language-models.md)).
  The bar then grows a line under the field (`SlashBarStyle.remedyHeight`, `editor.cardDidResize()`) with why and the button, the label saying what it acts on.
  Return is the button's while the line is as it was, since running it again would fail the same.
  Another window opening leaves the bar up, as its field stays its window's first responder.
  Once `mended` is posted the bar runs the line again by itself (`askAgain`), and again if it is posted while that waits (a second key pasted over a wrong one).
  An edit of the line, or a name completed in it (`didEdit`, `edited`), stops the wait and says again what it acts on;
  every way the bar closes stops it (the command's task cancelled, its answer dropped), and so does the editor going (the bar's `isolated deinit`).
  `SlashBarFieldEvents` carries `willAnswer` and `edited` beside `willRun`, which a field's maker hands its typing (Mentions' does).
  It closes, never acting on shapes it wasn't opened for: Escape with no list open (`onExit`; the first Escape closes the list), ⌘.
  (the card's own fallback), the `/` deleted (`onEmptied`), its field giving up the keyboard (`onLeave`: a click on the canvas, on the selection too,
  which is the card's own ground but takes the keyboard; the panel, Jump To, Find), the selection changing (`registrar.selectionChanged`),
  and every way a card closes (a press elsewhere, another board, an undo, editing, another card shown); `lastClosing` says why it closed last.
  While it's open a commit moves it under what it acts on as that is now (`documentDidSettle`, `editor.moveCard`).
  It keeps nothing per shape.
  Shipped right after `SlashCommandsPlugin()`, after Keyboard and Selection, whose points it fills, and its field, Mentions',
  right after `MentionsPlugin()` (opened on every shape, its `@` picker lists for no owners: near all of them is near nothing).

## Testing

- For slash commands, SlashCommandsTests use fixtures only (CanvasTesting's boxes, discs and cards, and chores' added `Flagged`; `Lamp`,
  a kind of the target's own that offers commands every way a kind can, its own and over the flag it holds, `LampsPlugin`;
  `CardCommandsPlugin(log:)` gives cards commands to type: `grow` and `width` edit, `log` and `ping` perform, `stack` takes one shape,
  a disc and no other (the log keeps what it ran with and what its rule was asked: the shape, the card and the editor),
  `wide` is offered only while the card is wide, `any` accepts even nothing; `ParkCommandPlugin(log:)` gives them `park`,
  which takes one shape of the kinds that hold shapes or own boards (with `CorralsPlugin()` and `PocketsPlugin()`) and whose rule admits all but the card,
  so it's the kinds that refuse a box; `PickedShapes` stands for a mention view's reader, giving the line's pills once something is typed after a name;
  `slashHarness` is an `EditorHarness` with the fixtures and `SlashCommandsPlugin()`): registration (every form of the sugar and the report's summary of each,
  a scope's by a property and by a capability, a kind's own command over a scope's, conflicts (in one scope, and in two scopes that reach one kind),
  the names refused, `ownerNotInstalled`, `unknownKind`), resolution (`commands(for:)`'s order, `when`, a shape gone, off the board,
  kept aside or read-only offering none, `step:` naming the step, `accepts` by default and given,
  an edit command in one transaction and one undo step named for it, a command's title in title case (`move-to-back` runs as "Move to Back"),
  a `perform` command, `run` false, and a command that takes one shape: accepted with one shape it admits and run with it, not with nothing, text,
  text and a shape, a shape and text, two shapes, one shape twice, a shape it refuses or one that's gone,
  `takesShape` and `admits` (false for a command that takes none), the rule asked with the shape the command was found for (two cards finding one command each
  their own), an `OfferedSlashCommand` kept after its editor is gone admitting nothing and keeping nothing alive, `when:` and `step:` as in the other forms;
  and one that names kinds: `admittedKinds` as the registry says, a box, a disc and another card refused though the rule would take them and the rule asked of
  corrals and pockets alone, the kinds asked of the registry once however many shapes find the command,
  a corral on another board admitted and one whose board went not), `SlashCommandLine`, `SlashArguments` and `SlashCommandPicker` headlessly (the line breaks,
  the rows and their ranking, each closing; and what the commands take, `slashArgumentListTests` in `ArgumentTests.swift`: a choice's row,
  its matched letters and detail, the best tier first and a name before an argument of its tier, the shapes from the host's search (`namedShapes`,
  Support.swift, standing for a mention view's, `SearchCount` counting its asks): one search a query,
  its first four offered to `stack` and to `point` (a fixture of ArgumentTests' own that takes any shape and logs what its rule is asked of),
  each shape's rows together, the box `stack` refuses and the fifth shape left out, the rule asked of the four alone,
  none without a host and none for a command that takes words, what keeps the list open past a space and what closes it, the choices asked once,
  a partial row's count; and typed, `slashArgumentPickTests`: Return, Tab and a click running a choice's row with its step, ↓ and ↑,
  Tab on a name still completing, a space kept while matching, the marks, a shape's row run with the shape, and a field that names no shape listing none),
  and the typing object over `SlashTextView`, an `EditingTextView` of the target's own that forwards to `SlashCommandTyping` as `MentionTextView` does,
  in an unshown window over a card being edited (`SlashSession`: `type`, `down`, `tab`, `returnKey(_:)`, `set(_:caret:)`, `list`, `rows`;
  its `SlashHost` is the card's editor, writing the text to the board and counting `commits`): where the list opens and where a slash is a slash,
  narrowing and closing, the substitutions off while it's open and back, completing, Return from the list (with nothing typed after the `/` completing the
  highlighted command, a row reached with ↓ and the caret back at the `/` alike, and a second Return running the line; the list's only row running at once,
  `FilledCommandPlugin`'s `filled` alone; a held Return, `KeyDriver.hold`, acting once: its repeats running nothing a press completed and picking nothing in the
  choices it opened) and on a whole line, what isn't a command being Return as ever, ⇧↩, the text's undo bringing the line back and the board's undo undoing the
  command by name, a box that commits on Return not committing, and the marks (`view.highlights`: the `/name` while the list lists a command,
  a line the shape offers with what it accepts in the lighter shade, the caret's line alone, none in a view that can't be written),
  and for a command that takes one shape: Return running it with one shape it admits (read from the line as the host's pill) and being Return as ever for
  anything else, the list's Return completing it with its space, the pill marked only when admitted, and `admittedShapes(at:)` (a `SlashShapeRule` on its line,
  on a later line and after a bracket; nil on a plain line, for a command that takes none, text, anything or a width, one not offered, no command,
  an `@` in the name, before the slash, past the end, on another line), and for `park` the rule's kinds, `rule` alone taking a box and `admits` not,
  Return running it with a corral's pill and not a box's, and the marks.
  MentionsTests' `slashTests` (`SlashFixturesPlugin(log:)`: `ping`, `near` (any shape, by `accepts`) and `stack` (one plate,
  by `shapes:`) and `shelve` (a plate or a token, by `kinds:`, but not the one called "Grocery List", by its rule), the last two together,
  so the command bar lists them for several jots, for jots, which are titled, so their list ends with Titles' `title`, and `ping` for briefs,
  which aren't) hold a mention text view hosting it in `EditedJot` and the panel's box in `MentionPanel`: the view's list and keys,
  a pill in a command line as a shape, the `@` picker's Return picking and a second running the line, `show(_:)` and the keyboard leaving closing the list,
  no hosting without an owner, a slash that is a slash where the shape offers nothing (the brief's box; every list there has Titles, so `SlashCommandsPlugin()`,
  and a text with an owner always hosts slash commands), and a box with `onCommit` not committing a command line;
  and on the line of `/stack` the `@` picker listing only plates, the empty query's Recent and Nearby (a nearer token left out,
  the token picked before not recent) and a typed query's matches (what only a token matches, "No matches"), everything on a plain line,
  a later line and `/near`'s, a plate picked there being the line's one shape (Return picks, a second runs it),
  and a token's pill put there some other way leaving the line text; on the line of `/shelve` the plates and tokens the rule admits,
  no endpoint though it's nearest and its rule would take it, and an endpoint's pill, or the refused plate's, put there leaving the line text;
  and `/gro` typed listing the shapes the `@` picker finds by that name on a plain line, each with the commands that take it (the token `shelve`'s,
  the plates `stack`'s and the one `shelve`'s rule admits `shelve`'s too, the endpoint no command's, nothing for `near`, which takes shapes by `accepts`),
  Return running the first with its shape, and `/list` the plate `shelve` refuses with `stack` alone (`slashBarFieldTests` the same for three jots in the bar,
  run on all three).
  A plugin list with Titles, Locking or Reordering needs `SlashCommandsPlugin()` (the examples' report has it) (LockingTests' `lockingHarness` and TitlesTests'
  `titleEditor` have it, and so do `mentionPlugins` and every other target's list with `TitlesPlugin()`):
  `lockSlashTests` hold `/lock` offered only where a shape can be locked and isn't, run as one step named "Lock",
  and `/unlock` for a selection of locked shapes, and TitlesTests' `titleSlashTests` `/title` offered on the kinds that keep a title (not on a box,
  nor on a card titled only by derivation) and not accepted with nothing typed, run as one step named "Title" that undo takes back,
  a pill in the line as "@Label", and Titles refused without SlashCommands.
  CompositionTests' `slashCommandsShippedTests` type `/lock` into an arrow's label (the list is `lock`, `is-a` and `color`; Return is a new line before it,
  the line goes and the label keeps `keep\n`, Undo Lock is followed by the typing; `/` and Return with nothing typed writing `/lock` there and locking nothing,
  editing going on, until a second Return) and `/lock` and `/title` into a note's editor in the app's canvas view (a slash mid-line is a slash;
  on a new line it lists `title`, `lock`, `private`, `is-a`, `color`, `move-to`, `move-near`, `create-frame`, `create-subboard` and Reordering's four;
  Return locks the note, ends editing and takes the line out, and Undo Lock is followed by the typing; `/title Groceries` names it, editing goes on,
  and Undo Title is followed by the typing, while `/title ` alone is a new line; `/create-frame` puts a frame around it, editing over and the frame selected,
  Undo Create Frame followed by the typing, and `/create-subboard` takes it onto a new subboard's board, editing over, the board shown staying;
  `/idea` lists `is-a Idea`, `move-near Idea` and `send-behind Idea` (Reordering's, not `bring-in-front-of`: the note is in front already),
  Return makes the note an Idea in one Add Type step, and typed again it lists the note's rows alone, the first of which Return runs, a move;
  and on 10,000 notes, a type and three frames, a key after `/` in a note under `slashKeyBudget` (60 ms of the thread's CPU, debug build;
  some 25) and the first in the bar for every shape under `slashEverythingKeyBudget` (1.5 s; some 570, what `/move-to`'s rule costs for a block of every shape,
  for a frame among the best four)), and the registry report (`ShippedTests`) pins `slash-commands`, Titles' `/title → every shape holding title`,
  Locking's `/lock /unlock → every shape holding locked`, Publishing's `/public /private → every shape holding private`,
  Types' `/is-a → every shape holding is`, Colors' `/color → every shape holding color`, Subboards'
  `/turn-into-subboard → every shape that can turn into subboard` Moving's `/move-to /move-near → every shape with a box`,
  `frame-slash /create-frame → every shape with a box`, `subboard-slash /create-subboard → every shape with a box` and Reordering's
  `/bring-to-front /send-to-back /bring-in-front-of /send-behind → every shape painted in document order`;
  Moving's commands typed in a note are `movingShippedTests`' ([moving](moving.md)), Reordering's are ExamplesTests' (over boxes and corrals:
  the list on a selection, `/bring-to-front` and `/send-to-back` each a step named as Arrange's item,
  `/bring-in-front-of` and `/send-behind` for a selection and in a shape's text, in one step each, taking one shape and nothing else,
  and the shapes each admits: what's above, never an arrow, not what a corral holds, not below a held shape's corral, one of the shapes past it being enough),
  and the core's two `RestackingTests`', and `/is-a` typed in a note and in an arrow's label `typesShippedTests`' ([types](types.md));
  TypesTests' `isACommandTests` hold it over memos (offered where `is` is held, taking one type, what it admits, run as "Add Type" and undone,
  nothing on a read-only shape).
- Targets are held by `slashTargetTests` (`TargetTests.swift`, with fixtures of its own beside `CardCommandsPlugin`'s: `heap` and `tag` (every box's) together,
  `nudge-each` on each, a card's own `turn-on` beside the lamp's, `pick-two` a choice of the card's own and the lamp's,
  `pick-all` a choice together whose rows are made for the owners, `spread` declared ("Spread Out",
  needing a card 100 wide that can change) and `/spread-try` its try, `thaw` declared on frozen shapes, with CanvasTesting's `FreezingPlugin()`):
  a selection of one listing what its text lists, on it, none partial, a frozen card's text nothing and its selection `thaw` alone; a mixed selection's order,
  reaches, counts, and `when` narrowing one; `.one` commands left out of a target of two; an edit in one transaction and one step,
  a perform on each once a shape, a command together handed its reach once in target order;
  a declared command over its reach and a read-only shape reached only by a rule that acts on it alone, a try by `when` alone;
  two kinds' own commands of one name as one row in one step, two choice commands of one name left out;
  a choice together's rows asked for the owners when asked and a pick on all; a shape gone between finding and running;
  the selection's list kept (`recordsRead`, debug builds); a partial row's detail and spoken words;
  and a line typed for the selection over `SlashTextView`'s `target:` init in an unshown window (its list counted,
  `willRun` told before a command runs and before a pick, `takesShapes: false` leaving `stack` out of the list, the marks and Return).
- A command a plugin declared, typed as one (`SlashCommand(_:command:when:tries:)`), is held by `slashDeclaredCommandTests` (`DeclaredCommandTests.swift`,
  a declared command of the target's own over cards): offered while the command can act on the shape and not otherwise, no arguments taken,
  run on the shape and its step named as the command is; with `tries`, offered by `when` alone and run where the command can't act;
  one for a command no plugin claims not offered.
- A command that names the board it acts on with nothing selected is held with `BoardNamingPlugin()` (SlashCommandsTests' Support.swift: `tidy`, "Plans";
  the label and VoiceOver's "Command for Plans" while it is typed, "All shapes" after, "2 shapes" for a selection),
  and CompositionTests' `slashBarShippedTests` hold `/constrain`'s.
- A choice command is held with `ChoicePlugin(log:)` (SlashCommandsTests' Support.swift): `pick` lists Alpha, Beta (preferred,
  its own step "Pick Beta") and Gamma (a group of its own, with a symbol and a detail), `pick-else` lists Phone,
  One and Red Panda and offers a row for any text but "nope" that no row is titled, `pick-none` lists nothing,
  `pick-wide` is offered only while the card is wide; a pick widens the card by one, and `CommandLog.choicesAsked` counts the asks.
  ChoiceTests' `slashChoiceListTests` (the opening: Tab, Return, a click and a typed space; narrowing and its matches; the line between groups; the highlight;
  "No matches" and "None"; asked once per open), `slashChoicePickTests` (Return, Tab and a click run at once, once, the line gone,
  the step named by the row else the command, the text's undo and the board's apart, `otherwise`'s row: the only one and highlighted where nothing matches,
  the arrows leaving it nowhere, last after the matches with the best match highlighted and Return, Tab and a click on a row picking each,
  gone where a row is titled what was typed in any case or spacing, none with nothing typed, following the typed text;
  a gone shape) and `slashChoiceClosingTests` (Escape, the caret, a line break, the space or the name deleted, the arrows, `when` and read-only,
  the substitutions, the closed line typed whole, in any case and spacing, never asked for `otherwise`'s row, its marks, `listsChoices(at:)`).
- A command about the target that takes a choice is held with `TakePlugin(log:)` (SlashCommandsTests' Support.swift: `take`, offered with nothing selected,
  an empty board too, and for one shape; `TakeLog` keeps the targets its rows were asked for and each pick):
  `slashBarTests`' case where the bar opens on an empty board, `/take` and Tab completing it with its space and opening its rows, asked with the target,
  Return picking the first row, closing the bar and running with the target and the row in one step named for the row ("Take First"),
  and on one shape the second row (the step the command's, "Take"), `takesChoice` and `accepts` false.
- A command about the target that runs at once is held with `NowPlugin(log:)` (Support.swift: `stamp`, `.atOnce`, offered for `.everything` alone,
  an empty board's too, taking words and putting a disc down each run; `NowLog` keeps the target, what was typed and whether the bar was still open as it ran):
  `slashBarTests`' case on an empty board (the bar opening for it, its label empty and VoiceOver's "Command",
  Return closing the bar before it runs with `.everything([])` and the words, one step named "Stamp", not listed for a selection,
  listed last for every shape with "All shapes").
  What makes something new is held with `MakingPlugin()` (Support.swift: `mint` and `press`, `makingNew()`, between `sort` and `count`, which aren't):
  `slashTargetTests`' order for an empty board, every shape, a selection and a text's line,
  and `slashBarTests`' `/` and Return writing `/mint` and running nothing, the label the board's as it's written (`mint` is named for a board with no name,
  so the label is empty and VoiceOver hears "Command").
  CompositionTests' `bulkCreateShippedTests` hold StickyNotes' `/bulk-create` on the shipped list:
  on an empty board the bar's one row (`bulk-create (A, B, C)`), the line's Return leaving three titled notes waiting (commas split, spaces trimmed,
  an empty value left out; "3 notes to place" heard), the column from the pointer and ⌥'s row, a click putting them down where they were drawn,
  titled with empty words, all selected, one "Add Notes" Undo takes back; by the keys alone (the block in the middle of the view,
  Return putting the column there, ⌥↩ a row, Escape dropping them); listed first with nothing selected and not for a selection,
  only commas or nothing typed not accepted, one title one note ("1 note to place").
- Every shape and commands about the target are held by `slashTargetTests`' last cases (`AskPlugin(log:)` in Support.swift: `ask`, which takes words,
  says "Asking", is offered on several shapes or every shape and never one, and whose task waits for the answer a test hands it, `AskLog`,
  or for its cancellation): `.everything` listing what a selection of them all lists and then `ask`, never in a text's line or a selection of one,
  on every shape of the target, a frozen one too, never partial; `run` refusing it, `answer` starting it with the target and what was typed,
  words it doesn't take starting nothing, its failure and its cancellation (`slashRegistrationTests`: its report line, a second claim to the name,
  a shape's command of the name, a name that can't be typed).
- The bar is held by `slashBarTests` (`BarTests.swift`: a `CanvasView` in an unshown window, the fixtures with Keyboard, Selection, Freezing,
  Pockets and the bar, `TargetCommandsPlugin` and `Reached` shared with the target tests from `Support.swift`, and `AskPlugin` where a test adds it):
  opening (under the outline, left edges together, 280 × 28, the field with the keyboard and its `/`, no step; passing on an empty board with nothing selected,
  a disc that offers nothing, a card edited; ⇧7; an offscreen selection revealed and the bar staying through the glide; with nothing selected,
  every shape on the board, at the top of the clear part in the middle, the camera where it was, "All shapes", a command run on them all and announced counted),
  a command that answers later (the bar waiting with its line and a spinner, "Asking" heard, done closing it; failed, the words in the label's place and heard,
  an edit saying again what it acts on, Return asking again; failed with a remedy, its line and button, Return pressing it, put right asking again by itself,
  an edit or closing ending that; Escape, the selection changing and an edit each stopping the wait), the list (counted, narrowing,
  Tab completing, a choice's rows, the marks, `stack` left out), running (Return on the reach in one step, the bar gone first, the canvas with the keyboard,
  the selection kept, the step announced; with nothing typed, Return completing the first row for every shape and running nothing, held too,
  a second running the line; a whole line, a pick, a partial run announced with its count), closing (Escape twice, ⌘., the `/` deleted, a press off it,
  a press on the selection as the canvas takes the keyboard, the selection changing, another board, an undo, another card, another view),
  keys it has no use for (Tab with nothing to complete, ⇧Tab, letters typed reaching no shortcut),
  following a commit and going over the selection at the window's bottom, zoomed out, a frozen card's `thaw`, VoiceOver's names, the walk (`/` in,
  Escape twice out, `KeyWalk`), and the Keyboard Shortcuts row and the report's line.
  MentionsTests' `slashBarFieldTests` hold Mentions' field (`SlashBarFieldTests.swift`, the bar over Mentions' fixtures with `SlashFixturesPlugin`'s `stack` and
  `shelve`, which act together): three jots listing what takes a shape and one what its text lists,
  `/stack @` listing the plates nearest the three's middle first and a second Return running it on all three, the bar gone first,
  none of the three listed where any shape is, `/shelve @`'s kinds and rule, a pasted pill the command doesn't take leaving the line text and a pasted line
  break a space, one line's Return, Escape and the `/` deleted, and without it the bar's own field.
  CompositionTests' `slashBarShippedTests` hold it on the shipped list: a note's list and `/color` picked from it,
  a frame turned into a subboard holding what it held, a locked note's lone `unlock` run by Return on its `/`,
  `/` and Return with nothing typed writing `/bulk-create ` for every note and `/turn-into-subboard` on a frame and running neither until a second Return,
  three notes moved into a frame by `/move-to @` (the titled frames and subboards that take all three, nearest first, not a frame too small; one block 40 in,
  one step, Undo Move), two beside Milk by `/move-near`, two onto a subboard's board (the window going after them, both selected there,
  and Undo Move showing the board it was made on), two notes and the arrow between them (`move-to · 2 of 3`, the arrow going with its ends),
  three notes framed by `/frame`'s `create-frame` (one step, Create Frame, the frame selected),
  two notes and the arrow between them taken onto a new subboard's board by `/create-subboard` (`2 of 3`, the subboard at their top-left corner, selected,
  the board shown staying), and a note being edited keeping its own `/`.
