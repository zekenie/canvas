---
paths:
  - "Sources/LanguageModels/**"
  - "Sources/Programs/**"
  - "Tests/LanguageModelsTests/**"
  - "Sources/CanvasUI/SettingsWindow.swift"
  - "Tests/CompositionTests/SettingsWindowTests.swift"
  - "Sources/QueryTranslation/**"
  - "Tests/QueryTranslationTests/**"
  - "Tests/CompositionTests/QueryLiveTests.swift"
---

# Language models

Language models: the one model every editor lends plugins, its two ways of signing in to Claude (the person's Claude Code, in a folder of the app's, and an Anthropic API key) and Settings, `--ask`'s model, and the tests that may reach the network or stand in for Claude Code.

Related: [types](types.md), [prose maps](prose-maps.md), [queries](queries.md), [command line](command-line.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Language models](../../docs/plugin-system.md#language-models).

Details: [docs/topics/language-models.md](../../docs/topics/language-models.md), 34k characters. Search it for the names you're changing (`grep -n LanguageModelError docs/topics/language-models.md`); don't read it whole.

## Don't break

- Every `LanguageModelError` has a short `message` for a person, a fragment naming what went wrong, never what to do.
- The person's own Claude Code setup is never read or written: every run (`ClaudeCode.run`) has `ClaudeCode.fixedVariables` over whatever the app's environment holds.
- A model reads nothing but `ModelRequest.files`, and nothing writes, runs or reaches the network: a Claude Code run that may read is confined to its own folder, and fails rather than run unconfined.
- `LanguageModel.stream`, `signInMethod` and `catalog` have defaults, so a double that only `respond`s still works.
- A limit, no credit, a model not available and too long are errors of their own, never `.rateLimited`, and never retried in a moment.
- `ClaudeCodeModel` runs on the person's Claude plan, the app never touching a token; never print, log or write an API key.
- Sonnet 5.5 and Haiku 5.5 refuse any `temperature` of a `ModelRequest` but their default, and Haiku 4.5 refuses an effort.
- `DISABLE_AUTOUPDATER=1` is set on every run, so no run of the app updates the program.
- What writes a model's answer on a board writes it inside `editor.byItself { }`: it lands when nobody is doing anything, and must not count as the person's edit.

## Sections

[Architecture](../../docs/topics/language-models.md#architecture)
