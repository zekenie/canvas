# GitHub shapes and tools integration

Claude Code session `71a09bcf-1752-4934-bd85-ca1de4084a39`, 2026-12-28 04:25 to 2026-12-28 13:39 UTC, on `claude/xenodochial-hugle-835d18`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-28 04:25] USER:
i want github shapes and tools to fit into the whole plugin and query engine system. you should be able to aggregate them and query them flexibly

[2026-12-28 04:25] ASSISTANT:
I'll look at what the GitHub kit exposes today and what the query engine can take from a plugin, then come back with a plan before writing code.

[2026-12-28 04:26] ASSISTANT:
Your doc says nothing on queries, so there's no earlier decision to respect beyond "facts never go in the file". I'll run real questions through the shipped engine in a throwaway test.

[2026-12-28 04:28] ASSISTANT:
While that builds, I'm checking the pieces a design would lean on: judging a shape that isn't in the file, lists of grouped values in formulas, and whether any group-by exists.

[2026-12-28 04:31] ASSISTANT:
The probe was missing an import attribute. The modules are built now, so the rerun is quick.

[2026-12-28 04:35] ASSISTANT:
Right now you can't query or add up anything GitHub knows about a card. I put real cards on a test board and asked:

| Asked | Got |
|---|---|
| `count(inside)` on a frame of pull requests | 2, correct |
| `pull-request[state="open"]` | refused: "has no attribute state" |
| `sum(inside.additions)` | refused: "None of them has an additions" |

The facts stay inside the GitHub kit and never reach the query or formula engine. Each engine takes outside values from only one plugin, and Types already fills that spot in both.

**The plan**
1. **One general way in.** Any plugin can declare values its shapes show but the file doesn't keep. Queries, formulas, reference pills and `--ask` all read them, and update when GitHub does. Still no new GitHub facts in the board file.
2. **GitHub's values.** These cover state, author, turn, checks, reviews, size, dates, repository and branch. A stack also lists its pull requests. The cards, `canvas github` and queries all read the same values.
3. **Grouping, for every kind of shape.** For example, `canvas query 'pull-request' --by author --sum additions`.
4. **GitHub's tools take queries.** `canvas github` and `clear` accept any query. A group can ask for anything on your plate, not just "reviews for" or "mine for" someone.
5. **Skills, docs and a small `--ask` eval.**

**What you could then write**
- `[turn="yours"]` finds everything waiting on you, across all three kinds of card.
- `count(inside[turn = 'yours'])` on a frame shows a live count.
- `count(outgoing[state = 'merged']) / count(outgoing)` on a note with arrows to its pull requests shows progress.

**Choices I made**
- If GitHub hasn't answered for some cards, the result says how many, so a count is never quietly low.
- Permission to merge or re-run stays in `canvas github` only, so a query result can never pass for a yes.
- A pull request with its own card that is also in a stack's card counts once in each.
- Queries cover what's on the board, and groups also reach your plate. "Everything priya merged last month" across a repository would mean searching GitHub itself, so I left it out.

I've changed no code yet. Shall I build this, with queries limited to what's on the board?

[2026-12-28 05:03] USER:
Build it
All five parts; queries read the board, and groups also reach your plate

[2026-12-28 05:03] ASSISTANT:
All five parts, then. I'm starting with the general way in, since everything else reads through it.

[2026-12-28 05:03] COMPACTED:
(the context was summarized here)

[2026-12-28 05:04] ASSISTANT:
I have most of the engine's shape now. Next is the rest of how attribute tests are typed, and the existing single-plugin point that this has to sit beside.

[2026-12-28 05:05] ASSISTANT:
That's everything part 1 touches. I'm writing the point now: the declaration, the vocabulary, reading, the "not answered" bookkeeping, and moves that come with no commit.

[2026-12-28 05:06] ASSISTANT:
Good: the fixtures and test style I need already exist. Writing the point.

