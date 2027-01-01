# canvas-ingest

The canvas-ingest skill: a git repository drawn as boards in one command, `ingest`.
A scanner reads a commit's code into the scan, the repository's lens turns the scan into a graph document keyed by the code,
and canvas-digest draws the document.
The board is a view of the code that is made again from a commit, never kept up to date in place; the app keeps the drawing's record by its name,
so drawing again updates it by key.
Nothing is written by hand for a codebase, and nothing is written into the repository but what it keeps for itself:
the settings (`.canvas/ingest.json`) and its lens (`.canvas/lens.py`); what a run keeps is in a cache outside it.
One fixed picture fits no team, so each repository owns its lens, and a lens must stay deterministic: the same commit, lens, app and macOS draw the same boards.

Related: [digest](digest.md) (the skill that measures, lays out and draws what `ingest` makes: `digest all`, and the graph document's format),
[command line](command-line.md) (`canvas`, which the driver runs), [build](build.md) (the audit knows nothing of the skill)
([every topic](../../CLAUDE.md#map)).

## Architecture

- **Vocabulary.**
  The scan (`scan.json`, what a scanner writes: `reference/scan.md` has its format), a scanner (`scanners/`: Swift's four scripts, and SCIP's),
  the lens (`<repo>/.canvas/lens.py`, a function `digest(scan, repo)` returning the graph document as a dict; without one, the default lens),
  lenskit (`lenskit/`, the library every lens imports), the runner (`runner/`, which runs a lens twice, isolated), the settings (`<repo>/.canvas/ingest.json`),
  the checkout (`<cache>/checkout`, the commit's code, where the scanners run).
  The skill folder is `.claude/skills/canvas-ingest`: `ingest` (POSIX sh), `settings.py`, `SKILL.md` (Agent Skills: `name` is the folder's,
  the `description` at most 1,024 characters), `reference/scan.md` (the options, the settings, the cache, the scanners, the scan's format,
  the default lens's document), `reference/lens.md` (writing a lens), `examples/bookshelf` and `examples/orders` (the worked examples), `scanners/`, `lenskit/`,
  `runner/`.
  All Python is `/usr/bin/python3` (3.9: no `match`, no `X | Y` types, no tomllib), which `ingest` runs by that path.
- **`ingest [REPO]`** draws the git repository you run it in (or `REPO`, whose top level it finds), not the one the skill lives in.
  It finds the digest driver beside its own folder (`<its folder>/../canvas-digest/digest`, links followed,
  so a skill folder linked into `~/.claude/skills` finds its neighbour next to the real one) and leaves how the driver finds `canvas` to the driver
  (`$CANVAS_CLI`, else the one beside the skills, else the PATH; run from a worktree of this repository, the beside-the-skills one is the worktree's own build,
  an app that is not the one running, so point `CANVAS_CLI` at the main checkout's `canvas`, the app that is: the user's shell runs there, [build](build.md)).
  This repository's `mise run ingest` ([build](build.md), The tasks) runs the main checkout's `ingest` on the main checkout, as it is, from any checkout;
  a worktree's own lens or `ingest` is drawn by running that worktree's `ingest` with `CANVAS_CLI` so.
  Order: the options, the repository and its cache (`--where` prints the cache's folder and stops), a `spec.py` refused, the settings,
  the commit (resolved once to a sha, below), the lock, what to scan with (refused before the app is asked anything), the scan (the commit's, kept or made;
  what a partial clone lacks of the commit fetched first, below), the graph document (`runner/run.py`),
  then `digest all GRAPH --out <run>/out [--on NAME] [--view WxH]`.
  `ingest` asks the app nothing itself:
  an app that isn't running is said by `digest all` once the document is made (the scan is kept, so the next run costs the lens and the drawing only).
  It keeps no drawing record and has no take-back: the app keeps the record by the drawing's name (the settings' `drawing`, `--drawing`, else the lens's,
  else the repository's folder name, the same from every worktree), and `canvas apply` updates the drawing by key ([digest](digest.md)).
  Options: `--commit REF`, `--board ID` (the file, as `canvas boards` names it, handed to the driver; left out, the file in front), `--on NAME` (the board:
  a subboard's title, path or `#id`; left out, the root of the file, or where the file's drawing of that name was drawn), `--drawing NAME`,
  `--ranks` (written by the runner into the document's top-level `layout`, over the lens's), `--window WxH` (the driver's `--view`), `--scip INDEX`,
  `--scan FILE`, `--rescan`, `--where`.
  `--new-file`, `--replace` and `--records` are gone with the drawing records: a new file is `canvas new PATH` first (its `id` then `--board`'s),
  a proposal a second drawing name.
  `--scan FILE` draws from a scan given by hand, which tests and checked-in examples use.
- **The settings** (`settings.py`, which prints shell assignments for `eval`; sh never parses JSON): `scanner` (`swift` or `scip`),
  `scip` (the command that writes the index, run at the checkout's root with the indexer's version pinned, `{index}` the path to write,
  `<cache>/index/index.scip`, written bare: it is replaced by a shell-quoted path, so quotes around it would be part of the name),
  `prepare` (run in the checkout when a lockfile of the commit, or the command, has changed), `window` (`[width, height]`, each from 1 to 1,000,000,
  the driver's `--view WxH`; absent, the window's size at run time), `ranks` (`rows` or `columns`), `drawing` (the drawing's name).
  An unknown key is a warning on standard error and a bad value (a number that is infinite or NaN, as `1e400` is to a JSON reader,
  among them) is refused naming its key, before anything is asked of the app.
  `settings.py` is a program and no module (its `main()` runs only as `__main__`).
  An option on the command line beats its setting.
  With no `scanner`, a repository with a `Package.swift` scans as Swift; any other is refused, saying what to write.
  `--scip INDEX` still takes an index made by hand.
  A `<repo>/.canvas/spec.py` is **refused**, before anything else is asked, with the way on:
  its names go into `lens.py` as the lower-case arguments of `lenskit.default.digest` (below).
  The settings and the lens are read from the folder `ingest` is run in, the working tree,
  never from the commit drawn (so a commit from before the settings existed draws too).
  This repository's `.canvas/ingest.json` is `{"scanner": "swift", "window": [1322, 893], "ranks": "rows"}`,
  so every run lays its boards out for that room and its bands as rows, and its `lens.py` puts each rung's module cards in a band of their own,
  product over platform over core, with no frames or rows inside one (rule cards-on-the-front-page),
  and draws the plugin system in types over the default lens's files and classes:
  every plugin (the core among them), extension point, kind and added property a note of its type (Plugin, Extension point, Kind, Property)
  in a frame `Plugin system` on the board that holds the file it is declared in,
  and arrows of four relationship types (a plugin declares the points it owns, the kinds it defines and the properties it adds, a plugin fills a point,
  a kind holds a property, and each thing is `declared in` its file, an arrow to that file, which a File gets a row `defines` for: before it,
  the frame of things on a module's board had no line to its files), with the types, File's among them,
  on a board `Code types`, its card at the bottom of the root (rules files-are-typed and things-in-their-files, round 5).
  Its things are keyed `plugin:<id>`, `extension-point:<Name>`, `kind:<kind>`, `property:<key>` and titled by their names (a plugin's type, a point's name),
  its types `type:<Title>`, their board `board:Code types` and its frames `frame:Plugin system:<card key>`,
  and a thing's board is found by following its file (`file:<path>`, else the `files:` note of a folder drawn as one) up to the card.
  **A color is a module's [role](build.md#layers)**, on every board (rules modules-by-role and a-color-is-a-role):
  the lens gives the default lens its `roles` (below) by the modules' `// layer:` tags, and names no module.
  The plugin system's notes are in their module's color, their types and the relationship types gray, and an arrow to a thing on another board
  is in the color of what it goes to; so what is not gray, or a file's yellow, says a role wherever it is.
  Until 2026-12-25 a color was a type's there and a group of arrows' on the front page, so nothing on a board said what its orange meant.
  Who declares, fills and holds what is the registry report in `docs/plugin-system.md` (ShippedTests holds it to the registry),
  each line placed on the point whose `summary` words fit it best (or the core's words for its own points, in `Registry.swift`'s `RawContribution`);
  what a thing is (a plugin's id, a point's owner, keys and scope, a kind's props, definition and capabilities, a property's type,
  each one's doc comment) is the Swift declarations, read through `repo`.
  A line, a kind or a property it can't place is warned (`lens:`), never guessed.
  A change to how a point words its contributions, to the report's lead line, or to how plugins, points, kinds and properties are declared reaches this lens:
  run it (`ingest`, or the lens by hand with `lenskit`'s `Scan` and `Repo`) and read its warnings.
- **The cache**, outside the repository, one per repository, shared by its worktrees:
  `${CANVAS_INGEST_CACHE:-$HOME/Library/Caches/InfiniteCanvas/ingest}/<name>-<hash>`, `<hash>` the first 12 hex digits of the sha256 of the resolved absolute
  path of `git rev-parse --git-common-dir` and `<name>` the basename of that directory's parent.
  It holds `checkout/` and `checkout.prepared` (below), `scans/` (the scans by the commit's code and scanner, below;
  each is written as `<name>.json.reading` and moved into place when whole, so a scan that stops part way never leaves one with its files and none of their
  uses), `index/` (Swift's index; SCIP's `index.scip`), `runs/<run>/` (`graph.json` and the driver's `out/`; the last five are kept) and `lock`.
  The `PROJECT` variable is gone.
- **Whose code runs.**
  A repository's `prepare` and `scip` commands and its `.canvas/lens.py` are that repository's own code, run as its build would be, and not sandboxed:
  `prepare` and `scip` with the user's environment (each in a shell of its own at the checkout's root, none of `ingest`'s variables in it),
  the lens with a cleared one (below).
  It is the repository's trust, not `ingest`'s: an agent shows the user these commands (the settings' `prepare` and `scip`,
  the lens) before the first run on a repository the user didn't set up.
- **One ingest a repository at a time.**
  `ingest` takes `<cache>/lock` with `mkdir`, writing its pid in it, holds it for the whole run, and frees it on any exit (a trap on `EXIT`, with `INT`,
  `TERM` and `HUP` turned into exits).
  A second run refuses at once, naming the holder's pid; a lock whose pid is gone is taken over: the stale lock is moved aside whole,
  so of two runs that find it stale one moves it, and what was moved is looked at (if its pid isn't the stale holder's,
  another run had already taken the lock over and made its own: it is put back, and the lock is looked at again; if it can't be put back, the run refuses,
  saying so).
  A pid that another process has since been given reads as a live holder, and is not told apart (that would cost a process's start time):
  the lock is refused until that process ends or the folder is removed by hand.
  **A signal is acted on at once**: every long command (`prepare`, the `scip` command, the scanners, the runner, the driver) is run by `run`,
  in the background and waited for, since the shell holds a trapped signal until a foreground command has ended (a 40 s `prepare` held the lock 40 s past a
  `TERM`); on exit the command and the processes under it are sent `TERM`, and `KILL` three seconds on, before the lock is freed.
  A background command ignores `^C` in a shell with no job control, so this is `ingest`'s doing and no signal's.
- **The commit** is `--commit REF` (default `HEAD`), resolved once, before anything slow, by `git rev-parse --verify REF^{commit}` to a sha that every step
  after it names (a branch moving or a working tree changing while it runs changes nothing); a REF that is no commit is refused,
  with nothing asked of the app (in a shallow clone, saying it is one, whose older commits `git fetch --unshallow` fetches).
  The code drawn is that commit's, always: the scanners read the checkout, and the lens reads it through `repo` (`run.py --commit SHA`), never the working tree,
  so an uncommitted edit is never drawn.
  The repository `run.py` is handed is the one you run in (its objects hold the commit); the lens file is the working tree's (`.canvas/lens.py`),
  committed or not, so a round of art direction needs no commit and the agent leaves the lens and settings uncommitted until the user is happy and says to
  commit them (it never commits in a user's repository unasked: SKILL.md).
- **One checkout a repository** (`<cache>/checkout`), moved to each commit: a fresh `git archive` for each commit would have the compiler type-check every
  module again (the index's marks hold the sources' absolute paths) and reinstall a TypeScript project's packages every time.
  It is made once by `git clone --shared --no-checkout` from the repository's git directory,
  so it borrows the repository's objects through `objects/info/alternates` (every commit of the repository is there with no fetch).
  For each scan `checkout --force --detach <sha>` then `clean -ffd` (no `-x`: what git ignores, `node_modules`, `.build`, stays; what git doesn't know goes,
  so what `prepare` makes should be ignored).
  Never `git worktree add`, which would show in the user's `git worktree list`.
  Its git is always run as `git -C <checkout> --git-dir=.git` (a cache inside some other repository is never taken for the checkout, or its work tree),
  with `core.hooksPath` off and LFS's filters empty (the pointer files are what the commit holds, as `repo` reads them).
  **It heals**: a checkout whose move fails (the source pruned an object the checkout borrowed, a git directory gone or damaged) is deleted,
  with the stamp beside it, and cloned again, saying so on standard error (`the checkout in the cache is broken (<git's first line>); making it again`);
  a move that still fails after that is the run's failure, naming git's first line and how many more it said (`first_line`:
  a checkout that fails says a line a file).
  A checkout made again has no `node_modules`, so `prepare` runs again.
  **Submodules are not checked out**: their paths are empty folders, and the lens's `repo` sees no file in them.
  The scan's `name` is the repository's, never the checkout's: the Swift scanner takes it from `Package.swift` and otherwise, as `scip_read.py` does,
  from `--name`, which `ingest` passes as the cache's `<name>` (the folder that holds the git directory, the same from every worktree).
  Swift's index stays in `<cache>/index`, built from the checkout, whose path doesn't change between commits,
  so the second commit type-checks only what changed.
- **A partial clone** (`git clone --filter=blob:none`, or `tree:0`: a remote with `promisor = true`,
  or `extensions.partialClone`) has only some of its commits' files and folders, and git fetches the rest from that remote when they are wanted.
  The checkout borrows the repository's objects but not its remotes, and the lens reads the commit with a cleared environment (no credentials:
  a lazy fetch there would fail, or wait on a prompt), so `ingest` fetches what the commit lacks (`fetch_missing`) before the checkout moves to scan it and
  before a lens of the repository's own runs, which reads the commit through `repo` (the default lens reads only the scan,
  so a kept scan drawn with it fetches nothing; the scan's key reads the commit's top-level tree first, which git fetches itself in a treeless clone):
  `git rev-list --objects --missing=print --no-walk <sha>` lists it, and it is fetched as git's own lazy fetch fetches,
  `fetch <remote> --no-tags --no-write-fetch-head --recurse-submodules=no --filter=blob:none --stdin` (with `fetch.negotiationAlgorithm=noop`),
  into the repository, with the user's environment; a level a request (a treeless clone's folders, then their files), at most three,
  after which what is still missing is the run's failure, as a fetch that fails is (git's words above it).
  A commit the clone has whole (one checked out) fetches nothing.
- **`prepare`** (the setting) runs in the checkout, once it is at the commit and a scan is to be made,
  when a hash differs from the one in `<cache>/checkout.prepared`: the hash of the commit's lockfiles (`package.json`, `package-lock.json`,
  `npm-shrinkwrap.json`, `yarn.lock`, `pnpm-lock.yaml`, `bun.lock`, `bun.lockb`, `Package.resolved`, `Gemfile.lock`, `poetry.lock`, `uv.lock`, `Pipfile.lock`,
  `Cargo.lock`, `go.sum`, `composer.lock`, `gradle.lockfile` and `requirements*.txt`, at any depth: their paths and blob ids from `git ls-tree -r -z`,
  read by `runner/lockfiles.py`, so no path is quoted and skipped) and the command itself.
  What it prints goes to `<run>/prepare.log`, and only a failure says it (its last 40 lines, then the log's path: `quietly`),
  since an install prints a line a package (a yarn install, ten thousand) that would bury `ingest`'s own lines and fill an agent's reading of the run;
  the `scip` command's likewise, to `<run>/scip.log`.
  The stamp is written only after the command succeeded (it is removed first), so a failing one stops the run and is tried again by the next,
  and it goes with a checkout that is made again.
  A move to a commit that changes none of them leaves what the command installed as it was.
- **Scans are kept by the commit's code and the scanner**: `<cache>/scans/<code>-<scanner>-<12 hex>.json`,
  `<code>` 40 hex digits of the sha256 of the lines of `git ls-tree <sha>` (the commit's top-level tree) but the `.canvas` entry (`code_key` in `ingest`),
  `<scanner>` `swift` or `scip` (also for `--scip INDEX`), and the 12 hex digits a hash of what made it: the scanner's own files (Swift's:
  the four scripts and `reading.py`; SCIP's: `scip_read.py`, `scip.py`, `reading.py`) and, for SCIP, the `scip` command (or the index given by hand,
  by its bytes).
  **Why not the commit**: SKILL.md has an agent leave the lens in the working tree until the user is happy and then offer to commit it,
  and a commit that changes only `.canvas/` moves HEAD; keyed by the commit, every round of art direction would have rescanned (`npm ci` and indexing,
  minutes each).
  Commits that differ only in `.canvas/` share a scan; any other change (a lockfile among them, and a `.canvas` below the top level) is another,
  and a scanner reads nothing from the top-level `.canvas`, since a target of the code never lives in it.
  The `scip` command's index is removed before it runs, and a command that writes none is refused (an index left by the commit before is never read as this
  one's).
  A later run on code with a scan of that key goes straight to the lens and says so (`the scan of <sha> is kept, so nothing is scanned`),
  moving no checkout and running no `prepare`; `--rescan` scans it again.
  The scan holds nothing of the commit (its `name` is the repository's).
  The last 20 scans are kept (by modification time; a run that uses one touches it), the rest are removed.
  `--scan FILE` draws from a scan given by hand and touches none of this: no checkout, no `prepare`, no scanner, no kept scan,
  and not with `--scip` or `--rescan`.
- **The same boards.**
  A lens must stay deterministic (below), and nothing else varies: the same commit, lens, app and macOS give the same plan (`plan.json`) and the same apply
  document, the same commit drawn twice, whatever the working tree holds, a lens committed or not.
  No board says which commit it shows (the line that once ended the first board's About note, `runner/stamp.py`, went with the note on 2026-10-22);
  a run's folder in the cache has its `graph.json`, and the scan its commit's code.
- **The codebase ingestion** is what the scanners, the lens and the driver make together; the board is what the code says.
  The scanner reads the code into the scan (Swift's four scripts, or `scip_read.py` with the `scip` scanner or `--scip`, on the checkout;
  the scan is kept by the commit's code, above; Swift's index is kept from run to run, below; an indexer reads only the files its projects take in,
  so `scip_read.py` says, after its counts, how many of the commit's files of the kinds the index read (an ending five of its files have,
  or half the commit's files with it: one `.js` config a project takes in doesn't make every script a source), tests aside, the index lacks,
  and the three folders most of them are in: `not_indexed`, from the checkout's `git ls-files`; and,
  since an import of a workspace package whose `package.json` names built files nothing built resolves to nothing,
  when of the dependencies the modules' own `package.json` files (the nearest at or above a module's folder,
  whose `name` is the module's) declare on each other, three or more, under a fifth show up as uses: `unconnected`,
  which says the two ways out (scan.md's Workspaces that resolve through built files); both lines start `scan:`);
  a target whose line in `Package.swift` ends `+ shipped`, the product and the tests of it ([build](build.md), What ships), is read two ways (`parse_package`):
  `deps`, what the line writes, is what the scan keeps and the board draws arrows from, so the app's card has no arrow to every plugin, and `links`,
  those and the modules of the plugins that ship, is what a compile of it reads, so its tests, which import plugins their line doesn't name, still type-check;
  a scanner also writes `name`, what the code calls itself (a lens may use it; the drawing's name is the repository's, not the scan's).
  **The Swift scanner is this repository's**: it relies on `// layer:` tags, `let ships` and `+ shipped`, and its own index build (`reference/scan.md` says so).
  The default lens (`lenskit/default.py`) makes the graph document: bands as ranked frames (`layout.rank`),
  by the modules' layer tags ordered by how deep their imports go, else by import depth; modules, and the parts of a module in parts,
  as subboards of the type Module whose `description` is what the module is, and a part's its holder and the other parts it uses,
  as mentions of their cards by key (the card's panel shows it, and the board has no About note; a module's imports are its arrows and never mentions,
  which would crowd the card's mentions, a ⌃⌥ hover's, with what its arrows show).
  **Given `roles`**, what kind of module each is (`[(title, words, color, [module])]`), each role is a type built on Module (`type:<Role>`, its color
  the type's `$color`), so a query for Modules still finds every card, and a module's card is of its role's,
  with the color as its `layout.look`: what is drawn for it, or for anything on its board, on another board is in that color ([digest](digest.md#looks)).
  A part's card has the color as its own, since a part of a surface is no Surface.
  A row of empty titled frames beside the types' card is the key to the colors (`legend:<n>:<Role>`, in the order given, none for a role no module has).
  The built-in types but File are gray then: the app gives a type with no color one of its own, and Folder's came out as an engine's purple.
  A module no role has is gray, of the type Module alone, and warned, as is a role's module the code lacks and one two roles have (it stays the first's).
  With no roles nothing is colored by module, since a color that says nothing is worse than none.
  **A module is in parts** past 60 files or 150 class cards (`derive.BIG_FILES`, `BIG_CARDS`, `folder_boards`): a part to each folder below the deepest one
  all its files are in, and to each file beside those folders when they are at most `LOOSE_MOST` (20; more stay on the module's board),
  a part as large in parts again, so the board of a module in parts holds cards alone, which is what digest lays out as a map.
  **Where the scan has cards**, a module's files are frames of the type File (`path` and `lines` values, `layout.stands`), a class card for each card of
  the file inside (`class:<path>#<type>`, `methods` a line a row), a file with none an empty frame, with no folder frames (a lens's own `groups` still frame);
  each call is an edge from row to row (`fromRow`, `toRow`, `channel` `calls`), and a use of a file by one that never calls it a `quiet` edge between
  their frames. A call is drawn once, however many places ask (`count` stays the scan's).
  **Without cards** (a scanner that says none, a module that has none, a document past `NOTES_MOST` or `CALLS_MOST`), files are notes of the type File,
  their words what they declare, in folder frames, and each use an edge weighted by the names used up to 4 (`layout.weight`).
  Modules' imports are edges between the cards either way; the types (File, Folder, Module) are on a board of their own,
  its card `board:Code types` under the bands (a frame of them there took a third of the window from the modules' cards, whose names were cut),
  **a repository's totals being formulas of Module**:
  `files` is `count({:is-a('File'):inside(:scope)}) + sum({:is-a('Folder'):inside(:scope)}.files)` and `lines` the same over `.lines`,
  so a card's foot says them, no description or note says a size in words, and no script adds anything up (a file's `lines` stays the scan's fact;
  a lens built on `default.build` adds its own types to that board and changes none of these; `canvas measure` gives a card its own size, the foot inside it,
  and a formula is text in `props` that `digest` never works out).
  Then `digest all <run>/graph.json --out <run>/out`, with `--on` and `--view` when set.
  Which edges are drawn, and where, is [digest](digest.md)'s.
  A note's `@[` is written `\@[` (a run of backslashes before it doubled), so a doc that shows a mention reads as text,
  and a mention of a node escapes `]` and `\` in its key (`lenskit.text.mention`).
  **Every node is keyed by the code and titled by what the code calls it.**
  The key is the same from commit to commit, which is how the app keeps the drawing: `module:<name>` (a part's `module:<module>/<part>`),
  `dir:<path>` for a folder's frame, `file:<path>`, `class:<path>#<type>`, `files:<path>` for a folder drawn as one note,
  `band:<title>`; a lens of its own adds `table:<name>`,
  `workflow:<path>#<name>`, `type:<Title>` and so on.
  A title is `props["title"]` and nothing makes it unique: two `index.ts` are two notes both titled `index.ts` and two boards may each have a frame `src`,
  and the lens renames, numbers and clips nothing (no `claim`, no ids, no naming report; those went with the app's own record of the drawing).
  A key two things come to gets `#2` after it (`_Build.free`); a name with half a character in it, a file's that isn't UTF-8,
  is given U+FFFD in a title and a key (`lenskit.text.whole`); a folder whose board would be named as a module is gets no board of its own (`derive.complete`).
  The builder (`lenskit.Graph`) holds no rule about kinds, attributes or titles and passes every field through; it refuses a duplicate key,
  an `in` or an end that names no node and an `in` in a circle, which are structure.
  What a kind takes is the app's to say (`digest check` and `canvas apply` ask it), and `layout` (`rank`, `pill`, `stands`, `look`, `weight`,
  `quiet`) is the render layer's hints, never placement.
  No node carries a `source`: the key says what it was made from.
- **The lens** is `<repo>/.canvas/lens.py` **in the checkout you run in, never read from the commit**:
  a function `digest(scan, repo)` returning the graph document as a dict (`{drawing?, layout?, nodes, edges}`; a `warnings` list, if it has one,
  is said on standard error and taken off), or, with no such file, `lenskit.default.digest(scan, repo)`.
  An agent writes it for a team over rounds of feedback (SKILL.md, below; the guide is `reference/lens.md`).
  `scan` is a `lenskit.Scan`, `repo` a `lenskit.Repo`; the file may import `lenskit` and anything beside itself.
  Runs must be deterministic, so `ingest` runs it through `runner/run.py` **twice**
  (`REPO SCAN GRAPH [--lens FILE] [--commit SHA] [--drawing NAME] [--drawing-default NAME] [--ranks WAY]`, the sha `ingest` resolved), concurrently:
  each run is `env -i` with only `PATH=/usr/bin:/bin`, `HOME` (a fresh empty folder, a different one each run), `TZ=UTC`, `LC_ALL=C`, `PYTHONHASHSEED` (1,
  then 2) and `PYTHONDONTWRITEBYTECODE=1`, started in a fresh empty folder as the current folder, as `/usr/bin/python3 -s -B runner/child.py` (not `-I` or `-E`,
  which drop `PYTHONHASHSEED`).
  `child.py` makes the clock read a different instant in each run (`time.time`, `time.time_ns`, `localtime`, `gmtime`, `ctime`,
  `asctime` and `strftime` without a time, `clock_gettime` of the real-time clock, `datetime`'s `now`, `utcnow` and `today`, `date.today`: 2001 in run 1,
  2020 in run 2, moving on as a clock does; `datetime.date` and `datetime.datetime` are subclasses with a metaclass that answers `isinstance` and `issubclass`
  as the real classes do, so `isinstance(datetime.now(), datetime.date)` holds and a `default=` hook that asks it is called).
  What a lens can import is `lenskit` (loaded from the skill's folder, which is not on `sys.path`, and `runner/` is taken off it) and what sits beside the lens,
  in the folder first on the path: a helper named `settings.py` is the lens's own, and the skill's `settings`, `run` and `child` are not importable by name.
  It loads the lens, runs it, checks the document's structure (a dict, `nodes` and `edges` lists, every node a non-empty string `key` no other has,
  every `in` and edge end a node's key, `warnings` a list of strings, everything JSON can hold) and writes the document as `json.dumps(indent=1)` in the lens's
  own order.
  `run.py` compares the two as text: a difference is refused, naming the first node or edge that differs (its number and both) and the usual causes (a set of
  strings, the clock, the environment or current folder, a file read outside `repo`); a lens that raises stops the run with its traceback (the child's own,
  naming the lens file), before `digest all`, and no `graph.json` is left; a run over 900 seconds is stopped.
  On success `graph.json` is the first run's, without its warnings (the first 20 said as `lens: ...`,
  all of them in `lens-warnings.txt` beside it when there are more, `SAID`; then a summary line with the node counts by kind and the processes' CPU time),
  and with the runner's two additions made after the comparison: the drawing's name (`--drawing`, the settings' or the option's, else the lens's,
  else `--drawing-default`, the repository's) and `--ranks` in the top-level `layout`, over the lens's.
  **lenskit** (`lenskit/`, no module-level state; `/usr/bin/python3` 3.9): `Scan` (`scan.modules` by name, test modules too; `scan.production`,
  the drawn modules' names, whose `deps` are among them; `scan.files` by `(module, path)`, production modules' only; `scan.uses` `(from, to, names)`,
  once a pair; `scan.cards`, the drawn files' class cards or None, and `scan.calls` between them; `module()`, `file()`, `Scan.load`),
  `Repo(root, commit="HEAD")` (below; the folder is kept private, `_root`,
  so a lens isn't invited to read the working tree), `Graph` (`node(key, kind, props=None, *, in_=None, layout=None, **more)` for any kind,
  `edge(source, target, props=None, *, from_row=None, to_row=None, key=None, layout=None, **more)` between nodes or keys, `get(key)`, `warn`, `finish()`,
  which checks the structure and gathers the warnings into the document; builder.py), `text` (`as_text`,
  `as_value` (the same for a value of `fieldValues`, at any depth), `mention` (by key), `whole`,
  `file_text` (`length=False` leaves out the length, for a File that holds it as a value), `declares`, `words` per language),
  `default.digest(scan, repo=None, **overrides)` (and `default.build`, the same before `finish()`, for a lens that changes the document), `yaml` and `sql`.
  **The default lens's overrides** are spec.py's names as keyword arguments, taking the values those took: `drawing`, `bands` (`[(title, [module])]`),
  `purposes` (`{module: text}`), `folder_purposes`, `folder_boards` (`{module: [part]}`), `groups` (`{board: [(title, [file], [subgroup])]}`,
  a group optionally with a key as its fourth member), `by_module` (`[(module, file)]`), `layer_names`; any other keyword is a `TypeError` listing these.
  What they leave out is worked out and what they name that the code lacks is passed over and warned (`lens: bands name modules the code lacks...`),
  as spec.py's were.
  **`repo`** reads one commit through git and never the working tree (an uncommitted edit is not seen): `files(pattern=None)` the commit's paths sorted,
  matching a glob over the whole path (`*` and `?` stay in a folder's name, `**/` crosses folders and may match none, `[abc]`; no `.gitignore` rules),
  `read(path)` (UTF-8, U+FFFD where it isn't), `read_bytes`, `exists`, `commit` (the sha), `name` (the folder's),
  from `git ls-tree -r -z` once and a `git cat-file --batch` kept open (`FileNotFoundError` for a path the commit lacks; a submodule is no file).
  **`lenskit.yaml.load`** reads block mappings and sequences, plain scalars (`null`, `~`, `true`/`false`, integers, floats; `yes` and `on` are text),
  quoted strings with their escapes (one that is no character, `\U00110000`, is a `YamlError`), comments, a byte order mark (passed over),
  `|` and `>` block scalars (`-` strips, `+` keeps the blank lines after the text) and one-line flow `[a, b]` and `{a: b}`,
  and refuses with a `YamlError` naming the line anchors, aliases and `<<`, tags, a second document, `? ` keys, tabs in indentation, flow over several lines,
  plain scalars over several lines and a key given twice.
  **`lenskit.sql.tables(texts)`** (a text, or migrations in order) gives `{name: Table}` with `Column(name, type, nullable, primary_key)` from `CREATE TABLE` (a
  table-level `PRIMARY KEY` too), `ALTER TABLE ... ADD [COLUMN]`, `DROP COLUMN`, `RENAME COLUMN` and `RENAME TO`,
  `ALTER COLUMN ... SET NOT NULL | DROP NOT NULL | [SET DATA] TYPE t` (and T-SQL's `ALTER COLUMN a t [NOT NULL]`),
  MySQL's `MODIFY` and `CHANGE` (a column keeps its place, and its primary key), and `DROP TABLE`, skipping every other statement, a table made `AS SELECT`,
  a temporary table, comments, `$$` bodies and an ALTER of a table no migration made.
  Comments and `$$` bodies are taken out in the same pass that reads the strings, so a `'--'` or `'/*'` is a string.
  `KEY`, `INDEX`, `EXCLUDE`, `PERIOD`, `FULLTEXT`, `SPATIAL` and `LIKE` start a table-level constraint only as one reads (a `(`, or a name and then `(`,
  and not a type: `KEY idx (a)` is one, `key varchar(10)` a column); a `CHECK (x IS NOT NULL)` says nothing of the column's nullability;
  a name may hold any letters; `AFTER x` and `FIRST` end a type.
  Limits: `[x]` identifiers, nested block comments, and a type this reader has never heard of after such a word (it reads as a constraint) are not read.
- **The boards hold the lens's boards and frames and no more.**
  A drawn shape is found as any other is, by its path; IngestTests and IngestExampleTests ask for them by path, with nothing filtered out of `inside`.
- **The skill an agent follows** (`SKILL.md`, rewritten whole for any agent that reads Agent Skills: it works through `ingest`, `canvas` and plain instructions,
  never one agent's own tools; under 500 lines and about 3,000 tokens, the detail in `reference/`).
  `ingest` is the script in the skill's folder, run by its path (`"$SKILL/ingest"`, `$SKILL` the folder SKILL.md is in),
  never assumed to be in the repository's `.claude/skills`.
  In the order a doer needs it: **Before anything** (the app's state, by the canvas skill's Check the app; where it draws:
  the root of the file in front or `--on`, the drawing kept by its name and updated by key, never touching a shape that isn't the drawing's; a commit is drawn,
  never the working tree).
  **Setting a repository up, round one**: survey (languages, package manager and workspaces, frameworks, the repository's conventions for what matters:
  Temporal, Lambdas, tables, controllers, jobs), recommend a picture, each part with its reason in the code (a count and evidence): the things,
  which kinds get types, whether files appear and as what (usually files of the type File, each thing joined to the file it is declared in;
  otherwise only where the code says so, which `reference/lens.md` lists), which relationships matter, what to leave out;
  ask only where the code leaves a real choice open, one question at a time, and decide the rest, saying why;
  write `.canvas/ingest.json` (the scanner and its pinned command, `prepare`, and `window`, set once from `canvas boards`' `view`),
  write `.canvas/lens.py` (the default lens built on with arguments and its files typed, from the bookshelf example,
  or a lens of its own with types and relationship types for the real things and their files, from the orders example;
  each decision of the picture a named rule), draw HEAD, read the run before the user looks (`lens:` warnings, `check`'s crowded frames and boards,
  the plan's line, what `apply` created, updated, deleted and overrode, the typed warnings;
  the run's `graph.json` and `out/` through `--where`) and fix the obvious, then show it.
  **Later rounds**: art direction (a lens that draws files plain, or leaves them out with no rule saying why, predates files as a type:
  the agent recommends them, and a yes is a named rule); shapes the user points at read with `canvas query ':selected'` and mapped back to the code by the
  node's key (and the row's `inside`) in the run's `graph.json`; each request a named rule in the lens with its reason and round,
  a rule that a request goes against named and asked about, never undone by a second; a round reruns only the lens and the drawing,
  read from the working tree (no commit between rounds: the agent offers to commit `.canvas/ingest.json` and `lens.py` when the user is happy,
  and commits only on a yes).
  **Any commit, and proposals** (`--commit REF`, a proposal a commit drawn as a drawing of its own, in a new file (`canvas new`) or under another name,
  and written on; drawing again touches only the drawing's own shapes).
  **Keeping the lens deterministic** (five lines: only through `repo`; sort; no clock; no environment; no network or randomness; Python 3.9;
  and what `ingest` refuses).
  **When things go wrong** (the lock, the app not running, a value the app refuses, a lens refused because its runs differ or because it raised,
  a scan that fails).
  `reference/lens.md` has lenskit's API as built (the scan, `repo`, `Graph`, the texts, `default.digest` and every argument,
  the YAML and SQL readers and their limits), types in a document (graph.md's format, how a lens writes a type, a type built on another,
  a note or a frame of it with values, a relationship type, its ends and a relationship; `is` a list of keys), files as a type (usually recommended,
  and when not: past 4,000 files, a thing to a file, configuration or data; few fields, `path` and `lines`, each a row on every file's note;
  yellow, a note's own color, so a file's frame, note and pill look alike;
  the default lens's file notes (`file:<path>`) typed on `default.build`, a collapsed folder's note left plain; in a lens of its own,
  a frame of files and each thing `declared in` its file, without which a board holds two pictures nothing joins; uses left plain arrows),
  named rules (a comment and the constant the code names; one request one rule, the reason and the round, general, read before changing,
  a contradiction asked about; what art direction comes to in a document's fields, `layout` and `props`),
  what a kind takes pointed at `canvas kinds` and the canvas skill's `reference/kinds.md`, not copied, determinism and the runner's isolation,
  Python 3.9's limits, and a short lens (docker-compose's services and `depends_on`, typed).
- **This repository's lens** (`.canvas/lens.py`; its rules, each with its why, are comments at its head) reads the registry report in the guide,
  so it is run on a scan when the report's lines or `PropertyOptIns` scopes take a new form (`runner/run.py . SCAN OUT --lens .canvas/lens.py` on a scan by
  `scanners/swift_analyze.py`, its `lens:` lines read).
  A module's card is of its role's type, which the default lens builds on Module (whose formulas say its files and lines) from the `roles` this lens gives,
  and the lens adds only its own types to the default lens's board of them.
  Its table of roles (`ROLES`: each one's name, words, color and tags) is held to the guide's and to `Package.swift`'s lines by `RolesTests` (SkillToolsTests).
- **The worked examples**, both TypeScript monorepos of npm workspaces with a `scan.json` written for the example as scip-typescript and `scip_read.py` would
  make it (the README says so, and that a real repository's is made by `ingest`), no `package-lock.json` (said in the README),
  a `.canvas/ingest.json` (scanner `scip`, scip-typescript pinned at 0.4.0 over the projects, `prepare` `npm ci --ignore-scripts`, a `window`),
  a lens built on lenskit whose decisions are named rules, and a README of what it shows and the questions it answers, as `query` blocks the tests run.
  Both type their files, as most repositories set up will, and every node is keyed by the code.
  **`examples/bookshelf`**, the usual setup, drawn as its packages and files: `packages/shared` (a book, a member, a loan, the days a loan keeps;
  its `package.json` names its sources, so imports resolve without a build), `apps/api` (a router, `routes/`, `db/`), `apps/web` (`pages/`,
  the calls to the API, the pieces a page is drawn with), twenty files; its lens is the default lens with its bands named (rule apps-over-libraries `BANDS`),
  whose files are Files and packages Modules (their totals, `files` and `lines`, answer `:is-a("Module")[fieldValues.lines>120]`), uses plain arrows;
  its scan was made from its sources by a script, with the scanner's own doc readers, uses from the imports,
  each name resolved to the file that declares it (through the shared package's barrel) and `export *` as `*`, as the orders scan has them.
  **`examples/orders`**, drawn as its own things and their files: a TypeScript monorepo of npm workspaces, about twenty files: `packages/shared` (money, ids),
  `packages/db` (a client, and functions whose SQL inserts into, updates and selects from the tables), `services/orders` (Temporal:
  `workflows/checkout.ts` and `refund.ts` through `proxyActivities`, `activities/*.ts` calling the db package, `worker.ts` with its task queue),
  `services/billing` (two Lambdas in `serverless.yml`, `src/handlers/*.ts`), `db/migrations/*.sql` (customers, orders, payments, refunds,
  and an `ALTER TABLE ... ADD COLUMN`).
  Its scan's modules are a workspace package each, with declarations with their lines and uses across packages through the db package.
  Its lens: types Workflow, Activity, Lambda, Table (a table's values its columns as the migrations leave them, as strings, and the migrations that made it,
  and a formula for its color, `if(count(readBy) = 0, 'red')`, so one that nothing reads is red: rule unread-tables-are-red `FORMULAS`), File (a service's file:
  its `path` and `lines`) and Collection (a service's frame of workflows, activities, Lambdas or files: `holds`, the kind of thing;
  the worked example of a frame of a type, rule collections-are-typed `COLLECTIONS`), relationship types `runs` (Workflow to Activity, with its step),
  `reads` and `writes` (Activity or Lambda to Table, with the db functions it goes through) and `declared in` (Workflow,
  Activity or Lambda to the File its declaration, or its handler, is in, Only one at each, where Workflow and Activity once held a `file` string),
  all found by convention (workflow and activity folders, `proxyActivities`, `Worker.create`'s `taskQueue`, serverless.yml through the YAML reader,
  migrations through the SQL reader, and a function's tables from the SQL strings in its body and in the functions it calls, followed through the scan's uses,
  a body being the lines from a declaration to the next); the root holds a frame of the services, one of the tables (Database:
  a frame called Tables gave draw's near-miss warning beside the type Table) and one of the types, in rows; a service's board a frame each of workflows,
  activities, Lambdas and files, each of the type Collection (every file of the service the scan has, titled by its file name,
  or by the shortest end of its path that no other file of the frame ends with where two share a name,
  `activities/index.ts` and `workflows/index.ts` (`short_names`), so no two of a frame share a path, its words `file_text(.., length=False)`;
  a package's files not drawn, as its module isn't, and no file-to-file arrows); its decisions are named rules, each with its constant in the code,
  as `reference/lens.md` says a rule has one (services-are-folders `SERVICES`, temporal-by-folder `WORKFLOWS`, `ACTIVITIES` and `PROXY`, task-queue-from-worker,
  lambdas-from-serverless, tables-from-migrations, tables-through-sql `STRING` and `TOUCH`, files-are-typed `FILES_FRAME`, things-in-their-files,
  every-activity-is-run, tables-on-the-root `ROOT_FRAMES`, workflows-on-top `SERVICE_FRAMES`, keys-are-the-code (`workflow:<path>#<name>`,
  `activity:<path>#<name>`, `lambda:<serverless.yml>#<name>`, `table:<name>`, `file:<path>`, `module:<service>`, `type:<Title>`;
  a name two services share is the bare name in both, the keys telling them apart) and collections-are-typed from a second round).
  **What a reviewer found, and the lens now does**: a table is taken only after a SELECT, INSERT, UPDATE or DELETE in the same string (`EXTRACT(.. FROM ..)`,
  `FOR UPDATE OF`, prose with `from`, a `WITH` name and `IS DISTINCT FROM` are no tables),
  `proxyActivities` is read as a namespace too (`const acts = proxyActivities(...)`, `acts.a()`), and through the SDK imported as one (`wf.proxyActivities`,
  as half of Temporal's own samples write it), a `serverless.yml` whose `functions` is a string (`${file(..)}`) or whose top is no mapping is warned and left
  out, a multi-line JSDoc gives its first sentence, and the lens warns of what it can see and passes over (a workflow file that mentions `proxyActivities` and
  runs nothing, a module outside `services/` with `workflows/` or `activities/` folders).
  **What it documents instead of fixing**: reads and writes follow exported functions only, so a private helper that holds the SQL,
  an ORM or a class-based data layer gives none and says nothing; an exported helper in `activities/` is an activity,
  and `:incomplete` while no workflow runs it (the README's "What the lens does not read" and `reference/lens.md`'s "What a lens's conventions miss").
  `run by` is Needed, so `sendReceipt`, an activity no workflow runs, is `:incomplete` by design.
  Its README says what it shows and the questions it answers, as `query` blocks the test runs.
  The shipped copy of the skills keeps the examples' `.canvas` (`canvas-ingest/examples/*/.canvas`; build.sh drops every other dotfile, and any other `.canvas`:
  [build](build.md)).
- **Scale.**
  The default lens does no board's work over every file or every module: files are grouped by module once (`derive.folder_boards`, `full_groups`,
  and `_Build`'s index of a folder's outgoing uses), and module levels (`derive.levels`) are Tarjan's with a stack of its own,
  so a chain of thousands of modules is no recursion (3,000 modules in 60,000 files took 27 s a run, and takes under 1).
  One query lists at most 10,000 titles, and a monorepo has many thousands of files: a document has at most `NOTES_MOST` (4,000) files and class cards
  and `CALLS_MOST` (40,000) calls, past which files are notes with no cards, and past 4,000 file notes the default lens draws a folder's files as one note
  (`default.collapse`).
  It collapses folders (a folder's own files, not its subfolders'; one with two files or more) one at a time,
  the deepest first (a module's own files are depth 0), then the one with the most files, then by `(module, path)`, until at most 4,000 notes are left,
  and warns how many folders it collapsed and into how many notes (and when none are left to collapse and it is still over).
  A collapsed note is titled for its folder (`folder/`, `Module/` for the module's own files) and keyed `files:<path>`, is a Folder (values `path`,
  `files` and `lines`, which the cards' formulas count) and lists each file with what it declares (at most four names, cut to 60 characters,
  300 files and then `+N more files`), sits in the frame of its first file that has one, and takes its files' edges: those inside the folder are dropped,
  the rest merged by pair of ends with their weights added up to the cap of 4.
  Under 4,000 files nothing changes.
  That bounds the document, not a board.
- **Swift's index** (`scanners/swift_index_build.py`, `swift_index_read.py`): which file uses which comes from the compiler's index,
  which the ingestion makes itself, since nothing here builds with one: every module of `Package.swift` type-checked with debug flags (`-D DEBUG`,
  as test.sh builds, so a test's use of a DEBUG-only hook resolves), its interface first for the modules that import it (function bodies skipped,
  as build.sh's interface job skips them), then its index, in a store of its own (`<cache>/index/store/<Module>`).
  A module is one whole-module compile (`-wmo`): left to split a module among the cores, the compiler checks much of it once a part,
  three times the work for the same index.
  **Only what changed is made again.**
  An interface and an index are each kept with a mark, a hash of what they were made from (`made_from`: the compiler's version, the command,
  the module's sources by their bytes, and the interfaces of the modules it depends on, directly or through another, by theirs),
  and a compile runs only when that isn't what is there now.
  An interface keeps its bytes through an edit inside a function or a line added above one, so such an edit makes its module again and no other;
  an edit to what a module declares (a private declaration too) makes every module that depends on it again.
  **What is kept is always whole, and always what its mark says** (`make`): a compile writes to a folder of the run's own (`index/part`),
  which takes the kept one's place (`mods/<Module>`, `store/<Module>`) only after a compile that worked, its mark already in it,
  from sources still as they were when it began (else the run fails, saying so, as build.sh does).
  So a compile that fails or is stopped changes nothing, a store is made anew each time (a store keeps the records of files since changed),
  and a compiler left running by a run that was killed writes where no run reads.
  **A compile reads no interface its mark doesn't cover**: its `-I` is a folder for each module `Package.swift` says it depends on, directly or through another,
  as build.sh has it, so an import that isn't declared fails (`no such module`), and is never an index an edit to that module would leave stale.
  What a module since removed left (its store, its interface) is deleted when a run starts, since the reader would take it for code that is there,
  and one build of an index runs at a time (a lock in `index`).
  The SDK is chosen as build.sh chooses one, and the choice kept (`index/sdk`, for this compiler and this `SDKROOT`):
  asking the compiler about an SDK it rejects takes ten seconds.
  The reader takes one store (Xcode's, `swift build`'s) or a folder of them and reads their records in name order, once,
  so the scan is byte for byte the same from run to run (it sorts what it writes).
  `ingest` says how many modules were type-checked; deleting `index` starts over.
- **Cards and calls** (`scanners/swift_classes.py`, fed by the reader): the store says each symbol's kind, parent and the property an accessor is of,
  the type an extension extends, and which symbol each call, read or write is in.
  A local is the member that holds it and an accessor its property (`member`).
  **A card** is a member's outermost type in the file the member is written in, so an extension in another file is a card of its own
  (`<type>+<file>`, `kind` `extension`), and a file's free functions are one card (`functions`).
  **A row** is a member other cards can ask (a method or function, never an initializer) that another card calls; or one that nothing in its own card calls,
  being a method, a view's `body` or an initializer (the system calls it), if it asks another card for something.
  A card's helpers are no rows: **a call** is what a row ends up asking of another card's row through them (`asks`), at `count` places.
  **No call is dropped:** one no row leads to (made in a computed or static property, an initializer or a `deinit`, or in a helper only those reach)
  is said from its card itself (`from: [card, null]`), once a thing it calls, so a card may have calls and no row.
  A type with no rows and no such call has no card.
  Rows of one name are told apart by zero-width marks after it, in the order they are written, counted over all the card's methods of that name,
  rows or not, so a row keeps its name when another of them becomes a row.
  A row's labels are the symbol's name's, and for each `_` the parameter's own name (`unit(scale)`), read from the source's list where that reads
  as the symbol's name has it (as many parameters, each label agreeing), else `_` stays; the return type is read from the source too.
  A definition with the implicit role is no method (what a macro makes, as `access(keyPath:)` of `@Observable`); accessors stand for their property.
  Test modules have no card and no call, and their uses are the scan's all the same.
  For Infinite Canvas this is 2,255 cards, 7,359 rows and 19,305 calls, and reading takes some 4 s of CPU more than the uses alone did (10 s against 6 s).
  A file that is a frame and one that is a note share no channel, so an edge between them is `"channel": "none"`.

## Testing

- The tests of `ingest` are in two executables, by whether they start the app.
  `Tests/CompositionTests/IngestTests.swift` (`ingestFrontBoardTests`, `ingestNamesTests`, `ingestSwiftIndexTests`, `ingestRegroupTests`, `ingestRecordsTests`,
  `ingestCommitsTests` and `ingestCodeKeyTests`: suites of a test or three, of about equal time,
  so a sharded run deals them out) holds the ten that draw into the app (and CompositionTests' `ContractsTests` the four contracts at once:
  a test plugin's property on the shipped frame, listed by `canvas kinds`, set by a lens, passed through the graph document and drawing.json untouched,
  held by the frame in the file, and the drawing's record by key, the frame's id kept on a redraw),
  each with a `CANVAS_INGEST_CACHE` of its own in a scratch folder and scratch git repositories there (never this one;
  `git` with none of the user's configuration), the app's end a `CommandServer` on the test's own socket (never the app's) and `canvas` as built.
  `Tests/SkillToolsTests/IngestTests.swift` (`ingestScriptsTests`, `ingestLensTests`, `ingestBigScanTests`, `ingestPrepareTests`,
  `ingestLockfilesTests` and `ingestCheckoutTests`, grouped the same way) holds the rest in an executable that links no plugin (it depends on CanvasRPC,
  SkillTesting and TestKit; [testing](testing.md)), so an edit to a plugin doesn't rerun them: the same cache and scratch repositories, and,
  for what `ingest` passes the driver or refuses before the app is asked, a copy of the skill with a stub driver beside it that logs its arguments and draws
  nothing (`stubbedSkill`, in its `IngestHelpers.swift`), the lens runner and the scanners run on their own, and lenskit's readers,
  `Graph` and the lenses as scripts of Python (`Scripts/gaps.py`, `readers.py`, `builder.py` and `lenses.py`, run with the skill's folder,
  and a scratch folder for the last, as their arguments).
  What both executables use is SkillTesting's (`Tests/SkillTesting`): the skills' folders, scratch git repositories, `ingest`, `cacheFolder`,
  `lensRunner` and the scans `tinyModel` and `awkwardModel`.
  No test reaches the network.
- `ingest --scan FILE` (a scan written by hand in the cache's folder) on a two-module scan with a `lens.py` of overrides that leaves out a file and names a
  module the code lacks (both said, neither stopping it), drawn on the root of the file in front: bands, cards, no note of what the whole is,
  the document's ranks and the left-out file's frame; then a rerun, which updates the drawing in place (the same name, so the app's record by key;
  nothing is taken back first), `--ranks` rows and columns, `--on` a subboard, and what stops it before a graph is made: a `spec.py`,
  a scan or a commit that is none, a scanner it can't find.
  A second scan has awkward names (a module called what a band is, a `]` and a `\` in names, one over 80 characters, paths that differ only by case,
  an `@[` in a doc and in the repository's name): drawn and checked (`digest check`), a `]` and a `\` escaped in a mention (`lenskit.text.mention`) and a card's
  description its purpose and size, mentioning nothing; three files called `main.swift` and two `index.ts` are notes of one title each,
  told apart by their keys (`file:<path>`), and `canvas query` finds the three with the frames each is inside; a module called what its band is,
  with two folder boards whose cards' descriptions mention it from its board, is drawn with all its descriptions, each mention naming a key and so one shape;
  a module whose two folder boards differ only by case, and files `README.md` and `readme.md`, and folders `Util` and `util`, draw.
- The lens: the default lens against fixture scans (tiny, awkward, awkward with a big module) and against the overrides a spec.py once gave:
  every node keyed by the code (`module:`, `dir:`, `file:`, `files:`, `band:`), titled by its name, with its `description` or `text`,
  and `layout` for ranks and weights; every `in`, edge end and mention naming a key; no `id`, `source`, title rule or naming report;
  its `lens:` lines (a name the overrides give that the code lacks).
  The fixtures' documents are recorded by the command that makes them and never edited by hand.
  A lens that regroups files by a naming convention, built on `Graph`, drawn and checked (`digest check`), then again in place;
  lenses refused (a set of strings, `time.time`, `date.today`, `datetime.now`, `os.environ`, `os.getcwd`) naming the first node or edge and the cause,
  nothing drawn and no graph kept, the sorted set accepted, a document of the wrong structure refused (a key twice or none,
  an `in` or an end that names no key); a lens that raises (the traceback, no graph, the lock freed); `repo` over a committed file edited,
  one removed and one added in the working tree (it sees the commit), its globs, a lens committed and then edited (the working copy runs),
  and a `spec.py` refused (before the driver is asked); the YAML and SQL readers on small texts (what they read, what they refuse, what they skip),
  and again on the words, strings and shapes that fooled them (`key text PRIMARY KEY`, `'--'` and `'/*'` in a default, `CHECK (x IS NOT NULL)`, `ALTER COLUMN`,
  letters outside ASCII, `AFTER`, `TEMP`, a BOM, `|+`, `\U00110000`) and a reverse-ordered chain of 500 modules; a lens helper named `settings.py` beside it,
  the skill's modules not importable, `datetime`'s `isinstance` answers and a `default=` hook, and the clock refused through `strftime`, `asctime`, `ctime`,
  `localtime`, `gmtime` and `clock_gettime`; 2,000 modules in 30,000 files under a CPU budget;
  5,000 files in 50 modules giving 4,000 notes (250 folders of five, the first by path), merged weights at most 4,
  every key unique (`File0.ts` is in every folder, in different keys), `check` finding nothing, and the processes' CPU time under a budget (the child's,
  never the wall clock); `default.collapse`'s order.
  The runner adds the drawing's name (`--drawing`, the lens's, `--drawing-default`) and `--ranks` after the comparison.
  The default lens on a scan with cards, written in the test: file frames that are Files and stand, their class cards, calls from row to row,
  a quiet link for a use with no call and none where there is one, a module without cards keeping notes, no folder frames,
  a module in parts past the limits (the parts below its one folder, a file beside them a part of its own), and past 4,000 files and cards, notes, said.
  The scanner's cards and calls, a package of two modules indexed by the real compiler: an extension in another file, free functions, two methods of one name,
  an initializer, a private helper a call goes through, a method nothing calls, a type with nothing to say, and the calls' counts.
  A scan whose folders repeat names (three packages each with a `src`, an `index.ts` and a `util.ts`, two with a `Page.ts` in a folder of pages,
  one with a second `util.ts` in `test`) drawn by the default lens as it is: no title changed,
  `canvas query` finding the four `util.ts` and the three `src` by where each is.
  `Graph` itself, in a Python script (`Scripts/builder.py`): props, layout and keys passed through as given, an unknown kind and attribute let through,
  a node with neither props nor layout bare, two nodes of one title kept, a key twice or empty or not a string refused,
  an `in` or an end that names no node refused, an `in` in a circle refused, `get` by key or node, `mention`'s escapes.
  The lenses (`Scripts/lenses.py`): the default lens and both examples through the runner on their scans, well-formed, every file keyed and typed,
  the ranks and the name added only by the runner, the default lens's three types (File, Folder, Module) on the board `Code types`, its card under the bands,
  no card saying a size in words, and a lens's change to a type's nodes leaving the next document's alone.
- The worked examples (`IngestExampleTests.swift`, `ingestExampleTests` and `ingestExampleTests2`):
  each example copied (but its scan) into a scratch git repository and committed, drawn with `ingest --scan` its checked-in `scan.json` (its scip command never
  runs), with a cache of its own and the test's own server (`drawExample`); the lens warning of nothing,
  the digest checking with no error or warning (`digest check` under jsc), and `canvas apply` accepting the document,
  every warning and problem one a typed drawing gives by design (`expectDrawnByDesign`, read from the run's `out/results/apply.json`: orders' `sendReceipt`,
  an activity no workflow runs, its Needed `run by`; bookshelf's none; nothing a phase of the drawing said mid-way, which `canvas apply` leaves out,
  [drawings](drawings.md)).
  Orders: no About note on the root, eleven Files (the two `index.ts` titled `activities/index.ts` and `workflows/index.ts`,
  a name no other file of the frame has bare) and each of its twelve workflows, activities and Lambdas `declared in` the File its key's path is,
  five Collections (the typed frames: `:is-a("Collection")`, and `[fieldValues.holds="Lambda"]` finds the Lambdas').
  Bookshelf: a File for each of the scan's twenty files, its path and length its values and its words without the length, File the one type,
  `:is-a("File")` the digest's, each package's `files` and `lines` as the app works them out (`--fields computed` of `:is-a("Module")`) the scan's own sums,
  nothing `:incomplete`, `:invalid` or `:warned`, and every `query` block of its README (values by number and by the start of a path, two together,
  a use read through a pill as the file).
  The lens's limits (`the orders lens passes over ...`, in SkillToolsTests' `ingestBigScanTests` since it needs no app: the runner over a scratch repository,
  a scan written in the test and the example's lens): a `serverless.yml` of `functions: ${file(..)}` and one whose top is a list warned by file,
  the SQL words that are no tables (no warning, the reads of the tables that are), a workflow through a namespace giving its `runs` and steps,
  one through `wf.proxyActivities` giving its runs, one whose proxy a helper makes warned, a multi-line JSDoc's first sentence,
  a module outside `services/` with a `workflows/` folder warned.
  Orders' `canvas query` then answers as the document says: the notes of each type, File among them (`:is-a`),
  the relationship types (`sticky-note[relationship]`, `declared in` among them), the arrows of each relationship type (`arrow:is-a`),
  for each table who reads and who writes it in one hop (`:start-of(arrow:is-a("writes"):ends-at("orders"))`) and the workflows that do through the activities
  they run in two (`:start-of(arrow:is-a("runs"):ends-at(...))`, through the tables' pills), `:incomplete` only `sendReceipt`, no misfit,
  and every `query` block of the README as its first line says; and the table that loses its last reader (`canvas draw` deleting the arrow) is the one
  `:is-a("Table")[color="red"]` finds.
  A third test draws the lens over two services that each have a `syncWorkflow` that runs a `notify` that writes an `outbox` table: the repeated workflows,
  activities, files (`sync.ts`, `notify.ts`) and `Workflows`, `Activities` and `Files` frames are bare names with keys of their own,
  the `runs` and `declared in` arrows name them by key, `check` is clean, and `canvas query` finds each by where it is (`:is-a("Workflow")`,
  who writes the table, what one service's workflow runs, asked for by the path `"@shop/orders" > "Workflows" > "syncWorkflow"`).
- SkillTests: canvas-ingest's pages (SKILL.md, the references, each example's README) give `ingest`, where they run it (a line of a fenced block or a code span,
  after the word `ingest`), only options `ingest --help` lists (and `--help`), and SKILL.md or a reference names every option it lists;
  the shipped skills' Agent Skills test covers canvas-ingest with the others.
- The settings (stub driver): the keys read and handed on (`--ranks` into the graph's `layout`, `--view`, `--drawing`, the run's folder),
  each beaten by its option and only that one, an unknown key warned (`mess`, the dial that was, among them),
  a bad value refused naming its key and before the driver is asked.
  What to scan with: a `Package.swift` is Swift's without settings, anything else refused with what to write,
  `scip` run at the root with `{index}` the file read, `prepare` run first and a failing one stopping the run.
- The scan's key (a scratch repository with a counting `scip` and `prepare`, the test's own server, a lens that makes a note for each file):
  a commit that changes only `.canvas/lens.py` and `ingest.json` scans, prepares and checks out nothing,
  says the scan is kept and draws the new lens's picture in place of the first; an uncommitted lens draws too; a commit that changes a file scans again;
  the first commit drawn again from its own scan; `--rescan` scans.
- The cache: two worktrees of a scratch repository share one (its name and hash as specified, from inside a folder of a worktree too),
  another repository has its own, a scan one wrote is the other's to draw from, nothing is written into either, and the last five runs are kept.
  The lock: a live holder refuses a second run at once naming its pid and is left alone, a dead one's is taken over,
  the lock is the run's own while the driver is asked, and it is freed when the driver refuses and when the run is stopped.
- The commit (a scratch Swift package in a scratch repository with two commits, the real compiler, the test's own server giving a build):
  each commit drawn as its own board (the second commit's note for the file that grew says so, and the plan differs),
  the first commit's every module type-checked and the second's only the module that changed (a body edit in Kit: `type-checked 1 of 3`,
  `indexes: made 1 of 3 (Kit)`), a working-tree edit and a file git doesn't know never shown,
  the same commit drawn twice with byte-identical `plan.json` and apply document (the second goes straight to the lens and scans nothing;
  scanned again with `--rescan` it type-checks nothing and is the same still), back to the first commit giving the first plan again,
  and the user's `git worktree list` as it was.
  A scan given by hand: a lens that calls the default lens draws what the default lens draws, and the same board whether it is committed or not,
  with the working tree edited; `--scan` with `--rescan` or a missing file refused, `--skip-read` unknown, and no checkout made for a scan given by hand.
  The checkout (stub driver, a `scip` command that counts its runs): borrowing the repository's objects (`alternates`), moved to each commit,
  an untracked file removed and an ignored one kept, a scan kept and nothing moved or scanned for it,
  `--rescan` scanning the commit's file though the working tree's changed, a revision resolved to its sha,
  the scan files named `<code>-<scanner>-<12 hex>` (the code's hash, no commit's sha) and another command another scan,
  the last 20 kept (the oldest by modification time removed), a checkout whose alternates are gone and one whose git directory is gone made again with the words
  said, and a commit that is none refused before the driver is asked.
  `prepare` (the same stubs, its command counting its runs outside the checkout): the first scan, a commit that changes no lockfile, a lockfile changed,
  one added at depth, `requirements-dev.txt` at depth, files that are not lockfiles, the same commit scanned again, the command changed,
  a failing command leaving no stamp so the next run tries again, a checkout made again, and each of the other lockfiles and manifests (`package.json`,
  `Cargo.lock`, `go.sum`, `composer.lock`, `Pipfile.lock`, `gradle.lockfile`, `bun.lock`, and a path git would quote) added and changed.
  A long `prepare` (`sleep 47`) stopped by a `TERM`: `ingest` ends at once with 143, the lock is freed and no `sleep` is left.
  The `scip` command in a shell of its own (`CACHE` unset in it, an unset name harmless), an index left by the commit before removed,
  and a command that writes none refused with no scan kept.
  `ingest` on a folder that is no repository names it.
- The drawing: the driver is handed `all <run>/graph.json --out <run>/out` and, when set, `--board ID`, `--on NAME` and `--view WxH`;
  the document carries the drawing's name (the settings', `--drawing`, the lens's, else the repository's folder name,
  the same from two worktrees) and the ranks; a second run with the same name is the app's to update by key (the tool's own tests hold `canvas apply`:
  [digest](digest.md)).
- Swift's index: a package of three modules and a test target written to a scratch repository and indexed by the real compiler (`swift_index_build.py`,
  with the SDK build.sh chose, `build/.sdk`, as `SDKROOT`), held to what it says it made: everything the first time, nothing the second,
  one module after an edit inside a function, a module and what depends on it (and not the module that doesn't) after an edit to what it declares,
  the index kept and still read after a compile of it failed (and not made again once its sources are back as they last compiled),
  an import `Package.swift` doesn't declare failing, and nothing left of a module since removed;
  to the uses the scanners write from the stores (a store a module, and one store alone); and then to `ingest` run on the committed package for real (no
  settings but `prepare`, so the scanner is Swift's by its `Package.swift`; run in the checkout, not the repository), against the test's own server,
  type-checking every module once (the checkout's path is not the repository's, which the steps before it indexed) and none on a rescan,
  and drawing what it scanned.
  A package whose product is a list of plugins, as this one is: a line that ends `+ shipped` type-checks against the plugins' modules,
  and the scan keeps the line's own dependencies.

## Not built

- A live trial of the skill: no agent has yet followed SKILL.md through the rounds on a real repository (the first target is a TypeScript monorepo with
  Temporal, Lambdas and Postgres); the example's scan is written by hand, and scip-typescript 0.4.0's command over a workspace's project folders is untried here
  (no network).
- A lens kept in a file apart from `.canvas/lens.py`; the lens's reading anything outside `repo` is not stopped,
  only caught when it changes a digest (a file outside the commit that never changes goes unseen).
  The line of what drew a board names the lens file's content, not helpers beside it that it imports or lenskit when a lens uses it,
  so an edit to those changes a board and not its line.
- Submodules in the checkout (their paths are empty), and a scan keyed by what `prepare` installed:
  a scan made before a lockfile's packages changed is kept for its commit's code and scanner (`--rescan` makes it again).
- `repo.name` is the folder `ingest` was run in (a worktree's name), where the scan's `name` is the repository's:
  a lens that titles a board with it draws differently from two worktrees.
- Collapsing past a folder's own files: a codebase whose folders each hold a single file stays over 4,000 notes, said.
