---
paths:
  - "build.sh"
  - "test.sh"
  - "mise.toml"
  - "scripts/lint.py"
  - "Package.swift"
  - "Shipped/**"
  - "Sources/Canvas/Plugins/ShippedList.swift"
  - "Sources/Canvas/Plugins/ShippedText.swift"
  - "Tests/ShippedTesting/**"
  - "Icon/**"
---

# Building, the module graph and the audit

Commands as tasks (`mise.toml`); how `build.sh` builds and runs, and which app a build is to macOS; what `Package.swift` declares, the layers and roles and what each may import; what ships; a large module's parts; and what the audit refuses.

Related: [benchmarks](benchmarks.md), [testing](testing.md), [plugins and kinds](plugins-and-kinds.md), [host slots](host-slots.md), [Quick Look](quick-look.md), [types](types.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [The module graph](../../docs/plugin-system.md#the-module-graph), [Roles](../../docs/plugin-system.md#roles), [Horizontal and vertical](../../docs/plugin-system.md#horizontal-and-vertical).

Details: [docs/topics/build.md](../../docs/topics/build.md), 59k characters. Search it for the names you're changing (`grep -n build.sh docs/topics/build.md`); don't read it whole.

## Don't break

- `Package.swift` is read as text by `build.sh` (`PARTED`, `PARTS`, `PART_USES`); SwiftPM makes nothing of it.
- Every `build.sh` mode audits first; `./build.sh audit` does only that.
- Every build and test run lints before it (`scripts/lint.py`, a second): a rule a pattern can hold goes there, an exception in its `allowed` with why.
- A platform line says its module's role (`// layer: platform trait`), and the audit refuses an edge the roles forbid (an engine's or a surface's to a trait, any but a product's to an action).
- Each product declares a `ShapeKind`, and nothing imports one (a test and `+ shipped` aside), so no product knows another.
- A checkout's build is the app `com.example.InfiniteCanvas`, which owns board files (`LSHandlerRank` `Owner`); a worktree's is a copy, an app of its own.
- Sign the app as its identifier: by the linker's hash each build is another app, and macOS empties its Open Recent.
- Every source of a module compiles each time, in debug too: the Swift driver's records (`-incremental`) leave things out, and linked stale objects.
- What the product says in a file is in `Shipped/*.txt`, not in a module.

## Sections

[Building](../../docs/topics/build.md#building) · [The module graph and the audit](../../docs/topics/build.md#the-module-graph-and-the-audit) · [The lint](../../docs/topics/build.md#the-lint) · [What ships](../../docs/topics/build.md#what-ships) · [The parts of a module](../../docs/topics/build.md#the-parts-of-a-module) · [Layers](../../docs/topics/build.md#layers)