[2026-12-28 05:07] ASSISTANT:
Now the searched-text flag, then tests for the point against the engine's own fixtures (nothing of GitHub's), so the general mechanism is proved on its own.

[2026-12-28 05:07] COMPACTED:
(the context was summarized here)

[2026-12-28 05:10] ASSISTANT:
The machine is under heavy load from elsewhere (load 120 on 10 cores), so I'll keep my own builds to a few jobs.

[2026-12-28 05:11] ASSISTANT:
The chore has an `estimate`, not a `rank`. I'll fix the test, rerun it, and read what part 2 needs while it builds.

[2026-12-28 05:12] ASSISTANT:
Three failures, all in my new tests. Looking at each.

[2026-12-28 05:13] ASSISTANT:
Two captures exist, and the reader's didn't take live values: a real bug, which formulas would have hit. One shared helper for both fixes that. The other two are my tests' own doing.

[2026-12-28 05:14] ASSISTANT:
Part 1 passes: 374 tests in the query engine, 11 of them new. On to formulas.

[2026-12-28 05:17] ASSISTANT:
Queries can now read values that only GitHub knows. I'm fixing the last compile errors so formulas can too, and then I'll give the cards their actual values.

[2026-12-28 05:21] ASSISTANT:
`GitHubValues` will be a plugin of its own, like the kit's Find plugin, so a list without Queries just leaves it out. First, the shared reading that both the hub and an off-main query use.

[2026-12-28 05:22] COMPACTED:
(the context was summarized here)

[2026-12-28 05:23] ASSISTANT:
The graph is fine apart from the missing test import. Writing those tests, using made-up facts only.

[2026-12-28 05:26] ASSISTANT:
The only build error is a name clash in my test: `Box` is one of the fixtures' shapes. I'll fix it and rerun while I read the query output code.

[2026-12-28 05:30] ASSISTANT:
GitHub's values pass. On to grouping: a few more pieces to read before I write it.

[2026-12-28 05:34] ASSISTANT:
GitHub's values now work in queries and formulas, and I'm adding `--by`, `--sum` and the like to `canvas query`. The engine side is written, and I'm getting its tests to run now.

[2026-12-28 05:35] ASSISTANT:
The audit refuses the literal `"groups"`, because that's another plugin's id. The answer's list will be `grouped` instead.

[2026-12-28 05:35] ASSISTANT:
Grouping passes. Next is letting a group ask with a query. First I need to know how `asks` is written today and what can refuse a bad one.

[2026-12-28 05:36] COMPACTED:
(the context was summarized here)

[2026-12-28 05:37] ASSISTANT:
Queries now reach groups, the read and clearing. I'll compile it before writing the tests.

[2026-12-28 05:42] ASSISTANT:
The code for all four working parts is written. I'm making one function public so its test can reach it, then running the GitHub and query tests while I start on the skills and docs.

[2026-12-28 05:50] ASSISTANT:
The skills are updated and every query, prompt and skill-page test passes (111). Next are the guide and topic docs, and the small live check of `--ask`.

[2026-12-28 05:52] ASSISTANT:
While that builds again, I'll write the docs.

[2026-12-28 05:56] COMPACTED:
(the context was summarized here)

[2026-12-28 05:59] ASSISTANT:
The app builds. Step 7: the whole test suite runs in the background while I review the change.

[2026-12-28 06:01] ASSISTANT:
I'm reviewing the whole change while the full test suite runs, and I've found a few real gaps. One last check, then the list.

[2026-12-28 06:02] ASSISTANT:
Second pass over the change: checking how a group keeps its answers, then I'll give the final list.

[2026-12-28 06:03] ASSISTANT:
The review found 7 things worth fixing, and I'm fixing them now.

[2026-12-28 06:04] ASSISTANT:
The seven fixes are in, each with a test. Next I'm building them and running the suites they reach.

