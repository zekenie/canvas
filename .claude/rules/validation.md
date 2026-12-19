---
paths:
  - "Sources/Validation/**"
  - "Tests/ValidationTests/**"
  - "Tests/ValidationChecksTests/**"
---

# Validation

Validation: rules and their issues, the schema rule, what each commit re-checks, rings on the canvas, a rule's place in a value and rechecking shapes no commit named, where issues show, and the issue walk (one issue at a time through the file, across boards, with scopes the owners of sources give; its band over the panel, its light, the "9 of 63" on a warning line, and its list by board over the current stop's Issues tab).

Related: [properties and schemas](properties-and-schemas.md), [titles](titles.md), [boards](boards.md), [mentions](mentions.md), [detail panel](detail-panel.md), [table of contents](table-of-contents.md), [queries](queries.md), [command line](command-line.md), [adornments](adornments.md), [drawing](drawing.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [A tab of status lines: Validation's Issues tab](../../docs/plugin-system.md#a-tab-of-status-lines-validations-issues-tab), [Walking issues](../../docs/plugin-system.md#walking-issues-validations-issue-walk), [Marks: Validation's dots](../../docs/plugin-system.md#marks-validations-dots).

Details: [docs/topics/validation.md](../../docs/topics/validation.md), 60k characters. Search it for the names you're changing (`grep -n Severity.shows docs/topics/validation.md`); don't read it whole.

## Don't break

- A rule that reads which shapes the run leaves reads them through `reading.shape(inFile:)`.
- The issues that show (`Severity.shows`) are those the scope includes; an `.incomplete` issue is never one.
- Types' own sources of issues for a type (the Schema tab's status lines read `SchemaReadings.issues`) never make one.
- A click on a row is only that (`DetailRowItem.click` is a no-op); Return and Space on a row run its `activate`.
- `closeListOnStop()` (Return) puts the keyboard in the shape's panel (`focusContent()`).

## Sections

[Architecture](../../docs/topics/validation.md#architecture)
