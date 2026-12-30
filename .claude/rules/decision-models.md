---
paths:
  - "Sources/DecisionModels/**"
  - "Sources/DecisionCommands/**"
  - "Tests/DecisionModelsTests/**"
  - "scripts/language-rules/**"
---

# Decision models

Decision models: the one model every editor lends plugins to ask yes-or-no questions of a state, each answered with a probability; TypeSafe's Jev and its key, a language model asked in words, the scripted model tests use, and the prototype's evaluations.

Related: [language models](language-models.md), [embedding models](embedding-models.md), [host slots](host-slots.md), [build](build.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Decision models](../../docs/plugin-system.md#decision-models).

Details: [docs/topics/decision-models.md](../../docs/topics/decision-models.md), 9k characters. Search it for the names you're changing (`grep -n decisionModel docs/topics/decision-models.md`); don't read it whole.

## Don't break

- DecisionModels lends every editor one model, `editor.decisionModel` (nil without `DecisionModelsPlugin(model:)`); it declares no point.
- `ScriptedDecisionModel` answers every test: ShippedTesting's `ShippedPlugins` takes one unless a test passes its own (`decisionModel:`), so no test reaches TypeSafe.
- `DecisionModelError` says whose failure it is in a fragment (`message`), never what to do.
- Answers are kept by the model's `name` and a SHA-256 of the whole request (`DecisionMemory`).
- The key's pane is the language models' `KeySettingsView` made for `KeyService.typeSafe`; never print, log or write the key.

## Sections

[Architecture](../../docs/topics/decision-models.md#architecture) · [Testing](../../docs/topics/decision-models.md#testing)