[2026-12-28 06:04] ASSISTANT:
The running suite is testing code I've since changed, so I'm stopping it. I'll run the suites the fixes reach now, then the whole suite again.

[2026-12-28 06:04] COMPACTED:
(the context was summarized here)

[2026-12-28 06:06] ASSISTANT:
All five parts are built, and I've fixed the 7 problems the review found. The full test run isn't finished yet, so this isn't ready to land.

The fixes, each with a new test:
- **Stack turns:** a stack no longer says it's someone else's turn while GitHub hasn't answered for one of its pull requests.
- **Nothing left out silently:** `canvas github clear`, `calculate` and `decide` now say when the query had to skip cards GitHub hasn't answered for.
- **Groups that ask by query:** one renamed repository, or one pull request with a very long list of checks, no longer stops the whole group from answering.
- **Formulas:** a formula that reads a pull request's title uses the one saved on the card until GitHub answers.
- **`--ask` with a mistyped `--by`:** it's refused straight away, instead of being blamed on Claude's query.

The query, formula and GitHub test suites pass with these fixes. The `calculate` and `decide` fix is tested in the full suite, so that test hasn't run yet.

The app build and the full suite are running in the background now. After that I'll run the benchmarks, then report the results and ask you about landing. Nothing is committed.

[2026-12-28 06:18] NOTICE:
background task completed: Background command "Update the docs, then build the app and run the whole suite" completed (exit code 0)

[2026-12-28 06:18] ASSISTANT:
Four real leftovers and one possible timing flake. I'm looking at each.

[2026-12-28 06:18] ASSISTANT:
The mentions failure was timing under load: it passes on its own, and this change doesn't touch it. I'm fixing the other four causes.

[2026-12-28 06:19] ASSISTANT:
The benchmark needs GitHub as a declared dependency. I'll add it and rerun the three suites.

[2026-12-28 06:19] ASSISTANT:
It's already linked through the shipped list, so only the import is needed.

[2026-12-28 06:28] ASSISTANT:
The full run turned up four real leftovers, and I've fixed them. The final checks are running now: the app build, the benchmarks, then the whole suite. It isn't ready to land until those finish.

**What the full run found, now fixed**
- The list of what each plugin contributes, kept in a test and in the guide, was missing GitHub's new values.
- The canvas skill was one line over its length limit.
- One benchmark didn't know GitHub's values depend on queries.
- My new `calculate` and `decide` test had no scripted answer to use.

The composition and benchmark suites pass with these fixes. The fix that makes `calculate` and `decide` warn about cards GitHub hasn't answered for is now tested too.

**One test still fails, but not because of this work.** It's a timing test for listing untitled shapes in mentions. I first put it down to a busy machine, but it kept failing. It fails the same way on the commit this branch started from, in 3 of 4 runs. I've left it alone.

Nothing is committed. When the checks finish, I'll give you the results and ask about landing.

[2026-12-28 06:41] NOTICE:
background task completed: Background command "Build the app, run the benchmarks, then the whole suite" completed (exit code 0)

[2026-12-28 06:51] ASSISTANT:
This still isn't ready to land. The app builds, but the last run had failures I can't explain for certain yet, so I'm comparing them with the code this branch started from.

- **Benchmarks:** 50 of 197 went over budget, many in areas this change doesn't touch, such as drawing an empty board and undo. Something else on this Mac was compiling when I checked afterwards, so a slow machine is the likely cause, but I haven't confirmed it. I'm running the benchmarks on this branch and on the starting commit at the same time, so both get the same load.
- **Tests:** every suite passes except two, each with one failed timing test.
  - **Mentions:** this also fails on the starting commit, so it isn't from this work.
  - **Text matching:** this passed earlier and is now just over its limit. This branch doesn't change that code, but I still need to check it on the starting commit.

If a benchmark is slower only on this branch, I'll rerun it on both to see whether it's real, then fix it or tell you what it costs. After that I'll ask you about landing. Nothing is committed.

