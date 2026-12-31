# Calendar files

A calendar file is a day, a week or a sprint, which the person makes from the File menu. Its days (`calendar-day`, titled `Mon 28 Dec`) and their meetings (`meeting`) come from the person's calendar. **What they put on their calendar is a real event there, and what you do to the shape is done to the event.**

## Before you change anything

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

## Drawing in one

- **You can't make, move or delete a day or a meeting**, but each has a board to draw on: `in "Mon 28 Dec"`, `in "Webhooks design"`. A day's board has its hours down it, and a file of one day is that board.
- **A pull request or a subboard takes a time there**, `time-slot: "14:30-15:00"`, and goes to it. That blocks no time in their calendar: only they can put it there.
- **Time set aside for several things is one subboard with them on its board**: `subboard "Reviews" in "Mon 28 Dec" time-slot: "16:00-17:00"`, then in the next run `pull-request "acme/shop#431" in "Reviews"`. Its card there says each in a line.
- `canvas query meeting` says when each is (`properties.when`). Who is in one, where it is and what its invitation says are never in the file, so ask the person.
