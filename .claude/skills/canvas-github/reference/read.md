# What `canvas github` answers

```bash
canvas github [QUERY | --card '#ID'...] [--plate] [--watching '#ID' --every MINUTES]
canvas github add NAME... [--to GROUP]          # NAME: "acme/shop#431", "acme/shop#447 stack", "acme/shop" or a link; GROUP: a title or an id
canvas github search "SEARCH"                      # GitHub's own words, or a link to a page with a search on it
canvas github clear [QUERY] [--in GROUP]
canvas github allow rerun [--repo O/R] [--no | --pause | --forget]
canvas github allow land --card '#ID' (--at "TOKEN TOKEN" | --no | --pause | --forget)
canvas github unwatch --card '#ID'
```

All take `--board`. A member with nothing to say is left out. `QUERY` is [below](#asking-by-query).

## The read

`viewer` (whose account the app reads GitHub as), `asOf`, `stale` (some of what it asked for isn't fresh; with `--card` or `--watching`, of those cards), `trouble` (why), `mayRerun` (per repository: `yes`, `no`, `paused`, `never asked`), `cards`, `groups`, `searches`, `removedByYou`, and with `--plate`, `plate`.

**A pull request**, as a card or a stack's row: `name`, `title`, `author`, `turn`, `line`, `since`, `state` (`open`, `merged`, `closed`), `draft` (true for one that is, still open), `head`, `base`, `conflicts`, `behind`, `checks` (`passed`, `running`, `waitingForApproval`, `onSecondTry`, `failed`: each with `name`, `job`, `run`, `attempt`, `rerun`), `reviews`, `waitingOn` (who has been asked), `asks`, `about`, `says` (`text`, `shows`), `drawing` (`at`, `behind`: the head has moved since it was drawn), `land`, `clear`. A card also has `id`, `kind`, `in` (its group) and `selected`.

**A stack**: `name`, `heading`, `merged` ("1 of 4"), `rows` (the lowest first), `byHand` (a chain GitHub doesn't know, never landed by you), `turn`, `line`, `says`, `land`, `clear`, `watching`.

**A repository**: `name`, `turn`, `line`, `head` (of its main branch), `failed`, `latestRelease`, `open`, `about`, `says`.

**A search**, in `searches`: `id`, `search`, `count` (how many it finds). What they are is `canvas github search`'s to say.

A card with `trouble` and little else is one GitHub couldn't be asked about: say the words.

`rerun` and `land` are a yes, or `{"no": ...}` with every reason; either is a yes only where that card's own facts were confirmed by this read, so a yes in a `stale` read stands. `clear` is `true`, or `{"no": "from tomorrow"}`, or what keeps the card, with that shape's `id`.

**Plate**: `askedOfYou`, `reviewedByYou`, `yours`, `askedOfYourTeam`; `onBoard` marks what's there already.

A group's question is `"reviews for <login>"`, `"mine for <login>"`, or `"<query> for <login>"`: any open one on that person's plate the query finds, `"[checks=failed] for zed"`. Give one only to a group meant to hold all of it. `trouble` on a group says why its query can't be asked.

## Asking by query

What the cards say, `canvas query` reads: `[turn=yours]` finds work of all three kinds, `pull-request[author=priya][checks=failed]` one, `frame"To review" pull-request` those in a group. `canvas query-vocabulary` lists every value with what it takes.

| Kind | Its values |
|---|---|
| `pull-request` | `repository`, `number`, `headline`, `author`, `state`, `draft`, `turn`, `reason`, `since`, `checks` (`failed`, `waiting`, `running`, `passed`), `passed` (how many), `failed` (their names), `decision`, `reviews` (`by`, `says`, `at`), `waitingOn`, `conflicts`, `additions`, `deletions`, `comments`, `branch`, `base`, `createdAt`, `pushedAt`, `mergedAt`, `closedAt`, `mergedBy` |
| `stack` | `repository`, `state`, `turn`, `base`, `open`, `merged` (how many of each), `pulls` (each pull request in it, with the values above: `[pulls.author=priya]`) |
| `repository` | `turn`, `checks`, `passed`, `failed` (of its main branch), `branch`, `open`, `release`, `releasedAt`, `pushedAt` |
| `github-search` | `query` (what's searched for), `count` (how many it finds), `found` (the first 50: each `pull` or `issue`, `headline`, `repository`, `state`, `draft`, `updatedAt`: `[found.pull="acme/shop#431"]`) |
| `github-item` | `thing` (`issue`, `commit`, `branch`, `folder`, `file`, `release`, `run`, `account`, `page`), `headline`, `repository`, `state` (an issue's, a run's, or its checks'), `author`, `at` |

```bash
canvas query 'pull-request[state=open]' --by author --sum additions   # how many each has open, and how big
canvas query '[turn]' --by turn --by kind
canvas github '[turn=yours][checks=failed]'                           # the read, of those cards alone
canvas github '[checks=failed]' --plate                               # and of the plate, on the board or not
canvas github clear '[author=priya]'
```

- **A query sees what's on the board**, every board of the file. `--plate` with a query asks it of the plate too, each by itself, so it may say only what a pull request is, not where it is or what points at it. `unanswered` names those GitHub hasn't said enough of.
- **A `warnings` line that says some haven't answered means the count is low.** Say so, or ask again.
- One with a card of its own that's also in a stack's card counts once in each.
- `rerun` and `land` are no values: only this read says them.
- A formula reads the same: `count(inside[turn = 'yours'])` on a frame, `count(outgoing[state = 'merged']) / count(outgoing)` on a note with an arrow to each of its pull requests. It follows GitHub by itself, so it's the one way to put a count on the board.

## Asks

| In `asks` | Its words |
|---|---|
| `comment`, with `onLine` | `gh api repos/O/R/pulls/comments/ID` |
| `comment` | `gh api repos/O/R/issues/comments/ID` |
| `review` | `gh api repos/O/R/pulls/N/reviews/ID` |

## The other answers

- `search`: `count` (all GitHub finds) and `found`, the first 50 in its order: each `name`, `is` (`pull request`, `issue`), `title`, `state`, `updatedAt` and, where it has one here, `card`. Add `sort:updated-desc` to the search for the latest first. It costs GitHub one question; don't ask in a loop what a card can keep.
- `add`: each with `did` (`added`, `was there already`), `id` and `in`. A name GitHub hasn't, or can't be seen, refuses them all; so do more than ten.
- `clear`: `cleared`, and `kept`, each with `why`. Say what was kept when they asked for the clearing.
- `allow land`: `mayLand` and the `commits` it covers. `changed_since` names a row that moved or was left out, and its token now. Someone else's pull request is refused: only the person's own is landed.
- `busy`: the person is pressing or dragging on the board. Try again in a moment.
- `--watching`: `{"nothing new": true}` when nothing about the card changed since your last such visit; else the read with only that card. While `land` has a number you get the read every time, until it has landed.

A card left watched by nobody says so after a while ("Nobody watching since 10:04"). Picking a stack up again: read it, and the yes is still there for the commits it covered.

A merged pull request's commit on its base: `gh pr view N -R O/R --json state,mergeCommit`.

## github-act

```bash
github-act land  --card '#ID' [--board B]
github-act rerun --card '#ID' --job J [--board B]
```

It asks the app again, and does only what the app says yes to, as the account the app reads GitHub as.

| It ends | Meaning |
|---|---|
| 0, `landed …` | Merged, at that commit |
| 0, `queued …` | In the merge queue, not merged yet: look again next visit |
| 0, `re-running …` | The job was started again |
| 1, `not landed: …` | Nothing changed. The words say why; `gh acts as …` means `GH_TOKEN` or `gh auth switch` has another account in play |
| 2, `can't tell …` | It may have happened. Read the card again; don't send it again |
