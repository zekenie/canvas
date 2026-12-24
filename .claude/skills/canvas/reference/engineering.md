<!-- ids: 7C1E2A04-4B9E-4E0C-9D8C-5B0E7F3A2C11 -->
<!-- setup: take-out-endpoint -->
# Tables, databases, APIs, classes, types and states

The engineering kit draws a database's tables, a REST API and the code between them the way an engineer sketches them: a **table** is a card of columns, a line each (`id uuid pk`), with its rules under them (`unique (room, number)`); a **database** is a region that holds them, as a frame does; an **api** is a card of endpoints, a line each (`POST /orders/{id}/refunds (NewRefund) → 201 Refund`), under its server if it has one; a **class** is a card of methods, a line each (`create(order, amount) → Refund`), for whatever code stands between an API and a table: a controller, a service, a model, a job, a module; a **data-type** is a card of fields, a line each (`total number ≥ 0`), for what they pass around: an interface, a struct, a DTO, a payload, an enum; a **state** is a small card for one step of what something goes through (`paid`), the arrows between them its moves. A person turns the kit on in a file (File ▸ Kits ▸ Engineering) to get its tools and commands; `canvas draw` and `canvas query` reach its kinds in every file, on or off. [kinds.md](kinds.md) has each kind's size and attributes; this page is how their rows are written.

## A table and its columns

