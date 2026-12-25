---
paths:
  - "Sources/Drawings/**"
  - "Sources/Draw/Document.swift"
  - "Sources/Draw/DocumentApply.swift"
  - "Sources/Draw/DocumentMeasure.swift"
  - "Sources/Draw/DrawRecords.swift"
  - "Sources/Canvas/Editor/CanvasEditor+Rehearsal.swift"
  - "Tests/AutomationTests/ApplyTests.swift"
  - "Tests/CompositionTests/ApplyTests.swift"
  - "Tests/CompositionTests/ContractsTests.swift"
  - "Tests/CompositionTests/Fixtures/file/drawings.v0.json"
---

# Drawings and `canvas apply`

What a program drew on a board's file, kept so it can see a person's changes and take another pass; `canvas apply`, a whole document drawn by key in one step; `canvas measure` of a document; `canvas draw --drawing NAME`; and the words that read a drawing (`:drawn-by("NAME")`, `:changed("NAME")`). The contracts between the layers (the app, the render layer, ingest) are the Claude Doc "Drawing in layers" (its Contracts tab).

Related: [command line](command-line.md) (`canvas draw`, `measure`, `rehearse`), [editor](editor.md) and [undo](undo.md) (a rehearsal and `adopt`), [properties and schemas](properties-and-schemas.md) (file values), [queries](queries.md), [digest](digest.md) (the render layer, which writes documents), [ingest](ingest.md) (the lens, which writes graph documents) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/drawings.md](../../docs/topics/drawings.md), 18k characters. Search it for the names you're changing (`grep -n editor.adopt docs/topics/drawings.md`); don't read it whole.

## Don't break

- `layout` (anywhere) is the render layer's and read here by nothing.
- The editor takes in what the rehearsal did as one step (`editor.adopt`); a file changed meanwhile is refused (`busy`), and a dry run takes nothing.
- A document's `nodes` each have a `key`, unique and the same from run to run (`DrawDocument`).
- A record's edge keys are stored: rows only where an edge names them, so one without keeps its key.
- At most one `DrawRecords` point keeps what a program drew (`DrawingRecord`); while it says the file's drawings are kept aside, `apply` and `draw --drawing` are refused (`drawings_unreadable`), since each run would draw them again beside themselves.
- The words that read a drawing are Drawings' `DrawingQueriesPlugin` (id `drawing-queries`), and read the file alone.

## Sections

[Architecture](../../docs/topics/drawings.md#architecture) · [Testing](../../docs/topics/drawings.md#testing)
