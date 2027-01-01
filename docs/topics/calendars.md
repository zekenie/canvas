# The Calendar kit

The Calendar kit (`Sources/Calendars`, product): a board file for a day, a week or a sprint, with the meetings of the person's own calendar on it;
and days an agent draws on any board, which are a plan and nobody's calendar.
What such a file is and how one is started, what it keeps of a meeting, how the Mac's calendar is read and by whom, how a file follows it and when it stops,
where everything is on a day, the cards and the hours, how a block is put on a calendar, and how all of it is tried without anybody's calendar.

Related: [kits](kits.md), [host slots](host-slots.md) (files a plugin starts), [scheduling](scheduling.md) (time slots),
[locking](locking.md) (shapes held only themselves), [undo](undo.md) (what comes from outside the file), [boards](boards.md), [titles](titles.md),
[GitHub](github.md) ([every topic](../../CLAUDE.md#map)).

## Architecture

- **What it's for**: a day's meetings are where a day's work is planned, and each is a place to write.
  So a file is made for some days and only those, its meetings are where the calendar has them, and everything else on it is the person's.
  A block of time, or a pull request given an hour, is the file's alone and blocks no time on the calendar,
  until the person puts it there by hand ([Put on Calendar](#a-block-on-a-calendar)); nothing else is ever written to a calendar.
- **One file, some days** (the owner's choice, over one endless calendar): a day, a week or a sprint is a file,
  and nothing goes from one to the next by itself.
  Two files of one day have two boards of each of its meetings.
- **Days on any board** (the owner, of a trip an agent had drawn as frames: "might benefit from calendar tools"): `canvas draw` makes a day by its
  date, in a town's frame or anywhere, with its own hours ([below](#days-drawn-on-any-board)).
  It reads no calendar and is on none.
- **The module** is one product, in parts (`Package.swift`'s table): `Model` (days, the kinds' props, what an event is, where a day has things,
  what a reading changes: all of it values), `Source` (reading a calendar and writing one event to it), `Board` (the app's hub and an editor's reading of it),
  `Cards` (the three kinds, and Put on Calendar),
  `Hours` (a day's lines, the time now, Today, the notice) and `Files` (File ▸ New from Calendar, the sprint's form, the Settings pane).
- **Two plugins** (`CalendarPlugins.swift`).
  `CalendarCardsPlugin` holds the kinds, the hours, Today and the rule that keeps the cards, and joins the kit (`CalendarKit`, `calendar`),
  which every file made by File ▸ New from Calendar has on.
  `CalendarPlugin` is in no kit: the hub, each editor's `CalendarBoard`, what a board's hours are, the new files and the Settings pane.
  A file of some days goes on following the calendar with the kit off: its cards are the calendar's still, and nobody else could put them right.
- `CalendarPlugin` is an `OutwardPlugin`: made from nothing it reads the Mac's calendar and opens pages,
  so a test hands it a hub (`ShippedPlugins(calendar:)`: an empty `PretendCalendar` unless it passes one).
  Making the plugin touches nothing: the store is made when a file first asks.

### What a file keeps

- **`CalendarSpan`** (the file's value `calendar-span`): its first day, how many, when the calendar was last heard for it (`heard`),
  and the time zone the Mac was in then (`zone`).
  A file without one is of no days, and all of the kit passes it by.
- **A day is a `CivilDay`**, a date with no time zone (`2026-12-28`), and a meeting's time a day and a `Slot` of minutes, or none for all day (`MeetingTime`).
  An event is cut into the days it's on, in the Mac's time zone (`EventPiece.pieces(of:in:)`),
  so a Mac that travels sees its meetings at the hours of where it is.
  The next reading writes the new times once, each card with the time zone they are in (`MeetingCard.zone`).
  A card's `when` and `was` are carried from its zone to this one before anything is compared, so travel alone never says a meeting moved.
  Whether it did is asked of its piece as cut in the old zone, where one cut off at midnight is as it was.
  The zone is each card's own, not the file's, as a card that is locked keeps the times it had while the others go on.
  One that is all day, and was when it last moved, or is in no time zone (`CalendarEvent.isFloating`), has none: it is the same wherever the Mac is.
- **`DayCard`** (`calendar-day`), a day of a file of more than one, owning the day's board; or one drawn on any board.
  A file of one day has its hours on the root and no such card.
- **`MeetingCard`** (`meeting`), on its day's board: title, time, calendar and its color, which event it is, where it was before it moved (`was`),
  and that it's off the calendar (`off`: cancelled, or moved to a day the file hasn't).
- **`MeetingDetails`** (`meeting-details`), on a meeting's board: what the calendar says of it, a shape of a fixed size so that nothing is put under it.
- **Who is in a meeting, where it is, its notes and its link are never written**: they are the invitation's, shown live (`CalendarBoard.event(of:)`),
  and gone where the calendar can't be read.
  The file has a title, a time and a calendar's name.
- **Ids are worked out** (`CalendarID`): a day's from its date, a meeting's and its details' from the event it was made of (`made`),
  so two readings make one card.
  They decide what the calendar keeps, too (`CalendarID.keeps`): a card with such an id, unless it's a meeting that's off.
  A copy somebody pasted has an id of its own, so it's an ordinary card they can move and delete, and so has a day an agent drew.

### Reading the calendar

- **`CalendarSource`** is what reads one: whether it may, asking the person, a reading of some time, and a stream that says it changed;
  and what writes an event for a block (`write(_:)`, [below](#a-block-on-a-calendar)).
  `EventKitCalendar` is the Mac's, an actor on a queue of its own; no EventKit object leaves a call.
  What is decided about an event is in `EventFacts`, plain values with tests: which is which of a series, who said no, cancelled ones, people, colors,
  the link.
  A declined or a cancelled event isn't one.
  Who declined is the calendar's own person (`isCurrentUser`), as Calendar has it: in a calendar that somebody shares, EventKit says that's them.
  So nobody is ever called "You": everybody is there by name, the reader too.
- **Notes are what somebody wrote** (`EventNotes`): the block Google Calendar keeps in them for a Meet call, between two rules of `-::~:~::~…::-`,
  is left out once the link has been read from it.
  A rule whose other is cut off goes alone, so nothing anybody wrote goes with it.
- **Only a web page is ever a link** (`EventLink`): anybody can send an invitation, and what it links to is opened.
  It is the event's own page, else the first link in its place or notes to where a call is joined, by host and path.
- **`CANVAS_CALENDAR=/path/to/calendar.json`** has the app read a pretend calendar (`CalendarFile`), again when the file changes,
  its days counted from a date, `today` or `monday`.
  A block put on it is one event more in that file.
  The Mac's is then never touched, nor the person's choice of calendars.
- **`CalendarHub`** is the app's one: it asks for access once, when a file that follows the calendar is first in front of somebody;
  it reads the days of every open file together, and again when the calendar changes, the Mac wakes, a day begins, or the clock or the time zone changes.
  It never polls, and reads nothing with no file open.
  Two files never read twice for one change.
- **A reading known to be old is never gone by** (`has(_:)`): once the calendar has changed, or the Mac has woken or travelled,
  with a file open or not, until a reading begun since has landed.
  A file opened meanwhile is brought when that one does, so a record is never made of old news.
- **Calendars left out** (Settings ▸ Calendar) are the app's, by calendar, in its preferences.
  Those the person only subscribes to (holidays, birthdays) are out until they are ticked.
  The pane reads the list as it appears (`readCalendars`), with no file open too, and asks nobody.

### Following it

- **`CalendarBoard`** (`editor.calendar`), a service of each editor, brings a file's meetings to each reading (`MeetingPlan.changes`, which is all values:
  one reading twice changes nothing the second time), in one commit from outside the file (`editor.fromOutside`): no undo step, nothing to redo lost,
  and no board brought back.
  What comes in the middle of a drag, a key or a command waits for it.
- **The file is saved for it** (`worthSaving`), where it's on disk: the calendar may not say it later, or to another Mac.
  A reading that changes nothing writes nothing.
- **A card nothing can write is left as it is**: locked, or in or on something that is, which is to say its own board can't change to an outside commit
  (`editor.isReadOnly(board:)` of the board it owns).
  It is still its meeting's card, so no second one is made, and a commit that frees it brings it up to date.
  A round that wrote nothing asks for no other unless what is wanted of the calendar changed, so a refused write never comes round again.
- **It follows from when somebody first sees it until its last day is over**: the first reading after that is the last (`CalendarSpan.isFollowing(in:)`),
  and from then the file is a record.
  That is asked where the Mac was then (`zone`): a record opened further west, where its last day isn't over yet, is a record still.
  One closed before then catches up once, when it's next opened.
- **A meeting that moves** takes its board along, to another day's board where the file has that day, with whoever is on it (`boardPath` follows).
  Its card says when it was (`was`) until it's over.
- **One that is cancelled, or moves to a day the file hasn't**, goes where nothing of anybody's is on it, and stays where something is, marked,
  and then the person's own to move or delete.
  What counts: a shape on its board but the details, an arrow or a mention that names it,
  a step an undo or a redo would bring back (`undoHistory.needsBoard(of:)`), and somebody being on its board, until they leave.
- **A day of an event over several** stays that day's card for as long as the event has the day, however many days come to be before it.
  Only the cards and days left over are paired by key, so an event that moves altogether takes its cards with it.
  The cards the calendar has are paired, both ways, before any of those off it, which may have the same key once an event shrank.
- **An event is known by its name on its server**, with which one of a series it is (`EventKey`); where that name has changed, by its title,
  calendar and time.
  EventKit adds `/RID=` and a number to the name of one of a series that was changed by itself, which is taken off.
  What Exchange does to such a name isn't handled, and the title and time are all there is to go by.
  One on two of the person's calendars is one card.
- A meeting of a calendar the person leaves out (Settings ▸ Calendar) goes if nothing is on it, and stays as it was if something is.
  One of a calendar this Mac doesn't have stays as it was, used or not: a file may be opened on another Mac, or before an account has synced.
  A card says its calendar's title alone, so a title counts as left out only where every calendar of that title is.

### Where things are

- **`DayLayout`**: midnight and the lane's left edge are at one place on every board, so what a person put beside an hour is never beside another.
  The hours drawn are 8 to 18, and as far as anything there reaches.
  Meetings at one time share the lane; those that take the whole day are bars over the first hour.
  A meeting under twenty minutes is as tall as one line.
- **`WeekLayout`**: a file's days side by side, a row a week, the weekend a narrower column of two halves.
  Over a Sunday, and over a week under another, is the room of a day's pill (`pillRoom`) at the farthest zoom a pill is drawn,
  as it stays as big on screen while the cards get smaller: a day's name never lies on another day.
- A day's board is drawn with its hours whatever is on it, so `registrar.boardArea` says so: opening it, or a file of one day, fits them,
  and `canvas draw` with nowhere said keeps off them.
- **What somebody gave an hour** ([scheduling](scheduling.md)) goes beside the meetings at that time,
  again in the commit that moves one (`Transaction.placeScheduled(on:in:)`).
  A shape dragged to a day goes by the pointer, and one a tool puts down has its time before its name is typed ([scheduling](scheduling.md#architecture)).
  The meetings that take up hours are the calendar's and those off it still in place: a copy somebody pasted takes none.
- From the front of a board to the back, days and meetings are in order of time, which is how the table of contents lists them.
  A new meeting goes just over the next one after it, so what a person put over a meeting stays over it.

### The cards and the hours

- **Whoever draws reads `CalendarFacts`** (the time, and what the calendar has of a meeting), the live ones unless the plugin is handed others;
  `CalendarCards`, a service, makes a face of each card from them and the file, kept until either changes.
- **A day's card** is its hours in miniature, with the meetings, what else is planned and what is beside them; today has a blue edge and pill,
  a day gone by is dim.
  Meetings and what is planned stand by their times alone, those at one time side by side in columns (`DayLayout.frames`),
  what is planned right of the meetings, as the day's board has them, wherever on it they were left.
  The weekdays of a row show the same hours under as many all-day bars (`DayFace.Row`), so a time is at one height across them:
  it is put together from what is kept of each day, and a card is laid out again only when its own board or the row's hours or bars change.
  A weekend's is its own, and shows only the hours in use.
  A copy of a day's card that somebody pasted is no day of a row, and shows the hours of its own board.
- **A meeting's card** has its calendar's color, its title, times and place, and a picture of its board once something is there.
  A drag let go over it puts what it moves on that board, whatever it is (`meeting.takesDrops()`, [moving](moving.md)), though the card itself can't be moved;
  a shape moved back to the day lands right of the card, clear of the hours, as it leaves by `/move-to`, Move To ▸ or the list.
  A day's card in a week takes nothing.
  It has no pill, as it would lie over the hour before.
  The words come before the picture (`MeetingDrawing.laidOut`): each card is laid out with none first, and takes the biggest picture
  with which it says as much: of its title, of when it is and was, and of what became of it (`CardSheet.seen`, `shown`).
  A place has to keep its line, not all of it, as it can be a link of any length.
  One in a narrow card's corner takes room only of the lines beside it; where any would cost words, there's none, and a dot in the corner says that
  something is there (`MeetingDrawing.dot`).
  VoiceOver hears where the meeting is and how many shapes are on its board besides its details (`spokenValue`).
  One too short for a line of words under its title (`MeetingDrawing.leastTall`) has its times, or what became of it, after the title.
  In the dark the calendars' colors are evened out, so a lime one is no louder than a blue one.
- **Both, and the details, are held only themselves** (`readOnlyShapes(leavingBoardsOpen: true)`): nobody moves, edits or deletes them,
  and their boards are anybody's.
- **The panel** has the times, Join (or Open Link), the place, the calendar, who is in it and the notes, the same for a meeting and its details.
  It has the notes whole; the details card leaves out blank lines and lines that only rule off (`DetailsDrawing.tidied`), having room for few.
  Join is for a place known to be where a call is joined; anything else is Open Link, also a command in the menu.
- Two meetings of one name are no fault: a meeting's title is `title(repeats: true)`, so nothing warns of it.
- A meeting's details are never offered by a picker (`NeverPublic`), which offers the meeting.
- **The time now** is a red line on today's board while the file follows the calendar, a minute at a time, and only while somebody can see it.
  It is under the cards, as the hours' lines are, so it is through nobody's words: its dot and its time are beside the card it is behind.
- **Go ▸ Today** (⌘T, `/today`) goes to today's card; again, it opens it.
  Only in a file of several days that has today.
- **"Calendar access is off"** is at the foot of the file's days while the person has refused it, with a way to System Settings;
  View ▸ Calendar Access… is the same by keys.

### Days drawn on any board

- **Only a program makes one**: `calendar-day "2027-06-15"` (`placedWithoutTool`, `onlyByPrograms()`, [plugins and kinds](plugins-and-kinds.md)).
  A person has nowhere to say which day a new one is, so no key or menu of theirs puts one down; they move, resize, copy and delete it as any card.
  Its title is written to `day` (`title(writtenTo:)`, [titles](titles.md)): written as a date, and called `Tue 15 Jun` from then on, which has no year,
  so what the script wrote is what it's made with (`ShapeStatement.given`, [command line](command-line.md)).
  A board has one day of a name, so a date five or six years on that falls on the same weekday is taken for the one that's there.
- **Which board is a day's** is its card's to say, whatever the file is of (`CalendarBoard.day(of:)`), so its hours, their lines, what is put on them
  and the time now are as in a calendar's file.
  **Whether the calendar keeps it is another question** (`CalendarBoard.keeps(_:)`, a board; `CalendarID.keeps`, a card), and all that reads or writes
  a calendar asks it: no meeting comes to a drawn day, nothing on it can be put on a calendar,
  and a block carried to it from a day of the file's comes off the calendar in that step (`clear(after:)`).
  A file of no days never asks for the calendar (`DrawnDayTests` count its readings).
- **The days drawn in a file are followed commit by commit** (`CalendarBoard.drawnDays`), for the minute and the midnight that change what they say,
  and for their rows; nothing walks the file for them but as it opens.
- **Those level with one another show the same hours** (`CalendarCards.row(drawnWith:)`: on one board, one top and one height, whatever frames they're in),
  so an hour is at one height across a trip's towns.
  One that isn't level with another shows its own.
- **Its panel and VoiceOver say what's planned** on it, as it has no meetings to have none of.
- **Its date is `day` to formulas and queries** (Queries' `liveValues`, kept: a date, where the record has text):
  `parent.day` of a ticket at its hours, `max({calendar-day}.day)`.

### A block on a calendar

- **A block is on no calendar until the person says so**: anything on a day's hours that isn't a meeting is the file's alone.
  Put on Calendar is a pill beside the one selected (`CalendarPills`), a line of the panel (`DetailStatusAction`'s menu), the context menu's submenu,
  and `/put-on-calendar`; Take Off Calendar is with each, and `/take-off-calendar`.
  All of them ask `CalendarBoard.offer(for:)`: a day that's over, a file that is a record, a locked block and a meeting have none.
  Nothing else gives a shape a calendar: `on-calendar` is read-only in the schema, so no script can.
  A day somebody drew is none of the file's, so what's on it has none of these.
  An agent that moves, renames or deletes a block that is on one does the same to its event, as the person would.
  Nothing a command answers says so, so the canvas skill does (`reference/calendars.md`, which SKILL.md sends an agent to
  before it changes a calendar file): it has an agent look first (`canvas query '[on-calendar]'`),
  and ask before what would remove an event, as one that undo makes again has only the name and the time (CalendarShippedTests).
- **Two things are kept, told apart so that undo is never taken for the calendar's doing.**
  `OnCalendar` (the property `on-calendar`) says on the block which calendar the person put it on: a step like any other, undone as one.
  It names its block, so a copy is on none, and it is cleared with the slot, in the step that did either (`CalendarBoard.clear(after:)`).
  `BlockLink` (the file's value `calendar-blocks`) is the block's event and what the two last agreed on: written from outside the file alone.
- **`BlockPlan.changes`** brings a block and its event together at each reading, from values alone:
  what one says now that it didn't as they last agreed is what changed there, and it is brought to the other.
  Where both changed one thing (its time, its name, its calendar), the calendar has it.
  It runs before `MeetingPlan`, which never sees the events that are blocks.
  A block that is gone, off the hours or taken off has its event removed; put back by undo, it has a new one.
  An event that is gone, all day, or on a day the file hasn't, leaves the block where it is, off the calendar.
- **Never two events**: a link is in the file before the calendar is asked for the event (`event` nil),
  and nothing is asked again until a reading begun after the answer.
  A file closed in between finds its event by its calendar, title and times, and so does one whose event has another name on its server by then,
  as Exchange's may once it has synced.
  Never one that is a meeting in the file already: the person's own event may say the same as a block, and is theirs.
- **A board file copied with its blocks shares their events with the first**: a file has no name of its own to be told from its copy by,
  so what is done to a block in either is done to the one event, and deleting it in the copy takes it off in both.
- **An event is written only if it is as it was last read** (`CalendarChange`'s `from`, which the source checks): one that changed meanwhile is `stale`,
  and the next reading brings what it says.
  A calendar that won't is asked once: the block says so in the panel (`trouble(of:)`) until it is changed or put on another.
  Only a title, a calendar and a time are ever written.
- **Somebody asked to the event makes it a meeting in all but name**: moving it would write to them,
  so the block is held where the calendar has it (`readOnlyShapes(leavingBoardsOpen: true)`), its board still anybody's,
  and deleting it leaves the event alone.
- **A name goes once it has been left a moment** (800 ms), not a letter at a time; a pull request's event is named as it is made, and never again.
- **One on a calendar has that calendar's color** down its left side and round its edge (`CalendarBar`, a `ShapePaint`, so any kind's card has it),
  as a meeting is tinted all over; in a day's miniature it is that color too.

### Starting one

- **File ▸ New from Calendar**: Today, This Week (Monday to Sunday) and Sprint…, whose form takes a start and one to four weeks.
  The length chosen last is kept; from a Thursday on it starts at the next Monday.
- They are files a plugin starts (`registrar.newFile`, [host slots](host-slots.md)): named for their days ("Mon 28 Dec 2026", "Week of 28 Dec 2026",
  "Sprint 28 Dec – 10 Jan 2027"), the kit on, the day cards there from the start, and none of it an edit or an undo step.
  The meetings come with the first reading.

## Testing

- **No test reads anybody's calendar**: a `PretendCalendar` holds events by hand and says it changed,
  and `Week` (CalendarsTests) is a made-up week from Monday 28 December 2026.
- `CalendarWorld` runs a hub, a clock and any number of open files together: `change(_:)` changes the calendar and lets it be read,
  `pass(_:)` moves the clock and every file's timers, `wake(at:)` is a Mac that slept.
- **What a block and its event do is held by `BlockPlanTests`** on values alone, and by `BlockTests` with a hub and a board.
  Each has a run of changes at random from both sides, with undo: whatever is done, each block on a calendar has one event that says what it does.
  `PretendCalendar` says what it was asked (`writes`), and can refuse (`refuses`) or give its events other names by the next reading (`renames`).
- `CalendarDesk` draws cards from facts given by hand, with no reading at all.
- Days on an ordinary board are `DrawnDayTests` (a hub that counts its readings), and CompositionTests' `DrawnDayShippedTests`, a trip drawn by `canvas draw`.
- What the plan does is held by `PlanTests` on values alone; try a new rule there first.
- `EventKitCalendar` itself has no test: the permission, what EventKit sends, how it names a moved one of a series, and what it does with an event written
  to it are seen only in the app, with a calendar of one's own made for trying it.
- To see it in the app without a calendar: `open -n --env CANVAS_CALENDAR=/path/to/calendar.json build/InfiniteCanvas.app`.
