---
paths:
  - "Sources/Calendars/**"
  - "Tests/CalendarsTests/**"
  - "Tests/CompositionTests/Fixtures/schemas/kinds/meeting*"
  - "Tests/CompositionTests/Fixtures/schemas/kinds/calendar-day.*"
  - "Tests/CompositionTests/Fixtures/schemas/file/calendar-*"
  - "Tests/CompositionTests/Fixtures/schemas/added/on-calendar.*"
---

# The Calendar kit

The Calendar kit (`Sources/Calendars`, product): a board file for a day, a week or a sprint (File ▸ New from Calendar), with the meetings of the person's own calendar on it, each a card that stays where the calendar has it and opens to a board of its own. A file follows the calendar until its last day is over, and is a record from then. A block of time can be put on one of the person's calendars, by hand. `canvas draw` makes a day on any board too, with its hours, which is a plan and follows no calendar.

Related: [scheduling](scheduling.md), [kits](kits.md), [host slots](host-slots.md), [locking](locking.md), [undo](undo.md), [boards](boards.md) ([every topic](../../CLAUDE.md#map)).

Details: [docs/topics/calendars.md](../../docs/topics/calendars.md). Search it for the names you're changing; don't read it whole.

## Don't break

- The app writes to a calendar only for a block the person put there by hand (`CalendarBoard.putOn`), and only the event it made for it, looked at first;
  never one others are asked to. No script puts one on.
- No test reads or writes a person's calendar: `PretendCalendar`, or `CANVAS_CALENDAR` in the app.
- A block has one event, never two: its `BlockLink` is in the file before the calendar is asked. What the two come to is `BlockPlan.changes`, values alone.
- A file keeps a meeting's title, time and calendar. Who is in it, where, its notes and its link are shown live and never written, nor logged.
- What a reading changes is `MeetingPlan.changes`, values alone, and one reading twice changes nothing; `CalendarBoard` writes it, always in `editor.fromOutside`.
- A meeting with something of anybody's on it is never taken away, and what isn't known to be gone isn't.
- `CalendarID.keeps` says which cards are the calendar's: by their ids, so a pasted copy is the person's.
- A day drawn on a board isn't the calendar's: whatever reads or writes a calendar asks `CalendarBoard.keeps(board)`, never `day(of:)`, which answers for both.
- Midnight is at one place on every board (`DayLayout.origin`): no reading moves what a person put beside an hour.
- Only an http or https page is ever opened from an invitation.
- The hub never polls, and reads nothing with no file open.

## Sections

[Architecture](../../docs/topics/calendars.md#architecture) · [Testing](../../docs/topics/calendars.md#testing)
