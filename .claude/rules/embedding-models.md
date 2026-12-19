---
paths:
  - "Sources/EmbeddingModels/**"
  - "Tests/EmbeddingModelsTests/**"
---

# Embedding models

Embedding models: the one model the registry lends plugins to turn texts into vectors with, OpenAI's text-embedding-3-large and its key's pane, the vectors it gave kept by text in a file, the text a note is embedded by, and the scripted model tests use.

Related: [language models](language-models.md), [decision models](decision-models.md), [build](build.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Embedding models](../../docs/plugin-system.md#embedding-models).

Details: [docs/topics/embedding-models.md](../../docs/topics/embedding-models.md), 13k characters. Search it for the names you're changing (`grep -n Embeddings docs/topics/embedding-models.md`); don't read it whole.

## Don't break

- Texts are told apart by their UTF-8, never by `String`'s equality: the memory's key, and `ScriptedEmbeddingModel`'s vectors, are by bytes.
- One `Embeddings` for the registry, held through `EmbeddingEngines` (a keyed point, one contribution, so a second is a conflict).
- `keep` refuses what a record can't hold (no numbers, more than 65,536, a key past 1,024 bytes).
- Save and Remove post `Notification.Name.embeddingModelKeyDidChange`, never another service's.
- Tests never reach the network: they get a hashing `ScriptedEmbeddingModel`; never print, log or write the OpenAI API key.

## Sections

[Architecture](../../docs/topics/embedding-models.md#architecture) · [Testing](../../docs/topics/embedding-models.md#testing)
