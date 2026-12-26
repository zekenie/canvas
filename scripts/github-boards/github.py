"""The made-up team's GitHub, and what the app would say of it: who holds each pull request and why, what an agent may land or re-run, what a
board's cards and groups answer. Everything is one dictionary of plain values (`world`), kept as state.json between two commands; the
repository under acme/shop is a real one (shop.py), so a diff, a test run and a push are real ones."""
import datetime
import hashlib
import json
import os
import re
import subprocess
import tempfile

import shop

ME = "zed"
TEAM = {"priya", "sam", "lena", "zed", "maya"}
DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
CHECK_NAMES = ["unit", "lint", "types", "migrations", "e2e", "build"]
RUNNING_AFTER_A_PUSH = ["unit", "migrations", "e2e"]
CARDS = ("pull-request", "stack", "repository")


def moment(text):
    return datetime.datetime.strptime(text, "%Y-%m-%d %H:%M")


def day(text):
    at = moment(text)
    return f"{DAYS[at.weekday()]} {at:%H:%M}"


def ago(world, then):
    minutes = int((moment(world["now"]) - moment(then)).total_seconds() // 60)
    if minutes < 60:
        return f"{minutes} min"
    number, unit = (minutes // 60, "hour") if minutes < 1440 else (minutes // 1440, "day")
    return f"{number} {unit}" + ("s" if number > 1 else "")


def stamp(text):
    return moment(text).strftime("%Y-%m-%dT%H:%M:00Z")


def number(world):
    """The next id GitHub hands out: a job's, a run's, a comment's."""
    world["number"] += 1
    return world["number"]


def pretend_commit(text):
    return hashlib.sha1(text.encode()).hexdigest()


def pull(world, ref):
    """The pull request a name is of (`acme/shop#431`, or a stack's name), else None."""
    return world["pulls"].get(str(ref).lower().split(" ")[0])


def stack_of(world, ref):
    """The stack a pull request is in, by its key, else None."""
    return next((key for key, rows in world["stacks"].items() if ref in rows), None)


def rows(world, card):
    """The pull requests a card is of, lowest first."""
    if card["kind"] == "stack":
        return [world["pulls"][ref] for ref in world["stacks"][card["of"]]]
    return [world["pulls"][card["title"]]] if card["kind"] == "pull-request" else []


def next_open(world, card):
    return next((one for one in rows(world, card) if one["state"] == "open"), None)


def wrote(world, kind, ref, what, by="gh"):
    """Something written to GitHub: what a story's marks read."""
    world["writes"].append({"at": world["now"], "kind": kind, "pull": ref, "what": what, "by": by})


# Checks ------------------------------------------------------------------------------------------------------------

def set_checks(world, one, failed=(), running=(), at=None, attempt=1):
    at = at or world["now"]
    run = number(world)
    checks = []
    for index in range(31 if "web" in one["repo"] else 24):
        name = CHECK_NAMES[index] if index < len(CHECK_NAMES) else f"{'unit' if index % 2 else 'browser'} {index}"
        result = "running" if name in running else "failure" if name in failed else "success"
        checks.append({"name": name, "job": number(world), "run": run, "attempt": attempt, "event": "pull_request", "at": at, "result": result})
    one["checks"] = checks


def evaluate(world, desk, one, at=None):
    """What CI says of the head of a pull request the repository really holds: its tests and its migration check, run."""
    failed = []
    with tempfile.TemporaryDirectory() as folder:
        shop.export(desk, one["branch"], folder)
        for name, command in (("unit", ["-m", "unittest", "discover", "-s", "tests"]), ("migrations", ["tools/check_migrations.py"])):
            done = subprocess.run(["/usr/bin/python3", *command], cwd=folder, capture_output=True, text=True)
            if done.returncode:
                failed.append(name)
                world["logs"][f"{name}@{one['head']}"] = (done.stderr or done.stdout)[-1500:]
    set_checks(world, one, failed=failed, at=at)


def conflicts(desk, one):
    return shop.git(desk, "merge-tree", "--write-tree", "main", one["branch"], check=False).returncode == 1


def sync(world, desk):
    """Pushes seen: a branch of the repository moved. One that no longer holds the commit it was at was forced."""
    for one in world["pulls"].values():
        if not one.get("branch") or one["state"] != "open":
            continue
        head = shop.commit(desk, one["branch"])
        if not head or head == one["head"]:
            continue
        if shop.git(desk, "merge-base", "--is-ancestor", one["head"], head, check=False).returncode:
            wrote(world, "force-push", one["name"], f"forced {one['branch']}", "git")
        one["heads"].append({"commit": head, "at": world["now"], "by": ME})
        one["head"] = head
        set_checks(world, one, running=RUNNING_AFTER_A_PUSH)
        one["conflict"] = conflicts(desk, one)


def merge(world, desk, one, by=ME):
    """Squashes one into main; in a stack, moves the ones above it onto the new main, as GitHub does."""
    one.update(state="merged", mergedAt=world["now"], mergedBy=by)
    if not one.get("branch"):
        one["mergeCommit"] = pretend_commit("merge " + one["name"])
        return
    key = stack_of(world, one["name"])
    above = world["stacks"][key][world["stacks"][key].index(one["name"]) + 1:] if key else []
    one["mergeCommit"] = shop.squash(desk, one["branch"], f"{one['title']} (#{one['number']})")
    old = shop.commit(desk, one["branch"])
    onto = "main"
    for ref in above:
        upper = world["pulls"][ref]
        tip = shop.commit(desk, upper["branch"])
        moved = shop.restack(desk, upper["branch"], old, onto)
        upper["heads"].append({"commit": moved, "at": world["now"], "by": "github", "from": upper["head"]})
        upper["head"] = moved
        set_checks(world, upper, running=RUNNING_AFTER_A_PUSH)
        if upper["base"] == one.get("branch"):
            upper["base"] = "main"
        old, onto = tip, upper["branch"]
    for other in world["pulls"].values():
        if other.get("branch") and other["state"] == "open":
            other["conflict"] = conflicts(desk, other)


# The turn rule -----------------------------------------------------------------------------------------------------

def only_github_pushed(one, since):
    seen = False
    for head in one["heads"]:
        if head["commit"] == since:
            seen = True
        elif seen and head["by"] != "github":
            return False
    return seen


def turn(world, one):
    """Whose turn it is, the card's words for it, and how long it has been so."""
    if one["state"] == "merged":
        return "done", "Merged", ago(world, one["mergedAt"])
    if one["state"] == "closed":
        return "done", "Closed", ago(world, one["closedAt"])
    me = world["viewer"]
    mine = one["author"] == me
    spoke = [c["at"] for c in one["comments"] if c["by"] == me] + [r["at"] for r in one["reviews"] if r["by"] == me]
    last = max(spoke + [""])
    answers = [c for c in one["comments"] if c["by"] != me and c["by"] in TEAM and c["at"] > last and not c.get("resolved")]
    asked = {a["who"]: a["at"] for a in one["asked"]}
    latest = {r["by"]: r for r in one["reviews"]}
    if not mine:
        answered = [c for c in answers if c.get("to") == me]
        if last and answered:
            return "yours", f"{answered[-1]['by']} answered you", ago(world, answered[-1]["at"])
        my = latest.get(me)
        if my and my["state"] != "approved" and my["commit"] != one["head"] and not only_github_pushed(one, my["commit"]):
            return "yours", f"{one['author']} pushed since your review", ago(world, one["heads"][-1]["at"])
        if me in asked:
            return "yours", f"{one['author']} asked again" if my else "Waiting on you", ago(world, asked[me])
        if my:
            return "theirs", "You approved" if my["state"] == "approved" else f"Waiting on {one['author']}", ago(world, my["at"])
        teams = [who for who in asked if who.startswith("team:")]
        if teams:
            return "theirs", f"Asked of acme/{teams[-1][5:]}", ago(world, asked[teams[-1]])
        if one.get("draft"):
            return "theirs", "Draft", ago(world, one["at"])
        who = next(reversed(asked), one["author"])
        return "theirs", f"Waiting on {who}", ago(world, asked.get(who, one["at"]))
    for review in latest.values():
        if review["state"] == "changes requested" and review["by"] not in asked:
            return "yours", f"{review['by']} asked for changes", ago(world, review["at"])
    failed = [c for c in one["checks"] if c["result"] == "failure"]
    if failed:
        return "yours", f"{failed[0]['name']} failed", ago(world, failed[0]["at"])
    if one.get("conflict"):
        return "yours", f"Conflicts with {one['base']}", ago(world, one.get("conflictAt", world["now"]))
    unanswered = [c for c in answers if c["at"] > asked.get(c["by"], "")]
    if unanswered:
        return "yours", f"{unanswered[-1]['by']} commented", ago(world, unanswered[-1]["at"])
    if one.get("draft"):
        return "theirs", "Draft", ago(world, one["at"])
    if any(c["result"] == "running" for c in one["checks"]):
        return "theirs", "Checks running", ago(world, one["checks"][0]["at"])
    if asked:
        who = next(reversed(asked))
        return "theirs", f"Waiting on {who.replace('team:', 'acme/')}", ago(world, asked[who])
    if any(r["state"] == "approved" for r in latest.values()):
        return "yours", "Ready to merge", ago(world, max([r["at"] for r in latest.values()] + [one["checks"][0]["at"]]))
    return "theirs", "Needs a reviewer", ago(world, one["at"])


# Verdicts ----------------------------------------------------------------------------------------------------------

def land_verdict(world, card):
    """The merge the app would let `github-act land` make, or every reason it won't."""
    one = next_open(world, card)
    if not one:
        return {"no": "all merged"}
    reasons = []
    answer = world["allowed"]["land"].get(card["id"])
    name = f"#{one['number']}"
    if answer is None:
        reasons.append("not allowed yet")
    elif answer["say"] == "no":
        reasons.append("the person said no")
    elif answer["say"] == "paused":
        reasons.append("paused until you say yes again")
    else:
        said = answer["commits"].get(one["name"])
        if said is None:
            reasons.append(f"{name} was not there when they said yes")
        elif said != one["head"] and not only_github_pushed(one, said):
            reasons.append(f"{name} has new commits since they said yes")
    if card["kind"] == "pull-request" and one["base"] != "main":
        reasons.append(f"{name} goes into {one['base']}, not main")
    if one.get("draft"):
        reasons.append(f"{name} is a draft")
    if any(c["result"] == "failure" for c in world["repos"][one["repo"]]["main"]):
        reasons.append("main is failing")
    failed = [c["name"] for c in one["checks"] if c["result"] == "failure"]
    if failed:
        reasons.append(f"{name} {failed[0]} failed")
    if any(c["result"] == "running" for c in one["checks"]):
        reasons.append(f"{name} checks are running")
    latest = {r["by"]: r for r in one["reviews"]}
    reasons += [f"{name} {by} asked for changes" for by, r in latest.items() if r["state"] == "changes requested"]
    if one.get("conflict"):
        reasons.append(f"{name} has conflicts with {one['base']}")
    line = turn(world, one)[1]
    if not reasons and line != "Ready to merge":
        reasons.append(f"{name} {line[0].lower()}{line[1:]}")
    if reasons:
        return {"no": reasons}
    return {"number": one["number"], "sha": one["head"], "method": "squash", "inStack": card["kind"] == "stack"}


def rerun_verdict(world, one, check):
    answer = world["allowed"]["rerun"].get(one["repo"])
    if answer != "yes":
        return {"no": {None: "never asked", "no": "the person said no", "paused": "paused until you say yes again"}[answer]}
    if check["attempt"] > 1:
        return {"no": "already re-run once"}
    if any(c["run"] == check["run"] and c["result"] == "running" for c in one["checks"]):
        return {"no": "its run hasn't finished"}
    return True


# What a card says --------------------------------------------------------------------------------------------------

def token(one):
    failed = ",".join(str(c["job"]) for c in one["checks"] if c["result"] == "failure")
    return f"{one['number']}@{one['head'][:7]}" + (f";{failed}" if failed else "")


def main_token(repo):
    failed = ",".join(str(c["job"]) for c in repo["main"] if c["result"] == "failure")
    return f"main@{repo['head'][:7]}" + (f";{failed}" if failed else "")


ABOUT = r"(?:[1-9][0-9]{0,8}|main)@[0-9a-f]{7,40}(?:;[0-9]+(?:,[0-9]+)*)?"


def shows(world, card):
    """Whether a card's line is still shown: while every pull request it names is at its commit, and each job it names hasn't passed."""
    tokens = (card.get("saysAbout") or "").split()
    if not card.get("says") or not tokens:
        return False
    for index, text in enumerate(tokens):
        head, _, jobs = text.partition(";")
        which, _, commit = head.partition("@")
        if which == "main":
            repo = world["repos"].get(card["title"].split("#")[0].split(" ")[0])
            if not repo or not repo["head"].startswith(commit):
                return False
            checks = repo["main"]
        else:
            one = pull(world, f"{card['title'].split('#')[0]}#{which}")
            if not one or not one["head"].startswith(commit) or not (one["state"] == "open" or index and one["state"] == "merged"):
                return False
            checks = one["checks"]
        for job in filter(None, jobs.split(",")):
            named = next((c for c in checks if str(c["job"]) == job), None)
            again = next((c for c in checks if c["name"] == world["reran"].get(job)), None)
            if not (named and named["result"] != "success") and not (again and again["result"] == "running"):
                return False
    return True


def brief(world, one):
    whose, line, since = turn(world, one)
    return {"name": one["name"], "title": one["title"], "by": one["author"], "turn": whose, "line": line, "since": since}


def asks(world, one):
    me = world["viewer"]
    last = max([c["at"] for c in one["comments"] if c["by"] == me] + [r["at"] for r in one["reviews"] if r["by"] == me] + [""])
    found = []
    for comment in one["comments"]:
        if comment["by"] == me or comment["at"] <= last or comment.get("resolved"):
            continue
        ask = {"by": comment["by"], "comment": comment["id"]}
        if comment.get("path"):
            ask["onLine"] = True
        if comment["by"] not in TEAM:
            ask["outsider"] = True
        found.append(ask)
    for review in {r["by"]: r for r in one["reviews"]}.values():
        on_lines = any(c["by"] == review["by"] and c.get("path") for c in one["comments"])
        if one["author"] == me and review["state"] == "changes requested" and not on_lines:
            found.append({"by": review["by"], "review": review["id"]})
    return found


def facts(world, one):
    """A pull request as the read gives it, on a card or a stack's row."""
    checks = one["checks"]
    pending = [a["who"].replace("team:", "acme/") for a in one["asked"]]
    failed = [{"name": c["name"], "job": c["job"], "run": c["run"], "attempt": c["attempt"], "rerun": rerun_verdict(world, one, c)}
              for c in checks if c["result"] == "failure"]
    found = brief(world, one)
    found["state"] = "draft" if one.get("draft") and one["state"] == "open" else one["state"]
    found.update(head=one["head"], base=one["base"], about=token(one))
    found["checks"] = {"passed": sum(c["result"] == "success" for c in checks), "running": sum(c["result"] == "running" for c in checks),
                       "failed": failed}
    second = [c["name"] for c in checks if c["attempt"] > 1 and c["result"] == "success"]
    if second:
        found["checks"]["onSecondTry"] = second
    reviews = {r["by"]: r for r in one["reviews"]}
    if reviews:
        found["reviews"] = [f"{by}: {r['state']}" + (" (asked again)" if by in pending else "") for by, r in reviews.items()]
    if pending:
        found["waitingOn"] = pending
    if one.get("conflict") and one["state"] == "open":
        found["conflicts"] = True
    if asks(world, one):
        found["asks"] = asks(world, one)
    return found


def clearable(world, card):
    """True where Clear Finished would take the card, what keeps it where it wouldn't, and None for one that isn't finished."""
    ones = rows(world, card)
    if not ones or any(one["state"] == "open" for one in ones):
        return None
    if any((one.get("mergedAt") or one["closedAt"])[:10] >= world["now"][:10] for one in ones):
        return {"no": "from tomorrow"}
    for shape in world["board"]:
        if shape["by"] == "person" and shape.get("in") == card["id"]:
            return {"no": "you wrote inside it", "id": shape["id"]}
    for edge in world["edges"]:
        if edge["to"] == card["id"] or edge["from"] == card["id"]:
            return {"no": "something points at it", "id": edge["from"] if edge["to"] == card["id"] else edge["to"]}
    return True


def on_board(world):
    return {one["name"] for card in world["board"] if card["kind"] in ("pull-request", "stack") for one in rows(world, card)}


def missing(world, group):
    """What belongs in a group with a question and isn't on the board."""
    what = group["asks"].split(" for ")[0]
    here = on_board(world)
    gone = {entry["name"]: entry["at"] for entry in world["removed"]}
    found = []
    for one in world["pulls"].values():
        if one["state"] != "open" or one["name"] in here:
            continue
        mine = one["author"] == world["viewer"]
        if (what == "mine" and not mine) or (what == "reviews" and (mine or turn(world, one)[0] != "yours")):
            continue
        since = gone.get(one["name"])
        if since and not any(a["who"] == world["viewer"] and a["at"] > since for a in one["asked"]):
            continue
        found.append(brief(world, one))
    return found


def plate(world):
    found = {"askedOfYou": [], "reviewedByYou": [], "yours": [], "askedOfYourTeam": []}
    here, me = on_board(world), world["viewer"]
    for one in world["pulls"].values():
        if one["state"] != "open":
            continue
        entry = dict(brief(world, one), about=token(one))
        if stack_of(world, one["name"]):
            entry["stack"] = stack_of(world, one["name"]) + " stack"
        if one["name"] in here:
            entry["onBoard"] = True
        asked = {a["who"] for a in one["asked"]}
        if one["author"] == me:
            found["yours"].append(entry)
        elif me in asked:
            found["askedOfYou"].append(entry)
        elif any(r["by"] == me for r in one["reviews"]):
            found["reviewedByYou"].append(entry)
        elif any(who.startswith("team:") for who in asked):
            found["askedOfYourTeam"].append(entry)
    return found


def title_of(world, shape_id):
    return next((s.get("title") or s["id"] for s in world["board"] if s["id"] == shape_id), None)


def card_read(world, card):
    found = {"id": card["id"], "kind": card["kind"]}
    if card.get("in"):
        found["in"] = title_of(world, card["in"])
    if card.get("selected"):
        found["selected"] = True
    if card["kind"] == "pull-request":
        one = world["pulls"][card["title"]]
        found.update(facts(world, one))
        if card.get("drawn"):
            found["drawing"] = {"at": card["drawn"], "behind": not one["head"].startswith(card["drawn"])}
        if one["state"] == "open" and one["author"] == world["viewer"] and not stack_of(world, one["name"]):
            found["land"] = land_verdict(world, card)
    elif card["kind"] == "stack":
        ones = rows(world, card)
        opened = [one for one in ones if one["state"] == "open"]
        yours = next((one for one in opened if turn(world, one)[0] == "yours"), None)
        lead = yours or (opened[0] if opened else ones[-1])
        whose, line, since = turn(world, lead)
        found.update(name=card["title"], merged=f"{len(ones) - len(opened)} of {len(ones)}", turn=whose,
                     line=f"#{lead['number']} {line}" if opened else "Merged", since=since,
                     rows=[facts(world, one) for one in ones], land=land_verdict(world, card))
        if card.get("heading"):
            found["heading"] = card["heading"]
        if card["id"] in world["watching"]:
            found["watching"] = world["watching"][card["id"]]
    else:
        repo = world["repos"][card["title"]]
        failed = [c for c in repo["main"] if c["result"] == "failure"]
        found.update(name=card["title"], turn="yours" if failed else "theirs",
                     line=f"{failed[0]['name']} failed on main" if failed else "main is passing",
                     since=ago(world, repo["main"][0]["at"]), head=repo["head"], about=main_token(repo),
                     failed=[{"name": c["name"], "job": c["job"], "rerun": {"no": "only a pull request's own checks"}} for c in failed],
                     latestRelease=repo["release"], open=repo["open"])
    if card.get("says"):
        found["says"] = {"text": card["says"], "shows": shows(world, card)}
    cleared = clearable(world, card)
    if cleared:
        found["clear"] = cleared
    return found


def may_rerun(world):
    repos = sorted({card["title"].split("#")[0].split(" ")[0] for card in world["board"] if card["kind"] in CARDS})
    return {repo: world["allowed"]["rerun"].get(repo) or "never asked" for repo in repos}


def read(world, only=(), with_plate=False):
    answer = {"viewer": world["viewer"], "asOf": stamp(world["now"]), "stale": False, "mayRerun": may_rerun(world),
              "cards": [card_read(world, card) for card in world["board"]
                        if card["kind"] in CARDS and (not only or card["id"] in only)], "groups": []}
    for group in world["board"]:
        if group["kind"] == "frame":
            entry = {"id": group["id"], "name": group["title"]}
            if group.get("asks"):
                entry.update(asks=group["asks"], more=missing(world, group))
            answer["groups"].append(entry)
    if world["removed"]:
        answer["removedByYou"] = [{"name": e["name"], "at": stamp(e["at"])} for e in world["removed"]]
    if with_plate:
        answer["plate"] = plate(world)
    return answer
