---
per: room
model: sonnet
effort: medium
reads: [talk.md]
---
talk.md is a conversation between someone with an idea for a product and a software architect, every line numbered (M1, M2, …). List what they had settled by the end: what a careful person in the room would draw in a diagram of the product's data and its API.

- One fact for each thing you'd tick off: a table with the columns they named; a column that points at another table; the values of a status; an endpoint with what it takes and gives back; an endpoint that reads, writes or calls something; what's kept apart from what.
- Only what a diagram shows. A rule, a reason or a plan is words, and not for this board: leave it out, unless it's so of a table, a column or an endpoint and shows there (it's unique, it may be empty, what becomes of the rows that point at it, it's retired).
- Only what stands at the end. When they renamed, split, moved or dropped something, the fact is how it ended, and say in `changed` what it was before. Something dropped is a fact too: that it's gone.
- Only what was said, in its own words and names. What you'd have expected them to say isn't a fact, nor is an open question, a worry, or a thing one of them floated and neither took up.
- Keep columns with their table: "orders has an id, a customer_id and a status" is one fact, and customer_id pointing at customers is another.

```json
{"type": "object", "required": ["facts"], "properties": {"facts": {"type": "array", "items": {"type": "object", "required": ["id", "kind", "fact", "said"], "properties": {
  "id": {"type": "string", "description": "F1, F2, …"},
  "kind": {"type": "string", "enum": ["table", "key", "values", "endpoint", "reads, writes or calls", "grouping", "gone", "other"]},
  "fact": {"type": "string", "description": "one sentence, with the names as they were said"},
  "said": {"type": "array", "items": {"type": "string"}, "description": "the lines that settled it, the last one last"},
  "changed": {"type": "string", "description": "what it was before, if it changed"}}}}}}
```
