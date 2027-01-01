---
paths:
  - "Tests/**"
---

# Testing

Writing tests: the headless harness, views in unshown windows, key walks, and the board documents a test must close. Each subsystem's own test guidance is in the Testing section of its topic file (listed at the end).

Related: [build](build.md), [drawing](drawing.md), [editing](editing.md), [undo](undo.md), [keyboard navigation](keyboard-navigation.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Testing plugins](../../docs/plugin-system.md#testing-plugins).

Details: [docs/topics/testing.md](../../docs/topics/testing.md), 31k characters. Search it for the names you're changing (`grep -n h.key docs/topics/testing.md`); don't read it whole.

## Don't break

- `h.key("v")` presses a key on the canvas; CanvasTesting's fixture tools have no keys, so pick them with `h.editor.setTool`.
- A key walk follows the real loop, not `nextValidKeyView`.
- Close the `BoardDocument`s the test edits.
- A time budget measures the test thread's CPU time (`threadCPUTime`), never the wall clock.
- Never touch the user's pasteboard or the app's socket in a test, and never reach the network: `makeEditor` takes `pasteboard:`, and a test gets a `ScriptedDecisionModel`.
- `pending` holds the known P9 gaps, each let through until every stop of its surface a check sees is named, when it fails so the entry goes.

## Sections

[Running the tests](../../docs/topics/testing.md#running-the-tests) · [Verifying UI changes](../../docs/topics/testing.md#verifying-ui-changes) · [Key walks](../../docs/topics/testing.md#key-walks) · [Each subsystem's tests](../../docs/topics/testing.md#each-subsystems-tests)
