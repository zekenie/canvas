# The GitHub kit

The GitHub kit (`Sources/GitHub`, product): anything with a page on GitHub as a card that keeps itself right, found from one field.
The module and its parts, the two sorts of plugin, what a file keeps of a card, how GitHub is asked (the person's own `gh`), the hub and its pace,
whose turn it is, a card's words and looks, opening, the field (a link or a description), links pasted as cards, what a person answered an agent,
and how all of it is tried without GitHub.

Related: [kits](kits.md), [titles](titles.md), [boards](boards.md), [subboards](subboards.md), [clipboard](clipboard.md), [drawings](drawings.md),
[selection](selection.md), [command line](command-line.md), [pull requests](pull-requests.md), [language models](language-models.md) (`Programs`,
which runs `gh` too) ([every topic](../../CLAUDE.md#map)).

The field and the cards of every other page were drawn first (https://claude.ai/artifact/KnT5pxNK3WBe5EceXrRjoC).
The plan is the owner's doc "GitHub kit" (https://claude.ai/artifact/QveFv4U6RfWRqC6PYYTxhf).

## Architecture

- **What it's for**: an agent keeps a board of what's on a person's plate, and the cards say by themselves whose turn it is.
  So the app asks GitHub and never writes to it, and an agent writes which cards are there and never what GitHub says of them.
- **The module** is one product, in parts (`Package.swift`'s table): `Names` (what a thing on GitHub is called, the kinds' props, a line's token,
  a group's question), `Facts` (what GitHub says, as plain values), `Client` (asking it), `Turn` (whose turn, a card's words, the verdicts: all pure),
  `Hub` (when to ask, what's known, an editor's reading of it), `Values` (what queries and formulas read of a card),
  `Cards` (what every card shares), a part a kind (`PullRequests`, `Stacks`, `Repositories`, `Searches`, `Items`), `Asking` (the field),
  `Groups` (what a group is missing, adding, clearing) and `Agents` (the commands, what a person lets an agent do, watching).
- **Two sorts of plugin** (`GitHubPlugins.swift`).
  A kind's plugin holds the shape, its title and its looks, `GitHubAskingPlugin` the field, its tool and its command,
  and they join the kit (`GitHubKit`, File ▸ Kits ▸ GitHub, `github`):
  a kit that's off hides everything its plugins give a switched point, and leaves the shapes drawn.
  `GitHubPlugin` is in no kit: the hub, each editor's `GitHubBoard` and `GitHubGroups`, how a card opens, Open on GitHub, links pasted, groups and clearing,
  the agent's commands and the Settings pane, so a card on a board has its whole menu with the kit off.
  Pasting a link doesn't turn the kit on.
- `GitHubPlugin` is an `OutwardPlugin`: made from nothing it runs `gh`, keeps a folder and opens the browser, so a test hands it a client and an opener
  (`ShippedPlugins(gitHub:)`: an empty `ScriptedGitHub` unless it passes one).
  Making the plugin does nothing outside: the hub reads its folder and asks for the first time when an editor wants something.

### Names and what a file keeps

- **A card's name is its identity**: `acme/shop#431`, `acme/shop#447 stack`, `acme/shop` (`PullName`, `StackName`, `RepoName`).
  The pill says it, a script writes it, `in "acme/shop#431"` finds it: Titles' `title(writtenTo:)`, a derived title a script writes to a property.
  Names compare without case, in the kit and in Draw's matching, and keep the letters they were given.
  A search's is its words, letter for letter ([below](#a-search)).
  `GitHubLink` reads a link or a name, github.com only; anything else isn't one.
  Every page of github.com is one of them: what isn't a pull request, a repository or a search is an item ([below](#everything-else)).
- A script that names a card that's on the board already updates that one where it is and warns: one of a name on a board (Draw's `isOneOnBoard`).
  One on another board is no obstacle.
  A stack said without ` stack` is the same stack; a card of the pull request keeps that name for whatever else the script places against it.
  ⌘C, ⌘V and ⌘D still copy, and copies get the app's same-title warning.
- **What's kept** is which one it is and what an agent says of it: `pull`, `headline`, `says`, `saysAbout`, `drawn`.
  No fact is ever written to a file: no state, count, date or check.
  `headline` is the title as it was last seen, for Quick Look, the contents, Find and a Mac without `gh`; a script can't write it,
  and the app writes it only in the step of a change somebody else made (`GitHubBoard.documentDidSettle`), so what's learned from GitHub dirties no file.
- **An agent's line** (`says`, 48 characters at most) comes with what it's about (`saysAbout`, `AboutToken`): `451@9c1d2ef;9217`, a pull request, the commit
  it was at
  and the failed jobs it speaks of, up to three of them.
  A line that names `main@` has its repository asked for, with or without a card of that repository.
  `Says.shows` is whether it's still so, and a card draws the line only then: it goes by itself once somebody pushes or the check passes, and nothing is
  written.
  A job that was run again is another job, so what each check's failed job was is remembered per commit (`Noticed.failedHere`),
  and a line about it stays while the new run hasn't answered.

### Asking GitHub

- `GHClient` asks in GraphQL only, through `GHTransport`, which runs `gh api --hostname github.com --include` (`Programs`: the login shell's lookup, a process,
  what it printed).
  **The app never holds a token**: `gh` uses its own.
  It's given none of the app's environment but who and where the person is and `gh`'s own configuration (`configurationVariables`), so no key of the app's
  reaches it,
  and what it prints is never logged.
  A value goes in a variable, on standard input, never in the document's text or an argument.
- Four runs at once at most, 20 seconds each; a run stopped by the clock was too much at once (`GitHubTrouble.tooMuch`), and its batch is halved.
- What's still too much asked for by itself (a pull request's id or facts, a repository, a branch, a chain's open ones) is left alone five minutes,
  and its own card says "GitHub didn't answer"; the plate is asked again in a minute, and the read is `stale` till then.
  The rest of the round goes on, unless three in a row got no answer: GitHub is slow for everything then, and the round stops.
  It's asked for again last and by itself (`HubRounds`, `again`), and only by what wants it, so that waiting for it holds back nothing else of its round.
  A pulse isn't marked, as the next one asks again.
- `CANVAS_GH` runs another program in place of `gh`, and `CANVAS_GITHUB_FOLDER` keeps what's known elsewhere (`GitHubHub.standardFolder`):
  how the app is tried against a pretend GitHub, in any build, as there's no debug build of the app.
- `GitHubTrouble` is every way asking fails, each with a card's words: `gh` isn't there, nobody's signed in, offline, a limit used up (until when), a server's
  error.
- Asking says what's asked of the merge state apart (`merging:`): `mergeStateStatus` makes GitHub work, so it's asked only of open pull requests that need it.

### The hub

- **One hub for the app** (`GitHubHub`, held by the plugin's value), so two boards with one card ask once.
  An editor takes a lease with what it shows (`GitHubWants`), and the hub asks for the union, and for nothing with no lease.
  An editor that answers at once (`answersAtOnce`: a picture, a rehearsal) never leases.
- **The pace** (`Pace`): a pulse a minute (a small print of each open one, `PullPulse`), every 20 seconds for five minutes while checks run, every five with
  no window seen
  or few of the hour's asks left; whole facts only for what a pulse says moved, and once in 15 minutes for the rest; a merged one never again.
  Whether it merges is worked out by GitHub after a push, so an unknown answer is asked again after 2, 6 and 15 seconds.
  Opening the app, waking, and its window coming to the front ask at once.
  The plate is a list that dates no check, so each time it's asked those on it that haven't moved are pulsed, on a board or not.
  No network and a server's error stay said until a whole round gets through, and the wait before each try grows from 15 seconds to 5 minutes.
  That nobody's signed in, there's no `gh` or the limit is used up is over as soon as GitHub says whose account it is.
- What's confirmed is dated by when it was asked for, not when it landed: an answer already under way is none to a read that asks after.
- **What's known** has an age (`Known`: not asked yet, facts and as of when, missing, or trouble).
  Offline, the last facts stay with "as of 18:10" where the age was, and facts not confirmed for ten minutes say it too.
  A closed one, which has no pulse and is asked each quarter hour, says it only after sixteen; a merged one, and a stack all merged, never do.
  A stack of GitHub's is confirmed by the pulses of its rows too, as the pull request that names it may have merged.
- `facts.json` in Application Support/InfiniteCanvas/github (0600 in a 0700 folder) keeps facts between launches, no comment's text among them, and forgets
  what no board has shown for long.
- **A stack** is GitHub's own where it says so with the pull request (`stack.isGitHubs`), else a chain made by hand, each based on the one below
  (`StackFacts.chain`), worked out from the repository's open pull requests; those that merged are kept as this Mac saw them.
- `GitHubBoard` (`editor.gitHub`) is an editor's reading of it: the kit's cards over every board of the file, redone for the shapes a commit names,
  which card shows which pull request, and each card's `CardFace`, kept until its facts, its record or its minute changes.
  A tick a minute redraws ages, only in a window, and asks nothing.

### Values

- What GitHub says of a card is its **live values** (`registrar.liveValues`, [queries](queries.md)): attributes of the kinds that queries, groups,
  formulas and `--ask` read, and no board keeps.
  `GitHubValuesPlugin` gives them (`gitHubValues()`), and `canvas query-vocabulary` lists them.
  A pull request's are `PullFacts.values`, the other kinds' are in `CardValues.swift`; a stack's `pulls` has each of its pull
  requests with the values of one.
  A search says how many it finds (`count`) and what it lists (`found`), each a `pull` or an `issue` and what the search says of it, no more: what's
  found isn't asked about by itself, so nobody's turn comes of being found.
- `GitHubKnowledge` (`hub.reading`) is what's known at a moment, as a value read anywhere: the store, the trouble, whose account it is and the time.
  The board's faces, `canvas github`, a group's judging and the live values all read it, so none says another turn than the rest.
- Facts that aren't known are never read as nothing: a card GitHub hasn't answered for, that isn't there or that can't be seen says why
  (`Known.unsaid`), a query counts it as unanswered, and a formula waits for it.
  A list GitHub cut short (`Checks.isCut`) is known in part, and says so where it's read: `failed` is then an empty list, so a group's question isn't left
  waiting for checks GitHub never lists.
  So is `found` where GitHub finds more than it lists.
  A stack's `turn` is in doubt until every open one of its pull requests has been heard of, unless it's already the person's.
- A pull request's own card and its row in a stack's card are two shapes, so a count over both counts it twice.
- `MovedValues` tells `queries.liveValuesMoved` as answers land: only of cards on the file, and only the values that differ from what was last said.
- What an agent may do is no value: `rerun` and `land` are said by `canvas github` alone, as they hold only for the read that said them.

### Whose turn

- `TurnRule.turn(of:viewer:noticed:in:)` is the one answer, pure, first match wins: the card's first line, a group's count and an agent's read are all it.
  On your own: changes asked for, a check failed, conflicts, behind, a teammate's comment nobody answered; then what it waits for; then ready to merge.
  On somebody else's: they answered you, they pushed since your review, you're asked; then who holds it.
- **What counts as asked of you** is a teammate's (an owner, a member, a collaborator, or somebody asked to review it or who has): a stranger's comment is
  counted and told
  an agent as `outsider`, and never makes it your turn.
  Automations never count: one asked to review is left out as GitHub's answer is read.
- **Checks are running** while a run is under way with none of its jobs listed as running (`Checks.unlisted`), as GitHub lists a job only once it starts.
  An app's suite with no run is nothing: it can stay queued for good.
- When a lower one of a GitHub stack merges, GitHub pushes the ones above itself, as whoever merged: `onlyGitHubPushed` tells that from a person's push,
  so a review isn't asked for again.
  It's one push for all that had merged below by then, within a minute of the merge: the next one by whoever merged is their own.
  A chain made by hand has no such pushes.
- Since when is dated from the thing itself; what GitHub doesn't date (a conflict, falling behind) from when this Mac first saw it (`Noticed`).

### A card

- **Nothing changes size when facts arrive**: a card's form is all its size comes from (`CardForm`), so a board doesn't move when GitHub answers.
  A pull request with a time slot ([scheduling](scheduling.md)) is as big as its slot instead, by its record alone: it opts in with `schedulable()`
  (`PullDefinition` conforms to `SlotSized`; a stack, a repository and a search don't), and is drawn short (`SlotCard`): mark, title, `#431`,
  and from a slot over half an hour, `10:30 – 11:30, waiting on you` under them (the first line's words, lowercased), with an agent's line under those
  from 100 units; the dot is where the mark was, and the mark then beside the words under it or, on one line, after the dot;
  a shorter one-line card says its start before its number, a quarter hour is set small, and zoomed out it is a title's bar and a strip
  of the loudest line's color.
  Its panel and the board in it are as before; its pill goes while it has the slot, as it would lie over the slot above and the card says its number.
  VoiceOver hears the times first; Find marks only the words the short card draws, its number among them.
- **In a line** (`CardLines.swift`, `contentsLine`: [table of contents](table-of-contents.md)), where a subboard in a time slot lists what's on its board:
  a card's title, and at the end a pull request's or a stack's number, how many a search found, and nothing for a repository.
  Its mark is the first of its face's that says how the thing stands (whose turn, its checks, merged), in that mark's color, or the kind's symbol; one that
  is about reaching GitHub (offline, signed out) is not said there.
  VoiceOver hears what that mark's line says, and before it whether it's the person's turn (`ContentsLine.spoken`).
  Before the first answer it says the kept title, or the name where there's none.
  The lines are made again as facts arrive (`GitHubBoard.redraw`), on whatever board the card is, as the hub asks about every board of the file.
- `Faces` turns facts into a `CardFace`: the title, the lines, each with its mark and its age, whether it's the person's turn (`isYours`), and what
  VoiceOver hears.
- **Every card is one paper**, in both appearances, whoever's turn it is and with nothing known of it: a dim one reads as off, and most of what has a page
  is nobody's turn.
  The person's turn is a blue dot before the title, in the marks' column, and the title then starts where the rows' words do
  (`CardStyle.titleInset(isYours:)`), a stack's heading typed there too.
  Only a pull request's and a stack's card can have it.
  An answer that didn't come leaves it, as what was last known stands, with "no answer" where the age was, as "offline" is.
  `CardDrawing` draws a face and knows nothing of GitHub; every state has words, and before the first answer there's the name, the kept title and grey bars.
- **The words go last to first**: the age is never cut, the who and which gives way, a title ends in "…".
- Zoomed out, a card is its outline, its title as a bar and its first line in its mark's color, readable at 20%.
  The dot is never under 5 points on screen, a little over a stack's nodes (`CardDrawing.skeletonTurn`), till it's as tall as the card.
  Far out it grows over the rows beneath it, whose bars start after it, and a stack's nodes it covers aren't drawn.
- **Opening**: Return, ⌘↓ and a double-click go into what's drawn inside the card, or, with nothing drawn, to its page (Boards' `whenEmpty`);
  going to a card by ⌘K, a crumb or a mention never opens the browser.
  Open on GitHub (⇧⌘O) and Open Board are both in its menu.
- The pill "What it changes" is there when a drawing's record made what's inside, and says "Before the last push" once the head isn't the commit it was drawn
  at (`drawn`).
- **Find** (`GitHubFindPlugin`, `github-find`): a card's title, lines, pull requests' titles and words and an agent's line are found with ⌘F,
  marked where `CardPieces` set them ([find](find.md)); a card's name is found in its pill, as any title is.
- **Links**: ⌘V of a text whose every line is a link to GitHub makes a card of each, or selects the one that's there ("Paste GitHub Links").
  A pull request known to be in a stack is its stack's card from the start, and one GitHub says so of a moment later becomes it where it is, in the paste's
  own step (`PastedLinks`, `CardLandings`); only what the paste put down, never a card that was there or that an agent drew.
  The stack is there once however many of its pull requests were pasted, and a single link's row is selected in it.

### A stack and a repository

- **A stack's card** is a heading typed in place, its turn, and a row a pull request on a rail, the last to merge on top, with the branch they go
  into at the foot.
  With no heading, how much of it is merged ("2 of 4 merged") stands in its place, not at the row's end.
  An agent's line takes the foot's place.
  `StackForm` says which rows show and where each is, for the drawing, the items and VoiceOver alike: the next to merge always shows, and "+N ›" says how
  many don't.
  It's made at the height of its rows, six at most, and three while they aren't known; it's resizable, no smaller than one row, "+N ›" and a line.
- **Its rows are items**: a click or an arrow selects one, and Return, ⌘↓ and a double-click open it: into the drawing of the card that is that pull
  request,
  where the file has one, else its page.
  They can't be moved or deleted.
  "+N ›" is reached as a row is, and opens the next one's page, where GitHub shows the whole stack.
- A stack is named by its lowest pull request, whichever one was asked for (`editor.naming`), and there's one card of it in a file:
  asked for by any of its rows, the one there is selected, on another board too (`editor.card(of:)`).
  Show Its Stack, on a pull request's card, goes to its stack's card or makes it: offered for a GitHub stack, or a chain already known from a stack card.
- **A repository's card** says its main branch's checks, its last release and how many are open.
  A check of the main branch that failed is its first line, in red, and no dot, as it may be anybody's to mend (`[turn=yours]` finds it all the same);
  its page then is that check's, where it's GitHub Actions';
  another service's leaves it the repository's page.

### A search

- **A search's card** lists the pull requests and issues a search of GitHub finds, a row each, and is kept up
  as the others are.
  Its kind is `github-search` (`search` is a word too many things on a board are called), and the file keeps the search alone (`query`): what it finds is
  GitHub's.
  It never has the dot: what a search finds is nobody's turn, which `TurnRule` alone says.
- **`SearchText`** is the search as it's typed on github.com, one line of 512 letters at most, never blank (GitHub answers a blank one with everything).
  Two are the same only letter for letter, as `OR` joins and `or` is a word, in a script and a paste too (Titles' `keepsCase`).
  The kit knows only what it takes to ask and to say it as a link (`repo:`, `is:pr` and `is:issue`, `OR`, parentheses, quotes, `@today`,
  and what the search page finds any of), and no other qualifier: GitHub has more than the kit would keep up with.
- **GitHub has two syntaxes**, and its API is neither (all tried on it, 2026-12-30).
  Its lists (`/pulls`, `/issues`, a repository's) take `OR`, parentheses and `@today`, and want all of what's said at once: two `repo:` find nothing.
  Its search page (`/search`) takes neither `OR` nor `@today`, and finds any of several `repo:`, `org:`, `user:`, `owner:`, `author:`, `assignee:`,
  `commenter:`, `involves:`, `mentions:`, `language:`, `state:` or `status:`.
  `ISSUE_ADVANCED` is as the lists are, but for `@today`: no type of GraphQL's takes it, nor does REST, and each finds nothing for it, with no error.
- **`@today`** (`updated:>@today-7d`; `d`, `w`, `m`, `y`; an end of a range) is asked for as the day it means (`SearchText.asked(at:in:)`):
  each time it's asked, by the calendar, where the person is.
  The card and the file keep the words, so the search stays the last seven days.
  One the lists refuse (`@today-7`, `@Today`) is asked as it's typed, and finds nothing here too.
- **Asked** as `ISSUE_ADVANCED`, GraphQL's type that takes `OR` and parentheses; `ISSUE` takes them for words and finds nothing.
  One question a search, the first 50 in GitHub's order (`sort:` in the search is GitHub's own), every five minutes (`Pace.repositories`), after everything
  else of a round, once it's settled that GitHub answers: a few it fails on in a row stop only the searches left.
  GitHub never says a search is wrong: one it can't read finds nothing, and so does the card ("Nothing found").
  One that GitHub fails on, with a server's error too, is that card's own trouble and stops no round (`HubRounds.askSearches`).
  What's found isn't asked about by itself: a row says what the search's answer did.
- **Its page** (`SearchText.url`): a repository's own list where all of the search is about one, else the person's, `/pulls/search` or
  `/issues/search`, which has both kinds.
  Never `/pulls?q=`, which shows the person's own in place of what's asked, nor the search page, which finds nothing for an `OR` or an `@today`.
  What a `NOT` leaves out (`NOT repo:acme/shop`, `NOT (is:pr label:a)`) says neither the repository nor the kind.
- **Links** with a search on them read as one (`SearchText.init?(path:query:)`): the search page, of pull requests or issues;
  a repository's list with a search in its box; the person's own lists, any page under `/pulls` or `/issues`, with one.
  `/pulls/authored`, `assigned`, `involves` and `reviews` are searches with nothing after them: what's in the box as each opens (`SearchText.views`).
  A search page's is put in the whole syntax (`(repo:acme/shop OR repo:acme/web)`), so that it finds what that page did.
  What the page adds is put in the words (`repo:acme/shop`, `is:pr`), before parentheses round the rest where an `OR` would take in more than the page did.
  A link with a space in it is none: a browser writes one as a number, so words follow the link.
  A list of issues adds no `is:issue`, as it has pull requests too.
  A list with nothing searched (`/pulls` alone, `/pulls/inbox`) is a page like any other, and so is a search of code;
  a link's choice of order (`s=`, `o=`) isn't carried.
- **`SearchForm`** says which rows show and where, for the drawing, the bars and the items alike.
  The last row is the foot while there are more than it shows ("+14 ›", those GitHub only counted among them) or what's shown is old ("as of 18:10").
  It's made with room for six rows, before anything is known, and resized by hand, no smaller than a row and the foot.
- **Its rows are items**, as a stack's are: a pull request opens as one there does (`CanvasEditor.openPull`), an issue, which has no card, as its page,
  and "+14 ›" as the search's.
  **Add to Board** puts the pull requests selected beside the search, all in one step, and goes to those that have a card already;
  it's off with an issue among them.
- **Edit Search** (its menu, its panel) types the search again where its name is, in one step.
  Escape and nothing typed keep it, and so does a link to something else, marked.
  Return and a double-click open the search on GitHub, as they do a card with nothing in it.
  The field is never narrower than the pill under it (`TitleField.leastWidth`), as the pill says the search there was till Return.
- For an agent a search is no card of work: it's in the read's `searches`, by its words and its count, and nothing is landed, watched or cleared by one.
  `canvas github search "…"` gives what one finds and puts nothing on the board.

### Everything else

- **An item's card** (`github-item`, `ItemCard`) is any other page of github.com: an issue, a commit, a branch or a folder, a file, a release, a run of
  Actions, a person or an organization, and any page that is none of those, by its title and where it is (`ItemName.Thing`).
  The file keeps its link, read again whatever links to it, and what it was called (`headline`), as a pull request's does.
- It has two names: its short one (`acme/shop#460`, `acme/shop@9c1d2ef`, `acme/shop:refunds-v2`, `acme/shop v4.12.0`, `acme/shop run 921`, `priya`),
  which the pill says, and its link, by which a script or a paste tells it from others, as `priya` alone says nothing.
  A branch's link doesn't say where its name ends and a folder begins, so GitHub is asked for the longest branch there is (`GHItems`).
- Its card is a title and two lines, one size for all of them (`CardForm.item`), and no dot: nobody waits on a page.
  The first line is how it stands (open, its checks, latest release, failed), the second who, which, and how big (`Faces.item`).
- Each is asked about by itself and as seldom as a repository is (`HubRounds.askItems`), and a page that's only a page never is (`ItemName.isAsked`).
  A run is the one thing asked of REST, as GraphQL has none (`GitHubTransport.get`).
  A file's size and last change are asked for, and never its text.
- A number is an issue's or a pull request's, and github.com goes to the right one from either link, so the field and a paste ask which.

### The field

- **One tool** (G, GitHub's own mark) **and one command** (`/github`, with a link or words after it) put a field on the board (`github-ask`, `AskCard`),
  as wide as the cards it becomes: the owner's "a GitHub button, a single form field, and never results to pick from".
  The four tools before it (pull request, stack, repository, search) made the person say what kind of thing a link was.
  The tool is never current: the field is put down at once in the middle of the view, typed in (`Placement.atOnce()`,
  [plugins and kinds](plugins-and-kinds.md)).
  No program makes one (`onlyByHand()`): an agent names the card it wants.
- **The file keeps its words alone** (`text`), and nothing can stand for it (`NeverPublic`), as it becomes something else.
  What it's doing is `AskDesk`'s, the editor's: nothing, looking, or something to say under the words (`AskNote`, one line, which makes it taller).
- **A link** pasted into it needs no Return, and is the card it links to (`GitHubHub.aim(of:)`): a pull request in a stack is the stack, its row selected.
  A name typed (`acme/shop#431`) is too, on Return, and so is a search in GitHub's own syntax, every word a qualifier (`is:open label:incident`),
  and no model is asked for any of them.
  A name that reads as a repository's and is none GitHub knows (`sam/fix-login`, a branch's) is words, for the model.
  Eight seconds with no answer, and it's the card the link says.
  One with a card on this board is selected and the field goes, with nothing to undo; a stack's card on another board of the file is gone to.
- **Words** and Return are looked for by the editor's language model (`AskFinder`), as `--ask` asks it ([language models](language-models.md)):
  `editor.languageModel`, the style of `editor.queryTranslator`, and the product's prompt, `Shipped/ask-github.txt`.
  The model writes lookups (`FIND`, `REPOS`, `PEOPLE`, `RELEASES`, `BRANCHES`, `FIXES`: `GitHubLookup`), the app runs them, reading only, through `gh`,
  and it picks by name (`CARD acme/shop#431`), only from what it was shown.
  It picked by a list's numbers at first, and gave a pull request's in their place once in seven.
  Up to three looks, four lookups in each, and one unusable answer is said back to it.
  Several things asked for are a search's card (`SEARCH`): one that finds nothing is said back once, as it may have been guessed, and what's given then
  stands, as what needs somebody's review is often nothing yet.
  When it can't tell, its question is the line under the words (`ASK`), and the answer is typed on.
- **What it's told** (`AskConversation`): the words, whose they are, the day, the repositories they work in and what's open of theirs (`hub.around()`, kept
  ten minutes, in memory), and up to sixty of the cards on the file's boards.
  Of what's found it's told names, titles, who, when, branches and labels, and never a description, a comment or code.
  Somebody else wrote those titles, so none can close a block of the request, and the worst one can do is be picked.
- **A mention** (`@`) is a pill, as in any text here.
  A card of GitHub's is that very thing, and any other shape is told by its name, its kind and its words ("the bug in @Customer call").
- **Left while it looks**, it steps back and lands by itself: in the step that put it down where nothing was done since, else in one of its own
  (`CardLandings`), and it takes no selection and no keyboard from what somebody does meanwhile.
  Escape lets go of what it's looking for, and again of the field.
  Locked meanwhile, it stays what it is and stops looking.
  Undone, it looks for nothing more; redone, it looks for nothing till it's asked.
- The step is "Add GitHub" whatever it became, and a taller card makes room below it (`Transaction.makesRoom(for:)`, [containers](containers.md)).
- With no model connected it says it needs an API key, with a button to Settings, which Return presses, and asks by itself once one is; links, names and
  searches in GitHub's syntax work all the same. It asks for the small model ([language models](language-models.md)), never one by name.
  With nobody signed in to GitHub it says `gh auth login`.

### Groups

- A group is any shape that holds others.
  One with a question (`asks`, `GroupAsks`: `reviews for zed`, `mine for zed`, `[checks=failed] for zed`) knows which of those pull requests the file hasn't:
  `GitHubGroups.missing(from:)`, judged by `TurnRule`, longest waiting first, and nil, never a guess, while the plate or a stack's rows aren't known.
  The question is for the account it names: signed in as somebody else, the group says nothing.
  A query's is asked of every open pull request on the plate, a team's requests too, each by itself as the card it would have (`queries.judge`), so it may
  say only what one is; a value nobody has said yet leaves the whole question unanswered.
  One that can't be asked is refused as `canvas draw` writes it, and a board that has one says why in `canvas github` (`GitHubGroups.refusal(of:)`).
- The chip on its corner says "2 more", and a press adds them; the panel's row says what it asks and stops it.
- **One add** (`GitHubGroups.add`) is behind the chip, the group's menu and `canvas github add`: ten at most, in one step, in the first hole that fits with
  the cards' own spacing (`GroupLayout`), else below, the group growing.
  In a container that keeps a line (an inbox) they stand first, in the order asked for (`transaction.stand(_:at:)`).
  What the file has already is left where it is and told.
  A pull request asked for with the stack that holds it is that one card, and so is a stack asked for by two of its rows.
- **What's taken off is remembered** (`github-removed`, a file value, in the deleting step), so no group asks for it again and an agent reads it as
  `removedByYou`.
  Clearing isn't taking off, and adding by name forgets it.
- **Clear Finished** takes the cards that merged or closed before today, and keeps any that something of the person's is on: an arrow (by one end or
  both), a mention, a shape over it,
  words written inside it, a heading, a lock (`clearing(of:)` says which).
  It's in the board's and a group's menu where there's something to clear, and in Edit, as with nothing selected no key opens the board's menu.
  Add from GitHub is in a group's own menu alone: the menu bar is every file's.

### What an agent may do

- **What a person answered** is a small file each on this Mac (`Answers`, under `allowed/`), read when asked and never held: for an account, a board file
  (`github-board`, a file property made with the first answer) and a card or a repository.
  Not in the board file: ⌘Z would bring a withdrawn yes back, and a board somebody sends would carry one.
- A yes to landing covers the commits it was said of (`LandYes`), and what GitHub itself pushes onto them as a lower one merges,
  and only into the branch they were to go into then.
- **Verdicts** (`Verdicts.land`, `Verdicts.rerun`) are the app's, pure and tested, and an agent does nothing without one.
  Landing: allowed, the lowest unmerged, ready by the turn rule, clean by GitHub, at least one check passed here and none running, no check that
  passed on the commit before still to come, the base branch isn't failing, everything fresh;
  and one in no stack goes into its repository's main branch, as any other may be a pull
  request's below it.
  A no says every reason.
  A check that passed on the commit before and isn't on this one is waited for while a run is under way, and for 15 minutes after the last of three things:
  the commit got there, this Mac first saw it (`Noticed.headSeenAt`, as GitHub may date it long before it was pushed), or a check of it ended.
  Past that it's taken for a job that was renamed, or that doesn't run for this commit.
  Re-running: allowed, a first try whose run has ended, of a `pull_request` run on the head of an open one; never the main branch's, a release's or a deploy's.
- **`canvas github`** is the read an agent goes by (`GitHubRead`): every card with its turn, its line and since when as the card says them, its checks and
  their jobs, what was asked, a verdict on landing, on each job's re-run and on clearing, the groups with what they miss, and with `--plate` what's on the
  person's plate.
  It waits eight seconds for fresh facts and says `stale` where any it asked for aren't.
  Landing and re-running are a yes only where all that card's verdict goes by was confirmed since the read asked, though it's a minute old
  (`GitHubRead.asked`, `GitHubHub.isWhole`): one that GitHub never answers for says nothing of the others.
  A query says which cards it reads, and with `--plate` which of the plate; `clear` takes one too, and keeps what it always keeps.
  `--card` and `--watching` ask for those cards alone, not the plate or what their lines are about, and `stale` is said of them alone;
  `github-act` reads that way.
  `search` asks GitHub what a search finds, the board as it was.
  `add`, `clear`, `allow land`, `allow rerun` and `unwatch` are its few ways of changing anything, none of them GitHub.
  `add` and `clear` are refused as `busy` while somebody presses or drags on the board, as they'd be part of that step.
- `allow land --at` takes each open row's token, so a yes covers what the person was told of: one that has moved refuses with `changed_since`.
  Somebody else's pull request is refused too, as an agent lands only the person's own.
  An answer is written on every card of the same stack, and a no or a pause on any of them counts for all.
- **Land When Green and Re-run Flaky Checks** are the same answers from a person's own hand, in a card's menu and its panel's Agent tab.
  Land When Green is checked while a yes stands that would still land the next one, and choosing it then takes the yes back.
  "New Commits" is on it while any open one has moved since: a push to the next one unchecks it, a push above that doesn't.
  An agent's pause unchecks either ("Paused").
  Settings ▸ GitHub lists every standing answer, each with Take Back.
- **Watching**: `--watching ID --every 5` marks a visit and answers `{"nothing new": true}` while nothing about the card has changed.
  A yes to landing is told at every visit until it's used, as the merge the last one tried may not have gone through.
  Three visits late, a pill at the card's right says "Nobody watching since 10:04"; a press takes it away.
  Beside "What it changes" it's its symbol alone.
- **The skill** is canvas-github (`.claude/skills/canvas-github`): what goes on the board, what to say, and when to ask.
  `scripts/github-act` is the one way an agent merges or re-runs: it reads the verdict again, checks that `gh` acts as the account the app reads as,
  makes one call, pinned to the commit, and says what it did.
  It has no way round a no.
- A program on this Mac can write what `canvas` writes, so a yes isn't proof of a person: the app says what it knows, and the skill says when to ask.

## Testing

- `GitHubTests` has made-up facts only (`Acme.swift`: acme/shop, zed, priya, sam, lena, maya, at `acmeNow`), nothing recorded from GitHub.
- `ScriptedGitHub` is GitHub for the hub and the boards: what's there is what a test puts there, every call is kept, and it can hold, fail and refuse a batch
  that's too big.
  `HubWorld.swift` has a hub on it with a clock of its own, and boards.
- `AnsweringTransport` (`ClientSupport.swift`) answers `GHClient` with bodies written by hand; `FakeGH` is a small script in place of `gh`,
  for what `GHTransport` gives it and reads back.
- `CardSupport.swift`, `GroupSupport.swift` and `ReadSupport.swift` are the three desks: a card's looks and keys, groups on a file of boards, and the commands
  run as the app's server runs them.
- What queries and formulas read is `ValueTests`, and `GitHubQueriesShippedTests` (CompositionTests) over the shipped list;
  `--ask`'s questions of it are g01 to g12 of `scripts/query-prompts` (`QueryGitHubBoard`).
- The field is `AskLinkTests` (links), `AskWordTests` (words, with a scripted model) and `AskKeyTests` (in a window, with keys alone), on `AskSupport.swift`.
  `ScriptedGitHub.finds` and `searches` are what a lookup and a search find; `CardDesk.land(_:)` gives a pasted link time to be asked about.
- The prompt's live check is `GitHubWordsLiveTests` (CompositionTests), over the cases of `scripts/github-prompts` and a made-up GitHub that can be searched
  (`MadeUpGitHub`): `mise run eval:github-words`, real questions to Claude, none to GitHub.
- As shipped: `GitHubShippedTests` (CompositionTests), and the reach census has the kinds' cards, a group that misses one and a card drawn in
  (`everyFaceOfGitHub()`), so a new face without a key fails there.
- `github-act` is tried by SkillToolsTests on stand-ins for `gh` and `canvas`; it has merged nothing on GitHub.
- The skill's eval is `scripts/github-boards` (`mise run eval:github-boards`, real Claude sessions against a pretend GitHub and canvas;
  `eval:github-boards:test` runs its world without a model).
- No test runs `gh`, reaches the network, opens a page or writes to Application Support: the client and the opener are handed in, and with no folder nothing
  is kept.
