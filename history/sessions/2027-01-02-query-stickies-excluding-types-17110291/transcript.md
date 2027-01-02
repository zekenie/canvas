# /query stickies excluding types

Claude Code session `17110291-4daf-4eb2-98c9-3b904f87a434`, 2027-01-02 02:48 to 2027-01-02 13:35 UTC, on `claude/heuristic-kilby-c01c3c`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2027-01-02 02:48] USER:
some ux bugs.

the schenario:

i made a board and added 3 stickies. then i added a 4th and made it a type. i blured all focus and typed `/query all stickies` and it got me the type too. now that's not what i meant, and it's a defensible enough treatment. but then i tried querying `all stickies that are not types` and it did the same thing. that's not defensible.

[2027-01-02 02:48] ASSISTANT:
I'll trace how `/query` turns words into a query, and what a type looks like to it.

[2027-01-02 02:55] ASSISTANT:
The query engine is fine: `sticky-note:not([schema])` leaves the type out, even a brand-new one. So the model must be writing a different query. Asking it now.

[2027-01-02 02:56] ASSISTANT:
Through the API key it's always right. Through Claude Code sign-in it already wobbled, with 2 of 8 first answers wrong. I'll check which one your app uses and sample that route harder.

[2027-01-02 02:56] GIT:
cd /Users/zekenie/code/native-canvas/.claude/worktrees/gracious-carson-eae35d
grep -rn "signInMethod\|UserDefaults" Sources/LanguageModels | cut -c1-200 | head -12
defaults read com.example.InfiniteCanvas 2>/dev/null | grep -v -i "key\|token" | grep -i "sign\|claude\|model\|method" | head
ls -la "$HOME/Library/Application Support/InfiniteCanvas/sign-in"; cat "$HOME/Library/Application Support/InfiniteCanvas/sign-in" 2>/dev/null | head -c 60
echo; git log --oneline -1 main; git merge-base HEAD main; ls -la --time-style=+%F /dev/null 2>/dev/null; stat -f "%Sm %N" /Users/zekenie/code/native-canvas/build/InfiniteCanvas.app/Contents/MacOS/* 2>/dev/null; pgrep -lf InfiniteCanvas | cut -c1-200

[2027-01-02 03:01] ASSISTANT:
The test wants whole queries in the prompt, not fragments. Rewording that, then rebuilding.

[2027-01-02 03:02] ASSISTANT:
The offline checks pass, including the new doc examples on the story file. Now the real check through Claude Code, your route, plus the existing type cases to catch regressions.

[2027-01-02 03:05] ASSISTANT:
Any "of no type" example pulls the model toward it. So I'll drop that example, keep one plain rule, and run the old prompt alongside for comparison.

[2027-01-02 03:17] ASSISTANT:
Sonnet gets your question right even with the old prompt, and the new prompt does no harm there. I'll write this up in the eval notes and run the full suite.

[2027-01-02 03:24] ASSISTANT:
`/query all stickies that are not types` now leaves the type out, but the prompt fix makes a few other questions worse on your setup. Nothing is committed yet.

**Cause:** your app asks Haiku through your Claude Code sign-in. I rebuilt your board and got the same result. Haiku sometimes wrote a query for "stickies that aren't *of* a type". A type isn't of a type either, so it stayed in. The prompt never said how to leave types out, and now it does. I left `all stickies` including the type, since you called that defensible.

| Right answers | Old prompt | New prompt |
|---|---|---|
| "Which are / aren't types" questions, Haiku on your sign-in | 92 of 110 | 109 of 110 |
| Five older questions, Haiku on your sign-in | 46 of 60 | 36 of 60 |
| Older questions, Haiku with an API key | not rerun | 432 of 436 |
| Same five older questions, Sonnet on your sign-in | 30 of 30 | 30 of 30 |

The bigger problem is Haiku through Claude Code. It thinks less there and gets a lot wrong with either prompt, such as "students who don't have a pet". Sonnet on the same sign-in also got all 42 of the type questions I gave it right with either prompt, at about the same speed. By API prices it costs about 18 times more per question, so expect it to use more of your Claude plan.

**Tests:** I added your board and 11 questions to the prompt's test cases. The full suite passes except for two tests:
- **Neighbors:** one test failed during the full run, then passed when I ran that suite alone.
- **Query benchmark:** "queries cost a drag event nothing" fails every time. It removes the queries plugin, which the calendar cards now need. I changed no app source, so this isn't from my change.

Should I switch English questions (`/query` and `canvas query --ask`) to Sonnet when you're signed in through Claude Code, and keep Haiku for API keys?

[2027-01-02 03:30] USER:
hm, can you step back and give me some advice. this app has one user: me. i aspire to get a single other human to use it, like my wife. if it blew up, i'd be thrilled, but it won't.  everyone has an app like this they're working on. 

what should my strategy for model execution be here. i don't want to lock people into claude, and want to support a few LLM calls in the app that gives them flexibility about how to run it. i have a claude plan and that's how I want to run it for cost reasons. but i didn't realize there was any performance difference. i'm not happy about that. Take a step back. what's the move

[2027-01-02 03:30] ASSISTANT:
I'll check two facts this depends on: how many places in the app name a Claude model, and what Anthropic allows when other people use an app through their Claude plans.

[2027-01-02 03:31] ASSISTANT:
**Run the small calls on your API key, keep your plan for the big ones, and don't build a provider picker yet.**

**Cost:** the plan isn't saving you much on these. A `/query` is about 13,000 tokens in and 300 out. At [Haiku 5.5's reported price](https://techenclave.com/news/items/claude-haiku-5-5-launches-with-0-10-input-pricing-for-shorter-prompts), that's about $1.50 per thousand questions, and it gets 99% right. Your plan makes that call free but worse. My Sonnet suggestion only patched the wrong route, so skip it. The Prompt kit is different: its runs can be long and use a bigger model, so the plan makes sense there.

**The surprise:** the gap was measured in October (87% against 99%) and written in the repo's docs, but the app never told you. Each prompt is tuned to one model reached one way, so every extra option you offer is another combination to test, or another surprise like this one.

**Lock-in:** you're mostly fine already. Every text-model call goes through one interface, and only a handful of places name a Claude model. When a real person wants something else, add one OpenAI-compatible connection, which would cover OpenAI, OpenRouter and local models. Label it "untested" and stop there.

**Your wife:** give her an API key with a low spending cap, which should cost very little. Don't have her sign in with a Claude plan: [Anthropic's rules](https://code.claude.com/docs/en/legal-and-compliance) bar third-party apps from offering that login or running on users' plans. I couldn't find a clear answer on your own personal use. Before you share the app, that sign-in should come out of her version.

You can try this today by switching Settings › Claude to your API key, which is already saved. For now that's one switch for everything, so Prompt kit runs would be billed to the key too.

Want me to split that switch, so the small calls use your API key and the Prompt kit stays on your plan?

[2027-01-02 03:40] USER:
we can move to a model call. model interoperability is important to me. i want this to be clean and keep my options open

[2027-01-02 03:40] ASSISTANT:
I'm reading "model call" as calling a model's API directly rather than through Claude Code. Since you want this clean, I'll read how the current code is joined up and bring you a short plan before I change anything.

[2027-01-02 03:41] ASSISTANT:
**Most of this is already clean: every feature goes through one interface. Claude still leaks through in four places:**
- Five places name Haiku outright.
- Requests carry Claude-only settings.
- Error messages say "Anthropic".
- One sign-in switch covers everything.

**The design:** a feature asks for "the small model" and never names one. A *connection* (a service plus your key) decides which model that is. Adding a provider later means adding one connection, with no changes to features.

1. **Commit the types fix** on its own. It holds up by key: 432 of 436 on the older questions.
2. **Take Claude out of the features.** Questions, formulas from words, type sync, field filling and the rest ask for the small model. Model names, Claude-only settings and error wording move into the connection.
3. **Split the switch.** Small calls always use an API connection, never Claude Code, which ends the quality gap you hit. They'd use your saved key straight away. The Prompt kit keeps your Claude plan and its own model menu.
4. **Add one OpenAI-compatible connection:** an address, a key and a model name. That covers OpenAI, OpenRouter and local models.
5. **Make quality visible.** The existing prompt tests can run against any connection, and Settings marks a model "Untested" until they have.

I told you earlier to hold off on step 4. Since keeping your options open is a real goal, I'd now build it: an interface with only Claude behind it will quietly take Claude's shape again.

**What this doesn't give you:** equal quality everywhere. The prompts are tuned on Haiku, so another model will run but may answer worse until it's tested. Without an API connection, the small features would say "Not signed in" rather than fall back to your plan.

Yes/no checks (TypeSafe) and embeddings (OpenAI) already have their own interfaces, so I'd leave those alone.

Should I build this, starting with the types fix as its own commit?

[2027-01-02 03:42] USER:
wait like say less but explain

[2027-01-02 03:42] ASSISTANT:
Right now the app's features ask for Claude Haiku by name. I'd change them to ask for "the small model", and one setting would decide what that is: Claude, OpenAI, or something running on your Mac. Switching would mean changing that setting, not the code.

- **Small stuff**, like `/query`, would use an API key. That's more accurate than going through Claude Code, and costs about $1.50 per thousand questions.
- **The Prompt kit** would stay on your Claude plan, since its runs are the big ones.

The catch is that my prompts are tuned for Haiku. Another model would work but might answer worse, so Settings would say "Untested" until I've run the tests on it.

Should I build it?

[2027-01-02 03:42] USER:
how does it ask for the small model

[2027-01-02 03:42] ASSISTANT:
Each request already has a `model` field. Today a feature puts Claude's name in it:

```swift
ModelRequest(system: prompt, messages: [question], model: "claude-haiku-5-5", effort: "high")
```

It would put a size there instead:

```swift
ModelRequest(system: prompt, messages: [question], model: .small, effort: .high)
```

The feature hands that to the app, and the connection you picked in Settings fills in the real name just before sending:

| Connection | `.small` becomes |
|---|---|
| Claude | `claude-haiku-5-5` |
| OpenAI, OpenRouter or local | the model name you typed in Settings |

`effort` is how hard the model should think. The connection translates that too, or drops it if the model has no such setting.

The Prompt kit is the exception: you choose an exact model there, so it would keep sending a specific name.

[2027-01-02 03:43] USER:
ok you need to think through the ux of configuring this for a user

[2027-01-02 03:43] ASSISTANT:
I'll look at what Settings shows today, then mock up the screens rather than describe them.

[2027-01-02 03:43] ASSISTANT:
Setup is one step: paste a key. Everything else is already chosen, and you only touch it if you want to.

- **Your wife:** she types `/query`, clicks **Set up…**, pastes the key you gave her, and her question runs. She never has to choose a provider or model.
- **You:** your saved Claude key carries over, so you'd start at screen 3. "Prompts run on" keeps the Prompt kit on your Claude plan, and only shows if Claude Code is installed.
- **Another provider:** paste its key over the old one. There's one key at a time, so it's always clear what's running and who's billing you.
- **A local model:** give its address and pick from the models it reports.
- **"Untested"** shows beside any model I haven't run the prompt tests on. That's the warning you should have had about Claude Code.

The TypeSafe and OpenAI panes would move under "Optional", named for what they do. TypeSafe's would be "Rule checking", for example. Nobody should meet three key fields on day one.

The cost of this simplicity is that you can't use one provider for questions and another for formulas. I'd leave that out until you actually want it.

Should I build it this way?

[2027-01-02 03:44] USER:
Build it
Types fix committed first, then the connections, the new AI pane and Set up…

[2027-01-02 03:44] ASSISTANT:
Starting with the types fix as its own commit. At the same time I'll read the rest of what the connections will touch.

[2027-01-02 03:44] GIT:
cd /Users/zekenie/code/native-canvas/.claude/worktrees/gracious-carson-eae35d
git diff --check && git diff -- Shipped Tests/CompositionTests/QueryPrompt.swift docs | grep '^[+-]' | cut -c1-260
git add Shipped/ask-prompt.txt docs/query-language.md scripts/query-prompts/README.md scripts/query-prompts/cases.tsv Tests/CompositionTests/QueryLiveTests.swift Tests/CompositionTests/QueryPrompt.swift Tests/CompositionTests/main.swift Tests/CompositionTests/QueryStickiesBoard.swift
git commit -q -F - <<'EOF'
"Stickies that are not types" leaves the types out: the prompt says how, where it only said how to find them

Asked in the command bar for the stickies that are not types, on a board of three notes and one just
made a type, `/query` selected the type too. The engine was right; the model had written
`sticky-note:not(:is-a(*))`, the notes of no type, and a type is mostly of no type itself. The prompt
taught `sticky-note[schema]` for the types and never the other way round, nor that being a type and
being of one are two things.

It now says both, in one rule and one example. An example for "of no type" beside it was tried and
taken out: the model then answered "not types" with it on a board whose notes are of types, wrong 8
times of 10.

Measured with the real model on a board like that one (n01 to n11, 10 runs each): through Claude Code
92 of 110 before, 109 of 110 after; with an API key every older case held, 432 of 436. Through Claude
Code five older cases got worse (46 of 60 to 36): Haiku thinks less there and is unreliable with
either prompt, which is the next change's to end, by asking small questions over an API alone.

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>
EOF
git log --oneline -1; git status --short

[2027-01-02 03:47] COMPACTED:
(the context was summarized here)

[2027-01-02 03:48] ASSISTANT:
Now the connection itself: what's saved, the OpenAI-compatible client, and the router.

[2027-01-02 03:52] ASSISTANT:
The connection code is in place; now I'm writing the AI pane and the "Optional" group.

[2027-01-02 03:59] ASSISTANT:
The pane and Set up… are written; building now while I write the tests for the connections.

[2027-01-02 04:03] ASSISTANT:
Most language-model tests pass; fixing the last four, then the rest of the suites.

[2027-01-02 04:05] ASSISTANT:
Still building the test suites; meanwhile adding renders of the new Settings pane so you can see it.

[2027-01-02 04:07] COMPACTED:
(the context was summarized here)

[2027-01-02 04:08] ASSISTANT:
Three test modules left to fix, plus some long doc lines; then the full run.

[2027-01-02 04:09] ASSISTANT:
The run stopped at the lint (long doc lines), now fixed. Running every test again.

[2027-01-02 04:09] ASSISTANT:
Local addresses work from the app with no extra permission. I'm waiting on the full test run, and planning the commits meanwhile.

[2027-01-02 04:09] ASSISTANT:
The full test run is still building. I'll pick up when it finishes: fix whatever fails, then the live check, the pictures and the commit.

[2027-01-02 04:17] NOTICE:
background task completed: Background command "Run every test" completed (exit code 0)

[2027-01-02 04:17] ASSISTANT:
CompositionTests and most others pass. Eight failures are left to fix, in four modules, plus the one that failed before my change.

[2027-01-02 04:30] ASSISTANT:
Live: 7 of 7 right each way, through the saved Claude key (the one "failure" is a case name I mistyped). Now the pictures.

[2027-01-02 04:31] ASSISTANT:
Pictures match the mockup. One last full run, since I touched the pane after the previous one (VoiceOver heard its two menus with no name).

[2027-01-02 04:31] ASSISTANT:
The AI pane, the connections and Set up… are built; the pictures above are the real thing. The last full test run is going now, and I'll commit when it passes.

[2027-01-02 04:35] NOTICE:
background task completed: Background command "Run every test again" completed (exit code 0)

[2027-01-02 04:35] GIT:
cd /Users/zekenie/code/native-canvas/.claude/worktrees/gracious-carson-eae35d
M=/private/tmp/claude-501/s/848874338448/scratchpad/msg.txt
python3 - $M <<'EOF'
import sys
p=sys.argv[1]; s=open(p).read()
a="A thousand questions cost about $1.50 on Haiku 5.5."
assert a in s
s=s.replace(a,"A thousand questions come to about $1.50 at Haiku 5.5's reported price.")
open(p,'w').write(s)
EOF
git add -A && git commit -q -F $M && git log --stat -1 --format='%h %s' | tail -3 && git status --short | wc -l && git log --oneline main..HEAD && git log --oneline HEAD..main | wc -l

[2027-01-02 04:36] ASSISTANT:
It's built, in two commits on this branch: the types fix, and the connections with the new AI pane and Set up….

- **Your questions:** they now go through the Claude key you already had saved, so there's nothing to set up. They never use Claude Code, even with no key. Prompts still run on your Claude plan.
- **Someone new:** they see "Needs an API key" with **Set up…**, then a single field to paste a key into. The app works out whose key it is, picks a model and tests it. The command bar then asks the question again by itself.
- **Checks:** I asked seven real questions through your key, including your "stickies that are not types", and all seven came back right. Every test passes except one benchmark, "queries cost a drag event nothing", which failed before this work too.

**What it doesn't do yet:**
- OpenAI, OpenRouter and local models are built but have only been run against fake replies. Settings marks them "Untested", and pressing Test there only checks that the model answers, not how well.
- Prompts still run only on Claude.
- One connection serves every feature, so you can't use one provider for questions and another for formulas.
- The old Claude pane's Test button for Claude Code and its "Install Claude Code" link are gone.

Under Optional, I named the OpenAI embeddings key "Measuring links", because that's all it's used for.

To try it:

```bash
open /Users/zekenie/code/native-canvas/.claude/worktrees/gracious-carson-eae35d/build/InfiniteCanvas.app
```

Want me to review the code and then land both commits on main?

[2027-01-02 13:24] USER:
Review, then land
I review both commits, fix what I find, then merge to main

[2027-01-02 13:25] ASSISTANT:
I've read the whole change; three small bugs and two wording slips to fix before it lands.

[2027-01-02 13:27] ASSISTANT:
Fixing the five now, then testing what they touch.
