---
per: room
model: sonnet
effort: medium
reads: [judged/facts.json, board.json, "board/end*.png"]
---
facts.json lists what two people settled while someone else drew it. board.json is every shape on the board they ended with (a table's columns, an API's endpoints, an arrow's ends under `connection`), and the pictures are that board. Check the board against the facts, one at a time, all of them.

- `right`: it's there, and says what they said. Another name for the same thing is right if nobody would be misled.
- `partly`: some of it is there. Say what isn't.
- `wrong`: the board says something else, or still says what they changed or dropped.
- `missing`: nothing on the board says it.
- `as`: how it's drawn (a table's column, a key, an endpoint, a note's words, an arrow's label, …).
- `only_words`: true when it's a table, a column, a key, a status's values, an endpoint or what one takes, gives, reads or writes, and the board has it only as words in a note.

Then look at the pictures as someone who walks in late, and list what stops you reading them: things on top of each other, words cut off, arrows you can't follow, things that belong together set apart, notes that say something rather than being a part of the diagram, a size at which nothing can be read. Say where. What's merely plain isn't a fault.

```json
{"type": "object", "required": ["facts", "reading"], "properties": {
  "facts": {"type": "array", "items": {"type": "object", "required": ["id", "is", "as", "only_words"], "properties": {
    "id": {"type": "string"}, "is": {"type": "string", "enum": ["right", "partly", "wrong", "missing"]}, "only_words": {"type": "boolean"},
    "as": {"type": "string"}, "what": {"type": "string", "description": "for anything but right: what's wrong or not there"}}}},
  "reading": {"type": "array", "items": {"type": "object", "required": ["what", "where"], "properties": {
    "what": {"type": "string"}, "where": {"type": "string", "description": "the picture, and the shapes by name"}}}}}}
```
