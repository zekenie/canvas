---
paths:
  - "Sources/Keyboard/**"
  - "Sources/Selection/**"
  - "Sources/CanvasUI/**"
  - "Sources/Adornments/**"
  - "Sources/DetailPanel/**"
  - "Sources/TableOfContents/**"
  - "Sources/TextEditing/**"
  - "Sources/StickyNotes/**"
  - "Sources/Types/Rows/**"
  - "Sources/Types/Form/**"
  - "Sources/Types/IsA/**"
  - "Sources/Arrows/**"
  - "Sources/Connections/**"
  - "Sources/Mentions/**"
  - "Sources/References/**"
  - "Sources/JumpTo/**"
  - "Sources/Find/**"
  - "Sources/SlashCommands/**"
  - "Sources/ContextMenus/**"
  - "Sources/Colors/**"
  - "Sources/Boards/**"
  - "Sources/Neighbors/**"
  - "Sources/Frames/**"
  - "Sources/Constraints/**"
  - "Sources/Subboards/**"
  - "Sources/Moving/**"
  - "Sources/Publishing/**"
  - "Sources/Locking/**"
  - "Sources/Titles/**"
  - "Sources/LineRows/**"
  - "Sources/Validation/**"
  - "Sources/LanguageModels/**"
  - "Sources/Canvas/Editor/Accessibility.swift"
  - "Tests/CanvasTesting/**"
---

# Keyboard navigation

The principles every surface of the app meets: anything a click does, the keys do; Tab walks every stop in reading order and leaves a thing only after its parts; the way back is exact; and VoiceOver can name wherever the keyboard is. Then how the app meets them.

Related: [keyboard](keyboard.md) (shortcuts, chords, the menu bar), [selection](selection.md) (stepping between shapes), [editing](editing.md), [types](types.md) (a note's rows), [detail panel](detail-panel.md), [table of contents](table-of-contents.md), [testing](testing.md) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/keyboard-navigation.md](../../docs/topics/keyboard-navigation.md), 44k characters. Search it for the names you're changing (`grep -n KeyWalk docs/topics/keyboard-navigation.md`); don't read it whole.

Read [the twelve principles](../../docs/topics/keyboard-navigation.md#the-principles) before adding a face, an adornment, a button, a control, a list or a key: Reach, Shared first, Reading order (parts first), Exact way back, One level at a time, Same key (same meaning), Focus shows, No traps (no leaks), Named for VoiceOver, Nothing pointer-only, Tested by keys, Pro speed.

## Don't break

- Everything a click does something on can be reached and done with keys alone; a test reaches each face, adornment, canvas button and control with key events only (`reachCensusTests`).
- Reach comes from shared machinery (AppKit's key view loop, SwiftUI focus, Keyboard's registry, Selection's stepping); custom keys only where nothing shared can see the element, and then once (`KeyWalk`).
- One meaning a key, with named exceptions and their reason: the table is checked against `KeyMeaning` by `keyMeaningsShippedTests`.
- A change that adds a face, adornment, button, control, list or key meets all twelve principles, and says so in its tests (`keyWalkTests`).
- Walk tests (`keyWalkTests`) run with macOS's Keyboard navigation setting on and off.

## Sections

[The principles](../../docs/topics/keyboard-navigation.md#the-principles) · [What each key means](../../docs/topics/keyboard-navigation.md#what-each-key-means) · [How the app meets them](../../docs/topics/keyboard-navigation.md#how-the-app-meets-them)
