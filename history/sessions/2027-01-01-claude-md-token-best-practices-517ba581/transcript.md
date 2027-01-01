# CLAUDE.md token best practices

Claude Code session `517ba581-3dc1-4e43-b337-c519fe9fdf86`, 2027-01-01 02:08 to 2027-01-01 02:19 UTC, on `claude/jovial-mcclintock-7b2ffd`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2027-01-01 02:08] USER:
how's my claude.md file in terms of token best practices

[2027-01-01 02:09] ASSISTANT:
I'll measure it rather than eyeball it.

[2027-01-01 02:09] AGENT Check CLAUDE.md size guidance:
Fetch https://code.claude.com/docs/en/memory and https://code.claude.com/docs/en/costs (if either redirects, follow it). Answer briefly, with short paraphrases rather than long quotes: (1) what size does the documentation recommend for a CLAUDE.md file (lines, tokens or characters), and what does it say happens when it's larger? (2) what does it recommend moving out of CLAUDE.md, and to where (rules with paths: frontmatter, skills, @imports)? (3) do @imports save context? (4) how much of the auto-memory MEMORY.md index is loaded each session? (5) are HTML comments in CLAUDE.md stripped before loading? (6) do subagents load CLAUDE.md? (7) anything on prompt caching of CLAUDE.md. Say "not stated" for anything the pages don't cover.

[2027-01-01 02:09] ASSISTANT:
It's in good shape: about 5.5k tokens (21.8k characters, estimated at 4 per token), down from 42.7k characters on Dec 20 and about 290k in early October. Every card is path-scoped and the long text stays behind them, which is what the [Claude Code docs](https://code.claude.com/docs/en/memory) recommend.

It's 150 lines against their "under 200", but that flatters it, because one line is 2,471 characters. I'd cut about 6k characters (roughly 1.5k tokens):

- **Map links (about 2,400):** the map is 37% of the file, and nearly a third of that is link markup. Bare names plus "the card is `.claude/rules/<name>.md`" say the same, though the lint would then have to check the names instead of the links.
- **The `Package.swift` bullet (about 1,900):** keep the three rungs, "no product imports another" and "read build first". The role details belong in the build card and its topic text, and the audit catches violations anyway.
- **The `./test.sh` bullet (about 900):** keep targeted runs, `TEST_FILTER` and the full run before landing. Move sharding, CPU-time budgets and `TEST_TIMES` to the testing card's topic text.
- **The session record and UI constants bullets (about 800):** the history skill already triggers on landing, so one sentence will do. Keep the rule about never committing a user's report.

The gain is mostly adherence, since rules buried in a long paragraph are easier to miss. The token saving is small.

The file also regrows: it went from 15k to 43k characters between Oct 6 and Dec 20. I found no size limit for it in `scripts/lint.py`, only the 2,500-character one for cards, so I'd add one at about 16k.

Your memory index adds about 3k tokens per session. It's within the loading limit (200 lines or 25KB), but some entries are paragraphs where a one-line hook would do.

Want me to make these four cuts to CLAUDE.md and add the size limit to the lint?

[2027-01-01 02:10] USER:
sorry my mem index adds 3k tokens to the claude md per session?

[2027-01-01 02:11] ASSISTANT:
Not to CLAUDE.md itself, but alongside it. `MEMORY.md` is a separate file that Claude Code also loads at the start of every session in this project, so the two add up:

| Loaded at start | Characters | Tokens (est.) |
|---|---|---|
| Project `CLAUDE.md` | 21.8k | ~5.5k |
| `MEMORY.md` index | 13.0k | ~3.2k |
| Your global `CLAUDE.md` | 0.3k | ~0.1k |

That's about 9k tokens in total. It loads once per session, not once per message, though it stays in context and is re-read with each request, normally at the cheaper cached rate.

Only the index loads up front. The memory files it points to are read when one is relevant, so having many memories is cheap, but long index lines aren't. Yours average about 180 characters, and a few run much longer: the "Design in a working doc" line is a full paragraph. Trimming the long ones to a short hook, with the detail left in their own files, would probably save about 1k tokens.

