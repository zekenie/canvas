---
paths:
  - "Sources/FullPage/**"
  - "Sources/LineRows/Page/**"
  - "Sources/LineRows/Form/**"
  - "Tests/FullPageTests/**"
  - "Tests/CompositionTests/FullPageShippedTests.swift"
  - "Tests/BenchmarkTests/PageBenchmarks.swift"
  - "Tests/CanvasUITests/CoverTests.swift"
---

# Full page

A shape opened to fill the window (⌘↓, or the button beside its name): its parts in a list, all of its contents beside it, read and edited there, and back to the board as it was left. FullPage (`Sources/FullPage`, platform, a surface) is the same for every kind and names none; a kind gives its parts and a view of its contents (`DetailPage`), or just `fullPage()` where its rows are written as lines (LineRows' `Page`). An API has one.

Related: [host slots](host-slots.md), [line rows](line-rows.md), [selection](selection.md), [keyboard navigation](keyboard-navigation.md), [find](find.md), [locking](locking.md), [engineering](engineering.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Full pages](../../docs/plugin-system.md#full-pages).

Details: [docs/topics/full-page.md](../../docs/topics/full-page.md). Search it for the names you're changing.

## Don't break

- A page keeps no copy and writes nothing itself: contents read the shape at each change, and the kind writes, in its own named steps.
- While a page shows, a key or the menu bar runs only commands declared `whileCovered: true`: say it only for one that acts on the file, on where the person is, or that the page answers.
- An agent's change moves neither the person's place nor the words being typed.
- Only what's in view is made; a page of thousands of parts opens at once (`./build.sh bench`, "Full page benchmarks").
- No key means something new on a page: the list's keys are a list's, a form's are a row's card's.
- A row's form is one view, `LineForm`, on the board's card and on the page: change it there, for both.

## Sections

[What it is made of](../../docs/topics/full-page.md#what-it-is-made-of) · [Its keys](../../docs/topics/full-page.md#its-keys) · [Pages of rows](../../docs/topics/full-page.md#pages-of-rows) · [Testing](../../docs/topics/full-page.md#testing)
