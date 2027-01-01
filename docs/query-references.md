<!-- board: reference-story -->
# Asking through references

What a query reads of a reference, form by form, for whoever works on it. Each block is run on the story of the canvas skill's [references.md](../.claude/skills/canvas/reference/references.md#the-story-file). An agent asks in English instead; the language itself is [query-language.md](query-language.md).

## Reading through a reference

Every word that follows an edge reads an arrow into a reference as an arrow into what it stands for. The arrow is still drawn into the pill, and `canvas query` says so, but it's an arrow to Auth for everything that asks about Auth.

The arrows that end at Auth:

```query
/* matches: (arrow), (arrow) */
arrow:ends-at("Auth")
```

The notes with an edge to Auth, and the notes connected to it either way:

```query
/* matches: "Checkout", "Billing" */
sticky-note:edge-to("Auth")
```

```query
/* matches: "Checkout", "Billing" */
sticky-note:connected-to("Auth")
```

What is reached from Checkout by following edges is Auth: the pill it was drawn into isn't a stop on the way.

```query
/* matches: "Auth" */
:downstream-of("Checkout")
```

The reference is a shape of its own, of the kind `reference`, which is how you find it, and a shape of its own has an edge to what it stands for: the type `stands-for`, from the shape that stands for others to each of them.

```query
/* matches: (reference) */
reference
```

```query
/* matches: (reference) */
reference:edge-to("Auth", stands-for)
```

The other way round, the shapes with a `stands-for` edge from a reference are what it stands for now: how to test one, a dynamic one above all, whose query finds what it stands for. Name it by its row's `id`. For a dynamic one, a query that reads edges waits for the app to find them, as above.

```query
/* matches: "Auth" */
:edge-from(#00000000-0000-4000-8000-000000000005, stands-for)
```

A reference has no title, so a query names it by its kind, or by the `id` of its row (`#00000000-…`), and its row says nothing else of it in `title`. `properties` has what it holds: `target` (the `id` and the `label`, the name it had when it was picked, of the shape it names, for a direct one), `words` (what was typed), `query` (once it has one), `all` (every match, or the first), `look` (`pill` or `mirror`) and `scale` (how big a mirror draws what it stands for, 1 being its size). A reference reads as any shape's attributes do: `reference[look="mirror"]` is the ones expanded into mirrors, `reference[scale>0.5]` the ones drawn bigger than half size, and `reference[look="pill"]` the rest.

## As drawn

An arrow into the reference is Auth's, so asked plainly the reference has none of its own:

```query
/* matches: */
reference:edge-from(*, arrow)
```

`:as-drawn(…)` takes any query and reads the edges in it where they were drawn. The references an arrow comes into, and the arrows drawn into one:

```query
/* matches: (reference) */
reference:as-drawn(:edge-from(*, arrow))
```

```query
/* matches: (arrow), (arrow) */
arrow:as-drawn(:ends-at(reference))
```

The references with no arrow at all, which only name their shape, and the references an arrow starts at. This file has neither:

```query
/* matches: */
reference:not(:as-drawn(:connected-to(*, arrow)))
```

```query
/* matches: */
reference:as-drawn(:edge-to(*, arrow))
```

Only what is in its parentheses is read so. As drawn nothing stands for anything, so `stands-for` goes outside. The references for Auth that something points at:

```query
/* matches: (reference) */
reference:edge-to("Auth", stands-for):as-drawn(:edge-from(*, arrow))
```
