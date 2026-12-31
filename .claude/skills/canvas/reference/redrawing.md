# Going back, and drawing again

How to take back what you drew, and how to come back to a drawing after the person has changed it.

## Going back

- **Begin every turn that will change a board with `canvas checkpoint "<what you were asked>"`**, and keep the id it answers.
- **Told "not like that"**, make this turn's checkpoint all the same, then `canvas rewind <the id the last turn began with>`. The whole file goes back to how it was before that turn, as one step (⌘Z takes a rewind back), and you draw again.
- `canvas checkpoints` lists them, newest first. A file keeps its newest 50 while it's open.
- **A rewind that would take back something the person changed is refused** (`changed_since`), naming it. Ask them before `--force`. While they're typing it's refused too (`busy`): wait, and check it worked before you draw.
- `canvas undo` takes back the newest step, whoever made it (`byAgent` says), as ⌘Z does; `canvas redo` puts it back. A run is one step. A dry run, or a script that fails, is none.

## After a timeout

`timed_out` means the app may still draw the script. Don't run it again to find out: dry-run it. Titled shapes and edges whose rows say `unchanged` landed. A `delete` that now fails with `unknown_title`, or a rename whose old title now fails, already ran. An untitled shape always comes back `created`, so nothing tells you whether it landed.

## Several scripts at once

A later script can't be dry-run while it names shapes an earlier one makes. `canvas rehearse --board 2 - < runs.json`, with a JSON list of the scripts, draws them in turn on a copy of the file. It answers each one's rows as its dry run would, or the first refusal with which script it's in (`script`, from 0), and changes nothing.

## Changing what you drew

Write only the statements that change. A script run whole again puts back everything the user has moved, and draws its untitled shapes twice.

```draw
sticky-note "Sign-up form" text: "Email and password"
sticky-note "Auth service" right of "Sign-up form" text: "Creates the account"
```

With no placement, a restated shape stays where it is, wherever the user has put it:

```draw
sticky-note "Auth service" text: "Creates the account, then signs you in"
```

## Knowing what the person changed

`--drawing NAME` keeps a record in the file of every shape a run names and every arrow it draws. Nothing shows on the board.

```bash
canvas draw --board 2 --drawing "Sign-up plan" - <<'EOF'
sticky-note "Sign-up form" text: "Email and password"
EOF
canvas query --board 2 ':changed("Sign-up plan")'
```

- **`:changed("NAME")`** finds the drawing's shapes that differ from what it last wrote, and each row's `changed` says how: `moved`, `resized`, `frame` (in another frame now), or the attributes that differ (`text`, `color`).
- **`:drawn-by("NAME")`** finds all its shapes. The answer's `absent` lists those the person deleted, by `id` and `key`.
- **Keep the person's change** unless you have a reason to change it again; then say so. A restatement with a placement moves a shape they moved.
- **Draw the next pass with the same `--drawing`**: what it writes is the new record.
- **A program that rebuilds its whole picture** draws it with `canvas apply`, by keys of its own, every board in one step, as [canvas-digest](../../canvas-digest/SKILL.md) does. It leaves what a person made or decided: a pill of theirs, an arrow they drew into one of its pills, a pill they moved until the document places it elsewhere. A node they moved goes back unless the document says `place.held`. A locked or read-only shape the document drops or moves refuses the run (`read_only`).
