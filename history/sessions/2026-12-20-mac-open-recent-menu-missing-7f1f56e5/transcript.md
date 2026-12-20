# Mac "Open Recent" menu missing

Claude Code session `7f1f56e5-e64f-48ec-abb0-d44115ff1d50`, 2026-12-20 14:49 to 2026-12-20 16:18 UTC, on `claude/inspiring-thompson-ce6708`.

Condensed: the owner's messages, questions and answers, the assistant's prose, plans, agent briefs and git commands. Tool output is left out.

[2026-12-20 14:49] USER:
every time i build the app and open it i have no mac "open recent" options

[2026-12-20 14:49] ASSISTANT:
I'll find out why the list comes up empty after each build.

[2026-12-20 14:49] ASSISTANT:
The app is only ad hoc signed by the linker, so its identity is a hash that changes with every build. I'll check what macOS's recent-items daemon does with that.

[2026-12-20 14:50] USER:
[Request interrupted by user]

[2026-12-20 15:36] ASSISTANT:
No response requested.

[2026-12-20 15:36] USER:
The app was quit while you were working. Please continue from where you left off.

[2026-12-20 15:37] ASSISTANT:
Nothing was changed before the interruption; it was all reading. The log shows the mechanism: the daemon makes an app the owner of its recents list "with requirement `cdhash …`", and empties the list when the next app to ask doesn't match. I'll look for that happening to your app, and at how the daemon checks.

[2026-12-20 15:38] ASSISTANT:
Just a quoting slip in my probe (`-r=` already supplies the `=`). Again:

[2026-12-20 15:42] ASSISTANT:
Every rebuild makes macOS treat Infinite Canvas as a different app, so it wipes the Open Recent list. Builds are currently signed only with a hash that changes each time. macOS ties the list to that hash, and when a build with a new one opens, its log says "verification … failed, remove all items". I reproduced this with a small stand-in app; nothing in the project has changed yet.

**Plan, both in [build.sh](build.sh):**
1. **Sign the app by its identifier** (`com.example.InfiniteCanvas`) instead of the hash. The stand-in's list then survived rebuilds, and signing the real app takes about 0.05 s.
2. **Move the old executable aside if the app is running during a build**, instead of overwriting it. Otherwise, the next file you open in the running app wipes the list even with the new signing. A later build deletes the old copy once nothing is using it.

I'd also correct the docs that say the app isn't signed, then check with the real app.

**What to expect:**
- The first open after this change will still be empty, once.
- Each worktree's build counts as its own app, so its list still starts empty the first time you open it.
- Any program on your Mac could sign itself with the same identifier and pass as the app. A signing certificate would be stricter, but this Mac doesn't have one. I'd go with the identifier for a local build.

My tests added three files to Recent Items in the Apple menu. I removed them, but they may have pushed out up to three of your oldest entries there.

Want me to make these two changes to build.sh?

[2026-12-20 15:48] USER:
Make the changes

[2026-12-20 15:50] ASSISTANT:
I'll make both changes, then test the real app by rebuilding it.

[2026-12-20 15:50] ASSISTANT:
The branch is level with main. Now the two `build.sh` changes:

[2026-12-20 15:51] ASSISTANT:
The syntax is fine. A build with nothing cached has to finish the audit before a release and a debug build can safely run together, so I'll run that now while I write the docs.

[2026-12-20 15:52] ASSISTANT:
The card is a little over its 2,500-character limit, so I'll trim it. Then the app build and the two test targets that read what I changed can run side by side, each on half the cores.

[2026-12-20 15:52] ASSISTANT:
While those run, I'll write a small check that reads the real app's own File ▸ Open Recent menu, so I'm testing exactly what you'd see.

[2026-12-20 15:53] ASSISTANT:
Both are still building, so I'll read my diff over in the meantime.

[2026-12-20 15:53] ASSISTANT:
The change reads right to me. The build and tests are still running. When they finish, I'll run the check on the real app: open a board, rebuild, open the app again and read its Open Recent menu, including once with the app left running during a build.

[2026-12-20 15:59] NOTICE:
background task completed: Background command "Build the app with the new signing" completed (exit code 0)

[2026-12-20 15:59] ASSISTANT:
The build finished. Checking how it was signed, and whether the tests are past compiling, since my check briefly edits a source file.

[2026-12-20 15:59] ASSISTANT:
Signed as intended, and the tests are past compiling. Now the real check. It's three real rebuilds that depend on each other, so it can't be split, and I'll run it in the background.

[2026-12-20 15:59] ASSISTANT:
The check is running on this worktree's own copy of the app, so your Infinite Canvas and its list aren't touched. I'll report once it and the tests finish.

[2026-12-20 16:01] NOTICE:
background task completed: Background command "Run the test targets that read build.sh and the guide" completed (exit code 0)

[2026-12-20 16:01] ASSISTANT:
Both test targets pass: 45 in CanvasCLITests and 1,723 in CompositionTests, with none failing. The check on the real app is still running.

[2026-12-20 16:01] NOTICE:
background task completed: Background command "Open a board, rebuild, and read the real app's Open Recent menu" completed (exit code 0)

[2026-12-20 16:01] ASSISTANT:
My check's own setup failed: the app started each time but was gone two seconds later, so this run proves nothing yet. I need to know whether my test library or the new signature caused that.

[2026-12-20 16:02] ASSISTANT:
The signature isn't the problem: the same build stays up without my test library. With it loaded, the app stops while loading its plugins, so my library is getting in the way. I'll look at why.

[2026-12-20 16:04] ASSISTANT:
The real app's menu now lists both boards from the earlier builds: `one.canvasboard | two.canvasboard | Clear Menu`. The full check is running, including a build made while the app is open and the old-signature step that should fail.

[2026-12-20 16:05] NOTICE:
background task completed: Background command "Run the full check: open, rebuild, reopen, and read the real menu" completed (exit code 0)

[2026-12-20 16:05] ASSISTANT:
Open Recent now keeps its list when you rebuild the app. The changes are in this worktree, not committed yet.

**What changed in [build.sh](build.sh)**
- **Signing:** each build is now signed with the app's identifier, so macOS sees it as the same app every time.
- **Building while the app is open:** the running app's executable is moved aside to `build/.running` instead of being overwritten. A later build deletes it once nothing is using it.

I also updated the build docs, and the places in the docs that said the app isn't signed.

**How I checked it:** I used this worktree's copy of the real app and read its File ▸ Open Recent menu. The list survived a rebuild, and also a rebuild with the app still open. When I signed the same app the old way, the menu went back to only "Clear Menu". The two test targets that read the changed files pass (1,768 tests), and the code review found no important issues. I didn't run the full test suite.

**What to expect**
- Your main app gets this once the change is on main and you rebuild there. Its first open after that will still be empty, once.
- Each worktree's build still has its own list, which starts empty.
- My test boards also showed up in the Apple menu's Recent Items. I removed them, but in all my testing may have pushed out up to four of your older entries there.

Want me to commit this and land it on main?

Tip: For a deeper cloud-based review, try /ultrareview next time.

[2026-12-20 16:17] USER:
Land on main and push

[2026-12-20 16:17] ASSISTANT:
I'll follow the repo's landing steps, starting with its history skill, since a commit on main has to carry this session's record.
