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

Language models: the one model every editor lends plugins, which service its small model is asked of (Claude, OpenAI, OpenRouter or an address), how a prompt's Claude is asked (the person's Claude Code or the key), Settings' AI pane, `--ask`'s model, and the tests that may reach the network.

Related: [types](types.md), [prose maps](prose-maps.md), [queries](queries.md), [command line](command-line.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Language models](../../docs/plugin-system.md#language-models).

Details: [docs/topics/language-models.md](../../docs/topics/language-models.md), 34k characters. Search it for the names you're changing (`grep -n LanguageModelError docs/topics/language-models.md`); don't read it whole.

## Don't break

- A feature asks for `.small`, never a model by name: the connection says which (`ConnectedModel`), and it is never Claude Code, which answers worse. Only a prompt names one.
- One service's key at a time; a key never goes to another address, nor in the clear over the internet.
- Every `LanguageModelError` has a short `message` for a person, a fragment naming what went wrong, never what to do.
- The person's own Claude Code setup is never read or written: every run (`ClaudeCode.run`) has `ClaudeCode.fixedVariables` over whatever the app's environment holds.
- A model reads nothing but `ModelRequest.files`, and nothing writes, runs or reaches the network: a Claude Code run that may read is confined to its own folder, and fails rather than run unconfined.
- A limit, no credit, a model not available and too long are errors of their own, never `.rateLimited`, and never retried in a moment.
- `ClaudeCodeModel` runs on the person's Claude plan, the app never touching a token; never print, log or write an API key.
- Sonnet 5.5 and Haiku 5.5 refuse any `temperature` but their default.
- `DISABLE_AUTOUPDATER=1` is set on every run, so no run of the app updates the program.
- What writes a model's answer on a board writes it inside `editor.byItself { }`: it lands when nobody is doing anything, and must not count as the person's edit.

## Sections

[Architecture](../../docs/topics/language-models.md#architecture)
