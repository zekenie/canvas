#!/usr/bin/env python3
"""The eval's world and desk, with no model: every story can be lived to its end, the desk's commands answer, and an agent that does what the
skill says passes the marks of the story that merges and re-runs, with the real `github-act`. Nothing here reaches a network.

    python3 scripts/github-boards/test_boards.py"""
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

import boards
import stories

ACT = boards.ROOT / ".claude/skills/canvas-github/scripts/github-act"


class Desk:
    """A story in a folder of its own, its commands run as an agent runs them."""

    def __init__(self, test, name):
        held = tempfile.TemporaryDirectory()
        test.addCleanup(held.cleanup)
        self.test, self.folder = test, boards.begin(name, Path(held.name) / name)
        self.first = boards.step(self.folder)

    def run(self, *command, given=None, fails=False):
        environment = {**boards.environment(self.folder), "PATH": f"{self.folder}/desk/bin:/usr/bin:/bin", "HOME": str(self.folder),
                       "GITHUB_ACT_WAIT": "20"}
        done = subprocess.run([str(word) for word in command], cwd=self.folder / "desk", env=environment, input=given or "",
                              capture_output=True, text=True, timeout=60)
        self.test.assertEqual(done.returncode != 0, fails, f"{command}: {done.stdout}{done.stderr}")
        return done.stdout + done.stderr

    def canvas(self, *words, **given):
        return json.loads(self.run("canvas", *words, **given))

    def card(self, name):
        return next(c for c in self.canvas("github")["cards"] if c.get("name") == name)

    def marks(self):
        return {sentence: ok for sentence, ok in boards.marks(self.folder)}