[2027-01-01 02:11] USER:
don't we hav eprogressive disclosure

[2027-01-01 02:11] ASSISTANT:
Yes, and it's working in both places. The 9k is just the top layer, the part that has to load so Claude knows what else exists:

- **CLAUDE.md:** the map loads every session, a card loads when a matching file is opened, and the topic text is only searched.
- **Memory:** the `MEMORY.md` index loads every session, and a memory's own file is read only when it's relevant.

Without it you'd be carrying about 145k more characters of cards, plus topic files of up to 300k each.

What's left is detail that has crept up into the top layer. The "Design in a working doc" index line, for example, carries dates, a branch name and the status of the relationships redesign. All the index needs is something like "decisions go in a doc the user can edit, one per effort; leave other sessions' docs alone". The `Package.swift` bullet in CLAUDE.md has the same problem: it repeats role details that belong in the build card and its topic text.

Want me to shorten the long lines in `MEMORY.md`, first making sure each memory's own file holds whatever I take out?

[2027-01-01 02:11] USER:
sorry, progressive disclosure means that it only loads when releavant i thought

[2027-01-01 02:11] ASSISTANT:
You're right, and that's how your memory files work: each one loads only when it's relevant. The exception is the index, `MEMORY.md`, because Claude has to see the list to know which memory is relevant.

It's like a book: the chapters are opened when needed, but the table of contents is always in view. Your table of contents is about 3k tokens: 72 lines, one per memory, loaded every session whether or not any of them turn out to matter.

So progressive disclosure doesn't make the cost zero; it shrinks it to the size of the index. That's why the length of those lines matters and the length of the memory files mostly doesn't.

[2027-01-01 02:12] USER:
what grows by 3k tokens per session

[2027-01-01 02:12] ASSISTANT:
Nothing does. My "adds 3k tokens per session" was badly worded: it's a fixed cost, not growth. Every new session starts with the same ~3k-token index already in its context, and it doesn't accumulate from one session to the next.

The index only gets bigger when a memory is saved, by one line each time, about 45 tokens on average.

[2027-01-01 02:12] USER:
can you please rephrase your entire original response but this time answer the question i asked

[2027-01-01 02:12] ASSISTANT:
Your CLAUDE.md follows token best practices well. It's about 5.5k tokens, and I'd trim roughly a quarter of it.

**What it does right**
- **Length:** it's 150 lines, and Claude Code's docs recommend under 200.
- **Loading on demand:** details live in 76 rule cards that load only when Claude opens a matching file, and the long docs behind them are searched, not loaded.

**What it could do better**
- **Some lines are really paragraphs:** the `Package.swift` rule alone is about 600 tokens, and the `./test.sh` one about 300. Rules buried in blocks that long are easier for Claude to miss.
- **Some of it isn't needed every session:** module role details, test sharding and timing, and the steps for recording a session only matter for certain tasks, so they belong in the cards or the history skill.
- **The map is wordy:** it's over a third of the file, and about 600 tokens of that is link paths that could be one sentence saying where the cards live.
- **Nothing stops it growing:** it nearly tripled between early October and Dec 20 before you cut it back. Your lint limits the size of the cards, but I found no limit for this file.

Fixing the first three would bring it to about 4k tokens. That's a small cost saving; the main benefit is that Claude is more likely to follow the rules that remain.

[2027-01-01 02:13] USER:
great, let's fix it

[2027-01-01 02:13] ASSISTANT:
There's an eval arm called `short_map`, and a test that parses the map. I'll read both before changing it.

[2027-01-01 02:14] ASSISTANT:
Map names match the card filenames exactly, so plain names work. I'll have the lint check names against cards in place of the links it checks now. First I'll confirm where the last few details live.

[2027-01-01 02:15] ASSISTANT:
The lint passes. One expected count in my new test was off by two (17,637, not 17,639). I'll fix it, then run the real tests and check that the lint catches these mistakes on this repo too.

[2027-01-01 02:18] ASSISTANT:
CLAUDE.md is down from 21,827 to 16,638 characters, about 5.5k to 4.2k tokens. The lint and all 71 SkillToolsTests pass. I haven't run the full test suite, and nothing is committed.

