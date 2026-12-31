---
paths:
  - "Sources/Prompts/**"
  - "Tests/PromptsTests/**"
  - "Tests/CompositionTests/Fixtures/schemas/kinds/prompt-card.*"
  - "Tests/CompositionTests/Fixtures/schemas/kinds/skill.*"
  - "Tests/CompositionTests/Fixtures/schemas/kinds/skill-file.*"
---

# The Prompt kit

`Sources/Prompts` (product): a skill's `SKILL.md` and files as cards in a region, and prompt threads that try them.

Related: [kits](kits.md), [containers](containers.md), [titles](titles.md), [boards on disk](boards-on-disk.md) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/prompts.md](../../docs/topics/prompts.md). Search it for the names you're changing.

## Don't break

- A page's text is the file byte for byte.
- A page's words are shown and said by `ShownPulls`, never with a pull's marker.
- A file's path and a skill's name are titles, a file is a skill's by `container`: none stored again.
- `FilePath` never leaves the skill's folder: paths are made through it.
- A skill's folder is read by `tie`, never `props.folder`: a copy has the props.
- A `SkillSnapshot` (what's written or sent) is of board records and the pulls given it.
- A folder is written only with a record (`FolderRecords`), a file as read, never through a link.
- A folder's change waits for a press, key or session to end; text being typed is asked about.
- No text from the board runs a command: pulls go through `GuardedPulls`, notes and answers `defused`.
- `PromptsPlugin` is in no kit and reaches outside: a test passes `ShippedPlugins.folders`.
- What follows from a change to a skill is in its step (`PageLinks`, `SkillKeeper`).
- A note stays one: pages and prompts say it by name.
- A prompt's skills are only its arrows (`editor.joinedSkills(of:)`).
- Only a person's press starts a run: no command, Undo or opening.
- A card's presses go through `cardPresses`, never its own hit test.
- What a page points to is `page-link` edges from its places (`PageRows`): no rows of the card's.
- Parts tell `PromptBoard` (kept things hold the editor weakly), ask through `PromptParts`.
- A sent turn says what was sent (`heard`), not the board; asked again is a new turn.
- An answer stays as it came, edits are its turn's (`edited`): read one by the turn, not its id.
- A card grows at its foot, moving only what's under a change (`PromptRoom`); a word lays out one turn.
- What a person closes or leaves typing in gives its room back (`opened(_:)`, `turnedInPlace`); what shrinks itself, none.
- A full page does what a card does, laying out one block per change.
- A page's card and editor lay out the same `PageLine`s, in whole points (`EditorParityTests`).

## Sections

[Architecture](../../docs/topics/prompts.md#architecture) · [Testing](../../docs/topics/prompts.md#testing)
