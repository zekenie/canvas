# Skills and prompts

A `skill` is a Claude skill's folder drawn as a frame of pages, a `skill-file` each, titled by its path (`SKILL.md`, `examples.md`), and a `prompt-card` tries one: an edge from a skill gives the prompt that skill, an edge from each of several gives it them all. Give the skill a `size:` with room for its files (it doesn't grow) and stack them with `below`. A page's `text:` is the file as written: `SKILL.md` starts with front matter (`name:`, `description:`), a Markdown link to another file of the same skill (`[examples.md](examples.md)`) links it, and one that nothing links says "not linked". A path is told apart by its skill: `skill-file "commits" > "SKILL.md" text: …`. A note's words go into a page by the note's title, `{{tone}}` in the page's `text:`; write the note titled so (`sticky-note "tone" text: …`) and leave it a note. In a prompt's `text:` a `{{name}}` is a blank, filled by the note titled so, which is sent in its place. A `{{name}}` no note or frame has stays as written. A query says a page as it reads, with the note's words where its `{{name}}` was, and a page written back with those words as they were keeps the note. Lines a formula finds on the board are put in a page by a marker on a line of its own, `<!--pull:…-->` with a name of letters and digits where the dots are, and the formula of that name on the file, `formulas: {"$pull:…": "{sticky-note}.title"}`.

```draw
skill "commits" size: 520x600
skill-file "SKILL.md" in "commits" text: "---\nname: commits\ndescription: Writes commit messages\n---\n\nRead [examples.md](examples.md) first."
sticky-note "Zoom" right of "commits" (gap: wide) text: "Keep the zoom per board"
skill-file "examples.md" in "commits" below "SKILL.md" text: "# Good\n\nKeep the zoom per board."
prompt-card "Try commits" below "Zoom" text: "Write one for the zoom change."
edge "commits" -> "Try commits"
```

A prompt is a thread: `text:` is what's asked next. Once it's run, what was asked is in `turns` and `text` is empty, and `text:` drawn again is a reply that waits for the person.

**Run is the person's.** No command runs a prompt or writes an answer: say that it's ready and let them press Run. `canvas query 'prompt-card:running'`, `:finished`, `:failed` and `:answered` say how each stands, and an `:answered` row has the latest answer as `answer`, and a thread of more than one turn every turn as `turns`: `you`, what was asked, and `claude`, what was answered.
