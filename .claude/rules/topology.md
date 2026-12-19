---
paths:
  - "Sources/Topology/**"
  - "Tests/TopologyTests/**"
  - "Tests/CompositionTests/TopologyShippedTests.swift"
---

# Topology

Topology: the typed graph of edges derived from records, edge types (a child may be declared under another plugin's: a channel's under `arrow`) and sources, stand-ins and the views of edges through them, answers provided for stand-ins, the one delivery of every change to the edges and settling, containment as one tree, board order (the order Find and the issue walk go by, its keys, and `ChangeSet.mayHaveChangedBoardOrder`, whether a commit may have moved a key), and snapshots for other threads.

Related: [connections](connections.md), [mentions](mentions.md), [find](find.md), [jump to](jump-to.md), [publishing](publishing.md), [queries](queries.md), [containers](containers.md), [boards in a file](boards-in-a-file.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Topology](../../docs/plugin-system.md#topology).

Details: [docs/topics/topology.md](../../docs/topics/topology.md), 40k characters. Search it for the names you're changing (`grep -n sink.emit docs/topics/topology.md`); don't read it whole.

## Don't break

- Queries filter by `EdgeTypeFilter`: `.all`, `.within(t)` (t and every type under it), `.only(t)`; queries and lights that say `arrow` take its children in, `only arrow` leaves them out.
- `EdgeTypes.check` refuses only a parent no installed plugin declares and a loop.
- Every plugin list with Ports or Mentions needs Topology (and one with Queries, whose every query is `no_topology` without it).
- A source says edges with `sink.emit(type, from:to:fromPart:toPart:)`; a copy forwarded through a stand-in keeps them.
- `touched` and revisions note every end and literal end: an extra bump, never a missed one.
- `canvas query` reads Topology through a snapshot, and `canvas draw` matches an edge by its ends, not its type.

## Sections

[Architecture](../../docs/topics/topology.md#architecture) · [Testing](../../docs/topics/topology.md#testing)
