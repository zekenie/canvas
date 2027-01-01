# Mentions in field values

Claude Code session `a3364088-068e-4910-8de4-0af8b11ce5f3`, 2027-01-01 20:38 to 2027-01-01 22:57 UTC, on `claude/fervent-hypatia-731afc`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2027-01-01 20:38] USER:
[image attached]

[2027-01-01 20:38] USER:
field values should be able to hold mentions

[2027-01-01 20:40] ASSISTANT:
Nothing is built yet. Here's the plan for letting any text value hold mentions, working as they do in a note's words.

**What you'd get**
- **Typing:** `@` opens the same picker in all three places a value is typed: the row on the note, its card, and the panel. Nothing on your board is called [redacted: from a user's report], so `@[redacted: from a user's report]` would offer "New note “[redacted: from a user's report]”".
- **On the note:** the value shows a pill. Clicking edits it, double-clicking goes to the shape, and hovering lights it up.
- **Connections:** the mention shows in the Connections tab and in `:mentions(…)`. It follows renames, and copies with its note.
- **Which values:** text fields, text inside lists and groups, and a note's own untyped values. In numbers, dates and choices, `@` stays a letter.
- **Agents:** `canvas draw` takes `fieldValues: {"[redacted: from a user's report]": "@[[redacted: from a user's report]]"}`, and the canvas skill says so.

**How it's built**
- **Storage:** a value stays a string, using the same mention format as a note's text, so there's no migration. Mentions already finds its text inside any stored value, so edges, copying and warnings mostly come with that.
- **Editing:** the three value editors use Mentions' own text view instead of a second `@` implementation.
- **Reading:** Find, queries, formulas, field checks, titles and autofill read the value as "@[redacted: from a user's report]", never the stored id. Autofill won't flatten a mention it didn't mean to change.

**This partly reverses an earlier decision.** On 2026-10-12 you retired fields that point at a note, so that relationships were the one way a note refers to another. I'd keep that: a mention here is just text, with no "link" field type and no limit on what it can name. Any leftover links from those old fields would become live mentions again.

**Left out:** formulas that reach through a mention (`[redacted: from a user's report].email`), and autofill writing mentions itself.

I'd build it in one landing and show you renders of the row, card and panel before anything goes to main.

Should I go ahead and build this?

[2027-01-01 20:40] USER:
/autocompact 500

[2027-01-01 20:40] USER:
mock it

[2027-01-01 20:42] ASSISTANT:
The first render of the mockup is done: six panels on one sheet. I'm checking it before I send it.

[2027-01-01 20:42] ASSISTANT:
The mockup is one sheet with six numbered panels. It's drawn by a script using the app's sizes and approximate colors, so it isn't a capture of working code.

1. **Type `@`:** the picker opens under the value. Nothing is called [redacted: from a user's report] yet, so it offers "New note “[redacted: from a user's report]”".
2. **Press Return:** the value holds a pill, and a note called [redacted: from a user's report] appears nearby. Where exactly it lands is up to the app's placing rules; the spot shown is a guess.
3. **Words and pills mix:** a long value cuts its last pill to fit the row, and a deleted note's pill goes dashed.
4. **In a card:** each line of a list takes mentions too.
5. **In the panel:** the same value shows the same pills, tinted as they are elsewhere in the panel.
6. **From [redacted: from a user's report]'s side:** the Connections tab lists the [redacted: from a user's report] that mention [redacted: from a user's report], with the field's name in front.

Two looks here were my choice:
- **Pill style:** these are the gray pills from a note's words, not the white ones on relationship rows. A mention is just text, and a white pill would suggest an arrow that isn't there.
- **Field name in Connections:** "[redacted: from a user's report]: @[redacted: from a user's report]" says why the [redacted: from a user's report] is listed, where "@[redacted: from a user's report]" alone wouldn't.

Should I build it as drawn?

[2027-01-01 20:45] USER:
and in your plan the cli (and subtly the skill and dsl thing) need to support this feature

[2027-01-01 20:45] ASSISTANT:
I've added the agent side to the plan. It's smaller than I expected: `canvas draw` and `canvas query` both decide what counts as mention text from a property's schema, at any depth. Once the schema says the text in values is mention text, both should pick it up.

**CLI and DSL**
- **Writing:** `fieldValues: {"[redacted: from a user's report]": "@[[redacted: from a user's report]]", "reviewers": ["@[Ann]", "@[Sam]"]}` works on notes, subboards, frames and edges, with no new syntax. Titles resolve as they do in `text:`, including shapes drawn later in the same script and rows like `@["orders".customer_id]`.
- **Errors:** a title nobody has is refused, with the closest match suggested. Today it's silently kept as text. `\\@[` writes the literal characters.
- **Running a script again:** it still says `unchanged`.
- **Reading:** rows say `@[redacted: from a user's report]`, never an id. `[fieldValues.[redacted: from a user's report]="@[redacted: from a user's report]"]` and `:mentions("[redacted: from a user's report]")` both find the note.
- **`canvas kinds`:** it says that values take mentions.

**The skill, lightly**
- `SKILL.md`: its one line on `@[API]` also names values. No new section.
- `language.md`: the sentence saying a string in a value "is only text" is replaced with the new rule.
- The `--ask` prompt: its line on how a mention reads covers values too. The prompt changed, so I'd run its small live check.

**Ingest needs a fix too.** The boards drawn from code put strings straight from the source into values. Any that contain `@[` would now be refused, or would link to the wrong shape. I'd escape them where ingest writes values, as it already does for note text, and cover both this and digest with tests.

The rest of the plan and the mockup stay the same.

Should I start building with this included?

[2027-01-01 21:08] USER:
Start building
Everything in the plan, CLI, skill and ingest included; renders before main

[2027-01-01 21:08] GIT:
git merge --ff-only main 2>&1 | tail -1; sed -n 20,175p Sources/Canvas/Schema/KindSchema.swift | cut -c1-200; sed -n 55,130p Sources/Draw/DrawVocabulary.swift | cut -c1-200; grep -n "textFormats\|describes\|textKeys" Sources/Draw/*.swift | cut -c1-200 | head -40

[2027-01-01 21:10] COMPACTED:
(the context was summarized here)

[2027-01-01 21:10] ASSISTANT:
Still on the first step: I've read the row, editor and mention code, and I'm now writing the storage layer so values can hold mentions.

[2027-01-01 21:12] ASSISTANT:
Value storage and plain-text reading are written. I'm now working out how the rows draw pills, so they reuse the clicks, hover and keyboard stops that mentions in a note's words already have.

[2027-01-01 21:14] ASSISTANT:
Pills in rows are written; next is hooking them into the row drawing and switching the value editors over to the mention text view.

[2027-01-01 21:17] ASSISTANT:
Now doing the same for the card and the panel: their editors take mentions, and the text they draw shows pills.

[2027-01-01 21:18] COMPACTED:
(the context was summarized here)

[2027-01-01 21:21] ASSISTANT:
The row, card and panel editing compiles now. I'm fixing one test's missing import, then running the nine affected test suites for the first time.

[2027-01-01 21:26] ASSISTANT:
Now making queries read mentions inside values as "@Ann", by following each kind's schema.

[2027-01-01 21:27] ASSISTANT:
Next is autofill: it reads mentions as "@Ann" and doesn't flatten the ones you already have. I'm doing the same for language rules.

[2027-01-01 21:30] ASSISTANT:
Ten suites pass, bar one test that held the old `canvas kinds` wording. I'm running the big composition suite in the background while I update that test and write new ones.

[2027-01-01 21:34] ASSISTANT:
Only the five tests that pin old wording or schemas fail, as expected. Rendering the real app's look now.

[2027-01-01 21:35] ASSISTANT:
The look matches the mockup. One bug: an edited row wraps its text onto a second line instead of scrolling sideways. Checking how the field lays out.

[2027-01-01 21:35] ASSISTANT:
Now writing tests for the row (typing `@`, picking, clicking, renaming, long values), starting with that sliding bug, which looks older than this work.

[2027-01-01 21:37] ASSISTANT:
The sliding bug is fixed (it was there for plain text too). A value ending in a space lost its pill, which every pick from the list would trigger. Fixing that now.

[2027-01-01 21:38] ASSISTANT:
A pill after words in a narrow row draws, but the app doesn't know it's there, so it couldn't be clicked. I'm measuring line heights to find out why.

[2027-01-01 21:42] ASSISTANT:
Rows are solid: 172 note tests pass. Next, tests for the card, the panel, autofill, and everything that reads a value.

[2027-01-01 21:44] ASSISTANT:
Updating the pinned schema, report and old-board test, and adding command-line tests for draw and query with mentions in values.

[2027-01-01 21:46] COMPACTED:
(the context was summarized here)

[2027-01-01 21:46] ASSISTANT:
Fixing small compile errors in the new command-line tests, then running them.

[2027-01-01 21:56] ASSISTANT:
That filter ran 1,477 tests in one process, so I'll filter narrowly from now on. Three of the new tests still need their expectations corrected.

[2027-01-01 21:57] ASSISTANT:
Skill, query prompt and ingest wording are in. Updating the query reference and the ingest tests, then checking the changed `--ask` prompt live.

[2027-01-01 22:00] ASSISTANT:
The prompt's example gave away a test question, so I'm changing it to a different field and name. Then I'm running a small live check.

[2027-01-01 22:03] ASSISTANT:
The live check found a real gap: the model looks for `"Ann Lee"`, but the value reads `"@Ann Lee"`. I'm teaching it to look for the name within the value, which finds both plain names and mentions.

[2027-01-01 22:05] ASSISTANT:
The names gap is fixed: 51 of 52 passed. I'm checking whether the one miss (c14) predates my prompt change, and adding the ingest tests.

[2027-01-01 22:06] ASSISTANT:
The c14 miss is an old unstable case: the eval's own notes already put it, c15 and c19 at 7 of 9 together. Now the ingest tests and the docs.

[2027-01-01 22:07] ASSISTANT:
Docs are written. Fixing seven line-length problems, then starting the full suite.

[2027-01-01 22:08] ASSISTANT:
Reviewing the change for bugs while the full suite runs.

[2027-01-01 22:09] ASSISTANT:
Going over the change a second time, starting with the files no finding touches.

[2027-01-01 22:11] ASSISTANT:
Adding the panel-line test, then running TypesTests and the whole suite.

[2027-01-01 22:12] ASSISTANT:
The full suite is running; benchmarks and fresh renders come after it.

[2027-01-01 22:18] NOTICE:
background task completed: Background command "S=/private/tmp/claude-501/s/293412340541/scratchpad; ./test.sh &gt; $S/all.log 2&gt;&amp;1; grep -nE "^FAIL|^     |error:|FAILED|all test exec" $S/all.log | grep -v " | " | sort -u -t: -k2 | cut -c1-500 | head -40" completed (exit code 0)

[2027-01-01 22:19] ASSISTANT:
Trimming two bytes too many from the skill, then checking the fresh renders while the benchmarks run.

[2027-01-01 22:19] ASSISTANT:
Renders match the mockup. Now the benchmarks.

[2027-01-01 22:20] ASSISTANT:
The benchmarks are running. Once they're in, I'll send the renders and the final state.

[2027-01-01 22:28] NOTICE:
background task completed: Background command "python3 - &lt;&lt;'EOF'
p='docs/topics/types.md'
s=open(p).read()
a='''  mention the held value has wherever its `@name` still stands, the longest name first, and writes every other `@[` as the characters.
'''
assert s.count(a)==1
s=s.replace(a,a+'''  Of two shapes of one name, a member takes those the same member held, each in turn, so two people called Ann stay two.
''')
a='''  A rename finds the rows that say the shape by `pillLabels` and `holders`, as a relation row's pills do.
'''
assert s.count(a)==1
s=s.replace(a,a+'''  An open card or a list in the panel is made again for it too (`FieldFormView.mentioned`, which `FieldCards` asks at a commit).
''')
open(p,'w').write(s)
EOF
python3 scripts/lint.py | tail -2
S=/private/tmp/claude-501/s/293412340541/scratchpad; ./build.sh bench &gt; $S/bench.log 2&gt;&amp;1; tail -5 $S/bench.log | cut -c1-300; grep -nE "over budget|OVER|FAIL" $S/bench.log | cut -c1-260 | head -30" completed (exit code 0)

[2027-01-01 22:28] ASSISTANT:
19 benchmarks are over budget. To tell whether that's my change or the machine, I'll run the same benchmarks on an untouched copy of main's commit, then mine again straight after.

[2027-01-01 22:29] ASSISTANT:
The benchmarks are running on main's commit, then again on mine. I'll compare the two when both finish.

[2027-01-01 22:44] NOTICE:
background task completed: Background command "S=/private/tmp/claude-501/s/293412340541/scratchpad; W=$PWD
git clone -q --shared . $S/base &amp;&amp; git -C $S/base checkout -q ff3e799d0 &amp;&amp; git -C $S/base log --oneline -1
(cd $S/base &amp;&amp; ./build.sh bench &gt; $S/bench-base.log 2&gt;&amp;1); tail -1 $S/bench-base.log | cut -c1-200
cd $W; ./build.sh bench &gt; $S/bench2.log 2&gt;&amp;1
for f in bench-base bench2; do echo "== $f"; grep -E "[0-9]+ passed" $S/$f.log; grep "^FAIL" $S/$f.log | cut -c1-120; done" completed (exit code 0)

[2027-01-01 22:49] ASSISTANT:
Everything passes except one benchmark that also fails on main. Putting the renders on two sheets.

[2027-01-01 22:50] ASSISTANT:
Field values can now hold mentions, and the whole plan is built: the app, the CLI, the skill, and ingest. The renders are above. Nothing is committed yet.

**What works**
- **Typing:** `@` opens the usual picker in a note's row, its card and the panel, including the panel's "add value" line.
- **On the note:** a click edits the value, a double-click goes to the shape, and hovering a pill lights it. Renames carry through, and mentions show in Connections as `owner: @Ann`.
- **CLI:** `fieldValues: {"owner": "@[Ann]"}` works on notes, frames, subboards and arrows. An unknown title is refused with the closest match.
- **Queries:** `[fieldValues.owner="@Ann"]` and `:mentions("Ann")` both find the note.
- **`--ask`:** "which launches does Ann own?" first found nothing, because it searched for `Ann` and the value reads `@Ann`. I reworded the prompt, and the live check then got 51 of 52 right; the miss is a question that was already unreliable.

**Worth knowing**
- **No picker in one place:** `@` is still a plain letter in the small in-place field, which is "+ add a value" on the note and the values on frame tabs and arrow pills. Mentions already in those values are kept when you edit them.
- **After a rename:** pills update at once, but a title or formula built from a mention keeps the old name until that value is edited.
- **Older bug fixed:** a value longer than its row used to slide out of sight as you typed.

**Checks**
- **Tests:** everything passes except one benchmark test. It also fails on main, where its setup wasn't updated for the Calendar kit.
- **Speed:** I saw no slowdown against main. 16 benchmarks fail here; 15 of them also fail on main's commit, and the other sits right at its limit and failed on main once too.
- **Code review:** it found four real problems, all fixed.

Want me to commit this and merge it into main?

[2027-01-01 22:57] USER:
Yes
