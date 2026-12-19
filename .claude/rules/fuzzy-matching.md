---
paths:
  - "Sources/FuzzyMatching/**"
  - "Tests/FuzzyMatchingTests/**"
---

# FuzzyMatching

FuzzyMatching, the core library that matches what's typed against text: `FuzzyMatcher` (the tiers every list ranks by), `TextSearch` (Find's matcher, over folded texts) and `PathMatcher` (over containment paths: Jump To's, and the `@` picker's and Neighbors' search's for a query of several words), `BoundedHeap` (the best few of many matches), and `Suggestions` (the "did you mean" of `canvas draw`'s and `canvas query`'s refusals).

Related: [text editing](text-editing.md), [mentions](mentions.md), [slash commands](slash-commands.md), [detail panel](detail-panel.md), [build](build.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [FuzzyMatching](../../docs/plugin-system.md#fuzzymatching).

Details: [docs/topics/fuzzy-matching.md](../../docs/topics/fuzzy-matching.md), 9k characters. Search it for the names you're changing (`grep -n FuzzyMatching docs/topics/fuzzy-matching.md`); don't read it whole.

## Don't break

- No public type may be named `FuzzyMatching` (the audit).
- A hit is a `TextHit` (original UTF-16 `Range<Int>`, `isExact`), in text order, at most `TextSearch.hitCap` (100), none inside another.
- Single-piece queries are `FuzzyMatcher.rank` over leaves, not `TextSearch`: the leaf's weight makes its scores not tiers.
- `TextSearch` has its own folding (`folded`: lowercased, whitespace one space, × as x), not `FuzzyMatcher`'s.

## Sections

[Architecture](../../docs/topics/fuzzy-matching.md#architecture) · [Testing](../../docs/topics/fuzzy-matching.md#testing)
