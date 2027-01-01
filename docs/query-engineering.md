<!-- ids: 7C1E2A04-4B9E-4E0C-9D8C-5B0E7F3A2C11 -->
<!-- after: .claude/skills/canvas/reference/engineering.md -->
# Asking about tables, APIs and classes

What the engineering kit gives a query to ask about, form by form, for whoever works on it. Each block is run on the board the canvas skill's [engineering.md](../.claude/skills/canvas/reference/engineering.md) draws. An agent asks in English instead; the language itself is [query-language.md](query-language.md).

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
