---
paths:
  - "Sources/CanvasRPC/**"
  - "Sources/CanvasCLI/**"
  - "Sources/Automation/**"
  - "Sources/Draw/**"
  - "Sources/DrawScript/**"
  - "Sources/Titles/TitleNames.swift"
  - "Sources/Connections/PortEdges.swift"
  - "Sources/Grouping/GroupDraw.swift"
  - "Sources/Validation/ValidationChecks.swift"
  - "Sources/Mentions/MentionTexts.swift"
  - "Sources/QueryCommands/**"
  - "Sources/FormulaCommands/**"
  - "Tests/FormulaCommandsTests/**"
  - "Sources/CanvasUI/CommandServer.swift"
  - "Tests/CanvasRPCTests/**"
  - "Tests/CanvasCLITests/**"
  - "Tests/AutomationTests/**"
  - "Tests/DrawScriptTests/**"
  - "Tests/TitleNamesTests/**"
  - "Tests/PortEdgesTests/**"
  - "Tests/GroupingTests/GroupDrawTests.swift"
  - "Tests/ValidationChecksTests/**"
  - "Tests/MentionTextsTests/**"
  - "Tests/CompositionTests/CommandLineTests.swift"
  - "Tests/CompositionTests/Draw*.swift"
  - "Tests/CompositionTests/MakingRoomShippedTests.swift"
  - ".claude/skills/canvas/**"
  - "Tests/CompositionTests/SkillTests.swift"
  - "Tests/CompositionTests/MeasureTests.swift"
  - "Tests/CompositionTests/QueryCommandLineTests.swift"
  - "Tests/CompositionTests/CaptureShippedTests.swift"
---

# The command line

The `canvas` command line: the wire (CanvasRPC), the CLI, `CommandServer`, Automation's commands (`draw`, `rehearse`, which draws several scripts on a copy of the file, `show`, `kinds`, `measure`, which reads a board's types, `capture`, which takes a picture of a board, and `undo` and `redo`), Draw (platform, an engine), the engine under `canvas draw`, with its language and its points (`is:`, a note's values joined member by member, what each shape's values still need), and the canvas skill that teaches them.

Related: [queries](queries.md), [adornments](adornments.md), [language models](language-models.md), [properties and schemas](properties-and-schemas.md), [shape references](shape-references.md), [containers](containers.md), [titles](titles.md), [connections](connections.md), [validation](validation.md), [boards in a file](boards-in-a-file.md), [digest](digest.md) (the skill built on `canvas measure` and `share:`), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The command line](../../docs/plugin-system.md#the-command-line), [draw](../../docs/plugin-system.md#draw).

Details: [docs/topics/command-line.md](../../docs/topics/command-line.md), 180k characters. Search it for the names you're changing (`grep -n read_only docs/topics/command-line.md`); don't read it whole.

## Don't break

- Never use the app's socket in a test: listen on its own (`temporarySocketPath()`, TestKit).
- A change to `canvas draw`, `canvas query` or `canvas calculate`, or their messages, changes the canvas skill too (`SkillTests`).
- A draw refused (a board or container that takes nothing, `read_only`; a kind nothing draws; a value its writer can't take) commits nothing and opens no step.
- A shape bound (`ShapeReferencing`) to one not on the board is refused.
- A rename (`title:`) is refused only for a title a shape directly beside it has already, or that another statement gives a shape there (`claim`).
- A shape that could change as the run began is written though the run has made it read-only since (`AttributeWriting.isOpen`): a type drawn `locked: true`.
- Text in `fieldValues` is mention text: `@[Title]` in it names a shape, and one nobody has is refused, as in `text:`.

## Sections

[Architecture](../../docs/topics/command-line.md#architecture) · [Testing](../../docs/topics/command-line.md#testing)
