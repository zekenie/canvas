---
paths:
  - "Sources/Palette/**"
  - "Tests/PaletteTests/**"
---

# Palette

Palette, the core's color math: a color as sRGB (`RGB`) and as lightness, chroma and hue (`OKLCH`), the seven roles one color is drawn in on the light canvas and the dark (`Swatch`, each a `Tone`), contrast, and the one test for a dark appearance and the one maker of a color that follows it.

Related: [build](build.md), [drawing](drawing.md), [neighbors](neighbors.md), [types](types.md), [adornments](adornments.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Palette](../../docs/plugin-system.md#palette).

Details: [docs/topics/palette.md](../../docs/topics/palette.md), 7k characters. Search it for the names you're changing (`grep -n Palette docs/topics/palette.md`); don't read it whole.

## Don't break

- No public type may be named `Palette` (the audit).
- A color out of gamut (`OKLCH` to sRGB) has its chroma halved toward the gray (32 times), never the components clipped, which would turn the hue; a lightness outside 0 to 1 is black or white.
- `onSolid` (text on a solid) is white, or black where white is under `textContrast` (4.5): one of the two always reads.
- Paper stays paper in the dark, and the inks drawn on a note must read on every one (`paperInk`).

## Sections

[Architecture](../../docs/topics/palette.md#architecture) · [Testing](../../docs/topics/palette.md#testing)
