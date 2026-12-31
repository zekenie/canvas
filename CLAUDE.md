# Infinite Canvas

Native macOS infinite canvas (an AppKit document app, SwiftUI windows around an AppKit canvas), built from compiled-in plugins.

## How these instructions load

This file holds only what every task needs. The rest is by topic, one per subsystem, listed in the [map](#map) below: a short card in `.claude/rules/`, and behind it the whole text in `docs/topics/` under the same name. A card's `paths:` frontmatter names its subsystem's sources and tests: Claude Code puts the card in context when Claude opens a matching file, and not otherwise. The card says what the area is, the few rules that break things when missed, and where the text is. Before planning or changing anything in an area, read its card, then search its text for the names you're changing (`grep -n finishing docs/topics/undo.md` prints the lines that say it; `sed -n` reads round them). Never read a whole one: the largest is over 300,000 characters. `docs/plugin-system.md` is the long-form guide with the examples; each card links its sections.

Keep it that way: a change to a subsystem updates its text in the same commit, and its card where a rule there changed; a card stays under 2,500 characters, its `paths:` aside, and the text starts each sentence on a line of its own, no line over 160 characters, so a search prints only what it hits (the lint holds the lengths, and every link and path); a new subsystem gets both files (a card without `paths:` loads in every session) and a line in the map, its name and a few words, as every request carries the map and the card says the rest; only what every task needs goes in this file.

## Build and test

- `mise tasks` lists the repository's commands and `mise run TASK` runs one (`mise.toml`): each task runs the script these docs name, which stays the way to do it, so the commands below work without mise. A new script, or a new mode of `build.sh`, gets its task in the same commit ([build](.claude/rules/build.md)).
- `python3 scripts/lint.py` (`mise run lint`) checks in about a second the rules a line of text can show broken, and says what to do instead: run it after an edit, as every build and test run stops at it first. What it holds, and what it leaves to you, is in [build](docs/topics/build.md#the-lint).
- `./build.sh && open build/InfiniteCanvas.app` builds the app with `swiftc` directly (SwiftPM is broken with this machine's Command Line Tools) and opens it. In a linked git worktree the build is a copy of the app, an app of its own to macOS ("Infinite Canvas (<worktree>)", its own preferences): a board file opens in the main checkout's build unless it's opened with `open -a build/InfiniteCanvas.app <file>` ([build](.claude/rules/build.md)). Every mode but `agents` audits the module graph first (`./build.sh audit` does only that); `./build.sh agents DIR` puts together the skills the app carries for agents, and `canvas install` puts them where agents read them, and `./build.sh graph`, `dot` and `api <Module>` read the graph: how it builds, and what the audit refuses, in [build](.claude/rules/build.md). `./build.sh bench` runs the benchmarks against their budgets: [benchmarks](.claude/rules/benchmarks.md).
- `./test.sh` builds every module but the app (debug, `-D DEBUG`) and runs the test executables, as many at once as there are cores (`TEST_JOBS=N`), the longest first, one that took long as several processes each running a share of its suites (TestKit's `TEST_SHARD`), printing each one's output whole, in order. One that passed isn't run again while it and what it reads are as they were then (they're named at the end; `TEST_ALL=1` runs them). `./test.sh TypesTests MentionsTests` builds and runs only those: iterate with the targets a change reaches, and run the whole suite before landing. `TEST_FILTER=substring ./test.sh` runs the matching tests, and fails if none match. `TEST_UI_MENUS=1` adds the tests that open real (on-screen) menus, and runs the executables one at a time. Run by hand, a test executable takes `TEST_TIMES=1` (each test's seconds, on standard error). A time budget in a test measures the test thread's CPU time (TestKit's `threadCPUTime`), never the wall clock, which counts whatever else the machine runs; that time is about half again as long with every core busy, so test.sh runs the tests that measure it after the rest, as many at once as half the machine's performance cores. Every `Suite` a test target declares must be passed to `runTests` in its `main.swift`; test.sh fails otherwise.
- If the build fails with "this SDK is not supported by the compiler", a stale newer SDK is being picked. Prefix the command with `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`.
- Sources compile in Swift 6 language mode. Keep them free of warnings (build.sh passes `-warnings-as-errors`).

## Rules for every change

Read `docs/plugin-system.md` first; it's the guide to the plugin system, with the examples.

- `Canvas` (the core) knows no particular shape or concern (its one tool is Hand), and must stay that way. A concern like validity is declared by a plugin (an `ExtensionPoint` in its own module) and other plugins opt in; if the core seems to need to know about one, add a generic extension point instead.
- `Package.swift` is the module graph, a target a line, each tagged `// layer:`, and the list of what ships (the plugins the product is made of, in order, each made by its name), and the audit refuses a cycle, an edge the layers or the roles don't allow, imports that aren't exactly a module's declared dependencies, and a module writing another module's kind, tool, plugin, property, channel or edge type id as a literal without depending on it. Modules sit on three rungs, each importing only from its own rung and those below it: core (the canvas and plain libraries: Geometry, Canvas, DrawScript, QueryLanguage, TextEditing, FuzzyMatching, Palette, Chrome and the wire, CanvasRPC; and its private modules, which no plugin may import: the window, the app and the command line, `// layer: core private`), platform (what every shape gets, whatever its kind) and product (the verticals, shapes that hold something of their own: arrows, notes, subboards, frames and the engineering kit; nothing imports one, so none knows another). A platform line also says its module's [role](docs/plugin-system.md#roles) (`// layer: platform trait`), from the bottom up a surface (a part of the window that other modules add to: DetailPanel), an engine (work that other modules ask for: Queries, Draw), a trait (something any shape can have: Titles, Locking), an agent command (what answers an agent at the command line) or an action (something you do: Jump To, Moving): a module uses its own role and those below it, but that surfaces and engines use each other and only a product uses an action; within a role the graph having no cycle says which way an edge goes. An engine knows no meaning a trait owns: a word in a language is given by the module that owns its meaning, as a plugin value of its own, through the engine's points; when the owner sits below the engine, the engine's module gives it. No module joins two others, and none imports the plugins to list them: shipping a plugin is its line in `Package.swift`'s table. A large module is in parts, folders of its directory with a table of their own in `Package.swift` (Types: nine), and a part names only what is in the parts its line says it uses: the build type-checks each with those sources alone. Plugins can't import CanvasUI, and the app imports no plugin: what a host takes of a plugin's goes through [host slots](.claude/rules/host-slots.md). Read [build](.claude/rules/build.md) before adding a module or an import.
- A plugin's face on kinds it doesn't define (an adornment, a mark, a section, a rule, a shape's menu item or slash command) says which kinds by their opt-in, as data: `registrar.forShapes(holding: P.self)` (the property its feature adds), `forShapes(adopting:)` (a capability), or `forEveryShape` for what every shape has by its nature, never a feature kinds opt into; the registry resolves the scope, names it in its report and refuses a face with none ([plugins and kinds](.claude/rules/plugins-and-kinds.md)).
- Change documents only with `editor.transact`, and name the step a user would call it (`transact("Name")`, `undoHistory.group("Name")` around several). A body that throws commits nothing and opens no step, and the error comes out untyped. Tools see `Pointer` values, never `NSEvent`; timers go through `editor.scheduler`. Model positions are world units; overlay sizes (handles, outlines, hit margins) are view points, divided by `zoom` in world space.
- Conform to `ShapeDefinition` (and capabilities), `Tool`, `Session`, `EditorService`, `MentionScope`, `TransformChannel` and any extension point that implements `check` or `summary` in an extension: only there does the compiler flag a near miss on a defaulted requirement ([plugins and kinds](.claude/rules/plugins-and-kinds.md)).
- A frame costs what's in view and what changed, never the whole board: per-frame code goes through `editor.paintOrder(in:)`, and a service keeps per-shape state and redoes only the shapes a commit's `ChangeSet` names ([drawing](.claude/rules/drawing.md)); `./build.sh bench` holds the budgets.
- What boards store (a kind's props, an added property's value, a file's) grows freely: a new member with a default, or a new enum case, takes nothing else. Rename, remove, or change the type, default or meaning of a member boards already hold, and add one step at the end of its `migrations` (a kind or a key called something else: its `formerly`): `./test.sh CompositionTests` prints the line, and writes the records in `Fixtures/schemas` that go in with the change ([boards on disk](.claude/rules/boards-on-disk.md)).
- A change to `canvas draw`, `canvas query` or `canvas calculate`, their messages, the shipped kinds, the query words or edge types, or the `--ask` prompt changes the canvas skill (`.claude/skills/canvas`) too: SkillTests and QueryPromptTests hold them together ([command line](.claude/rules/command-line.md), [queries](.claude/rules/queries.md)).
- Arrows mirror tldraw's arc arrows: check tldraw before changing arrow behavior and call out any intentional deviation, and never regenerate the proof-of-concept fixtures from the app to make a change pass ([arrows](.claude/rules/arrows.md)).
- UI constants live in each module's `@MainActor` style enum (`Style`, `ArrowStyle`, `NoteStyle`, `TypesStyle`, ...), a kind's skeleton's beside its full look's (`NoteStyle.skeletonFill`, `SubboardStyle.skeletonBorderWidth`, `ReferenceStyle.skeletonFill`, `ArrowStyle.skeletonLineWidth`). The core's are internal (`Style.skeletonZoom`, `Style.skeleton`, `Style.skeletonText`, `Style.drawingPad`): a plugin goes by `editor.drawsSkeletons`, never the number, and one that simplifies further farther out reads `context.zoom`. Pure geometry (Geometry, `ArrowGeometry`) is nonisolated, so its constants live on those types.
- Never print, log or write the Anthropic, TypeSafe or OpenAI API key ([language models](.claude/rules/language-models.md), [decision models](.claude/rules/decision-models.md), [embedding models](.claude/rules/embedding-models.md)).
- Anything a click acts on is reached and done with keys alone, walked in reading order with an exact way back, named for VoiceOver, and tested by a key walk: read the twelve principles in [keyboard navigation](docs/topics/keyboard-navigation.md#the-principles) before adding a face, an adornment, a button, a control, a list or a key.
- A commit that lands on main carries its session's record: `python3 .claude/skills/history/condense.py --self` writes this session's record to `history/sessions/<record>/` (its transcript, condensed, and its plan files); the commit adds that directory and names it in a `Session: history/sessions/<record>/` trailer, above `Co-Authored-By` (`python3 scripts/lint.py --landing` checks it before main moves). The message still says why on its own; the record is the evidence behind it ([history](.claude/skills/history/SKILL.md)). Nothing from a user's report (the names, words or data on a board they sent a picture of, say) is committed, in the record, the message, the code or the tests: [take it out first](.claude/skills/history/SKILL.md#a-users-report), as the repository is public.

## Tests

Read [testing](.claude/rules/testing.md) before writing a test, and the Testing section of the subsystem's topic file. In every test:

- Never touch the user's pasteboard: give the plugin a private one ([clipboard](.claude/rules/clipboard.md)).
- Never use the app's socket: a test listens on its own (`temporarySocketPath()`, TestKit) ([command line](.claude/rules/command-line.md)).
- Never reach the network or run the person's Claude Code: only the live tests do (the type sync's, `--ask`'s, formulas from words' and a rule's sentence made into a formula), when asked, and every other test that builds the shipped list passes `model: ScriptedLanguageModel()` and gets a `ScriptedDecisionModel` and a hashing `ScriptedEmbeddingModel` unless it passes one (ShippedTesting's `ShippedPlugins`; the list itself won't load for a test without three models and a pasteboard of its own: [language models](.claude/rules/language-models.md), [decision models](.claude/rules/decision-models.md), [embedding models](.claude/rules/embedding-models.md), [build](.claude/rules/build.md)).
- Close the `BoardDocument`s the test edits ([testing](.claude/rules/testing.md)).

Screen capture isn't permitted here: tests draw into bitmaps, and what a drawing change costs on screen is seen only in the app on screen ([testing](.claude/rules/testing.md)).

## Map

Each topic file starts with what it covers, the topics it touches, and its sections of the guide.

**Workflow**
- [build](.claude/rules/build.md): the repository's commands as tasks
- [benchmarks](.claude/rules/benchmarks.md): what `./build.sh bench` measures, and every budget
- [testing](.claude/rules/testing.md): the headless harness, views in unshown windows, the board documents a test closes
- [rooms](.claude/rules/rooms.md): evals that give nobody a task
- [context evals](.claude/rules/context-evals.md): what a change to Claude's instructions or tools does to whole threads
- [history](.claude/skills/history/SKILL.md): each landed session's record in `history/sessions/`

**The core** (Canvas and Geometry, and the window, CanvasUI)
- [plugins and kinds](.claude/rules/plugins-and-kinds.md): plugin values and the frozen registry
- [kits](.claude/rules/kits.md): a named set of the shipped plugins a file turns on or off as one
- [properties and schemas](.claude/rules/properties-and-schemas.md): property lists
- [shape references](.claude/rules/shape-references.md): values that bind or name other shapes
- [editor](.claude/rules/editor.md): what `CanvasEditor` lends every plugin
- [editing](.claude/rules/editing.md): editing in place
- [undo](.claude/rules/undo.md): steps, groups and coalescing, `DocumentDelta`, one history across boards
- [boards in a file](.claude/rules/boards-in-a-file.md): `CanvasFile`, board revisions, the delete cascade, `transact(on:)`
- [containers](.claude/rules/containers.md): shapes holding shapes on a board
- [boards on disk](.claude/rules/boards-on-disk.md): `BoardDocument` and `BoardCodec`
- [drawing](.claude/rules/drawing.md): what a frame may cost, the dot grid, skeletons, previews, the minimap
- [accessibility](.claude/rules/accessibility.md): what VoiceOver hears of the canvas
- [Quick Look](.claude/rules/quick-look.md): a board file's preview and thumbnail in the Finder

**Core libraries**
- [host slots](.claude/rules/host-slots.md): what a window puts around its canvas, from plugins
- [text editing](.claude/rules/text-editing.md): `EditingTextView`, spelling settings and the caret list
- [fuzzy matching](.claude/rules/fuzzy-matching.md): `FuzzyMatcher`, the matcher every list ranks typed text with
- [palette](.claude/rules/palette.md): the color math

**Platform**, surfaces (a part of the window that other modules add to)
- [keyboard navigation](.claude/rules/keyboard-navigation.md): the principles every surface meets
- [keyboard](.claude/rules/keyboard.md): shortcuts and chords, how a key reaches the canvas, the menu bar
- [selection](.claude/rules/selection.md): the select tool, handles and resizing, opening, Back, faces
- [detail panel](.claude/rules/detail-panel.md): sections, tabs, status lines, headers, bindings, text boxes, list rows
- [table of contents](.claude/rules/table-of-contents.md): rows, marks, nesting, sections
- [adornments](.claude/rules/adornments.md): pills, chips and tabs on shapes
- [context menus](.claude/rules/context-menus.md): a shape's items, the canvas's items
- [slash commands](.claude/rules/slash-commands.md): commands typed on a line of a shape's text, and the command bar
- [find](.claude/rules/find.md): ⌘F
- [full page](.claude/rules/full-page.md): a shape opened to fill the window, its parts in a list

**Platform**, engines (work that other modules ask for)
- [topology](.claude/rules/topology.md): edges and edge types
- [queries](.claude/rules/queries.md): the query language, what a query sees and where it runs
- [formulas](.claude/rules/formulas.md): a value worked out from other shapes, as a spreadsheet works one out
- [drawings](.claude/rules/drawings.md): what a program drew, kept by name in the file
- [placing](.claude/rules/placing.md): where a box of shapes lands
- [neighbors](.claude/rules/neighbors.md): hovering a shape lights what's a step away, X keeps it lit, and ⌘ numbers it to go there
- [language models](.claude/rules/language-models.md): the model plugins ask, its two ways of signing in to Claude
- [decision models](.claude/rules/decision-models.md): the model plugins ask yes-or-no questions of, with a probability each
- [embedding models](.claude/rules/embedding-models.md): the model plugins turn text into vectors with
- [prose maps](.claude/rules/prose-maps.md): which words of a text say which part of a lower-level text

**Platform**, traits (something any shape can have)
- [validation](.claude/rules/validation.md): rules and issues
- [titles](.claude/rules/titles.md): named and derived titles, the pill and the looks other plugins give it
- [locking](.claude/rules/locking.md): locked shapes, read-only, the chip, `/lock`
- [grouping](.claude/rules/grouping.md): shapes grouped, selected as one
- [scheduling](.claude/rules/scheduling.md): a shape in a time slot on a day's hours
- [publishing](.claude/rules/publishing.md): shapes public by default
- [connections](.claude/rules/connections.md): ports, channels
- [mentions](.claude/rules/mentions.md): mentions in text
- [boards](.claude/rules/boards.md): opening boards, Enclosing Board, what a board is called
- [transform](.claude/rules/transform.md): turning a shape into another kind
- [types](.claude/rules/types.md): a note that holds a JSON Schema is a type, named by its title
- [constraints](.claude/rules/constraints.md): what a place accepts
- [colors](.claude/rules/colors.md): the color a shape of a kind that opted in holds
- [relationships](.claude/rules/relationships.md): what an arrow between two notes of a relationship type means
- [language rules](.claude/rules/language-rules.md): rules in English on types
- [line rows](.claude/rules/line-rows.md): rows written a line each, any kind's
- [references](.claude/rules/references.md): a pill that stands for a public shape

**Platform**, agent commands (what answers an agent at the command line)
- [command line](.claude/rules/command-line.md): `canvas`, the wire, `CommandServer`, Automation's commands
- [checkpoints](.claude/rules/checkpoints.md): an agent going back to where a turn of its began
- [highlights](.claude/rules/highlights.md): an agent pointing something out: `canvas highlight`, its styles

**Platform**, actions (something you do; only a product uses one: Clipboard, to read the pasteboard, and Moving, to take drops)
- [clipboard](.claude/rules/clipboard.md): cut, copy and paste
- [jump to](.claude/rules/jump-to.md): ⌘K, a palette that goes to a shape by its title and where it is
- [moving](.claude/rules/moving.md): `/move-to` and `/move-near`, and dropping onto a card
- [snapping](.claude/rules/snapping.md): what a drag, and a resize, snaps to, and its guides
- Reordering (`Examples/`) has no file of its own: Arrange is in [context menus](.claude/rules/context-menus.md), its slash commands in [slash commands](.claude/rules/slash-commands.md).

**Skills** the app carries for agents
- [digest](.claude/rules/digest.md): the canvas-digest skill, the render layer
- [ingest](.claude/rules/ingest.md): the canvas-ingest skill
- [pull requests](.claude/rules/pull-requests.md): the canvas-pr skill, a pull request drawn as a diff of its contracts, and its eval

**Product** (the verticals, the kinds)
- [arrows](.claude/rules/arrows.md): tldraw's arc arrows, their labels and binding rules
- [subboards](.claude/rules/subboards.md): a card that owns a board, its description
- [frames](.claude/rules/frames.md): a region that holds shapes, the Frame tool, and Create Frame
- [engineering](.claude/rules/engineering.md): the engineering kit
- [GitHub](.claude/rules/github.md): the GitHub kit, pull requests, stacks, repositories and searches as cards
- [calendars](.claude/rules/calendars.md): the Calendar kit, a file for a day, a week or a sprint with its meetings on it
- [prompts](.claude/rules/prompts.md): the Prompt kit, a skill, its files and the prompts that try it
- Sticky notes have no file of their own: [editing](.claude/rules/editing.md) holds a note's editor against its render, and the files of what notes opt into hold the rest.
