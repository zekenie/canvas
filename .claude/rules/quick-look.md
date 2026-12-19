---
paths:
  - "Sources/CanvasQuickLook/**"
  - "Sources/Canvas/Rendering/BoardPicture.swift"
  - "Tests/CanvasTests/BoardPictureTests.swift"
  - "Tests/CompositionTests/PicturesShippedTests.swift"
---

# Quick Look

A board file's Quick Look preview (space in the Finder) and its thumbnail (its icon): `BoardPicture`, the app's Quick Look extension, how it's built, signed and registered, and how to check it.

Related: [drawing](drawing.md), [boards on disk](boards-on-disk.md), [build](build.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Boards on disk](../../docs/plugin-system.md#boards-on-disk).

Details: [docs/topics/quick-look.md](../../docs/topics/quick-look.md), 13k characters. Search it for the names you're changing (`grep -n BoardPicture docs/topics/quick-look.md`); don't read it whole.

## Don't break

- The entry point is only in `build.sh`'s link (the one-line manifest can't carry a linker flag), so SwiftPM can't link the extension.
- `qlmanage -r` resets quicklookd, not the agent.
- `qlmanage -p` can't host a data-based preview extension on this macOS, so a preview needs a host: a `QLPreviewView` in a window placed off every screen, or the Finder.
- `BoardPicture` is the core's, which `canvas capture` draws with too.

## Sections

[Architecture](../../docs/topics/quick-look.md#architecture) · [Building, signing and registering](../../docs/topics/quick-look.md#building-signing-and-registering) · [Testing](../../docs/topics/quick-look.md#testing)
