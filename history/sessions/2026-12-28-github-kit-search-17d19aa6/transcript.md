# GitHub kit search

Claude Code session `17d19aa6-f826-4dfd-8424-3562066e1a6e`, 2026-12-28 03:45 to 2026-12-28 05:22 UTC, on `claude/jovial-jones-b8da9a`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-28 03:45] USER:
idea: let's add to the github kit the ability to search github via their search syntax and show the results

[2026-12-28 03:46] ASSISTANT:
I'll look at how the GitHub kit is built today, then come back with a plan before writing any code.

[2026-12-28 03:47] ASSISTANT:
I've read the GitHub kit and tried a few searches against GitHub. Nothing is built yet; this is the design I'd go with.

**A search card.** You type a search in GitHub's syntax, and the card lists what it finds and keeps itself current, like a stack's card does.

```
┌ is:open label:incident (org:acme OR author:@me) ┐
│ Refunds fail on partial orders     shop#431     │
│ Retry webhook on 502               web#428      │
│ Checkout hangs on Safari           shop#460     │
│ +14 ›                                           │
└─────────────────────────────────────────────────┘
```

- **Making one:** use `/search` followed by the search, or paste a GitHub search link, including a repository's filtered pull request or issue list.
- **Rows:** arrow keys move through them and Return opens one. "Add to Board" makes a pull request its own card beside the search. Issues are listed and open on GitHub, but have no card of their own yet.
- **What's saved:** only the search text. Results stay out of the board file, as the kit's rules require.
- **Agents:** `canvas github search "…"` returns the same results, so an agent can find things and then add them.

**What I found on GitHub**
- `OR` and parentheses work only in GitHub's advanced search mode. The ordinary mode returned 0 results where advanced returned 1,047, so I'd use advanced.
- A search costs 1 point of the hourly limit and took 1–2 seconds, so refreshing every five minutes is cheap.
- GitHub doesn't report a mistyped search; it just finds nothing. The card can only say "Nothing found".
- This covers pull requests and issues. The API the kit uses has no code search.

**The alternative** is to let a frame ask any search, as it does today with "reviews for zed", and fill with full cards. That suits a handful of results but not 50, so I'd add it later if you miss it.

You turned down a repository card that listed its open pull requests on December 25, as not the core use case. I think this differs because you choose what's listed, but it is again a list on the board.

Should I build the search card as described?

[2026-12-28 03:49] USER:
Build it
The search card, ／search, pasted search links, and the agent command

[2026-12-28 03:49] ASSISTANT:
I'll build all four pieces: the card, `/search`, pasted links and the agent command. I'm starting with the code each one plugs into.

[2026-12-28 03:51] ASSISTANT:
Nothing I type breaks GitHub's search; bad ones just find nothing, so a mistyped search can't affect other cards. A few more plug-in points to read, all at once.

[2026-12-28 03:52] COMPACTED:
(the context was summarized here)

[2026-12-28 03:52] ASSISTANT:
The hub files were cut short, so I'm reading them in parts.

[2026-12-28 03:56] COMPACTED:
(the context was summarized here)

[2026-12-28 03:56] ASSISTANT:
The names, facts and client call are mostly in. Next I'll finish decoding, then read the hub closely enough to extend it.

[2026-12-28 03:59] ASSISTANT:
The search's names, GitHub call and hub upkeep are written. Next I'm building the card itself: rows, drawing, editing and opening. After that come `/search`, paste and the agent command.

[2026-12-28 04:09] COMPACTED:
(the context was summarized here)

[2026-12-28 04:10] ASSISTANT:
The kit compiles now. Those failures came from the old test setup, which didn't register the search plugin. The setup now has it, so I'm running again with the new tests.

[2026-12-28 04:11] ASSISTANT:
397 of 438 pass, and most of the failures are one more test setup missing the plugin. I'm fixing those along with the shipped-list tests, then running the shipped suites next to the kit's.

[2026-12-28 04:14] ASSISTANT:
`/query` is already a command, so I'm dropping that search word. My zoomed-out test was also sampling the card's border instead of its paper.

[2026-12-28 04:23] ASSISTANT:
All of the kit's own tests pass now. Ten of the shipped failures are lists and pages that need the new kind. The highlight timeout and crash looks like more than that, so I'm reading it.

[2026-12-28 04:31] ASSISTANT:
It stops on the second shape of the board, long before the search card. I'm reading what the command waits for, to tell whether this is my change or was already failing.

[2026-12-28 04:31] ASSISTANT:
The command stops in the query engine, on an ordinary shape. I'm sampling the test process while it's stuck to see what it's doing.

