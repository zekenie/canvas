# Building, the module graph and the audit

The repository's commands as tasks (`mise.toml`); how `build.sh` builds and runs, and which app a build is to macOS (a worktree's is a copy of the app,
an app of its own); what `Package.swift` declares, the layers and what each may import; what ships and how the product is made of it;
the parts a large module is split into and how the build holds them apart; and what the audit refuses.

Related: [benchmarks](benchmarks.md), [testing](testing.md), [plugins and kinds](plugins-and-kinds.md), [host slots](host-slots.md),
[Quick Look](quick-look.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The module graph](../plugin-system.md#the-module-graph),
[Horizontal and vertical](../plugin-system.md#horizontal-and-vertical).

## Building

- **The tasks** (`mise.toml`, for mise: `brew install mise`): the repository's commands in one place.
  `mise tasks` lists them, `mise run TASK` runs one and `mise run TASK --help` says what it takes; the file's header says how to write one.
  A task never does a script's work itself, so a session without mise, a test and another script run the same thing.
  The file holds nothing that needs `mise trust`, so `mise tasks` works in a checkout no one has run mise in, and no tools:
  pinned ones would put mise's `python3` and `node` in place of the system's in every task (`/usr/bin/python3` is the 3.9 the skills' Python is written for).
  Worktrees sit inside the main checkout (`.claude/worktrees/`), and mise reads every `mise.toml` above the folder it runs in,
  so in a worktree cut before the file landed it would run the main checkout's tasks in the main checkout: every task but `ingest` depends on a hidden `guard`,
  which refuses that.
  A worktree with a file of its own still takes a task its file lacks from the main checkout's, and runs it there:
  bring the worktree up to date with main before running a task main has added since.
  A task that calls Claude asks before it does anything, a build included (mise asks only once a task's dependencies have run,
  so the live tests build in their `run`); `mise run --yes TASK` answers, which an agent passes only for a run the person asked for.
  So does a task that has Jev asked, by its script or by the test app checking a board it draws: the language rules' prototype and evals,
  `eval:rules` and the `eval:rules:` tasks ([decision models](decision-models.md)).
  `eval:query` asks Claude with the key saved in Settings, or what is connected there with `QUERY_VIA=settings`, `eval:formulas` the same with
  `FORMULA_VIA=settings`
  ([formulas](formulas.md#words)), `eval:type-sync` through the key ([language models](language-models.md)).
  `ingest` runs the main checkout's `ingest` on the main checkout (its HEAD, lens and settings), as it is, from any checkout,
  since from a worktree it would draw through that worktree's own build, an app that isn't the one running ([ingest](ingest.md)).
  `skill:kinds` writes the canvas skill's `reference/kinds.md` and the digest tool's `kinds.json` and `kinds.answer.json` from `canvas kinds` (the test that
  holds them byte for byte, with `CANVAS_WRITE_KIND_PAGES=1`: [command line](command-line.md)), and `skill:lens-fixtures` canvas-ingest's lens fixtures,
  the default lens's graph documents (the test that holds them, with `CANVAS_WRITE_INGEST_LENS=1`: [ingest](ingest.md)).
  `agents:install` installs the checkout's own build, so from a worktree it points `canvas` and Claude Code's plugin at that worktree's app until the main
  checkout's runs it again.
- `./build.sh && open build/InfiniteCanvas.app`.
  It calls `swiftc` directly and wraps the binary in an `.app`, because SwiftPM (`swift build`) is broken with this machine's Command Line Tools.
  Each module is compiled with only its dependency closure on `-I`, as many at once as there are cores (`BUILD_JOBS=N`),
  each once its dependencies are built (interfaces first, then the longest jobs by what each took the last time it did something,
  `build/<config>/<Module>/.<job>.took`, so the test targets' long compiles start first), and only when what it's built from changed: its sources, its command,
  its dependencies' `.swiftmodule`s.
  `BUILD_TIMES=1` ends a build with each job that took a tenth of a second or more, slowest first, and when it began: where the build's time went.
  `./build.sh tests TARGET...` builds only those test executables, what they're made of and the command line (which tests run), as `./test.sh TARGET...` does.
  A module's `.swiftmodule` is a job of its own (function bodies skipped, as in the job swiftc splits off itself),
  so what imports it starts compiling long before its code is done, and in release other modules can't inline its functions whatever cross-module optimization
  makes of them (nothing is `@inlinable`, and the benchmarks measured no difference).
  A module's code compiles to an object per source at fixed paths (through an output file map), so the same inputs make the same bytes,
  and what comes out the same isn't replaced: an edit inside a function recompiles only its module and links the executables again,
  and a touch or a checkout that changes nothing links nothing.
  Every source of a module compiles each time the module does, in debug as in release,
  so whatever was edited, a build links only what was compiled against the sources and the interfaces as they are.
  In release a module compiles whole (`-wmo`, `-num-threads 4`); in debug in batches of about 40 sources (`BATCH_SOURCES`), all at once,
  each a process of its own that reads every module imported, and an executable's module for the debugger in a job beside them.
  Batches cost a quarter more CPU on a build from nothing and save time where a module is large:
  `./build.sh tests CompositionTests` after an edit to one of its 238 sources takes 33 s, and 61 with the module compiled whole.
  Debug was incremental for a while (`-incremental`): the Swift driver compiled only what its records of the last build said an edit reached.
  The records leave things out, so stale objects were linked, and tests crashed, or misread memory, until `build/debug` was deleted.
  They miss a type whose own words are as they were, though its layout isn't: a stored property gets its type from another type's method or typealias,
  or an associated type is worked out in an extension, and that changed; what uses the type kept its old layout, in other modules too.
  They miss what the compiler takes from inside one source's functions into another's code: the type behind a `some` result
  (`AddedValues.keys` came to return a sorted array, and Canvas's tests died), and whether a `didSet` reads `oldValue`.
  In a checkout copied with its `build` folder they miss everything: they name an imported module by its absolute path,
  so the copy watched the other checkout's modules (`-disable-incremental-imports` goes by the same path).
  What an edit costs, and cost incrementally, each the whole command's time: CompositionTests after one in its sources 33 s (32),
  TypesTests 25 to 29 (23), and every test after one inside a function of `Canvas` 29 (23), after a public method added to `TypeIndex` 65 (43),
  and after one added to `CanvasEditor` 122 (102 to 112); a build from nothing takes 126 s (145).
  A checkout can be copied with its `build` folder, dates kept (`cp -cRp`), and builds on from there.
  Each link has `SDKROOT` set to the SDK it's compiled against: the linker marks what it makes with an SDK's version, SDKROOT's, else the newest installed
  whatever `-sdk` says, and macOS gives an app what's new in the SDK it's marked with (`otool -l <binary> | grep -A4 BUILD_VERSION` reads it).
  Marked 27.0 by a leftover beta SDK and run on macOS 27.3, every selectable text in the panel became a Tab stop that ⇧Tab couldn't leave.
  In debug an executable's object job emits its module too, which its link hands the debugger (`-add_ast_path`), as a one-step `swiftc -g` does.
  A build fails, saying so, if a module's sources change while it builds (an interface and an object from different edits would link).
  Builds of one configuration wait for each other (`build/.debug.lock`), and however build.sh or test.sh ends (^C, a TERM), what it started stops with it.
  The app bundle's files change only when they do: macOS checks each new executable the first time it runs (about 0.3 s each, one at a time).
  A build that changed any of them touches the bundle, since macOS reads a bundle again (its Info.plist, its icon) only when the bundle's own date moves,
  which replacing the files in it doesn't: the main checkout's build, older than the icon, kept the generic icon in the Dock after a build had added it.
  The app carries its command line, `canvas` (`Contents/Helpers/canvas`; `build/canvas` links to it): with the app open, `build/canvas help`.
  It carries the skills for agents too (`Contents/Resources/agents`, below).
  It carries its Quick Look extensions too (`Contents/PlugIns`: `QuickLookPreview.appex` and `QuickLookThumbnail.appex`, both the executable the app carries,
  linked to start in `NSExtensionMain`, each with an Info.plist `build.sh` writes and signed ad hoc with the sandbox entitlement Quick Look requires, in a copy,
  so what didn't change isn't replaced; [Quick Look](quick-look.md)).
  A build that changed the bundle, and a checkout's first, also unregisters the copies of the app whose folders are gone (a removed worktree's build stays
  registered with macOS, and when Quick Look is handed that one's extensions, a board file shows as JSON),
  and its own bundle where macOS has it as another app (below), which takes a second; a build that changed nothing skips it.
- **The icon** (`Contents/Resources/AppIcon.icns`, the Info.plist's `CFBundleIconFile`) is copied from `Icon/AppIcon.icns`,
  made ahead of time by `python3 Icon/tools/icon.py build` from `Icon/AppIcon.svg` and `Icon/AppIcon-small.svg` (the same picture redrawn for 16 points,
  32 pixels on a Retina screen) with headless Chrome, which no build should need: change an SVG, run that, commit all three.
  Every copy of the app carries the same icon.
  Board files wear it too: the board type's declaration names it as its badge (`UTTypeIcons`, `UTTypeIconBadgeName`),
  and macOS draws its own document page with the icon on it and BOARD under it (`UTTypeIconText`); without one a board took public.json's icon,
  a plain page (`CFBundleTypeIconSystemGenerated` doesn't help, since the parent type's icon wins over it;
  an `UTTypeIconFile` or `CFBundleTypeIconFile` of the app icon makes a file look like the app),
  and a board's Quick Look thumbnail ([Quick Look](quick-look.md)) still shows in its place wherever the Finder draws one.
  It's a plain .icns drawn on macOS 26's own shape (an 824-point body on the 1024 canvas, continuous corners of radius 211, the system's shadow,
  all traced from Finder's and Notes' icons), which macOS shows as drawn; an icon off that shape is shrunk onto a gray plate,
  and so are a plain .icns's 1x 16 and 32 pixel images whatever their shape, so the .icns has none and macOS scales the Retina ones down.
  Dark, clear and tinted versions need an Icon Composer file, which only Xcode's `actool` compiles, so there are none ([Icon/README.md](../../Icon/README.md)).
- **The skills for agents** (`Contents/Resources/agents`), put together by `./build.sh agents DIR` (a mode of its own, which the app build calls,
  so a test runs it without building the app; it compiles and audits nothing, and empties DIR first only if DIR is an agents folder this build made,
  the `infinite-canvas` marketplace with a `build-id` at its root, refusing any other folder with files in it, someone's own marketplace checkout included;
  an empty DIR and `/` are refused).
  The folder is a Claude Code plugin marketplace: `.claude-plugin/marketplace.json` (name `infinite-canvas`, an owner, one plugin, `canvas`, at `./canvas`),
  `canvas/.claude-plugin/plugin.json` (it and the marketplace's entry say the build id as `version`: Claude Code may keep a versioned cache of a plugin,
  so each build must be another version), and `canvas/skills/<skill>/` for each skill in `AGENT_SKILLS` (build.sh, near its top: `canvas`,
  `canvas-digest`, `canvas-github`, `canvas-ingest` and `canvas-pr`; a listed skill whose `.claude/skills/<name>/SKILL.md` is missing stops the build,
  saying which).
  Each is a copy of its folder in `.claude/skills` without the paths in `AGENT_SKILL_LEFT_OUT` (canvas-digest's `tool/test`),
  without dotfiles and Python's caches (`canvas-ingest/examples/*/.canvas` stays, one folder under an example and no deeper:
  an example repository keeps its settings and lens there as every repository does, [ingest](ingest.md);
  a `.canvas` anywhere else in the skills goes with the other dotfiles, AgentsTests' "keeps a .canvas folder only in canvas-ingest's examples"),
  plus a `build-id` file.
  Claude Code names the plugin's skills `canvas:canvas`, `canvas:canvas-digest`, so they never hide a project's own skill of the same name (it ranks personal
  skills above project skills, and this repository has skills of these names); whether Claude Code reads a plugin of a local marketplace in place or from a
  versioned cache of its own is not established (its binary mentions the cache), so `canvas install` refreshes the marketplace and updates the plugin on every
  run ([command line](command-line.md)).
  `canvas install` ([command line](command-line.md)) copies the same skills into `~/.agents/skills`,
  where agents that follow the Agent Skills standard (agentskills.io) look.
  The skills say `canvas`, never `build/canvas` (but for the one sentence in the canvas skill that says where `canvas` is),
  true in the bundle and in this repository; SkillTests (`every skill the app carries …`) hold each shipped skill to the standard (the frontmatter `name` is its
  folder's, at most 64 letters, digits and hyphens; the description at most 1,024 characters;
  SKILL.md under 500 lines) and AgentsTests (CanvasCLITests) hold the folder.
- **The build id** (`build_id` in build.sh): the git commit (12 characters), and, if the tree has changes,
  `-dirty-` and 8 characters of a hash of `git status` and `git diff HEAD` (`unknown` with no git);
  the hash covers the files git doesn't track and doesn't ignore by their contents too (`git ls-files -o --exclude-standard`),
  and git runs with `--no-optional-locks`.
  The app carries it as `InfiniteCanvasBuild` in its Info.plist (`canvas status` and `describe` say it: [command line](command-line.md)),
  the agents folder as `build-id` at its root and in each skill, and a copy `canvas install` makes keeps it in its marker.
  The build's last line says it.
- **Which app a build is.**
  A checkout's build is the app: `com.example.InfiniteCanvas`, "Infinite Canvas", which owns board files (`LSHandlerRank` `Owner`) and exports their type.
  A linked git worktree's build (its `git rev-parse --git-dir` isn't its `--git-common-dir`) is a copy of the app, an app of its own to macOS:
  `com.example.InfiniteCanvas.worktree.<name>`, "Infinite Canvas (<name>)", the name what git calls the worktree (its folder in the repository's `worktrees`,
  which no two share; what an identifier can't hold becomes a hyphen), with board files claimed as an `Alternate`:
  it opens them (`open -a <worktree>/build/InfiniteCanvas.app <file>`, Open With, a drag onto it), and a double-click, or `open <file>`, opens the app.
  The build's last line says which it built.
  A clone is no copy, nor is a folder with no git: either builds the app (macOS offers no app under `/private/tmp`, for a file or by its identifier,
  so a clone in a scratchpad doesn't compete; one elsewhere would).
  - Why: every checkout's build was the one app once, and of several registered under one identifier macOS opens whichever it picks,
    by no rule that was found (`osascript -e 'POSIX path of (path to application id "com.example.InfiniteCanvas")'` says which):
    board files opened in an old build in some worktree.
    Having each build unregister the others was turned down: opening a copy registers it again.
  - What macOS does with the two, traced with bundles in a namespace of their own (nothing documents it):
    of an owner and an alternate that have each been opened, the owner opens the file, whichever was opened or registered last and whether the alternate imports
    or exports the type; an app only registered (`lsregister -f`) and never opened loses to one that was opened, whatever their ranks,
    so with the app unregistered or never opened a copy opens board files.
    `NSWorkspace.shared.urlForApplication(toOpen:)` answers without opening anything.
  - The same in every copy: the types' identifiers, which the sources spell (the board's, the pasteboard's, the mention text's, the table of contents' rows'),
    so files, the pasteboard and drags pass between copies.
    The app exports the two it declares; a copy imports the board's (`UTImportedTypeDeclarations`), so the app's declaration is the one macOS goes by,
    and exports the rows' as the app does: the sources make it with `UTType(exportedAs:)`,
    which in an app that only imports it logs `Type … was expected to be exported in the Info.plist …, but it was imported instead` at each launch (the type
    works all the same).
    And what's kept by path, not by identifier: the Anthropic key ([language models](language-models.md)),
    the TypeSafe key ([decision models](decision-models.md)), the OpenAI key and the embedding vectors file,
    `embedding-vectors.bin` ([embedding models](embedding-models.md)), which a copy reads and Settings in any copy writes (a copy appends to the vectors file,
    which every copy reads), and the command line's socket ([command line](command-line.md)): `canvas` reaches whichever app took the socket first,
    the app's or a copy's, as it did (a second app gives up; `CANVAS_SOCKET`, a path of at most 103 bytes, gives one its own).
  - A copy's own, by its identifier: its preferences (`UserDefaults.standard`: the view memory, the spelling settings, and AppKit's,
    window frames among them) and its Open Recent (below), so a worktree's build starts with none of the app's;
    its Quick Look extensions' identifiers and their containers ([Quick Look](quick-look.md)).
    `~/Library/Preferences/<identifier>.plist` and the containers stay when the worktree is removed.
    The app's menu says the bundle's name (`CFBundleName`, which `canvas status` says too); the Finder calls every copy InfiniteCanvas, its file's name.
  - A worktree's build from before this, registered as the app, is still picked from until it's rebuilt with this or unregistered.
    A build that finds its own bundle registered under another identifier unregisters it (`forget_copies_gone`;
    until a rebuilt bundle is opened macOS keeps what it registered), and opening it registers what it is.
    By hand: `lsregister -u <worktree>/build/InfiniteCanvas.app`.
- **The same app from build to build.**
  macOS takes code for an app by what the app's signature asks of it, its designated requirement.
  `build.sh` signs the app's executable ad hoc and has it ask for the app's identifier alone (`designated => identifier "com.example.InfiniteCanvas"`,
  a copy's its own; `codesign -d -r- build/InfiniteCanvas.app` prints it), in a copy, so what didn't change isn't replaced.
  - Why: the linker signs what it links too, and has it ask for that one build, by its hash, so every build was another app.
    `sharedfilelistd`, which keeps Open Recent, holds an app's list for the app it was made for, and empties it when another asks for it:
    each new build, once opened, had nothing in Open Recent.
    It logs each list it empties ("verification of … as owner failed, remove all items"):
    `/usr/bin/log show --last 5m --predicate 'process == "sharedfilelistd"'` (`log` alone is a command of zsh's own).
  - It checks an app that's running against its file too, when the app notes a document it opened, and empties the list when they differ,
    as they do once a build has replaced the file.
    It looks for the file where the one that's running is now, so a build doesn't write over that one:
    it moves it aside, to `build/.running`, and each build of the app deletes the ones there that nothing runs (`lsof`).
    `open` still finds the app that's running.
  - An identifier is a name: any program on this Mac can sign itself with it and be taken for the app.
    A certificate would ask for more, and every Mac that builds the app would need one in its keychain.

## The module graph and the audit

- `Package.swift` is the module graph: one target per line, each tagged `// layer:`, and a platform module's with its role too (`// layer: platform trait`).
  Its header lists the rungs and what each may use (core, platform and product, below in Layers, and the core's private modules; and testsupport and test,
  which say what kind of target a line is): the app, a private module of the core, uses the core (the window, CanvasUI, among it) and names no plugin,
  and so does an executable the app carries, an app extension macOS runs on its own (`// layer: core private of InfiniteCanvas`: CanvasQuickLook, Quick Look's).
  Before the targets is the table of what ships (below, What ships), and a line may end `+ shipped`.
  A test target named after a module, `<M>Tests`, may use only M, what M uses, testsupport modules and the window,
  and so may one named after a plugin of M that says so, `// layer: test of M` (ArrowPortsTests, of Arrows; TitleQueriesTests, of Titles);
  an `of` on any line but a test's and a private executable's is refused, and an extension's names the app itself, `// layer: core private of InfiniteCanvas`.
  Non-test modules live in `Sources/X`, or `Examples/X` with `path:`; test modules in `Tests/X`.
- Every build.sh mode audits first; `./build.sh audit` does only that, after the [lint](#the-lint).
  What it reads of each module is kept in `build/audit` and read again only for a module that changed, and a pass is kept by every input's name, size and mtime,
  so auditing what already passed costs one stat; after an edit, every check is one pass over all the modules' code (the shipped plugins' declarations are found
  in one read, and an id's uses by the pieces between quotes of each line, looked up), a few seconds.
  A check that looks for a regex in all the code (`matching`) gives the words a hit must hold after it, and only the lines with one are tried:
  over 67 MB of code, a regex that lists every module took seconds without them (an edit's audit 11 s, and 5 with).
  It fails on a cycle, on an edge the layers or the roles forbid, on a platform line with no role or a word that is none, or a role on any other line,
  on a module that is neither private nor a test importing a private one, `private` off the core,
  or an executable on the core that isn't private, or on the wire importing anything or the command line anything but the wire (by name: `WIRE_MODULE`,
  `CLI_MODULE`); on any difference between that table and SwiftPM's own evaluation of `Package.swift`; on a module whose imports, as the compiler parses them,
  aren't exactly its declared dependencies (what `+ shipped` adds to a line is linked, not imported: the app and its extension may import none of it,
  the tests of what ships and their support whichever they call); on a line of what ships that isn't a public struct of that module that is a `ListedPlugin`,
  or that ships twice, or whose module isn't platform or product; on a product that declares no `ShapeKind` (read from its non-test sources);
  on `+ shipped` anywhere but the app, its extension, a test or a test-support module, or missing from what depends on a library that says it;
  on an import inside `#if`, `canImport(<project module>)`, `@_exported`, `@_implementationOnly` or `@testable`; on a public type named like a module,
  or `Task` or `Span` (either would shadow Swift's in every importer: a query's place in its text is a `QuerySpan`);
  and on a module writing another module's `ShapeKind`, `PluginID`, `ToolID`, `PropertyKey`,
  `ChannelID` (Connections') or `EdgeTypeID` (Topology's) string without depending on it (a string two modules declare is both's,
  so an id that must equal another module's is made from that module's constant, as a channel's edge type from the channel's `id`; a name in a property list,
  `Property("…")`, or in a step of its history, `.rename("…", to: "…")`, is exempt,
  and so is a JSON member named by a JSON Schema keyword, a subscript's key, `json["title"]`,
  or a key before a colon where a member's name starts, but not in a `case`'s patterns or `where` or a ternary, even across lines:
  the `title` keyword is also Titles' property key; any other member's name, `json["locked"]`, counts; `frame`, the core's own member every box has,
  which Frames' kind is spelled as, and `schema`, a board's own member that once listed its kinds' versions (and `canvas kinds --schema`'s answer),
  which Types' property is spelled as, and `is`, an English word every message uses, which Types' property is spelled as, and `color`,
  a word any test's or message's data may hold (a field called color), which Colors' property is spelled as, and `references`,
  an English word a label says (a column's card's line), which References' plugin is spelled as, and `state`,
  a word any message or test's data may hold, which the engineering kit's kind is spelled as, and `stack`, `repository` and `asks`,
  words of the same sort, which GitHub's kinds and property are spelled as, are ordinary words that no module owns, `ORDINARY_IDS`).
  The graph (the `-I` closure plus MemberImportVisibility) keeps the core from referencing plugin types;
  the id check keeps any module from writing another module's kind, tool, plugin, property, channel or edge type id as a literal.
  The editor's host API (input, cursor, drawing, delegate) is `@_spi(Host)`, and only the window (CanvasUI), testsupport and test modules may import it;
  loading the list of what ships whole is `@_spi(Product)`, and only the app and its extension may.
- `./build.sh graph`, `dot`, `list <name>` (the modules of a layer, or of a role: `list trait`) and `api <Module>` (a module's public interface)
  are for reading the graph: each line's own dependencies (` + shipped` said,
  never spelled out), and `graph` prints the list of what ships after the modules, since what ships is membership in the product,
  not a module depending on another.
- **The product's text files** (`Shipped/*.txt`, with a README): what the product says in a file, not in a module.
  `build.sh` puts each, and the list of what ships as text (`build/shipped/plugins.txt`, written from the table; no file here may be called `plugins.txt`),
  in every executable that is the product (`is_product`: one whose line ends `+ shipped`, so the app, CanvasQuickLook, CompositionTests and BenchmarkTests),
  at its link (`-sectcreate __TEXT __<name> <file>`, the section named for the file, `-` as `_`; the files are the link's inputs,
  so an edit links those executables again and compiles nothing), and the core reads one back by name, `ShippedText.named("ask-prompt")` (Canvas:
  the process's own executable's section, nil in an executable that isn't the product or for a name with no file),
  so nothing looks for a file at run time and no module holds the text.
  A file's name is lowercase letters, digits and hyphens, at most 14 characters (a section's name is at most 16), which every build.sh mode checks.
  Shipped: `ask-prompt.txt`, `ask-rule.txt`, `ask-bound.txt` and `ask-accepts.txt`, which `QueryTranslationPlugin()` reads
  ([language models](language-models.md)), and `rule-prompt.txt`, which `LanguageRulesPlugin()` reads ([language rules](language-rules.md)).

## The lint

- `python3 scripts/lint.py` (`mise run lint`) holds the rules a line of text can show broken, over every file git sees, in about a second.
  `build.sh` runs it before the audit, and so does `./test.sh` through it, but for the modes that only read the graph (`graph`, `dot`, `api`, `list`)
  and `agents`; it stops the build, naming each `file:line`, what is wrong and what to do instead.
  It asks git for the files, so a copy of the source that is no checkout of its own (a zip, a folder inside another repository) builds without it.
- It holds, in the code, what the compiler lets by:
  a conformance to `ShapeDefinition`, `Tool`, `Session`, `EditorService`, `MentionScope`, `TransformChannel` or a protocol that refines one
  (it reads which from the sources) said on the declaration and not in an extension, and so for an extension point that implements `check` or `summary`;
  a timer that isn't `editor.scheduler`'s; the person's own pasteboard (`NSPasteboard.general`), in the tests too;
  a `print` or a log outside the app and the command line, so that no key reaches one; Core Graphics' `lineSubtracting`;
  and, in the canvas-digest tool, `Math`'s functions that engines round differently, and `localeCompare`.
  Comments and strings are blanked first, so neither can trip a rule or satisfy one.
- And in the docs: a link whose file, heading or anchor isn't there, and a code fence that never closes (the records in `history/` are left as they were said);
  a card over 2,500 characters, its `paths:` aside, as Claude Code leaves them out when it loads one; a line of a topic over 160 characters, but a table's row;
  `CLAUDE.md` over 17,000, as every request carries it (it had grown from 15,000 to 42,700 in the eleven weeks to 2026-12-20);
  a card its map doesn't name, or a name in it with no card (the map says names and not links, whose paths were 2,500 characters of it);
  a card with no `paths:`, a path that matches no file, and a source no card's paths match, whose rules nobody who opens it would see.
- `python3 scripts/lint.py --landing [COMMIT]` checks a commit (HEAD) about to land on main:
  that its `Session:` trailer names a record, and that the commit holds it.
  A commit on a branch has none until it lands, so a build doesn't ask.
- A new rule goes there when a pattern finds it with next to no false hits; one that needs the graph is the audit's, and one that needs a run is a test's.
  A place that breaks one on purpose is named in the rule's `allowed`, with why.
  Tried and left out, for their false hits: a `transact` with no name (services that write in a step already open), numbers of the UI outside a style enum,
  and a topic untouched by a change to its sources.
- LintTests (SkillToolsTests) plants each mistake in a small checkout of its own.

## What ships

- **The list.**
  Which plugins the product is made of, in which order (the toolbar's, the order overlays draw in, and each after the plugins whose points it fills),
  is one table in `Package.swift`, before the targets: `let ships = [` on a line of its own, then lines of `"Module.Type",` entries (several a line),
  comments on lines of their own saying why each sits where it does, and `]`.
  It's the only list: no module imports the plugins to make it (Composition, which did, is gone).
  `build.sh` reads it as text, as it reads the targets (`SHIPPED_PLUGINS`, `SHIPPED_MODULES`, the modules once each in the list's order),
  and `Package.swift` computes `shipped`, those modules as dependencies, from the same array, which the SwiftPM check holds equal.
- **`+ shipped`.**
  A target line whose dependencies end `+ shipped` is the product, or the tests of it: every module the list names links into it,
  though nothing need import them (`SHIPS`, `LITERAL`, a line's own dependencies; `DEPS` and `CLOSURE` have both).
  Five say it: InfiniteCanvas and CanvasQuickLook, which import none of those modules and compile against none (`VISIBLE`: the include path,
  and what the id check lets a module name, are their own dependencies' closures); ShippedTesting, CompositionTests and BenchmarkTests,
  which import the ones they call.
  A line may not also list a module the list names.
- **Made by name** (Canvas, `Sources/Canvas/Plugins/ShippedList.swift`).
  A plugin a list can name is a `ListedPlugin`: a `CanvasPlugin` with an `init()`; every shipped plugin is one,
  and a plugin that takes arguments stays a `CanvasPlugin`.
  `ShippedList.names` is the list as the executable carries it (`ShippedText.named("plugins")`, nil in one that isn't the product),
  and `ShippedList.plugins(named:supplying:)` makes a list's plugins: each line's type found in the binary by its mangled name
  (`_typeByName("6Boards12BoardsPluginV")`, a struct's, a class's or an enum's: the standard library's, underscored, so not documented API;
  every library links whole, so the type is there whether or not anything names it), cast to `ListedPlugin`, and made.
  `ShippedListError`: `notTheProduct`, `malformed(line)`, `notFound(name)`, `notListed(name)`, `notSupplied(names)`, `notInList(names)`, each saying the line.
- **What reaches outside the process.**
  A listed plugin that, made from nothing, reaches the network or the user's pasteboard is an `OutwardPlugin`:
  `LanguageModelsPlugin()` (Claude over the network, the key from Settings), `DecisionModelsPlugin()` (TypeSafe's Jev over the network, its key from Settings),
  `EmbeddingModelsPlugin()` (OpenAI's text-embedding-3-large over the network, its key from Settings,
  and the vector file in Application Support) and `ClipboardPlugin()` (the system's pasteboard).
  `ShippedList.plugins()`, which makes them as they come, is `@_spi(Product)`: the app's and its extension's alone, by the audit.
  Anything else calls `ShippedList.plugins(supplying:)`, which takes the caller's plugins in the listed ones' places (matched by type, `String(reflecting:)`),
  refuses to load while an outward one isn't supplied (`notSupplied`), and refuses one the list hasn't (`notInList`);
  any listed plugin may be supplied (a translator that asks another way).
- **Tests** of what ships get the plugins from ShippedTesting (`Tests/ShippedTesting`, test support, `+ shipped`):
  `ShippedPlugins.plugins(pasteboard:model:decisionModel:embeddingModel:)`, `registry(pasteboard:model:decisionModel:embeddingModel:)` and
  `makeEditor(document:scheduler:pasteboard:model:decisionModel:embeddingModel:)`, the list with a `ClipboardPlugin` on the test's pasteboard
  (`ShippedPlugins.pasteboard` unless it passes one: a private one, made when the test first asks, shared by its editors and released as the test ends,
  through TestKit's `afterThisTest`) a `LanguageModelsPlugin` with the test's model, whose `model` has no default,
  a `DecisionModelsPlugin` with a `ScriptedDecisionModel` unless the test passes its own, an `EmbeddingModelsPlugin` with a hashing `ScriptedEmbeddingModel`
  (its vectors in memory only) unless the test passes its own, and a `NeighborsPlugin` with reach settings of the test's own (`reach:`,
  `ShippedPlugins.reach` unless it passes one: the pulse on whatever the system's Reduce Motion says),
  so no test reads the system's setting ([neighbors](neighbors.md#the-hover)), a `FormulaFacesPlugin` with the same,
  and a `FormulasPlugin` whose day is always 12 December 2026 (`ShippedPlugins.today`).
  So a test checks exactly what ships.
  It imports CanvasTesting (test support on test support) for the key walks' shipped readers (`ShippedFocus.swift`: `.canvas(view, editor:names:)`,
  `.panel(of:)`, [testing](testing.md#key-walks)).
  Tests of the skills' tools that start no app are not tests of what ships: SkillToolsTests depends on CanvasRPC, SkillTesting (test support,
  which imports no plugin) and TestKit alone, so no edit to a plugin relinks or reruns it ([testing](testing.md)).
  The id check doesn't read it or SkillTesting (`FORMAT_TESTS`): they speak the tools' formats, a digest's kinds (`sticky-note`, `subboard`) and keys (`title`,
  `fieldValues`) and a scan's visibility (`public`), the shipped kinds' and properties' ids as a file writes them, as the tools themselves,
  which the check doesn't read either, do.
- **Shipping a plugin** is its line in the table, where its order belongs, and `public struct XPlugin: ListedPlugin` with a `public init() {}` in its module.
  Leaving one out is deleting its line.
  A plugin in a kit ships the same way, saying its kit itself (`registrar.join`, [kits](kits.md)): the table lists no kits; the engineering kit's plugin,
  `Engineering.EngineeringPlugin`, is the first of its three lines at the table's end, then `EngineeringFindPlugin` and `EngineeringAgentsPlugin`, the last,
  plugin values of their own in no kit (the example kit's, Stickers, which the kit replaced, is gone).
- **Testing.**
  CanvasTests' `registryTests` hold the loader with plugins of their own, found in the test executable by name (`CanvasTests.FirstListed`): a list's order,
  each refusal, an outward plugin refused until it's handed over and the one handed over taken, any listed plugin swapped,
  and no list in an executable that isn't the product.
  CompositionTests' `shippedTests` hold the product's: the list in the executable, every line a plugin of that type in order, the registry it makes,
  and the list refusing to load without a clipboard's and three models' plugins of the caller's own.

## The parts of a module

- **What a part is.**
  A module too large to hold in mind is split into parts, each a folder of its directory, with the rule between them that holds between modules:
  a part uses only the parts its line names.
  They are parts and not modules by the rule at the end of Layers (nothing must build without the others, and no rung forbids an import),
  and because what one part shares with the next stays internal to the module: as modules, every such name would be public to every importer.
  Types, the engineering kit and LineRows are in parts ([types](types.md), "The parts"; [engineering](engineering.md); [line rows](line-rows.md));
  a module with folders and no line in the table (Canvas) has none.
- **The table** is in `Package.swift`, after what ships: `let parts: KeyValuePairs<String, [String]> = [` on a line of its own, then a line a part,
  `"Module/Part": ["A", "B"],`, comments on lines of their own, and `]`.
  `build.sh` reads it as text (`PARTED`, `PARTS`, `PART_USES`), and SwiftPM makes nothing of it.
  The lines are in an order the parts could be built in: a part uses only parts written above it, so there is no cycle, and names all of what those use,
  so a line says everything its part compiles with.
  Every folder directly in a module that has parts is a part; the sources beside the folders are the module's own (its plugin values,
  which install every part) and may use them all.
  Every mode refuses a table that breaks one of these, a part with no folder or no sources, and a folder that is no part.
- **The check** is the compiler's: for a module that has parts the build runs one job more, `<Module>:parts`, which type-checks every part at once,
  each with only its own sources and those of the parts its line names (the module's flags and include path, `-typecheck`, nothing made),
  and says the first in the table's order that fails, with the compiler's errors at the names it could not find and a line saying which part reached out of its
  own.
  So a part that names anything else of the module doesn't compile, as a module that names one it doesn't depend on doesn't.
  It needs the module's dependencies built, so it is a job of the build and of `./test.sh`, not of `./build.sh audit`;
  it waits for the dependencies' interfaces and nothing waits for it; and a part is checked again only when a source it compiles with,
  or a dependency's interface, changed (a stamp a part, `build/<config>/<Module>/.part.<Part>`).
  Types' nine take about seven seconds of one core in all, beside the module's own compile,
  and as long as the slowest of them on a machine with cores to spare (one after another, they were the longest job of an edit to Types).
- **Changing them.**
  A file moved to another part, a new part, or a part given another to use is its folder and its line.
  When the check refuses a name, the choice is the one a forbidden import between modules gives: move the declaration down to the part both can use,
  have the lower part take a closure the higher one registers (as `TypeIndex.onChange` is used), or say the use on the line if the order allows it.
  `./build.sh graph` prints each module's parts, with what each uses, after the list of what ships.

## Layers

- **Three rungs.**
  Every module is on one of three rungs and imports only from its own rung or those below it, and the graph has no cycle.
  They replaced twelve layers (wire, foundation, ui, surface, concern, feature, language, vertical, app and cli, with the tests' two) on 2026-10-14:
  the owner found that many too many to hold in mind, each layer's purpose and how it differed from the next.
  There were four then, the fourth an app rung for the window and the programs; it imported only the core and nothing imported it,
  so it read as no layer of its own, and on 2026-10-25 it became the core's private modules (below).
  The guide's [Horizontal and vertical](../plugin-system.md#horizontal-and-vertical) tells it with the examples.
  - **Core** (`core`): the canvas and plain libraries, which know no plugin.
    Canvas, the core, holds what a window puts around its canvas and what the app takes from the plugins besides,
    points of the core's that plugins fill and the window and the app read, since the app imports no plugin and no plugin may import the window
    ([host slots](host-slots.md)); for them it imports SwiftUI and the wire, CanvasRPC (what the app and its command line say to each other),
    whose types the commands the app's server runs are said in, and whose `JSON` is the core's JSON value too (`JSONValue` is a typealias of it: one type,
    so what the core writes goes on the wire as it is; under MemberImportVisibility a file that names its members, a case, an accessor or a literal,
    imports CanvasRPC, so every module that reads or writes JSON values depends on the wire, which the wire being core allows).
    Geometry beside it, and six libraries beneath the plugins that know no canvas, registry or plugin: DrawScript and QueryLanguage,
    the languages `canvas draw` and `canvas query` read, and draw's solver with the grid its obstacles are filed in, pure,
    which Draw's placement for plugins places shapes with too; TextEditing, the text view and caret list every editable text is built on (on Chrome,
    for its caret list's corners); FuzzyMatching, which every list that ranks typed text, Find and Jump To are built on,
    and the "did you mean" of draw's and queries' refusals (`Suggestions`, which DrawScript, Draw and Queries import it for); Palette,
    the color math ([palette](palette.md)), which the core imports too, for the one test of a dark appearance; and Chrome, on Palette,
    the look every surface around the board shares, so the sidebar, the inspector and what floats over the board are of a kind (`ChromeStyle`,
    `floatingSurface`: [host slots](host-slots.md#the-windows-look)), and the fold every address is said by (`PlaceFold`, pure),
    which the window and the plugins that draw such a surface or say a place read (CanvasUI, TableOfContents, DetailPanel, Boards, JumpTo, Find, TextEditing,
    References).
  - **Platform** (`platform`): what every shape gets, whatever its kind; its modules build on one another, by their roles (next).
    References is platform though it is a kind, the one platform module that declares a `ShapeKind`: any public shape can be stood for,
    a kind written after it too, and a pill holds nothing of its own, only another shape shown in a second place.
  - **Product** (`product`): the verticals, shapes that hold something of their own (a note's text, an arrow's ends and label, a frame's region,
    a subboard's board): Arrows, StickyNotes, Subboards, Frames and Engineering (the engineering kit's six kinds, a product in parts).
    Each declares a `ShapeKind`, and nothing imports one (a test and `+ shipped` aside), so no product knows another.
  - **Private to the core** (`core private`): the window around the canvas (CanvasUI: the AppKit view, the SwiftUI toolbar, the chrome around the canvas,
    `CanvasFocus`, the Settings window and the command line's server), the command line (CanvasCLI, `canvas`) and the product's executables (InfiniteCanvas,
    and CanvasQuickLook, `of` it).
    They are core modules that no plugin may import: only another private module and a test may (test support may not).
    They import only the core, and the app gets its plugins from the list of what ships, never by import.
    An executable on the core is private, since nothing imports a program (`PRIVATE_LAYER` in build.sh, `PRIVATE` a module's mark).
  - Test targets keep their two tags, `testsupport` and `test`, which say what kind of target a line is, not where it sits.
- **Roles.**
  A module's role is what kind of module it is, one of seven, from the top down: vertical, action, agent command, trait, engine, surface, core.
  The guide's [Roles](../plugin-system.md#roles) defines them, with what to ask when a module could be two; `./build.sh list trait` names a role's modules.
  A module uses its own role and those below it, but that nothing uses a vertical, only a vertical uses an action,
  and engines and surfaces use each other (`ROLE_MAY_USE` in build.sh).
  A product is a vertical and a core module is Core, so only a platform line says its role, in one word: `action`, `agent`, `trait`, `engine` or `surface`.
  They came on 2026-12-25, for the codebase's own boards ([ingest](ingest.md)): the owner wanted color there to mean something, liked it meaning
  what kind of module each is, and asked for that to be made formal first.
  Until then the five were headings over the platform's lines, which nothing checked, and the guide, `CLAUDE.md` and `Package.swift` each kept a list:
  the guide's left out seven modules, and `CLAUDE.md`'s disagreed with `Package.swift`'s on four.
  Counted by those headings, 17 of the 482 dependencies between modules broke the rule; four modules had the wrong heading, and with them moved none did.
  Topology is an engine, no trait: five engines and Find are built on it. LanguageRules and FormulaFaces are traits, no engines: each knows Types and Titles.
  LineRows is a trait a kind opts into, no action, and Clipboard uses it.
  They are no rungs: twelve layers were too many (above), and these name and check the groups the three already held.
- **Four rules by name**, from layers there were before the rungs (`build.sh`'s `WIRE_MODULE`, `CLI_MODULE`, `WINDOW_MODULE` and `APP_MODULE`):
  the wire imports nothing, and the command line only the wire, so `canvas` builds without the app; `@_spi(Host)`, the editor's host API,
  may be imported only by the window, testsupport and test modules; `@_spi(Product)`, loading the list whole, only by the app and its extension;
  and a plugin that ships is in a platform or a product module.
- **Which way an edge between two platform modules goes** is the meaning's: the module that owns a meaning imports what it builds on and what shows it.
  Between two roles the roles hold it (Titles is a trait and Queries an engine, so Queries can never import Titles), and within one the graph having no cycle,
  once an edge is drawn (Mentions imports Titles).
  The rest, which layers held before, conventions hold, and a review.
  Among them: the wire is core, so any plugin may import its types, where once only the agent commands could; still, only those answer a request over it.
  - An engine knows no meaning a trait owns.
    A word in a language is given by the module that owns its meaning, as a plugin value of its own, through the engine's points;
    when the owner sits below the engine, the engine's module gives it.
    The draw engine (Draw; Automation is the command line over it) takes what shapes are called, what an edge is, what's wrong with a shape drawn,
    what a mention's text is and what a group is from its points, and the owners fill them, Draw knowing none of them: Titles gives `canvas draw` names,
    Connections edges, Validation warnings, Mentions text, Types types' names and what tells two edges of a pair apart, and Grouping groups (`TitleNamesPlugin`,
    `PortEdgesPlugin`, `ValidationChecksPlugin`, `MentionTextsPlugin`, `TypeNamesPlugin`, `GroupDrawPlugin`), a plugin value for each,
    so a list without one leaves its words out.
    The query engine, Queries, whose points are `canvas query`'s words, knows none either: Titles gives it names, Boards boards' names,
    Mentions its words and text, Validation and Types their words, and Queries itself the selection's, Selection being below it (`TitleQueriesPlugin`,
    `BoardQueriesPlugin`, `MentionQueriesPlugin`, `ValidationQueriesPlugin`, `TypeQueriesPlugin`, `SelectionQueriesPlugin`).
    The points stay points though one module fills each: AutomationTests and QueriesTests fill them with fixtures of their own.
    `--ask`'s prompt is in no module: its examples name the shipped kinds (`sticky-note`, `subboard`), which no module knows all of,
    so it's a text file of the product's (`Shipped/ask-prompt.txt`; above, the product's text files).
  - A horizontal imports the horizontals that show it (Validation imports DetailPanel and TableOfContents, for its Issues tab and its rows' dots,
    as Titles imports them for its header and its rows' names), one may build on another (Boards and Mentions import Validation, for the rules they add),
    and a face a plugin list should be able to leave out is a plugin value of its own in the owner's module (`ValidationDetailsPlugin`,
    `ValidationContentsPlugin`, `MentionValidationPlugin`, `PathValidationPlugin`, `TypeValidationPlugin`, `TypeDetailsPlugin`,
    Types' first value for the issue walk's list `IssueRowValuesPlugin`, Validation's issue walk `IssueWalkPlugin` and its band and light
    `IssueWalkPanelPlugin`, and Find's contributors `TitleFindPlugin` and `MentionFindPlugin`, Neighbors' lights `ArrowLightsPlugin`,
    `MentionLightsPlugin` and its Connections tab `NeighborDetailsPlugin`, the detail panel's takeover `FindPanelPlugin`,
    and Boards' headings over the table of contents and the panel's lists grouped by board (Find's) `BoardContentsPlugin`, `BoardHeadingsPlugin`):
    the registry refuses a contribution whose point's owner isn't installed, so a list with Validation and no panel installs `ValidationPlugin()` alone.
  - No module joins two others (there are no bridges), and none lists the plugins: what ships is `Package.swift`'s table (What ships, above),
    the commands are Automation's, through a host slot, and `--ask`'s prompt is a text file.
- **Who builds on whom**, each on the core too: Constraints on Adornments, ContextMenus, DetailPanel, Draw, Palette, Queries, QueryLanguage, QueryTranslation,
  Selection, SlashCommands, Titles, Topology and Validation (the faces, the standing queries and the words' translation,
  the rule's issues and its answers in draw's report), and Types, Frames and Subboards on Constraints, the first to give a type's lists to the containers of it,
  the others to opt their kinds in (`constrainable()`); TypesTests on QueryTranslation too, for the words a type's list is written in;
  Queries on Selection and Topology; ProseMaps and QueryTranslation on LanguageModels (QueryTranslation on DetailPanel too,
  for the views every host of words shows: the query and what it found), and DecisionModels (a language model asked in words,
  and the key's file and pane every service shares) and EmbeddingModels (the key's file and pane too, and the error's words); Automation on EmbeddingModels,
  to measure how alike two notes are (`canvas measure --tightness`, [command line](command-line.md)); LanguageRules on DecisionModels, which it asks,
  Adornments, for a type's "Rules 2" chip, Types, whose directive `$rules` is and whose chain it reads, Validation, whose rule its warnings are, Topology,
  for what a rule sees, and Mentions and Titles, for a shape's words and name; StickyNotes and Arrows on LanguageRules too,
  to opt their kinds into its checks (`checkedByRules()`); QueryTranslation on Queries too, and on SlashCommands and Selection for `/query`,
  its face in the window (the command bar's question, whose matches it selects: a plugin value of its own, `QuerySlashPlugin`); Draw on Queries,
  to check a query a property holds, on Topology, to read which kinds stand in for others and can be made to stand for a shape,
  as an edge to a shape on another board goes through one, and on Adornments, to say how far a shape's title row reaches above it (`canvas measure`);
  Automation on Draw, for the commands over it; QueryCommands on Automation, Queries, QueryTranslation and the wire; DecisionCommands on Automation, Queries,
  QueryLanguage, DecisionModels (which it asks) and LanguageRules (a shape's state, as a rule sees it); FormulaCommands on Automation, Queries, QueryLanguage,
  Formulas (which it asks what a formula comes to) and Topology (for when the file's answers have come); Formulas on Palette, Queries,
  QueryLanguage and Topology; Colors, Types and LanguageRules on Formulas, and LanguageRules on FormulaWords too; FormulaWords on Formulas, LanguageModels,
  Queries, QueryTranslation and Topology (the words made into a formula, asked of the model); FormulaFaces on Adornments, Colors, ContextMenus, DetailPanel,
  Formulas, FormulaWords, FuzzyMatching, Geometry, Keyboard, Palette, Queries, QueryTranslation, Selection, TextEditing, Titles, Topology,
  Types and Validation (the lights, pills, field and issues of the answers); Boards on ContextMenus, DetailPanel, FuzzyMatching, Keyboard, Queries, Selection,
  TableOfContents, Titles, Topology and Validation (the table of contents and DetailPanel for the board names it heads their lists with; Topology,
  FuzzyMatching and Validation for a shape's path, `ShapePaths`, its containers' parents, their folded names and the warning of a path two shapes share);
  ContextMenus on Selection (a right-click selects what a click there would; Delete and Select All, Selection's commands, are its own group's);
  DetailPanel on Keyboard (a command button's tooltip names its key) and Selection (the header's back button); Reordering on ContextMenus and Keyboard;
  Clipboard on Keyboard, Selection, ContextMenus, Grouping (copies that shared a group are a group of their own) and LineRows (rows selected on the canvas, cut,
  copied and pasted); Grouping on ContextMenus, Keyboard, Selection (the point Selection's rules for groups go through),
  Queries (`:grouped-with`) and Draw (`group` and `ungroup`); Locking on Adornments, ContextMenus, Keyboard (⇧L), SlashCommands and TableOfContents;
  Publishing on Adornments, ContextMenus, DetailPanel, Neighbors (for the tab a refusal sends the panel to), Selection, SlashCommands,
  TableOfContents and Topology; Connections on ContextMenus and Keyboard (Connect: its item and ⌘L), Draw, Mentions and TextEditing (⌘L's picker:
  Mentions' catalog, and the caret list its field shows), Selection and Topology (the edges `canvas draw` draws, and Connect makes,
  the dots as Selection's canvas buttons, the channels' edge types; what tells two of a pair apart, an arrow's `is`, Types names to Draw itself);
  Mentions on Boards (what a shape's board is called in a list's line), ContextMenus, DetailPanel, Draw, Find, FuzzyMatching, Neighbors, Queries, Selection,
  SlashCommands, TableOfContents, TextEditing, Titles, Topology and Validation; Titles on Adornments, DetailPanel, Draw, Find, Palette (the title bars' fill),
  Queries, SlashCommands, TableOfContents and TextEditing (the title field's text view); Transform on ContextMenus and SlashCommands; LineRows,
  rows written as lines any kind opts into, on TextEditing (its line field and the caret list), FuzzyMatching (the list's ranking),
  Selection (Tab's hops to the next shape of a kind), Titles (the title stop's field) and Connections (⌘L in a row: the key and the picker opened on the row;
  Connections imports no LineRows), and on Find, Keyboard, ContextMenus and Topology, as `Package.swift` lists them;
  only the engineering kit and Clipboard (rows on the canvas's pasteboard) import it; Colors on ContextMenus (Color ▸), DetailPanel (its row),
  SlashCommands (`/color`), Validation (the warning for a name the file lacks), and Draw and Queries (the words it gives each),
  with the core's Palette for what a color looks like; Types on Adornments, ContextMenus (Is a ▸), DetailPanel, Draw (for the words it gives `canvas draw`,
  and to put a new type beside the shape that asked for it, with Draw's placement for plugins), Find (a note that is one has its values found:
  `FieldFindPlugin`), LanguageModels, Neighbors (Instances, the light a type's Connections tab lists: `TypeLightsPlugin`), ProseMaps,
  Queries (for the words it gives `canvas query`), Selection, SlashCommands, TextEditing (the one text editor of the rows' one-line field,
  the form a card and the panel hold) and Topology, and on Mentions, Titles and Validation (a type's words are mention text, its name is its title,
  its rules are Validation's, its chips are Adornments', and what a shape is makes an edge in Topology's graph); Validation on DetailPanel, Draw, Keyboard,
  Palette (the walk's light, one cyan, and the color a scope's chip is drawn in), Queries, Selection, TableOfContents, Titles and Topology (the issue walk);
  Adornments, DetailPanel, ContextMenus and TableOfContents on Selection; Find on DetailPanel, FuzzyMatching, Geometry, Keyboard, Selection and Topology;
  Neighbors, what an edge's owner shows its edges on when a shape is hovered or selected, on DetailPanel, for its Connections tab, FuzzyMatching,
  to search that tab's lists, Queries, to ask the questions its lights are, Selection, for the hover it follows (the canvas's,
  and the one a list sets for a shape the canvas doesn't show), TableOfContents, for what a listed shape with no title is called, and Topology,
  for when a shape's edges change: where a shape on another board is drawn is the file's, and the lights are Arrows', Mentions' and Types', which import it,
  as does Publishing, for the tab; DetailPanel and SlashCommands also on FuzzyMatching and TextEditing; Selection on Keyboard; JumpTo on Boards,
  for how a pick follows a shape and what a path calls a container, Titles and Topology, for what it lists (a row's tint is its kind's,
  the core's `registry.label(of:)`), and Keyboard and TextEditing, for ⌘K and its field and list; Moving on SlashCommands, for `/move-to` and `/move-near`,
  TableOfContents, for the drops that move shapes (`ContentsMoves`), Selection, to go where the shapes went, Mentions, for the label of a pill a move makes,
  and Draw, to place a shape as `canvas draw` places one (Draw's placement for plugins, `Surroundings`, is that solver,
  DrawScript's `LayoutProblem` and `ObstacleGrid`, over a board read in place, which any plugin may use); References on Queries and QueryLanguage,
  to ask what a dynamic reference's query finds, QueryTranslation and LanguageModels, to turn its typed words into a query, Validation,
  to warn of a query it can't read, Connections, for ports on every channel and what is attached to a pill, and Boards,
  to call the frames and boards in its row's path as every path calls them, and the board its pill, header and match rows name, and Colors,
  to wear the color its original is drawn in (`ColorBook.swatch(of:)`: no kind or type is named).
  The products: Arrows on Adornments (the pill that leads an arrow's label: the room its geometry keeps and the capsule its skeleton draws), Connections,
  Colors, Mentions, Neighbors, Publishing, Selection, TableOfContents, TextEditing, Topology and Types,
  so an arrow opts into being an instance of a type (Types imports neither Arrows nor Connections); StickyNotes on TextEditing, for the text view its editor is,
  on Draw, to put a note beside the one edited (⇧↩, `Surroundings`), and on Types, the horizontal a note opts into to be a type;
  StickyNotes and Subboards on Connections, each for a channel of its own (Subboards for ports on every channel too); StickyNotes,
  Subboards and Frames on Mentions, notes to hold mentions and all three to be mentioned; Subboards on Boards,
  on Moving, for its card to take what's dropped on it, on Scheduling, to be planned for a time, and on Find, to ring its name on the card it has then;
  Calendars on Moving too, for a meeting's card; Frames on Selection,
  for its marquee and its resizing, on ContextMenus, for Create Frame, and on Keyboard, for the Frame tool's F and Create Frame's ⇧⌘F;
  Subboards and Frames on Transform, Frames to offer the container channel and Subboards to take it,
  which is how a frame turns into a subboard though neither names the other; Engineering, the engineering kit,
  on LineRows for its tables' columns written as lines (and TextEditing, whose completions its lines offer), on Clipboard for its paste readers (SQL),
  as on the horizontals its kinds opt into ([engineering](engineering.md)).
- **A module is its own**, apart from another, only when something must build without the other (the command line without the app) or a rung forbids an import
  the merged module would need.
  What other plugins build on can't be a product, so ports and channels are Connections', on the platform, and the arrow that draws them is Arrows', a product:
  notes and subboards declare their channels without importing a kind.
  The host slots are the core's points, so Canvas declares them.
