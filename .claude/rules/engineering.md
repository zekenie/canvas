---
paths:
  - "Sources/Engineering/**"
  - "Tests/EngineeringTests/**"
  - "Tests/CompositionTests/EngineeringShippedTests.swift"
  - "Tests/CompositionTests/DiffsShippedTests.swift"
  - "Tests/CompositionTests/MirrorEngineeringTests.swift"
  - "Tests/CompositionTests/KeyShippedTests.swift"
  - "Tests/CompositionTests/TypedKeyShippedTests.swift"
  - "Tests/CompositionTests/AcrossBoardsShippedTests.swift"
  - "Tests/CompositionTests/PasteSQLShippedTests.swift"
  - "Tests/CompositionTests/PasteOpenAPIShippedTests.swift"
  - "Tests/CompositionTests/APIShippedTests.swift"
  - "Tests/CompositionTests/APIConnectShippedTests.swift"
  - "Tests/CompositionTests/MakingRoomShippedTests.swift"
  - "Tests/CompositionTests/QueryKitBoard.swift"
  - "Tests/CompositionTests/APIChangeShippedTests.swift"
  - "Tests/CompositionTests/WholeLineShippedTests.swift"
  - "Tests/BenchmarkTests/RowCatalogBenchmarks.swift"
  - "Tests/BenchmarkTests/TableBenchmarks.swift"
  - "Tests/BenchmarkTests/KeyBenchmarks.swift"
  - "Tests/BenchmarkTests/LineBenchmarks.swift"
  - "Tests/BenchmarkTests/RowBenchmarks.swift"
  - "Tests/BenchmarkTests/BundleBenchmarks.swift"
  - "Tests/CompositionTests/KeyLookShippedTests.swift"
  - "Tests/CompositionTests/RowCardShippedTests.swift"
  - "Tests/CompositionTests/RowDragShippedTests.swift"
  - "Tests/CompositionTests/RowItemsShippedTests.swift"
  - "Tests/CompositionTests/RowPanelShippedTests.swift"
  - "Tests/CompositionTests/RowPillShippedTests.swift"
  - "Tests/CompositionTests/RowKeysShippedTests.swift"
  - "Tests/CompositionTests/SixtyEndpointsShippedTests.swift"
  - "Tests/CompositionTests/Fixtures/kinds/table.*"
  - "Tests/CompositionTests/Fixtures/kinds/database.*"
  - "Tests/CompositionTests/Fixtures/kinds/api.*"
  - "Tests/CompositionTests/Fixtures/kinds/endpoint.*"
  - ".claude/skills/canvas/reference/engineering.md"
---

# The engineering kit

The engineering kit (`Sources/Engineering`, product): database tables and the databases that hold them, REST APIs, and classes, the code between the two; the module and its parts, the kinds and what they keep, the column, endpoint, header and server grammars, a table's columns and an API's server and endpoints written a line each, and what is to change, marked.

Related: [kits](kits.md), [line rows](line-rows.md), [types](types.md), [plugins and kinds](plugins-and-kinds.md), [titles](titles.md), [containers](containers.md), [frames](frames.md), [slash commands](slash-commands.md), [context menus](context-menus.md), [command line](command-line.md), [boards on disk](boards-on-disk.md), [palette](palette.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Kits](../../docs/plugin-system.md#kits), [The engineering kit](../../docs/plugin-system.md#the-engineering-kit). The plan is the owner's doc "Engineering kit" (https://claude.ai/artifact/7bkKR1idCbPUmrZT8FVXBf); its K1, "Tables at rest", K2, "Write columns", K3, "Draw a key", K4, "Keys look right", K5, "Type a key", K6, "Paste SQL", K7, "Change in place", K8, "Rows as items", K9, "Drag rows", K10, "Across boards", K11, "Fold and find", K12, "Write an API", K13, "Paste OpenAPI", K14, "Connect an API", K15, "A row's Connections tab, and mentions of a row", K16, "Change and retire an API", K17, "Sixty endpoints", and K18, "Asking", have landed.

Details: [docs/topics/engineering.md](../../docs/topics/engineering.md), 150k characters. Search it for the names you're changing (`grep -n RowText docs/topics/engineering.md`); don't read it whole.

## Don't break

- A type statement admits only a note that is a type (`DrawPut.Shape.admits`), so a plain note of the name is left alone and a type made beside it.
- A locked table writes no key (`TableLines.apply` is false for a read-only shape, and the table shakes).
- A commit joins the line onto the row (`merged`): what only the card says (name, summary, scope, parameters' types, responses past the first, deprecated) stays.
- A type's words that are a note with a schema in the file are bound to it, a name two answer to refused (`ambiguous_title`).
- What says no rule is refused in `rules:`.
- A line's sign (`+ `, `- `, `~ `) is read by `DiffLines` alone.
- Keys are listed in `EngineeringPlugin`'s `keyHint`s, only while the kit is on (`kitTests`).
- A render draws only the rows its clip reaches (`RowText`).
