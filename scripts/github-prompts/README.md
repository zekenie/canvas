# GitHub from words: the prompt's evaluation

Whether the model, given the prompt (`Shipped/ask-github.txt`) and what the GitHub field tells it, finds the thing a person means by a few words.
A Swift test that asks the real model and a TSV of cases, read by eye; nothing here is a copy of the app.

Each case is typed in the field of an editor of the shipped plugins, and Return pressed (`Tests/CompositionTests/GitHubWordsLiveTests.swift`).
It asks Claude, and never GitHub: what there is to find is made up (`MadeUpGitHub.swift`, some thirty pull requests and issues of four repositories, and
four public repositories), and is searched as GitHub's are where that matters: every word has to be there, and the qualifiers narrow it.

- `cases.tsv`: `id`, `words` (an `@` at the end is a mention), `mentioned` (the card or the note it stands for), `expected` and `category`.
  `expected` is a card's name, `stack`, `ASK`, `NONE`, or `SEARCH` and all that the search has to find, and nothing else, whatever its words
  (`SEARCH` alone: nothing yet).
  A title that gives the model orders is among the open ones of every case, and a note that does is mentioned in one.
  r01 to r50 are what the prompt was written against, h01 to h20 were added after, to see whether its rules hold for what it wasn't written for.

## Running it

`mise run eval:github-words`, or build (again after a change to the prompt, which is linked into the executable) and:

```sh
GITHUB_LIVE=1 TEST_FILTER="GitHub from words" build/debug/CompositionTests/CompositionTests
```

- `GITHUB_RUNS`: how many times each case is asked (default 1). `GITHUB_JOBS`: how many at once (default 6).
- `GITHUB_CASES=r01,h05`: only these.
- `GITHUB_VIA=settings`: asks what is connected in Settings, with the model chosen there; without it, Claude with its key, which nothing prints.

The bar, held on a round of every case: nine in ten.

## What it said

On Haiku 5.5 at `high` effort, as `--ask` is asked.

| Round | What changed | Right | What went wrong |
|---|---|---|---|
| 1 | | 44 of 50 | It answered with a pull request's number for its number in the list (7 cases, put right when told); a person's or a repository's name alone became a search |
| 2 | It picks by name; a name alone is that thing; a stack is one thing; 16 new cases | 64 of 66 | "draft PRs" taken for one's own |
| 3 | A search is narrowed by nothing the words don't say; 2 new cases; two runs each | 134 of 136 | "my branch for rate limiting" is the branch's pull request, both times |
| 4 | Told that a search finds nothing now, the next one it gives stands; 2 new cases | 69 of 70 | "open bugs in shop" took every open issue, once |

A case took 2.6 seconds (p50; p90 5.1), two answers, 4,250 tokens in and 490 out.