[2026-12-28 06:58] NOTICE:
background task completed: Background command "Check how the benchmarks run, what loads the machine, and the text matching test" completed (exit code 0)

[2026-12-28 06:58] ASSISTANT:
That base run only kept its last lines, so I'm running it again with a full log beside this branch's run. I'm also checking the text matching test on the base commit.

[2026-12-28 06:58] ASSISTANT:
The comparison is still running, and I have nothing new on the benchmarks yet. My first run on the starting commit only saved its last few lines, so I've started it again with a full log. It's running at the same time as this branch's, and the text matching test runs on the starting commit after that.

When both finish, I'll compare them benchmark by benchmark. Nothing is committed.

[2026-12-28 07:02] NOTICE:
background task completed: Background command "Run this branch's benchmarks beside the base commit's" completed (exit code 0)

[2026-12-28 07:03] ASSISTANT:
The base commit is failing the same way: 39 benchmarks over budget so far, with its run not finished, almost all of them ones that fail on this branch too. That points to a slow machine, not this change.

This branch's run finished with 63 over budget, more than the 50 in its earlier run, so pass or fail alone means little right now. When the base run finishes, I'll compare the measured times one by one and rerun anything that's slower only on this branch.

Nothing is committed, and it isn't ready to land until that comparison is done.

[2026-12-28 07:07] NOTICE:
background task completed: Background command "Run the base commit's benchmarks with a full log, then its text matching test" completed (exit code 0)

[2026-12-28 07:07] ASSISTANT:
The slow benchmarks are mostly this Mac, not this change. The starting commit had 50 over budget too, the same number as this branch's first run, and across 579 measured times the typical difference between the two is zero.

**Still open:** some formula, neighbour and Move To times came out about 1.6 times slower on this branch. The base run may just have finished at a quieter moment, but I did change the formula code, so I can't rule out a real slowdown. I'm now running those groups on both builds in turn, three rounds each.

**Tests:** the text matching test passes on the starting commit now that the Mac is quieter. I still need to rerun it on this branch. The mentions timing test is the only one known to fail without this change.

If the slowdown is real, I'll fix it or tell you what it costs. If not, I'll ask you about landing. Nothing is committed.

[2026-12-28 07:27] NOTICE:
background task completed: Background command "Alternate the suspect benchmarks between the two builds, three rounds" completed (exit code 0)

[2026-12-28 07:28] ASSISTANT:
Two commits landed on `main` while I was testing, and one adds a GitHub search card, right in the area I changed. I'm checking how the two fit together, without committing or changing anything.

[2026-12-28 07:28] GIT:
S=/private/tmp/claude-501/s/922892935908/scratchpad
export GIT_INDEX_FILE=$S/tmp.index; git read-tree HEAD && git add -A && T=$(git write-tree); unset GIT_INDEX_FILE; rm -f $S/tmp.index
C=$(git commit-tree $T -p HEAD -m "trial" </dev/null); echo "trial $C"
git diff --name-only $T -- | head -2
git merge-tree --write-tree --name-only --messages main $C > $S/merge.txt; echo "exit $?"; grep -c 'CONFLICT' $S/merge.txt; grep 'CONFLICT' $S/merge.txt | cut -c1-160
echo; git diff --stat HEAD main | tail -1; git diff --stat=140 HEAD main -- Sources Package.swift .claude/skills/canvas-github | head -70
git log -1 --format=%b ceb4bec1 | head -45

[2026-12-28 07:28] ASSISTANT:
All five parts are built and working, but this can't land yet. While I was testing, a new GitHub search card landed on `main`. Merging the two conflicts in 13 files, and the search card doesn't yet work with this query support.