`columns:` takes the columns as lines in quotes, one a column, `\n` between them, each `name type [null] [unique] [default …] [pk] [→ table.column]`: its name, its type as SQL writes it, then any of `null` (it may be null; a `?` after the type says it too), `unique`, `default` and the word after it, `pk` (part of the primary key), and a key, `→` (or `->`) and the column it references (below), in any order. Words a line can't place stay in the column as written, shown plain, and come back as a warning; a line that says a rule of the table's (`unique (a, b)`, `check (…)`) is [a rule](#a-tables-rules), no column. A type of several words is written as SQL writes it (`timestamp with time zone`, `character varying(255)`, `double precision`), and so is a default that casts to one (`''::character varying`); a name, a type of your own or a default of several words otherwise goes in double quotes (`\"order date\"`, written `\"` inside the quoted lines), a quote in it doubled. A new table drawn with no `columns:` has one, `id uuid pk`.

```draw
table "customers" columns: "id uuid pk\nemail text unique\nname text\ncreated_at timestamp with time zone default now()\n\"display name\" character varying(255) default ''::character varying"
table "orders" right of "customers" columns: "id uuid pk\ncustomer_id uuid\nplaced_at timestamptz?"
```

A statement joins its lines onto the table's columns by name: a column it names takes what its line says, one it leaves out stays, and a new name goes after the column the statement writes before it, else before the first column it has that the statement writes after it (last, when it names none). A column it has keeps its place whatever order the statement names it in. So a script names only what it changes, and run again it changes nothing.

```draw
table "orders" columns: "placed_at timestamptz null\ntotal_cents int"
```

JSON items name a column's members (`name`, `type`, `nullable`, `unique`, `default`, `primaryKey`, `onDelete`, `onUpdate`), joined by name the same way, and only the members an item gives change. A `type` is its words, `"type": "char(3)"`, as a line's is:

```draw
table "orders" columns: [{"name": "currency", "type": "char(3)", "nullable": true}]
```

The table is as wide as its lines read whole (a class as its methods do), at most 560, unless the statement gives a width (`size: 320x`), and as tall as its rows; a height in `size:` is its rows' anyway. A rule widens it to 460 at most, and goes over onto more lines past that, so its row is taller.

A table, API or class that gains rows makes room below it: in the same step, what's under it in its database (or on the board) that its new bottom comes within the room a row and the title pill of what's below need (a few dozen world units, enough at 50% zoom and up) moves down as far as it grew, keeping its gap, and further where that gap was less than that room, and pushes what's under that; a shape the same script places against it (`below "orders" (gap: 20)`) is placed from its grown bottom and keeps the gap the script gave; a database the push takes past its bottom grows. One made wider to read a longer line (a method given its arguments and return type) pushes what's beside it to the right the same way, a gap of at least 60 left, and a database grows wider to hold it. The report lists what moved, `"moved": [{"kind", "title", "id", "at", "down", "right"}]` (`down` and `right` only where it went), only when something did. A locked shape stops it, and nothing moves up when rows go: lay out what it can't by hand. A document applied with `canvas apply` makes no room: its plan places every shape.

## Keys

A key is an arrow from a column to the column it references, bound to both rows, on the `foreign-key` channel. Draw it as an edge between rows, each named with a dot outside the quotes: the column that holds the key first.

```draw
edge "orders".customer_id -> "customers".id
```

A column that holds another table's id without being a key to it is the same edge on `channel: none`:

```draw
table "orders" columns: "referrer_id uuid"
edge "orders".referrer_id -> "customers".id channel: none
```

A column's line can say its key itself: `→ customers.id` draws the same edge, on the statement's line, and the column keeps no words of it. Only the line's first `→` is its key. A table's or column's name with a space, a dot or a quote is quoted in a key's target (`"order items".id`, `customers."first name"`). `→ customers` alone is its primary key, for a table already drawn (one the same script draws needs the column named). Writing the edge as well is the same key, drawn once; a line without `→` leaves the column's key alone; a line whose `→` goes elsewhere than the column's key re-aims it (the old key goes, the new one is drawn: a column has the one key its line says; an `edge` you write yourself stays).

```draw
table "orders" columns: "billing_id uuid → customers.id\nshipping_id uuid -> customers.id"
```

The channel is the one the columns take, so `channel: foreign-key` can be written or left out; only a table's columns take it (a database, a note or a subboard takes none). The column shows a link in its gutter, and the arrow leaves its row's side facing the other table. Drawn again, the same rows are the same key (`unchanged`); two other rows of the same tables are another key. A row the table doesn't have is `unknown_row`, with the ones like it:

```draw-error
// reason: unknown_row
edge "orders".custmer_id -> "customers".id
```

**A key to a table on another board** goes through a reference to that table, as any edge to a shape on another board does: the run puts the reference beside the column's table (or uses the one the board has for that table there), and the arrow names the column on the reference, so the key is read as the column's (`:edge-to`, the column's line `→ customers.id`, deleting customers.id deleting it, or warning that it stays). Name the far row as a near one is named, `edge "statements".customer_id -> "customers".id`, and a line's `→ customers.id` the same way. Drawn again it is `unchanged`, and `delete edge` with its rows finds it through the reference. Moving a table to another board keeps its keys the same way.

`delete edge` takes keys between two tables: named whole, every one between them; with a row at an end, only those bound to it there, so of two keys from orders to customers one goes and the other stays. None there is `nothing_to_delete`.

```draw
delete edge "orders".shipping_id -> "customers".id
```

Deleting a table deletes its keys, either way; deleting a column deletes the keys at it; one the script writes again on a later line is a new column there. `delete "orders".placed_at` takes the column out:

```draw
delete "orders".placed_at
```

## A table's rules

What a table asks of its rows that no one column says is a rule, written as SQL writes it: `unique (a, b)`, `check (…)` or `exclude …`, with `where …` after it for one that holds of some rows only. It is a line among the `columns:` (or in `rules:`, which takes lines or JSON, `["check (…)"]`, and only rules), and is drawn under the columns, in the order written:

```draw
table "orders" columns: "number int\nunique (customer_id, number)\ncheck (total_cents >= 0)"
```

A statement joins its rules onto the table's by what each says, so it writes only new ones and run again changes nothing. Each is kept one way: keywords in lower case, one space, values and quoted names as written, and no `constraint` name. What one column says alone is that column's: `unique (sku)` marks sku `unique`, `primary key (a, b)` marks both `pk`, and a `foreign key` is the `→` on its column's line.

A column that takes only a few values says them in a check that lists them, which is how a database's enum is drawn (its type stays the enum's name). A column has one such list: one written anew, with a value more or fewer, takes the place of the one the table had:

```draw
table "orders" columns: "status order_status\ncheck (status in ('pending', 'paid', 'shipped'))"
```

```draw
table "orders" rules: "check (status in ('pending', 'paid', 'shipped', 'delivered', 'void'))"
```

A rule names its columns by name, so `delete "orders".number` takes the rules that name it too, each said in a warning (a column renamed in the app is renamed in them). One rule is deleted by what it says; it takes no edge:

```draw
delete "orders"."check (total_cents >= 0)"
```

## A status's life

A check lists a status's values, not which follows which. Draw that as states, a `state` for each, in a frame of its own, and an arrow for each move, its `text:` what brings it about. A state is always as big as its words, so leave `size:` out: its name, and in `text:` a few words of what is so while something is in it, when the name doesn't say it. `start: true` marks where a thing begins, with a dot; a state that's come to and has no way on to another gets the ring of an end by itself, so nothing says it. A step back past a state in between takes a `bend:`, or it goes to a reference instead of the state; on an arrow going left, one below zero passes under the row. A state gone back into (a retry) is an edge to itself; `from: top` keeps its loop off the way to the next state:

```draw
style step gap: wide
frame "Life of an order" right of "orders" (gap: wide) size: 1160x240
state "pending" in "Life of an order" style: step start: true text: "No money yet"
state "paid" in "Life of an order" right of "pending" style: step text: "Card charged"
state "shipped" in "Life of an order" right of "paid" style: step text: "With the courier"
state "delivered" in "Life of an order" right of "shipped" style: step text: "Signed for"
edge "pending" -> "paid" text: "card clears"
edge "paid" -> "shipped" text: "leaves us"
edge "shipped" -> "delivered" text: "arrives"
edge "delivered" -> "paid" text: "sent back to swap" bend: -110
```

A move that a method or an endpoint makes can say so with its pill, as any text does ([below](#a-note-that-mentions-a-row)), once its class or API is on the board, drawn by an earlier script: `edge "paid" -> "refunded" text: "@[\"RefundsService\".create]"`. Two machines may each have a `failed`: name one by its path, `"Life of an order" > "failed"`. Nothing checks the states against the column's values.

## Tables in a database

A database holds shapes as a frame does: give it room (`size:`), then put tables in it with `in`, in the script that draws it or a later one.

```draw
database "shop" below "orders" (gap: wide) size: 1200x400
```

```draw
table "products" in "shop" columns: "id uuid pk\nsku text unique\ntitle text\nprice_cents int"
table "line_items" in "shop" right of "products" columns: "id uuid pk\nproduct_id uuid\nqty int"
```

A table takes no color. What a schema that's partly there already gains, changes and loses is marked, row by row or a table whole ([Proposing a change](#proposing-a-change)); what stays as it is needs nothing:

```draw
table "gift_cards" in "shop" below "products" diff: added columns: "id uuid pk\ncode text\nbalance_cents int"
```

## An API

`server:`, when it's known, is an API's first line: where it's served and how a client signs in, `host[/path] [bearer | basic | apikey NAME | oauth2]`. `endpoints:` takes its rows as lines, one a row: an endpoint `METHOD /path/{param} [(Body)] [→ [status] [Response]]`, each bracketed part left out as you like (a response is one word: a type of several words is quoted, `→ "Order Item"`, and words nothing reads come back as a warning), or a path alone, a header that groups the endpoints under it (the app draws them indented, their paths written after the header's, so renaming `/orders` is one edit there). Write every endpoint's path whole: each goes under the longest header it starts with, else at the top, in its group as a column goes in its table. A statement joins its endpoints onto the API's by method and whole path, so it names only what it changes, the rows it leaves out stay, and run again it changes nothing; what only an endpoint's card says (its name, summary, more responses) stays when a line restates it.

```draw
data-type "NewRefund" below "shop" (gap: wide) fields: "amount_cents int > 0\nreason? string"
data-type "Refund" right of "NewRefund" fields: "id uuid\namount_cents int"
api "orders API" below "NewRefund" (gap: wide) server: "api.shop.dev/v1 bearer" endpoints: "/orders\nGET /orders/{id} → Refund\nPOST /orders/{id}/refunds (NewRefund) → 201 Refund\nPOST /orders (customer_id, total) → 201 order\nGET /health"
```

A body is a type ([a `data-type`](#a-type), or a note with a `schema:`) by its title, or the fields themselves; a response, a type's title or a word. A type is drawn as its pill, never an arrow; fields, and a name no type has yet, are words in a dashed pill. JSON items take the card's fields too, a header as `{"header": "/orders"}`, and a new row's `id` if you give it one (else it gets its own; a query's `endpoints` say each row's):

```draw
api "orders API" endpoints: [{"header": "/customers"}, {"method": "GET", "path": "/customers/{id}/orders", "name": "listCustomerOrders", "id": "E1C4A7B2-3D5F-4A8E-9B6C-0F2D4E6A8C1B", "responses": [{"status": "200", "type": "Refund"}]}]
```

## A class

`methods:` takes the methods as lines, one a line: `name[(argument[: Type], …)] [→ Type]`, whatever the language calls them (`create`, `Refunds::Create.call`, `cancel!`, `async run(id: string): Promise<Job>`, a gRPC `rpc Create(NewRefund) returns (Refund)`). A class says what it is by its name: one kind of card draws a Rails model, a NestJS provider, a Go package or a Kafka consumer, and no mark says which. It holds no fields: its data is a table's or [a type's](#a-type).

```draw
class "RefundsService" right of "orders API" (gap: 320) methods: "create(order, amount: Int) → Refund\nfind(id) → Refund"
class "PaymentsGateway" right of "RefundsService" (gap: 320) methods: "refund(charge, cents)"
```

A statement joins its methods onto the class's by name, so it names only what it changes, the methods it leaves out stay, and run again it changes nothing; a line says all that a method takes and gives back, so one written again without them loses them. A type that is a type's title is drawn as that type, an argument's or what a method gives back, inside another too (`Promise<Refund>`); any other is words. JSON items take the one thing a line can't say, what a method does:

```draw
class "RefundsService" methods: [{"name": "create", "summary": "Gives money back, once for each key"}]
```

`delete "RefundsService".find` takes a method out, and the arrows at it.

## A type

`fields:` takes the fields of a `data-type` as lines, one a line: `name[?] [Type] [≥ n] [≤ n] [= default] [// what it's for]`. Say what a field is where the field is: what may be left out has a `?`, its default and its limits are after its type, and one of a few values lists them. None of it goes in a note beside the card.

```draw
data-type "RefundRule" right of "Refund" fields: "// Who may be refunded, and how much\nwithin_days int ≤ 90 = 30\nmost? Money\nkind \"full\" | \"part\" = \"full\"\nasks string[]\nextra? Record<string, unknown>\napprover object\n.name string\n.email? string // told of each one"
data-type "Money" right of "RefundRule" fields: "cents int\ncurrency string"
```

- **A type's words** are taken as any language writes them: `string`, `int`, `uuid`, `Date`, `string[]`, `List<Order>`, `Map<string, int>`, `"a" | "b"`, `Order | null`. A name that is a type's title is that type, inside another too, and follows its renames; one no type has yet is words. Name what the code names; a type the board doesn't show needs no card.
- **A field of a field** is a line starting with a dot under it (`.email string`), or its whole name (`approver.email string`); the parent is an `object`, or `object[]` for a list of them. What two types share, or has a name in the code, is a type of its own.
- **An enum** is its values, one a line (`"\"open\"\n\"paid\""`); **another name for a type** is one line, `= Card | Transfer`.
- **`// words` as the first line** say what the type is, and after a field what it is for (only its card shows it).
- **It is a type as a note with a `schema:` is** ([types](../SKILL.md)): notes can be `is:` it, a method, an endpoint or a query names it by its title, and its JSON Schema is `schema:`, which its fields are read from and written to. Write `fields:`; write `schema:` when JSON Schema is what you have. What it extends is `is: "Base"`.

A statement joins its fields onto the type's by name, so it names only what it changes and the fields it leaves out stay; a line says all of its field but what it's for. `delete "RefundRule".most` takes a field out, and the fields of it. It has no arrows at its fields: what it's made of is named in them, and a method or an endpoint that takes it names it too.

## What an API does, and a class


An endpoint or a method **writes** or **reads** a table, and **calls** another endpoint or method: each is an arrow from its row, on its channel (`writes`, `reads`, `calls`). Writes and reads are drawn with their word in a pill on the line (pink, green); a call is the arrow alone, since that is what an arrow from code to code means. Name the endpoint as a row, its whole name after the API's title and a dot, and a method the same way; a table as itself, since writes and reads go to it as a whole; what's called as a row too. Write `channel:` to a table: an endpoint or a method to a table with none written is `writes`; to an endpoint, a method or a class it's `calls` with nothing written.

```draw
table "refunds" below "PaymentsGateway" (gap: wide) columns: "id uuid pk\namount_cents int"
edge "orders API"."POST /orders/{id}/refunds" -> "refunds" channel: writes
edge "orders API"."GET /orders/{id}" -> "refunds" channel: reads
edge "orders API"."GET /customers/{id}/orders" -> "orders" channel: reads
api "Stripe API" right of "PaymentsGateway" (gap: 320) endpoints: "POST /v1/refunds"
edge "orders API"."POST /orders/{id}/refunds" -> "Stripe API"."POST /v1/refunds" channel: calls
```

A class may be at either end of a call as a whole, where which method isn't known or doesn't matter (an app's entry point, an SDK, a consumer of an event): it's drawn to its name, above its methods. So a request is drawn from the API down to what it touches, each call from the method that makes it, and a hover on the endpoint, or a query, follows that request alone:

```draw
edge "orders API"."POST /orders/{id}/refunds" -> "RefundsService".create
edge "RefundsService".create -> "PaymentsGateway".refund
edge "RefundsService".create -> "refunds" channel: writes
edge "PaymentsGateway".refund -> "Stripe API"."POST /v1/refunds"
```

Put what calls left of what it calls, a column for each step of the way, the tables last; a class lands its methods' arrows best with a wide gap (`(gap: 320)`) beside what calls it. What has no row to start from, a schedule or a queue, is a note or a class of its own. What happens later or somewhere else (a job queued, an event taken) is a call as any other: say so in the arrow's `text:`.

What comes first goes on the arrows too. An arrow's `text:` is drawn after its channel's word, so number the arrows of one story, and say there what waits for what, in a few words each:

```draw
edge "orders API"."POST /orders/{id}/refunds" -> "Stripe API"."POST /v1/refunds" channel: calls text: "1 money goes back"
edge "orders API"."POST /orders/{id}/refunds" -> "refunds" channel: writes text: "2 kept"
```

Only endpoints, methods and classes start writes and reads, and only tables take them (a database, a note or a subboard takes none); anything with arrows of its own (a note, a frame, a subboard) may call an endpoint, a method or a class, and an endpoint or a method calls one, of its own shape too; a call ends at an endpoint's row, a method's or a class, never at a subboard, note or frame as a whole. Write each the way it goes, from what does it: an edge from a table to an endpoint is refused (`no_channel`), and the hint says how to write it. A path prefix's header is no endpoint, takes none of them, and an edge naming one is refused (`cannot_connect`). An endpoint or a method on another board is reached through a reference for that row itself, beside the API or the class, as a key's table is: drawn on its own, below the API or level with the row, where its line crosses nothing. Drawn again, the same rows on the same channel are `unchanged`; the same rows on another channel are another arrow:

```draw
edge "orders API"."POST /orders/{id}/refunds" -> "refunds" channel: reads
```

Any other two shapes, one of them of this page, are joined by a plain arrow, with no `channel:` to write: an API as a whole (which meets it at its server's line, where a row's arrow is at the endpoint), a class to a note, a table or a database, to or from a note, a subboard, a frame or each other. Use it for what has no word of its own, and say what it is in the arrow's `text:`:

```draw
edge "Stripe API" -> "refunds" text: "its webhooks settle them"
edge "orders API" -> "Stripe API" text: "one key for both"
```

On a row, `from:` and `to:` say which side its shape's reference goes on (the line leaves the row by the side facing the other end), with `channel:` or without: `edge "orders API"."GET /health" -> "refunds" channel: reads from: right via: reference`.

## Retiring and changing

An endpoint is retired with `"deprecated": true` in its item (the app draws its chip hollow and its line faint; arrows into it stay), and an API with `deprecated: true`, an old version (drawn faint). Joined by method and whole path as ever, the item names only what it changes:

```draw
api "orders API" endpoints: [{"method": "GET", "path": "/orders/{id}", "deprecated": true}]
```

An endpoint is taken out of its API with `delete`, the API's title, a dot and the endpoint's whole name; the arrows at it go with it:

```draw
delete "orders API"."GET /health"
```

What a person does in the app reads back the same way: New Version marks an API `deprecated` and puts a copy beside it (on the side facing what its copied arrows reach, or below, never on its far side) titled with its version bumped (`orders API v2`), its server's `/v1` now `/v2`, the same rows, and the arrows its rows start; Group by Prefix puts the endpoints under a header for each first path segment two or more share; and one endpoint taken out of an API is an `endpoint` of its own, its card drawn open, its arrows still bound to its row, which is named as an API's row is (`"createRefund"."POST /orders/{id}/refunds"`). It is read as the row it was: `:route` finds it (the `endpoint` itself, not an API), and an arrow's `row` at it names it. No statement draws or puts one back: writing its row into an API's `endpoints:` makes a second endpoint of that route, the arrows staying on the one of its own.

## Proposing a change

A board can say a change before it's made: what is added, modified and removed, each marked where it is, beside what stays. Draw what is there, then the change as a diff of it. A line of `columns:`, `rules:`, `endpoints:`, `methods:` or `fields:` that starts with `+`, `-` or `~` and a space is a row added, removed or modified:

```draw
class "RefundsService" methods: "+ list(order) → Refund\n- create(order, amount: Int) → Refund\n+ create(order, amount: Int, reason) → Refund\n- find"
api "orders API" endpoints: "+ GET /orders/{id}/refunds → 200 Refund"
table "refunds" columns: "+ reason text null\n~ amount_cents bigint\n+ check (amount_cents > 0)"
```

A `-` and a `+` of one name (a column's, a method's, an endpoint's method and whole path) are one row, modified, and the card shows what it was under it; so does a `~` over a row that is there. A name is enough to say what goes (`- find`). A row the statement leaves out stays as it is, and one written again with no sign has no mark. With no space after it a sign is part of the name: `+create()`, as a diff is written, makes a row called that. The run warns of it, and of a `-` or a `~` for a row the card hasn't. JSON items take `"diff": "added"`, `"modified"`, `"removed"` or null, and `"was"`, what the line said before.

A table, an API, a class, a type, a state and an arrow take `diff:` as a whole:

```draw
class "RefundPolicy" above "PaymentsGateway" (gap: wide) diff: added methods: "check(order, amount) → Decision"
edge "RefundsService".create -> "RefundPolicy".check
edge "RefundsService".list -> "refunds" channel: reads
edge "RefundsService".create -> "refunds" channel: writes diff: modified
```

Draw the arrows of the change as if it were made, and leave those it takes out where they are: one at a row or a card that's added is drawn as new, and one at a row or a card that's removed as going, with nothing written. Only one whose two ends stay needs a `diff:` of its own: a new call from a method that's there already, or a key given to a column that is (`edge "orders".customer_id -> "customers".id diff: added`). Never `delete` what a change takes out, and put no frame or color round what's new: the marks say it. Once the change is made, `canvas changes apply` makes the board say so: what's removed goes, with the arrows at it, and every mark comes off the rest. `canvas changes discard` takes it back instead: what's added goes, and a modified row says what it did. Each is of every board of the file, or with `--shape "RefundsService"` (once for each) of those shapes, what's inside them and the arrows between them; it's one step of undo, and `--dry-run` says what it would do. They're a person's Apply Changes and Discard Changes in the app: a proposal is theirs to decide on, so run one when they ask or when the change is made.

## A note that mentions a row

A note's text mentions a row as a script names one, after its shape's title and a dot: `@["orders".customer_id]`, `@["orders API"."POST /orders/{id}/refunds"]` (in a script's string, each quote inside it `\"`). The note keeps the row: its pill shows `orders.customer_id`, live, and it follows the row through a rename of either. A query reads it back as `@orders.customer_id`; restating the text, write each row mention this way again, or it becomes words. A row the shape hasn't is `unknown_row`, with the ones it's like. An endpoint taken out of its API is all its one row: `@[stripeHook]`, by its name, mentions its row (its pill the method's chip and the path), and the mention follows it if it is put back into an API. Draw such a note only when the user asks for one: what you'd say about a drawing goes in your reply ([SKILL.md](../SKILL.md)).

```draw
sticky-note "Refund flow" below "Stripe API" (gap: wide) text: "@[\"orders API\".\"POST /orders/{id}/refunds\"] writes @[refunds] for @[\"orders\".customer_id]"
```

It is a mention of each row's shape:

```query
/* matches: "Refund flow" */
sticky-note:edge-to("orders", mention)
```

An endpoint taken out of its API mentioned by its name is a mention of its row too:

```draw
sticky-note "Hook note" below "Refund flow" (gap: wide) text: "@[stripeHook] takes Stripe's events"
```

```query
/* matches: "Hook note" */
sticky-note:edge-to("stripeHook", mention)
```

## Asking

The tables in a database, those in a frame in it too, and the tables no endpoint writes to:

```query
/* matches: "products", "line_items", "gift_cards" */
"shop" table
```

```query
/* matches: "customers", "orders", "products", "line_items", "gift_cards" */
table:not(:edge-from(*, writes))
```

Its keys are arrows on `foreign-key`: the tables a table's keys go to, and every key:

```query
/* matches: "orders" */
table:edge-to("customers", foreign-key)
```

```query
/* count: 2 */
arrow[channel=foreign-key]
```

An API is found by its kind and its title:

```query
/* matches: "orders API", "Stripe API" */
api
```

What an API does is its arrows, by channel: the tables its endpoints write, and every call:

```query
/* matches: "refunds" */
table:edge-from("orders API", writes)
```

```query
/* count: 5 */
arrow[channel=calls]
```

Which API writes refunds is `api:edge-to("refunds", writes)`. Which endpoint is a question about the arrows: an arrow's own row in an answer names the row at each end, `"from": {"id": …, "title": "orders API", "row": "POST /orders/{id}/refunds"}`, as a key's names the column (`"row": "customer_id"`), so the arrows into a table say the endpoints and methods that write it:

```query
/* matches: (arrow), (arrow) */
arrow[channel=writes]:ends-at("refunds")
```

```query
/* matches: "orders API", "RefundsService" */
:edge-to("refunds", writes)
```

```query
/* matches: "orders API" */
api:edge-to("refunds", writes)
```

A question about one row, rather than its shape, names the row as an edge word's anchor: `#<shape>::part(<row>)`, the shape's id as a query's rows give it and the row's as its `endpoints` (or a table's `columns`) do. The tables listCustomerOrders reads, of all the orders API reads:

```query
/* matches: "orders" */
table:edge-from(#7C1E2A04-4B9E-4E0C-9D8C-5B0E7F3A2C11::part(E1C4A7B2-3D5F-4A8E-9B6C-0F2D4E6A8C1B), reads)
```

`:downstream-of` and `:upstream-of` start at a row too, and follow one request from row to row: what the endpoint's arrows lead to, and on from the endpoint or the method each comes in at, not everything its API does, and no further than a table (its keys are followed only from a table you ask about). All that listCustomerOrders leads to, of all that the orders API does:

```query
/* matches: "orders" */
:downstream-of(#7C1E2A04-4B9E-4E0C-9D8C-5B0E7F3A2C11::part(E1C4A7B2-3D5F-4A8E-9B6C-0F2D4E6A8C1B), reads|writes|calls)
```

```query
/* matches: "orders", "RefundsService", "PaymentsGateway", "refunds", "Stripe API", "RefundPolicy" */
:downstream-of("orders API", reads|writes|calls)
```

Only an edge word takes a row (`:edge-to`, `:edge-from`, `:starts-at`, `:ends-at`, `:start-of`, `:end-of`, `:downstream-of`, `:upstream-of`); anywhere else it's refused:

```query-error
/* reason: unsupported */
#7C1E2A04-4B9E-4E0C-9D8C-5B0E7F3A2C11::part(E1C4A7B2-3D5F-4A8E-9B6C-0F2D4E6A8C1B)
```

`:route("…")` is the APIs with an endpoint of that method and whole path, and the endpoints taken out of one that are it: a parameter in braces stands for any parameter, and a path with no method for any method. Each row says the endpoints it matched, `"routes": ["POST /orders/{id}/refunds"]`:

```query
/* matches: "orders API" */
:route("POST /orders/{order_id}/refunds")
```

```query
/* matches: "Stripe API" */
:route("/v1/refunds")
```

An endpoint taken out of its API is found the same way, by its method and whole path, as the endpoint itself (here one named `stripeHook`, taken out in the app: no statement draws one):

```query
/* matches: "stripeHook" */
:route("POST /hooks/stripe")
```

A table's columns are its `columns` attribute, a list, each its id and what its line said; a test inside it holds when any column's does. A column reads as its name, its type is its words (`[columns.type="order_status"]`), and an endpoint's body and response types read as theirs (`api[endpoints.body="NewRefund"]`):

```query
/* matches: "customers" */
table[columns.name="email"]
```

```query
/* matches: "customers", "products" */
table[columns.unique=true]
```

```query
/* matches: "orders" */
table[columns.type="order_status"]
```

Its rules are its `rules`, each read as what it says, so it starts with its kind, names its columns and says its values: `[rules^="check"]`, `[rules*="total_cents"]`, `[rules*="paid"]` for a column that may hold paid. A column's own `unique` is no rule (`[columns.unique=true]`):

```query
/* matches: "orders" */
table[rules^="unique"]
```

```query
/* matches: "orders" */
table[rules*="paid"]
```

A class's methods are its `methods`, a list the same way, each read as its name, what it gives back as its words:

```query
/* matches: "RefundsService" */
class[methods.name="create"]
```

```query
/* matches: "RefundsService" */
class[methods.returns="Refund"]
```

A type's fields are its `fields`, each its `name`, its `type` in words, and `optional`:

```query
/* matches: "RefundRule" */
data-type[fields.type*="Money"]
```

What a proposed change touches is found by its marks: a row's in its list, a card's or an arrow's its own. An arrow drawn as new because its end is has none:

```query
/* matches: "RefundsService" */
class[methods.diff="removed"]
```

```query
/* matches: "gift_cards", "refunds" */
table:is([diff], [columns.diff], [rules.diff])
```

```query
/* matches: "gift_cards", "RefundPolicy" */
[diff="added"]
```

```draw-error
// reason: invalid_value
table "orders" columns: 42
```
