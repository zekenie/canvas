# Days and calendars

A day (`calendar-day`) is a card that shows what's at each hour and opens to a board with the hours down it. There are two sorts:

- **One you draw**, on any board: a trip, a conference, a launch week. It is a plan and no more. It never reads the person's calendar or writes to it.
- **One of a calendar file**, which the person makes from the File menu. It follows their real calendar, and [what you do there can change it](#a-calendar-file).

## Days on any board

Use these, rather than frames called "Mon 5", whenever what's on a day has a time.

Name a new day by its date. It's called by its weekday from then on, `Tue 15 Jun`, and that's the name to use in later runs. A day goes in a frame like anything else, so a town can hold its days:

```draw
frame "Oakton" size: 520x420
calendar-day "2027-06-15" in "Oakton"
calendar-day "2027-06-16" in "Oakton" right of "2027-06-15"
```

Then, in a run for each day, put what's done on it at its time. Each is a subboard:

```draw
subboard "Bus to the Mill" in "Tue 15 Jun" time-slot: "09:30-10:45" color: yellow
subboard "The Mill" in "Tue 15 Jun" time-slot: "10:45-14:30" color: orange
```

- **The day's card shows each one's name at its hours, in its color**, and nothing else of it. So use color for what someone has to see without opening the day: booked, or to book now.
- **Everything else about it goes on its own board**, one click further in: `sticky-note "Ticket" in "The Mill"`. What has to be read side by side across days (a price, a closing day) is better as a note beside the days.
- **Only a subboard or a pull request takes a time.** A note refuses `time-slot:`. A note on a day's board lies beside the hours, and shows on the card as a small mark.
- **No placement on a timed one.** Its time says where it goes, so one run can draw all of a day's, and two at one time lie side by side. To move it, write another `time-slot:`.
- **Line up days that are read together**: the same top and the same height (`right of` the one before does that), and they show the same hours, so 10:00 is level across them.
- A day is 176 × 316 unless you say `size:`. Make it wider if names are cut off.
- A time nobody has given you is a guess. Leave it out, or say in your reply that you chose it.
- To change which day one is, `calendar-day "Tue 15 Jun" title: "2027-06-14"`. What's on it goes along.

**A day's date is `day` in queries and formulas**, and a day is the `parent` of what's at its hours: `canvas query 'calendar-day[day="2027-06-15"] subboard'` lists what's on one, `count(inside)` on the town is how many nights, and this fills in when a train's tickets go on sale, a month before the day it's on:

```draw
sticky-note "Ride" right of "Oakton" schema: "{\"type\": \"object\", \"properties\": {\"priceEach\": {\"type\": \"number\"}}}" formulas: {"onSale": "date(year(parent.day), month(parent.day) - 1, day(parent.day))"}
```

```draw
subboard "Evening parade" in "Wed 16 Jun" time-slot: "18:00-20:00"
subboard "Bus to Oakton" in "Wed 16 Jun" time-slot: "14:30-15:20" is: "Ride" fieldValues: {"priceEach": 2600}
```

## A calendar file

A calendar file is a day, a week or a sprint. Its days and their meetings (`meeting`) come from the person's calendar. **What they put on their calendar is a real event there, and what you do to the shape is done to the event.**

### Before you change anything

Run `canvas query '[on-calendar]'`. It lists the pull requests and subboards that are on a calendar, each row's `on-calendar` naming which. For one it lists:

| you write | what happens to the event |
|---|---|
| a new `time-slot:` | it moves |
| a new `title:` on a subboard | it's renamed |
| `delete`, or `time-slot: null` | **it's deleted** |
| a placement that takes it off the hours (`right of "Webhooks design"`) | **it's deleted** |
| drawing it again on another day | **it's deleted** |

- **Ask before anything that deletes one**, saying which event would go and from which calendar, unless they've said it should go. No row or warning says it happened, and `canvas undo` puts back only a new event with the name and the time, not its notes or anything else.
- Moving or renaming one they asked you to: do it, and say their calendar changed too.
- To change when something is, write `time-slot:`, never a placement.
- You can't move one to another day (`several_boards`): ask them to drag it.
- One that others are invited to refuses changes (`read_only`). Its board is still there to draw on.

### Drawing in one

- **You can't make, move or delete a meeting, or move or delete a day of the file's**, but each has a board to draw on: `in "Mon 28 Dec"`, `in "Webhooks design"`. A day's board has its hours down it, and a file of one day is that board.
- **A pull request or a subboard takes a time there**, `time-slot: "14:30-15:00"`, and goes to it. That blocks no time in their calendar: only they can put it there.
- **Time set aside for several things is one subboard with them on its board**: `subboard "Reviews" in "Mon 28 Dec" time-slot: "16:00-17:00"`, then in the next run `pull-request "acme/shop#431" in "Reviews"`. Its card there says each in a line.
- A day you draw here yourself follows no calendar: it has none of their meetings, and nothing on it can go on their calendar.
- `canvas query meeting` says when each is (`properties.when`). Who is in one, where it is and what its invitation says are never in the file, so ask the person.