**What you can do now**
- **Query GitHub cards:** use `[turn="yours"]`, `[checks=failed]`, author, size, dates and more on pull request, stack and repository cards.
- **Group and add up any shapes:** for example, `canvas query 'pull-request' --by author --sum additions`.
- **Use GitHub's values in formulas:** `count(inside[turn = 'yours'])` on a frame gives a live count.
- **Give GitHub's tools a query:** `canvas github` and `clear` accept one. A group can ask for anything on your plate, not just reviews or your own pull requests.
- **See what's missing:** if GitHub hasn't answered for some cards, the result says how many.

**Checks**
- **Tests:** everything passes except one mentions timing test, which fails the same way without this change. The text matching test only failed while the Mac was busy, and passes again.
- **Speed:** I found no real slowdown. Some benchmarks are still over budget on this Mac, with or without this change. The 1.6 times gap in formulas, neighbours and Move To disappeared when I alternated the two builds.
- **Claude-written queries (`--ask`):** 23 of 24 trial runs on GitHub questions were right.
- **Code review:** all 7 problems it found are fixed and tested, but those fixes haven't had a second review.

**What's left before landing**
1. Commit this work on its branch, bring in `main` and resolve the conflicts.
2. Let queries and formulas read the search card too: what it searches for, how many results it found, and which pull requests.
3. Review the fixes and the merged code, then rerun all the tests.

Nothing is committed yet.

Should I do those three steps and then merge the result into `main`?

[2026-12-28 13:06] USER:
You're burryjng me in text Claude what do you need me to know

[2026-12-28 13:06] ASSISTANT:
It's built and it works, but it can't land yet: a new GitHub search card landed on `main` today and conflicts with it.

To finish, I'd commit this, merge `main` in, make the search card queryable too, then review and retest.

Should I do that and then land it on `main`?

[2026-12-28 13:06] USER:
Why not just say that!? Yes please

[2026-12-28 13:06] GIT:
git add -A && git commit -q -m "GitHub's cards in queries, formulas and grouping (before main)

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>" && git merge main 2>&1 | grep -c CONFLICT; git diff --name-only --diff-filter=U; git diff | grep -v '^  ' | cut -c1-420 | head -420

[2026-12-28 13:07] ASSISTANT:
Conflicts resolved. Now the search card's own values, using the same names as the other cards.

[2026-12-28 13:07] ASSISTANT:
Writing the tests, docs and skill lines, then building and running the suites this reaches.

[2026-12-28 13:10] ASSISTANT:
Both failures are my new tests' expectations, not the code: a row that lists a cut-short list is meant to warn. Fixing them, then the app build and the whole suite.

[2026-12-28 13:10] ASSISTANT:
I've merged `main` in and queries, groups and formulas can now read the search card, for example `github-search[count>5]`. My review of the fixes and the merged code found nothing more to fix.

The app build and the full test run are going now. If they pass, I'll land it.

[2026-12-28 13:26] NOTICE:
background task completed: Background command "Correct the tests, build the app and run the whole suite" completed (exit code 0)

[2026-12-28 13:35] ASSISTANT:
The ingest and timing failures passed on the rerun, so those were load. The report still differs somewhere, so I'll compare it line by line.

[2026-12-28 13:37] ASSISTANT:
Everything passes now except the mentions timing test that already fails on `main`. Landing it: first the session record and a look at the main checkout.

[2026-12-28 13:37] ASSISTANT:
`main` moved again, by one small test-only commit. I'll finish the merge, take that in, and read the record before it's committed.

[2026-12-28 13:37] GIT:
git show --stat main | tail -8
git add -A && git commit -q -m "Merge main: the search card, and pointing at the work

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>" && git merge -q --no-edit main && git log --oneline -3 && git status --short | head
R=history/sessions/2026-12-28-github-shapes-and-tools-integration-71a09bcf; find $R -type f | xargs wc; grep -niE '@[a-z0-9.-]+\.(com|org|net)|sk-|ghp_|api[_-]?key|token=|password' -r $R | cut -c1-200 | head -20
wc -l .claude/skills/canvas/SKILL.md; wc -c .claude/rules/github.md .claude/rules/queries.md; git diff main -U0 -- docs/topics | grep '^+' | awk 'length($0)>161' | wc -l

