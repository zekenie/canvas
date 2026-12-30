# GitHub kit PR search syntax

Claude Code session `58bc6498-8f34-43e6-9e74-1a319f2196ab`, 2026-12-30 14:40 to 2026-12-30 19:19 UTC, on `claude/festive-goodall-30aa89`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-30 14:40] USER:
feedback on github kit search

when i copy my gh search string from my pull requests view, it doesn't work, i think we might be using a different pr search syntax?

[2026-12-30 14:41] ASSISTANT:
I'll look at how the kit runs a search and compare it with what GitHub's pull requests page gives you to copy.

[2026-12-30 14:41] ASSISTANT:
Plain qualifiers work the same in either type, so it's something more specific. I'll see whether a search card on your board holds the string that failed, and read the rest of the code meanwhile.

[2026-12-30 14:43] AGENT Read GitHub's pull requests search docs:
Read these pages and report, precisely, everything they say about SEARCH SYNTAX on github.com's pull requests dashboard (github.com/pulls) and repository pull request/issue lists:
1. https://github.blog/changelog/2026-07-09-new-pull-requests-dashboard-is-now-generally-available/
2. https://github.blog/changelog/2026-03-26-new-pull-requests-dashboard-is-in-public-preview/
3. https://github.blog/changelog/2026-04-23-global-pull-requests-dashboard-moves-to-opt-out-public-preview/
4. https://github.blog/changelog/2026-09-21-refreshed-repository-pull-requests-page-generally-available/
5. https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/filtering-and-searching-issues-and-pull-requests
6. https://docs.github.com/en/search-github/searching-on-github/searching-issues-and-pull-requests
7. https://docs.github.com/en/search-github/getting-started-with-searching-on-github/understanding-the-search-syntax
I need: each qualifier named that is new or special to the dashboard (e.g. review-involves, team-review-requested-user) with what it is defined to mean; whether a comma list means OR (label:bug,wip; is:open,closed; repo:a,b); relative dates such as @today, @today-7d, their units and which qualifiers take them; AND/OR/parentheses and nesting limits; and anything said about these being, or not being, supported by the REST or GraphQL API. For each point give the page it is from, and say plainly which pages failed or say nothing on a point. Do not fill gaps from me […5 more chars]

[2026-12-30 14:44] ASSISTANT:
The docs don't mention relative dates at all, so your real page is the best evidence. I'll read it now.

[2026-12-30 14:46] ASSISTANT:
Every view's count matches the kit's query exactly (302, 1,685, 8, 776 and 1). One more try at the link check, with the stand-ins made public.

[2026-12-30 14:46] ASSISTANT:
The syntax isn't the problem, as far as I can tell. I took the search strings from the views on your pull requests page and ran them through the kit's own query. The counts match exactly (776 authored, 302 review requests, 1,685 involving you).

I found three other things that would make a search fail. I don't know which one you hit, since I haven't seen your exact string or what the card said.

1. **[redacted: an organization] is hidden from `gh`, which is my best guess.** The kit searches through your `gh` login, and [redacted: an organization] requires single sign-on that this login hasn't been given. GitHub leaves those pull requests out without an error, so the card says "Nothing found" while your signed-in browser lists them. To fix it now, run this and authorize [redacted: an organization] on the page it opens (I haven't run it):

```bash
gh auth refresh -h github.com
```

2. **Links from GitHub's new pull requests page are misread.** Pasting `github.com/pulls/authored?q=…` makes a card for a repository called "pulls/authored", and `/search` rejects the link as "Not a search". The kit only knows the old `/pulls?q=…` form.
3. **Your main app is too old.** The copy running from your main checkout was built December 26, and search landed on December 27. It needs a rebuild and relaunch before `/search` works there.

I'd fix the first two in the kit:
- **Sign-on:** a search card, and `canvas github search`, would say "[redacted: an organization] needs single sign-on" when results are being left out. GitHub's API does report this, just not on the search itself.
- **Links:** the Authored, Assigned, Involves and Review requests links would become searches, with or without a `?q=`. Inbox isn't a search, so it would stay text. None of them would become a repository card.

If it still fails after you authorize [redacted: an organization], send me the string and what the card says.

Should I go ahead with those two fixes?

[2026-12-30 18:11] USER:
tldr

[2026-12-30 18:11] ASSISTANT:
Your search syntax is fine. Most likely `gh` isn't authorized for [redacted: an organization]'s single sign-on, so GitHub silently hides those pull requests and the card says "Nothing found". Run this and authorize [redacted: an organization] on the page it opens:

```bash
gh auth refresh -h github.com
```

Also, your main app was built the day before search landed, so rebuild it.

I'd fix two things in the kit: say "[redacted: an organization] needs single sign-on" instead of "Nothing found", and read links from GitHub's new pull requests page, which currently turn into bogus repository cards.

Should I make those two fixes?

