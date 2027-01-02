---
paths:
  - "Sources/GitHub/**"
  - "Tests/GitHubTests/**"
  - "Tests/CompositionTests/GitHubShippedTests.swift"
  - "Tests/BenchmarkTests/GitHubBenchmarks.swift"
  - "Tests/CompositionTests/Fixtures/schemas/kinds/pull-request.*"
  - "Tests/CompositionTests/Fixtures/schemas/kinds/stack.*"
  - "Tests/CompositionTests/Fixtures/schemas/kinds/repository.*"
  - "Tests/CompositionTests/Fixtures/schemas/kinds/github-*"
  - "Tests/CompositionTests/GitHubWordsLiveTests.swift"
  - "Tests/CompositionTests/MadeUpGitHub.swift"
  - "Shipped/ask-github.txt"
  - "scripts/github-prompts/**"
  - ".claude/skills/canvas-github/**"
  - "scripts/github-boards/**"
---

# The GitHub kit

The GitHub kit (`Sources/GitHub`, product): anything with a page on GitHub as a card that asks GitHub about itself through the person's own `gh`, made from one field (G: a link, or words a model finds), and kept by an agent (`canvas github`, canvas-github skill).

Related: [kits](kits.md), [titles](titles.md), [boards](boards.md), [clipboard](clipboard.md), [drawings](drawings.md), [command line](command-line.md), [pull requests](pull-requests.md) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/github.md](../../docs/topics/github.md). Search it (`grep -n TurnRule docs/topics/github.md`); don't read it whole.

## Don't break

- No fact of GitHub's is ever written to a board file; `headline` alone, and only in the step of somebody else's change.
- The app never writes to GitHub, never holds a token, and never logs what `gh` prints.
- Nothing is asked where the editor answers at once (`answersAtOnce`), and no test runs `gh`, opens a page or writes Application Support.
- What queries and formulas read of a card is `GitHubKnowledge.said(of:)`; what isn't known says so. Whether an agent may merge or re-run is never in it.
- Whose turn it is comes from `TurnRule` alone, for the card, a group's count and an agent's read; a stranger's comment never makes it the person's.
- A card's size never depends on facts; in a time slot it's the slot's ([scheduling](scheduling.md)).
- A verdict (`Verdicts`) is a no unless everything it needs is known, fresh and right; a yes covers the commits it was said of. A change needs a test of each refusal.
- What a person answered an agent is on this Mac only (`Answers`), never in the file.
- A card's name is its identity: found and written as `acme/shop#431`, without case, one of a name on a board; a search's is its words, letter for letter.
- The model picks only what it was shown, by name, and is never given a description, a comment or code.
- A landing card takes no selection or keyboard from what's done since, and joins no other step.
- Clearing and removing never lose what a person wrote.

## Sections

[Architecture](../../docs/topics/github.md#architecture) · [Testing](../../docs/topics/github.md#testing)
