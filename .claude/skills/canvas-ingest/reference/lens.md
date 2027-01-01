# Writing a lens

A lens is the repository's own picture of its code: `.canvas/lens.py`, a function `digest(scan, repo)` that returns a graph document ([its format](../../canvas-digest/reference/graph.md)) keyed by the code. `ingest` reads it from the folder you run in, never from the commit drawn, so an edit counts at once, committed or not. It runs it twice, isolated, and refuses it when the two documents differ ([Determinism](#determinism-and-the-runner)). Without a lens, `ingest` draws with the default lens.

A lens finds the things (by the repository's conventions, through `scan` and `repo`), names each by a key from the code and a title the code gives it, and says how they connect. It never places a shape (its say in layout is `layout` hints), never reads anything but `scan` and `repo`, and never decides what the app allows: it writes what it wants, and the app says no. What a kind takes is `canvas kinds`, and the canvas skill's [reference/kinds.md](../../canvas/reference/kinds.md) (generated from the app).

A lens imports `lenskit`, which is in the skill's folder (`ingest` puts it on the path), and anything in the folder beside `lens.py`. [The bookshelf example](../examples/bookshelf/.canvas/lens.py) and [the orders example](../examples/orders/.canvas/lens.py) are whole lenses built on it.

## Contents

- [Two ways to start](#two-ways-to-start)
- [The scan](#the-scan)
- [repo, the code at the commit](#repo-the-code-at-the-commit)
- [The graph builder](#the-graph-builder)
- [The texts](#the-texts)
- [The default lens and its arguments](#the-default-lens-and-its-arguments)
- [Reading YAML](#reading-yaml)
- [Reading SQL migrations](#reading-sql-migrations)
- [Types in a document](#types-in-a-document)
- [Files as a type](#files-as-a-type)
- [Named rules](#named-rules)
- [What a lens's conventions miss](#what-a-lenss-conventions-miss)
- [Determinism and the runner](#determinism-and-the-runner)
- [Python 3.9](#python-39)
- [A short lens](#a-short-lens)

## Two ways to start

- **The default lens, with arguments.** For a repository whose picture is its modules: modules as cards in bands, a module's files as notes in frames, imports and uses as arrows.

  ```python
  from lenskit import default

  def digest(scan, repo):
      return default.digest(scan, repo, bands=[("Apps", ["web", "api"]), ("Libraries", ["core"])])
  ```

  Its files are notes of the type File and its cards are Modules, which say how many files and lines they hold by formulas ([Files as a type](#files-as-a-type)); `default.build` with the same arguments gives the graph before it is finished, to change the picture. The bookshelf example is one.

- **A lens of its own**, built with `lenskit.Graph`. For a repository whose picture is its things: services, workflows, Lambdas, tables, and usually the files they are declared in. Find each by the repository's convention through `repo` and the scan, make the kinds types, and connect them with relationships. The orders example is one.

## The scan

`scan` is a `lenskit.Scan`, the scan the scanner wrote ([its format](scan.md#scanjson)), with lookups:

| member | what it is |
|---|---|
| `scan.language` | `"swift"`, `"typescript"`, ...: the words a note uses |
| `scan.name` | what the code calls itself (a Swift package's name, else the repository's), or None |
| `scan.modules` | `{name: module}`, test modules too. A module is a dict: `name`, `path` (its folder), `deps` (the drawn modules it imports), `test`, `layer` and `tag` (the first word of its tag, and the whole of it), `files`, `lines`, `doc`, `folders` (`{folder: doc}`) |
| `scan.production` | the names of the drawn modules (not tests), in the scan's order |
| `scan.files` | `{(module, rel): file}`, production modules' files only. A file is a dict: `module`, `rel` (its path in its module), `path` (in the repository), `lines`, `doc`, `api`, `decls` |
| a file's `decls` | `[{name, kind, visibility, line}]`: its top-level declarations. `kind` is `type`, `function`, `extension`, `value` or `other`; `visibility` `public`, `internal` or `private`; `line` from 1 |
| `scan.uses` | `[(from, to, names)]`: file `from` uses file `to` (each a `(module, rel)`), once a pair, with the names it uses (`["*"]` for a whole file: `export *`, a namespace import). Test modules' uses are in it too: keep those whose ends are in `scan.files` |
| `scan.module(name)`, `scan.file(module, rel)` | one of each |
| `Scan.load(path)` | a scan from a file, for trying a lens by hand |

A declaration's `line` is where it starts, so a function's body is the lines from its line to the next declaration's (the orders lens's `Code.body`). Which file uses which comes from the compiler's index, so it follows imports across packages and through re-exports: a call from a service into a db package lands on the file that defines the function. That holds where the indexer resolves the packages: one whose `package.json` points at built files nothing built resolves to nothing ([scan.md](scan.md#workspaces-that-resolve-through-built-files); the scan says so).

## repo, the code at the commit

`repo` is a `lenskit.Repo`: the commit being drawn, read through git, never the working tree.

| member | what it is |
|---|---|
| `repo.files(pattern=None)` | the commit's paths, sorted, matching a glob over the whole path: `*` and `?` stay in one folder's name, `**/` crosses folders and may match none (`**/*.sql` takes `a.sql`), `[abc]` one of those. No pattern is every path. No `.gitignore` rules |
| `repo.read(path)` | the file as text (UTF-8, U+FFFD where it isn't). `FileNotFoundError` for a path the commit lacks |
| `repo.read_bytes(path)`, `repo.exists(path)` | its bytes; whether the commit has it |
| `repo.commit` | the commit's sha |
| `repo.name` | the name of the folder `ingest` runs in. A worktree's differs from the main checkout's, so title nothing with it: `scan.name` is the repository's |

A submodule is no file: its folder is empty. Never `open()` a file of the repository: that reads the working tree, not the commit, and makes a board that changes with uncommitted edits.

## The graph builder

`lenskit.Graph` builds the document. It passes every field through as given and holds no rule about kinds, attributes or titles: it gives no title out, builds no id and renames nothing. The same thing keeps its key from commit to commit, and that key is how the app knows the shape again when the drawing is drawn again.

```python
from lenskit import Graph
from lenskit.text import mention

g = Graph()                                       # the drawing's name is the runner's: the settings', else the repository's
services = g.node("frame:Services", "frame", {"title": "Services"}, layout={"rank": 0})
database = g.node("frame:Database", "frame", {"title": "Database"}, layout={"rank": 1})
orders = g.node("module:@shop/orders", "subboard", {"title": "@shop/orders", "description": "What the service runs."}, in_=services)
table = g.node("table:orders", "sticky-note", {"title": "orders", "text": "The orders table."}, in_=database)
create = g.node("workflow:src/create.ts#createOrder", "sticky-note", {"title": "createOrder", "text": f"Writes {mention('table:orders')}."}, in_=orders)
g.edge(create, table, {"text": "writes"}, layout={"weight": 2})
return g.finish()
```

| member | what it does |
|---|---|
| `Graph(drawing=None, **layout)` | an empty document. `drawing` is the drawing's name (the app keeps a record by it); leave it out and the runner gives it: `--drawing`, the settings' `drawing`, else the repository's folder name. `layout` (and `g.layout`) are the render layer's options for the whole: `ranks`, and `placement` (the settings give `ranks` too, and win) |
| `g.node(key, kind, props=None, *, in_=None, layout=None, **more)` | a node. `key`: a non-empty string no other node has. `kind`: any kind `canvas kinds` lists, as a string. `in_`: the node (or key) of the frame or subboard that holds it. `props`: a dict of the app's attributes for the kind, with `more` (keywords) added to it. `layout`: hints for the layout. Returns the node, a plain dict you may still change (`node["props"]["text"] = ...`) before `finish()` |
| `g.edge(source, target, props=None, *, from_row=None, to_row=None, key=None, layout=None, **more)` | an edge from one node to another (each the node or its key). `props`: the arrow's attributes (`text`, `is`, `fieldValues`, `formulas`, `endRule`, `channel`, ...); `"channel": "none"` for one between kinds that share no channel, as a note and a file's frame, which the app refuses without it. `from_row`, `to_row`: the row of that end, by the name `canvas draw` takes after the dot. `key`: optional, an edge is told apart by its ends, rows and `is`. `layout`: `weight`, `quiet` (drawn only where no way through the other links leads there) |
| `g.get(key)` | the node with that key, or None |
| `g.warn(message)` | a warning, said by `ingest` as `lens: <message>`; never stops the run |
| `g.nodes`, `g.edges`, `g.layout` | the lists and the dict, in the order they were made |
| `g.finish()` | the document: `{drawing?, layout?, nodes, edges, warnings}`. It refuses, naming the key, a duplicate key (at `node`), an `in` or an end that names no node, and an `in` in a circle: the document's structure, which the app can't be asked about |

**Keys** are the code's names for things, with a prefix that says which sort: `file:<path>`, `dir:<path>`, `module:<name>`, `table:<name>`, `type:<Title>`, `workflow:<path>#<name>`. They are the same from run to run (no counter, no hash of the run), unique in the document, and never a title reworded to be unique. A thing that moves or is renamed in the code is a new key, and its old shape goes with the old key.

**Titles** are what the code calls things: two `index.ts` in two folders are both `index.ts`, two services each have a `syncWorkflow`. Nothing renames one. A title is `props["title"]`.

**`props`** is for the app: any attribute `canvas kinds` lists for the kind, as JSON, with the value `canvas draw` takes (a string, number, boolean, null, list or object: `"is": ["type:File"]`, `"fieldValues": {...}`, `"color": "green"`, `"private": true` (keeps a shape from being stood for, so its `layout` says `pill: false` too), `"schema": {...}`; a text attribute given an object or list takes its JSON text). A new attribute a plugin adds works the day the app has it, with no change to lenskit. A value that names another shape names it **by key**: `"is": ["type:File"]`, a mention `@[table:orders]` in a text or a value (`lenskit.text.mention`). A note's words are `text`, a subboard's `description`; a frame has neither.

**`layout`** is for the render layer, never the app: on a node `rank` (a number: rows with the lowest on top, or columns), `pill` (`false`: nothing stands for the node), `stands` (on a node that holds shapes: seen from another board, what points out of it is it), `look` (the color of what is drawn for it on other boards: [Colors](#colors)); on an edge `weight` and `quiet`. Place nothing: no coordinates, no sizes.

A document's limits are canvas-digest's: about 15 shapes a frame, about 150 a board (`digest check` warns past them). One `canvas query` lists at most 10,000 titles, so keep a document well under that.

## The texts

`lenskit.text`, for what a note says:

- `as_text(s)`: text shown as written. `@[` starts a mention, so wrap every text the code gave you (a doc, a name) in it.
- `as_value(v)`: the same for a value of `fieldValues`, text in a list or a group included: `@[` is a mention there too.
- `mention(key)`: a mention of the node with that key, `@[key]`, escaped as the app reads one.
- `whole(s)`: a name with half characters (a file name that isn't UTF-8) read as U+FFFD, which is what writing it would make of it. Apply it to a title or key made from a path.
- `file_text(file, language, length=True)`: a file's note as the default lens writes it: its doc, what it declares, its length (`length=False` leaves the length out, for a File that holds it as a value: [Files as a type](#files-as-a-type)). `declares(file, most=60)`: what it declares, in a few words. `words(language)`: the words those use (TypeScript says `exports`, Swift `public`). `names(xs, cap=10)`: a list cut to `cap`, with `+N`.

## The default lens and its arguments

`lenskit.default.digest(scan, repo=None, **arguments)` draws modules as cards in bands on the root and a module's imports as arrows between them. Where the scan has `cards` (Swift), a module's board holds its files as frames with a class card for each type, and the calls are arrows from a row to a row; else its files are notes in frames by folder, and which file uses which is an arrow (`layout.weight` the names used, up to 4) ([the document](scan.md#the-default-lenss-document)). Each argument replaces what it would work out; what it leaves out is still worked out, and what it names that the code lacks is passed over and warned.

| argument | value | without it |
|---|---|---|
| `drawing` | `str`, the drawing's name | the runner's: the settings', else the repository's |
| `bands` | `[(title, [module])]`, top to bottom | by the modules' `layer` tags when every module has one, else by how deep each module's imports go. A module left out goes in its layer's band, else "Other modules" |
| `purposes` | `{module: text}` | what the scanner found: a README's first sentence, a module's doc |
| `folder_purposes` | `{"<module>/<part>": text}` | the same, for a part's board |
| `folder_boards` | `{module: [part]}`: the parts of a module with boards of their own, each a folder in it or a file without its ending | a module of over 60 files or 150 class cards is in parts: a part to each folder below the deepest one all its files are in, and to each file beside them when those are at most 20; a part as large is in parts itself |
| `groups` | `{board: [(title, [file], [subgroup])]}`: a board's frames, files by their path in the board's folder. A group may add a key as its fourth member (else `group:<board>/<titles>`) | where files are notes, frames by folder, two deep, keyed `dir:<path>`; where they are frames of class cards, none. A file left out of given groups goes in a frame of the board's own folder |
| `by_module` | `[(module, file)]`: files whose arrows point at modules, not files | none |
| `layer_names` | `{tag: name}` | the tags as written |
| `roles` | `[(title, words, color, [module])]`: what kind of module each is, in the order the key under the bands says them ([Colors](#colors)). A module in none is gray, and warned | no module has a color of its own |

Any other keyword is a `TypeError` listing these. Past 4,000 files and class cards, or 40,000 calls, files are notes with no cards; past 4,000 file notes it draws a folder's files as one note, the deepest folders first. It warns of both.

**What it keys and titles.** Every node is keyed by the code and titled by what the code calls it, so the boards of a codebase repeat names the way its folders do:

| node | key | title |
|---|---|---|
| a band | `band:<title>` | as given |
| a module's card | `module:<name>` | the module's name |
| a part's card (`folder_boards`) | `module:<module>/<part>` | the folder's or file's name |
| a frame | `dir:<path>` (a group of your own: `group:...`) | the folder's name; the board's own files in a frame titled by the board's folder, or the module's name |
| a file's frame, or its note | `file:<path>` | the file name |
| a class card | `class:<path>#<type>`, a file's free functions `class:<path>#functions` | the type, `<type>+<file>` where another file extends it |
| a collapsed folder's note | `files:<path>` | the folder's name and `/` |
| a type | `type:File`, `type:Folder`, `type:Module`, with `roles` `type:<Role>` (`default.type_key(title)`) | File, Folder, Module, the role's title |
| a role's name in its color, a frame under every band | `legend:<n>:<Role>` | the role's title |
| the board of the types | `board:Code types` (`default.TYPES_BOARD`), its card under every band | Code types |

A key two things come to gets `#2` after it. A card's description mentions other cards by key (`@[module:Core]`).

To change the picture (move a card into a frame of the lens's own, add types and things of its own) use `lenskit.default.build(scan, repo, **arguments)`, which returns the `Graph` before `finish()`: find a node with `g.get(key)`, change its `props` or its `in`, add nodes, and call `g.finish()` yourself.

## Colors

A color says one thing in a drawing, and a reader learns it once. Left alone the default lens gives none a meaning: its cards and files are the app's own colors, and every line is gray.

**`roles`** makes a color the kind of module a thing is in, for a repository whose modules are of a few kinds people have names for (services, libraries, tools):

```python
ROLES = [("Service", "Runs by itself and answers over HTTP.", "#7C3AED"), ("Library", "Code that services share.", "#15803D")]
roles = [(title, words, color, [m for m in scan.production if kind_of(scan.modules[m]) == title]) for title, words, color in ROLES]
g = default.build(scan, repo, roles=roles)
```

Each role is a type built on Module, so `:is-a("Library")` finds its modules and `:is-a("Module")` all of them. Its color is on the module's card and its parts', on the lines that come out of it on the root, and on its frame and its lines at the sides of every other board; a row of titled frames under the bands is the key. Lines within a module stay gray, files yellow, and what no role has is gray. Read a role from what the repository itself says (a folder, a tag, a field of its manifest), never from a list of names in the lens, and use at most seven: past that nobody tells them apart.

A lens of its own says the same with `layout=default.look(color)` on what holds a thing's shapes, and `"color"` in that node's props. What it adds to the default lens's boards then has its module's color or gray: a second meaning for the same colors undoes the first.

## Reading YAML

`lenskit.yaml.load(text)` reads a config file into dicts, lists, strings, integers, floats, booleans and None:

```python
from lenskit import yaml
config = yaml.load(repo.read("services/billing/serverless.yml"))
functions = config.get("functions") if isinstance(config, dict) else None
if not isinstance(functions, dict):
    d.warn("services/billing/serverless.yml: no functions mapping here: its Lambdas are left out")
    functions = {}
```

**It reads:**

- block mappings and sequences (a sequence may sit at its key's indent);
- plain scalars: `null`, `~`, `true` and `false`, integers and floats; anything else is text, so `yes` and `on` are text, as in YAML 1.2, and `${file(./x.yml)}` is a string;
- 'single' and "double" quoted strings with their escapes (one that is no character, `"\U00110000"`, is an error);
- comments, and a byte order mark at the start;
- literal and folded block scalars, `|` and `>` (`-` strips the last line break, `+` keeps the blank lines after the text, else one line break ends it);
- one-line flow collections, `[a, b]` and `{a: b}`, nested.

**It refuses**, with a `yaml.YamlError` naming the line: anchors and aliases (`&`, `*`, the `<<` merge key), tags (`!Ref`, so most CloudFormation), a second document (`---` again, `...`), `? ` complex keys, a tab in the indentation, a flow collection over several lines, a plain scalar over several lines, and a key given twice. Catch the error and warn: a config the reader can't take shouldn't stop the drawing.

**It gives a string, a list or None where you expected a mapping** when the file says so (`functions: ${file(./functions.yml)}`, an empty file, a list at the top): check `isinstance(x, dict)` before `.get` or `sorted`, and warn naming the file, as the orders lens does.

## Reading SQL migrations

`lenskit.sql.tables(texts)` reads migrations, in order, into `{name: Table}`:

```python
from lenskit import sql
paths = repo.files("db/migrations/*.sql")                # sorted, so 001_ before 002_
tables = sql.tables([repo.read(p) for p in paths])
tables["orders"].columns                                 # [Column(name, type, nullable, primary_key)]
```

A `Table` has `name`, `schema` (`app` in `app.users`; `public.` is no schema), `key` (`schema.name`, or the name), `columns` and `column(name)`. A `Column` has `name`, `type` (`character varying(255)`, `timestamp with time zone`, `text[]`), `nullable` and `primary_key`.

**It reads**, in order:

- `CREATE TABLE [IF NOT EXISTS] name (...)`: each column's name and type, whether it may be null (`NOT NULL` and `PRIMARY KEY` on the column say not) and whether it is a primary key (on the column, or in a table-level `PRIMARY KEY (a, b)`).
- `ALTER TABLE name` with `ADD [COLUMN] [IF NOT EXISTS] col type ...`, `DROP COLUMN`, `RENAME COLUMN a TO b`, `RENAME TO new`, `ADD PRIMARY KEY (a)`, `ALTER COLUMN a SET NOT NULL`, `ALTER COLUMN a DROP NOT NULL`, `ALTER COLUMN a TYPE t` (also `SET DATA TYPE t`, and T-SQL's `ALTER COLUMN a t [NOT NULL]`), and MySQL's `MODIFY a t ...` and `CHANGE a b t ...` (a column keeps its place, and its primary key; `AFTER x` and `FIRST` are no part of a type).
- `DROP TABLE [IF EXISTS] a, b`.
- A name as written without its quotes (`"x"`, `` `x` ``), a schema before it kept (`app.users`) but for `public.`, and any letters in it (`größe`).

**It skips, without a word:** every other statement (indexes, inserts, views, functions, comments, grants); a `CREATE TABLE ... AS SELECT` or `... PARTITION OF` (no columns are written); a temporary table (`CREATE TEMP TABLE`); a table-level constraint but the primary key (a unique key, a foreign key, `CHECK`, `EXCLUDE`); an ALTER of a table no migration made; comments and `$$ ... $$` bodies (taken out in the pass that reads the strings, so a `'--'` or `'/*'` in a default is a string). A column is not null only by `NOT NULL` or `PRIMARY KEY` written on it, never by a `CHECK (x IS NOT NULL)`. A word that can start a table-level constraint (`KEY`, `INDEX`, `EXCLUDE`, `PERIOD`, `FULLTEXT`, `SPATIAL`, `LIKE`) is a column's name when a type follows (`key text PRIMARY KEY`).

**It does not read:** `[x]` identifiers (T-SQL), nested block comments, and a type it has never heard of after such a word (that reads as a constraint). For a schema kept in an ORM (Prisma's `schema.prisma`, TypeORM's `@Entity`), read the files with `repo` and a regular expression of your own. Migrations written in code (MikroORM's `this.addSql(...)`, TypeORM's `queryRunner.query(...)`, Knex's `raw`) give `tables` nothing as they are: pull the SQL out of their strings first, which misses a statement built from pieces, or read what the ORM keeps of the schema itself, exact and whole (MikroORM's `migrations/.snapshot-*.json`, a table each with its columns: Medusa's 26 modules, 136 tables).

## Types in a document

A document can say what its things are, so a question about them is a `canvas query`. The attributes are the app's (`canvas kinds`: `schema`, `relationship`, `is`, `fieldValues`, `formulas`, `endRule`); the render layer draws the types first, then what is of them. What a lens writes:

```python
TABLE = {"type": "object", "properties": {"name": {"type": "string"}, "columns": {"type": "array", "items": {"type": "string"}}}, "required": ["name"]}
WRITES = {"type": "object", "properties": {"via": {"type": "array", "items": {"type": "string"}}}}

g.node("frame:Types", "frame", {"title": "Types"}, layout={"rank": 2})
g.node("type:Table", "sticky-note", {"title": "Table", "text": "A Postgres table: its name and its columns.", "schema": TABLE}, in_="frame:Types")   # a type
g.node("type:Activity", "sticky-note", {"title": "Activity", "text": "A Temporal activity: its name.", "schema": ACTIVITY}, in_="frame:Types")
g.node("type:Local activity", "sticky-note", {"title": "Local activity", "text": "An activity run in the workflow's worker: its timeout.", "schema": LOCAL,
       "is": ["type:Activity"]}, in_="frame:Types")                                                    # a type built on another
g.node("type:writes", "sticky-note", {"title": "writes", "text": "An activity writes a table.", "schema": WRITES, "relationship": True}, in_="frame:Types")   # a relationship type
g.edge("type:Activity", "type:writes", text="writes")                                                 # its from end: the row an Activity gets
g.edge("type:writes", "type:Table", text="written by", endRule={"needed": True})                      # its to end: every Table needs a writer
g.node("table:orders", "sticky-note", {"title": "orders", "text": "The orders table.", "is": ["type:Table"],
       "fieldValues": {"name": "orders", "columns": ["id text primary key"]}}, in_="frame:Database")
g.edge("activity:src/a.ts#createOrder", "table:orders", {"is": ["type:writes"], "fieldValues": {"via": ["insertOrder"]}})   # a relationship
```

- `is` is a list of type keys. A type's `text` and its `schema` say the same thing, in words and as JSON Schema. Its title is its name: no `"title"` in the schema.
- A type with `is` builds on those types (a relationship type on relationship types): its notes have their fields too, with its own, and its schema holds only what it adds or restates. A note of Local activity is an Activity, so `:is-a("Activity")` finds it, an end at Activity gives it its row, and a relationship whose end is an Activity fits it. What a type builds on may be on any board.
- A frame or a subboard can be of a type too (`"is": ["type:Collection"]` and `"fieldValues"` on the frame's node): its type's chips and its values are on the canvas, and `canvas query ':is-a("Collection")'` finds it. A note is the only kind that can be a type.
- A relationship type and the types at its ends are on one board (the default lens's, `Code types`; or a frame on a root that has room for one). Notes of a type can be on any board; a relationship to a note on another board is drawn into a pill.
- Values are held to the schema's `type`, `properties`, `required`, `enum` and `items`, and the app says when one isn't. Leave an empty value out (None counts as none). Lists of strings read well in a note's row.
- `endRule` `{"needed": true}` makes every note at that end need such a relationship, and one without is `:incomplete`, said by the drawing as a warning by design. Use it for what the team wants found (an activity no workflow runs).
- What the code's own values add up to is a formula, not a number the lens counts: the app works it out from what is drawn, and it is right for whatever the board comes to hold. `"formulas"` on a type's node is for every shape of it, on any other for that shape alone ([the canvas skill's formulas](../../canvas/reference/formulas.md)). A module's card of a type Module, `"formulas": {"files": "count({:is-a('File'):inside(:scope)})", "lines": "sum({:is-a('File'):inside(:scope)}.lines)"}`, says how big it is on the card, and `canvas query ':is-a("Module")[fieldValues.lines>5000]'` finds the big ones. The default lens's cards are Modules already, so a lens built on it adds nothing, and puts no total in a description or a note's words. A sum reads what is under the card: give every shape it adds up the value it reads (a File's `lines`), and a note that stands for several (a folder drawn as one note) the sum of theirs, or the total comes out low. A formula is text in a node's `props`; the lens never works one out, and `canvas measure` sizes a card with its values in its foot.
- A color that follows from what is drawn is a formula too, under `$color`, never worked out by the lens: `"formulas": {"$color": "if(count(readBy) = 0, 'red')"}` on the type Table makes every table nothing reads red, on the day it loses its last reader, and `canvas query ':is-a("Table")[color="red"]'` finds it ([examples/orders](../examples/orders/README.md), rule unread-tables-are-red). Where the formula comes to nothing the shape keeps its type's color, or its kind's. A color all of a type have is the type's own (`"color"` on its node).
- Title the types as people say them, and the things queries name (tables, workflows) as the code says them. A type is named by its key in `is`, so two types may share a title, though a query by title finds both.

Then: `canvas query ':is-a("Table")'` lists the tables, `arrow:is-a("writes")` the writes, `:start-of(arrow:is-a("writes"):ends-at("orders"))` who writes orders, and `:start-of(arrow:is-a("runs"):ends-at(:start-of(arrow:is-a("writes"):ends-at("orders"))))` the workflows that run them ([the canvas skill's query reference](../../canvas/reference/query.md)).

## Files as a type

Most repositories type their files File, and setup recommends it ([SKILL.md](../SKILL.md), round one): `:is-a("File")` lists them, a file's panel shows it as one, and its values answer queries (`:is-a("File")[fieldValues.lines>500]`, `:is-a("File")[fieldValues.path^="src/api/"]`). The default lens draws them so (frames of class cards, or notes where there are none), and its module cards as Modules, on a board of the types, its card at the bottom of the root (`board:Code types`, keys `type:File`, `type:Folder` and `type:Module`).

**Few fields.** Each is a row on a file's note, so each makes every note taller. `path` and `lines` are the usual two, and the note's words are its doc and what it declares, `file_text(f, language, length=False)`, which leaves out the length the note holds as a value. File's color is yellow, the one a note has anyway, so a file looks the same as a frame, as a note and as a pill on another board; give the types you add other colors, unless a color is a module's role ([Colors](#colors)): then theirs is gray.

**The default lens's totals.** A card of the type Module says `files` and `lines` by two formulas that count and add up the Files under it, at any depth, and the Folders drawn as one note (past 4,000 files; its own `files` and `lines` are values, since no File is inside). A lens built on the default lens changes none of it, and adds its own types to the same board (`g.get(default.TYPES_BOARD)`). One that makes `type:File`, `type:Folder`, `type:Module` or the board itself is refused (`two nodes have the key 'type:File'`). To say something of its own (another value), it changes the nodes of `type:Module` (`g.get("type:Module")`) before it finishes. Each package says how many of its files are long, beside its `files` and `lines`:

```python
from lenskit import default

def digest(scan, repo):
    g = default.build(scan, repo)
    g.get("type:Module")["props"]["formulas"]["longFiles"] = "count({:is-a('File'):inside(:scope)}[lines > 600])"
    return g.finish()
```

Test what the query finds after the braces (`[lines > 600]`), where a value reads as it shows, typed or worked out; in them a query reads only what is typed.

**In a lens of its own**, make a File note (`file:<path>`) for each file it draws, in a frame of their own on the thing's board, titled by its file name, and join each thing to the file it is declared in with a relationship type, `declared in`, its end at each kind of thing Only one. Without that line a board holds two pictures, the things and the files, that nothing joins. [The orders example](../examples/orders/.canvas/lens.py) does it (its rules "files-are-typed" and "things-in-their-files").

**Which file uses which** stays the default lens's plain arrows: a relationship type for it would give every file's note two rows more, and say nothing the arrow doesn't. Ask for the files at the arrows' starts (`:is-a("File"):start-of(arrow:ends-at("client.ts"))`): without `:is-a("File")` the answer has their packages too, as the board of what is used says who uses it by what holds them. Where files are frames of class cards, the calls join the classes in them: `class:start-of(arrow:ends-at("GoingTo.swift" class))` is every class that calls into a file, and `:is-a("File"):has(class:start-of(arrow:ends-at("GoingTo.swift" class)))` the files those are in.

**Which modules use one** is asked of what is in it, `:is-a("Module"):has(:start-of(arrow:ends-at(:is("Selection", "Selection" *))))`, as a module's board has every one of its links. The arrows at its own card, on the root, are only some: a map leaves out each that a longer way through the others says.

**When not to recommend it.** Where the code says the files aren't what the team reads:

- a repository past 4,000 files, where the default lens draws folders as one note each: `:is-a("File")` misses every file in them, though the totals count them (a Folder holds its own `files` and `lines`), so ask for those as `:is-a("Folder")`;
- a repository whose things each fill a file of their own name (a Lambda a handler file): a File beside each would say each thing twice, so give the thing a `path` instead;
- a repository of configuration or data (infrastructure modules, a schema's migrations), read by what it declares, not by the files that hold it.

## Named rules

Every decision in a lens is a rule with a name and a reason, so a later round doesn't undo an earlier one. A rule is a comment and the code it governs:

```python
# Rule "workflows-on-top": a service's board has a frame each for its workflows, activities and Lambdas, top to bottom.
# Why: a service is read from what starts work down to what does it (round 1).
SERVICE_FRAMES = ("Workflows", "Activities", "Lambdas")

# Rule "unread-tables-are-red": a table that nothing reads is red, by a formula on the type Table. Why: the team wants them
# seen at once, and a table that gets a reader stops being red by itself (round 2).
UNREAD = {"$color": "if(count(readBy) = 0, 'red')"}
```

- **One request, one rule.** Name it for what it does (`tables-on-the-root`), never for when it came (`fix-2`).
- **Say why, and where it came from**: the user's reason in their words, and the round.
- **The code names the rule's constant**, so a reader goes from the rule to the code and back. Keep the rules together at the top of the lens, in the order they apply.
- **Make it general.** A user who points at one shape is showing a case of something: write the rule for the case ("activities with no workflow go last"), never for the shape.
- **Read the rules before changing the lens.** A request that goes against a rule: name the rule and its reason to the user, and ask which wins. Then change that rule's text and code, and its round. Never add a rule that undoes another.
- **Art direction is often a field.** Order is `rank` on frames or nodes; a part to open is a `subboard`, a group to see at a glance a `frame`; a thing no pill should ever stand for is `layout={"pill": False}`. Which way the root's bands run is the `ranks` setting, not a rule, and which links are drawn, and where each is said, is canvas-digest's: nothing a lens sets.

## What a lens's conventions miss

A lens finds things by the conventions you listed, so a thing built another way is not drawn, and a lens can warn only of what it can see. The orders example says what its own conventions miss ([its README](../examples/orders/README.md#what-the-lens-does-not-read)), and a lens for a real repository should do the same for its own. In that lens:

- A function's reads and writes follow **exported functions** only. A private helper that holds the SQL, a query builder, an ORM or a class-based data layer gives no reads or writes, and nothing is said.
- Workflows run activities through `const { a } = proxyActivities(...)` or `const acts = proxyActivities(...)` and `acts.a()`, by name or through a namespace (`wf.proxyActivities`). Another form (a proxy made in a helper) is warned when the file mentions `proxyActivities` and no activity was matched in it. An activity passed as a value (`execute: getWeather`), called from a private helper or a class's method, a class-based workflow, and a worker that loads a prebuilt `workflowBundle` give nothing, and nothing is said.
- Every exported function in an `activities/` folder is an activity. An exported helper no workflow runs is `:incomplete`, by the rule "every-activity-is-run".
- A service is a module under `services/`; one elsewhere that has `workflows/` or `activities/` folders is warned.
- A `serverless.yml` whose `functions` is not written in the file (`${file(...)}`) is warned and its Lambdas are left out.

Turn what a lens can see into a warning (`d.warn`), and what it cannot into a line in the lens's README or docstring.

## Determinism and the runner

The same commit, lens, app and macOS must draw the same boards, so `ingest` runs the lens twice, at once, each isolated (`runner/run.py`): `env -i` with only `PATH=/usr/bin:/bin`, a `HOME` that is an empty folder (a different one each run), `TZ=UTC`, `LC_ALL=C`, `PYTHONHASHSEED` 1 in one run and 2 in the other, a fresh empty folder as the current folder, and a clock that reads 2001 in one run and 2020 in the other. It writes each document as JSON in the lens's own order and compares them byte for byte. A difference is refused, naming the first node or edge that differs and its usual causes; nothing is drawn. A lens that raises stops the run with its traceback. One over 900 seconds is stopped.

What keeps a lens deterministic:

- Read the code only through `repo`, never `open()` or the working tree.
- Sort: iterate a set, a dict built from one, or a folder's listing only sorted. A dict keeps the order you put things in, so build it in a sorted order.
- No clock: no `time.time`, `datetime.now`, `date.today`.
- No environment: no `os.environ`, `HOME`, the current folder, the user or the host.
- No network and no randomness: no `random`, `uuid`, sockets.

The runner catches what changes between its two runs. It can't catch a file read outside `repo` that happens not to change.

## Python 3.9

The lens runs under `/usr/bin/python3`, which is 3.9, with the standard library and lenskit and nothing installed (`-s`: not even the user's packages). So: no `match`; no `X | Y` in an annotation Python evaluates (write `Optional[X]`, or start the file with `from __future__ import annotations`); no `tomllib`, `zip(strict=True)`, `itertools.pairwise` or `dataclass(slots=True)`. `str.removeprefix`, dict union `|` and `list[int]` in annotations are there.

## A short lens

A repository whose services are in `docker-compose.yml`: each service a note of the type Service, with its image, and an arrow for each `depends_on`.

```python
"""The services docker-compose.yml runs, and which needs which."""
from lenskit import Graph, yaml
from lenskit.text import as_text

# Rule "services-from-compose": a service is one docker-compose.yml runs. Why: compose is what runs locally (round 1).
COMPOSE = "docker-compose.yml"

SERVICE = {"type": "object", "properties": {"name": {"type": "string"}, "image": {"type": "string"}}, "required": ["name"]}
NEEDS = {"type": "object", "properties": {}}


def digest(scan, repo):
    g = Graph()
    services = (yaml.load(repo.read(COMPOSE)) or {}).get("services") or {}
    types = g.node("frame:Types", "frame", {"title": "Types"}, layout={"rank": 1})
    g.node("type:Service", "sticky-note", {"title": "Service", "text": "A service compose runs: its name and image.", "schema": SERVICE}, in_=types)
    g.node("type:needs", "sticky-note", {"title": "needs", "text": "A service needs another to start.", "schema": NEEDS, "relationship": True}, in_=types)
    g.edge("type:Service", "type:needs", text="needs")
    g.edge("type:needs", "type:Service", text="needed by")
    running = g.node("frame:Running", "frame", {"title": "Running"}, layout={"rank": 0})
    for name in sorted(services):
        values = {"name": name, "image": (services[name] or {}).get("image")}
        g.node(f"service:{name}", "sticky-note", {"title": name, "text": as_text(name), "is": ["type:Service"],
                                                   "fieldValues": {k: v for k, v in values.items() if v}}, in_=running)
    for name in sorted(services):
        for other in sorted((services[name] or {}).get("depends_on") or []):
            if f"service:{other}" in g.by_key:
                g.edge(f"service:{name}", f"service:{other}", {"is": ["type:needs"]})
    return g.finish()
```
