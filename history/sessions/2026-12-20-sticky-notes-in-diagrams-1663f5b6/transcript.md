# Sticky notes in diagrams

Claude Code session `1663f5b6-cd23-49f9-a9ce-2c7fa671f177`, 2026-12-20 21:30 to 2026-12-20 21:43 UTC, on `claude/busy-feistel-5fc8f9`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-20 21:30] USER:
when you use this app with an ai agent, i've noticed something

it often puts prose in stickies next to things like eng diagrams, it should almost never do that. the response goes back in the chat, not in the diagram unless asked. when i tell it, it stops doing that for the session, i want to port this into the skill

[2026-12-20 21:34] ASSISTANT:
Writing the rule into the skill now, at the top of SKILL.md, plus one guard sentence in the engineering reference where it shows a prose note.

[2026-12-20 21:36] ASSISTANT:
The rule is in. The skill's tests are running in the background, and I'm drafting the commit message while they run.

[2026-12-20 21:36] COMMIT MESSAGE FILE commit-message.txt:
What an agent would say about a drawing goes in its reply, not in notes on the board beside it

The owner, on using the app with an agent: "it often puts prose in stickies next to things like eng diagrams, it
should almost never do that. the response goes back in the chat, not in the diagram unless asked." Told once, an
agent stops for the rest of its session, so the rule goes in the canvas skill, which every session that draws reads.

Decided:
- It opens SKILL.md, after what `canvas draw` is and how an agent sees a board: what goes on the board is settled
  before a script is written, and a rule read first frames the rest.
- It names the prose (a summary, how it works, why it's built that way, assumptions, open questions, next steps),
  says why it goes in the reply (the user reads the answer there; on their board it's clutter to read around and
  delete), and says a shape's own words are what it is, not the agent's reasoning.
- Its exceptions are the user asking for words on the board, and words being what was asked for (ideas as notes, a
  list of tasks), so an agent doesn't stop writing the text of notes that are the drawing.
- The engineering reference's "A note that mentions a row" was the one place the skill showed a note of prose beside
  a diagram; it now says to draw such a note only when asked. The language reference's legend examples are left:
  they teach `view`, and a legend is drawn when asked.

SKILL.md is now 498 lines. SkillTests holds every skill the app carries to the Agent Skills cap (under 500), so the
next paragraph added there needs room made first.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>

[2026-12-20 21:36] ASSISTANT:
The review found no important issues. I'm waiting on the skill's tests now.

[2026-12-20 21:36] GIT:
git add .claude/skills/canvas && git commit -q -F /private/tmp/claude-501/s/955510464279/scratchpad/commit-message.txt && git log -1 --format=%h

[2026-12-20 21:36] ASSISTANT:
I added the rule to the canvas skill and committed it on this worktree's branch as `53589e10`. It's not on main yet. The skill's 12 tests pass, and the review found nothing to fix.

The rule is a new paragraph near the top of [SKILL.md](.claude/skills/canvas/SKILL.md:12), so the agent reads it before it writes any script:

> **The board gets the drawing; what you'd say about it goes in your reply.** Draw what the user asked for, and keep your prose about it off the board: no note beside a diagram (of tables and APIs, a flow, anything) that sums it up, says how it works or why it's built that way, or lists assumptions, open questions or next steps. Those are your answer, and they go in your reply, where the user reads it; on their board they're clutter to read around and delete. A shape's own words say what it is, not your reasoning. Put prose on the board only when the user asks for it there (a note of the decisions, say), or when words are what was asked for (ideas as notes, a list of tasks).

- **The exceptions** are there so the agent doesn't overcorrect and stop writing text on notes that are the diagram itself.
- **One example in the skill showed the opposite.** The engineering reference had a sample note of prose sitting beside a diagram, which agents may have been copying. That section now says to draw such a note only when asked.
- **SKILL.md is now at its length limit.** It has 498 lines, and the tests cap skills at under 500, so the next addition there will need room made first.

Agents in this repository pick it up once it's on main. Agents elsewhere get it after the app is rebuilt and `canvas install` runs again.

Land it on main?

[2026-12-20 21:42] USER:
Yes
