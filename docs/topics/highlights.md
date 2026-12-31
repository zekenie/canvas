# Highlights

An agent pointing something out to the person: `canvas highlight` names a shape, a row, words or an arrow on any board of the file; the view goes there,
and it is marked for a moment in one of a few styles, with a few words beside it.
It is nobody's selection, changes nothing in the file and is no undo step.

Related: [command line](command-line.md) (how a command is declared), [find](find.md) (where words are on a shape), [neighbors](neighbors.md)
(the pill at the view's edge), [selection](selection.md) (canvas buttons, Back), [drawing](drawing.md) (the board's floor, paint on a shape, the minimap),
[editor](editor.md) (the camera's way, whether the person is typing), [queries](queries.md) (an arrow by its ends), [titles](titles.md),
[accessibility](accessibility.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Highlights](../plugin-system.md#highlights), [The command line](../plugin-system.md#the-command-line).

## Architecture

- **Why**: an agent answers "where does this happen?" with a place, not a paragraph, and shows where it is working as it works.
  Selecting would do it by taking the person's selection, and drawing something by changing their board; a highlight does neither.
- **When an agent does it** is the skills' to say, not the command's: the canvas skill has it point, with the pointer, at wherever it is about to work,
  every time and unasked (the owner: "use these whenever and where ever it is working"), once for each place rather than for each shape or run,
  as every one of them can take the view there (SKILL.md, "The loop" and "Pointing something out"; the styles and options are in `reference/showing.md`).
  canvas-github, canvas-pr, canvas-digest and canvas-ingest each say where that is in their own steps, as an agent may read one of them alone.
  Looking something up for itself is a query, which moves nothing.
- **The module** (`Sources/Highlights`, platform, an agent command; `HighlightsPlugin`, id `highlights`): one command, one service and what draws it.
  It declares no point and knows no shipped kind: a card, a row, words and a line are told by what the core and Find say of a shape.
  It is the last plugin shipped, so its words, and the view left as it slides away, lie over all that the others draw,
  and Escape takes it before a pin or a formula's look ([editor](editor.md)).
- **What is pointed at** (`Highlight`, `HighlightTarget`): shapes by id, each whole, one of its rows (`.row`) or words it shows (`.words`, Find's `ShapeWords`,
  followed as the text changes), with a style, a few words, and what they lead to (`reach`, Neighbors' `ToldReach`).
  The first is whose board is shown.
  The words are said of them all, and stand by one: the marker's and the lift's by the first, the pointer's by the last, where it stays.

### The command

- **`canvas highlight [<what>]... [--style <style>] [--say <words>] [--downstream <steps>] [--upstream <steps>] [--off]`**
  (`HighlightParams`, `HighlightCommand`): a board command.
  Its help says what fresh agents, given only that, guessed at (three of them, twelve made-up situations each, 2026-12-27; every style they picked was
  the one meant): that it is for the person to see, not for the agent to find something out, which way "uses" runs, that the agent's own edits leave it
  up, and whose board is shown of several.
- **Its answer** (`HighlightAnswer`) is the board shown, what is highlighted, the style, and `view`:
  `moved` (on its way or there), `stayed` (it was in view), `label` (they are typing or dragging, so a label at the view's edge leads there)
  or `later` (it waits its turn, or their window can't be seen).
  A shape is said as a query's row says it (`id`, `kind`, `title`, `board`, `inside`, an arrow's `connection`), so it can be asked about next,
  with the `row` or the `words` of it that are meant.
  `--off` takes down what is on and says what was.
- **What the person doesn't see as asked** is in `notes`, a plain sentence each: the view stayed or it waits, and why; what is on another board than
  the first of them, and whether something marks it there or a label leads to it; that no arrow leads on;
  and how many of what is lit are on boards that can't be seen from there.
  All of it is said of the board of the first, which may not be the one shown yet.
- **How many steps** (`--downstream`, `--upstream`): a whole number, or `all`.
  `downstream` and `upstream` of the answer give the `count`, the `nearest` twelve with how many `steps` away each is and which of its `rows` the arrows are at,
  and how many are `elsewhere`; the query words `:downstream-of` and `:upstream-of` list them all, with the references on the way, which aren't counted here.
  Asked before the view moves, so it makes room for what is a step away.
  An arrow named among shapes is left out of the question, and asked about alone it is refused: what is at its end leads somewhere.
- **Names** (`HighlightNames`): written as a script writes them (`"orders".total`, `"Backend" > "API"`, `#<id>`),
  they are read as one reads them (`AutomationContext.shapes(named:)`, `row(named:of:said:)`); else as they read: a whole title first,
  since a title may hold a dot or an arrow, then an arrow (`orders -> customers`, `<-` and `<->` too, outside any quotes),
  then the longest title before a dot and what follows it (a title two shapes have is refused there too, never passed over).
  What follows a dot is a row by its name, else words the shape shows (`editor.findWords`), found as they read, whatever the case.
  Words on an arrow are the arrow.
  An arrow by its ends is asked of the query engine (`:starts-at(…):ends-at(…)`), a row an end where one is named; several between two shapes are all meant.
  Refused in a script's words with what is near: `unknown_title`, `unknown_row`, `unknown_words` (the nearest lines it shows),
  `unknown_arrow` (that one goes the other way, or the query that lists where it goes), `ambiguous_title`, `invalid_params`.
- **A style** (`HighlightStyle`, a `SchemaCases`): its name, its title and one description (`schemaDescription`),
  which `canvas help highlight` lists (`CommandArgument.choices`) and the skill repeats word for word, so an agent picks by the same words everywhere.
  How it is drawn is a `HighlightLook`, a folder of its own; adding one is a case, its description and its look.

### When it shows

- **The state** (`HighlightState`, the editor's service, `editor.highlights`): `show` puts one up and says what the person sees of it (`Outcome`),
  `dismiss` takes down what is on and what waits, `current` is what is on.
  Each that shows, or is on its way out, is a `ShownHighlight`: when it began, when the view comes to rest at it (`arrives`), when it began to go (`leaves`).
- **One at a time, each seen**: asked for in a row, each is seen for 1.5 seconds (`HighlightsStyle.seen`)
  with the view at rest and all of it there (`HighlightLook.reads`: a pointer goes round first) before the next takes over (`takeTurns`),
  so a run of commands leads the person through them.
  One that waited more than ten seconds as another is asked for is passed over (`stale`): what they see is what is pointed at now.
- **It goes** with their next press on the board (`boardWasPressed`), their next edit (`documentDidSettle`, a commit that isn't `byAgent`),
  Escape (`cancelWasPressed`), the next highlight, or after a minute on screen (`HighlightsStyle.stays`, counted only while the window can be seen);
  what waits its turn goes with it.
  Scrolling, zooming, selecting by keys, another board shown and an agent's own commits keep it,
  and so does what the app writes by itself (`ChangeSet.byItself`: a model's answer to what they did seconds before).
  What was under way as it came (a drag, a text being typed: `underWay`) is no answer to it: that commit leaves it on.
  Escape is left to a press, a session or a text being edited first.
  One whose shapes are all deleted goes; one of several that is deleted drops out.
- **Their hands** (`isBusy`: `editor.isTyping`, a session, or a press held): the view never moves under them.
  In view, it is marked where it is; out of it, a label leads there.
  One they come upon by hand instead plays from then, and what it leads to is lit (`comeUpon`): the thing itself, not what stands for it.
- **A window nobody can see** (`editor.isOnScreen` false): it plays when they look (`onScreenDidChange`), and so do those that wait their turn.
  A shape's full page over the board is the same: what is pointed out plays once they are back on it, the page left as it is.
  The app never comes to the front by itself.
- **Redraws**: everything drawn is a function of the time (`HighlightClock`: `since` the view came to rest, below zero on the way,
  and `left` since it began to go), so `tick` asks for a frame every 16 ms while something moves (`HighlightLook.settles`) and for none once it is still;
  tests step the scheduler.
  VoiceOver hears it as it begins (`HighlightWords.said`: "Highlighted total in orders: where the money is added up").

### The view

- **Where it lands** (`ViewLanding`, pure): it moves only when it has to: a thing whole in the clear view with 48 points round it and room for its title,
  at 50% or nearer, is in view.
  Going, it keeps the person's zoom from 70% up, else goes to 100%, or less where the thing (all of them, with what is a step from them) needs it to fit;
  several that don't fit at 50% are the first and those after it that do.
  A later one of a run goes the least way that has it in the middle half.
  Clear of the inspector and the minimap (`editor.clearView`).
- **How it gets there** (`ViewWay`, pure, played by `editor.animateCamera(to:duration:along:)`): up to 1.5 views it slides, 250 ms and 250 more a view.
  Further, a slide would be a smear, so the view left (`editor.pictureOfView()`, a picture of it) and the view ahead are laid side by side,
  the way the new one lies, and it slides from one to the other across a soft seam (`ViewSeam`): what lies between is folded away,
  by a whole number of the canvas's dots (`CanvasEditor.dotSpacing`).
  The picture moves by whole pixels and only its soft edges go through a mask, as one of the whole view drawn otherwise takes longer than a frame has.
  With less motion asked for the view is there at once and the one left fades over it (200 ms).
  They take the view on its way and it stops there: the highlight plays where it is.
- **Another board**: that of the first is shown (`editor.showBoard`), at the thing at once.
- **What stands for one that isn't on the board shown** (`HighlightStandIns`): a reference to it, else the card that holds it, marked as it would be.
  A reference comes first: it is the thing by its own name, with its arrows, where the card is a place to look.
  A row is marked by a reference to that row, or a mirror that shows it, then by one to its shape, never by one to another row.
  Of several, the one near what else is pointed at, else near where a label brings them (`arrive(at:)`) or where they look, else the nearest;
  chosen once for a board, however the view moves, as a mark that went from one to the next would point at two things.
- **Back** returns to where a run of highlights began, in one step (`editor.navigationStart`); once the person has moved the view, the next is a run of its own.
- **The label at the edge** (`HighlightLabels.swift`; `labels`, at most four, `EdgePill` and `EdgeLayout` of Neighbors): one for each thing out of the view,
  named (`HighlightWords.name`: a row with its shape, an arrow by its own words, else by its ends), with an arrow that points the way.
  One on another board that nothing here stands for has one with its board's name and no arrow ("Ledger · Finance", "Ledger + 2 · Finance" for three there),
  and so has one they were never brought to, whatever stands for it here.
  It is a canvas button (`HighlightButton`), and Go › Go to Highlight (⇧H, `goToHighlight`) does what a click on it does, round each in turn.
  A press on one is no answer to the highlight.
  Drawn again on the way back to it, one that was seen is as it was; one that wasn't plays as the view arrives.

### What it leads to

- **It is Neighbors' told light** ([neighbors](neighbors.md#the-told-light)), asked for by the command and lit as the mark is nearly whole
  (`HighlightLook.lights`), once they have been brought to the thing; it goes with the highlight.
  Nothing is dimmed for it: the mark says what is meant, and the lights what goes with it.
  The arrows between two things pointed at aren't lit, nor is what stands for one, which has its mark.
- **The view** makes room for what is one step away where that fits (`landing`), with the card that holds one that is on another board.
- **On other boards** (`ShownHighlight.elsewhere`, from the light as it lands): each board that holds some of it that can't be seen from here
  has a label of its own, after those of the things pointed at: the nearest one there and how many more, with a dot in each light's color
  (`EdgeLabel.board`).
  One a card or a reference here is lit for has none.
  ⇧H goes round the things and then the boards, in one order from every board (`ShownHighlight.rank`), from the one after where it last went.
- **The labels to other boards** stand side by side along the bottom (`EdgeLayout.row`), read from the left as the key goes round them:
  the first is where it goes next.
  There are as many as there is room for, and the key reaches the rest.
- **Going to one** shows that board at the nearest things there, with the reference by the nearest of them for the thing pointed at, marked,
  and what is lit there lit; Back comes away.

### The drawing

- **A scene** (`HighlightScene`): one highlight at one moment, each target's `HighlightPlace` (the shape drawn there, its form: a card, a row, words or a line,
  and its rect), made once a frame and shared by the four places a look draws in: the board's floor (`drawOnFloor`, `OverlaySpace.floor`),
  a shape in its own place (`paint`, `ShapePaint`), over the board (`drawOver`: its words) and the minimap (`draw(_:in: MinimapContext)`).
  `HighlightState` keeps the last one between two frames, so a scene holds its editor `unowned` ([editor](editor.md)).
- **What a look says of its time**: `settles`, when all it does is done and no frame is asked for; `reads`, when all of it is there to be read; `lights`,
  when what it leads to is lit; `leaves`, how long it takes to go.
  All count from when the view comes to rest.
- **One taking over from another** (`follow`): asked before the view sets off to the new one, so a look takes the old one up from where the person sees it.
  What it takes over the old one draws no more.
- **What of a card is meant** (`HighlightPlace.bands`): its row, or words on its face, a rect a line.
  Words of the name it has over it (`isName`, by `editor.titleRect(of:)`) are all of it to a style that raises it:
  a patch of light behind a pill was a mistake to look at.
  The marker goes over them, as over any words.
- **The words** (`WordsPill`, `WordsPlace`): a dark pill, one to four lines, beside the first thing: `sayBeside` tries places the look lists,
  `sayAlong` places along a line, each weighed by what it would cover (`Surroundings`: cards, their names, labels, lines, the minimap),
  and a place chosen is kept while the zoom is within a quarter of it.
  With nowhere free they go where they cover least, a name or an arrow's label counting for three times a card's paper: words sent always show.
  Names are where Titles draws them at that zoom, plates far out too (`editor.titleRect(of:)`, [titles](titles.md)).

### The marker

- **What it draws** (`Marker/`): one highlighter pen, flat, held at one angle, so a line is thicker one way than the other (`PenTip`, `PenLine`, `Pen.swift`).
  A card gets a loop round it and its name (`PenWays.swift`), closed over its own start, a row a swipe across the card and past its sides, words a swipe a line,
  an arrow a stroke along its line and round its heads.
- **Where the ink lies**: on the board, under every card, name, label and line, so it crosses nobody's words: on the floor of what holds the shape,
  and on each region it lies across without being in it (`crossed`), clipped to that region.
  Over a card's own words it is multiplied (`printOver`), so black stays black; dark paper (`editor.paper(of:in:)`) is turned round first.
  An arrow's line is drawn black over its ink (`blacken`), and words in its line keep the canvas round them.
  What is in a loop goes 20 levels lighter, or 7 where it is colored; a region's contents don't.
- **When**: it starts 90 ms before the view stops and is drawn in 280 to 420 ms; several go one after the other, all within half a second.
  It goes in 260 ms, a loop drying to a thread.
- Its numbers are `MarkerStyle`, the lengths in view points: the pen is as wide at any zoom.

### The lift

- **What comes up** (`Lift/`, `Lifting`): the thing itself, raised by the core over all that lies on the board (`HighlightRaising`, a `ShapeRaising`:
  [drawing](drawing.md)), with its title, its marks and a selection's handles.
  A card whose text is being edited stays on the board.
- **One number moves everything**: how high it is (`Lifted.height`, `LiftStyle.rise`): 0 on the board, 1 held, 1.74 at the top of its one jump, 200 ms on,
  and still at 720.
  How big it is, how far its shadows fall and how soft they are, and the light on its face follow from it, so they can't come apart.
  It grows by 8 view points at each end of its longer side, never by a share of it, so a skeleton and a frame come up as far as each other;
  a card with arrows by 12.5 world units at the least, as a head half under its edge looks like a mistake and one wholly under like depth.
- **Its face** (`paint`): light added to its own colors, 20 levels, or 7 where its paper is colored, which more would turn another color.
  Of a row or words only those are lit, as one shape however many bands and never past the card's edge, and the rest goes half way to its paper.
  The whole card comes up all the same: a row that came out by itself looked like one being dragged to another place.
  Of a region only the paper comes up, straight toward the person, and what lies on it stays where it is.
- **An arrow** (`LiftedLine`): its line over everything, wider, black, or white on a dark canvas, its heads up to twice as big about their tips,
  1.4 times where both ends have one, or a table's would reach the next row; the bars of a "one" are kept apart (`LineMark`),
  and its label's pill grows as a card does.
- **Its shadows** (`SoftShadow`): three, wide, cast and close, each drawn from a small blurred picture kept while it is the same.
  Core Graphics' own ignores the drawing's transform and takes longer the softer it is, and these are up to 190 points soft.
  What they cost is the laying down, so how strong one is is in its picture, and it is clipped to the pixels it covers whole ([benchmarks](benchmarks.md)).
- **From one to the next** (`keepUp`): a card that is up and is asked for again stays up and nods,
  and the light goes from one of its rows to the other in 240 ms.
- **Its words** stand under it, on the board; with no room there, over its name, or beside that (`sayUnder`).
- Several come up 70 ms after one another, down each column and then the next.
  With less motion asked for it fades in where it will stay.
- Its numbers are `LiftStyle`.

### The pointer

- **What it does** (`Pointer/`): the agent's own pointer, a yellow dart (`PointerDart`), flies in from behind the view as that goes and overtakes it,
  so it is there as the view comes to rest.
  It touches the thing 15 ms later, and that comes up under it as with the lift (`RaisingLook`: the same `Lifting`), which moves it back to where it stays;
  its words come out of it then, in a pill behind it.
  Yellow is the one color no mark of the app has, and a pointer in color is somebody else's, as in any shared document.
- **Where it stands** (`PointerFooting`, `PointerStand`): 7 points off the raised card's edge, where with its tip on the edge it looked like a hand carrying the
  card, and 4 more from one with an outline of its own (selected, or pinned).
  A card is pointed at from below, at its right corner first, then along that edge, then from the left, from above and from the sides;
  a row from the card's side, level with it; an arrow by its label, else its middle, never near an end, where it would point at the card.
  Of all those places it takes the least dear, by what it and its words would cover: names, labels, cards, the minimap, arrows' lines.
  It is asked once, of what stands round the thing alone, for where the view will come to rest,
  and keeps to a point of the card from then on as they pan and zoom.
- **Its words** (`PointerWords`): on the fewest lines that hold them, or one more where a line is long and that has room, four at the most.
  With no room by the pointer they stand by the card on their own, as the lift's do.
- **Several** (`PointerTrip`): it touches them in the order they were named, 200 to 320 ms apart, and stays at the last, with the words.
  What is out of sight it doesn't go to.
  Of more than eight it touches the last alone, and the rest come up after that, the nearest first.
  The trip is worked out once, as when it sets off, where it stops and when each thing comes up; where the pointer is at a moment (`moment`)
  follows from that and from the view as it is then.
- **One after another**: the next one's pointer is this one (`passOn`): it goes on from where it stands, and what is left of the old one is its words, closing.
- **Out of the view** it is at the view's edge itself, turned toward the thing, the name in a pill behind it (`PointerEdge`);
  for a thing on another board it is the app's own pill, in its yellow.
  As it comes it takes the nearest free place along that edge, and keeps that far along from then on (`PointerEdge.along`, round the corners: `EdgeRound`),
  moving only for another label: one that looked for the best place each frame hopped between two of them as the view panned.
  Far out, where nothing under it can be read, it doesn't look.
  Scrolled away from while another of them can be seen, it goes to that one (`holds`).
- It leaves in 280 ms: its words in, then back the way it came.
  With less motion asked for it fades in where it stands, its words out.
- Its numbers are `PointerStyle`.

## Testing

- HighlightsTests (`Support.swift`: leaves, a white card with words in a grid, wires, an arrow drawn as a line, rosters, corrals, pockets
  and proxies, which stand for a shape or a row as a reference does; each is named by its caption, and two lights follow the wires):
  `showingTests` (each outcome, what takes one down and what doesn't, turns, a hidden window, Back, another board, less motion, no frames once still,
  a window closed while one shows),
  `wayTests` (read off a picture halfway there: the view left going out softly by one side, the one ahead coming in by the other,
  canvas and no hole between them; and with less motion the one left fading where it is),
  `labelTests` (the label's name, side and room, ⇧H round them, a press on it),
  `leadTests` (what it leads to, lit when and for how long; on a town of four boards the labels of the others, where each goes and the round of them;
  what stands for a thing that isn't there, a row's too),
  `commandTests` (every way to write a name, each refusal and its hint, the answers, the help holding each style's description),
  `markerTests` (read off a picture: where the ink is and that nothing it lies by is under it),
  `liftTests` (how far a card's paper reaches past where it lies, frame by frame, its rows, an arrow and its bars)
  and `pointerTests` (where the yellow is, frame by frame: never two of it, no jump, what comes up and in which order, clear of what stands by the card,
  the view's edge).
- CompositionTests' `HighlightsShippedTests` points at every shape of a board of every shipped kind, each row and the words it shows, in every style,
  and holds the picture to what it was once it has gone: a part is as it is with the whole card up, and the rest of the card isn't.
  It holds each style's words off the other cards and names of a tight column, close and far out; and ⇧H with real keys, a letter in a note.
- SkillTests hold each of the skills to pointing at where it works, with options and styles the command has,
  and two stories of `scripts/github-boards` mark whether an agent did ([GitHub](github.md)).
- What it looks like: `galleryHighlightStates` (`GalleryHighlights.swift`, `Highlight-*`), films of a style and stills on a made-up shop,
  and `galleryHighlightLeadStates` (`GalleryHighlightLeads.swift`, `Highlight-leads-*`), what leads to a table on one board and on six.
