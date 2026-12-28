# Callout tools in skill

Claude Code session `bcf3c001-8368-483a-ac02-7c121dec4359`, 2026-12-28 04:26 to 2026-12-28 05:25 UTC, on `claude/zealous-tesla-16700e`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-28 04:26] USER:
there are new callout tools availible to the cli. i want to instruct the skill to use these whenever and where ever it is working

[2026-12-28 04:26] ASSISTANT:
I'll look at what `canvas highlight` does and what the skill already says about it.

[2026-12-28 04:31] ASSISTANT:
The canvas skill now tells an agent to point at wherever it's about to work, every time and without being asked. The Swift tests that read the skills are still running, so this isn't fully checked yet. I'll report when they finish. Nothing is committed.

- **The rule:** before it draws beside something, changes it, goes over it with you or works on the code behind it, the agent runs `canvas highlight … --style pointer --say "Adding refunds here"`. It does this once per place, not once per shape, so your view doesn't jump around. On an empty board it draws first, then points. Lookups it does for itself stay plain queries and don't move your view.
- **Where it's written:** in the main canvas skill, both in the steps before drawing and under "Pointing something out". The GitHub, PR, digest and ingest skills each have a short version, since an agent may read only one of them.
- **GitHub babysitting:** a visit that finds nothing to do points at nothing. `canvas highlight` is also on the list of commands to allow before an overnight loop, so a permission prompt won't stop it.
- **Checks:** I added a test that every skill has the rule and uses only real highlight options. Two stories in the GitHub skill's eval now mark whether the agent pointed at its card. Those eval tests pass, and so do the PR skill's grader tests, which caught one word I had to change.

I haven't watched a live agent follow the new rule.

The copy of the skills in `~/.agents/skills` is from October 25 and doesn't mention highlighting at all. Once this is on main and the app is rebuilt, run `canvas install` so agents outside this repo get it.

[2026-12-28 04:59] NOTICE:
background task completed: Background command "Build and run the three test targets that read the skills, in parallel shards" completed (exit code 0)

[2026-12-28 04:59] ASSISTANT:
The run passed. I reworded two lines while it was going, so I'm checking the log and running the three targets again on the final text.

[2026-12-28 05:10] ASSISTANT:
The skill changes are finished, but one unrelated test is failing and I don't know why yet. My last update was wrong to say the test run passed: it had this one failure.

- **Passing:** 1,903 tests in CompositionTests, including my new one that holds every skill to the pointing rule. All of CanvasCLITests and SkillToolsTests pass too.
- **Failing:** the `HighlightsShippedTests` test that points at every kind of shape in every style. It has timed out all three times I ran it, once by itself. One `canvas highlight` call took longer than its 5-second limit.

**Probably not from this change:** I edited no app code, and the only Swift I touched is the new test in `SkillTests.swift`. The Mac is also overloaded, with a load of about 119 on 10 cores, and none of the running test processes come from this worktree. That could slow a call past its limit, but it doesn't rule out a real problem in the highlight command.

I've set that test to rerun by itself once the load drops, waiting up to 20 minutes. If it passes, the overload was the likely cause. If it still fails on a quiet machine, the problem is probably already on main, and I'll tell you before anything lands.

Nothing is committed.

[2026-12-28 05:22] USER:
let's land when you can

[2026-12-28 05:22] ASSISTANT:
The review turned up one real bug, in the eval's marks. I'm fixing it now, with a test that clears the card before marking.

[2026-12-28 05:23] ASSISTANT:
The load is low enough now, so I'll stop the waiter and run the test directly.

[2026-12-28 05:25] GIT:
cd /Users/zekenie/code/native-canvas/.claude/worktrees/zealous-tesla-16700e; git add -A && git commit -qm "WIP pointing" && git rebase main 2>&1 | tail -5; git status --short | head; git diff --diff-filter=U | head -60; for s in .claude/skills/canvas*/SKILL.md; do python3 -c "import sys;print(sys.argv[1],len(open(sys.argv[1]).read().split('\n')))" $s; done; git show main -- .claude/skills/canvas/SKILL.md .claude/skills/canvas-github/SKILL.md scripts/github-boards/canvas.py | grep '^[+-]' | cut -c1-700

[2026-12-28 05:25] ASSISTANT:
The one conflict is in the line that both commits changed. I'm keeping main's new wording in the merged bullet, then writing the session record.

[2026-12-28 05:25] GIT:
cd /Users/zekenie/code/native-canvas/.claude/worktrees/zealous-tesla-16700e; python3 - <<'E'
from pathlib import Path
import re
p=Path(".claude/skills/canvas/SKILL.md"); t=p.read_text()
m=re.search(r"<<<<<<< [^\n]*\n(.*?)\n=======\n.*?\n>>>>>>> [^\n]*\n",t,re.S)
a,b=m[1].split("\n"); assert b.startswith("- To show")
t=t[:m.start()]+a+" "+b[2:]+"\n"+t[m.end():]; p.write_text(t); print(len(t.split("\n")))
E
git add -A && GIT_EDITOR=true git rebase --continue 2>&1 | tail -1; grep -c '<<<<<<<\|>>>>>>>' .claude/skills/canvas/SKILL.md; git log --oneline -3; git diff --check main
R=$(python3 .claude/skills/history/condense.py --self); echo "record: $R"; ls -R $R; wc $R/transcript.md; grep -n -i -E 'sk-|api[_-]?key|token|@gmail' $R/transcript.md | cut -c1-200 | head
cd scripts/github-boards; for t in $(grep -o 'def test_[a-z_]*' test_boards.py | cut -c5-); do (o=$(python3 test_boards.py Stories.$t 2>&1); echo "$t exit $?") & done; (python3 ../pr-boards/test_grading.py 2>&1 | tail -1) & wait
