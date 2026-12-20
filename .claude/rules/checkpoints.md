---
paths:
  - "Sources/Checkpoints/**"
  - "Tests/CheckpointsTests/**"
---

# Checkpoints

An agent going back to where a turn of its began: `canvas checkpoint` keeps the file as it is, `canvas checkpoints` lists what's kept, and `canvas rewind` puts the whole file back as one undo step (Rewind), unless that would take back what the person changed since.

Related: [command line](command-line.md), [undo](undo.md) (`FileState`, `restore`, whether a step is an agent's) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The command line](../../docs/plugin-system.md#the-command-line), [Undo](../../docs/plugin-system.md#undo).

Details: [docs/topics/checkpoints.md](../../docs/topics/checkpoints.md). Search it for the names you're changing (`grep -n theirs docs/topics/checkpoints.md`); don't read it whole.

## Don't break

- Checkpoints are kept while the file is open, in memory, the newest 50: never in the file.
- Every commit an agent didn't make (`ChangeSet.byAgent` false) is the person's: a service that writes in an agent's wake marks its commit `byAgent`, or a rewind reads it as the person's and is refused.
- A rewind refuses (`changed_since`) and changes nothing when it would take back a shape the person changed since that the checkpoint has, one they brought in, or a file value they set; `--force` takes them back. A shape an agent made goes, whatever the person did to it.
- A rewind is one commit and one step, an agent's (`editor.restore`), which `canvas undo` and ⌘Z take back; every checkpoint stays.
- A change to the commands or their messages changes the canvas skill's paragraph on going back (SKILL.md, after the result's rows).

## Sections

[Architecture](../../docs/topics/checkpoints.md#architecture) · [Testing](../../docs/topics/checkpoints.md#testing)
