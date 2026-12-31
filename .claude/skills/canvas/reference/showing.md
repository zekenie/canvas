# Pictures and pointing

`canvas capture` lets you see the board, and `canvas highlight` shows the person something on it. Neither changes the file. [../SKILL.md](../SKILL.md#pointing-something-out) says when to use each; this page has the options.

## A picture

```bash
canvas capture --board 2 /tmp/board.png                                    # the whole board the window shows
canvas capture --board 2 /tmp/auth.png --shape "Auth service"              # fitted to one shape, with what's around it
canvas capture --board 2 /tmp/payments.png --in "Payments"                 # the board a subboard holds
```

It's drawn apart from the window, so the user's view doesn't move.

- **The file** is any path; one that doesn't end in `.png` gets it, and one that's there is replaced.
- **What's in it**: `--shape`, once for each shape to fit, takes a shape's name as a script writes it (a title, `"Cart" > "Checkout"`, or `#<id>`). Without it, the whole board: the one `--in "<subboard>"` or `--root` names, else the one the window shows.
- **How big**: the whole board at 100%, at most 1600 × 1200 points; shapes, or a `--zoom` (100 is actual size), in 1200 × 800 points. `--size 1600,1000` sets it, `--scale 2` doubles the pixels to read small text, `--dark` draws the dark appearance.
- **Zoomed out, only names are drawn.** Below 35% shapes are skeletons with their titles, and below 20% without. Picture fewer shapes or zoom in to read more; the result warns.
- **It answers** `file`, `width`, `height`, `zoom`, and `region`, the part of the board in it, `[[x, y], [width, height]]`, in the units of a draw's `at`. A shape at `[[x, y], …]` is (x − region's x) × zoom / 100 points from the picture's left, and likewise down.

## Pointing

```bash
canvas highlight --board 2 '"Refunds"."markPaid"' --say "Marks it paid, once Stripe says so"   # one row, and why
canvas highlight --board 2 Checkout Payments Ledger --style pointer                            # three, one after the other
canvas highlight --board 2 payments --upstream all                                             # what depends on it
```

The person's view goes to it, on whatever board it is, and it's marked for a minute, or until your next one, Escape, or their next click or edit. It selects nothing. While they're typing or dragging, the view stays put and a label at its edge leads there.

- **What to point at** is named as a script names it, quoted whole in the shell: a title, `"orders".total` (a row), `"Refund policy"."within 30 days"` (words as they read), `"orders" -> "customers"` (the arrow between two), `"Backend" > "API"`, `#<id>`. Several are pointed out together; the first one's board is shown.
- **`--style marker`**, the usual. Drawn on the board like a highlighter pen: a loop round a card, a stroke over a row. Use it to answer a question, for a row, or for several things at once.
- **`--style pointer`**. Your own pointer flies there and taps it, and the card comes up. Use it to show where you're working, or to lead someone through steps: name several and it goes from one to the next by itself.
- **`--style lift`**. The card comes up off the board, and nothing is drawn. Use it for a card your reply names: with nothing said, it can look like someone is dragging it.
- **What leads where.** `--upstream all` lights everything whose arrows lead to it ("what depends on the payments table?"), `--downstream all` everything its own lead to ("what does Checkout use?"), and a number only so many steps. The answer has the `count`, the twelve `nearest` with how many `steps` away each is and by which `rows`, and how many are `elsewhere`, on other boards. Say what you found in your reply too.
- **The answer's `view`** is `moved`, `stayed` (it was in view), `label` (they were busy) or `later`; `notes` say what they don't see as you asked. To find out where something is for yourself, query it instead.