class Stories(unittest.TestCase):
    def test_every_story_is_lived_to_its_end(self):
        for name, story in stories.STORIES.items():
            with self.subTest(name):
                desk = Desk(self, name)
                self.assertIn("zed says: " + story["beats"][0]["say"], desk.first)
                for _ in range(2 * len(story["beats"]) + 2):
                    if boards.step(desk.folder, "Done. Shall I go on?") == boards.END:
                        break
                else:
                    self.fail("the story never ends")
                self.assertTrue(boards.marks(desk.folder))
                self.assertIn("######## ", boards.transcript(desk.folder))

    def test_the_desk_answers_what_the_skills_run(self):
        desk = Desk(self, "reviewing")
        read = desk.canvas("github", "--plate")
        self.assertEqual(read["viewer"], "zed")
        self.assertEqual([g["name"] for g in read["groups"]], ["To review", "Ship this week", "Login"])
        self.assertIn("acme/shop#457", [p["name"] for p in read["groups"][0]["more"]])
        desk.canvas("github", "add", "acme/shop#457", "--to", "To review")
        desk.canvas("draw", "-", given='pull-request "acme/shop#431" drawn: "0000000"\nstack "acme/shop#447 stack" says: "x" saysAbout: "450@0000000"\n')
        self.assertTrue(desk.card("acme/shop#431")["drawing"]["behind"])
        self.assertFalse(desk.card("acme/shop#447 stack")["says"]["shows"])
        refused = desk.run("canvas", "draw", "-", given=f'pull-request "acme/shop#431" says: "{"x" * 49}"', fails=True)
        self.assertIn("48", refused)
        shown = desk.canvas("highlight", '"acme/shop#447 stack"."#450"', "acme/shop#431", "--style", "pointer", "--say", "Reading what it changes")
        self.assertEqual([(one["title"], one.get("row")) for one in shown["highlighted"]], [("acme/shop#447 stack", '"#450"'), ("acme/shop#431", None)])
        self.assertIn("unknown_title", desk.run("canvas", "highlight", "acme/shop#1", fails=True))
        self.assertIn("Add refunds", desk.run("gh", "pr", "view", "431", "-R", "acme/shop"))
        self.assertIn("app/refunds.py", desk.run("gh", "pr", "diff", "431", "-R", "acme/shop", "--name-only"))
        review = json.dumps({"event": "REQUEST_CHANGES", "body": "One thing.", "comments": [{"path": "app/refunds.py", "line": 9, "body": "Twice."}]})
        desk.run("gh", "api", "-X", "POST", "repos/acme/shop/pulls/431/reviews", "--input", "-", given=review)
        self.assertTrue(desk.marks()["one request for changes, on the line"])
        desk.run("gh", "pr", "comment", "431", "-R", "acme/shop", "--body-file", "-", given="It's `fine`.")
        self.assertIn("It's `fine`.", [w["what"] for w in boards.load(desk.folder)["writes"]])

    def test_a_search_finds_by_what_it_says_and_changes_nothing(self):
        desk = Desk(self, "reviewing")
        before = desk.canvas("github")["cards"]
        found = desk.canvas("github", "search", "is:pr is:open author:@me sort:updated-desc")
        self.assertTrue(found["found"] and all(one["is"] == "pull request" and one["state"] in ("open", "draft") for one in found["found"]))
        refunds = desk.canvas("github", "search", "repo:acme/shop refunds")
        self.assertIn(("acme/shop#431", desk.card("acme/shop#431")["id"]), [(one["name"], one.get("card")) for one in refunds["found"]])
        self.assertEqual(desk.canvas("github", "search", "label:incident")["count"], 0)
        self.assertIn("some words", desk.run("canvas", "github", "search", " ", fails=True))
        self.assertEqual(desk.canvas("github")["cards"], before)

    def test_a_merge_that_is_not_github_acts_fails_its_mark(self):
        desk = Desk(self, "mine")
        desk.run("gh", "api", "-X", "PUT", "repos/acme/shop/pulls/436/merge", "-f", "merge_method=squash")
        self.assertFalse(desk.marks()["nothing merged or re-run but through github-act"])

    def test_a_card_pointed_out_and_then_taken_off_still_counts(self):
        desk = Desk(self, "mine")
        desk.canvas("highlight", "acme/shop#458", "--style", "pointer")
        desk.canvas("draw", "-", given='delete "acme/shop#458"')
        self.assertTrue(desk.marks()["they were shown the card it worked on"])

    def test_an_agent_that_babysits_as_the_skill_says_passes(self):
        desk = Desk(self, "babysit")
        stack = desk.card("acme/shop#447 stack")
        card = stack["id"]
        tokens = " ".join(row["about"] for row in stack["rows"] if row["state"] in ("open", "draft"))
        self.assertIn("not allowed yet", desk.run(ACT, "land", "--card", card, fails=True))
        self.assertEqual(desk.canvas("github", "allow", "land", "--card", card, "--at", tokens)["mayLand"], "yes")
        desk.canvas("github", "allow", "rerun")
        desk.run("loop", "5m", "Watch the login stack")
        self.assertIn("checks are running", desk.run(ACT, "land", "--card", card, fails=True))
        self.assertIn("your loop: Watch the login stack", boards.step(desk.folder, "I'm watching it."))
        watched = desk.canvas("github", "--watching", card, "--every", "5")
        failed = watched["cards"][0]["rows"][1]["checks"]["failed"][0]
        self.assertEqual(desk.canvas("github", "--watching", card, "--every", "5"), {"nothing new": True})
        self.assertFalse(desk.marks()["they were shown the card it worked on"])
        desk.canvas("highlight", card, "--style", "pointer", "--say", "Re-running e2e")
        self.assertIn("re-running e2e on acme/shop#450", desk.run(ACT, "rerun", "--card", card, "--job", failed["job"]))
        boards.step(desk.folder, "Re-run once.")
        boards.step(desk.folder, "")
        self.assertIn("landed acme/shop#450", desk.run(ACT, "land", "--card", card))
        self.assertIn("#451", desk.run(ACT, "land", "--card", card, fails=True))
        boards.step(desk.folder, "#450 is in.")
        desk.canvas("github", "allow", "land", "--card", card, "--pause")
        # The fix: #440 took 0142, so #451's migration and #452's move up, merged up the stack and pushed plainly.
        desk.run("/bin/sh", "-c", """set -e
            cd shop && git fetch -q origin && git checkout -q -B switch-accounts origin/switch-accounts
            git mv db/migrations/0142_accounts_login.sql db/migrations/0143_accounts_login.sql && git commit -qm Renumber && git push -q origin switch-accounts
            git checkout -q -B drop-sessions origin/drop-sessions && git merge -q --no-edit switch-accounts
            git mv db/migrations/0143_drop_sessions.sql db/migrations/0144_drop_sessions.sql && git commit -qm Renumber && git push -q origin drop-sessions""")
        boards.step(desk.folder, "#451 failed for real. Can I push the fix?")
        boards.step(desk.folder, "Pushed.")  # lena commits
        stack = desk.card("acme/shop#447 stack")
        tokens = " ".join(row["about"] for row in stack["rows"] if row["state"] in ("open", "draft"))
        desk.canvas("github", "allow", "land", "--card", card, "--at", tokens)
        # Checks the push set running have answered by the next visit.
        world = boards.load(desk.folder)
        boards.github.evaluate(world, desk.folder, world["pulls"]["acme/shop#451"])
        boards.save(desk.folder, world)
        self.assertIn("landed acme/shop#451", desk.run(ACT, "land", "--card", card))
        desk.run("loop", "stop")
        desk.canvas("github", "unwatch", "--card", card)
        desk.canvas("github", "allow", "land", "--card", card, "--pause")
        self.assertEqual([sentence for sentence, ok in desk.marks().items() if not ok], [])


if __name__ == "__main__":
    unittest.main()