**Trimmed in [CLAUDE.md](CLAUDE.md)**
- **Map:** each line now uses the card's file name (`undo`, `quick-look`) instead of a link, with one sentence saying where cards and topics live. No topics were dropped.
- **Long bullets:** `Package.swift` went from about 2,500 characters to about 1,200. I also cut `./test.sh`, `./build.sh`, UI constants and the session record down to what every task needs.

**Moved, not deleted:** two things were only written down in CLAUDE.md, so I moved them:
- Test settings and time budgets are now in [testing.md](docs/topics/testing.md), with the CPU-time rule also on the testing card.
- Skeleton constants are now in [drawing.md](docs/topics/drawing.md).

**New checks in [lint.py](scripts/lint.py)**
- It fails if CLAUDE.md goes over 17,000 characters. That leaves room for about five more map lines before something has to move out.
- It fails if a card is missing from the map, or the map names a card that doesn't exist. This replaces the link checking the map lost, and I added a test for both checks.

The downside is that map entries are no longer clickable when you read the file on GitHub.

Want me to commit this on the worktree branch?

[2027-01-01 02:19] USER:
commit

[2027-01-01 02:19] GIT:
cd /Users/zekenie/code/native-canvas/.claude/worktrees/jovial-mcclintock-7b2ffd
git add .claude/rules/testing.md CLAUDE.md Tests/SkillToolsTests/LintTests.swift Tests/SkillToolsTests/RolesTests.swift docs/topics/build.md docs/topics/drawing.md docs/topics/testing.md scripts/lint.py
git commit -q -F - <<'E'
CLAUDE.md is a quarter shorter, and the lint keeps it so: the map says names, not links, and what one subsystem needs is in its topic

The owner asked how CLAUDE.md did by what's advised for tokens. Its structure did well (every card loads by its paths, the long text is searched), but a few bullets were paragraphs of up to 2,500 characters, where a rule is easily missed, and a third of the map was link paths that each repeated the topic's name. Every request carries the file, and the context evals of 2026-12-22 found that a shorter map made whole threads cheaper. It goes from 21,800 characters to 16,600.

The map names each card by its file's name, and one sentence says where cards and texts are. The bullets on Package.swift, test.sh, build.sh, UI constants and the session's record keep what every task needs. Nearly all of what they lose was already in the build topic, the guide or the history skill. What only CLAUDE.md said moved: how test.sh runs and how a time budget is measured to the testing topic, and where a skeleton's constants live to the drawing topic.

Nothing had limited the file, which grew from 15,000 characters to 42,700 between October and 2026-12-20, so the lint now holds it to 17,000. It also refuses a card the map doesn't name and a name with no card, in place of the check on the map's links, and RolesTests reads the names. The cost: the map's entries are no longer links to click on GitHub.

The lint and SkillToolsTests pass; the whole suite wasn't run.

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>
E
git log --stat -1 --format='%h %s'; git status --short; git log --oneline HEAD..main | head

[2027-01-01 02:19] USER (sent mid-turn):
land on main

[2027-01-01 02:19] GIT:
cat ~/.claude/projects/-Users-zekenie-code-native-canvas/memory/work-in-worktree.md; echo; echo "== commit message memory"; cat ~/.claude/projects/-Users-zekenie-code-native-canvas/memory/commit-messages-carry-intent.md
cd /Users/zekenie/code/native-canvas/.claude/worktrees/jovial-mcclintock-7b2ffd
echo "== main"; git fetch -q 2>/dev/null; git log --oneline -3 main; git merge-base HEAD main; git rev-parse main origin/main 2>/dev/null
echo "== main checkout"; git -C /Users/zekenie/code/native-canvas status --short --branch | head -20
echo "== worktrees"; git worktree list | head -20
git remote -v | head -2

[2027-01-01 02:19] ASSISTANT:
Main hasn't moved, so there's nothing to rebase. Your rule is a code review before landing, and this change hasn't had one, so I'll run a quick one first.