[2026-12-30 18:13] USER:
nope, not the case, i did this on my work computer and it was authorized

[2026-12-30 18:13] ASSISTANT:
That rules out my main guess. I also dismissed your syntax idea too quickly: I only compared GitHub's four built-in views, not the things people write in their own. I'll run those on the real page and through the kit's query, side by side.

[2026-12-30 18:18] ASSISTANT:
You were right and I was wrong: the search syntax does differ. GitHub's pull requests page understands relative dates like `updated:>@today-7d`, but the API our kit uses doesn't. It finds nothing and gives no error, so the card says "Nothing found".

I ran the same search both ways: `updated:>=@today-365d` finds 153 on the page and 0 through the kit. With the actual date written in, the kit finds 153 too. I still haven't seen your string, so if it has no `@today` in it, paste it here, because then it's something else.

I'd fix three things in the kit:
- **Relative dates:** put the real date in each time the card asks GitHub. The card keeps your words, so `@today-7d` stays current. Days, weeks, months, years and ranges all work on GitHub's page, so I'd cover them all.
- **Pasted links:** links from the new page, like `/pulls/authored?q=…`, become a search. Today they become a card for a repository called "pulls/authored".
- **Opening a card on GitHub:** searches with `OR` or parentheses open `/pulls?q=…` unless they're about a single repository. The new page ignores that and shows "Authored by me", so I'd use an address that keeps the search.

Should I make these three fixes?

[2026-12-30 18:26] USER:
can you, i don't know, do a TOUCH of research about this topic before propsing things

[2026-12-30 18:26] ASSISTANT:
Fair. I've been testing guesses one at a time instead of reading up on it. I'll go to the sources: GitHub's docs in full, its changelog, the `gh` CLI's own issues on this, GitHub's community forum, and what we wrote down when search was built.

[2026-12-30 18:28] ASSISTANT:
The documented five-operator limit doesn't apply to the kit's kind of query: 12 `OR`s work fine. Deep nesting found 0, so I'll check where that starts and whether the page does the same.

[2026-12-30 18:29] ASSISTANT:
GitHub has two search syntaxes, and the API our kit uses matches neither exactly. I ran the same searches in all three places:

| | Pull requests page | Global search page (`/search`) | API our kit uses |
|---|---|---|---|
| `updated:>=@today-365d` | 153 | 0 | **0** |
| two `repo:` words, no `OR` | 0 (must match both) | 110 (either one) | 0 (must match both) |
| `OR` and parentheses | yes | no | yes |

