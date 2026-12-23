---
paths:
  - "scripts/context-evals/**"
---

# Context evals

Context evals: what a change to how Claude works in this repository (CLAUDE.md, a plugin, a tool) does to whole threads, measured on real changes from its history.
Claude Code is asked, headless, where a landed commit's change would go, without editing, from the commit before it as it was (`main`) and with the change applied (an arm).

Related: [testing](testing.md), [rooms](rooms.md) ([every topic](../../CLAUDE.md#map)).

- A thread's tokens are mostly its context sent again with every request: measure every request's context, summed, never one file's size.
- Runs of one task on one version vary by up to two times: compare medians of three runs or more, task by task, and let the report's shuffle say whether a difference beats that.
- Every run is a real session at the model and effort the person works at, on their subscription (`~/.claude-eval-token`, never printed): say what a pass will use, and wait for a yes, before starting one.
- An arm applies on top of each task's old commit, so a change that has landed since is an arm too: join it to the next with `+` (`short-map+outlines`).

Text: [docs/topics/context-evals.md](../../docs/topics/context-evals.md).
