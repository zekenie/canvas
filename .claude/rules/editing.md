---
paths:
  - "Sources/Canvas/Shapes/Capabilities.swift"
  - "Sources/StickyNotes/**"
  - "Tests/StickyNotesTests/**"
  - "Sources/Types/Rows/RowsView.swift"
  - "Tests/CanvasTesting/EditableCard.swift"
  - "Sources/TextEditing/EditingTextView.swift"
  - "Sources/Mentions/MentionTextView.swift"
  - "Sources/Arrows/ArrowLabelEditing.swift"
---

# Editing in place

Editing a shape in place (`Editable`): the editing view and its frame, where editing begins, `EditContext`; and holding an editor's text to its shape's render, as a note's is.

Related: [editor](editor.md), [text editing](text-editing.md), [mentions](mentions.md), [selection](selection.md), [undo](undo.md), [types](types.md), [arrows](arrows.md), [drawing](drawing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Capabilities](../../docs/plugin-system.md#capabilities), [A vertical plugin](../../docs/plugin-system.md#a-vertical-plugin).

Details: [docs/topics/editing.md](../../docs/topics/editing.md), 23k characters. Search it for the names you're changing (`grep -n editingFrame docs/topics/editing.md`); don't read it whole.

## Don't break

- The editing view is laid over the shape's editing frame (`editingFrame(of:in:)`, world units), looked at again as the shape or the camera changes.
- A kind whose content is its rows written as lines makes its editing view with LineRows' `LineRowsView.make(_:context:model:title:)`.
- `editor.beginEditing(_:through:at:clickCount:)` edits a shape where a stand-in on the board shown shows it.
- A note is laid out by its words and what goes under them (`NoteLayout`, a `LaidOutBox`); its resize is `CustomSizing`.
- A plain note is paper, its letters fitted to it (`NotePaper.swift`); one that may hold rows is a card. Its height is worked out at 16 points for both.
- `NoteHops` (a service) goes on from a note's editor to another note with ⇧↩.

## Sections

[Architecture](../../docs/topics/editing.md#architecture) · [Testing](../../docs/topics/editing.md#testing)