[2026-12-28 13:37] ASSISTANT:
The record is clean. One rule card may be just over its 2,500-character limit after the merge, so I'll check that and run the tests from `main`'s last commit.

[2026-12-28 13:39] GIT:
python3 - <<'EOF'
p='.claude/rules/github.md'; s=open(p).read()
a="- What GitHub says is read as live values (`GitHubKnowledge.said(of:)`) by cards, `canvas github`, queries and formulas alike; what isn't known says so. Whether an agent may merge or re-run is never one."
assert s.count(a)==1
s=s.replace(a,"- What queries and formulas read of a card is `GitHubKnowledge.said(of:)`; what isn't known says so. Whether an agent may merge or re-run is never in it.")
open(p,'w').write(s); print(len(s))
EOF
python3 .claude/skills/history/condense.py --self
S=/private/tmp/claude-501/s/922892935908/scratchpad
cat > $S/msg.txt <<'EOF'
GitHub's cards in queries, formulas and grouping: what GitHub says of a card is read as any shape's values are, and any shapes can be grouped and added up

The owner: "i want github shapes and tools to fit into the whole plugin and query engine system. you should be able to aggregate them and query them flexibly". A card said whose turn it was and how its checks stood, and nothing else could ask: `pull-request[state=open]` was refused, and `sum(inside.additions)` found nothing to add. The facts stayed in the kit because no fact of GitHub's goes in a board file, and each engine took outside values from one plugin alone, Types.

So there is one general way in, and GitHub is its first user:

- **Live values** (`registrar.liveValues`): a plugin declares values its shapes show and the file doesn't keep. Queries, groups, formulas and `--ask` read them, and are told when they move, with no commit. The engines know nothing of GitHub.
- **GitHub's** are state, author, turn, checks, reviews, size, dates and branch, a stack's pull requests each with the same, and how many a search finds and what it lists. The cards, `canvas github` and queries read one `GitHubKnowledge`, so none says another turn than the rest.
- **Grouping is for every kind**: `canvas query 'pull-request' --by author --sum additions`, and `--avg`, `--min` and `--max`.
- **GitHub's tools take a query**: `canvas github '[turn=yours]'`, `clear`, and a group's question, which can ask for anything on the person's plate.

What a later change should know of:

- What nobody has said yet is never read as nothing. A query says how many cards that was, a formula waits, and `calculate`, `decide` and `clear` pass the warning on. A list GitHub cut short is known in part and says so.
- Whether an agent may merge or run checks again is no value: only `canvas github`'s own read says it, so no query's answer passes for a yes.
- A pull request with its own card that's also in a stack's card counts once in each.
- Queries read the board, and groups the plate too. All of GitHub is a search's to ask, and is on no query's reach.
- In `canvas github`, `by` is now `author`, and a draft is `open` with `draft: true`, as the values have it.

`--ask` was tried live on twelve questions of GitHub's (g01 to g12), twice each: 23 of 24 right. Benchmarks run in turn with the commit before show no slowdown. MentionsTests' "listing the unnamed" timing test fails now and then on this Mac, and did before this.

Session: history/sessions/2026-12-28-github-shapes-and-tools-integration-71a09bcf/
Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>
EOF
git add -A && git commit -q -m "Session record, and a shorter card

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
M=/Users/zekenie/code/native-canvas
git merge-base --is-ancestor main HEAD && echo "main is in the branch"
C=$(git commit-tree 'HEAD^{tree}' -p main -F $S/msg.txt) && git -C $M merge --ff-only $C 2>&1 | tail -2
git log --oneline -2 main; git diff --stat main HEAD | tail -1; git -C $M status --short | head -5
