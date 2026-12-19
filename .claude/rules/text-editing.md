---
paths:
  - "Sources/TextEditing/**"
  - "Sources/Types/Rows/RowField.swift"
  - "Tests/TextEditingTests/**"
---

# TextEditing

TextEditing, the core library under every editable text: `EditingTextView`, how the app checks the spelling of what's typed (`Spelling`), and the app's one caret list (`CaretList`, `CaretListWindow`).

Related: [fuzzy matching](fuzzy-matching.md), [mentions](mentions.md), [slash commands](slash-commands.md), [detail panel](detail-panel.md), [editing](editing.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [TextEditing](../../docs/plugin-system.md#textediting).

Details: [docs/topics/text-editing.md](../../docs/topics/text-editing.md), 21k characters. Search it for the names you're changing (`grep -n onKeyDown docs/topics/text-editing.md`); don't read it whole.

## Don't break

- Every list ranks typed text with one matcher, FuzzyMatching's `FuzzyMatcher`, not TextEditing's; TextEditing stays free of it.
- A list at the caret follows one rule: Tab picks the highlighted row; with nothing highlighted the list closes (`CaretList.Action.closeAndPass`) and the key goes on; ⇧Tab always closes and goes on.
- `EditingTextView.keyDown` closes the list, then offers the key to `onKeyDown`, then the text; `doCommand` closes it for a command sent with no key.
- Note pickers (`NotePicking`) never pick on Tab: they close the list and let the key go on.
- A line break is held as one space carrying an attribute (`RowField.lineBreak`), `typingAttributes` pinned so nothing typed takes it.

## Sections

[Architecture](../../docs/topics/text-editing.md#architecture) · [Testing](../../docs/topics/text-editing.md#testing)
