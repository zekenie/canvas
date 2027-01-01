# Inboxes

The `inbox` kind: a place things are put down in before anybody knows where they go, one column, the newest on top; its look and its opt-ins.

Related: [containers](containers.md) (the line it keeps), [frames](frames.md), [titles](titles.md), [adornments](adornments.md),
[constraints](constraints.md), [command line](command-line.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Containers that keep a line](../plugin-system.md#containers-that-keep-a-line).

## Architecture

- Inboxes (product, a vertical): the `inbox` kind, `Inbox` (props: only `frame`, required), a container whose contents stand in one column
  (`InboxDefinition: ShapeContaining`, `contentLine` its `Inbox.column`).
  Any shape with a box goes in, whatever its size; an arrow follows its ends, as in a frame.
  Each keeps its size there but a sticky note nobody made another size, which is as wide as the column and as tall as its words however it comes in
  (the core's `FitsLines`, StickyNotes' answer, [editing](editing.md)), so a column of them is a list to read down.
  What stands where, what's let go on it, ↑ and ↓, ⌘↩ and ⇧↩ in it, and its size are the core's and Selection's, for any container
  that keeps a line ([containers](containers.md)): the module says how far apart its things stand, and draws it.
  A new thing lands on top, since what `setContainer` puts in a container is in front of what's there, and the front-most is the first of a line.
- Its column (`Inbox.column`, world units): 260 wide at the least, what a note in it is wide (`FitsLines`, StickyNotes'), 16 between two,
  28 over the first (the tab's half and air), 20 in from the sides, 16 under the last, then the lip (34, its `contentInsets.bottom`).
  So with nothing in it it's 300 × 110 (`Inbox.emptySize`), which is what the tool places and what it's never under.
  A shape with a title's pill has the pill's height more over it (`registrar.roomOver`, Adornments').
- Its look (`InboxStyle`, `InboxLip`): a well a step below the canvas, where a frame is a step above it (0.07 dark, 0.925 light), open on top,
  its sides the frame's hairline (a view point) down to a lip along its foot (0.26 dark, 0.82 light), whose top edge dips in a notch 150 wide and 17 deep,
  the front of an inbox's tray; the notch is no wider than half of one too narrow for it.
  No line is drawn across its top. Its outline (selected, hovered, hinted) is the whole of it, square on top.
  With a color, its sides are the color's `solid`, over 6% of it in the well and 38% in the lip.
  While it would take what's dragged (`RenderContext.isTaking`) the accent is there instead, 16% and 60%, inside the core's outline.
  Zoomed out it's two fills, the well and the lip with no notch. Its title is a tab on its top edge in the well's color.
- Pressed anywhere, since its room is only what's round its things: a press on its padding selects or drags it, and a double-click there puts a note
  in the column at that height, on the press (Selection's double-click on a shape that neither opens nor edits, put where a point in a line says).
- It opts into what a frame does, but resizing, ports and Create Frame's kind of command: Titles, Colors, Mentions, the table of contents,
  the detail panel's header, Transform (offering the container channel, so into a subboard), Types (values in the panel, no words), and Constraints.
- The Inbox tool is I (`tray`).
- At the command line: `inbox "Unsorted"`, then `in "Unsorted"`, as any container ([command line](command-line.md), Draw's lines).
  A shape leaves by its id, `#… in "Sprint"`, as from any container: its title there would make a second one.
  The canvas skill has an agent that reads a lot at once put each thing in an inbox as it meets it, and sort when it has seen enough
  (`.claude/skills/canvas/SKILL.md`, `reference/language.md#inboxes`).
  Move To, Move Near and dragging a row of the table of contents put a shape in it too, whatever its size ([moving](moving.md)).

Tests: InboxesTests hold the module (its size, its look in both appearances, what it opts into); CompositionTests' `InboxShippedTests` hold it with
notes, frames and the rest: the keys, the double-click, dropping, a sticky's size by every way in,
reordering, titles' pills, constraints, saving, `canvas draw`, Move To and Create Frame.
`GalleryInboxes.swift` draws it from its first minute on ([testing](testing.md), the gallery).
