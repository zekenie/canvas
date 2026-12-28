---
paths:
  - "Sources/LineRows/**"
  - "Tests/LineRowsTests/**"
---

# Rows written as lines

LineRows (`Sources/LineRows`, platform, a trait a kind opts into): a shape's rows written a line each (a table's columns, a class's methods, an API's endpoints and headers), and a fixed first line where a kind has one (an API's server): the line field and the grammar a role's lines are read and printed in, what fits at the caret, the session's stops, keys and commits, the waiting line, hops to the next shape of the kind, the light an offer puts on the board, what VoiceOver hears; a row's card (⌘↓: what more a row holds than its line says, a line each, in a core card hung from the row); folds, the lines a shape shows (⌃⌘↑ to its marked rows, a header closed, Find's hits peeking), remembered with the file's view on this Mac; and rows as wholes.

Related: [editing](editing.md), [text editing](text-editing.md), [titles](titles.md), [keyboard navigation](keyboard-navigation.md), [undo](undo.md), [shape references](shape-references.md), [full page](full-page.md), [engineering](engineering.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Rows written as lines](../../docs/plugin-system.md#rows-written-as-lines). The plan is the owner's doc "Engineering kit" (https://claude.ai/artifact/7bkKR1idCbPUmrZT8FVXBf); this landed as its K2, "Write columns", K11, "Fold and find", K7, "Change in place" (the card), K8, "Rows as items", K12, "Write an API" (the fixed line, action rows, indents, the "›"), K9, "Drag rows", and K16, "Change and retire an API" (take-outs of another kind, shapes that are their row, leads that act).

Details: [docs/topics/line-rows.md](../../docs/topics/line-rows.md), 75k characters. Search it for the names you're changing (`grep -n Session docs/topics/line-rows.md`); don't read it whole.

## Don't break

- `Session` names nothing of Card: it asks a `LineCardShowing` the service holds (`service.cards = LineCards(editor:)`).
- The kind's `Editable.makeEditingView` is `LineRowsView.make(shape, context:, model:, title:)`.
- A row's lines (`LineForm`) are one view, in the card on the board and on a full page: it knows neither, only its `LineFormHost`.
- A fold is a view: no step, no write, no `ChangeSet`; `BoardDocument` keeps folds in the view memory on this Mac.
- The pasteboard is the editor's (`editor.pasteboard`), so the line editor and the canvas share one and a test's is its own.
- Over a read-only shape that would take them nothing is hinted or lined, and the release shakes it (`refuseChanges`) and writes nothing.
- VoiceOver reads the lines in the order the keys walk them (`accessibilityChildren` is the stops).
