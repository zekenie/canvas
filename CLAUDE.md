# Infinite Canvas

Native macOS infinite canvas (an AppKit document app, SwiftUI windows around an AppKit canvas), built from compiled-in plugins.

## How these instructions load

This file holds only what every task needs. The rest is by topic, one per subsystem, listed in the [map](#map) below: a short card in `.claude/rules/`, and behind it the whole text in `docs/topics/` under the same name. A card's `paths:` frontmatter names its subsystem's sources and tests: Claude Code puts the card in context when Claude opens a matching file, and not otherwise. The card says what the area is, the few rules that break things when missed, and where the text is. Before planning or changing anything in an area, read its card, then search its text for the names you're changing (`grep -n finishing docs/topics/undo.md` prints the lines that say it; `sed -n` reads round them). Never read a whole one: the largest is over 300,000 characters. `docs/plugin-system.md` is the long-form guide with the examples; each card links its sections.

Keep it that way: a change to a subsystem updates its text in the same commit, and its card where a rule there changed; a card stays under 2,500 characters, its `paths:` aside, and the text starts each sentence on a line of its own, no line over 160 characters, so a search prints only what it hits (the lint holds the lengths, this file's 17,000 characters too, and every link, path and name in the map); a new subsystem gets both files (a card without `paths:` loads in every session) and a line in the map, its name and a few words, as every request carries the map and the card says the rest; only what every task needs goes in this file.

## Build and test

- `mise tasks` lists the repository's commands and `mise run TASK` runs one (`mise.toml`): each task runs the script these docs name, which stays the way to do it, so the commands below work without mise. A new script, or a new mode of `build.sh`, gets its task in the same commit ([build](.claude/rules/build.md)).
- `python3 scripts/lint.py` (`mise run lint`) checks in about a second the rules a line of text can show broken, and says what to do instead: run it after an edit, as every build and test run stops at it first. What it holds, and what it leaves to you, is in [build](docs/topics/build.md#the-lint).
- `./build.sh && open build/InfiniteCanvas.app` builds the app with `swiftc` directly (SwiftPM is broken with this machine's Command Line Tools) and opens it. In a linked git worktree the build is a copy of the app, an app of its own to macOS ("Infinite Canvas (<worktree>)", its own preferences): a board file opens in the main checkout's build unless it's opened with `open -a build/InfiniteCanvas.app <file>` ([build](.claude/rules/build.md)). A build audits the module graph first (`./build.sh audit` does only that), and `./build.sh graph`, `dot` and `api <Module>` read it. `./build.sh bench` runs the benchmarks against their budgets: [benchmarks](.claude/rules/benchmarks.md).
- `./test.sh` builds every module but the app (debug) and runs the test executables, leaving out those unchanged since they passed. `./test.sh TypesTests MentionsTests` builds and runs only those: iterate with the targets a change reaches, and run the whole suite before landing. `TEST_FILTER=substring ./test.sh` runs the matching tests, and fails if none match. Every `Suite` a test target declares must be passed to `runTests` in its `main.swift`; test.sh fails otherwise. Its other settings, and how a time budget is measured: [testing](docs/topics/testing.md#running-the-tests).
- If the build fails with "this SDK is not supported by the compiler", a stale newer SDK is being picked. Prefix the command with `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`.
- Sources compile in Swift 6 language mode. Keep them free of warnings (build.sh passes `-warnings-as-errors`).

## Rules for every change

Read `docs/plugin-system.md` first; it's the guide to the plugin system, with the examples.

- `Canvas` (the core) knows no particular shape or concern (its one tool is Hand), and must stay that way. A concern like validity is declared by a plugin (an `ExtensionPoint` in its own module) and other plugins opt in; if the core seems to need to know about one, add a generic extension point instead.
- `Package.swift` is the module graph, a target a line, each tagged `// layer:`, and the list of what ships. Modules sit on three rungs, each importing only from its own rung and those below it: core (the canvas and plain libraries), platform (what every shape gets, whatever its kind) and product (the verticals: nothing imports one, so none knows another). A platform module also has a [role](docs/plugin-system.md#roles), from the bottom up surface, engine, trait, agent command or action, and uses its own role and those below it, but that surfaces and engines use each other and only a product uses an action. An engine knows no meaning a trait owns: the module that owns it gives it, through the engine's points. No plugin imports the window (CanvasUI), the app imports no plugin ([host slots](.claude/rules/host-slots.md)), and no module writes another's kind, tool, plugin, property, channel or edge type id as a literal without depending on it. The audit refuses what breaks the graph: read [build](.claude/rules/build.md) before adding a module, a part of one or an import.
- A plugin's face on kinds it doesn't define (an adornment, a mark, a section, a rule, a shape's menu item or slash command) says which kinds by their opt-in, as data: `registrar.forShapes(holding: P.self)` (the property its feature adds), `forShapes(adopting:)` (a capability), or `forEveryShape` for what every shape has by its nature, never a feature kinds opt into; the registry resolves the scope, names it in its report and refuses a face with none ([plugins and kinds](.claude/rules/plugins-and-kinds.md)).
- Change documents only with `editor.transact`, and name the step a user would call it (`transact("Name")`, `undoHistory.group("Name")` around several). A body that throws commits nothing and opens no step, and the error comes out untyped. Tools see `Pointer` values, never `NSEvent`; timers go through `editor.scheduler`. Model positions are world units; overlay sizes (handles, outlines, hit margins) are view points, divided by `zoom` in world space.
- Conform to `ShapeDefinition` (and capabilities), `Tool`, `Session`, `EditorService`, `MentionScope`, `TransformChannel` and any extension point that implements `check` or `summary` in an extension: only there does the compiler flag a near miss on a defaulted requirement ([plugins and kinds](.claude/rules/plugins-and-kinds.md)).
- A frame costs what's in view and what changed, never the whole board: per-frame code goes through `editor.paintOrder(in:)`, and a service keeps per-shape state and redoes only the shapes a commit's `ChangeSet` names ([drawing](.claude/rules/drawing.md)); `./build.sh bench` holds the budgets.
- What boards store (a kind's props, an added property's value, a file's) grows freely: a new member with a default, or a new enum case, takes nothing else. Rename, remove, or change the type, default or meaning of a member boards already hold, and add one step at the end of its `migrations` (a kind or a key called something else: its `formerly`): `./test.sh CompositionTests` prints the line, and writes the records in `Fixtures/schemas` that go in with the change ([boards on disk](.claude/rules/boards-on-disk.md)).
- A change to `canvas draw`, `canvas query` or `canvas calculate`, their messages or the shipped kinds changes the canvas skill (`.claude/skills/canvas`) too, and one to the query words, edge types or the `--ask` prompt changes `docs/query-language.md`: SkillTests and QueryPromptTests hold them together ([command line](.claude/rules/command-line.md), [queries](.claude/rules/queries.md)).
- Arrows mirror tldraw's arc arrows: check tldraw before changing arrow behavior and call out any intentional deviation, and never regenerate the proof-of-concept fixtures from the app to make a change pass ([arrows](.claude/rules/arrows.md)).
- UI constants live in each module's `@MainActor` style enum (`Style`, `ArrowStyle`, `NoteStyle`, ...), a kind's skeleton's beside its full look's. The core's are internal: a plugin goes by `editor.drawsSkeletons`, never the zoom it switches at ([drawing](.claude/rules/drawing.md)). Pure geometry (Geometry, `ArrowGeometry`) is nonisolated, so its constants live on those types.
- Never print, log or write the Anthropic, TypeSafe or OpenAI API key ([language models](.claude/rules/language-models.md), [decision models](.claude/rules/decision-models.md), [embedding models](.claude/rules/embedding-models.md)).
- Anything a click acts on is reached and done with keys alone, walked in reading order with an exact way back, named for VoiceOver, and tested by a key walk: read the twelve principles in [keyboard navigation](docs/topics/keyboard-navigation.md#the-principles) before adding a face, an adornment, a button, a control, a list or a key.
- A commit that lands on main carries its session's record and names it in a `Session:` trailer: land by the [history](.claude/skills/history/SKILL.md) skill. The message still says why on its own; the record is the evidence behind it. Nothing from a user's report (the names, words or data on a board they sent a picture of, say) is committed, in the record, the message, the code or the tests: [take it out first](.claude/skills/history/SKILL.md#a-users-report), as the repository is public.

## Tests

Read [testing](.claude/rules/testing.md) before writing a test, and the Testing section of the subsystem's topic file. In every test:

- Never touch the user's pasteboard: give the plugin a private one ([clipboard](.claude/rules/clipboard.md)).
- Never use the app's socket: a test listens on its own (`temporarySocketPath()`, TestKit) ([command line](.claude/rules/command-line.md)).
- Never reach the network or run the person's Claude Code: only the live tests do (the type sync's, `--ask`'s, formulas from words' and a rule's sentence made into a formula), when asked, and every other test that builds the shipped list passes `model: ScriptedLanguageModel()` and gets a `ScriptedDecisionModel` and a hashing `ScriptedEmbeddingModel` unless it passes one (ShippedTesting's `ShippedPlugins`; the list itself won't load for a test without three models and a pasteboard of its own: [language models](.claude/rules/language-models.md), [decision models](.claude/rules/decision-models.md), [embedding models](.claude/rules/embedding-models.md), [build](.claude/rules/build.md)).
- Close the `BoardDocument`s the test edits ([testing](.claude/rules/testing.md)).

Screen capture isn't permitted here: tests draw into bitmaps, and what a drawing change costs on screen is seen only in the app on screen ([testing](.claude/rules/testing.md)).

## Map

Each name is a card's, `.claude/rules/NAME.md`, and its text's, `docs/topics/NAME.md`. Each topic file starts with what it covers, the topics it touches, and its sections of the guide.

**Workflow**
- build: the repository's commands as tasks
- benchmarks: what `./build.sh bench` measures, and every budget
- testing: the headless harness, views in unshown windows, the board documents a test closes
- rooms: evals that give nobody a task
- context-evals: what a change to Claude's instructions or tools does to whole threads
- [history](.claude/skills/history/SKILL.md): each landed session's record in `history/sessions/`

**The core** (Canvas and Geometry, and the window, CanvasUI)
- plugins-and-kinds: plugin values and the frozen registry
- kits: a named set of the shipped plugins a file turns on or off as one
- properties-and-schemas: property lists
- shape-references: values that bind or name other shapes
- editor: what `CanvasEditor` lends every plugin
- editing: editing in place
- undo: steps, groups and coalescing, `DocumentDelta`, one history across boards
- boards-in-a-file: `CanvasFile`, board revisions, the delete cascade, `transact(on:)`
- containers: shapes holding shapes on a board
- boards-on-disk: `BoardDocument` and `BoardCodec`
- drawing: what a frame may cost, the dot grid, skeletons, previews, the minimap
- accessibility: what VoiceOver hears of the canvas
- quick-look: a board file's preview and thumbnail in the Finder

**Core libraries**
- host-slots: what a window puts around its canvas, from plugins
- text-editing: `EditingTextView`, spelling settings and the caret list
- fuzzy-matching: `FuzzyMatcher`, the matcher every list ranks typed text with
- palette: the color math

**Platform**, surfaces (a part of the window that other modules add to)
- keyboard-navigation: the principles every surface meets
- keyboard: shortcuts and chords, how a key reaches the canvas, the menu bar
- selection: the select tool, handles and resizing, opening, Back, faces
- detail-panel: sections, tabs, status lines, headers, bindings, text boxes, list rows
- table-of-contents: rows, marks, nesting, sections
- adornments: pills, chips and tabs on shapes
- context-menus: a shape's items, the canvas's items
- slash-commands: commands typed on a line of a shape's text, and the command bar
- find: ⌘F
- full-page: a shape opened to fill the window, its parts in a list

**Platform**, engines (work that other modules ask for)
- topology: edges and edge types
- queries: the query language, what a query sees and where it runs
- formulas: a value worked out from other shapes, as a spreadsheet works one out
- drawings: what a program drew, kept by name in the file
- placing: where a box of shapes lands
- neighbors: hovering a shape lights what's a step away, X keeps it lit, and ⌘ numbers it to go there
- language-models: the model plugins ask, its two ways of signing in to Claude
- decision-models: the model plugins ask yes-or-no questions of, with a probability each
- embedding-models: the model plugins turn text into vectors with
- prose-maps: which words of a text say which part of a lower-level text

**Platform**, traits (something any shape can have)
- validation: rules and issues
- titles: named and derived titles, the pill and the looks other plugins give it
- locking: locked shapes, read-only, the chip, `/lock`
- grouping: shapes grouped, selected as one
- scheduling: a shape in a time slot on a day's hours
- publishing: shapes public by default
- connections: ports, channels
- mentions: mentions in text
- boards: opening boards, Enclosing Board, what a board is called
- transform: turning a shape into another kind
- types: a note that holds a JSON Schema is a type, named by its title
- constraints: what a place accepts
- colors: the color a shape of a kind that opted in holds
- relationships: what an arrow between two notes of a relationship type means
- language-rules: rules in English on types
- line-rows: rows written a line each, any kind's
- references: a pill that stands for a public shape

**Platform**, agent commands (what answers an agent at the command line)
- command-line: `canvas`, the wire, `CommandServer`, Automation's commands
- checkpoints: an agent going back to where a turn of its began
- highlights: an agent pointing something out: `canvas highlight`, its styles

**Platform**, actions (something you do; only a product uses one: Clipboard, to read the pasteboard, and Moving, to take drops)
- clipboard: cut, copy and paste
- jump-to: ⌘K, a palette that goes to a shape by its title and where it is
- moving: `/move-to` and `/move-near`, and dropping onto a card
- snapping: what a drag, and a resize, snaps to, and its guides
- Reordering (`Examples/`) has no file of its own: Arrange is in context-menus, its slash commands in slash-commands.

**Skills** the app carries for agents
- digest: the canvas-digest skill, the render layer
- ingest: the canvas-ingest skill
- pull-requests: the canvas-pr skill, a pull request drawn as a diff of its contracts, and its eval

**Product** (the verticals, the kinds)
- arrows: tldraw's arc arrows, their labels and binding rules
- subboards: a card that owns a board, its description
- frames: a region that holds shapes, the Frame tool, and Create Frame
- inboxes: a column things are put in to be sorted later
- engineering: the engineering kit
- github: the GitHub kit, pull requests, stacks, repositories and searches as cards
- calendars: the Calendar kit, a file for a day, a week or a sprint with its meetings on it
- prompts: the Prompt kit, a skill, its files and the prompts that try it
- Sticky notes have no file of their own: editing holds a note's editor against its render, and the files of what notes opt into hold the rest.