- **For strings copied from your pull requests page, `@today` is the only difference I found.** It works on repository pull request pages too. GitHub's docs only [describe it for Projects](https://docs.github.com/en/issues/planning-and-tracking-with-projects/customizing-views-in-your-project/filtering-projects), which is why it's easy to miss.
- **Other tools fill in the date themselves.** [VS Code's pull request extension](https://github.com/microsoft/vscode-pull-request-github) and [gh-dash](https://github.com/dlvhdr/gh-dash) both do. A `gh` maintainer [suggests the same](https://github.com/cli/cli/issues/12901).
- **The `repo:` difference is deliberate.** GitHub [announced it](https://github.blog/changelog/2025-03-06-github-issues-projects-api-support-for-issues-advanced-search-and-more/) with this API, and `gh` [adds the `OR`s itself](https://github.com/cli/cli/pull/11638).

The research changed my proposal:
1. **Relative dates:** replace `@today-7d` with the real date each time the card asks GitHub. The card keeps your words.
2. **Pasted links:** read links from the new pull requests page as searches. For links from global search, join several `repo:`, `org:` or `user:` words with `OR`, so they find what that page found.
3. **Opening a card on GitHub:** open pull request searches at `/pulls/authored?q=…`, which kept an `OR` search intact (110 found). The addresses we use now either drop the search or don't understand `@today`. I haven't checked the equivalent for issues, so I'd do that first.

I still haven't seen your string. If it has no `@today` in it, this won't fix it, and I'd need the string.

Should I build these three?

[2026-12-30 18:35] USER:
tldr

[2026-12-30 18:35] ASSISTANT:
You were right: your pull requests page understands `@today` (as in `updated:>@today-7d`), but the API our kit uses doesn't, so it finds nothing.

The fix is to fill in the real date each time the card asks GitHub, which is what other tools do. I'd also fix two related bugs: links pasted from GitHub's search pages are misread, and some cards open the wrong page on GitHub.

This only helps if your string has `@today` in it. If it doesn't, send me the string.

Should I build it?

[2026-12-30 18:40] USER:
so the gh api offers no way to parse the format availible in their product? has anyone written about this

[2026-12-30 18:40] ASSISTANT:
I've only tried one of GitHub's search types properly, so I'll check the rest before saying no, and look for anyone who has written it up.

[2026-12-30 18:41] ASSISTANT:
Right, I found no way to do it. The API reads the rest of the format, just not `@today`. I tried the same search through all six routes (four GraphQL search types, plus REST with and without `advanced_search`). Each one found 0 with `@today-365d` and 153 with the real date. I also found nothing in the GraphQL schema for reading your saved views.

Very little has been written about it, and nothing I found says outright that the page accepts `@today` and the API doesn't. The closest are:

- **[cli/cli issue 12901](https://github.com/cli/cli/issues/12901) (March 2026, still open):** someone asks for relative dates in `gh`. A maintainer's answer is to work out the date in your shell, and another comment says relative dates aren't supported.
- **[An older Q&A](https://devhide.com/when-searching-issues-or-pull-requests-in-github-can-you-specify-a-date-relative-to-today-36630008):** the same question about GitHub's website, answered with a bookmarklet that fills in the date.
- **GitHub itself:** its docs only cover `@today` [for Projects](https://docs.github.com/en/issues/planning-and-tracking-with-projects/customizing-views-in-your-project/filtering-projects). I found nothing about it in the issue search docs or in the changelog posts I read.

My guess is that the page swaps in the real date before it searches, so the search engine never sees `@today`. That's the same thing I'm proposing for our cards.

[2026-12-30 18:42] USER:
ok build it

[2026-12-30 18:42] ASSISTANT:
Building it. Before writing code I'll settle the open details: how GitHub counts months, where issue searches should open, and which repeated words the global search page treats as "any". A baseline test run goes alongside.

[2026-12-30 18:45] ASSISTANT:
`owner:` and `mentions:` behave the same way, so they join the list. I'll also straighten the list-reading code, which hid a side effect inside a check, then write the tests and docs.

[2026-12-30 19:03] ASSISTANT:
The review found two real gaps in the new code, and I'm fixing both now. First I'll check whether the full test run is finished, so I don't edit files under it.

[2026-12-30 19:05] ASSISTANT:
It's still building, and its result would be out of date after these fixes. I'll stop that run, fix, and start it again.

[2026-12-30 19:06] ASSISTANT:
The search fix is built, and its own tests pass. The full test suite is still running, and I'll report the result when it finishes. Nothing is committed yet.

- **Relative dates work:** `updated:>@today-7d` now finds what GitHub's page finds. The card keeps your words, so it stays the last seven days. I ran nine searches through the new code against GitHub, and every count matched, including 153 for the search that used to find 0.
- **Pasted links work:** links from the new pull requests page become searches. `/pulls/authored`, `assigned`, `involves` and `reviews` work even with no search in the link. Global search links that repeat a word, such as two `repo:`s, now find what that page found.
- **Cards open the right page:** opening a search card on GitHub keeps the whole search, including `OR` and `@today`.

A review of the change found two gaps, both now fixed: repeated `language:` or `state:` words in a pasted link, and a relative date after a phrase with an escaped quote in it.

I tested the search code directly, not by clicking through the app. I also still haven't seen your original string, so try that one first. The app is rebuilding now; once I report back, this opens it:

```bash
open /Users/zekenie/code/native-canvas/.claude/worktrees/festive-goodall-30aa89/build/InfiniteCanvas.app
```

[2026-12-30 19:10] USER:
land it once the tests pass

[2026-12-30 19:10] ASSISTANT:
Will do. While the suite runs, I'll read how landings are done here, so the commit is ready to go.

[2026-12-30 19:10] ASSISTANT:
Main has moved on by three commits, including a new lint that runs in every build. I'll check for overlap now and draft the message while the suite finishes.

[2026-12-30 19:11] ASSISTANT:
None of main's new commits touch the files I changed, and the message is drafted. I'm waiting on the full suite now. When it passes, I'll move the change onto the latest main, run the new lint, add this session's record and land it. If anything fails, I won't land it and I'll tell you what failed.

[2026-12-30 19:19] NOTICE:
background task completed: Background command "Rebuild the app, then run the whole suite" completed (exit code 0)

[2026-12-30 19:19] ASSISTANT:
The run finished. I'll confirm every executable passed, then commit on top of the latest main, run the lint, and write the record.

[2026-12-30 19:19] GIT:
S=/private/tmp/claude-501/s/360940925495/scratchpad
cat /private/tmp/claude-501/-Users-zekenie-code-native-canvas--claude-worktrees-festive-goodall-30aa89/58bc6498-8f34-43e6-9e74-1a319f2196ab/tasks/bm2stidwu.output; echo "suites passed: $(grep -c 'passed, 0 failed' $S/full.log), failed: $(grep -c 'passed, [1-9][0-9]* failed' $S/full.log)"
tail -1 $S/full.log | grep -q 'all test executables passed' || { echo "NOT ALL PASSED"; exit 1; }
git add -A && git status --short && git commit -q -F $S/message.txt && git rebase main 2>&1 | tail -1 && python3 scripts/lint.py; echo "lint exit $?"
python3 .claude/skills/history/condense.py --self