[2026-12-28 04:35] ASSISTANT:
The test isn't deadlocked. It's buried in one very slow redraw, almost all of it closing transparency layers. I'm checking whether my card's drawing opens them.

[2026-12-28 04:40] ASSISTANT:
The card reads as sketched in both appearances. I'm sending you the pictures and starting the whole suite and the app build in the background, with a code review of the diff alongside.

[2026-12-28 04:41] COMPACTED:
(the context was summarized here)

[2026-12-28 04:41] ASSISTANT:
I'm taking the second look at the search change, starting with the new files that no finding touches yet. The suite and the build are still running in the background.

[2026-12-28 04:42] ASSISTANT:
The review is finished, and I'm fixing all four findings now. The background suite is testing code I'm about to change, so I'll stop it and run it again afterwards.

[2026-12-28 04:45] ASSISTANT:
The four review findings are fixed, each with a test, and the tests for the GitHub kit, titles and `canvas draw` pass:

- **Failing searches:** searches are now asked last in each round, so ones GitHub fails on no longer hold up the plate or merge states.
- **Pasted links with words after them:** these paste as text instead of becoming a search for those words too.
- **Searches with `NOT`:** Open on GitHub no longer goes to the repository the search leaves out.
- **Upper and lower case:** `a OR b` and `a or b` are now two different searches when pasted or drawn, as they are on GitHub.

The last fix also touched Titles and Draw: a kind of shape can now say its names keep their case, and only searches do.

The whole suite is running now, and the app build follows it. One highlights test timed out earlier while the Mac was very busy, so I'm watching that one. I'll report back when both finish.

[2026-12-28 05:12] NOTICE:
background task completed: Background command "Run the whole suite, then build the app" completed (exit code 0)

[2026-12-28 05:12] ASSISTANT:
The app builds, and the highlights test passes this time. Five tests failed: four measure speed, but the `canvas draw` one could be mine, so I'll look at that first.

[2026-12-28 05:15] ASSISTANT:
The four review findings are fixed and the app builds, but I can't call this ready to land yet. Four speed tests are failing, and I don't know yet whether my change caused it.

- **The whole suite:** everything else passed, including the highlights test that timed out earlier. A `canvas draw` test also failed because its list of kinds didn't include the new one. I've updated the list and it passes.
- **The four speed tests:** they measure fuzzy matching, listing unnamed shapes in mentions, and two steps on 10,000-shape boards. They failed again when I re-ran them, while another session's tests were keeping the Mac busy.
- **What I'm checking:** the fuzzy matching code isn't touched by this change, but the other three build on Titles and Draw, which I did change. I'm running the same tests on a scratch copy of the commit I started from. If they fail there by about as much, the search card isn't the cause.

I'll report back when that run finishes.

[2026-12-28 05:18] NOTICE:
background task completed: Background command "Build the starting commit in a scratch copy and time the same tests" completed (exit code 0)

[2026-12-28 05:18] ASSISTANT:
GitHub search is built and reviewed, and nothing is committed yet. My change isn't what's failing the four speed tests: the same four fail by about as much on the commit I started from, on this busy Mac. Every other test passes, and the app builds.

**What you can do now**
- **Search card:** it lists the pull requests and issues a search finds and refreshes about every five minutes. Arrow keys move through the rows and Return opens one. Add to Board gives a pull request its own card.
- **`/search`:** type the search after it, in GitHub's own syntax, including `OR` and parentheses. Edit Search changes it later.
- **Pasted links:** a GitHub search link, or a repository's filtered pull request or issue list, becomes a search card.
- **Agents:** `canvas github search "…"` returns the results and leaves the board alone. In a drawing script, `github-search "…"` makes a card.

The review found four bugs, all fixed with tests. One fix reached outside the GitHub kit: Titles and Draw now let a kind of shape keep the case of its names, because `OR` and `or` are different searches.

**Worth knowing**
- A mistyped search says "Nothing found", because GitHub doesn't report search errors.
- A list link with no filter still pastes as text, and a link's sort order isn't carried over.
- The toolbar gains a Search tool with no key of its own.
- For a search with `OR` or parentheses that isn't about one repository, Open on GitHub uses your own `/pulls` or `/issues` page. Those pages need a sign-in, so I haven't checked that they show the right results.

To try it, open this worktree's build:

```bash
open /Users/zekenie/code/native-canvas/.claude/worktrees/jovial-jones-b8da9a/build/InfiniteCanvas.app
```

Want me to commit the GitHub search work and land it on main?

[2026-12-28 05:22] USER:
Land it on main
