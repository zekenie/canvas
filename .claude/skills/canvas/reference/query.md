<!-- board: query-story -->
# Finding what's on a board

Ask in English. The app writes the query, runs it, and says both the query and what it found. A query reads every board of the file and changes nothing.

```bash
canvas query --board 2 --ask "which notes mention the API gateway?"
```

- **Read `query`**, what the app wrote, **and the rows**: do they answer what was meant? Ask again in plainer words if not.
- **Use the board's own names**: the titles, types and fields it has. `canvas query --brief '[title]'` lists the titles.
- **"How many"** is `count`. **Yes or no** is a `count` of 1 or 0.
- **What's left of what, or how things look**, no query can say: read each row's `at`, or take a picture.

## A query to keep

A reference, and what a frame accepts, keep a query and run it again as the file changes. Ask with `--keep`, which writes one that never reads what's selected or shown:

```bash
canvas query --board 2 --keep --ask "everyone who said yes"
```

Check what it found, then give the board the words and the query together ([a reference](references.md#words-and-a-query), [what a frame accepts](types.md#what-a-frame-accepts)). The shapes it's about must be on the board before you ask, so draw them first.

## Writing one yourself

You need to only for the few forms below, to mend one the app wrote, or when it can't ask (`not_signed_in`, `no_model`). `canvas query-guide` is how a query is written, as the app itself is told, and `canvas query-vocabulary` is every kind, attribute, edge type and word this app has. A refusal says what's wrong and usually the query to write instead. Pass a query through a quoted heredoc (`canvas query - <<'EOF'`) or in single quotes: shells mangle them.

```query
/* matches: "Refund policy", "Order" */
sticky-note[locked]
```

```query
/* matches: "Checkout", "Refunds", "Refund policy", (sticky-note) */
"Payments" *
```

```query
/* matches: "Checkout", "Auth" */
:edge-from("API gateway")
```

## What comes back

`count` is every match, `rows` the first 100 of them (`--limit 500` for more). Each row has its `id`, `kind`, `title`, `board`, what it's `inside`, where it is (`at`) and its `properties`; text cut at 500 characters is named in `cut`. `warnings` say what to doubt: `pending` is answers still arriving, so ask again.

- `--count`: only how many. `--brief`: no properties. `--fields <attribute>`: only these, whole.
- `--by <attribute>` groups what matches, and `--sum`, `--avg`, `--min` and `--max <attribute>` work one out for each group and over all: `--ask "the orders" --by fieldValues.region --sum fieldValues.total`. A number worked out for each shape is a formula ([formulas.md](formulas.md#asking-without-drawing)).

## A judgment a query can't make

`canvas decide '<query>' "<question>"` has a model answer a yes-or-no question about each shape a query finds, from its words and what's around it. `rows` say how likely each is a `yes`, highest first.

```bash
canvas decide --board 2 ':is-a("Listing")' "Does the seller say what work was done on the car?"
```

It keeps nothing, so a check the user should go on seeing belongs in a rule on the type ([types.md](types.md#rules-in-english)). It asks about 50 shapes unless `--limit` says (at most 500), and without a key it's refused (`no_key`): ask the user to save one in Settings.
